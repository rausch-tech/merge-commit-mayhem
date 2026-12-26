shader_type spatial;
render_mode unshaded, shadows_disabled;

#include "world_common.gdshaderinc"
#include "office_light.gdshaderinc"

// Floating task marker body.

uniform vec3 tint : source_color = vec3(1.0);
uniform float glow = 1.0;

varying vec3 wn;

void vertex() {
	float a = TIME * 1.6;
	float c = cos(a);
	float s = sin(a);
	VERTEX.xz = mat2(vec2(c, s), vec2(-s, c)) * VERTEX.xz;
	NORMAL.xz = mat2(vec2(c, s), vec2(-s, c)) * NORMAL.xz;
	wn = mat3(MODEL_MATRIX) * NORMAL;
	VERTEX.y += sin(TIME * 2.2) * 0.05;
}

void fragment() {
	float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	vec3 own = (tint * (0.45 + 0.5 * pow(1.0 - ndv, 1.5)) + vec3(0.35) * pow(ndv, 8.0)) * glow;
	// The constant stands for the lamps of the room.
	ALBEDO = own + tint * 0.5 * (office_light(normalize(wn)) + vec3(0.22) * (1.0 - g_mood.x));
}
