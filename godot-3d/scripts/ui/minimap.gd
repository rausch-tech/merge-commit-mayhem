class_name Minimap
extends Control

# Room sketch of the map. Shows the viewer, open tasks, repair spots and lava,
# but never another player: who is where has to stay a question.

signal room_changed(title: String)

const PULSE_SPEED: float = 4.0
# Rooms people look for carry a short name. The map says where meetings are.
const SHORT_NAMES: Dictionary = {
	"kitchen": "Kaffee",
	"break_room": "Kaffee",
	"server_room": "Server",
	"server_hall_a": "Server",
	"server_hall_b": "Server",
}
# From this width on every room carries its full name instead.
const NAMES_FROM_WIDTH: float = 300.0

var max_size: Vector2 = Vector2(196, 132)

var _map_size: Vector2 = Vector2(4800, 3200)
var _rooms: Array = []
var _war_room: String = ""
var _doors: Array[Rect2] = []
var _position: Vector2 = Vector2(-1, -1)
var _own_tasks: Array[Vector2] = []
var _other_tasks: Array[Vector2] = []
var _repairs: Array[Vector2] = []
var _flooded: Dictionary = {}
var _hotfixes: Array = []
var _clock: float = 0.0
var _room_title: String = ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR


func set_map_data(map_data: Dictionary) -> void:
	var dims: Dictionary = map_data.get("size", {})
	_map_size = Vector2(float(dims.get("width", 4800)), float(dims.get("height", 3200)))
	_rooms = map_data.get("rooms", [])
	_war_room = str(map_data.get("warRoomId", ""))
	_doors = _door_rects(map_data.get("doors", []))
	fit(max_size)


func fit(limit: Vector2) -> void:
	max_size = limit
	custom_minimum_size = _map_size * minf(limit.x / _map_size.x, limit.y / _map_size.y)
	size = custom_minimum_size
	queue_redraw()


func set_local_position(x_px: float, y_px: float) -> void:
	_position = Vector2(x_px, y_px)
	var title: String = room_title_at(_position)
	if title != _room_title:
		_room_title = title
		room_changed.emit(title)


func set_tasks(own: Array[Vector2], others: Array[Vector2]) -> void:
	_own_tasks = own
	_other_tasks = others


func set_repairs(points: Array[Vector2]) -> void:
	_repairs = points


func set_meltdown(meltdown: Dictionary) -> void:
	_flooded.clear()
	for room_id: Variant in meltdown.get("floodedRooms", []):
		_flooded[str(room_id)] = true
	_hotfixes = meltdown.get("points", [])


func room_title_at(point: Vector2) -> String:
	for room: Dictionary in _rooms:
		if _room_rect(room).has_point(point):
			return str(room.get("title", room.get("id", "")))
	return ""


func room_title(room_id: String) -> String:
	for room: Dictionary in _rooms:
		if str(room.get("id", "")) == room_id:
			return str(room.get("title", room_id))
	return room_id.replace("_", " ").capitalize()


func _process(delta: float) -> void:
	if is_visible_in_tree():
		_clock += delta
		queue_redraw()


func _room_rect(room: Dictionary) -> Rect2:
	return Rect2(
		float(room.get("x", 0)), float(room.get("y", 0)), float(room.get("width", 0)), float(room.get("height", 0))
	)


func _draw() -> void:
	var k: float = size.x / _map_size.x
	var pulse: float = 0.5 + 0.5 * sin(_clock * PULSE_SPEED)
	draw_rect(Rect2(Vector2.ZERO, size).grow(2.0), UiTheme.INK)
	for room: Dictionary in _rooms:
		var rect: Rect2 = _room_rect(room)
		var area: Rect2 = Rect2(rect.position * k, rect.size * k).grow(-1.0)
		var here: bool = rect.has_point(_position)
		var base: Color = UiKit.parse_color(str(room.get("color", "#3a4560")))
		var fill: Color = base.lightened(0.22) if here else base.darkened(0.12)
		if _flooded.has(str(room.get("id", ""))):
			fill = UiTheme.LAVA.lerp(UiTheme.EMBER, pulse * 0.45)
		draw_rect(area, fill)
	for room: Dictionary in _rooms:
		_draw_name(room, k)
	for door: Rect2 in _doors:
		draw_rect(Rect2(door.position * k, door.size * k).grow(1.6), UiTheme.MIST.darkened(0.2))
	for point: Vector2 in _other_tasks:
		draw_circle(point * k, 2.0, Color(UiTheme.SNOW, 0.45))
	for point: Vector2 in _own_tasks:
		_diamond(point * k, 5.5, UiTheme.INK)
		_diamond(point * k, 3.8, UiTheme.EMBER)
	for point: Vector2 in _repairs:
		draw_circle(point * k, 5.0 + pulse * 3.0, Color(UiTheme.SKY, 0.4))
		draw_circle(point * k, 4.0, UiTheme.SKY)
	for fix: Dictionary in _hotfixes:
		var at: Vector2 = Vector2(float(fix.get("x", 0)), float(fix.get("y", 0))) * k
		var tone: Color = UiTheme.SHIP if bool(fix.get("latched", false)) else UiTheme.SNOW
		draw_circle(at, 6.0 + pulse * 4.0, Color(tone, 0.35))
		draw_circle(at, 6.0, UiTheme.INK)
		draw_circle(at, 4.5, tone)
	if _position.x >= 0.0:
		draw_circle(_position * k, 6.0, UiTheme.INK)
		draw_circle(_position * k, 4.4, UiTheme.SNOW)


func _draw_name(room: Dictionary, k: float) -> void:
	var rect: Rect2 = _room_rect(room)
	var area: Rect2 = Rect2(rect.position * k, rect.size * k)
	var font: Font = UiTheme.FONT_BOLD
	if size.x >= NAMES_FROM_WIDTH:
		var top: Vector2 = Vector2(area.position.x + 4.0, area.position.y + 18.0)
		var title: String = str(room.get("title", ""))
		# The longest word decides the size, a cut-off name reads like a bug.
		var points: int = 14
		for word: String in title.split(" "):
			while points > 9 and font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x > area.size.x - 8.0:
				points -= 1
		draw_multiline_string_outline(font, top, title, HORIZONTAL_ALIGNMENT_CENTER, area.size.x - 8.0, points, 3, 5, UiTheme.INK)
		draw_multiline_string(font, top, title, HORIZONTAL_ALIGNMENT_CENTER, area.size.x - 8.0, points, 3, UiTheme.SNOW)
		return
	var id: String = str(room.get("id", ""))
	var choices: Array = [room.get("title", ""), "Meeting", "War"] if id == _war_room else [SHORT_NAMES.get(id, "")]
	var caption: String = ""
	for choice: String in choices:
		if caption == "" and font.get_string_size(choice, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x <= area.size.x:
			caption = choice
	draw_string(font, Vector2(area.position.x, area.end.y - 5.0), caption, HORIZONTAL_ALIGNMENT_CENTER, area.size.x, 11, UiTheme.SNOW)


# A door names its two rooms and sits at an absolute position on their edge.
func _door_rects(doors: Array) -> Array[Rect2]:
	var result: Array[Rect2] = []
	for door: Dictionary in doors:
		var a: Rect2 = _room_by_id(str(door.get("betweenRoomA", "")))
		var b: Rect2 = _room_by_id(str(door.get("betweenRoomB", "")))
		if not a.has_area() or not b.has_area():
			continue
		var at: float = float(door.get("position", 0))
		var half: float = float(door.get("width", 240)) * 0.5
		if is_equal_approx(a.end.x, b.position.x) or is_equal_approx(b.end.x, a.position.x):
			var x: float = a.end.x if is_equal_approx(a.end.x, b.position.x) else b.end.x
			result.append(Rect2(x, at - half, 0, half * 2.0))
		else:
			var y: float = a.end.y if is_equal_approx(a.end.y, b.position.y) else b.end.y
			result.append(Rect2(at - half, y, half * 2.0, 0))
	return result


func _room_by_id(room_id: String) -> Rect2:
	for room: Dictionary in _rooms:
		if str(room.get("id", "")) == room_id:
			return _room_rect(room)
	return Rect2()


func _diamond(at: Vector2, r: float, color: Color) -> void:
	draw_colored_polygon(
		PackedVector2Array([at + Vector2(0, -r), at + Vector2(r, 0), at + Vector2(0, r), at + Vector2(-r, 0)]), color
	)
