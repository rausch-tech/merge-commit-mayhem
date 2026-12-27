import { WorldActions } from "./actions.js";
import { Alerts } from "./alerts.js";
import { playCue, playTaskComplete, wireAudioControls, wireGlobalClickSound } from "./audio.js";
import { ChatPanel } from "./chat.js";
import { roomFromSearch } from "./client-links.js";
import { EmoteBar, EMOTES } from "./emotes.js";
import { EndscreenOverlay } from "./endscreen.js";
import { errorText } from "./errors.js";
import { EventFeed } from "./eventfeed.js";
import { Hud } from "./hud.js";
import {
  attachHotkeys,
  attachInput,
  attachRepairInteraction,
  attachTaskInteraction,
  attachVentInteraction,
} from "./input.js";
import { ensureKindsLoaded } from "./kinds.js";
import { LobbyView } from "./lobby.js";
import { EmergencyMeetingBtn, MeetingOverlay, VotingResultToast } from "./meetings.js";
import { mateNames, matesLine } from "./mates.js";
import { InGameMenu } from "./menu.js";
import { MiniGameModal } from "./minigames/base.js";
import { Renderer } from "./render.js";
import { ReportButton } from "./report.js";
import { RoleIntroModal } from "./role_intro.js";
import { SabotagePanel } from "./sabotages.js";
import { clearSession, loadSession, saveSession } from "./session.js";
import { TakedownButton } from "./takedown.js";
import { TaskList } from "./tasks.js";
import { TouchControls } from "./touch-controls.js";
import { WsClient } from "./ws.js";

// Only needed to label kinds the renderer has no drawing for.
ensureKindsLoaded().catch((err) => {
  // eslint-disable-next-line no-console
  console.warn("[mcm] /api/kinds not available:", err);
});

const state = {
  playerId: null,
  isHost: false,
  roomCode: null,
  phase: "lobby",
  players: [], // only who is in sight
  roster: [], // everybody, with the publicly known isAlive
  ownRole: null,
  chaosMates: null, // ids, null until the first private_state of a round
  map: null,
  bodies: [],
  tasks: [],
  takedownCooldown: 0,
  abilityUsed: false,
  amDead: false,
  finalSummary: null,
  meltdown: null,
};

const $ = (id) => document.getElementById(id);
const els = {
  lobbyScreen: $("lobby-screen"),
  gameScreen: $("game-screen"),
  hud: $("hud"),
  toast: $("toast"),
  connection: $("connection-lost"),
  ghostBanner: $("ghost-banner"),
  abilityBtn: $("ability-btn"),
};

const ws = new WsClient(`${location.protocol === "https:" ? "wss" : "ws"}://${location.host}/ws`);
const hud = new Hud();
const renderer = new Renderer($("game-canvas"));
const lobby = new LobbyView(els.lobbyScreen, ws, { onError: showToast });
const taskList = new TaskList($("task-sidebar"));
const eventFeed = new EventFeed($("event-feed"));
const chat = new ChatPanel($("chat"), ws);
const alerts = new Alerts($("meltdown-banner"), $("panel-alerts"));
const sabotagePanel = new SabotagePanel($("sabotage-panel"), ws);
const endscreen = new EndscreenOverlay($("endscreen"), ws);
const roleIntro = new RoleIntroModal($("role-intro"));
const meetingOverlay = new MeetingOverlay($("meeting-overlay"), ws);
const votingResultToast = new VotingResultToast($("voting-result-toast"));
const emergencyBtn = new EmergencyMeetingBtn($("emergency-meeting-btn"), ws);
const takedownBtn = new TakedownButton($("takedown-btn"), ws);
const reportBtn = new ReportButton($("report-btn"), ws);
const miniGameModal = new MiniGameModal($("mini-game-modal"), ws);

// --- small helpers ----------------------------------------------------------

let toastTimer = null;
function showToast(text, { stays = false } = {}) {
  els.toast.textContent = text;
  els.toast.classList.remove("hidden");
  clearTimeout(toastTimer);
  if (!stays) toastTimer = setTimeout(() => els.toast.classList.add("hidden"), 4000);
}

function warRoomBounds(map) {
  const room = (map?.rooms || []).find((r) => r.id === map.warRoomId);
  if (!room) return null;
  return { xMin: room.x, yMin: room.y, xMax: room.x + room.width, yMax: room.y + room.height };
}

function setMap(map) {
  state.map = map;
  renderer.setMap(map);
  taskList.setMap(map);
}

function layout() {
  renderer.insetTop = els.hud.offsetHeight;
  renderer.resize();
}

/** Back to a clean slate between rounds; keeps room and identity. */
function resetRound() {
  state.phase = "lobby";
  state.amDead = false;
  state.ownRole = null;
  state.chaosMates = null;
  state.players = [];
  state.bodies = [];
  state.tasks = [];
  state.finalSummary = null;
  state.meltdown = null;
  state.abilityUsed = false;
  renderer.resetRound();
  els.ghostBanner.classList.add("hidden");
  alerts.update({ meltdown: null, panels: [], map: state.map, phase: "lobby" });
  endscreen.hide();
  meetingOverlay.hide();
  emergencyBtn.reset();
  roleIntro.reset();
  sabotagePanel.setAvailable([]);
}

const menu = new InGameMenu($("in-game-menu"), $("audio-controls"), {
  onLeave: () => {
    ws.send("leave_room", {});
    clearSession();
    leaveToStart();
  },
  onAbort: () => ws.send("abort_round", {}),
});

// The server has already dropped the player record. The socket stays open, the
// next join_room creates a fresh identity.
function leaveToStart() {
  resetRound();
  Object.assign(state, { playerId: null, isHost: false, roomCode: null, roster: [] });
  renderer.setOwnPlayerId(null);
  setMap(null);
  chat.clear();
  els.gameScreen.classList.add("hidden");
  els.lobbyScreen.classList.remove("hidden");
  lobby.showStart();
  refreshMenu();
}

// Close codes after which the seat is gone or was never there. An error frame
// with the same meaning comes first, but it can get lost.
const FINAL_CLOSE = {
  4001: "SEAT_TAKEN_OVER",
  4002: "ROOM_CLOSED",
  4003: "TOO_MANY_CONNECTIONS",
  4004: "IDLE",
};

/** No reconnect, no memory of the seat, and the reason stays on screen: the
 * player is probably looking at another window right now. */
function endConnection(code) {
  ws.stop();
  clearSession();
  if (state.playerId) leaveToStart();
  els.connection.classList.add("hidden");
  showToast(errorText({ code }), { stays: true });
}

function refreshMenu() {
  menu.update({
    inRoom: !!state.playerId,
    isHost: state.isHost,
    phase: state.phase,
    ownRole: state.ownRole,
    matesLine: currentMatesLine(),
    tasks: state.tasks,
  });
}

function currentMatesLine() {
  if (!state.chaosMates) return "";
  return matesLine(state.ownRole?.team, mateNames(state.chaosMates, state.roster));
}

/** Names come with the roster, ids with private_state: refresh on both. */
function refreshMates() {
  renderer.setChaosMates(state.chaosMates);
  roleIntro.setMates(currentMatesLine());
}

function refreshAbility() {
  const role = state.ownRole;
  const usable = !!role?.abilityId && !state.amDead && state.phase === "playing";
  els.abilityBtn.classList.toggle("hidden", !usable);
  if (!usable) return;
  els.abilityBtn.querySelector(".action-label").textContent = state.abilityUsed
    ? `${role.abilityLabel} (verbraucht)`
    : role.abilityLabel || "Fähigkeit";
  els.abilityBtn.disabled = state.abilityUsed;
  els.abilityBtn.title = role.abilityHint || "";
}

function refreshActions() {
  const common = { phase: state.phase, players: state.players, ownPlayerId: state.playerId };
  worldActions.update({ phase: state.phase, tasks: state.tasks, renderer });
  takedownBtn.update({
    ...common,
    ownTeam: state.ownRole?.team || null,
    mates: state.chaosMates || [],
    cooldown: state.takedownCooldown,
  });
  reportBtn.update({ ...common, bodies: state.bodies });
  emergencyBtn.update({
    ...common,
    warRoomBounds: warRoomBounds(state.map),
    meltdownActive: !!state.meltdown,
  });
}

// --- server messages --------------------------------------------------------

// Frames of the room we just left may still be in flight.
const onInRoom = (type, handler) =>
  ws.on(type, (payload) => {
    if (state.playerId) handler(payload);
  });

// The history comes right behind room_joined and should not ring.
const CHAT_REPLAY_MS = 700;
let joinedAt = 0;

ws.on("room_joined", (payload) => {
  if (state.roomCode !== payload.roomCode) chat.clear();
  if (!state.playerId) els.toast.classList.add("hidden");
  joinedAt = performance.now();
  state.playerId = payload.playerId;
  state.isHost = payload.isHost;
  state.roomCode = payload.roomCode;
  saveSession(payload);
  renderer.setOwnPlayerId(payload.playerId);
  setMap(payload.map || null);
  lobby.onJoined(payload);
  chat.setModelNote(!!payload.botChatModel);
  chat.place("lobby", false);
  refreshMenu();
});

onInRoom("lobby_state", (payload) => {
  resetRound();
  state.roster = payload.players;
  const me = payload.players.find((p) => p.id === state.playerId);
  if (me) state.isHost = !!me.isHost;
  if (payload.map && Object.keys(payload.map).length > 0) setMap(payload.map);
  els.gameScreen.classList.add("hidden");
  els.lobbyScreen.classList.remove("hidden");
  lobby.showWaiting();
  lobby.render({
    players: payload.players,
    isHost: state.isHost,
    availableMaps: payload.availableMaps || [],
    selectedMapId: payload.selectedMapId || "",
  });
  chat.place("lobby", false);
  refreshMenu();
});

onInRoom("private_role", (payload) => {
  state.ownRole = payload;
  hud.setRole(payload.title || payload.role, payload.team, payload.role);
  sabotagePanel.setAvailable(payload.availableSabotages || []);
  renderer.setOwnTeam(payload.team);
  renderer.setPersonalTasks(payload.assignedTaskIds);
  taskList.setPersonal(payload.assignedTaskIds || [], payload.strengthCategories || []);
  roleIntro.show(payload);
  refreshMates();
  refreshAbility();
  refreshMenu();
});

const previousTaskStatus = {};

function noticeFinishedTasks(tasks) {
  for (const t of tasks) {
    if (previousTaskStatus[t.id] === "in_progress" && t.status === "cooldown") playTaskComplete();
    previousTaskStatus[t.id] = t.status;
  }
}

let lastTickSecond = null;

function applyMeltdown(payload, panels) {
  state.meltdown = payload.meltdown || null;
  renderer.setMeltdown(state.meltdown);
  const change = alerts.update({
    meltdown: state.meltdown,
    panels,
    map: state.map,
    phase: payload.phase,
  });
  if (change === "started") playCue("meltdown");
  if (change === "resolved" && payload.phase === "playing") {
    playCue("resolved");
    showToast("Hotfix sitzt. Die Lava fließt ab.");
  }
  const second = state.meltdown ? Math.ceil(state.meltdown.remainingSeconds) : null;
  if (second !== null && second <= 10 && second !== lastTickSecond) playCue("meltdownTick");
  lastTickSecond = second;
}

onInRoom("game_state", (payload) => {
  const entering = els.gameScreen.classList.contains("hidden");
  if (entering) {
    els.lobbyScreen.classList.add("hidden");
    els.gameScreen.classList.remove("hidden");
    // The canvas was hidden until now, its first measurable size is here.
    layout();
  }
  if (payload.phase === "meeting" && state.phase !== "meeting") playCue("meeting");
  // The role card would cover the vote.
  if (payload.phase === "meeting") roleIntro.hide();
  state.phase = payload.phase;
  state.players = payload.players || [];
  state.roster = payload.roster || state.players;
  state.bodies = payload.bodies || [];
  state.tasks = payload.tasks || [];
  if (payload.finalSummary) {
    state.finalSummary = payload.finalSummary;
    endscreen.applyFinalSummary(payload.finalSummary);
  }

  // Own entry is always in `players`. If it is missing for one tick (mid
  // disconnect), keep the previous state instead of flickering.
  const me = state.players.find((p) => p.id === state.playerId);
  if (me) {
    state.amDead = me.isAlive === false;
    // The host role moves on when its owner leaves or drops.
    state.isHost = !!me.isHost;
    endscreen.setHost(state.isHost);
  }
  els.ghostBanner.classList.toggle("hidden", !state.amDead || payload.phase !== "playing");
  $("bottom-right").classList.toggle("hidden", state.amDead);

  const activeIds = new Set((payload.sabotages || []).filter((s) => s.active).map((s) => s.id));
  const panels = (payload.sabotagePanels || []).filter((p) => activeIds.has(p.sabotageId));

  renderer.setTasks(state.tasks);
  renderer.setBodies(state.bodies);
  renderer.setActivePanels(panels);
  renderer.setLightsOff(!!payload.lightsOff);
  renderer.setVents(payload.vents || []);
  renderer.setSabotagesPayload(payload.sabotages || []);
  applyMeltdown(payload, panels);
  renderer.setPlayers(state.players); // last: recomputes what is in reach

  taskList.render(state.tasks, { commsDown: !!payload.commsDown });
  noticeFinishedTasks(state.tasks);
  hud.setTimer(payload.remainingSeconds);
  hud.setStats(payload);
  sabotagePanel.updateFromGameState(payload.sabotages || [], {
    disabledByOwnDeath: state.amDead,
    disabledByCommsDown: !!payload.commsDown,
    objectAvailability: renderer.sabotageObjectAvailability,
  });
  eventFeed.render(payload.events || []);
  meetingOverlay.update({
    meeting: payload.meeting,
    players: state.roster,
    ownPlayerId: state.playerId,
    mates: state.chaosMates || [],
  });
  refreshMates();
  emoteBar.setVisible(payload.phase === "playing" && !state.amDead);
  chat.place(payload.phase, state.amDead);
  refreshActions();
  refreshAbility();
  refreshMenu();
  document.body.style.setProperty("--rail-top", `${renderer.minimapBottom || 0}px`);
});

onInRoom("private_state", (payload) => {
  state.takedownCooldown = payload.takedownCooldownRemaining || 0;
  state.abilityUsed = !!payload.abilityUsed;
  state.chaosMates = payload.chaosMates || [];
  refreshMates();
  hud.setMyCoffee(payload.coffeeEnergy ?? 100, payload.coffeeMax ?? 100);
  renderer.setVision(payload.visionRadius, payload.inLava);
  document.body.classList.toggle("in-lava", !!payload.inLava);
  refreshAbility();
});

onInRoom("mini_game_started", (payload) => miniGameModal.onStarted(payload));
ws.on("mini_game_state", (payload) => miniGameModal.onState(payload));
ws.on("mini_game_completed", (payload) => miniGameModal.onCompleted(payload));

onInRoom("chat_message", (payload) => {
  const fresh = chat.add(payload, state.playerId) && performance.now() - joinedAt > CHAT_REPLAY_MS;
  if (fresh && payload.playerId !== state.playerId) playCue("chat");
});

onInRoom("voting_result", (payload) => votingResultToast.show(payload));

onInRoom("game_ended", (payload) => {
  state.phase = "ended";
  meetingOverlay.hide();
  roleIntro.hide();
  endscreen.applyFinalSummary(state.finalSummary);
  endscreen.show(payload, state.isHost, state.roster);
  emoteBar.setVisible(false);
  chat.place("ended", state.amDead);
  alerts.update({ meltdown: null, panels: [], map: state.map, phase: "ended" });
  refreshActions();
  refreshAbility();
});

ws.on("error", (payload) => {
  if (Object.values(FINAL_CLOSE).includes(payload.code)) {
    endConnection(payload.code);
    return;
  }
  if (payload.code === "NO_MEETING_LEFT") emergencyBtn.markMeetingUsed();
  if (payload.code === "REJOIN_NOT_AVAILABLE") {
    clearSession();
    leaveToStart();
  }
  showToast(errorText(payload));
});

// --- input ------------------------------------------------------------------

attachInput(ws);
const worldActions = new WorldActions({
  taskBtn: $("task-btn"),
  repairBtn: $("repair-btn"),
  ventBtn: $("vent-btn"),
  task: attachTaskInteraction(ws, renderer, () => miniGameModal.isOpen()),
  repair: attachRepairInteraction(ws, renderer),
  vent: attachVentInteraction(ws, renderer),
});

const sendEmote = (emote) => {
  if (state.phase === "playing" && !state.amDead) ws.send("send_emote", { emote });
};
const emoteBar = new EmoteBar($("emote-bar"), sendEmote, $("emote-toggle"));

attachHotkeys({
  KeyQ: () => takedownBtn.trigger(),
  KeyR: () => reportBtn.trigger(),
  KeyM: () => emergencyBtn.trigger(),
  Enter: (e) => {
    // Enter on a focused button must stay a click.
    if (document.activeElement?.tagName === "BUTTON") return;
    if (chat.focus()) e.preventDefault();
  },
  ...Object.fromEntries(EMOTES.map((e, i) => [`Digit${i + 1}`, () => sendEmote(e.id)])),
});

els.abilityBtn.addEventListener("click", () => ws.send("use_ability", {}));
$("menu-btn").addEventListener("click", () => menu.toggle());

if (window.matchMedia?.("(pointer: coarse)").matches) {
  document.body.classList.add("touch-active");
  $("touch-joystick").classList.remove("hidden");
  new TouchControls($("touch-joystick"), { onMove: (axes) => ws.send("player_input", axes) });
}

// Small screens: the task list folds behind its toggle.
$("tasks-toggle").addEventListener("click", () => {
  const open = document.body.classList.toggle("tasks-open");
  $("tasks-toggle").setAttribute("aria-expanded", String(open));
});

// --- boot -------------------------------------------------------------------

new ResizeObserver(layout).observe($("game-canvas"));
window.addEventListener("resize", layout);
renderer.start();

ws.onOpen(() => {
  els.connection.classList.add("hidden");
  const session = loadSession();
  if (!session) return;
  // An invite into another room beats the seat this tab still remembers.
  const invited = roomFromSearch(location.search);
  if (invited && invited !== session.roomCode && !state.playerId) {
    clearSession();
    return;
  }
  ws.send("rejoin", session);
});
ws.onClose((code) => {
  if (FINAL_CLOSE[code]) endConnection(FINAL_CLOSE[code]);
  else els.connection.classList.remove("hidden");
});
ws.connect();
wireGlobalClickSound();
wireAudioControls($("audio-controls"));
