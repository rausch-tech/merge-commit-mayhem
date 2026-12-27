"""BotManager: owns the bots of one room and drives them once per tick.

Bots are real Player rows (``Player.is_bot=True``) and act through the same
room API as humans, so every range check, cooldown and win condition applies to
them as well. The parts:

- ``senses``: what a single bot can perceive, the only source of facts
- ``memory``: sightings, evidence, suspicion
- ``release`` / ``chaos``: what to do next
- ``meeting_talk`` / ``phrases``: chat and votes
- ``navigation``: paths around furniture
- ``decision``: optional LLM that nominates the next task
- ``chat_writer``: optional LLM that phrases the lines in meetings

This module is the body: walking, working, being stuck, timers. Brains run a
few times per second and take turns, walking runs on every tick.

Bots skip mini-games. They stand at the task for about as long as a human needs
and then get the same reward. To bystanders real and fake work look the same.
"""

from __future__ import annotations

import concurrent.futures
import math
import random
import uuid
from collections.abc import Iterable, Sequence
from typing import TYPE_CHECKING, Final

from app.game.balance import MEETING_DURATION_SECONDS
from app.game.bots import chaos, meeting_talk, release
from app.game.bots.chat_writer import VOICES, ChatWriter
from app.game.bots.decision import DecisionState, tick_llm_cooldowns
from app.game.bots.memory import Memory
from app.game.bots.navigation import NavGrid, nav_for
from app.game.bots.senses import Senses, near
from app.game.bots.state import BotState, Goal, Persona
from app.game.llm import LLMClient
from app.game.models import InputState, Phase, Player
from app.game.runtime import GameRoomError
from app.game.sabotages import NORMAL_SPEED
from app.game.vision import Point

if TYPE_CHECKING:
    from app.game.game_room import GameRoom


# Curated bot names, recognisably bots (joke-flavored), so humans can spot
# them at a glance. One more than MAX_BOTS_PER_ROOM.
BOT_NAMES: Final[tuple[str, ...]] = (
    "Bot-Promptly",
    "Bot-Cursor-Sr.",
    "Bot-StackOverflow",
    "Bot-Junior",
    "Bot-Copilot",
    "Bot-Linter",
    "Bot-Pager",
    "Bot-Standup",
    "Bot-Rubberduck",
    "Bot-Cronjob",
)

THINK_INTERVAL_SEC: Final[float] = 0.25
_NORMAL_MAP_SPAN: Final[float] = 8000.0  # width + height
_STAND_RADIUS: Final[float] = 38.0  # how far from the exact spot a bot may stand
_PERSONAL_SPACE: Final[float] = 46.0
_EMOTE_PAUSE_SEC: Final[tuple[float, float]] = (14.0, 40.0)
_GREET_CHANCE: Final[float] = 0.35
_GREET_RADIUS: Final[float] = 420.0

# How long a bot may push against something without moving before it drops its
# goal. The grid knows the furniture, so this only catches odd corners and maps
# from the editor. Do not remove: without it a stuck bot pushes forever.
_STUCK_TIMEOUT_SEC: Final[float] = 1.2
# After dropping a task as unreachable, leave it alone for a while.
_FAILED_TASK_BLACKLIST_SEC: Final[float] = 8.0


class BotManager:
    """Per-room bot orchestrator. Owned by GameRoom.

    ``_bots`` maps player id to BotState and is the authority on who is a bot,
    ``Player.is_bot`` is the wire-visible mirror.
    """

    def __init__(self, room: GameRoom) -> None:
        self.room = room
        self._bots: dict[str, BotState] = {}
        # Owned per manager so tests and simulations can seed it.
        self.rng = random.Random()
        self.llm: LLMClient | None = None
        # The LLM client is synchronous. Its calls run here and the tick only
        # polls the futures: a 3 s timeout on the tick loop would freeze every
        # room on the server. Threads start lazily, empty rooms cost nothing.
        self.llm_executor = concurrent.futures.ThreadPoolExecutor(
            max_workers=4, thread_name_prefix="bot-llm"
        )
        self.decisions: dict[str, DecisionState] = {}
        # Shared by all rooms and with a pool of its own. None: templates only.
        self.chat_writer: ChatWriter | None = None
        self._voices: dict[str, str] = {}

        # Per round
        self.round_size = 0
        self._round_marker: object = None
        self.stuck_count = 0  # diagnostics for scripts/simulate_rounds.py
        self._sabotage_cooldowns: dict[str, float] = {}
        self.hotfix_post: str | None = None  # see release._common_post
        # Per meeting
        self._in_meeting = False
        self.next_line_at = 0.0
        self._ghost_lines: list[tuple[float, str]] = []
        self._used_phrases: set[str] = set()

    # --- wiring --------------------------------------------------------------

    def set_llm(self, client: LLMClient | None) -> None:
        """Wire (or unwire) the LLM provider. None falls back to the heuristic."""
        self.llm = client

    def set_chat_writer(self, writer: ChatWriter | None) -> None:
        self.chat_writer = writer

    def voice_of(self, bot_id: str) -> str:
        """How this bot writes. Fixed as long as it is in the room, and no two
        bots share one while there are enough."""
        if bot_id not in self._voices:
            # A copy of the generator: the real one must not notice.
            rng = random.Random()
            rng.setstate(self.rng.getstate())
            free = [v for v in VOICES if v not in self._voices.values()]
            self._voices[bot_id] = rng.choice(free or VOICES)
        return self._voices[bot_id]

    @property
    def nav(self) -> NavGrid:
        return nav_for(self.room.layout, self.room.map)

    def invalidate_graph(self) -> None:
        """The map changed. Grids are cached per layout, so there is nothing to
        drop, only something to prepare."""
        if self._bots:
            self._warm_up_navigation()

    def _warm_up_navigation(self) -> None:
        """In the background, for maps that were not there at server start."""
        nav = self.nav
        if not nav.warmed_up:
            nav.warmed_up = True
            self.llm_executor.submit(nav.warm_up)

    # --- lifecycle -----------------------------------------------------------

    def add_bot(self, *, name: str | None = None) -> Player:
        """Add a bot to the lobby as if it were a real player.

        Names default to the next unused entry in ``BOT_NAMES``. Raises
        ``GameRoomError`` if the room is full or not in the lobby.
        """
        room = self.room
        if room.phase is not Phase.LOBBY:
            raise GameRoomError(
                code="WRONG_PHASE", message="Bots lassen sich nur in der Lobby hinzufügen."
            )
        # `add_player` enforces room cap + name uniqueness.
        player = room.add_player(name or self._next_default_name())
        player.is_bot = True
        self._bots[player.id] = self._new_state(player.id)
        self._warm_up_navigation()
        return player

    def _new_state(self, bot_id: str) -> BotState:
        persona = Persona.roll(self.rng)
        size = self.room.map.size
        tempo = min(1.1, max(0.4, (size.width + size.height) / _NORMAL_MAP_SPAN))
        return BotState(
            player_id=bot_id,
            senses=Senses(self.room, bot_id),
            memory=Memory(self.rng, persona.attention, tempo),
            persona=persona,
        )

    def remove_bot(self, bot_id: str) -> None:
        """Remove a bot. Unknown ids are a no-op."""
        if bot_id not in self._bots:
            return
        self._forget(bot_id)
        self.room.remove_player(bot_id)

    def _forget(self, bot_id: str) -> None:
        self._bots.pop(bot_id, None)
        self.decisions.pop(bot_id, None)
        self._voices.pop(bot_id, None)

    def is_bot(self, player_id: str) -> bool:
        return player_id in self._bots

    def bot_ids(self) -> list[str]:
        return list(self._bots.keys())

    def bots(self) -> Iterable[BotState]:
        return self._bots.values()

    def state_for(self, bot_id: str) -> BotState | None:
        return self._bots.get(bot_id)

    def _next_default_name(self) -> str:
        used = {p.name for p in self.room.players.values()}
        for n in BOT_NAMES:
            if n not in used:
                return n
        return f"Bot-{uuid.uuid4().hex[:6]}"

    # --- shared lookups ----------------------------------------------------------

    @property
    def room_titles(self) -> dict[str, str]:
        return {a.id: a.title for a in self.room.layout.areas}

    def room_id_by_title(self, title: str) -> str | None:
        return next((a.id for a in self.room.layout.areas if a.title == title), None)

    @property
    def elapsed(self) -> float:
        """Seconds played, without meetings. The round clock everybody sees,
        only counting up."""
        from app.game.game_room import ROUND_SECONDS

        return ROUND_SECONDS - self.room.remaining_seconds

    @property
    def war_room_spot(self) -> Point:
        layout = self.room.layout
        index = next((i for i, a in enumerate(layout.areas) if a.id == layout.war_room_id), 0)
        return self.nav.room_centers[index]

    def pick(self, pool: Sequence[str]) -> str:
        """A template, preferring ones this room has not heard yet."""
        fresh = [p for p in pool if p not in self._used_phrases] or list(pool)
        choice = self.rng.choice(fresh)
        self._used_phrases.add(choice)
        return choice

    # --- per-tick driver -----------------------------------------------------

    def tick(self, dt: float) -> None:
        """Runs in PLAYING and MEETING, before anything else in the room."""
        if not self._bots:
            return
        room = self.room
        if room.tasks is not self._round_marker:  # start() creates a new dict
            self._begin_round()
        for bot_id in [b for b in self._bots if b not in room.players]:
            self._forget(bot_id)
        tick_llm_cooldowns(self.decisions, dt)
        if room.phase is Phase.MEETING:
            self._tick_meeting(dt)
        elif room.phase is Phase.PLAYING:
            self._spread_sabotage_news()
            if not room.meltdown.active:
                self.hotfix_post = None
            for bot in list(self._bots.values()):
                self._tick_one(bot, dt)
                if not self._playing():
                    return  # this bot called a meeting

    def _begin_round(self) -> None:
        room = self.room
        self._round_marker = room.tasks
        self.round_size = len(room.players)
        self.stuck_count = 0
        self._in_meeting = False
        self._used_phrases.clear()
        self.hotfix_post = None
        self._sabotage_cooldowns = {sid: s.cooldown_remaining for sid, s in room.sabotages.items()}
        for i, bot_id in enumerate(self._bots):
            if bot_id not in room.players:
                continue
            bot = self._bots[bot_id] = self._new_state(bot_id)
            bot.senses.begin_round()
            # Take turns: with a common beat all brains would run on one tick.
            bot.think_in = THINK_INTERVAL_SEC * (i % 5) / 5
            bot.pause_sec = self.rng.uniform(0.3, 2.5)
            bot.emote_ready_at = self.rng.uniform(5.0, 40.0)
            bot.memory.gut = {
                p.id: self.rng.uniform(0.0, 0.7) for p in room.players.values() if p.id != bot_id
            }
            if bot.is_chaos:
                chaos.plan_round(self, bot)

    def _spread_sabotage_news(self) -> None:
        """Sabotage cooldowns are on everybody's screen. One that jumps up means
        it was just triggered, so think about who stood where."""
        room = self.room
        for sid, sabotage in room.sabotages.items():
            before = self._sabotage_cooldowns.get(sid, 0.0)
            self._sabotage_cooldowns[sid] = sabotage.cooldown_remaining
            if sabotage.cooldown_remaining <= before:
                continue
            spots = room.sabotage_spots(sid)
            for bot in self._bots.values():
                if room.players[bot.player_id].is_alive and not bot.is_chaos:
                    left = bot.senses.chaos_left(self.round_size)
                    bot.senses.now = self.elapsed
                    bot.memory.on_sabotage(bot.senses, sid, spots, left)

    def _playing(self) -> bool:
        return self.room.phase is Phase.PLAYING

    # --- one bot ----------------------------------------------------------------

    def _tick_one(self, bot: BotState, dt: float) -> None:
        player = self.room.players[bot.player_id]
        if not player.is_alive:
            if bot.was_alive:
                self._die(bot)
            player.input_state = InputState()
            return
        for task_id in list(bot.recently_failed_tasks):
            bot.recently_failed_tasks[task_id] -= dt
            if bot.recently_failed_tasks[task_id] <= 0:
                del bot.recently_failed_tasks[task_id]
        self._check_stuck(player, bot, dt)
        bot.pause_sec = max(0.0, bot.pause_sec - dt)
        bot.think_in -= dt
        if bot.think_in <= 0:
            bot.think_in += THINK_INTERVAL_SEC
            self._think(bot)
            if not self._playing():
                return
        self._act(player, bot, dt)

    def _think(self, bot: BotState) -> None:
        room, now = self.room, self.elapsed
        bot.senses.refresh(now)
        bot.memory.observe(
            bot.senses,
            [v.spot for v in room.layout.vents.values()],
            room.tasks,
            watch_work=not room.meltdown.active,
        )
        trail = bot.memory.own_trail
        task_id = bot.target_task_id if bot.work_remaining_sec > 0 else None
        if not trail or trail[-1][1:] != (bot.senses.room_id, task_id):
            trail.append((now, bot.senses.room_id, task_id))
        if self.rng.random() < 0.02:
            bot.memory.forget(now)
        self._answer_emotes(bot)
        (chaos if bot.is_chaos else release).think(self, bot)

    def _act(self, player: Player, bot: BotState, dt: float) -> None:
        if bot.work_remaining_sec > 0:
            self.stop(bot)
            bot.work_remaining_sec -= dt
            if bot.work_remaining_sec <= 0:
                (chaos if bot.is_chaos else release).finish_work(self, bot)
            return
        if bot.goal is None or bot.pause_sec > 0 and bot.goal.kind != "stalk":
            self.stop(bot)
            return
        if not bot.path:
            self.stop(bot)
            if near((player.x, player.y), bot.goal.spot, bot.goal.reach + 12.0):
                (chaos if bot.is_chaos else release).arrive(self, bot)
            return
        self._walk(player, bot, dt)

    def _die(self, bot: BotState) -> None:
        """Last look around: whoever is at arm's length did it."""
        bot.was_alive = False
        me = self.room.players[bot.player_id]
        close = [p for p in bot.senses.people if near(p.xy, (me.x, me.y), 160.0)]
        if len(close) == 1 and bot.player_id not in self.room.voted_out_ids:
            bot.killer_id = close[0].id
        bot.drop_goal()

    # --- walking -----------------------------------------------------------------

    def go(self, bot: BotState, goal: Goal, *, fixed: bool = True) -> bool:
        """Head for ``goal``. ``fixed`` places use the cached distance fields,
        anything else (a person, a body) a short search."""
        player = self.room.players[bot.player_id]
        here = (player.x, player.y)
        if near(here, goal.spot, goal.reach):
            path: list[Point] | None = []
        elif fixed:
            path = self.nav.path_to_place(here, goal.place or goal.spot, self.rng, stand=goal.spot)
        else:
            path = self.nav.path_to_point(here, goal.spot)
        if path is None:
            return False
        if goal is not bot.goal:
            bot.stuck_seconds = 0.0
            bot.work_remaining_sec = 0.0
            if goal.kind != "hang":
                bot.pause_sec = 0.0
        bot.goal = goal
        bot.path = path
        if path == [] and goal.kind != "stalk":
            # Arrive on the next step instead of deep inside a decision.
            self.stop(bot)
        return True

    def go_to_task(self, bot: BotState, task_id: str) -> bool:
        task = self.room.tasks.get(task_id)
        if task is None:
            return False
        place = (task.x, task.y)
        if self.go(bot, Goal("task", self.stand_at(bot, place), place, task_id=task_id)):
            return True
        bot.recently_failed_tasks[task_id] = _FAILED_TASK_BLACKLIST_SEC
        return False

    def _walk(self, player: Player, bot: BotState, dt: float) -> None:
        """Turn the next waypoint into WASD. One tick covers several pixels, so
        anything closer than half a step counts as reached, otherwise the bot
        would jitter around the line."""
        slack = 0.55 * NORMAL_SPEED * dt + 1.0
        if bot.stuck_seconds > 0:
            slack = 3.0  # caught on a corner: line up exactly
        goal = bot.goal
        assert goal is not None
        while bot.path:
            wx, wy = bot.path[0]
            last = len(bot.path) == 1
            dx, dy = wx - player.x, wy - player.y
            if last and dx * dx + dy * dy <= goal.reach * goal.reach:
                bot.path = []
                self.stop(bot)
                return
            if abs(dx) > slack or abs(dy) > slack:
                player.input_state = InputState(
                    up=dy < -slack, down=dy > slack, left=dx < -slack, right=dx > slack
                )
                return
            bot.path.pop(0)
        self.stop(bot)

    def stop(self, bot: BotState) -> None:
        player = self.room.players[bot.player_id]
        keys = player.input_state
        if keys.up or keys.down or keys.left or keys.right:
            player.input_state = InputState()

    def _check_stuck(self, player: Player, bot: BotState, dt: float) -> None:
        """Keys pressed on the last tick but no progress: count, then give up
        on the goal and try something else."""
        keys = player.input_state
        pushing = keys.up or keys.down or keys.left or keys.right
        moved = abs(player.x - bot.last_x) + abs(player.y - bot.last_y) > 1.0
        bot.last_x, bot.last_y = player.x, player.y
        if not pushing or moved:
            bot.stuck_seconds = 0.0
            return
        bot.stuck_seconds += dt
        if bot.stuck_seconds < _STUCK_TIMEOUT_SEC:
            return
        self.stuck_count += 1
        if bot.target_task_id is not None:
            bot.recently_failed_tasks[bot.target_task_id] = _FAILED_TASK_BLACKLIST_SEC
        bot.drop_goal()
        self.stop(bot)

    # --- places -------------------------------------------------------------------

    def walk_distance(self, bot: BotState, place: Point) -> float:
        player = self.room.players[bot.player_id]
        return self.nav.distance((player.x, player.y), place)

    def nearest(self, bot: BotState, places: Iterable[Point]) -> Point | None:
        return min(places, key=lambda p: self.walk_distance(bot, p), default=None)

    def stand_at(self, bot: BotState, spot: Point) -> Point:
        """A place next to ``spot`` that is not taken, so bots do not pile up."""
        layout = self.room.layout
        for _ in range(6):
            angle = self.rng.uniform(0.0, 2 * math.pi)
            radius = _STAND_RADIUS * self.rng.random() ** 0.5
            p = (spot[0] + radius * math.cos(angle), spot[1] + radius * math.sin(angle))
            if not layout.is_free(*p) or any(
                near(o.xy, p, _PERSONAL_SPACE) for o in bot.senses.people
            ):
                continue
            if self.nav.walkable_line(spot, p):
                return p
        return spot

    def hangout(self, bot: BotState) -> Goal:
        """Take a break in some room. Kitchen and war room are popular."""
        layout = self.room.layout
        spots = self.nav.room_centers
        weights = []
        for area, spot in zip(layout.areas, spots, strict=True):
            popular = 2.0 if area.id == layout.war_room_id or "kitchen" in area.id else 1.0
            weights.append(popular / (1.0 + self.walk_distance(bot, spot) / 1200.0))
        spot = self.rng.choices(spots, weights=weights)[0]
        for _ in range(4):
            p = (spot[0] + self.rng.uniform(-160, 160), spot[1] + self.rng.uniform(-160, 160))
            if layout.is_free(*p) and self.nav.walkable_line(spot, p):
                return Goal("hang", p, spot, reach=40.0)
        return Goal("hang", spot, reach=40.0)

    def place_with_people(self, bot: BotState, avoid: str | None = None) -> Point:
        """Somewhere else, preferably where this bot saw a crowd last."""
        layout, now = self.room.layout, bot.senses.now
        here = bot.senses.room_id
        spots = []
        weights = []
        for area, spot in zip(layout.areas, self.nav.room_centers, strict=True):
            if area.id in (avoid, here):
                continue
            crowd = sum(
                1 for s in bot.memory.last_seen.values() if s.room_id == area.id and now - s.at < 40
            )
            spots.append(spot)
            weights.append(1.0 + 1.5 * crowd)
        return self.rng.choices(spots, weights=weights)[0] if spots else self.war_room_spot

    def count_heading_for(self, hotfix_id: str) -> int:
        """Living bots on their way to a hotfix point or already standing there."""
        return sum(
            self.room.players[b.player_id].is_alive
            and b.goal is not None
            and b.goal.kind == "hotfix"
            and b.goal.target_id == hotfix_id
            for b in self._bots.values()
        )

    # --- actions --------------------------------------------------------------------

    def start_work(self, bot: BotState, seconds: float) -> None:
        """Stand still and look busy. The timer lives here and not in
        ``task.per_player_progress``: that would finish on its own clock."""
        self.stop(bot)
        bot.work_remaining_sec = seconds
        self.room.mark_busy(bot.player_id, seconds)

    def complete_task(self, bot: BotState, task_id: str) -> bool:
        """What a won mini-game does for a human: reward, cooldown, counter."""
        task = self.room.tasks.get(task_id)
        if task is None or task.status == "cooldown":
            return False
        self.room._tasks_ctl.finish(bot.player_id, task, announce=True)
        return True

    def repair(self, bot: BotState, sabotage_id: str) -> None:
        try:
            self.room.repair_sabotage(bot.player_id, sabotage_id)
        except GameRoomError:
            pass  # somebody was faster

    def report(self, bot: BotState, body_id: str) -> None:
        bot.reported_now = True
        try:
            self.room.apply_report_body(bot.player_id, body_id)
        except GameRoomError:
            bot.reported_now = False

    def emote(self, bot: BotState, emote: str, *, chance: float = 1.0) -> None:
        now = self.elapsed
        if now < bot.emote_ready_at or self.rng.random() > chance:
            return
        bot.emote_ready_at = now + self.rng.uniform(*_EMOTE_PAUSE_SEC)
        try:
            self.room.send_emote(bot.player_id, emote)
        except GameRoomError:
            pass

    def _answer_emotes(self, bot: BotState) -> None:
        """Wave back. The pause between emotes keeps two bots from waving at
        each other forever."""
        for p in bot.senses.people:
            if p.emote is None or not near(p.xy, bot.senses.xy, _GREET_RADIUS):
                continue
            reply = {"help": "thumbs_up", "sus": "thumbs_down"}.get(p.emote, p.emote)
            self.emote(bot, reply, chance=_GREET_CHANCE * THINK_INTERVAL_SEC)
            return
        if self.room.meltdown.active:
            self.emote(bot, "fire", chance=0.006)

    # --- meetings --------------------------------------------------------------------

    def _tick_meeting(self, dt: float) -> None:
        room = self.room
        if not self._in_meeting:
            self._begin_meeting()
        clock = MEETING_DURATION_SECONDS - room.meeting_remaining_seconds
        for bot in list(self._bots.values()):
            if room.players[bot.player_id].is_alive:
                meeting_talk.tick(self, bot, clock, dt)
        while self._ghost_lines and clock >= self._ghost_lines[0][0]:
            _, bot_id = self._ghost_lines.pop(0)
            ghost = self._bots.get(bot_id)
            if ghost is not None:
                room.post_chat(bot_id, meeting_talk.ghost_line(self, ghost))

    def _begin_meeting(self) -> None:
        room = self.room
        self._in_meeting = True
        self.next_line_at = 0.0
        self._ghost_lines = []
        for bot in self._bots.values():
            player = room.players[bot.player_id]
            bot.reported_now = bot.reported_now and room.meeting_caller_id == bot.player_id
            if player.is_alive:
                bot.senses.now = self.elapsed
                bot.drop_goal()
                bot.pause_sec = 0.0
                meeting_talk.begin(self, bot)
            else:
                fresh = bot.was_alive
                if fresh:
                    self._die(bot)
                if fresh or bot.killer_id is None and self.rng.random() < 0.3:
                    self._ghost_lines.append((self.rng.uniform(4.0, 25.0), bot.player_id))
        self._ghost_lines.sort()

    def end_meeting(self) -> None:
        """Called in the moment of the verdict, while its result is still there."""
        if not self._in_meeting:
            return
        self._in_meeting = False
        for bot in self._bots.values():
            meeting_talk.learn_from_verdict(self, bot)
            meeting_talk.drop_draft(bot)
            bot.talk = None
            bot.reported_now = False
            bot.noticed_body_at = None
            bot.self_report_at = None
            bot.strike_at = None
            bot.memory.lose_track()
            bot.pause_sec = self.rng.uniform(0.2, 2.0)
            if bot.is_chaos:
                now = self.elapsed
                chaos.after_meeting(self, bot, now)
