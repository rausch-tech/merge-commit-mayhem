class_name MeshBatch
extends RefCounted

# Accumulates simple coloured primitives into one mesh. One batch equals one
# draw call, so static geometry is collected per room and material.

var verts: PackedVector3Array = PackedVector3Array()
var normals: PackedVector3Array = PackedVector3Array()
var colors: PackedColorArray = PackedColorArray()
var uvs: PackedVector2Array = PackedVector2Array()
var uv2s: PackedVector2Array = PackedVector2Array()
var indices: PackedInt32Array = PackedInt32Array()

func is_empty() -> bool:
	return verts.is_empty()

# Corners run counter-clockwise seen from the front:
# bottom-left, bottom-right, top-right, top-left.
func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, uv2: Vector2 = Vector2.ZERO, uv_rect: Rect2 = Rect2(0, 0, 1, 1)) -> void:
	var n: Vector3 = (b - a).cross(d - a).normalized()
	var i: int = verts.size()
	verts.append_array([a, b, c, d])
	for k in 4:
		normals.append(n)
		colors.append(col)
		uv2s.append(uv2)
	var p: Vector2 = uv_rect.position
	var e: Vector2 = uv_rect.end
	uvs.append_array([Vector2(p.x, e.y), e, Vector2(e.x, p.y), p])
	# Godot front faces are clockwise.
	indices.append_array([i, i + 2, i + 1, i, i + 3, i + 2])

# Axis aligned box, transformed by xf. Bottom face is skipped.
func box(center: Vector3, size: Vector3, col: Color, uv2: Vector2 = Vector2.ZERO, xf: Transform3D = Transform3D.IDENTITY) -> void:
	var h: Vector3 = size * 0.5
	var p: Array[Vector3] = []
	for sy in [-1.0, 1.0]:
		for s in [Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			p.append(xf * (center + Vector3(s.x * h.x, sy * h.y, s.y * h.z)))
	quad(p[0], p[1], p[5], p[4], col, uv2)
	quad(p[1], p[2], p[6], p[5], col, uv2)
	quad(p[2], p[3], p[7], p[6], col, uv2)
	quad(p[3], p[0], p[4], p[7], col, uv2)
	quad(p[4], p[5], p[6], p[7], col, uv2)

# Horizontal quad facing up. uv_world switches UV to metres from the centre.
func floor_quad(center: Vector3, size: Vector2, col: Color, rot: float = 0.0, uv_world: bool = false) -> void:
	var h: Vector2 = size * 0.5
	var i: int = verts.size()
	for s in [Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		var o: Vector2 = Vector2(s.x * h.x, s.y * h.y)
		var r: Vector2 = o.rotated(rot)
		verts.append(center + Vector3(r.x, 0.0, r.y))
		normals.append(Vector3.UP)
		colors.append(col)
		uvs.append(o if uv_world else Vector2(s.x, s.y) * 0.5 + Vector2(0.5, 0.5))
		uv2s.append(h)
	indices.append_array([i, i + 2, i + 1, i, i + 3, i + 2])

func cylinder(base: Vector3, r_bottom: float, r_top: float, height: float, col: Color, sides: int = 10, uv2: Vector2 = Vector2.ZERO) -> void:
	var top: Vector3 = base + Vector3.UP * height
	for k in sides:
		var a0: float = TAU * k / sides
		var a1: float = TAU * (k + 1) / sides
		var d0: Vector3 = Vector3(sin(a0), 0, cos(a0))
		var d1: Vector3 = Vector3(sin(a1), 0, cos(a1))
		quad(base + d0 * r_bottom, base + d1 * r_bottom, top + d1 * r_top, top + d0 * r_top, col, uv2)
		var i: int = verts.size()
		verts.append_array([top, top + d0 * r_top, top + d1 * r_top])
		for j in 3:
			normals.append(Vector3.UP)
			colors.append(col)
			uvs.append(Vector2(0.5, 0.5))
			uv2s.append(uv2)
		indices.append_array([i, i + 2, i + 1])

# Flat ribbon along a polyline on the floor (cables, tape).
func ribbon(points: PackedVector2Array, y: float, width: float, col: Color) -> void:
	for k in range(points.size() - 1):
		var a: Vector2 = points[k]
		var b: Vector2 = points[k + 1]
		var side: Vector2 = (b - a).normalized().orthogonal() * width * 0.5
		quad(
			Vector3(a.x + side.x, y, a.y + side.y), Vector3(a.x - side.x, y, a.y - side.y),
			Vector3(b.x - side.x, y, b.y - side.y), Vector3(b.x + side.x, y, b.y + side.y), col)

# Flat polygon disc on the floor, or a ring when inner > 0.
func disc(center: Vector3, radius: float, inner: float, col: Color, sides: int = 14) -> void:
	for k in sides:
		var a0: float = TAU * k / sides
		var a1: float = TAU * (k + 1) / sides
		var d0 := Vector3(sin(a0), 0, cos(a0))
		var d1 := Vector3(sin(a1), 0, cos(a1))
		quad(center + d0 * radius, center + d1 * radius, center + d1 * inner, center + d0 * inner, col)

# Appends the arrays of a mesh (lettering). uv and uv2 are constant per call.
func mesh(arrays: Array, xf: Transform3D, col: Color, uv: Vector2, uv2: Vector2) -> void:
	if arrays.is_empty() or arrays[Mesh.ARRAY_VERTEX] == null:
		return
	var from: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var base: int = verts.size()
	var n: Vector3 = xf.basis.z.normalized()
	for v in from:
		verts.append(xf * v)
		normals.append(n)
		colors.append(col)
		uvs.append(uv)
		uv2s.append(uv2)
	var idx: Variant = arrays[Mesh.ARRAY_INDEX]
	if idx != null and not (idx as PackedInt32Array).is_empty():
		for i in (idx as PackedInt32Array):
			indices.append(base + i)
	else:
		for i in from.size():
			indices.append(base + i)

func to_mesh() -> ArrayMesh:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

func to_instance(node_name: String, material: Material, shadows: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = to_mesh()
	mi.material_override = material
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi
