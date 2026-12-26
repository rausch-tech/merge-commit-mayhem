class_name WSClient
extends Node

# WebSocket wrapper. Besides the raw stream it keeps the few frames a screen
# needs when it takes over a running connection (lobby <-> world).

signal connected
signal disconnected
signal message_received(type: String, payload: Dictionary)
signal connection_error(reason: String)
# The server ended the connection for good. The seat is forgotten, nobody may
# reconnect. The reason waits in refused_rejoin for the start screen.
signal ended(code: String)

# Overlays and the lobby find the running connection through this group.
const GROUP: StringName = &"ws_client"
const _STICKY: Array[String] = ["room_joined", "lobby_state", "private_role"]
# Browsers pause a hidden tab while frames keep arriving, so leave room.
const _BUFFER_BYTES: int = 8 << 20
const _MAX_PACKETS: int = 8192
# Close code -> error code of the frame that comes right before it.
const _FINAL: Dictionary = {
	4001: "SEAT_TAKEN_OVER", 4002: "ROOM_CLOSED", 4003: "TOO_MANY_CONNECTIONS", 4004: "IDLE",
}
# The chat history comes right behind room_joined and should not ring.
const _REPLAY_MS: int = 700
const _SNAPSHOTS: Array[String] = ["game_state", "private_state"]

# Survives scene changes even when the node itself is freed with the world.
# url, roomCode, playerId and the secret rejoinToken of this seat. In the
# browser the tab remembers it too, so a reload finds back.
static var last_session: Dictionary = {}:
	set(value):
		last_session = value
		WebBridge.keep_session(value)
# Error code of a refused rejoin. The start screen reads it once and explains
# why the player landed there.
static var refused_rejoin: String = ""

# Last URL handed to connect_to_server(); the HTTP base is derived from it.
var connected_url: String = ""

var _socket: WebSocketPeer
var _state: int = WebSocketPeer.STATE_CLOSED
var _was_open: bool = false
var _rejoining: bool = false
var _left: bool = false
var _sticky: Dictionary = {}
var _map: Dictionary = {}
var _chat_seq: int = 0
var _joined_at: int = -_REPLAY_MS


func _init() -> void:
	_socket = _new_socket()


func _enter_tree() -> void:
	add_to_group(GROUP)


func connect_to_server(url: String) -> void:
	connected_url = url
	if _socket.get_ready_state() != WebSocketPeer.STATE_CLOSED:
		_socket.close()
	# Always a fresh peer: a used one can be stuck in a half-open state.
	_socket = _new_socket()
	_state = WebSocketPeer.STATE_CONNECTING
	_was_open = false
	_rejoining = false
	_left = false
	var err: Error = _socket.connect_to_url(url)
	if err != OK:
		_state = WebSocketPeer.STATE_CLOSED
		connection_error.emit("connect_to_url returned error %d" % err)


# "ws[s]://host[/path]" -> "http[s]://host", "" when never connected.
func http_base_url() -> String:
	return http_base_for(connected_url)


static func http_base_for(url: String) -> String:
	var scheme: String = ""
	var rest: String = ""
	if url.begins_with("wss://"):
		scheme = "https://"
		rest = url.substr(6)
	elif url.begins_with("ws://"):
		scheme = "http://"
		rest = url.substr(5)
	else:
		return ""
	return scheme + rest.get_slice("/", 0)


func send(type_: String, payload: Dictionary = {}) -> void:
	if _state != WebSocketPeer.STATE_OPEN:
		return
	if type_ == Protocol.TYPE_REJOIN:
		# Only this class knows the token, so no caller can forget it.
		_rejoining = true
		payload["rejoinToken"] = str(last_session.get("rejoinToken", ""))
	_socket.send_text(Protocol.envelope(type_, payload))


# Takes the seat of the last session back.
func rejoin() -> void:
	send(Protocol.TYPE_REJOIN, {
		"roomCode": str(last_session.get("roomCode", "")), "playerId": str(last_session.get("playerId", "")),
	})


# Leaving on purpose: the seat is given up and no signal follows.
func close() -> void:
	last_session = {}
	_left = true
	_socket.close()


static func take_refused_rejoin() -> String:
	var code: String = refused_rejoin
	refused_rejoin = ""
	return code


func is_connected_open() -> bool:
	return _state == WebSocketPeer.STATE_OPEN and not _left


# A lobby_state only brings the map when it is new, so the last one is added.
func last_payload(type_: String) -> Dictionary:
	var payload: Dictionary = _sticky.get(type_, {})
	if type_ == "lobby_state" and not payload.is_empty() and map_of(payload).is_empty():
		payload = payload.duplicate()
		payload["map"] = _map
	return payload


static func map_of(payload: Dictionary) -> Dictionary:
	var map: Variant = payload.get("map")
	return map if typeof(map) == TYPE_DICTIONARY else {}


# Worth a sound: written by somebody else, and just now.
func is_chat_news(payload: Dictionary, own_id: String) -> bool:
	var seq: int = int(payload.get("seq", _chat_seq + 1))
	if seq <= _chat_seq:
		return false
	_chat_seq = seq
	return str(payload.get("playerId", "")) != own_id and Time.get_ticks_msec() - _joined_at >= _REPLAY_MS


func _process(_delta: float) -> void:
	_socket.poll()
	var current: int = _socket.get_ready_state()
	if current != _state:
		_state = current
		_on_state_change(current)
	if is_connected_open():
		_drain()


# After a pause many snapshots are queued: only the newest of each kind counts.
func _drain() -> void:
	var frames: PackedStringArray = []
	var bytes: int = 0
	var newest: Dictionary = {}
	while _socket.get_available_packet_count() > 0:
		var packet: PackedByteArray = _socket.get_packet()
		bytes += packet.size()
		var raw: String = packet.get_string_from_utf8()
		newest[_snapshot_kind(raw)] = frames.size()
		frames.append(raw)
	var socket: WebSocketPeer = _socket
	for i: int in frames.size():
		var kind: String = _snapshot_kind(frames[i])
		if kind != "" and i < int(newest[kind]):
			continue
		_handle_packet(frames[i])
		# A handler may have replaced or closed the connection.
		if _socket != socket or _left:
			return
	if bytes > _BUFFER_BYTES * 9 / 10 or frames.size() >= _MAX_PACKETS:
		# The buffer ran over and frames are lost: rejoin for a clean state.
		_socket.close()


# Looks at the start of the frame only, parsing every snapshot would be waste.
static func _snapshot_kind(raw: String) -> String:
	var head: String = raw.left(40).replace(" ", "")
	for kind: String in _SNAPSHOTS:
		if head.begins_with("{\"type\":\"%s\"" % kind):
			return kind
	return ""


func _on_state_change(new_state: int) -> void:
	if _left:
		return
	match new_state:
		WebSocketPeer.STATE_OPEN:
			_was_open = true
			connected.emit()
		WebSocketPeer.STATE_CLOSED:
			if _FINAL.has(_socket.get_close_code()):
				_end(_FINAL[_socket.get_close_code()])
			elif _was_open:
				_was_open = false
				disconnected.emit()
			else:
				connection_error.emit("connection closed (code=%d)" % _socket.get_close_code())


func _end(code: String) -> void:
	close()
	refused_rejoin = code
	ended.emit(code)


func _handle_packet(raw: String) -> void:
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var type_: String = str(parsed.get("type", ""))
	var payload_raw: Variant = parsed.get("payload", {})
	var payload: Dictionary = payload_raw if typeof(payload_raw) == TYPE_DICTIONARY else {}
	if type_ == "":
		return
	if type_ == Protocol.TYPE_ERROR and str(payload.get("code", "")) in _FINAL.values():
		_end(str(payload["code"]))
		return
	if not map_of(payload).is_empty():
		_map = map_of(payload)
	if type_ == Protocol.TYPE_ROOM_JOINED:
		_remember_session(payload)
	elif type_ == Protocol.TYPE_ERROR and _rejoining:
		_rejoining = false
		refused_rejoin = str(payload.get("code", ""))
	if type_ in _STICKY:
		_sticky[type_] = payload
	message_received.emit(type_, payload)


func _remember_session(payload: Dictionary) -> void:
	_rejoining = false
	refused_rejoin = ""
	_joined_at = Time.get_ticks_msec()
	if str(payload.get("roomCode", "")) != str(last_session.get("roomCode", "")):
		_chat_seq = 0
	last_session = {
		"url": connected_url,
		"roomCode": str(payload.get("roomCode", "")),
		"playerId": str(payload.get("playerId", "")),
		"rejoinToken": str(payload.get("rejoinToken", "")),
	}


func _new_socket() -> WebSocketPeer:
	var peer: WebSocketPeer = WebSocketPeer.new()
	peer.inbound_buffer_size = _BUFFER_BYTES
	peer.max_queued_packets = _MAX_PACKETS
	return peer
