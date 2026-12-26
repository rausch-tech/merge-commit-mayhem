shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled, cull_disabled;

#include "world_common.gdshaderinc"

// Escape route in front of the doors of a flooded room: chevrons that run
// towards the exit. UV metres from the centre, UV2 half size, +y is the exit.

uniform vec3 tint : source_color = vec3(0.45, 1.0, 0.82);
uniform float strength = 1.0;
varying vec2 local;
varying vec2 half_size;

void vertex() {
	local = UV;
	half_size = UV2;
}

void fragment() {
	float x = abs(local.x) / half_size.x;
	float y = (local.y + half_size.y) / (2.0 * half_size.y);
	float k = fract((local.y + abs(local.x) * 0.55) * 1.9 - TIME * 1.3);
	float aa = fwidth(local.y) * 2.6;
	float chevron = smoothstep(0.0, aa, k) * (1.0 - smoothstep(0.42, 0.42 + aa, k)) * step(x, 0.62);
	float rail = smoothstep(0.90, 0.93, x) * step(x, 0.985);
	float a = max(chevron * 0.95, rail) * smoothstep(0.0, 0.45, y);
	float back = 0.62 * smoothstep(0.0, 0.5, y) * (1.0 - smoothstep(0.94, 1.0, x));
	ALBEDO = mix(vec3(0.004, 0.03, 0.028), tint, a / max(a + 0.001, 0.2));
	ALPHA = max(a, back) * strength * COLOR.a;
}
