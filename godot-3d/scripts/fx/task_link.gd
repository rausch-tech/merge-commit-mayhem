class_name TaskLink
extends Node

# Hold-E tasks and the mini game modal: everything between a task marker and
# the server.

# A tap can be over before mini_game_started arrives. Stopping at once would
# cancel the game that is about to open. Same value as in static/input.js.
const TAP_GRACE: float = 0.4

const MODAL_SCRIPT: Script = preload("res://scripts/mini_game_modal.gd")

var ws: WSClient
var held: String = ""

var _modal: CanvasLayer = null
var _age: float = 0.0                # seconds since the last press
var _late_stop: String = ""          # task whose stop waits for the grace time

func _init() -> void:
	name = "TaskLink"

func is_modal_open() -> bool:
	return _modal != null

func press(task_id: String) -> void:
	if _modal != null or held != "" or task_id == "":
		return
	if _late_stop != "" and _late_stop != task_id:
		_send_stop(_late_stop)
	_late_stop = ""
	_age = 0.0
	held = task_id
	ws.send(Protocol.TYPE_TASK_HOLD_START, {"taskId": task_id})

# Once the mini game is open the hold belongs to the session, so letting go of
# E must not cancel it.
func release() -> void:
	if _modal != null or held == "":
		return
	if _age < TAP_GRACE:
		_late_stop = held
	else:
		_send_stop(held)
	held = ""

func _process(delta: float) -> void:
	_age += delta
	if _late_stop != "" and _age >= TAP_GRACE:
		_send_stop(_late_stop)
		_late_stop = ""

func _send_stop(task_id: String) -> void:
	ws.send(Protocol.TYPE_TASK_HOLD_STOP, {"taskId": task_id})

func handle(type_: String, payload: Dictionary) -> bool:
	match type_:
		Protocol.TYPE_MINI_GAME_STARTED:
			_open(payload)
		Protocol.TYPE_MINI_GAME_STATE:
			if _modal != null and _modal.has_method("apply_view"):
				_modal.call("apply_view", payload.get("view", {}))
		Protocol.TYPE_MINI_GAME_COMPLETED:
			if _modal != null and _modal.has_method("on_complete"):
				_modal.call("on_complete", bool(payload.get("success", false)), str(payload.get("reason", "")))
			close()
		_:
			return false
	return true

func close() -> void:
	held = ""
	_late_stop = ""
	if _modal != null:
		_modal.queue_free()
		_modal = null

func _open(payload: Dictionary) -> void:
	_late_stop = ""
	if _modal != null:
		_modal.queue_free()
	var modal := CanvasLayer.new()
	modal.set_script(MODAL_SCRIPT)
	add_child(modal)
	_modal = modal
	if held == "":
		held = str(payload.get("taskId", ""))
	if modal.has_method("setup"):
		modal.call("setup", str(payload.get("taskId", "")), str(payload.get("miniGameId", "")),
			str(payload.get("title", "")), payload.get("view", {}))
	if modal.has_signal("input_sent"):
		modal.connect("input_sent", func(action: String, params: Dictionary) -> void:
			ws.send(Protocol.TYPE_MINI_GAME_INPUT, {"action": action, "params": params}))
	if modal.has_signal("aborted"):
		modal.connect("aborted", _on_aborted)

func _on_aborted() -> void:
	if held != "":
		_send_stop(held)
	close()
