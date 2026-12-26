// What the local player can reach right now. Purely a UI hint for buttons and
// key bindings; the server validates every action again. The radii mirror
// app/game/tasks.py and the take-down/report constants.

export const TASK_RADIUS = 70;
export const PANEL_RADIUS = 70;
export const VENT_RADIUS = 70;
export const SABOTAGE_RADIUS = 70;
export const HOTFIX_RADIUS = 60;
export const TAKEDOWN_RADIUS = 64;
export const REPORT_RADIUS = 60;

export const MELTDOWN_ID = "prod_meltdown";

/** Closest entry of `items` within `radius` of `me` that passes `accept`. */
export function closest(me, items, radius, accept = null) {
  let best = null;
  let bestSq = radius * radius;
  for (const item of items || []) {
    if (accept && !accept(item)) continue;
    const dx = me.x - item.x;
    const dy = me.y - item.y;
    const sq = dx * dx + dy * dy;
    if (sq <= bestSq) {
      best = item;
      bestSq = sq;
    }
  }
  return best;
}

const NOTHING = {
  task: null,
  repair: null,
  hotfixPoint: null,
  vent: null,
  sabotages: {},
};

export function computeProximity({
  me,
  ownTeam = null,
  tasks = [],
  panels = [],
  vents = [],
  sabotages = [],
  meltdown = null,
}) {
  if (!me) return { ...NOTHING, sabotages: {} };
  const alive = me.isAlive !== false;
  const chaos = ownTeam === "chaos_agents" && alive;

  const task = closest(me, tasks, TASK_RADIUS, (t) => t.status !== "cooldown");
  const hotfixPoint =
    alive && meltdown ? closest(me, meltdown.points, HOTFIX_RADIUS, () => true) : null;
  const panel = alive ? closest(me, panels, PANEL_RADIUS) : null;

  const reach = {};
  if (chaos) {
    for (const s of sabotages) {
      const anchors = s.triggerAnchors || [];
      // No anchors: legacy map without typed objects, triggerable anywhere.
      reach[s.id] = anchors.length === 0 || closest(me, anchors, SABOTAGE_RADIUS) !== null;
    }
  }

  return {
    task: task ? task.id : null,
    repair: hotfixPoint ? MELTDOWN_ID : panel ? panel.sabotageId : null,
    hotfixPoint,
    vent: chaos ? closest(me, vents, VENT_RADIUS) : null,
    sabotages: reach,
  };
}
