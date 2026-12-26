extends CanvasLayer

# Frame around the running mini-game. world.gd creates it on
# mini_game_started, feeds it views and frees it on completion. The games
# themselves live in scripts/minigames/ and extend MiniGameUi.

signal input_sent(action: String, params: Dictionary)
signal aborted

const MINI_GAME_SCRIPTS: Dictionary = {
	"sprint_trim": preload("res://scripts/minigames/sprint_trim.gd"),
	"log_filter": preload("res://scripts/minigames/log_filter.gd"),
	"diff_review": preload("res://scripts/minigames/diff_review.gd"),
	"test_suite_repair": preload("res://scripts/minigames/test_suite_repair.gd"),
	"release_notes": preload("res://scripts/minigames/release_notes.gd"),
	"coffee_pour": preload("res://scripts/minigames/coffee_pour.gd"),
	"cable_pairing": preload("res://scripts/minigames/cable_pairing.gd"),
	"stability_balance": preload("res://scripts/minigames/stability_balance.gd"),
}
const CARD_SIZE: Vector2 = Vector2(720, 540)

var _root: Control
var _card: PanelContainer
var _slot: VBoxContainer
var _title: Label
var _icon: TextureRect
var _game: MiniGameUi


func _ready() -> void:
	layer = 60
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.theme = UiTheme.get_theme()
	add_child(_root)
	_root.add_child(UiKit.shade(0.55))
	_card = UiKit.panel()
	_root.add_child(_card)
	var column: VBoxContainer = UiKit.column(10)
	_card.add_child(column)
	var head: HBoxContainer = UiKit.row(12)
	column.add_child(head)
	_icon = UiKit.icon("task_review_pr", 46)
	head.add_child(_icon)
	_title = UiKit.display("", 30)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head.add_child(_title)
	var leave: Button = UiKit.button("Abbrechen", "QuietButton", func() -> void: aborted.emit())
	leave.focus_mode = Control.FOCUS_NONE
	leave.tooltip_text = "Esc"
	head.add_child(leave)
	_slot = UiKit.column(0)
	_slot.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_slot)
	_root.resized.connect(_layout)
	_layout()
	_card.pivot_offset = _card.size * 0.5
	_card.scale = Vector2(0.92, 0.92)
	create_tween().tween_property(_card, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _layout() -> void:
	var room: Vector2 = _root.size - Vector2(24, 20)
	_card.size = Vector2(minf(CARD_SIZE.x, room.x), minf(CARD_SIZE.y, room.y))
	_card.position = ((_root.size - _card.size) * 0.5).floor()


func setup(task_id: String, mini_game_id: String, title: String, view: Dictionary) -> void:
	_title.text = title if title != "" else mini_game_id
	_icon.texture = UiKit.icon_texture("task_" + task_id)
	UiKit.clear(_slot)
	_game = null
	if not MINI_GAME_SCRIPTS.has(mini_game_id):
		_slot.add_child(UiKit.text("Diese Aufgabe kennt dein Client noch nicht. Lade die Seite neu.", 18))
		return
	_game = (MINI_GAME_SCRIPTS[mini_game_id] as GDScript).new() as MiniGameUi
	_game.set_input_callback(func(action: String, params: Dictionary) -> void: input_sent.emit(action, params))
	_slot.add_child(_game)
	_game.apply_view(view)


func apply_view(view: Dictionary) -> void:
	if _game != null:
		_game.apply_view(view)


# world.gd frees this modal right after the call, so the stamp stands alone.
func on_complete(success: bool, reason: String) -> void:
	if _game != null:
		_game.on_complete(success, reason)
	if success:
		get_tree().root.add_child(DoneStamp.new(_title.text))


func _input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if key != null and key.pressed and not key.echo and key.keycode == KEY_ESCAPE:
		aborted.emit()
		get_viewport().set_input_as_handled()
