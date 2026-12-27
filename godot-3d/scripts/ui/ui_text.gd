class_name UiText
extends RefCounted

# German wording for ids that arrive over the wire.

const ROLES: Dictionary = {
	"developer": "Developer",
	"devops_engineer": "DevOps Engineer",
	"qa_lead": "QA Lead",
	"scrum_master": "Scrum Master",
	"caffeine_collector": "Caffeine Collector",
	"vibe_coder": "Vibe Coder",
	"rogue_consultant": "Rogue Consultant",
	"shadow_admin": "Shadow Admin",
}

const ROLE_WISHES: Array[Dictionary] = [
	{"id": "", "label": "Egal", "hint": "Der Zufall teilt dich ein."},
	{"id": "developer", "label": "Developer", "hint": "Stark bei Code. Keine Fähigkeit, dafür solide."},
	{"id": "devops_engineer", "label": "DevOps", "hint": "Stark bei Infrastruktur. Braucht viel Kaffee. Fähigkeit: Rollback."},
	{"id": "qa_lead", "label": "QA Lead", "hint": "Stark bei Code und Legacy. Fähigkeit: Bug reproduzieren."},
	{"id": "scrum_master", "label": "Scrum Master", "hint": "Stark bei Scope. Fähigkeit: zusätzliches Meeting."},
	{"id": "caffeine_collector", "label": "Caffeine", "hint": "Große Tasse. Fähigkeit: Kaffee für alle in der Nähe."},
]

const SABOTAGES: Dictionary = {
	"ci_cd_red": {"short": "CI rot", "where": "CI-Konsole"},
	"coffee_outage": {"short": "Kaffee leer", "where": "Kaffeemaschine"},
	"mandatory_meeting": {"short": "Pflichttermin", "where": "Meeting-Screen"},
	"merge_conflict_storm": {"short": "Merge-Sturm", "where": "Git-Terminal"},
	"fake_customer_request": {"short": "Fake-Kunde", "where": "Release-Konsole"},
	"flaky_tests": {"short": "Flaky Tests", "where": "QA-Terminal"},
	"lights_out": {"short": "Licht aus", "where": "Monitoring"},
	"comms_outage": {"short": "Slack down", "where": "Server-Konsole"},
	"prod_meltdown": {"short": "Prod ist Lava", "where": "Server-Konsole"},
}

const CATEGORIES: Dictionary = {
	"code": "Code",
	"infra": "Infrastruktur",
	"legacy": "Legacy",
	"scope": "Scope",
	"support": "Support",
}

const EMOTES: Array[Dictionary] = [
	{"id": "thumbs_up", "label": "Daumen hoch"},
	{"id": "thumbs_down", "label": "Daumen runter"},
	{"id": "sus", "label": "Verdächtig"},
	{"id": "coffee", "label": "Kaffee?"},
	{"id": "fire", "label": "Es brennt"},
	{"id": "help", "label": "Hilfe"},
]

const BOT_CHAT_MODEL: String = "Mit Bots im Raum: Der Meeting-Chat wird von einem Sprachmodell gelesen, damit sie antworten können. Bitte nichts Privates schreiben."

const QUICK_PHRASES: Array[String] = [
	"Wo?", "Ich war beim Task.", "Wer war allein?", "Verdächtig.", "Ich war's nicht!", "Lieber skippen.",
]

# Codes that only say "you were a moment too late" stay silent in the HUD.
const SILENT_ERRORS: Array[String] = ["NO_ACTIVE_MINI_GAME", "MINI_GAME_ALREADY_ACTIVE"]

const SERVER_SILENT: String = "Der Server antwortet nicht. Prüf deine Verbindung und versuch es noch einmal."
const SERVER_LOST: String = "Die Verbindung zum Server ist abgerissen, dein Platz ist damit weg. Prüf dein Netz und versuch es noch einmal."

const ERRORS: Dictionary = {
	"ROOM_FULL": "Der Raum ist voll. Zwölf Leute sind das Maximum.",
	"NAME_TAKEN": "Den Namen gibt es in diesem Raum schon. Nimm einen anderen.",
	"SERVER_FULL": "Alle Räume sind belegt. Versuch es in ein paar Minuten noch einmal.",
	"NOT_ENOUGH_PLAYERS": "Ab vier geht es los, Bots zählen mit.",
	"REJOIN_NOT_AVAILABLE": "Den Raum gibt es nicht mehr, oder dein Platz wurde nach 30 Sekunden freigegeben. Tritt neu bei oder mach einen neuen Raum auf.",
	"ROUND_RUNNING": "In diesem Raum läuft gerade eine Runde. Versuch es danach noch einmal.",
	"INVALID_NAME": "Mit dem Namen kommt der Server nicht klar. Nimm einen anderen.",
	"INVALID_ROOM_CODE": "Der Code stimmt nicht. Er besteht nur aus Buchstaben und Ziffern.",
	"TOO_MANY_BOTS": "Mehr als neun Bots passen nicht rein.",
	"NOT_HOST": "Das darf nur der Host.",
	"TASK_ON_COOLDOWN": "Gerade erst erledigt. Gleich wieder dran.",
	"TASK_TOO_FAR": "Geh näher an das Terminal.",
	"COMMS_DOWN": "Slack ist down. Erst reparieren.",
	"NOT_NEAR_OBJECT": "Dafür stehst du am falschen Gerät.",
	"SABOTAGE_ON_COOLDOWN": "Die Sabotage lädt noch.",
	"TAKEDOWN_ON_COOLDOWN": "Force-Reboot lädt noch.",
	"NOT_IN_WAR_ROOM": "Meetings rufst du im War Room ein.",
	"NO_MEETING_LEFT": "Du hast dein Meeting schon verbraucht.",
	"MELTDOWN_ACTIVE": "Kein Meeting, solange Prod Lava ist.",
	"CHAT_RATE_LIMIT": "Langsam. Eine Nachricht pro Sekunde.",
	"CHAT_NOT_ALLOWED": "Chat gibt es in der Lobby und im Meeting.",
	"OUT_OF_RANGE": "Zu weit weg.",
	"TOO_FAR": "Zu weit weg.",
	"ABILITY_ALREADY_USED": "Deine Fähigkeit ist für diese Runde verbraucht.",
	"PLAYER_ELIMINATED": "Als Geist geht das nicht.",
	"PLAYER_OFFLINE": "In der Lobby ist gerade jemand offline. Der Platz wird spätestens nach 30 Sekunden frei.",
	"SERVER_BUSY": "Gerade laufen zu viele Runden. Versuch es in ein paar Minuten noch einmal.",
	"TOO_MANY_ROOMS": "Aus eurem Netz sind schon zu viele Räume offen. Tretet einem davon bei.",
	"TOO_MANY_CONNECTIONS": "Aus eurem Netz sind schon zu viele Verbindungen offen.",
	"SEAT_TAKEN_OVER": "Du spielst jetzt in einem anderen Fenster weiter.",
	"ROOM_CLOSED": "Hier ist lange nichts passiert, deshalb wurde der Raum geschlossen.",
	"IDLE": "Die Verbindung war lange ungenutzt und wurde getrennt. Tritt einfach neu bei.",
}

const JOKES: Array[String] = [
	"Freitag, 17:58 Uhr. Was soll schon schiefgehen.",
	"Lava wird auf 1200 Grad vorgeheizt.",
	"Tests werden grün angemalt.",
	"Kaffee wird in die Pipeline gekippt.",
	"Es lief auf meinem Rechner. Also liefern wir den Rechner aus.",
	"Legacy-Code wird vorsichtig nicht angefasst.",
	"Der Praktikant bekommt Root-Rechte.",
	"DNS ist unschuldig. Diesmal wirklich.",
]


static func role(id: String, fallback: String = "") -> String:
	if fallback != "":
		return fallback
	return str(ROLES.get(id, id.replace("_", " ").capitalize()))


static func sabotage(id: String) -> String:
	return str((SABOTAGES.get(id, {}) as Dictionary).get("short", id.replace("_", " ").capitalize()))


static func sabotage_where(id: String, anchors_hint: String = "") -> String:
	return str((SABOTAGES.get(id, {}) as Dictionary).get("where", anchors_hint))


static func error(code: String, message: String) -> String:
	# The server names who is missing and for how long.
	if code == "PLAYER_OFFLINE" and message != "":
		return message
	return str(ERRORS.get(code, message if message != "" else code))
