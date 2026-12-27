extends Node

# Shows every screen with mock data, no server needed. Pick one with the
# environment variable UI_DEMO (see SCREENS in _ready).

const COLORS: Array[String] = ["#4ade80", "#3b82f6", "#fb923c", "#a855f7", "#fde047", "#ec4899"]
const NAMES: Array[String] = ["Toni", "Bot-Promptly", "Bot-Cursor-Sr.", "Bot-StackOverflow", "Marlene", "Bot-Junior"]


func _ready() -> void:
	UiTheme.fit_window(get_window())
	var wanted: PackedStringArray = OS.get_environment("UI_DEMO").split(",", false)
	var folder: String = OS.get_environment("UI_SHOTS")
	if folder == "":
		_show(wanted[0].get_slice("@", 0) if not wanted.is_empty() else "start")
		return
	# UI_DEMO=play,verdict@3.4 UI_SHOTS=/dir saves one PNG per screen and quits.
	for entry: String in wanted:
		var screen: String = entry.get_slice("@", 0)
		_show(screen)
		await get_tree().create_timer(entry.get_slice("@", 1).to_float() if "@" in entry else 1.2).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s-%dx%d.png" % [folder, screen, get_window().size.x, get_window().size.y])
		for child: Node in get_children():
			remove_child(child)
			child.queue_free()
		await get_tree().process_frame
	get_tree().quit()


func _show(screen: String) -> void:
	match screen:
		"start":
			add_child(StartScreen.new())
		"start_settings":
			var start: StartScreen = StartScreen.new()
			add_child(start)
			start._toggle_settings()
			start.show_status("Den Namen gibt es in diesem Raum schon. Nimm einen anderen.", true)
		"lobby":
			_lobby()
		"loading":
			add_child(LoadingCover.new())
		"pause":
			_hud_screen("play")
			var pause: CanvasLayer = (load("res://scenes/pause_menu.tscn") as PackedScene).instantiate() as CanvasLayer
			pause.set("is_host", true)
			add_child(pause)
		"done":
			_hud_screen("play")
			_mini_game("diff_review", true)
		_:
			if screen.begins_with("mg_"):
				_hud_screen("play")
				_mini_game(screen.trim_prefix("mg_"), false)
			else:
				_hud_screen(screen)


func players() -> Array:
	var list: Array = []
	for i: int in NAMES.size():
		list.append({
			"id": "p%d" % i, "name": NAMES[i], "color": COLORS[i], "isHost": i == 0,
			"isBot": NAMES[i].begins_with("Bot"), "isAlive": true, "isConnected": true,
		})
	return list


func map_data() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://maps/office_complex.json"))


func _lobby() -> void:
	var lobby: LobbyScreen = LobbyScreen.new()
	lobby.player_id = "p0"
	add_child(lobby)
	lobby.set_room("LAVA")
	lobby.show_model_note(true)
	lobby.apply_lobby_state({
		"players": players(), "selectedMapId": "office_complex", "map": map_data(),
		"availableMaps": [{"id": "default", "name": "default-office"}, {"id": "office_complex", "name": "office-complex"}, {"id": "small", "name": "small-arena"}],
	})
	lobby.add_chat_message({"seq": 1, "playerId": "p4", "name": "Marlene", "color": COLORS[4], "text": "Ich bringe Kaffee mit."})
	lobby.add_chat_message({"seq": 2, "playerId": "p0", "name": "Toni", "color": COLORS[0], "text": "Wer als Erster [b]main[/b] kaputt macht, zahlt."})


func role(chaos: bool) -> Dictionary:
	if chaos:
		return {
			"role": "shadow_admin", "team": "chaos_agents", "title": "Shadow Admin", "shortBlurb": "Hat noch Root. Weiß keiner.",
			"strengthCategories": ["infra"], "availableSabotages": ["lights_out", "comms_outage", "ci_cd_red", "mandatory_meeting", "prod_meltdown"],
			"abilityId": null, "abilityLabel": "", "assignedTaskIds": ["review_pr", "refill_coffee", "analyze_logs"], "maxCoffee": 100,
		}
	return {
		"role": "devops_engineer", "team": "release_team", "title": "DevOps Engineer", "shortBlurb": "Hält zusammen, was nie zusammengehörte.",
		"strengthCategories": ["infra", "legacy"], "abilityId": "rollback", "abilityLabel": "Rollback",
		"abilityHint": "Hebt die Pipeline um 15 Prozent.", "assignedTaskIds": ["review_pr", "refill_coffee", "calm_legacy_service"], "maxCoffee": 120,
	}


func state(phase: String) -> Dictionary:
	var tasks: Array = [
		["review_pr", "Pull Request reviewen", "open_space", 700, 700], ["refill_coffee", "Kaffee auffüllen", "kitchen", 4000, 600],
		["calm_legacy_service", "Legacy-Service beruhigen", "server_room", 2300, 600], ["analyze_logs", "Logs analysieren", "open_space", 1200, 900],
		["fix_unit_tests", "Unit Tests fixen", "legacy_basement", 700, 2400], ["write_release_notes", "Release Notes schreiben", "war_room", 2300, 2500],
	]
	var list: Array = []
	for i: int in tasks.size():
		var t: Array = tasks[i]
		list.append({
			"id": t[0], "title": t[1], "room": t[2], "x": t[3], "y": t[4],
			"status": "cooldown" if i == 1 else "available", "progress": 0.0, "cooldownRemaining": 14.0 if i == 1 else 0.0,
		})
	var sabotages: Array = []
	for id: String in ["lights_out", "comms_outage", "ci_cd_red", "mandatory_meeting", "prod_meltdown"]:
		sabotages.append({
			"id": id, "title": id, "active": false, "cooldownRemaining": 17.0 if id == "ci_cd_red" else 0.0,
			"triggerAnchors": [{"x": 2350 if id == "comms_outage" else 100, "y": 700}], "objectHint": "",
		})
	return {
		"phase": phase, "remainingSeconds": 312, "releaseProgress": 46, "pipelineStability": 71, "incidents": 20,
		"roster": players(), "players": players(), "tasks": list, "sabotages": sabotages, "bodies": [],
		"events": [
			{"seq": 1, "severity": "info", "message": "Die Schicht beginnt."},
		],
		"meltdown": null, "meeting": null, "finalSummary": null, "lightsOff": false, "commsDown": false, "sabotagePanels": [],
	}


func _hud_screen(screen: String) -> void:
	var floor_color: ColorRect = ColorRect.new()
	floor_color.color = Color("8d93a8")
	add_child(floor_color)
	floor_color.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var hud: CanvasLayer = (load("res://scenes/hud.tscn") as PackedScene).instantiate() as CanvasLayer
	add_child(hud)
	var chaos: bool = screen in ["chaos", "crowded", "meltdown_chaos", "role_chaos", "roster_chaos", "meeting_chaos", "emotes"]
	hud.call("set_player_id", "p0")
	hud.call("set_bot_chat_model", true)
	hud.call("set_map_data", map_data())
	if not screen.begins_with("role"):
		hud.set("_role_seen", role(chaos)["role"])
	hud.call("set_role_info", role(chaos))
	hud.call("apply_private_state", {
		"coffeeEnergy": 11.0 if screen == "lava" else 84.0, "coffeeMax": 120.0, "abilityUsed": false,
		"takedownCooldownRemaining": 9.0 if screen == "meltdown_chaos" else 0.0, "visionRadius": 700.0, "inLava": screen == "lava", "chaosMates": ["p1"] if chaos else [],
	})
	var now: Dictionary = state("playing")
	hud.call("apply_game_state", now)
	hud.call("set_local_position", 2300.0, 720.0)
	match screen:
		"play", "touch":
			hud.call("set_task_prompt", "calm_legacy_service", 0.4, true)
			now["events"].append({"seq": 2, "severity": "warn", "message": "Die Pipeline ist rot. Jemand hat am Freitag gemergt."})
			now["events"].append({"seq": 3, "severity": "danger", "message": "Kaffeemaschine ausgefallen."})
			if screen == "touch":
				var play: PlayLayer = hud.get("_play")
				play.touch = true
				(hud.get("_touch") as Control).visible = true
				play.layout()
		"hints":
			UserPrefs.write("hints_done", false)
			hud.call("_on_role_seen")
		"chaos":
			hud.call("set_proximity_actions", {"takedownTargetId": "p4", "takedownTargetName": "Marlene", "vents": [{"id": "v1", "room": "Server Room"}, {"id": "v2", "room": "Legacy Basement"}], "repair": "", "meeting": false})
		"crowded":
			hud.call("set_task_prompt", "analyze_logs", 0.0, false)
			hud.call("set_proximity_actions", {"reportBodyId": "b1", "reportBodyName": "Bot-Junior", "vents": [{"id": "v1", "room": "Open Space West"}, {"id": "v2", "room": "Legacy Basement"}]})
		"report":
			hud.call("set_proximity_actions", {"reportBodyId": "b1", "reportBodyName": "Bot-Junior", "meeting": true, "repair": "ci_cd_red"})
		"emotes":
			((hud.get("_play") as PlayLayer).emotes)._set_open(true)
		"map":
			var large: PlayLayer = hud.get("_play")
			large._map_large = true
			large.layout()
		"roster", "roster_chaos":
			now["roster"][2]["isAlive"] = false
			now["roster"][5]["isConnected"] = false
			(hud.get("_roster_panel") as Control).visible = true
		"ghost":
			now["roster"][0]["isAlive"] = false
			hud.call("add_chat_message", {"seq": 1, "playerId": "p2", "name": "Bot-Cursor-Sr.", "color": COLORS[2], "text": "Es war Marlene. Ganz sicher.", "isGhost": true, "isBot": true})
		"dark":
			now["lightsOff"] = true
			now["commsDown"] = true
			now["sabotagePanels"] = [{"sabotageId": "lights_out", "x": 2300, "y": 600}, {"sabotageId": "comms_outage", "x": 700, "y": 2400}]
		"lava", "meltdown", "meltdown_chaos":
			now["meltdown"] = {
				"remainingSeconds": 23.4, "totalSeconds": 60.0, "floodedRooms": ["kitchen", "legacy_basement"],
				"points": [
					{"id": "a", "x": 2300, "y": 600, "room": "server_room", "latched": true, "expiresIn": 7.2},
					{"id": "b", "x": 700, "y": 2400, "room": "legacy_basement", "latched": false, "expiresIn": 0.0},
				],
			}
			hud.call("set_proximity_actions", {"repair": "prod_meltdown"})
		"reconnect":
			WSClient.last_session = {"url": "ws://x", "roomCode": "LAVA", "playerId": "p0"}
			for child: Node in (hud.get("_root") as Control).get_children():
				if child is ReconnectOverlay:
					(child as ReconnectOverlay).show_lost()
		"meeting", "meeting_ghost", "meeting_chaos":
			now["phase"] = "meeting"
			now["roster"][2]["isAlive"] = false
			now["roster"][0]["isAlive"] = screen != "meeting_ghost"
			now["meeting"] = {
				"callerId": "p4", "title": "Alignment zum Alignment", "remainingSeconds": 38,
				"votesCount": {"p1": 2, "": 1}, "alreadyVoted": ["p3", "p4", "p5"],
				"context": {
					"reporterName": "Marlene", "body": {"victimName": "Bot-Cursor-Sr.", "x": 1, "y": 1, "room": "Server Room"},
					"recentEvents": [
						{"severity": "info", "message": "Rollback durch das Team.", "seq": 4},
						{"severity": "warn", "message": "Licht im ganzen Büro ausgefallen.", "seq": 5},
						{"severity": "danger", "message": "Bot-Cursor-Sr. wurde gefunden.", "seq": 6},
					],
					"alive": [],
				},
			}
		"verdict_fall", "verdict", "verdict_none":
			var out: bool = screen != "verdict_none"
			hud.call("show_voting_result", {
				"removedPlayerId": "p1" if out else "", "removedPlayerName": NAMES[1] if out else "", "wasChaosAgent": true,
				"tie": not out, "skipped": false, "lastWords": "Bei mir lief es doch lokal." if out else "",
			})
		"end", "end_chaos":
			now["phase"] = "ended"
			now["finalSummary"] = _summary(screen == "end")
	hud.call("apply_game_state", now)
	if screen.begins_with("meeting"):
		hud.call("add_chat_message", {"seq": 1, "playerId": "p4", "name": "Marlene", "color": COLORS[4], "text": "Lag im Server Room, direkt am Vent."})
		hud.call("add_chat_message", {"seq": 2, "playerId": "p1", "name": "Bot-Promptly", "color": COLORS[1], "text": "Ich war beim Task. Wirklich.", "isBot": true})
		if screen == "meeting":
			(hud.get("_meeting") as MeetingScreen)._pick("p1")


func _summary(shipped: bool) -> Dictionary:
	var roles: Array[String] = ["devops_engineer", "rogue_consultant", "developer", "qa_lead", "scrum_master", "caffeine_collector"]
	var people: Array = []
	for i: int in NAMES.size():
		people.append({
			"playerId": "p%d" % i, "name": NAMES[i], "color": COLORS[i], "role": roles[i], "team": "chaos_agents" if i == 1 else "release_team",
			"tasksCompleted": 4 - i / 2, "sabotagesTriggered": 5 if i == 1 else 0, "coffeeFinal": 40, "abilityUsed": true, "alive": i != 2,
		})
	return {
		"winner": "release_team" if shipped else "chaos_agents", "reason": "Das Release ist fertig." if shipped else "Der Meltdown lief durch.",
		"releaseProgress": 100 if shipped else 71, "pipelineStability": 64, "incidents": 35, "sabotagesTriggered": 5, "repairsCompleted": 3, "kills": 1,
		"perPlayer": people,
		"awards": [
			{"title": "Ticket-Maschine", "playerName": "Toni", "reason": "4 Aufgaben erledigt"},
			{"title": "Meister der Katastrophe", "playerName": "Bot-Promptly", "reason": "5 Sabotagen ausgelöst"},
		],
		"postmortem": "## Incident Postmortem: Sprint 1\n\n- Release am Ende: **100 %** (Pipeline 64 %)\n- *Ticket-Maschine*: **Toni** hat 4 Tasks\n\nUm 18:04 Uhr fiel auf, dass der Freitagsdeploy nicht optional war. Ursache: ein Berater mit zu vielen Rechten. Maßnahme: Wir nennen es ab jetzt Kontinuierliche Auslieferung.",
	}


func _mini_game(id: String, finished: bool) -> void:
	var views: Dictionary = {
		"cable_pairing": ["repair_deployment", "Deployment reparieren", {
			"sources": [{"id": "s1", "color": "#ef4444"}, {"id": "s2", "color": "#3b82f6"}, {"id": "s3", "color": "#22c55e"}, {"id": "s4", "color": "#eab308"}],
			"destinations": [{"id": "d3", "color": "#22c55e"}, {"id": "d1", "color": "#ef4444"}, {"id": "d4", "color": "#eab308"}, {"id": "d2", "color": "#3b82f6"}],
			"connections": {"s1": "d1", "s3": "d3"}, "totalPairs": 4,
		}],
		"coffee_pour": ["refill_coffee", "Kaffeemaschine reparieren", {"elapsed": 1.4, "cycleSeconds": 3.0, "sweetMin": 0.7, "sweetMax": 0.88, "attempts": 0, "lastAttemptFill": 0.0, "complete": false}],
		"diff_review": ["review_pr", "Pull Request reviewen", {"totalBugs": 2, "markedBugs": 1, "lines": [
			{"id": "1", "text": "const user = await db.users.find(id);", "marked": false}, {"id": "2", "text": "if (user.password == input) return true;", "marked": true},
			{"id": "3", "text": "logger.info('login', { id });", "marked": false}, {"id": "4", "text": "eval(req.query.callback); // TODO: später sauber machen, wenn wieder Zeit ist und niemand hinschaut", "marked": false},
			{"id": "5", "text": "return session.create(user);", "marked": false},
		]}],
		"log_filter": ["analyze_logs", "Logs durchsuchen", {"totalErrors": 3, "markedErrors": 1, "lines": [
			{"id": "1", "level": "info", "message": "Healthcheck ok", "marked": false}, {"id": "2", "level": "error", "message": "NullPointer in PaymentService", "marked": true},
			{"id": "3", "level": "warn", "message": "Retry 3 von 5 gegen den Zahlungsanbieter, der seit Dienstag umzieht", "marked": false},
			{"id": "4", "level": "error", "message": "Disk full on /var/log", "marked": false}, {"id": "5", "level": "error", "message": "Timeout nach 30 s", "marked": false},
			{"id": "6", "level": "info", "message": "User logged in", "marked": false},
		]}],
		"release_notes": ["write_release_notes", "Release Notes schreiben", {"totalCommits": 4, "assignedCount": 3, "categories": [], "commits": [
			{"id": "1", "message": "Dark Mode für die Einstellungen", "assigned": "feature"}, {"id": "2", "message": "Login-Schleife behoben", "assigned": "bugfix"},
			{"id": "3", "message": "API v1 entfernt", "assigned": "breaking"}, {"id": "4", "message": "Passwort aus dem Repo gelöscht, bitte nicht nachfragen", "assigned": null},
		]}],
		"sprint_trim": ["reduce_scope", "Sprint entrümpeln", {"budget": 20, "remainingPoints": 26, "tickets": [
			{"id": "1", "title": "Login auf Passkeys umstellen", "points": 8, "priority": false, "removed": false}, {"id": "2", "title": "Checkout reparieren", "points": 5, "priority": true, "removed": false},
			{"id": "3", "title": "Logo drei Pixel nach links", "points": 3, "priority": false, "removed": true}, {"id": "4", "title": "Blockchain evaluieren", "points": 13, "priority": false, "removed": false},
		]}],
		"stability_balance": ["calm_legacy_service", "Server überwachen", {"cpu": 78, "mem": 52, "queue": 23, "greenLow": 40, "greenHigh": 60}],
		"test_suite_repair": ["fix_unit_tests", "Flaky Tests reparieren", {"nextOrder": 3, "totalTests": 6, "tests": [
			{"id": "1", "label": "Login mit Umlaut", "order": 4, "status": "broken"}, {"id": "2", "label": "Warenkorb leer", "order": 1, "status": "fixed"},
			{"id": "3", "label": "Zeitumstellung", "order": 3, "status": "broken"}, {"id": "4", "label": "Rabatt größer als Preis", "order": 6, "status": "broken"},
			{"id": "5", "label": "Upload 0 Byte", "order": 2, "status": "fixed"}, {"id": "6", "label": "Schaltjahr", "order": 5, "status": "broken"},
		]}],
	}
	var entry: Array = views[id]
	var modal: CanvasLayer = CanvasLayer.new()
	modal.set_script(load("res://scripts/mini_game_modal.gd"))
	add_child(modal)
	modal.call("setup", entry[0], id, entry[1], entry[2])
	if finished:
		modal.call("on_complete", true, "")
		modal.queue_free()
