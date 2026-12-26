class_name ActionButton
extends Control

# Round-the-clock game button: icon, key, caption, cooldown sweep. Works with
# the mouse, with one finger and with a second finger next to the joystick
# (see touch_controls.gd, which calls touch_press for extra fingers).

signal pressed
signal released

const TOUCH_GROUP: StringName = &"touch_target"

var icon_id: String = "":
	set(value):
		if icon_id != value:
			icon_id = value
			queue_redraw()
var caption: String = "":
	set(value):
		if caption != value:
			caption = value
			queue_redraw()
var key: String = "":
	set(value):
		if key != value:
			key = value
			queue_redraw()
var tone: Color = UiTheme.EMBER
var enabled: bool = true:
	set(value):
		if enabled != value:
			enabled = value
			queue_redraw()
# Dimmed but still clickable: the click explains what is missing.
var dimmed: bool = false:
	set(value):
		if dimmed != value:
			dimmed = value
			queue_redraw()

var _side: float
var _cooldown: float = 0.0
var _cooldown_total: float = 1.0
var _hover: bool = false
var _down: bool = false
var _progress: float = -1.0
var _pop: float = 0.0


func _init(icon_name: String, side: float, color: Color = UiTheme.EMBER) -> void:
	icon_id = icon_name
	tone = color
	set_side(side)
	focus_mode = Control.FOCUS_NONE
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	add_to_group(TOUCH_GROUP)
	mouse_entered.connect(_set_hover.bind(true))
	mouse_exited.connect(_set_hover.bind(false))
	visibility_changed.connect(_on_visibility_changed)


func set_side(side: float) -> void:
	_side = side
	custom_minimum_size = Vector2(side + 10.0, side + 20.0)
	queue_redraw()


func set_cooldown(remaining: float, total: float) -> void:
	_cooldown_total = maxf(total, remaining)
	if absf(remaining - _cooldown) > 0.04:
		_cooldown = remaining
		queue_redraw()


# Hold progress 0..1, -1 hides the ring.
func set_progress(value: float) -> void:
	if not is_equal_approx(value, _progress):
		_progress = value
		queue_redraw()


func touch_press(down: bool) -> void:
	_press(down)


func _gui_input(event: InputEvent) -> void:
	var click: InputEventMouseButton = event as InputEventMouseButton
	if click != null and click.button_index == MOUSE_BUTTON_LEFT:
		_press(click.pressed)
		accept_event()


func _press(down: bool) -> void:
	if down == _down:
		return
	_down = down
	queue_redraw()
	if down and enabled:
		pressed.emit()
	elif not down:
		released.emit()


func _set_hover(on: bool) -> void:
	_hover = on
	queue_redraw()


func _on_visibility_changed() -> void:
	if not is_visible_in_tree():
		if _down:
			_press(false)
		_pop = 0.0
	else:
		_pop = 1.0
		set_process(true)


func _process(delta: float) -> void:
	_pop = maxf(0.0, _pop - delta * 5.0)
	queue_redraw()
	if _pop <= 0.0:
		set_process(false)


func _draw() -> void:
	var grow: float = _pop * _side * 0.12
	var top: float = 3.0 if _down else 0.0
	# Long captions make the button wider, the plate stays in the middle.
	var left: float = (size.x - _side) * 0.5
	var box: Rect2 = Rect2(left, 2.0 + top, _side, _side).grow(grow)
	var ready_now: bool = enabled and not dimmed and _cooldown <= 0.0
	_plate(Rect2(left, 6.0, _side, _side), UiTheme.INK, _side * 0.17)
	_plate(box, UiTheme.INK, _side * 0.17)
	var face: Color = tone if ready_now else UiTheme.NIGHT
	if _hover and enabled:
		face = face.lightened(0.18)
	_plate(box.grow(-3.0), face, _side * 0.15)
	_plate(box.grow(-6.5), Color(UiTheme.NIGHT, 0.86) if ready_now else Color(UiTheme.INK, 0.55), _side * 0.12)
	var picture: Texture2D = UiKit.icon_texture(icon_id)
	if picture != null:
		var shade: Color = Color.WHITE if ready_now else Color(0.62, 0.58, 0.74, 0.85)
		draw_texture_rect(picture, box.grow(-_side * 0.13), false, shade)
	if _cooldown > 0.05:
		_sweep(box.grow(-6.0), _cooldown / _cooldown_total, Color(UiTheme.INK, 0.78))
		_centered(str(ceili(_cooldown)), box.get_center() + Vector2(0, _side * 0.13), int(_side * 0.36), UiTheme.SNOW)
	if _progress >= 0.0:
		_ring(box, _progress)
	if key != "":
		var cap: float = maxf(20.0, _side * 0.32)
		KeyCap.paint(self, Rect2(box.position - Vector2(5, 3), Vector2(cap, cap)), key)
	if caption != "":
		_centered(caption, Vector2(size.x * 0.5, _side + 18.0), UiTheme.SMALL, UiTheme.SNOW if enabled and not dimmed else UiTheme.MIST)


func caption_width() -> float:
	return UiTheme.FONT_BOLD.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, UiTheme.SMALL).x


func _centered(text: String, at: Vector2, points: int, color: Color) -> void:
	var width: float = 130.0
	var start: Vector2 = at - Vector2(width * 0.5, 0)
	draw_string_outline(UiTheme.FONT_BOLD, start, text, HORIZONTAL_ALIGNMENT_CENTER, width, points, 6, UiTheme.INK)
	draw_string(UiTheme.FONT_BOLD, start, text, HORIZONTAL_ALIGNMENT_CENTER, width, points, color)


func _plate(rect: Rect2, color: Color, cut: float) -> void:
	var a: Vector2 = rect.position
	var b: Vector2 = rect.end
	draw_colored_polygon(PackedVector2Array([
		Vector2(a.x + cut, a.y), Vector2(b.x - cut, a.y), Vector2(b.x, a.y + cut), Vector2(b.x, b.y - cut),
		Vector2(b.x - cut, b.y), Vector2(a.x + cut, b.y), Vector2(a.x, b.y - cut), Vector2(a.x, a.y + cut),
	]), color)


# Clock-hand shade over the remaining share, clipped to the square plate.
func _sweep(rect: Rect2, share: float, color: Color) -> void:
	var center: Vector2 = rect.get_center()
	var half: float = rect.size.x * 0.5
	var from: float = TAU * (1.0 - clampf(share, 0.0, 1.0))
	if share >= 0.995:
		draw_rect(rect, color)
		return
	var points: PackedVector2Array = [center]
	var steps: int = 28
	for i: int in steps + 1:
		var angle: float = lerpf(from, TAU, float(i) / steps) - PI * 0.5
		var dir: Vector2 = Vector2(cos(angle), sin(angle))
		points.append(center + dir * half / maxf(absf(dir.x), absf(dir.y)))
	if points.size() > 3 and share > 0.01:
		draw_colored_polygon(points, color)


func _ring(rect: Rect2, share: float) -> void:
	var c: Vector2 = rect.get_center()
	draw_arc(c, _side * 0.42, 0, TAU, 40, Color(UiTheme.INK, 0.85), 9.0)
	draw_arc(c, _side * 0.42, -PI * 0.5, -PI * 0.5 + TAU * clampf(share, 0.0, 1.0), 40, UiTheme.SHIP, 5.0)
