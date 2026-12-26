class_name LoadingCover
extends CanvasLayer

# Covers the switch from the lobby to the office while the world is built. The
# role reveal takes over as soon as it is there and shows the rest of the way.

const HUD_GROUP: StringName = &"hud"
const GIVE_UP_AFTER: float = 45.0

var _age: float = 0.0
var _leaving: bool = false
var _root: Control
var _meter: MeterBar


func _ready() -> void:
	layer = 90
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.theme = UiTheme.get_theme()
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)
	var backdrop: LavaBackdrop = LavaBackdrop.new()
	backdrop.office_x = 0.5
	_root.add_child(backdrop)
	var column: VBoxContainer = UiKit.column(6)
	_root.add_child(column)
	UiKit.pin(column, 0.5, 0.08, Vector2.ZERO)
	var title: Label = UiKit.display("Die Schicht beginnt", 44)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	var joke: Label = UiKit.label(UiText.JOKES.pick_random(), UiTheme.LEAD, UiTheme.SNOW)
	joke.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	joke.add_theme_constant_override("outline_size", 7)
	joke.add_theme_color_override("font_outline_color", UiTheme.INK)
	column.add_child(joke)
	_meter = MeterBar.new(UiTheme.EMBER, 16, Vector2(360, 18))
	_meter.set_value(ShaderWarmup.progress() * 100.0, true)
	_root.add_child(_meter)
	UiKit.pin(_meter, 0.5, 0.9, Vector2.ZERO)


func _process(delta: float) -> void:
	_age += delta
	_meter.set_value(ShaderWarmup.progress() * 100.0)
	if _leaving or _age < 0.4 or (not _world_is_up() and _age < GIVE_UP_AFTER):
		return
	_leaving = true
	var tween: Tween = create_tween()
	tween.tween_property(_root, "modulate:a", 0.0, 0.35)
	tween.tween_callback(queue_free)


func _world_is_up() -> bool:
	if get_tree().get_nodes_in_group(HUD_GROUP).is_empty():
		return false
	return not ShaderWarmup.loading() or not get_tree().get_nodes_in_group(RoleReveal.GROUP).is_empty()
