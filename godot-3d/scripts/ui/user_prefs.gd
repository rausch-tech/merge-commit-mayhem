class_name UserPrefs
extends RefCounted

# Remembered choices. Volumes are stored by the Sfx autoload itself.

const PATH: String = "user://prefs.cfg"
const QUALITY_SCRIPT: String = "res://scripts/fx/quality.gd"

static var _file: ConfigFile


static func read(key: String, fallback: Variant) -> Variant:
	return _load().get_value("prefs", key, fallback)


static func write(key: String, value: Variant) -> void:
	var file: ConfigFile = _load()
	file.set_value("prefs", key, value)
	file.save(PATH)


static func _load() -> ConfigFile:
	if _file == null:
		_file = ConfigFile.new()
		_file.load(PATH)
	return _file


static func volume(bus: String) -> float:
	var sfx: Node = UiKit._sfx()
	if sfx != null and sfx.has_method("get_volume"):
		return float(sfx.call("get_volume", bus))
	return 1.0


static func set_volume(bus: String, value: float) -> void:
	var sfx: Node = UiKit._sfx()
	if sfx != null and sfx.has_method("set_volume"):
		sfx.call("set_volume", bus, value)


static func quality_script() -> Script:
	return load(QUALITY_SCRIPT) as Script if ResourceLoader.exists(QUALITY_SCRIPT) else null


static func fullscreen() -> bool:
	var mode: DisplayServer.WindowMode = DisplayServer.window_get_mode()
	return mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN


static func set_fullscreen(on: bool) -> void:
	DisplayServer.window_set_mode(
		DisplayServer.WINDOW_MODE_FULLSCREEN if on else DisplayServer.WINDOW_MODE_WINDOWED
	)
	# Browsers only allow fullscreen from a click, so it is not restored there.
	if not WebBridge.active():
		write("fullscreen", on)
