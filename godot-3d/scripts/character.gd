class_name Character
extends Node3D

# One visible player: recoloured Kenney figure with idle, walk and work clips,
# coloured floor disc, fade in/out and snapshot interpolation. Name plates,
# badges and emotes are drawn by WorldOverlay in screen space.

signal teleported(from: Vector3, to: Vector3, elapsed: float)

const SCENES: Array[PackedScene] = [
	preload("res://assets/character/kenney_mini/character-male-a.glb"),
	preload("res://assets/character/kenney_mini/character-female-c.glb"),
	preload("res://assets/character/kenney_mini/character-female-e.glb"),
	preload("res://assets/character/kenney_mini/character-female-a.glb"),
	preload("res://assets/character/kenney_mini/character-female-b.glb"),
	preload("res://assets/character/kenney_mini/character-male-c.glb"),
]
# Order of _COLOR_PALETTE in app/game/game_room.py. Players 7 to 12 reuse the
# six figures; their clothing colour keeps them apart.
const PALETTE: PackedStringArray = [
	"#4ade80", "#3b82f6", "#fb923c", "#a855f7", "#fde047", "#ec4899",
	"#67e8f9", "#f8fafc", "#a8763e", "#65a30d", "#94a3b8", "#f9a8d4",
]

const SCALE: float = 1.50
# World units between two snapshots, walking is 0.15 per tick. Beyond this the
# figure snaps. Whether it was a vent is decided by VentCheck.
const TELEPORT_DISTANCE: float = 1.2
const HISTORY: int = 12
const FADE_SPEED: float = 5.0
const FOOTSTEP_DISTANCE: float = 0.62

var player_id: String = ""
var player_name: String = "?"
var color: Color = Color.GRAY
var is_self: bool = false
var is_alive: bool = true
var is_bot: bool = false
var is_online: bool = true
var busy: bool = false
var emote: String = ""
var emote_age: float = 0.0
var fade: float = 0.0
var leaving: bool = false
var speed: float = 0.0
# Direction to look at while working; INF = keep the walking direction.
var look_target: Vector3 = Vector3.INF

# Only the own figure has one: it walks ahead of the server.
var motion: OwnMotion = null

var _times: PackedFloat64Array = PackedFloat64Array()
var _points: PackedVector2Array = PackedVector2Array()
var _write: int = 0
var _count: int = 0
var _last_ms: int = 0

var _figure: Node3D
var _anim: AnimationPlayer
var _anim_names: Dictionary = {}
var _current: String = ""
var _materials: Array[ShaderMaterial] = []
var _disc_mat: ShaderMaterial
var _facing: float = 0.0
var _step_accum: float = 0.0
var _shown_busy: float = 0.0
var _ghost_look: bool = false
var _was_moving: float = 0.0

func setup(id: String, name_: String, color_hex: String, alive: bool, is_self_: bool) -> void:
	player_id = id
	player_name = name_
	color = parse_color(color_hex)
	is_alive = alive
	is_self = is_self_

func _init() -> void:
	_times.resize(HISTORY)
	_points.resize(HISTORY)

func _ready() -> void:
	_figure = make_figure(color)
	add_child(_figure)
	_anim = _figure.find_child("AnimationPlayer", true, false) as AnimationPlayer
	for clip in ["idle", "walk", "sprint", "interact-right", "emote-yes", "emote-no", "sit"]:
		var q: String = qualified_anim(_anim, clip)
		if q != "":
			_anim_names[clip] = q
			_anim.get_animation(q).loop_mode = Animation.LOOP_LINEAR
	_play("idle", 0.0)
	_build_disc()
	_apply_look()

static func parse_color(hex: String) -> Color:
	return Color(hex) if hex.begins_with("#") and hex.length() == 7 else Color(0.55, 0.58, 0.65)

static func make_figure(col: Color) -> Node3D:
	var idx: int = maxi(PALETTE.find("#" + col.to_html(false)), 0) % SCENES.size()
	var fig := SCENES[idx].instantiate() as Node3D
	fig.scale = Vector3(SCALE, SCALE, SCALE)
	FigureMesh.fuse(fig)
	return fig

static func qualified_anim(player: AnimationPlayer, clip: String) -> String:
	if player == null:
		return ""
	if player.has_animation(clip):
		return clip
	for lib_name in player.get_animation_library_list():
		if player.get_animation_library(lib_name).has_animation(clip):
			return "%s/%s" % [lib_name, clip]
	return ""

# -- snapshots ---------------------------------------------------------------

func set_player_data(data: Dictionary) -> void:
	player_name = str(data.get("name", player_name))
	is_bot = bool(data.get("isBot", false))
	is_online = bool(data.get("isConnected", true))
	busy = bool(data.get("busy", false))
	var e: Variant = data.get("emote", null)
	var new_emote: String = str(e) if typeof(e) == TYPE_STRING else ""
	if new_emote != emote:
		emote = new_emote
		emote_age = 0.0
	var alive: bool = bool(data.get("isAlive", true))
	if alive != is_alive:
		is_alive = alive
		if is_inside_tree():
			_apply_look()

func push_snapshot(t: float, x_px: float, y_px: float) -> void:
	var p := Vector2(x_px, y_px) * Protocol.WORLD_SCALE
	var now: int = Time.get_ticks_msec()
	var elapsed: float = (now - _last_ms) / 1000.0
	_last_ms = now
	if _count > 0:
		var last: Vector2 = _points[(_write + HISTORY - 1) % HISTORY]
		if last.distance_to(p) > TELEPORT_DISTANCE:
			_count = 0
			if is_inside_tree() and not leaving:
				teleported.emit(Vector3(last.x, 0.0, last.y), Vector3(p.x, 0.0, p.y), elapsed)
	if _count == 0:
		position = Vector3(p.x, 0.0, p.y)
	if _count > 0 and _times[(_write + HISTORY - 1) % HISTORY] >= t:
		# A second snapshot of the same tick replaces the first.
		_points[(_write + HISTORY - 1) % HISTORY] = p
		return
	_times[_write] = t
	_points[_write] = p
	_write = (_write + 1) % HISTORY
	_count = mini(_count + 1, HISTORY)

func latest_px() -> Vector2:
	if _count == 0:
		return Vector2(position.x, position.z) / Protocol.WORLD_SCALE
	return _points[(_write + HISTORY - 1) % HISTORY] / Protocol.WORLD_SCALE

func forget_history() -> void:
	_count = 0

func _sample(t: float) -> Vector2:
	var newer: int = (_write + HISTORY - 1) % HISTORY
	if t >= _times[newer] or _count == 1:
		return _points[newer]
	for i in range(1, _count):
		var older: int = (_write + HISTORY - 1 - i) % HISTORY
		if _times[older] <= t:
			var span: float = maxf(_times[newer] - _times[older], 0.0001)
			return _points[older].lerp(_points[newer], (t - _times[older]) / span)
		newer = older
	return _points[newer]

# -- per frame ---------------------------------------------------------------

func tick(delta: float, clock: SnapshotClock) -> void:
	if _count > 0 and not leaving:
		var own: bool = motion != null and motion.usable()
		var p: Vector2 = Vector2(motion.x, motion.y) * Protocol.WORLD_SCALE if own else _sample(clock.play)
		var moved := Vector2(p.x - position.x, p.y - position.z)
		position = Vector3(p.x, 0.0, p.y)
		var v: float = moved.length() / maxf(delta, 0.0001)
		if own and not motion.walking:
			v = 0.0  # a correction is no step
		speed = lerpf(speed, minf(v, 6.0), clampf(delta * 14.0, 0.0, 1.0))
		if v > 0.25 and moved.length_squared() > 0.0000001:
			_facing = atan2(moved.x, moved.y)
		_step_accum += moved.length()
		if _step_accum > FOOTSTEP_DISTANCE:
			_step_accum = 0.0
			if is_alive and not _ghost_look:
				SfxProxy.play_at("footstep", position)
	_animate(delta)
	emote_age += delta
	var target_fade: float = 0.0 if leaving else 1.0
	if fade != target_fade:
		fade = move_toward(fade, target_fade, delta * FADE_SPEED)
		for m in _materials:
			m.set_shader_parameter("fade", fade)
		_disc_mat.set_shader_parameter("strength", fade * (0.45 if _ghost_look else 1.0))

func _animate(delta: float) -> void:
	_was_moving = 0.12 if speed > 0.35 else maxf(_was_moving - delta, 0.0)
	var target: float = _facing
	if _was_moving > 0.0:
		_play("walk", 0.14)
		_anim.speed_scale = clampf(speed / 1.75, 0.6, 2.2)
	elif busy:
		_play("interact-right", 0.2)
		_anim.speed_scale = 1.6
		if look_target != Vector3.INF:
			var d: Vector3 = look_target - position
			if Vector2(d.x, d.z).length() > 0.05:
				target = atan2(d.x, d.z)
			else:
				target = PI
	elif emote == "thumbs_up" and emote_age < 1.6:
		_play("emote-yes", 0.15)
		_anim.speed_scale = 1.0
	elif (emote == "thumbs_down" or emote == "sus") and emote_age < 1.6:
		_play("emote-no", 0.15)
		_anim.speed_scale = 1.0
	else:
		_play("idle", 0.2)
		_anim.speed_scale = 1.0
	_figure.rotation.y = lerp_angle(_figure.rotation.y, target, clampf(delta * 14.0, 0.0, 1.0))
	if _ghost_look:
		_figure.position.y = 0.16 + 0.05 * sin(Time.get_ticks_msec() * 0.0022 + color.h * 9.0)
	var b: float = 1.0 if busy else 0.0
	if _shown_busy != b:
		_shown_busy = move_toward(_shown_busy, b, delta * 4.0)
		for m in _materials:
			m.set_shader_parameter("busy", _shown_busy)

func _play(clip: String, blend: float) -> void:
	if _current == clip or _anim == null or not _anim_names.has(clip):
		return
	_current = clip
	_anim.play(_anim_names[clip], blend)

# -- look --------------------------------------------------------------------

func _apply_look() -> void:
	_ghost_look = not is_alive
	_materials = apply_materials(_figure, color, _ghost_look)
	for m in _materials:
		m.set_shader_parameter("fade", fade)
	if not _ghost_look:
		_figure.position.y = 0.0

# Assigns one shader material per mesh and returns them.
static func apply_materials(figure: Node3D, col: Color, ghost: bool) -> Array[ShaderMaterial]:
	var out: Array[ShaderMaterial] = []
	for n in figure.find_children("*", "MeshInstance3D", true, false):
		var mi := n as FigureMesh
		var m := ShaderMaterial.new()
		if ghost:
			m.shader = preload("res://shaders/ghost.gdshader")
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		else:
			m.shader = preload("res://shaders/character.gdshader")
			var src := mi.mesh.surface_get_material(0) as BaseMaterial3D
			if src != null:
				m.set_shader_parameter("albedo_tex", src.albedo_texture)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		m.set_shader_parameter("player_color", col)
		mi.wear(m)
		out.append(m)
	return out

func _build_disc() -> void:
	var disc := MeshInstance3D.new()
	disc.name = "Disc"
	var plane := PlaneMesh.new()
	plane.size = Vector2(1.36, 1.36) if is_self else Vector2(1.12, 1.12)
	disc.mesh = plane
	disc.position.y = 0.09
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_disc_mat = ShaderMaterial.new()
	_disc_mat.shader = preload("res://shaders/ring.gdshader")
	_disc_mat.set_shader_parameter("tint", color)
	_disc_mat.set_shader_parameter("style", 1 if is_self else 0)
	_disc_mat.set_shader_parameter("strength", 0.0)
	disc.material_override = _disc_mat
	add_child(disc)
