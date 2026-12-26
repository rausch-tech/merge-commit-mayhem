class_name MiniGameUi
extends VBoxContainer

# Shared base of the eight mini-games: one instruction, one progress line, and
# a shake when the server took progress back. Rules live on the server; a
# plugin only draws `apply_view` data and sends clicks through `send`.

var _input_callback: Callable = Callable()
var _hint: Label
var _status: Label
var _pips: HBoxContainer
var _guessed: bool = false


func _init() -> void:
	add_theme_constant_override("separation", 10)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_hint = UiKit.text("", UiTheme.BODY, UiTheme.MIST)
	add_child(_hint)
	var line: HBoxContainer = UiKit.row(10)
	add_child(line)
	_status = UiKit.label("", 18)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(_status)
	_pips = UiKit.row(4)
	line.add_child(_pips)
	_build()


# Overridden by each game.
func _build() -> void:
	pass


# Overridden by each game.
func _show_view(_view: Dictionary) -> void:
	pass


func set_input_callback(cb: Callable) -> void:
	_input_callback = cb


func apply_view(view: Dictionary) -> void:
	_show_view(view)


func on_complete(_success: bool, _reason: String) -> void:
	pass


func send(action: String, params: Dictionary = {}) -> void:
	if _input_callback.is_valid():
		_input_callback.call(action, params)


# For clicks that can be wrong. The answer is judged in set_progress.
func guess(action: String, params: Dictionary = {}) -> void:
	_guessed = true
	send(action, params)


func set_hint(text: String) -> void:
	_hint.text = text


func set_status(text: String, tone: Color = UiTheme.SNOW) -> void:
	_status.text = text
	_status.add_theme_color_override("font_color", tone)


# A click that brought nothing was wrong. The server answers every click with
# a view and then starts over from zero.
func set_progress(done: int, total: int, text: String) -> void:
	var missed: bool = _guessed and done == 0
	_guessed = false
	if missed:
		set_status("Falsch. Alles zurück auf Anfang.", UiTheme.LAVA)
		shake()
	else:
		set_status(text)
	if _pips.get_child_count() != total:
		UiKit.clear(_pips)
		for i: int in total:
			var pip: ColorRect = ColorRect.new()
			pip.custom_minimum_size = Vector2(22, 12)
			pip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			_pips.add_child(pip)
	for i: int in total:
		(_pips.get_child(i) as ColorRect).color = UiTheme.SHIP if i < done else UiTheme.INK


func shake() -> void:
	var card: Control = get_parent_control()
	while card != null and not card is PanelContainer:
		card = card.get_parent_control()
	if card == null:
		return
	var home: float = card.position.x
	var tween: Tween = card.create_tween()
	for step: float in [14.0, -11.0, 8.0, -5.0, 0.0]:
		tween.tween_property(card, "position:x", home + step, 0.045)
	card.modulate = Color(1.0, 0.7, 0.62)
	card.create_tween().tween_property(card, "modulate", Color.WHITE, 0.35)


# A wide clickable line. `tone` colours the left edge.
static func row_button(tone: Color, marked: bool, action: Callable) -> Button:
	var node: Button = Button.new()
	node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	node.pressed.connect(UiKit.click)
	node.pressed.connect(action)
	node.disabled = marked
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		var fill: Color = UiTheme.INK
		if state == "hover":
			fill = UiTheme.SHELF
		elif marked:
			fill = UiTheme.INK.lerp(UiTheme.SHIP, 0.22)
		var style: StyleBoxFlat = UiTheme.box(fill, UiTheme.SHIP if marked else tone, 0, 5, Vector2(12, 7))
		style.border_width_left = 5
		node.add_theme_stylebox_override(state, style)
	return node


# Buttons do not wrap long text; an inner label does, and sizes the button.
static func fill_row(node: Button, parts: Array[Control]) -> void:
	var margin: MarginContainer = MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side: String in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	for side: String in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 7)
	var line: HBoxContainer = UiKit.row(12)
	for part: Control in parts:
		part.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(part)
	margin.add_child(line)
	node.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var fit: Callable = func() -> void: node.custom_minimum_size.y = maxf(40.0, margin.get_combined_minimum_size().y)
	margin.minimum_size_changed.connect(fit)
	fit.call_deferred()


static func wrapping(content: String, points: int = 17, tone: Color = UiTheme.SNOW) -> Label:
	var node: Label = UiKit.text(content, points, tone)
	node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return node
