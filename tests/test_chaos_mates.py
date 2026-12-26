"""Chaos agents know each other, nobody else learns anything."""

import random

import pytest

from app.game.bots import chaos
from app.game.game_room import GameRoom
from tests.conftest import started_room, team


def _bot_room(seed: int) -> GameRoom:
    room = GameRoom(code="MATE")
    host = room.add_player("Mensch")
    for _ in range(9):
        room._bots.add_bot()
    room.start(host.id, rng=random.Random(seed))
    room.tick(0.05)
    return room


def test_chaos_sees_the_other_agents():
    room = started_room(11)
    agents = {p.id for p in team(room, "chaos_agents")}
    assert len(agents) == 3
    for player_id in agents:
        mates = room.private_state_for(player_id)["chaosMates"]
        assert set(mates) == agents - {player_id}
        assert player_id not in mates


def test_release_players_and_strangers_get_an_empty_list():
    room = started_room(10)
    for player in team(room, "release_team"):
        assert room.private_state_for(player.id)["chaosMates"] == []
        player.is_alive = False  # a ghost could tell everybody outside the game
        assert room.private_state_for(player.id)["chaosMates"] == []
    assert room.private_state_for("gibtsnicht")["chaosMates"] == []


def test_a_single_agent_has_no_mates():
    room = started_room(6)
    (agent,) = team(room, "chaos_agents")
    assert room.private_state_for(agent.id)["chaosMates"] == []


def test_nobody_has_mates_in_the_lobby():
    room = started_room(10)
    room.remaining_seconds = 0.0
    room.tick(0.05)
    room.reset_for_new_round()
    for player_id in room.players:
        assert room.private_state_for(player_id)["chaosMates"] == []


@pytest.mark.parametrize("seed", range(4))
def test_bots_know_the_same_mates_and_never_count_them_as_prey(seed):
    room = _bot_room(seed)
    for player in room.players.values():
        bot = room._bots.state_for(player.id)
        if bot is None:
            continue
        assert bot.senses.mates == set(room.private_state_for(player.id)["chaosMates"])
        bot.senses.refresh(1.0)
        assert not {p.id for p in chaos._others(bot)} & bot.senses.mates
