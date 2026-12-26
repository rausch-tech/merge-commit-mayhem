class_name Portrait
extends Control

# Square player picture on the player's colour, with bot, offline and
# eliminated states.

var color_hex: String = "#888888"
var is_bot: bool = false
var eliminated: bool = false
var offline: bool = false

var _side: float


func _init(side: float = 72.0) -> void:
	_side = side
	custom_minimum_size = Vector2(side, side)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER


func show_player(player: Dictionary) -> void:
	color_hex = str(player.get("color", "#888888"))
	is_bot = bool(player.get("isBot", false))
	eliminated = not bool(player.get("isAlive", true))
	offline = not bool(player.get("isConnected", true))
	if PortraitStudio.photo(color_hex) == null:
		var studio: PortraitStudio = PortraitStudio.request(color_hex)
		if studio != null and not studio.photo_ready.is_connected(_on_photo):
			studio.photo_ready.connect(_on_photo)
	queue_redraw()


func _on_photo(_key: String) -> void:
	queue_redraw()


func _draw() -> void:
	var cut: float = _side * 0.13
	var tint: Color = UiKit.parse_color(color_hex)
	var base: Color = tint.darkened(0.18)
	if eliminated:
		base = Color("4a4460")
	var shape: PackedVector2Array = _shape(0.0, cut)
	draw_colored_polygon(shape, UiTheme.INK)
	var inner: PackedVector2Array = _shape(maxf(2.0, _side * 0.045), cut * 0.9)
	var colors: PackedColorArray = []
	for point: Vector2 in inner:
		colors.append(base.lightened(0.28).lerp(base.darkened(0.35), point.y / _side))
	draw_polygon(inner, colors)
	var picture: Texture2D = PortraitStudio.photo(color_hex)
	var rect: Rect2 = Rect2(Vector2.ZERO, Vector2(_side, _side)).grow(-_side * 0.05)
	var shade: Color = Color(0.45, 0.42, 0.55, 0.8) if eliminated else Color.WHITE
	if picture != null:
		draw_texture_rect(picture, rect, false, shade)
	else:
		draw_circle(Vector2(_side * 0.5, _side * 0.4), _side * 0.17, Color(UiTheme.INK, 0.7))
		draw_rect(Rect2(_side * 0.26, _side * 0.6, _side * 0.48, _side * 0.33), Color(UiTheme.INK, 0.7))
	if eliminated:
		draw_line(Vector2(cut, cut), Vector2(_side - cut, _side - cut), UiTheme.INK, _side * 0.13, true)
		draw_line(Vector2(cut, cut), Vector2(_side - cut, _side - cut), UiTheme.CHAOS, _side * 0.07, true)
	if is_bot:
		var s: float = _side * 0.36
		draw_texture_rect(UiKit.icon_texture("act_repair"), Rect2(_side - s * 0.92, _side - s * 0.95, s, s), false)
	if offline and not eliminated:
		# In the corner, over the face it looks like a mask.
		var s: float = _side * 0.42
		draw_texture_rect(UiKit.icon_texture("sab_comms_outage"), Rect2(_side - s * 0.92, _side - s * 0.95, s, s), false)


func _shape(inset: float, cut: float) -> PackedVector2Array:
	var a: float = inset
	var b: float = _side - inset
	return PackedVector2Array([
		Vector2(a + cut, a), Vector2(b - cut, a), Vector2(b, a + cut), Vector2(b, b - cut),
		Vector2(b - cut, b), Vector2(a + cut, b), Vector2(a, b - cut), Vector2(a, a + cut),
	])
