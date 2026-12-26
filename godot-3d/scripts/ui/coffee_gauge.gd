class_name CoffeeGauge
extends Control

# The viewer's own coffee as a filling mug. Below the penalty threshold the
# mug shakes and the number turns lava orange.

const LOW: float = 0.15

var _ratio: float = 1.0
var _shown: float = 1.0
var _value: int = 100
var _clock: float = 0.0


func _init(side: float = 62.0) -> void:
	custom_minimum_size = Vector2(side, side)
	mouse_filter = Control.MOUSE_FILTER_PASS
	tooltip_text = "Dein Kaffee. Leer heißt langsam. Nachschub gibt es an der Kaffeemaschine."


func set_energy(value: float, maximum: float) -> void:
	_ratio = clampf(value / maxf(1.0, maximum), 0.0, 1.0)
	_value = roundi(value)


func _process(delta: float) -> void:
	_clock += delta
	_shown = lerpf(_shown, _ratio, minf(1.0, delta * 6.0))
	queue_redraw()


func _draw() -> void:
	var s: float = size.y
	var low: bool = _ratio < LOW
	var shake: float = sin(_clock * 34.0) * 1.6 if low else 0.0
	var mug: Rect2 = Rect2(s * 0.06 + shake, s * 0.2, s * 0.62, s * 0.74)
	draw_arc(Vector2(mug.end.x + s * 0.03, mug.position.y + mug.size.y * 0.45), s * 0.17, -PI * 0.55, PI * 0.55, 16, UiTheme.INK, s * 0.17)
	draw_arc(Vector2(mug.end.x + s * 0.03, mug.position.y + mug.size.y * 0.45), s * 0.17, -PI * 0.5, PI * 0.5, 16, UiTheme.SNOW, s * 0.075)
	draw_rect(mug.grow(s * 0.05), UiTheme.INK)
	draw_rect(mug, UiTheme.SNOW)
	var inner: Rect2 = mug.grow(-s * 0.055)
	draw_rect(inner, Color("2a1c14"))
	var level: float = inner.size.y * _shown
	var brew: Color = UiTheme.LAVA if low else Color("b5651d")
	var surface: float = inner.end.y - level
	draw_rect(Rect2(inner.position.x, surface, inner.size.x, level), brew)
	if level > 4.0:
		draw_rect(Rect2(inner.position.x, surface, inner.size.x, 3.0), Color("ffd9a0"))
	if _ratio > 0.75:
		for i: int in 2:
			var x: float = mug.position.x + mug.size.x * (0.32 + 0.36 * i)
			var sway: float = sin(_clock * 2.4 + i * 2.0) * s * 0.035
			draw_line(Vector2(x, s * 0.13), Vector2(x + sway, s * 0.01), Color(UiTheme.SNOW, 0.75), 2.5, true)
	var points: int = int(s * 0.32)
	var at: Vector2 = Vector2(mug.position.x, mug.position.y + mug.size.y * 0.66)
	draw_string_outline(UiTheme.FONT_BOLD, at, str(_value), HORIZONTAL_ALIGNMENT_CENTER, mug.size.x, points, 6, UiTheme.INK)
	draw_string(UiTheme.FONT_BOLD, at, str(_value), HORIZONTAL_ALIGNMENT_CENTER, mug.size.x, points, UiTheme.SNOW)
