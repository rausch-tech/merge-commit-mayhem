extends Node

# Autoload "Sfx": the only entry point for sound.
#
#   Sfx.play(&"vote")                       one-shot without position
#   Sfx.play_at(&"footstep", position)      one-shot in the 3D world
#   Sfx.set_music_state(&"meltdown")        crossfades the music layers
#   Sfx.set_volume("Music", 0.5)            0..1, stored in user://settings.cfg
#
# Unknown names, states and buses are ignored. Names live in sound_bank.gd.

const SoundBank = preload("res://scripts/audio/sound_bank.gd")
const AudioSettings = preload("res://scripts/audio/audio_settings.gd")
const MusicMixer = preload("res://scripts/audio/music_mixer.gd")

const FLAT_VOICES: int = 8
const WORLD_VOICES: int = 12

# The listener is the follow camera, roughly 13 m away from the local player.
const WORLD_UNIT_SIZE: float = 14.0
const WORLD_MAX_DISTANCE: float = 34.0

# Steps closer than this in time and space belong to the same walker.
const STEP_GAP: float = 0.22
const STEP_RADIUS: float = 1.2

const SAVE_DELAY: float = 0.5

var _settings: AudioSettings = AudioSettings.new()
var _music: MusicMixer
var _streams: Dictionary = {}  # name -> Array[AudioStream]
var _last_played: Dictionary = {}  # name -> seconds
var _recent_steps: Array[Vector4] = []  # xyz position, w seconds
var _flat_voices: Array[AudioStreamPlayer] = []
var _world_voices: Array[AudioStreamPlayer3D] = []
var _next_flat: int = 0
var _next_world: int = 0
var _pending_state: StringName = &""
var _save_timer: Timer
# Browsers block audio until the first click, key or touch.
var _unlocked: bool = not OS.has_feature("web")


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_settings.setup()
	for sound: StringName in SoundBank.SOUNDS:
		var variants: Array[AudioStream] = []
		for file: String in SoundBank.SOUNDS[sound]["files"]:
			var stream: AudioStream = SoundBank.load_stream(file)
			if stream != null:
				variants.append(stream)
		_streams[sound] = variants
	_music = MusicMixer.new()
	_music.name = "Music"
	add_child(_music)
	for i: int in FLAT_VOICES:
		var flat: AudioStreamPlayer = AudioStreamPlayer.new()
		flat.bus = SoundBank.BUS_EFFECTS
		add_child(flat)
		_flat_voices.append(flat)
	for i: int in WORLD_VOICES:
		var voice: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
		voice.bus = SoundBank.BUS_EFFECTS
		voice.unit_size = WORLD_UNIT_SIZE
		voice.max_distance = WORLD_MAX_DISTANCE
		add_child(voice)
		_world_voices.append(voice)
	_save_timer = Timer.new()
	_save_timer.one_shot = true
	_save_timer.wait_time = SAVE_DELAY
	_save_timer.timeout.connect(_settings.save_volumes)
	add_child(_save_timer)
	if not _unlocked:
		# window_input fires before any node can swallow the event.
		get_window().window_input.connect(_on_window_input)


func _exit_tree() -> void:
	if not _save_timer.is_stopped():
		_settings.save_volumes()
	for flat: AudioStreamPlayer in _flat_voices:
		flat.stop()
	for voice: AudioStreamPlayer3D in _world_voices:
		voice.stop()


func play(sound: StringName) -> void:
	if not _may_play(sound):
		return
	if sound == &"footstep" and not _claim_step(Vector3.ZERO):
		return
	var voice: AudioStreamPlayer = _flat_voices[_next_flat]
	_next_flat = (_next_flat + 1) % FLAT_VOICES
	voice.stream = _pick_stream(sound)
	voice.volume_db = float(SoundBank.SOUNDS[sound]["db"])
	voice.pitch_scale = _pick_pitch(sound)
	voice.play()


func play_at(sound: StringName, position: Vector3) -> void:
	if not _may_play(sound):
		return
	if sound == &"footstep" and not _claim_step(position):
		return
	var voice: AudioStreamPlayer3D = _world_voices[_next_world]
	_next_world = (_next_world + 1) % WORLD_VOICES
	voice.stream = _pick_stream(sound)
	voice.volume_db = float(SoundBank.SOUNDS[sound]["db"])
	voice.pitch_scale = _pick_pitch(sound)
	voice.global_position = position
	voice.play()


func set_music_state(state: StringName) -> void:
	if not SoundBank.STATES.has(state):
		return
	if _unlocked:
		_music.change_state(state)
	else:
		_pending_state = state


func set_volume(bus: String, linear: float) -> void:
	var known: StringName = AudioSettings.resolve_bus(bus)
	if known == &"":
		return
	_settings.apply(known, linear)
	_save_timer.start()  # restarts while a slider is dragged


func get_volume(bus: String) -> float:
	var known: StringName = AudioSettings.resolve_bus(bus)
	return 0.0 if known == &"" else _settings.get_volume(known)


func _may_play(sound: StringName) -> bool:
	if not _unlocked or not SoundBank.SOUNDS.has(sound):
		return false
	if (_streams[sound] as Array).is_empty():
		return false
	if sound == &"footstep":
		return true  # throttled per walker instead
	var now: float = _now()
	var gap: float = float(SoundBank.SOUNDS[sound].get("gap", SoundBank.DEFAULT_GAP))
	if now - float(_last_played.get(sound, -INF)) < gap:
		return false
	_last_played[sound] = now
	return true


func _claim_step(position: Vector3) -> bool:
	var now: float = _now()
	var fresh: Array[Vector4] = []
	for step: Vector4 in _recent_steps:
		if now - step.w < STEP_GAP:
			fresh.append(step)
	_recent_steps = fresh
	for step: Vector4 in _recent_steps:
		if position.distance_to(Vector3(step.x, step.y, step.z)) < STEP_RADIUS:
			return false
	_recent_steps.append(Vector4(position.x, position.y, position.z, now))
	return true


func _pick_stream(sound: StringName) -> AudioStream:
	return (_streams[sound] as Array).pick_random()


func _pick_pitch(sound: StringName) -> float:
	var spread: float = float(SoundBank.SOUNDS[sound].get("pitch", 0.0))
	return 1.0 + randf_range(-spread, spread)


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _on_window_input(event: InputEvent) -> void:
	if event is InputEventKey or event is InputEventMouseButton or event is InputEventScreenTouch:
		_unlock()


func _unlock() -> void:
	if _unlocked:
		return
	_unlocked = true
	if get_window().window_input.is_connected(_on_window_input):
		get_window().window_input.disconnect(_on_window_input)
	if _pending_state != &"":
		_music.change_state(_pending_state)
