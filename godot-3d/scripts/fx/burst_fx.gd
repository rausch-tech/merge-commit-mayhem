class_name BurstFx
extends Node3D

# Pool of one-shot effects: spark burst plus shockwave on the floor.

const POOL: int = 8
const SPARKS: int = 26

var _slots: Array[Dictionary] = []
var _next: int = 0

func _init() -> void:
	name = "BurstFx"
	var mm: MultiMesh = SparkMesh.make(SPARKS, 99, true)
	for i in POOL:
		var holder := Node3D.new()
		holder.visible = false
		var sm := ShaderMaterial.new()
		sm.shader = preload("res://shaders/burst.gdshader")
		holder.add_child(SparkMesh.instance(mm, sm, AABB(Vector3(-4, -1, -4), Vector3(8, 6, 8))))
		var wave := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = Vector2(2, 2)
		wave.mesh = plane
		wave.position.y = 0.12
		wave.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var wm := ShaderMaterial.new()
		wm.shader = preload("res://shaders/shockwave.gdshader")
		wave.material_override = wm
		holder.add_child(wave)
		add_child(holder)
		_slots.append({"node": holder, "sparks": sm, "wave": wm, "wave_node": wave, "t": 1.0, "speed": 1.0})

func fire(at: Vector3, tint: Color, tint2: Color, reach: float, seconds: float, square: bool = false, height: float = 0.7) -> void:
	var s: Dictionary = _slots[_next]
	_next = (_next + 1) % POOL
	var node: Node3D = s.node
	node.position = Vector3(at.x, 0.0, at.z)
	node.get_child(0).position.y = height
	node.visible = true
	var sm: ShaderMaterial = s.sparks
	sm.set_shader_parameter("tint", tint)
	sm.set_shader_parameter("tint2", tint2)
	sm.set_shader_parameter("reach", reach)
	sm.set_shader_parameter("square", 1.0 if square else 0.0)
	(s.wave as ShaderMaterial).set_shader_parameter("tint", tint)
	(s.wave_node as Node3D).scale = Vector3(reach, 1.0, reach)
	s.t = 0.0
	s.speed = 1.0 / seconds
	_apply(s)

func takedown(at: Vector3) -> void:
	fire(at, Color("ff2f4a"), Color("35e0ff"), 2.4, 0.9, true)

func task_done(at: Vector3) -> void:
	fire(at, Color("4dff9a"), Color("d6ffe6"), 2.0, 0.9)

func vent(at: Vector3) -> void:
	fire(at, Color("a05cff"), Color("5f3fd0"), 1.5, 0.7)

func repair(at: Vector3) -> void:
	fire(at, Color("ffd23c"), Color("fff6d0"), 1.6, 0.6)

func resolve(at: Vector3) -> void:
	fire(at, Color("3dffb0"), Color("9fe8ff"), 9.0, 1.6)

func _process(delta: float) -> void:
	for s in _slots:
		if s.t < 1.0:
			s.t = minf(s.t + delta * s.speed, 1.0)
			_apply(s)
			if s.t >= 1.0:
				(s.node as Node3D).visible = false

func _apply(s: Dictionary) -> void:
	(s.sparks as ShaderMaterial).set_shader_parameter("t", s.t)
	(s.wave as ShaderMaterial).set_shader_parameter("t", s.t)
