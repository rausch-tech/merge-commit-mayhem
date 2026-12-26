class_name HintGuide
extends PanelContainer

# First round only: a few steps that advance when the player has done them.
# Skippable, and remembered so nobody sees them twice.

const PREF: String = "hints_done"

var _chaos: bool = false
var _touch: bool = false
var _steps: Array[Dictionary] = []
var _index: int = 0
var _age: float = 0.0
var _text: Label
var _count: Label
var _last_position: Vector2 = Vector2(-1, -1)
var _travelled: float = 0.0


static func wanted() -> bool:
	return not bool(UserPrefs.read(PREF, false))


func _init(chaos: bool, touch: bool) -> void:
	_chaos = chaos
	_touch = touch
	add_theme_stylebox_override("panel", UiTheme.box(UiTheme.PAPER, UiTheme.INK, 3, 10, Vector2(16, 10), 4))
	_steps = _script()
	var line: HBoxContainer = UiKit.row(14)
	add_child(line)
	_count = UiKit.label("", UiTheme.SMALL, Color("8a6a3c"))
	line.add_child(_count)
	_text = UiKit.text("", UiTheme.BODY, UiTheme.PAPER_INK)
	_text.custom_minimum_size = Vector2(360, 0)
	_text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(_text)
	var skip: Button = UiKit.button("Überspringen", "QuietButton", finish)
	skip.focus_mode = Control.FOCUS_NONE
	skip.add_theme_color_override("font_color", Color("8a3b12"))
	line.add_child(skip)
	_show()


func _script() -> Array[Dictionary]:
	var move: String = "Mit dem Daumen links läufst du." if _touch else "Lauf mit W, A, S, D oder den Pfeiltasten."
	var steps: Array[Dictionary] = [{"id": "move", "text": move}]
	if _chaos:
		steps.append({"id": "task", "text": "Tarn dich: Geh an ein Gerät und tu so, als würdest du arbeiten."})
		steps.append({"id": "sabotage", "text": "Deine Sabotagen sind unten in Pink. Leuchtet eine auf, stehst du am richtigen Gerät."})
		steps.append({"id": "read", "seconds": 8.0, "text": "Steht jemand allein neben dir, schaltet Force-Reboot ihn aus. Verschwinde danach durch einen Vent%s." % ("" if _touch else ", jeder Ausgang hat seine Taste: V, B oder N")})
	else:
		steps.append({"id": "task", "text": "Links stehen deine drei Aufgaben, auf der Karte sind sie gelb. Geh hin und halte E." if not _touch else "Links stehen deine drei Aufgaben, auf der Karte sind sie gelb. Geh hin und halte den Knopf."})
		steps.append({"id": "read", "seconds": 8.0, "text": "Behalte deinen Kaffee im Blick. Ist die Tasse leer, wirst du langsam. Nachschub gibt es an der Kaffeemaschine."})
		steps.append({"id": "read", "seconds": 8.0, "text": "Liegt jemand am Boden, melde es. Im Meeting stimmt ihr ab, wer fliegt."})
	return steps


func on_position(at: Vector2) -> void:
	if _last_position.x >= 0.0:
		_travelled += minf(200.0, at.distance_to(_last_position))
	_last_position = at
	if _travelled > 260.0:
		_done("move")


func on_task_progress() -> void:
	_done("task")


func on_sabotage() -> void:
	_done("sabotage")


func _done(id: String) -> void:
	if _index < _steps.size() and str(_steps[_index]["id"]) == id and _age > 1.0:
		_next()


func _next() -> void:
	_index += 1
	if _index >= _steps.size():
		finish()
	else:
		UiKit.click()
		_show()


func _show() -> void:
	_age = 0.0
	_text.text = _steps[_index]["text"]
	_count.text = "%d von %d" % [_index + 1, _steps.size()]


func _process(delta: float) -> void:
	_age += delta
	if _index < _steps.size() and _age > float(_steps[_index].get("seconds", 45.0)):
		_next()


func finish() -> void:
	UserPrefs.write(PREF, true)
	queue_free()
