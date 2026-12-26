extends MiniGameUi

# Task repair_deployment: plug every cable into the socket of its colour.
# View: sources / destinations [{id, color}], connections {source: dest},
# totalPairs. Input: connect {sourceId, destinationId}. Colours also carry a
# number of notches, so nobody has to tell red from green.

const PLUG: Vector2 = Vector2(118, 46)

var _board: Control
var _view: Dictionary = {}
var _picked: String = ""
var _buttons: Dictionary = {}
var _notches: Dictionary = {}


func _build() -> void:
	set_hint("Klick links einen Stecker an, dann rechts die passende Buchse. Farbe und Kerben müssen stimmen.")
	_board = Control.new()
	_board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_board.custom_minimum_size = Vector2(0, 230)
	_board.draw.connect(_draw_cables)
	_board.resized.connect(_place)
	add_child(_board)


func _show_view(view: Dictionary) -> void:
	_view = view
	var joined: Dictionary = view.get("connections", {})
	var total: int = int(view.get("totalPairs", 0))
	set_progress(joined.size(), total, "%d von %d verbunden" % [joined.size(), total])
	if _buttons.is_empty():
		for entry: Dictionary in view.get("sources", []):
			_notches[str(entry.get("color", ""))] = _notches.size() + 1
			_add_plug(entry, "source")
		for entry: Dictionary in view.get("destinations", []):
			_add_plug(entry, "dest")
		_place()
	for key: String in _buttons:
		var id: String = key.get_slice("|", 1)
		var used: bool = joined.has(id) if key.begins_with("source") else id in joined.values()
		(_buttons[key] as Button).disabled = used
	if joined.has(_picked):
		_picked = ""
	_refresh()


func _add_plug(entry: Dictionary, side: String) -> void:
	var id: String = str(entry.get("id", ""))
	var plug: Button = UiKit.button("", "", _on_plug.bind(id, side))
	plug.set_meta("color", str(entry.get("color", "")))
	plug.set_meta("side", side)
	plug.size = PLUG
	plug.draw.connect(_draw_notches.bind(plug))
	_board.add_child(plug)
	_buttons["%s|%s" % [side, id]] = plug


func _place() -> void:
	for side: String in ["source", "dest"]:
		var list: Array = _view.get("sources" if side == "source" else "destinations", [])
		var gap: float = _board.size.y / maxf(1.0, list.size())
		for i: int in list.size():
			var plug: Button = _buttons.get("%s|%s" % [side, list[i].get("id", "")]) as Button
			if plug == null:
				continue
			var x: float = 24.0 if side == "source" else _board.size.x - PLUG.x - 24.0
			plug.size = Vector2(PLUG.x, minf(PLUG.y, gap - 8.0))
			plug.position = Vector2(x, gap * (i + 0.5) - plug.size.y * 0.5)
	_board.queue_redraw()


func _refresh() -> void:
	for key: String in _buttons:
		var plug: Button = _buttons[key]
		var tone: Color = UiKit.parse_color(str(plug.get_meta("color")))
		var chosen: bool = key == "source|" + _picked
		for state: String in ["normal", "hover", "pressed", "disabled"]:
			var fill: Color = tone.lightened(0.2) if state == "hover" or chosen else tone
			plug.add_theme_stylebox_override(state, UiTheme.box(fill, UiTheme.SNOW if chosen else UiTheme.INK, 4, 8, Vector2(8, 4)))
	_board.queue_redraw()


func _on_plug(id: String, side: String) -> void:
	if side == "source":
		_picked = "" if _picked == id else id
	elif _picked == "":
		set_status("Erst links einen Stecker wählen", UiTheme.EMBER)
	else:
		guess("connect", {"sourceId": _picked, "destinationId": id})
		_picked = ""
	_refresh()


func _draw_notches(plug: Button) -> void:
	var count: int = int(_notches.get(str(plug.get_meta("color")), 1))
	var x: float = plug.size.x * 0.5 - count * 6.0
	for i: int in count:
		plug.draw_rect(Rect2(x + i * 12.0 + 3.0, plug.size.y * 0.28, 6, plug.size.y * 0.44), UiTheme.INK)


func _draw_cables() -> void:
	var joined: Dictionary = _view.get("connections", {})
	for key: Variant in joined:
		var from: Button = _buttons.get("source|%s" % key) as Button
		var to: Button = _buttons.get("dest|%s" % joined[key]) as Button
		if from != null and to != null:
			_cable(from.position + Vector2(from.size.x, from.size.y * 0.5), to.position + Vector2(0, to.size.y * 0.5), UiKit.parse_color(str(from.get_meta("color"))))
	var held: Button = _buttons.get("source|" + _picked) as Button
	if held != null:
		_cable(held.position + Vector2(held.size.x, held.size.y * 0.5), _board.get_local_mouse_position(), UiKit.parse_color(str(held.get_meta("color"))))


func _cable(a: Vector2, b: Vector2, tone: Color) -> void:
	var curve: Curve2D = Curve2D.new()
	var reach: float = maxf(40.0, absf(b.x - a.x) * 0.45)
	curve.add_point(a, Vector2.ZERO, Vector2(reach, 26))
	curve.add_point(b, Vector2(-reach, 26), Vector2.ZERO)
	var points: PackedVector2Array = curve.tessellate(4, 6)
	_board.draw_polyline(points, UiTheme.INK, 15.0, true)
	_board.draw_polyline(points, tone, 8.0, true)


func _process(_delta: float) -> void:
	if _picked != "":
		_board.queue_redraw()
