extends MiniGameUi

# Task refill_coffee: stop pouring inside the marked band.
# View: elapsed, cycleSeconds, sweetMin, sweetMax, attempts, lastAttemptFill,
# complete. Input: stop {}. The fill animates locally from `elapsed`; the
# server judges with its own clock.

var _stage: Control
var _cycle: float = 3.0
var _low: float = 0.7
var _high: float = 1.0
var _start: float = 0.0
var _complete: bool = false
var _attempts: int = 0
var _active: bool = false
var _last_fill: float = -1.0


func _build() -> void:
	set_hint("Die Maschine kennt kein Ende. Drück Stopp, sobald der Kaffee im grünen Bereich steht.")
	_stage = Control.new()
	_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stage.custom_minimum_size = Vector2(0, 170)
	_stage.draw.connect(_draw_mug)
	add_child(_stage)
	var stop: Button = UiKit.button("Stopp", "LavaButton", func() -> void: send("stop"))
	stop.add_theme_font_override("font", UiTheme.FONT_DISPLAY)
	stop.add_theme_font_size_override("font_size", 28)
	stop.tooltip_text = "Leertaste"
	add_child(stop)
	stop.grab_focus.call_deferred()


func _show_view(view: Dictionary) -> void:
	_cycle = maxf(0.1, float(view.get("cycleSeconds", _cycle)))
	_low = float(view.get("sweetMin", _low))
	_high = float(view.get("sweetMax", _high))
	_start = Time.get_ticks_msec() / 1000.0 - float(view.get("elapsed", 0.0))
	_complete = bool(view.get("complete", false))
	_active = true
	var attempts: int = int(view.get("attempts", 0))
	if _complete:
		set_status("Perfekt eingeschenkt", UiTheme.SHIP)
	elif attempts > _attempts:
		_last_fill = float(view.get("lastAttemptFill", 0.0))
		set_status("Zu wenig." if _last_fill < _low else "Übergelaufen.", UiTheme.LAVA)
		shake()
	elif attempts == 0:
		set_status("Die Tasse ist leer")
	_attempts = attempts


func _process(_delta: float) -> void:
	_stage.queue_redraw()


func _draw_mug() -> void:
	var area: Vector2 = _stage.size
	var tall: float = minf(area.y - 16.0, 300.0)
	var wide: float = tall * 0.8
	var cup: Rect2 = Rect2((area.x - wide) * 0.5, area.y - tall - 6.0, wide, tall)
	var grip: Vector2 = Vector2(cup.end.x + 4.0, cup.get_center().y)
	_stage.draw_arc(grip, tall * 0.23, -PI * 0.5, PI * 0.5, 24, UiTheme.INK, tall * 0.14)
	_stage.draw_arc(grip, tall * 0.23, -PI * 0.5, PI * 0.5, 24, UiTheme.SNOW, tall * 0.075)
	_stage.draw_rect(cup.grow(7.0), UiTheme.INK)
	_stage.draw_rect(cup, UiTheme.SNOW)
	var inner: Rect2 = cup.grow(-tall * 0.045)
	_stage.draw_rect(inner, Color("2a1c14"))
	var fill: float = 0.0
	if _complete:
		fill = (_low + _high) * 0.5
	elif _active:
		fill = fmod(Time.get_ticks_msec() / 1000.0 - _start, _cycle) / _cycle
	var top: float = inner.end.y - inner.size.y * fill
	if not _complete and _active:
		_stage.draw_rect(Rect2(area.x * 0.5 - 6.0, 0, 12, top), Color("8a4b16"))
	_stage.draw_rect(Rect2(inner.position.x, top, inner.size.x, inner.end.y - top), Color("8a4b16"))
	_stage.draw_rect(Rect2(inner.position.x, top, inner.size.x, 5), Color("ffd9a0"))
	var band: Rect2 = Rect2(inner.position.x, inner.end.y - inner.size.y * _high, inner.size.x, inner.size.y * (_high - _low))
	_stage.draw_rect(band, Color(UiTheme.SHIP, 0.3))
	_stage.draw_rect(band, UiTheme.SHIP, false, 3.0)
	if _last_fill >= 0.0 and not _complete:
		var mark: float = inner.end.y - inner.size.y * _last_fill
		_stage.draw_line(Vector2(cup.position.x - 26.0, mark), Vector2(cup.position.x - 8.0, mark), UiTheme.LAVA, 5.0)
