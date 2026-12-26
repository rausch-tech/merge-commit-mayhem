class_name RoleReveal
extends Control

# "Who am I this time?" A short curtain, then the badge lands with a thud. At the
# start of a round it also bridges the rest of the loading time.

signal closed

const GROUP: StringName = &"role_reveal"
const AUTO_CLOSE: float = 9.0
# At least this long after loading, so nobody is thrown in without warning.
const AFTER_LOADING: float = 1.5

var _clock: float = 0.0
var _team_tone: Color = UiTheme.SHIP
var _rays: Control
var _badge: TextureRect
var _card: Control
var _pinned: bool = false
var _mates: HBoxContainer
var _go: Button
var _meter: MeterBar
var _loading: bool = false


func _init(role_info: Dictionary, pinned: bool = false) -> void:
	_pinned = pinned
	_loading = not pinned and ShaderWarmup.loading()
	add_to_group(GROUP)
	_team_tone = UiTheme.team_color(str(role_info.get("team", "")))
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(UiKit.shade(0.95))
	_rays = Control.new()
	_rays.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rays.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rays.draw.connect(_draw_rays)
	add_child(_rays)
	_card = CenterContainer.new()
	_card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_card)
	var line: HBoxContainer = UiKit.row(30)
	_card.add_child(line)
	_badge = UiKit.icon("role_" + str(role_info.get("role", "developer")), 230)
	_badge.pivot_offset = Vector2(115, 115)
	line.add_child(_badge)
	line.add_child(_build_text(role_info))


func _build_text(role_info: Dictionary) -> Control:
	var chaos: bool = str(role_info.get("team", "")) == "chaos_agents"
	var column: VBoxContainer = UiKit.column(6)
	column.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	column.custom_minimum_size = Vector2(450, 0)
	column.add_child(UiKit.label("Du gehörst zum Chaos" if chaos else "Du gehörst zum Release-Team", UiTheme.LEAD, _team_tone))
	column.add_child(UiKit.display(UiText.role(str(role_info.get("role", "")), str(role_info.get("title", ""))), 52))
	var blurb: String = str(role_info.get("shortBlurb", role_info.get("description", "")))
	column.add_child(_wide(blurb, 19, UiTheme.SNOW))
	var goal: String = "Sabotiere das Release und lass dich nicht erwischen. Läuft ein Meltdown durch, gewinnt ihr."
	if not chaos:
		goal = "Erledige deine drei Aufgaben, halte die Pipeline am Leben und finde heraus, wer hier alles kaputt macht."
	column.add_child(_wide(goal, 17, UiTheme.MIST))
	_mates = UiKit.row(14)
	_mates.visible = false
	column.add_child(_mates)
	var skills: Array = []
	for id: Variant in role_info.get("strengthCategories", []):
		skills.append(str(UiText.CATEGORIES.get(str(id), str(id))))
	if not skills.is_empty():
		column.add_child(_wide("Schnell bei: %s" % ", ".join(skills), 17, UiTheme.SHIP))
	var ability: Variant = role_info.get("abilityLabel", "")
	if ability != null and str(ability) != "":
		column.add_child(_wide("Fähigkeit, einmal pro Runde: %s. %s" % [ability, role_info.get("abilityHint", "")], 17, UiTheme.EMBER))
	var line: HBoxContainer = UiKit.row(14)
	column.add_child(line)
	_go = UiKit.button("Zurück" if _pinned else "Los", "PrimaryButton", dismiss)
	_go.custom_minimum_size = Vector2(150, 0)
	line.add_child(_go)
	if _loading:
		_go.disabled = true
		_go.text = "Büro lädt"
		_meter = MeterBar.new(UiTheme.EMBER, 12, Vector2(230, 16))
		_meter.set_value(ShaderWarmup.progress() * 100.0, true)
		line.add_child(_meter)
	return column


# Chaos only: who else is in on it. Arrives a moment after the role itself.
func show_mates(mates: Array) -> void:
	UiKit.clear(_mates)
	_mates.visible = not mates.is_empty()
	for mate: Dictionary in mates:
		var portrait: Portrait = Portrait.new(54)
		_mates.add_child(portrait)
		portrait.show_player(mate)
		var text: VBoxContainer = UiKit.column(-2)
		text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		text.add_child(UiKit.label("Steckt mit dir unter einer Decke", UiTheme.SMALL, UiTheme.MIST))
		text.add_child(UiKit.label(str(mate.get("name", "?")), UiTheme.LEAD, UiTheme.CHAOS))
		_mates.add_child(text)


func _wide(content: String, points: int, tone: Color) -> Label:
	var node: Label = UiKit.text(content, points, tone)
	node.custom_minimum_size = Vector2(450, 0)
	return node


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	modulate.a = 0.0
	_badge.scale = Vector2(2.4, 2.4)
	_badge.rotation = -0.35
	var tween: Tween = create_tween()
	tween.set_parallel(true)
	tween.tween_property(self, "modulate:a", 1.0, 0.18)
	tween.tween_property(_badge, "scale", Vector2.ONE, 0.42).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(_badge, "rotation", 0.0, 0.42).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _process(delta: float) -> void:
	_clock += delta
	_rays.queue_redraw()
	if _loading:
		_follow_loading()
	elif not _pinned and _clock > AUTO_CLOSE:
		dismiss()


func _follow_loading() -> void:
	_meter.set_value(ShaderWarmup.progress() * 100.0)
	if ShaderWarmup.loading():
		return
	_loading = false
	_clock = clampf(_clock, 1.2, AUTO_CLOSE - AFTER_LOADING)
	_go.disabled = false
	_go.text = "Los"
	_meter.visible = false


func _gui_input(event: InputEvent) -> void:
	var click: InputEventMouseButton = event as InputEventMouseButton
	if click != null and click.pressed and _clock > 0.8 and not _loading:
		dismiss()


# Walking off is as good as a click: the round is already running.
func _input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if key == null or not key.pressed or key.echo or _clock < 1.2 or _loading:
		return
	dismiss()
	if key.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()


func dismiss() -> void:
	if is_queued_for_deletion():
		return
	set_process(false)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	closed.emit()
	var tween: Tween = create_tween()
	tween.tween_property(self, "modulate:a", 0.0, 0.22)
	tween.tween_callback(queue_free)


func _draw_rays() -> void:
	var center: Vector2 = _badge.get_global_rect().get_center() if _badge.size.x > 0.0 else size * 0.5
	center = _rays.get_global_transform().affine_inverse() * center
	var reach: float = size.length()
	var count: int = 14
	for i: int in count:
		var a: float = TAU * i / count + _clock * 0.12
		var b: float = a + TAU / count * 0.5
		_rays.draw_colored_polygon(
			PackedVector2Array([center, center + Vector2.from_angle(a) * reach, center + Vector2.from_angle(b) * reach]),
			Color(_team_tone, 0.1)
		)
