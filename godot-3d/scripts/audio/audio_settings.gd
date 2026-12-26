extends RefCounted

# Bus setup and volume persistence (user://settings.cfg, section "audio").
# Other sections of the file belong to other scripts and are preserved.

const SoundBank = preload("res://scripts/audio/sound_bank.gd")
const SECTION: String = "audio"

var path: String = "user://settings.cfg"
var _volumes: Dictionary = SoundBank.DEFAULT_VOLUMES.duplicate()


func setup() -> void:
	for bus: StringName in [SoundBank.BUS_MUSIC, SoundBank.BUS_EFFECTS]:
		if AudioServer.get_bus_index(bus) >= 0:
			continue
		AudioServer.add_bus()
		var index: int = AudioServer.bus_count - 1
		AudioServer.set_bus_name(index, bus)
		AudioServer.set_bus_send(index, SoundBank.BUS_MASTER)
	load_volumes()


func load_volumes() -> void:
	var config: ConfigFile = ConfigFile.new()
	config.load(path)  # a missing file simply leaves the defaults
	for bus: StringName in _volumes:
		var stored: Variant = config.get_value(
			SECTION, String(bus).to_lower(), SoundBank.DEFAULT_VOLUMES[bus]
		)
		if stored is float or stored is int:
			apply(bus, float(stored))


func apply(bus: StringName, linear: float) -> void:
	if not is_finite(linear):
		return
	var value: float = clampf(linear, 0.0, 1.0)
	_volumes[bus] = value
	var index: int = AudioServer.get_bus_index(bus)
	AudioServer.set_bus_mute(index, value < 0.001)
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(value, 0.001)))


func get_volume(bus: StringName) -> float:
	return float(_volumes[bus])


func save_volumes() -> void:
	var config: ConfigFile = ConfigFile.new()
	config.load(path)
	for bus: StringName in _volumes:
		config.set_value(SECTION, String(bus).to_lower(), _volumes[bus])
	var error: Error = config.save(path)
	if error != OK:
		push_warning("[sfx] could not save %s: %s" % [path, error_string(error)])


# Accepts "music", "Music" or &"Music". Returns &"" for unknown buses.
static func resolve_bus(bus: String) -> StringName:
	for known: StringName in SoundBank.DEFAULT_VOLUMES:
		if String(known).to_lower() == bus.to_lower():
			return known
	return &""
