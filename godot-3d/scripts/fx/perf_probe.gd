class_name PerfProbe
extends Node

# Watches frame time and lowers the quality level when it stays bad. Prints
# render statistics when MCM_PERF is set.

const WINDOW: float = 4.0
const BAD_MS: float = 24.0        # below ~42 fps
const WARMUP: float = 6.0

var _elapsed: float = 0.0
var _frames: int = 0
var _warmup: float = WARMUP
var _verbose: bool = false

func _init() -> void:
	name = "PerfProbe"
	_verbose = OS.get_environment("MCM_PERF") != ""

func _process(delta: float) -> void:
	# Loading is slow by nature and says nothing about the round.
	if ShaderWarmup.loading():
		_warmup = WARMUP
		return
	# Background tabs and window drags deliver huge deltas, ignore them.
	if delta > 0.5:
		return
	if _warmup > 0.0:
		_warmup -= delta
		return
	_elapsed += delta
	_frames += 1
	if _elapsed < WINDOW:
		return
	var ms: float = _elapsed * 1000.0 / _frames
	_elapsed = 0.0
	_frames = 0
	if _verbose:
		print("[perf] ", stats(ms))
	if ms > BAD_MS and not OS.has_feature("movie") and Quality.downgrade():
		_warmup = WARMUP
		print("[perf] %.1f ms per frame, quality lowered to %d" % [ms, Quality.level()])

static func stats(ms: float) -> String:
	return "%.1f ms, draws %d, primitives %d, objects %d" % [
		ms,
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
	]
