shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled, cull_disabled;

#include "world_common.gdshaderinc"

// Soft smoke puffs over flooded rooms. INSTANCE_CUSTOM: xz position 0..1,
// y phase, w size.

uniform vec4 area = vec4(0.0, 0.0, 16.0, 16.0);
uniform float strength = 0.0;
uniform vec3 tint : source_color = vec3(0.5, 0.32, 0.28);
varying float alpha;

void vertex() {
	vec4 s = INSTANCE_CUSTOM;
	float life = fract(TIME * (0.10 + 0.08 * s.w) + s.y);
	vec3 p = vec3(area.x + s.x * area.z, 0.15 + life * 2.3, area.y + s.z * area.w);
	p.x += sin(life * 5.0 + s.y * 20.0) * 0.35;
	float size = (0.45 + 0.7 * s.w) * (0.5 + life * 1.1);
	alpha = smoothstep(0.0, 0.2, life) * (1.0 - smoothstep(0.4, 1.0, life)) * strength;
	alpha *= mix(0.45, 1.0, vision_at(p.xz));
	p += (INV_VIEW_MATRIX[0].xyz * VERTEX.x + INV_VIEW_MATRIX[1].xyz * VERTEX.y) * size * 2.0;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(p, 1.0);
}

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	ALBEDO = tint;
	ALPHA = pow(max(1.0 - r, 0.0), 1.5) * 0.36 * alpha;
}
