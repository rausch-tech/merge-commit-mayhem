class_name PropFactory
extends RefCounted

# Places the map objects. Imported low poly furniture is fitted exactly to the
# collision footprint, tech objects are built procedurally so they can glow.

const S: float = Protocol.WORLD_SCALE
const DESK_H: float = 0.52
const TABLE_KINDS: PackedStringArray = ["desk", "desk_large", "desk_decorated", "meeting_table", "kitchen_counter", "old_workstation", "cabinet"]
const ON_TABLE: PackedStringArray = ["monitor", "keyboard", "mug", "lamp_desk"]
const HEIGHTS: Dictionary = {
	"desk": DESK_H, "desk_large": DESK_H, "desk_decorated": 1.1, "chair_desk": 0.78,
	"chair_meeting": 0.76, "chair_stool": 0.42, "keyboard": 0.05, "mug": 0.13,
	"lamp_desk": 0.42, "cabinet": 0.8, "meeting_table": DESK_H, "kitchen_counter": 0.6,
	"kitchen_corner": 0.6, "kitchen_sink": 0.95, "fridge": 1.4, "plant_cactus": 0.62,
	"rug": 0.012, "crate": 0.66,
}

var layers: Dictionary = {}     # room id -> RoomLayers
var _themes: Array[RoomTheme]
var _tables: Array = []         # [Rect2 (world), height, has_monitor]
var _kinds: Dictionary

func _init(themes: Array[RoomTheme], kinds: Dictionary) -> void:
	_themes = themes
	_kinds = kinds
	for t in themes:
		layers[t.id] = RoomLayers.new()

# A coroutine, the first use of a model loads it.
func build(map: Dictionary) -> void:
	var objects: Array = map.get("mapObjects", [])
	for o in objects:
		if TABLE_KINDS.has(str(o.get("kind", ""))):
			_tables.append({"rect": footprint(o), "h": float(HEIGHTS.get(o.kind, DESK_H)), "used": false, "obj": o})
	for o in objects:
		_place(o)
		await Pace.rest()
	# A warm pool of light at every workplace and table.
	for t in _tables:
		var c: Vector2 = (t.rect as Rect2).get_center()
		var th: RoomTheme = theme_at(c)
		if not th.is_technical() and layers.has(th.id) and str(t.obj.get("kind", "")) != "cabinet":
			var reach: Vector2 = (t.rect as Rect2).size + Vector2(2.3, 2.2)
			(layers[th.id] as RoomLayers).glow(Vector3(c.x, 0.0225, c.y + 0.35), reach, th.lamp, 0.24)
	# Bare desks get a believable workplace on top.
	for t in _tables:
		if not t.used and str(t.obj.get("kind", "")).begins_with("desk"):
			_fill_desk(t)
	_stations(map, objects)

# Tasks and repair panels without furniture nearby (the small map has none at
# all) get a slim station, thin enough not to look like an obstacle.
func _stations(map: Dictionary, objects: Array) -> void:
	for a in map.get("taskAnchors", []):
		var p := Vector2(float(a.x), float(a.y)) * S
		if _has_object_near(p, objects):
			continue
		var th: RoomTheme = theme_at(p)
		var l: RoomLayers = layers[th.id]
		var at := Vector3(p.x, 0, p.y - 0.34)
		match str(a.get("objectType", "")):
			"coffee_machine": _coffee(l, at, th)
			"monitoring_panel": _console_wall(l, at, 1.7, 0.0, th)
			"meeting_screen": _presentation(l, at, 1.8, 0.0, th)
			_: _monitor(l, at, 0.85, 0.0, th, fposmod(p.x * 0.713 + p.y * 1.317, 1.0), true)
	for a in map.get("sabotagePanels", []):
		var p := Vector2(float(a.x), float(a.y)) * S
		if not _has_object_near(p, objects):
			_fuse_post(layers[theme_at(p).id], Vector3(p.x + 0.55, 0, p.y - 0.34))

func _has_object_near(p: Vector2, objects: Array) -> bool:
	for o in objects:
		if str(o.get("kind", "")) not in ["rug", "picture_frame"] and footprint(o).grow(0.75).has_point(p):
			return true
	return false

func _fuse_post(l: RoomLayers, at: Vector3) -> void:
	var steel := Color(0.24, 0.26, 0.32, 0.0)
	l.props.box(at + Vector3(0, 0.25, -0.03), Vector3(0.07, 0.5, 0.07), steel)
	l.props.box(at + Vector3(0, 0.74, 0), Vector3(0.40, 0.52, 0.13), steel.lightened(0.12))
	l.props.box(at + Vector3(0, 0.93, 0.07), Vector3(0.34, 0.06, 0.012), Color(0.95, 0.72, 0.10, 0.25))
	for i in 6:
		var on := Color(0.35, 1.0, 0.5, 0.85) if i != 4 else Color(1.0, 0.35, 0.2, 0.9)
		l.props.box(at + Vector3(-0.12 + 0.12 * (i % 3), 0.78 - 0.16 * floorf(i / 3.0), 0.07), Vector3(0.06, 0.08, 0.014), on)

static func footprint(o: Dictionary) -> Rect2:
	var w: float = float(o.get("width", 60)) * S
	var d: float = float(o.get("height", 60)) * S
	if int(_num(o, "rotation")) % 180 == 90:
		var tmp: float = w
		w = d
		d = tmp
	var c := Vector2(float(o.get("x", 0)), float(o.get("y", 0))) * S
	return Rect2(c - Vector2(w, d) * 0.5, Vector2(w, d))

static func _num(o: Dictionary, key: String) -> float:
	var v: Variant = o.get(key, 0)
	return float(v) if v != null else 0.0

func theme_at(p: Vector2) -> RoomTheme:
	for t in _themes:
		if t.rect.has_point(p):
			return t
	return _themes[0] if not _themes.is_empty() else RoomTheme.new()

func _place(o: Dictionary) -> void:
	var kind: String = str(o.get("kind", ""))
	var p := Vector2(float(o.get("x", 0)), float(o.get("y", 0))) * S
	var w: float = float(o.get("width", 60)) * S
	var d: float = float(o.get("height", 60)) * S
	var rot: float = -deg_to_rad(_num(o, "rotation"))
	var th: RoomTheme = theme_at(p)
	var l: RoomLayers = layers.get(th.id)
	if l == null:
		return
	var y: float = 0.0
	if ON_TABLE.has(kind):
		for t in _tables:
			if (t.rect as Rect2).grow(0.04).has_point(p):
				y = t.h
				t.used = true
				break
	var at := Vector3(p.x, y, p.y)
	var seed_v: float = fposmod(p.x * 0.713 + p.y * 1.317, 1.0)
	match kind:
		"monitor":
			_monitor(l, at, minf(w, 0.62), rot, th, seed_v, y <= 0.0)
		"server_rack":
			_rack(l, at, w, d, rot, th)
		"monitoring_panel":
			_console_wall(l, at, w, rot, th)
		"presentation_screen":
			_presentation(l, at, w, rot, th)
		"coffee_machine":
			_coffee(l, at, th)
		"picture_frame":
			pass   # hung by RoomDresser, which knows where the sign goes
		"old_workstation":
			_asset(l, "desk", at, Vector3(w, DESK_H, d), rot)
			_crt(l, at + Vector3(0, DESK_H, 0), rot)
		"kitchen_counter":
			var n: int = maxi(1, roundi(w / 0.8))
			var bx := Basis(Vector3.UP, rot)
			for i in n:
				var off := Vector3((i + 0.5) * w / n - w * 0.5, 0, 0)
				_asset(l, kind, at + bx * off, Vector3(w / n, 0.6, d), rot)
		"plant_cactus":
			if seed_v < 0.45:
				_asset(l, kind, at, Vector3(0.5, 0.62, 0.5), rot)
			else:
				leaf_plant(l, at, 0.85, seed_v)
		"rug":
			_rug(l, at, w, d, rot, th)
		_:
			var h: float = float(HEIGHTS.get(kind, 0.5))
			if not _asset(l, kind, at, Vector3(w, h, d), rot):
				l.props.box(Vector3(0, h * 0.5, 0), Vector3(w, h, d), Color(0.35, 0.38, 0.46, 0), Vector2.ZERO, Transform3D(Basis(Vector3.UP, rot), at))
			if kind == "lamp_desk":
				l.glow(at + Vector3(0, 0.02, 0.12), Vector2(1.1, 0.9), Color("ffc27a"), 0.32)

func _asset(l: RoomLayers, kind: String, at: Vector3, size: Vector3, rot: float) -> bool:
	var spec: Variant = _kinds.get(kind, null)
	if typeof(spec) != TYPE_DICTIONARY:
		return false
	var path: Variant = (spec as Dictionary).get("godot_asset", null)
	if typeof(path) != TYPE_STRING or str(path) == "":
		return false
	return l.asset(str(path), at, size, rot)

func _fill_desk(t: Dictionary) -> void:
	var r: Rect2 = t.rect
	var c: Vector2 = r.get_center()
	var th: RoomTheme = theme_at(c)
	var l: RoomLayers = layers.get(th.id)
	var s: float = fposmod(c.x * 0.37 + c.y * 0.91, 1.0)
	var y: float = t.h
	var two: bool = s > 0.5
	if two:
		_monitor(l, Vector3(c.x - 0.27, y, c.y - 0.13), 0.5, 0.12, th, s, false)
		_monitor(l, Vector3(c.x + 0.27, y, c.y - 0.13), 0.5, -0.12, th, fposmod(s + 0.37, 1.0), false)
	else:
		_monitor(l, Vector3(c.x, y, c.y - 0.13), 0.6, 0.0, th, s, false)
	_asset(l, "keyboard", Vector3(c.x, y, c.y + 0.12), Vector3(0.42, 0.04, 0.15), 0.0)
	_asset(l, "mug", Vector3(c.x + 0.4, y, c.y + 0.1), Vector3(0.13, 0.12, 0.1), s * 6.0)
	# Paper stack and sticky notes.
	l.props.box(Vector3(c.x - 0.42, y + 0.015, c.y + 0.12), Vector3(0.16, 0.03, 0.2), Color(0.85, 0.86, 0.9, 0.0))
	var note := Color("ffe06a") if s < 0.6 else Color("ff8fb4")
	note.a = 0.05
	l.props.box(Vector3(c.x - 0.25, y + 0.006, c.y + 0.2), Vector3(0.08, 0.012, 0.08), note)

func _monitor(l: RoomLayers, at: Vector3, w: float, rot: float, th: RoomTheme, seed_v: float, stand: bool) -> void:
	var base: Vector3 = at
	if stand:
		# No desk below: the display hangs on a slim floor stand.
		l.props.box(at + Vector3(0, 0.26, -0.06), Vector3(0.05, 0.52, 0.05), Color(0.10, 0.11, 0.15, 0))
		l.props.box(at + Vector3(0, 0.015, -0.06), Vector3(0.34, 0.03, 0.24), Color(0.10, 0.11, 0.15, 0))
		base.y += 0.5
	var h: float = w * 0.6
	var xf := Transform3D(Basis(Vector3.UP, rot), base)
	var dark := Color(0.07, 0.08, 0.11, 0.0)
	l.props.box(Vector3(0, 0.02, -0.02), Vector3(w * 0.4, 0.02, 0.14), dark, Vector2.ZERO, xf)
	l.props.box(Vector3(0, 0.07, -0.05), Vector3(0.04, 0.12, 0.03), dark, Vector2.ZERO, xf)
	# Leaning back, so the picture faces the steep camera.
	var panel: Transform3D = xf * Transform3D(Basis(Vector3.RIGHT, -0.5), Vector3(0, 0.09, 0.02))
	l.props.box(Vector3(0, h * 0.5, -0.02), Vector3(w, h, 0.045), dark, Vector2.ZERO, panel)
	var mode: float = 0.0
	if th.kind == RoomTheme.LEGACY:
		mode = 0.3
	elif seed_v > 0.62:
		mode = 0.1
	screen_quad(l, panel, Vector3(0, h * 0.5, 0.006), Vector2(w - 0.05, h - 0.05), th.accent, mode)
	var g: Color = th.accent
	l.glow(xf * Vector3(0, 0.012, 0.22), Vector2(w * 1.7, 0.75), g, 0.34)

# Display quad facing +z in local space.
static func screen_quad(l: RoomLayers, xf: Transform3D, c: Vector3, size: Vector2, tint: Color, mode: float, cut_z: float = 0.0) -> void:
	var hx: float = size.x * 0.5
	var hy: float = size.y * 0.5
	var col: Color = tint
	col.a = mode
	l.screens.quad(xf * (c + Vector3(-hx, -hy, 0)), xf * (c + Vector3(hx, -hy, 0)),
		xf * (c + Vector3(hx, hy, 0)), xf * (c + Vector3(-hx, hy, 0)), col, Vector2(size.x / size.y, cut_z))

func _rack(l: RoomLayers, at: Vector3, w: float, d: float, rot: float, th: RoomTheme) -> void:
	var h: float = 1.32
	var xf := Transform3D(Basis(Vector3.UP, rot), at)
	var body := Color(0.115, 0.13, 0.165, 0.0)
	l.props.box(Vector3(0, h * 0.5, 0), Vector3(w, h, d), body, Vector2.ZERO, xf)
	# Door frame in front, louvred roof with a cable opening.
	var steel := Color(0.30, 0.34, 0.40, 0.0)
	for sx in [-0.5, 0.5]:
		l.props.box(Vector3(sx * (w - 0.05), h * 0.5, d * 0.5 + 0.012), Vector3(0.05, h, 0.03), steel, Vector2.ZERO, xf)
	l.props.box(Vector3(0, h - 0.03, d * 0.5 + 0.012), Vector3(w, 0.06, 0.03), steel, Vector2.ZERO, xf)
	l.props.box(Vector3(0, h + 0.012, 0), Vector3(w - 0.04, 0.024, d - 0.04), Color(0.20, 0.23, 0.28, 0.0), Vector2.ZERO, xf)
	for k in 4:
		l.props.box(Vector3(0, h + 0.03, -0.02 + k * 0.10), Vector3(w - 0.20, 0.014, 0.05), Color(0.05, 0.06, 0.08, 0.0), Vector2.ZERO, xf)
	l.props.box(Vector3(0, h + 0.03, -d * 0.34), Vector3(w - 0.30, 0.016, 0.16), Color(0.02, 0.025, 0.03, 0.0), Vector2.ZERO, xf)
	# Status light on the front edge: mostly calm, some want attention.
	var s: float = fposmod(at.x * 0.417 + at.z * 0.733, 1.0)
	var strip: Color = th.accent if s < 0.80 else (Color("ffb02e") if s < 0.93 else Color("ff4a2e"))
	strip.a = 0.95
	l.props.box(Vector3(0, h + 0.035, d * 0.5 - 0.05), Vector3(w - 0.12, 0.024, 0.04), strip, Vector2.ZERO, xf)
	screen_quad(l, xf, Vector3(0, h * 0.5 - 0.02, d * 0.5 + 0.014), Vector2(w - 0.12, h - 0.14), th.accent, 0.2)
	screen_quad(l, xf * Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(w * 0.5 + 0.008, h * 0.5, 0)), Vector3.ZERO, Vector2(d - 0.1, 0.05), th.accent, 0.6)
	l.glow(xf * Vector3(0, 0.02, d * 0.5 + 0.35), Vector2(w * 2.0, 1.3), th.accent, 0.30)

func _console_wall(l: RoomLayers, at: Vector3, w: float, rot: float, th: RoomTheme) -> void:
	var xf := Transform3D(Basis(Vector3.UP, rot), at + Vector3(0, 0, -0.22))
	var dark := Color(0.09, 0.10, 0.14, 0.0)
	for sx in [-0.42, 0.42]:
		l.props.box(Vector3(sx * w, 0.32, -0.03), Vector3(0.06, 0.64, 0.06), dark, Vector2.ZERO, xf)
	l.props.box(Vector3(0, 0.42, 0.06), Vector3(w, 0.05, 0.22), dark, Vector2.ZERO, xf)
	l.props.box(Vector3(0, 0.86, -0.02), Vector3(w + 0.06, 0.74, 0.06), dark, Vector2.ZERO, xf)
	screen_quad(l, xf, Vector3(-w * 0.25, 0.86, 0.016), Vector2(w * 0.48, 0.64), th.accent, 0.1)
	screen_quad(l, xf, Vector3(w * 0.125, 0.86, 0.016), Vector2(w * 0.24, 0.64), Color("ff9a4a"), 0.5)
	screen_quad(l, xf, Vector3(w * 0.375, 0.86, 0.016), Vector2(w * 0.24, 0.64), th.accent, 0.0)
	l.glow(xf * Vector3(0, 0.02, 0.6), Vector2(w * 1.5, 1.6), th.accent, 0.42)

func _presentation(l: RoomLayers, at: Vector3, w: float, rot: float, th: RoomTheme) -> void:
	var xf := Transform3D(Basis(Vector3.UP, rot), at)
	var h: float = clampf(w * 0.42, 0.75, 1.1)
	var dark := Color(0.08, 0.085, 0.12, 0.0)
	var cy: float = 0.42 + h * 0.5
	for sx in [-0.36, 0.36]:
		l.props.box(Vector3(sx * w, 0.25, -0.04), Vector3(0.05, 0.5, 0.05), dark, Vector2.ZERO, xf)
		l.props.box(Vector3(sx * w, 0.015, 0), Vector3(0.1, 0.03, 0.34), dark, Vector2.ZERO, xf)
	l.props.box(Vector3(0, cy, -0.02), Vector3(w, h, 0.06), dark, Vector2.ZERO, xf)
	screen_quad(l, xf, Vector3(0, cy, 0.016), Vector2(w - 0.07, h - 0.07), th.accent, 0.4)
	l.glow(xf * Vector3(0, 0.02, 0.75), Vector2(w * 1.35, 2.0), th.accent, 0.40)

func _coffee(l: RoomLayers, at: Vector3, th: RoomTheme) -> void:
	# Machine on a small round bar table, open towards the south.
	var p: Vector3 = at + Vector3(0, 0, -0.18)
	l.props.cylinder(p, 0.24, 0.20, 0.04, Color(0.12, 0.12, 0.15, 0.0), 12)
	l.props.cylinder(p + Vector3(0, 0.04, 0), 0.05, 0.05, 0.42, Color(0.2, 0.2, 0.24, 0.0), 8)
	l.props.cylinder(p + Vector3(0, 0.46, 0), 0.40, 0.40, 0.05, Color(0.42, 0.27, 0.17, 0.0), 16)
	var m: Vector3 = p + Vector3(0, 0.51, -0.04)
	var red := Color(0.72, 0.13, 0.10, 0.0)
	var steel := Color(0.62, 0.64, 0.70, 0.0)
	l.props.box(m + Vector3(0, 0.22, -0.10), Vector3(0.42, 0.44, 0.20), red)
	l.props.box(m + Vector3(0, 0.39, 0.04), Vector3(0.42, 0.12, 0.20), red)
	l.props.box(m + Vector3(0, 0.46, -0.02), Vector3(0.36, 0.03, 0.26), steel)
	l.props.box(m + Vector3(0, 0.02, 0.06), Vector3(0.38, 0.04, 0.18), steel)
	l.props.cylinder(m + Vector3(0, 0.27, 0.07), 0.025, 0.035, 0.06, steel, 8)
	l.props.cylinder(m + Vector3(0, 0.04, 0.07), 0.05, 0.06, 0.10, Color(0.95, 0.95, 0.98, 0.0), 10)
	screen_quad(l, Transform3D(Basis.IDENTITY, m), Vector3(0, 0.39, 0.145), Vector2(0.30, 0.07), Color("ffd27a"), 0.6)
	l.glow(at + Vector3(0, 0.02, 0.25), Vector2(1.7, 1.4), Color("ffb45a"), 0.40)

func _crt(l: RoomLayers, at: Vector3, rot: float) -> void:
	var xf := Transform3D(Basis(Vector3.UP, rot), at + Vector3(0, 0, -0.06))
	var beige := Color(0.62, 0.57, 0.44, 0.0)
	l.props.box(Vector3(0, 0.05, 0), Vector3(0.5, 0.10, 0.36), beige, Vector2.ZERO, xf)
	l.props.box(Vector3(0, 0.30, -0.02), Vector3(0.46, 0.38, 0.32), beige, Vector2.ZERO, xf)
	screen_quad(l, xf, Vector3(0, 0.31, 0.146), Vector2(0.36, 0.27), Color("7dff9a"), 0.3)
	l.props.box(Vector3(0, 0.02, 0.27), Vector3(0.44, 0.035, 0.15), beige.darkened(0.15), Vector2.ZERO, xf)
	l.glow(xf * Vector3(0, 0.012, 0.3), Vector2(1.0, 0.9), Color("5dff7a"), 0.42)

func _rug(l: RoomLayers, at: Vector3, w: float, d: float, rot: float, th: RoomTheme) -> void:
	rug(l, at, w, d, rot, th.accent)

static func rug(l: RoomLayers, at: Vector3, w: float, d: float, rot: float, accent: Color, pattern: bool = true) -> void:
	var dark: Color = accent.lerp(Color(0.05, 0.05, 0.10), 0.74)
	var mid: Color = accent.lerp(Color(0.08, 0.07, 0.12), 0.52)
	for c in [dark, mid]:
		c.a = 0.0
	dark.a = 0.0
	mid.a = 0.0
	l.decals.floor_quad(at + Vector3(0, 0.010, 0), Vector2(w, d), dark, -rot)
	l.decals.floor_quad(at + Vector3(0, 0.013, 0), Vector2(w - 0.16, d - 0.16), mid, -rot)
	l.decals.floor_quad(at + Vector3(0, 0.016, 0), Vector2(w - 0.24, d - 0.24), dark, -rot)
	if not pattern:
		return
	var n: int = maxi(2, int(w / 0.55))
	for i in n:
		var x: float = (i + 0.5) / n * (w - 0.5) - (w - 0.5) * 0.5
		var o := Vector3(x, 0.019, 0).rotated(Vector3.UP, rot)
		l.decals.floor_quad(at + o, Vector2(0.17, 0.17), mid, -rot + PI * 0.25)

static func leaf_plant(l: RoomLayers, at: Vector3, height: float, seed_v: float) -> void:
	var pot := Color(0.78, 0.76, 0.80, 0.0) if seed_v > 0.7 else Color(0.55, 0.27, 0.17, 0.0)
	l.props.cylinder(at, 0.13, 0.18, 0.24, pot, 10)
	l.props.cylinder(at + Vector3(0, 0.235, 0), 0.155, 0.155, 0.01, Color(0.09, 0.06, 0.04, 0.0), 10)
	var leaves: int = 11
	for i in leaves:
		var a: float = TAU * i / leaves + seed_v * 6.0
		var ring: float = float(i % 3) / 2.0
		var len_: float = height * lerpf(0.42, 0.62, ring)
		var tilt: float = lerpf(1.05, 0.35, ring)
		var dir := Vector3(sin(a) * sin(tilt), cos(tilt), cos(a) * sin(tilt))
		var side: Vector3 = dir.cross(Vector3.UP).normalized() * 0.075
		var root: Vector3 = at + Vector3(0, 0.24, 0)
		var mid: Vector3 = root + dir * len_ * 0.55 + Vector3(0, 0.04, 0)
		var tip: Vector3 = root + dir * len_ - Vector3(0, len_ * 0.28 * sin(tilt), 0)
		var g: Color = Color(0.13, 0.36, 0.16, 0.0).lerp(Color(0.32, 0.60, 0.22, 0.0), ring)
		l.props.quad(root - side * 0.3, root + side * 0.3, mid + side, mid - side, g)
		l.props.quad(mid - side, mid + side, tip, tip, g.lightened(0.08))
		l.props.quad(root + side * 0.3, root - side * 0.3, mid - side, mid + side, g.darkened(0.25))
		l.props.quad(mid + side, mid - side, tip, tip, g.darkened(0.25))
