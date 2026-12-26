"""Pure line-of-sight geometry."""

import random

import pytest

from app.game.vision import can_see, segment_blocked

WALL = [(100, 0, 110, 200)]


def test_radius_is_inclusive_and_zero_means_unlimited():
    assert can_see((0, 0), (50, 0), 50, [])
    assert not can_see((0, 0), (51, 0), 50, [])
    assert can_see((0, 100), (5000, 100), 0, WALL)


def test_wall_blocks_and_open_side_does_not():
    assert not can_see((50, 100), (160, 100), 500, WALL)
    assert can_see((50, 260), (160, 260), 500, WALL)


def test_a_shoulder_poking_out_behind_a_corner_is_enough():
    # The centre line still clips the wall end, the outer shoulder does not.
    assert segment_blocked(50, 195, 160, 199, WALL)
    assert can_see((50, 195), (160, 199), 500, WALL)
    assert not can_see((50, 150), (160, 150), 500, WALL)


def test_diagonal_passing_the_bounding_box_only_is_free():
    # Overlapping bounding boxes, but the line runs clear of the rectangle.
    assert not segment_blocked(0, 0, 100, 100, [(60, 0, 100, 30)])
    assert segment_blocked(0, 0, 100, 100, [(40, 40, 60, 60)])


@pytest.mark.parametrize("seed", range(5))
def test_sight_is_symmetric_on_the_centre_line(seed):
    rng = random.Random(seed)
    walls = [(x, y, x + 20, y + 90) for x, y in ((100, 40), (240, 100), (60, 200))]
    for _ in range(200):
        a = (rng.uniform(0, 400), rng.uniform(0, 400))
        b = (rng.uniform(0, 400), rng.uniform(0, 400))
        assert segment_blocked(*a, *b, walls) == segment_blocked(*b, *a, walls)
