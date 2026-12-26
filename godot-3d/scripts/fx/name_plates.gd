class_name NamePlates
extends RefCounted

# Name plates that do not cover each other. Own plate first, then the nearest
# neighbours; everybody else moves to the closest free slot around the head and
# gets a thin leader line. Slots are chosen ten times a second and keep their
# choice where possible, the plate glides there every frame.

const H: float = 21.0
const FONT_SIZE: int = 15
const HEAD_Y: float = 1.32
const STEP: float = 23.0
const INTERVAL: float = 0.1
const BG: Color = Color(0.035, 0.045, 0.08, 0.80)
const BG_MATE: Color = Color(0.22, 0.03, 0.03, 0.88)
const MATE: Color = Color("ff5a3c")
# Horizontal shift in plate widths, vertical shift in steps.
const SLOTS: Array[Vector2] = [
	Vector2(0, 0), Vector2(0, -1), Vector2(-0.55, 0), Vector2(0.55, 0), Vector2(-0.55, -1), Vector2(0.55, -1),
	Vector2(0, -2), Vector2(-0.55, 1), Vector2(0.55, 1), Vector2(-0.6, -2), Vector2(0.6, -2), Vector2(0, -3), Vector2(0, 4.4),
]

# Other chaos agents. Only filled for a local chaos player.
var mates: Dictionary = {}

var _font: Font
var _pill: StyleBoxFlat
var _tag: StyleBoxFlat
var _state: Dictionary = {}       # player id -> {slot, off, name, name_w}
var _wait: float = 0.0
var _items: Array[Dictionary] = []

func _init(font: Font) -> void:
	_font = font
	_pill = WorldOverlayView.box(BG, 9)
	_tag = WorldOverlayView.box(Color("35507a"), 4)

# obstacles: screen rects that plates should leave free (key hint, body tags).
func update(players: PlayerSync, camera: Camera3D, view: Vector2, obstacles: Array[Rect2], delta: float) -> void:
	_items.clear()
	var me: Character = players.local()
	var origin: Vector3 = me.position if me != null else Vector3.ZERO
	for id in players.characters:
		var ch: Character = players.characters[id]
		if ch.fade <= 0.02:
			continue
		var p: Vector2 = camera.unproject_position(ch.position + Vector3(0, HEAD_Y, 0))
		if p.x < -80.0 or p.y < -60.0 or p.x > view.x + 80.0 or p.y > view.y + 80.0:
			continue
		if not _state.has(id):
			_state[id] = {"slot": 0, "off": Vector2.ZERO, "name": "", "name_w": 0.0}
		var s: Dictionary = _state[id]
		if s.name != ch.player_name:
			s.name = ch.player_name
			s.name_w = _font.get_string_size(ch.player_name, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
		var w: float = _width(ch, s.name_w)
		_items.append({
			"id": id, "ch": ch, "s": s, "head": p, "size": Vector2(w, H),
			"rank": -1.0 if ch.is_self else ch.position.distance_squared_to(origin),
		})
	_items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.rank < b.rank)
	_wait -= delta
	if _wait <= 0.0:
		_wait = INTERVAL
		_choose(obstacles)
	var k: float = clampf(delta * 12.0, 0.0, 1.0)
	for it in _items:
		var want: Vector2 = _offset(it.s.slot, it.size)
		it.s.off = (it.s.off as Vector2).lerp(want, k if (it.ch as Character).fade > 0.3 else 1.0)
	if _state.size() > 24:
		_state.clear()

func _width(ch: Character, name_w: float) -> float:
	var w: float = name_w + 27.0
	if not ch.is_online:
		w += 46.0
	elif ch.busy and ch.is_alive:
		w += 25.0
	if mates.has(ch.player_id):
		w += 17.0
	return w

# Screen rect of a plate at its home position. The own plate never leaves it.
func home_rect(ch: Character, camera: Camera3D) -> Rect2:
	var name_w: float = _font.get_string_size(ch.player_name, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
	var head: Vector2 = camera.unproject_position(ch.position + Vector3(0, HEAD_Y, 0))
	return _rect({"head": head, "size": Vector2(_width(ch, name_w), H)}, Vector2.ZERO)

static func _offset(slot: int, size: Vector2) -> Vector2:
	return Vector2(SLOTS[slot].x * size.x, SLOTS[slot].y * STEP)

static func _rect(it: Dictionary, off: Vector2) -> Rect2:
	var c: Vector2 = it.head + off
	return Rect2(c.x - it.size.x * 0.5, c.y - 24.0, it.size.x, it.size.y)

func _choose(obstacles: Array[Rect2]) -> void:
	var taken: Array[Rect2] = obstacles.duplicate()
	for it in _items:
		var ch: Character = it.ch
		var best: int = 0
		var best_cost: float = INF
		for slot in SLOTS.size():
			if ch.is_self and slot > 0:
				break
			var off: Vector2 = _offset(slot, it.size)
			var r: Rect2 = _rect(it, off).grow(1.5)
			var cost: float = off.length() * 0.6 - (12.0 if slot == it.s.slot else 0.0)
			for t in taken:
				cost += _shared(r, t) * 0.5
			for other in _items:
				if other.id != it.id:
					cost += _shared(r, _face(other)) * 0.07
			if cost < best_cost:
				best_cost = cost
				best = slot
		it.s.slot = best
		var final: Rect2 = _rect(it, _offset(best, it.size))
		if ch.emote != "":
			final = final.merge(Rect2(it.head.x - 22.0, final.position.y - 56.0, 44.0, 50.0))
		taken.append(final.grow(1.0))

static func _shared(a: Rect2, b: Rect2) -> float:
	var i: Rect2 = a.intersection(b)
	return i.size.x * i.size.y

static func _face(it: Dictionary) -> Rect2:
	return Rect2(it.head.x - 19.0, it.head.y + 2.0, 38.0, 34.0)

# Calls draw_top(character, anchor above the plate) for emotes.
func draw(ci: CanvasItem, t: float, draw_top: Callable) -> void:
	for i in range(_items.size() - 1, -1, -1):
		_draw_plate(ci, _items[i], t)
	for i in range(_items.size() - 1, -1, -1):
		var it: Dictionary = _items[i]
		if (it.ch as Character).emote != "":
			var r: Rect2 = _rect(it, it.s.off)
			draw_top.call(it.ch, Vector2(r.get_center().x, r.position.y - 5.0))

func _draw_plate(ci: CanvasItem, it: Dictionary, t: float) -> void:
	var ch: Character = it.ch
	var a: float = ch.fade * (0.62 if not ch.is_alive else 1.0)
	var r: Rect2 = _rect(it, it.s.off)
	var off: Vector2 = it.s.off
	if off.length() > STEP * 0.8:
		var from := Vector2(clampf(it.head.x, r.position.x + 9.0, r.end.x - 9.0), r.end.y if off.y <= STEP * 1.5 else r.position.y)
		ci.draw_line(from, it.head + Vector2(0, 4.0), Color(ch.color, 0.75 * a), 1.6, true)
	var mate: bool = mates.has(it.id)
	_pill.bg_color = Color(BG_MATE if mate else BG, (BG_MATE.a if mate else BG.a) * a)
	_pill.set_border_width_all(2 if ch.is_self or mate else 1)
	_pill.border_color = Color(MATE if mate else ch.color, (0.95 if ch.is_self or mate else 0.55) * a)
	ci.draw_style_box(_pill, r)
	var dot := Vector2(r.position.x + 11.0, r.get_center().y)
	if ch.is_bot:
		_bot_face(ci, dot, ch.color, a)
	else:
		ci.draw_circle(dot, 4.2, Color(ch.color, a), true, -1.0, true)
	var x: float = r.position.x + 20.0
	ci.draw_string(_font, Vector2(x, r.position.y + 15.8), ch.player_name, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, Color(1, 1, 1, a))
	x += it.s.name_w + 5.0
	if mate:
		_flame(ci, Vector2(x + 6.0, r.get_center().y), a)
		x += 17.0
	if not ch.is_online:
		_tag.bg_color = Color(0.36, 0.20, 0.08, a)
		ci.draw_style_box(_tag, Rect2(x, r.position.y + 4.5, 40.0, 12.5))
		ci.draw_string(_font, Vector2(x + 4.5, r.position.y + 14.4), "offline", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1.0, 0.80, 0.55, a))
	elif ch.busy and ch.is_alive:
		for i in 3:
			var k: float = 0.5 + 0.5 * sin(t * 7.0 - i * 0.9)
			ci.draw_circle(Vector2(x + 4.0 + i * 6.5, r.get_center().y + 1.0 - k * 1.6), 2.1, Color(0.45, 0.82, 1.0, (0.4 + 0.6 * k) * a), true, -1.0, true)

# Little robot head instead of a dot marks a bot.
func _bot_face(ci: CanvasItem, c: Vector2, col: Color, a: float) -> void:
	ci.draw_line(c + Vector2(0, -4), c + Vector2(0, -7), Color(col, a), 1.5, true)
	_tag.bg_color = Color(col, a)
	ci.draw_style_box(_tag, Rect2(c - Vector2(5.5, 4.0), Vector2(11, 9)))
	for s in [-2.4, 2.4]:
		ci.draw_circle(c + Vector2(s, 0.3), 1.4, Color(0.03, 0.04, 0.07, a), true, -1.0, true)

func _flame(ci: CanvasItem, c: Vector2, a: float) -> void:
	ci.draw_colored_polygon(PackedVector2Array([
		c + Vector2(0.5, -7.5), c + Vector2(4.8, -0.5), c + Vector2(4.4, 4.2), c + Vector2(0, 6.8),
		c + Vector2(-4.4, 4.2), c + Vector2(-4.6, -1.0), c + Vector2(-2.0, -2.2)]), Color(MATE, a))
	ci.draw_circle(c + Vector2(0, 3.0), 2.3, Color(1.0, 0.86, 0.42, a), true, -1.0, true)
