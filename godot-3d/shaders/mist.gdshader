shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled, cull_disabled;

#include "world_common.gdshaderinc"

// Cooling mist that creeps along the cold aisles, haze over the hot ones. One
// cloud for the whole map. INSTANCE_CUSTOM: xz position / map size, y phase,
// w size 0..0.5, plus 0.5 for hot air.

uniform vec2 map_size = vec2(48.0, 32.0);
uniform vec3 cold : source_color = vec3(0.62, 0.90, 1.0);
uniform vec3 hot : source_color = vec3(1.0, 0.45, 0.16);
varying float alpha;
varying vec3 tone;

void vertex() {
	vec4 s = INSTANCE_CUSTOM;
	float is_hot = step(0.5, s.w);
	float size = (s.w - 0.5 * is_hot) * 2.0;
	float life = fract(TIME * mix(0.055, 0.16, is_hot) + s.y);
	vec3 p = vec3(s.x * map_size.x, 0.0, s.z * map_size.y);
	p.y = mix(0.10 + life * 0.28, 0.1 + life * 1.1, is_hot);
	p.x += sin(life * 3.0 + s.y * 30.0) * 0.5;
	p.z += mix(life * 1.1, 0.0, is_hot);
	alpha = smoothstep(0.0, 0.3, life) * (1.0 - smoothstep(0.5, 1.0, life));
	alpha *= mix(0.62, 0.28, is_hot) * mix(0.25, 1.0, vision_at(p.xz)) * mix(1.0, 0.5, g_mood.x);
	tone = mix(cold, hot, max(is_hot, g_mood.y * 0.8));
	float w = (0.8 + size * 0.9) * (0.7 + life * 0.8);
	p += INV_VIEW_MATRIX[0].xyz * VERTEX.x * w * 2.2 + INV_VIEW_MATRIX[1].xyz * VERTEX.y * w * mix(0.85, 1.3, is_hot);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(p, 1.0);
}

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	ALBEDO = tone;
	ALPHA = pow(max(1.0 - r, 0.0), 1.4) * alpha;
}
