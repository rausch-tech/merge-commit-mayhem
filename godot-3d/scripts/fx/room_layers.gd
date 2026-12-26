class_name RoomLayers
extends RefCounted

# Collects all static geometry of one room into a handful of meshes:
# coloured props, displays, additive glows, posters, lava windows and imported
# furniture (one MultiMesh per model).

static var _asset_cache: Dictionary = {}   # path -> Array of {mesh, xform, tex}

var props: MeshBatch = MeshBatch.new()     # casts shadows
var decals: MeshBatch = MeshBatch.new()    # flat floor dressing, no shadows
var screens: MeshBatch = MeshBatch.new()
var glows: MeshBatch = MeshBatch.new()
var posters: MeshBatch = MeshBatch.new()
var mounted: MeshBatch = MeshBatch.new()   # wall furniture, sinks with the wall
var windows: MeshBatch = MeshBatch.new()
var texts: MeshBatch = MeshBatch.new()     # neon signs and floor lettering
var aisles: MeshBatch = MeshBatch.new()    # perforated tiles in cold and hot aisles
# Mesh -> {tex, xforms}. Instanced instead of merged: merging would read every
# mesh back from the GPU, which costs seconds in WebGL.
var _instances: Dictionary = {}

func glow(center: Vector3, size: Vector2, col: Color, strength: float) -> void:
	var c: Color = col
	c.a = strength
	glows.floor_quad(center, size, c)

# Adds an imported asset scaled so that its bounds match size (world units).
func asset(path: String, origin: Vector3, size: Vector3, rot: float) -> bool:
	var parts: Array = _parts(path)
	if parts.is_empty():
		return false
	var box: AABB = parts[0].bounds
	var sc := Vector3(size.x / box.size.x, size.y / box.size.y, size.z / box.size.z)
	var center := Vector3(box.get_center().x, box.position.y, box.get_center().z)
	var root := Transform3D(Basis(Vector3.UP, rot), origin) * Transform3D(Basis.from_scale(sc), -center * sc)
	for p in parts:
		if not _instances.has(p.mesh):
			_instances[p.mesh] = {"tex": p.tex, "xforms": []}
		(_instances[p.mesh].xforms as Array).append(root * p.xform)
	return true

func commit(parent: Node3D, room_id: String, m: WorldMaterials) -> void:
	var holder := Node3D.new()
	holder.name = "Room_%s" % room_id
	parent.add_child(holder)
	for mesh in _instances:
		var xforms: Array = _instances[mesh].xforms
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = xforms.size()
		var bounds: AABB = xforms[0] * (mesh as Mesh).get_aabb()
		var buffer := PackedFloat32Array()
		for xf: Transform3D in xforms:
			var b: Basis = xf.basis
			var o: Vector3 = xf.origin
			buffer.append_array([b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z])
			bounds = bounds.merge(xf * (mesh as Mesh).get_aabb())
		# In one piece, see SparkMesh.from_data.
		mm.buffer = buffer
		var mi := MultiMeshInstance3D.new()
		mi.name = "Furniture"
		mi.multimesh = mm
		mi.custom_aabb = bounds
		mi.material_override = m.textured_prop(_instances[mesh].tex)
		holder.add_child(mi)
	_add(holder, props, "Props", m.prop, true)
	_add(holder, mounted, "Mounted", m.wall, true)
	_add(holder, decals, "Decals", m.prop, false)
	_add(holder, aisles, "Aisles", m.aisle, false)
	_add(holder, texts, "Texts", m.lettering, false)
	_add(holder, windows, "LavaWindows", m.lava_window, false)
	_add(holder, posters, "Posters", m.poster, false)
	_add(holder, screens, "Screens", m.screen, false)
	_add(holder, glows, "Glows", m.glow, false)

func _add(parent: Node3D, batch: MeshBatch, node_name: String, mat: Material, shadows: bool) -> void:
	if not batch.is_empty():
		parent.add_child(batch.to_instance(node_name, mat, shadows))

static func _parts(path: String) -> Array:
	if _asset_cache.has(path):
		return _asset_cache[path]
	var out: Array = []
	var scene := load(path) as PackedScene
	if scene != null:
		var inst: Node = scene.instantiate()
		var bounds := AABB()
		var first: bool = true
		for n in inst.find_children("*", "MeshInstance3D", true, false):
			var mi := n as MeshInstance3D
			var xf: Transform3D = mi.transform
			var up: Node = mi.get_parent()
			while up is Node3D and up != inst:
				xf = (up as Node3D).transform * xf
				up = up.get_parent()
			var mat := mi.mesh.surface_get_material(0) as BaseMaterial3D
			var tex: Texture2D = mat.albedo_texture if mat != null else null
			var b: AABB = xf * mi.mesh.get_aabb()
			bounds = b if first else bounds.merge(b)
			first = false
			out.append({"mesh": mi.mesh, "xform": xf, "tex": tex})
		for p in out:
			p["bounds"] = bounds
		inst.free()
	_asset_cache[path] = out
	return out
