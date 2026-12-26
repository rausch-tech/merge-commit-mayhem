class_name StartScreen
extends Control

# First screen: name, one click into a solo round, or a room with others.

signal solo_requested(player_name: String)
signal create_requested(player_name: String)
signal join_requested(player_name: String, room_code: String)

const LOGO: Texture2D = preload("res://assets/branding/logo.png")
const MAX_NAME: int = 16

var _backdrop: LavaBackdrop
var _logo: TextureRect
var _name: LineEdit
var _code: LineEdit
var _server: LineEdit
var _buttons: Array[Button] = []
var _status: Label
var _status_box: PanelContainer
var _solo: Button
var _column: VBoxContainer
var _settings: Control


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiTheme.get_theme()
	_backdrop = LavaBackdrop.new()
	add_child(_backdrop)
	_column = UiKit.column(12)
	add_child(_column)
	_logo = TextureRect.new()
	_logo.texture = LOGO
	_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_column.add_child(_logo)
	_build_form(WebBridge.query_param("room").to_upper().left(8))
	var gear: Button = UiKit.button("Einstellungen", "", _toggle_settings)
	add_child(gear)
	UiKit.pin(gear, 1.0, 0.0, Vector2(-18, 18))
	resized.connect(_layout)
	_layout()
	if not WebBridge.touch_device():
		_name.grab_focus.call_deferred()
		_name.caret_column = _name.text.length()


func _build_form(invited_to: String) -> void:
	var name_row: HBoxContainer = UiKit.row(10)
	var name_label: Label = UiKit.label("Dein Name", UiTheme.BODY)
	name_label.add_theme_constant_override("outline_size", 6)
	name_label.add_theme_color_override("font_outline_color", UiTheme.INK)
	name_row.add_child(name_label)
	_name = LineEdit.new()
	_name.max_length = MAX_NAME
	_name.text = str(UserPrefs.read("name", ""))
	_name.placeholder_text = "z. B. Toni aus Ops"
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name.text_submitted.connect(func(_t: String) -> void: _on_name_submitted(invited_to))
	name_row.add_child(_name)
	_column.add_child(name_row)

	_solo = UiKit.button("Solo gegen Bots", "PrimaryButton" if invited_to == "" else "", _on_solo)
	_solo.tooltip_text = "Du und fünf Bots. Startet sofort."
	var join_row: HBoxContainer = UiKit.row(8)
	_code = LineEdit.new()
	_code.max_length = 8
	_code.text = invited_to
	_code.placeholder_text = "Code"
	_code.custom_minimum_size = Vector2(104, 0)
	_code.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_code.text_changed.connect(_on_code_changed)
	_code.text_submitted.connect(func(_t: String) -> void: _on_join())
	var create: Button = UiKit.button("Raum erstellen", "", _on_create)
	create.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if invited_to != "":
		var invite: Button = UiKit.button("Raum %s beitreten" % invited_to, "PrimaryButton", _on_join)
		_big(invite)
		_column.add_child(invite)
		_buttons.append(invite)
		_solo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		join_row.add_child(_solo)
		join_row.add_child(create)
		_column.add_child(join_row)
	else:
		_big(_solo)
		_column.add_child(_solo)
		var join: Button = UiKit.button("Beitreten", "", _on_join)
		join_row.add_child(create)
		join_row.add_child(_code)
		join_row.add_child(join)
		_column.add_child(join_row)
		_buttons.append(join)
	_buttons.append_array([_solo, create])
	if not WebBridge.active():
		_build_server_field()
	_status = UiKit.label("", UiTheme.BODY, UiTheme.SNOW)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_box = UiKit.panel(UiTheme.glass(0.9))
	_status_box.visible = false
	_status_box.add_child(_status)
	_column.add_child(_status_box)


func _big(node: Button) -> void:
	node.add_theme_font_override("font", UiTheme.FONT_DISPLAY)
	node.add_theme_font_size_override("font_size", 27)
	node.custom_minimum_size = Vector2(0, 58)


func _build_server_field() -> void:
	var toggle: Button = UiKit.button("Erweitert", "QuietButton", func() -> void: _server.visible = not _server.visible)
	toggle.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_column.add_child(toggle)
	_server = LineEdit.new()
	_server.text = str(UserPrefs.read("server", "ws://127.0.0.1:8000/ws"))
	_server.placeholder_text = "ws://127.0.0.1:8000/ws"
	_server.visible = false
	_column.add_child(_server)


func server_url() -> String:
	if _server != null and _server.text.strip_edges() != "":
		return _server.text.strip_edges()
	var origin: String = WebBridge.origin()
	if origin.begins_with("http"):
		return origin.replace("http", "ws") + "/ws"
	return "ws://127.0.0.1:8000/ws"


func show_status(message: String, is_error: bool = false) -> void:
	_status.text = message
	_status_box.visible = message != ""
	_status.add_theme_color_override("font_color", UiTheme.EMBER if is_error else UiTheme.SNOW)


func set_busy(busy: bool) -> void:
	for node: Button in _buttons:
		node.disabled = busy


func _layout() -> void:
	var low: bool = size.y < UiTheme.COMPACT_HEIGHT
	var width: float = clampf(size.x * 0.4, 380.0, 470.0)
	_logo.custom_minimum_size = Vector2(width, clampf(size.y * (0.34 if low else 0.42), 130.0, 330.0))
	_column.add_theme_constant_override("separation", 9 if low else 13)
	_column.custom_minimum_size = Vector2(width, 0)
	_column.reset_size()
	var left: float = clampf(size.x * 0.07, 24.0, 110.0)
	UiKit.pin(_column, 0.0, 0.5, Vector2(left, 0))
	_column.size.x = width


func _player_name() -> String:
	var chosen: String = _name.text.strip_edges()
	if chosen == "":
		chosen = "Dev-%d" % (randi() % 900 + 100)
		_name.text = chosen
	UserPrefs.write("name", chosen)
	if _server != null:
		UserPrefs.write("server", _server.text.strip_edges())
	return chosen


func _on_name_submitted(invited_to: String) -> void:
	if invited_to != "":
		_on_join()
	else:
		_on_solo()


func _on_code_changed(raw: String) -> void:
	var caret: int = _code.caret_column
	_code.text = raw.to_upper().replace(" ", "")
	_code.caret_column = caret


func _on_solo() -> void:
	solo_requested.emit(_player_name())


func _on_create() -> void:
	create_requested.emit(_player_name())


func _on_join() -> void:
	var code: String = _code.text.strip_edges().to_upper()
	if code == "":
		show_status("Trag den Raumcode ein, den du bekommen hast.", true)
		_code.grab_focus()
		return
	join_requested.emit(_player_name(), code)


func _toggle_settings() -> void:
	if _settings != null:
		_settings.queue_free()
		_settings = null
		return
	var box: PanelContainer = UiKit.panel()
	box.add_child(SettingsPanel.new())
	box.custom_minimum_size = Vector2(390, 0)
	add_child(box)
	UiKit.pin(box, 1.0, 0.0, Vector2(-18, 72))
	_settings = box
