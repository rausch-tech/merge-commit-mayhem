"""Chaos bots: cover, hunting, leaving, sabotage."""

from __future__ import annotations

import pytest

from app.game.bots import chaos
from app.game.bots.state import BotState, Goal
from app.game.game_room import GameRoom
from app.game.models import Phase
from tests.bots_scene import (
    DT,
    beside,
    brain,
    centre,
    lay_body,
    look,
    make_room,
    named,
    put,
    run,
    spread_out,
)


def _hunting_ground(seed: int = 1, witness: bool = False) -> tuple[GameRoom, BotState]:
    room = make_room(chaos=("Bot1",), seed=seed)
    bot = brain(room)
    spot = centre(room, "open_space")
    put(room, "Bot1", spot)
    spread_out(room, "Mensch1", "Mensch3", "Mensch4", "Mensch5", away_from=spot)
    put(room, "Mensch2", beside(room, spot, 150))
    if witness:
        put(room, "Mensch3", beside(room, spot, 90))
    bot.hunt_from = 0.0
    bot.sabotage_at = 10_000.0
    return room, bot


def test_kills_somebody_who_is_alone_and_leaves() -> None:
    kills = 0
    for seed in range(8):
        room, bot = _hunting_ground(seed)
        for _ in range(round(20 / DT)):
            room.tick(DT)
            if room.kills:
                kills += 1
                break
        if not room.kills or bot.self_report_at is not None:
            continue
        crime = bot.senses.xy
        run(room, 6)
        if room.phase is Phase.PLAYING:
            moved = abs(bot.senses.xy[0] - crime[0]) + abs(bot.senses.xy[1] - crime[1])
            assert moved > 150
    assert kills >= 6


def test_does_not_strike_in_front_of_a_witness() -> None:
    kills = 0
    for seed in range(12):
        room, _ = _hunting_ground(seed, witness=True)
        run(room, 12)
        # The bot may wander off and find somebody lonely elsewhere. Not here.
        kills += not (named(room, "Mensch2").is_alive and named(room, "Mensch3").is_alive)
    assert kills <= 2  # a brazen one now and then


def test_witness_check_uses_the_line_of_sight() -> None:
    room, bot = _hunting_ground(witness=True)
    look(room)
    victim = named(room, "Mensch2")
    assert chaos.watchers(bot, (victim.x, victim.y), victim.id) == 1
    spread_out(room, "Mensch3", away_from=(victim.x, victim.y))
    look(room, at=1.0)
    assert chaos.watchers(bot, (victim.x, victim.y), victim.id) == 1  # was there a second ago
    look(room, at=20.0)
    assert chaos.watchers(bot, (victim.x, victim.y), victim.id) == 0


def test_never_targets_a_teammate() -> None:
    for seed in range(6):
        room, bot = _hunting_ground(seed)
        mate = named(room, "Mensch2")
        mate.team = "chaos_agents"
        bot.senses.begin_round()
        run(room, 10)
        assert mate.is_alive


def test_fake_work_looks_busy_but_earns_nothing() -> None:
    room = make_room(chaos=("Bot1",))
    bot = brain(room)
    task = room.tasks["review_pr"]
    put(room, "Bot1", (task.x, task.y))
    bot.hunt_from = bot.sabotage_at = 10_000.0
    bot.pause_sec = 0.0
    before = (room.release_progress, room.incidents, room.pipeline_stability)
    assert room._bots.go_to_task(bot, "review_pr")
    busy = False
    for _ in range(round(25 / DT)):
        room.tick(DT)
        busy = busy or room.social.is_busy(bot.player_id)
        assert all(t.status != "cooldown" for t in room.tasks.values())
    assert busy
    assert (room.release_progress, room.incidents, room.pipeline_stability) == before
    assert room.completed_tasks_by_player.get(bot.player_id, 0) == 0


def test_sabotages_from_a_console() -> None:
    triggered = 0
    for seed in range(4):
        room = make_room(chaos=("Bot1",), seed=seed)
        bot = brain(room)
        bot.hunt_from, bot.sabotage_at = 10_000.0, 0.0
        for _ in range(round(70 / DT)):
            room.tick(DT)
            if room.triggered_sabotages_by_player.get(bot.player_id):
                triggered += 1
                break
    assert triggered >= 3


def test_interrupted_sabotage_is_postponed() -> None:
    room = make_room(chaos=("Bot1",))
    bot = brain(room)
    look(room)
    room.sabotages["ci_cd_red"].cooldown_remaining = 30.0
    chaos._trigger(room._bots, bot, "ci_cd_red")
    assert not room.triggered_sabotages_by_player.get(bot.player_id)
    assert bot.sabotage_at > bot.senses.now


def test_uses_a_vent_nobody_watches() -> None:
    room = make_room(chaos=("Bot1",))
    bot = brain(room)
    vent = next(v for v in room.layout.vents.values() if v.connected_to)
    put(room, "Bot1", vent.spot)
    spread_out(room, "Mensch1", "Mensch2", "Mensch3", "Mensch4", "Mensch5", away_from=vent.spot)
    look(room)
    bot.goal = Goal("vent", vent.spot, vent_id=vent.id)
    chaos.arrive(room._bots, bot)
    me = named(room, "Bot1")
    exits = [room.layout.vents[v].spot for v in vent.connected_to]
    assert any(abs(me.x - x) + abs(me.y - y) < 60 for x, y in exits)


def test_caught_next_to_a_body_it_reports_or_walks_away() -> None:
    reports = 0
    for seed in range(20):
        room, bot = _hunting_ground(seed, witness=True)
        spot = (named(room, "Mensch2").x, named(room, "Mensch2").y)
        lay_body(room, "Mensch2", spot)
        look(room, at=5.0)
        assert chaos._handle_bodies(room._bots, bot)
        assert bot.goal is not None and bot.goal.kind in ("report", "leave")
        reports += bot.goal.kind == "report"
    assert 3 <= reports <= 17


def test_self_report() -> None:
    room, bot = _hunting_ground()
    victim = named(room, "Mensch2")
    lay_body(room, "Mensch2", (victim.x, victim.y))
    bot.self_report_at = 0.0
    run(room, 6)
    assert room.phase is Phase.MEETING
    assert room.meeting_caller_id == bot.player_id


@pytest.mark.parametrize(("players", "slower"), [(6, 1.0), (10, 2.0)])
def test_more_agents_hunt_less_each(players: int, slower: float) -> None:
    room = make_room(humans=players - 1, chaos=("Bot1",))
    bot = brain(room)
    paces = []
    for _ in range(200):
        chaos.plan_round(room._bots, bot)
        paces.append(bot.hunt_pace)
    assert sum(paces) / len(paces) >= slower


def test_the_alibi_is_not_the_crime_scene() -> None:
    room, bot = _hunting_ground()
    bot.memory.own_trail.extend([(1.0, "kitchen", None), (5.0, "open_space", None)])
    bot.senses.now = 10.0
    bot.crime_room_id, bot.crime_at = "open_space", 9.0
    assert bot.alibi(room._bots)[0] == "kitchen"
    bot.crime_room_id = None
    assert bot.alibi(room._bots)[0] == "open_space"
