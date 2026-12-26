class_name RoomTheme
extends RefCounted

# Look of a room: floor kind (see floor.gdshader), colours, neon slogan.

const CARPET: int = 0
const TILES: int = 1
const RAISED: int = 2
const WAR: int = 3
const LEGACY: int = 4
const PARQUET: int = 5
const CONCRETE: int = 6
const DATA: int = 7

var id: String = ""
var family: String = ""               # row of the tables below this room uses
var title: String = ""
var kind: int = CARPET
var base: Color = Color("2c3650")
var base2: Color = Color("2c3650")   # second carpet or tile tone
var accent: Color = Color("5aa9ff")
var wall: Color = Color("4a5578")
var lamp: Color = Color("cfe0ff")
var neon: String = ""
var datacenter: bool = false          # industrial dressing, own posters
var rect: Rect2 = Rect2() # world units

# kind, floor, second tone, accent, wall, lamp, slogan
const _BY_ID: Dictionary = {
	"open_space": [CARPET, "3a4453", "6e6258", "5aa9ff", "56608a", "ffd9a8", "git push --force"],
	"open_space_east": [CARPET, "3f4a50", "5c6262", "5ce0c8", "4f6f86", "ffdcb0", "LGTM"],
	"meeting_room": [PARQUET, "7c5440", "7c5440", "e58cff", "6b4f86", "ffd0c4", "Könnte eine Mail sein"],
	"kitchen": [TILES, "85756a", "85756a", "ffb861", "8a6650", "ffd49a", "Kaffee > Schlaf"],
	"break_room": [TILES, "85756a", "85756a", "ffb861", "8a6650", "ffd49a", "Kaffee > Schlaf"],
	"server_room": [RAISED, "505d6d", "505d6d", "35e0ff", "46607e", "a8e6ff", "Es ist immer DNS"],
	"war_room": [WAR, "1d2733", "1d2733", "2ff0c0", "3c6474", "b4ffec", "KEIN DEPLOY AM FREITAG"],
	"legacy_basement": [LEGACY, "4a5444", "4a5444", "a6e22e", "4e6148", "d8ff9a", "Nicht anfassen. Läuft."],
	"tape_archive": [LEGACY, "4a5444", "4a5444", "a6e22e", "4e6148", "d8ff9a", "Backup getestet: 2009"],
	"reception": [CONCRETE, "4b5264", "4b5264", "6fd3ff", "536686", "ffe4c4", "Willkommen in Prod"],
	"corridor": [CONCRETE, "3a404c", "3a404c", "8aa8e0", "505d7c", "ffe0bc", "works on my machine"],
	"noc": [RAISED, "4d5c72", "4d5c72", "4fb7ff", "3f536e", "bfe3ff", "99,9 % (gefühlt)"],
	"loading_bay": [CONCRETE, "545250", "545250", "ffb03a", "5c5a58", "ffe2b0", "FIFO oder gar nicht"],
	"cooling_plant": [RAISED, "56727c", "56727c", "7fe8ff", "3f6070", "ccf6ff", "Cool bleiben"],
	"server_hall_a": [RAISED, "536377", "536377", "35e0ff", "3a4d68", "b5ecff", "cattle, not pets"],
	"supply_room": [CONCRETE, "4a4740", "4a4740", "ffc24a", "5e584a", "ffdca0", "Nur mit Ticket"],
	"battery_room": [RAISED, "5a5648", "5a5648", "ffb84a", "5c5644", "ffe4b0", "Akku: 3 %"],
	"server_hall_b": [RAISED, "505a7c", "505a7c", "8a8cff", "3e4470", "c9caff", "Es ist immer DNS"],
}

# The data centre is an industrial building of its own: pale raised floor,
# steel panels, cold white light. Rooms not listed keep their office look.
const _DATACENTER: Dictionary = {
	"reception": [CONCRETE, "5d6670", "5d6670", "6fe6ff", "74828e", "fff0dc", "Zutritt nur mit sudo"],
	"corridor": [DATA, "626c76", "626c76", "49f0a8", "8e9ba8", "e6f4ff", "Bitte nicht rennen, nur skalieren"],
	"noc": [DATA, "3c4854", "3c4854", "4fb7ff", "5f7488", "a9d4ff", "99,9 % (gefühlt)"],
	"cooling_plant": [DATA, "6c8893", "6c8893", "7ff0ff", "86aab6", "d6f8ff", "Cool bleiben"],
	"server_hall_a": [DATA, "6d7a88", "6d7a88", "35e0ff", "93a6b8", "dceeff", "cattle, not pets"],
	"server_hall_b": [DATA, "6e7a76", "6e7a76", "52ffae", "93a8a2", "e4fff0", "RAID ist kein Backup"],
	"battery_room": [DATA, "6b6a62", "6b6a62", "ffb43c", "a0977e", "f0dcb8", "Akku: 3 %"],
	"loading_bay": [CONCRETE, "5e5a54", "5e5a54", "ffb03a", "7a756a", "ffe2b0", "FIFO oder gar nicht"],
}

# A corridor made of several rectangles: all pieces look alike, but each has its
# own slogan, so players can tell where they are.
const _CORRIDORS: Dictionary = {
	"corridor_west": "TODO: Türen beschriften",
	"corridor_east": "Bitte links gehen (A/B-Test)",
	"copy_corner": "PC LOAD LETTER",
}

const _BY_FLOOR: Dictionary = {
	"office": "open_space", "kitchen": "kitchen", "server": "server_room", "legacy": "legacy_basement",
}

static func for_room(room: Dictionary, map_name: String = "") -> RoomTheme:
	var t := RoomTheme.new()
	t.id = str(room.get("id", "room"))
	t.title = str(room.get("title", t.id))
	t.datacenter = map_name.begins_with("datacenter")
	var s: float = Protocol.WORLD_SCALE
	t.rect = Rect2(float(room.get("x", 0)) * s, float(room.get("y", 0)) * s,
		float(room.get("width", 0)) * s, float(room.get("height", 0)) * s)
	var key: String = "corridor" if _CORRIDORS.has(t.id) else t.id
	if not _BY_ID.has(key):
		key = str(_BY_FLOOR.get(str(room.get("floorMaterial", "")), "open_space"))
	var row: Array = _BY_ID[key]
	if t.datacenter and _DATACENTER.has(key):
		row = _DATACENTER[key]
	t.family = key
	t.kind = int(row[0])
	t.base = Color(str(row[1]))
	t.base2 = Color(str(row[2]))
	t.accent = Color(str(row[3]))
	t.wall = Color(str(row[4]))
	t.lamp = Color(str(row[5]))
	t.neon = str(_CORRIDORS.get(t.id, row[6]))
	return t

# Technical rooms: no plants, no carpets, LED cabinets on the walls.
func is_technical() -> bool:
	return kind == RAISED or kind == DATA
