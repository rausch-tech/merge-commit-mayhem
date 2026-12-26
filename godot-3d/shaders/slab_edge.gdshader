shader_type spatial;
render_mode unshaded, shadows_disabled;

#include "world_common.gdshaderinc"
#include "office_light.gdshaderinc"

// Dark rock and concrete lit from below by the lava.

varying vec3 wp;
varying vec3 wn;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = NORMAL;
}

void fragment() {
	float g = 1.0 - smoothstep(-2.7, 0.05, wp.y);
	vec2 q = abs(wn.z) > 0.5 ? wp.xy : wp.zy;
	float band = step(0.94, fract(q.y * 2.0)) + step(0.985, fract(q.x * 0.5));
	float n = hash12(floor(q * 7.0));
	vec3 col = vec3(0.075, 0.07, 0.09) * (0.92 + 0.16 * n) * (1.0 - 0.45 * clamp(band, 0.0, 1.0));
	float side = 1.0 - clamp(wn.y, 0.0, 1.0) * 0.8;
	float flick = 0.9 + 0.1 * sin(TIME * 1.7 + wp.x * 0.6 + wp.z * 0.4);
	vec3 emi = vec3(1.0, 0.24, 0.04) * (g * g * 0.85 + g * 0.10) * side * flick * (0.88 + 0.14 * n);
	ALBEDO = col * office_light(normalize(wn)) + emi;
}
