extends Node3D

# Game world. main.gd creates it when a round starts and hands over the
# WSClient. This script only wires things together:
#   server messages -> PlayerSync, Interactables, BodiesFx, MeltdownFx, HUD
#   keys and HUD signals -> server messages
# Rendering and effects live in scripts/fx/.

const HUD_SCENE: PackedScene = preload("res://scenes/hud.tscn")
const PAUSE_SCENE: PackedScene = preload("res://scenes/pause_menu.tscn")
const MAIN_SCENE: String = "res://scenes/main.tscn"
const EMBERS: PackedInt32Array = [40, 110, 200]

signal built

# Orthographic overview for screenshots.
@export var aerial_demo_camera: bool = false

# Set by main.gd (or a demo scene) before the node enters the tree.
var ws_client: WSClient
var player_id: String = ""
var room_code: String = ""
var is_host: bool = false
var resumed: bool = false   # this player has seen the role before
var map_data: Dictionary = {}
var role_info: Dictionary = {}
var initial_state: Dictionary = {}
var private_state: Dictionary = {}

var players: PlayerSync
var interactables: Interactables
var bodies: BodiesFx
var meltdown: MeltdownFx
var bursts: BurstFx
var rig: CameraRig
var fog: VisionFog
var overlay: WorldOverlay

var _world: WorldRoot
var _hud: CanvasLayer
var _pause_menu: CanvasLayer
var _input: InputSender
var _tasks: TaskLink
var _reconnector: Reconnector
var _proximity: Proximity = Proximity.new()
var _embers: MultiMeshInstance3D
var _aura: OmniLight3D
var _latched: Dictionary = {}
var _state: Dictionary = {}
var _phase: String = ""
var _task_status: Dictionary = {}
var _lights_off: bool = false
var _comms_down: bool = false
var _role_sting_played: bool = false
var _melt_tick: int = -1
var _ready_done: bool = false

func _ready() -> void:
	if ws_client == null:
		push_error("world.gd: ws_client must be set before _ready()")
		_return_to_main()
		return
	ShaderWarmup.urgent = true
	ShaderWarmup.paused = true
	ShaderWarmup.begin()
	if ws_client.get_parent() == null:
		add_child(ws_client)
	# Connected before the first await: nothing that arrives while the map is
	# being built may get lost.
	ws_client.message_received.connect(_on_message)
	ws_client.disconnected.connect(_on_disconnected)
	ws_client.connection_error.connect(func(_reason: String) -> void: _on_disconnected())
	# Somebody else has the seat or the room is gone: no way back in.
	ws_client.ended.connect(func(_code: String) -> void: _return_to_main(true))
	if not MapBuilder.is_kinds_loaded():
		var loader := KindsLoader.new()
		add_child(loader)
		await loader.fetch_kinds(ws_client.http_base_url())
		loader.queue_free()
		if not is_inside_tree():
			return
	await _build_world()
	await Pace.rest()
	_build_hud()
	await Pace.rest()
	_ready_done = true
	if resumed:
		_role_sting_played = true
		_hud_call("skip_role_view", [str(role_info.get("role", ""))])
	_set_role(role_info)
	if not private_state.is_empty():
		_apply_private(private_state)
	var first: Dictionary = _state if not _state.is_empty() else initial_state
	if not first.is_empty():
		_apply_state(first)
	ShaderWarmup.paused = false
	built.emit()

func _build_world() -> void:
	_world = MapBuilder.make_root()
	add_child(_world)
	await _world.build(map_data, MapBuilder.kinds())
	await Pace.rest()
	fog = VisionFog.new()
	add_child(fog)
	fog.build(map_data, _world.materials)

	players = PlayerSync.new()
	players.name = "Players"
	players.local_id = player_id
	players.motion.setup(map_data)
	players.teleported.connect(_on_teleported)
	players.local_died.connect(_on_local_died)
	players.emoted.connect(func(_id: String, at: Vector3) -> void: SfxProxy.play_at("emote", at))
	add_child(players)

	interactables = Interactables.new()
	add_child(interactables)
	interactables.apply_vents(map_data.get("vents", []))
	bodies = BodiesFx.new()
	bodies.appeared.connect(_on_body_appeared)
	add_child(bodies)
	meltdown = MeltdownFx.new(_world.themes, _world.materials, map_data)
	meltdown.resolved.connect(_on_meltdown_resolved)
	add_child(meltdown)
	_world.atmosphere.flooded = meltdown.flooded_rooms
	bursts = BurstFx.new()
	add_child(bursts)
	# Soft fill light around the own figure, keeps faces readable anywhere.
	_aura = OmniLight3D.new()
	_aura.light_color = Color("ffe9d2")
	_aura.light_energy = 0.55
	_aura.light_specular = 0.0
	_aura.omni_range = 4.6
	_aura.visible = not aerial_demo_camera
	add_child(_aura)

	var em := ShaderMaterial.new()
	em.shader = preload("res://shaders/embers.gdshader")
	em.set_shader_parameter("slab_rect", Vector4(0, 0, _world.size.x, _world.size.y))
	_embers = SparkMesh.instance(SparkMesh.make(EMBERS[2], 17, false), em,
		AABB(Vector3(-20, -4, -20), Vector3(_world.size.x + 40, 14, _world.size.y + 40)))
	_embers.name = "Embers"
	add_child(_embers)

	await Pace.rest()
	rig = CameraRig.new()
	add_child(rig)
	if aerial_demo_camera:
		rig.setup_aerial(_world.size)
		fog.disable()
	else:
		rig.setup_follow()

	overlay = WorldOverlay.new()
	add_child(overlay)
	overlay.view.camera = rig.camera
	overlay.view.players = players
	overlay.view.bodies = bodies
	overlay.view.meltdown = meltdown
	overlay.view.interactables = interactables

	_proximity.setup(map_data)
	add_child(PerfProbe.new())
	Quality.add_listener(_apply_quality)
	_apply_quality(Quality.level())

func _build_hud() -> void:
	_tasks = TaskLink.new()
	_tasks.ws = ws_client
	add_child(_tasks)
	_input = InputSender.new()
	_input.name = "InputSender"
	add_child(_input)
	_input.attach(ws_client)
	_input.set_enabled(true)
	_reconnector = Reconnector.new()
	_reconnector.ws = ws_client
	_reconnector.room_code = room_code
	_reconnector.player_id = player_id
	_reconnector.gave_up.connect(_return_to_main.bind(true))
	_reconnector.rejoined.connect(_input.resend)
	add_child(_reconnector)

	_hud = HUD_SCENE.instantiate() as CanvasLayer
	add_child(_hud)
	var wiring: Dictionary = {
		"ability_pressed": func() -> void: _send(Protocol.TYPE_USE_ABILITY),
		"sabotage_pressed": func(id: String) -> void: _send(Protocol.TYPE_TRIGGER_SABOTAGE, {"sabotageId": id}),
		"vote_pressed": _on_vote,
		"return_to_lobby_pressed": func() -> void: _send(Protocol.TYPE_RETURN_TO_LOBBY),
		"takedown_pressed": _takedown,
		"report_pressed": _report,
		"vent_pressed": _vent,
		"repair_pressed": _repair,
		"meeting_call_pressed": _call_meeting,
		"chat_sent": func(text: String) -> void: _send(Protocol.TYPE_SEND_CHAT, {"text": text}),
		"emote_sent": _emote,
	}
	for sig in wiring:
		if _hud.has_signal(sig):
			_hud.connect(sig, wiring[sig])
	_hud_call("set_player_id", [player_id])
	_hud_call("set_bot_chat_model", [bool(ws_client.last_payload("room_joined").get("botChatModel", false))])
	_hud_call("set_map_name", [str(map_data.get("name", "?"))])
	_hud_call("set_map_data", [map_data])

func _exit_tree() -> void:
	ShaderWarmup.paused = false
	Quality.remove_listener(_apply_quality)
	RenderingServer.global_shader_parameter_set("g_mood", Vector4.ZERO)

func _hud_call(method: String, args: Array = []) -> Variant:
	if _hud != null and _hud.has_method(method):
		return _hud.callv(method, args)
	return null

func _send(type_: String, payload: Dictionary = {}) -> void:
	if ws_client != null:
		ws_client.send(type_, payload)

func _apply_quality(level: int) -> void:
	if _world == null:
		return
	_world.atmosphere.apply_quality(level)
	_embers.multimesh.visible_instance_count = EMBERS[level]
	if _world.mist != null:
		var mm: MultiMesh = _world.mist.multimesh
		mm.visible_instance_count = int(mm.instance_count * [0.3, 0.6, 1.0][level])
	var vp: Viewport = get_viewport()
	vp.msaa_3d = Quality.MSAA
	vp.scaling_3d_scale = Quality.scale_3d()

# -- frame -------------------------------------------------------------------

func _process(delta: float) -> void:
	if not _ready_done:
		return
	players.motion.bits = _input.sent_bits()
	players.motion.seq = _input.seq()
	players.tick(delta)
	var anchor: Character = players.anchor()
	_update_proximity()
	if anchor == null:
		return
	if not aerial_demo_camera:
		rig.follow(anchor.position, delta)
		fog.update_view(anchor.position, delta)
		_aura.position = anchor.position + Vector3(0, 1.9, 1.3)
	var px: Vector2 = Vector2(anchor.position.x, anchor.position.z) / Protocol.WORLD_SCALE
	if _hud != null and _hud.has_method("set_local_position"):
		_hud.call("set_local_position", px.x, px.y)
	for id in players.characters:
		var ch: Character = players.characters[id]
		if ch.busy:
			ch.look_target = _work_target(ch)

# Terminals stand on the far side of their spot, so workers face the closest
# task marker or simply away from the camera.
func _work_target(ch: Character) -> Vector3:
	return ch.position + Vector3(0, 0, -1)

func _update_proximity() -> void:
	var busy: bool = _tasks.is_modal_open() or _pause_menu != null
	_input.set_blocked(ShaderWarmup.loading() or _tasks.is_modal_open() or _typing() or _phase == Protocol.PHASE_MEETING)
	if busy:
		_proximity.clear()
	else:
		_proximity.update(_state, players, meltdown.active)
	interactables.nearest_task = _proximity.task_id
	interactables.nearest_vent = _proximity.vent_id
	var progress: float = 0.0
	if _proximity.task_id != "":
		progress = clampf(float(_task(_proximity.task_id).get("progress", 0.0)), 0.0, 1.0)
	var holding: bool = _tasks.held != "" and _tasks.held == _proximity.task_id
	if _hud != null:
		if _hud.has_method("set_task_prompt"):
			_hud.call("set_task_prompt", _proximity.task_id, progress, holding)
		if _hud.has_method("set_proximity_actions"):
			_hud.call("set_proximity_actions", _proximity.actions)
	_update_hint(progress, holding)

func _update_hint(progress: float, holding: bool) -> void:
	var v: WorldOverlayView = overlay.view
	v.hint_key = ""
	v.task_progress = 0.0
	v.task_holding = false
	if _proximity.panel_id != "":
		v.hint_key = "F"
		v.hint_pos = _panel_position(_proximity.panel_id) + Vector3(0, 1.9, 0)
	elif _proximity.task_id != "":
		v.hint_key = "E"
		v.hint_pos = interactables.task_position(_proximity.task_id) + Vector3(0, 1.75, 0)
		v.task_progress = progress
		v.task_holding = holding

func _panel_position(id: String) -> Vector3:
	var me: Character = players.local()
	var origin: Vector3 = me.position if me != null else Vector3.ZERO
	var best: Vector3 = origin
	var best_d: float = INF
	var list: Array[Dictionary] = meltdown.points if id == Protocol.SABOTAGE_MELTDOWN else interactables.active_panels()
	for p in list:
		var d: float = (p.pos as Vector3).distance_squared_to(origin)
		if d < best_d:
			best_d = d
			best = p.pos
	return best

func _task(id: String) -> Dictionary:
	for t in _state.get("tasks", []):
		if Interactables.task_key(t) == id:
			return t
	return {}

# -- keys --------------------------------------------------------------------

func _typing() -> bool:
	return _hud != null and _hud.has_method("is_text_input_active") and bool(_hud.call("is_text_input_active"))

func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or key.echo or not _ready_done:
		return
	if key.keycode == KEY_E and not key.pressed:
		_tasks.release()
		return
	if not key.pressed or _typing():
		return
	if key.keycode == KEY_ESCAPE:
		if not _tasks.is_modal_open():
			_toggle_pause_menu()
		return
	if _tasks.is_modal_open() or _pause_menu != null or _phase != Protocol.PHASE_PLAYING:
		return
	var a: Dictionary = _proximity.actions
	match key.keycode:
		KEY_E: _tasks.press(_proximity.task_id)
		KEY_F: _repair(str(a.repair))
		KEY_V: _vent(_proximity.exit_id(0))
		KEY_B: _vent(_proximity.exit_id(1))
		KEY_N: _vent(_proximity.exit_id(2))
		KEY_Q: _takedown(str(a.takedownTargetId))
		KEY_R: _report(str(a.reportBodyId))
		KEY_M:
			if a.meeting:
				_call_meeting()
		_:
			var n: int = key.keycode - KEY_1
			if n >= 0 and n < Protocol.EMOTES.size():
				_emote(Protocol.EMOTES[n])

# -- actions -----------------------------------------------------------------

func _on_vote(target_id: String) -> void:
	if target_id == "":
		_send(Protocol.TYPE_SKIP_VOTE)
	else:
		_send(Protocol.TYPE_CAST_VOTE, {"targetPlayerId": target_id})

func _takedown(target_id: String) -> void:
	if target_id != "":
		_send(Protocol.TYPE_TRIGGER_TAKEDOWN, {"targetPlayerId": target_id})

func _report(body_id: String) -> void:
	if body_id != "":
		_send(Protocol.TYPE_REPORT_BODY, {"bodyId": body_id})

func _vent(vent_id: String) -> void:
	if vent_id != "":
		_send(Protocol.TYPE_USE_VENT, {"targetVentId": vent_id})

func _repair(sabotage_id: String) -> void:
	if sabotage_id == "":
		return
	_send(Protocol.TYPE_REPAIR_SABOTAGE, {"sabotageId": sabotage_id})

func _call_meeting() -> void:
	_send(Protocol.TYPE_CALL_EMERGENCY_MEETING)

func _emote(id: String) -> void:
	if id != "" and players.local_alive():
		_send(Protocol.TYPE_SEND_EMOTE, {"emote": id})

# -- messages ----------------------------------------------------------------

func _on_message(type_: String, payload: Dictionary) -> void:
	if not _ready_done:
		# Still building: remember the newest of each, applied after _ready().
		match type_:
			Protocol.TYPE_GAME_STATE: _state = payload
			Protocol.TYPE_PRIVATE_ROLE: role_info = payload
			Protocol.TYPE_PRIVATE_STATE: private_state = payload
			Protocol.TYPE_LOBBY_STATE: _return_to_main()
		return
	if type_ == Protocol.TYPE_MINI_GAME_COMPLETED and bool(payload.get("success", false)):
		_hud_call("on_task_completed")
	if _tasks.handle(type_, payload):
		return
	match type_:
		Protocol.TYPE_GAME_STATE:
			_apply_state(payload)
		Protocol.TYPE_LOBBY_STATE:
			_return_to_main()
		Protocol.TYPE_PRIVATE_ROLE:
			_set_role(payload)
		Protocol.TYPE_PRIVATE_STATE:
			_apply_private(payload)
		Protocol.TYPE_CHAT_MESSAGE:
			_hud_call("add_chat_message", [payload])
			if ws_client.is_chat_news(payload, player_id):
				SfxProxy.play("chat")
		Protocol.TYPE_VOTING_RESULT:
			_hud_call("show_voting_result", [payload])
		Protocol.TYPE_ERROR:
			if _reconnector.waiting:
				# The seat is gone or the room was closed, nothing to adopt.
				ws_client.close()
				_return_to_main(true)
				return
			_hud_call("show_error", [str(payload.get("code", "")), str(payload.get("message", ""))])

func _set_role(info: Dictionary) -> void:
	if info.is_empty():
		return
	role_info = info.duplicate()
	interactables.set_role(role_info)
	_proximity.is_chaos = str(role_info.get("team", "")) == "chaos_agents"
	_hud_call("set_role_info", [role_info])
	if not _role_sting_played:
		_role_sting_played = true
		SfxProxy.play("role_reveal")

func _apply_private(payload: Dictionary) -> void:
	private_state = payload
	if players.motion.apply(payload):
		_input.resend()
	_proximity.takedown_ready = float(payload.get("takedownCooldownRemaining", 0.0)) <= 0.0
	var mates: Dictionary = {}
	if _proximity.is_chaos:
		for id in payload.get("chaosMates", []):
			mates[str(id)] = true
	overlay.view.plates.mates = mates
	_proximity.mates = mates
	_hud_call("apply_private_state", [payload])
	_update_vision()

func _update_vision() -> void:
	if aerial_demo_camera:
		return
	var px: float = float(private_state.get("visionRadius", Protocol.VISION_RADIUS_DEFAULT))
	if not players.local_alive() or _phase == Protocol.PHASE_ENDED:
		px = 0.0
	fog.set_vision_px(px)
	rig.set_vision(px * Protocol.WORLD_SCALE)

func _apply_state(state: Dictionary) -> void:
	_state = state
	_reconnector.reset()
	_track_host(state)
	var phase: String = str(state.get("phase", ""))
	var playing: bool = phase == Protocol.PHASE_PLAYING
	var melt_before: bool = meltdown.active
	players.apply_state(state)
	if not playing:
		players.motion.speed = 0.0
	interactables.apply_tasks(state.get("tasks", []))
	var vents: Array = state.get("vents", [])
	if not vents.is_empty():
		interactables.apply_vents(vents)
	bodies.apply(state.get("bodies", []))
	meltdown.apply(state.get("meltdown", null), playing)
	_apply_sabotage_state(state, playing, melt_before)
	_track_tasks(state.get("tasks", []), playing)
	if phase != _phase:
		_on_phase(phase, state)
	_update_vision()
	_hud_call("apply_game_state", [state])

# The host role moves on when its owner leaves or drops.
func _track_host(state: Dictionary) -> void:
	for p in state.get("players", []):
		if str(p.get("id", "")) == player_id:
			is_host = bool(p.get("isHost", false))
	if _pause_menu != null:
		_pause_menu.set("is_host", is_host)

func _apply_sabotage_state(state: Dictionary, playing: bool, melt_before: bool) -> void:
	var lights: bool = bool(state.get("lightsOff", false)) and playing
	var comms: bool = bool(state.get("commsDown", false)) and playing
	interactables.apply_panels(state.get("sabotagePanels", []), lights, comms)
	interactables.hide_tasks = comms
	if (lights and not _lights_off) or (comms and not _comms_down):
		SfxProxy.play("sabotage")
		rig.shake(0.55)
	if playing and _phase == Protocol.PHASE_PLAYING:
		if _lights_off and not lights:
			_on_repaired(Protocol.SABOTAGE_LIGHTS)
		if _comms_down and not comms:
			_on_repaired(Protocol.SABOTAGE_COMMS)
	_track_hotfixes()
	_lights_off = lights
	_comms_down = comms
	var mood: Atmosphere = _world.atmosphere
	mood.lights_out = lights
	mood.comms_down = comms
	mood.meltdown = meltdown.active and playing
	if meltdown.active and playing:
		if not melt_before:
			SfxProxy.play("meltdown_start")
			SfxProxy.music("meltdown")
			rig.shake(1.0)
		var second: int = int(meltdown.remaining)
		if second != _melt_tick:
			_melt_tick = second
			if second <= 10 or second % 5 == 0:
				SfxProxy.play("meltdown_tick")
			if second % 10 == 0 and second > 0:
				rig.shake(0.45)
	elif melt_before:
		SfxProxy.music(phase_music(str(state.get("phase", ""))))

func _track_tasks(tasks: Array, playing: bool) -> void:
	for t in tasks:
		var id: String = Interactables.task_key(t)
		var status: String = str(t.get("status", ""))
		if playing and status == "cooldown" and _task_status.get(id, status) != "cooldown":
			var at: Vector3 = interactables.task_position(id)
			var me: Character = players.local()
			if at != Vector3.INF and me != null and (fog.radius <= 0.0 or at.distance_to(me.position) < fog.radius):
				bursts.task_done(at)
			if _tasks.held == id or (me != null and at.distance_to(me.position) < 1.0):
				SfxProxy.play("task_done")
		_task_status[id] = status

static func phase_music(phase: String) -> String:
	match phase:
		Protocol.PHASE_MEETING, Protocol.PHASE_VERDICT: return "meeting"
		Protocol.PHASE_ENDED: return "ended"
		Protocol.PHASE_LOBBY: return "lobby"
	return "playing"

func _on_phase(phase: String, state: Dictionary) -> void:
	var first: bool = _phase == ""
	_phase = phase
	if phase != Protocol.PHASE_PLAYING:
		_tasks.close()
	if not meltdown.active:
		SfxProxy.music(phase_music(phase))
	if first:
		return
	if phase == Protocol.PHASE_MEETING:
		SfxProxy.play("body_found" if _meeting_has_body(state) else "meeting")
	elif phase == Protocol.PHASE_ENDED:
		SfxProxy.play("win" if _local_won(state) else "lose")

func _meeting_has_body(state: Dictionary) -> bool:
	var m: Variant = state.get("meeting", null)
	if typeof(m) != TYPE_DICTIONARY:
		return false
	var ctx: Variant = (m as Dictionary).get("context", null)
	return typeof(ctx) == TYPE_DICTIONARY and (ctx as Dictionary).get("body", null) != null

func _local_won(state: Dictionary) -> bool:
	var s: Variant = state.get("finalSummary", null)
	if typeof(s) != TYPE_DICTIONARY:
		return false
	return str((s as Dictionary).get("winner", "")) == str(role_info.get("team", "-"))

# -- effects -----------------------------------------------------------------

func _on_teleported(id: String, from: Vector3, to: Vector3, elapsed: float) -> void:
	# Meetings gather everybody in the war room, that is not a vent.
	if _phase != Protocol.PHASE_PLAYING or str(_state.get("phase", "")) != Protocol.PHASE_PLAYING:
		return
	var a := Vector2(from.x, from.z) / Protocol.WORLD_SCALE
	var b := Vector2(to.x, to.z) / Protocol.WORLD_SCALE
	if not VentCheck.is_vent_jump(_state.get("vents", []), a, b, elapsed):
		return
	bursts.vent(from)
	bursts.vent(to)
	if id == player_id:
		SfxProxy.play("vent")
		_hud_call("trigger_vent_flash")
	else:
		SfxProxy.play_at("vent", to)

# Everybody hears the repair, whoever is close also sees the sparks.
func _on_repaired(sabotage_id: String) -> void:
	SfxProxy.play("repair")
	for p in interactables.panels_of(sabotage_id):
		bursts.repair(p)

func _track_hotfixes() -> void:
	for p in meltdown.points:
		if p.latched and not _latched.get(p.id, false):
			SfxProxy.play_at("repair", p.pos)
			bursts.repair(p.pos)
		_latched[p.id] = p.latched
	if meltdown.points.is_empty():
		_latched.clear()

# Dead players vanish from players[], so the body is the only trace of a
# take-down. An old body that comes into view stays silent.
func _on_body_appeared(at: Vector3, victim_name: String) -> void:
	if players.was_just_at(victim_name, at):
		bursts.takedown(at)
		SfxProxy.play_at("takedown", at)

func _on_local_died() -> void:
	_tasks.close()
	# Voted out: the reveal shows the fall and brings its own sound.
	if str(_state.get("phase", "")) != Protocol.PHASE_PLAYING:
		return
	SfxProxy.play("takedown")
	rig.shake(1.0)
	_hud_call("trigger_kill_flash")

func _on_meltdown_resolved() -> void:
	SfxProxy.play("meltdown_resolved")
	var me: Character = players.anchor()
	if me != null:
		bursts.resolve(me.position)
	rig.shake(0.4)

# -- menu and session --------------------------------------------------------

func _toggle_pause_menu() -> void:
	if _pause_menu != null:
		_close_pause_menu()
		return
	_pause_menu = PAUSE_SCENE.instantiate() as CanvasLayer
	_pause_menu.set("is_host", is_host)
	add_child(_pause_menu)
	if _pause_menu.has_signal("leave_requested"):
		_pause_menu.connect("leave_requested", _on_leave_requested)
	if _pause_menu.has_signal("close_requested"):
		_pause_menu.connect("close_requested", _close_pause_menu)
	if _pause_menu.has_signal("end_round_requested"):
		_pause_menu.connect("end_round_requested", _on_end_round)

# A running round is aborted, a finished one leads back to the lobby.
func _on_end_round() -> void:
	_send(Protocol.TYPE_RETURN_TO_LOBBY if _phase == Protocol.PHASE_ENDED else Protocol.TYPE_ABORT_ROUND)

func _close_pause_menu() -> void:
	if _pause_menu != null:
		_pause_menu.queue_free()
		_pause_menu = null

func _on_leave_requested() -> void:
	if _reconnector != null:
		_reconnector.stopped = true
	if ws_client != null:
		if ws_client.is_connected_open():
			ws_client.send(Protocol.TYPE_LEAVE_ROOM, {})
		ws_client.close()
	_return_to_main(true)

func _on_disconnected() -> void:
	if _reconnector == null:
		if is_inside_tree():
			_return_to_main()
		return
	_tasks.close()
	_reconnector.on_disconnected()

# With a live connection main.gd adopts the WSClient and frees this node.
# After leaving or a lost connection there is nothing to adopt: the scene goes
# at once, the socket gets a moment to say goodbye.
func _return_to_main(left: bool = false) -> void:
	if _reconnector != null:
		_reconnector.stopped = true
	set_process(false)
	_ready_done = false
	if ws_client != null and ws_client.message_received.is_connected(_on_message):
		ws_client.message_received.disconnect(_on_message)
	var alive: bool = not left and ws_client != null and ws_client.is_connected_open()
	get_tree().change_scene_to_file(MAIN_SCENE)
	if alive:
		return
	if ws_client != null:
		ws_client.remove_from_group(WSClient.GROUP)
	for child in get_children():
		if child != ws_client:
			child.queue_free()
	get_tree().create_timer(0.6).timeout.connect(queue_free)
