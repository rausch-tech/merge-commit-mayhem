class_name EndScreen
extends Control

# How the night ended: verdict, awards, who was who, the postmortem and chat.

signal lobby_pressed
signal chat_sent(text: String)

var player_id: String = ""

var _is_host: bool = true
var _bots: Dictionary = {}
var _chat: ChatPanel
var _margin: MarginContainer
var _side: VBoxContainer
var _exit: HBoxContainer


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_layout)


func is_typing() -> bool:
	return _chat != null and visible and _chat.is_typing()


func add_message(payload: Dictionary) -> void:
	if _chat != null:
		_chat.add_message(payload)


func show_summary(summary: Dictionary, roster: Array = [], is_host: bool = true) -> void:
	UiKit.clear(self)
	_is_host = is_host
	_bots.clear()
	for player: Dictionary in roster:
		if bool(player.get("isBot", false)):
			_bots[str(player.get("id", ""))] = true
	var mine: Dictionary = {}
	for entry: Dictionary in summary.get("perPlayer", []):
		if str(entry.get("playerId", "")) == player_id:
			mine = entry
	var winner: String = str(summary.get("winner", ""))
	var shipped: bool = winner == "release_team"
	var backdrop: LavaBackdrop = LavaBackdrop.new()
	backdrop.office_x = 0.5
	add_child(backdrop)
	var veil: ColorRect = UiKit.shade(0.55)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(veil)
	_margin = MarginContainer.new()
	_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_margin)
	var page: VBoxContainer = UiKit.column(10)
	_margin.add_child(page)
	page.add_child(_header(summary, shipped, mine, winner))
	var body: HBoxContainer = UiKit.row(14)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(body)
	body.add_child(_team_table(summary))
	body.add_child(_side_column(summary))
	visible = true
	_layout()
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.5)


# The host can leave while everybody still reads the summary.
func set_host(is_host: bool) -> void:
	if is_host == _is_host:
		return
	_is_host = is_host
	if _exit != null and is_instance_valid(_exit):
		_fill_exit()


func _fill_exit() -> void:
	UiKit.clear(_exit)
	if not _is_host:
		_exit.add_child(UiKit.label("Der Host bringt euch zurück in die Lobby.", 16, UiTheme.MIST))
		return
	var back: Button = UiKit.button("Zurück in die Lobby", "PrimaryButton", func() -> void: lobby_pressed.emit())
	back.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_exit.add_child(back)


func _header(summary: Dictionary, shipped: bool, mine: Dictionary, winner: String) -> Control:
	var line: HBoxContainer = UiKit.row(16)
	line.add_child(UiKit.icon("rocket" if shipped else "chaos", 84))
	var text: VBoxContainer = UiKit.column(0)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(text)
	var tone: Color = UiTheme.SHIP if shipped else UiTheme.CHAOS
	text.add_child(UiKit.display("Release ist live" if shipped else "Das Chaos gewinnt", 48, tone))
	var verdict: String = ""
	if not mine.is_empty():
		verdict = "Du hast gewonnen. " if str(mine.get("team", "")) == winner else "Du hast verloren. "
	var reason: Label = UiKit.text(verdict + str(summary.get("reason", "")), 19)
	text.add_child(reason)
	_exit = UiKit.row(0)
	line.add_child(_exit)
	_fill_exit()
	return line


func _team_table(summary: Dictionary) -> Control:
	var panel: PanelContainer = UiKit.panel()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var rows: VBoxContainer = UiKit.column(6)
	panel.add_child(UiKit.scroll(rows))
	var awards: Dictionary = {}
	for award: Dictionary in summary.get("awards", []):
		awards[str(award.get("playerName", ""))] = award
	var people: Array = (summary.get("perPlayer", []) as Array).duplicate()
	people.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a.get("team", "")) < str(b.get("team", "")))
	for entry: Dictionary in people:
		rows.add_child(_person(entry, awards.get(str(entry.get("name", "")), {})))
	return panel


func _person(entry: Dictionary, award: Dictionary) -> Control:
	var team: String = str(entry.get("team", ""))
	var tone: Color = UiTheme.team_color(team)
	var style: StyleBoxFlat = UiTheme.box(UiTheme.SHELF, tone, 0, 8, Vector2(10, 6))
	style.border_width_left = 6
	var card: PanelContainer = UiKit.panel(style)
	var line: HBoxContainer = UiKit.row(10)
	card.add_child(line)
	var portrait: Portrait = Portrait.new(54)
	line.add_child(portrait)
	portrait.show_player({"color": entry.get("color", ""), "isAlive": entry.get("alive", true), "isBot": _bots.has(str(entry.get("playerId", "")))})
	line.add_child(UiKit.icon("badge_" + str(entry.get("role", "")), 44))
	var who: VBoxContainer = UiKit.column(-1)
	who.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(who)
	var me: bool = str(entry.get("playerId", "")) == player_id
	who.add_child(UiKit.label(str(entry.get("name", "?")) + (" (du)" if me else ""), 18, UiTheme.EMBER if me else UiTheme.SNOW))
	var facts: Array[String] = [UiText.role(str(entry.get("role", "")))]
	if team == "chaos_agents":
		facts.append(_count(int(entry.get("sabotagesTriggered", 0)), "Sabotage", "Sabotagen"))
	else:
		facts.append(_count(int(entry.get("tasksCompleted", 0)), "Aufgabe", "Aufgaben"))
	who.add_child(UiKit.label(", ".join(facts), 15, tone))
	if not award.is_empty():
		var prize: HBoxContainer = UiKit.row(6)
		prize.custom_minimum_size = Vector2(218, 0)
		prize.add_child(UiKit.icon("crown", 32))
		var words: VBoxContainer = UiKit.column(-1)
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		words.add_child(UiKit.label(str(award.get("title", "")), 16, UiTheme.EMBER))
		words.add_child(UiKit.text(str(award.get("reason", "")), UiTheme.SMALL, UiTheme.MIST))
		prize.add_child(words)
		line.add_child(prize)
	return card


static func _count(amount: int, one: String, many: String) -> String:
	return "%d %s" % [amount, one if amount == 1 else many]


func _side_column(summary: Dictionary) -> Control:
	_side = UiKit.column(10)
	_side.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var paper: PanelContainer = UiKit.panel(UiTheme.box(UiTheme.PAPER, UiTheme.INK, 3, 12, Vector2(16, 12), 5))
	paper.size_flags_vertical = Control.SIZE_EXPAND_FILL
	paper.size_flags_stretch_ratio = 1.15
	_side.add_child(paper)
	var column: VBoxContainer = UiKit.column(6)
	paper.add_child(column)
	column.add_child(UiKit.label("Postmortem", UiTheme.LEAD, UiTheme.PAPER_INK))
	var story: VBoxContainer = UiKit.column(8)
	column.add_child(UiKit.scroll(story))
	var numbers: String = "Release %d %%, Pipeline %d %%, Incidents %d. %s, %s, %s." % [
		int(summary.get("releaseProgress", 0)), int(summary.get("pipelineStability", 0)), int(summary.get("incidents", 0)),
		_count(int(summary.get("sabotagesTriggered", 0)), "Sabotage", "Sabotagen"),
		_count(int(summary.get("repairsCompleted", 0)), "Reparatur", "Reparaturen"),
		_count(int(summary.get("kills", 0)), "Force-Reboot", "Force-Reboots"),
	]
	story.add_child(UiKit.text(numbers, 16, Color("8a3b12")))
	var essay: RichTextLabel = RichTextLabel.new()
	essay.bbcode_enabled = true
	essay.fit_content = true
	essay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	essay.add_theme_color_override("default_color", UiTheme.PAPER_INK)
	for size_name: String in ["normal_font_size", "bold_font_size"]:
		essay.add_theme_font_size_override(size_name, 16)
	essay.text = _from_markdown(str(summary.get("postmortem", "")))
	story.add_child(essay)
	var panel: PanelContainer = UiKit.panel()
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_side.add_child(panel)
	_chat = ChatPanel.new(false)
	_chat.set_hint("Gut gespielt?")
	_chat.text_sent.connect(func(text: String) -> void: chat_sent.emit(text))
	panel.add_child(_chat)
	return _side


# The server writes a little Markdown: headings, bullets, **bold**, *italic*.
static func _from_markdown(source: String) -> String:
	var bold: RegEx = RegEx.create_from_string("\\*\\*(.+?)\\*\\*")
	var light: RegEx = RegEx.create_from_string("(?<![\\*\\w])[\\*_]([^\\*_]+?)[\\*_](?![\\*\\w])")
	var lines: PackedStringArray = []
	for raw: String in source.replace("[", "[lb]").split("\n"):
		var line: String = raw.strip_edges()
		var heading: bool = line.begins_with("#")
		if heading:
			line = line.lstrip("# ")
		elif line.begins_with("- ") or line.begins_with("* "):
			line = "•  " + line.substr(2)
		line = light.sub(bold.sub(line, "[b]$1[/b]", true), "$1", true)
		lines.append("[b]%s[/b]" % line if heading else line)
	return "\n".join(lines).replace("\n\n\n", "\n\n")


func _layout() -> void:
	if _margin == null or not is_instance_valid(_margin):
		return
	var low: bool = size.y < UiTheme.COMPACT_HEIGHT
	for side: String in ["left", "right"]:
		_margin.add_theme_constant_override("margin_" + side, 12 if low else int(clampf(size.x * 0.035, 20.0, 80.0)))
	for side: String in ["top", "bottom"]:
		_margin.add_theme_constant_override("margin_" + side, 8 if low else 22)
	_side.custom_minimum_size = Vector2(clampf(size.x * 0.32, 320.0, 460.0), 0)
