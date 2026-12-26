class_name LavaSlab
extends Node3D

# The floating office slab, the lava sea below and the rocks around it.

const LAVA_Y: float = -2.6
const SLAB_DEPTH: float = 1.0
const MARGIN: float = 0.34

func build(size: Vector2, materials: WorldMaterials) -> void:
	name = "Slab"
	var sea := MeshInstance3D.new()
	sea.name = "LavaSea"
	var plane := PlaneMesh.new()
	plane.size = size + Vector2(70, 70)
	sea.mesh = plane
	sea.position = Vector3(size.x * 0.5, LAVA_Y, size.y * 0.5)
	sea.material_override = materials.lava
	sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	materials.lava.set_shader_parameter("slab_rect", Vector4(0, 0, size.x, size.y))
	add_child(sea)

	var edge_mat := ShaderMaterial.new()
	edge_mat.shader = preload("res://shaders/slab_edge.gdshader")
	var b := MeshBatch.new()
	var x0: float = -MARGIN
	var z0: float = -MARGIN
	var x1: float = size.x + MARGIN
	var z1: float = size.y + MARGIN
	var y0: float = -SLAB_DEPTH
	var y1: float = -0.012
	var c := Color.WHITE
	b.quad(Vector3(x0, y0, z1), Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x0, y1, z1), c)
	b.quad(Vector3(x1, y0, z0), Vector3(x0, y0, z0), Vector3(x0, y1, z0), Vector3(x1, y1, z0), c)
	b.quad(Vector3(x1, y0, z1), Vector3(x1, y0, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), c)
	b.quad(Vector3(x0, y0, z0), Vector3(x0, y0, z1), Vector3(x0, y1, z1), Vector3(x0, y1, z0), c)
	b.quad(Vector3(x0, y1, z1), Vector3(x1, y1, z1), Vector3(x1, y1, z0), Vector3(x0, y1, z0), c)
	# Support pillars with a hot foot, only at the visible rim.
	var step: float = 4.0
	for i in range(int(size.x / step) + 1):
		for z in [0.15, size.y - 0.15]:
			b.box(Vector3(i * step, (LAVA_Y + y0) * 0.5, z), Vector3(0.5, y0 - LAVA_Y, 0.5), c)
	add_child(b.to_instance("SlabMesh", edge_mat, false))

	var rocks := MeshBatch.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 4711
	for i in 90:
		var side: int = rng.randi_range(0, 3)
		var out: float = 1.6 + pow(rng.randf(), 1.6) * 16.0
		var p: Vector2
		match side:
			0: p = Vector2(rng.randf_range(-10, size.x + 10), -out)
			1: p = Vector2(rng.randf_range(-10, size.x + 10), size.y + out)
			2: p = Vector2(-out, rng.randf_range(-6, size.y + 6))
			_: p = Vector2(size.x + out, rng.randf_range(-6, size.y + 6))
		_rock(rocks, Vector3(p.x, LAVA_Y - 0.15, p.y), rng.randf_range(0.35, 1.5), rng)
	add_child(rocks.to_instance("Rocks", edge_mat, false))

func _rock(b: MeshBatch, base: Vector3, r: float, rng: RandomNumberGenerator) -> void:
	var sides: int = 6
	var h: float = r * rng.randf_range(0.35, 0.95)
	var low: Array[Vector3] = []
	var high: Array[Vector3] = []
	for k in sides:
		var a: float = TAU * k / sides + rng.randf_range(-0.3, 0.3)
		var d := Vector3(sin(a), 0, cos(a))
		low.append(base + d * r * rng.randf_range(0.85, 1.2))
		high.append(base + d * r * rng.randf_range(0.35, 0.6) + Vector3.UP * h * rng.randf_range(0.8, 1.1))
	var top: Vector3 = base + Vector3.UP * h * 1.15
	for k in sides:
		var n: int = (k + 1) % sides
		b.quad(low[k], low[n], high[n], high[k], Color.WHITE)
		b.quad(high[k], high[n], top, top, Color.WHITE)
