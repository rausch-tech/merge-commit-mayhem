// The seat this tab holds: room, player id and the secret that proves it is
// ours. Survives a reload, not the tab.

const SESSION_KEY = "mcm.session";

export function saveSession({ roomCode, playerId, rejoinToken }) {
  try {
    sessionStorage.setItem(SESSION_KEY, JSON.stringify({ roomCode, playerId, rejoinToken }));
  } catch {
    /* storage blocked: a reload just loses the seat */
  }
}

/** Complete session or null. Without the token the server refuses the seat. */
export function loadSession() {
  try {
    const s = JSON.parse(sessionStorage.getItem(SESSION_KEY) || "null");
    return s?.roomCode && s.playerId && s.rejoinToken ? s : null;
  } catch {
    return null;
  }
}

export function clearSession() {
  try {
    sessionStorage.removeItem(SESSION_KEY);
  } catch {
    /* ignore */
  }
}
