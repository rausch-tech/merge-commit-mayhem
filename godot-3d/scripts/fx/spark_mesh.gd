class_name SparkMesh
extends RefCounted

# Shared builder for shader animated particle clouds: a MultiMesh of quads with
# random custom data. No CPU work per frame.

static func make(count: int, noise_seed: int, directions: bool) -> MultiMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = noise_seed
	var data: Array[Color] = []
	for i in count:
		if directions:
			var a: float = rng.randf() * TAU
			var up: float = rng.randf_range(0.15, 1.0)
			var flat: float = sqrt(maxf(1.0 - up * up, 0.0)) + 0.25
			data.append(Color(cos(a) * flat, up, sin(a) * flat, rng.randf()))
		else:
			data.append(Color(rng.randf(), rng.randf(), rng.randf(), rng.randf()))
	return from_data(data)

# Handed over in one piece: setting single instances makes the engine read the
# buffer back from the graphics card first, and WebGL waits for that.
static func from_data(data: Array[Color]) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	mm.mesh = quad
	mm.instance_count = data.size()
	var buffer := PackedFloat32Array()
	for c in data:
		buffer.append_array([1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, c.r, c.g, c.b, c.a])
	mm.buffer = buffer
	return mm

static func instance(mm: MultiMesh, mat: ShaderMaterial, bounds: AABB) -> MultiMeshInstance3D:
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = bounds
	return mi
