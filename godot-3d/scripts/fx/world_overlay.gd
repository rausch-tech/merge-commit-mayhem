class_name WorldOverlay
extends CanvasLayer

# Screen space layer between world and HUD: name plates, emotes, typing dots,
# key hints and edge arrows. One canvas item, always pixel sharp.

const LAYER: int = 0

var view: WorldOverlayView

func _init() -> void:
	name = "WorldOverlay"
	layer = LAYER
	view = WorldOverlayView.new()
	view.set_anchors_preset(Control.PRESET_FULL_RECT)
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(view)
