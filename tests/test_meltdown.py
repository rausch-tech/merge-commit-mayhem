"""Sabotage ``prod_meltdown``: "Prod ist Lava"."""

import pytest

from app.game.balance import (
    LAVA_COFFEE_DRAIN_PER_SECOND,
    MELTDOWN_COOLDOWN,
    MELTDOWN_DURATION,
    MELTDOWN_FLOOD_INTERVAL,
    MELTDOWN_INITIAL_COOLDOWN,
    MELTDOWN_LATCH_SECONDS,
)
from app.game.game_room import GameRoom, GameRoomError
from app.game.models import Phase
from app.game.roles import ROLE_DEFINITIONS
from tests.conftest import place, started_room, team

DT = 0.05
MELTDOWN = "prod_meltdown"


def _melting(player_count: int = 8):
    room = started_room(player_count)
    chaos = team(room, "chaos_agents")[0]
    place(chaos, room.sabotage_spots(MELTDOWN)[0])
    room.apply_sabotage(chaos.id, MELTDOWN)
    return room, chaos, team(room, "release_team")


def _run(room: GameRoom, seconds: float) -> None:
    for _ in range(round(seconds / DT)):
        room.tick(DT)


def _code(call, *args) -> str:
    with pytest.raises(GameRoomError) as exc:
        call(*args)
    return exc.value.code


def _fix(room, player, index):
    place(player, room.repair_spots(MELTDOWN)[index])
    room.repair_sabotage(player.id, MELTDOWN)


def test_every_chaos_role_has_it():
    chaos_roles = [r for r in ROLE_DEFINITIONS if r.team == "chaos_agents"]
    assert len(chaos_roles) == 3
    assert all(MELTDOWN in r.available_sabotages for r in chaos_roles)


def test_locked_at_round_start():
    room = GameRoom(code="LOCK")
    host = room.add_player("solo")
    room.start(host.id, demo=True)
    place(host, room.sabotage_spots(MELTDOWN)[0])
    assert room.sabotages[MELTDOWN].cooldown_remaining == MELTDOWN_INITIAL_COOLDOWN
    assert _code(room.apply_sabotage, host.id, MELTDOWN) == "SABOTAGE_ON_COOLDOWN"


def test_countdown_ends_the_round_for_chaos():
    room, *_ = _melting()
    _run(room, MELTDOWN_DURATION - 1)
    assert room.phase is Phase.PLAYING
    _run(room, 1.1)
    assert (room.phase, room.winner, room.win_reason) == (
        Phase.ENDED,
        "chaos_agents",
        "Prod ist Lava.",
    )


def test_two_people_at_two_points_stop_it():
    room, _, release = _melting()
    _fix(room, release[0], 0)
    assert room.meltdown.active
    view = room.public_state_for(release[1].id)["meltdown"]
    assert [p["latched"] for p in view["points"]] == [True, False]
    _fix(room, release[1], 1)
    assert not room.meltdown.active
    state = room.public_state_for(release[0].id)
    assert state["meltdown"] is None
    assert room.sabotages[MELTDOWN].cooldown_remaining == MELTDOWN_COOLDOWN
    assert room.repairs_completed == 1


def test_one_person_cannot_hold_both_while_enough_are_alive():
    room, _, release = _melting()
    _fix(room, release[0], 0)
    _fix(room, release[0], 1)
    assert room.meltdown.active
    _fix(room, release[1], 0)
    assert not room.meltdown.active


def test_latch_expires_and_can_be_renewed():
    room, _, release = _melting()
    _fix(room, release[0], 0)
    _run(room, MELTDOWN_LATCH_SECONDS - 1)
    room.repair_sabotage(release[0].id, MELTDOWN)
    _run(room, 2)
    assert room.meltdown.points[0].latched
    _run(room, MELTDOWN_LATCH_SECONDS)
    assert not room.meltdown.points[0].latched


def test_three_publicly_alive_may_solve_it_alone():
    room, _, release = _melting()
    for victim in release[2:]:
        victim.is_alive = False
    # Most are down, but nobody knows. A latch that stops expiring would tell.
    assert not room.meltdown.solo_allowed
    room.known_dead.update(p.id for p in release[2:])
    alive = [p for p in room.players.values() if room.is_known_alive(p.id)]
    for extra in alive[3:]:
        room.known_dead.add(extra.id)
    assert room.meltdown.solo_allowed
    _fix(room, release[0], 0)
    _fix(room, release[0], 1)
    assert not room.meltdown.active


def test_solo_rule_switching_on_solves_two_points_held_by_one_person():
    room, _, release = _melting()
    _fix(room, release[0], 0)
    _fix(room, release[0], 1)
    room.known_dead.update([p.id for p in room.players.values() if p is not release[0]][2:])
    room.tick(DT)
    assert not room.meltdown.active


def test_solo_latch_does_not_expire_in_demo_mode():
    room = started_room(1)
    player = next(iter(room.players.values()))
    place(player, room.sabotage_spots(MELTDOWN)[0])
    room.apply_sabotage(player.id, MELTDOWN)
    _fix(room, player, 0)
    _run(room, MELTDOWN_LATCH_SECONDS + 5)
    assert room.meltdown.points[0].latched
    _fix(room, player, 1)
    assert not room.meltdown.active
    assert room.phase is Phase.PLAYING


def test_latch_outlives_its_holder():
    room, chaos, release = _melting()
    _fix(room, release[0], 0)
    place(chaos, (release[0].x, release[0].y))
    room.takedown_cooldowns[chaos.id] = 0.0
    room.apply_takedown(chaos.id, release[0].id)
    room.tick(DT)
    assert room.meltdown.points[0].latched


def test_flooding_spares_war_room_and_hotfix_rooms_and_drains_afterwards():
    room, _, release = _melting()
    _run(room, MELTDOWN_FLOOD_INTERVAL * 5 + 1)
    flooded = room.public_state_for(release[0].id)["meltdown"]["floodedRooms"]
    assert 1 <= len(flooded) <= 5
    assert len(set(flooded)) == len(flooded)
    dry = {room.layout.war_room_id} | {p.room_id for p in room.meltdown.points}
    assert not dry & set(flooded)
    _fix(room, release[0], 0)
    _fix(room, release[1], 1)
    assert room.meltdown.flooded_room_ids == []


def test_lava_slows_and_burns_coffee():
    room, _, release = _melting()
    player = release[0]
    normal = room._current_speed_for(player.id)
    room.meltdown.flooded_room_ids = [room.layout.room_id_at(player.x, player.y)]
    assert room.private_state_for(player.id)["inLava"] is True
    assert room._current_speed_for(player.id) == pytest.approx(normal * 0.55)
    before = player.coffee_energy
    _run(room, 1)
    assert before - player.coffee_energy >= LAVA_COFFEE_DRAIN_PER_SECOND - 0.01
    player.is_alive = False
    assert room.private_state_for(player.id)["inLava"] is False


def test_errors():
    room, chaos, release = _melting()
    room.sabotages[MELTDOWN].cooldown_remaining = 0.0
    assert _code(room.apply_sabotage, chaos.id, MELTDOWN) == "MELTDOWN_ACTIVE"
    place(release[0], room.layout.meeting_positions(1)[0])
    assert _code(room.repair_sabotage, release[0].id, MELTDOWN) == "TOO_FAR"
    assert _code(room.call_emergency_meeting, release[0].id) == "MELTDOWN_ACTIVE"
    assert room.players_with_meeting_left[release[0].id] is True
    release[1].is_alive = False
    place(release[1], room.repair_spots(MELTDOWN)[0])
    assert _code(room.repair_sabotage, release[1].id, MELTDOWN) == "PLAYER_ELIMINATED"
    room.meltdown.stop("")
    place(release[0], room.repair_spots(MELTDOWN)[0])
    assert _code(room.repair_sabotage, release[0].id, MELTDOWN) == "SABOTAGE_NOT_ACTIVE"


def test_standup_ability_is_blocked_without_using_it_up():
    room, _, release = _melting()
    release[0].role = "scrum_master"
    assert _code(room.apply_use_ability, release[0].id) == "MELTDOWN_ACTIVE"
    assert release[0].ability_used is False


def test_body_report_ends_it():
    room, chaos, release = _melting()
    place(chaos, (1000.0, 1000.0))
    place(release[0], (1000.0, 1020.0))
    place(release[1], (1000.0, 1040.0))
    room.takedown_cooldowns[chaos.id] = 0.0
    body = room.apply_takedown(chaos.id, release[0].id)
    room.apply_report_body(release[1].id, body.id)
    assert room.phase is Phase.MEETING
    assert not room.meltdown.active


def test_reset_between_rounds():
    room, *_ = _melting()
    _run(room, 25)
    room.reset_for_new_round()
    assert room.public_state()["meltdown"] is None
    host = next(p for p in room.players.values() if p.is_host)
    room.start(host.id)
    assert not room.meltdown.active and not room.meltdown.expired
    assert room.meltdown.flooded_room_ids == []


def test_win_by_task_progress_during_meltdown_clears_the_lava():
    room, *_ = _melting()
    room.release_progress = 100
    room.tick(DT)
    assert room.winner == "release_team"
    assert room.public_state()["meltdown"] is None
