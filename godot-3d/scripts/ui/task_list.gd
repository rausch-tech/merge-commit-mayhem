class_name TaskList
extends VBoxContainer

# The three personal tasks. Everybody else's work sits behind one button.

var room_namer: Callable = Callable()

var _own_box: VBoxContainer
var _rest_box: VBoxContainer
var _toggle: Button
var _notice: PanelContainer
var _rows: Dictionary = {}
var _own_ids: Array = []
var _layout_key: String = ""
var _expanded: bool = false


func _init() -> void:
	add_theme_constant_override("separation", 5)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_own_box = UiKit.column(5)
	add_child(_own_box)
	_notice = UiKit.panel(UiTheme.box(Color(UiTheme.INK, 0.86), UiTheme.LAVA, 2, 8, Vector2(12, 8)))
	var text: Label = UiKit.text("Slack ist down. Deine Aufgaben siehst du erst nach der Reparatur wieder.", 15)
	text.custom_minimum_size = Vector2(220, 0)
	_notice.add_child(text)
	_notice.visible = false
	add_child(_notice)
	_toggle = UiKit.button("", "QuietButton", _on_toggle)
	_toggle.focus_mode = Control.FOCUS_NONE
	_toggle.add_theme_font_size_override("font_size", UiTheme.SMALL)
	_toggle.add_theme_stylebox_override("normal", UiTheme.box(Color(UiTheme.INK, 0.6), UiTheme.INK, 0, 6, Vector2(10, 4)))
	_toggle.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	add_child(_toggle)
	_rest_box = UiKit.column(3)
	add_child(_rest_box)


func set_own(ids: Array) -> void:
	_own_ids = ids


func set_blocked(blocked: bool) -> void:
	_notice.visible = blocked
	_own_box.visible = not blocked
	_toggle.visible = not blocked
	_rest_box.visible = not blocked and _expanded


func apply_tasks(tasks: Array) -> void:
	var key: String = str(_own_ids) + str(tasks.size())
	if key != _layout_key:
		_layout_key = key
		_rebuild(tasks)
	for task: Dictionary in tasks:
		var row: Dictionary = _rows.get(str(task.get("id", "")), {})
		if not row.is_empty():
			_refresh(row, task)


func _rebuild(tasks: Array) -> void:
	UiKit.clear(_own_box)
	UiKit.clear(_rest_box)
	_rows.clear()
	var others: int = 0
	for task: Dictionary in tasks:
		var own: bool = str(task.get("id", "")) in _own_ids
		(_own_box if own else _rest_box).add_child(_make_row(task, own))
		others += 0 if own else 1
	_toggle.visible = others > 0
	_label_toggle(others)


func _label_toggle(others: int) -> void:
	_toggle.set_meta("others", others)
	_toggle.text = "Weniger zeigen" if _expanded else "%d weitere Aufgaben" % others


func _on_toggle() -> void:
	_expanded = not _expanded
	_rest_box.visible = _expanded
	_label_toggle(int(_toggle.get_meta("others", 0)))


func _make_row(task: Dictionary, own: bool) -> Control:
	var id: String = str(task.get("id", ""))
	var style: StyleBoxFlat = UiTheme.glass(0.8 if own else 0.66)
	style.content_margin_left = 8
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	if own:
		style.set_border_width_all(0)
		style.border_width_left = 5
		style.border_color = UiTheme.EMBER
	var panel: PanelContainer = UiKit.panel(style)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.custom_minimum_size = Vector2(236, 0)
	var line: HBoxContainer = UiKit.row(8)
	panel.add_child(line)
	line.add_child(UiKit.icon("task_" + id, 34 if own else 24))
	var text: VBoxContainer = UiKit.column(-2)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(text)
	text.add_child(UiKit.label(str(task.get("title", id)), 16 if own else UiTheme.SMALL))
	var place: Label = UiKit.label("", UiTheme.SMALL, UiTheme.MIST)
	text.add_child(place)
	place.visible = own
	var note: Label = UiKit.label("", UiTheme.SMALL, UiTheme.EMBER)
	line.add_child(note)
	_rows[id] = {"panel": panel, "place": place, "note": note, "style": style, "own": own}
	return panel


func _refresh(row: Dictionary, task: Dictionary) -> void:
	var status: String = str(task.get("status", "available"))
	var note: Label = row["note"]
	var place: Label = row["place"]
	var room: String = str(task.get("room", ""))
	place.text = str(room_namer.call(room)) if room_namer.is_valid() else room
	var cooling: bool = status == "cooldown"
	(row["panel"] as Control).modulate.a = 0.62 if cooling else 1.0
	if status == "in_progress":
		note.text = "%d %%" % roundi(float(task.get("progress", 0.0)) * 100.0)
	elif cooling:
		note.text = "fertig, %d s" % ceili(float(task.get("cooldownRemaining", 0.0)))
	else:
		note.text = ""
	var edge: Color = UiTheme.SHIP if cooling else UiTheme.EMBER
	if row["own"] and (row["style"] as StyleBoxFlat).border_color != edge:
		(row["style"] as StyleBoxFlat).border_color = edge
	note.add_theme_color_override("font_color", UiTheme.SHIP if cooling else UiTheme.EMBER)
