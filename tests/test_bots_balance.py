"""Whole rounds with bots only, and the numbers that keep them balanced.

The win corridor itself is measured with ``scripts/simulate_rounds.py`` on
hundreds of rounds. Here a handful has to end properly on every map.
"""

from __future__ import annotations

import dataclasses

import pytest

from app.game.balance import FULL_REWARD_RELEASE_TEAM
from app.game.models import Phase
from scripts.simulate_rounds import play_round, report
from tests.bots_scene import make_room, named


@pytest.mark.parametrize("map_id", ["default", "small", "datacenter", "office_complex"])
def test_rounds_end_with_a_winner_and_nobody_gets_stuck(map_id: str) -> None:
    for seed in range(2):
        result = play_round(map_id, 6, seed)
        assert result.winner in ("release_team", "chaos_agents")
        assert 60 < result.seconds < 20 * 60
        assert result.tasks > 3
        assert result.stuck <= 1


def test_same_seed_same_round() -> None:
    assert play_round("small", 7, 3) == play_round("small", 7, 3)


@pytest.mark.parametrize("human", ["afk", "sharp"])
def test_stand_ins_for_humans(human: str) -> None:
    result = play_round("small", 6, 1, human=human)
    assert result.winner in ("release_team", "chaos_agents")


def test_report_reads_well(capsys: pytest.CaptureFixture[str]) -> None:
    results = [play_round("small", 5, seed) for seed in range(2)]
    text = report("small", 5, results)
    out = f"{text}{capsys.readouterr().out}"
    assert "small" in out and "chaos wins" in out


def test_bigger_teams_earn_less_per_task() -> None:
    small, big = make_room(humans=4), make_room(humans=9)
    definition = small.tasks["review_pr"].definition
    few = small._tasks_ctl.release_gain(definition)
    many = big._tasks_ctl.release_gain(definition)
    assert 1 <= many < few <= definition.release_progress_reward


def test_the_reward_does_not_betray_a_death() -> None:
    room = make_room(humans=8)
    definition = room.tasks["review_pr"].definition
    before = room._tasks_ctl.release_gain(definition)
    named(room, "Mensch4").is_alive = False
    assert room._tasks_ctl.release_gain(definition) == before


def test_no_task_reward_is_rounded_away() -> None:
    room = make_room(humans=11, bots=0)
    assert room.phase is Phase.PLAYING
    assert len(room.players) > FULL_REWARD_RELEASE_TEAM
    for task in room.tasks.values():
        definition = dataclasses.replace(task.definition, release_progress_reward=1)
        assert room._tasks_ctl.release_gain(definition) == 1
