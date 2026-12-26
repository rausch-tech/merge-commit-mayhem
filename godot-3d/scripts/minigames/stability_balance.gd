extends MiniGameUi

# Task calm_legacy_service: keep three values inside the green band at once.
# View: cpu, mem, queue, greenLow, greenHigh. Input: adjust {metric,
# direction}. Each correction nudges the next value.

const METRICS: Array[Dictionary] = [
	{"key": "cpu", "label": "CPU"},
	{"key": "mem", "label": "Speicher"},
	{"key": "queue", "label": "Queue"},
]

var _gauges: Dictionary = {}
var _values: Dictionary = {}
var _low: float = 40.0
var _high: float = 60.0


func _build() -> void:
	set_hint("Bring alle drei Werte gleichzeitig in den grünen Bereich. Jede Korrektur verschiebt auch den nächsten Wert.")
	var box: VBoxContainer = UiKit.column(16)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(box)
	for metric: Dictionary in METRICS:
		box.add_child(_metric(metric))


func _metric(metric: Dictionary) -> Control:
	var key: String = metric["key"]
	var line: HBoxContainer = UiKit.row(12)
	var caption: Label = UiKit.label(str(metric["label"]), 18)
	caption.custom_minimum_size = Vector2(84, 0)
	line.add_child(caption)
	line.add_child(_step(key, "down", "-"))
	var gauge: Control = Control.new()
	gauge.custom_minimum_size = Vector2(0, 46)
	gauge.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gauge.draw.connect(_draw_gauge.bind(gauge, key))
	line.add_child(gauge)
	line.add_child(_step(key, "up", "+"))
	_gauges[key] = gauge
	return line


func _step(key: String, direction: String, glyph: String) -> Button:
	var node: Button = UiKit.button(glyph, "", func() -> void: send("adjust", {"metric": key, "direction": direction}))
	node.add_theme_font_size_override("font_size", 26)
	node.custom_minimum_size = Vector2(56, 50)
	return node


func _show_view(view: Dictionary) -> void:
	_low = float(view.get("greenLow", 40))
	_high = float(view.get("greenHigh", 60))
	var good: int = 0
	for metric: Dictionary in METRICS:
		var key: String = metric["key"]
		var value: float = float(view.get(key, 0.0))
		if value >= _low and value <= _high:
			good += 1
		if not _values.has(key):
			_values[key] = value
		var glide: Tween = create_tween()
		glide.tween_method(_glide.bind(key), float(_values[key]), value, 0.18)
	set_progress(good, METRICS.size(), "%d von %d stabil" % [good, METRICS.size()])


func _glide(value: float, key: String) -> void:
	_values[key] = value
	(_gauges[key] as Control).queue_redraw()


func _draw_gauge(gauge: Control, key: String) -> void:
	var area: Vector2 = gauge.size
	var value: float = clampf(float(_values.get(key, 0.0)), 0.0, 100.0)
	var good: bool = value >= _low and value <= _high
	gauge.draw_rect(Rect2(Vector2.ZERO, area), UiTheme.INK)
	var inner: Rect2 = Rect2(3, 3, area.x - 6.0, area.y - 6.0)
	gauge.draw_rect(inner, UiTheme.SHELF)
	var band: Rect2 = Rect2(inner.position.x + inner.size.x * _low / 100.0, inner.position.y, inner.size.x * (_high - _low) / 100.0, inner.size.y)
	gauge.draw_rect(band, UiTheme.SHIP.darkened(0.35))
	var x: float = inner.position.x + inner.size.x * value / 100.0
	gauge.draw_rect(Rect2(x - 8.0, -4, 16, area.y + 8.0), UiTheme.INK)
	gauge.draw_rect(Rect2(x - 5.0, -1, 10, area.y + 2.0), UiTheme.SHIP if good else UiTheme.EMBER)
	var left: bool = value > 80.0
	gauge.draw_string(
		UiTheme.FONT_BOLD, Vector2(x - 56.0 if left else x + 14.0, area.y * 0.5 + 7.0), str(roundi(value)),
		HORIZONTAL_ALIGNMENT_LEFT, -1, 19, UiTheme.SNOW
	)
