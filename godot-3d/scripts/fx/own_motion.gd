class_name OwnMotion
extends RefCounted

# Moves the own figure at once instead of waiting for the server. It walks in
# the same 50 ms steps and by the same rules as app/game/controllers/movement.py.
# Every private_state says where the server has us and how many ticks of which
# input led there. From that spot we replay only the steps it does not know yet,
# so both sides can never drift apart. What is left is a tick more or less when
# a key changes, that is faded out. All values in map pixels.

const TICK: float = 0.05
const RADIUS: float = 20.0
const SNAP: float = 90.0          # vent, meeting
const NEAR: float = 160.0
const MAX_AHEAD: int = 20         # steps without an answer, then we wait
const RESEND_SECONDS: float = 0.3

var x: float = 0.0          # what is shown
var y: float = 0.0
var speed: float = 0.0      # px/s, 0 = the server holds us in place
var bits: int = 0           # see InputSender
var seq: int = 0
var alive: bool = true
var walking: bool = false
var size: Vector2 = Vector2(INF, INF)

var _walls: Array = []
var _near: Array[PackedFloat64Array] = []
var _near_at: Vector2 = Vector2.INF
var _known: bool = false
var _x: float = 0.0         # after the newest step
var _y: float = 0.0
var _from: Vector2 = Vector2.ZERO    # before it, relative to _x, _y
var _shift: Vector2 = Vector2.ZERO   # correction still to be faded out
var _part: float = 0.0      # time since the newest step
var _ahead: Array[Vector3i] = []     # seq, step number within it, bits
var _step_seq: int = -1
var _step_no: int = 0
var _t: float = 0.0
var _resent: float = -INF

func setup(map_data: Dictionary) -> void:
	_walls = map_data.get("collision", [])
	var s: Dictionary = map_data.get("size", {})
	size = Vector2(float(s.get("width", INF)), float(s.get("height", INF)))

# Without the walls (demo scenes) the figure follows the snapshots.
func usable() -> bool:
	return _known and not _walls.is_empty()

# Takes a private_state. True when the server holds other keys than we told it
# (it forgets them in a meeting), then they have to be sent again.
func apply(state: Dictionary) -> bool:
	var before: float = speed
	speed = float(state.get("moveSpeed", 0.0))
	var me: Variant = state.get("me")
	if typeof(me) != TYPE_DICTIONARY:
		return false
	_confirm(float(me.x), float(me.y), int(me.seq), int(me.ticks))
	var differs: bool = int(me.seq) == seq and int(me.bits) != bits
	if speed <= 0.0 or not (differs or before <= 0.0) or _t - _resent < RESEND_SECONDS:
		return false
	_resent = _t
	return true

func _confirm(px: float, py: float, done_seq: int, done_ticks: int) -> void:
	while not _ahead.is_empty() and (_ahead[0].x < done_seq or (_ahead[0].x == done_seq and _ahead[0].y <= done_ticks)):
		_ahead.pop_front()
	if _step_seq == done_seq:
		_step_no = maxi(_step_no, done_ticks)
	var old := Vector2(_x, _y)
	_x = px
	_y = py
	for s in _ahead:
		_walk(s.z)
	var off: Vector2 = old - Vector2(_x, _y)
	if not _known or off.length() > SNAP:
		_known = true
		_shift = Vector2.ZERO
		_from = Vector2.ZERO
	else:
		_shift += off
	_show()

func advance(delta: float) -> void:
	_t += delta
	var dir: bool = (bits & 1 != 0) != (bits & 2 != 0) or (bits & 4 != 0) != (bits & 8 != 0)
	walking = dir and speed > 0.0 and _ahead.size() < MAX_AHEAD
	_part += minf(delta, 0.5)
	while _part >= TICK:
		_part -= TICK
		_from = Vector2.ZERO
		if speed <= 0.0 or _ahead.size() >= MAX_AHEAD:
			continue
		if seq != _step_seq:
			_step_seq = seq
			_step_no = 0
		_step_no += 1
		_ahead.append(Vector3i(seq, _step_no, bits))
		var old := Vector2(_x, _y)
		_walk(bits)
		_from = old - Vector2(_x, _y)
	_shift *= exp(-delta * (6.0 if walking else 4.0))
	_show()

func _show() -> void:
	var back: float = 1.0 - _part / TICK
	x = _x + _from.x * back + _shift.x
	y = _y + _from.y * back + _shift.y

# One tick of MovementController.tick_movement. Keep both in step.
func _walk(held: int) -> void:
	var dx: int = int(held & 8 != 0) - int(held & 4 != 0)
	var dy: int = int(held & 2 != 0) - int(held & 1 != 0)
	if dx == 0 and dy == 0:
		return
	var length: float = sqrt(dx * dx + dy * dy)
	var nx: float = _x + dx / length * speed * TICK
	var ny: float = _y + dy / length * speed * TICK
	if alive:
		_collect()
		if dx != 0:
			for w in _near:
				if nx + RADIUS > w[0] and nx - RADIUS < w[2] and _y + RADIUS > w[1] and _y - RADIUS < w[3]:
					nx = w[0] - RADIUS if dx > 0 else w[2] + RADIUS
		if dy != 0:
			for w in _near:
				if nx + RADIUS > w[0] and nx - RADIUS < w[2] and ny + RADIUS > w[1] and ny - RADIUS < w[3]:
					ny = w[1] - RADIUS if dy > 0 else w[3] + RADIUS
	_x = clampf(nx, 0.0, size.x)
	_y = clampf(ny, 0.0, size.y)

# The maps have hundreds of rectangles, only a handful is ever within reach.
func _collect() -> void:
	if Vector2(_x, _y).distance_to(_near_at) < NEAR * 0.5:
		return
	_near_at = Vector2(_x, _y)
	_near.clear()
	for w: Array in _walls:
		if _x + NEAR > w[0] and _x - NEAR < w[2] and _y + NEAR > w[1] and _y - NEAR < w[3]:
			_near.append(PackedFloat64Array(w))
