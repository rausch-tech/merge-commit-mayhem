"""How roomy is a map? Walk times, sightlines, routes and lanes in numbers.

Usage:
    uv run python scripts/map_metrics.py                      # all maps
    uv run python scripts/map_metrics.py datacenter
    uv run python scripts/map_metrics.py path/to/map.json

Walk times use the bots' grid: eight directions at 300 px/s, like the keys.
Exit code 1 if blocking furniture leaves a lane that is too narrow, if an
object sticks out of its room or blocks a door.
"""

from __future__ import annotations

import itertools
import math
import statistics
import sys
from collections import deque
from pathlib import Path
from typing import Final

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from app.game.bots.navigation import NavGrid  # noqa: E402
from app.game.game_map import (  # noqa: E402
    GameMap,
    compute_room_walls,
    get_map_registry,
    load_map,
    map_object_aabb,
)
from app.game.map_layout import MapLayout  # noqa: E402
from app.game.sabotages import NORMAL_SPEED  # noqa: E402

LANE: Final[int] = 160
SEALED: Final[int] = 60  # barely a player wide: reads as closed
RAYS: Final[int] = 72
Rect = tuple[int, int, int, int]


def lanes(game_map: GameMap) -> list[str]:
    """Gaps between blocking things that are too wide to be closed and too
    narrow to pass comfortably."""
    named: list[tuple[str, Rect]] = [
        (f"{o.id} {o.kind}", map_object_aabb(o)) for o in game_map.map_objects if o.blocks_movement
    ]
    walls = [("wall", w) for w in compute_room_walls(game_map)]
    # The outer border has no wall, players are clamped there.
    w, h = game_map.size.width, game_map.size.height
    walls += [
        ("border", r) for r in ((-9, 0, 0, h), (w, 0, w + 9, h), (0, -9, w, 0), (0, h, w, h + 9))
    ]
    out = []
    for i, (name_a, a) in enumerate(named):
        for name_b, b in named[i + 1 :] + walls:
            for k in (0, 1):
                lo, hi = max(a[1 - k], b[1 - k]), min(a[3 - k], b[3 - k])
                if hi - lo <= 0:
                    continue
                start, end = min(a[k + 2], b[k + 2]), max(a[k], b[k])
                if not SEALED < end - start < LANE:
                    continue
                # Something in between fills the gap.
                mid = (lo + hi) / 2
                if any(
                    c[k] < end and c[k + 2] > start and c[1 - k] <= mid <= c[3 - k]
                    for _, c in named + walls
                    if c not in (a, b)
                ):
                    continue
                out.append(
                    f"lane of {end - start} px between {name_a} and {name_b} at {a[0]},{a[1]}"
                )
    return out


def misplaced(game_map: GameMap) -> list[str]:
    out = []
    rooms = {r.id: r for r in game_map.rooms}
    for o in game_map.map_objects:
        x1, y1, x2, y2 = map_object_aabb(o)
        if not any(
            r.x - 12 <= x1
            and r.y - 12 <= y1
            and x2 <= r.x + r.width + 12
            and y2 <= r.y + r.height + 12
            for r in game_map.rooms
        ):
            out.append(f"{o.id} {o.kind} at {o.x},{o.y} is not inside one room")
        if not o.blocks_movement:
            continue
        for d in game_map.doors:
            a, b = rooms[d.between_room_a], rooms[d.between_room_b]
            half = d.width / 2
            vertical = a.x + a.width == b.x or b.x + b.width == a.x
            zone: tuple[float, float, float, float]
            if vertical:
                edge = max(a.x, b.x)
                zone = (edge - 150, d.position - half, edge + 150, d.position + half)
            else:
                edge = max(a.y, b.y)
                zone = (d.position - half, edge - 150, d.position + half, edge + 150)
            if x1 < zone[2] and x2 > zone[0] and y1 < zone[3] and y2 > zone[1]:
                out.append(f"{o.id} {o.kind} at {o.x},{o.y} stands in door {d.id}")
    for d in game_map.doors:
        a, b = rooms[d.between_room_a], rooms[d.between_room_b]
        vertical = a.x + a.width == b.x or b.x + b.width == a.x
        lo = max(a.y, b.y) if vertical else max(a.x, b.x)
        hi = min(a.y + a.height, b.y + b.height) if vertical else min(a.x + a.width, b.x + b.width)
        if not lo <= d.position - d.width / 2 <= d.position + d.width / 2 <= hi:
            out.append(f"door {d.id} sticks out of the shared wall {lo}..{hi}")
    return out


def routes(game_map: GameMap) -> tuple[int, list[str]]:
    """Fewest door-disjoint routes between any two rooms, and the dead ends."""
    links = [(d.between_room_a, d.between_room_b) for d in game_map.doors]

    def flow(src: str, dst: str) -> int:
        used: dict[int, int] = {}  # door -> direction it is used in
        count = 0
        while True:
            back: dict[str, tuple[str, int, int]] = {}
            queue = deque([src])
            while queue and dst not in back:
                here = queue.popleft()
                for i, (a, b) in enumerate(links):
                    for u, v, way in ((a, b, 1), (b, a, -1)):
                        if u == here and v != src and v not in back and used.get(i, 0) != way:
                            back[v] = (u, i, way)
                            queue.append(v)
            if dst not in back:
                return count
            count += 1
            at = dst
            while at != src:
                at, i, way = back[at]
                used[i] = used.get(i, 0) + way

    ids = [r.id for r in game_map.rooms]
    fewest = min(flow(a, b) for a, b in itertools.combinations(ids, 2))
    return fewest, [r for r in ids if sum(r in link for link in links) == 1]


def _ray(x: float, y: float, dx: float, dy: float, walls: list[Rect], limit: float) -> float:
    best = limit
    for x1, y1, x2, y2 in walls:
        near, far = 0.0, best
        for p, d, lo, hi in ((x, dx, x1, x2), (y, dy, y1, y2)):
            if abs(d) < 1e-9:
                if not lo <= p <= hi:
                    near = math.inf
                    break
                continue
            t1, t2 = (lo - p) / d, (hi - p) / d
            near, far = max(near, min(t1, t2)), min(far, max(t1, t2))
        if near < far:
            best = near
    return best


def sightlines(game_map: GameMap) -> tuple[float, float, float]:
    """Straight views through walls and doors, without the vision limit:
    longest along a corridor, longest anywhere, median of the longest per
    standing point."""
    w, h = game_map.size.width, game_map.size.height
    walls = compute_room_walls(game_map)
    walls += [(-9, -9, 0, h + 9), (w, -9, w + 9, h + 9), (-9, -9, w + 9, 0), (-9, h, w + 9, h + 9)]
    corridor = 0.0
    everywhere: list[float] = []
    for room in game_map.rooms:
        is_corridor = room.id.startswith("corridor") or room.id == "copy_corner"
        step = 100 if is_corridor else 200
        for x in range(room.x + 60, room.x + room.width - 40, step):
            for y in range(room.y + 60, room.y + room.height - 40, step):
                rays = [
                    _ray(x, y, math.cos(a), math.sin(a), walls, 9999.0)
                    for a in (2 * math.pi * i / RAYS for i in range(RAYS))
                ]
                chords = [rays[i] + rays[i + RAYS // 2] for i in range(RAYS // 2)]
                everywhere.append(max(chords))
                if is_corridor:
                    # Along the corridor axis, doors to rooms included.
                    corridor = max(corridor, chords[0], chords[RAYS // 4])
    return corridor, max(everywhere), statistics.median(everywhere)


def report(name: str, game_map: GameMap) -> bool:
    layout = MapLayout(game_map)
    nav = NavGrid(layout, game_map.size.width, game_map.size.height)
    places = {**layout.task_spots, **{v.id: v.spot for v in layout.vents.values()}}
    corners = [
        layout.nearest_spot(x, y)
        for r in game_map.rooms
        for x in (r.x + 60, r.x + r.width - 60)
        for y in (r.y + 60, r.y + r.height - 60)
    ]

    def seconds(a: tuple[float, float], b: tuple[float, float]) -> float:
        return nav.distance(a, b) / NORMAL_SPEED

    # A corner behind crates has no way out and does not count.
    corners = [c for c in corners if seconds(c, places[next(iter(places))]) < math.inf]
    end_to_end = max(seconds(a, b) for a, b in itertools.combinations(corners, 2))
    centers = [layout.nearest_spot(r.x + r.width / 2, r.y + r.height / 2) for r in game_map.rooms]
    center_walks = [seconds(a, b) for a, b in itertools.combinations(centers, 2)]
    task_walks = [seconds(a, b) for a, b in itertools.combinations(layout.task_spots.values(), 2)]
    war = nav.room_centers[[r.id for r in game_map.rooms].index(game_map.war_room_id)]
    to_war = [seconds(p, war) for p in places.values()]
    fix = [h.spot for h in layout.hotfix_spots]
    corridor, longest, median = sightlines(game_map)
    fewest, dead_ends = routes(game_map)
    area = sum(r.width * r.height for r in game_map.rooms) / 1e6
    blocking = sum(o.blocks_movement for o in game_map.map_objects)

    print(f"== {name}: {game_map.size.width}x{game_map.size.height}, {area:.1f} Mpx floor")
    for r in game_map.rooms:
        inside = sum(
            r.x <= o.x < r.x + r.width and r.y <= o.y < r.y + r.height for o in game_map.map_objects
        )
        print(
            f"  {r.id:16} {r.width:5}x{r.height:<5} crossing {r.width / NORMAL_SPEED:4.1f} x "
            f"{r.height / NORMAL_SPEED:3.1f} s  {inside:3} objects ({inside / (r.width * r.height / 1e6):.0f} per Mpx)"
        )
    print(f"  corner to corner       {end_to_end:.1f} s")
    print(
        f"  between room centres   {statistics.mean(center_walks):.1f} s mean, {max(center_walks):.1f} s max"
    )
    print(
        f"  between tasks          {statistics.mean(task_walks):.1f} s mean, {max(task_walks):.1f} s max"
    )
    print(f"  to the war room        {statistics.mean(to_war):.1f} s mean, {max(to_war):.1f} s max")
    if len(fix) == 2:
        print(
            f"  between hotfix points  {seconds(*fix):.1f} s ({layout.hotfix_spots[0].id}, {layout.hotfix_spots[1].id})"
        )
    print(f"  view along corridors   {corridor:.0f} px longest")
    print(
        f"  view anywhere          {longest:.0f} px longest, {median:.0f} px median of the longest per point"
    )
    print(
        f"  routes                 at least {fewest} between any two rooms, dead ends: {', '.join(dead_ends) or 'none'}"
    )
    print(
        f"  objects                {len(game_map.map_objects)} ({len(game_map.map_objects) / area:.1f} per Mpx), {blocking} blocking"
    )
    problems = misplaced(game_map) + lanes(game_map)
    for problem in problems:
        print(f"  PROBLEM {problem}")
    return not problems


def main() -> int:
    registry = get_map_registry()
    ok = True
    for arg in sys.argv[1:] or sorted(registry):
        game_map = load_map(Path(arg)) if arg.endswith(".json") else registry[arg]
        ok = report(arg, game_map) and ok
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
