shader_type spatial;
render_mode unshaded, shadows_disabled;

#include "world_common.gdshaderinc"
#include "lava_common.gdshaderinc"

// The sea below the office. Brighter near the slab, fading into darkness.

uniform vec4 slab_rect = vec4(0.0, 0.0, 48.0, 32.0); // x, z, width, depth
varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float heat = lava_heat(wp.xz, TIME) + 0.10 * g_mood.y;
	vec2 c = slab_rect.xy + slab_rect.zw * 0.5;
	vec2 q = abs(wp.xz - c) - slab_rect.zw * 0.5;
	float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0);
	float far = smoothstep(4.0, 26.0, d);
	float under = 1.0 - smoothstep(-1.6, 0.6, d);
	vec3 col = lava_ramp(heat);
	col *= mix(0.95, 0.30, far);
	col += vec3(0.055, 0.007, 0.003) * (1.0 - far);
	col *= 1.0 - under * 0.45;
	col = mix(col, vec3(0.010, 0.003, 0.006), far * 0.75);
	ALBEDO = col * 0.86 * mix(1.0, 0.75, g_mood.x);
}
