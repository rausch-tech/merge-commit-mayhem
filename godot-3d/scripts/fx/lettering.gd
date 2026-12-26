class_name Lettering
extends RefCounted

# Builds lettering as flat meshes and finds the best free place on the floor.
# All text of a room ends up in one mesh (RoomLayers.texts).

const CELL: float = 0.4
const MAX_HEIGHT: float = 0.80
const MIN_HEIGHT: float = 0.40
const LINE_GAP: float = 0.42          # share of the letter height
const FONT_SIZE: int = 48
const S: float = Protocol.WORLD_SCALE
# Objects hide the floor behind them: height of the object times this.
const SHADOW: float = 0.66

static var _spaced: FontVariation
static var _cache: Dictionary = {}    # text -> TextMesh, triangulation is slow
static var _read: Dictionary = {}     # TextMesh -> its arrays, reading them back is slow as well

static func font() -> Font:
	if _spaced == null:
		_spaced = FontVariation.new()
		_spaced.base_font = WorldOverlayView.pick_font()
		_spaced.spacing_glyph = 5
	return _spaced

static func _mesh(text: String, spaced: bool) -> TextMesh:
	var key: String = "%s/%s" % [text, spaced]
	if _cache.has(key):
		return _cache[key]
	var tm := TextMesh.new()
	_cache[key] = tm
	tm.text = text
	tm.font = font() if spaced else WorldOverlayView.pick_font()
	tm.font_size = FONT_SIZE
	tm.pixel_size = 0.01
	tm.depth = 0.0
	tm.curve_step = 1.0
	return tm

static func _arrays(tm: TextMesh) -> Array:
	if not _read.has(tm):
		_read[tm] = tm.get_mesh_arrays()
	return _read[tm]

# Size of the glyph box for a letter height of 1.
static func aspect(text: String) -> float:
	var box: Vector3 = _mesh(text, true).get_aabb().size
	return box.x / maxf(box.y, 0.01)

# Neon sign on a wall, fitted into width x height around at.
static func wall(l: RoomLayers, text: String, at: Vector3, width: float, height: float, col: Color, cut: float) -> void:
	var tm: TextMesh = _mesh(text, false)
	var box: AABB = tm.get_aabb()
	var k: float = minf(width / maxf(box.size.x, 0.01), height / maxf(box.size.y, 0.01))
	var xf := Transform3D(Basis.from_scale(Vector3(k, k, 1.0)), at) * Transform3D(Basis.IDENTITY, -box.get_center())
	l.texts.mesh(_arrays(tm), xf, col.srgb_to_linear(), Vector2(2.1, 1.0), Vector2(cut, 0.0))

# One line on the floor, readable from the south. height is the glyph box.
static func ground(l: RoomLayers, text: String, at: Vector2, height: float, col: Color, gain: float, y: float = 0.017) -> void:
	var tm: TextMesh = _mesh(text, true)
	var box: AABB = tm.get_aabb()
	var k: float = height / maxf(box.size.y, 0.01)
	var flat := Basis(Vector3.RIGHT, -PI * 0.5) * Basis.from_scale(Vector3(k, k, 1.0))
	var xf := Transform3D(flat, Vector3(at.x, y, at.y)) * Transform3D(Basis.IDENTITY, -box.get_center())
	l.texts.mesh(_arrays(tm), xf, col.srgb_to_linear(), Vector2(gain, 0.0), Vector2.ZERO)

# Room name as a light inlay with a hairline below. Returns the used area.
static func title(l: RoomLayers, t: RoomTheme, blocked: Array[Rect2]) -> Rect2:
	var text: String = t.title.to_upper()
	var layouts: Array = [[text]]
	var words: PackedStringArray = text.split(" ", false)
	if words.size() >= 2:
		var last: String = words[words.size() - 1]
		layouts.append([" ".join(words.slice(0, -1)), last])
	var grid := FreeGrid.new(t.rect, blocked)
	var best: Dictionary = {}
	for lines in layouts:
		var widest: float = 0.0
		for line in lines:
			widest = maxf(widest, aspect(line))
		var found: Dictionary = _fit(grid, t, widest, lines.size())
		# Two lines only when they allow clearly larger letters.
		if best.is_empty() or (found.score > best.score * 1.3):
			best = found
			best["lines"] = lines
	var h: float = best.h
	var c: Vector2 = best.center
	var n: int = (best.lines as Array).size()
	var total: float = _block_height(h, n)
	# Light inlay on dark floors, printed ink on the pale data centre floor.
	var ink: bool = t.kind == RoomTheme.DATA and t.base.get_luminance() > 0.35
	var col: Color = t.accent.lerp(Color("31404c"), 0.55).darkened(0.55) if ink else t.accent.lerp(Color.WHITE, 0.72)
	var y0: float = c.y - total * 0.5
	for i in n:
		ground(l, best.lines[i], Vector2(c.x, y0 + h * 0.5 + i * h * (1.0 + LINE_GAP)), h, col, 0.9 if ink else 1.05)
	# Hairline with a short accent bar, like a printed heading.
	var w: float = best.w
	var line_y: float = y0 + total - 0.03
	var hair: Color = t.accent
	hair.a = 0.30
	l.decals.floor_quad(Vector3(c.x, 0.0165, line_y), Vector2(w, 0.022), hair)
	hair.a = 0.75
	l.decals.floor_quad(Vector3(c.x - w * 0.5 + w * 0.09, 0.0168, line_y), Vector2(w * 0.18, 0.055), hair)
	return Rect2(c - Vector2(w, total) * 0.5, Vector2(w, total)).grow(0.12)

static func _block_height(h: float, lines: int) -> float:
	return h * lines + h * LINE_GAP * (lines - 1) + h * 0.36

static func _fit(grid: FreeGrid, t: RoomTheme, ratio: float, lines: int) -> Dictionary:
	var h: float = MAX_HEIGHT
	while h > MIN_HEIGHT:
		var w: float = h * ratio
		if w <= t.rect.size.x * 0.62:
			var spot: Vector2 = grid.find(Vector2(w, _block_height(h, lines)))
			if spot != Vector2.INF:
				return {"h": h, "w": w, "center": spot, "score": h}
		h -= 0.06
	# Nothing is free: the least covered spot at the smallest size.
	h = minf(MIN_HEIGHT, t.rect.size.x * 0.7 / ratio)
	var size := Vector2(h * ratio, _block_height(h, lines))
	return {"h": h, "w": size.x, "center": grid.find(size, true), "score": h * 0.5}


# Occupied cells of a room with an integral image, so a free rectangle test is
# four lookups.
class FreeGrid:
	var _rect: Rect2
	var _nx: int
	var _nz: int
	var _sum: PackedInt32Array = PackedInt32Array()

	func _init(rect: Rect2, blocked: Array[Rect2]) -> void:
		_rect = rect
		_nx = int(rect.size.x / CELL)
		_nz = int(rect.size.y / CELL)
		var used := PackedByteArray()
		used.resize(_nx * _nz)
		for b in blocked:
			var r: Rect2 = b.intersection(rect)
			if r.size.x <= 0.0 or r.size.y <= 0.0:
				continue
			var x1: int = mini(int(ceilf((r.end.x - rect.position.x) / CELL)), _nx)
			var z1: int = mini(int(ceilf((r.end.y - rect.position.y) / CELL)), _nz)
			for z in range(int((r.position.y - rect.position.y) / CELL), z1):
				for x in range(int((r.position.x - rect.position.x) / CELL), x1):
					used[z * _nx + x] = 1
		_sum.resize((_nx + 1) * (_nz + 1))
		for z in _nz:
			var row: int = 0
			for x in _nx:
				row += used[z * _nx + x]
				_sum[(z + 1) * (_nx + 1) + x + 1] = _sum[z * (_nx + 1) + x + 1] + row

	func _count(x0: int, z0: int, x1: int, z1: int) -> int:
		var w: int = _nx + 1
		return _sum[z1 * w + x1] - _sum[z0 * w + x1] - _sum[z1 * w + x0] + _sum[z0 * w + x0]

	# Centre of the free spot closest to the preferred area (middle, slightly
	# towards the camera), or the least covered one.
	func find(size: Vector2, allow_covered: bool = false) -> Vector2:
		var sx: int = int(ceilf(size.x / CELL))
		var sz: int = int(ceilf(size.y / CELL))
		var edge: int = int(0.8 / CELL)
		var south: int = int(1.3 / CELL)
		var wish := Vector2(_nx * 0.5 - sx * 0.5, _nz * 0.62 - sz * 0.5)
		var best := Vector2.INF
		var best_cost: float = INF
		for z in range(edge, _nz - sz - south + 1):
			for x in range(edge, _nx - sx - edge + 1):
				var cost: float = Vector2(x, z).distance_squared_to(wish) * 0.05
				if cost >= best_cost:
					continue
				var hits: int = _count(x, z, x + sx, z + sz)
				if hits > 0 and not allow_covered:
					continue
				cost += hits * 40.0
				if cost < best_cost:
					best_cost = cost
					best = Vector2(x + sx * 0.5, z + sz * 0.5) * CELL + _rect.position
		if best == Vector2.INF and allow_covered:
			return _rect.get_center()
		return best
