extends Node

# Renders any game situation without a backend. The demo speaks the wire
# format: it feeds game_state and private_state into the WSClient signal at
# 20 Hz, including the server side vision filter, so world.gd runs unchanged.
#
#   DEMO_MAP    office_complex (default) | datacenter | default | small
#   DEMO_STATE  comma list: meltdown, latched, lights, comms, bodies, emotes,
#               busy, ghost, chaos (two agents), crowd, cluster, fresh, meeting, ended, resolve,
#               bursts, walk
#   DEMO_POS    "x,y" of the local player in server pixels
#   DEMO_HUD    0 hides the HUD
#   DEMO_CAM    "x,y,distance,pitch,yaw,fov" free camera without fog, x and y in
#               server pixels
#   DEMO_BOTS   "x,y;x,y" places the other players by hand
#   DEMO_NAMES  0 hides name plates and task markers
#   DEMO_PERF   1 prints the average frame time by the wall clock, draw calls
#               and primitives every two seconds
#   DEMO_HIDE   1 hides the characters, to see what they cost
#
# Example:
#   DEMO_STATE=meltdown,bodies DEMO_MAP=office_complex godot --path godot-3d \
#       --rendering-driver opengl3 --scene res://scenes/demo_world_followcam.tscn

const WORLD_SCENE: PackedScene = preload("res://scenes/world.tscn")
const NAMES: PackedStringArray = [
	"Toni", "Mira", "Juno", "Kai", "Nova", "Remy", "Yuki", "Lumi", "Arlo", "Zoe", "Finn", "Pepper",
]
const TASK_TITLES: Dictionary = {
	"fix_unit_tests": "Unit Tests fixen", "review_pr": "Pull Request reviewen", "repair_deployment": "Deployment reparieren",
	"refill_coffee": "Kaffee auffüllen", "analyze_logs": "Logs analysieren", "calm_legacy_service": "Legacy-Service beruhigen",
	"reduce_scope": "Scope reduzieren", "write_release_notes": "Release Notes schreiben",
}

@export var aerial: bool = false

var _ws: WSClient
var _world: Node3D
var _map: Dictionary = {}
var _flags: PackedStringArray = []
var _t: float = 0.0
var _tick: float = 0.0
var _perf_since: int = 0
var _perf_frames: int = 0
var _me: Vector2 = Vector2(800, 800)
var _bots: Array[Dictionary] = []
var _walls: Array[Dictionary] = []
var _points: Array[Vector2] = []
var _dry: Dictionary = {}

func _ready() -> void:
	_flags = _option("DEMO_STATE").split(",", false)
	_map = _load_map(_option("DEMO_MAP"))
	_walls = WallGeometry.compute_segments(_map.get("rooms", []), _map.get("doors", []), _map.get("size", {}))
	var pos: PackedStringArray = _option("DEMO_POS").split(",", false)
	if pos.size() == 2:
		_me = Vector2(float(pos[0]), float(pos[1]))
	elif not _map.get("spawnPoints", []).is_empty():
		var s: Dictionary = _map.spawnPoints[mini(4, _map.spawnPoints.size() - 1)]
		_me = Vector2(float(s.x), float(s.y))
	_place_bots()
	_pick_points()
	_ws = WSClient.new()
	_world = WORLD_SCENE.instantiate() as Node3D
	_world.set("ws_client", _ws)
	_world.set("player_id", "p0")
	_world.set("is_host", true)
	_world.set("map_data", _map)
	_world.set("role_info", _role())
	_world.set("private_state", _private())
	_world.set("initial_state", _state())
	_world.set("aerial_demo_camera", aerial)
	add_child(_world)
	await Signal(_world, "built")
	await get_tree().create_timer(0.2).timeout
	for b in _world.find_children("*", "Button", true, false):
		if (b as Button).text == "Los":   # role introduction
			(b as Button).pressed.emit()
	if _option("DEMO_HUD") == "0":
		for c in _world.get_children():
			if c is CanvasLayer and not c is WorldOverlay:
				(c as CanvasLayer).visible = false
	if _option("DEMO_NAMES") == "0":
		(_world.get("overlay") as CanvasLayer).visible = false
		(_world.get("interactables") as Node3D).visible = false

	_setup_camera()

# Free camera for key visuals: whole rooms from any side, no fog of vision.
func _setup_camera() -> void:
	var v: PackedFloat64Array = _option("DEMO_CAM").split_floats(",", false)
	if v.size() < 6:
		return
	var rig: CameraRig = _world.get("rig")
	(_world.get("fog") as VisionFog).disable()
	_world.set("aerial_demo_camera", true)
	rig.aerial = true
	rig.camera.fov = v[5]
	rig.camera.far = 120.0
	rig.position = Protocol.server_to_world(v[0], v[1])
	var basis_: Basis = Basis(Vector3.UP, deg_to_rad(v[4])) * Basis(Vector3.RIGHT, -deg_to_rad(v[3]))
	rig.camera.transform = Transform3D(basis_, basis_.z * v[2])
	RenderingServer.global_shader_parameter_set("g_cut", Vector4(rig.position.z + v[2], 0.34, 0.0, 0.0))

func _process(delta: float) -> void:
	_t += delta
	_tick += delta
	if _option("DEMO_PERF") == "1":
		_measure()
	if _option("DEMO_HIDE") == "1":
		(_world.get("players") as Node3D).visible = false
	if _has("bursts") and _t > 1.0:
		_flags.remove_at(_flags.find("bursts"))
		var at: Vector3 = Protocol.server_to_world(_me.x, _me.y)
		var fx: BurstFx = _world.get("bursts")
		fx.takedown(at + Vector3(-3.4, 0, -1))
		fx.task_done(at + Vector3(-1.4, 0, 1.6))
		fx.vent(at + Vector3(1.6, 0, 1.6))
		fx.repair(at + Vector3(3.4, 0, -1))
	while _tick >= SnapshotClock.TICK:
		_tick -= SnapshotClock.TICK
		_ws.message_received.emit(Protocol.TYPE_PRIVATE_STATE, _private())
		_ws.message_received.emit(Protocol.TYPE_GAME_STATE, _state())

# By the wall clock: the engine caps delta when a frame takes very long.
func _measure() -> void:
	_perf_frames += 1
	var now: int = Time.get_ticks_usec()
	if _perf_since > 0 and now - _perf_since < 2000000:
		return
	if _perf_since > 0:
		print("[perf] t=%.1f " % (now / 1e6), PerfProbe.stats((now - _perf_since) / 1000.0 / _perf_frames))
	_perf_since = now
	_perf_frames = 0

# Environment variable, or "NAME=value" after "--" (the web build has no
# environment, there the arguments come from the page config).
static func _option(key: String) -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(key + "="):
			return arg.substr(key.length() + 1)
	return OS.get_environment(key)

func _has(flag: String) -> bool:
	return _flags.has(flag)

func _load_map(id: String) -> Dictionary:
	if id == "":
		id = "office_complex"
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://maps/%s.json" % id))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}

func _role() -> Dictionary:
	var ids: Array = []
	for a in _map.get("taskAnchors", []):
		if ids.size() < 4:
			ids.append(str(a.get("taskId", "")))
	return {
		"role": "chaos_monkey" if _has("chaos") else "developer",
		"team": "chaos_agents" if _has("chaos") else "release_team",
		"title": "Developer", "description": "Demo", "assignedTaskIds": ids, "availableSabotages": [],
	}

func _place_bots() -> void:
	var n: int = 11 if _has("crowd") or _has("meeting") else 6
	var war: Rect2 = Rect2()
	for r in _map.get("rooms", []):
		if str(r.id) == str(_map.get("warRoomId", "war_room")):
			war = Rect2(r.x, r.y, r.width, r.height)
	var fixed: PackedStringArray = _option("DEMO_BOTS").split(";", false)
	for f in fixed:
		var xy: PackedFloat64Array = f.split_floats(",")
		_bots.append({"home": Vector2(xy[0], xy[1]), "phase": 0.0, "walk": false})
	if not fixed.is_empty():
		return
	for i in n:
		var a: float = TAU * i / n + 0.4
		var r: float = 190.0 + 95.0 * (i % 3)
		var home: Vector2 = _me + Vector2(cos(a) * r * 1.25, sin(a) * r)
		if _has("cluster"):
			home = _me + Vector2(cos(a), sin(a) * 0.8) * (55.0 + 22.0 * (i % 3))
		if _has("meeting"):
			var b: float = TAU * (i + 1) / (n + 1)
			home = war.get_center() + Vector2(cos(b), sin(b)) * 210.0
		home = home.clamp(Vector2(60, 60), Vector2(float(_map.size.width) - 60, float(_map.size.height) - 60))
		_bots.append({"home": home, "phase": i * 1.7, "walk": i % 2 == 0 and not _has("meeting") and not _has("cluster")})
	if _has("meeting"):
		_me = war.get_center() + Vector2(210, 0)

func _pick_points() -> void:
	var best: float = -1.0
	var anchors: Array = _map.get("taskAnchors", [])
	for a in anchors:
		for b in anchors:
			var pa := Vector2(a.x, a.y)
			var pb := Vector2(b.x, b.y)
			if pa.distance_to(pb) > best:
				best = pa.distance_to(pb)
				_points = [pa, pb]
	for p in _points:
		_dry[_room_at(p)] = true
	_dry[str(_map.get("warRoomId", "war_room"))] = true

func _room_at(p: Vector2) -> String:
	for r in _map.get("rooms", []):
		if Rect2(r.x, r.y, r.width, r.height).has_point(p):
			return str(r.id)
	return ""

func _vision() -> float:
	if _option("DEMO_CAM") != "" or _has("ghost") or _has("meeting") or _has("ended"):
		return 0.0
	if _has("chaos"):
		return 780.0
	return 220.0 if _has("lights") else 700.0

func _private() -> Dictionary:
	return {
		"coffeeEnergy": 72.0, "coffeeMax": 100.0, "abilityUsed": false, "takedownCooldownRemaining": 0.0,
		"visionRadius": _vision(), "inLava": false,
		"chaosMates": ["p3"] if _has("chaos") else [],
	}

func _sees(p: Vector2, radius: float) -> bool:
	if radius <= 0.0:
		return true
	if p.distance_to(_me) > radius:
		return false
	for w in _walls:
		var a: Vector2 = Vector2(w.pos, w.start) if w.axis == "x" else Vector2(w.start, w.pos)
		var b: Vector2 = Vector2(w.pos, w.end) if w.axis == "x" else Vector2(w.end, w.pos)
		if Geometry2D.segment_intersects_segment(_me, p, a, b) != null:
			return false
	return true

func _player(i: int, p: Vector2, alive: bool) -> Dictionary:
	var emote: Variant = null
	if _has("emotes") and (_option("DEMO_CAM") == "" or i in [2, 5, 9, 11]):
		emote = Protocol.EMOTES[i % 6]
	return {
		"id": "p%d" % i, "name": NAMES[i], "color": Character.PALETTE[i], "x": p.x, "y": p.y,
		"isHost": i == 0, "isAlive": alive, "isConnected": i != 5 or _option("DEMO_CAM") != "", "isBot": i >= 3,
		"busy": _has("busy") and i % 2 == 1, "emote": emote,
	}

func _state() -> Dictionary:
	var radius: float = _vision()
	var list: Array = [_player(0, _me + (Vector2(sin(_t * 1.4) * 40.0, 0) if _has("walk") else Vector2.ZERO), not _has("ghost"))]
	var roster: Array = [{"id": "p0", "name": NAMES[0], "color": Character.PALETTE[0], "isBot": false, "isConnected": true, "isAlive": true}]
	for i in _bots.size():
		var b: Dictionary = _bots[i]
		var p: Vector2 = b.home
		if b.walk:
			p += Vector2(cos(_t * 1.6 + b.phase), sin(_t * 1.6 + b.phase)) * 75.0
		if _sees(p, radius):
			list.append(_player(i + 1, p, not (_has("ghost") and i == 1)))
		roster.append({"id": "p%d" % (i + 1), "name": NAMES[i + 1], "color": Character.PALETTE[i + 1], "isBot": i >= 2, "isConnected": true, "isAlive": true})
	var tasks: Array = []
	var k: int = 0
	for a in _map.get("taskAnchors", []):
		var id: String = str(a.taskId)
		tasks.append({
			"id": id, "title": TASK_TITLES.get(id, id), "room": _room_at(Vector2(a.x, a.y)), "x": float(a.x), "y": float(a.y) + 52.0,
			"objectType": a.get("objectType", ""), "status": "cooldown" if k == 3 else "available",
			"progress": 0.0, "requiredSeconds": 5.0, "cooldownRemaining": 0.0, "category": "code",
		})
		k += 1
	var dead: Array = []
	if _has("bodies"):
		for j in 2:
			var off: Vector2 = [Vector2(-230, 120), Vector2(260, -60)][j]
			dead.append({"id": "b%d" % j, "x": _me.x + off.x, "y": _me.y + off.y, "color": Character.PALETTE[7 + j], "victimName": NAMES[7 + j]})
	# Player 2 dies after half a second: vanishes, a body stays.
	if _has("fresh") and _t > 0.5:
		var victim: Dictionary = list.pop_at(2)
		dead.append({"id": "fresh", "x": victim.x, "y": victim.y, "color": victim.color, "victimName": victim.name})
	return {
		"phase": "meeting" if _has("meeting") else ("ended" if _has("ended") else "playing"),
		"remainingSeconds": 542 - int(_t), "releaseProgress": 35, "pipelineStability": 78, "coffeeLevel": 90, "incidents": 12,
		"players": list, "roster": roster, "tasks": tasks, "sabotages": [], "events": [], "bodies": dead,
		"meeting": null, "finalSummary": null, "lightsOff": _has("lights"), "commsDown": _has("comms"),
		"sabotagePanels": _panels(), "vents": _map.get("vents", []), "meltdown": _meltdown(),
	}

func _panels() -> Array:
	var out: Array = []
	for p in _map.get("sabotagePanels", []):
		out.append({"sabotageId": p.sabotageId, "x": p.x, "y": float(p.y) + 52.0})
	return out

func _meltdown() -> Variant:
	if not _has("meltdown") or (_has("resolve") and _t > 1.0):
		return null
	var flooded: Array = []
	for r in _map.get("rooms", []):
		if not _dry.has(str(r.id)):
			flooded.append(str(r.id))
	var points: Array = []
	for i in _points.size():
		var latched: bool = _has("latched") and i == 0
		points.append({
			"id": "h%d" % i, "x": _points[i].x, "y": _points[i].y + 52.0, "room": _room_at(_points[i]),
			"latched": latched, "expiresIn": maxf(9.0 - _t, 0.0) if latched else 0.0,
		})
	# DEMO_FLOOD=corridor,kitchen picks the rooms by hand.
	if _option("DEMO_FLOOD") != "":
		flooded = Array(_option("DEMO_FLOOD").split(",", false))
	return {"remainingSeconds": 38 - int(_t), "totalSeconds": 60, "points": points, "floodedRooms": flooded}
