class_name Reconnector
extends Node

# Rejoins after a lost connection. The server keeps the seat for 30 seconds.

signal gave_up
signal rejoined

const MAX_ATTEMPTS: int = 8
const DELAY: float = 2.0

var ws: WSClient
var room_code: String = ""
var player_id: String = ""
var stopped: bool = false
var waiting: bool = false   # rejoin sent, no state received yet

var _attempts: int = 0
var _pending: bool = false

func _init() -> void:
	name = "Reconnector"

func on_disconnected() -> void:
	if stopped or _pending:
		return
	var url: String = ws.connected_url
	if url == "" or _attempts >= MAX_ATTEMPTS:
		gave_up.emit()
		return
	_attempts += 1
	waiting = false
	_pending = true
	await get_tree().create_timer(DELAY if _attempts > 1 else 0.4).timeout
	_pending = false
	if stopped:
		return
	if not ws.connected.is_connected(_on_connected):
		ws.connected.connect(_on_connected, CONNECT_ONE_SHOT)
	ws.connect_to_server(url)

func _on_connected() -> void:
	# WSClient adds the secret rejoinToken of this seat.
	ws.send(Protocol.TYPE_REJOIN, {"roomCode": room_code, "playerId": player_id})
	waiting = true
	rejoined.emit()

# Called on the first state after a rejoin, so only lasting trouble counts.
func reset() -> void:
	_attempts = 0
	waiting = false
