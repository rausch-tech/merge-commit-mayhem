"""Work of a ghost whose death nobody knows about must not give it away.

A terminal that goes on cooldown in front of an empty chair, or a progress bar
that moves although everybody in sight is idle, would prove a kill. So this
work stays invisible and is credited when the death becomes public.
"""

import pytest

from app.game.balance import TASK_RESPAWN_COOLDOWN
from app.game.game_room import GameRoom
from app.game.models import Phase, Player
from app.game.runtime import GameRoomError
from tests.conftest import make_task_hold_e, place, started_room, team

TASK = "review_pr"


def _public(room: GameRoom, viewer: Player) -> dict:
    """Everything a living viewer gets, without the clock."""
    state = room.public_state_for(viewer.id)
    state.pop("remainingSeconds")
    for sabotage in state["sabotages"]:
        sabotage.pop("cooldownRemaining")
    return state


def _task_row(room: GameRoom, viewer: Player, task_id: str = TASK) -> dict:
    return next(t for t in room.public_state_for(viewer.id)["tasks"] if t["id"] == task_id)


def _scene(known: bool) -> tuple[GameRoom, Player, Player]:
    """A ghost and a living witness, both right at the task."""
    room = started_room()
    ghost, witness = team(room, "release_team")[:2]
    task = room.tasks[TASK]
    for player in room.players.values():
        place(player, (task.x, task.y))
    ghost.is_alive = False
    if known:
        room.known_dead.add(ghost.id)
    return room, ghost, witness


def _solve(room: GameRoom, player: Player, how: str) -> None:
    if how == "hold":
        make_task_hold_e(room, TASK)
        room.apply_task_hold_start(player.id, TASK)
        room.tasks[TASK].per_player_progress[player.id] = 999.0
        room._tick_tasks(0.05)
    else:
        room.apply_task_hold_start(player.id, TASK)
        room._mini_games._complete(player.id)


@pytest.mark.parametrize("how", ["hold", "mini_game"])
def test_undiscovered_ghost_leaves_no_trace(how):
    room, ghost, witness = _scene(known=False)
    before = _public(room, witness)
    _solve(room, ghost, how)
    assert _public(room, witness) == before
    assert room.completed_tasks_by_player[ghost.id] == 1


def test_the_ghost_itself_sees_a_cooldown_and_cannot_farm():
    room, ghost, witness = _scene(known=False)
    _solve(room, ghost, "mini_game")
    row = _task_row(room, ghost)
    assert row["status"] == "cooldown"
    assert row["cooldownRemaining"] == TASK_RESPAWN_COOLDOWN
    with pytest.raises(GameRoomError) as err:
        room.apply_task_hold_start(ghost.id, TASK)
    assert err.value.code == "TASK_ON_COOLDOWN"
    room.apply_task_hold_start(witness.id, TASK)  # nobody else is blocked
    room._tick_tasks(TASK_RESPAWN_COOLDOWN + 0.1)
    room.apply_task_hold_start(ghost.id, TASK)


def test_a_living_worker_is_not_interrupted_by_the_ghost():
    room, ghost, witness = _scene(known=False)
    make_task_hold_e(room, TASK)
    room.apply_task_hold_start(witness.id, TASK)
    room.tasks[TASK].per_player_progress[witness.id] = 1.0
    _solve(room, ghost, "hold")
    assert room.tasks[TASK].per_player_progress.keys() == {witness.id}
    assert _task_row(room, witness)["status"] == "in_progress"


def test_hidden_work_counts_once_the_death_is_public():
    room, ghost, witness = _scene(known=False)
    _solve(room, ghost, "mini_game")
    gain = room._tasks_ctl.release_gain(room.tasks[TASK].definition)
    room._meeting_ctl.begin_meeting(witness.id, "Test", None, consume_quota=False)
    assert room.release_progress == gain
    room._meeting_ctl.resolve_meeting()
    room._meeting_ctl.begin_meeting(witness.id, "Test", None, consume_quota=False)
    assert room.release_progress == gain  # not twice
    room._meeting_ctl.resolve_meeting()
    assert _task_row(room, ghost)["status"] == "available"


def test_hidden_work_survives_a_ghost_who_leaves():
    room, ghost, witness = _scene(known=False)
    _solve(room, ghost, "mini_game")
    room.remove_player(ghost.id)
    room._meeting_ctl.begin_meeting(witness.id, "Test", None, consume_quota=False)
    assert room.release_progress > 0


@pytest.mark.parametrize("how", ["hold", "mini_game"])
def test_a_known_ghost_works_like_everybody_else(how):
    room, ghost, witness = _scene(known=True)
    _solve(room, ghost, how)
    assert room.release_progress > 0
    assert _task_row(room, witness)["status"] == "cooldown"


def test_hidden_work_does_not_leak_into_the_next_round():
    room, ghost, _ = _scene(known=False)
    _solve(room, ghost, "mini_game")
    room._finish_round("release_team", "Test")
    room.reset_for_new_round()
    host = next(p for p in room.players.values() if p.is_host)
    room.start(host.id)
    assert room.phase is Phase.PLAYING
    room._meeting_ctl.begin_meeting(host.id, "Test", None, consume_quota=False)
    assert room.release_progress == 0
