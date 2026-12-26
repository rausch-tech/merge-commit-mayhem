class_name VentCheck
extends RefCounted

# Decides whether a jump between two snapshots was a vent. A stalled client
# skips snapshots, and a walking player then jumps as well. Showing that as a
# vent would be false evidence, so a jump only counts when nobody could have
# walked it in that time and both ends lie at connected vents.

const WALK_SPEED: float = 300.0      # px/s, NORMAL_SPEED on the server
const START_RADIUS: float = 90.0     # px, server interaction radius plus slack
const END_RADIUS: float = 25.0       # px, the server puts players on the spot
const TICK: float = 0.05

# vents: game_state.vents. from and to in server pixels, elapsed in seconds.
static func is_vent_jump(vents: Array, from: Vector2, to: Vector2, elapsed: float) -> bool:
	var walked: float = WALK_SPEED * maxf(elapsed, TICK)
	if from.distance_to(to) <= walked * 1.2 + END_RADIUS:
		return false
	for source in vents:
		if _at(source).distance_to(from) > START_RADIUS + walked:
			continue
		for target in vents:
			if str(target.get("id", "")) in source.get("connectedTo", []) and _at(target).distance_to(to) <= END_RADIUS + walked:
				return true
	return false

static func _at(vent: Dictionary) -> Vector2:
	return Vector2(float(vent.get("x", 0)), float(vent.get("y", 0)))
