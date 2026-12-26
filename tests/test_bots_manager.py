"""BotManager: lobby lifecycle, walking, being stuck, rounds."""

from __future__ import annotations

import math

import pytest

from app.game.bots import release
from app.game.bots.manager import BOT_NAMES
from app.game.bots.state import Goal
from app.game.game_room import GameRoom, GameRoomError
from tests.bots_scene import DT, beside, brain, centre, make_room, named, put, run

# --- helpers ---------------------------------------------------------------


def _start_room_with_humans(human_count: int = 4) -> GameRoom:
    """Build a room with `human_count` humans + start a round.

    Bots are added BEFORE start so role assignment treats them as real
    players (which is what we want - the assignment doesn't know about
    bots and shouldn't have to).
    """
    room = GameRoom(code="ABCD")
    room.add_player("Host")
    for i in range(human_count - 1):
        room.add_player(f"Human{i}")
    return room


# --- lifecycle (add / remove / name pick) ----------------------------------


def test_add_bot_creates_player_with_is_bot_true() -> None:
    room = GameRoom(code="ABCD")
    room.add_player("Host")
    bot = room._bots.add_bot()
    assert bot.is_bot is True
    assert bot.id in room.players
    assert room._bots.is_bot(bot.id) is True


def test_add_bot_picks_next_curated_name() -> None:
    room = GameRoom(code="ABCD")
    room.add_player("Host")
    a = room._bots.add_bot()
    b = room._bots.add_bot()
    assert a.name == BOT_NAMES[0]
    assert b.name == BOT_NAMES[1]


def test_add_bot_falls_back_to_uuid_when_curated_exhausted() -> None:
    room = GameRoom(code="ABCD")
    room.add_player("Host")
    # Pre-claim every curated name.
    for n in BOT_NAMES:
        room.add_player(n)
    bot = room._bots.add_bot()
    assert bot.name.startswith("Bot-")
    assert bot.name not in BOT_NAMES


def test_add_bot_rejected_outside_lobby() -> None:
    room = _start_room_with_humans()
    room.start(next(iter(room.players)), demo=True)
    with pytest.raises(GameRoomError) as exc:
        room._bots.add_bot()
    assert exc.value.code == "WRONG_PHASE"


def test_remove_bot_drops_player_and_state() -> None:
    room = GameRoom(code="ABCD")
    room.add_player("Host")
    bot = room._bots.add_bot()
    room._bots.remove_bot(bot.id)
    assert bot.id not in room.players
    assert room._bots.is_bot(bot.id) is False


def test_remove_bot_unknown_id_is_noop() -> None:
    room = GameRoom(code="ABCD")
    room.add_player("Host")
    room._bots.remove_bot("does-not-exist")  # must not raise


def test_is_bot_distinguishes_humans_from_bots() -> None:
    room = GameRoom(code="ABCD")
    host = room.add_player("Host")
    bot = room._bots.add_bot()
    assert room._bots.is_bot(host.id) is False
    assert room._bots.is_bot(bot.id) is True


def test_player_serialized_carries_is_bot_flag() -> None:
    room = GameRoom(code="ABCD")
    room.add_player("Host")
    bot = room._bots.add_bot()
    serialized = room.public_state()["players"]
    by_id = {p["id"]: p for p in serialized}
    assert by_id[bot.id]["isBot"] is True


def test_alive_viewer_sees_is_bot_in_public_state_for() -> None:
    """Regression: pre-fix `public_state_for` strippte das isBot-Field für
    alive viewers. Nur Geister sahen es. Heißt: im Spiel selbst hat man
    keinen Bot-Tag im HUD/Renderer gesehen, in der Lobby aber schon.
    """
    room = _start_room_with_humans(4)
    room._bots.add_bot()
    host_id = next(p.id for p in room.players.values() if p.is_host)
    room.start(host_id)

    viewer = room.players[host_id]
    assert viewer.is_alive is True

    bot_id = next(iter(room._bots.bot_ids()))
    room.players[bot_id].x, room.players[bot_id].y = viewer.x, viewer.y  # in sight
    state = room.public_state_for(host_id)
    by_id = {p["id"]: p for p in state["players"]}
    assert "isBot" in by_id[bot_id]
    assert by_id[bot_id]["isBot"] is True
    assert by_id[host_id]["isBot"] is False


# --- tick: skips when not playing ------------------------------------------


def test_tick_noop_in_lobby() -> None:
    room = GameRoom(code="ABCD")
    room.add_player("Host")
    bot = room._bots.add_bot()
    room._bots.tick(0.1)
    # No intent should be picked while in LOBBY.
    state = room._bots.state_for(bot.id)
    assert state is not None
    assert state.target_task_id is None


def test_tick_skips_dead_bots() -> None:
    room = _start_room_with_humans(4)
    room._bots.add_bot()
    host_id = next(p.id for p in room.players.values() if p.is_host)
    room.start(host_id)
    bot_id = next(b for b in room._bots.bot_ids())
    room.players[bot_id].is_alive = False
    room._bots.tick(0.1)
    # Dead bot must have a cleared input_state.
    assert room.players[bot_id].input_state.up is False
    assert room.players[bot_id].input_state.right is False


# --- one round, one bot ------------------------------------------------------


def test_new_round_wipes_the_memory() -> None:
    room = make_room()
    bot = brain(room)
    run(room, 3)
    assert bot.memory.own_trail
    room._bots._begin_round()
    fresh = brain(room)
    assert fresh is not bot
    assert not fresh.memory.own_trail and not fresh.memory.evidence


def test_a_human_who_leaves_and_a_bot_that_is_removed_do_not_hurt() -> None:
    room = make_room(bots=2, humans=5)
    run(room, 1)
    room.remove_player(named(room, "Bot2").id)
    run(room, 1)
    assert len(room._bots.bot_ids()) == 1


def test_walks_with_the_keys_and_arrives() -> None:
    room = make_room()
    bot = brain(room)
    me = put(room, "Bot1", centre(room, "open_space"))
    start = (me.x, me.y)
    goal = centre(room, "kitchen")
    assert room._bots.go(bot, Goal("leave", goal, reach=20.0))
    bot.think_in = 1000.0  # body only
    arrived = 0.0
    for i in range(round(40 / DT)):
        room.tick(DT)
        if bot.goal is None:
            arrived = i * DT
            break
    assert arrived > 0
    assert math.dist((me.x, me.y), goal) < 40
    assert math.dist(start, goal) > 300


def test_bots_avoid_a_desk_where_somebody_visibly_sits() -> None:
    room = make_room()
    bot = brain(room)
    task = room.tasks["review_pr"]
    put(room, "Bot1", beside(room, (task.x, task.y), 150))

    def picks() -> int:
        bot.senses.refresh(0.0)
        chosen = [release.choose_task(room._bots, bot) for _ in range(300)]
        return chosen.count("review_pr")

    put(room, "Mensch2", centre(room, "kitchen"))
    alone = picks()
    put(room, "Mensch2", (task.x, task.y))
    assert picks() < alone * 0.6


def test_stuck_bot_gives_up_and_avoids_the_task_for_a_while() -> None:
    room = make_room()
    bot = brain(room)
    me = put(room, "Bot1", centre(room, "open_space"))
    room._bots.go_to_task(bot, "review_pr")
    bot.think_in = 1000.0
    bot.pause_sec = 0.0
    pinned = (me.x, me.y)
    for _ in range(round(2 / DT)):
        me.x, me.y = pinned  # as if a wall was in the way
        room._bots.tick(DT)
        if bot.goal is None:
            break
    assert bot.goal is None
    assert "review_pr" in bot.recently_failed_tasks
    assert not me.input_state.up and not me.input_state.left
    assert room._bots.stuck_count == 1
    for _ in range(round(9 / DT)):
        room._bots.tick(DT)
    assert "review_pr" not in bot.recently_failed_tasks


def test_moving_bot_is_not_stuck() -> None:
    room = make_room()
    bot = brain(room)
    put(room, "Bot1", centre(room, "open_space"))
    room._bots.go(bot, Goal("leave", centre(room, "kitchen"), reach=20.0))
    bot.think_in = 1000.0
    run(room, 3)
    assert bot.stuck_seconds == 0.0
    assert room._bots.stuck_count == 0


def test_emotes_are_answered_but_not_forever() -> None:
    room = make_room()
    bot = brain(room)
    spot = centre(room, "open_space")
    put(room, "Bot1", spot)
    put(room, "Mensch2", (spot[0] + 60, spot[1]))
    answers = 0
    for _ in range(40):
        bot.emote_ready_at = 0.0
        room.social._emotes[named(room, "Mensch2").id] = ("coffee", 2.0)
        bot.senses.refresh(1.0)
        room._bots._answer_emotes(bot)
        answers += bot.emote_ready_at > 0
        room._bots._answer_emotes(bot)
    assert 0 < answers < 40


def test_map_change_prepares_navigation_only_with_bots() -> None:
    room = GameRoom(code="ABCD")
    room.add_player("Host")
    room._bots.invalidate_graph()
    assert room._bots.nav is room._bots.nav
    room._bots.add_bot()
    room._bots.invalidate_graph()
    assert room._bots.nav.warmed_up
