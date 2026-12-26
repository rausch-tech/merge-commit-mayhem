class_name WorldMaterials
extends RefCounted

# Creates the shader materials once per world and shares them. Everything that
# needs the vision mask registers here so the mask texture is set in one place.

var floor_shader: Shader = preload("res://shaders/floor.gdshader")
var wall: ShaderMaterial
var poster: ShaderMaterial
var prop: ShaderMaterial          # vertex coloured procedural props
var screen: ShaderMaterial
var glow: ShaderMaterial
var lava: ShaderMaterial
var lava_window: ShaderMaterial
var lettering: ShaderMaterial
var aisle: ShaderMaterial
var tex_cell: Texture2D
var tex_fbm: Texture2D

var _all: Array[ShaderMaterial] = []
var _textured: Dictionary = {}    # texture path -> ShaderMaterial
var _mask: Texture2D
var _occupancy: Texture2D
var _occupancy_size: Vector2 = Vector2.ONE

func _init() -> void:
	tex_cell = _noise(FastNoiseLite.TYPE_CELLULAR, 0.028, 7)
	tex_fbm = _noise(FastNoiseLite.TYPE_SIMPLEX_SMOOTH, 0.012, 3)
	wall = _make("res://shaders/wall.gdshader")
	poster = _make("res://shaders/wall.gdshader")
	poster.set_shader_parameter("emission_gain", 0.5)
	prop = _make("res://shaders/prop.gdshader")
	screen = _make("res://shaders/screen.gdshader")
	glow = _make("res://shaders/glow.gdshader")
	lava = _make("res://shaders/lava.gdshader")
	lava_window = _make("res://shaders/lava_window.gdshader")
	lettering = _make("res://shaders/sign.gdshader")
	aisle = _make("res://shaders/aisle.gdshader")

func floor_for(theme: RoomTheme) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = floor_shader
	m.set_shader_parameter("kind", theme.kind)
	m.set_shader_parameter("base_color", theme.base)
	m.set_shader_parameter("base2", theme.base2)
	m.set_shader_parameter("accent", theme.accent)
	m.set_shader_parameter("room_rect", Vector4(theme.rect.position.x, theme.rect.position.y, theme.rect.size.x, theme.rect.size.y))
	return _register(m)

# Furniture material for one of the KayKit palette textures.
func textured_prop(tex: Texture2D) -> ShaderMaterial:
	var key: String = tex.resource_path if tex != null else ""
	if _textured.has(key):
		return _textured[key]
	var m: ShaderMaterial = _make("res://shaders/prop.gdshader")
	m.set_shader_parameter("albedo_tex", tex)
	m.set_shader_parameter("emission_gain", 0.0)
	m.set_shader_parameter("saturation", 0.62)
	m.set_shader_parameter("value", 0.74)
	_textured[key] = m
	return m

func flood_material() -> ShaderMaterial:
	return _make("res://shaders/lava_flood.gdshader")

# Registers a material that was created elsewhere, so it receives the mask.
func adopt(m: ShaderMaterial) -> void:
	_register(m)

# Soft top view of all furniture: contact shade on floors, crust in the lava.
func set_occupancy(tex: Texture2D, size: Vector2) -> void:
	_occupancy = tex
	_occupancy_size = size
	for m in _all:
		_apply_occupancy(m)

func _apply_occupancy(m: ShaderMaterial) -> void:
	m.set_shader_parameter("tex_occ", _occupancy)
	m.set_shader_parameter("occ_size", _occupancy_size)

func set_mask(tex: Texture2D) -> void:
	_mask = tex
	for m in _all:
		m.set_shader_parameter("vis_mask", tex)

func _make(path: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(path)
	return _register(m)

func _register(m: ShaderMaterial) -> ShaderMaterial:
	m.set_shader_parameter("tex_cell", tex_cell)
	m.set_shader_parameter("tex_fbm", tex_fbm)
	if _mask != null:
		m.set_shader_parameter("vis_mask", _mask)
	if _occupancy != null:
		_apply_occupancy(m)
	_all.append(m)
	return m

func _noise(type: FastNoiseLite.NoiseType, frequency: float, noise_seed: int) -> Texture2D:
	var n := FastNoiseLite.new()
	n.noise_type = type
	n.seed = noise_seed
	n.frequency = frequency
	if type == FastNoiseLite.TYPE_CELLULAR:
		n.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
		n.cellular_jitter = 1.0
		n.fractal_type = FastNoiseLite.FRACTAL_NONE
	else:
		n.fractal_octaves = 4
	var img: Image = n.get_seamless_image(256, 256)
	img.convert(Image.FORMAT_L8)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
