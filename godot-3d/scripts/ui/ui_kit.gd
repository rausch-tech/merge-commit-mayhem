class_name UiKit
extends RefCounted

# Small factories so the screens read like layouts, not like node plumbing.

const ICON_DIR: String = "res://assets/ui/icons/%s.png"

static var _icons: Dictionary = {}


static func icon_texture(id: String) -> Texture2D:
	if not _icons.has(id):
		var path: String = ICON_DIR % id
		_icons[id] = load(path) if ResourceLoader.exists(path) else null
	return _icons[id]


static func icon(id: String, size: float) -> TextureRect:
	var rect: TextureRect = TextureRect.new()
	rect.texture = icon_texture(id)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.custom_minimum_size = Vector2(size, size)
	rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect


static func label(text: String, size: int = UiTheme.BODY, color: Color = UiTheme.SNOW) -> Label:
	var node: Label = Label.new()
	node.text = text
	node.add_theme_font_size_override("font_size", size)
	node.add_theme_color_override("font_color", color)
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return node


static func text(content: String, size: int = UiTheme.BODY, color: Color = UiTheme.SNOW) -> Label:
	var node: Label = label(content, size, color)
	node.add_theme_font_override("font", UiTheme.FONT_TEXT)
	node.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return node


static func display(content: String, size: int, color: Color = UiTheme.SNOW, outline: int = -1) -> Label:
	var node: Label = label(content, size, color)
	node.add_theme_font_override("font", UiTheme.FONT_DISPLAY)
	node.add_theme_constant_override("outline_size", outline if outline >= 0 else maxi(6, size / 4))
	node.add_theme_color_override("font_outline_color", UiTheme.INK)
	return node


static func button(caption: String, variant: String, action: Callable) -> Button:
	var node: Button = Button.new()
	node.text = caption
	if variant != "":
		node.theme_type_variation = variant
	node.pressed.connect(click)
	node.pressed.connect(action)
	return node


static func panel(style: StyleBox = null) -> PanelContainer:
	var node: PanelContainer = PanelContainer.new()
	if style != null:
		node.add_theme_stylebox_override("panel", style)
	return node


static func column(gap: int = 8) -> VBoxContainer:
	var node: VBoxContainer = VBoxContainer.new()
	node.add_theme_constant_override("separation", gap)
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return node


static func row(gap: int = 8) -> HBoxContainer:
	var node: HBoxContainer = HBoxContainer.new()
	node.add_theme_constant_override("separation", gap)
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return node


static func grow() -> Control:
	var node: Control = Control.new()
	node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	node.size_flags_vertical = Control.SIZE_EXPAND_FILL
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return node


static func scroll(content: Control) -> ScrollContainer:
	var node: ScrollContainer = ScrollContainer.new()
	node.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	node.size_flags_vertical = Control.SIZE_EXPAND_FILL
	node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	node.add_child(content)
	return node


static func shade(alpha: float = 0.6) -> ColorRect:
	var node: ColorRect = ColorRect.new()
	node.color = Color(UiTheme.INK, alpha)
	node.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	node.mouse_filter = Control.MOUSE_FILTER_STOP
	return node


static func clear(parent: Node) -> void:
	for child: Node in parent.get_children():
		parent.remove_child(child)
		child.queue_free()


# Pin `node` to one of the nine anchor points and let its content size it.
static func pin(node: Control, h: float, v: float, offset: Vector2) -> void:
	node.anchor_left = h
	node.anchor_right = h
	node.anchor_top = v
	node.anchor_bottom = v
	node.grow_horizontal = _grow_for(h)
	node.grow_vertical = _grow_for(v)
	node.offset_left = offset.x
	node.offset_right = offset.x
	node.offset_top = offset.y
	node.offset_bottom = offset.y


static func _grow_for(anchor: float) -> Control.GrowDirection:
	if anchor <= 0.01:
		return Control.GROW_DIRECTION_END
	if anchor >= 0.99:
		return Control.GROW_DIRECTION_BEGIN
	return Control.GROW_DIRECTION_BOTH


static func click() -> void:
	sound("ui_click")


static func sound(id: String) -> void:
	var sfx: Node = _sfx()
	if sfx != null and sfx.has_method("play"):
		sfx.call("play", StringName(id))


static func music(state: String) -> void:
	var sfx: Node = _sfx()
	if sfx != null and sfx.has_method("set_music_state"):
		sfx.call("set_music_state", StringName(state))


static func _sfx() -> Node:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null("Sfx") if tree != null else null


static func clock(seconds: int) -> String:
	var s: int = maxi(0, seconds)
	return "%d:%02d" % [s / 60, s % 60]


static func parse_color(hex: String) -> Color:
	return Color(hex) if hex.is_valid_html_color() else UiTheme.MIST
