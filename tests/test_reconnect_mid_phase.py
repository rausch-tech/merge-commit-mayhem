"""Reconnect-during-phase regressions.

Existing test_edge_cases.py covers reconnect in LOBBY + after host-disconnect.
These exercise the harder cases: a player drops mid-MEETING, mid-mini-game,
or right after a take-down. The phase machinery and the per-controller
cleanup paths must keep their invariants when the WS bounces.
"""

from __future__ import annotations

import random

from app.game.game_room import GameRoom
from app.game.models import Phase
from tests.conftest import ready_takedowns


def _started(player_count: int = 4) -> tuple[GameRoom, list[str]]:
    room = GameRoom(code="ABCD")
    host = room.add_player("host")
    ids = [host.id]
    for i in range(player_count - 1):
        ids.append(room.add_player(f"p{i}").id)
    room.start(requesting_player_id=host.id, rng=random.Random(0))
    ready_takedowns(room)
    return room, ids


# --- mid-MEETING reconnect --------------------------------------------------


def test_disconnect_in_meeting_keeps_seat_through_grace():
    """A player who drops during MEETING keeps their seat and their cast vote
    is preserved - reconnecting puts them right back without the meeting
    needing to restart."""
    room, ids = _started(player_count=4)
    host_id = ids[0]
    voter = ids[1]
    target = ids[2]

    room.players_with_meeting_left[host_id] = True
    # Park host in war-room so the call doesn't throw.
    x_min, y_min, x_max, y_max = room._war_room_bounds
    room.players[host_id].x = (x_min + x_max) / 2
    room.players[host_id].y = (y_min + y_max) / 2
    room.call_emergency_meeting(host_id)
    assert room.phase is Phase.MEETING

    room.cast_vote(voter, target)
    assert room.votes[voter] == target

    # Voter drops - vote stays, phase stays.
    room.mark_disconnected(voter)
    assert room.phase is Phase.MEETING
    assert room.votes[voter] == target
    assert room.players[voter].is_connected is False

    # Voter rejoins - same player object, vote intact.
    rejoined = room.mark_reconnected(voter, room.players[voter].rejoin_token)
    assert rejoined.id == voter
    assert rejoined.is_connected is True
    assert room.votes[voter] == target


def _meeting(room: GameRoom) -> list[str]:
    living = [pid for pid, p in room.players.items() if p.is_alive]
    room._meeting_ctl.begin_meeting(living[0], "Test", None, consume_quota=False)
    return living


def test_a_disconnected_player_does_not_delay_the_end_of_the_vote():
    room, _ = _started(player_count=4)
    *voters, gone = _meeting(room)
    for pid in voters[:-1]:
        room.skip_vote(pid)
    room.mark_disconnected(gone)
    room.tick(0.1)
    assert room.phase is Phase.MEETING  # one connected vote is still missing
    room.skip_vote(voters[-1])
    room.tick(0.1)
    assert room.phase is Phase.VERDICT


def test_the_vote_of_a_disconnected_player_still_counts():
    room, _ = _started(player_count=5)
    living = _meeting(room)
    gone, target = living[1], living[2]
    room.cast_vote(gone, target)
    room.mark_disconnected(gone)
    for pid in living:
        if pid not in (gone, living[0]):
            room.skip_vote(pid)
    room.cast_vote(living[0], target)
    # two votes against two skips
    room.tick(0.1)
    assert room.phase is Phase.VERDICT
    assert room.last_voting_result is not None


def test_a_player_who_is_back_is_waited_for_again():
    room, _ = _started(player_count=4)
    *voters, gone = _meeting(room)
    room.mark_disconnected(gone)
    room.mark_reconnected(gone, room.players[gone].rejoin_token)
    for pid in voters:
        room.skip_vote(pid)
    room.tick(0.1)
    assert room.phase is Phase.MEETING


def test_a_network_hiccup_of_everybody_does_not_end_the_meeting():
    room, _ = _started(player_count=4)
    for pid in _meeting(room):
        room.mark_disconnected(pid)
    room.tick(0.1)
    assert room.phase is Phase.MEETING


# --- mid-mini-game reconnect ------------------------------------------------


def test_disconnect_during_mini_game_drops_session():
    """Tier 3.1 invariant: a disconnect cancels the mini-game session
    immediately. State is not preserved across the bounce - the docs are
    clear, this test pins the behaviour."""
    room, ids = _started(player_count=4)
    pid = ids[0]
    # Park the player at a task with mini-game and start it.
    task_id = "fix_unit_tests"
    task = room.tasks[task_id]
    room.players[pid].x = task.x
    room.players[pid].y = task.y
    room.apply_task_hold_start(pid, task_id)
    assert pid in room.active_mini_games

    room.mark_disconnected(pid)
    assert pid not in room.active_mini_games
    # Task drops back to available (no other player is on it).
    assert room.tasks[task_id].status == "available"

    # Reconnect - no auto-restart of the mini-game.
    rejoined = room.mark_reconnected(pid, room.players[pid].rejoin_token)
    assert rejoined.is_connected is True
    assert pid not in room.active_mini_games


# --- mid-takedown / body-state reconnect ------------------------------------


def test_disconnect_after_takedown_does_not_resurrect_victim():
    """A take-down victim who reconnects within the grace period stays
    eliminated. is_alive reflects game state, not connection state."""
    room, ids = _started(player_count=4)
    # Find a chaos and a release alive-and-connected player.
    chaos_id = next(pid for pid, p in room.players.items() if p.team == "chaos_agents")
    release_id = next(
        pid for pid, p in room.players.items() if p.team == "release_team" and p.is_alive
    )
    # Snap chaos onto victim for proximity.
    chaos = room.players[chaos_id]
    target = room.players[release_id]
    chaos.x, chaos.y = target.x, target.y
    room.apply_takedown(chaos_id, release_id)
    assert room.players[release_id].is_alive is False

    # Victim disconnects + reconnects.
    room.mark_disconnected(release_id)
    rejoined = room.mark_reconnected(release_id, room.players[release_id].rejoin_token)
    assert rejoined.is_alive is False  # still dead, just reconnected
    assert rejoined.is_connected is True
