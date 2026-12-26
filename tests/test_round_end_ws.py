"""Every way a round can end delivers ``finalSummary`` to a real client."""

import json

import pytest
from fastapi.testclient import TestClient

from app.game.game_room import GameRoom
from app.main import app, registry
from tests.conftest import place, ready_takedowns, team

CODE = "ENDE"


@pytest.fixture(autouse=True)
def _reset_registry():
    yield
    registry._rooms.clear()


@pytest.fixture
def client():
    with TestClient(app) as c:
        yield c


def _send(ws, type_: str, **payload) -> None:
    ws.send_json({"type": type_, "payload": payload})


def _until(ws, type_: str, predicate=lambda p: True) -> dict:
    for _ in range(600):
        msg = json.loads(ws.receive_text())
        if msg["type"] == type_ and predicate(msg["payload"]):
            return msg["payload"]
    raise AssertionError(f"no matching {type_}")


def _start(ws, name: str = "Ada") -> tuple[GameRoom, str, dict]:
    _send(ws, "join_room", roomCode=CODE, playerName=name)
    joined = _until(ws, "room_joined")
    room = registry.get(CODE)
    for i in range(5):
        room.add_player(f"filler{i}")
    _send(ws, "start_game")
    _until(ws, "private_role")
    return room, joined["playerId"], joined


def _make_chaos(room: GameRoom, player_id: str) -> None:
    """The client is the only chaos agent."""
    for p in room.players.values():
        p.team, p.role = "release_team", "developer"
    room.players[player_id].team = "chaos_agents"
    room.players[player_id].role = "vibe_coder"
    room.takedown_cooldowns = {player_id: 0.0}


def _by_clock(room, ws, me):
    room.remaining_seconds = 0.0
    return "chaos_agents"


def _by_release(room, ws, me):
    room.release_progress = 100
    return "release_team"


def _by_incidents(room, ws, me):
    room.incidents = 100
    return "chaos_agents"


def _by_pipeline(room, ws, me):
    room.pipeline_stability = 0
    return "chaos_agents"


def _by_vote(room, ws, me):
    _make_chaos(room, me)
    chaos_id = me
    caller = team(room, "release_team")[0]
    room._meeting_ctl.begin_meeting(caller.id, "Test", None, consume_quota=False)
    for p in room.players.values():
        if p.id != me:
            room.cast_vote(p.id, chaos_id)
    _send(ws, "skip_vote")
    return "release_team"


def _by_takedown(room, ws, me):
    _make_chaos(room, me)
    release = team(room, "release_team")
    for p in release[2:]:
        p.is_alive = False
    ready_takedowns(room)
    victim = release[0]
    place(victim, (room.players[me].x, room.players[me].y))
    _send(ws, "trigger_takedown", targetPlayerId=victim.id)
    return "chaos_agents"


def _by_meltdown(room, ws, me):
    room.meltdown.start()
    room.meltdown.remaining_seconds = 0.01
    return "chaos_agents"


def _by_leaving(room, ws, me):
    chaos = team(room, "chaos_agents")
    if chaos[0].id == me:
        _make_chaos(room, team(room, "release_team")[0].id)
        chaos = team(room, "chaos_agents")
    room.remove_player(chaos[0].id)
    return "release_team"


@pytest.mark.parametrize(
    "end",
    [
        _by_clock,
        _by_release,
        _by_incidents,
        _by_pipeline,
        _by_vote,
        _by_takedown,
        _by_meltdown,
        _by_leaving,
    ],
)
def test_final_summary_arrives(client, end):
    with client.websocket_connect("/ws") as ws:
        room, me, _ = _start(ws)
        winner = end(room, ws, me)
        present = set(room.players)
        summary = _until(ws, "game_state", lambda p: p["phase"] == "ended")["finalSummary"]
        ended = _until(ws, "game_ended")
    assert summary is not None
    assert summary["winner"] == ended["winner"] == winner
    assert summary["reason"] == ended["reason"]
    assert summary["postmortem"]
    assert {p["playerId"] for p in summary["perPlayer"]} == present
    assert all(p["role"] and p["team"] for p in summary["perPlayer"])


def test_rejoin_on_the_endscreen_gets_summary_and_result(client):
    with client.websocket_connect("/ws") as ws:
        room, _, _ = _start(ws)
        room.add_player("Bob")  # takes the seat of a client that dropped out
        bob = next(p for p in room.players.values() if p.name == "Bob")
        bob.role, bob.team = "developer", "release_team"
        room.mark_disconnected(bob.id)
        room.remaining_seconds = 0.0
        _until(ws, "game_ended")
        with client.websocket_connect("/ws") as ws_b:
            _send(
                ws_b,
                "rejoin",
                roomCode=CODE,
                playerId=bob.id,
                rejoinToken=bob.rejoin_token,
            )
            state = _until(ws_b, "game_state")
            ended = _until(ws_b, "game_ended")
    assert state["finalSummary"]["winner"] == ended["winner"] == "chaos_agents"


def test_abort_goes_to_the_lobby_without_summary(client):
    """An abort reveals nothing: no endscreen, no roles, nothing left over."""
    with client.websocket_connect("/ws") as ws:
        room, _, _ = _start(ws)
        _send(ws, "abort_round")
        for _ in range(600):
            msg = json.loads(ws.receive_text())
            assert msg["type"] != "game_ended"
            if msg["type"] == "game_state":
                assert msg["payload"]["finalSummary"] is None
            if msg["type"] == "lobby_state":
                break
        assert room.final_summary is None
        _send(ws, "start_game")
        assert _until(ws, "game_state")["finalSummary"] is None
