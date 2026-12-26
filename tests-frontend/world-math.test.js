// Pure helpers behind the renderer: visibility, interpolation, reach.

import { describe, expect, it } from "vitest";

import { SnapshotBuffer } from "../static/interpolation.js";
import { roomTitleFor } from "../static/map-geometry.js";
import { MELTDOWN_ID, closest, computeProximity } from "../static/proximity.js";
import { visibilityPolygon } from "../static/vision.js";

const farthest = (poly, ox, oy) => Math.max(...poly.map(([x, y]) => Math.hypot(x - ox, y - oy)));

describe("visibilityPolygon", () => {
  it("is a circle in the open", () => {
    const poly = visibilityPolygon(0, 0, 100, []);
    for (const [x, y] of poly) expect(Math.hypot(x, y)).toBeCloseTo(100, 5);
  });

  it("stops at a wall and looks past its end", () => {
    const wall = [50, -20, 60, 20];
    const poly = visibilityPolygon(0, 0, 200, [wall]);
    const straight = poly.filter(([x, y]) => Math.abs(y) < 0.3 * x && x > 0);
    for (const [x] of straight) expect(x).toBeLessThanOrEqual(50.01);
    expect(farthest(poly, 0, 0)).toBeCloseTo(200, 5);
  });

  it("bleeds into the wall by the given amount only", () => {
    const poly = visibilityPolygon(0, 0, 200, [[50, -500, 60, 500]], 14);
    expect(Math.max(...poly.map(([x]) => x))).toBeLessThanOrEqual(64.01);
  });
});

describe("SnapshotBuffer", () => {
  const at = (x, id = "a") => [{ id, x, y: 0 }];

  it("draws between the two surrounding snapshots", () => {
    const buf = new SnapshotBuffer(100);
    buf.push(at(0), 0);
    buf.push(at(10), 50);
    buf.push(at(20), 100);
    const [p] = buf.sample(125);
    expect(p.x).toBeCloseTo(5, 5);
    expect(p.moveX).toBeGreaterThan(0);
  });

  it("does not slide through a teleport", () => {
    const buf = new SnapshotBuffer(100);
    buf.push(at(0), 0);
    buf.push(at(2000), 50);
    expect(buf.sample(120)[0].x).toBe(2000);
  });

  it("drops a player who left the newest snapshot at once", () => {
    const buf = new SnapshotBuffer(100);
    buf.push([...at(0), ...at(5, "b")], 0);
    buf.push(at(1), 50);
    expect(buf.sample(60).map((p) => p.id)).toEqual(["a"]);
  });

  it("starts where somebody comes into sight", () => {
    const buf = new SnapshotBuffer(100);
    buf.push([], 0);
    buf.push(at(300), 50);
    expect(buf.sample(60)[0].x).toBe(300);
  });
});

describe("computeProximity", () => {
  const me = { x: 0, y: 0, isAlive: true };
  const base = { me, ownTeam: "release_team", tasks: [], panels: [], vents: [], sabotages: [] };

  it("offers a vent to chaos only", () => {
    const vents = [{ id: "v", x: 10, y: 0, connectedTo: [] }];
    expect(computeProximity({ ...base, vents }).vent).toBeFalsy();
    expect(computeProximity({ ...base, vents, ownTeam: "chaos_agents" }).vent.id).toBe("v");
  });

  it("prefers the hotfix point over nothing and reports the meltdown id", () => {
    const meltdown = { points: [{ id: "p", x: 59, y: 0 }] };
    const near = computeProximity({ ...base, meltdown });
    expect(near.repair).toBe(MELTDOWN_ID);
    expect(near.hotfixPoint.id).toBe("p");
    const far = computeProximity({ ...base, meltdown: { points: [{ id: "p", x: 61, y: 0 }] } });
    expect(far.repair).toBeFalsy();
  });

  it("gives ghosts no repairs", () => {
    const panels = [{ sabotageId: "lights_out", x: 0, y: 0 }];
    expect(computeProximity({ ...base, panels }).repair).toBe("lights_out");
    expect(computeProximity({ ...base, panels, me: { ...me, isAlive: false } }).repair).toBeFalsy();
  });

  it("picks the closest accepted item", () => {
    const items = [
      { id: 1, x: 5, y: 0 },
      { id: 2, x: 9, y: 0 },
      { id: 3, x: 99, y: 0 },
    ];
    expect(closest(me, items, 50).id).toBe(1);
    expect(closest(me, items, 50, (i) => i.id !== 1).id).toBe(2);
    expect(closest(me, items, 3)).toBeNull();
  });
});

describe("roomTitleFor", () => {
  it("uses the current map instead of a fixed list", () => {
    const map = { rooms: [{ id: "lab", title: "Labor", x: 0, y: 0, width: 10, height: 10 }] };
    expect(roomTitleFor(map, { id: "t", x: 5, y: 5, room: "open_space" })).toBe("Labor");
  });
});
