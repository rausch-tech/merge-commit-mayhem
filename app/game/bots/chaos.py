"""How a chaos bot ruins the release without looking like it.

The cover is the default: it picks tasks and sits there exactly as a release
bot would, it just never finishes anything. On top of that:

- *Hunting.* Once the take-down is ready it looks for somebody alone, walks
  along, and strikes when nobody could be watching. It judges that with
  ``can_see`` from where it sees people or saw them a moment ago, so it can be
  wrong. Now and then a bold bot does not care.
- *Leaving.* Away from the body, through a vent if one is close and unwatched.
  Sometimes it reports the body itself.
- *Sabotage.* At the console, preferably unwatched, and then it keeps typing.
"""

from __future__ import annotations

import math
from typing import TYPE_CHECKING, Final

from app.game.balance import TAKEDOWN_COOLDOWN, TAKEDOWN_RADIUS
from app.game.bots import release
from app.game.bots.senses import Seen, near
from app.game.bots.state import BotState, Goal
from app.game.roles import chaos_count_for, role_by_id
from app.game.runtime import GameRoomError
from app.game.vision import Point

if TYPE_CHECKING:
    from app.game.bots.manager import BotManager

FIRST_HUNT_SEC: Final[tuple[float, float]] = (40.0, 75.0)
HUNT_BREAK_SEC: Final[tuple[float, float]] = (31.0, 65.0)  # between two hunts
MEETING_TRUCE_SEC: Final[tuple[float, float]] = (16.0, 34.0)
REFERENCE_VICTIMS: Final[int] = 4  # six players, one agent
FIRST_SABOTAGE_SEC: Final[tuple[float, float]] = (20.0, 45.0)
SABOTAGE_BREAK_SEC: Final[tuple[float, float]] = (22.0, 45.0)
SABOTAGE_DRIVE: Final[tuple[float, float]] = (0.7, 1.6)  # > 1: breaks more, hunts less
MELTDOWN_FROM_SEC: Final[float] = 60.0
SELF_REPORT_CHANCE: Final[float] = 0.14
BRAZEN_CHANCE: Final[float] = 0.10

_STRIKE_RANGE: Final[float] = TAKEDOWN_RADIUS * 0.9
_HUNT_RANGE: Final[float] = 700.0
_STALK_SEC: Final[float] = 14.0
_HESITATION_SEC: Final[tuple[float, float]] = (0.3, 1.0)
_WITNESS_MEMORY_SEC: Final[float] = 3.0
_VENT_RANGE: Final[float] = 750.0


def plan_round(m: BotManager, bot: BotState) -> None:
    """Some chaos bots mostly hunt, some mostly break things. The more agents
    there are and the fewer victims a majority takes, the longer each of them
    waits: a round should not be over before the second meeting."""
    agents = chaos_count_for(m.round_size)
    victims_needed = max(1, m.round_size - 2 * agents)
    drive = m.rng.uniform(*SABOTAGE_DRIVE)
    bot.hunt_pace = drive * agents**2.2 * REFERENCE_VICTIMS / victims_needed
    bot.sabotage_pace = agents / drive
    bot.hunt_from = m.rng.uniform(*FIRST_HUNT_SEC) * drive * agents**0.7
    bot.sabotage_at = m.rng.uniform(*FIRST_SABOTAGE_SEC) * bot.sabotage_pace


def after_meeting(m: BotManager, bot: BotState, now: float) -> None:
    bot.hunt_from = max(bot.hunt_from, now + m.rng.uniform(*MEETING_TRUCE_SEC))
    bot.sabotage_at = max(bot.sabotage_at, now + m.rng.uniform(6.0, 20.0))


def think(m: BotManager, bot: BotState) -> None:
    if _handle_bodies(m, bot):
        return
    if bot.goal is not None and bot.goal.kind in ("leave", "vent", "report"):
        return
    if _hunt(m, bot) or _sabotage(m, bot):
        return
    release.drop_stale_task(m, bot)
    if bot.goal is None and bot.pause_sec <= 0 and bot.work_remaining_sec <= 0:
        _pick_cover(m, bot)


# --- cover --------------------------------------------------------------------------


def _pick_cover(m: BotManager, bot: BotState) -> None:
    rng, room, now = m.rng, m.room, bot.senses.now
    if room.meltdown.active and "prod_meltdown" not in bot.repair_choice:
        # Look busy: run to a hotfix point like everybody else, then do nothing.
        bot.repair_choice["prod_meltdown"] = now
        if rng.random() < 0.55:
            point = rng.choice(room.meltdown.points)
            m.go(bot, Goal("hang", (point.x, point.y), reach=50.0))
            return
    if not room.meltdown.active:
        bot.repair_choice.pop("prod_meltdown", None)
    if _ready_to_strike(m, bot) and rng.random() < 0.55:
        # Prowl: go where somebody was seen last, the fewer people the better.
        spots = [
            (s.x, s.y)
            for pid, s in bot.memory.last_seen.items()
            if pid not in bot.senses.mates and len(s.company) <= 1 and now - s.at < 60
        ]
        if spots:
            m.go(bot, Goal("hang", rng.choice(spots), reach=60.0), fixed=False)
            if bot.goal is not None:
                return
    if rng.random() < 0.05 and _vent_away(m, bot, max_distance=400.0):
        return
    if room.comms_down or rng.random() < release.BREAK_CHANCE:
        m.go(bot, m.hangout(bot))
        return
    choice = release.choose_task(m, bot)
    if choice is None:
        m.go(bot, m.hangout(bot))
    else:
        m.go_to_task(bot, choice)


def arrive(m: BotManager, bot: BotState) -> None:
    goal = bot.goal
    assert goal is not None
    rng = m.rng
    if goal.kind == "task" and goal.task_id is not None:
        if m.room.comms_down:
            bot.drop_goal()
            return
        m.start_work(bot, release.work_seconds(m, bot, goal.task_id))
    elif goal.kind == "sabotage":
        # Type for a moment first. With somebody around, type a bit longer and
        # hope they leave.
        watched = watchers(bot, bot.senses.xy) > 0
        m.start_work(bot, rng.uniform(2.5, 5.5) if watched else rng.uniform(0.7, 1.8))
    elif goal.kind == "stalk":
        m.stop(bot)  # think() decides what happens at arm's length
    elif goal.kind == "vent":
        _enter_vent(m, bot)
    elif goal.kind == "report" and goal.body_id is not None:
        bot.drop_goal()
        m.report(bot, goal.body_id)
    else:
        bot.drop_goal()
        release.take_break(m, bot)


def finish_work(m: BotManager, bot: BotState) -> None:
    """Fake work just ends. No reward, no cooldown, and whoever paid attention
    can tell."""
    goal = bot.goal
    bot.drop_goal()
    if goal is not None and goal.kind == "sabotage" and goal.sabotage_id is not None:
        _trigger(m, bot, goal.sabotage_id)
        return
    bot.pause_sec = m.rng.uniform(0.8, 3.0) * bot.persona.pace


# --- take-down ------------------------------------------------------------------------


def _others(bot: BotState) -> list[Seen]:
    return [p for p in bot.senses.people if p.id not in bot.senses.mates]


def _ready_to_strike(m: BotManager, bot: BotState) -> bool:
    return (
        m.room.takedown_cooldowns.get(bot.player_id, 0.0) <= 0 and bot.senses.now >= bot.hunt_from
    )


def watchers(bot: BotState, spot: Point, target_id: str = "") -> int:
    """How many people could see ``spot``, as far as this bot can tell."""
    senses, now = bot.senses, bot.senses.now
    count = 0
    for p in _others(bot):
        if p.id != target_id and senses.could_watch(p.xy, spot):
            count += 1
    for pid, s in bot.memory.last_seen.items():
        if pid in senses.by_id or pid == target_id or pid in senses.mates:
            continue
        if now - s.at <= _WITNESS_MEMORY_SEC and senses.could_watch((s.x, s.y), spot):
            count += 1
    return count


def _hunt(m: BotManager, bot: BotState) -> bool:
    senses, rng, now = bot.senses, m.rng, bot.senses.now
    stalking = bot.goal is not None and bot.goal.kind == "stalk"
    if not _ready_to_strike(m, bot):
        if stalking:
            bot.drop_goal()
        return False
    if stalking:
        assert bot.goal is not None
        target = senses.by_id.get(bot.goal.target_id or "")
        if now > bot.goal.until or (target is None and not bot.path):
            _give_up(m, bot)
            return False
        if target is not None:
            _close_in(m, bot, target)
        return True
    lonely = [
        p
        for p in _others(bot)
        if near(p.xy, senses.xy, _HUNT_RANGE) and not watchers(bot, p.xy, p.id)
    ]
    if not lonely or rng.random() > 0.25 + 0.5 * bot.persona.bold:
        return False
    target = min(lonely, key=lambda p: math.dist(p.xy, senses.xy))
    bot.strike_at = None
    bot.brazen = rng.random() < BRAZEN_CHANCE * bot.persona.bold * 1.5
    bot.work_remaining_sec = 0.0
    bot.pause_sec = 0.0
    goal = Goal("stalk", target.xy, target_id=target.id, until=now + _STALK_SEC, reach=40.0)
    return m.go(bot, goal, fixed=False)


def _give_up(m: BotManager, bot: BotState) -> None:
    bot.drop_goal()
    bot.strike_at = None
    bot.hunt_from = bot.senses.now + m.rng.uniform(3.0, 9.0)


def _close_in(m: BotManager, bot: BotState, target: Seen) -> None:
    now = bot.senses.now
    assert bot.goal is not None
    watched = watchers(bot, target.xy, target.id) or watchers(bot, bot.senses.xy, target.id)
    if not near(target.xy, bot.senses.xy, _STRIKE_RANGE):
        bot.strike_at = None
        if watched and m.rng.random() < 0.15:
            _give_up(m, bot)
            return
        goal = bot.goal
        goal.spot = target.xy
        if not m.go(bot, goal, fixed=False):
            _give_up(m, bot)
        return
    m.stop(bot)
    bot.path = []
    if watched and not bot.brazen:
        bot.strike_at = None  # wait at arm's length until the coast is clear
        return
    if bot.strike_at is None:
        bot.strike_at = now + m.rng.uniform(*_HESITATION_SEC)
    if now >= bot.strike_at:
        _strike(m, bot, target)


def _strike(m: BotManager, bot: BotState, target: Seen) -> None:
    rng, now = m.rng, bot.senses.now
    bot.strike_at = None
    try:
        body = m.room.apply_takedown(bot.player_id, target.id)
    except GameRoomError:
        _give_up(m, bot)
        return
    bot.drop_goal()
    bot.settled_body_ids.add(body.id)
    bot.crime_room_id = m.room.layout.room_id_at(body.x, body.y)
    bot.crime_at = now
    bot.hunt_from = now + max(TAKEDOWN_COOLDOWN, rng.uniform(*HUNT_BREAK_SEC) * bot.hunt_pace)
    if rng.random() < SELF_REPORT_CHANCE:
        bot.self_report_at = now + rng.uniform(1.5, 4.0)
        bot.pause_sec = 5.0
        return
    if rng.random() < 0.7 and _vent_away(m, bot, max_distance=_VENT_RANGE):
        return
    m.go(bot, Goal("leave", m.place_with_people(bot, avoid=bot.crime_room_id), reach=60.0))


# --- bodies and vents ------------------------------------------------------------------


def _handle_bodies(m: BotManager, bot: BotState) -> bool:
    senses, rng, now = bot.senses, m.rng, bot.senses.now
    if bot.self_report_at is not None:
        mine = min(senses.bodies, key=lambda b: math.dist((b.x, b.y), senses.xy), default=None)
        if mine is None:
            bot.self_report_at = None
        elif now >= bot.self_report_at or _others(bot):
            bot.self_report_at = None
            bot.pause_sec = 0.0
            return m.go(
                bot, Goal("report", (mine.x, mine.y), body_id=mine.id, reach=46.0), fixed=False
            )
        else:
            return True
    for body in senses.bodies:
        spot = (body.x, body.y)
        caught_near_it = near(senses.xy, spot, 260.0) and any(
            senses.could_watch(p.xy, spot) for p in _others(bot)
        )
        if body.id in bot.settled_body_ids and not caught_near_it:
            continue
        key = f"{body.id}:seen" if caught_near_it else body.id
        if key in bot.settled_body_ids:
            continue
        bot.settled_body_ids.update((key, body.id))
        # Somebody comes in while the bot stands next to a body: shouting
        # first beats explaining later. Alone, walking on is usually safer.
        if rng.random() < (0.5 if caught_near_it else 0.25):
            goal = Goal("report", spot, body_id=body.id, reach=46.0)
            return m.go(bot, goal, fixed=False)
        away = m.place_with_people(bot, avoid=m.room.layout.room_id_at(*spot))
        return m.go(bot, Goal("leave", away, reach=60.0))
    return False


def _vent_away(m: BotManager, bot: BotState, max_distance: float) -> bool:
    vents = [v for v in m.room.layout.vents.values() if v.connected_to]
    if not vents:
        return False
    vent = min(vents, key=lambda v: m.walk_distance(bot, v.spot))
    if m.walk_distance(bot, vent.spot) > max_distance:
        return False
    return m.go(bot, Goal("vent", vent.spot, vent_id=vent.id, reach=30.0))


def _enter_vent(m: BotManager, bot: BotState) -> None:
    goal = bot.goal
    assert goal is not None
    bot.drop_goal()
    vent = m.room.layout.vents.get(goal.vent_id or "")
    leave = Goal("leave", m.place_with_people(bot, avoid=bot.crime_room_id), reach=60.0)
    if vent is None or (watchers(bot, vent.spot) and m.rng.random() > BRAZEN_CHANCE):
        m.go(bot, leave)
        return
    exits = [v for v in vent.connected_to if v in m.room.layout.vents]
    try:
        m.room.use_vent(bot.player_id, m.rng.choice(exits))
    except (GameRoomError, IndexError):
        m.go(bot, leave)
        return
    bot.pause_sec = m.rng.uniform(0.2, 0.8)


# --- sabotage -----------------------------------------------------------------------------


def _sabotage(m: BotManager, bot: BotState) -> bool:
    now = bot.senses.now
    if bot.goal is not None and bot.goal.kind == "sabotage":
        return True
    if now < bot.sabotage_at or bot.work_remaining_sec > 0:
        return False
    choice = _choose_sabotage(m, bot)
    if choice is None:
        bot.sabotage_at = now + m.rng.uniform(4.0, 9.0)
        return False
    spots = m.room.sabotage_spots(choice)
    spot = m.nearest(bot, spots) if m.rng.random() < 0.6 else m.rng.choice(spots or [None])
    if spot is None:
        bot.sabotage_at = now + 30.0
        return False
    bot.pause_sec = 0.0
    return m.go(bot, Goal("sabotage", m.stand_at(bot, spot), spot, sabotage_id=choice))


def _choose_sabotage(m: BotManager, bot: BotState) -> str | None:
    room, now = m.room, bot.senses.now
    if room.meltdown.active:
        return None
    strike_soon = room.takedown_cooldowns.get(bot.player_id, 0.0) < 12.0
    appeal = {
        "prod_meltdown": 1.2 if now >= MELTDOWN_FROM_SEC else 0.0,
        "lights_out": 0.0 if room.lights_off else 1.6 if strike_soon else 0.7,
        "comms_outage": 0.0 if room.comms_down else 0.9,
        "ci_cd_red": 0.8 + (100 - room.pipeline_stability) / 40.0,
        "merge_conflict_storm": 0.7 + room.incidents / 50.0,
        "flaky_tests": 0.7 + room.incidents / 50.0,
        "fake_customer_request": 0.3 + room.release_progress / 40.0,
        "coffee_outage": 0.0 if room.coffee_level == 0 else 0.7,
        "mandatory_meeting": 0.4,
    }
    options = [
        sid
        for sid in role_by_id(bot.senses.me.role).available_sabotages
        if sid in room.sabotages
        and room.sabotages[sid].cooldown_remaining <= 0
        and appeal.get(sid, 0.5) > 0
        and (not room.comms_down or sid == "comms_outage")
        and room.sabotage_spots(sid)
    ]
    if not options:
        return None
    return m.rng.choices(options, weights=[appeal.get(sid, 0.5) for sid in options])[0]


def _trigger(m: BotManager, bot: BotState, sabotage_id: str) -> None:
    rng, now = m.rng, bot.senses.now
    watched = watchers(bot, bot.senses.xy) > 0
    if m.room.sabotage_blocker(bot.player_id, sabotage_id) is not None or (
        watched and rng.random() < 0.4
    ):
        bot.sabotage_at = now + rng.uniform(6.0, 14.0)
        return
    m.room.apply_sabotage(bot.player_id, sabotage_id)
    bot.sabotage_at = now + rng.uniform(*SABOTAGE_BREAK_SEC) * bot.sabotage_pace
    # Good liars keep typing. Leaving on the spot is a mistake worth noticing.
    bot.pause_sec = rng.uniform(2.0, 4.5) if rng.random() < 0.75 else 0.0
