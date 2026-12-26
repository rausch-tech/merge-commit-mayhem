class_name AlertBanner
extends VBoxContainer

# Top centre: the meltdown alarm with both hotfix points, and one-line
# explanations for every other state that changes the rules.

var room_namer: Callable = Callable()
var room_at: Callable = Callable()
var player_lookup: Callable = Callable()

var _alarm: PanelContainer
var _alarm_title: Label
var _alarm_icon: TextureRect
var _alarm_clock: Label
var _points: HBoxContainer
var _alarm_hint: Label
var _lines: Dictionary = {}
var _clock: float = 0.0


func _init() -> void:
	add_theme_constant_override("separation", 6)
	alignment = BoxContainer.ALIGNMENT_BEGIN
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_alarm()
	_add_line("lava", UiTheme.LAVA, UiTheme.SNOW)
	_add_line("lights", UiTheme.INK, UiTheme.EMBER)
	_add_line("comms", UiTheme.INK, UiTheme.EMBER)
	_add_line("ghost", UiTheme.INK, UiTheme.GHOST)


func _build_alarm() -> void:
	_alarm = UiKit.panel(HazardStyle.new())
	_alarm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_alarm.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_alarm.visible = false
	add_child(_alarm)
	var column: VBoxContainer = UiKit.column(4)
	_alarm.add_child(column)
	var head: HBoxContainer = UiKit.row(14)
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(head)
	_alarm_icon = UiKit.icon("sab_prod_meltdown", 46)
	head.add_child(_alarm_icon)
	_alarm_title = UiKit.display("Prod ist Lava", 32, UiTheme.EMBER)
	head.add_child(_alarm_title)
	_alarm_clock = UiKit.display("60", 40)
	_alarm_clock.custom_minimum_size = Vector2(64, 0)
	_alarm_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	head.add_child(_alarm_clock)
	_points = UiKit.row(8)
	_points.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(_points)
	_alarm_hint = UiKit.label("", 15)
	_alarm_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_alarm_hint)


func _add_line(id: String, bg: Color, fg: Color) -> void:
	var panel: PanelContainer = UiKit.panel(UiTheme.box(Color(bg, 0.88), UiTheme.INK, 2, 7, Vector2(14, 5)))
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	panel.visible = false
	var text: Label = UiKit.label("", 16, fg)
	panel.add_child(text)
	add_child(panel)
	_lines[id] = {"panel": panel, "text": text}


func set_compact(low: bool) -> void:
	_alarm_title.add_theme_font_size_override("font_size", 23 if low else 32)
	_alarm_clock.add_theme_font_size_override("font_size", 28 if low else 40)
	_alarm_icon.custom_minimum_size = Vector2(30, 30) if low else Vector2(46, 46)
	_alarm_hint.visible = not low
	var style: StyleBox = _alarm.get_theme_stylebox("panel")
	style.content_margin_left = 12.0 if low else 24.0
	style.content_margin_right = style.content_margin_left
	style.content_margin_top = 12.0 if low else 16.0
	style.content_margin_bottom = style.content_margin_top
	_alarm.reset_size()


func set_line(id: String, message: String) -> void:
	var line: Dictionary = _lines[id]
	(line["panel"] as Control).visible = message != ""
	(line["text"] as Label).text = message


func apply_game_state(state: Dictionary, is_chaos: bool, playing: bool) -> void:
	var panels: Array = state.get("sabotagePanels", [])
	var lights: bool = bool(state.get("lightsOff", false)) and playing
	var comms: bool = bool(state.get("commsDown", false)) and playing
	set_line("lights", "Licht aus, du siehst kaum noch etwas. Reparatur: %s" % _place(panels, "lights_out") if lights else "")
	set_line("comms", "Slack ist down, Aufgaben sind gesperrt. Reparatur: %s" % _place(panels, "comms_outage") if comms else "")
	var raw: Variant = state.get("meltdown", null)
	var active: bool = typeof(raw) == TYPE_DICTIONARY and playing
	_alarm.visible = active
	if active:
		_show_meltdown(raw, is_chaos, state)


func _show_meltdown(meltdown: Dictionary, is_chaos: bool, state: Dictionary) -> void:
	var left: float = float(meltdown.get("remainingSeconds", 0.0))
	_alarm_clock.text = str(ceili(left))
	var points: Array = meltdown.get("points", [])
	if _points.get_child_count() != points.size():
		UiKit.clear(_points)
		for point: Dictionary in points:
			_points.add_child(_make_point())
	for i: int in points.size():
		_refresh_point(_points.get_child(i), points[i])
	var alive: int = 0
	for player: Dictionary in state.get("roster", []):
		alive += 1 if bool(player.get("isAlive", true)) else 0
	if is_chaos:
		_alarm_hint.text = "Läuft die Zeit ab, gewinnt ihr. Halt sie auf Abstand."
	elif alive > 0 and alive <= 3:
		_alarm_hint.text = "Drück F an beiden Punkten. Allein geht es auch."
	else:
		_alarm_hint.text = "Zwei Leute, zwei Punkte, gleichzeitig. Drück dort F."


func _make_point() -> Control:
	var panel: PanelContainer = UiKit.panel(UiTheme.box(UiTheme.INK, UiTheme.INK, 2, 6, Vector2(10, 4)))
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(UiKit.label("", 16))
	return panel


func _refresh_point(node: Node, point: Dictionary) -> void:
	var text: Label = node.get_child(0) as Label
	var held: bool = bool(point.get("latched", false))
	var room: String = _room(str(point.get("room", "")))
	var expires: Variant = point.get("expiresIn", null)
	if held and expires != null and float(expires) > 0.0:
		text.text = "%s: hält noch %d s" % [room, ceili(float(expires))]
	else:
		text.text = "%s: gehalten" % room if held else "%s: offen" % room
	text.add_theme_color_override("font_color", UiTheme.SHIP if held else UiTheme.SNOW)


func _place(panels: Array, sabotage_id: String) -> String:
	for panel: Dictionary in panels:
		if str(panel.get("sabotageId", "")) == sabotage_id and room_at.is_valid():
			var title: String = str(room_at.call(Vector2(float(panel.get("x", 0)), float(panel.get("y", 0)))))
			if title != "":
				return title
	return "siehe Karte"


func _room(id: String) -> String:
	return str(room_namer.call(id)) if room_namer.is_valid() else id


func _process(delta: float) -> void:
	if _alarm.visible:
		_clock += delta
		var beat: float = 0.5 + 0.5 * sin(_clock * 7.0)
		_alarm_clock.add_theme_color_override("font_color", UiTheme.SNOW.lerp(UiTheme.EMBER, beat))


# Warning tape around a lava coloured plate.
class HazardStyle:
	extends StyleBox

	func _init() -> void:
		content_margin_left = 24
		content_margin_right = 24
		content_margin_top = 16
		content_margin_bottom = 16

	func _draw(item: RID, rect: Rect2) -> void:
		RenderingServer.canvas_item_add_rect(item, rect.grow(3.0), UiTheme.INK)
		RenderingServer.canvas_item_add_rect(item, rect, UiTheme.EMBER)
		var tape: float = 9.0
		for y: float in [rect.position.y, rect.end.y - tape]:
			var x: float = rect.position.x + 2.0
			while x < rect.end.x - 14.0:
				var points: PackedVector2Array = [
					Vector2(x + tape, y), Vector2(x + tape + 10.0, y), Vector2(x + 10.0, y + tape), Vector2(x, y + tape)
				]
				RenderingServer.canvas_item_add_polygon(item, points, PackedColorArray([UiTheme.INK]))
				x += 22.0
		var plate: Rect2 = Rect2(rect.position + Vector2(0, tape), rect.size - Vector2(0, tape * 2.0))
		RenderingServer.canvas_item_add_rect(item, plate, UiTheme.INK)
		RenderingServer.canvas_item_add_rect(item, plate.grow_individual(0, -2, 0, -2), Color("a82a1a"))
