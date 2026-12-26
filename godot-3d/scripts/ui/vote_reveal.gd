class_name VoteReveal
extends Control

# The verdict. Whoever was voted out drops from the platform into the lava,
# only then the screen says whether it was the right one.

signal finished

const FALL_AT: float = 1.0
const FALL_TIME: float = 0.75
const VERDICT_AT: float = 1.9
const CLOSE_AT: float = 5.2
const PORTRAIT: float = 168.0

var _clock: float = 0.0
var _falls: bool = false
var _portrait: Portrait
var _text: VBoxContainer
var _headline: Label
var _verdict: Label
var _words: Label
var _stage: Control
var _shown: bool = false
var _splash: CPUParticles2D
var _result: Dictionary = {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(UiKit.shade(0.96))
	_stage = Control.new()
	_stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.draw.connect(_draw_stage)
	add_child(_stage)
	_text = UiKit.column(6)
	add_child(_text)
	_text.anchor_left = 0.08
	_text.anchor_right = 0.92
	_text.anchor_top = 0.07
	_headline = _line(40)
	_verdict = _line(46)
	_words = _line(20)
	_words.add_theme_font_override("font", UiTheme.FONT_TEXT)
	visible = false


func _line(points: int) -> Label:
	var node: Label = UiKit.display("", points)
	node.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	node.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.add_child(node)
	return node


func play(result: Dictionary, victim: Dictionary) -> void:
	_result = result
	_clock = 0.0
	_shown = false
	_falls = not victim.is_empty()
	_verdict.text = ""
	_words.text = ""
	if _portrait != null:
		_portrait.queue_free()
		_portrait = null
	if _splash != null:
		_splash.queue_free()
		_splash = null
	if _falls:
		_headline.text = "%s fliegt raus" % victim.get("name", "?")
		_portrait = Portrait.new(PORTRAIT)
		_stage.add_child(_portrait)
		var standing: Dictionary = victim.duplicate()
		standing["isAlive"] = true
		standing["isConnected"] = true
		_portrait.show_player(standing)
		_portrait.pivot_offset = Vector2(PORTRAIT, PORTRAIT) * 0.5
	else:
		_headline.text = "Gleichstand" if bool(result.get("tie", false)) else "Niemand fliegt raus"
		_clock = VERDICT_AT - 0.6
	visible = true
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.2)


func _process(delta: float) -> void:
	if not visible:
		return
	_clock += delta
	if _portrait != null:
		_move_portrait()
	if _clock >= VERDICT_AT and not _shown:
		_shown = true
		_reveal()
	if _clock >= CLOSE_AT:
		_finish()
	_stage.queue_redraw()


func _gui_input(event: InputEvent) -> void:
	var click: InputEventMouseButton = event as InputEventMouseButton
	if click != null and click.pressed:
		if _shown and _clock > VERDICT_AT + 0.6:
			_finish()


func _finish() -> void:
	visible = false
	finished.emit()


func _ledge_y() -> float:
	return size.y * 0.62


func _surface_y() -> float:
	return size.y * 0.84


func _move_portrait() -> void:
	var start: Vector2 = Vector2(size.x * 0.5 - PORTRAIT * 0.5, _ledge_y() - PORTRAIT)
	if _clock < FALL_AT:
		var fear: float = clampf(_clock / FALL_AT, 0.0, 1.0)
		_portrait.position = start + Vector2(sin(_clock * 46.0) * 3.0 * fear, 0)
		return
	var t: float = (_clock - FALL_AT) / FALL_TIME
	if t < 1.0:
		_portrait.position = start + Vector2(0, (size.y - start.y) * t * t)
		_portrait.rotation = t * t * 1.4
	elif _portrait.visible:
		_portrait.visible = false
		_make_splash()


func _make_splash() -> void:
	UiKit.sound("takedown")
	_splash = CPUParticles2D.new()
	_splash.position = Vector2(size.x * 0.5, _surface_y())
	_splash.amount = 70
	_splash.one_shot = true
	_splash.explosiveness = 0.95
	_splash.lifetime = 1.3
	_splash.direction = Vector2(0, -1)
	_splash.spread = 38.0
	_splash.initial_velocity_min = 220.0
	_splash.initial_velocity_max = 620.0
	_splash.gravity = Vector2(0, 980)
	_splash.scale_amount_min = 5.0
	_splash.scale_amount_max = 15.0
	_splash.color_ramp = _splash_ramp()
	_stage.add_child(_splash)


func _splash_ramp() -> Gradient:
	var ramp: Gradient = Gradient.new()
	ramp.set_color(0, UiTheme.EMBER)
	ramp.set_color(1, Color(UiTheme.LAVA, 0.0))
	return ramp


func _reveal() -> void:
	if not _falls:
		_verdict.text = "Stimmengleich, also bleiben alle." if bool(_result.get("tie", false)) else "Das Chaos arbeitet weiter."
		_verdict.add_theme_color_override("font_color", UiTheme.MIST)
	elif bool(_result.get("wasChaosAgent", false)):
		_verdict.text = "Ein Chaos-Agent weniger!"
		_verdict.add_theme_color_override("font_color", UiTheme.SHIP)
	else:
		_verdict.text = "Das war kein Chaos-Agent."
		_verdict.add_theme_color_override("font_color", UiTheme.CHAOS)
	var last: String = str(_result.get("lastWords", ""))
	# Often a stage direction rather than speech, so it stands without a label.
	_words.text = last
	_verdict.pivot_offset = Vector2(size.x * 0.42, 28)
	_verdict.scale = Vector2(1.35, 1.35)
	create_tween().tween_property(_verdict, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _draw_stage() -> void:
	var open: float = clampf((_clock - FALL_AT + 0.12) / 0.18, 0.0, 1.0) if _falls else 0.0
	var y: float = _ledge_y()
	var half: float = 190.0
	var x: float = size.x * 0.5
	var surface: float = _surface_y()
	# Glow, then two wave layers, so the pool reads as deep and hot.
	for i: int in 6:
		_stage.draw_rect(Rect2(0, surface - 18.0 * (6 - i), size.x, size.y), Color(UiTheme.LAVA, 0.05))
	_wave(surface, UiTheme.LAVA, 9.0, 1.1, 0.0)
	_wave(surface + size.y * 0.045, UiTheme.EMBER, 7.0, -1.5, 2.0)
	_wave(surface + size.y * 0.085, Color("c22a12"), 8.0, 0.9, 4.0)
	for side: float in [-1.0, 1.0]:
		var wall: Rect2 = Rect2(x + half if side > 0.0 else 0.0, y, size.x * 0.5 - half, 26)
		_stage.draw_rect(wall, UiTheme.INK)
		_stage.draw_rect(wall.grow_individual(0, -4, 0, -8), UiTheme.EDGE)
		# Trap door halves swing down around the outer hinge.
		var hinge: Vector2 = Vector2(x + half * side, y + 9.0)
		var tip: Vector2 = hinge + Vector2(-side * half, 0).rotated(-side * open * PI * 0.47)
		_stage.draw_line(hinge, tip, UiTheme.INK, 22.0)
		_stage.draw_line(hinge, tip, UiTheme.EMBER, 11.0)


func _wave(y: float, color: Color, height: float, speed: float, phase: float) -> void:
	var points: PackedVector2Array = [Vector2(0, size.y + 4)]
	var steps: int = 40
	for i: int in steps + 1:
		var u: float = float(i) / steps
		points.append(Vector2(u * size.x, y + sin(u * 22.0 + _clock * speed * 2.0 + phase) * height))
	points.append(Vector2(size.x, size.y + 4))
	_stage.draw_colored_polygon(points, color)
