class_name Pace
extends RefCounted

# Splits long work over frames. `await Pace.rest()` between two steps returns at
# once while the frame has time left, otherwise in the next frame. Without it
# the browser shows a frozen picture and the server gets no answer.

const BUDGET_USEC: int = 22000

static var _until: int = 0


static func rest() -> void:
	if Time.get_ticks_usec() < _until:
		return
	await (Engine.get_main_loop() as SceneTree).process_frame
	_until = Time.get_ticks_usec() + BUDGET_USEC
