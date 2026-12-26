"""What a bot remembers, and what it makes of it.

Everything in here comes from ``Senses`` (seen by this bot), from public events
(a sabotage went off, a death was announced) or from the meeting chat. Notes
fade: sightings are gone after a while, evidence loses half its weight every
couple of minutes. Bots also overlook things and mix people up now and then.

Suspicion is a plain score. 0 is "no idea", around 1.5 a bot starts to vote,
hard evidence (seen with its own eyes) is far above that.
"""

from __future__ import annotations

import random
from collections import deque
from collections.abc import Iterable
from dataclasses import dataclass, field
from typing import Final

from app.game.balance import TAKEDOWN_RADIUS
from app.game.bots.senses import Seen, Senses, near
from app.game.runtime import TaskRuntime
from app.game.tasks import TASK_INTERACTION_RADIUS
from app.game.vision import Point

FORGET_SIGHTING_AFTER: Final[float] = 100.0
SOFT_HALF_LIFE: Final[float] = 130.0
CHAT_HALF_LIFE: Final[float] = 90.0
HARD_HALF_LIFE: Final[float] = 900.0
HARD_WEIGHT: Final[float] = 4.0

_SNAPSHOT_GAP: Final[float] = 0.35  # older than this and "a moment ago" is a guess
_WALK_REACH: Final[float] = 95.0  # what a sprint covers between two looks
_AT_VENT: Final[float] = 40.0
_COMPANY_RADIUS: Final[float] = 280.0
_NEAR_BODY_RADIUS: Final[float] = 300.0
_CONSOLE_RADIUS: Final[float] = 110.0
_CONSOLE_WINDOW: Final[float] = 5.0
_BODY_ROOM_WINDOW: Final[float] = 25.0
_LAST_WITH_WINDOW: Final[float] = 75.0
_FAKE_WORK_MIN: Final[float] = 3.0
_MIX_UP_CHANCE: Final[float] = 0.12
_CAPS: Final[dict[str, float]] = {"chat": 1.5, "console": 1.1, "fake_work": 0.6, "real_work": 0.8}
"""Hearing or seeing the same kind of thing again convinces only so far."""


@dataclass(slots=True, frozen=True)
class Sighting:
    at: float
    x: float
    y: float
    room_id: str | None
    company: tuple[str, ...]


@dataclass(slots=True)
class Evidence:
    kind: str
    suspect_id: str
    weight: float
    at: float
    half_life: float = SOFT_HALF_LIFE
    key: str = ""
    room_id: str | None = None
    victim: str = ""
    sabotage_id: str = ""

    def worth(self, now: float) -> float:
        return self.weight * 0.5 ** (max(0.0, now - self.at) / self.half_life)


@dataclass
class Memory:
    rng: random.Random
    attention: float = 0.85  # chance to notice a soft clue at all
    tempo: float = 1.0
    """Map size relative to a normal one. "Was here 20 seconds ago" means little
    where twenty seconds are enough to cross the whole building."""
    last_seen: dict[str, Sighting] = field(default_factory=dict)
    trail: deque[tuple[float, str, str | None]] = field(default_factory=lambda: deque(maxlen=160))
    """(time, player, room), one entry per room change."""
    own_trail: deque[tuple[float, str | None, str | None]] = field(
        default_factory=lambda: deque(maxlen=40)
    )
    """(time, room, task) of the bot itself: the raw material for an alibi."""
    evidence: list[Evidence] = field(default_factory=list)
    gut: dict[str, float] = field(default_factory=dict)
    _before: dict[str, Seen] = field(default_factory=dict)
    _before_at: float = -10.0
    _before_view: tuple[Point, ...] = ()
    _known_bodies: set[str] = field(default_factory=set)
    _known_deaths: set[str] = field(default_factory=set)
    _work_since: dict[str, tuple[float, str]] = field(default_factory=dict)

    # --- score -------------------------------------------------------------------

    def suspicion(self, player_id: str, now: float) -> float:
        totals: dict[str, float] = {}
        for item in self.evidence:
            if item.suspect_id == player_id:
                totals[item.kind] = totals.get(item.kind, 0.0) + item.worth(now)
        score = self.gut.get(player_id, 0.0)
        for kind, total in totals.items():
            cap = _CAPS.get(kind)
            score += total if cap is None else max(-cap, min(cap, total))
        return max(-2.0, score)

    def ranking(self, player_ids: Iterable[str], now: float) -> list[tuple[float, str]]:
        scored = [(self.suspicion(pid, now), pid) for pid in player_ids]
        scored.sort(key=lambda s: -s[0])
        return scored

    def best_evidence(self, player_id: str, now: float) -> Evidence | None:
        """The strongest thing this bot could say about somebody. Hearsay does
        not count, repeating the chat is not an observation."""
        own = [
            e
            for e in self.evidence
            if e.suspect_id == player_id and e.kind != "chat" and e.weight > 0
        ]
        return max(own, key=lambda e: e.worth(now), default=None)

    def has_hard_evidence(self, player_id: str, now: float) -> bool:
        return any(
            e.suspect_id == player_id and e.kind != "chat" and e.worth(now) >= HARD_WEIGHT * 0.7
            for e in self.evidence
        )

    def note(
        self,
        kind: str,
        suspect_id: str,
        weight: float,
        at: float,
        *,
        key: str = "",
        half_life: float = SOFT_HALF_LIFE,
        lookalikes: Iterable[str] = (),
        room_id: str | None = None,
        victim: str = "",
        sabotage_id: str = "",
    ) -> None:
        """Remember a clue. The same clue (kind and key) counts once per suspect."""
        soft = abs(weight) < HARD_WEIGHT and kind != "chat"
        if soft and weight > 0:
            weight *= self.tempo**1.3  # small map: everybody is everywhere
        if soft and self.rng.random() > self.attention:
            return
        if soft and self.rng.random() < _MIX_UP_CHANCE:
            others = [pid for pid in lookalikes if pid != suspect_id]
            if others:
                suspect_id = self.rng.choice(others)
        for item in self.evidence:
            if item.kind == kind and item.key == key and item.suspect_id == suspect_id:
                if abs(weight) > abs(item.worth(at)):
                    item.weight, item.at = weight, at
                return
        self.evidence.append(
            Evidence(kind, suspect_id, weight, at, half_life, key, room_id, victim, sabotage_id)
        )

    # --- looking around --------------------------------------------------------------

    def observe(
        self,
        senses: Senses,
        vents: Iterable[Point],
        tasks: dict[str, TaskRuntime],
        *,
        watch_work: bool = True,
    ) -> None:
        now = senses.now
        fresh = now - self._before_at <= _SNAPSHOT_GAP
        if fresh:
            self._watch_vents(senses, vents)
        for body in senses.bodies:
            if body.id not in self._known_bodies:
                self._known_bodies.add(body.id)
                self._see_body(senses, body.id, (body.x, body.y), body.victim_name, fresh)
        if watch_work:
            self._watch_work(senses, tasks, fresh)
        else:
            self._work_since.clear()
        for p in senses.people:
            company = tuple(
                o.id
                for o in senses.people
                if o.id != p.id and o.room_id == p.room_id and near(o.xy, p.xy, _COMPANY_RADIUS)
            )
            before = self.last_seen.get(p.id)
            if before is None or before.room_id != p.room_id or now - before.at > 15:
                self.trail.append((now, p.id, p.room_id))
            self.last_seen[p.id] = Sighting(now, p.x, p.y, p.room_id, company)
        self._before = senses.by_id
        self._before_at = now
        self._before_view = tuple(v for v in vents if self._full_view(senses, v))

    def _full_view(self, senses: Senses, spot: Point) -> bool:
        """True if nobody could walk away from ``spot`` between two looks
        without being seen: the surroundings are in plain sight too."""
        x, y = spot
        r = _WALK_REACH + _AT_VENT
        return all(senses.sees(p) for p in ((x, y), (x + r, y), (x - r, y), (x, y + r), (x, y - r)))

    def _watch_vents(self, senses: Senses, vents: Iterable[Point]) -> None:
        """People do not dissolve next to a vent, nor do they pop up there."""
        bodies = {b.victim_name for b in senses.bodies}
        present = set(senses.others_alive())
        for vent in vents:
            if vent not in self._before_view or not self._full_view(senses, vent):
                continue
            for p in self._before.values():
                gone = p.id not in senses.by_id or not near(
                    senses.by_id[p.id].xy, p.xy, _WALK_REACH * 2.5
                )
                if not gone or p.id not in present or p.name in bodies:
                    continue
                if near(p.xy, vent, _AT_VENT):
                    self._note_vent(p.id, senses)
            for p in senses.people:
                if p.id not in self._before and near(p.xy, vent, 25.0):
                    self._note_vent(p.id, senses)

    def _note_vent(self, player_id: str, senses: Senses) -> None:
        self.note(
            "vent", player_id, 6.0, senses.now, half_life=HARD_HALF_LIFE, room_id=senses.room_id
        )

    def _see_body(
        self, senses: Senses, body_id: str, spot: Point, victim_name: str, fresh: bool
    ) -> None:
        now = senses.now
        room_id = next((p.room_id for p in senses.people if near(p.xy, spot, 60)), senses.room_id)
        victim_was_alive = fresh and any(p.name == victim_name for p in self._before.values())
        if victim_was_alive:
            reach = TAKEDOWN_RADIUS + _WALK_REACH
            close = [p.id for p in senses.people if near(p.xy, spot, reach)]
            close = close or [
                p.id
                for p in self._before.values()
                if p.name != victim_name and near(p.xy, spot, reach)
            ]
            for suspect_id in close:
                self.note(
                    "kill",
                    suspect_id,
                    8.0 if len(close) == 1 else 2.8,
                    now,
                    key=body_id,
                    half_life=HARD_HALF_LIFE if len(close) == 1 else SOFT_HALF_LIFE,
                    room_id=room_id,
                    victim=victim_name,
                )
            return
        for p in senses.people:
            distance = ((p.x - spot[0]) ** 2 + (p.y - spot[1]) ** 2) ** 0.5
            if distance <= _NEAR_BODY_RADIUS:
                self.note(
                    "near_body",
                    p.id,
                    1.9 - distance / _NEAR_BODY_RADIUS,
                    now,
                    key=victim_name,
                    lookalikes=senses.by_id,
                    room_id=room_id,
                    victim=victim_name,
                )

    def _watch_work(self, senses: Senses, tasks: dict[str, TaskRuntime], fresh: bool) -> None:
        """Work that ends with the task still open was no work. Work that sends
        the task into its cooldown was real."""
        now = senses.now
        for p in senses.people:
            started = self._work_since.get(p.id)
            if p.busy:
                if started is None:
                    task_id = next(
                        (
                            t.definition.id
                            for t in tasks.values()
                            if senses.task_open(t)
                            and near(p.xy, (t.x, t.y), TASK_INTERACTION_RADIUS)
                        ),
                        None,
                    )
                    if task_id is not None:
                        self._work_since[p.id] = (now, task_id)
                continue
            if started is None:
                continue
            del self._work_since[p.id]
            since, task_id = started
            task = tasks.get(task_id)
            if task is None or not fresh or now - since < _FAKE_WORK_MIN:
                continue
            real = not senses.task_open(task)
            self.note(
                "real_work" if real else "fake_work",
                p.id,
                -0.6 if real else 0.5,
                now,
                key=f"{task_id}:{int(now)}",
                lookalikes=senses.by_id,
                room_id=p.room_id,
            )
        for player_id in list(self._work_since):
            if player_id not in senses.by_id:
                del self._work_since[player_id]

    # --- public events ------------------------------------------------------------------

    def on_sabotage(
        self, senses: Senses, sabotage_id: str, spots: list[Point], chaos_left: int
    ) -> None:
        """A sabotage only works from its console. Who was standing there?"""
        now = senses.now
        at_console = [
            pid
            for pid, s in self.last_seen.items()
            if now - s.at <= _CONSOLE_WINDOW
            and any(near((s.x, s.y), spot, _CONSOLE_RADIUS) for spot in spots)
        ]
        for pid in at_console:
            self.note(
                "console",
                pid,
                0.95 / len(at_console) ** 0.6,
                now,
                key=f"{sabotage_id}:{int(now)}",
                lookalikes=senses.by_id,
                room_id=self.last_seen[pid].room_id,
                sabotage_id=sabotage_id,
            )
        for p in senses.people:
            if p.id not in at_console:
                self.note(
                    "alibi",
                    p.id,
                    -0.7 / chaos_left,
                    now,
                    key=f"{sabotage_id}:{int(now)}",
                    room_id=p.room_id,
                    sabotage_id=sabotage_id,
                )

    def on_deaths(
        self,
        senses: Senses,
        dead_ids: Iterable[str],
        body_room_id: str | None,
        body_victim: str,
    ) -> None:
        """Deaths became public: go back through the sightings."""
        now = senses.now
        for victim_id in dead_ids:
            if victim_id in self._known_deaths or victim_id == senses.bot_id:
                continue
            self._known_deaths.add(victim_id)
            victim = senses.name_of(victim_id)
            last = self.last_seen.get(victim_id)
            if last is not None and now - last.at <= _LAST_WITH_WINDOW * self.tempo:
                for pid in last.company:
                    self.note(
                        "last_with",
                        pid,
                        0.85 / len(last.company),
                        now,
                        key=victim,
                        lookalikes=last.company,
                        room_id=last.room_id,
                        victim=victim,
                    )
            if victim == body_victim and body_room_id is not None:
                for pid, seen in self.last_seen.items():
                    if (
                        pid != victim_id
                        and seen.room_id == body_room_id
                        and now - seen.at <= _BODY_ROOM_WINDOW * self.tempo
                    ):
                        self.note(
                            "body_room",
                            pid,
                            0.8,
                            now,
                            key=victim,
                            lookalikes=self.last_seen,
                            room_id=body_room_id,
                            victim=victim,
                        )

    # --- hearsay ----------------------------------------------------------------------------

    def hear(self, speaker_id: str, target_id: str, weight: float, now: float) -> None:
        """Somebody said something about somebody. How much that counts depends
        on what the bot thinks of the speaker, not on who or what they are."""
        trust = max(0.1, min(1.0, 1.0 - self.suspicion(speaker_id, now) / 2.5))
        self.note("chat", target_id, weight * trust, now, key=speaker_id, half_life=CHAT_HALF_LIFE)

    def rooms_seen(self, player_id: str, since: float) -> list[str | None]:
        rooms = [room for at, pid, room in self.trail if pid == player_id and at >= since]
        last = self.last_seen.get(player_id)
        if last is not None and last.at >= since:
            rooms.append(last.room_id)
        return rooms

    # --- upkeep -------------------------------------------------------------------------------

    def forget(self, now: float) -> None:
        self.evidence = [e for e in self.evidence if abs(e.worth(now)) > 0.08]
        for pid in [p for p, s in self.last_seen.items() if now - s.at > FORGET_SIGHTING_AFTER]:
            del self.last_seen[pid]
        while self.trail and now - self.trail[0][0] > FORGET_SIGHTING_AFTER:
            self.trail.popleft()

    def lose_track(self) -> None:
        """Everybody was moved (meeting): nothing in view is continuous."""
        self._before = {}
        self._before_at = -10.0
        self._before_view = ()
        self._work_since.clear()
