extends MiniGameUi

# Task fix_unit_tests: turn the tests green in the right order.
# View: tests [{id, label, order, status}], nextOrder, totalTests.
# Input: click {testId}.

var _grid: HFlowContainer


func _build() -> void:
	set_hint("Repariere die Tests der Reihe nach, von 1 aufwärts. Wer springt, fängt neu an.")
	_grid = HFlowContainer.new()
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 8)
	add_child(UiKit.scroll(_grid))


func _show_view(view: Dictionary) -> void:
	var next: int = int(view.get("nextOrder", 1))
	var total: int = int(view.get("totalTests", 0))
	set_progress(next - 1, total, "Als Nächstes: Nummer %d" % next if next <= total else "Alles grün")
	UiKit.clear(_grid)
	for test: Dictionary in view.get("tests", []):
		_grid.add_child(_tile(test))


func _tile(test: Dictionary) -> Button:
	var id: String = str(test.get("id", ""))
	var green: bool = str(test.get("status", "")) == "fixed"
	var tile: Button = UiKit.button("", "", func() -> void: guess("click", {"testId": id}))
	tile.disabled = green
	tile.custom_minimum_size = Vector2(218, 74)
	var tone: Color = UiTheme.SHIP.darkened(0.35) if green else Color("8f2436")
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		tile.add_theme_stylebox_override(state, UiTheme.box(tone.lightened(0.14) if state == "hover" else tone, UiTheme.INK, 3, 8, Vector2(10, 6), 3))
	var line: HBoxContainer = UiKit.row(10)
	line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 10)
	tile.add_child(line)
	var number: Label = UiKit.display(str(int(test.get("order", 0))), 36)
	number.custom_minimum_size = Vector2(40, 0)
	line.add_child(number)
	var caption: Label = wrapping(str(test.get("label", "?")).trim_prefix("test_").replace("_", " "), 16)
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	line.add_child(caption)
	return tile
