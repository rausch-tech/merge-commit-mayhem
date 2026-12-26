"""Seats that survive a dropped connection, and the limits of a server that
anyone can reach. All of it over the real websocket path."""

import json
import time

import pytest
from fastapi.testclient import TestClient
from starlette.websockets import WebSocketDisconnect

from app import main, ws
from app.game.models import Phase
from app.limits import AddressBook, LoadMeter, TokenBucket, address_key, env_int
from app.main import app, registry


@pytest.fixture(autouse=True)
def _clean(monkeypatch):
    monkeypatch.setattr(main, "load", LoadMeter(main.TICK_DT))
    yield
    registry._rooms.clear()


@pytest.fixture
def client():
    with TestClient(app) as c:
        yield c


def _send(sock, type_: str, **payload) -> None:
    sock.send_json({"type": type_, "payload": payload})


def _next(sock, type_: str, predicate=lambda p: True) -> dict:
    for _ in range(600):
        msg = sock.receive_json()
        if msg["type"] == type_ and predicate(msg["payload"]):
            return msg["payload"]
    raise AssertionError(f"no matching {type_}")


def _join(sock, code: str, name: str) -> dict:
    _send(sock, "join_room", roomCode=code, playerName=name)
    return _next(sock, "room_joined")


def _rejoin(sock, seat: dict) -> dict:
    _send(
        sock,
        "rejoin",
        **{key: seat[key] for key in ("roomCode", "playerId", "rejoinToken")},
    )
    return _next(sock, "room_joined")


def _closed_with(sock) -> int:
    with pytest.raises(WebSocketDisconnect) as closed:
        for _ in range(600):
            sock.receive_json()
    return closed.value.code


def _fill(code: str, count: int = 5) -> None:
    for i in range(count):
        registry.get(code).add_player(f"filler{i}")


# --- seats ---------------------------------------------------------------------


@pytest.mark.parametrize("alone", [True, False])
def test_a_dropped_connection_in_the_lobby_keeps_the_seat(client, alone):
    with client.websocket_connect("/ws") as other:
        if not alone:
            _join(other, "SEAT", "Ada")
        with client.websocket_connect("/ws") as sock:
            seat = _join(sock, "SEAT", "Bea")
        if not alone:
            _next(other, "lobby_state", lambda p: not p["players"][-1]["isConnected"])
        with client.websocket_connect("/ws") as sock:
            assert _rejoin(sock, seat)["playerId"] == seat["playerId"]
            lobby = _next(sock, "lobby_state")
            assert lobby["map"]["rooms"]
            assert all(p["isConnected"] for p in lobby["players"])
            if not alone:
                _next(other, "lobby_state", lambda p: p["players"][-1]["isConnected"])


def test_a_dropped_connection_on_the_endscreen_keeps_the_seat(client):
    with client.websocket_connect("/ws") as host:
        _join(host, "OVER", "Ada")
        with client.websocket_connect("/ws") as sock:
            seat = _join(sock, "OVER", "Bea")
            _fill("OVER")
            _send(host, "start_game")
            _next(sock, "private_role")
            registry.get("OVER").remaining_seconds = 0.0
            _next(sock, "game_ended")
        with client.websocket_connect("/ws") as sock:
            assert _rejoin(sock, seat)["playerId"] == seat["playerId"]
            assert _next(sock, "game_ended")["winner"]


def test_an_abandoned_lobby_seat_ends_after_the_grace_period(client):
    with client.websocket_connect("/ws") as host:
        _join(host, "GONE", "Ada")
        with client.websocket_connect("/ws") as sock:
            seat = _join(sock, "GONE", "Bea")
        _next(host, "lobby_state", lambda p: not p["players"][-1]["isConnected"])
        registry.get("GONE").players[seat["playerId"]].disconnected_at_monotonic -= 60
        _next(host, "lobby_state", lambda p: len(p["players"]) == 1)


def test_no_start_while_somebody_is_offline(client):
    with client.websocket_connect("/ws") as host:
        _join(host, "WAIT", "Ada")
        with client.websocket_connect("/ws") as sock:
            _join(sock, "WAIT", "Bea")
        _next(host, "lobby_state", lambda p: not p["players"][-1]["isConnected"])
        _fill("WAIT")
        _send(host, "start_game")
        error = _next(host, "error")
        assert error["code"] == "PLAYER_OFFLINE" and "Bea" in error["message"]


def test_who_lost_the_session_too_gets_the_name_back(client):
    """A reload of the Godot client forgets the token. The host was alone with
    bots, so nobody else could have become host."""
    with client.websocket_connect("/ws") as sock:
        seat = _join(sock, "NAME", "Ada")
        _send(sock, "add_bot")
        _next(sock, "lobby_state", lambda p: len(p["players"]) == 2)
    with client.websocket_connect("/ws") as sock:
        again = _join(sock, "NAME", "Ada")
        assert again["playerId"] != seat["playerId"] and again["isHost"]
        assert len(registry.get("NAME").players) == 2


@pytest.mark.parametrize("phase", ["lobby", "playing"])
def test_the_right_token_takes_over_a_seat_that_still_looks_connected(client, phase):
    """A change of networks: the server does not know yet that the old socket is
    dead. Its late end must not touch the seat any more."""
    with client.websocket_connect("/ws") as host:
        _join(host, "MOVE", "Ada")
        with client.websocket_connect("/ws") as new:
            with client.websocket_connect("/ws") as old:
                seat = _join(old, "MOVE", "Bea")
                if phase == "playing":
                    _fill("MOVE")
                    _send(host, "start_game")
                    _next(old, "private_role")
                assert _rejoin(new, seat)["playerId"] == seat["playerId"]
                assert _next(old, "error")["code"] == "SEAT_TAKEN_OVER"
                assert _closed_with(old) == ws.CLOSE_SEAT_TAKEN_OVER
            time.sleep(0.1)
            player = registry.get("MOVE").players[seat["playerId"]]
            assert player.is_connected
            if phase == "playing":
                _send(new, "player_input", up=True, down=False, left=False, right=False)
                _next(new, "game_state")
                assert player.input_state.up


def test_rejoin_on_the_same_socket_keeps_the_seat(client):
    with client.websocket_connect("/ws") as sock:
        seat = _join(sock, "SAME", "Ada")
        assert _rejoin(sock, seat)["playerId"] == seat["playerId"]
        _send(sock, "send_chat", text="noch da")
        assert _next(sock, "chat_message")["text"] == "noch da"


# --- a join that fails --------------------------------------------------------------


def test_a_refused_join_leaves_the_player_where_they_are(client, monkeypatch):
    with client.websocket_connect("/ws") as a, client.websocket_connect("/ws") as b:
        _join(b, "THERE", "Ada")
        seat = _join(a, "HERE", "Ada")
        here = registry.get("HERE")

        def refused(code: str, room: str) -> None:
            _send(a, "join_room", roomCode=room, playerName="Ada")
            assert _next(a, "error")["code"] == code
            assert seat["playerId"] in here.players and registry.get("HERE") is here

        refused("NAME_TAKEN", "THERE")
        monkeypatch.setattr(main, "MAX_ROOMS", 2)
        refused("SERVER_FULL", "THIRD")
        _fill("THERE", 11)
        refused("ROOM_FULL", "THERE")
        registry.get("THERE").phase = Phase.PLAYING
        refused("ROUND_RUNNING", "THERE")
        registry.get("THERE").phase = Phase.LOBBY


def test_joining_the_own_room_again_keeps_seat_and_room(client):
    with client.websocket_connect("/ws") as sock:
        seat = _join(sock, "MINE", "Ada")
        room = registry.get("MINE")
        assert _join(sock, "mine", "Ada")["playerId"] == seat["playerId"]
        assert _join(sock, "MINE", "Bea")["playerId"] == seat["playerId"]
        assert registry.get("MINE") is room
        assert [p.name for p in room.players.values()] == ["Bea"]


# --- lobby traffic -------------------------------------------------------------------


def test_many_wishes_make_few_and_small_lobby_frames(client, monkeypatch):
    monkeypatch.setattr(main, "LOBBY_FRAME_INTERVAL", 0.2)
    monkeypatch.setattr(main, "LOBBY_MAP_REPEAT_SECONDS", 0.0)
    built = []
    build = main._lobby_state_frame
    monkeypatch.setattr(
        main, "_lobby_state_frame", lambda room, **kw: built.append(kw) or build(room, **kw)
    )
    with client.websocket_connect("/ws") as a, client.websocket_connect("/ws") as b:
        _join(a, "WISH", "Ada")
        _join(b, "WISH", "Bea")
        time.sleep(0.5)
        built.clear()
        for i in range(12):
            _send(a, "set_preferred_role", role=("qa_lead", "scrum_master")[i % 2])
        _next(b, "lobby_state", lambda p: p["players"][0]["preferredRole"] == "scrum_master")
        assert 1 <= len(built) <= 3
        time.sleep(0.3)
        built.clear()
        for _ in range(3):
            _send(a, "set_preferred_role", role="scrum_master")
        _send(a, "send_chat", text="fertig")
        _next(b, "chat_message")
        assert built == []


def test_the_map_travels_once_and_again_when_it_changes(client, monkeypatch):
    monkeypatch.setattr(main, "LOBBY_MAP_REPEAT_SECONDS", 0.0)
    with client.websocket_connect("/ws") as sock:
        assert _join(sock, "MAPS", "Ada")["map"]["rooms"]
        session = main.manager.sessions_in_room("MAPS")[0]
        time.sleep(0.05)
        _send(sock, "add_bot")
        assert "map" not in _next(sock, "lobby_state", lambda p: len(p["players"]) == 2)
        monkeypatch.setattr(main, "LOBBY_MAP_REPEAT_SECONDS", 5.0)
        _send(sock, "select_map", mapId="small")
        lobby = _next(sock, "lobby_state", lambda p: p["selectedMapId"] == "small")
        assert lobby["map"]["name"] == registry.get("MAPS").map.name
        assert session.lobby_map is registry.get("MAPS").map
        session.lobby_map_at -= 60
        _send(sock, "add_bot")
        assert "map" not in _next(sock, "lobby_state", lambda p: len(p["players"]) == 3)
        _fill("MAPS")
        _send(sock, "start_game")
        _next(sock, "private_role")
        _send(sock, "abort_round")
        assert _next(sock, "lobby_state")["map"]["rooms"]


# --- limits --------------------------------------------------------------------------


def test_sockets_per_address(client, monkeypatch):
    monkeypatch.setattr(main, "MAX_SOCKETS_PER_ADDRESS", 1)
    with client.websocket_connect("/ws") as first:
        with client.websocket_connect("/ws") as second:
            assert _next(second, "error")["code"] == "TOO_MANY_CONNECTIONS"
            assert _closed_with(second) == ws.CLOSE_TOO_MANY
        _join(first, "ONLY", "Ada")
    time.sleep(0.1)
    assert main.addresses._by_key == {}


def test_rooms_per_address(client, monkeypatch):
    monkeypatch.setattr(main, "MAX_ROOMS_PER_ADDRESS", 1)
    with client.websocket_connect("/ws") as a, client.websocket_connect("/ws") as b:
        _join(a, "ONE", "Ada")
        _send(b, "join_room", roomCode="TWO", playerName="Bea")
        assert _next(b, "error")["code"] == "TOO_MANY_ROOMS"
        _join(b, "ONE", "Bea")


def test_idle_rooms_and_unused_sockets_are_closed(client, monkeypatch):
    with client.websocket_connect("/ws") as sock:
        _join(sock, "IDLE", "Ada")
        registry.get("IDLE").last_action_at -= main.IDLE_ROOM_SECONDS + 1
        assert _next(sock, "error")["code"] == "ROOM_CLOSED"
        assert _closed_with(sock) == ws.CLOSE_ROOM_CLOSED
        assert registry.get("IDLE") is None
    monkeypatch.setattr(main, "IDLE_SOCKET_SECONDS", 0.1)
    with client.websocket_connect("/ws") as unused, client.websocket_connect("/ws") as used:
        _join(used, "USED", "Ada")
        assert _closed_with(unused) == ws.CLOSE_IDLE
        _send(used, "send_chat", text="hi")
        assert _next(used, "chat_message")["text"] == "hi"


@pytest.mark.parametrize("reason", ["cap", "load"])
def test_no_new_round_on_a_busy_server(client, monkeypatch, reason):
    with client.websocket_connect("/ws") as sock:
        _join(sock, "BUSY", "Ada")
        _fill("BUSY")
        with monkeypatch.context() as m:
            if reason == "cap":
                m.setattr(main, "MAX_RUNNING_ROUNDS", 0)
            else:
                m.setattr(LoadMeter, "overloaded", True)
            _send(sock, "start_game")
            assert _next(sock, "error")["code"] == "SERVER_BUSY"
            assert client.get("/healthz").json()["acceptsRounds"] is False
        _send(sock, "start_game")
        _next(sock, "private_role")
        assert client.get("/healthz").json()["runningRounds"] == 1


def test_token_bucket_and_load_meter(monkeypatch):
    clock = [100.0]
    monkeypatch.setattr(time, "monotonic", lambda: clock[0])
    bucket = TokenBucket(rate=5.0, burst=2.0)
    assert [bucket.take() for _ in range(4)] == pytest.approx([0.0, 0.0, 0.2, 0.4])
    clock[0] += 10
    assert bucket.take() == 0.0

    meter = LoadMeter(0.05)
    meter.record(busy=0.3, interval=0.3)  # one hiccup
    assert not meter.overloaded
    for _ in range(100):
        meter.record(busy=0.045, interval=0.06)
    assert meter.overloaded
    assert meter.lag_seconds == pytest.approx(0.01, abs=0.005)


def test_addresses(monkeypatch):
    assert address_key("2001:db8:1:2:3::4") == address_key("2001:db8:1:2:ffff::1")
    assert address_key("2001:db8:1:2::1") != address_key("2001:db8:1:3::1")
    assert address_key("::ffff:192.0.2.7") == address_key("192.0.2.7") == "192.0.2.7"
    assert address_key(None) == "unknown"
    book = AddressBook()
    one, two = book.enter("192.0.2.7"), book.enter("192.0.2.7")
    assert one is two and one.sockets == 2
    book.leave(one)
    book.leave(two)
    assert book._by_key == {}
    for raw, expected in (("", 7), ("12", 12), ("0", 7), ("viele", 7)):
        monkeypatch.setenv("MCM_TEST_LIMIT", raw)
        assert env_int("MCM_TEST_LIMIT", 7) == expected


def test_end_of_a_round_says_its_number_and_counts_right(client):
    with client.websocket_connect("/ws") as sock:
        _join(sock, "AGAIN", "Ada")
        _fill("AGAIN")
        for number in (1, 2):
            _send(sock, "start_game")
            _next(sock, "private_role")
            room = registry.get("AGAIN")
            player_id = next(iter(room.players))
            room.completed_tasks_by_player[player_id] = number
            room.triggered_sabotages_by_player[player_id] = number
            room.remaining_seconds = 0.0
            summary = _next(sock, "game_state", lambda p: p["finalSummary"])["finalSummary"]
            assert summary["roundNumber"] == number
            assert f" {number}\n" in summary["postmortem"]
            reasons = json.dumps(summary["awards"], ensure_ascii=False)
            wanted = (
                ("1 Aufgabe ", "1 Sabotage,") if number == 1 else ("2 Aufgaben ", "2 Sabotagen,")
            )
            assert all(w in reasons for w in wanted)
            _send(sock, "return_to_lobby")
            _next(sock, "lobby_state")
