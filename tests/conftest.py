"""Shared pytest helpers."""

import random
from dataclasses import replace

import pytest

from app import main
from app.game.game_map import get_map_registry
from app.game.game_room import GameRoom
from app.game.models import Player
from app.game.sabotages import sabotage_by_id

STATE_FRAMES = {"game_state", "private_state"}
"""Frame types that arrive on every tick, for tests waiting for another one."""


@pytest.fixture(autouse=True)
def _lobby_frames_at_once(monkeypatch):
    """Most tests run without the tick loop that sends a delayed lobby_state."""
    monkeypatch.setattr(main, "LOBBY_FRAME_INTERVAL", 0.0)


def make_task_hold_e(room: GameRoom, task_id: str) -> None:
    """Strip the ``mini_game`` field from a task's runtime definition so
    hold-E mechanics tests still work after Tier 3.7 wired every task to
    a mini-game plugin. Mutates the in-room TaskRuntime - the global
    TASK_DEFINITIONS list is unchanged. Call after ``room.start()``."""
    task = room.tasks.get(task_id)
    if task is None:
        return
    if task.definition.mini_game is None:
        return
    task.definition = replace(task.definition, mini_game=None)


def snap_to_object_for_sabotage(room: GameRoom, player_id: str, sabotage_id: str) -> None:
    """Tier 2.7 rework: position the player on the first task anchor whose
    object_type matches one of the sabotage's allowed trigger types. No-op for
    maps without typed anchors (legacy "from anywhere" path stays open).

    Tests that need apply_sabotage to succeed should call this on the chaos
    player; tests that intentionally exercise the proximity gate should NOT
    call it and assert ``NOT_NEAR_OBJECT`` instead.
    """
    sab = sabotage_by_id(sabotage_id)
    allowed = set(sab.trigger_object_types)
    if not allowed:
        return
    for anchor in room.map.task_anchors:
        if anchor.object_type and anchor.object_type in allowed:
            player = room.players[player_id]
            player.x = anchor.x
            player.y = anchor.y
            return


def snap_to_any_object(room: GameRoom, player_id: str) -> None:
    """Position the player on the first typed task anchor (any object_type).
    Useful when the test triggers many sabotages and just wants to satisfy
    *some* proximity check without caring which one."""
    for anchor in room.map.task_anchors:
        if anchor.object_type:
            player = room.players[player_id]
            player.x = anchor.x
            player.y = anchor.y
            return


def ready_takedowns(room: GameRoom) -> None:
    """Skip the round-start cooldown so a test can take somebody down at once."""
    for chaos_id in room.takedown_cooldowns:
        room.takedown_cooldowns[chaos_id] = 0.0


def started_room(player_count: int = 6, *, seed: int = 0, map_id: str | None = None) -> GameRoom:
    """A running round with the start cooldowns already gone."""
    room = GameRoom(code="TEST")
    host = room.add_player("p0")
    for i in range(1, player_count):
        room.add_player(f"p{i}")
    if map_id is not None:
        room.set_map(host.id, map_id, get_map_registry())
    room.start(requesting_player_id=host.id, rng=random.Random(seed), demo=player_count < 4)
    ready_takedowns(room)
    for sabotage in room.sabotages.values():
        sabotage.cooldown_remaining = 0.0
    return room


def team(room: GameRoom, name: str) -> list[Player]:
    return [p for p in room.players.values() if p.team == name]


def war_room_spot(room: GameRoom) -> tuple[float, float]:
    """A free point in the war room, whatever map the room plays."""
    return room.layout.meeting_positions(1)[0]


def place(player: Player, spot: tuple[float, float]) -> None:
    player.x, player.y = spot


def classic_map() -> dict:
    """Constructor arguments for a room on the small six-room office. Tests with
    hard-coded coordinates use it, whatever map the server starts with:
    ``GameRoom(code="X", **classic_map())``."""
    return {"game_map": get_map_registry()["default"], "map_id": "default"}
