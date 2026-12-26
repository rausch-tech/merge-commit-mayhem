class_name SnapshotClock
extends RefCounted

# Playout clock for the 20 Hz snapshots. Every game_state counts as one tick on
# a virtual timeline, playback runs slightly behind the newest tick and speeds
# up or slows down by a few percent to stay there. Network jitter disappears.

const TICK: float = 0.05
const REMOTE_DELAY: float = 0.10
const LOCAL_DELAY: float = 0.055

var head: float = 0.0      # timeline position of the newest snapshot
var play: float = 0.0      # timeline position being rendered (remote players)

var _started: bool = false

func on_snapshot() -> void:
	head += TICK
	if not _started:
		_started = true
		play = head - REMOTE_DELAY

func advance(delta: float) -> void:
	if not _started:
		return
	var error: float = (head - REMOTE_DELAY) - play
	if absf(error) > 0.4:
		play = head - REMOTE_DELAY
		return
	play += delta * clampf(1.0 + error * 2.5, 0.75, 1.35)

func local_play() -> float:
	return play + (REMOTE_DELAY - LOCAL_DELAY)
