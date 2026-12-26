"""After a vote the round stands still while the clients show the verdict."""

import json

import pytest
from fastapi.testclient import TestClient

from app.game.balance import VERDICT_SECONDS
from app.game.game_room import GameRoom, GameRoomError
from app.game.models import InputState, Phase
from app.main import app, registry
from tests.bots_scene import DT, brain, centre, make_room, named, put
from tests.conftest import place, ready_takedowns, started_room, team


def _vote(room: GameRoom, target_id: str | None) -> None:
    caller = next(p for p in room.players.values() if p.is_alive)
    room._meeting_ctl.begin_meeting(caller.id, "Test", None, consume_quota=False)
    for p in room.players.values():
        if p.is_alive:
            room.cast_vote(p.id, target_id) if target_id else room.skip_vote(p.id)
    room.tick(DT)


def _pause_over(room: GameRoom) -> None:
    for _ in range(int(VERDICT_SECONDS / DT) + 1):
        room.tick(DT)


def test_the_world_stands_still_during_the_verdict():
    room = started_room(6)
    ready_takedowns(room)
    chaos_id = team(room, "chaos_agents")[0].id
    room.takedown_cooldowns[chaos_id] = 20.0
    room.meltdown.start()
    sabotage = next(iter(room.sabotages.values()))
    sabotage.cooldown_remaining = 30.0
    _vote(room, None)
    assert room.phase is Phase.VERDICT

    mover = team(room, "release_team")[0]
    room.apply_input(mover.id, InputState(right=True))
    clock, lava = room.remaining_seconds, room.meltdown.remaining_seconds
    coffee, spot = mover.coffee_energy, (mover.x, mover.y)
    for _ in range(int(VERDICT_SECONDS / DT) - 2):
        room.tick(DT)
    assert room.phase is Phase.VERDICT
    assert room.remaining_seconds == clock
    assert room.meltdown.remaining_seconds == lava
    assert room.takedown_cooldowns[chaos_id] == 20.0
    assert sabotage.cooldown_remaining == 30.0
    assert mover.coffee_energy == coffee
    assert (mover.x, mover.y) == spot

    _pause_over(room)
    assert room.phase is Phase.PLAYING
    assert room.remaining_seconds < clock
    assert room.meltdown.remaining_seconds < lava
    assert (mover.x, mover.y) != spot  # the key is still held


def test_nobody_acts_during_the_verdict():
    room = started_room(6)
    chaos = team(room, "chaos_agents")[0]
    victim = team(room, "release_team")[0]
    _vote(room, None)
    place(victim, (chaos.x, chaos.y))
    room.takedown_cooldowns = {chaos.id: 0.0}
    for act in (
        lambda: room.apply_takedown(chaos.id, victim.id),
        lambda: room.apply_report_body(victim.id, "x"),
        lambda: room.call_emergency_meeting(victim.id),
        lambda: room.apply_sabotage(chaos.id, "ci_cd_red"),
        lambda: room.repair_sabotage(victim.id, "ci_cd_red"),
        lambda: room.use_vent(chaos.id, "x"),
        lambda: room.apply_use_ability(victim.id),
        lambda: room.apply_task_hold_start(victim.id, "review_pr"),
        lambda: room.cast_vote(victim.id, chaos.id),
        lambda: room.send_emote(victim.id, "coffee"),
    ):
        with pytest.raises(GameRoomError) as exc:
            act()
        assert exc.value.code == "WRONG_PHASE"
    assert victim.is_alive


def test_the_living_never_hear_who_was_just_voted_out():
    room = started_room(6)
    out = team(room, "release_team")[0]
    _vote(room, out.id)
    entry = room.post_chat(out.id, "Der war's!")
    assert entry is not None and entry.is_ghost
    assert entry.recipient_ids == {out.id}
    alive = next(p for p in room.players.values() if p.is_alive)
    with pytest.raises(GameRoomError) as exc:
        room.post_chat(alive.id, "Ups")
    assert exc.value.code == "CHAT_NOT_ALLOWED"


def test_a_vote_that_decides_the_round_ends_it_after_the_verdict():
    room = started_room(5)
    chaos = team(room, "chaos_agents")
    for p in chaos[1:]:
        p.is_alive = False
    _vote(room, chaos[0].id)
    assert room.phase is Phase.VERDICT
    assert room.final_summary is None
    seen = {room.phase}
    while room.phase is Phase.VERDICT:
        room.tick(DT)
        seen.add(room.phase)
    assert room.phase is Phase.ENDED  # without a moment of play in between
    assert seen == {Phase.VERDICT, Phase.ENDED}
    assert room.winner == "release_team"
    assert room.final_summary is not None


def test_host_can_abort_during_the_verdict_and_nothing_is_left():
    room = started_room(6)
    _vote(room, None)
    room.reset_for_new_round()
    assert room.phase is Phase.LOBBY
    assert room.verdict_remaining_seconds == 0


def test_bots_stand_still_and_learn_from_the_verdict():
    """The socket layer clears the result once it is sent, so bots have to look
    at it in the very tick of the count."""
    room = make_room(bots=2, humans=4, chaos=("Mensch2",))
    bot = brain(room)
    bot.memory.attention = 1.0  # no dice
    put(room, "Bot1", centre(room, room.layout.areas[0].id))
    room._meeting_ctl.begin_meeting(named(room, "Mensch1").id, "Test", None, consume_quota=False)
    room.tick(DT)
    assert bot.talk is not None
    target, speaker = named(room, "Mensch2").id, named(room, "Mensch3").id
    bot.talk.accusers[target] = [speaker]
    for p in room.players.values():
        room.cast_vote(p.id, target)
    room.tick(DT)
    assert room.phase is Phase.VERDICT
    room.last_voting_result = None  # sent
    before = {p.id: (p.x, p.y) for p in room.players.values()}
    while room.phase is Phase.VERDICT:
        assert {p.id: (p.x, p.y) for p in room.players.values()} == before
        room.tick(DT)
    assert "good_call" in {e.kind for e in bot.memory.evidence if e.suspect_id == speaker}


# --- over the socket ------------------------------------------------------------------


@pytest.fixture
def ws():
    with TestClient(app) as client, client.websocket_connect("/ws") as socket:
        yield socket
    registry._rooms.clear()


def test_the_client_hears_the_verdict_first_and_the_summary_after_it(ws):
    def send(type_: str, **payload) -> None:
        ws.send_json({"type": type_, "payload": payload})

    def until(type_: str, phase: str | None = None) -> dict:
        for _ in range(900):
            msg = json.loads(ws.receive_text())
            if msg["type"] == type_ and phase in (None, msg["payload"].get("phase")):
                return msg["payload"]
        raise AssertionError(f"no {type_} {phase}")

    send("join_room", roomCode="WARTE", playerName="Ada")
    me = until("room_joined")["playerId"]
    room = registry.get("WARTE")
    for i in range(5):
        room.add_player(f"filler{i}")
    send("start_game")
    until("private_role")
    for p in room.players.values():
        p.team, p.role = "release_team", "developer"
    out = next(p for p in room.players.values() if p.id != me)
    out.team, out.role = "chaos_agents", "vibe_coder"
    room._meeting_ctl.begin_meeting(me, "Test", None, consume_quota=False)
    for p in room.players.values():
        if p.id != me:
            room.cast_vote(p.id, out.id)
    send("cast_vote", targetPlayerId=out.id)

    state = until("game_state", "verdict")
    assert state["meeting"] is None
    assert state["finalSummary"] is None
    result = until("voting_result")
    assert result["removedPlayerId"] == out.id
    assert result["wasChaosAgent"] is True
    assert room.phase is Phase.VERDICT
    room.verdict_remaining_seconds = 0.01
    assert until("game_state", "ended")["finalSummary"]["winner"] == "release_team"
    assert until("game_ended")["winner"] == "release_team"
