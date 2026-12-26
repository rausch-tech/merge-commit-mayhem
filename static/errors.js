// Readable German text per server error code. The server message is only the
// fallback, it is written for logs.

const ERROR_TEXT = {
  ABILITY_ALREADY_USED: "Deine Fähigkeit ist für diese Runde verbraucht.",
  BAD_MESSAGE: "Der Server hat die Eingabe nicht verstanden. Lade die Seite neu.",
  CANNOT_VOTE: "Nur Lebende stimmen ab.",
  CHAT_NOT_ALLOWED: "Chatten geht nur in der Lobby, im Meeting und nach der Runde.",
  CHAT_RATE_LIMIT: "Höchstens eine Nachricht pro Sekunde.",
  COMMS_DOWN: "Slack ist down. Repariert zuerst die Kommunikation.",
  IDLE: "Die Verbindung war lange ungenutzt und wurde getrennt. Tritt einfach neu bei.",
  INVALID_TARGET: "Dieses Ziel geht nicht.",
  MELTDOWN_ACTIVE: "Kein Meeting während der Kernschmelze. Erst Hotfix, dann reden.",
  MINI_GAME_ALREADY_ACTIVE: "Du arbeitest schon an einer Aufgabe.",
  NAME_TAKEN: "Der Name ist in diesem Raum schon vergeben.",
  NO_ABILITY: "Deine Rolle hat keine aktive Fähigkeit.",
  NO_COLORS: "Der Raum ist voll.",
  NO_MEETING_LEFT: "Du hast dein Meeting für diese Runde schon einberufen.",
  NO_PANEL: "Hier gibt es nichts zu reparieren.",
  NO_VENT_NEARBY: "Kein Lüftungsschacht in Reichweite.",
  NOT_CHAOS_AGENT: "Das können nur Chaos-Agenten.",
  NOT_ENOUGH_PLAYERS: "Ihr braucht mindestens 4 Spieler. Fülle die Lobby mit Bots auf.",
  NOT_HOST: "Das darf nur der Host.",
  NOT_IN_WAR_ROOM: "Ein Meeting kannst du nur im War Room einberufen.",
  NOT_NEAR_OBJECT: "Dafür musst du am passenden Terminal stehen.",
  OUT_OF_RANGE: "Zu weit weg.",
  PLAYER_ELIMINATED: "Als Geist geht das nicht mehr.",
  PLAYER_OFFLINE:
    "In der Lobby ist gerade jemand offline. Der Platz wird spätestens nach 30 Sekunden frei.",
  REJOIN_NOT_AVAILABLE: "Die alte Runde gibt es nicht mehr.",
  ROOM_CLOSED: "Hier ist lange nichts passiert, deshalb wurde der Raum geschlossen.",
  ROOM_FULL: "Der Raum ist voll (12 Spieler).",
  SABOTAGE_NOT_ACTIVE: "Da ist gerade nichts kaputt.",
  SABOTAGE_NOT_REPAIRABLE: "Das lässt sich nicht reparieren.",
  SABOTAGE_ON_COOLDOWN: "Die Sabotage lädt noch.",
  SEAT_TAKEN_OVER: "Du spielst jetzt in einem anderen Fenster weiter.",
  SERVER_BUSY: "Gerade laufen zu viele Runden. Versuch es in ein paar Minuten noch einmal.",
  SERVER_FULL: "Der Server ist voll. Versuch es in ein paar Minuten noch einmal.",
  TAKEDOWN_ON_COOLDOWN: "Force-Reboot lädt noch.",
  TARGET_ELIMINATED: "Der ist schon ausgeschaltet.",
  TASK_ON_COOLDOWN: "Diese Aufgabe ist gerade erledigt.",
  TASK_TOO_FAR: "Du stehst zu weit von der Aufgabe weg.",
  TOO_FAR: "Zu weit weg.",
  TOO_MANY_CONNECTIONS: "Aus eurem Netz sind schon zu viele Verbindungen offen.",
  TOO_MANY_ROOMS: "Aus eurem Netz sind schon zu viele Räume offen. Tretet einem davon bei.",
  WRONG_PHASE: "Das geht gerade nicht.",
};

// The server names who is missing and for how long.
const SERVER_KNOWS_MORE = new Set(["PLAYER_OFFLINE"]);

export function errorText(payload) {
  const code = payload?.code || "";
  if (SERVER_KNOWS_MORE.has(code) && payload.message) return payload.message;
  return ERROR_TEXT[code] || payload?.message || code || "Unbekannter Fehler.";
}
