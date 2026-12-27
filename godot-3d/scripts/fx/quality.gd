class_name Quality
extends RefCounted

# Global quality setting. The UI calls Quality.set_level(), the world listens
# through add_listener() and applies the change to lights, shadows and effects.
# Persisted in user://quality.cfg.

const LOW: int = 0
const MEDIUM: int = 1
const HIGH: int = 2
const LEVEL_NAMES: PackedStringArray = ["Niedrig", "Mittel", "Hoch"]

# The levels differ in resolution and amounts only. Edge smoothing, glow and
# shadows stay the same: changing them makes the browser rebuild everything it
# draws with, a freeze of several seconds in the middle of a round.
const MSAA: Viewport.MSAA = Viewport.MSAA_2X
# In the browser the canvas itself gets smaller. A laptop with a dense screen
# has nine million pixels, far too many for its graphics. The engine's own 3D
# scaling is no way out: there it halved the frame rate instead of raising it.
const PIXELS: PackedInt32Array = [900_000, 1_500_000, 3_700_000]
const SCALE: PackedFloat32Array = [0.62, 0.8, 1.0]     # outside the browser

const _PATH: String = "user://quality.cfg"

static var auto_downgrade: bool = true
static var _level: int = -1
static var _listeners: Array[Callable] = []

static func level() -> int:
	if _level < 0:
		_load()
	return _level

static func scale_3d() -> float:
	return 1.0 if WebBridge.active() else SCALE[level()]

static func set_level(value: int) -> void:
	var clamped: int = clampi(value, LOW, HIGH)
	# A manual choice wins over the automatic downgrade.
	auto_downgrade = false
	_apply(clamped, true)

static func downgrade() -> bool:
	if not auto_downgrade or level() <= LOW:
		return false
	_apply(level() - 1, false)
	_save("measured")
	return true

static func add_listener(cb: Callable) -> void:
	if not _listeners.has(cb):
		_listeners.append(cb)

static func remove_listener(cb: Callable) -> void:
	_listeners.erase(cb)

static func _apply(value: int, persist: bool) -> void:
	if value == _level:
		return
	_level = value
	WebBridge.limit_pixels(PIXELS[_level])
	if persist:
		_save("quality")
	for i in range(_listeners.size() - 1, -1, -1):
		if _listeners[i].is_valid():
			_listeners[i].call(_level)
		else:
			_listeners.remove_at(i)

static func _save(key: String) -> void:
	var cfg := ConfigFile.new()
	cfg.load(_PATH)
	cfg.set_value("video", key, _level)
	cfg.save(_PATH)

# The choice of the player, else what turned out to run well here last time,
# else a guess.
static func _load() -> void:
	var cfg := ConfigFile.new()
	cfg.load(_PATH)
	var forced: String = OS.get_environment("MCM_QUALITY")
	var fallback: int = MEDIUM if WebBridge.weak_graphics() else HIGH
	var found: Variant = cfg.get_value("video", "measured", fallback)
	if forced != "":
		found = int(forced)
	elif cfg.has_section_key("video", "quality"):
		found = cfg.get_value("video", "quality")
	auto_downgrade = forced == "" and not cfg.has_section_key("video", "quality")
	_level = clampi(int(found), LOW, HIGH)
	WebBridge.limit_pixels(PIXELS[_level])
