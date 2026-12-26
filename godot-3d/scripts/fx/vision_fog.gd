class_name VisionFog
extends Node

# Client side visibility: the walls around the local player are drawn as shadow
# quads into a small top-down mask. The extrusion happens in the vertex shader,
# so GDScript only moves two uniforms per frame. World shaders sample the mask.

const MASK_SIZE: int = 384
const S: float = Protocol.WORLD_SCALE

var radius: float = 6.2        # world units, 0 = unlimited

var _viewport: SubViewport
var _holder: Node2D
var _mat: ShaderMaterial
var _shown_radius: float = 6.2
var _snap: bool = true

func build(map: Dictionary, materials: WorldMaterials) -> void:
	name = "VisionFog"
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(MASK_SIZE, MASK_SIZE)
	_viewport.disable_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_viewport)
	var white := ColorRect.new()
	white.color = Color.WHITE
	white.size = Vector2(MASK_SIZE, MASK_SIZE)
	_viewport.add_child(white)
	_holder = Node2D.new()
	_viewport.add_child(_holder)

	var verts := PackedVector2Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for seg in WallGeometry.compute_segments(map.get("rooms", []), map.get("doors", []), map.get("size", {})):
		var a: Vector2
		var b: Vector2
		if seg.axis == "x":
			a = Vector2(seg.pos, seg.start) * S
			b = Vector2(seg.pos, seg.end) * S
		else:
			a = Vector2(seg.start, seg.pos) * S
			b = Vector2(seg.end, seg.pos) * S
		var i: int = verts.size()
		verts.append_array([a, b, b, a])
		uvs.append_array([Vector2.ZERO, Vector2.ZERO, Vector2(1, 0), Vector2(1, 0)])
		idx.append_array([i, i + 1, i + 2, i, i + 2, i + 3])
	if not verts.is_empty():
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_INDEX] = idx
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var mi := MeshInstance2D.new()
		mi.mesh = mesh
		_mat = ShaderMaterial.new()
		_mat.shader = preload("res://shaders/vision_mask.gdshader")
		mi.material = _mat
		_holder.add_child(mi)
	materials.set_mask(_viewport.get_texture())

func set_vision_px(px: float) -> void:
	radius = px * S

# Called once per frame with the rendered position of the viewer.
func update_view(pos: Vector3, delta: float) -> void:
	if radius <= 0.0:
		RenderingServer.global_shader_parameter_set("g_focus", Vector4(pos.x, pos.y, pos.z, 0.0))
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		return
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_shown_radius = radius if _snap else lerpf(_shown_radius, radius, clampf(delta * 5.0, 0.0, 1.0))
	_snap = false
	var half: float = _shown_radius * 1.08
	var c := Vector2(pos.x, pos.z)
	var scale_px: float = MASK_SIZE / (2.0 * half)
	_holder.scale = Vector2(scale_px, scale_px)
	_holder.position = Vector2(MASK_SIZE, MASK_SIZE) * 0.5 - c * scale_px
	if _mat != null:
		_mat.set_shader_parameter("viewer", c)
	RenderingServer.global_shader_parameter_set("g_focus", Vector4(pos.x, pos.y, pos.z, _shown_radius))
	RenderingServer.global_shader_parameter_set("g_vis", Vector4(c.x, c.y, half, 1.0))

func disable() -> void:
	radius = 0.0
	RenderingServer.global_shader_parameter_set("g_focus", Vector4.ZERO)
