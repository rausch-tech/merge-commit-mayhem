// Chaos agents see each other, the release team never does. Plus the secret a
// tab needs to get its seat back.

import { beforeEach, describe, expect, it, vi } from "vitest";

import { EmoteBar, EMOTES } from "../static/emotes.js";
import { mateNames, matesLine } from "../static/mates.js";
import { MeetingOverlay } from "../static/meetings.js";
import { Renderer } from "../static/render.js";
import { RoleIntroModal } from "../static/role_intro.js";
import { clearSession, loadSession, saveSession } from "../static/session.js";
import { TakedownButton } from "../static/takedown.js";

const $ = (sel) => document.querySelector(sel);
const EVIL = "<img src=x>";
const roster = [
  { id: "a", name: "Ada", color: "#4ade80", isAlive: true },
  { id: "b", name: EVIL, color: "#fb923c", isAlive: true },
  { id: "c", name: "Cem", color: "#60a5fa", isAlive: true },
];

describe("session", () => {
  beforeEach(() => sessionStorage.clear());

  it("keeps the rejoin token next to the player id, and nothing else", () => {
    saveSession({ roomCode: "ABCD", playerId: "p1", rejoinToken: "s3cret", isHost: true, map: {} });
    expect(loadSession()).toEqual({ roomCode: "ABCD", playerId: "p1", rejoinToken: "s3cret" });
    clearSession();
    expect(loadSession()).toBeNull();
  });

  it("ignores a seat without token and broken storage", () => {
    sessionStorage.setItem("mcm.session", '{"roomCode":"ABCD","playerId":"p1"}');
    expect(loadSession()).toBeNull();
    sessionStorage.setItem("mcm.session", "{nope");
    expect(loadSession()).toBeNull();
  });
});

describe("chaos mates", () => {
  it("resolves names from the roster and skips unknown ids", () => {
    expect(mateNames(["c", "x"], roster)).toEqual(["Cem"]);
    expect(mateNames(null, null)).toEqual([]);
  });

  it("words the line for one, several and no mates", () => {
    expect(matesLine("chaos_agents", ["Cem"])).toBe("Mit dir im Bunde: Cem");
    expect(matesLine("chaos_agents", ["A", "B", "C"])).toBe("Mit dir im Bunde: A, B und C");
    expect(matesLine("chaos_agents", [])).toBe("Du bist der einzige Chaos-Agent.");
    expect(matesLine("release_team", [])).toBe("");
  });

  it("role card shows the line as text and forgets it between rounds", () => {
    document.body.innerHTML = `<div id="r" class="hidden">
      <p id="role-intro-mates" class="hidden"></p></div>`;
    const intro = new RoleIntroModal($("#r"));
    intro.setMates(matesLine("chaos_agents", [EVIL]));
    expect($("#role-intro-mates").textContent).toContain(EVIL);
    expect($("#r img")).toBeNull();
    expect($("#role-intro-mates").classList.contains("hidden")).toBe(false);
    intro.reset();
    expect($("#role-intro-mates").classList.contains("hidden")).toBe(true);
  });

  it("vote list tags mates only, also when they become known mid-meeting", () => {
    document.body.innerHTML = `
      <div id="m" class="hidden"><h1 id="meeting-title"></h1><p id="meeting-countdown"></p>
      <ul id="meeting-vote-list"></ul><button id="meeting-skip-btn"></button>
      <p id="meeting-status"></p></div>`;
    const overlay = new MeetingOverlay($("#m"), { send() {} });
    const input = { meeting: { remainingSeconds: 9 }, players: roster, ownPlayerId: "a" };
    overlay.update(input);
    expect($(".meeting-mate-tag")).toBeNull();
    overlay.update({ ...input, mates: ["c"] });
    const tags = document.querySelectorAll(".meeting-mate-tag");
    expect(tags.length).toBe(1);
    expect(tags[0].closest("li").textContent).toContain("Cem");
  });

  it("take-down passes over a mate standing closer than the target", () => {
    document.body.innerHTML = '<button id="t"><span class="action-label"></span></button>';
    const ws = { sent: [], send: (type, payload) => ws.sent.push(payload) };
    const btn = new TakedownButton($("#t"), ws);
    const update = (mates) =>
      btn.update({
        phase: "playing",
        ownPlayerId: "a",
        ownTeam: "chaos_agents",
        cooldown: 0,
        mates,
        players: [
          { id: "a", x: 0, y: 0, isAlive: true },
          { id: "c", name: "Cem", x: 10, y: 0, isAlive: true },
          { id: "b", name: "Ben", x: 40, y: 0, isAlive: true },
        ],
      });
    update(["c"]);
    btn.trigger();
    expect(ws.sent).toEqual([{ targetPlayerId: "b" }]);
    update(["b", "c"]);
    expect($("#t").classList.contains("hidden")).toBe(true);
  });

  it("name plates mark mates until the round is over", () => {
    const canvas = document.createElement("canvas");
    const calls = [];
    const ctx = new Proxy({}, { get: (t, k) => (k in t ? t[k] : () => calls.push(k)) });
    canvas.getContext = () => ctx;
    const renderer = new Renderer(canvas);
    const mark = vi.spyOn(renderer, "_drawMateMark");
    const player = { ...roster[2], x: 5, y: 5, moveX: 0, moveY: 0 };
    renderer._outlinedSprite = () => null;
    const marks = () => {
      mark.mockClear();
      renderer._drawPlayer(ctx, player, 0);
      return mark.mock.calls.length;
    };
    expect(marks()).toBe(0);
    renderer.setChaosMates(["c"]);
    expect(marks()).toBe(1);
    renderer.resetRound();
    expect(marks()).toBe(0);
  });
});

describe("EmoteBar toggle", () => {
  it("opens on demand and closes after a pick, a tap elsewhere or at the end", () => {
    document.body.innerHTML = '<button id="t"></button><div id="bar"></div><p id="else"></p>';
    const onPick = vi.fn();
    const bar = new EmoteBar($("#bar"), onPick, $("#t"));
    const tap = (el) => {
      el.dispatchEvent(new Event("pointerdown", { bubbles: true }));
      el.click();
    };
    bar.setVisible(true);
    expect(bar.open).toBe(false);
    tap($("#t"));
    expect(bar.open).toBe(true);
    expect($("#t").getAttribute("aria-expanded")).toBe("true");
    tap(document.querySelectorAll(".emote-btn")[2]);
    expect(onPick).toHaveBeenCalledWith(EMOTES[2].id);
    expect(bar.open).toBe(false);
    tap($("#t"));
    tap($("#else"));
    expect(bar.open).toBe(false);
    tap($("#t"));
    bar.setVisible(false);
    expect(bar.open).toBe(false);
    expect($("#t").classList.contains("hidden")).toBe(true);
  });
});
