// Chat, roster based meetings, end screen, alerts: everything that shows text
// typed by other players or changes between rounds.

import { beforeEach, describe, expect, it, vi } from "vitest";

import { Alerts } from "../static/alerts.js";
import { ChatPanel, chatSlotFor } from "../static/chat.js";
import { inviteUrl, roomFromSearch } from "../static/client-links.js";
import { saveErrorText } from "../static/editor/save-error.js";
import { EndscreenOverlay } from "../static/endscreen.js";
import { errorText } from "../static/errors.js";
import { EventFeed } from "../static/eventfeed.js";
import { MeetingOverlay } from "../static/meetings.js";
import { SabotagePanel } from "../static/sabotages.js";
import { TakedownButton } from "../static/takedown.js";

const EVIL = '<img src=x onerror="boom()">';
const fakeWs = () => ({
  sent: [],
  send(type, payload) {
    this.sent.push({ type, payload });
  },
});
const $ = (sel) => document.querySelector(sel);

describe("ChatPanel", () => {
  let ws;
  let chat;
  beforeEach(() => {
    vi.useFakeTimers();
    document.body.innerHTML = `
      <div data-chat-slot="lobby"></div><div data-chat-slot="meeting"></div>
      <div data-chat-slot="ghost"></div>
      <section id="chat"><ol id="chat-log"></ol>
        <form id="chat-form"><input id="chat-input" /><button id="chat-send"></button></form>
      </section>`;
    ws = fakeWs();
    chat = new ChatPanel($("#chat"), ws);
  });

  it("knows where chatting is allowed", () => {
    expect(chatSlotFor("playing", false)).toBeNull();
    expect(chatSlotFor("playing", true)).toBe("ghost");
    expect(chatSlotFor("meeting", false)).toBe("meeting");
  });

  it("moves with the phase and hides while the living play", () => {
    chat.place("lobby", false);
    expect($('[data-chat-slot="lobby"] #chat')).not.toBeNull();
    chat.place("meeting", false);
    expect($('[data-chat-slot="meeting"] #chat')).not.toBeNull();
    chat.place("playing", false);
    expect($("#chat").classList.contains("hidden")).toBe(true);
  });

  it("shows markup as text", () => {
    chat.add({ seq: 1, playerId: "x", name: EVIL, color: "#fff", text: EVIL });
    expect($("#chat-log img")).toBeNull();
    expect($("#chat-log").textContent).toContain(EVIL);
  });

  it("ignores a repeated seq", () => {
    const msg = { seq: 4, playerId: "x", name: "A", text: "hi" };
    chat.add(msg);
    chat.add(msg);
    expect(document.querySelectorAll(".chat-line").length).toBe(1);
  });

  it("sends trimmed text and at most once per second", () => {
    const submit = () => $("#chat-form").dispatchEvent(new Event("submit", { cancelable: true }));
    $("#chat-input").value = "  moin ";
    submit();
    $("#chat-input").value = "zweite";
    submit();
    expect(ws.sent).toEqual([{ type: "send_chat", payload: { text: "moin" } }]);
    expect($("#chat-input").value).toBe("zweite");
    vi.advanceTimersByTime(1100);
    submit();
    expect(ws.sent.length).toBe(2);
  });
});

describe("MeetingOverlay with a roster", () => {
  it("lists out-of-sight players, marks the dead and keeps names as text", () => {
    document.body.innerHTML = `
      <div id="m" class="hidden"><h1 id="meeting-title"></h1><p id="meeting-countdown"></p>
      <ul id="meeting-vote-list"></ul><button id="meeting-skip-btn"></button>
      <p id="meeting-status"></p></div>`;
    const ws = fakeWs();
    const overlay = new MeetingOverlay($("#m"), ws);
    overlay.update({
      meeting: { title: "T", remainingSeconds: 9, alreadyVoted: ["b"], votesCount: { b: 2 } },
      ownPlayerId: "a",
      players: [
        { id: "a", name: "Ada", color: "#4ade80", isAlive: true },
        { id: "d", name: "Dead", color: "#60a5fa", isAlive: false },
        { id: "b", name: EVIL, color: "#fb923c", isAlive: true },
      ],
    });
    expect(document.querySelectorAll(".meeting-vote-row").length).toBe(2);
    expect($("#meeting-vote-list").lastElementChild.className).toBe("meeting-dead-row");
    expect($("#m img")).toBeNull();
    expect($("#meeting-status").textContent).toContain("1 von 2");
    document.querySelectorAll(".meeting-vote-btn")[1].click();
    expect(ws.sent).toEqual([{ type: "cast_vote", payload: { targetPlayerId: "b" } }]);
  });
});

describe("EndscreenOverlay", () => {
  it("never parses names, awards or the postmortem as markup", () => {
    document.body.innerHTML = `
      <div id="e" class="hidden"><h1 id="endscreen-banner"></h1><p id="endscreen-reason"></p>
      <ul id="endscreen-players"></ul><button id="endscreen-reset"></button>
      <div id="endscreen-awards-block"><ul id="endscreen-awards"></ul></div>
      <div id="endscreen-postmortem-block"><div id="endscreen-postmortem"></div></div></div>`;
    const end = new EndscreenOverlay($("#e"), fakeWs());
    end.applyFinalSummary({
      awards: [{ title: EVIL, playerName: EVIL, reason: EVIL }],
      postmortem: `## Titel\n- **fett** und ${EVIL}`,
    });
    end.show(
      { winner: "release_team", players: [{ id: "a", name: EVIL, role: "developer", team: "x" }] },
      true
    );
    expect($("#e img")).toBeNull();
    expect($("#endscreen-postmortem strong").textContent).toBe("Titel");
    expect($("#endscreen-postmortem li").textContent).toContain("fett und");
  });
});

describe("Alerts", () => {
  const map = { rooms: [{ id: "lab", title: "Labor", x: 0, y: 0, width: 100, height: 100 }] };
  let alerts;
  beforeEach(() => {
    document.body.innerHTML = `
      <div id="b" class="hidden"><span id="meltdown-clock"></span><i id="meltdown-bar"></i>
      <ul id="meltdown-points"></ul></div><ul id="p"></ul>`;
    alerts = new Alerts($("#b"), $("#p"));
  });

  it("reports start and end once and shows point states", () => {
    const meltdown = {
      remainingSeconds: 41.2,
      totalSeconds: 60,
      points: [
        { id: "1", room: "lab", x: 1, y: 1, latched: true, expiresIn: 3.1 },
        { id: "2", room: "lab", x: 2, y: 2, latched: false, expiresIn: 0 },
      ],
    };
    const input = { meltdown, panels: [], map, phase: "playing" };
    expect(alerts.update(input)).toBe("started");
    expect(alerts.update(input)).toBeNull();
    expect($("#meltdown-clock").textContent).toBe("0:42");
    expect($("#meltdown-points").textContent).toBe("Laborhält noch 4 sLaboroffen");
    expect(alerts.update({ ...input, meltdown: null })).toBe("resolved");
  });

  it("names the room of a broken panel", () => {
    const panels = [{ sabotageId: "lights_out", x: 5, y: 5 }];
    alerts.update({ meltdown: null, panels, map, phase: "playing" });
    expect($("#p").textContent).toContain("Labor");
    alerts.update({ meltdown: null, panels, map, phase: "meeting" });
    expect($("#p").children.length).toBe(0);
  });
});

describe("state across rounds", () => {
  it("event feed restarts when the sequence starts over", () => {
    document.body.innerHTML = '<aside id="f"></aside>';
    const feed = new EventFeed($("#f"));
    feed.render([{ seq: 40, severity: "info", message: "alt" }]);
    feed.render([{ seq: 1, severity: "info", message: "neu" }]);
    expect($("#f").textContent).toBe("neu");
  });

  it("sabotage panel follows the new chaos role", () => {
    document.body.innerHTML = '<div id="s"></div>';
    const panel = new SabotagePanel($("#s"), fakeWs());
    const ids = () =>
      [...document.querySelectorAll(".sabotage-btn")].map((b) => b.dataset.sabotageId);
    panel.setAvailable(["ci_cd_red", "prod_meltdown"]);
    panel.setAvailable(["lights_out", "prod_meltdown"]);
    expect(ids()).toEqual(["lights_out", "prod_meltdown"]);
    expect($("#s").textContent).toContain("Prod ist Lava");
  });
});

describe("TakedownButton", () => {
  it("reaches 64 px, not further, and respects the cooldown", () => {
    document.body.innerHTML = '<button id="t"><span class="action-label"></span></button>';
    const ws = fakeWs();
    const btn = new TakedownButton($("#t"), ws);
    const update = (x, cooldown = 0) =>
      btn.update({
        phase: "playing",
        ownPlayerId: "a",
        ownTeam: "chaos_agents",
        cooldown,
        players: [
          { id: "a", x: 0, y: 0, isAlive: true },
          { id: "b", name: "Ben", x, y: 0, isAlive: true },
        ],
      });
    update(65);
    expect(btn.trigger()).toBe(false);
    update(64, 3);
    expect(btn.trigger()).toBe(false);
    update(64);
    expect(btn.trigger()).toBe(true);
    expect(ws.sent[0].payload).toEqual({ targetPlayerId: "b" });
  });
});

describe("links and error texts", () => {
  it("builds invites for the client that exists", () => {
    expect(inviteUrl("https://x.dev", "ABCD", true)).toBe("https://x.dev/godot/?room=ABCD");
    expect(inviteUrl("https://x.dev", "ABCD", false)).toBe("https://x.dev/play?room=ABCD");
  });

  it("accepts only plausible room codes", () => {
    expect(roomFromSearch("?room=abcd")).toBe("ABCD");
    expect(roomFromSearch("?room=<b>x")).toBe("");
    expect(roomFromSearch("")).toBe("");
  });

  it("always has something readable to say", () => {
    expect(errorText({ code: "SERVER_FULL" }).length).toBeGreaterThan(10);
    expect(errorText({ code: "NEVER_HEARD_OF", message: "Vom Server" })).toBe("Vom Server");
  });

  it("explains refused map saves", () => {
    expect(saveErrorText(403, "Speichern ist aus.")).toBe("Speichern ist aus.");
    expect(saveErrorText(403)).toContain("JSON");
    const list = saveErrorText(422, [{ loc: ["body", "rooms", 0], msg: "zu klein" }]);
    expect(list).toContain("rooms.0: zu klein");
    expect(list).not.toContain("[object");
  });
});
