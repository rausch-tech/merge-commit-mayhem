class_name ToastStack
extends VBoxContainer

# Short-lived notes for events and errors. Nothing here stays on screen.

const LIFETIME: float = 6.0
const MAX_TOASTS: int = 4

var limit: int = MAX_TOASTS
var width: float = 280.0

var _last_seq: int = -1


func _init() -> void:
	add_theme_constant_override("separation", 6)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func apply_events(events: Array) -> void:
	# After a reconnect the feed replays its history; only the tail is news.
	var first: bool = _last_seq < 0
	var fresh: Array = []
	for event: Dictionary in events:
		var seq: int = int(event.get("seq", 0))
		if seq > _last_seq:
			fresh.append(event)
			_last_seq = seq
	if first and fresh.size() > 1:
		fresh = [fresh[-1]]
	for event: Dictionary in fresh:
		push(str(event.get("message", "")), str(event.get("severity", "info")))


func reset() -> void:
	_last_seq = -1
	UiKit.clear(self)


func push(message: String, severity: String = "info") -> void:
	if message == "":
		return
	for child: Node in get_children():
		if str(child.get_meta("text", "")) == message:
			return
	while get_child_count() >= limit:
		var oldest: Node = get_child(0)
		remove_child(oldest)
		oldest.queue_free()
	var tone: Color = {"danger": UiTheme.LAVA, "error": UiTheme.LAVA, "warn": UiTheme.EMBER}.get(severity, UiTheme.SKY)
	var style: StyleBoxFlat = UiTheme.glass(0.84)
	style.set_border_width_all(0)
	style.border_width_left = 5
	style.border_color = tone
	var toast: PanelContainer = UiKit.panel(style)
	toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast.set_meta("text", message)
	var text: Label = UiKit.text(message, 16)
	text.custom_minimum_size = Vector2(width - 30.0, 0)
	toast.add_child(text)
	add_child(toast)
	toast.modulate.a = 0.0
	var tween: Tween = toast.create_tween()
	tween.tween_property(toast, "modulate:a", 1.0, 0.15)
	tween.tween_interval(LIFETIME)
	tween.tween_property(toast, "modulate:a", 0.0, 0.6)
	tween.tween_callback(toast.queue_free)
