// Keyboard input. Movement is edge-triggered: only send when the axis state
// actually changes. Reset on blur and when a text field takes focus, so no key
// ever stays stuck.

const KEY_MAP = {
  KeyW: "up",
  ArrowUp: "up",
  KeyS: "down",
  ArrowDown: "down",
  KeyA: "left",
  ArrowLeft: "left",
  KeyD: "right",
  ArrowRight: "right",
};

const TEXT_TYPES = new Set(["text", "search", "email", "url", "tel", "password", "number"]);

const TAP_GRACE_MS = 400;

function isTextField(el) {
  if (!el) return false;
  if (el.isContentEditable) return true;
  if (el.tagName === "INPUT") return TEXT_TYPES.has((el.type || "text").toLowerCase());
  return el.tagName === "TEXTAREA";
}

/** True while the player types into a text field; game keys must stay quiet. */
export function isTypingInInput() {
  return isTextField(document.activeElement);
}

export function attachInput(wsClient) {
  const state = { up: false, down: false, left: false, right: false };

  const send = () => wsClient.send("player_input", { ...state });

  const setAxis = (axis, value) => {
    if (state[axis] === value) return false;
    state[axis] = value;
    return true;
  };

  const releaseAll = () => {
    let changed = false;
    for (const axis of Object.keys(state)) changed = setAxis(axis, false) || changed;
    if (changed) send();
  };

  window.addEventListener("keydown", (e) => {
    if (isTypingInInput() || e.ctrlKey || e.metaKey || e.altKey) return;
    const axis = KEY_MAP[e.code];
    if (!axis || e.repeat) return;
    if (setAxis(axis, true)) send();
  });

  // Deliberately not gated on text focus: a key pressed before the field got
  // focus has to be released as well.
  window.addEventListener("keyup", (e) => {
    const axis = KEY_MAP[e.code];
    if (axis && setAxis(axis, false)) send();
  });

  window.addEventListener("blur", releaseAll);
  document.addEventListener("focusin", (e) => {
    if (isTextField(e.target)) releaseAll();
  });
}

/**
 * Wire the E-key (and Space as a friendly alternative) to task hold messages.
 * Pulls the currently in-range task id from the renderer; the server
 * authoritatively decides whether the start is accepted (proximity, cooldown).
 *
 * While a mini-game modal is open, releasing E must not cancel it: a mini-game
 * has its own lifecycle and is only left via the modal's cancel button.
 *
 * Returns {start, stop} so the on-screen button shares the same hold state.
 */
export function attachTaskInteraction(wsClient, renderer, isMiniGameOpen = null) {
  let currentTaskId = null;
  let startedAt = 0;

  const start = () => {
    if (currentTaskId !== null) return; // already holding
    const taskId = renderer.localPlayerInRange;
    if (!taskId) return;
    currentTaskId = taskId;
    startedAt = performance.now();
    wsClient.send("task_hold_start", { taskId });
  };

  const stop = ({ force = false } = {}) => {
    if (currentTaskId === null) return;
    const taskId = currentTaskId;
    currentTaskId = null;
    const sendStop = () => {
      if (!force && isMiniGameOpen && isMiniGameOpen()) return;
      wsClient.send("task_hold_stop", { taskId });
    };
    // A quick tap can end before the server's mini_game_started has arrived;
    // stopping right away would cancel the game that is just about to open.
    if (!force && performance.now() - startedAt < TAP_GRACE_MS) setTimeout(sendStop, TAP_GRACE_MS);
    else sendStop();
  };

  window.addEventListener("keydown", (e) => {
    if (isTypingInInput()) return;
    if (e.code !== "KeyE" && e.code !== "Space") return;
    if (e.repeat) return;
    // Space keeps its native meaning on a focused button (votes, dialogs).
    if (e.code === "Space" && document.activeElement?.tagName === "BUTTON") return;
    e.preventDefault();
    start();
  });

  window.addEventListener("keyup", (e) => {
    if (isTypingInInput()) return;
    if (e.code !== "KeyE" && e.code !== "Space") return;
    stop();
  });

  // Window blur is a real abort: a tab switch must not leave a hold-E task
  // progressing forever.
  window.addEventListener("blur", () => stop({ force: true }));

  return { start, stop };
}

/**
 * F-key: one-shot repair of whatever the renderer reports in reach, a broken
 * panel or a hotfix point of the meltdown. Returns the trigger for the button.
 */
export function attachRepairInteraction(wsClient, renderer) {
  const trigger = () => {
    const sabotageId = renderer.localPlayerNearPanel;
    if (!sabotageId) return false;
    wsClient.send("repair_sabotage", { sabotageId });
    return true;
  };
  window.addEventListener("keydown", (e) => {
    if (isTypingInInput() || e.code !== "KeyF" || e.repeat) return;
    if (e.ctrlKey || e.metaKey) return;
    if (trigger()) e.preventDefault();
  });
  return trigger;
}

/**
 * V-key vents. Each press cycles through the connected destinations. The server
 * validates source proximity and connectivity, the cycle index is only a
 * client-side convenience. Returns the trigger for the button.
 */
export function attachVentInteraction(wsClient, renderer) {
  let lastSourceId = null;
  let cycleIndex = 0;
  const trigger = () => {
    const vent = renderer.localPlayerNearVent;
    if (!vent || !vent.connectedTo || vent.connectedTo.length === 0) return false;
    if (vent.id !== lastSourceId) {
      lastSourceId = vent.id;
      cycleIndex = 0;
    }
    const targetVentId = vent.connectedTo[cycleIndex % vent.connectedTo.length];
    cycleIndex = (cycleIndex + 1) % vent.connectedTo.length;
    wsClient.send("use_vent", { targetVentId });
    return true;
  };
  window.addEventListener("keydown", (e) => {
    if (isTypingInInput() || e.code !== "KeyV" || e.repeat) return;
    if (e.ctrlKey || e.metaKey) return;
    if (trigger()) e.preventDefault();
  });
  return trigger;
}

/** Plain one-shot hotkeys: {code: handler}. Silent while typing. */
export function attachHotkeys(bindings) {
  window.addEventListener("keydown", (e) => {
    if (isTypingInInput() || e.repeat || e.ctrlKey || e.metaKey || e.altKey) return;
    const handler = bindings[e.code];
    if (handler) handler(e);
  });
}
