class_name CameraRig
extends Node3D

# Follow camera. World up stays screen up, so WASD maps 1:1 to the screen.
# The distance follows the vision radius, so the view always frames what the
# player can actually see.

const FOV: float = 38.0
const PITCH_DEG: float = 57.0
const BASE_DISTANCE: float = 16.6
const BASE_RADIUS: float = 6.2
const FOLLOW_TIME: float = 0.13
const LOOK_AHEAD: float = 0.35

var aerial: bool = false
var camera: Camera3D

var _vel: Vector3 = Vector3.ZERO
var _distance: float = BASE_DISTANCE
var _target_distance: float = BASE_DISTANCE
var _shake: float = 0.0
var _t: float = 0.0
var _last_anchor: Vector3 = Vector3.INF
var _lead: Vector3 = Vector3.ZERO

func _init() -> void:
	name = "CameraRig"
	camera = Camera3D.new()
	add_child(camera)

func setup_aerial(map_size: Vector2) -> void:
	aerial = true
	position = Vector3(map_size.x * 0.5, 0.0, map_size.y * 0.5)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = maxf(map_size.y * 1.12, map_size.x * 1.12 * 9.0 / 16.0)
	camera.rotation_degrees = Vector3(-62.0, 0.0, 0.0)
	camera.position = camera.basis.z * 60.0
	camera.near = 1.0
	camera.far = 160.0
	camera.current = true
	RenderingServer.global_shader_parameter_set("g_cut", Vector4(-1000.0, 0.34, 0.0, 0.0))

func setup_follow() -> void:
	aerial = false
	camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	camera.fov = FOV
	camera.near = 1.0
	camera.far = 60.0
	camera.current = true
	_place()

func set_vision(radius: float) -> void:
	# Lights out keeps some overview, chaos and ghosts see a bit further.
	var r: float = clampf(radius, 4.2, 7.2) if radius > 0.0 else 7.6
	_target_distance = BASE_DISTANCE * r / BASE_RADIUS

func snap_to(p: Vector3) -> void:
	position = p
	_vel = Vector3.ZERO
	_lead = Vector3.ZERO
	_last_anchor = p
	_distance = _target_distance
	_place()

func shake(amount: float) -> void:
	_shake = clampf(maxf(_shake, amount), 0.0, 1.0)

func follow(anchor: Vector3, delta: float) -> void:
	if aerial or delta <= 0.0:
		return
	if _last_anchor == Vector3.INF or anchor.distance_to(_last_anchor) > 3.0:
		snap_to(anchor)
	var v: Vector3 = (anchor - _last_anchor) / delta
	_last_anchor = anchor
	_lead = _lead.lerp(v.limit_length(3.0) / 3.0 * LOOK_AHEAD, clampf(delta * 2.5, 0.0, 1.0))
	# Critically damped spring towards the player.
	var target: Vector3 = anchor + _lead
	var omega: float = 2.0 / FOLLOW_TIME
	var x: float = omega * delta
	var e: float = 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
	var change: Vector3 = position - target
	var temp: Vector3 = (_vel + change * omega) * delta
	_vel = (_vel - temp * omega) * e
	position = target + (change + temp) * e
	_distance = lerpf(_distance, _target_distance, clampf(delta * 2.5, 0.0, 1.0))
	_t += delta
	_shake = maxf(0.0, _shake - delta * 1.7)
	_place()
	RenderingServer.global_shader_parameter_set("g_cut", Vector4(anchor.z, 0.34, 0.0, 0.0))

func _place() -> void:
	var pitch: float = deg_to_rad(PITCH_DEG)
	camera.position = Vector3(0.0, sin(pitch) * _distance, cos(pitch) * _distance)
	camera.rotation = Vector3(-pitch, 0.0, 0.0)
	if _shake > 0.0:
		var s: float = _shake * _shake * 0.16
		camera.position += Vector3(sin(_t * 47.0) * s, sin(_t * 61.0 + 1.3) * s, 0.0)
		camera.rotation.z = sin(_t * 39.0 + 0.7) * s * 0.06
