class_name OwnMotion
extends RefCounted

# Moves the own figure at once, by the rules of app/game/controllers/movement.py,
# instead of waiting for the server. The server stays in charge: its positions
# are older than ours by one round trip, so they are compared with the path we
# took lately. On the path means agreement. Next to it, the figure is led back
# gently, far off (vent, meeting) it jumps. All values in map pixels.

const RADIUS: float = 20.0
const SNAP: float = 120.0
const PATH_SECONDS: float = 0.8
const SILENCE_SECONDS: float = 1.0
const NEAR: float = 160.0
# A step ends on a server tick, up to 15 px off. Not worth sliding feet.
const STANDING_SLACK: float = 6.0

var x: float = 0.0
var y: float = 0.0
var speed: float = 0.0      # px/s from private_state.moveSpeed
var bits: int = 0           # see InputSender
var alive: bool = true
var walking: bool = false
var size: Vector2 = Vector2(INF, INF)

var _walls: Array = []
var _near: Array[PackedFloat64Array] = []
var _near_at: Vector2 = Vector2.INF
var _path: PackedVector3Array = PackedVector3Array()   # x, y, time
var _t: float = 0.0
var _heard: float = -INF
var _error: Vector2 = Vector2.ZERO
var _off_for: int = 0

func setup(map_data: Dictionary) -> void:
	_walls = map_data.get("collision", [])
	var s: Dictionary = map_data.get("size", {})
	size = Vector2(float(s.get("width", INF)), float(s.get("height", INF)))

# Without the walls (old server, demo scenes) the figure follows the snapshots.
func usable() -> bool:
	return not _walls.is_empty() and _heard > -INF

func snap_to(px: float, py: float) -> void:
	x = px
	y = py
	_error = Vector2.ZERO
	_off_for = 0
	_path.clear()
	_remember()

func on_server(px: float, py: float) -> void:
	var first: bool = _heard == -INF
	_heard = _t
	var off: Vector2 = _off_path(Vector2(px, py))
	if first or off.length() > SNAP:
		snap_to(px, py)
		return
	_error = off
	_off_for = _off_for + 1 if off.length() > 25.0 else 0

func advance(delta: float) -> void:
	_t += delta
	var dx: int = int(bits & 8 != 0) - int(bits & 4 != 0)
	var dy: int = int(bits & 2 != 0) - int(bits & 1 != 0)
	walking = (dx != 0 or dy != 0) and speed > 0.0 and _t - _heard < SILENCE_SECONDS
	if walking:
		var left: float = minf(delta, 0.25)
		var pace: float = speed / sqrt(dx * dx + dy * dy)
		while left > 0.0:
			var dt: float = minf(left, 0.05)
			left -= dt
			_step(dx * pace * dt, dy * pace * dt, alive)
	_correct(delta)
	_remember()

func _correct(delta: float) -> void:
	if not walking and _error.length() < STANDING_SLACK:
		return
	var part: Vector2 = _error * (1.0 - exp(-delta * (8.0 if walking else 5.0)))
	var before: Vector2 = Vector2(x, y)
	# Held back by a wall the server got past: go through it.
	_step(part.x, part.y, alive and _off_for < 8)
	var moved: Vector2 = Vector2(x, y) - before
	_error -= moved
	# The path moves along, otherwise the same error would count twice.
	for i in _path.size():
		_path[i] += Vector3(moved.x, moved.y, 0.0)

# One axis after the other, that makes the figure slide along walls.
func _step(sx: float, sy: float, solid: bool) -> void:
	var nx: float = x + sx
	var ny: float = y + sy
	if solid:
		_collect()
		for w in _near:
			if y + RADIUS > w[1] and y - RADIUS < w[3]:
				if sx > 0.0 and x + RADIUS <= w[0] and nx + RADIUS > w[0]:
					nx = w[0] - RADIUS
				elif sx < 0.0 and x - RADIUS >= w[2] and nx - RADIUS < w[2]:
					nx = w[2] + RADIUS
		for w in _near:
			if nx + RADIUS > w[0] and nx - RADIUS < w[2]:
				if sy > 0.0 and y + RADIUS <= w[1] and ny + RADIUS > w[1]:
					ny = w[1] - RADIUS
				elif sy < 0.0 and y - RADIUS >= w[3] and ny - RADIUS < w[3]:
					ny = w[3] + RADIUS
	x = clampf(nx, 0.0, size.x)
	y = clampf(ny, 0.0, size.y)

# The maps have up to 1000 rectangles, only a handful is ever within reach.
func _collect() -> void:
	var here: Vector2 = Vector2(x, y)
	if here.distance_to(_near_at) < NEAR * 0.5:
		return
	_near_at = here
	_near.clear()
	for w: Array in _walls:
		if x + NEAR > w[0] and x - NEAR < w[2] and y + NEAR > w[1] and y - NEAR < w[3]:
			_near.append(PackedFloat64Array(w))

func _remember() -> void:
	_path.append(Vector3(x, y, _t))
	var old: int = 0
	while old < _path.size() - 1 and _t - _path[old].z > PATH_SECONDS:
		old += 1
	if old > 0:
		_path = _path.slice(old)

func _off_path(p: Vector2) -> Vector2:
	var best: Vector2 = p - Vector2(x, y)
	for i in range(1, _path.size()):
		var a := Vector2(_path[i - 1].x, _path[i - 1].y)
		var b := Vector2(_path[i].x, _path[i].y)
		var d: Vector2 = p - Geometry2D.get_closest_point_to_segment(p, a, b)
		if d.length_squared() < best.length_squared():
			best = d
	return best
