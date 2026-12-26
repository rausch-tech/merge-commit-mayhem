extends CanvasLayer

# ESC overlay: settings, leave, and for the host ending the round.

signal close_requested
signal leave_requested
signal end_round_requested

# Follows the server, also while the menu is open.
@export var is_host: bool = false:
	set(value):
		is_host = value
		if _end_round != null:
			_end_round.visible = value

var _armed: Button
var _end_round: Button


func _ready() -> void:
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS
	UiKit.click()
	var root: Control = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.theme = UiTheme.get_theme()
	add_child(root)
	root.add_child(UiKit.shade(0.7))
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var card: PanelContainer = UiKit.panel()
	center.add_child(card)
	var line: HBoxContainer = UiKit.row(26)
	card.add_child(line)
	line.add_child(_build_actions())
	line.add_child(_build_settings())


func _build_actions() -> Control:
	var column: VBoxContainer = UiKit.column(10)
	column.custom_minimum_size = Vector2(240, 0)
	column.add_child(UiKit.display("Kaffeepause", 34))
	column.add_child(UiKit.label("Die Runde läuft weiter.", 16, UiTheme.MIST))
	var resume: Button = UiKit.button("Weiterspielen", "PrimaryButton", func() -> void: close_requested.emit())
	column.add_child(resume)
	resume.grab_focus.call_deferred()
	_end_round = _guarded("Runde beenden", "Wirklich für alle beenden?", func() -> void: end_round_requested.emit())
	_end_round.visible = is_host
	column.add_child(_end_round)
	column.add_child(_guarded("Raum verlassen", "Wirklich gehen?", func() -> void: leave_requested.emit()))
	return column


func _build_settings() -> Control:
	var column: VBoxContainer = UiKit.column(10)
	column.custom_minimum_size = Vector2(380, 0)
	column.add_child(UiKit.label("Einstellungen", UiTheme.LEAD))
	column.add_child(SettingsPanel.new())
	return column


# Needs a second click, so nobody leaves by accident.
func _guarded(caption: String, question: String, action: Callable) -> Button:
	var node: Button = UiKit.button(caption, "", Callable(self, "_noop"))
	node.pressed.connect(func() -> void:
		if _armed == node:
			action.call()
			return
		if _armed != null:
			_armed.text = str(_armed.get_meta("caption"))
			_armed.theme_type_variation = &""
		_armed = node
		node.text = question
		node.theme_type_variation = &"LavaButton")
	node.set_meta("caption", caption)
	return node


func _noop() -> void:
	pass


func _input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if key != null and key.pressed and not key.echo and key.keycode == KEY_ESCAPE:
		close_requested.emit()
		get_viewport().set_input_as_handled()
