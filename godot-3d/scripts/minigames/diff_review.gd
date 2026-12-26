extends MiniGameUi

# Task review_pr: find the bad lines of a pull request.
# View: lines [{id, text, marked}], totalBugs, markedBugs. Input: click {lineId}.

var _list: VBoxContainer


func _build() -> void:
	set_hint("In diesem Pull Request stecken faule Zeilen. Klick sie an. Ein Fehlgriff setzt alles zurück.")
	_list = UiKit.column(4)
	add_child(UiKit.scroll(_list))


func _show_view(view: Dictionary) -> void:
	var marked: int = int(view.get("markedBugs", 0))
	var total: int = int(view.get("totalBugs", 0))
	set_progress(marked, total, "%d von %d gefunden" % [marked, total])
	UiKit.clear(_list)
	var number: int = 41
	for line: Dictionary in view.get("lines", []):
		number += 1
		var id: String = str(line.get("id", ""))
		var hit: bool = bool(line.get("marked", false))
		var node: Button = row_button(UiTheme.EDGE, hit, func() -> void: guess("click", {"lineId": id}))
		var gutter: Label = UiKit.label(str(number), 15, UiTheme.EDGE.lightened(0.2))
		gutter.custom_minimum_size = Vector2(26, 0)
		fill_row(node, [
			gutter, UiKit.label("+", 17, UiTheme.SHIP), wrapping(str(line.get("text", ""))),
			UiKit.label("Bug" if hit else "", 15, UiTheme.SHIP),
		])
		_list.add_child(node)
