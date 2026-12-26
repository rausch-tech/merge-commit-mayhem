// Furniture drawings, the cached static layer and the renderer on top of them.
//
// happy-dom has no Canvas2D backend, so a Proxy stands in for the context: it
// records every call and accepts every property.

import { readFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import { drawObject, footprint, hasDrawing } from "../static/furniture.js";
import { Renderer } from "../static/render.js";

const HERE = dirname(fileURLToPath(import.meta.url));
const readMap = (file) => JSON.parse(readFileSync(resolve(HERE, "../maps", file), "utf-8"));

function fakeContext() {
  const calls = [];
  const props = {};
  const ctx = new Proxy(props, {
    get(target, key) {
      if (key === "calls") return calls;
      if (key in target) return target[key];
      return (...args) => {
        calls.push([key, ...args]);
        if (key === "measureText") return { width: String(args[0]).length * 8 };
        if (/^create(Radial|Linear)Gradient$/.test(key)) return { addColorStop() {} };
        if (key === "createImageData")
          return { data: new Uint8ClampedArray(args[0] * args[1] * 4) };
        return undefined;
      };
    },
    set(target, key, value) {
      target[key] = value;
      calls.push([`set:${String(key)}`, value]);
      return true;
    },
  });
  return ctx;
}

function fakeCanvas(ctx) {
  return {
    width: 1280,
    height: 720,
    style: {},
    getContext: () => ctx,
    getBoundingClientRect: () => ({ width: 1280, height: 720, left: 0, top: 0 }),
  };
}

const texts = (ctx) => ctx.calls.filter(([n]) => n === "fillText").map(([, t]) => t);
const player = (over) => ({
  id: "p1",
  name: "Ada",
  color: "#4ade80",
  x: 400,
  y: 400,
  isAlive: true,
  isConnected: true,
  busy: false,
  emote: null,
  ...over,
});

describe("furniture", () => {
  const ids = Object.keys(readMap("kinds.json")).filter((k) => !k.startsWith("_"));

  it("has a drawing for every kind in the registry", () => {
    expect(ids.length).toBeGreaterThan(20);
    expect(ids.filter((k) => !hasDrawing(k))).toEqual([]);
  });

  it("draws every kind without a label", () => {
    for (const kind of ids) {
      const ctx = fakeContext();
      drawObject(ctx, { id: kind, kind, x: 100, y: 100, width: 80, height: 60, rotation: 90 });
      expect(ctx.calls.length, kind).toBeGreaterThan(3);
    }
  });

  it("falls back to a labelled block for unknown kinds", () => {
    const ctx = fakeContext();
    drawObject(ctx, { id: "x", kind: "flux_capacitor", x: 0, y: 0, width: 90, height: 60 });
    expect(texts(ctx).join(" ").toLowerCase()).toContain("flux");
  });

  it("swaps the footprint for a quarter turn", () => {
    expect(footprint({ x: 0, y: 0, width: 100, height: 40, rotation: 0 })).toEqual([
      -50, -20, 100, 40,
    ]);
    expect(footprint({ x: 0, y: 0, width: 100, height: 40, rotation: 90 })).toEqual([
      -20, -50, 40, 100,
    ]);
  });
});

describe("renderer", () => {
  let ctx;
  let renderer;
  let spy;

  beforeEach(() => {
    ctx = fakeContext();
    // Offscreen canvases (tiles, fog, lava) get their own recorder.
    spy = vi.spyOn(HTMLCanvasElement.prototype, "getContext").mockImplementation(fakeContext);
    renderer = new Renderer(fakeCanvas(ctx));
    renderer.setMap(readMap("default.json"));
    renderer.setOwnPlayerId("p1");
  });
  afterEach(() => spy.mockRestore());

  it("draws every shipped map without throwing", () => {
    for (const file of ["default.json", "office_complex.json", "datacenter.json", "small.json"]) {
      renderer.setMap(readMap(file));
      renderer.setPlayers([player()]);
      renderer._draw();
    }
    expect(ctx.calls.filter(([n]) => n === "drawImage").length).toBeGreaterThan(0);
  });

  it("reuses the static tiles on the next frame", () => {
    renderer.setPlayers([player()]);
    renderer._draw();
    const created = spy.mock.calls.length;
    renderer._draw();
    // The fog canvas asks for its context every frame, tiles must not.
    expect(spy.mock.calls.length - created).toBeLessThanOrEqual(1);
  });

  it("only draws the players it was given", () => {
    renderer.setPlayers([player(), player({ id: "p2", name: "Linus", x: 500 })]);
    renderer._draw();
    expect(texts(ctx)).toEqual(expect.arrayContaining(["Ada", "Linus"]));
    ctx.calls.length = 0;
    renderer.setPlayers([player()]);
    renderer._draw();
    expect(texts(ctx)).not.toContain("Linus");
  });

  it("paints fog for a limited radius and none for ghosts", () => {
    renderer.setPlayers([player()]);
    renderer.setVision(620);
    renderer._draw();
    expect(renderer._fog).not.toBeNull();

    renderer._fog = null;
    renderer.setVision(0);
    renderer.setPlayers([player({ isAlive: false })]);
    renderer._draw();
    expect(renderer._fog).toBeNull();
  });

  it("labels hotfix points by state", () => {
    renderer.setMeltdown({
      remainingSeconds: 40,
      totalSeconds: 60,
      floodedRooms: ["kitchen"],
      points: [
        { id: "a", x: 380, y: 380, room: "open_space", latched: true, expiresIn: 7.2 },
        { id: "b", x: 500, y: 500, room: "open_space", latched: false, expiresIn: 0 },
      ],
    });
    renderer.setPlayers([player()]);
    renderer._draw();
    expect(texts(ctx)).toEqual(expect.arrayContaining(["8s", "FIX"]));
    expect(renderer.localPlayerNearPanel).toBe("prod_meltdown");
  });
});
