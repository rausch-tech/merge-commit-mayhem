"""
Wall constants and collision. The wall rectangles themselves are derived from
room edges and doors by ``compute_walls`` in app/game/game_map.py.
"""

from typing import Final

WALL_THICKNESS: Final[int] = 8
DOOR_WIDTH_DEFAULT: Final[int] = 120
PLAYER_COLLISION_RADIUS: Final[float] = 20.0


def resolve_wall_collision(
    new_x: float,
    new_y: float,
    moved_dx: float,
    moved_dy: float,
    walls: list[tuple[int, int, int, int]],
    radius: float = PLAYER_COLLISION_RADIUS,
) -> tuple[float, float]:
    """
    Given a candidate (new_x, new_y) reached by moving (moved_dx, moved_dy),
    push the player out of any overlapping wall along the axis they moved on.
    The two move components must be applied separately for sliding behavior.

    Returns (resolved_x, resolved_y).
    """
    for wx1, wy1, wx2, wy2 in walls:
        # AABB-vs-circle test (cheap & sufficient for axis-aligned rects).
        if (
            new_x + radius > wx1
            and new_x - radius < wx2
            and new_y + radius > wy1
            and new_y - radius < wy2
        ):
            if moved_dx > 0 and moved_dy == 0:
                new_x = wx1 - radius
            elif moved_dx < 0 and moved_dy == 0:
                new_x = wx2 + radius
            elif moved_dy > 0 and moved_dx == 0:
                new_y = wy1 - radius
            elif moved_dy < 0 and moved_dx == 0:
                new_y = wy2 + radius
            else:
                # Both axes moved -- caller should split the move into
                # x-only then y-only sub-steps. Defensive fallback: snap on
                # whichever axis has the smaller required correction.
                d_left = new_x + radius - wx1
                d_right = wx2 - (new_x - radius)
                d_top = new_y + radius - wy1
                d_bottom = wy2 - (new_y - radius)
                min_d = min(d_left, d_right, d_top, d_bottom)
                if min_d == d_left:
                    new_x = wx1 - radius
                elif min_d == d_right:
                    new_x = wx2 + radius
                elif min_d == d_top:
                    new_y = wy1 - radius
                else:
                    new_y = wy2 + radius
    return new_x, new_y
