"""Perception controller: who sees whom right now.

Single source for the wire filter in ``GameRoom.public_state_for`` and for the
bots, which must not know more than a human in their place.

Public surface:
    - vision_radius_for(player_id): px, 0 means unlimited
    - sees_point(player_id, x, y)
    - visible_player_ids(player_id): living others in sight
    - visible_bodies(player_id)
"""

from __future__ import annotations

from typing import TYPE_CHECKING

from app.game.balance import (
    VISION_RADIUS_CHAOS,
    VISION_RADIUS_LIGHTS_OUT,
    VISION_RADIUS_RELEASE,
    VISION_UNLIMITED,
)
from app.game.models import Phase
from app.game.runtime import Body
from app.game.vision import can_see

if TYPE_CHECKING:
    from app.game.game_room import GameRoom


class PerceptionController:
    def __init__(self, room: GameRoom) -> None:
        self._room = room

    def vision_radius_for(self, player_id: str) -> float:
        room = self._room
        player = room.players.get(player_id)
        if player is None or not player.is_alive or room.phase is not Phase.PLAYING:
            return VISION_UNLIMITED
        if player.team == "chaos_agents":
            return VISION_RADIUS_CHAOS
        return VISION_RADIUS_LIGHTS_OUT if room.lights_off else VISION_RADIUS_RELEASE

    def sees_point(self, player_id: str, x: float, y: float) -> bool:
        room = self._room
        player = room.players.get(player_id)
        if player is None:
            return False
        radius = self.vision_radius_for(player_id)
        return can_see((player.x, player.y), (x, y), radius, room.layout.sight_walls)

    def visible_player_ids(self, player_id: str) -> set[str]:
        """Living players in sight, without the viewer. Ghosts are never
        visible to the living, so they are left out even for ghost viewers."""
        room = self._room
        viewer = room.players.get(player_id)
        if viewer is None:
            return set()
        eye = (viewer.x, viewer.y)
        radius = self.vision_radius_for(player_id)
        walls = room.layout.sight_walls
        return {
            p.id
            for p in room.players.values()
            if p.is_alive and p.id != player_id and can_see(eye, (p.x, p.y), radius, walls)
        }

    def visible_bodies(self, player_id: str) -> list[Body]:
        return [b for b in self._room.bodies.values() if self.sees_point(player_id, b.x, b.y)]
