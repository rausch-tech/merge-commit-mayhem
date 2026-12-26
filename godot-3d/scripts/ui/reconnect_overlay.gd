class_name ReconnectOverlay
extends Control

# Watches the running connection and covers the game while it is gone. The
# reconnect itself is driven by world.gd.

var _ws: WSClient
var _count: Label
var _spin: Control
var _clock: float = 0.0
var _down_since: int = 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	add_child(UiKit.shade(0.72))
	var card: PanelContainer = UiKit.panel()
	add_child(card)
	UiKit.pin(card, 0.5, 0.5, Vector2.ZERO)
	var line: HBoxContainer = UiKit.row(16)
	card.add_child(line)
	_spin = Control.new()
	_spin.custom_minimum_size = Vector2(52, 52)
	_spin.draw.connect(_draw_spin)
	line.add_child(_spin)
	var text: VBoxContainer = UiKit.column(2)
	line.add_child(text)
	text.add_child(UiKit.label("Verbindung verloren", UiTheme.LEAD))
	_count = UiKit.label("", 16, UiTheme.MIST)
	text.add_child(_count)
	_attach()


func _attach() -> void:
	var clients: Array[Node] = get_tree().get_nodes_in_group(WSClient.GROUP)
	if clients.is_empty():
		return
	_ws = clients[-1] as WSClient
	_ws.disconnected.connect(show_lost)
	_ws.message_received.connect(func(type_: String, _payload: Dictionary) -> void:
		if visible and type_ == "game_state":
			visible = false)


func show_lost() -> void:
	if WSClient.last_session.is_empty():
		return
	_down_since = Time.get_ticks_msec()
	visible = true


func _process(delta: float) -> void:
	if not visible:
		return
	_clock += delta
	_spin.queue_redraw()
	var left: int = maxi(0, 30 - (Time.get_ticks_msec() - _down_since) / 1000)
	_count.text = "Dein Platz bleibt noch %d Sekunden frei. Neuer Versuch läuft." % left


func _draw_spin() -> void:
	var c: Vector2 = _spin.size * 0.5
	_spin.draw_arc(c, 19.0, 0, TAU, 32, UiTheme.INK, 11.0)
	_spin.draw_arc(c, 19.0, _clock * 5.0, _clock * 5.0 + 1.9, 16, UiTheme.EMBER, 7.0)
