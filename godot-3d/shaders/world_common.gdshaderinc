// Shared helpers for every world shader: fog of vision, wall cutaway, mood.

global uniform vec4 g_focus; // xyz: local player position, w: vision radius (0 = unlimited)
global uniform vec4 g_vis;   // xy: mask centre (world xz), z: mask half extent, w: mask enabled
global uniform vec4 g_mood;  // x: lights out, y: meltdown, z: comms down, w: pulse 0..1
global uniform vec4 g_cut;   // x: cut reference z, y: low wall height

uniform sampler2D vis_mask : filter_linear, repeat_disable, hint_default_white;

const vec3 LUMA = vec3(0.299, 0.587, 0.114);

float mask_at(vec2 xz) {
	vec2 uv = (xz - g_vis.xy) / (2.0 * g_vis.z) + 0.5;
	vec2 e = vec2(0.0065, 0.0);
	float m = textureLod(vis_mask, uv, 0.0).r * 0.28;
	m += textureLod(vis_mask, uv + e.xy, 0.0).r * 0.18;
	m += textureLod(vis_mask, uv - e.xy, 0.0).r * 0.18;
	m += textureLod(vis_mask, uv + e.yx, 0.0).r * 0.18;
	m += textureLod(vis_mask, uv - e.yx, 0.0).r * 0.18;
	return m;
}

// 1 inside the field of view, 0 outside.
float vision_at(vec2 xz) {
	if (g_focus.w <= 0.0) {
		return 1.0;
	}
	float d = distance(xz, g_focus.xz);
	float r = g_focus.w;
	float radial = 1.0 - smoothstep(r * 0.74, r * 1.05, d);
	if (radial <= 0.0) {
		return 0.0;
	}
	return radial * mix(1.0, smoothstep(0.12, 0.88, mask_at(xz)), g_vis.w);
}

// Surface colour under fog: darker, cooler, desaturated, still readable.
vec3 fog_albedo(vec3 c, float vis) {
	float l = dot(c, LUMA);
	vec3 dim = mix(vec3(l), c, 0.55) * vec3(0.52, 0.54, 0.62) * mix(1.0, 0.85, g_mood.x);
	return mix(dim, c, vis);
}

vec3 fog_emission(vec3 e, float vis, float keep) {
	return e * mix(keep * mix(1.0, 0.6, g_mood.x), 1.0, vis);
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float bayer4(vec2 frag) {
	ivec2 p = ivec2(frag);
	int i = (p.x & 3) + (p.y & 3) * 4;
	const float m[16] = float[16](
		0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0,
		3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
	return (m[i] + 0.5) / 16.0;
}
