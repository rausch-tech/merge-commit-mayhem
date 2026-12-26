class_name InputSender
extends Node

# WASD and arrow keys sampled every frame, sent on change with at most 20 Hz.

const SEND_INTERVAL: float = 0.05

var _ws: WSClient = null
var _accum: float = SEND_INTERVAL
var _sent: int = -1
var _seq: int = 0
var _enabled: bool = false
# While blocked (chat focus, mini game, menu) an all-released state is sent, so
# the character stops instead of running on.
var _blocked: bool = false

func attach(ws: WSClient) -> void:
	_ws = ws

# What the server was told last, 0 before that. The own figure follows this and
# not the keys, so both sides always walk by the same input.
func sent_bits() -> int:
	return maxi(_sent, 0)

# Number of that input, the server confirms it in private_state.me.
func seq() -> int:
	return _seq

func set_enabled(value: bool) -> void:
	_enabled = value
	resend()

func set_blocked(value: bool) -> void:
	_blocked = value

# Forces a fresh packet, e.g. after a reconnect.
func resend() -> void:
	_sent = -1
	_accum = SEND_INTERVAL

func _process(delta: float) -> void:
	if _ws == null or not _enabled:
		return
	_accum += delta
	if _accum < SEND_INTERVAL:
		return
	var bits: int = 0 if _blocked else _sample()
	if bits == _sent:
		return
	_sent = bits
	_seq += 1
	_accum = 0.0
	_ws.send(Protocol.TYPE_PLAYER_INPUT, {
		"up": bits & 1 != 0, "down": bits & 2 != 0, "left": bits & 4 != 0, "right": bits & 8 != 0,
		"seq": _seq,
	})

func _sample() -> int:
	var bits: int = 0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		bits |= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		bits |= 2
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		bits |= 4
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		bits |= 8
	return bits
