class_name VoteCard
extends Button

# One person on the ballot: portrait, name, collected votes.

var votable: bool = true

var _votes: int = 0
var _note: Label
var _pips: Control
var _portrait: Portrait
var _own: bool
var _fresh: bool = true


func _init(player: Dictionary, own: bool, side: float = 82.0, mate: bool = false) -> void:
	_own = own
	votable = bool(player.get("isAlive", true)) and not own
	custom_minimum_size = Vector2(side + 50.0, side + 82.0)
	tooltip_text = str(player.get("name", ""))
	pressed.connect(UiKit.click)
	var column: VBoxContainer = UiKit.column(2)
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 8)
	add_child(column)
	_portrait = Portrait.new(side)
	column.add_child(_portrait)
	_portrait.show_player(player)
	var title: Label = UiKit.label(str(player.get("name", "?")), 16, UiTheme.CHAOS if mate else UiTheme.SNOW)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	column.add_child(title)
	_note = UiKit.label("", UiTheme.SMALL, UiTheme.MIST)
	_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_note)
	_pips = Control.new()
	_pips.custom_minimum_size = Vector2(0, 14)
	_pips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pips.draw.connect(_draw_pips)
	column.add_child(_pips)
	if not bool(player.get("isAlive", true)):
		_note.text = "Raus"
		modulate.a = 0.75
	elif own:
		_note.text = "Du"
	elif mate:
		_note.text = "Chaos, wie du"
	set_selected(false)


func set_selected(selected: bool) -> void:
	var edge: Color = UiTheme.EMBER if selected else UiTheme.INK
	var fill: Color = UiTheme.EDGE if selected else UiTheme.SHELF
	if not votable:
		fill = Color(UiTheme.INK, 0.5)
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		var tone: Color = fill.lightened(0.12) if state == "hover" else fill
		add_theme_stylebox_override(state, UiTheme.box(tone, edge, 3, 10, Vector2(8, 8)))


func set_ballot_cast(cast: bool) -> void:
	if cast:
		_note.text = "Hat abgestimmt"
		_note.add_theme_color_override("font_color", UiTheme.SHIP)


func set_votes(votes: int) -> void:
	if votes == _votes:
		_fresh = false
		return
	var gained: bool = votes > _votes and not _fresh
	_votes = votes
	_fresh = false
	_pips.queue_redraw()
	if gained:
		_portrait.pivot_offset = _portrait.size * 0.5
		var tween: Tween = create_tween()
		tween.tween_property(_portrait, "scale", Vector2(1.12, 1.12), 0.08)
		tween.tween_property(_portrait, "scale", Vector2.ONE, 0.16)


func _draw_pips() -> void:
	var step: float = minf(16.0, (_pips.size.x - 8.0) / maxf(1.0, _votes))
	var x: float = (_pips.size.x - step * _votes) * 0.5
	for i: int in _votes:
		var rect: Rect2 = Rect2(x + i * step + 1.0, 1.0, minf(12.0, step - 1.0), 12.0)
		_pips.draw_rect(rect, UiTheme.INK)
		_pips.draw_rect(rect.grow(-2.0), UiTheme.LAVA)
