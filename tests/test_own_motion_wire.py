"""What the 3D client needs to move its own figure ahead of the server."""

import json

from app.game.controllers.movement import NORMAL_SPEED
from app.game.game_room import GameRoom
from app.game.models import InputState, Phase
from app.main import _json_of_map
from tests.conftest import started_room


def _running_room() -> tuple[GameRoom, str]:
    room = started_room(4)
    return room, next(iter(room.players))


def test_map_carries_the_exact_collision_walls():
    room, _ = _running_room()
    wire = json.loads(_json_of_map(room.map))
    assert [tuple(w) for w in wire["collision"]] == [tuple(w) for w in room.layout.walls]
    assert wire["rooms"]


def test_every_tick_has_its_number():
    room, _ = _running_room()
    first = room.public_state()["tick"]
    assert room.public_state()["tick"] == first
    room.tick(0.05)
    assert room.public_state()["tick"] == first + 1


def test_move_speed_is_what_the_tick_uses():
    room, me = _running_room()
    player = room.players[me]
    player.coffee_energy = 100.0
    assert room.private_state_for(me)["moveSpeed"] == NORMAL_SPEED
    room.coffee_level = 0
    slow = room.private_state_for(me)["moveSpeed"]
    assert 0 < slow < NORMAL_SPEED
    player.is_alive = False
    assert room.private_state_for(me)["moveSpeed"] == NORMAL_SPEED
    room.phase = Phase.MEETING
    assert room.private_state_for(me)["moveSpeed"] == 0
    assert room.private_state_for("nobody")["moveSpeed"] == 0


def test_every_input_is_confirmed_with_the_ticks_it_was_held():
    room, me = _running_room()
    room.apply_input(me, InputState(right=True, down=True), 7)
    before = room.private_state_for(me)["me"]
    assert (before["seq"], before["ticks"], before["bits"]) == (7, 0, 0b1010)
    for _ in range(3):
        room._movement_ctl.tick_movement(0.05)
    after = room.private_state_for(me)["me"]
    assert (after["seq"], after["ticks"]) == (7, 3)
    assert (after["x"], after["y"]) == (room.players[me].x, room.players[me].y)


def test_forgotten_keys_show_up_in_the_confirmation():
    room, me = _running_room()
    room.apply_input(me, InputState(left=True), 3)
    room.players[me].input_state = InputState()  # what a meeting does
    assert room.private_state_for(me)["me"]["bits"] == 0
    assert room.private_state_for(me)["me"]["seq"] == 3
