class_name DoneStamp
extends CanvasLayer

# Rubber stamp over the screen after a finished task. Frees itself.

var _title: String


func _init(title: String) -> void:
	_title = title
	layer = 61


func _ready() -> void:
	var root: Control = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.theme = UiTheme.get_theme()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(center)
	var card: PanelContainer = UiKit.panel(UiTheme.box(UiTheme.SHIP, UiTheme.INK, 5, 14, Vector2(34, 12), 6))
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(card)
	var column: VBoxContainer = UiKit.column(-4)
	card.add_child(column)
	for part: Label in [UiKit.display("Erledigt", 50), UiKit.label(_title, 18, UiTheme.INK)]:
		part.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		column.add_child(part)
	await get_tree().process_frame
	card.pivot_offset = card.size * 0.5
	card.rotation = -0.07
	card.scale = Vector2(1.9, 1.9)
	var tween: Tween = create_tween()
	tween.tween_property(card, "scale", Vector2.ONE, 0.17).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_interval(0.65)
	tween.tween_property(root, "modulate:a", 0.0, 0.25)
	tween.tween_callback(queue_free)
