class_name MeetingScreen
extends Control

# Who was it? Portraits to vote on the left, the discussion on the right.
# A vote needs two clicks: pick somebody, then confirm.

signal vote_cast(target_id: String)
signal chat_sent(text: String)

const SKIP: String = "__skip__"
const URGENT_SECONDS: int = 10

var player_id: String = ""
var mates: Array = []
var bot_chat_model: bool = false

var _title: Label
var _context: Label
var _clock: Label
var _grid: HFlowContainer
var _confirm: Button
var _skip: Button
var _tally: Label
var _chat: ChatPanel
var _recent: VBoxContainer
var _margin: MarginContainer
var _side: VBoxContainer
var _cards: Dictionary = {}
var _names: Dictionary = {}
var _selected: String = ""
var _voted: bool = false
var _alive: bool = true
var _signature: String = ""
var _last_second: int = -1
var _ballots: int = 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(UiKit.shade(0.78))
	_margin = MarginContainer.new()
	_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_margin)
	var page: VBoxContainer = UiKit.column(10)
	_margin.add_child(page)
	page.add_child(_build_header())
	var body: HBoxContainer = UiKit.row(14)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(body)
	body.add_child(_build_ballot())
	body.add_child(_build_side())
	resized.connect(_layout)
	_layout()


func _build_header() -> Control:
	var line: HBoxContainer = UiKit.row(14)
	line.add_child(UiKit.icon("act_meeting", 58))
	var text: VBoxContainer = UiKit.column(0)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(text)
	_title = UiKit.display("", 34)
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	text.add_child(_title)
	_context = UiKit.label("", UiTheme.BODY, UiTheme.EMBER)
	_context.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	text.add_child(_context)
	_clock = UiKit.display("60", 54)
	_clock.custom_minimum_size = Vector2(86, 0)
	_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	line.add_child(_clock)
	return line


func _build_ballot() -> Control:
	var panel: PanelContainer = UiKit.panel()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var column: VBoxContainer = UiKit.column(10)
	panel.add_child(column)
	_grid = HFlowContainer.new()
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 10)
	column.add_child(UiKit.scroll(_grid))
	var line: HBoxContainer = UiKit.row(10)
	column.add_child(line)
	_tally = UiKit.label("", 16, UiTheme.MIST)
	_tally.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tally.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	line.add_child(_tally)
	_skip = UiKit.button("Niemanden", "", func() -> void: _pick(SKIP))
	line.add_child(_skip)
	_confirm = UiKit.button("Wähle jemanden aus", "PrimaryButton", _on_confirm)
	_confirm.custom_minimum_size = Vector2(230, 0)
	line.add_child(_confirm)
	return panel


func _build_side() -> Control:
	_side = UiKit.column(10)
	_side.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_recent = UiKit.column(2)
	var recent_panel: PanelContainer = UiKit.panel(UiTheme.box(UiTheme.PAPER, UiTheme.INK, 3, 10, Vector2(14, 10), 4))
	recent_panel.add_child(_recent)
	_side.add_child(recent_panel)
	var panel: PanelContainer = UiKit.panel()
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_side.add_child(panel)
	_chat = ChatPanel.new(true)
	_chat.text_sent.connect(func(text: String) -> void: chat_sent.emit(text))
	panel.add_child(_chat)
	return _side


func _layout() -> void:
	var low: bool = size.y < UiTheme.COMPACT_HEIGHT
	for side: String in ["left", "right"]:
		_margin.add_theme_constant_override("margin_" + side, 12 if low else int(clampf(size.x * 0.035, 20.0, 80.0)))
	for side: String in ["top", "bottom"]:
		_margin.add_theme_constant_override("margin_" + side, 8 if low else 24)
	_side.custom_minimum_size = Vector2(clampf(size.x * 0.33, 340.0, 480.0), 0)
	_recent.get_parent().visible = not low and _recent.get_child_count() > 1
	_title.add_theme_font_size_override("font_size", 26 if low else 34)
	_clock.add_theme_font_size_override("font_size", 38 if low else 54)


func open(alive: bool) -> void:
	_alive = alive
	_selected = ""
	_voted = false
	_signature = ""
	_last_second = -1
	_ballots = 0
	visible = true
	_chat.clear_log()
	_chat.set_hint("Nur Geister lesen das" if not alive else "Sag, was du gesehen hast")
	_chat.add_notice("Du bist raus. Andere Geister hören dich, die Lebenden nicht." if not alive else "Ihr habt eine Minute. Redet, dann stimmt ab.")
	# A solo round starts without the lobby, where this is on screen all the time.
	if alive and bot_chat_model:
		_chat.add_notice(UiText.BOT_CHAT_MODEL)
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.2)


func close() -> void:
	visible = false
	_chat.release_input()


func is_typing() -> bool:
	return visible and _chat.is_typing()


func add_message(payload: Dictionary) -> void:
	_chat.add_message(payload)


func apply(meeting: Dictionary, roster: Array) -> void:
	var left: int = int(meeting.get("remainingSeconds", 0))
	if left != _last_second:
		_last_second = left
		_clock.text = str(left)
		_clock.add_theme_color_override("font_color", UiTheme.LAVA if left <= URGENT_SECONDS else UiTheme.SNOW)
	var voted: Array = meeting.get("alreadyVoted", [])
	_voted = player_id in voted
	if voted.size() > _ballots:
		UiKit.sound("vote")
	_ballots = voted.size()
	var signature: String = JSON.stringify([roster, voted, meeting.get("votesCount", {}), meeting.get("title", "")])
	if signature == _signature:
		return
	var first: bool = _signature == ""
	_signature = signature
	_title.text = str(meeting.get("title", "Meeting"))
	if first:
		_show_context(meeting, roster)
		_build_cards(roster)
	_update_votes(meeting.get("votesCount", {}), voted, roster)


func _show_context(meeting: Dictionary, roster: Array) -> void:
	# The context block is the same data the old clients read inline.
	var raw: Variant = meeting.get("context", null)
	var context: Dictionary = raw if typeof(raw) == TYPE_DICTIONARY else meeting
	var reporter: String = str(context.get("reporterName", ""))
	if reporter == "":
		for player: Dictionary in roster:
			if str(player.get("id", "")) == str(meeting.get("callerId", "")):
				reporter = str(player.get("name", ""))
	var body: Variant = context.get("body", null)
	if typeof(body) == TYPE_DICTIONARY:
		_context.text = "%s hat %s gefunden. Ort: %s" % [reporter, body.get("victimName", "?"), body.get("room", "unbekannt")]
	else:
		_context.text = "%s hat das Meeting einberufen." % reporter if reporter != "" else ""
	UiKit.clear(_recent)
	_recent.add_child(UiKit.label("Zuletzt passiert", 16, UiTheme.PAPER_INK))
	for event: Dictionary in (context.get("recentEvents", []) as Array).slice(-3):
		_recent.add_child(UiKit.text(str(event.get("message", "")), 15, UiTheme.PAPER_INK))
	_layout()


func _build_cards(roster: Array) -> void:
	UiKit.clear(_grid)
	_cards.clear()
	var sorted: Array = roster.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return bool(a.get("isAlive", true)) and not bool(b.get("isAlive", true)))
	var side: float = 82.0
	if sorted.size() <= 8 and size.y >= UiTheme.COMPACT_HEIGHT:
		side = 122.0
	for player: Dictionary in sorted:
		var id: String = str(player.get("id", ""))
		_names[id] = str(player.get("name", "?"))
		var card: VoteCard = VoteCard.new(player, id == player_id, side, id in mates)
		card.pressed.connect(func() -> void: _pick(id))
		_grid.add_child(card)
		_cards[id] = card


func _update_votes(counts: Dictionary, voted: Array, roster: Array) -> void:
	var alive: int = 0
	for player: Dictionary in roster:
		alive += 1 if bool(player.get("isAlive", true)) else 0
	for id: String in _cards:
		var card: VoteCard = _cards[id]
		card.set_votes(int(counts.get(id, 0)))
		card.set_ballot_cast(id in voted)
		card.disabled = _voted or not _alive or not card.votable
		card.set_selected(id == _selected)
	var skips: int = int(counts.get("", counts.get(SKIP, 0)))
	_skip.text = "Niemanden (%d)" % skips if skips > 0 else "Niemanden"
	_tally.text = "%d von %d haben abgestimmt" % [voted.size(), alive]
	_skip.visible = _alive
	_confirm.visible = _alive
	_skip.disabled = _voted
	_refresh_confirm()


func _pick(id: String) -> void:
	if _voted or not _alive:
		return
	_selected = id
	for other: String in _cards:
		(_cards[other] as VoteCard).set_selected(other == id)
	_refresh_confirm()


func _refresh_confirm() -> void:
	_confirm.disabled = _voted or _selected == ""
	if _voted:
		_confirm.text = "Stimme abgegeben"
	elif _selected == "":
		_confirm.text = "Wähle jemanden aus"
	elif _selected == SKIP:
		_confirm.text = "Niemanden entfernen"
	else:
		_confirm.text = "%s rauswerfen" % _names.get(_selected, "?")


func _on_confirm() -> void:
	if _selected == "" or _voted:
		return
	_voted = true
	UiKit.click()
	_refresh_confirm()
	vote_cast.emit("" if _selected == SKIP else _selected)
