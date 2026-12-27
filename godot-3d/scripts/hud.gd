extends CanvasLayer

# Thin coordinator between world.gd and the interface parts in scripts/ui.
# world.gd pushes server state in through the methods below and listens to the
# signals. Nothing in here talks to the server.

signal ability_pressed
signal sabotage_pressed(sabotage_id: String)
signal vote_pressed(target_id: String)
signal takedown_pressed(target_id: String)
signal report_pressed(body_id: String)
signal vent_pressed(vent_id: String)
signal return_to_lobby_pressed
signal chat_sent(text: String)
signal emote_sent(emote: String)
signal repair_pressed(sabotage_id: String)
signal meeting_call_pressed

const PLAYING: String = "playing"
const MEETING: String = "meeting"
const ENDED: String = "ended"
const VERDICT: String = "verdict"

var _player_id: String = ""
var _role: Dictionary = {}
var _phase: String = ""
var _alive: bool = true
var _is_host: bool = false
var _in_lava: bool = false
var _meltdown_heat: float = 0.0
var _roster: Array = []
# Ids of the other chaos agents. The server sends none to the release team.
var _mates: Array = []
var _end_shown: bool = false
var _role_seen: String = ""
# Died in the round and nobody knows yet: the server credits the work of such a
# ghost with the next meeting.
var _undiscovered: bool = false

var _root: Control
var _fx: ScreenFx
var _play: PlayLayer
var _touch: TouchControls
var _roster_panel: RosterPanel
var _roster_slot: CenterContainer
var _meeting: MeetingScreen
var _reveal: VoteReveal
var _end: EndScreen
var _role_view: RoleReveal
var _hints: HintGuide
var _overlay_slot: Control
var _cache: HudCache
var _play_layer: CanvasLayer
var _shown: Dictionary = {}


func _ready() -> void:
	layer = 10
	add_to_group(LoadingCover.HUD_GROUP)
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.theme = UiTheme.get_theme()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	UiTheme.fit_window(get_window())
	_fx = ScreenFx.new()
	_play = PlayLayer.new()
	_play.touch = WebBridge.touch_device()
	_touch = TouchControls.new()
	_touch.visible = _play.touch
	_meeting = MeetingScreen.new()
	_meeting.visible = false
	_roster_panel = RosterPanel.new()
	_roster_panel.visible = false
	_roster_slot = CenterContainer.new()
	_roster_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_roster_slot.add_child(_roster_panel)
	_reveal = VoteReveal.new()
	_end = EndScreen.new()
	_end.visible = false
	_overlay_slot = Control.new()
	_overlay_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_play_layer = CanvasLayer.new()
	_play_layer.layer = layer
	add_child(_play_layer)
	_play.theme = _root.theme
	_play_layer.add_child(_play)
	_cache = HudCache.new(_play_layer)
	for part: Control in [_fx, _touch, _cache, _roster_slot, _meeting, _reveal, _end, _overlay_slot, ReconnectOverlay.new()]:
		_root.add_child(part)
	_overlay_slot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_roster_slot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_wire()
	_play.toasts.child_entered_tree.connect(func(_toast: Node) -> void: _cache.wake())
	_play.banner.resized.connect(_cache.wake)


func _wire() -> void:
	_play.role_requested.connect(func() -> void: _open_role_view(true))
	_play.roster_requested.connect(func() -> void: _roster_panel.visible = not _roster_panel.visible)
	_play.sabotages.sabotage_pressed.connect(_on_sabotage)
	_play.emotes.emote_sent.connect(func(id: String) -> void: emote_sent.emit(id))
	_play.ghost_chat.text_sent.connect(func(text: String) -> void: chat_sent.emit(text))
	_play.actions.ability_pressed.connect(func() -> void: ability_pressed.emit())
	_play.actions.takedown_pressed.connect(func(id: String) -> void: takedown_pressed.emit(id))
	_play.actions.report_pressed.connect(func(id: String) -> void: report_pressed.emit(id))
	_play.actions.vent_pressed.connect(func(id: String) -> void: vent_pressed.emit(id))
	_play.actions.repair_pressed.connect(func(id: String) -> void: repair_pressed.emit(id))
	_play.actions.meeting_pressed.connect(func() -> void: meeting_call_pressed.emit())
	_meeting.vote_cast.connect(func(id: String) -> void: vote_pressed.emit(id))
	_meeting.chat_sent.connect(func(text: String) -> void: chat_sent.emit(text))
	_end.chat_sent.connect(func(text: String) -> void: chat_sent.emit(text))
	_end.lobby_pressed.connect(func() -> void: return_to_lobby_pressed.emit())


func show_error(code: String, message: String) -> void:
	if code not in UiText.SILENT_ERRORS:
		_play.toasts.push(UiText.error(code, message), "error")


# -- identity ----------------------------------------------------------------

func set_bot_chat_model(active: bool) -> void:
	_meeting.bot_chat_model = active


func set_player_id(id: String) -> void:
	_player_id = id
	_play.player_id = id
	_roster_panel.player_id = id
	_meeting.player_id = id
	_end.player_id = id


func set_map_name(_map_name: String) -> void:
	pass  # The minimap shows the room instead, see set_map_data.


func set_map_data(map_data: Dictionary) -> void:
	_play.minimap.set_map_data(map_data)
	_play.layout()


func set_role_info(payload: Dictionary) -> void:
	if payload.is_empty():
		return
	_role = payload
	_play.set_role(payload)
	# Fresh tasks arrive in the same message; only a new role is worth a show.
	if str(payload.get("role", "")) != _role_seen:
		_role_seen = str(payload.get("role", ""))
		_open_role_view(false)


func skip_role_view(role: String) -> void:
	_role_seen = role


func _open_role_view(pinned: bool) -> void:
	if _role.is_empty() or (_role_view != null and is_instance_valid(_role_view)):
		return
	_role_view = RoleReveal.new(_role, pinned)
	_role_view.show_mates(_mate_players())
	if not pinned:
		_role_view.closed.connect(_on_role_seen)
	_overlay_slot.add_child(_role_view)


func _on_role_seen() -> void:
	if not HintGuide.wanted() or _hints != null or _phase == ENDED:
		return
	_hints = HintGuide.new(_play.is_chaos, _play.touch)
	_play.add_child(_hints)
	UiKit.pin(_hints, 0.5, 1, Vector2(0, -_play.hint_lift))


# -- per tick ----------------------------------------------------------------

func apply_private_state(state: Dictionary) -> void:
	_play.role_card.set_coffee(float(state.get("coffeeEnergy", 100.0)), float(state.get("coffeeMax", 100.0)))
	_play.actions.set_private_state(state)
	_set_mates(state.get("chaosMates", []))
	var in_lava: bool = bool(state.get("inLava", false))
	if in_lava and not _in_lava:
		_fx.flash(UiTheme.LAVA, 0.35, 0.4)
	_in_lava = in_lava
	_play.banner.set_line("lava", "Du stehst in der Lava. Raus hier, sie frisst deinen Kaffee." if in_lava else "")
	_update_heat()


func _set_mates(mates: Array) -> void:
	if mates == _mates:
		return
	_mates = mates
	_roster_panel.mates = mates
	_meeting.mates = mates
	_show_mates_on_role()


func _mate_players() -> Array:
	return _roster.filter(func(player: Dictionary) -> bool: return player.get("id", "") in _mates)


func _show_mates_on_role() -> void:
	if _role_view != null and is_instance_valid(_role_view):
		_role_view.show_mates(_mate_players())


func apply_game_state(state: Dictionary) -> void:
	var first: bool = _roster.is_empty()
	_roster = state.get("roster", state.get("players", []))
	if first:
		_show_mates_on_role()
	for player: Dictionary in state.get("players", []):
		if str(player.get("id", "")) == _player_id:
			_is_host = bool(player.get("isHost", false))
			_end.set_host(_is_host)
	for player: Dictionary in _roster:
		if str(player.get("id", "")) == _player_id:
			_set_alive(bool(player.get("isAlive", true)))
	_change_phase(str(state.get("phase", "")))
	_roster_panel.apply_roster(_roster)
	_play.apply_game_state(state, _alive, _phase == PLAYING)
	_play.set_alive(_alive, _phase == PLAYING)
	_apply_meltdown(state.get("meltdown", null))
	var meeting: Variant = state.get("meeting", null)
	if _phase == MEETING and typeof(meeting) == TYPE_DICTIONARY:
		_meeting.apply(meeting, _roster)
	var summary: Variant = state.get("finalSummary", null)
	if _phase == ENDED and typeof(summary) == TYPE_DICTIONARY and not _end_shown:
		show_endscreen(summary)


func _change_phase(phase: String) -> void:
	if phase == _phase:
		return
	var before: String = _phase
	_phase = phase
	# Behind the reveal, and for those who click it away early.
	_play.visible = phase in [PLAYING, VERDICT]
	_cache.visible = _play.visible
	_cache.refresh()
	_touch.visible = _play.touch and phase == PLAYING
	if phase != PLAYING:
		_undiscovered = false
	if phase == MEETING:
		_roster_panel.visible = false
		_meeting.open(_alive)
		_fx.flash(UiTheme.EMBER, 0.5, 0.35)
	elif before == MEETING:
		_meeting.close()
	if phase == PLAYING and before == ENDED:
		hide_endscreen()


func _set_alive(alive: bool) -> void:
	if alive == _alive:
		return
	_alive = alive
	_undiscovered = not alive and _phase == PLAYING
	if not alive:
		if _hints != null and is_instance_valid(_hints):
			_hints.queue_free()
		_fx.flash(UiTheme.CHAOS, 0.85, 0.9)
		_fx.shout("Du bist raus", UiTheme.CHAOS, 1.6)


func _apply_meltdown(raw: Variant) -> void:
	var active: bool = typeof(raw) == TYPE_DICTIONARY and _phase == PLAYING
	var was: bool = _meltdown_heat > 0.0
	if active:
		var total: float = maxf(1.0, float(raw.get("totalSeconds", 60.0)))
		_meltdown_heat = lerpf(0.75, 0.35, clampf(float(raw.get("remainingSeconds", 0.0)) / total, 0.0, 1.0))
	else:
		_meltdown_heat = 0.0
	if active and not was:
		_fx.flash(UiTheme.LAVA, 0.6, 0.7)
	elif was and not active and _phase == PLAYING:
		_fx.shout("Prod ist gelöscht", UiTheme.SHIP)
	_update_heat()


func _update_heat() -> void:
	_fx.set_heat(1.0 if _in_lava and _phase == PLAYING else _meltdown_heat)


func set_local_position(x_px: float, y_px: float) -> void:
	_play.set_local_position(Vector2(x_px, y_px))
	if _hints != null and is_instance_valid(_hints):
		_hints.on_position(Vector2(x_px, y_px))


func set_task_prompt(task_id: String, progress: float, holding: bool) -> void:
	_play.set_task_prompt(task_id, progress, holding)
	_redraw_on_change("task", [task_id, holding], holding)
	if holding and _hints != null and is_instance_valid(_hints):
		_hints.on_task_progress()


func set_proximity_actions(actions: Dictionary) -> void:
	_play.actions.set_actions(actions)
	_play.prompt.set_actions(actions)
	_redraw_on_change("actions", actions)


# The interface is drawn five times a second. What answers the player shows at once.
func _redraw_on_change(what: String, now: Variant, moving: bool = false) -> void:
	if moving or _shown.get(what) != now:
		_shown[what] = now.duplicate()
		_cache.wake(0.2)


func on_task_completed() -> void:
	if _undiscovered and not _play.is_chaos:
		_play.toasts.push("Erledigt. Das zählt ab dem nächsten Meeting, noch weiß niemand von deinem Ausfall.")


# -- moments -----------------------------------------------------------------

func show_voting_result(payload: Dictionary) -> void:
	var victim: Dictionary = {}
	var id: String = str(payload.get("removedPlayerId", ""))
	for player: Dictionary in _roster:
		if id != "" and str(player.get("id", "")) == id:
			victim = player
	if victim.is_empty() and str(payload.get("removedPlayerName", "")) != "":
		victim = {"name": payload["removedPlayerName"], "color": "#888888"}
	_reveal.play(payload, victim)


func show_endscreen(summary: Dictionary) -> void:
	_end_shown = true
	if _reveal.visible:
		# The last vote ended the round: let the verdict play out first.
		await _reveal.finished
		if not _end_shown:
			return
	_roster_panel.visible = false
	if _role_view != null and is_instance_valid(_role_view):
		_role_view.queue_free()
	_end.show_summary(summary, _roster, _is_host)


func hide_endscreen() -> void:
	_end_shown = false
	_end.visible = false


func trigger_kill_flash() -> void:
	_fx.flash(UiTheme.CHAOS, 0.55, 0.5)


func trigger_vent_flash() -> void:
	_fx.flash(UiTheme.INK, 0.95, 0.5)


func add_chat_message(payload: Dictionary) -> void:
	_meeting.add_message(payload)
	_end.add_message(payload)
	if bool(payload.get("isGhost", false)):
		_play.add_ghost_message(payload)


func is_text_input_active() -> bool:
	return _meeting.is_typing() or _end.is_typing() or _play.ghost_chat.is_typing()


# -- keys the interface owns: Tab roster, G ability, T ghost chat -------------

func _input(event: InputEvent) -> void:
	_notice_touch(event)
	if event is InputEventKey and is_text_input_active():
		_cache.wake()
	var key: InputEventKey = event as InputEventKey
	if key == null or key.echo or _phase != PLAYING:
		return
	if key.keycode == KEY_TAB:
		_roster_panel.visible = key.pressed
		get_viewport().set_input_as_handled()
	elif key.pressed and is_text_input_active():
		if key.keycode == KEY_ESCAPE:
			_play.ghost_chat.release_input()
			get_viewport().set_input_as_handled()
	elif key.pressed and key.keycode == KEY_G:
		_play.actions.use_ability()
	elif key.pressed and key.keycode == KEY_T and not _alive:
		_play.ghost_chat.focus_input()
		get_viewport().set_input_as_handled()


func _notice_touch(event: InputEvent) -> void:
	if _play.touch or not event is InputEventScreenTouch:
		return
	_play.touch = true
	_touch.visible = _phase == PLAYING
	_play.layout()


func _on_sabotage(id: String) -> void:
	sabotage_pressed.emit(id)
	if _hints != null and is_instance_valid(_hints):
		_hints.on_sabotage()
