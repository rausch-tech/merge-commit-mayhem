class_name RoomDresser
extends RefCounted

# Purely decorative, deterministic dressing. Rule: nothing here may look like
# an obstacle. Everything is flat on the floor, mounted on a wall (no deeper
# than the strip a player can never enter) or a small plant in a corner.

const S: float = Protocol.WORLD_SCALE

var _map: Dictionary
var _spans: Array[Dictionary]
var _blocked: Array[Rect2] = []
var _racks: RackDresser
var _title_blocked: Array[Rect2] = []   # everything that hides the floor lettering
var _neon_area: Vector3 = Vector3.INF   # x0, x1, z of the sign in this room
var _pictures: Array[Rect2] = []  # wall pictures from the map
var _windows_to_lava: Array[Dictionary] = []

func _init(map: Dictionary, spans: Array[Dictionary], windows: Array[Dictionary], racks: RackDresser) -> void:
	_map = map
	_spans = spans
	_windows_to_lava = windows
	_racks = racks
	for o in map.get("mapObjects", []):
		var foot: Rect2 = PropFactory.footprint(o)
		if str(o.get("kind", "")) != "picture_frame":
			# The floor right behind an object is hidden from the camera.
			var tall: float = float(PropFactory.HEIGHTS.get(str(o.get("kind", "")), 1.3))
			_title_blocked.append(foot.grow(0.16).grow_individual(0.0, tall * Lettering.SHADOW, 0.0, 0.0))
		if str(o.get("kind", "")) != "rug":
			_blocked.append(PropFactory.footprint(o).grow(0.18))
		if str(o.get("kind", "")) == "picture_frame":
			_pictures.append(PropFactory.footprint(o).grow_individual(0.12, 0.0, 0.12, 0.0))
	for key in ["taskAnchors", "sabotagePanels", "vents"]:
		for a in map.get(key, []):
			var p := Vector2(float(a.get("x", 0)), float(a.get("y", 0))) * S
			_blocked.append(Rect2(p - Vector2(0.75, 0.75), Vector2(1.5, 1.5)))
			_title_blocked.append(Rect2(p - Vector2(0.75, 0.75), Vector2(1.5, 2.0)))

func dress(theme: RoomTheme, l: RoomLayers) -> void:
	_neon_area = Vector3.INF
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s/%s" % [_map.get("name", "map"), theme.id])
	_walls(theme, l, rng)
	for o in _map.get("mapObjects", []):
		if str(o.get("kind", "")) == "picture_frame":
			_picture(o, theme, l)
	if theme.is_technical():
		var aisles: Array[Rect2] = _racks.dress(theme, l)
		_blocked.append_array(aisles)
		_title_blocked.append_array(aisles)
	var area: Rect2 = Lettering.title(l, theme, _title_blocked)
	_blocked.append(area)
	if theme.kind == RoomTheme.CARPET:
		_git_graph(theme, l, area)
	_lava_light(theme, l)
	_windows(theme, l, rng)
	_floor_detail(theme, l, rng)
	_corners(theme, l, rng)
	_cables(theme, l, rng)

# -- walls -------------------------------------------------------------------

func _walls(t: RoomTheme, l: RoomLayers, rng: RandomNumberGenerator) -> void:
	var mine: Array[Dictionary] = []
	for s in _spans:
		if s.room == t.id:
			mine.append(s)
	mine.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return (a.x1 - a.x0) > (b.x1 - b.x0))
	var neon_done: bool = false
	for s in mine:
		var x: float = s.x0
		var width: float = s.x1 - s.x0
		if not neon_done and t.neon != "" and width > 2.6:
			neon_done = true
			var nw: float = minf(width * 0.72, 0.21 * t.neon.length() + 0.5)
			var cx: float = neon_spot(s, nw)
			_neon(t, l, Vector3(cx, 0.93, s.z + 0.05), nw, s.cut)
			_neon_area = Vector3(cx - nw * 0.5 - 0.2, cx + nw * 0.5 + 0.2, s.z)
			_fill(t, l, rng, x, cx - nw * 0.5 - 0.2, s)
			_fill(t, l, rng, cx + nw * 0.5 + 0.2, s.x1, s)
		else:
			_fill(t, l, rng, x, s.x1, s)

func _picture(o: Dictionary, t: RoomTheme, l: RoomLayers) -> void:
	var p: Vector2 = PropFactory.footprint(o).get_center()
	if not t.rect.has_point(p):
		return
	if p.x > _neon_area.x and p.x < _neon_area.y and absf(p.y - _neon_area.z) < 1.3:
		return
	var w: float = maxf(float(o.get("width", 60)) * S, 0.62)
	var index: int = _poster_index(t, absi(int(p.x * 7.0 + p.y * 13.0)))
	for s in _spans:
		if s.room == t.id and p.x > s.x0 + 0.3 and p.x < s.x1 - 0.3 and absf(p.y - s.z) < 1.3:
			PosterAtlas.poster(l, Vector3(p.x, 0.86, s.z), w, index, s.cut)
			return
	# No solid wall here: a small easel at the given spot.
	l.props.box(Vector3(p.x, 0.35, p.y - 0.05), Vector3(0.04, 0.7, 0.04), Color(0.25, 0.18, 0.12, 0.0))
	PosterAtlas.poster(l, Vector3(p.x, 0.72, p.y), 0.55, index, 0.0)

# Right edge of the pictures that hang between x0 and x1, or -1.
func _covered_until(s: Dictionary, x0: float, x1: float) -> float:
	var out: float = -1.0
	for r in _pictures:
		if r.position.x < x1 and r.end.x > x0 and absf(r.get_center().y - s.z) < 1.3:
			out = maxf(out, r.end.x)
	return out

# Prefers a free stretch of wall. Without one the sign wins over the pictures.
func neon_spot(s: Dictionary, width: float) -> float:
	var mid: float = (s.x0 + s.x1) * 0.5
	var room: float = (s.x1 - s.x0 - width) * 0.5 - 0.15
	for k in [0.0, 0.25, -0.25, 0.5, -0.5, 0.75, -0.75, 1.0, -1.0]:
		var c: float = mid + k * room
		if _covered_until(s, c - width * 0.5, c + width * 0.5) < 0.0:
			return c
	return mid

func _fill(t: RoomTheme, l: RoomLayers, rng: RandomNumberGenerator, from: float, to: float, s: Dictionary) -> void:
	var x: float = from + rng.randf_range(0.0, 0.35)
	var last: int = -1
	var guard: int = 0
	while x < to - 0.5 and guard < 40:
		guard += 1
		var item: int = _pick(t, rng)
		if item == last:
			continue
		var w: float = _item_width(item)
		if x + w > to:
			if item == 0:
				break
			last = item
			item = 0
			w = _item_width(0)
			if x + w > to:
				break
		var covered: float = _covered_until(s, x, x + w)
		if covered >= 0.0:
			x = maxf(covered, x) + 0.06
			continue
		_item(item, t, l, rng, Vector3(x + w * 0.5, 0.0, s.z), w, s.cut)
		last = item
		x += w + rng.randf_range(0.22, 0.85)

# 0 poster, 1 whiteboard, 2 shelf, 3 wall display, 4 LED cabinet, 5 pipes,
# 6 vending machine, 7 extinguisher, 8 radiator, 9 cork board with notes,
# 10 status wall, 11 cooling unit
func _pick(t: RoomTheme, rng: RandomNumberGenerator) -> int:
	var pool: Array
	match t.kind:
		RoomTheme.DATA:
			match t.family:
				"noc": pool = [10, 3, 10, 0]
				"cooling_plant": pool = [11, 11, 5, 10, 0]
				"corridor": pool = [0, 10, 0, 5, 7, 11]
				_: pool = [11, 4, 10, 0, 7, 0]
		RoomTheme.TILES: pool = [0, 0, 6, 2, 9, 7]
		RoomTheme.RAISED: pool = [4, 4, 5, 3, 0, 7]
		RoomTheme.WAR: pool = [3, 1, 0, 3, 9]
		RoomTheme.LEGACY: pool = [5, 5, 2, 0, 4, 7]
		RoomTheme.PARQUET: pool = [0, 1, 2, 9, 8]
		RoomTheme.CONCRETE: pool = [0, 0, 7, 1, 8]
		_: pool = [0, 1, 2, 0, 8, 9]
	return int(pool[rng.randi_range(0, pool.size() - 1)])

static func _poster_index(t: RoomTheme, value: int) -> int:
	var offset: int = PosterAtlas.OFFICE if t.datacenter else 0
	return offset + value % (PosterAtlas.COUNT - PosterAtlas.OFFICE if t.datacenter else PosterAtlas.OFFICE)

func _item_width(item: int) -> float:
	return [0.68, 1.5, 1.3, 1.25, 0.62, 1.7, 0.95, 0.24, 1.1, 1.0, 1.9, 1.35][item]

func _item(item: int, t: RoomTheme, l: RoomLayers, rng: RandomNumberGenerator, at: Vector3, w: float, cut: float) -> void:
	var uv2 := Vector2(cut, WallBuilder.FULL)
	match item:
		0:
			PosterAtlas.poster(l, at + Vector3(0, 0.86, 0), w, _poster_index(t, rng.randi()), cut)
		1:
			PosterAtlas.board(l, at + Vector3(0, 0.84, 0), w, rng.randi_range(0, 3), cut)
			l.mounted.box(at + Vector3(0, 0.36, 0.06), Vector3(w * 0.8, 0.025, 0.08), Color(0.5, 0.52, 0.58, 0), uv2)
		2:
			_shelf(l, rng, at, w, uv2)
		3:
			l.mounted.box(at + Vector3(0, 0.9, 0.03), Vector3(w, 0.72, 0.06), Color(0.06, 0.065, 0.09, 0), uv2)
			PropFactory.screen_quad(l, Transform3D(Basis.IDENTITY, at), Vector3(0, 0.9, 0.066), Vector2(w - 0.07, 0.65), t.accent, [0.1, 0.5, 0.4][rng.randi_range(0, 2)], cut)
			l.glow(at + Vector3(0, 0.02, 0.6), Vector2(w * 1.7, 1.5), t.accent, 0.26)
		4:
			l.mounted.box(at + Vector3(0, 0.66, 0.08), Vector3(w, 1.24, 0.16), Color(0.09, 0.105, 0.145, 0), uv2)
			PropFactory.screen_quad(l, Transform3D(Basis.IDENTITY, at), Vector3(0, 0.66, 0.166), Vector2(w - 0.08, 1.14), t.accent, 0.2, cut)
			l.glow(at + Vector3(0, 0.02, 0.5), Vector2(1.3, 1.1), t.accent, 0.22)
		5:
			for k in 3:
				var y: float = 0.62 + k * 0.17
				var c: Color = [Color(0.45, 0.24, 0.16, 0), Color(0.36, 0.40, 0.46, 0), t.accent.darkened(0.45)][k]
				c.a = 0.0
				l.mounted.box(at + Vector3(0, y, 0.07), Vector3(w + 0.3, 0.075, 0.075), c, uv2)
				l.mounted.box(at + Vector3((k - 1) * 0.42, y, 0.07), Vector3(0.09, 0.115, 0.115), c.lightened(0.15), uv2)
			l.mounted.cylinder(at + Vector3(0.3, 0.96, 0.10), 0.075, 0.075, 0.02, Color(0.75, 0.16, 0.12, 0), 8, uv2)
		6:
			l.mounted.box(at + Vector3(0, 0.68, 0.09), Vector3(w, 1.36, 0.18), Color(0.55, 0.10, 0.12, 0), uv2)
			l.mounted.box(at + Vector3(-0.09, 0.78, 0.185), Vector3(w * 0.66, 0.92, 0.012), Color(0.95, 0.86, 0.66, 0.42), uv2)
			for r in 4:
				for c2 in 5:
					var col := Color.from_hsv(rng.randf(), 0.75, 0.95)
					col.a = 0.18
					l.mounted.box(at + Vector3(-0.33 + c2 * 0.12, 0.44 + r * 0.22, 0.20), Vector3(0.07, 0.13, 0.03), col, uv2)
			l.mounted.box(at + Vector3(w * 0.37, 0.85, 0.185), Vector3(0.12, 0.2, 0.02), Color(0.3, 1.0, 0.6, 0.5), uv2)
			l.glow(at + Vector3(0, 0.02, 0.55), Vector2(1.9, 1.4), Color("ffd9a0"), 0.34)
		7:
			l.mounted.cylinder(at + Vector3(0, 0.38, 0.09), 0.065, 0.065, 0.34, Color(0.80, 0.10, 0.08, 0.05), 8, uv2)
			l.mounted.cylinder(at + Vector3(0, 0.72, 0.09), 0.025, 0.02, 0.07, Color(0.1, 0.1, 0.1, 0), 6, uv2)
			l.mounted.box(at + Vector3(0, 1.05, 0.01), Vector3(0.2, 0.2, 0.02), Color(0.85, 0.12, 0.10, 0.25), uv2)
		8:
			for k in 9:
				l.mounted.box(at + Vector3(-w * 0.44 + k * w * 0.11, 0.32, 0.07), Vector3(0.075, 0.42, 0.09), Color(0.62, 0.65, 0.72, 0), uv2)
		10:
			l.mounted.box(at + Vector3(0, 0.86, 0.035), Vector3(w, 0.96, 0.07), Color(0.05, 0.055, 0.075, 0), uv2)
			PropFactory.screen_quad(l, Transform3D(Basis.IDENTITY, at), Vector3(-w * 0.17, 0.86, 0.076), Vector2(w * 0.62, 0.86), t.accent, 0.7, cut)
			PropFactory.screen_quad(l, Transform3D(Basis.IDENTITY, at), Vector3(w * 0.32, 1.08, 0.076), Vector2(w * 0.32, 0.42), t.accent, 0.1, cut)
			PropFactory.screen_quad(l, Transform3D(Basis.IDENTITY, at), Vector3(w * 0.32, 0.64, 0.076), Vector2(w * 0.32, 0.42), Color("ff9a4a"), 0.8, cut)
			l.glow(at + Vector3(0, 0.02, 0.7), Vector2(w * 1.6, 1.9), t.accent, 0.34)
		11:
			_cooling_unit(l, at, w, uv2)
		_:
			l.mounted.box(at + Vector3(0, 0.88, 0.02), Vector3(w, 0.7, 0.04), Color(0.46, 0.31, 0.19, 0), uv2)
			for k in 9:
				var nc: Color = [Color("ffe06a"), Color("ff9ac0"), Color("9ae6ff"), Color("c4f59a")][rng.randi_range(0, 3)]
				nc.a = 0.12
				l.mounted.box(at + Vector3(rng.randf_range(-w * 0.4, w * 0.4), rng.randf_range(0.63, 1.12), 0.045), Vector3(0.11, 0.11, 0.008), nc, uv2)

# Recirculation cooler: pale cabinet, louvres, display and two blue hoses.
func _cooling_unit(l: RoomLayers, at: Vector3, w: float, uv2: Vector2) -> void:
	var shell := Color(0.60, 0.66, 0.72, 0.0)
	l.mounted.box(at + Vector3(0, 0.68, 0.09), Vector3(w, 1.34, 0.18), shell, uv2)
	l.mounted.box(at + Vector3(0, 0.44, 0.185), Vector3(w - 0.14, 0.74, 0.012), Color(0.05, 0.07, 0.09, 0.0), uv2)
	for k in 8:
		l.mounted.box(at + Vector3(0, 0.12 + k * 0.093, 0.195), Vector3(w - 0.18, 0.04, 0.02), shell.darkened(0.25), uv2)
	l.mounted.box(at + Vector3(-w * 0.24, 1.08, 0.185), Vector3(0.42, 0.16, 0.012), Color(0.25, 0.85, 1.0, 0.7), uv2)
	for k in 3:
		l.mounted.box(at + Vector3(w * 0.12 + k * 0.12, 1.08, 0.185), Vector3(0.05, 0.05, 0.012), [Color(0.3, 1.0, 0.5, 0.9), Color(0.3, 1.0, 0.5, 0.9), Color(1.0, 0.65, 0.2, 0.9)][k], uv2)
	l.glow(at + Vector3(0, 0.022, 0.65), Vector2(w * 1.5, 1.7), RackDresser.COLD, 0.30)

func _shelf(l: RoomLayers, rng: RandomNumberGenerator, at: Vector3, w: float, uv2: Vector2) -> void:
	var wood := Color(0.34, 0.22, 0.15, 0)
	l.mounted.box(at + Vector3(0, 0.64, 0.02), Vector3(w, 1.22, 0.03), wood.darkened(0.45), uv2)
	for sx in [-0.5, 0.5]:
		l.mounted.box(at + Vector3(sx * w, 0.64, 0.09), Vector3(0.04, 1.24, 0.17), wood, uv2)
	for r in 4:
		var y: float = 0.06 + r * 0.39
		l.mounted.box(at + Vector3(0, y, 0.09), Vector3(w, 0.035, 0.17), wood, uv2)
		if r == 3:
			break
		var x: float = -w * 0.5 + 0.07
		while x < w * 0.5 - 0.10:
			var bw: float = rng.randf_range(0.035, 0.075)
			if rng.randf() < 0.82:
				var bh: float = rng.randf_range(0.19, 0.30)
				var c := Color.from_hsv(rng.randf(), rng.randf_range(0.35, 0.7), rng.randf_range(0.35, 0.85))
				c.a = 0.0
				l.mounted.box(at + Vector3(x + bw * 0.5, y + 0.018 + bh * 0.5, 0.10), Vector3(bw - 0.006, bh, 0.12), c, uv2)
			else:
				x += 0.07
			x += bw

func _neon(t: RoomTheme, l: RoomLayers, at: Vector3, width: float, cut: float) -> void:
	Lettering.wall(l, t.neon, at, width, 0.36, t.accent, cut)
	l.glow(Vector3(at.x, 0.02, at.z + 0.75), Vector2(width * 1.35, 2.1), t.accent, 0.5)
	# Halo on the wall behind the tubes.
	var c: Color = t.accent
	c.a = 0.16
	l.mounted.box(Vector3(at.x, 0.93, at.z - 0.035), Vector3(width + 0.35, 0.56, 0.02), t.wall.lerp(t.accent, 0.12) * Color(1, 1, 1, 0), Vector2(cut, WallBuilder.FULL))

# -- floor -------------------------------------------------------------------

# The window bays let the glow of the lava sea fall onto the floor.
func _lava_light(t: RoomTheme, l: RoomLayers) -> void:
	for w in _windows_to_lava:
		if w.room == t.id:
			var p: Vector2 = w.pos
			var n: Vector2 = w.inward
			var size := Vector2(2.9, 2.2) if n.x == 0.0 else Vector2(2.2, 2.9)
			l.glow(Vector3(p.x + n.x * 0.55, 0.023, p.y + n.y * 0.55), size, Color("ff6a22"), 0.30)

# A git history as floor inlay: main lane, two merged branches, commits.
func _git_graph(t: RoomTheme, l: RoomLayers, title: Rect2) -> void:
	var r: Rect2 = t.rect.grow(-2.1)
	var z: float = lerpf(r.position.y, r.end.y, 0.22)
	if title.grow(0.9).has_point(Vector2(title.get_center().x, z)):
		z = lerpf(r.position.y, r.end.y, 0.85)
	var y: float = 0.0095
	var main: Color = t.accent.lerp(Color.WHITE, 0.15) * 0.55
	var tones: Array[Color] = [main, Color("ff9d5c") * 0.55, Color("b48cff") * 0.55]
	for c in tones.size():
		tones[c].a = 0.22
	l.decals.ribbon(PackedVector2Array([Vector2(r.position.x, z), Vector2(r.end.x, z)]), y, 0.07, tones[0])
	var commits: Array = []
	for k in 7:
		commits.append([Vector2(lerpf(r.position.x, r.end.x, (k + 0.5) / 7.0), z), tones[0]])
	for b in [[0.10, 0.52, 0.9, 1], [0.46, 0.92, -0.9, 2]]:
		var x0: float = lerpf(r.position.x, r.end.x, b[0])
		var x1: float = lerpf(r.position.x, r.end.x, b[1])
		var off: float = b[2]
		var bend: float = absf(off)
		l.decals.ribbon(PackedVector2Array([Vector2(x0, z), Vector2(x0 + bend, z + off), Vector2(x1 - bend, z + off), Vector2(x1, z)]), y + 0.0006, 0.07, tones[b[3]])
		for k in 3:
			commits.append([Vector2(lerpf(x0 + bend, x1 - bend, (k + 0.5) / 3.0), z + off), tones[b[3]]])
	var bg := Color(0.05, 0.06, 0.09, 0.0)
	for c in commits:
		var at := Vector3(c[0].x, y + 0.0014, c[0].y)
		l.decals.disc(at, 0.17, 0.0, c[1], 12)
		l.decals.disc(at + Vector3(0, 0.0008, 0), 0.10, 0.0, bg, 12)

func _free(r: Rect2, t: RoomTheme) -> bool:
	if not t.rect.grow(-0.7).encloses(r):
		return false
	for b in _blocked:
		if b.intersects(r):
			return false
	return true

func _find(t: RoomTheme, rng: RandomNumberGenerator, size: Vector2, tries: int = 40) -> Vector2:
	for i in tries:
		var p := Vector2(
			rng.randf_range(t.rect.position.x + size.x * 0.5 + 0.8, t.rect.end.x - size.x * 0.5 - 0.8),
			rng.randf_range(t.rect.position.y + size.y * 0.5 + 0.8, t.rect.end.y - size.y * 0.5 - 0.8))
		p = p.snapped(Vector2(0.5, 0.5))
		if _free(Rect2(p - size * 0.5, size), t):
			return p
	return Vector2.INF

func _windows(t: RoomTheme, l: RoomLayers, rng: RandomNumberGenerator) -> void:
	var area: float = t.rect.size.x * t.rect.size.y
	var n: int = clampi(roundi(area / 120.0), 1, 2) if t.kind != RoomTheme.DATA else 1
	var shapes: Array[Vector2] = [Vector2(3, 1.5), Vector2(2, 2), Vector2(4, 1), Vector2(1.5, 3)]
	for i in n:
		var size: Vector2 = shapes[rng.randi_range(0, shapes.size() - 1)]
		var p: Vector2 = _find(t, rng, size)
		if p == Vector2.INF:
			continue
		_blocked.append(Rect2(p - size * 0.5, size).grow(0.5))
		l.windows.floor_quad(Vector3(p.x, 0.008, p.y), size, Color.WHITE, 0.0, true)
		l.glow(Vector3(p.x, 0.021, p.y), size + Vector2(2.4, 2.2), Color("ff5a1e"), 0.20)

func _floor_detail(t: RoomTheme, l: RoomLayers, rng: RandomNumberGenerator) -> void:
	if t.kind == RoomTheme.CARPET or t.kind == RoomTheme.PARQUET:
		var jokes: PackedStringArray = ["</>", "sudo", "200 OK", "WIP", "^C ^V", "42"]
		for i in clampi(roundi(t.rect.size.x * t.rect.size.y / 70.0), 1, 4):
			var size := Vector2(rng.randf_range(2.4, 3.2), rng.randf_range(1.7, 2.2))
			var p: Vector2 = _find(t, rng, size)
			if p == Vector2.INF:
				continue
			_blocked.append(Rect2(p - size * 0.5, size).grow(0.3))
			# Cool and warm rugs take turns.
			var tone: Color = t.accent if i % 2 == 0 else Color("ff9d5c")
			PropFactory.rug(l, Vector3(p.x, 0, p.y), size.x, size.y, 0.0, tone, false)
			var word: String = jokes[(i + absi(hash(t.id))) % jokes.size()]
			var h: float = minf(0.62, (size.x - 0.8) / Lettering.aspect(word))
			Lettering.ground(l, word, p, h, tone.lerp(Color.WHITE, 0.45), 0.8, 0.024)
	elif t.kind == RoomTheme.LEGACY or t.kind == RoomTheme.CONCRETE:
		# Worn hazard tape around an empty lot.
		var size := Vector2(2.4, 1.6)
		var p: Vector2 = _find(t, rng, size)
		if p != Vector2.INF:
			_blocked.append(Rect2(p - size * 0.5, size))
			_hazard_frame(l, p, size)
	elif t.is_technical():
		# Aisle markings between the racks.
		var z: float = t.rect.get_center().y
		var c := Color("e8c14a")
		c.a = 0.06
		for s in [-1.0, 1.0]:
			var x: float = t.rect.position.x + 1.4
			while x < t.rect.end.x - 1.6:
				var r := Rect2(x, z + s * 1.0 - 0.03, 0.55, 0.06)
				if _free(r, t):
					l.decals.floor_quad(Vector3(x + 0.27, 0.011, z + s * 1.0), Vector2(0.5, 0.05), c)
				x += 0.9
	# Loose paper, stains and cups' rings.
	var paper: int = 9 if not t.is_technical() else 3
	for i in paper:
		var p := Vector2(rng.randf_range(t.rect.position.x + 0.6, t.rect.end.x - 0.6), rng.randf_range(t.rect.position.y + 0.6, t.rect.end.y - 0.6))
		var c := Color(0.80, 0.82, 0.88, 0.0).darkened(rng.randf() * 0.3)
		var on_title: bool = false
		for b in _blocked:
			on_title = on_title or b.has_point(p)
		if on_title:
			continue
		l.decals.floor_quad(Vector3(p.x, 0.022 + i * 0.0004, p.y), Vector2(0.16, 0.22), c, rng.randf() * TAU)
		if rng.randf() < 0.45:
			l.decals.floor_quad(Vector3(p.x + 0.12, 0.0225 + i * 0.0004, p.y + 0.09), Vector2(0.16, 0.22), c.darkened(0.12), rng.randf() * TAU)

func _hazard_frame(l: RoomLayers, p: Vector2, size: Vector2) -> void:
	var y: float = 0.011
	var yellow := Color(0.86, 0.62, 0.10, 0.04)
	var black := Color(0.05, 0.05, 0.05, 0.0)
	var n: int = int(size.x / 0.2)
	for i in n:
		var c: Color = yellow if i % 2 == 0 else black
		for s in [-0.5, 0.5]:
			l.decals.floor_quad(Vector3(p.x - size.x * 0.5 + (i + 0.5) * size.x / n, y, p.y + s * size.y), Vector2(size.x / n, 0.1), c)
	n = int(size.y / 0.2)
	for i in n:
		var c: Color = yellow if i % 2 == 0 else black
		for s in [-0.5, 0.5]:
			l.decals.floor_quad(Vector3(p.x + s * size.x, y, p.y - size.y * 0.5 + (i + 0.5) * size.y / n), Vector2(0.1, size.y / n), c)

func _corners(t: RoomTheme, l: RoomLayers, rng: RandomNumberGenerator) -> void:
	if t.is_technical() or t.kind == RoomTheme.WAR:
		return
	var inset: float = 0.38
	var r: Rect2 = t.rect
	for c in [r.position + Vector2(inset, inset), Vector2(r.end.x - inset, r.position.y + inset),
			Vector2(r.position.x + inset, r.end.y - inset), r.end - Vector2(inset, inset)]:
		if rng.randf() < 0.75:
			var spot := Rect2(c - Vector2(0.25, 0.25), Vector2(0.5, 0.5))
			var free: bool = true
			for b in _blocked:
				if b.intersects(spot):
					free = false
			if free:
				PropFactory.leaf_plant(l, Vector3(c.x, 0, c.y), rng.randf_range(0.75, 1.05), rng.randf())

# Cables run from tech objects to the closest side wall along right angles.
func _cables(t: RoomTheme, l: RoomLayers, rng: RandomNumberGenerator) -> void:
	for o in _map.get("mapObjects", []):
		var kind: String = str(o.get("kind", ""))
		if not (kind.begins_with("desk") or kind == "server_rack" or kind == "old_workstation" or kind == "monitoring_panel"):
			continue
		var r: Rect2 = PropFactory.footprint(o)
		var c: Vector2 = r.get_center()
		if not t.rect.has_point(c) or (kind != "server_rack" and rng.randf() < 0.35):
			continue
		var west: bool = c.x - t.rect.position.x < t.rect.end.x - c.x
		var wall_x: float = t.rect.position.x + 0.14 if west else t.rect.end.x - 0.14
		if absf(wall_x - c.x) > 9.0:
			continue
		var n: int = 3 if kind == "server_rack" else 2
		for i in n:
			var off: float = (i - 1) * 0.055
			var y0: float = r.position.y + r.size.y * 0.5 + off
			var y1: float = y0 + rng.randf_range(-0.7, 0.7)
			var bend: float = lerpf(c.x, wall_x, rng.randf_range(0.45, 0.6)) + off
			var pts := PackedVector2Array([Vector2(c.x, y0), Vector2(bend, y0), Vector2(bend + (0.12 if west else -0.12) * -1.0, y0 + signf(y1 - y0) * 0.12), Vector2(bend + (0.12 if west else -0.12) * -1.0, y1), Vector2(wall_x, y1)])
			var col: Color = [Color(0.03, 0.03, 0.04, 0), t.accent.darkened(0.45), Color(0.45, 0.18, 0.08, 0)][i % 3]
			col.a = 0.02
			l.decals.ribbon(pts, 0.0135 + i * 0.0006, 0.032, col)
