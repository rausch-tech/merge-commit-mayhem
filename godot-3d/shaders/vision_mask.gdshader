shader_type canvas_item;
render_mode unshaded, blend_disabled;

// Casts one shadow quad per wall segment away from the viewer. UV.x = 1 marks
// the vertices that get pushed out to infinity.

uniform vec2 viewer = vec2(0.0);

void vertex() {
	if (UV.x > 0.5) {
		VERTEX = viewer + (VERTEX - viewer) * 400.0;
	}
}

void fragment() {
	COLOR = vec4(0.0, 0.0, 0.0, 1.0);
}
