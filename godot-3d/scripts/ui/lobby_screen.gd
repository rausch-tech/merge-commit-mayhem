class_name LobbyScreen
extends Control

# Waiting room: who is here, which office, which role, chat, start.

signal start_requested
signal leave_requested
signal bot_added
signal bot_removed(bot_id: String)
signal map_selected(map_id: String)
signal role_wished(role_id: String)
signal chat_sent(text: String)

# In the order the arrows walk through. The first one is the server default;
# maps this client does not know follow at the end.
const MAPS: Array[Dictionary] = [
	{"id": "office_complex", "name": "Bürokomplex", "note": "Große Hallen, enge Flure, viele Wege. Passt immer."},
	{"id": "default", "name": "Großraumbüro", "note": "Sechs große Räume, kurze Wege."},
	{"id": "datacenter", "name": "Rechenzentrum", "note": "Dreizehn Räume zwischen Racks. Gut für volle Runden."},
	{"id": "small", "name": "Kleine Arena", "note": "Vier Räume und vier Aufgaben. Für kleine Runden."},
]
const MAX_PLAYERS: int = 12
const MIN_PLAYERS: int = 4

var player_id: String = ""
var http_base: String = ""
var is_host: bool = false

var _room_code: String = ""
var _maps: Array = []
var _map_index: int = 0
var _signature: String = ""
var _grid: HFlowContainer
var _count: Label
var _code_button: Button
var _map_name: Label
var _map_note: Label
var _map_view: Minimap
var _map_prev: Button
var _map_next: Button
var _role_buttons: Dictionary = {}
var _role_hint: Label
var _start: Button
var _status: Label
var _chat: ChatPanel
var _model_note: Label
var _side: VBoxContainer
var _margin: MarginContainer
var _header: HBoxContainer
var _footer: HBoxContainer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiTheme.get_theme()
	add_child(LavaBackdrop.new())
	var veil: ColorRect = UiKit.shade(0.35)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(veil)
	_margin = MarginContainer.new()
	_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_margin)
	var page: VBoxContainer = UiKit.column(12)
	_margin.add_child(page)
	page.add_child(_build_header())
	var body: HBoxContainer = UiKit.row(14)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(body)
	body.add_child(_build_team())
	body.add_child(_build_side())
	page.add_child(_build_footer())
	resized.connect(_layout)
	_layout()


func _build_header() -> Control:
	var line: HBoxContainer = UiKit.row(12)
	line.add_child(UiKit.display("Raum", 30))
	_code_button = UiKit.button("----", "PrimaryButton", _copy_code)
	_code_button.add_theme_font_override("font", UiTheme.FONT_DISPLAY)
	_code_button.add_theme_font_size_override("font_size", 28)
	_code_button.tooltip_text = "Code kopieren"
	line.add_child(_code_button)
	line.add_child(UiKit.button("Einladungslink kopieren", "", _copy_link))
	line.add_child(UiKit.grow())
	line.add_child(UiKit.button("Verlassen", "", func() -> void: leave_requested.emit()))
	_header = line
	return line


func _build_team() -> Control:
	var card: PanelContainer = UiKit.panel()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var column: VBoxContainer = UiKit.column(10)
	card.add_child(column)
	_count = UiKit.label("Team", UiTheme.LEAD)
	column.add_child(_count)
	_grid = HFlowContainer.new()
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 10)
	column.add_child(UiKit.scroll(_grid))
	_model_note = UiKit.text(UiText.BOT_CHAT_MODEL, UiTheme.SMALL, UiTheme.MIST)
	_model_note.visible = false
	column.add_child(_model_note)
	return card


func _build_side() -> Control:
	_side = UiKit.column(12)
	var setup: PanelContainer = UiKit.panel()
	_side.add_child(setup)
	var column: VBoxContainer = UiKit.column(8)
	setup.add_child(column)
	column.add_child(UiKit.label("Wunschrolle", UiTheme.BODY))
	var roles: HBoxContainer = UiKit.row(5)
	column.add_child(roles)
	var group: ButtonGroup = ButtonGroup.new()
	for wish: Dictionary in UiText.ROLE_WISHES:
		roles.add_child(_role_button(wish, group))
	_role_hint = UiKit.text("Der Zufall teilt dich ein.", 15, UiTheme.MIST)
	_role_hint.custom_minimum_size = Vector2(0, 38)
	column.add_child(_role_hint)
	var map_row: HBoxContainer = UiKit.row(10)
	column.add_child(map_row)
	_map_view = Minimap.new()
	_map_view.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	map_row.add_child(_map_view)
	var map_text: VBoxContainer = UiKit.column(4)
	map_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_row.add_child(map_text)
	map_text.add_child(UiKit.label("Büro", UiTheme.SMALL, UiTheme.MIST))
	_map_name = UiKit.label("", UiTheme.BODY)
	_map_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	map_text.add_child(_map_name)
	_map_note = UiKit.text("", UiTheme.SMALL, UiTheme.MIST)
	map_text.add_child(_map_note)
	var arrows: HBoxContainer = UiKit.row(6)
	_map_prev = UiKit.button("‹", "", _step_map.bind(-1))
	_map_next = UiKit.button("›", "", _step_map.bind(1))
	arrows.add_child(_map_prev)
	arrows.add_child(_map_next)
	map_text.add_child(arrows)
	var talk: PanelContainer = UiKit.panel()
	talk.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_side.add_child(talk)
	_chat = ChatPanel.new()
	_chat.text_sent.connect(func(message: String) -> void: chat_sent.emit(message))
	talk.add_child(_chat)
	return _side


func _build_footer() -> Control:
	var line: HBoxContainer = UiKit.row(14)
	_status = UiKit.label("", UiTheme.BODY)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_constant_override("outline_size", 6)
	_status.add_theme_color_override("font_outline_color", UiTheme.INK)
	line.add_child(_status)
	_start = UiKit.button("Runde starten", "PrimaryButton", func() -> void: start_requested.emit())
	_start.add_theme_font_override("font", UiTheme.FONT_DISPLAY)
	_start.add_theme_font_size_override("font_size", 25)
	_start.custom_minimum_size = Vector2(250, 54)
	line.add_child(_start)
	_footer = line
	return line


func _role_button(wish: Dictionary, group: ButtonGroup) -> Button:
	var id: String = wish["id"]
	var node: Button = Button.new()
	node.toggle_mode = true
	node.button_group = group
	node.button_pressed = id == ""
	node.tooltip_text = wish["label"]
	node.custom_minimum_size = Vector2(48, 50)
	node.icon = UiKit.icon_texture("badge_" + id)
	node.expand_icon = true
	node.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if id == "":
		node.text = "?"
		node.add_theme_font_override("font", UiTheme.FONT_DISPLAY)
		node.add_theme_font_size_override("font_size", 26)
	for state: String in ["normal", "hover", "pressed"]:
		var tone: Color = {"normal": UiTheme.INK, "hover": UiTheme.SHELF, "pressed": UiTheme.EDGE}[state]
		var edge: Color = UiTheme.EMBER if state == "pressed" else UiTheme.SHELF
		node.add_theme_stylebox_override(state, UiTheme.box(tone, edge, 3, 8, Vector2(4, 4)))
	node.pressed.connect(func() -> void:
		UiKit.click()
		_role_hint.text = str(wish["hint"])
		role_wished.emit(id))
	_role_buttons[id] = node
	return node


func _layout() -> void:
	var low: bool = size.y < UiTheme.COMPACT_HEIGHT
	var pad: int = 12 if low else int(clampf(size.x * 0.03, 20.0, 60.0))
	for side: String in ["left", "right"]:
		_margin.add_theme_constant_override("margin_" + side, pad)
	for side: String in ["top", "bottom"]:
		_margin.add_theme_constant_override("margin_" + side, 10 if low else 24)
	# Low screens have no room for a footer, so the start button moves up.
	var home: Control = _header if low else _footer
	if _start.get_parent() != home:
		_start.reparent(home)
	_start.custom_minimum_size = Vector2(200, 44) if low else Vector2(250, 54)
	_start.add_theme_font_size_override("font_size", 21 if low else 25)
	_footer.visible = not low
	_side.custom_minimum_size = Vector2(clampf(size.x * 0.31, 350.0, 430.0), 0)
	_role_hint.visible = not low
	_map_note.visible = not low
	_map_view.fit(Vector2(120, 62) if low else Vector2(150, 104))


func set_room(code: String) -> void:
	_room_code = code
	_code_button.text = code


# Players must know that a language model reads the meeting chat.
func show_model_note(shown: bool) -> void:
	_model_note.visible = shown


func show_status(message: String, is_error: bool = false) -> void:
	_status.text = message
	_status.add_theme_color_override("font_color", UiTheme.EMBER if is_error else UiTheme.SNOW)


func add_chat_message(payload: Dictionary) -> void:
	_chat.add_message(payload)


func apply_lobby_state(state: Dictionary) -> void:
	var players: Array = state.get("players", [])
	for player: Dictionary in players:
		if str(player.get("id", "")) == player_id:
			is_host = bool(player.get("isHost", is_host))
	_maps = _sorted_maps(state.get("availableMaps", []))
	var selected: String = str(state.get("selectedMapId", ""))
	for i: int in _maps.size():
		if str((_maps[i] as Dictionary).get("id", "")) == selected:
			_show_map(i)
	if not WSClient.map_of(state).is_empty():
		_map_view.set_map_data(state["map"])
	for arrow: Button in [_map_prev, _map_next]:
		arrow.visible = is_host and _maps.size() > 1
	_start.visible = is_host
	_start.disabled = players.size() < MIN_PLAYERS
	var signature: String = JSON.stringify([players, is_host])
	if signature == _signature:
		return
	_signature = signature
	_count.text = "Im Raum: %d von %d" % [players.size(), MAX_PLAYERS]
	UiKit.clear(_grid)
	for player: Dictionary in players:
		_grid.add_child(_player_card(player))
	if is_host and players.size() < MAX_PLAYERS:
		_grid.add_child(_bot_tile())
	if not is_host:
		show_status("Der Host startet die Runde.")
	elif players.size() < MIN_PLAYERS:
		var missing: int = MIN_PLAYERS - players.size()
		show_status("%s noch, dann geht es los. Bots zählen mit." % ("Einer fehlt" if missing == 1 else "%d fehlen" % missing))
	else:
		show_status("")


func _player_card(player: Dictionary) -> Control:
	var me: bool = str(player.get("id", "")) == player_id
	var bot: bool = bool(player.get("isBot", false))
	var card: PanelContainer = UiKit.panel(UiTheme.box(UiTheme.SHELF, UiTheme.EMBER if me else UiTheme.INK, 3, 10, Vector2(8, 8)))
	card.custom_minimum_size = Vector2(118, 0)
	var column: VBoxContainer = UiKit.column(3)
	card.add_child(column)
	var portrait: Portrait = Portrait.new(84)
	column.add_child(portrait)
	portrait.show_player(player)
	var title: Label = UiKit.label(str(player.get("name", "?")), 16)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.custom_minimum_size = Vector2(102, 0)
	title.tooltip_text = title.text
	column.add_child(title)
	if bot and is_host:
		var bot_id: String = str(player.get("id", ""))
		var kick: Button = UiKit.button("Entfernen", "QuietButton", func() -> void: bot_removed.emit(bot_id))
		kick.add_theme_font_size_override("font_size", UiTheme.SMALL)
		column.add_child(kick)
	else:
		var role: String = "Host" if bool(player.get("isHost", false)) else ("Bot" if bot else ("Du" if me else "Im Team"))
		if not bool(player.get("isConnected", true)):
			role = "offline"
			portrait.modulate = Color(1, 1, 1, 0.5)
			title.modulate = Color(1, 1, 1, 0.6)
		var note: Label = UiKit.label(role, UiTheme.SMALL, UiTheme.EMBER if role in ["Host", "offline"] else UiTheme.MIST)
		note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		note.custom_minimum_size = Vector2(0, 28)
		note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		column.add_child(note)
	return card


func _bot_tile() -> Button:
	var tile: Button = UiKit.button("Bot\ndazuholen", "", func() -> void: bot_added.emit())
	tile.custom_minimum_size = Vector2(118, 0)
	tile.size_flags_vertical = Control.SIZE_FILL
	tile.icon = UiKit.icon_texture("act_repair")
	tile.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tile.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	tile.add_theme_constant_override("icon_max_width", 58)
	tile.add_theme_color_override("font_color", UiTheme.MIST)
	for state: String in ["normal", "hover", "pressed"]:
		tile.add_theme_stylebox_override(state, UiTheme.box(Color(UiTheme.INK, 0.55 if state == "normal" else 0.95), UiTheme.EDGE, 2, 10, Vector2(8, 14)))
	return tile


func _sorted_maps(maps: Array) -> Array:
	var rank: Dictionary = {}
	for i: int in MAPS.size():
		rank[MAPS[i]["id"]] = i
	var sorted: Array = maps.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(rank.get(a.get("id", ""), MAPS.size())) < int(rank.get(b.get("id", ""), MAPS.size())))
	return sorted


func _show_map(index: int) -> void:
	_map_index = index
	var entry: Dictionary = _maps[index]
	_map_name.text = str(entry.get("name", "?")).replace("-", " ").capitalize()
	_map_note.text = ""
	for known: Dictionary in MAPS:
		if known["id"] == str(entry.get("id", "")):
			_map_name.text = known["name"]
			_map_note.text = known["note"]


func _step_map(step: int) -> void:
	if not is_host or _maps.is_empty():
		return
	_show_map(posmod(_map_index + step, _maps.size()))
	map_selected.emit(str((_maps[_map_index] as Dictionary).get("id", "")))


func _copy_code() -> void:
	WebBridge.copy(_room_code)
	show_status("Code %s kopiert." % _room_code)


func _copy_link() -> void:
	WebBridge.copy(WebBridge.invite_link(http_base, _room_code))
	show_status("Einladungslink kopiert.")
