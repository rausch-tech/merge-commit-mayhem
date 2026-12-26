"""State and limits over the real websocket path.

The unit tests look at ``public_state_for``. These here look at what a client
receives, because fields once got lost between the two for months.
"""

import json

import pytest
from fastapi.testclient import TestClient

from app import main
from app.game.game_room import GameRoom
from app.game.models import Phase
from app.main import app, registry
from app.protocol import GameStateMsg
from tests.conftest import STATE_FRAMES, place, ready_takedowns, team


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


def _next(ws, type_: str, predicate=lambda p: True) -> dict:
    for _ in range(600):
        msg = ws.receive_json()
        if msg["type"] == type_ and predicate(msg["payload"]):
            return msg["payload"]
    raise AssertionError(f"no matching {type_}")


def _error(ws) -> str:
    for _ in range(600):
        msg = ws.receive_json()
        if msg["type"] == "error":
            return msg["payload"]["code"]
        assert msg["type"] in STATE_FRAMES | {"lobby_state", "private_role", "room_joined"}
    raise AssertionError("no error")


def _join(ws, code: str, name: str) -> str:
    _send(ws, "join_room", roomCode=code, playerName=name)
    return _next(ws, "room_joined")["playerId"]


def _start(ws, code: str, fillers: int = 5) -> GameRoom:
    room = registry.get(code)
    for i in range(fillers):
        room.add_player(f"filler{i}")
    _send(ws, "start_game")
    _next(ws, "private_role")
    return room


# --- completeness ------------------------------------------------------------


def _state_keys(phase: Phase) -> set[str]:
    room = GameRoom(code="KEYS")
    player = room.add_player("a")
    room.phase = phase
    return set(room.public_state_for(player.id))


@pytest.mark.parametrize("phase", list(Phase))
def test_model_declares_every_state_key(phase):
    declared = {GameStateMsg.model_config["alias_generator"](n) for n in GameStateMsg.model_fields}
    assert _state_keys(phase) == declared


def test_every_state_key_arrives_with_its_value(client):
    with client.websocket_connect("/ws") as ws:
        player_id = _join(ws, "WIRE", "Ada")
        room = _start(ws, "WIRE")
        room.lights_off = True
        room.comms_down = True
        room.meltdown.start()
        got = _next(ws, "game_state", lambda p: p.get("lightsOff") and p["meltdown"])
        GameStateMsg.model_validate(got)
        want = json.loads(json.dumps(room.public_state_for(player_id)))
        assert set(got) == set(want)
        for key in ("lightsOff", "commsDown", "sabotagePanels", "vents", "roster"):
            assert got[key] == want[key], key
        assert got["sabotagePanels"] and got["vents"] and len(got["roster"]) == 6
        assert set(got["meltdown"]) == set(want["meltdown"])
        assert {"busy", "emote"} <= set(got["players"][0])
        assert set(got["tasks"][0]) == set(want["tasks"][0])


def test_unknown_key_is_passed_through_instead_of_dropped(client, monkeypatch):
    original = GameRoom._public_state_base
    monkeypatch.setattr(
        GameRoom, "_public_state_base", lambda self: {**original(self), "brandNew": 42}
    )
    with client.websocket_connect("/ws") as ws:
        _join(ws, "NEWK", "Ada")
        _start(ws, "NEWK")
        assert _next(ws, "game_state")["brandNew"] == 42


def test_final_summary_arrives_after_the_round(client):
    with client.websocket_connect("/ws") as ws:
        _join(ws, "FINA", "Ada")
        _start(ws, "FINA").release_progress = 100
        state = _next(ws, "game_state", lambda p: p["phase"] == "ended")
        assert state["finalSummary"]["winner"] == "release_team"
        assert state["finalSummary"]["postmortem"]


# --- private state and leaks ----------------------------------------------------


def test_private_state_goes_to_everyone_but_only_their_own(client):
    with client.websocket_connect("/ws") as ws_a, client.websocket_connect("/ws") as ws_b:
        a, b = _join(ws_a, "PRIV", "Ada"), _join(ws_b, "PRIV", "Bea")
        room = _start(ws_a, "PRIV", fillers=4)
        room.players[a].coffee_energy = 42.0
        room.players[b].coffee_energy = 77.0
        # Coffee drains a little on every tick, so compare with some slack.
        for ws, own in ((ws_a, 42.0), (ws_b, 77.0)):
            mine = _next(ws, "private_state", lambda p, own=own: abs(p["coffeeEnergy"] - own) < 5)
            assert mine["visionRadius"] > 0
            assert mine["inLava"] is False
            for _ in range(10):
                assert abs(_next(ws, "private_state")["coffeeEnergy"] - own) < 5


def test_takedown_stays_secret_on_the_wire(client):
    with client.websocket_connect("/ws") as ws:
        me = _join(ws, "SECR", "Ada")
        room = _start(ws, "SECR", fillers=7)
        killer = next(p for p in team(room, "chaos_agents") if p.id != me)
        victim = next(p for p in team(room, "release_team") if p.id != me)
        place(room.players[me], (3000.0, 2800.0))
        place(killer, (1000.0, 1000.0))
        place(victim, (1000.0, 1020.0))
        ready_takedowns(room)
        room.apply_takedown(killer.id, victim.id)
        room.release_progress = 7  # marks the first snapshot after the kill
        state = _next(ws, "game_state", lambda p: p["releaseProgress"] == 7)
        assert state["bodies"] == []
        assert all(r["isAlive"] for r in state["roster"])
        assert victim.id not in {p["id"] for p in state["players"]}
        assert not any(victim.name in e["message"] for e in state["events"])


# --- chat and emotes -------------------------------------------------------------


def test_chat_and_emote_over_the_wire(client):
    with client.websocket_connect("/ws") as ws_a, client.websocket_connect("/ws") as ws_b:
        a = _join(ws_a, "TALK", "Ada")
        _join(ws_b, "TALK", "Bea")
        _send(ws_a, "send_chat", text="  Moin  ")
        for ws in (ws_a, ws_b):
            msg = _next(ws, "chat_message")
            assert msg["text"] == "Moin"
            assert (msg["playerId"], msg["name"]) == (a, "Ada")
            assert set(msg) == {"seq", "playerId", "name", "color", "text", "isGhost", "isBot"}
        _send(ws_a, "send_chat", text="nochmal")
        assert _error(ws_a) == "CHAT_RATE_LIMIT"
        _start(ws_a, "TALK", fillers=4)
        _send(ws_a, "send_emote", emote="coffee")
        _next(ws_a, "game_state", lambda p: any(x["emote"] == "coffee" for x in p["players"]))
        registry.get("TALK").social._last_chat_at.clear()
        _send(ws_a, "send_chat", text="psst")
        assert _error(ws_a) == "CHAT_NOT_ALLOWED"


# --- http ------------------------------------------------------------------------


def test_healthz_and_new_room_code(client):
    health = client.get("/healthz").json()
    assert (health["status"], health["rooms"], health["runningRounds"]) == ("ok", 0, 0)
    assert health["acceptsRounds"] is True and health["tickMs"] >= 0 and health["tickLagMs"] >= 0
    code = client.get("/api/rooms/new").json()["roomCode"]
    assert len(code) == 4 and code.isalnum()
    assert registry.get(code) is None
    registry.get_or_create(code)
    assert client.get("/healthz").json()["rooms"] == 1


# --- limits ----------------------------------------------------------------------


def test_server_full(client, monkeypatch):
    monkeypatch.setattr(main, "MAX_ROOMS", 1)
    with client.websocket_connect("/ws") as ws_a, client.websocket_connect("/ws") as ws_b:
        _join(ws_a, "ONE", "Ada")
        _send(ws_b, "join_room", roomCode="TWO", playerName="Bea")
        assert _error(ws_b) == "SERVER_FULL"
        _join(ws_b, "ONE", "Bea")


def test_names_and_codes_are_cleaned(client):
    with client.websocket_connect("/ws") as ws:
        for name in ("", "   ", "\u200b\u202e"):
            _send(ws, "join_room", roomCode="NAME", playerName=name)
            assert _error(ws) == "INVALID_NAME"
        for code in ("", "A B", "<script>", "X" * 40):
            _send(ws, "join_room", roomCode=code, playerName="Ada")
            assert _error(ws) == "INVALID_ROOM_CODE"
        assert registry.active_rooms() == []
        player_id = _join(ws, "name", "  Ada\n" + "x" * 100)
        player = registry.get("NAME").players[player_id]
        assert player.name == "Ada " + "x" * 16


def test_garbage_is_answered_and_the_connection_survives(client):
    with client.websocket_connect("/ws") as ws:
        for raw in ("{", "[]", "null", '{"type":"nope","payload":{}}', "[" * 5000):
            ws.send_text(raw)
            assert _error(ws) == "BAD_MESSAGE"
        ws.send_text(json.dumps({"type": "send_chat", "payload": {"text": "x" * 9000}}))
        assert _error(ws) == "MESSAGE_TOO_LARGE"
        ws.send_bytes(b"\x00\x01")
        assert _error(ws) == "MESSAGE_TOO_LARGE"
        _join(ws, "ALIVE", "Ada")


def test_crashing_handler_reports_internal_and_keeps_the_connection(client, monkeypatch):
    def boom(self, player_id, text):
        raise RuntimeError("bug")

    with client.websocket_connect("/ws") as ws:
        _join(ws, "BOOM", "Ada")
        with monkeypatch.context() as m:
            m.setattr(GameRoom, "post_chat", boom)
            _send(ws, "send_chat", text="hi")
            assert _error(ws) == "INTERNAL"
        _send(ws, "send_chat", text="hi")
        assert _next(ws, "chat_message")["text"] == "hi"


def test_no_joining_into_a_running_round(client):
    with client.websocket_connect("/ws") as ws_a, client.websocket_connect("/ws") as ws_b:
        _join(ws_a, "LATE", "Ada")
        room = _start(ws_a, "LATE")
        _send(ws_b, "join_room", roomCode="LATE", playerName="Bea")
        assert _error(ws_b) == "ROUND_RUNNING"
        assert len(room.players) == 6


def test_bot_limit_and_bot_never_becomes_host(client):
    with client.websocket_connect("/ws") as ws_a, client.websocket_connect("/ws") as ws_b:
        _join(ws_a, "BOTS", "Ada")
        for _ in range(main.MAX_BOTS_PER_ROOM):
            _send(ws_a, "add_bot")
        _send(ws_a, "add_bot")
        assert _error(ws_a) == "TOO_MANY_BOTS"
        b = _join(ws_b, "BOTS", "Bea")
        _send(ws_a, "leave_room")
        lobby = _next(ws_b, "lobby_state", lambda p: "Ada" not in {x["name"] for x in p["players"]})
        assert [p["id"] for p in lobby["players"] if p["isHost"]] == [b]


def test_rejoin_replays_the_chat(client):
    with client.websocket_connect("/ws") as ws_b:
        with client.websocket_connect("/ws") as ws_a:
            a = _join(ws_a, "BACK", "Ada")
            _join(ws_b, "BACK", "Bea")
            room = _start(ws_a, "BACK", fillers=4)
            room.phase = Phase.MEETING
            room.meeting_remaining_seconds = 60.0
            _send(ws_b, "send_chat", text="Wo warst du?")
            _next(ws_a, "chat_message")
        _next(
            ws_b,
            "game_state",
            lambda p: any(r["id"] == a and not r["isConnected"] for r in p["roster"]),
        )
        with client.websocket_connect("/ws") as ws_a:
            _send(
                ws_a,
                "rejoin",
                roomCode="BACK",
                playerId=a,
                rejoinToken=room.players[a].rejoin_token,
            )
            assert _next(ws_a, "chat_message")["text"] == "Wo warst du?"
