"""Connection bookkeeping and outbound queues.

Nobody ever awaits a socket directly: ``send`` puts the frame into the queue of
that connection and returns. One pump task per connection writes it out. So a
slow or dead client only ever delays itself, never the tick loop or the room.

State frames replace each other: a client that can't keep up skips snapshots
instead of falling behind. All other frames are kept in order.
"""

import asyncio
from collections import deque
from collections.abc import Callable
from contextlib import suppress
from dataclasses import dataclass
from typing import Final

from fastapi import WebSocket

from app.game.game_map import GameMap

SEND_TIMEOUT_SECONDS: Final[float] = 45.0
MAX_PENDING_FRAMES: Final[int] = 256


# Close codes of our own. A client must not reconnect by itself after
# CLOSE_SEAT_TAKEN_OVER: two tabs would steal the seat from each other forever.
CLOSE_SEAT_TAKEN_OVER: Final[int] = 4001
CLOSE_ROOM_CLOSED: Final[int] = 4002
CLOSE_TOO_MANY: Final[int] = 4003
CLOSE_IDLE: Final[int] = 4004


class ClientTooSlow(Exception):
    """The connection's queue overflowed."""


class ClosedByServer(Exception):
    """The connection was ended with ``Connection.close``."""


class Connection:
    def __init__(self, ws: WebSocket) -> None:
        self._ws = ws
        self._loop = asyncio.get_running_loop()
        self._pending: deque[tuple[str | None, str]] = deque()
        self._wake = asyncio.Event()
        self._close_code: int | None = None

    def push(self, frame: str, replace_key: str | None = None) -> None:
        """Queue a frame. A pending frame with the same ``replace_key`` is
        dropped in favour of the new one."""
        self._run(self._push, frame, replace_key)

    def close(self, code: int, last_frame: str) -> None:
        """Drop everything pending, send ``last_frame``, then close."""
        self._run(self._close, code, last_frame)

    def _run(self, step: Callable[..., None], *args: object) -> None:
        """Thread-safe (Starlette's TestClient runs every socket in its own
        event loop)."""
        try:
            same_loop = asyncio.get_running_loop() is self._loop
        except RuntimeError:
            same_loop = False
        if same_loop:
            step(*args)
        else:
            with suppress(RuntimeError):  # that loop is closed, so is the socket
                self._loop.call_soon_threadsafe(step, *args)

    def _close(self, code: int, last_frame: str) -> None:
        self._pending.clear()
        self._pending.append((None, last_frame))
        self._close_code = code
        self._wake.set()

    def _push(self, frame: str, replace_key: str | None) -> None:
        if self._close_code is not None:
            return
        if replace_key is not None:
            stale = next((entry for entry in self._pending if entry[0] == replace_key), None)
            if stale is not None:
                self._pending.remove(stale)
        self._pending.append((replace_key, frame))
        self._wake.set()

    async def pump(self) -> None:
        """Write queued frames until cancelled. Raises if the client is gone or
        too slow, the endpoint then treats it as disconnected."""
        while True:
            await self._wake.wait()
            self._wake.clear()
            while self._pending:
                if len(self._pending) > MAX_PENDING_FRAMES:
                    raise ClientTooSlow
                _, frame = self._pending.popleft()
                async with asyncio.timeout(SEND_TIMEOUT_SECONDS):
                    await self._ws.send_text(frame)
            if self._close_code is not None:
                async with asyncio.timeout(SEND_TIMEOUT_SECONDS):
                    await self._ws.close(self._close_code)
                raise ClosedByServer(self._close_code)


@dataclass
class Session:
    ws: WebSocket
    player_id: str
    room_code: str
    # The map this client got with a lobby_state, and when.
    lobby_map: GameMap | None = None
    lobby_map_at: float = 0.0


class ConnectionManager:
    def __init__(self) -> None:
        self._connections: dict[int, Connection] = {}
        self._by_ws: dict[int, Session] = {}
        self._by_room: dict[str, dict[str, Session]] = {}

    # --- connections -----------------------------------------------------------

    async def accept(self, ws: WebSocket) -> Connection:
        await ws.accept()
        connection = Connection(ws)
        self._connections[id(ws)] = connection
        return connection

    def drop(self, ws: WebSocket) -> None:
        self._connections.pop(id(ws), None)

    # --- sessions --------------------------------------------------------------

    def register(self, ws: WebSocket, player_id: str, room_code: str) -> Session:
        session = Session(ws=ws, player_id=player_id, room_code=room_code)
        self._by_ws[id(ws)] = session
        self._by_room.setdefault(room_code, {})[player_id] = session
        return session

    def forget(self, ws: WebSocket) -> Session | None:
        session = self._by_ws.pop(id(ws), None)
        if session is not None:
            room = self._by_room.get(session.room_code, {})
            if room.get(session.player_id) is session:
                del room[session.player_id]
            if not room:
                self._by_room.pop(session.room_code, None)
        return session

    def session_for(self, ws: WebSocket) -> Session | None:
        return self._by_ws.get(id(ws))

    def session_of(self, room_code: str, player_id: str) -> Session | None:
        return self._by_room.get(room_code, {}).get(player_id)

    def sessions_in_room(self, room_code: str) -> list[Session]:
        return list(self._by_room.get(room_code, {}).values())

    # --- sending ---------------------------------------------------------------

    def close(self, ws: WebSocket, code: int, last_frame: str) -> None:
        connection = self._connections.get(id(ws))
        if connection is not None:
            connection.close(code, last_frame)

    def send(self, ws: WebSocket, frame: str, replace_key: str | None = None) -> None:
        connection = self._connections.get(id(ws))
        if connection is not None:
            connection.push(frame, replace_key)

    def send_to_player(
        self, room_code: str, player_id: str, frame: str, replace_key: str | None = None
    ) -> None:
        session = self._by_room.get(room_code, {}).get(player_id)
        if session is not None:
            self.send(session.ws, frame, replace_key)

    def broadcast(self, room_code: str, frame: str) -> None:
        for session in self.sessions_in_room(room_code):
            self.send(session.ws, frame)
