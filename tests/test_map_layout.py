"""Everything a round needs must be reachable on every shipped map."""

import math

import pytest

from app.game.balance import MELTDOWN_REPAIR_RADIUS
from app.game.game_map import get_map_registry
from app.game.map_layout import layout_for
from app.game.walls import PLAYER_COLLISION_RADIUS
from tests.conftest import place, started_room, team

MAPS = sorted(get_map_registry())


def _layout(map_id):
    return layout_for(get_map_registry()[map_id])


def _in_war_room(layout, point):
    x1, y1, x2, y2 = layout.war_room_bounds
    return x1 <= point[0] <= x2 and y1 <= point[1] <= y2


@pytest.mark.parametrize("map_id", MAPS)
@pytest.mark.parametrize("count", [1, 2, 5, 12])
def test_meeting_positions_are_free_distinct_and_in_the_war_room(map_id, count):
    layout = _layout(map_id)
    points = layout.meeting_positions(count)
    assert len(set(points)) == count
    for point in points:
        assert _in_war_room(layout, point)
        assert layout.is_free(*point)
        x, y = point
        r = PLAYER_COLLISION_RADIUS
        assert not any(
            x1 - r < x < x2 + r and y1 - r < y < y2 + r for x1, y1, x2, y2 in layout.walls
        )


@pytest.mark.parametrize("map_id", MAPS)
def test_spawns_are_free_and_apart(map_id):
    layout = _layout(map_id)
    points = layout.spawn_positions(12)
    assert all(layout.is_free(*p) for p in points)
    assert min(math.dist(a, b) for i, a in enumerate(points) for b in points[:i]) >= 40


@pytest.mark.parametrize("map_id", MAPS)
def test_every_interaction_spot_is_reachable(map_id):
    layout = _layout(map_id)
    spots = [*layout.task_spots.values(), *(a.spot for a in layout.typed_anchors)]
    spots += [v.spot for v in layout.vents.values()]
    spots += [p for points in layout.repair_spots.values() for p in points]
    assert spots
    assert all(layout.is_free(*p) for p in spots)


@pytest.mark.parametrize("map_id", MAPS)
def test_hotfix_points_are_two_typed_anchors_that_stay_dry(map_id):
    layout = _layout(map_id)
    a, b = layout.hotfix_spots
    assert layout.is_free(*a.spot) and layout.is_free(*b.spot)
    assert layout.task_object_types[a.id] and layout.task_object_types[b.id]
    typed = [p for t, p in layout.task_spots.items() if layout.task_object_types.get(t)]
    farthest = max(math.dist(p, q) for p in typed for q in typed)
    assert math.dist(a.spot, b.spot) == pytest.approx(farthest)
    assert not {a.room_id, b.room_id, layout.war_room_id} & set(layout.floodable_room_ids)


@pytest.mark.parametrize("map_id", MAPS)
def test_round_starts_and_every_sabotage_can_be_triggered_and_repaired(map_id):
    room = started_room(6, map_id=map_id)
    chaos = team(room, "chaos_agents")[0]
    fixers = team(room, "release_team")[:2]
    for sabotage_id in list(room.sabotages):
        spots = room.sabotage_spots(sabotage_id)
        if not spots:
            continue
        place(chaos, spots[0])
        assert room.sabotage_blocker(chaos.id, sabotage_id) is None
        room.apply_sabotage(chaos.id, sabotage_id)
        needed = 2 if sabotage_id == "prod_meltdown" else 1
        repairs = list(zip(fixers, room.repair_spots(sabotage_id), strict=False))[:needed]
        for fixer, spot in repairs:
            place(fixer, spot)
            room.repair_sabotage(fixer.id, sabotage_id)
        assert not (room.lights_off or room.comms_down or room.meltdown.active)
    assert room.sabotage_spots("prod_meltdown")


def test_repair_falls_back_to_a_typed_anchor_when_the_map_has_no_panel():
    original = get_map_registry()["default"]
    bare = original.model_copy(
        update={
            "sabotage_panels": [],
            "map_objects": [
                o.model_copy(update={"sabotage_repair_id": None}) for o in original.map_objects
            ],
        }
    )
    layout = layout_for(bare)
    typed = {a.spot for a in layout.typed_anchors}
    for sabotage_id in ("lights_out", "comms_outage"):
        assert layout.repair_spots[sabotage_id][0] in typed


def test_panels_on_the_wire_are_where_repairing_works():
    room = started_room(6)
    fixer = team(room, "release_team")[0]
    panels = room.public_state_for(fixer.id)["sabotagePanels"]
    assert {p["sabotageId"] for p in panels} == {"lights_out", "comms_outage"}
    for panel in panels:
        room.lights_off = room.comms_down = True
        place(fixer, (panel["x"], panel["y"]))
        room.repair_sabotage(fixer.id, panel["sabotageId"])


def test_hotfix_radius_matches_the_contract():
    assert MELTDOWN_REPAIR_RADIUS == 60
