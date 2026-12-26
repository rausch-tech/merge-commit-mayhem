// The three copies of the player palette must agree: an unknown colour falls
// back to figure 0 and everybody gets the same face.

import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { describe, expect, it } from "vitest";

import { PALETTE, characterIndexFor } from "../static/sprites.js";

const read = (path) => readFileSync(resolve(path), "utf8");

function coloursIn(source, start, end) {
  const from = source.indexOf(start);
  expect(from).toBeGreaterThan(-1);
  const body = source.slice(from + start.length, source.indexOf(end, from + start.length));
  return body.match(/#[0-9a-f]{6}/gi);
}

describe("player palette", () => {
  const server = coloursIn(read("app/game/game_room.py"), "_COLOR_PALETTE = [", "\n]");

  it("is the same list on the server and in both clients", () => {
    const godot = coloursIn(read("godot-3d/scripts/character.gd"), "const PALETTE:", "\n]");
    expect(server).toHaveLength(12);
    expect(PALETTE).toEqual(server);
    expect(godot).toEqual(server);
  });

  it("spreads twelve players over all figures", () => {
    expect(new Set(server.map(characterIndexFor)).size).toBe(10);
  });
});

describe("map editor", () => {
  const editor = read("static/editor/editor.js");

  it("requests nothing from the CDN before the visitor asks for it", () => {
    // Static imports would run on page load, dynamic ones after the click.
    const statics = [...editor.matchAll(/^(?:import|\})[^;(]*from "([^"]+)"/gm)].map((m) => m[1]);
    expect(statics.length).toBeGreaterThan(3);
    for (const path of statics) {
      const source = read(path.startsWith("/") ? path.slice(1) : `static/editor/${path}`);
      expect(source, path).not.toMatch(/from "three/);
    }
    const page = read("static/editor/editor.html");
    expect(page).not.toMatch(/id="toggle-3d-preview"[^>]*checked/);
    expect(page).toContain("esm.sh)");
  });
});
