class_name MeltdownFx
extends Node3D

# "Prod ist Lava": flooding rooms, hotfix beacons with latch state and the
# resolve wave.

signal resolved

const OPEN: Color = Color("ff8a1f")
const LATCHED: Color = Color("3dffb0")
const FLOOD_TIME: float = 5.0
const DRAIN_TIME: float = 2.2

var active: bool = false
var flooded_rooms: Dictionary = {}     # room id -> true
var points: Array[Dictionary] = []     # [{id, pos, latched, expires, room}]
var remaining: float = 0.0

# Rooms that are already flooded in the first snapshot (rejoin) start full.
var _primed: bool = false

var _themes: Array[RoomTheme]
var _materials: WorldMaterials
var _doors: Array[Dictionary] = []
var _flood_key: int = 0
var _rooms: Dictionary = {}            # room id -> {node, mat, steam, progress, target}
var _beacons: Dictionary = {}          # point id -> nodes

func _init(themes: Array[RoomTheme], materials: WorldMaterials, map: Dictionary) -> void:
	name = "Meltdown"
	_themes = themes
	_materials = materials
	_doors = WallGeometry.compute_doors(map.get("rooms", []), map.get("doors", []))

func apply(meltdown: Variant, playing: bool) -> void:
	var data: Dictionary = meltdown if typeof(meltdown) == TYPE_DICTIONARY else {}
	var now_active: bool = not data.is_empty()
	if active and not now_active and playing:
		resolved.emit()
	active = now_active
	remaining = float(data.get("remainingSeconds", 0.0))
	var flooded: Array = data.get("floodedRooms", [])
	flooded_rooms.clear()
	for id in flooded:
		flooded_rooms[str(id)] = true
	for id in flooded:
		if not _rooms.has(str(id)):
			_make_room(str(id))
	var key: int = flooded.hash()
	if key != _flood_key:
		_flood_key = key
		_refresh_exits()
	for id in _rooms:
		_rooms[id].target = 1.0 if flooded.has(id) else 0.0
		if not _primed and _rooms[id].target > 0.0:
			_rooms[id].progress = 0.999
	_primed = true
	points.clear()
	for p in data.get("points", []):
		var id: String = str(p.get("id", ""))
		var expires: Variant = p.get("expiresIn", 0.0)
		points.append({
			"id": id,
			"pos": Protocol.server_to_world(float(p.get("x", 0)), float(p.get("y", 0))),
			"latched": bool(p.get("latched", false)),
			"expires": float(expires) if expires != null else -1.0,
			"room": str(p.get("room", "")),
		})
		if not _beacons.has(id):
			_beacons[id] = _make_beacon(points[-1].pos)
	for id in _beacons.keys():
		var found: bool = false
		for p in points:
			if p.id == id:
				found = true
				_update_beacon(_beacons[id], p)
		if not found:
			(_beacons[id].root as Node3D).queue_free()
			_beacons.erase(id)

func _process(delta: float) -> void:
	for id in _rooms:
		var r: Dictionary = _rooms[id]
		if r.progress != r.target:
			var time: float = FLOOD_TIME if r.target > r.progress else DRAIN_TIME
			r.progress = move_toward(r.progress, r.target, delta / time)
			(r.mat as ShaderMaterial).set_shader_parameter("progress", r.progress)
			(r.steam as ShaderMaterial).set_shader_parameter("strength", r.progress)
			(r.exits as ShaderMaterial).set_shader_parameter("strength", clampf(r.progress * 3.0, 0.0, 1.0))
			(r.node as Node3D).visible = r.progress > 0.0
			(r.node as Node3D).position.y = lerpf(0.0, 0.03, r.progress)

func _make_room(id: String) -> void:
	for t in _themes:
		if t.id != id:
			continue
		var holder := Node3D.new()
		holder.name = "Flood_%s" % id
		add_child(holder)
		var plane := PlaneMesh.new()
		plane.size = t.rect.size
		plane.subdivide_width = 24
		plane.subdivide_depth = 24
		var c: Vector2 = t.rect.get_center()
		# The flood shader wants metres from the centre in UV and the half size
		# in UV2, so the plane is rebuilt through a batch free mesh tool.
		var mi := MeshInstance3D.new()
		mi.mesh = _flood_mesh(plane, t.rect.size)
		mi.position = Vector3(c.x, 0.03, c.y)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var m: ShaderMaterial = _materials.flood_material()
		m.set_shader_parameter("progress", 0.0)
		mi.material_override = m
		holder.add_child(mi)
		var sm := ShaderMaterial.new()
		sm.shader = preload("res://shaders/steam.gdshader")
		_materials.adopt(sm)
		sm.set_shader_parameter("area", Vector4(t.rect.position.x, t.rect.position.y, t.rect.size.x, t.rect.size.y))
		var amount: int = [10, 22, 40][Quality.level()]
		var steam: MultiMeshInstance3D = SparkMesh.instance(SparkMesh.make(amount, id.hash(), false), sm,
			AABB(Vector3(t.rect.position.x, 0, t.rect.position.y), Vector3(t.rect.size.x, 4, t.rect.size.y)))
		holder.add_child(steam)
		_rooms[id] = {"node": holder, "mat": m, "steam": sm, "exits": _exit_material(), "theme": t, "arrows": null, "progress": 0.0, "target": 0.0}
		return
	_rooms[id] = {"node": Node3D.new(), "mat": ShaderMaterial.new(), "steam": ShaderMaterial.new(), "exits": ShaderMaterial.new(), "theme": null, "arrows": null, "progress": 0.0, "target": 0.0}
	add_child(_rooms[id].node)

static func _exit_material() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/exit.gdshader")
	mat.set_shader_parameter("strength", 0.0)
	return mat

# Running chevrons in front of every door of a flooded room. A door into
# another flooded room is no way out and stays faint.
func _refresh_exits() -> void:
	for id in _rooms:
		var r: Dictionary = _rooms[id]
		if r.theme == null or not flooded_rooms.has(id):
			continue   # draining rooms keep their arrows until they are gone
		if r.arrows != null:
			(r.arrows as Node).queue_free()
		r.arrows = _make_exits(r.theme, r.exits)
		if r.arrows != null:
			(r.node as Node3D).add_child(r.arrows)

func _make_exits(t: RoomTheme, mat: ShaderMaterial) -> MeshInstance3D:
	var b := MeshBatch.new()
	const DEPTH: float = 1.7
	for d in _doors:
		if not (d.rooms as Array).has(t.id):
			continue
		var on_x: bool = d.axis == "y"
		var other: String = d.rooms[0] if d.rooms[1] == t.id else d.rooms[1]
		var col := Color(1, 1, 1, 0.22 if flooded_rooms.has(other) else 1.0)
		var pos: float = d.pos * Protocol.WORLD_SCALE
		var along: float = d.center * Protocol.WORLD_SCALE
		var door := Vector2(along, pos) if on_x else Vector2(pos, along)
		# Direction from the room to the door.
		var out := Vector2.ZERO
		out[1 if on_x else 0] = signf(pos - t.rect.get_center()[1 if on_x else 0])
		var c: Vector2 = door - out * (DEPTH * 0.5 + 0.1)
		b.floor_quad(Vector3(c.x, 0.085, c.y), Vector2(d.width * Protocol.WORLD_SCALE - 0.2, DEPTH), col, out.angle() - PI * 0.5, true)
	return null if b.is_empty() else b.to_instance("Exits", mat, false)

static func _flood_mesh(plane: PlaneMesh, size: Vector2) -> ArrayMesh:
	var arrays: Array = plane.get_mesh_arrays()
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	uv.resize(v.size())
	uv2.resize(v.size())
	for i in v.size():
		uv[i] = Vector2(v[i].x, v[i].z)
		uv2[i] = size * 0.5
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

func _make_beacon(at: Vector3) -> Dictionary:
	var root := Node3D.new()
	root.position = at
	add_child(root)
	var outer: MeshInstance3D = Interactables.beam(1.5, 9.0, OPEN, 0.75, 1.0)
	root.add_child(outer)
	var core: MeshInstance3D = Interactables.beam(0.42, 9.0, Color("fff0d0"), 0.8, 0.0)
	root.add_child(core)
	var floor_ring: MeshInstance3D = Interactables.ring(2.6, 3, OPEN, 0.086)
	root.add_child(floor_ring)
	var clock_ring: MeshInstance3D = Interactables.ring(3.3, 4, LATCHED, 0.088)
	clock_ring.visible = false
	root.add_child(clock_ring)
	var light := OmniLight3D.new()
	light.light_color = OPEN
	light.light_energy = 2.4
	light.omni_range = 5.0
	light.position.y = 1.4
	root.add_child(light)
	return {"root": root, "beam": outer.material_override, "ring": floor_ring.material_override,
		"clock": clock_ring, "clock_mat": clock_ring.material_override, "light": light}

func _update_beacon(b: Dictionary, p: Dictionary) -> void:
	var c: Color = LATCHED if p.latched else OPEN
	(b.beam as ShaderMaterial).set_shader_parameter("tint", c)
	(b.ring as ShaderMaterial).set_shader_parameter("tint", c)
	(b.ring as ShaderMaterial).set_shader_parameter("style", 2 if p.latched else 3)
	(b.light as OmniLight3D).light_color = c
	(b.clock as Node3D).visible = p.latched
	var ratio: float = 1.0 if p.expires < 0.0 else clampf(p.expires / Protocol.HOTFIX_LATCH_SECONDS, 0.0, 1.0)
	(b.clock_mat as ShaderMaterial).set_shader_parameter("progress", ratio)
