"""What a viewer may know. A failure here is a cheat or a spoiler."""

import json

import pytest

from app.game.balance import (
    VISION_RADIUS_CHAOS,
    VISION_RADIUS_LIGHTS_OUT,
    VISION_RADIUS_RELEASE,
)
from app.game.game_room import GameRoom, GameRoomError
from app.game.models import Phase
from app.protocol import encode_game_state
from tests.conftest import place, started_room, team

# "default" map: inner wall at x=1600, open floor around (900..1400, 1000..1200).
WEST_OF_WALL = (1572.0, 200.0)
EAST_OF_WALL = (1628.0, 200.0)


def _scene():
    """Killer, victim and two bystanders, everyone far away from each other."""
    room = started_room(8, map_id="default")
    chaos = team(room, "chaos_agents")[0]
    victim, near, far = team(room, "release_team")[:3]
    for i, p in enumerate(room.players.values()):
        place(p, (3000.0, 2800.0 + i))
    place(chaos, (1000.0, 1000.0))
    place(victim, (1000.0, 1030.0))
    place(near, (1000.0, 1150.0))
    place(far, EAST_OF_WALL)
    return room, chaos, victim, near, far


def _ids(rows):
    return {r["id"] for r in rows}


def test_living_players_see_only_who_is_in_sight():
    room, chaos, victim, near, far = _scene()
    assert _ids(room.public_state_for(near.id)["players"]) == {near.id, chaos.id, victim.id}
    assert _ids(room.public_state_for(far.id)["players"]) == {far.id}


def test_wall_hides_a_player_next_to_you():
    room, _, _, near, far = _scene()
    place(near, WEST_OF_WALL)
    assert near.id not in _ids(room.public_state_for(far.id)["players"])


def test_radius_depends_on_team_and_lights():
    room, chaos, _, near, _ = _scene()
    assert room.private_state_for(near.id)["visionRadius"] == VISION_RADIUS_RELEASE
    assert room.private_state_for(chaos.id)["visionRadius"] == VISION_RADIUS_CHAOS
    room.lights_off = True
    assert room.private_state_for(near.id)["visionRadius"] == VISION_RADIUS_LIGHTS_OUT
    assert room.private_state_for(chaos.id)["visionRadius"] == VISION_RADIUS_CHAOS
    near.is_alive = False
    assert room.private_state_for(near.id)["visionRadius"] == 0
    room.phase = Phase.MEETING
    assert room.private_state_for(chaos.id)["visionRadius"] == 0


def test_undiscovered_death_is_invisible_to_the_living():
    room, chaos, victim, near, far = _scene()
    before = room.public_state_for(far.id)
    room.apply_takedown(chaos.id, victim.id)
    after = room.public_state_for(far.id)
    assert after == before

    # Somebody standing next to it sees the body, but the roster stays silent.
    witness = room.public_state_for(near.id)
    assert [b["victimName"] for b in witness["bodies"]] == [victim.name]
    assert victim.id not in _ids(witness["players"])
    assert all(r["isAlive"] for r in witness["roster"])


def test_ghosts_know_everything():
    room, chaos, victim, _, _ = _scene()
    room.apply_takedown(chaos.id, victim.id)
    state = room.public_state_for(victim.id)
    assert _ids(state["players"]) == set(room.players)
    assert len(state["bodies"]) == 1
    assert {r["id"]: r["isAlive"] for r in state["roster"]}[victim.id] is False


def test_meeting_publishes_deaths_and_shows_all_living():
    room, chaos, victim, near, far = _scene()
    body = room.apply_takedown(chaos.id, victim.id)
    place(near, (body.x, body.y))
    room.apply_report_body(near.id, body.id)
    state = room.public_state_for(far.id)
    assert _ids(state["players"]) == {p.id for p in room.players.values() if p.is_alive}
    assert state["bodies"] == []
    assert {r["id"] for r in state["roster"] if not r["isAlive"]} == {victim.id}


def test_deaths_do_not_leak_through_errors_events_or_task_state():
    room, chaos, victim, near, far = _scene()
    accomplice = team(room, "chaos_agents")[1]
    room.apply_takedown(chaos.id, victim.id)
    victim.x, victim.y = accomplice.x, accomplice.y
    with pytest.raises(GameRoomError) as exc:
        room.apply_takedown(accomplice.id, victim.id)
    assert exc.value.code == "OUT_OF_RANGE"

    # The ghost goes on working: nobody alive may see a haunted terminal.
    task_id = next(iter(room.tasks))
    place(victim, room.layout.task_spots[task_id])
    place(near, room.layout.task_spots[task_id])
    room.apply_task_hold_start(victim.id, task_id)
    row = next(t for t in room.public_state_for(near.id)["tasks"] if t["id"] == task_id)
    assert (row["status"], row["progress"]) == ("available", 0.0)
    assert victim.name not in json.dumps(room.public_state_for(far.id)["events"])


def test_task_activity_is_only_visible_to_witnesses():
    room, _, worker, near, far = _scene()
    task_id = next(iter(room.tasks))
    spot = room.layout.task_spots[task_id]
    place(worker, spot)
    room.apply_task_hold_start(worker.id, task_id)

    def status_for(viewer):
        rows = room.public_state_for(viewer.id)["tasks"]
        return next(t["status"] for t in rows if t["id"] == task_id)

    assert status_for(far) == "available"
    place(near, spot)
    assert status_for(near) == "in_progress"
    assert status_for(worker) == "in_progress"


def test_sabotage_looks_like_work_to_a_witness():
    room, chaos, _, near, _ = _scene()
    spot = room.sabotage_spots("ci_cd_red")[0]
    place(chaos, spot)
    place(near, spot)
    room.apply_sabotage(chaos.id, "ci_cd_red")
    seen = next(p for p in room.public_state_for(near.id)["players"] if p["id"] == chaos.id)
    assert seen["busy"] is True
    state = json.dumps(room.public_state_for(near.id))
    assert chaos.name not in json.dumps(json.loads(state)["events"])


def test_shared_base_is_not_modified_by_filtering():
    room, chaos, victim, near, far = _scene()
    room.apply_takedown(chaos.id, victim.id)
    base = room._public_state_base()
    snapshot = json.dumps(base)
    for viewer_id in room.players:
        assert room.public_state_for(viewer_id, base) == room.public_state_for(viewer_id)
    assert json.dumps(base) == snapshot


def test_shared_encoding_equals_the_plain_state():
    """Ghosts, the living and strangers share serialized parts within a tick."""
    room, chaos, victim, _, _ = _scene()
    room.apply_takedown(chaos.id, victim.id)
    base, shared = room._public_state_base(), {}
    for viewer_id in [*room.players, "stranger", victim.id]:
        frame = json.loads(encode_game_state(room.public_state_for(viewer_id, base), base, shared))
        plain = json.loads(json.dumps(room.public_state_for(viewer_id)))
        assert frame == {"type": "game_state", "payload": plain}


def test_lobby_has_no_vision_filter():
    room = GameRoom(code="LOBB")
    a, b = room.add_player("a"), room.add_player("b")
    assert _ids(room.public_state_for(a.id)["players"]) == {a.id, b.id}
