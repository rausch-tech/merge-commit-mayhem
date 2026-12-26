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
# draws with, a freeze of several seconds in the middle of a round. Measured,
# the resolution saves as much as all three together.
const MSAA: Viewport.MSAA = Viewport.MSAA_4X
const SCALE: PackedFloat32Array = [0.62, 0.8, 1.0]

const _PATH: String = "user://quality.cfg"

static var auto_downgrade: bool = true
static var _level: int = -1
static var _listeners: Array[Callable] = []

static func level() -> int:
	if _level < 0:
		_load()
	return _level

static func set_level(value: int) -> void:
	var clamped: int = clampi(value, LOW, HIGH)
	# A manual choice wins over the automatic downgrade.
	auto_downgrade = false
	_apply(clamped, true)

static func downgrade() -> bool:
	if not auto_downgrade or level() <= LOW:
		return false
	_apply(level() - 1, false)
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
	if persist:
		var cfg := ConfigFile.new()
		cfg.set_value("video", "quality", _level)
		cfg.save(_PATH)
	for i in range(_listeners.size() - 1, -1, -1):
		if _listeners[i].is_valid():
			_listeners[i].call(_level)
		else:
			_listeners.remove_at(i)

static func _load() -> void:
	_level = HIGH
	var forced: String = OS.get_environment("MCM_QUALITY")
	if forced != "":
		_level = clampi(int(forced), LOW, HIGH)
		auto_downgrade = false
		return
	var cfg := ConfigFile.new()
	if cfg.load(_PATH) == OK:
		_level = clampi(int(cfg.get_value("video", "quality", HIGH)), LOW, HIGH)
		auto_downgrade = false
