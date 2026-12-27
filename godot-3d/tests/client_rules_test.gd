extends SceneTree

# Headless regression tests for the rules the client applies on its own:
#   godot --headless --path godot-3d --script res://tests/client_rules_test.gd
# Exit code 0 when all checks pass.

const WORLD_SCRIPT: Script = preload("res://scripts/world.gd")


class FakeSocket:
	extends WSClient
	var sent: Array = []

	func send(type_: String, payload: Dictionary = {}) -> void:
		sent.append([type_, payload])

	func types() -> Array:
		return sent.map(func(entry: Array) -> String: return entry[0])


var _failed: int = 0
var _checks: int = 0


func _initialize() -> void:
	# Autoloads enter the tree before the first frame.
	_run.call_deferred()


func _run() -> void:
	for map_id: String in ["default", "office_complex", "datacenter", "small"]:
		_vents_never_lead_to_themselves(map_id)
	_ghosts_only_get_tasks()
	_mates_are_no_targets()
	_stutter_is_no_vent()
	_a_walk_after_a_stall_stays_silent()
	_walking_is_smooth_on_a_bad_line()
	_walls_and_vents_hold_the_own_figure()
	_others_glide_through_jitter()
	_taps_do_not_cancel()
	_caps_clear_the_plate()
	await _hud_follows_the_host()
	await _pause_menu_follows_the_host()
	_world_follows_the_host()
	_the_end_of_a_connection_is_final()
	_a_lobby_frame_may_lack_the_map()
	_only_news_from_others_rings()
	_a_kept_seat_must_be_complete()
	await _the_lobby_shows_who_is_offline()
	await _a_model_in_the_chat_is_announced()
	await _the_verdict_is_a_pause()
	_a_known_role_is_not_shown_again()
	_a_vote_makes_one_sound()
	_new_codes_speak_german()
	_figures_are_one_mesh()
	print("CHECKS %d FAILED %d" % [_checks, _failed])
	quit(1 if _failed > 0 or _checks == 0 else 0)


func _check(good: bool, what: String) -> void:
	_checks += 1
	if not good:
		_failed += 1
		print("FAIL  ", what)


# -- proximity ---------------------------------------------------------------

func _map(id: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://maps/%s.json" % id))


func _player(id: String, x: float, y: float, extra: Dictionary = {}) -> Dictionary:
	var p: Dictionary = {"id": id, "name": id, "x": x, "y": y, "color": "#4ade80", "isAlive": true, "isConnected": true}
	p.merge(extra, true)
	return p


func _sync(list: Array) -> PlayerSync:
	var sync: PlayerSync = PlayerSync.new()
	sync.local_id = "me"
	root.add_child(sync)
	sync.apply_state({"players": list})
	return sync


func _vents_never_lead_to_themselves(map_id: String) -> void:
	var map: Dictionary = _map(map_id)
	var near: Proximity = Proximity.new()
	near.setup(map)
	near.is_chaos = true
	for vent: Dictionary in map["vents"]:
		var sync: PlayerSync = _sync([_player("me", vent["x"], vent["y"])])
		near.update({"phase": "playing", "vents": map["vents"]}, sync, false)
		var ids: Array = near.actions.vents.map(func(e: Dictionary) -> String: return e["id"])
		_check(near.vent_id == vent["id"], "%s: stands on %s" % [map_id, vent["id"]])
		_check(ids == vent["connectedTo"], "%s: %s offers its exits, got %s" % [map_id, vent["id"], ids])
		_check(not vent["id"] in ids, "%s: %s is not its own exit" % [map_id, vent["id"]])
		_check(near.exit_id(0) == ids[0] and near.exit_id(9) == "", "%s: exits by key" % map_id)
		_check(near.actions.vents.all(func(e: Dictionary) -> bool: return e["room"] not in ["", "Vent"]), "%s: exits name a room" % map_id)
		sync.free()


func _ghosts_only_get_tasks() -> void:
	var state: Dictionary = {
		"phase": "playing",
		"tasks": [{"id": "done", "x": 100, "y": 100, "status": "cooldown"}, {"id": "open", "x": 120, "y": 100, "status": "available"}],
		"bodies": [{"id": "b", "x": 100, "y": 100, "victimName": "x"}],
		"vents": [{"id": "v", "x": 100, "y": 100, "connectedTo": ["w"]}, {"id": "w", "x": 900, "y": 900, "connectedTo": ["v"]}],
		"lightsOff": true, "sabotagePanels": [{"sabotageId": "lights_out", "x": 100, "y": 100}],
	}
	for alive: bool in [true, false]:
		var near: Proximity = Proximity.new()
		near.is_chaos = true
		near.takedown_ready = true
		var sync: PlayerSync = _sync([_player("me", 100, 100, {"isAlive": alive}), _player("other", 110, 100)])
		near.update(state, sync, false)
		_check(near.task_id == "open", "alive=%s: task in reach, cooldown skipped, got '%s'" % [alive, near.task_id])
		var a: Dictionary = near.actions
		var busy: bool = a.reportBodyId != "" and a.repair != "" and a.takedownTargetId != "" and not a.vents.is_empty()
		var idle: bool = a.reportBodyId == "" and a.repair == "" and a.takedownTargetId == "" and a.vents.is_empty() and not a.meeting
		_check(busy if alive else idle, "alive=%s: other actions %s" % [alive, a])
		sync.free()


func _mates_are_no_targets() -> void:
	var near: Proximity = Proximity.new()
	near.is_chaos = true
	near.takedown_ready = true
	near.mates = {"mate": true}
	var sync: PlayerSync = _sync([_player("me", 100, 100), _player("mate", 130, 100), _player("victim", 147, 100)])
	near.update({"phase": "playing"}, sync, false)
	_check(near.actions.takedownTargetId == "victim", "the mate is skipped, got '%s'" % near.actions.takedownTargetId)
	sync.free()


# -- vent effect -------------------------------------------------------------

func _stutter_is_no_vent() -> void:
	var vents: Array = _map("office_complex")["vents"]
	var a: Vector2 = Vector2(vents[0]["x"], vents[0]["y"])
	var b: Vector2 = Vector2(vents[1]["x"], vents[1]["y"])
	_check(VentCheck.is_vent_jump(vents, a + Vector2(50, 0), b, 0.05), "a real vent counts")
	_check(VentCheck.is_vent_jump(vents, a, b + Vector2(0, 90), 0.4), "a real vent during a stall counts")
	_check(not VentCheck.is_vent_jump(vents, a, a + Vector2(240, 0), 0.8), "walking away from a vent during a stall")
	_check(not VentCheck.is_vent_jump(vents, a, a + Vector2(500, 0), 0.05), "a jump into the open")
	_check(not VentCheck.is_vent_jump(vents, a + Vector2(400, 0), b, 0.05), "a jump that starts in the open")
	_check(not VentCheck.is_vent_jump(vents, a, b, 30.0), "after 30 s anybody could have walked")
	var lonely: Array = [{"id": "a", "x": 0, "y": 0, "connectedTo": []}, {"id": "b", "x": 900, "y": 0, "connectedTo": []}]
	_check(not VentCheck.is_vent_jump(lonely, Vector2.ZERO, Vector2(900, 0), 0.05), "vents without a connection")


func _motion(walls: Array, at: Vector2) -> OwnMotion:
	var m := OwnMotion.new()
	m.setup({"collision": walls, "size": {"width": 6000, "height": 4000}})
	m.apply(_told(at, 0, 0, 0))
	return m


func _told(at: Vector2, seq: int, ticks: int, bits: int, speed: float = 300.0) -> Dictionary:
	return {"moveSpeed": speed, "me": {"x": at.x, "y": at.y, "seq": seq, "ticks": ticks, "bits": bits}}


# The server is a second OwnMotion that gets everything late. 60 ms each way,
# hiccups up to 180 ms, clocks half a percent apart, a desk every 150 px to
# scrape along, and now and then the server forgets the keys (meeting).
func _walking_is_smooth_on_a_bad_line() -> void:
	var desks: Array = []
	for i: int in 400:
		desks.append([(i % 20) * 150 + 7 * (i % 3), (i / 20) * 150, (i % 20) * 150 + 70, (i / 20) * 150 + 48])
	var start := Vector2(1310, 1310)
	var m: OwnMotion = _motion(desks, start)
	var server: OwnMotion = _motion(desks, start)
	server.speed = 300.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var up: Array = []
	var down: Array = []
	var held := Vector3i.ZERO    # seq, ticks, bits
	var t: float = 0.0
	var tick: float = 0.0
	var next: float = 0.0
	var forget: float = 7.0
	var fastest: float = 0.0
	var snaps: int = 0
	var apart: float = 0.0
	while t < 120.0:
		var dt: float = rng.randf_range(0.007, 0.03)
		t += dt
		if t > next or t > 118.0:
			next = t + rng.randf_range(0.1, 2.5)
			var want: int = [1, 2, 4, 8, 5, 9, 6, 10, 0][rng.randi() % 9] if t < 118.0 else 0
			if want != m.bits:
				m.bits = want
				m.seq += 1
				up.append([maxf(t + 0.06, up[-1][0] if not up.is_empty() else 0.0), m.seq, want])
		while tick < t:
			tick += 0.05025
			while not up.is_empty() and up[0][0] <= tick:
				held = Vector3i(up[0][1], 0, up.pop_front()[2])
			if tick > forget:
				forget += 9.0
				held.z = 0
			held.y += 1
			server._walk(held.z)
			var due: float = tick + (0.24 if rng.randf() < 0.1 else rng.randf_range(0.06, 0.07))
			down.append([maxf(due, down[-1][0] if not down.is_empty() else 0.0), _told(Vector2(server._x, server._y), held.x, held.y, held.z)])
		var before := Vector2(m.x, m.y)
		while not down.is_empty() and down[0][0] <= t:
			if m.apply(down.pop_front()[1]):
				m.seq += 1
				up.append([t + 0.06, m.seq, m.bits])
		m.advance(dt)
		var moved: float = before.distance_to(Vector2(m.x, m.y))
		fastest = maxf(fastest, moved / dt)
		snaps += int(moved > 40.0)
		apart = maxf(apart, Vector2(m.x, m.y).distance_to(Vector2(server._x, server._y)))
	_check(snaps == 0, "no jumps, got %d" % snaps)
	_check(apart < 130.0, "never further ahead than the round trip explains, %.0f px" % apart)
	_check(Vector2(m.x, m.y).distance_to(Vector2(server._x, server._y)) < 1.0, "both end at the same spot")
	print("INFO  fastest %.0f px/s, widest %.0f px" % [fastest, apart])


func _walls_and_vents_hold_the_own_figure() -> void:
	var m: OwnMotion = _motion([[600, 0, 616, 4000]], Vector2(570, 500))
	m.bits = 8 | 2
	m.seq = 1
	for i: int in 20:
		m.advance(0.02)
	_check(is_equal_approx(m.x, 580.0) and m.y > 550.0, "slides along the wall, at %.1f, %.1f" % [m.x, m.y])
	m.apply(_told(Vector2(3000, 900), 1, 8, 10, 0.0))
	_check(m.x == 3000.0 and m.y == 900.0, "a vent moves the figure at once")
	m.advance(0.05)
	_check(m.x == 3000.0 and not m.walking, "held in place while the server says so")
	_check(m.apply(_told(Vector2(3000, 900), 1, 9, 0)), "forgotten keys are sent again")
	for i: int in 100:
		m.advance(0.02)
	_check(m.x < 3320.0, "a dead connection stops the figure, at %.0f" % m.x)


# Lost, bundled and doubled snapshots: playback never stands still.
func _others_glide_through_jitter() -> void:
	var c := SnapshotClock.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var due: Array = []
	var slowest: float = INF
	var ahead: float = -INF
	for n in range(1, 400):
		due.append([maxf(n * 0.05 + (0.1 if rng.randf() < 0.1 else rng.randf() * 0.01), due[-1][0] if n > 1 else 0.0), n])
	var t: float = 0.0
	while t < 19.0:
		t += 0.02
		while due[0][0] <= t:
			c.on_snapshot(due.pop_front()[1])
		var before: float = c.play
		c.advance(0.02)
		if t > 6.0:
			slowest = minf(slowest, (c.play - before) / 0.02)
			ahead = maxf(ahead, c.play - c.head)
	_check(slowest > 0.75, "playback never stalls, slowest %.2f" % slowest)
	_check(ahead <= 0.0, "there is always a newer snapshot, %.3f s ahead" % ahead)


# The figure still snaps, and the signal carries what VentCheck needs.
func _a_walk_after_a_stall_stays_silent() -> void:
	var sync: PlayerSync = _sync([_player("me", 0, 0), _player("bot", 1600, 600)])
	var jumps: Array = []
	sync.teleported.connect(func(id: String, from: Vector3, to: Vector3, elapsed: float) -> void: jumps.append([id, from, to, elapsed]))
	OS.delay_msec(500)
	sync.apply_state({"players": [_player("me", 0, 0), _player("bot", 1750, 600)]})
	_check(jumps.size() == 1 and jumps[0][0] == "bot", "one snap, got %s" % [jumps])
	if jumps.size() == 1:
		_check(jumps[0][3] >= 0.5, "the time since the last snapshot is known")
		_check(is_equal_approx(jumps[0][1].x, 16.0), "starts at the last known spot")
	sync.free()


# -- task key ----------------------------------------------------------------

func _taps_do_not_cancel() -> void:
	var socket: FakeSocket = FakeSocket.new()
	var link: TaskLink = TaskLink.new()
	link.ws = socket
	root.add_child(link)
	link.press("a")
	link._process(0.05)
	link.release()
	_check(socket.types() == ["task_hold_start"], "a tap does not stop at once")
	link.handle("mini_game_started", {"taskId": "a", "miniGameId": "test_suite_repair", "title": "t", "view": {}})
	link._process(1.0)
	_check(socket.types() == ["task_hold_start"], "no late stop once the game is open")
	link.handle("mini_game_completed", {"success": false})
	socket.sent.clear()

	link.press("a")
	link.release()
	link._process(0.5)
	_check(socket.types() == ["task_hold_start", "task_hold_stop"], "the stop follows when no game opens")
	socket.sent.clear()

	link.press("a")
	link.release()
	link.press("a")
	link._process(0.5)
	_check(socket.types() == ["task_hold_start", "task_hold_start"], "a late stop spares the next press")
	link.release()
	_check(socket.types()[-1] == "task_hold_stop", "a long hold stops at once")
	socket.sent.clear()

	link.press("a")
	link.release()
	link.press("b")
	_check(socket.sent.map(func(e: Array) -> String: return e[1]["taskId"]) == ["a", "a", "b"], "another task ends the first one")
	link.close()
	link.free()
	socket.free()


# -- overlay and HUD ---------------------------------------------------------

func _caps_clear_the_plate() -> void:
	var plate: Rect2 = Rect2(100, 100, 80, 21)
	var cap: Rect2 = WorldOverlayView.lift(Rect2(127, 98, 26, 26), plate, 10.0)
	_check(not cap.intersects(plate) and cap.end.y <= 90.0, "the key cap moves above the plate")
	var far: Rect2 = Rect2(400, 98, 26, 26)
	_check(WorldOverlayView.lift(far, plate, 10.0) == far, "a cap elsewhere stays")


func _round(phase: String, host: bool, alive: bool = true) -> Dictionary:
	var me: Dictionary = _player("me", 0, 0, {"isHost": host, "isAlive": alive})
	return {
		"phase": phase, "players": [me], "roster": [me],
		"finalSummary": {"winner": "release_team", "perPlayer": []} if phase == "ended" else null,
	}


func _buttons(node: Node, caption: String) -> Array:
	return node.find_children("*", "Button", true, false).filter(
		func(b: Button) -> bool: return b.text == caption and b.is_visible_in_tree() and not b.is_queued_for_deletion())


func _hud_follows_the_host() -> void:
	var hud: CanvasLayer = (load("res://scenes/hud.tscn") as PackedScene).instantiate() as CanvasLayer
	root.add_child(hud)
	hud.call("set_player_id", "me")
	hud.call("apply_game_state", _round("playing", false))
	var play: PlayLayer = hud.get("_play")
	_check(play.emotes.visible, "the living have emotes")
	hud.call("apply_game_state", _round("playing", false, false))
	_check(not play.emotes.visible, "ghosts have no emotes")
	_check("Aufgaben zählen weiter" in str(play.banner._lines["ghost"]["text"].text), "the banner tells ghosts to go on")
	_check(not play.ghost_chat._log.visible, "an empty ghost chat is only an input line")
	hud.call("on_task_completed")
	_check(play.toasts.get_child_count() == 1, "an undiscovered ghost learns when the work counts")
	hud.call("add_chat_message", {"seq": 1, "name": "x", "text": "y", "isGhost": true})
	_check(play.ghost_chat._log.visible, "the ghost chat opens with the first line")
	hud.call("show_voting_result", {"removedPlayerId": "", "removedPlayerName": "(Bela)", "wasChaosAgent": true})
	var reveal: VoteReveal = hud.get("_reveal")
	_check(reveal.visible, "a name in brackets gets its verdict")
	reveal._finish()
	hud.call("apply_game_state", _round("ended", false))
	await process_frame
	_check(_buttons(hud, "Zurück in die Lobby").is_empty(), "guests get no lobby button")
	hud.call("apply_game_state", _round("ended", true))
	_check(_buttons(hud, "Zurück in die Lobby").size() == 1, "the new host gets the lobby button")
	hud.call("apply_game_state", _round("ended", false))
	_check(_buttons(hud, "Zurück in die Lobby").is_empty(), "and loses it with the role")
	hud.free()


func _pause_menu_follows_the_host() -> void:
	var menu: CanvasLayer = (load("res://scenes/pause_menu.tscn") as PackedScene).instantiate() as CanvasLayer
	root.add_child(menu)
	await process_frame
	_check(_buttons(menu, "Runde beenden").is_empty(), "guests cannot end the round")
	menu.set("is_host", true)
	_check(_buttons(menu, "Runde beenden").size() == 1, "an open menu follows the host role")
	menu.free()


func _world_follows_the_host() -> void:
	var world: Node3D = WORLD_SCRIPT.new()
	world.set("player_id", "me")
	world.call("_track_host", _round("playing", true))
	_check(world.get("is_host") == true, "the world learns about a new host")
	world.call("_track_host", _round("playing", false))
	_check(world.get("is_host") == false, "and about losing the role")
	world.free()


# -- connection --------------------------------------------------------------

func _the_end_of_a_connection_is_final() -> void:
	for code: String in ["SEAT_TAKEN_OVER", "ROOM_CLOSED", "TOO_MANY_CONNECTIONS", "IDLE"]:
		var client: WSClient = WSClient.new()
		var heard: Array = []
		client.ended.connect(func(why: String) -> void: heard.append(why))
		client.disconnected.connect(func() -> void: heard.append("disconnected"))
		client.message_received.connect(func(type_: String, _p: Dictionary) -> void: heard.append(type_))
		WSClient.last_session = {"roomCode": "ABCD", "playerId": "me", "rejoinToken": "t", "url": "ws://x"}
		client._was_open = true
		client._handle_packet('{"type":"error","payload":{"code":"%s","message":"x"}}' % code)
		client._on_state_change(WebSocketPeer.STATE_CLOSED)
		_check(heard == [code], "%s ends the connection once, got %s" % [code, heard])
		_check(WSClient.last_session.is_empty(), "%s: the seat is forgotten" % code)
		_check(WSClient.take_refused_rejoin() == code, "%s: the start screen can say why" % code)
		client.free()
	_check(WSClient._FINAL[4001] == "SEAT_TAKEN_OVER", "4001 means the same without a frame")


func _a_lobby_frame_may_lack_the_map() -> void:
	var client: WSClient = WSClient.new()
	client._handle_packet('{"type":"lobby_state","payload":{"players":[],"map":{"name":"Alt"}}}')
	client._handle_packet('{"type":"lobby_state","payload":{"players":[{"id":"a"}]}}')
	var state: Dictionary = client.last_payload("lobby_state")
	_check(state["map"].get("name") == "Alt" and state["players"].size() == 1, "the last map is added")
	_check(WSClient.map_of({"map": null}).is_empty(), "a null map is no map")
	client.free()


func _only_news_from_others_rings() -> void:
	var client: WSClient = WSClient.new()
	client._joined_at = -5000
	_check(client.is_chat_news({"seq": 1, "playerId": "other"}, "me"), "a message rings")
	_check(not client.is_chat_news({"seq": 1, "playerId": "other"}, "me"), "but not twice")
	_check(not client.is_chat_news({"seq": 2, "playerId": "me"}, "me"), "the own one is silent")
	client._remember_session({"roomCode": "ABCD", "playerId": "me", "rejoinToken": "t"})
	_check(not client.is_chat_news({"seq": 3, "playerId": "other"}, "me"), "the history after a rejoin is silent")
	client._joined_at = -5000
	_check(client.is_chat_news({"seq": 4, "playerId": "other"}, "me"), "and then it rings again")
	WSClient.last_session = {}
	client.free()


func _a_kept_seat_must_be_complete() -> void:
	var raw: String = '{"roomCode":"ABCD","playerId":"p","rejoinToken":"t"}'
	_check(WebBridge.parse_session(raw, "").get("rejoinToken") == "t", "a complete seat comes back")
	_check(not WebBridge.parse_session(raw, "abcd").is_empty(), "also with its room in the address")
	_check(WebBridge.parse_session(raw, "WXYZ").is_empty(), "an invitation elsewhere wins")
	for broken: String in ["", "{nope", "[]", '{"roomCode":"ABCD","playerId":"p"}']:
		_check(WebBridge.parse_session(broken, "").is_empty(), "ignored: '%s'" % broken)
	_check(WebBridge.kept_session().is_empty(), "nothing is kept outside the browser")


func _the_lobby_shows_who_is_offline() -> void:
	var lobby: LobbyScreen = LobbyScreen.new()
	lobby.player_id = "me"
	root.add_child(lobby)
	await process_frame
	lobby.apply_lobby_state({"players": [_player("me", 0, 0, {"isHost": true}), _player("Bo", 0, 0, {"isConnected": false})]})
	var notes: Array = lobby._grid.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)
	_check(notes.count("offline") == 1, "one card says offline, got %s" % [notes])
	lobby.free()


func _a_model_in_the_chat_is_announced() -> void:
	var lobby: LobbyScreen = LobbyScreen.new()
	root.add_child(lobby)
	await process_frame
	var note: Label = lobby._model_note
	_check(not note.visible, "no note without a model")
	lobby.show_model_note(true)
	_check(note.visible and "Sprachmodell" in note.text, "the lobby says that a model reads the chat")
	lobby.free()
	# A solo round never shows the lobby.
	var hud: CanvasLayer = (load("res://scenes/hud.tscn") as PackedScene).instantiate() as CanvasLayer
	root.add_child(hud)
	var chat: ChatPanel = hud.get("_meeting")._chat
	hud.get("_meeting").open(true)
	_check(not "Sprachmodell" in chat._log.get_parsed_text(), "no notice without a model")
	hud.call("set_bot_chat_model", true)
	hud.get("_meeting").open(true)
	_check("Sprachmodell" in chat._log.get_parsed_text(), "the meeting says it too")
	hud.free()


# -- verdict -----------------------------------------------------------------

func _the_verdict_is_a_pause() -> void:
	var hud: CanvasLayer = (load("res://scenes/hud.tscn") as PackedScene).instantiate() as CanvasLayer
	root.add_child(hud)
	hud.call("set_player_id", "me")
	hud.call("apply_game_state", _round("playing", false))
	hud.call("apply_game_state", _round("meeting", false))
	hud.call("apply_game_state", _round("verdict", false, false))
	hud.call("show_voting_result", {"removedPlayerId": "me", "removedPlayerName": "me"})
	_check(not hud.get("_meeting").visible and hud.get("_reveal").visible, "the reveal replaces the vote")
	hud.get("_reveal")._finish()
	_check(hud.get("_play").visible, "no empty screen for those who click it away")
	hud.call("apply_game_state", _round("ended", false, false))
	await process_frame
	_check(hud.get("_end").visible, "the end screen follows")
	hud.free()
	var near: Proximity = Proximity.new()
	var sync: PlayerSync = _sync([_player("me", 100, 100)])
	near.update({"phase": "verdict", "bodies": [{"id": "b", "x": 100, "y": 100}]}, sync, false)
	_check(near.actions.reportBodyId == "", "nothing to do in the pause")
	sync.free()


func _a_known_role_is_not_shown_again() -> void:
	for again: bool in [false, true]:
		var hud: CanvasLayer = (load("res://scenes/hud.tscn") as PackedScene).instantiate() as CanvasLayer
		root.add_child(hud)
		if again:
			hud.call("skip_role_view", "developer")
		hud.call("set_role_info", {"role": "developer", "team": "release_team"})
		_check((hud.get("_role_view") == null) == again, "the role shows up once per round")
		hud.free()


func _a_vote_makes_one_sound() -> void:
	var sfx: Node = root.get_node("Sfx")
	var world: Node3D = WORLD_SCRIPT.new()
	world.set("_tasks", TaskLink.new())
	world.set("rig", CameraRig.new())
	for phase: String in ["verdict", "playing"]:
		sfx._last_played.erase(&"takedown")
		world.set("_state", {"phase": phase})
		world.call("_on_local_died")
		_check(sfx._last_played.has(&"takedown") == (phase == "playing"), "%s: the reveal makes the sound of a vote" % phase)
	world.get("_tasks").free()
	world.get("rig").free()
	world.free()


func _new_codes_speak_german() -> void:
	for code: String in ["PLAYER_OFFLINE", "SERVER_BUSY", "TOO_MANY_ROOMS", "TOO_MANY_CONNECTIONS", "ROOM_CLOSED", "IDLE", "SEAT_TAKEN_OVER"]:
		_check(UiText.error(code, "") != code, "%s has a text" % code)
	_check("Bo" in UiText.error("PLAYER_OFFLINE", "Gerade offline: Bo."), "the server names who is missing")


# -- figures -----------------------------------------------------------------

# The pose comes from the vertex shader, so compare it with the skin it replaces.
func _figures_are_one_mesh() -> void:
	for i: int in Character.SCENES.size():
		var skinned: Node3D = Character.SCENES[i].instantiate() as Node3D
		var figure: Node3D = Character.make_figure(Color(Character.PALETTE[i]))
		root.add_child(figure)
		var parts: Array = skinned.find_children("*", "MeshInstance3D", true, false)
		var fused: Array = figure.find_children("*", "MeshInstance3D", true, false)
		_check(fused.size() == 1 and fused[0].mesh.get_surface_count() == 1, "figure %d is one surface" % i)
		var rigid: bool = true
		var total: int = 0
		for part: MeshInstance3D in parts:
			var weights: PackedFloat32Array = part.mesh.surface_get_arrays(0)[Mesh.ARRAY_WEIGHTS]
			for w: float in weights:
				rigid = rigid and (w < 0.01 or w > 0.99)
			total += part.mesh.surface_get_array_len(0)
			_check(part.skin.get_bind_count() == FigureMesh.BONES, "figure %d has seven bones" % i)
		_check(rigid, "figure %d hangs every vertex on one bone" % i)
		_check(fused[0].mesh.surface_get_array_len(0) == total, "figure %d keeps its vertices" % i)
		skinned.free()
		figure.free()
