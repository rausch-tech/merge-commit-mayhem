class_name BodiesFx
extends Node3D

# Coredumped colleagues: the victim's own figure lying in a pool of blue
# screen pixels with a glitching silhouette.

signal appeared(at: Vector3, victim_name: String)

var bodies: Array = []

var _nodes: Dictionary = {}   # body id -> {node, pool, age}
var _primed: bool = false

func _init() -> void:
	name = "Bodies"

func apply(list: Array) -> void:
	bodies = list
	for b in list:
		var id: String = str(b.get("id", ""))
		if not _nodes.has(id):
			_nodes[id] = _make(b)
			if _primed:
				appeared.emit((_nodes[id].node as Node3D).position, str(b.get("victimName", "")))
	for id in _nodes.keys():
		var found: bool = false
		for b in list:
			if str(b.get("id", "")) == id:
				found = true
				break
		if not found:
			(_nodes[id].node as Node3D).queue_free()
			_nodes.erase(id)
	_primed = true

func _process(delta: float) -> void:
	for id in _nodes:
		var n: Dictionary = _nodes[id]
		if n.age < 1.0:
			n.age += delta
			(n.pool as ShaderMaterial).set_shader_parameter("age", n.age)

func _make(b: Dictionary) -> Dictionary:
	var root := Node3D.new()
	root.position = Protocol.server_to_world(float(b.get("x", 0)), float(b.get("y", 0)))
	add_child(root)
	var pool := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(2.1, 2.1)
	pool.mesh = plane
	pool.position.y = 0.075
	pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ShaderMaterial.new()
	pm.shader = preload("res://shaders/glitch_pool.gdshader")
	pm.set_shader_parameter("age", 0.0)
	pool.material_override = pm
	root.add_child(pool)

	var col: Color = Character.parse_color(str(b.get("color", "")))
	var fig: Node3D = Character.make_figure(col)
	fig.rotation.y = 0.9
	root.add_child(fig)
	for m in Character.apply_materials(fig, col, false):
		m.set_shader_parameter("glitch", 1.0)
	var anim := fig.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var clip: String = Character.qualified_anim(anim, "die")
	if clip != "":
		anim.play(clip)
		anim.seek(maxf(anim.get_animation(clip).length - 0.02, 0.0), true)
		anim.pause()
	else:
		fig.rotation.x = -PI * 0.5
	return {"node": root, "pool": pm, "age": 0.0}
