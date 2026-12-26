class_name WallBuilder
extends RefCounted

# Turns wall segments, doors and the map border into one mesh per room row and
# reports free wall spans facing the camera for the room dresser.

const FULL: float = 1.5
const LOW: float = 0.34
const THICK: float = 0.16
const BAY: float = 2.0
const S: float = Protocol.WORLD_SCALE

const CAP: Color = Color("8f9cc4")
const FRAME: Color = Color("2a2f42")
const POST: Color = Color("20222e")

# [{room, x0, x1, z, cut}] in world units; z is the wall face towards the room.
var spans: Array[Dictionary] = []
# Open bays of the outer border: [{room, pos: Vector2, inward: Vector2}]
var windows: Array[Dictionary] = []

var _themes: Array[RoomTheme] = []
var _batch: MeshBatch = MeshBatch.new()

func build(parent: Node3D, map: Dictionary, themes: Array[RoomTheme], materials: WorldMaterials) -> void:
	_themes = themes
	var size: Dictionary = map.get("size", {})
	var rooms: Array = map.get("rooms", [])
	for seg in WallGeometry.compute_segments(rooms, map.get("doors", []), size):
		_wall(seg)
	for door in WallGeometry.compute_doors(rooms, map.get("doors", [])):
		_door(door)
	_perimeter(float(size.get("width", 4800)) * S, float(size.get("height", 3200)) * S)
	parent.add_child(_batch.to_instance("WallMesh", materials.wall, true))

func _theme_at(p: Vector2) -> RoomTheme:
	for t in _themes:
		if t.rect.has_point(p):
			return t
	return null

func _wall(seg: Dictionary) -> void:
	var a: float = seg.start * S
	var b: float = seg.end * S
	var pos: float = seg.pos * S
	var mid: float = (a + b) * 0.5
	if seg.axis == "y":
		var north: RoomTheme = _theme_at(Vector2(mid, pos - 0.3))
		var south: RoomTheme = _theme_at(Vector2(mid, pos + 0.3))
		_slab_x(a, b, pos, FULL, _wall_color(north), _wall_color(south), Vector2(pos, FULL), _accent(north), _accent(south))
		if south != null and b - a > 0.8:
			spans.append({"room": south.id, "x0": a + 0.15, "x1": b - 0.15, "z": pos + THICK * 0.5, "cut": pos})
	else:
		var west: RoomTheme = _theme_at(Vector2(pos - 0.3, mid))
		var east: RoomTheme = _theme_at(Vector2(pos + 0.3, mid))
		_slab_z(a, b, pos, FULL, _wall_color(west), _wall_color(east), _accent(west), _accent(east))

func _wall_color(t: RoomTheme) -> Color:
	var c: Color = t.wall if t != null else Color("3a4260")
	c.a = 0.0
	return c

func _accent(t: RoomTheme) -> Color:
	var c: Color = t.accent if t != null else Color("5aa9ff")
	c.a = 0.55
	return c

# Wall along x at depth z. Faces north and south get their room colours.
func _slab_x(a: float, b: float, z: float, h: float, cn: Color, cs: Color, uv2: Vector2, an: Color, as_: Color) -> void:
	var t: float = THICK * 0.5
	_batch.quad(Vector3(a, 0, z + t), Vector3(b, 0, z + t), Vector3(b, h, z + t), Vector3(a, h, z + t), cs, uv2)
	_batch.quad(Vector3(b, 0, z - t), Vector3(a, 0, z - t), Vector3(a, h, z - t), Vector3(b, h, z - t), cn, uv2)
	_batch.quad(Vector3(a, 0, z - t), Vector3(a, 0, z + t), Vector3(a, h, z + t), Vector3(a, h, z - t), cs, uv2)
	_batch.quad(Vector3(b, 0, z + t), Vector3(b, 0, z - t), Vector3(b, h, z - t), Vector3(b, h, z + t), cs, uv2)
	_batch.box(Vector3((a + b) * 0.5, h + 0.03, z), Vector3(b - a + 0.02, 0.06, THICK + 0.05), _cap(), uv2)
	_batch.quad(Vector3(a, 0.05, z + t + 0.012), Vector3(b, 0.05, z + t + 0.012), Vector3(b, 0.085, z + t + 0.012), Vector3(a, 0.085, z + t + 0.012), as_)
	_batch.quad(Vector3(b, 0.05, z - t - 0.012), Vector3(a, 0.05, z - t - 0.012), Vector3(a, 0.085, z - t - 0.012), Vector3(b, 0.085, z - t - 0.012), an)

func _slab_z(a: float, b: float, x: float, h: float, cw: Color, ce: Color, aw: Color, ae: Color) -> void:
	var t: float = THICK * 0.5
	_batch.quad(Vector3(x + t, 0, b), Vector3(x + t, 0, a), Vector3(x + t, h, a), Vector3(x + t, h, b), ce)
	_batch.quad(Vector3(x - t, 0, a), Vector3(x - t, 0, b), Vector3(x - t, h, b), Vector3(x - t, h, a), cw)
	_batch.quad(Vector3(x - t, 0, b), Vector3(x + t, 0, b), Vector3(x + t, h, b), Vector3(x - t, h, b), cw)
	_batch.quad(Vector3(x + t, 0, a), Vector3(x - t, 0, a), Vector3(x - t, h, a), Vector3(x + t, h, a), cw)
	_batch.box(Vector3(x, h + 0.03, (a + b) * 0.5), Vector3(THICK + 0.05, 0.06, b - a + 0.02), _cap())
	_batch.quad(Vector3(x + t + 0.012, 0.05, b), Vector3(x + t + 0.012, 0.05, a), Vector3(x + t + 0.012, 0.085, a), Vector3(x + t + 0.012, 0.085, b), ae)
	_batch.quad(Vector3(x - t - 0.012, 0.05, a), Vector3(x - t - 0.012, 0.05, b), Vector3(x - t - 0.012, 0.085, b), Vector3(x - t - 0.012, 0.085, a), aw)

func _cap() -> Color:
	var c: Color = CAP
	c.a = 0.05
	return c

func _door(door: Dictionary) -> void:
	var half: float = door.width * 0.5 * S
	var c: float = door.center * S
	var pos: float = door.pos * S
	var light := Color("ffd27a")
	if door.kind == "glass_panel":
		light = Color("8fe8ff")
	elif door.kind == "vault":
		light = Color("ff7a5a")
	light.a = 0.75
	var frame: Color = FRAME
	frame.a = 0.0
	for side in [-1.0, 1.0]:
		var o: float = c + side * (half + 0.02)
		var inner: float = c + side * (half - 0.075)
		if door.axis == "y":
			var uv2 := Vector2(pos, FULL + 0.12)
			_batch.box(Vector3(o, (FULL + 0.12) * 0.5, pos), Vector3(0.18, FULL + 0.12, THICK + 0.14), frame, uv2)
			_batch.box(Vector3(inner, (FULL + 0.02) * 0.5, pos), Vector3(0.022, FULL - 0.1, 0.06), light, Vector2(pos, FULL + 0.02))
		else:
			_batch.box(Vector3(pos, (FULL + 0.12) * 0.5, o), Vector3(THICK + 0.14, FULL + 0.12, 0.18), frame)
			_batch.box(Vector3(pos, FULL * 0.5, inner), Vector3(0.06, FULL - 0.1, 0.022), light)
	# Threshold plate with hazard-free light strips on both sides.
	var plate := Color("3b4154")
	plate.a = 0.0
	light.a = 0.5
	var along: float = half * 2.0
	if door.axis == "y":
		_batch.floor_quad(Vector3(c, 0.006, pos), Vector2(along, 0.42), plate)
		for s in [-1.0, 1.0]:
			_batch.floor_quad(Vector3(c, 0.009, pos + s * 0.17), Vector2(along - 0.2, 0.025), light)
	else:
		_batch.floor_quad(Vector3(pos, 0.006, c), Vector2(0.42, along), plate)
		for s in [-1.0, 1.0]:
			_batch.floor_quad(Vector3(pos + s * 0.17, 0.009, c), Vector2(0.025, along - 0.2), light)

# Outer border: solid bays alternate with open window frames so the lava sea
# shows through. It stands just outside the walkable area.
func _perimeter(w: float, h: float) -> void:
	var off: float = 0.10
	_border_x(0.0, w, -off, true)
	_border_x(0.0, w, h + off, false)
	_border_z(0.0, h, -off)
	_border_z(0.0, h, w + off)

func _border_x(a: float, b: float, z: float, north: bool) -> void:
	var bays: int = maxi(1, roundi((b - a) / BAY))
	var step: float = (b - a) / bays
	var solid_from: float = -1.0
	for i in bays:
		var x0: float = a + i * step
		var x1: float = x0 + step
		var t: RoomTheme = _theme_at(Vector2((x0 + x1) * 0.5, z + (0.6 if north else -0.6)))
		var solid: bool = north and _is_solid(i, t)
		var uv2 := Vector2(z, FULL)
		if solid:
			_slab_x(x0, x1, z, FULL, _wall_color(t), _wall_color(t), uv2, _accent(t), _accent(t))
			if solid_from < 0.0:
				solid_from = x0
		else:
			_window_x(x0, x1, z, t, uv2)
			if t != null:
				windows.append({"room": t.id, "pos": Vector2((x0 + x1) * 0.5, z), "inward": Vector2(0, 1 if north else -1)})
		var next_theme: RoomTheme = _theme_at(Vector2(x1 + 0.3, z + 0.6)) if i + 1 < bays else null
		var next_solid: bool = north and i + 1 < bays and _is_solid(i + 1, next_theme)
		if solid_from >= 0.0 and not next_solid:
			_add_spans(solid_from, x1, z)
			solid_from = -1.0

# A closed stretch may run past a partition wall: one span per room.
func _add_spans(x0: float, x1: float, z: float) -> void:
	for t in _themes:
		if absf(t.rect.position.y - z) > 0.3:
			continue
		var from: float = maxf(x0, t.rect.position.x)
		var to: float = minf(x1, t.rect.end.x)
		if to - from > 0.8:
			spans.append({"room": t.id, "x0": from + 0.15, "x1": to - 0.15, "z": z + THICK * 0.5, "cut": z})

# Two closed bays, two open ones. The NOC needs its whole wall for screens.
static func _is_solid(i: int, t: RoomTheme) -> bool:
	return i % 4 == 1 or i % 4 == 2 or (t != null and t.id == "noc")

func _window_x(x0: float, x1: float, z: float, t: RoomTheme, uv2: Vector2) -> void:
	var c: Color = _wall_color(t)
	var m: float = (x0 + x1) * 0.5
	var post: Color = POST
	post.a = 0.0
	_batch.box(Vector3(m, 0.17, z), Vector3(x1 - x0, 0.34, THICK), c, Vector2(z, 0.34))
	_batch.box(Vector3(m, 0.36, z), Vector3(x1 - x0, 0.05, THICK + 0.05), _cap(), Vector2(z, 0.335))
	_batch.box(Vector3(m, FULL + 0.03, z), Vector3(x1 - x0, 0.06, THICK), post, uv2)
	_batch.box(Vector3(x0, FULL * 0.5, z), Vector3(0.07, FULL, THICK), post, uv2)
	_batch.box(Vector3(m, FULL * 0.5, z), Vector3(0.04, FULL, 0.06), post, uv2)

func _border_z(a: float, b: float, x: float) -> void:
	var bays: int = maxi(1, roundi((b - a) / BAY))
	var step: float = (b - a) / bays
	var post: Color = POST
	post.a = 0.0
	for i in bays:
		var z0: float = a + i * step
		var m: float = z0 + step * 0.5
		var t: RoomTheme = _theme_at(Vector2(x + (0.6 if x < 1.0 else -0.6), m))
		if t != null and i % 2 == 0:
			windows.append({"room": t.id, "pos": Vector2(x, m), "inward": Vector2(1 if x < 1.0 else -1, 0)})
		_batch.box(Vector3(x, 0.17, m), Vector3(THICK, 0.34, step), _wall_color(t))
		_batch.box(Vector3(x, 0.36, m), Vector3(THICK + 0.05, 0.05, step), _cap())
		_batch.box(Vector3(x, FULL + 0.03, m), Vector3(THICK, 0.06, step), post)
		_batch.box(Vector3(x, FULL * 0.5, z0), Vector3(THICK, FULL, 0.07), post)
