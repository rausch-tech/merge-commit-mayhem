class_name Atmosphere
extends Node3D

# Sky-less night: environment, key light, warm lava bounce, room lamps and the
# mood (lights out, meltdown, comms down) shared with every shader via g_mood.

const LAMP_HEIGHT: float = 2.3
const AMBIENT_COLOR: Color = Color("8f96b4")
const FLOOD_LAMP: Color = Color("ffe2c8")

var lights_out: bool = false
var meltdown: bool = false
var comms_down: bool = false
# room id -> true: the lamps of a flooded room show furniture and walls.
var flooded: Dictionary = {}

var _env: Environment
var _key: DirectionalLight3D
var _bounce: DirectionalLight3D
var _lamps: Array[OmniLight3D] = []
var _lamp_energy: PackedFloat32Array = PackedFloat32Array()
var _lamp_flicker: PackedFloat32Array = PackedFloat32Array()
var _lamp_color: PackedColorArray = PackedColorArray()
var _lamp_room: PackedStringArray = PackedStringArray()
var _lamp_flood: PackedFloat32Array = PackedFloat32Array()
var _mood: Vector4 = Vector4.ZERO
var _t: float = 0.0
var _settled: bool = false

func build(themes: Array[RoomTheme]) -> void:
	name = "Environment"
	var lights: Dictionary = light_stage(self)
	_env = lights.env
	_key = lights.key
	_bounce = lights.bounce
	for t in themes:
		_place_lamps(t)
	apply_quality(Quality.level())

# Environment and directional lights. The shader warm-up stands in the same
# light: every light and shadow setting is a shader variant of its own.
static func light_stage(parent: Node3D) -> Dictionary:
	var node := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.035, 0.014, 0.022)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = AMBIENT_COLOR
	env.ambient_light_energy = 0.42
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.12
	env.tonemap_white = 1.6
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_strength = 1.0
	env.glow_bloom = 0.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.glow_hdr_threshold = 0.78
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.06
	env.adjustment_saturation = 1.12
	node.environment = env
	parent.add_child(node)

	var key := DirectionalLight3D.new()
	key.name = "Key"
	key.light_color = Color("d3dbf5")
	key.light_energy = 0.95
	key.shadow_enabled = true
	key.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	key.directional_shadow_max_distance = 34.0
	key.directional_shadow_fade_start = 0.9
	key.shadow_blur = 1.6
	key.shadow_opacity = 0.82
	key.shadow_bias = 0.04
	key.shadow_normal_bias = 1.2
	parent.add_child(key)
	key.look_at_from_position(Vector3.ZERO, Vector3(0.62, -1.25, 0.55))

	var bounce := DirectionalLight3D.new()
	bounce.name = "LavaBounce"
	bounce.light_color = Color("ff7a2e")
	bounce.light_energy = 0.34
	bounce.light_specular = 0.3
	bounce.shadow_enabled = false
	parent.add_child(bounce)
	bounce.look_at_from_position(Vector3.ZERO, Vector3(-0.25, 0.62, -0.75))
	return {"env": env, "key": key, "bounce": bounce}

func _place_lamps(t: RoomTheme) -> void:
	var data: bool = t.kind == RoomTheme.DATA
	var nx: int = clampi(roundi(t.rect.size.x / 7.5), 1, 5)
	var nz: int = clampi(roundi(t.rect.size.y / 7.5), 1, 2)
	while nx * nz > 5:
		nx -= 1
	for ix in nx:
		for iz in nz:
			var lamp := OmniLight3D.new()
			lamp.position = Vector3(
				t.rect.position.x + t.rect.size.x * (ix + 0.5) / nx,
				LAMP_HEIGHT,
				t.rect.position.y + t.rect.size.y * (iz + 0.5) / nz)
			lamp.omni_range = 7.5 if data else 6.4
			lamp.omni_attenuation = 1.1 if data else 1.35
			lamp.light_color = t.lamp.lerp(t.accent, 0.12)
			var e: float = 1.25 if data else 1.55
			if t.kind == RoomTheme.LEGACY:
				e = 1.25
			lamp.light_energy = e
			lamp.light_specular = 0.15
			lamp.shadow_enabled = false
			add_child(lamp)
			_lamps.append(lamp)
			_lamp_energy.append(e)
			_lamp_color.append(lamp.light_color)
			_lamp_room.append(t.id)
			_lamp_flood.append(0.0)
			_lamp_flicker.append(1.0 if t.kind == RoomTheme.LEGACY and (ix + iz) % 2 == 0 else 0.0)

func lamp_positions() -> PackedVector3Array:
	var out := PackedVector3Array()
	for l in _lamps:
		out.append(l.position)
	return out

func lamp_color(i: int) -> Color:
	return _lamps[i].light_color

func apply_quality(level: int) -> void:
	RenderingServer.directional_shadow_atlas_set_size(2048 if level >= Quality.MEDIUM else 1024, true)

func _process(delta: float) -> void:
	_t += delta
	var k: float = 1.0 if not _settled else clampf(delta * 4.5, 0.0, 1.0)
	_settled = true
	_mood.x = lerpf(_mood.x, 1.0 if lights_out else 0.0, k)
	_mood.y = lerpf(_mood.y, 1.0 if meltdown else 0.0, k)
	_mood.z = lerpf(_mood.z, 1.0 if comms_down else 0.0, k)
	var pulse: float = 0.5 + 0.5 * sin(_t * TAU * 0.75)
	_mood.w = pulse
	RenderingServer.global_shader_parameter_set("g_mood", _mood)
	var alarm: float = maxf(_mood.y, _mood.x * 0.65)
	_key.light_energy = lerpf(0.80, 0.22, _mood.x) * lerpf(1.0, 0.62, _mood.y)
	_key.light_color = Color("d3dbf5").lerp(Color("ff6a4a"), alarm * (0.35 + 0.35 * pulse))
	_env.ambient_light_energy = lerpf(0.42, 0.40, _mood.x)
	_env.ambient_light_color = AMBIENT_COLOR.lerp(Color("ff4a30"), alarm * (0.30 + 0.30 * pulse))
	_bounce.light_energy = lerpf(0.34, 0.20, _mood.x) + _mood.y * (0.35 + 0.35 * pulse)
	for i in _lamps.size():
		var e: float = _lamp_energy[i]
		if _lamp_flicker[i] > 0.0:
			var f: float = sin(_t * 13.0) * sin(_t * 7.3 + 2.0) * sin(_t * 2.1)
			e *= 0.35 if f > 0.42 else 1.0
		e *= lerpf(1.0, 0.04, _mood.x) * lerpf(1.0, 0.45 + 0.35 * pulse, _mood.y)
		var wet: float = 1.0 if meltdown and flooded.has(_lamp_room[i]) else 0.0
		if _lamp_flood[i] != wet:
			_lamp_flood[i] = move_toward(_lamp_flood[i], wet, delta * 0.8)
			_lamps[i].light_color = _lamp_color[i].lerp(FLOOD_LAMP, _lamp_flood[i])
		_lamps[i].light_energy = lerpf(e, 1.7, _lamp_flood[i])
