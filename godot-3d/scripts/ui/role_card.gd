class_name RoleCard
extends PanelContainer

# Bottom left: who am I, how much coffee is left. A click shows the full role.

signal opened

var _badge: TextureRect
var _title: Label
var _team: Label
var _mug: CoffeeGauge
var _text: VBoxContainer


func _init() -> void:
	add_theme_stylebox_override("panel", UiTheme.glass())
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	tooltip_text = "Deine Rolle ansehen"
	var line: HBoxContainer = UiKit.row(10)
	add_child(line)
	_mug = CoffeeGauge.new(58)
	line.add_child(_mug)
	_badge = UiKit.icon("badge_developer", 50)
	line.add_child(_badge)
	_text = UiKit.column(-2)
	_text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(_text)
	_title = UiKit.label("", UiTheme.BODY)
	_text.add_child(_title)
	_team = UiKit.label("", 15)
	_text.add_child(_team)


func set_compact(compact: bool) -> void:
	_text.visible = not compact
	_mug.custom_minimum_size = Vector2(44, 44) if compact else Vector2(58, 58)
	_badge.custom_minimum_size = Vector2(40, 40) if compact else Vector2(50, 50)
	reset_size()


func set_role(role_info: Dictionary) -> void:
	var team: String = str(role_info.get("team", ""))
	_badge.texture = UiKit.icon_texture("badge_" + str(role_info.get("role", "developer")))
	_title.text = UiText.role(str(role_info.get("role", "")), str(role_info.get("title", "")))
	_team.text = "Chaos" if team == "chaos_agents" else "Release-Team"
	_team.add_theme_color_override("font_color", UiTheme.team_color(team))


func set_coffee(value: float, maximum: float) -> void:
	_mug.set_energy(value, maximum)


func _gui_input(event: InputEvent) -> void:
	var click: InputEventMouseButton = event as InputEventMouseButton
	if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
		UiKit.click()
		opened.emit()
		accept_event()
