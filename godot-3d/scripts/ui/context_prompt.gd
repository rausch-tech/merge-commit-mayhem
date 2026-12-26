class_name ContextPrompt
extends PanelContainer

# Bottom centre: the one thing that makes sense right here, with its key.

var show_keys: bool = true

var _cap: KeyCap
var _text: Label
var _bar: MeterBar
var _task_title: String = ""
var _task_progress: float = 0.0
var _task_holding: bool = false
var _actions: Dictionary = {}


func _init() -> void:
	add_theme_stylebox_override("panel", UiTheme.glass(0.9))
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	var column: VBoxContainer = UiKit.column(6)
	add_child(column)
	var line: HBoxContainer = UiKit.row(10)
	line.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(line)
	_cap = KeyCap.new("E")
	line.add_child(_cap)
	_text = UiKit.label("", 18)
	line.add_child(_text)
	_bar = MeterBar.new(UiTheme.SHIP, 8, Vector2(230, 14))
	_bar.size_flags_horizontal = Control.SIZE_FILL
	column.add_child(_bar)


func set_task(title: String, progress: float, holding: bool) -> void:
	_task_title = title
	_task_progress = progress
	_task_holding = holding
	_refresh()


func set_actions(actions: Dictionary) -> void:
	_actions = actions
	_refresh()


func _vent_line(exits: Array) -> String:
	var parts: PackedStringArray = []
	for i: int in exits.size():
		var room: String = str(exits[i]["room"])
		parts.append("mit %s nach %s" % [Proximity.VENT_KEYS[i], room] if show_keys and i > 0 else room)
	return "Durch den Vent nach " + (", " if show_keys else " oder ").join(parts)


func _refresh() -> void:
	var key: String = ""
	var line: String = ""
	if str(_actions.get("reportBodyId", "")) != "":
		key = "R"
		line = "%s melden" % _actions.get("reportBodyName", "Fund")
	elif str(_actions.get("repair", "")) != "":
		key = "F"
		var id: String = str(_actions["repair"])
		line = "Hotfix einspielen" if id == "prod_meltdown" else "%s reparieren" % UiText.sabotage(id)
	elif _task_title != "":
		key = "E"
		line = _task_title if _task_holding else "Halten: %s" % _task_title
	elif not (_actions.get("vents", []) as Array).is_empty():
		key = Proximity.VENT_KEYS[0]
		line = _vent_line(_actions["vents"])
	elif bool(_actions.get("meeting", false)):
		key = "M"
		line = "Meeting einberufen"
	visible = key != ""
	if not visible:
		return
	_cap.visible = show_keys
	_cap.set_letter(key)
	if _text.text != line:
		_text.text = line
	var working: bool = key == "E" and (_task_holding or _task_progress > 0.0)
	if _bar.visible != working:
		_bar.visible = working
	if working:
		_bar.set_value(_task_progress * 100.0)
