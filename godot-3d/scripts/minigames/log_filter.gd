extends MiniGameUi

# Task analyze_logs: mark every error line, ignore the noise.
# View: lines [{id, level, message, marked}], totalErrors, markedErrors.
# Input: click {lineId}.

const LEVELS: Dictionary = {
	"error": {"label": "Error", "tone": UiTheme.LAVA},
	"warn": {"label": "Warn", "tone": UiTheme.EMBER},
	"info": {"label": "Info", "tone": UiTheme.SKY},
}

var _list: VBoxContainer


func _build() -> void:
	set_hint("Markiere jede Error-Zeile. Warnungen und Infos lässt du in Ruhe, sonst geht es von vorne los.")
	_list = UiKit.column(4)
	add_child(UiKit.scroll(_list))


func _show_view(view: Dictionary) -> void:
	var marked: int = int(view.get("markedErrors", 0))
	var total: int = int(view.get("totalErrors", 0))
	set_progress(marked, total, "%d von %d Errors markiert" % [marked, total])
	UiKit.clear(_list)
	for line: Dictionary in view.get("lines", []):
		var id: String = str(line.get("id", ""))
		var hit: bool = bool(line.get("marked", false))
		var level: Dictionary = LEVELS.get(str(line.get("level", "info")), LEVELS["info"])
		var tone: Color = level["tone"]
		var node: Button = row_button(tone, hit, func() -> void: guess("click", {"lineId": id}))
		var tag: Label = UiKit.label(str(level["label"]), 16, tone)
		tag.custom_minimum_size = Vector2(48, 0)
		fill_row(node, [tag, wrapping(str(line.get("message", ""))), UiKit.label("Markiert" if hit else "", 15, UiTheme.SHIP)])
		_list.add_child(node)
