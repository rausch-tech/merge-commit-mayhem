"""Bots find their way around furniture on every shipped map."""

from __future__ import annotations

import itertools
import math
import random

import pytest

from app.game.bots.navigation import NavGrid, nav_for
from app.game.game_map import get_map_registry
from app.game.map_layout import layout_for
from app.game.walls import PLAYER_COLLISION_RADIUS
from tests.conftest import started_room

MAPS = ("default", "small", "datacenter", "office_complex")


def _nav(map_id: str) -> NavGrid:
    game_map = get_map_registry().get(map_id)
    assert game_map is not None
    return nav_for(layout_for(game_map), game_map)


def _places(map_id: str) -> list[tuple[float, float]]:
    game_map = get_map_registry().get(map_id)
    assert game_map is not None
    layout = layout_for(game_map)
    return [
        *layout.task_spots.values(),
        *(v.spot for v in layout.vents.values()),
        *(p for spots in layout.repair_spots.values() for p in spots),
        *(h.spot for h in layout.hotfix_spots),
        *layout.spawn_positions(11),
    ]


@pytest.mark.parametrize("map_id", MAPS)
def test_everything_is_reachable(map_id: str) -> None:
    nav, places = _nav(map_id), _places(map_id)
    for a, b in itertools.product(places[:3], places):
        assert nav.distance(a, b) < 20_000, (a, b)


@pytest.mark.parametrize("map_id", MAPS)
def test_paths_never_cross_a_wall(map_id: str) -> None:
    nav, places = _nav(map_id), _places(map_id)
    rng = random.Random(3)
    walls = layout_for(get_map_registry().get(map_id)).walls  # type: ignore[arg-type]
    for _ in range(40):
        start, goal = rng.sample(places, 2)
        path = nav.path_to_place(start, goal, rng)
        assert path is not None and path[-1] == goal
        for a, b in itertools.pairwise([start, *path]):
            steps = max(1, int(math.dist(a, b) // 8))
            for i in range(steps + 1):
                x = a[0] + (b[0] - a[0]) * i / steps
                y = a[1] + (b[1] - a[1]) * i / steps
                assert not any(
                    x + r > x1 and x - r < x2 and y + r > y1 and y - r < y2
                    for x1, y1, x2, y2 in walls
                    for r in (PLAYER_COLLISION_RADIUS - 1,)
                ), f"{map_id}: wall at {x:.0f},{y:.0f}"


def test_search_to_a_moving_target_goes_around_walls() -> None:
    nav = _nav("default")
    a, b = _places("default")[0], nav.room_centers[1]
    path = nav.path_to_point(a, b)
    assert path is not None
    assert path[-1] == b


def test_distance_grows_with_the_way_and_is_zero_at_the_goal() -> None:
    nav = _nav("default")
    here, near, far = nav.room_centers[0], nav.room_centers[1], nav.room_centers[-1]
    assert nav.distance(here, here) == 0
    assert nav.distance(near, here) >= math.dist(near, here) * 0.9
    assert nav.distance(far, here) >= math.dist(far, here) * 0.9


def test_grid_is_shared_between_rooms() -> None:
    assert _nav("small") is _nav("small")


def test_warm_up_prepares_the_fields() -> None:
    game_map = get_map_registry().get("small")
    assert game_map is not None
    nav = NavGrid(layout_for(game_map), game_map.size.width, game_map.size.height)
    nav.warm_up()
    assert nav._fields


@pytest.mark.parametrize("map_id", MAPS)
def test_server_start_prepares_every_destination(map_id):
    """A distance field takes about 15 ms. Nine bots choosing their first goal
    on a cold map once made a single tick of 150 ms and more."""
    from fastapi.testclient import TestClient

    from app.main import app

    with TestClient(app):
        pass
    nav = _nav(map_id)
    ready = set(nav._fields)
    room = started_room(4, map_id=map_id)
    for sabotage_id in room.sabotages:
        for spot in [*room.sabotage_spots(sabotage_id), *room.repair_spots(sabotage_id)]:
            assert nav.cell_at(*spot) in ready
    for spot in [*room.layout.task_spots.values(), room._bots.war_room_spot]:
        assert nav.cell_at(*spot) in ready
