class_name SabotageBar
extends HBoxContainer

# Chaos only. Each button knows its cooldown and which device it needs; away
# from that device it is dimmed and a click says where to go.

signal sabotage_pressed(sabotage_id: String)
signal hint_requested(message: String)

const TRIGGER_RADIUS: float = 60.0

var side: float = 58.0

var _buttons: Dictionary = {}
var _anchors: Dictionary = {}
var _hints: Dictionary = {}
var _totals: Dictionary = {}
var _position: Vector2 = Vector2(-9999, -9999)


func _init() -> void:
	add_theme_constant_override("separation", 2)
	alignment = BoxContainer.ALIGNMENT_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_available(ids: Array) -> void:
	if _buttons.keys() == ids:
		return
	UiKit.clear(self)
	_buttons.clear()
	for raw: Variant in ids:
		var id: String = str(raw)
		var button: ActionButton = ActionButton.new("sab_" + id, side, UiTheme.LAVA if id == "prod_meltdown" else UiTheme.CHAOS)
		button.caption = UiText.sabotage(id)
		button.custom_minimum_size.x = maxf(side + 10.0, 92.0)
		button.pressed.connect(_on_pressed.bind(id))
		add_child(button)
		_buttons[id] = button


func set_side(value: float) -> void:
	side = value
	for button: ActionButton in _buttons.values():
		button.set_side(value)
		button.custom_minimum_size.x = maxf(value + 10.0, 92.0)


func set_local_position(at: Vector2) -> void:
	_position = at
	for id: String in _buttons:
		(_buttons[id] as ActionButton).dimmed = not _in_reach(id)


func apply_sabotages(sabotages: Array, active: bool) -> void:
	for entry: Dictionary in sabotages:
		var id: String = str(entry.get("id", ""))
		if not _buttons.has(id):
			continue
		_anchors[id] = entry.get("triggerAnchors", [])
		_hints[id] = str(entry.get("objectHint", ""))
		var left: float = float(entry.get("cooldownRemaining", 0.0))
		# The full length is not on the wire; the highest value seen is it.
		if left <= 0.0:
			_totals[id] = 0.0
		_totals[id] = maxf(float(_totals.get(id, 0.0)), left)
		var button: ActionButton = _buttons[id]
		button.set_cooldown(left, float(_totals[id]))
		button.enabled = active and not bool(entry.get("active", false))


func _in_reach(id: String) -> bool:
	var anchors: Array = _anchors.get(id, [])
	if anchors.is_empty():
		return true
	for anchor: Dictionary in anchors:
		if _position.distance_to(Vector2(float(anchor.get("x", 0)), float(anchor.get("y", 0)))) <= TRIGGER_RADIUS:
			return true
	return false


func _on_pressed(id: String) -> void:
	var button: ActionButton = _buttons[id]
	if button._cooldown > 0.05:
		hint_requested.emit("%s lädt noch %d Sekunden." % [UiText.sabotage(id), ceili(button._cooldown)])
	elif button.dimmed:
		var where: String = str(_hints.get(id, ""))
		hint_requested.emit("%s geht nur hier: %s" % [UiText.sabotage(id), where if where != "" else UiText.sabotage_where(id)])
	else:
		UiKit.click()
		sabotage_pressed.emit(id)
