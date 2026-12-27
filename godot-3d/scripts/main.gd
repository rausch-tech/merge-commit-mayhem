extends Control

# Entry point: owns the connection until a round starts, switches between the
# start screen and the lobby, then hands everything to world.tscn. When the
# world returns here with a live connection, the lobby simply opens again.

const WORLD_SCENE: String = "res://scenes/world.tscn"
const SOLO_BOTS: int = 5
const CODE_LETTERS: String = "ABCDEFGHJKLMNPQRSTUVWXYZ"
const HTTP_TIMEOUT: float = 5.0
# The server keeps a seat for 30 s; in the lobby we knock for most of that.
const REJOIN_ATTEMPTS: int = 8
const REJOIN_DELAY: float = 2.0
const RELOAD_ATTEMPTS: int = 3

enum Intent { NONE, SOLO, CREATE, JOIN, REJOIN }

var _ws: WSClient
var _start: StartScreen
var _lobby: LobbyScreen
var _intent: Intent = Intent.NONE
var _player_name: String = ""
var _player_id: String = ""
var _room_code: String = ""
var _rejoins_left: int = 0
var _is_host: bool = false
var _map: Dictionary = {}
var _role_info: Dictionary = {}
var _solo_started: bool = false
var _transitioning: bool = false
# Back in the middle of a round, without a lobby in between.
var _resumed: bool = false
# The kept seat is for the page load, not for every way back to this screen.
static var _tab_checked: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	Quality.level()  # settles the size of the canvas
	UiTheme.fit_window(get_window())
	if not WebBridge.active() and bool(UserPrefs.read("fullscreen", false)):
		UserPrefs.set_fullscreen(true)
	UiKit.music("lobby")
	ShaderWarmup.urgent = false
	ShaderWarmup.paused = false
	ShaderWarmup.begin()
	if _adopt_connection():
		return
	_ws = WSClient.new()
	add_child(_ws)
	_listen()
	var session: Dictionary = WSClient.last_session
	var reloaded: bool = false
	if session.is_empty() and not _tab_checked:
		session = WebBridge.kept_session()
		reloaded = not session.is_empty()
	_tab_checked = true
	var refused: String = WSClient.take_refused_rejoin()
	_show_start(UiText.error(refused, "") if refused != "" else "", true)
	if not session.is_empty():
		# The world already knocked for a while, so this is the last attempt. After
		# a reload it is the first.
		_intent = Intent.REJOIN
		_rejoins_left = RELOAD_ATTEMPTS if reloaded else 0
		_start.set_busy(true)
		_start.show_status("Dein Platz wird zurückgeholt …" if reloaded else "Verbindung war weg. Dein Platz wird zurückgeholt …")
		if reloaded:
			session["url"] = _start.server_url()
			WSClient.last_session = session
		_room_code = session["roomCode"]
		_player_id = session["playerId"]
		_ws.connect_to_server(session["url"])


# The world leaves its WSClient behind after a round. Take it over together
# with the lobby state it already received, then drop the old world.
func _adopt_connection() -> bool:
	for node: Node in get_tree().get_nodes_in_group(WSClient.GROUP):
		var client: WSClient = node as WSClient
		if client == null or not client.is_connected_open():
			continue
		var old_owner: Node = client.get_parent()
		if old_owner != null:
			old_owner.remove_child(client)
			if old_owner != get_tree().root:
				old_owner.queue_free()
		add_child(client)
		_ws = client
		_listen()
		_on_message("room_joined", client.last_payload("room_joined"))
		var state: Dictionary = client.last_payload("lobby_state")
		if not state.is_empty():
			_on_message("lobby_state", state)
		return true
	return false


func _listen() -> void:
	_ws.connected.connect(_on_connected)
	_ws.disconnected.connect(_on_disconnected)
	_ws.connection_error.connect(_on_connection_error)
	_ws.message_received.connect(_on_message)
	_ws.ended.connect(_on_ended)


# -- screens -----------------------------------------------------------------

func _show_start(message: String = "", is_error: bool = false) -> void:
	if _lobby != null:
		_lobby.queue_free()
		_lobby = null
	if _start == null:
		_start = StartScreen.new()
		_start.solo_requested.connect(func(who: String) -> void: _begin(Intent.SOLO, who))
		_start.create_requested.connect(func(who: String) -> void: _begin(Intent.CREATE, who))
		_start.join_requested.connect(func(who: String, code: String) -> void: _begin(Intent.JOIN, who, code))
		add_child(_start)
	_start.set_busy(false)
	_start.show_status(message, is_error)


func _show_lobby() -> void:
	if _start != null:
		_start.queue_free()
		_start = null
	if _lobby != null:
		return
	_lobby = LobbyScreen.new()
	_lobby.player_id = _player_id
	_lobby.http_base = _ws.http_base_url()
	_lobby.is_host = _is_host
	_lobby.start_requested.connect(_on_start_requested)
	_lobby.leave_requested.connect(_on_leave_requested)
	_lobby.bot_added.connect(func() -> void: _ws.send(Protocol.TYPE_ADD_BOT, {}))
	_lobby.bot_removed.connect(func(id: String) -> void: _ws.send(Protocol.TYPE_REMOVE_BOT, {"botId": id}))
	_lobby.map_selected.connect(func(id: String) -> void: _ws.send(Protocol.TYPE_SELECT_MAP, {"mapId": id}))
	_lobby.role_wished.connect(func(id: String) -> void:
		_ws.send(Protocol.TYPE_SET_PREFERRED_ROLE, {"role": id if id != "" else null}))
	_lobby.chat_sent.connect(func(text: String) -> void: _ws.send("send_chat", {"text": text}))
	add_child(_lobby)
	_lobby.set_room(_room_code)


# -- connecting --------------------------------------------------------------

func _begin(intent: Intent, who: String, code: String = "") -> void:
	if not _start.visible:
		return
	_intent = intent
	_player_name = who
	_room_code = code
	_solo_started = false
	_start.set_busy(true)
	_start.show_status("Verbinde …")
	var url: String = _start.server_url()
	if code == "":
		_room_code = await _fresh_room_code(WSClient.http_base_for(url))
	if _start != null:
		_ws.connect_to_server(url)


func _fresh_room_code(http_base: String) -> String:
	var request: HTTPRequest = HTTPRequest.new()
	request.timeout = HTTP_TIMEOUT
	add_child(request)
	var code: String = ""
	if request.request(http_base + "/api/rooms/new") == OK:
		var answer: Array = await request.request_completed
		if int(answer[1]) == 200:
			var parsed: Variant = JSON.parse_string((answer[3] as PackedByteArray).get_string_from_utf8())
			if typeof(parsed) == TYPE_DICTIONARY:
				code = str(parsed.get("roomCode", ""))
	request.queue_free()
	if code == "":
		for i: int in 4:
			code += CODE_LETTERS[randi() % CODE_LETTERS.length()]
	return code


func _on_connected() -> void:
	if _intent == Intent.REJOIN:
		_ws.rejoin()
	else:
		_ws.send(Protocol.TYPE_JOIN_ROOM, {"roomCode": _room_code, "playerName": _player_name})


func _on_disconnected() -> void:
	if _transitioning:
		return
	if WSClient.last_session.is_empty():
		_fail(UiText.SERVER_LOST)
		return
	if _intent != Intent.REJOIN:
		_intent = Intent.REJOIN
		_rejoins_left = REJOIN_ATTEMPTS
	_retry_rejoin()


func _retry_rejoin() -> void:
	if _rejoins_left <= 0:
		_fail(UiText.SERVER_LOST)
		return
	_rejoins_left -= 1
	if _lobby != null:
		_lobby.show_status("Verbindung verloren. Neuer Versuch …", true)
	await get_tree().create_timer(REJOIN_DELAY).timeout
	# Leaving in the meantime clears the intent.
	if _intent == Intent.REJOIN:
		_ws.connect_to_server(_ws.connected_url)


func _on_connection_error(_reason: String) -> void:
	if _intent == Intent.REJOIN:
		_retry_rejoin()
	else:
		_fail(UiText.SERVER_SILENT)


func _on_ended(code: String) -> void:
	WSClient.take_refused_rejoin()
	if not _transitioning:
		_fail(UiText.error(code, ""))


func _fail(message: String) -> void:
	_intent = Intent.NONE
	WSClient.last_session = {}
	_show_start(message, true)


func _on_message(type_: String, payload: Dictionary) -> void:
	match type_:
		Protocol.TYPE_ROOM_JOINED:
			_on_room_joined(payload)
		Protocol.TYPE_LOBBY_STATE:
			_on_lobby_state(payload)
		"chat_message":
			if _lobby != null:
				_lobby.add_chat_message(payload)
				if _ws.is_chat_news(payload, _player_id):
					UiKit.sound("chat")
		Protocol.TYPE_PRIVATE_ROLE:
			_role_info = payload.duplicate()
		Protocol.TYPE_GAME_STATE:
			_on_game_state(payload)
		Protocol.TYPE_ERROR:
			_on_server_error(str(payload.get("code", "")), str(payload.get("message", "")))


func _on_room_joined(payload: Dictionary) -> void:
	_player_id = str(payload.get("playerId", ""))
	_is_host = bool(payload.get("isHost", false))
	_map = WSClient.map_of(payload)
	_room_code = str(payload.get("roomCode", _room_code))
	WebBridge.remember_room(_room_code)
	_resumed = _intent == Intent.REJOIN
	if _intent == Intent.SOLO:
		_start.show_status("Bots setzen sich an ihre Rechner …")
		for i: int in SOLO_BOTS:
			_ws.send(Protocol.TYPE_ADD_BOT, {})
		return
	_intent = Intent.NONE
	_show_lobby()
	_lobby.show_model_note(bool(payload.get("botChatModel", false)))


func _on_lobby_state(payload: Dictionary) -> void:
	_resumed = false
	var fresh_map: Dictionary = WSClient.map_of(payload)
	if not fresh_map.is_empty():
		_map = fresh_map
	var players: Array = payload.get("players", [])
	for player: Dictionary in players:
		if str(player.get("id", "")) == _player_id:
			_is_host = bool(player.get("isHost", _is_host))
	if _intent == Intent.SOLO:
		if not _solo_started and players.size() >= SOLO_BOTS + 1:
			_solo_started = true
			_ws.send(Protocol.TYPE_START_GAME, {"demo": false})
		return
	if _lobby != null:
		_lobby.apply_lobby_state(payload)


func _on_server_error(code: String, message: String) -> void:
	var text: String = UiText.error(code, message)
	var refused: bool = WSClient.take_refused_rejoin() != ""
	if _lobby != null and not refused:
		_lobby.show_status(text, true)
		return
	_ws.close()
	_fail(text)


func _on_start_requested() -> void:
	_lobby.show_status("Runde startet …")
	_ws.send(Protocol.TYPE_START_GAME, {"demo": false})


func _on_leave_requested() -> void:
	_ws.send("leave_room", {})
	_intent = Intent.NONE
	_ws.close()
	WebBridge.remember_room("")
	_show_start()


# -- hand-over to the world --------------------------------------------------

func _on_game_state(payload: Dictionary) -> void:
	if _transitioning:
		return
	var phase: String = str(payload.get("phase", ""))
	if phase in [Protocol.PHASE_PLAYING, Protocol.PHASE_MEETING, Protocol.PHASE_VERDICT, Protocol.PHASE_ENDED]:
		_transitioning = true
		_enter_world(payload)


func _enter_world(initial_state: Dictionary) -> void:
	_ws.message_received.disconnect(_on_message)
	ShaderWarmup.urgent = true
	ShaderWarmup.paused = true
	get_tree().root.add_child(LoadingCover.new())
	# Two frames, so the cover is on screen before the map build blocks.
	await get_tree().process_frame
	await get_tree().process_frame
	var world: Node = (load(WORLD_SCENE) as PackedScene).instantiate()
	world.set("ws_client", _ws)
	world.set("player_id", _player_id)
	world.set("room_code", _room_code)
	world.set("is_host", _is_host)
	world.set("resumed", _resumed)
	world.set("map_data", _map)
	var sticky_role: Dictionary = _ws.last_payload("private_role")
	world.set("role_info", sticky_role if not sticky_role.is_empty() else _role_info)
	world.set("initial_state", initial_state)
	for listener: Array in [
		[_ws.connected, _on_connected], [_ws.disconnected, _on_disconnected], [_ws.connection_error, _on_connection_error],
		[_ws.ended, _on_ended],
	]:
		(listener[0] as Signal).disconnect(listener[1])
	remove_child(_ws)
	world.add_child(_ws)
	get_tree().root.add_child(world)
	queue_free()
