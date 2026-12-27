class_name WorldOverlayView
extends Control

const EDGE: Vector2 = Vector2(74, 92)
const MELT: Color = Color("ff8a1f")
const LATCHED: Color = Color("3dffb0")
const ALARM: Color = Color("ff4a3a")

var camera: Camera3D
var players: PlayerSync
var bodies: BodiesFx
var meltdown: MeltdownFx
var interactables: Interactables
var task_progress: float = 0.0
var task_holding: bool = false
# Set by world.gd: key label -> world position of the thing it triggers.
var hint_key: String = ""
var hint_pos: Vector3 = Vector3.ZERO
var show_names: bool = true
var plates: NamePlates

var _font: Font
var _t: float = 0.0
var _bubble: StyleBoxFlat
var _key: StyleBoxFlat
var _tag: StyleBoxFlat
var _obstacles: Array[Rect2] = []
# Own name plate and key cap of this frame. Caps and markers stay above them.
var _own: Rect2 = Rect2()

func _init() -> void:
	_font = pick_font()
	plates = NamePlates.new(_font)

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_bubble = box(Color(0.96, 0.97, 1.0, 0.97), 12)
	_tag = box(Color(0.03, 0.05, 0.20, 0.85), 5)
	_key = box(Color("f4f6fb"), 6)
	_key.border_width_bottom = 3
	_key.border_color = Color("9aa4ba")

static func pick_font() -> Font:
	for path in ["res://assets/fonts/vegur_bold.otf"]:
		if ResourceLoader.exists(path):
			return load(path)
	return ThemeDB.fallback_font

static func box(col: Color, radius: int) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = col
	b.set_corner_radius_all(radius)
	b.anti_aliasing_size = 0.8
	return b

func _process(delta: float) -> void:
	_t += delta
	queue_redraw()

func _draw() -> void:
	if camera == null or players == null or not camera.is_inside_tree():
		return
	_obstacles.clear()
	var me: Character = players.local()
	_own = plates.home_rect(me, camera) if me != null and show_names else Rect2()
	if hint_key != "":
		_obstacles.append(_hint_rect().grow(8.0))
	if bodies != null:
		for b in bodies.bodies:
			_body_tag(b)
	if show_names:
		plates.update(players, camera, size, _obstacles, get_process_delta_time())
		plates.draw(self, _t, _emote)
	if hint_key != "":
		_hint()
	_arrows()

func _screen(p: Vector3) -> Vector2:
	return camera.unproject_position(p)

func _text(pos: Vector2, text: String, fs: int, col: Color, outline: int = 4) -> void:
	if outline > 0:
		draw_string_outline(_font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, outline, Color(0.01, 0.015, 0.03, 0.9 * col.a))
	draw_string(_font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)

func _emote(ch: Character, at: Vector2) -> void:
	# Pop in with a small overshoot, fade out at the end of the 2.5 s.
	var x: float = clampf(ch.emote_age / 0.22, 0.0, 1.0)
	var pop: float = 1.0 + 2.2 * pow(x - 1.0, 3.0) + 1.2 * pow(x - 1.0, 2.0)
	var size_: float = 42.0 * maxf(pop, 0.05)
	var bob: float = sin(_t * 4.0) * 1.5
	var c := Vector2(at.x, at.y - 8.0 - size_ * 0.5 + bob)
	draw_style_box(_bubble, Rect2(c - Vector2(size_, size_) * 0.5, Vector2(size_, size_)))
	draw_colored_polygon(PackedVector2Array([c + Vector2(-5, size_ * 0.5 - 1.0), c + Vector2(5, size_ * 0.5 - 1.0), c + Vector2(0, size_ * 0.5 + 7.0)]), _bubble.bg_color)
	EmoteIcons.draw(self, ch.emote, c, size_ * 0.74)

func _body_tag(b: Dictionary) -> void:
	var p: Vector2 = _screen(Protocol.server_to_world(float(b.get("x", 0)), float(b.get("y", 0))) + Vector3(0, 1.15, 0))
	if p.x < -100.0 or p.x > size.x + 100.0 or p.y < -40.0 or p.y > size.y + 40.0:
		return
	var who: String = str(b.get("victimName", "?"))
	var tick: int = int(_t * 8.0)
	var off := Vector2.ZERO
	if tick % 11 == 0 or tick % 17 == 0:
		off = Vector2(3.0 if tick % 2 == 0 else -3.0, 0)
	_obstacles.append(Rect2(p.x - 44.0, p.y - 30.0, 88.0, 32.0))
	var line: String = "core dumped"
	var w1: float = _font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	var w2: float = _font.get_string_size(who, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	var w: float = maxf(w1, w2) + 16.0
	draw_style_box(_tag, Rect2(p.x - w * 0.5, p.y - 32.0, w, 37.0))
	_text(p + Vector2(-w1 * 0.5, -16) + off + Vector2(1.5, 0), line, 15, Color(1.0, 0.1, 0.35, 0.7), 0)
	_text(p + Vector2(-w1 * 0.5, -16) + off, line, 15, Color(0.60, 0.94, 1.0), 0)
	_text(p + Vector2(-w2 * 0.5, -1), who, 13, Color(1, 1, 1, 0.95), 0)

func _hint_rect() -> Rect2:
	var p: Vector2 = _screen(hint_pos)
	var me: Character = players.local() if players != null else null
	if me != null and me.emote != "":
		p.x += 62.0   # next to the emote bubble, not on top of it
	return lift(Rect2(p.x - 13.0, p.y - 26.0, 26.0, 26.0), _own, 10.0)

# Moves a rect straight up until it clears `block` by `gap`.
static func lift(r: Rect2, block: Rect2, gap: float) -> Rect2:
	if block.has_area() and r.grow(gap).intersects(block):
		r.position.y = block.position.y - gap - r.size.y
	return r

func _hint() -> void:
	var r: Rect2 = _hint_rect()
	r.position.y += sin(_t * 5.0) * 2.0
	if task_holding or task_progress > 0.001:
		draw_arc(r.get_center(), 21.0, 0.0, TAU, 40, Color(0.03, 0.05, 0.09, 0.8), 6.0, true)
		draw_arc(r.get_center(), 21.0, -PI * 0.5, -PI * 0.5 + TAU * clampf(task_progress, 0.0, 1.0), 40, Color("4dff9a"), 4.5, true)
	draw_style_box(_key, r)
	var w: float = _font.get_string_size(hint_key, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
	_text(Vector2(r.get_center().x - w * 0.5, r.position.y + 18.0), hint_key, 17, Color("1b2030"), 0)

# -- edge arrows -------------------------------------------------------------

func _arrows() -> void:
	if meltdown != null and meltdown.active:
		var letter: int = 0
		for p in meltdown.points:
			var col: Color = LATCHED if p.latched else MELT
			var note: String = ""
			if p.latched and p.expires >= 0.0:
				note = "%d s" % int(ceilf(p.expires))
			_marker(p.pos + Vector3(0, 1.0, 0), col, "AB"[mini(letter, 1)], note, p.latched)
			letter += 1
	if interactables != null:
		for p in interactables.active_panels():
			_marker(p.pos + Vector3(0, 1.0, 0), ALARM, "!", "", false)

func _marker(world: Vector3, col: Color, glyph: String, note: String, calm: bool) -> void:
	var p: Vector2 = _screen(world)
	if camera.is_position_behind(world):
		p = size - p
		p.y = size.y + 200.0
	var inner := Rect2(EDGE, size - EDGE * 2.0)
	var pulse: float = 1.0 if calm else 1.0 + 0.10 * sin(_t * 8.0)
	var inside: bool = inner.has_point(p)
	var c: Vector2 = p
	if not inside:
		var mid: Vector2 = size * 0.5
		var d: Vector2 = p - mid
		var k: float = minf(absf(inner.size.x * 0.5 / d.x) if absf(d.x) > 0.01 else 999.0, absf(inner.size.y * 0.5 / d.y) if absf(d.y) > 0.01 else 999.0)
		c = mid + d * k
		var dir: Vector2 = d.normalized()
		var side: Vector2 = dir.orthogonal()
		var tip: Vector2 = c + dir * 36.0 * pulse
		draw_colored_polygon(PackedVector2Array([tip, c + dir * 20.0 + side * 13.0, c + dir * 20.0 - side * 13.0]), col)
	else:
		var spot := Rect2(p.x - 17.0, p.y - 51.0, 34.0, 34.0)
		# The countdown below the marker needs room as well.
		var gap: float = 6.0 if note == "" else 20.0
		spot = lift(spot, _own, gap)
		if hint_key != "":
			var cap: Rect2 = _hint_rect()
			if spot.grow(4.0).intersects(cap):
				spot.position.x = cap.position.x - spot.size.x - 14.0
		c = spot.get_center()
	var r: float = (18.0 if not inside else 14.0) * pulse
	draw_circle(c, r + 3.0, Color(0.03, 0.02, 0.03, 0.75), true, -1.0, true)
	draw_circle(c, r, col, true, -1.0, true)
	var fs: int = 20 if not inside else 16
	var w: float = _font.get_string_size(glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	_text(c + Vector2(-w * 0.5, fs * 0.36), glyph, fs, Color(0.08, 0.03, 0.02), 0)
	if note != "":
		var nw: float = _font.get_string_size(note, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		_text(c + Vector2(-nw * 0.5, r + 17.0), note, 14, col)
