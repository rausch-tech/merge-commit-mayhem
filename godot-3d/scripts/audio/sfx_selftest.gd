extends Node

# Headless check of the Sfx autoload:
#   godot --headless --path godot-3d res://scripts/audio/sfx_selftest.tscn
# Exit code 0 when every name and state works and the engine logged no error.

const SoundBank = preload("res://scripts/audio/sound_bank.gd")
const AudioSettings = preload("res://scripts/audio/audio_settings.gd")

const NAMES: Array[StringName] = [
	&"task_done", &"sabotage", &"meltdown_start", &"meltdown_tick", &"meltdown_resolved",
	&"takedown", &"body_found", &"meeting", &"vote", &"chat", &"emote", &"win", &"lose",
	&"role_reveal", &"vent", &"repair", &"footstep", &"ui_click",
]
const STATES: Array[StringName] = [&"lobby", &"playing", &"meltdown", &"meeting", &"ended"]
const TEST_CONFIG: String = "user://sfx_selftest.cfg"


class ErrorCounter:
	extends Logger
	var messages: Array[String] = []
	var _mutex: Mutex = Mutex.new()

	func _log_error(
		_function: String, _file: String, _line: int, code: String, rationale: String,
		_editor_notify: bool, _error_type: int, _backtraces: Array[ScriptBacktrace]
	) -> void:
		_mutex.lock()
		messages.append(code + " " + rationale)
		_mutex.unlock()


var _failures: Array[String] = []
var _errors: ErrorCounter = ErrorCounter.new()
var _sfx: Node


func _ready() -> void:
	OS.add_logger(_errors)
	_sfx = get_node_or_null(^"/root/Sfx")
	if _sfx == null:
		_expect(false, "autoload Sfx is registered")
	else:
		await _run()
	OS.remove_logger(_errors)
	for message: String in _errors.messages:
		_failures.append("engine error: " + message)
	for failure: String in _failures:
		print("FAIL  ", failure)
	print("sfx selftest: ", "OK" if _failures.is_empty() else "%d failures" % _failures.size())
	get_tree().quit(0 if _failures.is_empty() else 1)


func _run() -> void:
	# Keep the settings of the developer out of the test.
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_CONFIG))
	_sfx._settings.path = TEST_CONFIG
	_sfx._settings.load_volumes()
	_test_files()
	await _test_input_gate()
	await _test_sounds()
	_test_footsteps()
	await _test_states()
	await _test_volumes()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_CONFIG))
	# Playbacks still in the mixer at exit are reported as leaks.
	for player: AudioStreamPlayer in _sfx._music._players.values():
		player.stop()
	await _silence()
	await get_tree().create_timer(0.3).timeout


func _test_files() -> void:
	_expect(SoundBank.SOUNDS.size() == NAMES.size(), "bank holds exactly the contract names")
	for sound: StringName in NAMES:
		_expect(SoundBank.SOUNDS.has(sound), "bank knows " + sound)
		var wanted: int = (SoundBank.SOUNDS[sound]["files"] as Array).size()
		_expect((_sfx._streams[sound] as Array).size() == wanted, "all files load for " + sound)
	_expect(_sfx._music._players.size() == SoundBank.LAYERS.size(), "all music layers load")
	for layer: StringName in _sfx._music._players:
		var stream: AudioStream = _sfx._music._players[layer].stream
		var loops: bool = false
		if stream is AudioStreamOggVorbis:
			loops = (stream as AudioStreamOggVorbis).loop
		elif stream is AudioStreamWAV:
			var wav: AudioStreamWAV = stream
			loops = wav.loop_mode == AudioStreamWAV.LOOP_FORWARD and wav.loop_end > 0
		_expect(loops, "layer %s loops" % layer)


func _test_input_gate() -> void:
	_sfx._unlocked = false
	get_window().window_input.connect(_sfx._on_window_input)
	_sfx.set_music_state(&"lobby")
	_sfx.play(&"chat")
	_expect(_sfx._music.audible_layers().is_empty(), "no music before the first input")
	_expect(_playing(_sfx._flat_voices) == 0, "no effects before the first input")
	var click: InputEventMouseButton = InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	Input.parse_input_event(click)
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(_sfx._unlocked, "first click unlocks audio")
	_expect(_sfx._music.state == &"lobby", "pending state starts after the first input")


func _test_sounds() -> void:
	for sound: StringName in NAMES:
		await _silence()
		_sfx.play(sound)
		_expect(_playing(_sfx._flat_voices) == 1, "play %s" % sound)
		await _silence()
		_sfx.play_at(sound, Vector3(40.0, 0.0, 40.0))
		_expect(_playing(_sfx._world_voices) == 1, "play_at %s" % sound)
	await _silence()
	_sfx.play(&"does_not_exist")
	_sfx.play_at(&"does_not_exist", Vector3.ONE)
	_sfx.play("")
	_expect(_playing(_sfx._flat_voices) == 0, "unknown names stay silent")
	for i: int in 40:
		_sfx.play(NAMES[i % NAMES.size()])  # more calls than voices


func _test_footsteps() -> void:
	_sfx._recent_steps.clear()
	for voice: AudioStreamPlayer3D in _sfx._world_voices:
		voice.stop()
	for i: int in 20:
		_sfx.play_at(&"footstep", Vector3(5.0 + i * 0.01, 0.0, 5.0))
	_expect(_playing(_sfx._world_voices) == 1, "steps of one walker are throttled")
	_sfx.play_at(&"footstep", Vector3(12.0, 0.0, 5.0))
	_expect(_playing(_sfx._world_voices) == 2, "a second walker is heard as well")


func _test_states() -> void:
	for state: StringName in STATES:
		await _silence()
		_sfx.set_music_state(state)
		_expect(_sfx._music.state == state, "state " + state)
		await get_tree().create_timer(float(SoundBank.STATES[state]["fade"]) + 0.4).timeout
		var wanted: Array = (SoundBank.STATES[state]["layers"] as Dictionary).keys()
		var heard: Array = _sfx._music.audible_layers()
		wanted.sort()
		heard.sort()
		_expect(wanted == heard, "layers of %s: %s" % [state, heard])
		var peak: float = await _master_peak(1.0)
		print("%s: master peak %.1f dB" % [state, peak])
		_expect(peak > -45.0 and peak < -1.0, "level in state " + state)
	_sfx.set_music_state(&"nonsense")
	_expect(_sfx._music.state == &"ended", "unknown state is ignored")
	for i: int in 10:  # rapid switching must end in the last state only
		_sfx.set_music_state(STATES[i % STATES.size()])
	_sfx.set_music_state(&"playing")
	await get_tree().create_timer(2.4).timeout
	_expect(_sfx._music.audible_layers() == [&"game"], "rapid switching settles")


func _test_volumes() -> void:
	var other: ConfigFile = ConfigFile.new()
	other.set_value("video", "quality", 2)
	other.save(TEST_CONFIG)
	_sfx.set_volume("music", 0.25)
	_sfx.set_volume("Effects", 7.0)
	_sfx.set_volume("Master", 0.0)
	_sfx.set_volume("Nope", 0.5)
	_expect(is_equal_approx(_sfx.get_volume("Music"), 0.25), "music volume is set")
	_expect(is_equal_approx(_sfx.get_volume("effects"), 1.0), "volume is clamped")
	_expect(AudioServer.is_bus_mute(0), "zero mutes the bus")
	await get_tree().create_timer(0.8).timeout
	var stored: ConfigFile = ConfigFile.new()
	_expect(stored.load(TEST_CONFIG) == OK, "settings file is written")
	_expect(is_equal_approx(float(stored.get_value("audio", "music", -1.0)), 0.25), "music stored")
	_expect(int(stored.get_value("video", "quality", 0)) == 2, "foreign sections survive")
	var fresh: AudioSettings = AudioSettings.new()
	fresh.path = TEST_CONFIG
	fresh.setup()
	_expect(is_equal_approx(fresh.get_volume(&"Music"), 0.25), "volume survives a restart")
	_expect(AudioServer.bus_count == 3, "buses are not duplicated")


func _silence() -> void:
	for voice: Node in _sfx._flat_voices + _sfx._world_voices:
		voice.call("stop")
	_sfx._last_played.clear()
	_sfx._recent_steps.clear()
	await get_tree().process_frame


func _playing(voices: Array) -> int:
	return voices.filter(func(voice: Node) -> bool: return voice.get("playing")).size()


func _master_peak(seconds: float) -> float:
	var peak: float = -200.0
	var end: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		await get_tree().process_frame
		peak = maxf(peak, AudioServer.get_bus_peak_volume_left_db(0, 0))
	return peak


func _expect(condition: bool, label: String) -> void:
	if not condition:
		_failures.append(label)
