"""Meltdown controller: the "Prod ist Lava" sabotage.

A countdown the release team can only stop by holding two far-apart hotfix
points at the same time. Until then the building floods with lava, room by
room.

Triggering runs through ``SabotagesController`` (range, cooldown, team) which
then calls ``start()``. ``GameRoom._check_win_conditions`` ends the round once
``expired`` is set.

Leak rules: a latch outlives its holder and the solo rule counts publicly
known deaths only. Otherwise a point going dark, or a timer that stops, would
tell everyone that somebody just died.

Public surface:
    - active / expired / points / flooded_room_ids / solo_allowed
    - start() / stop(message) / reset()
    - latch(player_id): hold the hotfix point within reach
    - tick(dt)
    - is_in_lava(player)
    - public_view(): ``game_state.meltdown``
"""

from __future__ import annotations

import math
import random
from dataclasses import dataclass
from typing import TYPE_CHECKING, Final

from app.game.balance import (
    MELTDOWN_DURATION,
    MELTDOWN_FIRST_FLOOD,
    MELTDOWN_FLOOD_INTERVAL,
    MELTDOWN_LATCH_SECONDS,
    MELTDOWN_REPAIR_RADIUS,
    MELTDOWN_SOLO_MAX_ALIVE,
    REPAIR_BUSY_SECONDS,
)
from app.game.models import Phase, Player
from app.game.runtime import GameRoomError

if TYPE_CHECKING:
    from app.game.game_room import GameRoom

MELTDOWN_ID: Final[str] = "prod_meltdown"


@dataclass
class HotfixPoint:
    id: str
    x: float
    y: float
    room_id: str
    room_title: str
    holder_id: str | None = None
    expires_in: float = 0.0

    @property
    def latched(self) -> bool:
        return self.holder_id is not None


class MeltdownController:
    def __init__(self, room: GameRoom) -> None:
        self._room = room
        self._rng = random.Random()
        self.reset()

    # --- state -----------------------------------------------------------------

    def reset(self) -> None:
        self.active: bool = False
        self.expired: bool = False
        self.remaining_seconds: float = 0.0
        self.points: list[HotfixPoint] = []
        self.flooded_room_ids: list[str] = []
        self._dry_room_ids: list[str] = []
        self._next_flood_in: float = 0.0

    @property
    def available(self) -> bool:
        """False on degenerate maps without two reachable points."""
        return len(self._room.layout.hotfix_spots) == 2

    @property
    def solo_allowed(self) -> bool:
        """One person may hold both points, and latches no longer expire."""
        room = self._room
        able = sum(1 for p in room.players.values() if p.is_connected and room.is_known_alive(p.id))
        return able <= MELTDOWN_SOLO_MAX_ALIVE

    # --- lifecycle ---------------------------------------------------------------

    def start(self) -> None:
        self.reset()
        self.active = True
        self.remaining_seconds = MELTDOWN_DURATION
        self._next_flood_in = MELTDOWN_FIRST_FLOOD
        self.points = [
            HotfixPoint(h.id, h.spot[0], h.spot[1], h.room_id, h.room_title)
            for h in self._room.layout.hotfix_spots
        ]
        self._dry_room_ids = list(self._room.layout.floodable_room_ids)
        self._rng.shuffle(self._dry_room_ids)
        self._room._emit_event(
            "danger", "PROD IST LAVA. Zwei Hotfixes, gleichzeitig, und zwar sofort."
        )

    def stop(self, message: str) -> None:
        if not self.active:
            return
        self.reset()
        self._room._emit_event("info", message)

    # --- hotfix ------------------------------------------------------------------

    def latch(self, player_id: str) -> None:
        room = self._room
        if room.phase is not Phase.PLAYING:
            raise GameRoomError(
                code="WRONG_PHASE", message="Hotfixes gehen nur in einer laufenden Runde."
            )
        player = room.players.get(player_id)
        if player is None:
            raise GameRoomError(code="UNKNOWN_PLAYER", message="Du bist nicht in diesem Raum.")
        if not player.is_alive:
            raise GameRoomError(
                code="PLAYER_ELIMINATED", message="Geister deployen keine Hotfixes."
            )
        if not self.active:
            raise GameRoomError(code="SABOTAGE_NOT_ACTIVE", message="Prod läuft gerade stabil.")
        point = min(self.points, key=lambda p: math.dist((p.x, p.y), (player.x, player.y)))
        if math.dist((point.x, point.y), (player.x, player.y)) > MELTDOWN_REPAIR_RADIUS:
            raise GameRoomError(code="TOO_FAR", message="Geh näher an den Hotfix-Punkt.")

        fresh = not point.latched
        point.holder_id = player_id
        point.expires_in = MELTDOWN_LATCH_SECONDS
        room.mark_busy(player_id, REPAIR_BUSY_SECONDS)
        if self._is_solved():
            room.repairs_completed += 1
            self.stop("Beide Hotfixes sind live. Die Lava fließt ab.")
        elif fresh:
            room._emit_event("info", f"Hotfix steht: {point.room_title}. Der zweite fehlt noch.")

    def _is_solved(self) -> bool:
        holders = {p.holder_id for p in self.points}
        return None not in holders and (len(holders) == len(self.points) or self.solo_allowed)

    # --- tick --------------------------------------------------------------------

    def tick(self, dt: float) -> None:
        if not self.active:
            return
        self.remaining_seconds = max(0.0, self.remaining_seconds - dt)
        if self.remaining_seconds <= 0:
            self.expired = True
            return
        if self.solo_allowed:
            # The rule may switch on while both points are already held.
            if self._is_solved():
                self._room.repairs_completed += 1
                self.stop("Beide Hotfixes sind live. Die Lava fließt ab.")
                return
        else:
            for point in self.points:
                if point.latched:
                    point.expires_in -= dt
                    if point.expires_in <= 0:
                        point.holder_id = None
                        point.expires_in = 0.0
        self._next_flood_in -= dt
        if self._next_flood_in <= 0:
            self._next_flood_in += MELTDOWN_FLOOD_INTERVAL
            if self._dry_room_ids:
                room_id = self._dry_room_ids.pop()
                self.flooded_room_ids.append(room_id)
                title = self._room.layout.room_title(room_id)
                self._room._emit_event("warn", f"Lava in: {title}.")

    # --- queries -----------------------------------------------------------------

    def is_in_lava(self, player: Player) -> bool:
        if not self.flooded_room_ids or not player.is_alive:
            return False
        return self._room.layout.room_id_at(player.x, player.y) in self.flooded_room_ids

    def public_view(self) -> dict | None:
        if not self.active:
            return None
        return {
            "remainingSeconds": math.ceil(self.remaining_seconds),
            "totalSeconds": int(MELTDOWN_DURATION),
            "points": [
                {
                    "id": p.id,
                    "x": p.x,
                    "y": p.y,
                    "room": p.room_id,
                    "roomTitle": p.room_title,
                    "latched": p.latched,
                    "expiresIn": round(p.expires_in, 1),
                }
                for p in self.points
            ],
            "floodedRooms": list(self.flooded_room_ids),
        }
