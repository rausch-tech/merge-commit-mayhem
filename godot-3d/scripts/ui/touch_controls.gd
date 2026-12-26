class_name TouchControls
extends Control

# Virtual joystick for the left thumb. It presses W, A, S and D, so the rest
# of the client needs no idea that a phone is holding it. Extra fingers are
# passed on to ActionButtons, because Godot emulates the mouse for one only.

const RADIUS: float = 74.0
const DEAD_ZONE: float = 0.28
const KEYS: Array[Key] = [KEY_W, KEY_S, KEY_A, KEY_D]

var _finger: int = -1
var _origin: Vector2 = Vector2.ZERO
var _knob: Vector2 = Vector2.ZERO
var _held: Dictionary = {}
var _mouse_finger: int = -1
var _touched: Dictionary = {}


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


static func press_key(key: Key, down: bool) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = down
	Input.parse_input_event(event)


func _rest() -> Vector2:
	return Vector2(36.0 + RADIUS, size.y - 34.0 - RADIUS)


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	var touch: InputEventScreenTouch = event as InputEventScreenTouch
	if touch != null:
		_on_touch(touch)
		return
	var drag: InputEventScreenDrag = event as InputEventScreenDrag
	if drag != null and drag.index == _finger:
		_steer(_local(drag.position))


func _on_touch(touch: InputEventScreenTouch) -> void:
	var at: Vector2 = _local(touch.position)
	if touch.pressed:
		if _mouse_finger < 0:
			_mouse_finger = touch.index
		if _finger < 0 and _in_zone(at):
			_finger = touch.index
			_origin = at if at.distance_to(_rest()) > RADIUS else _rest()
			_steer(at)
		elif touch.index != _mouse_finger:
			var hit: ActionButton = _button_at(at)
			if hit != null:
				_touched[touch.index] = hit
				hit.touch_press(true)
		return
	if touch.index == _mouse_finger:
		_mouse_finger = -1
	if _touched.has(touch.index):
		var button: ActionButton = _touched[touch.index]
		if is_instance_valid(button):
			button.touch_press(false)
		_touched.erase(touch.index)
	if touch.index == _finger:
		release()


func release() -> void:
	_finger = -1
	_knob = Vector2.ZERO
	_apply(Vector2.ZERO)
	queue_redraw()


func _local(at: Vector2) -> Vector2:
	return get_global_transform_with_canvas().affine_inverse() * at


func _in_zone(at: Vector2) -> bool:
	return at.x < size.x * 0.42 and at.y > size.y * 0.42 and _button_at(at) == null


func _button_at(at: Vector2) -> ActionButton:
	for node: Node in get_tree().get_nodes_in_group(ActionButton.TOUCH_GROUP):
		var button: ActionButton = node as ActionButton
		if button.is_visible_in_tree() and button.get_global_rect().has_point(at):
			return button
	return null


func _steer(at: Vector2) -> void:
	_knob = (at - _origin).limit_length(RADIUS)
	_apply(_knob / RADIUS)
	queue_redraw()


func _apply(direction: Vector2) -> void:
	var active: bool = direction.length() > DEAD_ZONE
	var way: Vector2 = direction.normalized() if active else Vector2.ZERO
	var wanted: Array[bool] = [way.y < -0.38, way.y > 0.38, way.x < -0.38, way.x > 0.38]
	for i: int in KEYS.size():
		if bool(_held.get(i, false)) != wanted[i]:
			_held[i] = wanted[i]
			press_key(KEYS[i], wanted[i])


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and _finger >= 0 and not is_visible_in_tree():
		release()


func _draw() -> void:
	var center: Vector2 = _origin if _finger >= 0 else _rest()
	var alpha: float = 0.75 if _finger >= 0 else 0.42
	draw_circle(center, RADIUS, Color(UiTheme.INK, alpha * 0.7))
	draw_arc(center, RADIUS, 0, TAU, 48, Color(UiTheme.SNOW, alpha), 3.0, true)
	for i: int in 4:
		var way: Vector2 = Vector2.RIGHT.rotated(i * PI * 0.5)
		var tip: Vector2 = center + way * (RADIUS - 10.0)
		var wing: Vector2 = way.orthogonal() * 8.0
		draw_colored_polygon(PackedVector2Array([tip, tip - way * 11.0 + wing, tip - way * 11.0 - wing]), Color(UiTheme.SNOW, alpha))
	draw_circle(center + _knob, 31.0, UiTheme.INK)
	draw_circle(center + _knob, 27.0, Color(UiTheme.EMBER, 0.55 + alpha * 0.5))
