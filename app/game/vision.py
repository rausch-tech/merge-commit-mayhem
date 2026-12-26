"""Line of sight. Pure geometry, shared by the wire filter and the bots.

Pass structural walls only (``MapLayout.sight_walls``): furniture never blocks
sight. Doors are gaps in the walls, so they are see-through by construction.
"""

from collections.abc import Sequence
from typing import Final

Point = tuple[float, float]
Rect = tuple[int, int, int, int]

BODY_HALF_WIDTH: Final[float] = 14.0
"""Offset of the two extra sample points left and right of the target. Must
stay below ``PLAYER_COLLISION_RADIUS`` so a sample never pokes through the
wall a player is leaning against."""


def segment_blocked(ax: float, ay: float, bx: float, by: float, walls: Sequence[Rect]) -> bool:
    """True if the segment a-b touches any wall rectangle."""
    lo_x, hi_x = (ax, bx) if ax < bx else (bx, ax)
    lo_y, hi_y = (ay, by) if ay < by else (by, ay)
    dx = bx - ax
    dy = by - ay
    for x1, y1, x2, y2 in walls:
        if x1 > hi_x or x2 < lo_x or y1 > hi_y or y2 < lo_y:
            continue
        # Bounding boxes overlap, so only the segment's normal can still
        # separate the two (separating axis theorem).
        offset = dx * ((y1 + y2) * 0.5 - ay) - dy * ((x1 + x2) * 0.5 - ax)
        reach = abs(dx) * (y2 - y1) * 0.5 + abs(dy) * (x2 - x1) * 0.5
        if -reach <= offset <= reach:
            return True
    return False


def can_see(viewer_xy: Point, target_xy: Point, radius: float, walls: Sequence[Rect]) -> bool:
    """True if any part of the target body is within ``radius`` and unobstructed.

    ``radius <= 0`` means unlimited sight through walls (ghosts).
    """
    if radius <= 0:
        return True
    ax, ay = viewer_xy
    bx, by = target_xy
    dx = bx - ax
    dy = by - ay
    dist_sq = dx * dx + dy * dy
    if dist_sq > radius * radius:
        return False
    if dist_sq < 1.0:
        return True
    if not segment_blocked(ax, ay, bx, by, walls):
        return True
    scale = BODY_HALF_WIDTH / dist_sq**0.5
    off_x = -dy * scale
    off_y = dx * scale
    return not segment_blocked(ax, ay, bx + off_x, by + off_y, walls) or not segment_blocked(
        ax, ay, bx - off_x, by - off_y, walls
    )
