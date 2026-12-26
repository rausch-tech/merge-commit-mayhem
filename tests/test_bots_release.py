"""Release bots: work, bodies, meltdown, repairs, fear."""

from __future__ import annotations

from app.game.bots import release
from app.game.bots.state import Goal
from app.game.models import Phase
from app.game.tasks import TASK_RESPAWN_COOLDOWN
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


def test_work_takes_time_and_is_rewarded_once() -> None:
    room = make_room()
    bot = brain(room)
    task = room.tasks["review_pr"]
    put(room, "Bot1", (task.x, task.y))
    bot.pause_sec = 0.0
    assert room._bots.go_to_task(bot, "review_pr")
    started = None
    clock = 0.0
    while task.status != "cooldown" and clock < 60:
        room.tick(DT)
        clock += DT
        if started is None and bot.work_remaining_sec > 0:
            started = clock
            assert room.social.is_busy(bot.player_id)
    assert started is not None
    assert clock - started > task.definition.required_seconds * 0.8
    assert task.cooldown_remaining > TASK_RESPAWN_COOLDOWN - 1
    assert room.release_progress == room._tasks_ctl.release_gain(task.definition)
    assert room.completed_tasks_by_player[bot.player_id] == 1


def test_leaves_a_task_that_somebody_else_finished() -> None:
    room = make_room()
    bot = brain(room)
    look(room)
    assert room._bots.go_to_task(bot, "review_pr")
    room.tasks["review_pr"].status = "cooldown"
    release.drop_stale_task(room._bots, bot)
    assert bot.goal is None


def test_no_task_on_cooldown_is_chosen() -> None:
    room = make_room()
    bot = brain(room)
    look(room)
    for task_id, task in room.tasks.items():
        if task_id != "review_pr":
            task.status = "cooldown"
    assert {release.choose_task(room._bots, bot) for _ in range(20)} == {"review_pr"}
    bot.recently_failed_tasks["review_pr"] = 5.0
    assert release.choose_task(room._bots, bot) is None


def test_reports_a_body_in_sight() -> None:
    room = make_room()
    spot = centre(room, "open_space")
    put(room, "Bot1", spot)
    spread_out(room, "Mensch1", "Mensch2", "Mensch3", "Mensch4", away_from=spot)
    lay_body(room, "Mensch5", beside(room, spot, 250))
    run(room, 6)
    assert room.phase is Phase.MEETING
    assert room.meeting_caller_id == named(room, "Bot1").id


def test_does_not_know_about_a_body_behind_a_wall() -> None:
    room = make_room()
    bot = brain(room)
    spot = centre(room, "server_room")
    put(room, "Bot1", spot)
    spread_out(room, "Mensch1", "Mensch2", "Mensch3", "Mensch4", "Mensch5", away_from=spot)
    victim = named(room, "Mensch5")
    lay_body(room, "Mensch5", (victim.x, victim.y))
    look(room)
    assert not bot.senses.bodies
    assert not release._body(room._bots, bot)


def test_bots_put_out_the_lava_together() -> None:
    solved = 0
    for seed in range(4):
        room = make_room(bots=5, humans=2, chaos=("Mensch1",), seed=seed)
        run(room, 2)
        room.meltdown.start()
        for _ in range(round(58 / DT)):
            room.tick(DT)
            if not room.meltdown.active:
                break
        solved += room.phase is Phase.PLAYING and not room.meltdown.active
    assert solved >= 3


def test_with_a_human_around_bots_take_one_hotfix_and_leave_the_other() -> None:
    room = make_room(bots=5, humans=1, chaos=("Bot5",), map_id="office_complex")
    run(room, 1)
    meltdown = room.meltdown
    meltdown.start()
    held: set[str] = set()
    while meltdown.remaining_seconds > release.LAVA_RESCUE_SEC + 1:
        room.tick(DT)
        held |= {p.id for p in meltdown.points if p.latched}
    assert meltdown.active and len(held) == 1
    assert meltdown.flooded_room_ids

    # The human walks to the other one: done.
    free = next(p for p in meltdown.points if p.id not in held)
    put(room, "Mensch1", (free.x, free.y))
    if not next(p for p in meltdown.points if p.id in held).latched:
        run(room, 1)
    room.repair_sabotage(named(room, "Mensch1").id, "prod_meltdown")
    assert not meltdown.active


def test_bots_make_room_when_a_human_holds_their_hotfix() -> None:
    room = make_room(bots=5, humans=1, chaos=("Bot5",), map_id="office_complex")
    run(room, 1)
    meltdown = room.meltdown
    meltdown.start()
    room._bots.hotfix_post = meltdown.points[0].id
    human = put(room, "Mensch1", (meltdown.points[0].x, meltdown.points[0].y))
    for _ in range(round(30 / DT)):
        if round(meltdown.remaining_seconds / DT) % 100 == 0:
            room.repair_sabotage(human.id, "prod_meltdown")
        room.tick(DT)
        if not meltdown.active:
            break
    assert not meltdown.active


def test_bots_repair_the_lights() -> None:
    room = make_room(bots=4, humans=2, chaos=("Mensch1",))
    run(room, 1)
    room.lights_off = True
    for _ in range(round(50 / DT)):
        room.tick(DT)
        if not room.lights_off:
            break
    assert not room.lights_off


def test_calls_a_meeting_after_seeing_a_vent() -> None:
    room = make_room()
    bot = brain(room)
    put(room, "Bot1", centre(room, "open_space"))
    run(room, 1)
    bot.memory.note("vent", named(room, "Mensch1").id, 6.0, 0.0, half_life=900.0)
    run(room, 40)
    assert room.phase is not Phase.PLAYING or not room.players_with_meeting_left[bot.player_id]


def test_walks_away_from_a_suspect() -> None:
    room = make_room()
    bot = brain(room)
    spot = centre(room, "open_space")
    put(room, "Bot1", spot)
    spread_out(room, "Mensch2", "Mensch3", "Mensch4", "Mensch5", away_from=spot)
    put(room, "Mensch1", beside(room, spot, 150))
    look(room, at=30.0)
    assert not release._fear(room._bots, bot)
    bot.memory.gut[named(room, "Mensch1").id] = 2.5
    assert release._fear(room._bots, bot)
    assert bot.goal is not None and bot.goal.kind == "leave"


def test_slack_outage_stops_the_work() -> None:
    room = make_room()
    bot = brain(room)
    task = room.tasks["review_pr"]
    put(room, "Bot1", (task.x, task.y))
    look(room)
    bot.goal = Goal("task", (task.x, task.y), task_id="review_pr")
    room.comms_down = True
    release.arrive(room._bots, bot)
    assert bot.goal is None and bot.work_remaining_sec == 0
