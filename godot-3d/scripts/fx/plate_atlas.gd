class_name PlateAtlas
extends RefCounted

# The shapes of the name plates in one texture. Drawn as circles, boxes and
# polygons every dot was a draw call of its own, about fifty in a busy room.
# Pieces of the same texture go to the graphics card together.

const CELL: int = 64
const _AA: float = 1.2 / CELL      # soft edge, in cells

enum { DISC, RING_THIN, RING_BOLD, BOT, FLAME }

static var _texture: ImageTexture


static func texture() -> Texture2D:
	if _texture == null:
		_texture = ImageTexture.create_from_image(_paint())
	return _texture


static func piece(ci: CanvasItem, cell: int, rect: Rect2, tint: Color) -> void:
	ci.draw_texture_rect_region(texture(), rect, Rect2(cell * CELL, 0, CELL, CELL), tint)


# A disc or ring pulled to the width of the rect, round at both ends.
static func pill(ci: CanvasItem, cell: int, rect: Rect2, tint: Color) -> void:
	var r: float = rect.size.y * 0.5
	var x: float = cell * CELL
	var half: float = CELL * 0.5
	var tex: Texture2D = texture()
	ci.draw_texture_rect_region(tex, Rect2(rect.position, Vector2(r, rect.size.y)), Rect2(x, 0, half, CELL), tint)
	ci.draw_texture_rect_region(
		tex, Rect2(rect.position.x + r, rect.position.y, rect.size.x - 2.0 * r, rect.size.y), Rect2(x + half - 0.5, 0, 1, CELL), tint)
	ci.draw_texture_rect_region(tex, Rect2(rect.end.x - r, rect.position.y, r, rect.size.y), Rect2(x + half, 0, half, CELL), tint)


static func _paint() -> Image:
	var img := Image.create_empty(CELL * 5, CELL, false, Image.FORMAT_RGBA8)
	for y in CELL:
		for x in CELL:
			var p := Vector2(x + 0.5, y + 0.5) / CELL - Vector2(0.5, 0.5)
			var edge: float = 0.5 - p.length()
			img.set_pixel(DISC * CELL + x, y, Color(1, 1, 1, _cover(edge)))
			img.set_pixel(RING_THIN * CELL + x, y, Color(1, 1, 1, minf(_cover(edge), _cover(1.0 / 21.0 - edge))))
			img.set_pixel(RING_BOLD * CELL + x, y, Color(1, 1, 1, minf(_cover(edge), _cover(2.0 / 21.0 - edge))))
			img.set_pixel(BOT * CELL + x, y, _bot(p * 14.0))
			img.set_pixel(FLAME * CELL + x, y, _flame(p * 16.0))
	img.generate_mipmaps()
	return img


static func _cover(inside: float) -> float:
	return clampf(inside / _AA + 0.5, 0.0, 1.0)


# Robot head with antenna, 14 units wide. White takes the colour of the player.
static func _bot(p: Vector2) -> Color:
	var unit: float = 1.0 / 14.0
	var q: Vector2 = (p - Vector2(0, 1.5)).abs() - Vector2(5.5, 4.5) + Vector2(2.5, 2.5)
	var head: float = 2.5 - q.max(Vector2.ZERO).length() - minf(maxf(q.x, q.y), 0.0)
	var antenna: float = minf(0.75 - absf(p.x), 5.5 - absf(p.y + 1.0))
	var eye: float = 1.4 - Vector2(absf(p.x) - 2.4, p.y - 1.3).length()
	return Color(1, 1, 1, _cover(maxf(head, antenna) * unit)).lerp(Color(0.03, 0.04, 0.07, 1.0), _cover(eye * unit))


# Marks the other chaos agents, 16 units wide.
static func _flame(p: Vector2) -> Color:
	const SHAPE: Array[Vector2] = [
		Vector2(0.5, -7.5), Vector2(4.8, -0.5), Vector2(4.4, 4.2), Vector2(0, 6.8), Vector2(-4.4, 4.2), Vector2(-4.6, -1.0), Vector2(-2.0, -2.2)]
	var away: float = INF
	for i in SHAPE.size():
		away = minf(away, p.distance_to(Geometry2D.get_closest_point_to_segment(p, SHAPE[i], SHAPE[(i + 1) % SHAPE.size()])))
	var inside: float = away if Geometry2D.is_point_in_polygon(p, PackedVector2Array(SHAPE)) else -away
	var core: float = 2.3 - p.distance_to(Vector2(0, 3.0))
	var tone: Color = NamePlates.MATE.lerp(Color(1.0, 0.86, 0.42), _cover(core / 16.0))
	return Color(tone, _cover(inside / 16.0))
