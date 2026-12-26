class_name LavaBackdrop
extends Control

# Animated menu background: the office block, still lit, hanging over the lava.

const SHADER: Shader = preload("res://assets/ui/lava_backdrop.gdshader")
const HORIZON: float = 0.68

# Where the office floats, as a fraction of the width.
var office_x: float = 0.72
var _material: ShaderMaterial
var _office: Control
var _time: float = 0.0
var _windows_tick: int = -1


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	var sky: ColorRect = ColorRect.new()
	sky.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sky.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	_material.set_shader_parameter("horizon", HORIZON)
	sky.material = _material
	add_child(sky)
	_office = Control.new()
	_office.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_office.draw.connect(_draw_office)
	add_child(_office)
	add_child(_make_embers())
	resized.connect(_on_resized)
	_on_resized()


func _on_resized() -> void:
	_material.set_shader_parameter("rect_size", size)
	_office.queue_redraw()


func _process(delta: float) -> void:
	_time += delta
	var unit: float = _unit()
	_office.position = Vector2(size.x * office_x, size.y * HORIZON - 34.0 * unit + sin(_time * 0.9) * 5.0 * unit)
	_office.rotation = sin(_time * 0.55) * 0.012
	var tick: int = int(_time * 2.5)
	if tick != _windows_tick:
		_windows_tick = tick
		_office.queue_redraw()


func _unit() -> float:
	return clampf(minf(size.y / 720.0, size.x / 1100.0), 0.45, 1.6)


func _draw_office() -> void:
	var u: float = _unit()
	var ink: Color = UiTheme.INK
	# Rock the building was torn out with, lit from below.
	var rock: PackedVector2Array = _scaled([-250, 0, 262, 0, 236, 34, 176, 44, 150, 84, 92, 78, 58, 126, 8, 104, -40, 138, -86, 90, -140, 96, -170, 50, -226, 40], u)
	_office.draw_colored_polygon(rock, Color("3b1c33"))
	_office.draw_colored_polygon(_scaled([-164, 56, -140, 92, -86, 88, -40, 132, 8, 100, 58, 122, 92, 76, 146, 82, 110, 60, 60, 90, 6, 74, -40, 100, -90, 62], u), Color("b8361f"))
	_outline(rock, u)
	# Three floors with a server tower on the right.
	_block(Rect2(-230, -92, 440, 92), Color("352a63"), u)
	_block(Rect2(-196, -176, 330, 84), Color("3f3375"), u)
	_block(Rect2(-150, -254, 210, 78), Color("352a63"), u)
	_block(Rect2(150, -206, 78, 114), Color("2a2150"), u)
	for floor_index: int in 3:
		var rect: Rect2 = [Rect2(-214, -76, 360, 50), Rect2(-180, -160, 300, 46), Rect2(-134, -238, 180, 42)][floor_index]
		_windows(rect, floor_index, u)
	for i: int in 5:
		var on: bool = (_windows_tick + i * 3) % 7 != 0
		var led: Color = (UiTheme.SHIP if i % 2 == 0 else UiTheme.SKY) if on else UiTheme.LAVA
		_office.draw_rect(_rect(162, -194 + i * 19, 54, 11, u), ink)
		_office.draw_rect(_rect(167, -191 + i * 19, 22, 5, u), led)
	# Release banner on the roof and the antenna with its warning light.
	_office.draw_line(Vector2(-118, -254) * u, Vector2(-118, -322) * u, ink, 6.0 * u)
	var blink: Color = UiTheme.LAVA if _windows_tick % 4 < 2 else Color("5a1d24")
	_office.draw_circle(Vector2(-118, -326) * u, 9.0 * u, ink)
	_office.draw_circle(Vector2(-118, -326) * u, 6.0 * u, blink)
	_office.draw_rect(_rect(-84, -302, 134, 34, u), ink)
	_office.draw_rect(_rect(-80, -298, 126, 26, u), UiTheme.PAPER)
	_office.draw_string(UiTheme.FONT_DISPLAY, Vector2(-73, -278) * u, "v2.0 live?", HORIZONTAL_ALIGNMENT_CENTER, 112.0 * u, int(19.0 * u), UiTheme.PAPER_INK)
	for x: float in [-60.0, 26.0]:
		_office.draw_line(Vector2(x, -270) * u, Vector2(x, -252) * u, ink, 5.0 * u)


func _windows(area: Rect2, seed_value: int, u: float) -> void:
	var count: int = int(area.size.x / 40.0)
	for i: int in count:
		var n: int = (i * 7 + seed_value * 5) % 11
		var lit: bool = n % 4 != 1
		if n == 6:
			lit = _windows_tick % 5 < 3
		var color: Color = Color("ffd98a") if lit else Color("1d1640")
		if n == 8:
			color = Color("7fd0ff")
		var r: Rect2 = _rect(area.position.x + i * 40.0, area.position.y, 30, area.size.y, u)
		_office.draw_rect(r.grow(3.0 * u), UiTheme.INK)
		_office.draw_rect(r, color)
		if lit and n % 3 == 0:
			var head: Vector2 = r.position + Vector2(r.size.x * 0.5, r.size.y * 0.52)
			_office.draw_circle(head, 5.5 * u, Color("2a1a45"))
			_office.draw_rect(Rect2(head + Vector2(-8, 5) * u, Vector2(16, r.size.y * 0.48 / u - 5.0) * u), Color("2a1a45"))


func _block(r: Rect2, color: Color, u: float) -> void:
	_office.draw_rect(_rect(r.position.x - 4, r.position.y - 4, r.size.x + 8, r.size.y + 8, u), UiTheme.INK)
	_office.draw_rect(_rect(r.position.x, r.position.y, r.size.x, r.size.y, u), color)
	_office.draw_rect(_rect(r.position.x, r.position.y + r.size.y - 9, r.size.x, 9, u), Color(UiTheme.LAVA, 0.45))


func _rect(x: float, y: float, w: float, h: float, u: float) -> Rect2:
	return Rect2(x * u, y * u, w * u, h * u)


func _scaled(flat: Array, u: float) -> PackedVector2Array:
	var points: PackedVector2Array = []
	for i: int in range(0, flat.size(), 2):
		points.append(Vector2(flat[i], flat[i + 1]) * u)
	return points


func _outline(points: PackedVector2Array, u: float) -> void:
	var closed: PackedVector2Array = points.duplicate()
	closed.append(points[0])
	_office.draw_polyline(closed, UiTheme.INK, 5.0 * u, true)


func _make_embers() -> CPUParticles2D:
	var p: CPUParticles2D = CPUParticles2D.new()
	p.amount = 46
	p.lifetime = 7.0
	p.preprocess = 7.0
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.emission_rect_extents = Vector2(1100, 60)
	p.position = Vector2(700, 820)
	p.direction = Vector2(0.2, -1)
	p.spread = 24.0
	p.gravity = Vector2(6, -14)
	p.initial_velocity_min = 40.0
	p.initial_velocity_max = 110.0
	p.scale_amount_min = 1.5
	p.scale_amount_max = 4.5
	var ramp: Gradient = Gradient.new()
	ramp.set_color(0, Color(1.0, 0.85, 0.4, 0.95))
	ramp.set_color(1, Color(1.0, 0.25, 0.1, 0.0))
	p.color_ramp = ramp
	resized.connect(func() -> void: p.position = Vector2(size.x * 0.5, size.y + 40.0))
	return p
