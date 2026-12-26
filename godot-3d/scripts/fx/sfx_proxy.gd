class_name SfxProxy
extends RefCounted

# Thin guard around the Sfx autoload (scripts/audio/sfx.gd). A missing autoload
# or method is a no-op, so demo scenes and tests run without audio.

static func _node() -> Node:
	var loop := Engine.get_main_loop() as SceneTree
	return loop.root.get_node_or_null(^"Sfx") if loop != null else null

static func play(sound: String) -> void:
	var n: Node = _node()
	if n != null and n.has_method("play"):
		n.call("play", sound)

static func play_at(sound: String, position: Vector3) -> void:
	var n: Node = _node()
	if n != null and n.has_method("play_at"):
		n.call("play_at", sound, position)

static func music(state: String) -> void:
	var n: Node = _node()
	if n != null and n.has_method("set_music_state"):
		n.call("set_music_state", state)
