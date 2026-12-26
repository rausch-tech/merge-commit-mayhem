shader_type canvas_item;

// Coloured heat creeping in from the screen edges.

uniform vec4 tint : source_color = vec4(1.0, 0.35, 0.12, 1.0);
uniform float strength : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 d = abs(UV - 0.5) * 2.0;
	float edge = pow(max(d.x, d.y), 5.0) * 0.55 + pow(length(d) * 0.72, 4.0) * 0.6;
	float lick = 0.88 + 0.12 * sin(UV.x * 24.0 + TIME * 3.0) * sin(UV.y * 17.0 - TIME * 2.3);
	COLOR = vec4(tint.rgb, clamp(edge * lick * strength, 0.0, 0.9) * tint.a);
}
