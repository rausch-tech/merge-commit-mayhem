shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, cull_disabled;

#include "world_common.gdshaderinc"

// Additive radial light pools. COLOR.rgb tint, COLOR.a strength.

varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float d = length(UV - 0.5) * 2.0;
	float a = pow(max(1.0 - d, 0.0), 1.7);
	float vis = vision_at(wp.xz);
	ALBEDO = COLOR.rgb;
	ALPHA = a * COLOR.a * mix(0.3, 1.0, vis) * mix(1.0, 0.12, g_mood.x);
}
