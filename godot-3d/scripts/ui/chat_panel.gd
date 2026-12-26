class_name ChatPanel
extends VBoxContainer

# Chat log with input and optional quick phrases. Used by lobby, meeting,
# end screen and by ghosts during the round.

signal text_sent(text: String)

const MAX_CHARS: int = 200
const MAX_LINES: int = 80
const SEND_GAP_MS: int = 1000

var _log: RichTextLabel
var _input: LineEdit
var _phrases: HFlowContainer
var _lines: int = 0
var _last_sent: int = -SEND_GAP_MS
var _seen: Dictionary = {}
var _collapses: bool = false


func _init(with_phrases: bool = false) -> void:
	add_theme_constant_override("separation", 6)
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log = RichTextLabel.new()
	_log.bbcode_enabled = true
	_log.scroll_following = true
	_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log.custom_minimum_size = Vector2(0, 48)
	_log.add_theme_font_size_override("normal_font_size", 16)
	_log.add_theme_font_size_override("bold_font_size", 16)
	_log.add_theme_stylebox_override("normal", UiTheme.box(Color(UiTheme.INK, 0.7), UiTheme.INK, 0, 7, Vector2(10, 8)))
	add_child(_log)
	if with_phrases:
		_phrases = HFlowContainer.new()
		_phrases.add_theme_constant_override("h_separation", 5)
		_phrases.add_theme_constant_override("v_separation", 5)
		for phrase: String in UiText.QUICK_PHRASES:
			var chip: Button = UiKit.button(phrase, "", _send.bind(phrase))
			chip.add_theme_font_size_override("font_size", UiTheme.SMALL)
			for state: String in ["normal", "hover", "pressed", "disabled"]:
				var tone: Color = {"hover": UiTheme.EDGE, "pressed": UiTheme.INK}.get(state, UiTheme.SHELF)
				chip.add_theme_stylebox_override(state, UiTheme.box(tone, UiTheme.INK, 2, 6, Vector2(9, 4)))
			_phrases.add_child(chip)
		add_child(_phrases)
	var line: HBoxContainer = UiKit.row(6)
	_input = LineEdit.new()
	_input.max_length = MAX_CHARS
	_input.placeholder_text = "Nachricht an alle"
	_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_input.keep_editing_on_text_submit = true
	_input.text_submitted.connect(_send)
	line.add_child(_input)
	line.add_child(UiKit.button("Senden", "", func() -> void: _send(_input.text)))
	add_child(line)


# Only the input line until somebody writes.
func collapse_while_empty() -> void:
	_collapses = true
	_log.visible = _lines > 0


func is_empty() -> bool:
	return _lines == 0


func set_hint(hint: String) -> void:
	_input.placeholder_text = hint


func set_locked(locked: bool, reason: String = "") -> void:
	_input.editable = not locked
	if locked:
		_input.placeholder_text = reason
	if _phrases != null:
		_phrases.visible = not locked


func is_typing() -> bool:
	return _input.has_focus()


func focus_input() -> void:
	_input.grab_focus()


func release_input() -> void:
	_input.release_focus()


func add_message(payload: Dictionary) -> void:
	var seq: int = int(payload.get("seq", -1))
	if seq >= 0:
		if _seen.has(seq):
			return
		_seen[seq] = true
	var tone: Color = UiKit.parse_color(str(payload.get("color", "")))
	var who: String = _plain(str(payload.get("name", "?")))
	var ghost: bool = bool(payload.get("isGhost", false))
	if bool(payload.get("isBot", false)):
		who += " (Bot)"
	if ghost:
		tone = UiTheme.GHOST
		who += " (Geist)"
	var body: String = _plain(str(payload.get("text", "")))
	if ghost:
		body = "[color=#%s]%s[/color]" % [UiTheme.GHOST.to_html(false), body]
	_append("[b][color=#%s]%s[/color][/b]  %s" % [tone.to_html(false), who, body])


func add_notice(message: String) -> void:
	_append("[color=#%s]%s[/color]" % [UiTheme.MIST.to_html(false), _plain(message)])


func clear_log() -> void:
	_log.clear()
	_lines = 0
	_log.visible = not _collapses


func _append(bbcode: String) -> void:
	if _lines > 0:
		_log.append_text("\n")
	_log.append_text(bbcode)
	_log.visible = true
	_lines += 1
	if _lines > MAX_LINES:
		_log.remove_paragraph(0)
		_lines -= 1


func _send(message: String) -> void:
	var trimmed: String = message.strip_edges()
	if trimmed == "" or not _input.editable:
		return
	if Time.get_ticks_msec() - _last_sent < SEND_GAP_MS:
		return
	_last_sent = Time.get_ticks_msec()
	text_sent.emit(trimmed.left(MAX_CHARS))
	_input.clear()


static func _plain(raw: String) -> String:
	return raw.replace("[", "[lb]")
