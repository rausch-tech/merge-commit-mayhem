import asyncio
import json
import logging
import os
import time
import weakref
from collections.abc import Callable
from contextlib import asynccontextmanager
from pathlib import Path
from typing import Any

from fastapi import FastAPI, HTTPException, Request, WebSocket, WebSocketDisconnect
from fastapi.responses import FileResponse, RedirectResponse
from fastapi.staticfiles import StaticFiles
from pydantic import ValidationError
from pydantic_core import to_json

from app.game.bots import chat_writer
from app.game.bots.navigation import nav_for
from app.game.controllers.social import clean_text
from app.game.game_map import (
    DEFAULT_MAP,
    GameMap,
    get_map_registry,
    is_valid_map_id,
    save_map,
)
from app.game.game_room import GameRoom, GameRoomError
from app.game.kinds_registry import get_kinds_registry
from app.game.map_layout import layout_for
from app.game.metrics_aggregate import cached_metrics
from app.game.models import RUNNING_PHASES, InputState, Phase, Player
from app.game.room_code import generate_unique
from app.game.runtime import ChatEntry
from app.game.sabotages import SABOTAGE_DEFINITIONS
from app.limits import Address, AddressBook, LoadMeter, TokenBucket, env_int
from app.protocol import (
    AbortRound,
    AddBot,
    CallEmergencyMeeting,
    CastVote,
    ChatMessageMsg,
    ErrorMsg,
    GameEndedMsg,
    JoinRoom,
    LeaveRoom,
    LobbyStateMsg,
    MiniGameCompletedMsg,
    MiniGameInput,
    MiniGameStartedMsg,
    MiniGameStateMsg,
    PlayerInput,
    PrivateRoleMsg,
    PrivateStateMsg,
    Rejoin,
    RemoveBot,
    RepairSabotage,
    ReportBody,
    ReturnToLobby,
    RoomJoinedMsg,
    SelectMap,
    SendChat,
    SendEmote,
    SetPreferredRole,
    SharedFields,
    SkipVote,
    StartGame,
    TaskHoldStart,
    TaskHoldStop,
    TriggerSabotage,
    TriggerTakedown,
    UseAbility,
    UseVent,
    VotingResultMsg,
    encode,
    encode_game_state,
    parse_incoming,
)
from app.static_files import CROSS_ORIGIN_ISOLATION, REVALIDATE, PrecompressedStaticFiles
from app.ws import (
    CLOSE_IDLE,
    CLOSE_ROOM_CLOSED,
    CLOSE_SEAT_TAKEN_OVER,
    CLOSE_TOO_MANY,
    ClosedByServer,
    ConnectionManager,
    Session,
)

TICK_HZ = 20
TICK_DT = 1.0 / TICK_HZ
MAX_TICK_LAG = 0.5
"""If the loop falls further behind than this (seconds), it drops the missed
ticks instead of racing to catch up."""

# Limits for a server that anyone can reach.
MAX_ROOMS = 200
MAX_BOTS_PER_ROOM = 9
MAX_NAME_LENGTH = 20
MAX_ROOM_CODE_LENGTH = 12
MAX_MESSAGE_CHARS = 8192
MESSAGES_PER_SECOND = 60.0
MESSAGE_BURST = 120.0
# Clicks in the lobby, joins and leaves: each one can go out to a whole room.
LOBBY_ACTIONS_PER_SECOND = 5.0
LOBBY_ACTION_BURST = 15.0
LOBBY_FRAME_INTERVAL = 0.2
"""A room sends its lobby_state at most this often (seconds)."""
LOBBY_MAP_REPEAT_SECONDS = 5.0
"""How long after the first time lobby_state still repeats a map. A client that
is switching screens can miss frames."""
IDLE_ROOM_SECONDS = 30 * 60.0
IDLE_SOCKET_SECONDS = 10 * 60.0
"""A connection that is in no room. The start page of the 2D client has one, so
this must not be short."""
# Behind one address there can be a whole office.
MAX_SOCKETS_PER_ADDRESS = env_int("MCM_MAX_SOCKETS_PER_ADDRESS", 60)
MAX_ROOMS_PER_ADDRESS = env_int("MCM_MAX_ROOMS_PER_ADDRESS", 12)
MAX_RUNNING_ROUNDS = env_int("MCM_MAX_RUNNING_ROUNDS", 25)
"""Backstop for many starts at once. Usually ``load.overloaded`` says no first."""

EDITOR_SAVE_ENV = "MCM_EDITOR_SAVE"

log = logging.getLogger("mcm")


class GameRegistry:
    def __init__(self) -> None:
        self._rooms: dict[str, GameRoom] = {}
        self._opened_by: weakref.WeakKeyDictionary[GameRoom, str] = weakref.WeakKeyDictionary()
        # One for all rooms, its limits count for the whole server.
        self.chat_writer = chat_writer.from_env()

    def ensure_can_open(self, address: str) -> None:
        """Raises if one more room is too much, for everybody or for one address."""
        if len(self._rooms) >= MAX_ROOMS:
            raise GameRoomError(
                code="SERVER_FULL",
                message="Der Server ist voll. Versuch es in ein paar Minuten nochmal.",
            )
        own = sum(self._opened_by.get(room) == address for room in self._rooms.values())
        if own >= MAX_ROOMS_PER_ADDRESS:
            raise GameRoomError(
                code="TOO_MANY_ROOMS",
                message="Aus eurem Netz sind schon zu viele Räume offen. Tretet einem davon bei.",
            )

    def open(self, room_code: str, address: str) -> GameRoom:
        self.ensure_can_open(address)
        room = self.get_or_create(room_code)
        self._opened_by[room] = address
        return room

    def get_or_create(self, room_code: str) -> GameRoom:
        code = room_code.upper()
        room = self._rooms.get(code)
        if room is None:
            room = GameRoom(code=code)
            # Tier 3.9.2: wire the LLM provider into newly-created rooms.
            # Done here (not in GameRoom.__init__) so tests stay free of
            # accidental LLM calls and so swapping providers across rooms
            # is a one-line change in startup.
            from app.game.llm import get_default_client

            room._bots.set_llm(get_default_client())
            room._bots.set_chat_writer(self.chat_writer)
            self._rooms[code] = room
        return room

    def get(self, room_code: str) -> GameRoom | None:
        return self._rooms.get(room_code.upper())

    def drop_if_empty(self, room_code: str) -> None:
        room = self._rooms.get(room_code.upper())
        if room is not None and room.is_empty():
            del self._rooms[room_code.upper()]

    def drop(self, room: GameRoom) -> None:
        if self._rooms.get(room.code) is room:
            del self._rooms[room.code]

    def running_rounds(self) -> int:
        return sum(r.phase in RUNNING_PHASES for r in self._rooms.values())

    def active_rooms(self) -> list[GameRoom]:
        return list(self._rooms.values())

    def known_codes(self) -> set[str]:
        return set(self._rooms.keys())


registry = GameRegistry()
manager = ConnectionManager()
addresses = AddressBook()
load = LoadMeter(TICK_DT)


# --- frames ------------------------------------------------------------------


def _available_maps_payload(registry: dict[str, GameMap] | None = None) -> list[dict[str, str]]:
    """Stable [{id, name}] list of all available maps, sorted by id."""
    reg = registry if registry is not None else get_map_registry()
    return [{"id": map_id, "name": gm.name} for map_id, gm in sorted(reg.items())]


_map_json: dict[int, tuple[GameMap, str]] = {}


def _json_of_map(game_map: GameMap) -> str:
    """Serialized once per map. The cache holds the map, so its id stays unique."""
    hit = _map_json.get(id(game_map))
    if hit is None:
        if len(_map_json) >= 32:  # only the editor keeps making new ones
            _map_json.clear()
        # The walls go along ready-made: the client moves its own figure at once
        # and must run into exactly what the server runs into.
        walls = to_json(layout_for(game_map).walls).decode()
        body = game_map.model_dump_json(by_alias=True)
        hit = _map_json[id(game_map)] = (game_map, f'{body[:-1]},"collision":{walls}}}')
    return hit[1]


def _lobby_state_frame(room: GameRoom, *, with_map: bool = True) -> str:
    """Public lobby snapshot + map listing, and the active map for clients that
    do not have it yet."""
    msg = LobbyStateMsg(
        **room.lobby_snapshot(),
        available_maps=_available_maps_payload(),
        selected_map_id=room.map_id,
    )
    return encode("lobby_state", msg, _json_of_map(room.map) if with_map else None)


def _private_role_frame(room: GameRoom, player_id: str) -> str:
    """Tier 3.5: build a rich private_role payload: role-card metadata,
    available sabotages (chaos), assigned task ids + display blobs."""
    info = room.private_role_for(player_id)
    if info.team == "chaos_agents":
        # Chaos uses the role's curated sabotage list, not the global "all" set.
        available = list(info.available_sabotages) or [s.id for s in SABOTAGE_DEFINITIONS]
    else:
        available = []
    assigned = room.assigned_tasks_for(player_id)
    msg = PrivateRoleMsg(
        role=info.role,
        team=info.team,
        description=info.description,
        available_sabotages=available,
        title=info.title,
        short_blurb=info.short_blurb,
        strength_categories=list(info.strength_categories),
        weak_categories=list(info.weak_categories),
        ability_id=info.ability_id,
        ability_label=info.ability_label,
        ability_hint=info.ability_hint,
        max_coffee=info.max_coffee,
        assigned_task_ids=[t["taskId"] for t in assigned],
        assigned_tasks=assigned,
    )
    return encode("private_role", msg)


def _game_state_frame(
    room: GameRoom,
    viewer_id: str,
    base: dict | None = None,
    shared: SharedFields | None = None,
) -> str:
    """Per-viewer game_state. The server decides what a viewer may know, see
    ``GameRoom.public_state_for``. Broadcasts pass the same ``base`` and
    ``shared`` for every viewer."""
    base = base if base is not None else room._public_state_base()
    state = room.public_state_for(viewer_id, base=base)
    return encode_game_state(state, base, shared if shared is not None else {})


def _private_state_frame(room: GameRoom, player_id: str) -> str:
    return encode("private_state", PrivateStateMsg(**room.private_state_for(player_id)))


def _game_ended_frame(room: GameRoom) -> str:
    return encode("game_ended", GameEndedMsg(**room.ended_snapshot()))


def _error_frame(code: str, message: str) -> str:
    return encode("error", ErrorMsg(code=code, message=message))


def _chat_frame(entry: ChatEntry) -> str:
    msg = ChatMessageMsg(
        seq=entry.seq,
        player_id=entry.player_id,
        name=entry.name,
        color=entry.color,
        text=entry.text,
        is_ghost=entry.is_ghost,
        is_bot=entry.is_bot,
    )
    return encode("chat_message", msg)


# --- room broadcasts ---------------------------------------------------------


def _broadcast_lobby(room: GameRoom, *, at_once: bool = False) -> bool:
    """Send the lobby to everybody in it, or leave it to the next ticks if the
    last time was a moment ago. Returns whether it went out."""
    now = time.monotonic()
    if not at_once and now - room.lobby_sent_at < LOBBY_FRAME_INTERVAL:
        room.lobby_dirty = True
        return False
    room.lobby_sent_at = now
    room.lobby_dirty = False
    frames: dict[bool, str] = {}
    for session in manager.sessions_in_room(room.code):
        _send_lobby(room, session, now, frames)
    return True


def _send_lobby(
    room: GameRoom, session: Session, now: float, frames: dict[bool, str] | None = None
) -> None:
    if session.lobby_map is not room.map:
        session.lobby_map = room.map
        session.lobby_map_at = now
    with_map = now - session.lobby_map_at < LOBBY_MAP_REPEAT_SECONDS
    frames = frames if frames is not None else {}
    if with_map not in frames:
        frames[with_map] = _lobby_state_frame(room, with_map=with_map)
    # Two keys: a frame without the map must not push out one that has it.
    key = "lobby_state+map" if with_map else "lobby_state"
    manager.send(session.ws, frames[with_map], replace_key=key)


def _show_lobby_again(room: GameRoom) -> None:
    """After a round. The clients rebuild their lobby, so they get everything."""
    for session in manager.sessions_in_room(room.code):
        session.lobby_map = None
    _broadcast_lobby(room, at_once=True)


def _broadcast_state(room: GameRoom) -> None:
    """Personalized game_state + private_state for every human in the room."""
    base = room._public_state_base()
    shared: SharedFields = {}
    for session in manager.sessions_in_room(room.code):
        if session.player_id not in room.players:
            continue
        frame = _game_state_frame(room, session.player_id, base, shared)
        manager.send(session.ws, frame, replace_key="game_state")
        manager.send(
            session.ws, _private_state_frame(room, session.player_id), replace_key="private_state"
        )


def _flush_room_events(room: GameRoom) -> None:
    """Forward queued mini-game events (owner only) and chat messages (to the
    recipients fixed at post time). Runs after every handler and every tick."""
    for player_id, kind, payload in room.drain_pending_mini_game_events():
        if kind == "started":
            frame = encode("mini_game_started", MiniGameStartedMsg(**payload))
        elif kind == "state":
            frame = encode("mini_game_state", MiniGameStateMsg(**payload))
        else:
            frame = encode("mini_game_completed", MiniGameCompletedMsg(**payload))
        manager.send_to_player(room.code, player_id, frame)
    for entry in room.drain_pending_chat():
        frame = _chat_frame(entry)
        for player_id in entry.recipient_ids:
            manager.send_to_player(room.code, player_id, frame)


# --- tick loop ---------------------------------------------------------------


def _tick_room(room: GameRoom) -> None:
    """Advance one room and queue its frames. Never touches a socket."""
    running = room.phase in RUNNING_PHASES
    swept: list[str] = []
    now = time.monotonic()
    if running:
        room.last_action_at = now
        room.tick(TICK_DT)
    else:
        swept = room._sweep_disconnected()
    if room.is_empty():
        registry.drop_if_empty(room.code)
        return
    if now - room.last_action_at > IDLE_ROOM_SECONDS:
        _close_room(room)
        return
    if running:
        _broadcast_state(room)
    elif swept:
        _broadcast_room_view(room)
    if room.lobby_dirty and room.phase is Phase.LOBBY:
        _broadcast_lobby(room)
    if room.last_voting_result is not None:
        manager.broadcast(
            room.code, encode("voting_result", VotingResultMsg(**room.last_voting_result))
        )
        room.last_voting_result = None
    if room.phase is Phase.ENDED and not room.has_broadcast_end:
        manager.broadcast(room.code, _game_ended_frame(room))
        room.has_broadcast_end = True
    _flush_room_events(room)


def _close_room(room: GameRoom) -> None:
    """Nobody did anything for a long time. Without this, an open browser tab
    would hold the room for good."""
    frame = _error_frame(
        "ROOM_CLOSED", "Hier ist lange nichts passiert, deshalb wurde der Raum geschlossen."
    )
    for session in manager.sessions_in_room(room.code):
        manager.forget(session.ws)
        manager.close(session.ws, CLOSE_ROOM_CLOSED, frame)
    registry.drop(room)


async def _tick_loop() -> None:
    loop = asyncio.get_running_loop()
    next_tick = last_start = loop.time()
    while True:
        next_tick = max(next_tick + TICK_DT, loop.time() - MAX_TICK_LAG)
        await asyncio.sleep(max(0.0, next_tick - loop.time()))
        started = loop.time()
        for room in registry.active_rooms():
            try:
                _tick_room(room)
            except Exception:
                log.exception("tick failed for room %s", room.code)
            await asyncio.sleep(0)  # let sockets breathe between rooms
        # Includes the sockets served in between: they share this one thread.
        load.record(busy=loop.time() - started, interval=started - last_start)
        last_start = started


@asynccontextmanager
async def lifespan(app: FastAPI):
    for game_map in [DEFAULT_MAP, *get_map_registry().values()]:
        # Warm the caches, otherwise the first round with bots pays for it with
        # a single tick of 150 ms and more.
        nav_for(layout_for(game_map), game_map).warm_up()
    task = asyncio.create_task(_tick_loop())
    try:
        yield
    finally:
        task.cancel()
        try:
            await task
        except asyncio.CancelledError:
            pass
        if registry.chat_writer is not None:
            registry.chat_writer.close()


app = FastAPI(lifespan=lifespan)


# --- websocket endpoint --------------------------------------------------------


@app.websocket("/ws")
async def websocket_endpoint(ws: WebSocket) -> None:
    address = addresses.enter(ws.client.host if ws.client else None)
    try:
        await _serve(ws, address)
    finally:
        addresses.leave(address)


async def _serve(ws: WebSocket, address: Address) -> None:
    connection = await manager.accept(ws)
    if address.sockets > MAX_SOCKETS_PER_ADDRESS:
        message = "Aus eurem Netz sind schon zu viele Verbindungen offen."
        manager.close(ws, CLOSE_TOO_MANY, _error_frame("TOO_MANY_CONNECTIONS", message))
    reader = asyncio.create_task(_read_loop(ws, address))
    writer = asyncio.create_task(connection.pump())
    try:
        done, _ = await asyncio.wait({reader, writer}, return_when=asyncio.FIRST_COMPLETED)
        for task in done:
            error = task.exception()
            if error is not None and not isinstance(error, (WebSocketDisconnect, ClosedByServer)):
                log.info("websocket closed: %r", error)
    finally:
        # Bookkeeping first: a cancellation during the await must not skip it.
        manager.drop(ws)
        _handle_disconnect(ws)
        reader.cancel()
        writer.cancel()
        await asyncio.wait({reader, writer})


async def _read_loop(ws: WebSocket, address: Address) -> None:
    messages = TokenBucket(MESSAGES_PER_SECOND, MESSAGE_BURST)
    lobby_actions = TokenBucket(LOBBY_ACTIONS_PER_SECOND, LOBBY_ACTION_BURST)
    while True:
        try:
            async with asyncio.timeout(IDLE_SOCKET_SECONDS):
                event = await ws.receive()
        except TimeoutError:
            if manager.session_for(ws) is None:
                message = "Die Verbindung wurde geschlossen, weil sie nicht gebraucht wird."
                manager.close(ws, CLOSE_IDLE, _error_frame("IDLE", message))
            continue
        if event["type"] == "websocket.disconnect":
            return
        # A flooding client is slowed down, not cut off: we just stop reading
        # from its socket for a moment.
        await asyncio.sleep(messages.take())
        if isinstance(_handle_raw(ws, event.get("text"), address), _LOBBY_ACTIONS):
            await asyncio.sleep(max(lobby_actions.take(), address.actions.take()))


def _handle_raw(ws: WebSocket, raw: str | None, address: Address) -> object:
    """Returns the parsed message, or None if it was none."""
    if raw is None or len(raw) > MAX_MESSAGE_CHARS:
        manager.send(ws, _error_frame("MESSAGE_TOO_LARGE", "Diese Nachricht ist zu groß."))
        return None
    try:
        msg = parse_incoming(json.loads(raw))
    except (ValueError, RecursionError) as exc:  # includes ValidationError, JSONDecodeError
        manager.send(ws, _error_frame("BAD_MESSAGE", str(exc)[:300]))
        return None
    try:
        if isinstance(msg, JoinRoom):
            _handle_join(ws, msg, address.key)
        elif isinstance(msg, Rejoin):
            _handle_rejoin(ws, msg)
        elif isinstance(msg, LeaveRoom):
            _leave_current_room(ws)
        else:
            _handle_in_room(ws, msg)
    except GameRoomError as exc:
        manager.send(ws, _error_frame(exc.code, exc.message))
    except Exception:
        log.exception("handler for %s failed", msg.type)
        manager.send(ws, _error_frame("INTERNAL", "Da ist auf dem Server etwas schiefgelaufen."))
    return msg


def _handle_in_room(ws: WebSocket, msg: Any) -> None:
    session = manager.session_for(ws)
    room = registry.get(session.room_code) if session is not None else None
    if session is None or room is None or session.player_id not in room.players:
        return
    if not isinstance(msg, PlayerInput):
        room.last_action_at = time.monotonic()
    try:
        _HANDLERS[type(msg)](room, session.player_id, msg)
    finally:
        _flush_room_events(room)


# --- joining and leaving ---------------------------------------------------------


def _clean_room_code(raw: str) -> str:
    code = raw.strip().upper()
    if not code or len(code) > MAX_ROOM_CODE_LENGTH or not (code.isascii() and code.isalnum()):
        raise GameRoomError(
            code="INVALID_ROOM_CODE", message="Der Raumcode besteht nur aus Buchstaben und Zahlen."
        )
    return code


def _handle_join(ws: WebSocket, msg: JoinRoom, address: str) -> None:
    code = _clean_room_code(msg.payload.room_code)
    name = clean_text(msg.payload.player_name)[:MAX_NAME_LENGTH].strip()
    if not name:
        raise GameRoomError(code="INVALID_NAME", message="Gib dir bitte einen Namen.")
    room = registry.get(code)
    session = manager.session_for(ws)
    if room is not None and session is not None and session.room_code == room.code:
        # Already in here. Keep the seat, perhaps under another name.
        player = room.players[session.player_id]
        if name != player.name:
            if room.phase is not Phase.LOBBY:
                raise GameRoomError(
                    code="WRONG_PHASE", message="Deinen Namen kannst du nur in der Lobby ändern."
                )
            room.ensure_name_free(name)
            player.name = name
    else:
        # Everything that can fail comes before giving up the old seat.
        if room is None:
            registry.ensure_can_open(address)
        else:
            room.ensure_can_join(name)
        _leave_current_room(ws)
        room = room or registry.open(code, address)
        player = room.join(name)
    room.last_action_at = time.monotonic()
    session = _attach(ws, room, player)
    # ENDED: don't pull the others off their endscreen
    if room.phase is not Phase.LOBBY or not _broadcast_lobby(room):
        _send_lobby(room, session, time.monotonic())


def _handle_rejoin(ws: WebSocket, msg: Rejoin) -> None:
    room = registry.get(msg.payload.room_code)
    if room is None:
        raise GameRoomError(code="REJOIN_NOT_AVAILABLE", message="Diesen Raum gibt es nicht mehr.")
    player = room.mark_reconnected(msg.payload.player_id, msg.payload.rejoin_token)
    owner = manager.session_of(room.code, player.id)
    if owner is not None:
        # Without its session the old socket can no longer touch the seat, no
        # matter how late its end is noticed.
        manager.forget(owner.ws)
        if owner.ws is not ws:
            message = "Du spielst jetzt in einem anderen Fenster weiter."
            manager.close(owner.ws, CLOSE_SEAT_TAKEN_OVER, _error_frame("SEAT_TAKEN_OVER", message))
    _leave_current_room(ws)
    room.last_action_at = time.monotonic()
    session = _attach(ws, room, player)
    # If they have a role (mid-round), resend it.
    if player.role and player.team:
        manager.send(ws, _private_role_frame(room, player.id))
    # Send fresh state, phase-appropriate.
    if room.phase is Phase.LOBBY:
        if not _broadcast_lobby(room):  # the others see that they are back
            _send_lobby(room, session, time.monotonic())
    else:
        manager.send(ws, _game_state_frame(room, player.id), replace_key="game_state")
    if room.phase is Phase.ENDED:  # they missed the broadcast
        manager.send(ws, _game_ended_frame(room))
    for entry in room.social.chat_history_for(player.id):
        manager.send(ws, _chat_frame(entry))


def _attach(ws: WebSocket, room: GameRoom, player: Player) -> Session:
    session = manager.register(ws, player.id, room.code)
    msg = RoomJoinedMsg(
        room_code=room.code,
        player_id=player.id,
        is_host=player.is_host,
        rejoin_token=player.rejoin_token,
        bot_chat_model=room._bots.chat_writer is not None,
    )
    manager.send(ws, encode("room_joined", msg, _json_of_map(room.map)))
    return session


def _leave_current_room(ws: WebSocket) -> None:
    """Player explicitly leaves the room (in-game menu, 'Lobby verlassen').

    Differs from _handle_disconnect in two ways: it is intentional, so we do
    not preserve identity for grace-period reconnect; and the WS stays open
    so the client can immediately re-join under a new identity if it wants.
    """
    session = manager.forget(ws)
    if session is None:
        return
    room = registry.get(session.room_code)
    if room is not None and session.player_id in room.players:
        _remove_from_room(room, session.player_id)


def _remove_from_room(room: GameRoom, player_id: str) -> None:
    room.remove_player(player_id)
    if room.is_empty():
        registry.drop_if_empty(room.code)
        return
    _broadcast_room_view(room)


def _broadcast_room_view(room: GameRoom) -> None:
    if room.phase is Phase.LOBBY:
        _broadcast_lobby(room)
    else:
        _broadcast_state(room)


def _handle_disconnect(ws: WebSocket) -> None:
    session = manager.forget(ws)
    if session is None:
        return
    room = registry.get(session.room_code)
    if room is None:
        return
    if session.player_id not in room.players:
        return
    # The seat stays for the grace period, in every phase.
    room.mark_disconnected(session.player_id)
    _broadcast_room_view(room)


# --- in-room handlers --------------------------------------------------------------
#
# Each one gets (room, player_id, msg). A GameRoomError travels up to
# ``_handle_raw`` and becomes an error frame for the sender.


def _require_host(room: GameRoom, player_id: str, message: str) -> None:
    if not room.players[player_id].is_host:
        raise GameRoomError(code="NOT_HOST", message=message)


def _handle_start(room: GameRoom, player_id: str, msg: StartGame) -> None:
    if load.overloaded or registry.running_rounds() >= MAX_RUNNING_ROUNDS:
        # One more would slow down everybody who is already playing.
        raise GameRoomError(
            code="SERVER_BUSY",
            message="Gerade laufen zu viele Runden. Versuch es in ein paar Minuten nochmal.",
        )
    room.start(requesting_player_id=player_id, demo=msg.payload.demo)
    room.lobby_dirty = False
    for session in manager.sessions_in_room(room.code):
        manager.send(session.ws, _private_role_frame(room, session.player_id))
    # Immediate public state so clients switch to the game view.
    _broadcast_state(room)


def _handle_input(room: GameRoom, player_id: str, msg: PlayerInput) -> None:
    p = msg.payload
    held = InputState(up=p.up, down=p.down, left=p.left, right=p.right)
    room.apply_input(player_id, held, p.seq)


def _handle_mini_game_input(room: GameRoom, player_id: str, msg: MiniGameInput) -> None:
    room.apply_mini_game_input(player_id, msg.payload.action, msg.payload.params)


def _handle_select_map(room: GameRoom, player_id: str, msg: SelectMap) -> None:
    room.set_map(
        requesting_player_id=player_id, map_id=msg.payload.map_id, registry=get_map_registry()
    )
    _broadcast_lobby(room)


def _handle_set_preferred_role(room: GameRoom, player_id: str, msg: SetPreferredRole) -> None:
    """Tier 3.5: lobby preference, respected when the next round starts."""
    changed = room.set_preferred_role(player_id, msg.payload.role)
    if changed and room.phase is Phase.LOBBY:
        _broadcast_lobby(room)


def _handle_add_bot(room: GameRoom, player_id: str, msg: AddBot) -> None:
    """Tier 3.9.2: host adds an AI-NPC to the lobby. BotManager enforces the
    phase; after start bots are regular Player rows tied into the tick loop."""
    _require_host(room, player_id, "Nur der Host kann Bots hinzufügen.")
    if len(room._bots.bot_ids()) >= MAX_BOTS_PER_ROOM:
        raise GameRoomError(
            code="TOO_MANY_BOTS", message=f"Mehr als {MAX_BOTS_PER_ROOM} Bots passen nicht rein."
        )
    name = clean_text(msg.payload.name or "")[:MAX_NAME_LENGTH].strip()
    room._bots.add_bot(name=name or None)
    _broadcast_lobby(room)


def _handle_remove_bot(room: GameRoom, player_id: str, msg: RemoveBot) -> None:
    """Silently no-op for unknown bot ids so a stale UI click after another
    host already kicked the same bot doesn't error-toast every viewer."""
    _require_host(room, player_id, "Nur der Host kann Bots entfernen.")
    if room.phase is not Phase.LOBBY:
        raise GameRoomError(code="WRONG_PHASE", message="Bots gehen nur in der Lobby raus.")
    if not room._bots.is_bot(msg.payload.bot_id):
        return
    room._bots.remove_bot(msg.payload.bot_id)
    _broadcast_lobby(room)


def _handle_return_to_lobby(room: GameRoom, player_id: str, msg: ReturnToLobby) -> None:
    _require_host(room, player_id, "Nur der Host kann zurück in die Lobby.")
    if room.phase is not Phase.ENDED:
        raise GameRoomError(code="WRONG_PHASE", message="Das geht erst nach dem Rundenende.")
    room.reset_for_new_round()
    _show_lobby_again(room)


def _handle_abort_round(room: GameRoom, player_id: str, msg: AbortRound) -> None:
    """Host aborts a running round. Straight back to the lobby without an
    endscreen: revealing the roles would be out of place here."""
    _require_host(room, player_id, "Nur der Host kann die Runde abbrechen.")
    if room.phase not in RUNNING_PHASES:
        raise GameRoomError(code="WRONG_PHASE", message="Gerade läuft keine Runde.")
    room.reset_for_new_round()
    _show_lobby_again(room)


_LOBBY_ACTIONS = (
    JoinRoom,
    Rejoin,
    LeaveRoom,
    StartGame,
    SelectMap,
    SetPreferredRole,
    AddBot,
    RemoveBot,
    ReturnToLobby,
    AbortRound,
)

_HANDLERS: dict[type, Callable[[GameRoom, str, Any], object]] = {
    StartGame: _handle_start,
    PlayerInput: _handle_input,
    TaskHoldStart: lambda room, pid, m: room.apply_task_hold_start(pid, m.payload.task_id),
    TaskHoldStop: lambda room, pid, m: room.apply_task_hold_stop(pid, m.payload.task_id),
    TriggerSabotage: lambda room, pid, m: room.apply_sabotage(pid, m.payload.sabotage_id),
    RepairSabotage: lambda room, pid, m: room.repair_sabotage(pid, m.payload.sabotage_id),
    UseVent: lambda room, pid, m: room.use_vent(pid, m.payload.target_vent_id),
    UseAbility: lambda room, pid, m: room.apply_use_ability(pid),
    MiniGameInput: _handle_mini_game_input,
    CallEmergencyMeeting: lambda room, pid, m: room.call_emergency_meeting(pid),
    CastVote: lambda room, pid, m: room.cast_vote(pid, m.payload.target_player_id),
    SkipVote: lambda room, pid, m: room.skip_vote(pid),
    TriggerTakedown: lambda room, pid, m: room.apply_takedown(pid, m.payload.target_player_id),
    ReportBody: lambda room, pid, m: room.apply_report_body(pid, m.payload.body_id),
    SendChat: lambda room, pid, m: room.post_chat(pid, m.payload.text),
    SendEmote: lambda room, pid, m: room.send_emote(pid, m.payload.emote),
    SelectMap: _handle_select_map,
    SetPreferredRole: _handle_set_preferred_role,
    AddBot: _handle_add_bot,
    RemoveBot: _handle_remove_bot,
    ReturnToLobby: _handle_return_to_lobby,
    AbortRound: _handle_abort_round,
}


# Static frontend.
# Mount assets under /static (NOT /) so the mount never catches WebSocket
# scopes, otherwise a stray ws:// to anything other than /ws would crash
# StaticFiles with AssertionError. The root path is served explicitly below.
_static_dir = Path(__file__).parent.parent / "static"
_images_dir = Path(__file__).parent.parent / "images"
_sounds_dir = Path(__file__).parent.parent / "sounds"
# 3D meshes live under godot-3d/assets/. The Map-Editor's 3D-Preview-Pane
# consumes the same .glb/.gltf files the Godot client uses, so editor and
# game stay visually in lock-step. Mount as /assets/3d/.
_godot_3d_assets_dir = Path(__file__).parent.parent / "godot-3d" / "assets"
# Godot web export (gitignored, ~37 MB WASM). Built by
# scripts/godot-web-export.sh.
_godot_export_dir = Path(__file__).parent.parent / "godot-3d" / "exports"
if _images_dir.exists():
    app.mount("/images", StaticFiles(directory=_images_dir), name="images")
if _sounds_dir.exists():
    app.mount("/sounds", StaticFiles(directory=_sounds_dir), name="sounds")
if _godot_3d_assets_dir.exists():
    app.mount("/assets/3d", StaticFiles(directory=_godot_3d_assets_dir), name="godot_3d_assets")
if (_godot_export_dir / "index.html").exists():
    app.mount(
        "/godot",
        PrecompressedStaticFiles(
            directory=_godot_export_dir, html=True, headers=REVALIDATE | CROSS_ORIGIN_ISOLATION
        ),
        name="godot_web",
    )
else:
    log.warning("no Godot web export in %s, /godot/ redirects to /play", _godot_export_dir)

    @app.get("/godot")
    @app.get("/godot/")
    async def godot_missing(request: Request) -> RedirectResponse:
        query = f"?{request.url.query}" if request.url.query else ""
        return RedirectResponse(f"/play{query}")


app.mount(
    "/static", PrecompressedStaticFiles(directory=_static_dir, headers=REVALIDATE), name="static"
)


@app.get("/healthz")
async def healthz() -> dict[str, object]:
    """``tickMs`` of the 50 ms budget are used per tick, ``tickLagMs`` is how much
    later than planned ticks come. Both averaged over about two seconds."""
    return {
        "status": "ok",
        "rooms": len(registry.active_rooms()),
        "runningRounds": registry.running_rounds(),
        "tickMs": round(load.busy_seconds * 1000, 1),
        "tickLagMs": round(load.lag_seconds * 1000, 1),
        "acceptsRounds": not load.overloaded and registry.running_rounds() < MAX_RUNNING_ROUNDS,
    }


@app.get("/api/rooms/new")
async def api_new_room() -> dict[str, str]:
    """A free code for an invite link. Nothing is reserved, the room comes into
    being with the first join."""
    return {"roomCode": generate_unique(registry.known_codes())}


@app.get("/")
async def root_index() -> FileResponse:
    return FileResponse(_static_dir / "landing.html")


@app.get("/play")
async def play_page() -> FileResponse:
    return FileResponse(_static_dir / "index.html")


@app.get("/editor")
async def editor_page() -> FileResponse:
    """Serve the standalone map-editor page.

    The editor is a pure client-side tool - it only consumes/produces JSON
    files conforming to ``docs/maps.md``. No editor-specific server state.
    """
    return FileResponse(_static_dir / "editor" / "editor.html")


@app.get("/spielprinzip")
async def spielprinzip_page() -> FileResponse:
    """Serve the long-form game-overview subpage with screenshots, role
    matrix, sabotage-object map and design philosophy."""
    return FileResponse(_static_dir / "spielprinzip.html")


# --- Map storage HTTP API --------------------------------------------------
#
# The /editor can save maps directly into the live registry so a host can pick
# a freshly edited map without a redeploy. There is no login, so writing is off
# unless MCM_EDITOR_SAVE=1 is set (local design sessions). The save is
# **ephemeral** on a container anyway: designers download the JSON and commit.


@app.get("/api/maps")
async def api_list_maps() -> dict[str, list[dict[str, str]]]:
    """List all available maps as ``{id, name}`` records, sorted by id."""
    return {"maps": _available_maps_payload()}


@app.get("/api/kinds")
async def api_list_kinds() -> dict[str, object]:
    """Return the full ``maps/kinds.json`` registry (incl. ``_meta``).

    Single source of truth for MapObject kinds - Editor, browser-renderer,
    and Godot all read this. Server-side, it backs the ``MapObject.kind``
    Pydantic-validator that rejects unknown kinds at load-time.

    Raw passthrough: consumers pick the fields they need (``browser_2d``
    for the browser, ``godot_asset`` for Godot, ``default_size`` +
    ``blocks_movement`` for the editor palette). Keeps this endpoint a
    thin pass-through so future schema additions don't require server
    changes.
    """
    return get_kinds_registry()


@app.get("/api/metrics")
def api_metrics(since: str | None = None) -> dict[str, object]:
    """Aggregate per-round balancing metrics (Tier 3.7.6 JSONL export).

    Reads every ``<YYYY-MM-DD>.jsonl`` file under ``MCM_METRICS_DIR`` and
    returns win-rates, mean durations, task counts per role, sabotage
    totals etc. Pass ``?since=YYYY-MM-DD`` to limit the window.

    Returns ``metricsAvailable=False`` when ``MCM_METRICS_DIR`` is unset
    on the deploy - the endpoint stays well-shaped so the caller doesn't
    need to special-case that.
    """
    since_date = None
    if since:
        from datetime import date

        try:
            since_date = date.fromisoformat(since)
        except ValueError as exc:
            raise HTTPException(status_code=400, detail="since must be YYYY-MM-DD") from exc
    return cached_metrics(since_date)


@app.get("/api/maps/{map_id}")
async def api_get_map(map_id: str) -> dict[str, object]:
    """Return the full JSON content of one map for the editor to load."""
    if not is_valid_map_id(map_id):
        raise HTTPException(status_code=400, detail="invalid map id")
    reg = get_map_registry()
    if map_id not in reg:
        raise HTTPException(status_code=404, detail="map not found")
    return reg[map_id].model_dump(by_alias=True)


@app.put("/api/maps/{map_id}")
async def api_save_map(map_id: str, request: Request) -> dict[str, object]:
    """Validate and persist a map JSON. Reloads the registry so the next
    room creation can select it. Returns the parsed map for confirmation.
    """
    # Checked before touching the body, so nobody can make us buffer one.
    if os.environ.get(EDITOR_SAVE_ENV) != "1":
        raise HTTPException(
            status_code=403,
            detail="Speichern ist auf diesem Server abgeschaltet. "
            "Lade die Map als JSON herunter und committe sie ins Repo.",
        )
    if not is_valid_map_id(map_id):
        raise HTTPException(
            status_code=400,
            detail="invalid map id (must match [a-z0-9][a-z0-9_-]{0,39})",
        )
    try:
        payload = await request.json()
    except ValueError as exc:
        raise HTTPException(status_code=400, detail="invalid JSON") from exc
    try:
        parsed = save_map(map_id, payload)
    except ValidationError as exc:
        raise HTTPException(status_code=422, detail=exc.errors(include_context=False)) from exc
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    return {
        "id": map_id,
        "name": parsed.name,
        "rooms": len(parsed.rooms),
        "doors": len(parsed.doors),
        "mapObjects": len(parsed.map_objects),
    }
