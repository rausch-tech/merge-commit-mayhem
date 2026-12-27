class_name HudCache
extends TextureRect

# The interface around the edges is about eighty draw calls, a third of all the
# work per frame on a laptop, and changes a few times per second. So its canvas
# is drawn into a picture of its own now and then, and every frame only shows
# that picture. The controls stay where they are in the scene tree: layout,
# mouse and keyboard notice nothing.

const REFRESH_SEC: float = 0.2
# While something moves in there or the mouse is around.
const LIVELY_SEC: float = 0.033

var _layer: CanvasLayer
var _view: SubViewport
var _wait: float = 0.0
var _lively: float = 0.0


func _init(layer: CanvasLayer) -> void:
	name = "HudCache"
	_layer = layer
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	# Drawing onto nothing leaves colours multiplied by their alpha.
	var blend := CanvasItemMaterial.new()
	blend.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
	material = blend


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_view = SubViewport.new()
	_view.disable_3d = true
	_view.transparent_bg = true
	_view.gui_disable_input = true
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_view)
	texture = _view.get_texture()
	get_viewport().size_changed.connect(refresh)
	_take_over.call_deferred()


# Late, because the layer still sorts itself into the main view at first.
func _take_over() -> void:
	RenderingServer.viewport_remove_canvas(get_viewport().get_viewport_rid(), _layer.get_canvas())
	RenderingServer.viewport_attach_canvas(_view.get_viewport_rid(), _layer.get_canvas())
	refresh()


# The next frame draws the interface again.
func refresh() -> void:
	_wait = 0.0


# Draws it often enough for a movement of that length.
func wake(seconds: float = 0.4) -> void:
	_lively = maxf(_lively, seconds)
	_wait = minf(_wait, LIVELY_SEC)


func _input(event: InputEvent) -> void:
	if event is InputEventMouse or event is InputEventScreenTouch:
		wake(0.25)


func _process(delta: float) -> void:
	_wait -= delta
	_lively -= delta
	if _wait > 0.0 or not is_visible_in_tree():
		return
	_wait = LIVELY_SEC if _lively > 0.0 else REFRESH_SEC
	var root: Viewport = get_viewport()
	var pixels: Vector2i = get_window().size
	if _view.size != pixels:
		_view.size = pixels
	RenderingServer.viewport_set_global_canvas_transform(_view.get_viewport_rid(), root.get_final_transform())
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE
