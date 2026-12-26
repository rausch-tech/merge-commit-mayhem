shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled;

// Leaking memory: a pool of blue screen pixels under a coredumped body.

uniform float age = 10.0;

float h12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	vec2 cell = floor(q * 11.0);
	vec2 cc = (cell + 0.5) / 11.0;
	float r = length(cc);
	float n = h12(cell);
	float grow = clamp(age * 1.6, 0.0, 1.0);
	float edge = (0.62 + (n - 0.5) * 0.42) * grow;
	float inside = step(r, edge);
	float tick = floor(TIME * 6.0);
	float bit = step(0.5, h12(cell + tick * 0.37 * step(0.72, n)));
	vec2 f = abs(fract(q * 11.0) - 0.5);
	float gap = 1.0 - smoothstep(0.40, 0.48, max(f.x, f.y));
	vec3 c = mix(vec3(0.010, 0.05, 0.36), vec3(0.05, 0.28, 1.0), bit * 0.75);
	c = mix(c, vec3(0.8, 0.95, 1.0), step(0.955, h12(cell + tick)) * 0.9);
	ALBEDO = c;
	ALPHA = inside * mix(0.72, 0.95, gap) * mix(0.9, 1.0, bit);
}
