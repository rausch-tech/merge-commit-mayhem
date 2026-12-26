// The real page with the real main.js and a faked socket: whoever inherits the
// host role gets the buttons that come with it, in the round and at its end.

import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { beforeAll, describe, expect, it, vi } from "vitest";

const $ = (id) => document.getElementById(id);
const hidden = (id) => $(id).classList.contains("hidden");

let socket;
class FakeSocket {
  static OPEN = 1;
  readyState = 1;
  sent = [];
  constructor() {
    socket = this;
    this.listeners = {};
  }
  addEventListener(type, handler) {
    (this.listeners[type] ??= []).push(handler);
  }
  emit(type, event) {
    this[`on${type}`]?.(event);
    for (const handler of this.listeners[type] || []) handler(event);
  }
  receive(type, payload) {
    this.emit("message", { data: JSON.stringify({ type, payload }) });
  }
  send(raw) {
    this.sent.push(JSON.parse(raw));
  }
  close() {}
}

const player = (id, isHost) => ({
  id,
  name: id,
  color: "#4ade80",
  x: 10,
  y: 10,
  isHost,
  isAlive: true,
  isConnected: true,
});
const gameState = (phase, iAmHost) => ({
  phase,
  remainingSeconds: 60,
  players: [player("me", iAmHost)],
  roster: [player("me")],
  tasks: [],
  sabotages: [],
  events: [],
});

describe("host handover", () => {
  beforeAll(async () => {
    const page = readFileSync(resolve("static/index.html"), "utf8");
    document.body.innerHTML = page
      .slice(page.indexOf("<body"), page.indexOf("</body>"))
      .replace(/<body[^>]*>/, "")
      .replace(/<script[\s\S]*?<\/script>/g, "");
    vi.stubGlobal("WebSocket", FakeSocket);
    vi.stubGlobal("fetch", () => Promise.reject(new Error("offline")));
    vi.spyOn(console, "warn").mockImplementation(() => {}); // the missing kinds
    vi.stubGlobal("requestAnimationFrame", () => 0);
    const context = new Proxy({}, { get: (t, k) => t[k] ?? (() => context), set: () => true });
    vi.spyOn(HTMLCanvasElement.prototype, "getContext").mockReturnValue(context);
    await import("../static/main.js");
    socket.emit("open", {});
    socket.receive("room_joined", { roomCode: "ABCD", playerId: "me", isHost: false, map: null });
  });

  it("offers to abort the round to a host who inherits it mid-round", () => {
    socket.receive("game_state", gameState("playing", false));
    expect(hidden("menu-abort-btn")).toBe(true);
    socket.receive("game_state", gameState("playing", true));
    expect(hidden("menu-abort-btn")).toBe(false);
    socket.receive("game_state", gameState("playing", false));
    expect(hidden("menu-abort-btn")).toBe(true);
  });

  it("swaps the waiting line for the lobby button on the end screen", () => {
    socket.receive("game_state", gameState("ended", false));
    socket.receive("game_ended", { winner: "release_team", reason: "", players: [] });
    expect(hidden("endscreen-reset")).toBe(true);
    expect(hidden("endscreen-wait")).toBe(false);
    socket.receive("game_state", gameState("ended", true));
    expect(hidden("endscreen-reset")).toBe(false);
    expect(hidden("endscreen-wait")).toBe(true);
    $("endscreen-reset").click();
    expect(socket.sent.at(-1).type).toBe("return_to_lobby");
  });
});
