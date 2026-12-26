"""What one bot may know. The only door between game state and bot brains.

A bot sits where a human sits: it sees people and bodies in its line of sight,
the public numbers everybody has on screen, and its own private values. Brains
(``release``, ``chaos``, ``memory``, ``meeting_talk``) never read the team, the
role, the life sign or the position of somebody else from the room. They ask
here, and here everything runs through ``room.perception`` and
``room.is_known_alive``. ``tests/test_bots_knowledge.py`` guards this.
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import TYPE_CHECKING

from app.game.balance import VISION_RADIUS_LIGHTS_OUT, VISION_RADIUS_RELEASE
from app.game.models import Player
from app.game.roles import chaos_count_for
from app.game.runtime import Body, TaskRuntime
from app.game.tasks import TASK_INTERACTION_RADIUS
from app.game.vision import Point, can_see

if TYPE_CHECKING:
    from app.game.game_room import GameRoom


@dataclass(slots=True, frozen=True)
class Seen:
    """Somebody in sight right now, exactly as ``game_state.players`` shows them."""

    id: str
    name: str
    x: float
    y: float
    room_id: str | None
    busy: bool
    emote: str | None

    @property
    def xy(self) -> Point:
        return (self.x, self.y)


def near(a: Point, b: Point, radius: float) -> bool:
    return (a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2 <= radius * radius


class Senses:
    def __init__(self, room: GameRoom, bot_id: str) -> None:
        self._room = room
        self.bot_id = bot_id
        self.now: float = 0.0
        self.people: list[Seen] = []
        self.by_id: dict[str, Seen] = {}
        self.bodies: list[Body] = []
        self.room_id: str | None = None
        self.mates: frozenset[str] = frozenset()

    # --- snapshot --------------------------------------------------------------

    def begin_round(self) -> None:
        """Chaos agents know each other. Nobody else knows any role."""
        room = self._room
        if self.me.team == "chaos_agents":
            self.mates = frozenset(
                p.id
                for p in room.players.values()
                if p.team == "chaos_agents" and p.id != self.bot_id
            )
        else:
            self.mates = frozenset()

    def refresh(self, now: float) -> None:
        room = self._room
        me = self.me
        visible = room.perception.visible_player_ids(self.bot_id)
        self.now = now
        self.room_id = room.layout.room_id_at(me.x, me.y)
        self.people = [
            Seen(
                p.id,
                p.name,
                p.x,
                p.y,
                room.layout.room_id_at(p.x, p.y),
                room.social.is_busy(p.id),
                room.social.emote_for(p.id),
            )
            for p in room.players.values()
            if p.id in visible
        ]
        self.by_id = {p.id: p for p in self.people}
        self.bodies = room.perception.visible_bodies(self.bot_id) if room.bodies else []

    def sees(self, point: Point) -> bool:
        return self._room.perception.sees_point(self.bot_id, *point)

    # --- myself ----------------------------------------------------------------

    @property
    def me(self) -> Player:
        return self._room.players[self.bot_id]

    @property
    def xy(self) -> Point:
        me = self.me
        return (me.x, me.y)

    @property
    def is_chaos(self) -> bool:
        return self.me.team == "chaos_agents"

    # --- public knowledge --------------------------------------------------------

    def others_alive(self) -> list[str]:
        """Everybody not publicly dead. An undiscovered victim is still in here."""
        return [
            pid
            for pid in self._room.players
            if pid != self.bot_id and self._room.is_known_alive(pid)
        ]

    def name_of(self, player_id: str) -> str:
        player = self._room.players.get(player_id)
        return player.name if player is not None else "jemand"

    def names(self) -> dict[str, str]:
        return {p.id: p.name for p in self._room.players.values()}

    def chaos_left(self, round_size: int) -> int:
        """The headcount per lobby size is common knowledge, and every vote
        result says whether it hit a chaos agent."""
        room = self._room
        caught = sum(
            1
            for pid in room.voted_out_ids
            if pid in room.players and room.players[pid].team == "chaos_agents"
        )
        return max(1, chaos_count_for(round_size) - caught)

    def task_open(self, task: TaskRuntime) -> bool:
        """Cooldowns are public, foreign work is not. So no peeking at
        ``in_progress``."""
        return task.status != "cooldown"

    def crowd_at(self, spot: Point) -> int:
        return sum(1 for p in self.people if near(p.xy, spot, TASK_INTERACTION_RADIUS + 20))

    # --- judging what others can see ------------------------------------------------

    def could_watch(self, watcher_xy: Point, spot: Point) -> bool:
        """Would somebody standing at ``watcher_xy`` see ``spot``?"""
        room = self._room
        radius = VISION_RADIUS_LIGHTS_OUT if room.lights_off else VISION_RADIUS_RELEASE
        return can_see(watcher_xy, spot, radius, room.layout.sight_walls)
