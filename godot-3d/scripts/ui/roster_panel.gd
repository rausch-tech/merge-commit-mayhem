class_name RosterPanel
extends PanelContainer

# Everybody in the round with their publicly known state. Shown while Tab is
# held, or toggled by touch.

var player_id: String = ""
var mates: Array = []

var _grid: GridContainer
var _signature: String = ""
var _title: Label


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var column: VBoxContainer = UiKit.column(12)
	add_child(column)
	_title = UiKit.label("Team", UiTheme.LEAD)
	column.add_child(_title)
	_grid = GridContainer.new()
	_grid.columns = 3
	_grid.add_theme_constant_override("h_separation", 18)
	_grid.add_theme_constant_override("v_separation", 10)
	column.add_child(_grid)


func apply_roster(roster: Array) -> void:
	var signature: String = str([roster, mates])
	if signature == _signature:
		return
	_signature = signature
	UiKit.clear(_grid)
	var alive: int = 0
	for player: Dictionary in roster:
		alive += 1 if bool(player.get("isAlive", true)) else 0
		_grid.add_child(_entry(player))
	_title.text = "Noch %d von %d im Dienst" % [alive, roster.size()]


func _entry(player: Dictionary) -> Control:
	var line: HBoxContainer = UiKit.row(9)
	line.custom_minimum_size = Vector2(196, 0)
	var portrait: Portrait = Portrait.new(46)
	line.add_child(portrait)
	portrait.show_player(player)
	var text: VBoxContainer = UiKit.column(-2)
	text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(text)
	var me: bool = str(player.get("id", "")) == player_id
	var mate: bool = player.get("id", "") in mates
	var name_tone: Color = UiTheme.EMBER if me else (UiTheme.CHAOS if mate else UiTheme.SNOW)
	text.add_child(UiKit.label(str(player.get("name", "?")), 16, name_tone))
	var note: String = "Du" if me else ("Bot" if bool(player.get("isBot", false)) else "")
	var tone: Color = UiTheme.MIST
	if mate:
		note = "Chaos, wie du"
		tone = UiTheme.CHAOS
	if not bool(player.get("isAlive", true)):
		note = "Raus"
		tone = UiTheme.CHAOS
	elif not bool(player.get("isConnected", true)):
		note = "Offline"
		tone = UiTheme.EMBER
	if note != "":
		text.add_child(UiKit.label(note, UiTheme.SMALL, tone))
	return line
