// The real page and main.js on a faked socket: who loses the seat for good must
// not fight for it, and the lobby and the verdict cope with what the server sends.

import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { beforeEach, describe, expect, it, vi } from "vitest";

import { errorText } from "../static/errors.js";
import { loadSession } from "../static/session.js";

const $ = (id) => document.getElementById(id);
const hidden = (id) => $(id).classList.contains("hidden");

let sockets = [];
const last = () => sockets.at(-1);
class FakeSocket {
  static OPEN = 1;
  readyState = 0;
  sent = [];
  listeners = {};
  constructor() {
    sockets.push(this);
  }
  addEventListener(type, handler) {
    (this.listeners[type] ??= []).push(handler);
  }
  emit(type, event = {}) {
    for (const handler of this.listeners[type] || []) handler(event);
  }
  open() {
    this.readyState = 1;
    this.emit("open");
  }
  drop(code) {
    this.readyState = 3;
    this.emit("close", { code });
  }
  receive(type, payload) {
    this.emit("message", { data: JSON.stringify({ type, payload }) });
  }
  send(raw) {
    this.sent.push(JSON.parse(raw));
  }
}

const player = (id, extra = {}) => ({
  id,
  name: id,
  color: "#4ade80",
  x: 10,
  y: 10,
  isHost: id === "me",
  isAlive: true,
  isConnected: true,
  ...extra,
});
const gameState = (phase, extra = {}) => ({
  phase,
  remainingSeconds: 60,
  players: [player("me")],
  roster: [player("me"), player("Bo")],
  tasks: [],
  sabotages: [],
  events: [],
  meeting: null,
  ...extra,
});
const map = { id: "m", size: { width: 100, height: 100 }, rooms: [], doors: [], mapObjects: [] };

beforeEach(async () => {
  vi.resetModules();
  vi.useFakeTimers();
  sockets = [];
  sessionStorage.clear();
  const page = readFileSync(resolve("static/index.html"), "utf8");
  document.body.innerHTML = page
    .slice(page.indexOf("<body"), page.indexOf("</body>"))
    .replace(/<body[^>]*>/, "")
    .replace(/<script[\s\S]*?<\/script>/g, "");
  vi.stubGlobal("WebSocket", FakeSocket);
  vi.stubGlobal("fetch", () => Promise.reject(new Error("offline")));
  vi.spyOn(console, "warn").mockImplementation(() => {});
  vi.stubGlobal("requestAnimationFrame", () => 0);
  const context = new Proxy({}, { get: (t, k) => t[k] ?? (() => context), set: () => true });
  vi.spyOn(HTMLCanvasElement.prototype, "getContext").mockReturnValue(context);
  await import("../static/main.js");
  last().open();
  last().receive("room_joined", {
    roomCode: "ABCD",
    playerId: "me",
    rejoinToken: "t",
    isHost: true,
    map,
  });
});

describe("a connection that is over for good", () => {
  it("still reconnects and rejoins after an ordinary drop", () => {
    last().drop(1006);
    expect(hidden("connection-lost")).toBe(false);
    vi.advanceTimersByTime(5000);
    expect(sockets.length).toBe(2);
    last().open();
    expect(last().sent[0].type).toBe("rejoin");
  });

  it.each([
    ["error and close", true],
    ["close code only", false],
  ])("gives the seat up after a takeover: %s", (_, withError) => {
    last().receive("game_state", gameState("playing"));
    if (withError) last().receive("error", { code: "SEAT_TAKEN_OVER", message: "x" });
    last().drop(4001);
    vi.advanceTimersByTime(60000);
    expect(sockets.length).toBe(1);
    expect(loadSession()).toBeNull();
    expect(hidden("lobby-start")).toBe(false);
    expect(hidden("game-screen")).toBe(true);
    expect(hidden("connection-lost")).toBe(true);
    expect(hidden("toast")).toBe(false); // also a minute later
    expect($("toast").textContent).toBe("Du spielst jetzt in einem anderen Fenster weiter.");
  });

  it("opens a new connection with the next join, not with stray input", () => {
    last().drop(4001);
    window.dispatchEvent(new KeyboardEvent("keydown", { code: "KeyW" }));
    expect(sockets.length).toBe(1);
    $("input-name").value = "Ada";
    $("input-room-code").value = "WXYZ";
    $("btn-join").click();
    expect(sockets.length).toBe(2);
    last().open();
    expect(last().sent).toEqual([
      { type: "join_room", payload: { roomCode: "WXYZ", playerName: "Ada" } },
    ]);
  });
});

describe("language model in the chat", () => {
  it("is announced next to the chat, in the lobby and in the meeting", () => {
    last().receive("room_joined", { roomCode: "ABCD", playerId: "me", isHost: true });
    expect(hidden("chat-model-note")).toBe(true);
    last().receive("room_joined", {
      roomCode: "ABCD",
      playerId: "me",
      isHost: true,
      botChatModel: true,
    });
    expect(hidden("chat-model-note")).toBe(false);
    expect($("chat-model-note").textContent).toContain("Sprachmodell");
    expect($("chat-model-note").closest('[data-chat-slot="lobby"]')).not.toBeNull();
    last().receive("game_state", gameState("meeting", { meeting: { remainingSeconds: 50 } }));
    expect($("chat-model-note").closest('[data-chat-slot="meeting"]')).not.toBeNull();
    expect(hidden("chat-model-note")).toBe(false);
  });
});

describe("lobby", () => {
  it("marks who is offline and keeps the map when a frame has none", () => {
    const players = [player("me"), player("Bo", { isConnected: false })];
    last().receive("lobby_state", { roomCode: "ABCD", players, availableMaps: [] });
    const rows = document.querySelectorAll(".lobby-player");
    expect(rows[0].textContent).not.toContain("offline");
    expect(rows[1].textContent).toContain("offline");
    expect(rows[1].classList.contains("offline")).toBe(true);
    expect(() => last().receive("game_state", gameState("playing"))).not.toThrow();
  });
});

describe("verdict", () => {
  it("shows the result while the world waits, without vote or actions", () => {
    last().receive("game_state", gameState("meeting", { meeting: { remainingSeconds: 1 } }));
    expect(hidden("meeting-overlay")).toBe(false);
    last().receive("game_state", gameState("verdict"));
    last().receive("voting_result", {
      removedPlayerId: "Bo",
      removedPlayerName: "Bo",
      wasChaosAgent: true,
    });
    expect(hidden("meeting-overlay")).toBe(true);
    expect(hidden("voting-result-toast")).toBe(false);
    expect($("voting-result-text").textContent).toContain("Bo fliegt raus");
    expect(hidden("menu-abort-btn")).toBe(false);
    expect(hidden("endscreen")).toBe(true);
  });
});

it("has a German text for every new code", () => {
  for (const code of [
    "PLAYER_OFFLINE",
    "SERVER_BUSY",
    "TOO_MANY_ROOMS",
    "TOO_MANY_CONNECTIONS",
    "ROOM_CLOSED",
    "IDLE",
    "SEAT_TAKEN_OVER",
  ])
    expect(errorText({ code })).not.toBe(code);
  expect(errorText({ code: "PLAYER_OFFLINE", message: "Gerade offline: Bo." })).toContain("Bo");
});
