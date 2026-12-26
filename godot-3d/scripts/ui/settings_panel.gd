class_name SettingsPanel
extends VBoxContainer

# Volume, quality and window settings. Shared by the start screen and the
# pause menu.

const BUSES: Array[Dictionary] = [
	{"bus": "Master", "label": "Gesamt"},
	{"bus": "Music", "label": "Musik"},
	{"bus": "Effects", "label": "Effekte"},
]


func _init() -> void:
	add_theme_constant_override("separation", 10)
	var grid: GridContainer = GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 10)
	add_child(grid)
	for entry: Dictionary in BUSES:
		_add_volume(grid, entry)
	_add_quality()
	_add_choice("Vollbild", ["Aus", "An"], int(UserPrefs.fullscreen()), func(i: int) -> void: UserPrefs.set_fullscreen(i == 1))


func _add_volume(grid: GridContainer, entry: Dictionary) -> void:
	var bus: String = entry["bus"]
	grid.add_child(UiKit.label(entry["label"]))
	var slider: HSlider = HSlider.new()
	slider.max_value = 1.0
	slider.step = 0.05
	slider.value = UserPrefs.volume(bus)
	slider.custom_minimum_size = Vector2(170, 28)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(slider)
	var percent: Label = UiKit.label("%d %%" % roundi(slider.value * 100.0), UiTheme.BODY, UiTheme.MIST)
	percent.custom_minimum_size = Vector2(50, 0)
	percent.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	grid.add_child(percent)
	slider.value_changed.connect(func(value: float) -> void:
		UserPrefs.set_volume(bus, value)
		percent.text = "%d %%" % roundi(value * 100.0))
	slider.drag_ended.connect(func(_changed: bool) -> void: UiKit.click())


func _add_quality() -> void:
	var quality: Script = UserPrefs.quality_script()
	if quality != null:
		_add_choice("Grafik", ["Niedrig", "Mittel", "Hoch"], int(quality.call("level")), func(i: int) -> void: quality.call("set_level", i))


func _add_choice(caption: String, names: Array[String], current: int, chosen: Callable) -> void:
	var line: HBoxContainer = UiKit.row(6)
	var title: Label = UiKit.label(caption)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(title)
	var group: ButtonGroup = ButtonGroup.new()
	for i: int in names.size():
		var choice: Button = UiKit.button(names[i], "", chosen.bind(i))
		choice.toggle_mode = true
		choice.button_group = group
		choice.button_pressed = i == current
		for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
			var tone: Color = {"normal": UiTheme.SHELF, "hover": UiTheme.EDGE}.get(state, UiTheme.EMBER)
			choice.add_theme_stylebox_override(state, UiTheme.box(tone, UiTheme.INK, 3, 8, Vector2(12, 7)))
		for state: String in ["font_pressed_color", "font_hover_pressed_color"]:
			choice.add_theme_color_override(state, UiTheme.INK)
		line.add_child(choice)
	add_child(line)
