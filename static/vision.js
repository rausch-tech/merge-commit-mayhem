// Visibility polygon for the fog overlay. Display only: which players and
// bodies are visible is decided by the server (app/game/vision.py).

const EPS = 0.0006;
const CIRCLE_STEPS = 56;

function segmentsNear(ox, oy, reach, walls) {
  const out = [];
  for (const [x1, y1, x2, y2] of walls) {
    if (x2 < ox - reach || x1 > ox + reach || y2 < oy - reach || y1 > oy + reach) continue;
    // Only edges facing the viewer can block anything the far edges would not.
    if (oy < y1) out.push([x1, y1, x2, y1]);
    if (oy > y2) out.push([x1, y2, x2, y2]);
    if (ox < x1) out.push([x1, y1, x1, y2]);
    if (ox > x2) out.push([x2, y1, x2, y2]);
  }
  return out;
}

/** Distance along the unit ray (dx, dy) to the nearest segment, capped at max. */
function castRay(ox, oy, dx, dy, segments, max) {
  let best = max;
  for (const [x1, y1, x2, y2] of segments) {
    const sx = x2 - x1;
    const sy = y2 - y1;
    const denom = dx * sy - dy * sx;
    if (denom > -1e-9 && denom < 1e-9) continue;
    const t = ((x1 - ox) * sy - (y1 - oy) * sx) / denom;
    if (t < 0 || t >= best) continue;
    const u = ((x1 - ox) * dy - (y1 - oy) * dx) / denom;
    if (u >= -1e-6 && u <= 1 + 1e-6) best = t;
  }
  return best;
}

/**
 * Points of the area visible from (ox, oy) within `radius`, sorted by angle.
 * `bleed` extends blocked rays slightly into the wall so its near face stays lit.
 */
export function visibilityPolygon(ox, oy, radius, walls, bleed = 0) {
  const segments = segmentsNear(ox, oy, radius, walls);
  const angles = [];
  for (let i = 0; i < CIRCLE_STEPS; i++) angles.push((i / CIRCLE_STEPS) * Math.PI * 2 - Math.PI);
  const r2 = radius * radius;
  for (const [x1, y1, x2, y2] of segments) {
    for (const [px, py] of [
      [x1, y1],
      [x2, y2],
    ]) {
      const dx = px - ox;
      const dy = py - oy;
      if (dx * dx + dy * dy > r2) continue;
      const a = Math.atan2(dy, dx);
      angles.push(a - EPS, a, a + EPS);
    }
  }
  angles.sort((p, q) => p - q);
  return angles.map((a) => {
    const dx = Math.cos(a);
    const dy = Math.sin(a);
    const hit = castRay(ox, oy, dx, dy, segments, radius);
    const d = hit < radius ? Math.min(radius, hit + bleed) : radius;
    return [ox + dx * d, oy + dy * d];
  });
}
