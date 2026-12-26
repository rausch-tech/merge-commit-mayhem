extends RefCounted

# Static tables behind the Sfx autoload: which file plays for which name, how
# loud, and which looping layers are audible in which music state.

const BASE: String = "res://assets/audio/"

const BUS_MASTER: StringName = &"Master"
const BUS_MUSIC: StringName = &"Music"
const BUS_EFFECTS: StringName = &"Effects"

const DEFAULT_VOLUMES: Dictionary = {
	BUS_MASTER: 0.8,
	BUS_MUSIC: 0.6,
	BUS_EFFECTS: 0.9,
}

# files: variants, one is picked at random. db: gain. pitch: random spread.
# gap: seconds during which a repeated call is dropped.
const SOUNDS: Dictionary = {
	&"task_done": {"files": ["sting/task_complete.ogg"], "db": -4.0},
	&"sabotage": {"files": ["event/sabotage.wav"], "db": -9.0},
	&"meltdown_start": {"files": ["event/meltdown_start.wav"], "db": -8.0, "gap": 1.0},
	&"meltdown_tick": {"files": ["event/meltdown_tick.wav"], "db": -14.0, "gap": 0.2},
	&"meltdown_resolved": {"files": ["event/meltdown_resolved.wav"], "db": -8.0, "gap": 1.0},
	&"takedown": {"files": ["sting/kill.ogg"], "db": -10.0},
	&"body_found": {"files": ["event/body_found.wav"], "db": -7.0, "gap": 1.0},
	&"meeting": {"files": ["sting/meeting.ogg"], "db": -12.0, "gap": 1.0},
	&"vote": {"files": ["event/vote.wav"], "db": -10.0, "pitch": 0.06},
	&"chat": {"files": ["event/chat.wav"], "db": -18.0, "pitch": 0.04, "gap": 0.08},
	&"emote": {"files": ["event/emote.wav"], "db": -14.0, "pitch": 0.12},
	&"win": {"files": ["event/win.wav"], "db": -7.0, "gap": 1.0},
	&"lose": {"files": ["event/lose.wav"], "db": -7.0, "gap": 1.0},
	&"role_reveal": {"files": ["sting/role_reveal.ogg"], "db": -12.0, "gap": 1.0},
	&"vent": {"files": ["event/vent.wav"], "db": -9.0, "pitch": 0.05},
	&"repair": {"files": ["event/repair.wav"], "db": -8.0, "pitch": 0.03},
	&"footstep":
	{
		"files":
		[
			"footsteps/footstep_carpet_000.ogg",
			"footsteps/footstep_carpet_001.ogg",
			"footsteps/footstep_carpet_002.ogg",
			"footsteps/footstep_carpet_003.ogg",
			"footsteps/footstep_carpet_004.ogg",
		],
		"db": -10.0,
		"pitch": 0.08,
	},
	&"ui_click": {"files": ["ui/click.ogg"], "db": -10.0, "pitch": 0.03},
}

# Drops double triggers from two callers in the same moment.
const DEFAULT_GAP: float = 0.03

const LAYERS: Dictionary = {
	&"lobby": {"file": "music/lobby_loop.ogg", "bus": BUS_MUSIC},
	&"game": {"file": "music/game_loop.ogg", "bus": BUS_MUSIC},
	&"tension": {"file": "music/tension_loop.wav", "bus": BUS_MUSIC},
	&"meeting": {"file": "music/meeting_loop.wav", "bus": BUS_MUSIC},
	&"lava": {"file": "music/lava_loop.wav", "bus": BUS_EFFECTS},
}

# state -> audible layers with their level in dB. "fade" is the crossfade time.
const STATES: Dictionary = {
	&"lobby": {"fade": 1.8, "layers": {&"lobby": -9.0}},
	&"playing": {"fade": 2.0, "layers": {&"game": -7.0}},
	&"meltdown": {"fade": 0.7, "layers": {&"game": -11.0, &"tension": -9.0, &"lava": -13.0}},
	&"meeting": {"fade": 0.9, "layers": {&"meeting": -13.0}},
	&"ended": {"fade": 3.0, "layers": {&"lobby": -13.0}},
}


static func load_stream(file: String) -> AudioStream:
	var path: String = BASE + file
	if not ResourceLoader.exists(path):
		push_warning("[sfx] missing audio file " + path)
		return null
	return load(path) as AudioStream
