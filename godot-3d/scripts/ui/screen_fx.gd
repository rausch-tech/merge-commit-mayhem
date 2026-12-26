class_name ScreenFx
extends Control

# Full-screen feedback: flashes, heat at the edges and the big phase words.

const GLOW: Shader = preload("res://assets/ui/edge_glow.gdshader")

var _flash: ColorRect
var _glow: ColorRect
var _glow_material: ShaderMaterial
var _word: Label
var _flash_tween: Tween
var _word_tween: Tween
var _heat: float = 0.0
var _heat_target: float = 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_glow = _sheet(Color.WHITE)
	_glow_material = ShaderMaterial.new()
	_glow_material.shader = GLOW
	_glow.material = _glow_material
	_glow.visible = false
	_flash = _sheet(Color(1, 1, 1, 0))
	_word = UiKit.display("", 62)
	_word.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_word.modulate.a = 0.0
	add_child(_word)
	UiKit.pin(_word, 0.5, 0.36, Vector2.ZERO)


func _sheet(color: Color) -> ColorRect:
	var rect: ColorRect = ColorRect.new()
	rect.color = color
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(rect)
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return rect


func set_heat(strength: float, tint: Color = UiTheme.LAVA) -> void:
	_heat_target = strength
	if strength > 0.0:
		_glow_material.set_shader_parameter("tint", tint)


func _process(delta: float) -> void:
	if is_equal_approx(_heat, _heat_target):
		return
	_heat = move_toward(_heat, _heat_target, delta * 1.6)
	_glow.visible = _heat > 0.01
	_glow_material.set_shader_parameter("strength", _heat)


func flash(color: Color, peak: float, seconds: float) -> void:
	if _flash_tween != null:
		_flash_tween.kill()
	_flash.color = Color(color, peak)
	_flash_tween = create_tween()
	_flash_tween.tween_property(_flash, "color:a", 0.0, seconds)


func shout(text: String, color: Color, hold: float = 1.1) -> void:
	if _word_tween != null:
		_word_tween.kill()
	_word.text = text
	_word.add_theme_color_override("font_color", color)
	_word.reset_size()
	UiKit.pin(_word, 0.5, 0.36, Vector2.ZERO)
	_word.pivot_offset = _word.get_minimum_size() * 0.5
	_word.modulate.a = 0.0
	_word.scale = Vector2(1.5, 1.5)
	_word_tween = create_tween()
	_word_tween.set_parallel(true)
	_word_tween.tween_property(_word, "modulate:a", 1.0, 0.14)
	_word_tween.tween_property(_word, "scale", Vector2.ONE, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_word_tween.chain().tween_interval(hold)
	_word_tween.chain().tween_property(_word, "modulate:a", 0.0, 0.35)
