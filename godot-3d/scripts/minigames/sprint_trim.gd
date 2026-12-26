extends MiniGameUi

# Task reduce_scope: throw tickets out until the sprint fits the budget.
# View: tickets [{id, title, points, priority, removed}], budget,
# remainingPoints. Input: toggle {ticketId}.

var _load_bar: Control
var _list: VBoxContainer
var _points: int = 0
var _budget: int = 1
var _most: int = 1
var _touched_boss: bool = false


func _build() -> void:
	set_hint("Der Sprint ist zu voll. Wirf Tickets raus, bis er ins Budget passt. Was der Chef will, bleibt drin.")
	_load_bar = Control.new()
	_load_bar.custom_minimum_size = Vector2(0, 26)
	_load_bar.draw.connect(_draw_load)
	add_child(_load_bar)
	_list = UiKit.column(5)
	add_child(UiKit.scroll(_list))


func _show_view(view: Dictionary) -> void:
	_points = int(view.get("remainingPoints", 0))
	_budget = maxi(1, int(view.get("budget", 1)))
	_most = maxi(_most, maxi(_points, _budget))
	var over: int = _points - _budget
	if over > 0:
		set_status("Noch %d Punkte zu viel" % over, UiTheme.EMBER)
	else:
		set_status("Passt ins Budget", UiTheme.SHIP)
	_load_bar.queue_redraw()
	UiKit.clear(_list)
	for ticket: Dictionary in view.get("tickets", []):
		_list.add_child(_ticket(ticket))
	if _touched_boss:
		_touched_boss = false
		set_status("Chefsache bleibt drin. Alles zurück auf Anfang.", UiTheme.LAVA)
		shake()


func _ticket(ticket: Dictionary) -> Button:
	var id: String = str(ticket.get("id", ""))
	var fixed: bool = bool(ticket.get("priority", false))
	var out: bool = bool(ticket.get("removed", false))
	var node: Button = row_button(UiTheme.LAVA if fixed else UiTheme.SKY, false, func() -> void:
		_touched_boss = fixed
		send("toggle", {"ticketId": id}))
	var points: Label = UiKit.display(str(int(ticket.get("points", 0))), 24, UiTheme.EMBER)
	points.custom_minimum_size = Vector2(34, 0)
	var note: String = "Chefsache" if fixed else ("Raus" if out else "Im Sprint")
	var tone: Color = UiTheme.LAVA if fixed else (UiTheme.MIST if out else UiTheme.SKY)
	fill_row(node, [points, wrapping(str(ticket.get("title", "?"))), UiKit.label(note, 15, tone)])
	if out:
		node.modulate.a = 0.5
	return node


func _draw_load() -> void:
	var area: Vector2 = _load_bar.size
	_load_bar.draw_rect(Rect2(Vector2.ZERO, area), UiTheme.INK)
	var fits: bool = _points <= _budget
	var width: float = (area.x - 6.0) * float(_points) / float(_most)
	_load_bar.draw_rect(Rect2(3, 3, width, area.y - 6.0), UiTheme.SHIP if fits else UiTheme.LAVA)
	var mark: float = 3.0 + (area.x - 6.0) * float(_budget) / float(_most)
	_load_bar.draw_rect(Rect2(mark - 2.0, 0, 4, area.y), UiTheme.SNOW)
	_load_bar.draw_string(
		UiTheme.FONT_BOLD, Vector2(12, area.y * 0.5 + 6.0), "%d Punkte, Budget %d" % [_points, _budget],
		HORIZONTAL_ALIGNMENT_LEFT, -1, 16, UiTheme.INK if width > 190.0 else UiTheme.SNOW
	)
