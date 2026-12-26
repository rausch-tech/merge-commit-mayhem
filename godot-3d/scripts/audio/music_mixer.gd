extends Node

# Looping layers that fade in and out per music state. Silent layers are
# stopped so they cost no mixing time.

const SoundBank = preload("res://scripts/audio/sound_bank.gd")
const SILENT_DB: float = -60.0

var state: StringName = &""

var _players: Dictionary = {}  # layer -> AudioStreamPlayer
var _tween: Tween


func _ready() -> void:
	for layer: StringName in SoundBank.LAYERS:
		var info: Dictionary = SoundBank.LAYERS[layer]
		var stream: AudioStream = SoundBank.load_stream(str(info["file"]))
		if stream == null:
			continue
		# .import files are not versioned, so the loop flag is set here. The
		# generated WAV files carry their loop range themselves.
		if stream is AudioStreamOggVorbis:
			(stream as AudioStreamOggVorbis).loop = true
		var player: AudioStreamPlayer = AudioStreamPlayer.new()
		player.name = "Layer_" + String(layer)
		player.stream = stream
		player.bus = info["bus"]
		player.volume_db = SILENT_DB
		# Web builds decode samples completely up front. Loops stay streamed.
		player.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
		add_child(player)
		_players[layer] = player


func _exit_tree() -> void:
	for player: AudioStreamPlayer in _players.values():
		player.stop()


func change_state(next: StringName) -> void:
	if next == state:
		return
	state = next
	if _tween != null:
		_tween.kill()
	var config: Dictionary = SoundBank.STATES[next]
	var levels: Dictionary = config["layers"]
	var seconds: float = float(config["fade"])
	_tween = create_tween().set_parallel(true)
	for layer: StringName in _players:
		var player: AudioStreamPlayer = _players[layer]
		if levels.has(layer):
			if not player.playing:
				player.volume_db = SILENT_DB
				player.play()
			_fade(player, float(levels[layer]), seconds)
		elif player.playing:
			_fade(player, SILENT_DB, seconds).finished.connect(player.stop)


func audible_layers() -> Array[StringName]:
	var result: Array[StringName] = []
	for layer: StringName in _players:
		if (_players[layer] as AudioStreamPlayer).playing:
			result.append(layer)
	return result


# Fades amplitude, not decibels: a dB ramp leaves a hole in the crossfade.
func _fade(player: AudioStreamPlayer, target_db: float, seconds: float) -> PropertyTweener:
	return _tween.tween_property(player, "volume_linear", db_to_linear(target_db), seconds)
