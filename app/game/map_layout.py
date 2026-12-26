"""Derived, read-only geometry of one map.

Everything gameplay needs beyond the raw JSON is computed once per map and
cached: movement and sight walls, where a player can actually stand to use an
anchor, repair panels (with fallbacks), hotfix points, meeting circles.

Anchors usually sit in the centre of a blocking desk. ``Spot`` coordinates are
the nearest point next to it that is collision free and connected to the spawn
area, so they are reachable by construction. Those are what goes on the wire.
"""

from __future__ import annotations

import math
import re
import weakref
from collections.abc import Iterable
from dataclasses import dataclass
from typing import Final

from app.game.game_map import (
    GameMap,
    compute_room_walls,
    compute_walls,
    task_position_map,
    war_room_bounds_for,
)
from app.game.vision import Point, Rect
from app.game.walls import PLAYER_COLLISION_RADIUS

_GRID: Final[int] = 10
_CLEARANCE: Final[float] = PLAYER_COLLISION_RADIUS + 4.0
_SPOT_SEARCH_RADIUS: Final[int] = 400
_STANDING_GAP: Final[float] = 48.0  # so two characters never overlap visually

REPAIRABLE_SABOTAGES: Final[tuple[str, ...]] = ("lights_out", "comms_outage")
_REPAIR_FALLBACK_TYPES: Final[dict[str, tuple[str, ...]]] = {
    "lights_out": ("monitoring_panel", "ci_console"),
    "comms_outage": ("release_console", "ci_console", "monitoring_panel"),
}

# Search offsets around an anchor, nearest first. Ties go to larger y: that is
# the side facing the camera in the 3D client.
_OFFSETS: Final[list[tuple[int, int]]] = sorted(
    (
        (dx, dy)
        for dx in range(-_SPOT_SEARCH_RADIUS, _SPOT_SEARCH_RADIUS + 1, _GRID)
        for dy in range(-_SPOT_SEARCH_RADIUS, _SPOT_SEARCH_RADIUS + 1, _GRID)
        if dx * dx + dy * dy <= _SPOT_SEARCH_RADIUS * _SPOT_SEARCH_RADIUS
    ),
    key=lambda o: (o[0] * o[0] + o[1] * o[1], -o[1], abs(o[0]), o[0]),
)


@dataclass(frozen=True)
class RoomArea:
    id: str
    title: str
    x1: float
    y1: float
    x2: float
    y2: float

    def contains(self, x: float, y: float) -> bool:
        return self.x1 <= x < self.x2 and self.y1 <= y < self.y2


@dataclass(frozen=True)
class TypedAnchor:
    object_type: str
    center: Point
    spot: Point


@dataclass(frozen=True)
class VentSpot:
    id: str
    spot: Point
    connected_to: tuple[str, ...]


@dataclass(frozen=True)
class HotfixSpot:
    id: str
    spot: Point
    room_id: str
    room_title: str


class MapLayout:
    def __init__(self, game_map: GameMap) -> None:
        self.walls: list[Rect] = compute_walls(game_map)
        self.sight_walls: list[Rect] = compute_room_walls(game_map)
        self.war_room_bounds: tuple[int, int, int, int] = war_room_bounds_for(game_map)
        self.war_room_id: str = game_map.war_room_id
        self.areas: list[RoomArea] = [
            RoomArea(r.id, r.title, r.x, r.y, r.x + r.width, r.y + r.height) for r in game_map.rooms
        ]
        self._area_by_id: dict[str, RoomArea] = {a.id: a for a in self.areas}
        self._width = game_map.size.width
        self._height = game_map.size.height
        self._cols = self._width // _GRID + 1
        self._rows = self._height // _GRID + 1
        self._reachable = self._flood_fill([(s.x, s.y) for s in game_map.spawn_points])

        centers = task_position_map(game_map)
        self.task_spots: dict[str, Point] = {t: self.nearest_spot(*p) for t, p in centers.items()}
        self.task_rooms: dict[str, str] = {
            t: room_id for t, p in centers.items() if (room_id := self.room_id_at(*p)) is not None
        }
        self.task_object_types: dict[str, str | None] = {}
        for obj in reversed(game_map.map_objects):
            if obj.task_id:
                self.task_object_types[obj.task_id] = obj.object_type
        for anchor in reversed(game_map.task_anchors):
            self.task_object_types[anchor.task_id] = anchor.object_type

        self.typed_anchors: list[TypedAnchor] = []
        typed_sources = [(a.object_type, a.x, a.y) for a in game_map.task_anchors]
        typed_sources += [(o.object_type, o.x, o.y) for o in game_map.map_objects]
        for object_type, x, y in typed_sources:
            if object_type:
                typed = TypedAnchor(object_type, (x, y), self.nearest_spot(x, y))
                if typed not in self.typed_anchors:
                    self.typed_anchors.append(typed)

        self.repair_spots: dict[str, list[Point]] = self._build_repair_spots(game_map)
        self.vents: dict[str, VentSpot] = {
            v.id: VentSpot(v.id, self.nearest_spot(v.x, v.y), tuple(v.connected_to))
            for v in game_map.vents
        }
        self.hotfix_spots: tuple[HotfixSpot, ...] = self._build_hotfix_spots()
        dry = {self.war_room_id} | {h.room_id for h in self.hotfix_spots}
        self.floodable_room_ids: list[str] = [a.id for a in self.areas if a.id not in dry]
        self._spawns: list[Point] = [(s.x, s.y) for s in game_map.spawn_points]
        self._circle_centers = self._build_circle_centers(game_map)
        self._trigger_spots: dict[tuple[str, ...], tuple[Point, ...]] = {}
        self._trigger_rooms: dict[tuple[str, ...], tuple[str, ...]] = {}

    # --- lookups -------------------------------------------------------------

    def room_id_at(self, x: float, y: float) -> str | None:
        return next((a.id for a in self.areas if a.contains(x, y)), None)

    def room_title(self, room_id: str) -> str:
        area = self._area_by_id.get(room_id)
        return area.title if area is not None else room_id

    def anchors_for(self, object_types: Iterable[str]) -> list[TypedAnchor]:
        allowed = set(object_types)
        return [a for a in self.typed_anchors if a.object_type in allowed]

    def trigger_spots(self, object_types: tuple[str, ...]) -> tuple[Point, ...]:
        """Distinct standing points at objects of these types. Cached, the
        state broadcast asks on every tick."""
        spots = self._trigger_spots.get(object_types)
        if spots is None:
            spots = tuple(dict.fromkeys(a.spot for a in self.anchors_for(object_types)))
            self._trigger_spots[object_types] = spots
        return spots

    def trigger_rooms(self, object_types: tuple[str, ...]) -> tuple[str, ...]:
        """Titles of the rooms with objects of these types. Cached as well."""
        titles = self._trigger_rooms.get(object_types)
        if titles is None:
            ids = (self.room_id_at(*a.center) for a in self.anchors_for(object_types))
            titles = tuple(dict.fromkeys(self.room_title(i) for i in ids if i is not None))
            self._trigger_rooms[object_types] = titles
        return titles

    # --- standing room -------------------------------------------------------

    def is_free(self, x: float, y: float) -> bool:
        """Collision free with a small margin, inside the map, and connected
        to the spawn area."""
        r = _CLEARANCE
        if not (r <= x <= self._width - r and r <= y <= self._height - r):
            return False
        cell = int(y / _GRID + 0.5) * self._cols + int(x / _GRID + 0.5)
        if not self._reachable[cell]:
            return False
        return not any(
            x + r > x1 and x - r < x2 and y + r > y1 and y - r < y2 for x1, y1, x2, y2 in self.walls
        )

    def nearest_spot(self, x: float, y: float, taken: Iterable[Point] = ()) -> Point:
        """Closest free point to (x, y), keeping a gap to ``taken``. Returns
        the input unchanged if nothing is free nearby (broken editor map)."""
        others = list(taken)
        gap_sq = _STANDING_GAP * _STANDING_GAP
        for dx, dy in _OFFSETS:
            px, py = x + dx, y + dy
            if not self.is_free(px, py):
                continue
            if any((px - ox) ** 2 + (py - oy) ** 2 < gap_sq for ox, oy in others):
                continue
            return (float(px), float(py))
        return (float(x), float(y))

    def spawn_positions(self, count: int) -> list[Point]:
        """One free position per player, also when the map has fewer spawns."""
        bases = self._spawns or [self._center(self._area_by_id[self.war_room_id])]
        out: list[Point] = []
        for i in range(count):
            out.append(self.nearest_spot(*bases[i % len(bases)], taken=out))
        return out

    def meeting_positions(self, count: int) -> list[Point]:
        """``count`` free points on a circle in the war room."""
        if count <= 0:
            return []
        x1, y1, x2, y2 = self.war_room_bounds
        min_radius = max(110, math.ceil(count * _STANDING_GAP / (2 * math.pi)))
        for cx, cy in self._circle_centers:
            max_radius = int(min(cx - x1, x2 - cx, cy - y1, y2 - cy) - _CLEARANCE - 8)
            for radius in range(min_radius, max_radius + 1, 10):
                points = [
                    (
                        round(cx + radius * math.sin(2 * math.pi * i / count), 1),
                        round(cy + radius * math.cos(2 * math.pi * i / count), 1),
                    )
                    for i in range(count)
                ]
                if all(self.is_free(px, py) for px, py in points):
                    return points
        # Cluttered war room: gather around the centre instead.
        out: list[Point] = []
        for _ in range(count):
            out.append(self.nearest_spot(*self._circle_centers[-1], taken=out))
        return out

    # --- construction --------------------------------------------------------

    @staticmethod
    def _center(area: RoomArea) -> Point:
        return ((area.x1 + area.x2) / 2, (area.y1 + area.y2) / 2)

    def _flood_fill(self, seeds: list[Point]) -> bytearray:
        cols, rows, r = self._cols, self._rows, PLAYER_COLLISION_RADIUS
        blocked = bytearray(cols * rows)
        for x1, y1, x2, y2 in self.walls:
            gx1 = max(0, math.floor((x1 - r) / _GRID) + 1)
            gx2 = min(cols - 1, math.ceil((x2 + r) / _GRID) - 1)
            gy1 = max(0, math.floor((y1 - r) / _GRID) + 1)
            gy2 = min(rows - 1, math.ceil((y2 + r) / _GRID) - 1)
            if gx2 < gx1:
                continue
            stripe = b"\x01" * (gx2 - gx1 + 1)
            for gy in range(gy1, gy2 + 1):
                blocked[gy * cols + gx1 : gy * cols + gx2 + 1] = stripe

        # Flood over free horizontal runs instead of cells: a few thousand
        # nodes rather than 150k.
        runs: list[list[tuple[int, int]]] = [
            [
                (m.start(), m.end())
                for m in re.finditer(rb"\x00+", blocked[row * cols : (row + 1) * cols])
            ]
            for row in range(rows)
        ]
        reachable = bytearray(cols * rows)
        start = next((c for c in map(self._cell, seeds) if c is not None and not blocked[c]), None)
        if start is None:
            start = blocked.find(0)
        if start < 0:
            return reachable
        row, col = divmod(start, cols)
        stack = [(row, next(run for run in runs[row] if run[0] <= col < run[1]))]
        while stack:
            row, (lo, hi) = stack.pop()
            if reachable[row * cols + lo]:
                continue
            reachable[row * cols + lo : row * cols + hi] = b"\x01" * (hi - lo)
            for near in (row - 1, row + 1):
                if 0 <= near < rows:
                    stack.extend((near, run) for run in runs[near] if run[0] < hi and run[1] > lo)
        return reachable

    def _cell(self, point: Point) -> int | None:
        col, row = int(point[0] / _GRID + 0.5), int(point[1] / _GRID + 0.5)
        if 0 <= col < self._cols and 0 <= row < self._rows:
            return row * self._cols + col
        return None

    def _build_repair_spots(self, game_map: GameMap) -> dict[str, list[Point]]:
        """Panels and map objects per repairable sabotage. A map without one
        falls back to a typed anchor, then any task, then the war room, so a
        repairable sabotage can never soft-lock a round."""
        out: dict[str, list[Point]] = {}
        for sabotage_id in REPAIRABLE_SABOTAGES:
            raw = [(p.x, p.y) for p in game_map.sabotage_panels if p.sabotage_id == sabotage_id]
            raw += [(o.x, o.y) for o in game_map.map_objects if o.sabotage_repair_id == sabotage_id]
            spots = list(dict.fromkeys(self.nearest_spot(x, y) for x, y in raw))
            if not spots:
                by_type = {a.object_type: a.spot for a in reversed(self.typed_anchors)}
                fallback = next(
                    (by_type[t] for t in _REPAIR_FALLBACK_TYPES[sabotage_id] if t in by_type), None
                )
                if fallback is None:
                    fallback = next(iter([*by_type.values(), *self.task_spots.values()]), None)
                if fallback is None:
                    fallback = self.nearest_spot(*self._center(self._area_by_id[self.war_room_id]))
                spots = [fallback]
            out[sabotage_id] = spots
        return out

    def _build_hotfix_spots(self) -> tuple[HotfixSpot, ...]:
        """The two typed task anchors furthest apart. Untyped maps use any two
        tasks, maps without tasks two room centres."""
        candidates = {
            t: p for t, p in self.task_spots.items() if self.task_object_types.get(t) is not None
        }
        if len(candidates) < 2:
            candidates = dict(self.task_spots)
        if len(candidates) < 2:
            candidates = {a.id: self.nearest_spot(*self._center(a)) for a in self.areas}
        candidates = {c: p for c, p in candidates.items() if self.is_free(*p)}
        ids = sorted(candidates)
        pairs = [(a, b) for i, a in enumerate(ids) for b in ids[i + 1 :]]
        if not pairs:
            return ()
        best = max(pairs, key=lambda ab: math.dist(candidates[ab[0]], candidates[ab[1]]))
        out = []
        for anchor_id in best:
            spot = candidates[anchor_id]
            room_id = self.room_id_at(*spot) or ""
            out.append(HotfixSpot(anchor_id, spot, room_id, self.room_title(room_id)))
        return tuple(out)

    def _build_circle_centers(self, game_map: GameMap) -> list[Point]:
        """Meeting tables first: standing around one just looks right."""
        war_room = self._area_by_id[self.war_room_id]
        tables = [
            (o.x, o.y)
            for o in game_map.map_objects
            if o.kind == "meeting_table" and war_room.contains(o.x, o.y)
        ]
        return [*tables, self._center(war_room)]


_CACHE: dict[int, tuple[weakref.ref[GameMap], MapLayout]] = {}


def layout_for(game_map: GameMap) -> MapLayout:
    """Cached layout. Keyed by identity because GameMap is not hashable; the
    weakref guards against a recycled id."""
    key = id(game_map)
    hit = _CACHE.get(key)
    if hit is not None and hit[0]() is game_map:
        return hit[1]
    layout = MapLayout(game_map)
    _CACHE[key] = (weakref.ref(game_map, lambda _: _CACHE.pop(key, None)), layout)
    return layout
