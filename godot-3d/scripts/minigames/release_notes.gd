extends MiniGameUi

# Task write_release_notes: put every commit into the right section.
# View: commits [{id, message, assigned}], categories, totalCommits,
# assignedCount. Input: cycle {commitId}, submit {}.

const CATEGORIES: Dictionary = {
	"feature": {"label": "Feature", "tone": UiTheme.SHIP},
	"bugfix": {"label": "Bugfix", "tone": UiTheme.SKY},
	"breaking": {"label": "Breaking", "tone": UiTheme.LAVA},
	"noprod": {"label": "Verschweigen", "tone": UiTheme.GHOST},
}

var _list: VBoxContainer
var _submit: Button


func _build() -> void:
	set_hint("Klick jeden Commit durch, bis er richtig einsortiert ist: Feature, Bugfix, Breaking oder Verschweigen.")
	_list = UiKit.column(5)
	add_child(UiKit.scroll(_list))
	_submit = UiKit.button("Release Notes veröffentlichen", "PrimaryButton", func() -> void: guess("submit"))
	add_child(_submit)


func _show_view(view: Dictionary) -> void:
	var assigned: int = int(view.get("assignedCount", 0))
	var total: int = int(view.get("totalCommits", 0))
	set_progress(assigned, total, "%d von %d einsortiert" % [assigned, total])
	_submit.disabled = total == 0 or assigned < total
	UiKit.clear(_list)
	for commit: Dictionary in view.get("commits", []):
		_list.add_child(_commit(commit))


func _commit(commit: Dictionary) -> Button:
	var id: String = str(commit.get("id", ""))
	var raw: Variant = commit.get("assigned", null)
	var category: Dictionary = CATEGORIES.get(str(raw), {"label": "Einsortieren", "tone": UiTheme.EDGE})
	var tone: Color = category["tone"]
	var node: Button = row_button(tone, false, func() -> void: send("cycle", {"commitId": id}))
	var chip: PanelContainer = UiKit.panel(UiTheme.box(tone, UiTheme.INK, 2, 6, Vector2(10, 3)))
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.custom_minimum_size = Vector2(124, 0)
	var caption: Label = UiKit.label(str(category["label"]), 15, UiTheme.INK if raw != null and str(raw) != "" else UiTheme.SNOW)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	chip.add_child(caption)
	fill_row(node, [wrapping(str(commit.get("message", ""))), chip])
	return node
