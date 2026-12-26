class_name EmoteIcons
extends RefCounted

# Hand drawn emote icons. Each fits into a square of the given size around c.
# The HUD can reuse draw() for its emote wheel.

const INK: Color = Color("1b2030")

static func draw(ci: CanvasItem, id: String, c: Vector2, size: float) -> void:
	var s: float = size / 24.0
	match id:
		"thumbs_up":
			_thumb(ci, c, s, 1.0, Color("35c46b"))
		"thumbs_down":
			_thumb(ci, c, s, -1.0, Color("e5484d"))
		"sus":
			_eye(ci, c + Vector2(-5.2, 0) * s, s)
			_eye(ci, c + Vector2(5.2, 0) * s, s)
			ci.draw_line(c + Vector2(-10, -6.5) * s, c + Vector2(-1.5, -4.2) * s, INK, 2.0 * s, true)
			ci.draw_line(c + Vector2(10, -8.0) * s, c + Vector2(1.5, -7.2) * s, INK, 2.0 * s, true)
		"coffee":
			var cup := PackedVector2Array([c + Vector2(-7, -2) * s, c + Vector2(5, -2) * s, c + Vector2(4, 9) * s, c + Vector2(-6, 9) * s])
			ci.draw_arc(c + Vector2(5.5, 2.5) * s, 3.6 * s, -PI * 0.5, PI * 0.5, 10, Color("8a5a35"), 2.2 * s, true)
			ci.draw_colored_polygon(cup, Color("8a5a35"))
			ci.draw_rect(Rect2(c + Vector2(-7, -3.4) * s, Vector2(12, 2.6) * s), Color("3b2413"))
			for k in 3:
				var x: float = -4.5 + k * 3.6
				ci.draw_polyline(PackedVector2Array([c + Vector2(x, -5) * s, c + Vector2(x + 1.3, -7) * s, c + Vector2(x, -9) * s, c + Vector2(x + 1.3, -11) * s]), Color("9aa3b8"), 1.5 * s, true)
		"fire":
			ci.draw_colored_polygon(_flame(c, s, 1.0), Color("ff5a1e"))
			ci.draw_colored_polygon(_flame(c + Vector2(0, 3.2) * s, s, 0.62), Color("ffb02e"))
			ci.draw_colored_polygon(_flame(c + Vector2(0, 5.6) * s, s, 0.33), Color("fff0b0"))
		"help":
			for k in 8:
				var a: float = TAU * k / 8.0
				ci.draw_arc(c, 7.2 * s, a, a + TAU / 8.0 + 0.03, 6, Color("e5484d") if k % 2 == 0 else Color("f4f6fb"), 5.6 * s, true)
			ci.draw_arc(c, 10.1 * s, 0, TAU, 24, INK, 1.1 * s, true)
			ci.draw_arc(c, 4.3 * s, 0, TAU, 20, INK, 1.1 * s, true)

static func _thumb(ci: CanvasItem, c: Vector2, s: float, d: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for p in [Vector2(-3.5, 8), Vector2(-3.5, -1.5), Vector2(0.2, -9.5), Vector2(2.6, -10), Vector2(3.6, -7.6),
			Vector2(2.6, -2.6), Vector2(8.6, -2.6), Vector2(9.8, -0.8), Vector2(8.2, 7), Vector2(6.4, 8.4)]:
		pts.append(c + Vector2(p.x, p.y * d) * s)
	ci.draw_colored_polygon(pts, col)
	ci.draw_rect(Rect2(c + Vector2(-9.5, -1.5 if d > 0.0 else -8.0) * s, Vector2(4.6, 9.5) * s), INK)

static func _eye(ci: CanvasItem, c: Vector2, s: float) -> void:
	ci.draw_circle(c, 4.7 * s, INK)
	ci.draw_circle(c, 3.7 * s, Color.WHITE)
	ci.draw_circle(c + Vector2(1.6, 0.9) * s, 1.9 * s, INK)

static func _flame(c: Vector2, s: float, k: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for p in [Vector2(0.6, -11.5), Vector2(3.0, -6.8), Vector2(5.0, -7.6), Vector2(7.6, -1.6), Vector2(7.2, 4.4), Vector2(3.6, 8.8),
			Vector2(0, 9.6), Vector2(-4.0, 8.6), Vector2(-7.2, 4.6), Vector2(-7.4, -0.6), Vector2(-4.8, -4.2), Vector2(-3.8, -1.8), Vector2(-1.4, -5.6)]:
		pts.append(c + p * s * k)
	return pts
