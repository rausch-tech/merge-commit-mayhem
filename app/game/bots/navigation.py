"""Furniture-aware navigation for bots: one coarse walkability grid per map.

Bots steer with four keys, so they can only walk in eight directions. Paths on
an 8-connected grid consist of exactly those moves, which means a bot can
follow them to the pixel without any smoothing.

Two ways to get a path:

- to a fixed place (task, panel, vent, room centre): walk down a cached
  distance field. A field costs a few milliseconds once per map and process,
  a path afterwards next to nothing. ``distance`` reads the same field.
- to a moving or one-off target: A* with a small expansion budget.

Grids are shared between rooms and never written to after construction.
"""

from __future__ import annotations

import heapq
import math
import random
import weakref
from array import array
from typing import Final

from app.game.game_map import GameMap
from app.game.map_layout import MapLayout
from app.game.vision import Point, Rect
from app.game.walls import PLAYER_COLLISION_RADIUS

CELL: Final[int] = 40
_STRAIGHT: Final[int] = 10
_DIAGONAL: Final[int] = 14
_WALL_HUG_PENALTY: Final[int] = 5  # keeps bots off the furniture where there is room
_FAR: Final[int] = 65535
_ASTAR_BUDGET: Final[int] = 700

_DIRECTIONS: Final[tuple[tuple[int, int, int], ...]] = (
    (1, 0, _STRAIGHT),
    (-1, 0, _STRAIGHT),
    (0, 1, _STRAIGHT),
    (0, -1, _STRAIGHT),
    (1, 1, _DIAGONAL),
    (1, -1, _DIAGONAL),
    (-1, 1, _DIAGONAL),
    (-1, -1, _DIAGONAL),
)


class NavGrid:
    def __init__(self, layout: MapLayout, width: int, height: int) -> None:
        self._walls: list[Rect] = layout.walls
        self.cols = width // CELL
        self.rows = height // CELL
        self.free = self._rasterize()
        # Per cell: (neighbour, step cost, direction index). Diagonals never
        # cut a corner.
        self._neighbours = [self._links(cell) for cell in range(self.cols * self.rows)]
        self._drop_islands(layout.spawn_positions(1)[0])
        self._penalty = [_WALL_HUG_PENALTY if len(n) < 8 else 0 for n in self._neighbours]
        self._fields: dict[int, array[int]] = {}
        self.warmed_up = False
        self.room_centers: list[Point] = [
            layout.nearest_spot((a.x1 + a.x2) / 2, (a.y1 + a.y2) / 2) for a in layout.areas
        ]
        self._usual_places: list[Point] = [
            *layout.task_spots.values(),
            *(v.spot for v in layout.vents.values()),
            *(p for spots in layout.repair_spots.values() for p in spots),
            *(a.spot for a in layout.typed_anchors),
            *(h.spot for h in layout.hotfix_spots),
            *self.room_centers,
        ]

    def warm_up(self) -> None:
        """Build the fields of all usual destinations ahead of time: together
        they take 200 to 300 ms, far too long for the middle of a round. Safe on
        another thread, a field computed twice is the same field."""
        self.warmed_up = True
        for place in self._usual_places:
            cell = self.cell_at(*place)
            if cell is not None:
                self._field(cell)

    # --- geometry ------------------------------------------------------------

    def center(self, cell: int) -> Point:
        row, col = divmod(cell, self.cols)
        return ((col + 0.5) * CELL, (row + 0.5) * CELL)

    def cell_at(self, x: float, y: float) -> int | None:
        """Nearest free cell, or None if the point is far from any."""
        col = min(self.cols - 1, max(0, int(x // CELL)))
        row = min(self.rows - 1, max(0, int(y // CELL)))
        for ring in range(5):
            best: int | None = None
            best_distance = 0.0
            for r in range(max(0, row - ring), min(self.rows, row + ring + 1)):
                for c in range(max(0, col - ring), min(self.cols, col + ring + 1)):
                    if max(abs(r - row), abs(c - col)) != ring:
                        continue
                    cell = r * self.cols + c
                    if not self.free[cell]:
                        continue
                    cx, cy = self.center(cell)
                    d = (cx - x) ** 2 + (cy - y) ** 2
                    if best is None or d < best_distance:
                        best, best_distance = cell, d
            if best is not None:
                return best
        return None

    def walkable_line(self, a: Point, b: Point) -> bool:
        """True if a player-sized box fits along the way a bot would steer from
        a to b: diagonally first, then straight."""
        ax, ay = a
        bx, by = b
        dx, dy = bx - ax, by - ay
        diagonal = min(abs(dx), abs(dy))
        mid = (
            ax + (diagonal if dx > 0 else -diagonal),
            ay + (diagonal if dy > 0 else -diagonal),
        )
        return self._sweep_free(a, mid) and self._sweep_free(mid, b)

    def _sweep_free(self, a: Point, b: Point) -> bool:
        r = PLAYER_COLLISION_RADIUS + 2.0
        lo_x, hi_x = min(a[0], b[0]) - r, max(a[0], b[0]) + r
        lo_y, hi_y = min(a[1], b[1]) - r, max(a[1], b[1]) + r
        near = [
            w for w in self._walls if hi_x > w[0] and lo_x < w[2] and hi_y > w[1] and lo_y < w[3]
        ]
        if not near:
            return True
        dx, dy = b[0] - a[0], b[1] - a[1]
        if not dx or not dy:
            return False  # the swept area is exactly the bounding box
        steps = int(max(abs(dx), abs(dy)) // 12) + 1
        for i in range(steps + 1):
            x, y = a[0] + dx * i / steps, a[1] + dy * i / steps
            if any(x + r > w[0] and x - r < w[2] and y + r > w[1] and y - r < w[3] for w in near):
                return False
        return True

    # --- queries -------------------------------------------------------------

    def distance(self, start: Point, goal: Point) -> float:
        """Walking distance in px to a fixed place. ``inf`` if unreachable."""
        goal_cell = self.cell_at(*goal)
        start_cell = self.cell_at(*start)
        if goal_cell is None or start_cell is None:
            return float("inf")
        value = self._field(goal_cell)[start_cell]
        return float("inf") if value == _FAR else value * CELL / _STRAIGHT

    def path_to_place(
        self, start: Point, place: Point, rng: random.Random, stand: Point | None = None
    ) -> list[Point] | None:
        """Turning points from ``start`` to a fixed place. ``stand`` is a spot in
        direct reach of ``place`` to end on. Only ``place`` gets a cached field,
        so pass the same few places over and over, not random points."""
        goal = place if stand is None else stand
        goal_cell = self.cell_at(*place)
        cell = self.cell_at(*start)
        if goal_cell is None or cell is None:
            return None
        field = self._field(goal_cell)
        if field[cell] == _FAR:
            return None
        cells = [cell]
        heading = -1
        while cell != goal_cell:
            here = field[cell]
            options = [
                (neighbour, direction)
                for neighbour, cost, direction in self._neighbours[cell]
                if field[neighbour] + cost + self._penalty[neighbour] <= here
            ]
            if not options:
                return None
            # Equally short routes exist in open space. Keep going straight,
            # otherwise pick any: bots then do not all walk the same line.
            straight_on = next((o for o in options if o[1] == heading), None)
            cell, heading = straight_on or rng.choice(options)
            cells.append(cell)
        return self._to_waypoints(start, cells, goal)

    def path_to_point(self, start: Point, goal: Point) -> list[Point] | None:
        """Turning points to a nearby one-off target such as a body. None if
        the search budget runs out."""
        if self.walkable_line(start, goal):
            return [goal]
        start_cell = self.cell_at(*start)
        goal_cell = self.cell_at(*goal)
        if start_cell is None or goal_cell is None:
            return None
        goal_row, goal_col = divmod(goal_cell, self.cols)

        def estimate(cell: int) -> int:
            row, col = divmod(cell, self.cols)
            dx, dy = abs(col - goal_col), abs(row - goal_row)
            return _STRAIGHT * max(dx, dy) + (_DIAGONAL - _STRAIGHT) * min(dx, dy)

        costs = {start_cell: 0}
        parents: dict[int, int] = {}
        frontier = [(estimate(start_cell), start_cell)]
        done: set[int] = set()
        while frontier and len(done) < _ASTAR_BUDGET:
            _, cell = heapq.heappop(frontier)
            if cell == goal_cell:
                cells = [cell]
                while cell in parents:
                    cell = parents[cell]
                    cells.append(cell)
                cells.reverse()
                return self._to_waypoints(start, cells, goal)
            if cell in done:
                continue
            done.add(cell)
            for neighbour, cost, _direction in self._neighbours[cell]:
                total = costs[cell] + cost + self._penalty[neighbour]
                if total < costs.get(neighbour, _FAR):
                    costs[neighbour] = total
                    parents[neighbour] = cell
                    heapq.heappush(frontier, (total + estimate(neighbour), neighbour))
        return None

    # --- construction --------------------------------------------------------

    def _rasterize(self) -> bytearray:
        """1 for every cell whose centre a player can stand on."""
        free = bytearray(b"\x01") * (self.cols * self.rows)
        r = PLAYER_COLLISION_RADIUS + 4.0
        for x1, y1, x2, y2 in self._walls:
            # Cells with x1 - r < centre < x2 + r, same for y.
            c1 = max(0, math.floor((x1 - r) / CELL - 0.5) + 1)
            c2 = min(self.cols - 1, math.ceil((x2 + r) / CELL - 0.5) - 1)
            r1 = max(0, math.floor((y1 - r) / CELL - 0.5) + 1)
            r2 = min(self.rows - 1, math.ceil((y2 + r) / CELL - 0.5) - 1)
            for row in range(r1, r2 + 1):
                for col in range(c1, c2 + 1):
                    free[row * self.cols + col] = 0
        return free

    def _links(self, cell: int) -> tuple[tuple[int, int, int], ...]:
        if not self.free[cell]:
            return ()
        cols, free = self.cols, self.free
        row, col = divmod(cell, cols)
        out = []
        for direction, (dx, dy, cost) in enumerate(_DIRECTIONS):
            c, r = col + dx, row + dy
            if not (0 <= c < cols and 0 <= r < self.rows and free[r * cols + c]):
                continue
            if dx and dy and not (free[row * cols + c] and free[r * cols + col]):
                continue
            out.append((r * cols + c, cost, direction))
        return tuple(out)

    def _drop_islands(self, seed: Point) -> None:
        """Forget cells nobody can walk to, so ``cell_at`` never picks one."""
        start = self.cell_at(*seed)
        seen = set() if start is None else {start}
        stack = list(seen)
        while stack:
            for neighbour, _cost, _direction in self._neighbours[stack.pop()]:
                if neighbour not in seen:
                    seen.add(neighbour)
                    stack.append(neighbour)
        for cell in range(len(self.free)):
            if cell not in seen:
                self.free[cell] = 0
                self._neighbours[cell] = ()

    def _field(self, goal_cell: int) -> array[int]:
        field = self._fields.get(goal_cell)
        if field is None:
            field = self._build_field(goal_cell)
            self._fields[goal_cell] = field
        return field

    def _build_field(self, goal_cell: int) -> array[int]:
        """Dijkstra with buckets instead of a heap: all costs are small ints."""
        field = array("H", [_FAR]) * (self.cols * self.rows)
        field[goal_cell] = 0
        buckets: dict[int, list[int]] = {0: [goal_cell]}
        neighbours, penalty = self._neighbours, self._penalty
        cost = 0
        while buckets:
            cells = buckets.pop(cost, None)
            if cells is not None:
                for cell in cells:
                    if field[cell] != cost:
                        continue
                    # Entering `cell` is what costs, the field runs backwards.
                    base = cost + penalty[cell]
                    for neighbour, step, _direction in neighbours[cell]:
                        total = base + step
                        if total < field[neighbour]:
                            field[neighbour] = total
                            buckets.setdefault(total, []).append(neighbour)
            cost += 1
        return field

    def _to_waypoints(self, start: Point, cells: list[int], goal: Point) -> list[Point]:
        """Keep only the cells where the direction changes."""
        points = [self.center(c) for c in cells]
        turns = [
            points[i]
            for i in range(len(points))
            if i in (0, len(points) - 1)
            or (points[i][0] - points[i - 1][0], points[i][1] - points[i - 1][1])
            != (points[i + 1][0] - points[i][0], points[i + 1][1] - points[i][1])
        ]
        # The first and last cell centres are detours if the next point is in
        # direct reach.
        if len(turns) > 1 and self.walkable_line(start, turns[1]):
            turns.pop(0)
        if len(turns) > 1 and self.walkable_line(turns[-2], goal):
            turns.pop()
        return [*turns, goal]


_CACHE: weakref.WeakKeyDictionary[MapLayout, NavGrid] = weakref.WeakKeyDictionary()


def nav_for(layout: MapLayout, game_map: GameMap) -> NavGrid:
    """The shared grid of a map, built on first use."""
    grid = _CACHE.get(layout)
    if grid is None:
        grid = NavGrid(layout, game_map.size.width, game_map.size.height)
        _CACHE[layout] = grid
    return grid
