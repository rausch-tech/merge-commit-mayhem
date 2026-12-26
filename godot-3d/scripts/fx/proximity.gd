class_name Proximity
extends RefCounted

# Works out what the local player can do right now. Uses the newest server
# position, not the interpolated one. The server validates everything again.

# One key per exit of a vent, in the order of its connectedTo list.
const VENT_KEYS: PackedStringArray = ["V", "B", "N"]

var is_chaos: bool = false
var mates: Dictionary = {}           # ids of the other chaos agents
var takedown_ready: bool = false
var war_room: Rect2 = Rect2()        # server pixels

var task_id: String = ""
var vent_id: String = ""             # the vent underfoot, not a destination
var panel_id: String = ""
# Reused every frame, handed to the HUD as is.
var actions: Dictionary = {
	"takedownTargetId": "", "takedownTargetName": "", "reportBodyId": "", "reportBodyName": "",
	"vents": [], "repair": "", "meeting": false,
}

var _rooms: Array = []
var _exits: Array[Dictionary] = []   # exits of _exits_of as {id, room}
var _exits_of: String = ""

func setup(map: Dictionary) -> void:
	var war_id: String = str(map.get("warRoomId", "war_room"))
	_rooms = map.get("rooms", [])
	for r in _rooms:
		if str(r.get("id", "")) == war_id:
			war_room = Rect2(float(r.get("x", 0)), float(r.get("y", 0)), float(r.get("width", 0)), float(r.get("height", 0)))

func clear() -> void:
	task_id = ""
	vent_id = ""
	panel_id = ""
	for key in actions:
		match key:
			"meeting": actions[key] = false
			"vents": actions[key] = []
			_: actions[key] = ""

# Vent id behind the n-th vent key, "" when there is no such exit.
func exit_id(n: int) -> String:
	return str(actions.vents[n].id) if n < actions.vents.size() else ""

func update(state: Dictionary, players: PlayerSync, meltdown_active: bool) -> void:
	clear()
	var me: Character = players.local()
	if me == null or str(state.get("phase", "")) != Protocol.PHASE_PLAYING:
		return
	var p: Vector2 = me.latest_px()
	task_id = Interactables.task_key(_nearest_entry(state.get("tasks", []), p, Protocol.TASK_INTERACTION_RADIUS, _is_open_task))
	# Ghosts keep working on tasks, everything else is for the living.
	if not me.is_alive:
		return
	panel_id = _repair_target(state, p)
	actions.repair = panel_id
	actions.meeting = war_room.has_point(p) and not meltdown_active
	var body: Dictionary = _nearest_entry(state.get("bodies", []), p, Protocol.REPORT_RADIUS)
	if not body.is_empty():
		actions.reportBodyId = str(body.get("id", ""))
		actions.reportBodyName = str(body.get("victimName", "?"))
	if not is_chaos:
		return
	var vents: Array = state.get("vents", [])
	var vent: Dictionary = _nearest_entry(vents, p, Protocol.VENT_RADIUS)
	vent_id = str(vent.get("id", ""))
	if vent_id != "":
		actions.vents = _exits_from(vent, vents)
	if takedown_ready and not war_room.has_point(p):
		var best: float = Protocol.TAKEDOWN_RADIUS * Protocol.TAKEDOWN_RADIUS
		for id in players.characters:
			var ch: Character = players.characters[id]
			if ch.is_self or not ch.is_alive or ch.leaving or not ch.is_online or mates.has(id):
				continue
			var d: float = ch.latest_px().distance_squared_to(p)
			if d <= best:
				best = d
				actions.takedownTargetId = id
				actions.takedownTargetName = ch.player_name

func _repair_target(state: Dictionary, p: Vector2) -> String:
	var melt: Variant = state.get("meltdown", null)
	if typeof(melt) == TYPE_DICTIONARY:
		if not _nearest_entry((melt as Dictionary).get("points", []), p, Protocol.HOTFIX_RADIUS).is_empty():
			return Protocol.SABOTAGE_MELTDOWN
	var best: String = ""
	var best_d: float = Protocol.REPAIR_RADIUS * Protocol.REPAIR_RADIUS
	for panel in state.get("sabotagePanels", []):
		var id: String = str(panel.get("sabotageId", ""))
		var on: bool = (id == Protocol.SABOTAGE_LIGHTS and bool(state.get("lightsOff", false))) \
			or (id == Protocol.SABOTAGE_COMMS and bool(state.get("commsDown", false)))
		var d: float = _dist2(panel, p)
		if on and d <= best_d:
			best_d = d
			best = id
	return best

# Where this vent leads. The server refuses the vent the player stands on.
func _exits_from(vent: Dictionary, vents: Array) -> Array[Dictionary]:
	if _exits_of == vent_id:
		return _exits
	_exits_of = vent_id
	_exits = []
	for target_id in vent.get("connectedTo", []):
		for v in vents:
			if v.get("id", "") == target_id and target_id != vent_id and _exits.size() < VENT_KEYS.size():
				_exits.append({"id": str(target_id), "room": _room_at(Vector2(float(v.get("x", 0)), float(v.get("y", 0))))})
	return _exits

func _room_at(p: Vector2) -> String:
	for r in _rooms:
		if Rect2(float(r.get("x", 0)), float(r.get("y", 0)), float(r.get("width", 0)), float(r.get("height", 0))).has_point(p):
			return str(r.get("title", r.get("id", "")))
	return "Vent"

static func _is_open_task(t: Dictionary) -> bool:
	return str(t.get("status", "")) != "cooldown"

func _nearest_entry(list: Array, p: Vector2, radius: float, accept: Callable = Callable()) -> Dictionary:
	var best: Dictionary = {}
	var best_d: float = radius * radius
	for e in list:
		if accept.is_valid() and not accept.call(e):
			continue
		var d: float = _dist2(e, p)
		if d <= best_d:
			best_d = d
			best = e
	return best

static func _dist2(e: Dictionary, p: Vector2) -> float:
	return Vector2(float(e.get("x", 0)), float(e.get("y", 0))).distance_squared_to(p)
