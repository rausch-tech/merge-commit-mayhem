"""QA ability "Reproduce Bug": where the latest sabotage was triggered."""

import pytest

from app.game.game_room import GameRoom
from app.game.models import Player
from app.game.roles import QA_LEAD
from app.game.runtime import GameRoomError
from tests.conftest import place, started_room, team


def _scene() -> tuple[GameRoom, Player, Player]:
    room = started_room()
    qa = team(room, "release_team")[0]
    qa.role = QA_LEAD.id
    (agent,) = team(room, "chaos_agents")
    return room, qa, agent


def _sabotage(room: GameRoom, agent: Player, sabotage_id: str) -> str:
    """Trigger it on the spot and return the title of that room."""
    spot = room.sabotage_spots(sabotage_id)[0]
    place(agent, spot)
    room.comms_down = False
    room.apply_sabotage(agent.id, sabotage_id)
    room_id = room.layout.room_id_at(*spot)
    assert room_id is not None
    return room.layout.room_title(room_id)


def test_names_room_and_age_of_the_latest_sabotage():
    room, qa, agent = _scene()
    _sabotage(room, agent, "coffee_outage")
    title = _sabotage(room, agent, "flaky_tests")
    for _ in range(int(32 / 0.05)):
        room.tick(0.05)
    result = room.apply_use_ability(qa.id)
    message = room.events[-1].message
    assert "Flaky Tests" in message and title in message
    assert "30 Sekunden" in message
    assert result["analysis"] in message
    assert qa.ability_used


@pytest.mark.parametrize("sabotage_id", ["prod_meltdown", "lights_out", "ci_cd_red"])
def test_never_names_the_agent(sabotage_id):
    room, qa, agent = _scene()
    agent.name = "Verdächtig"
    _sabotage(room, agent, sabotage_id)
    place(agent, (0.0, 0.0))  # where the agent is now is nobody's business
    result = room.apply_use_ability(qa.id)
    text = room.events[-1].message + str(result)
    assert agent.name not in text and agent.id not in text


def test_without_a_sabotage_the_ability_is_not_used_up():
    room, qa, agent = _scene()
    with pytest.raises(GameRoomError) as err:
        room.apply_use_ability(qa.id)
    assert err.value.code == "NOTHING_TO_REPRODUCE"
    assert not qa.ability_used
    _sabotage(room, agent, "ci_cd_red")
    room.apply_use_ability(qa.id)


def test_sabotages_of_the_last_round_are_forgotten():
    room, _, agent = _scene()
    _sabotage(room, agent, "ci_cd_red")
    room._finish_round("release_team", "Test")
    room.reset_for_new_round()
    host = next(p for p in room.players.values() if p.is_host)
    room.start(host.id)
    qa = team(room, "release_team")[0]
    qa.role = QA_LEAD.id
    with pytest.raises(GameRoomError):
        room.apply_use_ability(qa.id)


def test_the_hint_tells_what_it_does():
    assert "Raum" in QA_LEAD.ability_hint and "Sabotage" in QA_LEAD.ability_hint
