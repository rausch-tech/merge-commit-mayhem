class_name SnapshotClock
extends RefCounted

# Playout clock for the 20 Hz snapshots. The server numbers its ticks, so lost,
# bundled and extra snapshots all land where they belong on the timeline.
# Playback runs behind the newest tick by as much as the connection currently
# needs, and speeds up or slows down by a few percent to stay there.

const TICK: float = 0.05
const MIN_DELAY: float = 0.10
const MAX_DELAY: float = 0.35
# Kept on top of the worst recent lateness.
const MARGIN: float = 0.085

var head: float = 0.0      # timeline position of the newest snapshot
var play: float = 0.0      # timeline position being rendered
var delay: float = 0.10

var _started: bool = false
var _now: float = 0.0
var _best: float = 0.0     # arrival minus tick time of the fastest snapshots
var _late: float = 0.0     # worst recent lateness, fades slowly

# Without a number every snapshot counts as one tick.
func on_snapshot(number: int = -1) -> void:
	head = number * TICK if number >= 0 else head + TICK
	var offset: float = _now - head
	if not _started or absf(offset - _best) > 2.0:
		_started = true
		_best = offset
		_late = 0.0
		play = head - delay
	# The slow rise follows a connection that got longer for good.
	_best = minf(offset, _best + 0.0005)
	_late = maxf(offset - _best, _late * 0.998)
	delay = clampf(_late + MARGIN, MIN_DELAY, MAX_DELAY)

func advance(delta: float) -> void:
	_now += delta
	if not _started:
		return
	# Measured against the steady clock, not against the last arrival: one late
	# snapshot must not slow the playback down.
	var error: float = (_now - _best - delay) - play
	if absf(error) > 0.5:
		play += error
		return
	play += delta * clampf(1.0 + error * 2.0, 0.8, 1.25)
