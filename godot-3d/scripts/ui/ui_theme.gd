class_name UiTheme
extends RefCounted

# Shared look of the whole client: cut-corner stickers with a thick ink
# outline, taken from the game logo. Lava orange is reserved for danger.

const INK: Color = Color("130d26")
const NIGHT: Color = Color("241c44")
const SHELF: Color = Color("382e63")
const EDGE: Color = Color("54478c")
const MIST: Color = Color("b3aad8")
const SNOW: Color = Color("f6f4ff")
const LAVA: Color = Color("ff5a1f")
const EMBER: Color = Color("ffc02e")
const SHIP: Color = Color("3ddc97")
const CHAOS: Color = Color("ff4580")
const SKY: Color = Color("5cb8ff")
const GHOST: Color = Color("c3b4ff")
const PAPER: Color = Color("f3e9d2")
const PAPER_INK: Color = Color("3a2d1e")

const SMALL: int = 14
const BODY: int = 17
const LEAD: int = 21
const TITLE: int = 30
const HERO: int = 54

const FONT_DISPLAY: FontFile = preload("res://assets/fonts/aileron_black_italic.otf")
const FONT_BOLD: FontFile = preload("res://assets/fonts/vegur_bold.otf")
const FONT_TEXT: FontFile = preload("res://assets/fonts/vegur_regular.otf")

# Below this many logical pixels in height the HUD drops to its phone layout.
const COMPACT_HEIGHT: float = 560.0

static var _theme: Theme


static func get_theme() -> Theme:
	if _theme == null:
		_theme = _build()
	return _theme


static func team_color(team: String) -> Color:
	match team:
		"release_team":
			return SHIP
		"chaos_agents":
			return CHAOS
	return MIST


# The window keeps its aspect free and small screens get larger controls.
static func fit_window(win: Window) -> void:
	if not win.has_meta("ui_fitted"):
		win.set_meta("ui_fitted", true)
		win.size_changed.connect(fit_window.bind(win))
	win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	var ratio: float = maxf(1.0, DisplayServer.screen_get_scale()) if OS.has_feature("web") else 1.0
	var view: Vector2 = Vector2(win.size) / ratio
	var fit: float = minf(view.x / 1280.0, view.y / 720.0)
	if fit <= 0.0:
		return
	win.content_scale_factor = clampf(0.86 / fit, 1.0, 1.7)


static func box(
	bg: Color,
	border: Color = INK,
	width: int = 3,
	cut: int = 9,
	pad: Vector2 = Vector2(14, 10),
	lip: int = 0
) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(width)
	style.set_corner_radius_all(cut)
	style.corner_detail = 1
	style.content_margin_left = pad.x
	style.content_margin_right = pad.x
	style.content_margin_top = pad.y
	style.content_margin_bottom = pad.y
	if lip > 0:
		style.shadow_color = INK
		style.shadow_size = 1
		style.shadow_offset = Vector2(0, lip)
	return style


static func glass(alpha: float = 0.82) -> StyleBoxFlat:
	return box(Color(INK, alpha), Color(INK, minf(1.0, alpha + 0.1)), 2, 8, Vector2(12, 8))


static func _build() -> Theme:
	# The web build has no system fonts to fall back on.
	for font: FontFile in [FONT_DISPLAY, FONT_BOLD, FONT_TEXT]:
		font.fallbacks = [ThemeDB.fallback_font]
	# The black italic sets its words too close together for headlines.
	FONT_DISPLAY.set_extra_spacing(0, TextServer.SPACING_SPACE, 5)
	var t: Theme = Theme.new()
	t.default_font = FONT_BOLD
	t.default_font_size = BODY

	t.set_color("font_color", "Label", SNOW)
	t.set_constant("line_spacing", "Label", 1)
	t.set_font("normal_font", "RichTextLabel", FONT_TEXT)
	t.set_font("bold_font", "RichTextLabel", FONT_BOLD)
	t.set_font_size("normal_font_size", "RichTextLabel", BODY)
	t.set_font_size("bold_font_size", "RichTextLabel", BODY)
	t.set_color("default_color", "RichTextLabel", SNOW)

	t.set_stylebox("panel", "PanelContainer", box(NIGHT, INK, 3, 14, Vector2(18, 16), 5))
	_button(t, "Button", SHELF, SNOW)
	_button(t, "PrimaryButton", EMBER, INK)
	_button(t, "LavaButton", LAVA, SNOW)
	_button(t, "ShipButton", SHIP, INK)
	_quiet_button(t)

	for state: String in ["normal", "read_only"]:
		t.set_stylebox(state, "LineEdit", box(INK, EDGE, 2, 7, Vector2(12, 9)))
	t.set_stylebox("focus", "LineEdit", box(Color(0, 0, 0, 0), EMBER, 2, 7, Vector2(12, 9)))
	t.set_color("font_color", "LineEdit", SNOW)
	t.set_color("font_placeholder_color", "LineEdit", Color(MIST, 0.75))
	t.set_color("caret_color", "LineEdit", EMBER)
	t.set_color("selection_color", "LineEdit", Color(LAVA, 0.6))

	for bar: String in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", bar, box(Color(INK, 0.6), INK, 0, 3, Vector2(4, 4)))
		for state: String in ["grabber", "grabber_highlight", "grabber_pressed"]:
			var grab: Color = EDGE if state == "grabber" else MIST
			t.set_stylebox(state, bar, box(grab, INK, 0, 3, Vector2(4, 4)))

	t.set_stylebox("slider", "HSlider", box(INK, EDGE, 2, 4, Vector2(4, 5)))
	t.set_stylebox("grabber_area", "HSlider", box(EMBER, INK, 2, 4, Vector2(4, 5)))
	t.set_stylebox("grabber_area_highlight", "HSlider", box(EMBER.lightened(0.2), INK, 2, 4, Vector2(4, 5)))
	var knob: ImageTexture = _knob()
	for state: String in ["grabber", "grabber_highlight", "grabber_disabled"]:
		t.set_icon(state, "HSlider", knob)
	t.set_stylebox("separator", "HSeparator", box(EDGE, EDGE, 0, 0, Vector2(0, 1)))
	return t


static func _button(t: Theme, type: String, bg: Color, fg: Color) -> void:
	if type != "Button":
		t.set_type_variation(type, "Button")
	var pad: Vector2 = Vector2(18, 9)
	t.set_stylebox("normal", type, box(bg, INK, 3, 9, pad, 4))
	t.set_stylebox("hover", type, box(bg.lightened(0.16), INK, 3, 9, pad, 4))
	var down: StyleBoxFlat = box(bg.darkened(0.14), INK, 3, 9, pad, 1)
	down.content_margin_top += 3
	down.content_margin_bottom -= 3
	t.set_stylebox("pressed", type, down)
	t.set_stylebox("disabled", type, box(bg.lerp(NIGHT, 0.72), INK, 3, 9, pad, 2))
	var ring: StyleBoxFlat = box(Color(0, 0, 0, 0), SNOW, 3, 10, pad)
	ring.set_expand_margin_all(3)
	t.set_stylebox("focus", type, ring)
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		t.set_color(state, type, fg)
	t.set_color("font_disabled_color", type, Color(MIST, 0.65))
	t.set_font("font", type, FONT_BOLD)
	t.set_font_size("font_size", type, BODY)


static func _quiet_button(t: Theme) -> void:
	t.set_type_variation("QuietButton", "Button")
	var pad: Vector2 = Vector2(10, 6)
	t.set_stylebox("normal", "QuietButton", box(Color(INK, 0.0), Color(INK, 0.0), 0, 6, pad))
	t.set_stylebox("hover", "QuietButton", box(Color(SHELF, 0.9), INK, 0, 6, pad))
	t.set_stylebox("pressed", "QuietButton", box(INK, INK, 0, 6, pad))
	t.set_stylebox("disabled", "QuietButton", box(Color(INK, 0.0), INK, 0, 6, pad))
	t.set_stylebox("focus", "QuietButton", box(Color(0, 0, 0, 0), SNOW, 2, 6, pad))
	t.set_color("font_color", "QuietButton", MIST)
	t.set_color("font_hover_color", "QuietButton", SNOW)
	t.set_color("font_pressed_color", "QuietButton", EMBER)
	t.set_color("font_focus_color", "QuietButton", SNOW)
	t.set_font_size("font_size", "QuietButton", BODY)


static func _knob() -> ImageTexture:
	var img: Image = Image.create(18, 26, false, Image.FORMAT_RGBA8)
	img.fill(INK)
	img.fill_rect(Rect2i(3, 3, 12, 20), SNOW)
	return ImageTexture.create_from_image(img)
