class_name Interactables
extends Node3D

# Task markers, repair panels and vents. Positions come from game_state (the
# server ships reachable spots), map data is only the fallback.

const TASK_MINE: Color = Color("ffd23c")
const TASK_OTHER: Color = Color("7f8fb8")
const TASK_READY: Color = Color("4dff9a")
const ALARM: Color = Color("ff3b2a")
const VENT_IDLE: Color = Color("6b5aa8")

var assigned: Dictionary = {}        # task id -> true
var is_chaos: bool = false
var nearest_task: String = ""
var nearest_vent: String = ""
var nearest_panel: String = ""
var hide_tasks: bool = false         # comms down

var _tasks: Dictionary = {}          # task id -> Dictionary of nodes
var _panels: Array[Dictionary] = []
var _vents: Dictionary = {}
var _panel_key: int = 0
var _crystal: Mesh
var _t: float = 0.0

func _init() -> void:
	name = "Interactables"
	_crystal = _make_crystal()

func set_role(role_info: Dictionary) -> void:
	assigned.clear()
	for id in role_info.get("assignedTaskIds", []):
		assigned[str(id)] = true
	is_chaos = str(role_info.get("team", "")) == "chaos_agents"

func apply_tasks(tasks: Array) -> void:
	for t in tasks:
		var id: String = task_key(t)
		if id == "":
			continue
		if not _tasks.has(id):
			_tasks[id] = _make_task()
		var m: Dictionary = _tasks[id]
		(m.root as Node3D).position = Protocol.server_to_world(float(t.get("x", 0)), float(t.get("y", 0)))
		m.cooldown = str(t.get("status", "available")) == "cooldown"
		m.progress = float(t.get("progress", 0.0))
		m.mine = assigned.has(id)

static func task_key(t: Dictionary) -> String:
	return str(t.get("taskId", t.get("id", "")))

func apply_panels(panels: Array, lights_off: bool, comms_down: bool) -> void:
	var key: int = panels.hash()
	if key != _panel_key:
		_panel_key = key
		for p in _panels:
			(p.root as Node3D).queue_free()
		_panels.clear()
		for p in panels:
			_panels.append(_make_panel(p))
	for p in _panels:
		p.active = (p.id == Protocol.SABOTAGE_LIGHTS and lights_off) or (p.id == Protocol.SABOTAGE_COMMS and comms_down)
		(p.alarm as Node3D).visible = p.active

func apply_vents(vents: Array) -> void:
	for v in vents:
		var id: String = str(v.get("id", ""))
		if not _vents.has(id):
			_vents[id] = _make_vent()
		(_vents[id].root as Node3D).position = Protocol.server_to_world(float(v.get("x", 0)), float(v.get("y", 0)))

# Active repair panels as [{id, pos}] for arrows and proximity.
func active_panels() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for p in _panels:
		if p.active:
			out.append(p)
	return out

func panels_of(sabotage_id: String) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for p in _panels:
		if p.id == sabotage_id:
			out.append(p.pos)
	return out

func task_position(id: String) -> Vector3:
	return (_tasks[id].root as Node3D).position if _tasks.has(id) else Vector3.INF

func _process(delta: float) -> void:
	_t += delta
	var k: float = clampf(delta * 8.0, 0.0, 1.0)
	for id in _tasks:
		var m: Dictionary = _tasks[id]
		var near: bool = id == nearest_task and not m.cooldown
		var want: float = 1.0
		var col: Color = TASK_MINE if m.mine else TASK_OTHER
		if m.cooldown:
			want = 0.35
			col = TASK_OTHER
		elif near:
			col = TASK_READY
			want = 1.3
		elif not m.mine:
			want = 0.62
		if hide_tasks and not near:
			want *= 0.0 if fmod(_t * 3.1 + m.phase, 1.0) > 0.25 else 0.5
		m.scale = lerpf(m.scale, want, k)
		m.color = (m.color as Color).lerp(col, k)
		var crystal: Node3D = m.crystal
		crystal.scale = Vector3.ONE * maxf(m.scale, 0.001)
		crystal.position.y = 1.18 + (0.12 if near else 0.0)
		crystal.visible = m.scale > 0.05
		(m.crystal_mat as ShaderMaterial).set_shader_parameter("tint", m.color)
		(m.crystal_mat as ShaderMaterial).set_shader_parameter("glow", 1.25 if m.mine or near else 0.45)
		(m.ring_mat as ShaderMaterial).set_shader_parameter("tint", m.color)
		(m.ring_mat as ShaderMaterial).set_shader_parameter("strength", (0.95 if m.mine or near else 0.32) * minf(m.scale, 1.0))
		(m.beam as Node3D).visible = m.mine and not m.cooldown and not hide_tasks
		(m.beam_mat as ShaderMaterial).set_shader_parameter("tint", m.color)
	for id in _vents:
		var v: Dictionary = _vents[id]
		var near: bool = is_chaos and id == nearest_vent
		(v.ring as Node3D).visible = is_chaos
		(v.ring_mat as ShaderMaterial).set_shader_parameter("tint", TASK_READY if near else VENT_IDLE)
		(v.ring_mat as ShaderMaterial).set_shader_parameter("strength", 0.95 if near else 0.4)

# -- construction ------------------------------------------------------------

static func _make_crystal() -> Mesh:
	var b := MeshBatch.new()
	var r: float = 0.17
	var h: float = 0.27
	for i in 4:
		var a0: float = TAU * i / 4.0
		var a1: float = TAU * (i + 1) / 4.0
		var p0 := Vector3(sin(a0) * r, 0, cos(a0) * r)
		var p1 := Vector3(sin(a1) * r, 0, cos(a1) * r)
		b.quad(p0, p1, Vector3(0, h, 0), Vector3(0, h, 0), Color.WHITE)
		b.quad(p1, p0, Vector3(0, -h, 0), Vector3(0, -h, 0), Color.WHITE)
	return b.to_mesh()

static func ring(size: float, style: int, tint: Color, y: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(size, size)
	mi.mesh = plane
	mi.position.y = y
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/ring.gdshader")
	m.set_shader_parameter("style", style)
	m.set_shader_parameter("tint", tint)
	mi.material_override = m
	return mi

static func beam(width: float, height: float, tint: Color, strength: float, stripes: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(width, height)
	quad.center_offset = Vector3(0, height * 0.5, 0)
	mi.mesh = quad
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3(-width, 0, -width), Vector3(width * 2.0, height, width * 2.0))
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/beam.gdshader")
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("strength", strength)
	m.set_shader_parameter("stripes", stripes)
	mi.material_override = m
	return mi

func _make_task() -> Dictionary:
	var root := Node3D.new()
	add_child(root)
	var crystal := MeshInstance3D.new()
	crystal.mesh = _crystal
	crystal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var cm := ShaderMaterial.new()
	cm.shader = preload("res://shaders/crystal.gdshader")
	crystal.material_override = cm
	root.add_child(crystal)
	var r: MeshInstance3D = ring(1.7, 2, TASK_OTHER, 0.080)
	root.add_child(r)
	var bm: MeshInstance3D = beam(0.9, 2.6, TASK_MINE, 0.55, 0.0)
	root.add_child(bm)
	return {
		"root": root, "crystal": crystal, "crystal_mat": cm, "ring_mat": r.material_override,
		"beam": bm, "beam_mat": bm.material_override, "cooldown": false, "progress": 0.0,
		"mine": false, "scale": 0.0, "color": TASK_OTHER, "phase": randf(),
	}

func _make_panel(p: Dictionary) -> Dictionary:
	var root := Node3D.new()
	var pos: Vector3 = Protocol.server_to_world(float(p.get("x", 0)), float(p.get("y", 0)))
	root.position = pos
	add_child(root)
	var alarm := Node3D.new()
	root.add_child(alarm)
	alarm.add_child(ring(2.1, 3, ALARM, 0.084))
	alarm.add_child(beam(1.1, 3.4, ALARM, 0.55, 1.0))
	var light := OmniLight3D.new()
	light.light_color = ALARM
	light.light_energy = 1.6
	light.omni_range = 4.0
	light.position.y = 1.2
	alarm.add_child(light)
	alarm.visible = false
	return {"id": str(p.get("sabotageId", "")), "root": root, "alarm": alarm, "pos": pos, "active": false}

func _make_vent() -> Dictionary:
	var root := Node3D.new()
	add_child(root)
	var b := MeshBatch.new()
	var frame := Color(0.30, 0.33, 0.42, 0.0)
	var dark := Color(0.012, 0.012, 0.02, 0.0)
	b.floor_quad(Vector3(0, 0.014, 0), Vector2(0.98, 0.98), frame.darkened(0.2))
	b.floor_quad(Vector3(0, 0.018, 0), Vector2(0.80, 0.80), dark)
	b.floor_quad(Vector3(0, 0.0185, 0), Vector2(0.55, 0.55), Color(0.30, 0.16, 0.62, 0.35))
	for i in 6:
		b.box(Vector3(0, 0.03, -0.33 + i * 0.132), Vector3(0.80, 0.022, 0.045), frame)
	for sx in [-0.44, 0.44]:
		for sz in [-0.44, 0.44]:
			b.floor_quad(Vector3(sx, 0.02, sz), Vector2(0.05, 0.05), frame.lightened(0.4), PI * 0.25)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/prop.gdshader")
	root.add_child(b.to_instance("Grate", mat, false))
	var r: MeshInstance3D = ring(1.8, 2, VENT_IDLE, 0.03)
	r.visible = false
	root.add_child(r)
	return {"root": root, "ring": r, "ring_mat": r.material_override}
