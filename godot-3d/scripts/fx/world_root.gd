class_name WorldRoot
extends Node3D

# Static world: everything that is built once per map.

var materials: WorldMaterials
var themes: Array[RoomTheme] = []
var atmosphere: Atmosphere
var size: Vector2 = Vector2(48, 32)
var mist: MultiMeshInstance3D       # null on maps without racks

# A coroutine: the node is already in the tree and grows room by room.
func build(map: Dictionary, kinds: Dictionary) -> void:
	var t0: int = Time.get_ticks_msec()
	materials = WorldMaterials.new()
	await Pace.rest()
	var size_dict: Dictionary = map.get("size", {})
	size = Vector2(float(size_dict.get("width", 4800)), float(size_dict.get("height", 3200))) * Protocol.WORLD_SCALE
	for room in map.get("rooms", []):
		themes.append(RoomTheme.for_room(room, str(map.get("name", ""))))
	materials.set_occupancy(Occupancy.make(map, size), size)

	atmosphere = Atmosphere.new()
	atmosphere.build(themes)
	add_child(atmosphere)
	await Pace.rest()

	var slab := LavaSlab.new()
	slab.build(size, materials)
	add_child(slab)
	materials.poster.set_shader_parameter("albedo_tex", PosterAtlas.make(self))
	_build_floors()
	await Pace.rest()

	var walls := Node3D.new()
	walls.name = "Walls"
	add_child(walls)
	var wall_builder := WallBuilder.new()
	wall_builder.build(walls, map, themes, materials)
	await Pace.rest()

	var racks := RackDresser.new(map, size)
	var factory := PropFactory.new(themes, kinds)
	await factory.build(map)
	var dresser := RoomDresser.new(map, wall_builder.spans, wall_builder.windows, racks)
	var rooms := Node3D.new()
	rooms.name = "Rooms"
	add_child(rooms)
	for t in themes:
		var layers: RoomLayers = factory.layers[t.id]
		dresser.dress(t, layers)
		await Pace.rest()
		_lamp_pools(t, layers)
		layers.commit(rooms, t.id, materials)
		await Pace.rest()
	mist = racks.make_mist()
	if mist != null:
		add_child(mist)
	print("[world] built in %d ms" % (Time.get_ticks_msec() - t0))

func theme_at(p: Vector2) -> RoomTheme:
	for t in themes:
		if t.rect.has_point(p):
			return t
	return null

func theme_by_id(id: String) -> RoomTheme:
	for t in themes:
		if t.id == id:
			return t
	return null

func _build_floors() -> void:
	var floors := Node3D.new()
	floors.name = "Floors"
	add_child(floors)
	for t in themes:
		var mi := MeshInstance3D.new()
		mi.name = "Floor_%s" % t.id
		var plane := PlaneMesh.new()
		plane.size = t.rect.size
		mi.mesh = plane
		var c: Vector2 = t.rect.get_center()
		mi.position = Vector3(c.x, 0.0, c.y)
		mi.material_override = materials.floor_for(t)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		floors.add_child(mi)

func _lamp_pools(t: RoomTheme, layers: RoomLayers) -> void:
	var lamps: PackedVector3Array = atmosphere.lamp_positions()
	for i in lamps.size():
		var p: Vector3 = lamps[i]
		if t.rect.has_point(Vector2(p.x, p.z)):
			layers.glow(Vector3(p.x, 0.018, p.z), Vector2(6.5, 6.0), atmosphere.lamp_color(i), 0.17)
