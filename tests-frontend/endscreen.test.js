import { beforeEach, describe, expect, it } from "vitest";

import { EndscreenOverlay } from "../static/endscreen.js";

const $ = (sel) => document.querySelector(sel);
const entry = (id, team, completedTasks, triggeredSabotages) => ({
  id,
  name: id,
  role: "developer",
  team,
  completedTasks,
  triggeredSabotages,
  isAlive: true,
});

describe("end screen numbers", () => {
  let end;
  beforeEach(() => {
    document.body.innerHTML = `<div id="e" class="hidden"><h1 id="endscreen-banner"></h1>
      <p id="endscreen-reason"></p><p id="endscreen-numbers" class="hidden"></p>
      <ul id="endscreen-players"></ul><button id="endscreen-reset"></button></div>`;
    end = new EndscreenOverlay($("#e"), { send() {} });
  });

  it("counts one and many", () => {
    end.show(
      {
        winner: "release_team",
        players: [entry("A", "chaos_agents", 1, 1), entry("B", "chaos_agents", 0, 2)],
      },
      true
    );
    const stats = [...document.querySelectorAll(".endscreen-stats")].map((e) => e.textContent);
    expect(stats).toEqual(["1 Aufgabe, 1 Sabotage", "0 Aufgaben, 2 Sabotagen"]);
  });

  it("shows release, pipeline and incidents, and nothing without a summary", () => {
    end.applyFinalSummary({
      releaseProgress: 82,
      pipelineStability: 40,
      incidents: 3,
      sabotagesTriggered: 1,
      repairsCompleted: 2,
      kills: 1,
    });
    expect($("#endscreen-numbers").textContent).toBe(
      "Release 82 %, Pipeline 40 %, Incidents 3. 1 Sabotage, 2 Reparaturen, 1 Force-Reboot."
    );
    expect($("#endscreen-numbers").classList.contains("hidden")).toBe(false);
    end.applyFinalSummary(null);
    expect($("#endscreen-numbers").classList.contains("hidden")).toBe(true);
  });
});
