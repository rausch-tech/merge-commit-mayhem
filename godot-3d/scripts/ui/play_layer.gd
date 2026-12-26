class_name PlayLayer
extends Control

# Everything around the edges while the round runs. The middle of the screen
# belongs to the office. Knows two layouts: roomy and phone.

signal role_requested
signal map_toggled
signal roster_requested

var player_id: String = ""
var is_chaos: bool = false
var touch: bool = false

var status: StatusStrip
var tasks: TaskList
var minimap: Minimap
var toasts: ToastStack
var banner: AlertBanner
var role_card: RoleCard
var emotes: EmoteBar
var sabotages: SabotageBar
var actions: ActionCluster
var prompt: ContextPrompt
var ghost_chat: ChatPanel

var hint_lift: float = 0.0

var _timer: Label
var _prompt_slot: VBoxContainer
var _timer_box: PanelContainer
var _map_box: PanelContainer
var _map_title: Label
var _menu: Button
var _roster_button: Button
var _corner: HBoxContainer
var _ghost_box: PanelContainer
var _map_large: bool = false
var _own_ids: Array = []
var _alive: bool = true
var _task_titles: Dictionary = {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	status = StatusStrip.new()
	tasks = TaskList.new()
	toasts = ToastStack.new()
	banner = AlertBanner.new()
	role_card = RoleCard.new()
	emotes = EmoteBar.new()
	sabotages = SabotageBar.new()
	actions = ActionCluster.new()
	prompt = ContextPrompt.new()
	_build_timer()
	_build_map()
	_build_ghost_chat()
	_prompt_slot = UiKit.column(0)
	_prompt_slot.alignment = BoxContainer.ALIGNMENT_END
	prompt.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_prompt_slot.add_child(prompt)
	for part: Control in [status, tasks, toasts, banner, role_card, emotes, sabotages, actions, _prompt_slot]:
		add_child(part)
	tasks.room_namer = minimap.room_title
	banner.room_namer = minimap.room_title
	banner.room_at = minimap.room_title_at
	role_card.resized.connect(_place_emotes)
	actions.minimum_size_changed.connect(_place_sabotages)
	actions.minimum_size_changed.connect(_fit_prompt)
	prompt.minimum_size_changed.connect(_fit_prompt)
	role_card.opened.connect(func() -> void: role_requested.emit())
	sabotages.hint_requested.connect(func(text: String) -> void: toasts.push(text, "warn"))
	actions.hint_requested.connect(func(text: String) -> void: toasts.push(text, "warn"))
	resized.connect(layout)
	layout()


func _build_timer() -> void:
	_timer_box = UiKit.panel(UiTheme.glass(0.82))
	_timer_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_timer = UiKit.display("0:00", 30)
	_timer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_timer.custom_minimum_size = Vector2(84, 0)
	_timer_box.add_child(_timer)
	add_child(_timer_box)


func _build_map() -> void:
	_map_box = UiKit.panel(UiTheme.glass(0.82))
	_map_box.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_map_box.tooltip_text = "Karte vergrößern"
	_map_box.gui_input.connect(_on_map_input)
	var column: VBoxContainer = UiKit.column(4)
	_map_box.add_child(column)
	minimap = Minimap.new()
	minimap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(minimap)
	_map_title = UiKit.label("", UiTheme.SMALL)
	_map_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_map_title)
	minimap.room_changed.connect(func(title: String) -> void: _map_title.text = title)
	add_child(_map_box)
	_corner = UiKit.row(4)
	_roster_button = _corner_button("Team", func() -> void: roster_requested.emit())
	_menu = _corner_button("Menü", func() -> void: TouchControls.press_key(KEY_ESCAPE, true))
	add_child(_corner)


func _corner_button(caption: String, action: Callable) -> Button:
	var node: Button = UiKit.button(caption, "", action)
	node.focus_mode = Control.FOCUS_NONE
	node.add_theme_font_size_override("font_size", 15)
	for state: String in ["normal", "hover", "pressed"]:
		var tone: Color = UiTheme.EDGE if state == "hover" else UiTheme.INK
		node.add_theme_stylebox_override(state, UiTheme.box(Color(tone, 0.85), UiTheme.INK, 2, 7, Vector2(12, 6)))
	_corner.add_child(node)
	return node


func _build_ghost_chat() -> void:
	_ghost_box = UiKit.panel(UiTheme.glass(0.82))
	_ghost_box.custom_minimum_size = Vector2(320, 200)
	_ghost_box.visible = false
	ghost_chat = ChatPanel.new(false)
	ghost_chat.set_hint("Mit T an die Geister")
	ghost_chat.collapse_while_empty()
	_ghost_box.add_child(ghost_chat)
	add_child(_ghost_box)


func compact() -> bool:
	return size.y < UiTheme.COMPACT_HEIGHT


func layout() -> void:
	var low: bool = compact()
	var edge: float = 8.0 if low else 14.0
	UiKit.pin(status, 0, 0, Vector2(edge, edge))
	UiKit.pin(_timer_box, 0.5, 0, Vector2(0, edge))
	UiKit.pin(banner, 0.5, 0, Vector2(0, edge + 66.0))
	banner.set_compact(low)
	minimap.fit(_map_limit(low))
	UiKit.pin(_corner, 1, 0, Vector2(-edge, edge))
	UiKit.pin(_map_box, 1, 0, Vector2(-edge, edge + 40.0))
	_map_title.visible = not low or _map_large
	_place_toasts.call_deferred()
	UiKit.pin(tasks, 0, 0, Vector2(edge, edge + 74.0))
	role_card.set_compact(low or touch)
	if touch:
		UiKit.pin(role_card, 0, 1, Vector2(226, -edge))
	else:
		UiKit.pin(role_card, 0, 1, Vector2(edge, -edge))
	emotes.set_style(46.0 if touch else 40.0, not touch)
	_place_emotes.call_deferred()
	actions.set_style(64.0 if low else 74.0, not touch)
	sabotages.set_side(50.0 if low else 58.0)
	# Ghosts chat in the corner, their one task button moves next to it.
	var chat_size: Vector2 = Vector2(300, 118) if low else Vector2(330, 190)
	_ghost_box.custom_minimum_size = Vector2(chat_size.x, 0) if ghost_chat.is_empty() else chat_size
	_ghost_box.reset_size()
	UiKit.pin(_ghost_box, 1, 1, Vector2(-edge, -edge))
	toasts.limit = 2 if low and not _alive else ToastStack.MAX_TOASTS
	UiKit.pin(actions, 1, 1, Vector2(-edge - (0.0 if _alive else chat_size.x + 8.0), -edge))
	# On narrow or low screens the sabotage row moves above the actions.
	var stacked: bool = _stacked()
	_place_sabotages()
	var lift: float = 14.0
	if is_chaos and not stacked:
		lift = 100.0
	_prompt_slot.anchor_left = 0.0
	_prompt_slot.anchor_right = 1.0
	_prompt_slot.anchor_top = 1.0
	_prompt_slot.anchor_bottom = 1.0
	_prompt_slot.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_prompt_slot.offset_left = 0.0
	_prompt_slot.offset_right = 0.0
	_prompt_slot.offset_bottom = -edge - lift
	_prompt_slot.offset_top = -edge - lift
	hint_lift = edge + lift + (66.0 if low else 84.0)
	prompt.show_keys = not touch
	_fit_prompt()


func _stacked() -> bool:
	return compact() or touch or size.x < 1240.0


# A vent next to a task and a body fills the corner. Then the row steps up.
func _place_sabotages() -> void:
	var edge: float = 8.0 if compact() else 14.0
	var middle: float = size.x * 0.48
	var right: float = middle + sabotages.get_combined_minimum_size().x * 0.5
	var crowded: bool = right + 8.0 > size.x - edge - actions.get_combined_minimum_size().x
	if _stacked() or crowded:
		UiKit.pin(sabotages, 1, 1, Vector2(-edge, -edge - (92.0 if compact() else 104.0)))
	else:
		UiKit.pin(sabotages, 0.5, 1, Vector2(middle - size.x * 0.5, -edge))


# On a phone the prompt can run into the buttons. They name the same actions,
# so the prompt gives way.
func _fit_prompt() -> void:
	var right: float = (size.x + prompt.get_combined_minimum_size().x) * 0.5
	var buttons: float = size.x + actions.offset_right - actions.get_combined_minimum_size().x
	_prompt_slot.visible = not compact() or right <= buttons


func _map_limit(low: bool) -> Vector2:
	if _map_large:
		return Vector2(size.x * 0.42, size.y * 0.62)
	return Vector2(150, 96) if low else Vector2(206, 138)


func _place_toasts() -> void:
	toasts.width = 236.0 if compact() else 286.0
	UiKit.pin(toasts, 1, 0, Vector2(_map_box.offset_right, _map_box.position.y + _map_box.size.y + 8.0))


# Right of the role card, whose width depends on the role. On touch screens
# that spot belongs to the prompt, so they sit on top of the card.
func _place_emotes() -> void:
	if touch:
		UiKit.pin(emotes, 0, 1, Vector2(role_card.position.x, role_card.offset_bottom - role_card.size.y - 2.0))
		return
	UiKit.pin(emotes, 0, 1, Vector2(role_card.position.x + role_card.size.x + 4.0, role_card.offset_bottom))


func _on_map_input(event: InputEvent) -> void:
	var click: InputEventMouseButton = event as InputEventMouseButton
	if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
		_map_large = not _map_large
		UiKit.click()
		_map_box.reset_size()
		layout()
		map_toggled.emit()


func set_role(role_info: Dictionary) -> void:
	is_chaos = str(role_info.get("team", "")) == "chaos_agents"
	_own_ids = role_info.get("assignedTaskIds", [])
	tasks.set_own(_own_ids)
	role_card.set_role(role_info)
	actions.set_role(role_info)
	sabotages.set_available(role_info.get("availableSabotages", []) if is_chaos else [])
	sabotages.visible = is_chaos
	layout()


func set_task_prompt(task_id: String, progress: float, holding: bool) -> void:
	var title: String = str(_task_titles.get(task_id, "Aufgabe"))
	prompt.set_task(title if task_id != "" else "", progress, holding)
	actions.set_task(task_id, "Halten", progress, holding)


func set_local_position(at: Vector2) -> void:
	minimap.set_local_position(at.x, at.y)
	sabotages.set_local_position(at)


func set_alive(alive: bool, playing: bool) -> void:
	actions.set_alive(alive)
	emotes.visible = alive
	sabotages.visible = is_chaos and alive
	_ghost_box.visible = not alive and playing
	banner.set_line("ghost", "" if alive else _ghost_line())
	if alive != _alive:
		_alive = alive
		layout()


func add_ghost_message(payload: Dictionary) -> void:
	var first: bool = ghost_chat.is_empty()
	ghost_chat.add_message(payload)
	if first:
		layout()


func _ghost_line() -> String:
	if is_chaos:
		return "Du bist raus. Als Geist siehst du jetzt alles."
	return "Du bist raus, aber deine Aufgaben zählen weiter."


func apply_game_state(state: Dictionary, alive: bool, playing: bool) -> void:
	_timer.text = UiKit.clock(int(state.get("remainingSeconds", 0)))
	var late: bool = int(state.get("remainingSeconds", 0)) <= 60
	_timer.add_theme_color_override("font_color", UiTheme.EMBER if late else UiTheme.SNOW)
	status.apply_game_state(state)
	var list: Array = state.get("tasks", [])
	for task: Dictionary in list:
		_task_titles[str(task.get("id", ""))] = str(task.get("title", ""))
	tasks.apply_tasks(list)
	tasks.set_blocked(bool(state.get("commsDown", false)) and alive)
	toasts.apply_events(state.get("events", []))
	banner.apply_game_state(state, is_chaos, playing)
	sabotages.apply_sabotages(state.get("sabotages", []), playing and alive)
	_update_map(state, list)


func _update_map(state: Dictionary, list: Array) -> void:
	var own: Array[Vector2] = []
	var others: Array[Vector2] = []
	if not bool(state.get("commsDown", false)):
		for task: Dictionary in list:
			if str(task.get("status", "")) == "cooldown":
				continue
			var at: Vector2 = Vector2(float(task.get("x", 0)), float(task.get("y", 0)))
			(own if str(task.get("id", "")) in _own_ids else others).append(at)
	minimap.set_tasks(own, others)
	var repairs: Array[Vector2] = []
	for panel: Dictionary in state.get("sabotagePanels", []):
		repairs.append(Vector2(float(panel.get("x", 0)), float(panel.get("y", 0))))
	minimap.set_repairs(repairs)
	var meltdown: Variant = state.get("meltdown", null)
	minimap.set_meltdown(meltdown if typeof(meltdown) == TYPE_DICTIONARY else {})
