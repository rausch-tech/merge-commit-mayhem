"""Outbound queue: slow clients only hurt themselves."""

import asyncio
import json
import time

import pytest

from app import main, ws
from app.main import _tick_room, manager, registry
from app.ws import ClientTooSlow, Connection
from tests.conftest import started_room


class FakeSocket:
    def __init__(self, blocked: bool = False) -> None:
        self.sent: list[str] = []
        self.gate = asyncio.Event()
        if not blocked:
            self.gate.set()

    async def accept(self) -> None: ...

    async def send_text(self, frame: str) -> None:
        await self.gate.wait()
        self.sent.append(frame)


async def _settle() -> None:
    for _ in range(5):
        await asyncio.sleep(0)


def test_frames_keep_their_order_and_state_is_replaced():
    async def run():
        sock = FakeSocket()
        conn = Connection(sock)
        conn.push("role")
        conn.push("state1", "game_state")
        conn.push("event")
        conn.push("state2", "game_state")
        conn.push("private1", "private_state")
        pump = asyncio.create_task(conn.pump())
        await _settle()
        pump.cancel()
        return sock.sent

    assert asyncio.run(run()) == ["role", "event", "state2", "private1"]


def test_blocked_client_collects_one_snapshot_only():
    async def run():
        sock = FakeSocket(blocked=True)
        conn = Connection(sock)
        pump = asyncio.create_task(conn.pump())
        for i in range(500):
            conn.push(f"state{i}", "game_state")
            await asyncio.sleep(0)
        sock.gate.set()
        await _settle()
        pump.cancel()
        return sock.sent

    sent = asyncio.run(run())
    assert sent[-1] == "state499"
    assert len(sent) <= 2


def test_overflow_and_timeout_end_the_connection(monkeypatch):
    async def overflow():
        conn = Connection(FakeSocket())
        for i in range(ws.MAX_PENDING_FRAMES + 1):
            conn.push(str(i))
        await conn.pump()

    with pytest.raises(ClientTooSlow):
        asyncio.run(overflow())

    monkeypatch.setattr(ws, "SEND_TIMEOUT_SECONDS", 0.02)

    async def stuck():
        conn = Connection(FakeSocket(blocked=True))
        conn.push("x")
        await conn.pump()

    with pytest.raises(TimeoutError):
        asyncio.run(stuck())


def test_dead_client_does_not_stall_the_tick():
    """Two players, one with a socket that never accepts a byte."""

    async def run():
        room = started_room(6)
        registry._rooms[room.code] = room
        dead, alive = FakeSocket(blocked=True), FakeSocket()
        pumps = []
        for sock, player_id in zip((dead, alive), list(room.players)[:2], strict=True):
            conn = await manager.accept(sock)
            manager.register(sock, player_id, room.code)
            pumps.append(asyncio.create_task(conn.pump()))
        started = time.perf_counter()
        for _ in range(40):
            _tick_room(room)
            await _settle()
        elapsed = time.perf_counter() - started
        for sock, pump in zip((dead, alive), pumps, strict=True):
            pump.cancel()
            manager.forget(sock)
            manager.drop(sock)
        return elapsed, dead.sent, alive.sent

    try:
        elapsed, dead_sent, alive_sent = asyncio.run(run())
    finally:
        registry._rooms.clear()
    assert dead_sent == []
    assert sum(json.loads(f)["type"] == "game_state" for f in alive_sent) == 40
    assert elapsed < 2.0


def test_one_broken_room_does_not_stop_the_loop(monkeypatch):
    seen = []

    def tick(room):
        seen.append(room.code)
        if room.code == "BAD":
            raise RuntimeError("boom")

    monkeypatch.setattr(main, "_tick_room", tick)

    async def run():
        for code in ("BAD", "GOOD"):
            registry._rooms[code] = started_room(6)
            registry._rooms[code].code = code
        task = asyncio.create_task(main._tick_loop())
        await asyncio.sleep(0.2)
        task.cancel()

    try:
        asyncio.run(run())
    finally:
        registry._rooms.clear()
    assert seen.count("GOOD") >= 2


def test_room_with_only_bots_is_dropped():
    room = started_room(6)
    registry._rooms[room.code] = room
    try:
        for player in room.players.values():
            player.is_bot = True
        _tick_room(room)
        assert registry.get(room.code) is None
    finally:
        registry._rooms.clear()
