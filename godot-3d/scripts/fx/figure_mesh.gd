class_name FigureMesh
extends MeshInstance3D

# A Kenney figure as one mesh that is posed in its vertex shader. The imported
# figures are two skinned meshes, and the engine runs a transform feedback pass
# for each of them every frame. With twelve players on screen that took longer
# than drawing the whole office. Every vertex hangs on exactly one bone, so
# seven matrices per figure do the same job.

const BONES: int = 7

static var _meshes: Dictionary = {}   # body mesh -> fused mesh

var _skeleton: Skeleton3D
var _binds: Array[Transform3D] = []
var _rows: PackedVector4Array = []


# Replaces the skinned meshes below an instantiated figure.
static func fuse(figure: Node3D) -> void:
	var parts: Array[MeshInstance3D] = []
	for node: Node in figure.find_children("*", "MeshInstance3D", true, false):
		parts.append(node as MeshInstance3D)
	var body: MeshInstance3D = parts[0]
	if not _meshes.has(body.mesh):
		_meshes[body.mesh] = _fused(parts)
	var fused: FigureMesh = FigureMesh.new()
	fused.name = "Figure"
	fused.mesh = _meshes[body.mesh]
	fused.transform = body.transform
	# The box of the pose at rest, with room for stretched arms and for lying down.
	fused.custom_aabb = fused.mesh.get_aabb().grow(0.7)
	fused._skeleton = body.get_node(body.skeleton) as Skeleton3D
	for i: int in body.skin.get_bind_count():
		fused._binds.append(body.skin.get_bind_pose(i))
	body.get_parent().add_child(fused)
	for part: MeshInstance3D in parts:
		part.free()


static func _fused(parts: Array[MeshInstance3D]) -> ArrayMesh:
	var vertices: PackedVector3Array = []
	var normals: PackedVector3Array = []
	var uvs: PackedVector2Array = []
	var custom: PackedFloat32Array = []
	var indices: PackedInt32Array = []
	for part: MeshInstance3D in parts:
		var source: Array = part.mesh.surface_get_arrays(0)
		var first: int = vertices.size()
		var count: int = (source[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		vertices.append_array(source[Mesh.ARRAY_VERTEX])
		normals.append_array(source[Mesh.ARRAY_NORMAL])
		uvs.append_array(source[Mesh.ARRAY_TEX_UV])
		var joints: PackedInt32Array = source[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = source[Mesh.ARRAY_WEIGHTS]
		var per_vertex: int = joints.size() / count
		for i: int in count:
			var strongest: int = i * per_vertex
			for k: int in range(i * per_vertex, (i + 1) * per_vertex):
				if weights[k] > weights[strongest]:
					strongest = k
			custom.append(joints[strongest])
			custom.append(1.0 if part.name.begins_with("body") else 0.0)
		for i: int in source[Mesh.ARRAY_INDEX]:
			indices.append(first + i)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_CUSTOM0] = custom
	arrays[Mesh.ARRAY_INDEX] = indices
	var fused: ArrayMesh = ArrayMesh.new()
	fused.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_CUSTOM_RG_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	fused.surface_set_material(0, parts[0].mesh.surface_get_material(0))
	return fused


func _ready() -> void:
	_rows.resize(BONES * 3)
	_skeleton.skeleton_updated.connect(_pose)
	_pose()


func wear(material: ShaderMaterial) -> void:
	material_override = material
	if is_node_ready():
		_pose()


func _pose() -> void:
	for i: int in _binds.size():
		var m: Transform3D = _skeleton.get_bone_global_pose(i) * _binds[i]
		var b: Basis = m.basis
		_rows[i * 3] = Vector4(b.x.x, b.y.x, b.z.x, m.origin.x)
		_rows[i * 3 + 1] = Vector4(b.x.y, b.y.y, b.z.y, m.origin.y)
		_rows[i * 3 + 2] = Vector4(b.x.z, b.y.z, b.z.z, m.origin.z)
	var paint: ShaderMaterial = material_override as ShaderMaterial
	if paint != null:
		paint.set_shader_parameter("bones", _rows)
