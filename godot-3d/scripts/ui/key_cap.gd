class_name KeyCap
extends Control

# A keyboard key with its letter.

var _letter: String
var _side: float


func _init(letter: String, side: float = 28.0) -> void:
	_letter = letter
	_side = side
	custom_minimum_size = Vector2(maxf(side, 14.0 + letter.length() * side * 0.42), side)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_letter(letter: String) -> void:
	_letter = letter
	queue_redraw()


func _draw() -> void:
	paint(self, Rect2(Vector2.ZERO, size), _letter)


static func paint(canvas: CanvasItem, rect: Rect2, letter: String) -> void:
	canvas.draw_rect(rect, UiTheme.INK)
	var face: Rect2 = Rect2(rect.position + Vector2(2, 2), rect.size - Vector2(4, 6))
	canvas.draw_rect(Rect2(face.position, face.size + Vector2(0, 2.5)), UiTheme.MIST)
	canvas.draw_rect(face, UiTheme.SNOW)
	var points: int = int(rect.size.y * 0.58)
	var ascent: float = UiTheme.FONT_BOLD.get_ascent(points) - UiTheme.FONT_BOLD.get_descent(points)
	canvas.draw_string(
		UiTheme.FONT_BOLD, Vector2(face.position.x, face.position.y + (face.size.y + ascent) * 0.5), letter,
		HORIZONTAL_ALIGNMENT_CENTER, face.size.x, points, UiTheme.INK
	)
