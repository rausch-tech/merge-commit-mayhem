class_name EmoteBar
extends VBoxContainer

# Quick reactions behind one small button: keys 1 to 6 always work, a click
# opens the row above it to look them up or to tap one. The row closes again by
# itself, so the office stays free.

signal emote_sent(emote: String)

const OPEN_SECONDS: float = 5.0

var _items: Array[ActionButton] = []
var _row: HBoxContainer
var _opener: ActionButton
var _left: float = 0.0


func _init() -> void:
	add_theme_constant_override("separation", 0)
	alignment = BoxContainer.ALIGNMENT_END
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row = UiKit.row(-2)
	_row.visible = false
	add_child(_row)
	for i: int in UiText.EMOTES.size():
		var entry: Dictionary = UiText.EMOTES[i]
		var button: ActionButton = ActionButton.new("emote_" + str(entry["id"]), 40, UiTheme.EDGE)
		button.tooltip_text = entry["label"]
		button.pressed.connect(_on_pressed.bind(str(entry["id"])))
		_row.add_child(button)
		_items.append(button)
	_opener = ActionButton.new("emote_thumbs_up", 40, UiTheme.EDGE)
	_opener.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_opener.tooltip_text = "Reaktionen"
	_opener.pressed.connect(func() -> void: _set_open(not _row.visible))
	add_child(_opener)
	set_process(false)


func set_style(side: float, show_keys: bool) -> void:
	_opener.set_side(side)
	_opener.caption = "1 bis 6" if show_keys else ""
	for i: int in _items.size():
		_items[i].key = str(i + 1) if show_keys else ""
		_items[i].set_side(maxf(side, 44.0))


func _set_open(open: bool) -> void:
	_row.visible = open
	_left = OPEN_SECONDS
	set_process(open)


func _process(delta: float) -> void:
	_left -= delta
	if _left <= 0.0:
		_set_open(false)


func _on_pressed(id: String) -> void:
	_set_open(false)
	emote_sent.emit(id)
