shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled, cull_disabled;

#include "world_common.gdshaderinc"

// All flat ring markers. style: 0 player disc, 1 local player, 2 task marker,
// 3 alarm panel, 4 progress ring, 5 contact shadow.

uniform vec3 tint : source_color = vec3(1.0);
uniform int style = 0;
uniform float progress = 0.0;
uniform float strength = 1.0;
uniform float use_vision = 0.0;
varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float band(float r, float c, float w, float aa) {
	return 1.0 - smoothstep(w, w + aa, abs(r - c));
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float r = length(q);
	float aa = fwidth(r) * 1.3;
	float ang = atan(q.x, -q.y) / TAU + 0.5;
	float a = 0.0;
	vec3 c = tint;
	if (style == 0) {
		a = band(r, 0.62, 0.075, aa) * 0.95 + (1.0 - smoothstep(0.0, 0.62, r)) * 0.42;
		float sh = 1.0 - smoothstep(0.2, 0.98, r);
		c = mix(vec3(0.0), tint * 1.1, clamp(a, 0.0, 1.0));
		a = max(a, sh * 0.55);
	} else if (style == 1) {
		float pulse = 0.5 + 0.5 * sin(TIME * 3.2);
		float seg = smoothstep(0.42, 0.47, abs(fract(ang * 4.0 + TIME * 0.12) - 0.5) * 2.0);
		a = band(r, 0.80 + 0.02 * pulse, 0.035, aa) * seg;
		a += band(r, 0.60, 0.05, aa) + (1.0 - smoothstep(0.0, 0.6, r)) * 0.30;
		a = max(a, (1.0 - smoothstep(0.5, 1.0, r)) * 0.22);
		c = mix(tint, vec3(1.0), 0.35 * step(0.7, r));
	} else if (style == 2) {
		float wave = fract(TIME * 0.45);
		a = band(r, 0.52, 0.03, aa) + (1.0 - smoothstep(0.0, 0.52, r)) * 0.16;
		a += band(r, 0.52 + wave * 0.45, 0.02, aa) * (1.0 - wave) * 0.8;
	} else if (style == 3) {
		float blink = 0.5 + 0.5 * sin(TIME * 9.0);
		float seg = step(0.5, fract(ang * 12.0 + TIME * 0.5));
		a = band(r, 0.84, 0.075, aa) * seg + band(r, 0.66, 0.02, aa);
		a += (1.0 - smoothstep(0.0, 0.95, r)) * 0.38 * blink;
	} else if (style == 4) {
		float bar = band(r, 0.82, 0.075, aa);
		a = bar * mix(0.22, 1.0, step(ang, progress));
	} else {
		a = pow(max(1.0 - r, 0.0), 1.4) * 0.75;
		c = vec3(0.0);
	}
	float vis = mix(1.0, vision_at(wp.xz), use_vision);
	ALBEDO = c;
	ALPHA = clamp(a, 0.0, 1.0) * strength * mix(0.45, 1.0, vis);
}
