class_name StatusStrip
extends PanelContainer

# Top left: how far the release is, how healthy the pipeline is, incidents.

var _release: MeterBar
var _release_text: Label
var _pipeline: MeterBar
var _pipeline_text: Label
var _incidents: Label
var _fresh: bool = true


func _init() -> void:
	add_theme_stylebox_override("panel", UiTheme.glass())
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var line: HBoxContainer = UiKit.row(10)
	add_child(line)
	line.add_child(UiKit.icon("rocket", 44))
	var grid: GridContainer = GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 3)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(grid)
	_release = MeterBar.new(UiTheme.SHIP, 10, Vector2(132, 15))
	_release_text = _add_row(grid, "Release", _release)
	_pipeline = MeterBar.new(UiTheme.SKY, 10, Vector2(132, 11))
	_pipeline_text = _add_row(grid, "Pipeline", _pipeline)
	var alarms: VBoxContainer = UiKit.column(0)
	alarms.tooltip_text = "Offene Incidents bremsen das Release."
	line.add_child(alarms)
	alarms.add_child(UiKit.icon("incident", 26))
	_incidents = UiKit.label("0", UiTheme.BODY)
	_incidents.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_incidents.custom_minimum_size = Vector2(30, 0)
	alarms.add_child(_incidents)


func _add_row(grid: GridContainer, title: String, bar: MeterBar) -> Label:
	grid.add_child(UiKit.label(title, UiTheme.SMALL, UiTheme.MIST))
	grid.add_child(bar)
	var value: Label = UiKit.label("0 %", UiTheme.SMALL)
	value.custom_minimum_size = Vector2(42, 0)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	grid.add_child(value)
	return value


func apply_game_state(state: Dictionary) -> void:
	var release: int = int(state.get("releaseProgress", 0))
	var pipeline: int = int(state.get("pipelineStability", 100))
	var incidents: int = int(state.get("incidents", 0))
	_release.set_value(release, _fresh)
	_pipeline.set_value(pipeline, _fresh)
	_fresh = false
	_release_text.text = "%d %%" % release
	_pipeline_text.text = "%d %%" % pipeline
	_pipeline.fill = UiTheme.SKY if pipeline >= 40 else UiTheme.LAVA
	_pipeline_text.add_theme_color_override("font_color", UiTheme.SNOW if pipeline >= 40 else UiTheme.EMBER)
	_incidents.text = str(incidents)
	_incidents.add_theme_color_override("font_color", UiTheme.EMBER if incidents >= 50 else UiTheme.SNOW)
