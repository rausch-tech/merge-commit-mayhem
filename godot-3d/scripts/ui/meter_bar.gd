class_name MeterBar
extends Control

# Segmented 0..100 bar. Losses leave a short glowing trail so the eye catches
# them without reading the number.

var fill: Color = UiTheme.SHIP
var segments: int = 10

var _target: float = 0.0
var _shown: float = 0.0
var _trail: float = 0.0


func _init(color: Color = UiTheme.SHIP, parts: int = 10, dims: Vector2 = Vector2(170, 14)) -> void:
	fill = color
	segments = parts
	custom_minimum_size = dims
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_value(percent: float, instant: bool = false) -> void:
	var next: float = clampf(percent / 100.0, 0.0, 1.0)
	if instant:
		_shown = next
		_trail = next
	if not is_equal_approx(next, _target) or instant:
		_target = next
		set_process(true)
		queue_redraw()


func _process(delta: float) -> void:
	_shown = move_toward(_shown, _target, delta * 0.9)
	_trail = maxf(_shown, move_toward(_trail, _shown, delta * 0.28))
	queue_redraw()
	if is_equal_approx(_shown, _target) and is_equal_approx(_trail, _shown):
		set_process(false)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), UiTheme.INK)
	var inner: Rect2 = Rect2(Vector2(2, 2), size - Vector2(4, 4))
	draw_rect(inner, Color(UiTheme.SHELF, 0.9))
	if _trail > _shown:
		draw_rect(Rect2(inner.position, Vector2(inner.size.x * _trail, inner.size.y)), UiTheme.LAVA)
	var done: Rect2 = Rect2(inner.position, Vector2(inner.size.x * _shown, inner.size.y))
	draw_rect(done, fill)
	draw_rect(Rect2(done.position, Vector2(done.size.x, inner.size.y * 0.35)), Color(1, 1, 1, 0.25))
	for i: int in range(1, segments):
		var x: float = inner.position.x + inner.size.x * float(i) / float(segments)
		draw_rect(Rect2(x - 1.0, 0, 2.0, size.y), UiTheme.INK)
