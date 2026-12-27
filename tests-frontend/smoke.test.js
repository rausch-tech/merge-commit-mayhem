// Smoke test: the listed modules under static/ load without throwing.
//
// happy-dom gives us window/document/Image so the modules can run their
// top-level side effects (sprite preloads, etc.) without a real browser.
import { describe, expect, it } from "vitest";

const modules = [
  "../static/actions.js",
  "../static/alerts.js",
  "../static/chat.js",
  "../static/client-links.js",
  "../static/emotes.js",
  "../static/errors.js",
  "../static/furniture.js",
  "../static/interpolation.js",
  "../static/lava.js",
  "../static/lobby.js",
  "../static/map-geometry.js",
  "../static/mates.js",
  "../static/proximity.js",
  "../static/role_intro.js",
  "../static/static-layer.js",
  "../static/vision.js",
  "../static/editor/save-error.js",
  "../static/audio.js",
  "../static/endscreen.js",
  "../static/eventfeed.js",
  "../static/hud.js",
  "../static/input.js",
  "../static/meetings.js",
  "../static/menu.js",
  "../static/render.js",
  "../static/report.js",
  "../static/sabotages.js",
  "../static/session.js",
  "../static/sprites.js",
  "../static/takedown.js",
  "../static/tasks.js",
  "../static/ws.js",
  "../static/minigames/base.js",
  "../static/minigames/registry.js",
  "../static/minigames/test_suite_repair.js",
  "../static/minigames/cable_pairing.js",
  "../static/minigames/coffee_pour.js",
  "../static/minigames/log_filter.js",
  "../static/minigames/sprint_trim.js",
  "../static/touch-controls.js",
];

describe("static module smoke", () => {
  for (const path of modules) {
    it(`imports ${path}`, async () => {
      const mod = await import(path);
      expect(mod).toBeDefined();
    });
  }
});
