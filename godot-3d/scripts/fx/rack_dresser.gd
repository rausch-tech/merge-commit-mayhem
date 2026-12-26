class_name RackDresser
extends RefCounted

# Everything that belongs to rows of server racks: cold and hot aisles in the
# floor, cable trays above the racks and the mist seeds. Derived from the map
# objects, purely decorative, nothing blocks.

const S: float = Protocol.WORLD_SCALE
const COLD: Color = Color(0.12, 0.72, 1.0)
const HOT: Color = Color(1.0, 0.30, 0.06)
const REACH: float = 2.05            # racks closer than this form one row
const TRAY_Y: float = 1.60

# x and z divided by the map size, phase, size (plus 0.5 for hot air).
var mist: Array[Color] = []

var _size: Vector2
var _racks: Array[Rect2] = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

func _init(map: Dictionary, size: Vector2) -> void:
	_size = size
	_rng.seed = 77
	for o in map.get("mapObjects", []):
		if str(o.get("kind", "")) == "server_rack":
			_racks.append(PropFactory.footprint(o))

# Returns the floor areas that are taken.
func dress(t: RoomTheme, l: RoomLayers) -> Array[Rect2]:
	var used: Array[Rect2] = []
	var mine: Array[Rect2] = []
	for r in _racks:
		if t.rect.has_point(r.get_center()):
			mine.append(r)
	if mine.is_empty():
		return used
	var rows: Array[Rect2] = _runs(mine, true)
	for column in _runs(mine, false):
		_column(t, l, column, used)
	# Rows right behind each other belong to one block.
	var done: Array[bool] = []
	done.resize(rows.size())
	for i in rows.size():
		if done[i]:
			continue
		var block: Rect2 = rows[i]
		_tray(l, Vector2(rows[i].position.x, rows[i].get_center().y), Vector2(rows[i].end.x, rows[i].get_center().y))
		for k in range(i + 1, rows.size()):
			if done[k] or absf(rows[k].position.x - block.position.x) > 0.3 or rows[k].position.y - block.end.y > 0.8:
				continue
			done[k] = true
			_tray(l, Vector2(rows[k].position.x, rows[k].get_center().y), Vector2(rows[k].end.x, rows[k].get_center().y))
			if rows[k].position.y - block.end.y > 0.2:
				_strip(l, Rect2(block.position.x, block.end.y, block.size.x, rows[k].position.y - block.end.y), true, false, used)
			block = block.merge(rows[k])
		_block(t, l, block, used)
	return used

# Consumes the racks that stand next to each other and returns their hull.
func _runs(list: Array[Rect2], horizontal: bool) -> Array[Rect2]:
	var along: int = 0 if horizontal else 1
	list.sort_custom(func(a: Rect2, b: Rect2) -> bool:
		if absf(a.position[1 - along] - b.position[1 - along]) > 0.05:
			return a.position[1 - along] < b.position[1 - along]
		return a.position[along] < b.position[along])
	var out: Array[Rect2] = []
	var rest: Array[Rect2] = []
	var i: int = 0
	while i < list.size():
		var hull: Rect2 = list[i]
		var n: int = 1
		while i + n < list.size() and absf(list[i + n].position[1 - along] - list[i].position[1 - along]) < 0.05 \
				and list[i + n].get_center()[along] - list[i + n - 1].get_center()[along] <= REACH:
			hull = hull.merge(list[i + n])
			n += 1
		if n > 1:
			out.append(hull)
		else:
			rest.append(list[i])
		i += n
	list.assign(rest)
	return out

func _block(t: RoomTheme, l: RoomLayers, b: Rect2, used: Array[Rect2]) -> void:
	var south: float = minf(t.rect.end.y - b.end.y, 1.2)
	var north: float = minf(b.position.y - t.rect.position.y - 0.08, 1.2)
	var cold_south: bool = south > 0.6
	if cold_south:
		var s := Rect2(b.position.x - 0.1, b.end.y + 0.02, b.size.x + 0.2, south)
		_strip(l, s, false, false, used)
		_label(l, s, false, s.end.y + 0.24, used)
	if north > 0.6:
		var n := Rect2(b.position.x - 0.1, b.position.y - north - 0.02, b.size.x + 0.2, north)
		_strip(l, n, cold_south, false, used)
		if not cold_south:
			_label(l, n, false, n.position.y - 0.24, used)

func _column(t: RoomTheme, l: RoomLayers, c: Rect2, used: Array[Rect2]) -> void:
	_tray(l, Vector2(c.get_center().x, c.position.y), Vector2(c.get_center().x, c.end.y))
	var east: bool = c.get_center().x < t.rect.get_center().x
	var w: float = 1.0
	var x: float = c.end.x + 0.04 if east else c.position.x - w - 0.04
	_strip(l, Rect2(x, c.position.y, w, c.size.y), false, true, used)
	# Warm air rises in the gaps against the wall.
	l.glow(Vector3(c.get_center().x, 0.02, c.get_center().y), Vector2(1.9, c.size.y + 1.0), HOT, 0.32)

func _label(l: RoomLayers, strip: Rect2, hot: bool, z: float, used: Array[Rect2]) -> void:
	var text: String = "HEISSGANG  42 °C" if hot else "KALTGANG  18 °C"
	var h: float = 0.24
	var w: float = Lettering.aspect(text) * h
	if w > strip.size.x:
		return
	var at := Vector2(strip.position.x + w * 0.5 + 0.05, z)
	Lettering.ground(l, text, at, h, (HOT if hot else COLD).darkened(0.55), 0.9)
	used.append(Rect2(at - Vector2(w, h) * 0.5, Vector2(w, h)).grow(0.1))

func _strip(l: RoomLayers, r: Rect2, hot: bool, vertical: bool, used: Array[Rect2]) -> void:
	var c: Vector2 = r.get_center()
	var col: Color = HOT if hot else COLD
	col.a = 1.0 if hot else 0.0
	var size: Vector2 = Vector2(r.size.y, r.size.x) if vertical else r.size
	l.aisles.floor_quad(Vector3(c.x, 0.008, c.y), size, col, PI * 0.5 if vertical else 0.0, true)
	l.glow(Vector3(c.x, 0.024, c.y), r.size * Vector2(1.25, 1.0) + Vector2(1.2, 1.9), col, 0.30 if hot else 0.24)
	used.append(r)
	var area: float = r.size.x * r.size.y
	for i in int(ceilf(area * (1.1 if hot else 2.6))):
		var p := Vector2(_rng.randf_range(r.position.x, r.end.x), _rng.randf_range(r.position.y, r.end.y))
		mist.append(Color(p.x / _size.x, _rng.randf(), p.y / _size.y, _rng.randf() * 0.49 + (0.5 if hot else 0.0)))

# Ladder tray with coloured cables and a yellow fibre duct next to it.
func _tray(l: RoomLayers, a: Vector2, b: Vector2) -> void:
	var dir: Vector2 = (b - a).normalized()
	var length: float = a.distance_to(b) + 0.36
	var mid: Vector2 = (a + b) * 0.5
	var xf := Transform3D(Basis(Vector3.UP, -dir.angle()), Vector3(mid.x, TRAY_Y, mid.y))
	var steel := Color(0.46, 0.52, 0.60, 0.0)
	for s in [-0.12, 0.12]:
		l.props.box(Vector3(0, 0, s - 0.08), Vector3(length, 0.05, 0.018), steel, Vector2.ZERO, xf)
	var n: int = maxi(2, int(length / 0.38))
	for i in n:
		l.props.box(Vector3(-length * 0.5 + (i + 0.5) * length / n, -0.02, -0.08), Vector3(0.035, 0.02, 0.24), steel.darkened(0.3), Vector2.ZERO, xf)
	var cables: Array[Color] = [Color(0.05, 0.06, 0.08, 0.0), Color(0.07, 0.24, 0.42, 0.0), Color(0.09, 0.10, 0.13, 0.0)]
	for i in 3:
		l.props.box(Vector3(0, 0.0, -0.145 + i * 0.065), Vector3(length - 0.06, 0.04, 0.045), cables[i], Vector2.ZERO, xf)
	var fibre := Color(0.80, 0.50, 0.06, 0.04)
	l.props.box(Vector3(0, 0.02, 0.17), Vector3(length, 0.06, 0.07), fibre, Vector2.ZERO, xf)
	# Drops down to the racks.
	var drops: int = maxi(2, roundi(length / 1.5))
	for i in drops:
		var x: float = -length * 0.5 + (i + 0.5) * length / drops
		l.props.box(Vector3(x, -0.13, 0.17), Vector3(0.04, 0.24, 0.04), fibre, Vector2.ZERO, xf)
		l.props.box(Vector3(x + 0.12, -0.13, -0.08), Vector3(0.06, 0.24, 0.10), Color(0.10, 0.11, 0.14, 0.0), Vector2.ZERO, xf)

# One mist cloud for the whole map, or null without racks.
func make_mist() -> MultiMeshInstance3D:
	if mist.is_empty():
		return null
	for i in range(mist.size() - 1, 0, -1):    # even thinning at low quality
		var k: int = _rng.randi_range(0, i)
		var tmp: Color = mist[i]
		mist[i] = mist[k]
		mist[k] = tmp
	var mm: MultiMesh = SparkMesh.from_data(mist)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/mist.gdshader")
	mat.set_shader_parameter("map_size", _size)
	var mi: MultiMeshInstance3D = SparkMesh.instance(mm, mat, AABB(Vector3.ZERO, Vector3(_size.x, 2.5, _size.y)))
	mi.name = "Mist"
	return mi
