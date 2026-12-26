"""The rejoin token: a seat belongs to whoever got it, not to whoever knows its
public player id."""

import json

import pytest
from fastapi.testclient import TestClient

from app.game.runtime import GameRoomError
from app.main import app, registry
from tests.conftest import started_room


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


def _until(ws, type_: str) -> tuple[dict, list[str]]:
    """The payload of the next ``type_`` frame and all raw frames up to it."""
    raw = []
    for _ in range(600):
        raw.append(ws.receive_text())
        msg = json.loads(raw[-1])
        if msg["type"] == type_:
            return msg["payload"], raw
    raise AssertionError(f"no {type_}")


def _join(ws, code: str, name: str) -> dict:
    _send(ws, "join_room", roomCode=code, playerName=name)
    return _until(ws, "room_joined")[0]


def _drop_bob_mid_round(client, ws_a) -> dict:
    """Alice stays, Bob joins, the round starts, Bob's socket closes."""
    with client.websocket_connect("/ws") as ws_b:
        bob = _join(ws_b, "TOKEN", "Bob")
        for i in range(4):
            registry.get("TOKEN").add_player(f"filler{i}")
        _send(ws_a, "start_game")
        _until(ws_b, "private_role")
    return bob


def test_every_player_gets_an_own_long_secret(client):
    with client.websocket_connect("/ws") as ws_a, client.websocket_connect("/ws") as ws_b:
        a = _join(ws_a, "TOKEN", "Alice")
        b = _join(ws_b, "TOKEN", "Bob")
    assert len(a["rejoinToken"]) >= 32
    assert a["rejoinToken"] != b["rejoinToken"]


def test_right_token_brings_the_seat_back_and_is_sent_again(client):
    with client.websocket_connect("/ws") as ws_a:
        _join(ws_a, "TOKEN", "Alice")
        bob = _drop_bob_mid_round(client, ws_a)
        with client.websocket_connect("/ws") as ws:
            _send(
                ws,
                "rejoin",
                roomCode="TOKEN",
                playerId=bob["playerId"],
                rejoinToken=bob["rejoinToken"],
            )
            again = _until(ws, "room_joined")[0]
    assert again["playerId"] == bob["playerId"]
    assert again["rejoinToken"] == bob["rejoinToken"]


@pytest.mark.parametrize("extra", [{}, {"rejoinToken": None}, {"rejoinToken": "falsch-ü"}])
def test_missing_or_wrong_token_reads_like_an_unknown_player(client, extra):
    with client.websocket_connect("/ws") as ws_a:
        _join(ws_a, "TOKEN", "Alice")
        bob = _drop_bob_mid_round(client, ws_a)
        with client.websocket_connect("/ws") as ws:
            _send(ws, "rejoin", roomCode="TOKEN", playerId="gibtsnicht", rejoinToken="x")
            unknown = _until(ws, "error")[0]
            _send(ws, "rejoin", roomCode="TOKEN", playerId=bob["playerId"], **extra)
            refused = _until(ws, "error")[0]
        assert not registry.get("TOKEN").players[bob["playerId"]].is_connected
    assert refused == unknown
    assert refused["code"] == "REJOIN_NOT_AVAILABLE"


def test_wrong_token_does_not_tell_that_the_seat_is_taken():
    room = started_room()
    player_id = next(iter(room.players))  # still connected
    errors = []
    for pid in (player_id, "gibtsnicht"):
        with pytest.raises(GameRoomError) as err:
            room.mark_reconnected(pid, "falsch")
        errors.append((err.value.code, err.value.message))
    assert errors[0] == errors[1]


def test_the_token_only_ever_travels_to_its_owner(client):
    with client.websocket_connect("/ws") as ws_a, client.websocket_connect("/ws") as ws_b:
        a = _join(ws_a, "TOKEN", "Alice")
        b = _join(ws_b, "TOKEN", "Bob")
        room = registry.get("TOKEN")
        for i in range(4):
            room.add_player(f"filler{i}")
        _send(ws_a, "start_game")
        heard = _until(ws_b, "game_state")[1]
        room.remaining_seconds = 0.0
        heard += _until(ws_b, "game_ended")[1]
        _send(ws_a, "return_to_lobby")
        heard += _until(ws_b, "lobby_state")[1]
    everything = "".join(heard)
    assert a["rejoinToken"] not in everything
    assert b["rejoinToken"] not in everything
    assert "rejoinToken" not in everything
