class_name ActionCluster
extends HBoxContainer

# Bottom right: everything the viewer can do at this spot. world.gd owns the
# keys; the buttons show them and offer the same action to mouse and touch.

signal ability_pressed
signal takedown_pressed(target_id: String)
signal report_pressed(body_id: String)
signal vent_pressed(vent_id: String)
signal repair_pressed(sabotage_id: String)
signal meeting_pressed
signal hint_requested(message: String)

const TAKEDOWN_COOLDOWN: float = 25.0

var _use: ActionButton
var _repair: ActionButton
var _report: ActionButton
var _vents: Array[ActionButton] = []
var _meeting: ActionButton
var _ability: ActionButton
var _takedown: ActionButton
var _actions: Dictionary = {}
var _is_chaos: bool = false
var _alive: bool = true
var _takedown_left: float = 0.0
var _ability_used: bool = false
var _ability_id: String = ""


func _init() -> void:
	add_theme_constant_override("separation", 0)
	alignment = BoxContainer.ALIGNMENT_END
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ability = _add("ab_rollback", UiTheme.SKY, "G", "Fähigkeit")
	_meeting = _add("act_meeting", UiTheme.EMBER, "M", "Meeting")
	for i: int in Proximity.VENT_KEYS.size():
		var vent: ActionButton = _add("act_vent", UiTheme.GHOST, Proximity.VENT_KEYS[i], "Vent")
		vent.pressed.connect(_on_vent.bind(i))
		_vents.append(vent)
	_repair = _add("act_repair", UiTheme.SHIP, "F", "Reparieren")
	_report = _add("act_report", UiTheme.LAVA, "R", "Melden")
	_takedown = _add("act_takedown", UiTheme.CHAOS, "Q", "Force-Reboot")
	_use = _add("task_review_pr", UiTheme.EMBER, "E", "Task")
	_ability.pressed.connect(_on_ability)
	_meeting.pressed.connect(func() -> void: meeting_pressed.emit())
	_repair.pressed.connect(func() -> void: repair_pressed.emit(str(_actions.get("repair", ""))))
	_report.pressed.connect(func() -> void: report_pressed.emit(str(_actions.get("reportBodyId", ""))))
	_takedown.pressed.connect(_on_takedown)
	# Tasks are held in the world with E, so the button presses that very key.
	_use.pressed.connect(func() -> void: TouchControls.press_key(KEY_E, true))
	_use.released.connect(func() -> void: TouchControls.press_key(KEY_E, false))


func _add(icon_name: String, tone: Color, key: String, caption: String) -> ActionButton:
	var button: ActionButton = ActionButton.new(icon_name, 72, tone)
	button.key = key
	button.set_meta("key", key)
	button.caption = caption
	button.custom_minimum_size.x = 96
	button.visible = false
	add_child(button)
	return button


func set_style(side: float, show_keys: bool) -> void:
	for child: Node in get_children():
		var button: ActionButton = child as ActionButton
		button.set_side(side)
		button.custom_minimum_size.x = maxf(side + 10.0, 92.0)
		button.key = str(button.get_meta("key")) if show_keys else ""


func set_role(role_info: Dictionary) -> void:
	_is_chaos = str(role_info.get("team", "")) == "chaos_agents"
	var raw: Variant = role_info.get("abilityId", "")
	_ability_id = str(raw) if raw != null else ""
	_ability.caption = str(role_info.get("abilityLabel", ""))
	_ability.icon_id = "ab_" + _ability_id
	_ability.tooltip_text = str(role_info.get("abilityHint", ""))
	_refresh()


func set_private_state(state: Dictionary) -> void:
	_takedown_left = float(state.get("takedownCooldownRemaining", 0.0))
	_ability_used = bool(state.get("abilityUsed", false))
	_refresh()


func set_alive(alive: bool) -> void:
	if alive != _alive:
		_alive = alive
		_refresh()


func set_actions(actions: Dictionary) -> void:
	_actions = actions
	_refresh()


func set_task(task_id: String, title: String, progress: float, holding: bool) -> void:
	_use.visible = task_id != ""
	if task_id == "":
		_use.set_progress(-1.0)
		return
	_use.icon_id = "task_" + task_id
	_use.caption = title
	_use.set_progress(progress if holding or progress > 0.0 else -1.0)


func _refresh() -> void:
	var target: String = str(_actions.get("takedownTargetId", ""))
	_takedown.visible = _is_chaos and _alive
	_takedown.set_cooldown(_takedown_left, TAKEDOWN_COOLDOWN)
	_takedown.dimmed = target == ""
	_takedown.caption = str(_actions.get("takedownTargetName", "")) if target != "" else "Force-Reboot"
	_report.visible = str(_actions.get("reportBodyId", "")) != ""
	var exits: Array = _actions.get("vents", [])
	for i: int in _vents.size():
		_vents[i].visible = i < exits.size()
		if i < exits.size():
			_vents[i].caption = str(exits[i]["room"])
			_vents[i].custom_minimum_size.x = maxf(_vents[i].custom_minimum_size.x, _vents[i].caption_width() + 12.0)
	_repair.visible = str(_actions.get("repair", "")) != ""
	_meeting.visible = bool(_actions.get("meeting", false))
	_ability.visible = _ability_id != "" and _alive
	_ability.enabled = not _ability_used
	_ability.dimmed = _ability_used


func use_ability() -> void:
	if _ability.visible and not _ability_used:
		_on_ability()


func _on_ability() -> void:
	UiKit.click()
	ability_pressed.emit()


func _on_vent(index: int) -> void:
	var exits: Array = _actions.get("vents", [])
	if index < exits.size():
		vent_pressed.emit(str(exits[index]["id"]))


func _on_takedown() -> void:
	if _takedown_left > 0.05:
		hint_requested.emit("Force-Reboot lädt noch %d Sekunden." % ceili(_takedown_left))
	elif str(_actions.get("takedownTargetId", "")) == "":
		hint_requested.emit("Für einen Force-Reboot musst du direkt neben jemandem stehen.")
	else:
		takedown_pressed.emit(str(_actions["takedownTargetId"]))
