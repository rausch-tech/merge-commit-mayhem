"""How a release bot spends its day: work, coffee, fires, bodies.

Called a few times per second. ``think`` may change the goal, ``arrive`` runs
once the bot stands where it wanted to be. Everything it reacts to comes from
``Senses``, ``Memory`` or numbers every player has on screen.
"""

from __future__ import annotations

import math
from typing import TYPE_CHECKING, Final

from app.game.balance import MELTDOWN_LATCH_SECONDS
from app.game.bots.decision import maybe_consult_llm
from app.game.bots.senses import near
from app.game.bots.state import BotState, Goal
from app.game.roles import task_speed_multiplier
from app.game.runtime import GameRoomError
from app.game.sabotages import NORMAL_SPEED

if TYPE_CHECKING:
    from app.game.bots.manager import BotManager
    from app.game.controllers.meltdown import HotfixPoint

BREAK_CHANCE: Final[float] = 0.25  # hang around instead of taking the next task
_BREAK_SEC: Final[tuple[float, float]] = (3.0, 9.0)
_PAUSE_SEC: Final[tuple[float, float]] = (0.8, 3.0)
_WORK_FACTOR: Final[tuple[float, float]] = (1.1, 1.7)  # times required_seconds
_NOTICE_BODY_SEC: Final[tuple[float, float]] = (0.4, 1.2)
_NOTICE_ALERT_SEC: Final[tuple[float, float]] = (1.2, 4.0)
# Lava is everybody's problem, so everybody first waits for somebody else.
_NOTICE_LAVA_SEC: Final[tuple[float, float]] = (6.0, 13.0)
LAVA_RESCUE_SEC: Final[float] = 36.0
"""Up to this many seconds before the end, bots leave the second hotfix to the
humans. A walk across the largest map takes about 15, and more through lava."""
_REPAIR_RETHINK_SEC: Final[float] = 9.0
_MEETING_SCORE: Final[float] = 2.9  # suspicion that is worth the one emergency meeting
_FEAR_SCORE: Final[float] = 2.0


def think(m: BotManager, bot: BotState) -> None:
    if _body(m, bot) or _hotfix(m, bot) or _alarm(m, bot) or _repair(m, bot) or _fear(m, bot):
        return
    drop_stale_task(m, bot)
    if bot.goal is None and bot.pause_sec <= 0 and bot.work_remaining_sec <= 0:
        pick_next(m, bot)


def drop_stale_task(m: BotManager, bot: BotState) -> None:
    """Somebody else finished it, or everybody is already standing there."""
    if bot.target_task_id is None:
        return
    task = m.room.tasks.get(bot.target_task_id)
    if task is None or not bot.senses.task_open(task):
        bot.drop_goal()
        m.stop(bot)
    elif (
        bot.work_remaining_sec <= 0
        and bot.senses.crowd_at((task.x, task.y)) >= 2
        and m.rng.random() < 0.3
    ):
        bot.drop_goal()


# --- urgent things ------------------------------------------------------------------


def _body(m: BotManager, bot: BotState) -> bool:
    senses = bot.senses
    if bot.goal is not None and bot.goal.kind == "report":
        return True
    if not senses.bodies:
        bot.noticed_body_at = None
        return False
    if bot.noticed_body_at is None:
        bot.noticed_body_at = senses.now + m.rng.uniform(*_NOTICE_BODY_SEC)
    if senses.now < bot.noticed_body_at:
        return False
    body = min(senses.bodies, key=lambda b: math.dist((b.x, b.y), senses.xy))
    goal = Goal("report", (body.x, body.y), body_id=body.id, reach=46.0)
    return m.go(bot, goal, fixed=False)


def _hotfix(m: BotManager, bot: BotState) -> bool:
    """Prod is lava. Two points, and nobody assigns them: every bot looks at
    the board (latched or not is public) and at who is around."""
    meltdown = m.room.meltdown
    now = bot.senses.now
    if not meltdown.active:
        bot.repair_choice.pop("prod_meltdown", None)
        if bot.goal is not None and bot.goal.kind == "hotfix":
            bot.drop_goal()
        return False
    start_at = bot.repair_choice.setdefault("prod_meltdown", now + m.rng.uniform(*_NOTICE_LAVA_SEC))
    if now < start_at:
        return False
    points = {p.id: p for p in meltdown.points}
    etas = {p.id: m.walk_distance(bot, (p.x, p.y)) / NORMAL_SPEED for p in points.values()}
    post = _common_post(m, points, etas)
    if post is not None and (
        bot.goal is None or bot.goal.kind != "hotfix" or bot.goal.target_id != post
    ):
        return _go_hotfix(m, bot, points[post])
    if bot.goal is None or bot.goal.kind != "hotfix" or bot.goal.target_id not in points:
        weights = [math.exp(-etas[pid] / 4.0) + 0.05 for pid in points]
        choice = m.rng.choices(list(points), weights=weights)[0]
        return _go_hotfix(m, bot, points[choice])
    here = points[bot.goal.target_id]
    other = next(p for p in points.values() if p.id != here.id)
    # They call out who goes where, otherwise all of them would swap sides at once.
    heading_there = m.count_heading_for(other.id)
    if not near(bot.senses.xy, (here.x, here.y), 45.0):
        # Taken care of while walking: the free point needs somebody more.
        if (
            post is None
            and here.latched
            and not other.latched
            and heading_there < 2
            and etas[other.id] < meltdown.remaining_seconds
        ):
            return _go_hotfix(m, bot, other)
        return True
    if bot.hotfix_joined_at is None:
        bot.hotfix_joined_at = now
    colleagues = bot.senses.crowd_at((here.x, here.y))
    if post is None and here.latched and not other.latched:
        waited = now - bot.hotfix_joined_at
        if meltdown.solo_allowed or (
            colleagues > heading_there and waited > 0.8 and m.rng.random() < 0.35
        ):
            return _go_hotfix(m, bot, other)
    if not here.latched or here.expires_in < MELTDOWN_LATCH_SECONDS * 0.35:
        m.repair(bot, "prod_meltdown")
    return True


def _common_post(
    m: BotManager, points: dict[str, HotfixPoint], etas: dict[str, float]
) -> str | None:
    """With humans around, all bots care for one point only: the other one is
    what the humans are there for. None once time gets short, or among bots.
    Goes by who is publicly alive, so it says nothing about anybody's team."""
    room = m.room
    humans = {
        p.id
        for p in room.players.values()
        if not p.is_bot and p.is_connected and room.is_known_alive(p.id)
    }
    if not humans or room.meltdown.remaining_seconds <= LAVA_RESCUE_SEC:
        return None
    if m.hotfix_post is None:
        m.hotfix_post = min(etas, key=lambda pid: etas[pid])
    if points[m.hotfix_post].holder_id in humans:
        m.hotfix_post = next(pid for pid in points if pid != m.hotfix_post)
    return m.hotfix_post


def _go_hotfix(m: BotManager, bot: BotState, point: HotfixPoint) -> bool:
    bot.hotfix_joined_at = None
    return m.go(bot, Goal("hotfix", (point.x, point.y), target_id=point.id, reach=24.0))


def _alarm(m: BotManager, bot: BotState) -> bool:
    """Seen enough to call everybody into the war room, once per round."""
    if bot.goal is not None and bot.goal.kind == "meeting":
        return True
    if not m.room.players_with_meeting_left.get(bot.player_id, False):
        return False
    now = bot.senses.now
    ranked = bot.memory.ranking(bot.senses.others_alive(), now)
    if not ranked:
        return False
    score, suspect = ranked[0]
    if not bot.memory.has_hard_evidence(suspect, now) and score < _MEETING_SCORE:
        return False
    return m.go(bot, Goal("meeting", m.war_room_spot, reach=30.0))


def _repair(m: BotManager, bot: BotState) -> bool:
    room, now = m.room, bot.senses.now
    if bot.goal is not None and bot.goal.kind == "repair":
        broken = room.lights_off if bot.goal.sabotage_id == "lights_out" else room.comms_down
        if broken:
            return True
        bot.drop_goal()
    for sabotage_id, broken in (("comms_outage", room.comms_down), ("lights_out", room.lights_off)):
        if not broken:
            bot.repair_choice.pop(sabotage_id, None)
            continue
        spot = m.nearest(bot, room.repair_spots(sabotage_id))
        if spot is None:
            continue
        act_at = bot.repair_choice.get(sabotage_id)
        if act_at is None or now > act_at + _REPAIR_RETHINK_SEC:
            closeness = 1.15 - m.walk_distance(bot, spot) / 4000.0
            urgency = 0.15 if sabotage_id == "comms_outage" else 0.0  # nobody can work
            willing = bot.persona.helpful * min(1.0, max(0.25, closeness)) + urgency
            act_at = now + m.rng.uniform(*_NOTICE_ALERT_SEC)
            if m.rng.random() > willing:
                act_at += _REPAIR_RETHINK_SEC / 2  # let the others go first
            bot.repair_choice[sabotage_id] = act_at
        if now >= act_at:
            return m.go(bot, Goal("repair", spot, sabotage_id=sabotage_id, reach=30.0))
    return False


def _fear(m: BotManager, bot: BotState) -> bool:
    """Alone with somebody the bot distrusts: find an excuse to leave."""
    senses, now = bot.senses, bot.senses.now
    if bot.goal is not None and bot.goal.kind == "leave":
        return True
    if len(senses.people) != 1 or now - bot.fled_at < 20.0:
        return False
    stranger = senses.people[0]
    if not near(stranger.xy, senses.xy, 420.0):
        return False
    if bot.memory.suspicion(stranger.id, now) < _FEAR_SCORE:
        return False
    bot.fled_at = now
    m.emote(bot, "sus", chance=0.5)
    return m.go(bot, Goal("leave", m.place_with_people(bot), reach=40.0))


# --- the daily grind ---------------------------------------------------------------------


def pick_next(m: BotManager, bot: BotState) -> None:
    if maybe_consult_llm(m, bot):
        return
    if m.room.comms_down or m.rng.random() < BREAK_CHANCE:
        m.go(bot, m.hangout(bot))
        return
    choice = choose_task(m, bot)
    if choice is None:
        m.go(bot, m.hangout(bot))
        return
    m.go_to_task(bot, choice)


def choose_task(m: BotManager, bot: BotState) -> str | None:
    room, senses, me = m.room, bot.senses, bot.senses.me
    ids: list[str] = []
    weights: list[float] = []
    for task_id, task in room.tasks.items():
        if not senses.task_open(task) or task_id in bot.recently_failed_tasks:
            continue
        d = task.definition
        weight = 1.0 + (1.5 if task_id in me.assigned_task_ids else 0.0)
        if d.release_progress_reward:
            weight *= 1.4
        if d.incidents_change:
            weight *= 0.35 + room.incidents / 25.0
        if d.pipeline_stability_reward:
            weight *= 0.35 + (100 - room.pipeline_stability) / 25.0
        if d.coffee_level_set is not None:
            thirsty = me.coffee_energy < 25
            weight *= 6.0 if room.coffee_level == 0 else 3.0 if thirsty else 0.3
        weight /= 1.0 + m.walk_distance(bot, (task.x, task.y)) / 1400.0
        if senses.crowd_at((task.x, task.y)):
            weight *= 0.2
        ids.append(task_id)
        weights.append(weight)
    return m.rng.choices(ids, weights=weights)[0] if ids else None


def work_seconds(m: BotManager, bot: BotState, task_id: str) -> float:
    """How long a bot sits at a task. Chaos bots use the same clock."""
    d = m.room.tasks[task_id].definition
    me = bot.senses.me
    role = "developer" if bot.is_chaos else me.role
    speed = task_speed_multiplier(role, d.category, me.coffee_energy)
    return d.required_seconds * m.rng.uniform(*_WORK_FACTOR) * bot.persona.pace / speed


def arrive(m: BotManager, bot: BotState) -> None:
    goal = bot.goal
    assert goal is not None
    room = m.room
    if goal.kind == "task" and goal.task_id is not None:
        if room.comms_down:
            bot.drop_goal()
            return
        m.start_work(bot, work_seconds(m, bot, goal.task_id))
        return
    if goal.kind == "hotfix":
        m.stop(bot)
        return  # stays the goal, think() handles the latch
    bot.drop_goal()
    if goal.kind == "report" and goal.body_id is not None:
        m.report(bot, goal.body_id)
    elif goal.kind == "meeting":
        try:
            room.call_emergency_meeting(bot.player_id, rng=m.rng)
            bot.reported_now = False
        except GameRoomError:
            pass
    elif goal.kind == "repair" and goal.sabotage_id is not None:
        m.repair(bot, goal.sabotage_id)
    else:
        take_break(m, bot)


def take_break(m: BotManager, bot: BotState) -> None:
    bot.pause_sec = m.rng.uniform(*_BREAK_SEC) * bot.persona.pace
    if bot.senses.people:
        m.emote(bot, m.rng.choice(["coffee", "thumbs_up", "coffee"]), chance=0.25)


def finish_work(m: BotManager, bot: BotState) -> None:
    task_id = bot.target_task_id
    bot.drop_goal()
    bot.pause_sec = m.rng.uniform(*_PAUSE_SEC) * bot.persona.pace
    if task_id is not None and m.complete_task(bot, task_id) and task_id == "refill_coffee":
        m.emote(bot, "coffee", chance=0.5)
