class_name PlayerSync
extends Node3D

# Owns the visible characters. players[] only contains who is in sight, so a
# missing entry fades out instead of counting as dead. Names, colours and the
# publicly known alive state come from roster[].

signal local_died
signal teleported(id: String, from: Vector3, to: Vector3, elapsed: float)
signal emoted(id: String, at: Vector3)

const CHARACTER_SCENE: PackedScene = preload("res://scenes/character.tscn")

var clock: SnapshotClock = SnapshotClock.new()
var motion: OwnMotion = OwnMotion.new()
var local_id: String = ""
var characters: Dictionary = {}   # id -> Character
var roster: Dictionary = {}       # id -> roster entry

var _local_alive: bool = true
var _known_local: bool = false
var _seen: Dictionary = {}

func apply_state(state: Dictionary) -> void:
	clock.on_snapshot(int(state.get("tick", -1)))
	for r in state.get("roster", []):
		roster[str(r.get("id", ""))] = r
	_seen.clear()
	for p in state.get("players", []):
		var id: String = str(p.get("id", ""))
		if id == "":
			continue
		_seen[id] = true
		_apply_player(id, p)
	for id in characters:
		if not _seen.has(id):
			(characters[id] as Character).leaving = true

func _apply_player(id: String, p: Dictionary) -> void:
	var ch: Character = characters.get(id)
	if ch == null:
		ch = CHARACTER_SCENE.instantiate() as Character
		ch.setup(id, str(p.get("name", "?")), str(p.get("color", "")), bool(p.get("isAlive", true)), id == local_id)
		ch.teleported.connect(func(from: Vector3, to: Vector3, elapsed: float) -> void: teleported.emit(id, from, to, elapsed))
		if id == local_id:
			ch.fade = 0.99
			ch.motion = motion
		characters[id] = ch
		add_child(ch)
	elif ch.leaving:
		ch.leaving = false
		ch.forget_history()
	var before: String = ch.emote
	ch.set_player_data(p)
	if ch.emote != "" and ch.emote != before:
		emoted.emit(id, ch.position)
	ch.push_snapshot(clock.head, float(p.get("x", 0)), float(p.get("y", 0)))
	if id == local_id:
		motion.alive = ch.is_alive
		motion.on_server(float(p.get("x", 0)), float(p.get("y", 0)))
		if _known_local and _local_alive and not ch.is_alive:
			local_died.emit()
		_local_alive = ch.is_alive
		_known_local = true

func tick(delta: float) -> void:
	clock.advance(delta)
	motion.advance(delta)
	var gone: String = ""
	for id in characters:
		var ch: Character = characters[id]
		ch.tick(delta, clock)
		if ch.leaving and ch.fade <= 0.0:
			gone = id
	if gone != "":
		(characters[gone] as Character).queue_free()
		characters.erase(gone)

func local() -> Character:
	return characters.get(local_id)

func local_alive() -> bool:
	return _local_alive

# Someone to look at when the own figure is missing (late join, spectator).
func anchor() -> Character:
	var me: Character = characters.get(local_id)
	if me != null:
		return me
	for id in characters:
		return characters[id]
	return null

# True when this player was standing at the given spot a moment ago: a body
# that appears there is a fresh take-down, not an old find.
func was_just_at(player_name: String, at: Vector3) -> bool:
	for id in characters:
		var ch: Character = characters[id]
		if ch.player_name == player_name and ch.fade > 0.05 and (ch.leaving or not ch.is_alive):
			return ch.position.distance_to(at) < 1.6
	return false

func name_of(id: String) -> String:
	if roster.has(id):
		return str(roster[id].get("name", "?"))
	var ch: Character = characters.get(id)
	return ch.player_name if ch != null else "?"
