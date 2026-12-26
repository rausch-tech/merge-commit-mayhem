"""Per-bot scratch state: temperament, current goal, timers."""

from __future__ import annotations

import random
from dataclasses import dataclass, field
from typing import TYPE_CHECKING

from app.game.bots.memory import Memory
from app.game.bots.senses import Senses
from app.game.vision import Point

if TYPE_CHECKING:
    from app.game.bots.manager import BotManager
    from app.game.bots.meeting_talk import TalkState


@dataclass(frozen=True)
class Persona:
    """Rolled once per round, independent of the team, so a habit never gives
    a role away."""

    attention: float  # chance to notice a soft clue
    talkative: float
    careful: float  # multiplies the voting threshold
    gullible: float  # how much the word of others counts
    helpful: float  # drive to repair things
    bold: float  # chaos: appetite for risk
    pace: float  # multiplies work and break durations

    @classmethod
    def roll(cls, rng: random.Random) -> Persona:
        return cls(
            attention=rng.uniform(0.7, 0.95),
            talkative=rng.uniform(0.6, 1.0),
            careful=rng.uniform(0.75, 1.05),
            gullible=rng.uniform(0.6, 1.1),
            helpful=rng.uniform(0.5, 1.0),
            bold=rng.uniform(0.3, 1.0),
            pace=rng.uniform(0.85, 1.2),
        )


@dataclass
class Goal:
    """Where the bot is heading and why. ``spot`` is where it wants to stand,
    ``place`` the fixed map location next to it that navigation knows (equal to
    ``spot`` if not given)."""

    kind: str
    spot: Point
    place: Point | None = None
    task_id: str | None = None
    sabotage_id: str | None = None
    target_id: str | None = None
    body_id: str | None = None
    vent_id: str | None = None
    reach: float = 14.0
    until: float = float("inf")  # give up at this time


@dataclass
class BotState:
    player_id: str
    senses: Senses
    memory: Memory
    persona: Persona

    # body
    goal: Goal | None = None
    path: list[Point] = field(default_factory=list)
    work_remaining_sec: float = 0.0
    """Standing at the terminal, real or fake."""
    pause_sec: float = 0.0
    stuck_seconds: float = 0.0
    recently_failed_tasks: dict[str, float] = field(default_factory=dict)
    think_in: float = 0.0
    last_x: float = 0.0
    last_y: float = 0.0

    # reactions
    noticed_body_at: float | None = None
    repair_choice: dict[str, float] = field(default_factory=dict)
    """Sabotage id -> when to act on it. Infinity: somebody else will do it."""
    alarm: bool = False  # saw something that needs a meeting right now
    fled_at: float = -100.0
    hotfix_joined_at: float | None = None
    emote_ready_at: float = 0.0

    # chaos agenda
    hunt_pace: float = 1.0
    sabotage_pace: float = 1.0
    hunt_from: float = 0.0
    sabotage_at: float = 0.0
    strike_at: float | None = None
    brazen: bool = False  # strikes although somebody might be watching
    self_report_at: float | None = None
    settled_body_ids: set[str] = field(default_factory=set)
    """Bodies this chaos bot has made up its mind about."""
    crime_room_id: str | None = None
    crime_at: float = -1000.0

    # meeting
    talk: TalkState | None = None
    reported_now: bool = False
    was_alive: bool = True
    killer_id: str | None = None

    @property
    def is_chaos(self) -> bool:
        return self.senses.is_chaos

    @property
    def target_task_id(self) -> str | None:
        return self.goal.task_id if self.goal is not None else None

    def drop_goal(self) -> None:
        self.goal = None
        self.path = []
        self.work_remaining_sec = 0.0
        self.stuck_seconds = 0.0

    def alibi(self, m: BotManager) -> tuple[str | None, str | None]:
        """(room, task) this bot claims for the time before the meeting. The
        truth, unless the truth is a crime scene."""
        trail = [(at, room, task) for at, room, task in self.memory.own_trail if room is not None]
        if not trail:
            return self.senses.room_id, None
        now = self.senses.now
        _, room, task = trail[-1]
        task = next((t for at, r, t in reversed(trail) if r == room and t is not None), task)
        if self.crime_room_id is None or now - self.crime_at > 60 or room != self.crime_room_id:
            return room, task
        elsewhere = [(r, t) for _, r, t in reversed(trail) if r != self.crime_room_id]
        if elsewhere:
            return elsewhere[0]
        others = [r for r in m.room_titles if r != self.crime_room_id]
        return (m.rng.choice(others), None) if others else (room, task)
