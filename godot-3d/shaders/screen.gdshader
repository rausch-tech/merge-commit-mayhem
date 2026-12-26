shader_type spatial;
render_mode unshaded, shadows_disabled;

#include "world_common.gdshaderinc"

// Emissive displays. UV 0..1 over the panel, UV2.x width/height ratio,
// COLOR.rgb tint, COLOR.a content id / 10:
// 0 code editor, 1 dashboard graph, 2 rack LEDs, 3 green terminal,
// 4 slide with bars, 5 map radar, 6 solid status bar, 7 fleet health map,
// 8 temperature bars.
// UV2.y > 0: wall mounted, sinks with the wall (value = cut line z).

uniform float gain = 1.35;
varying vec3 wp;
varying float seed;
varying float ratio;

void vertex() {
	if (UV2.y > 0.0) {
		float cut = smoothstep(-0.95, -0.12, UV2.y - g_cut.x);
		VERTEX.y = mix(VERTEX.y, min(VERTEX.y * 0.15, g_cut.y - 0.06), cut);
	}
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	seed = fract(sin(dot(floor(wp.xz * 2.0 - NORMAL.xz * 0.2), vec2(12.99, 78.23))) * 437.5);
	ratio = max(UV2.x, 0.05);
}

vec3 code_view(vec2 uv, vec3 tint, float s) {
	float rows = 8.0;
	float scroll = floor(TIME * (0.6 + s) + s * 90.0);
	float r = floor(uv.y * rows) + scroll;
	float x = uv.x * 26.0 * ratio;
	float indent = floor(hash12(vec2(r, s * 7.0)) * 4.0) * 1.6 + 1.0;
	float len = 4.0 + hash12(vec2(r, 3.0 + s)) * 15.0 * ratio;
	float word = step(0.22, hash12(vec2(floor(x * 0.55), r)));
	float ln = step(indent, x) * step(x, indent + len) * word;
	float yy = fract(uv.y * rows);
	ln *= smoothstep(0.18, 0.3, yy) * (1.0 - smoothstep(0.62, 0.74, yy));
	float hue = hash12(vec2(floor(x * 0.28), r * 1.7));
	vec3 c = hue < 0.5 ? tint : (hue < 0.75 ? vec3(1.0, 0.62, 0.25) : vec3(0.75, 0.55, 1.0));
	return c * ln + tint * 0.17;
}

vec3 graph_view(vec2 uv, vec3 tint, float s) {
	vec3 c = tint * 0.13;
	float x = uv.x * 6.0 * ratio + TIME * 0.35 + s * 30.0;
	float y = 0.45 + 0.2 * sin(x * 1.3) + 0.12 * sin(x * 3.1 + s) + 0.05 * sin(x * 7.7);
	float d = (1.0 - uv.y) - y;
	c += tint * (1.0 - smoothstep(0.03, 0.08, abs(d)));
	c += tint * 0.22 * step(d, 0.0) * (1.0 - uv.y);
	vec2 g = abs(fract(uv * vec2(8.0 * ratio, 5.0)) - 0.5);
	c += tint * 0.10 * step(0.46, max(g.x, g.y));
	return c;
}

// Rack front: eleven servers with drive bays, vents and busy lights.
vec3 led_view(vec2 uv, vec3 tint, float s) {
	const float UNITS = 11.0;
	float u = floor(uv.y * UNITS);
	float y = fract(uv.y * UNITS);
	float kind = hash12(vec2(u, s * 57.0));
	float face = smoothstep(0.04, 0.10, y) * (1.0 - smoothstep(0.90, 0.96, y)) * step(0.03, uv.x) * step(uv.x, 0.97);
	vec3 c = vec3(0.020, 0.025, 0.034) * face;
	if (kind > 0.90) {
		return c * 0.4;               // empty slot
	}
	// Honeycomb vents on the right, drive bays on the left.
	vec2 mesh_ = fract(vec2(uv.x * 26.0 + 0.5 * floor(y * 5.0), y * 5.0)) - 0.5;
	c += vec3(0.030, 0.036, 0.048) * step(0.30, length(mesh_)) * step(0.60, uv.x) * step(uv.x, 0.88) * face;
	float bays = kind < 0.45 ? 8.0 : 4.0;
	float bx = (uv.x - 0.07) / 0.50 * bays;
	if (bx > 0.0 && bx < bays) {
		float i = floor(bx);
		float fx = fract(bx);
		float bay = step(0.10, fx) * step(fx, 0.90) * step(0.18, y) * step(y, 0.84);
		c += vec3(0.034, 0.042, 0.056) * bay;
		float h = hash12(vec2(i + u * 9.0, s * 31.0));
		float rate = 1.5 + 9.0 * hash12(vec2(u, i + s));
		float on = step(0.42, hash12(vec2(floor(TIME * rate + h * 20.0), h * 77.0)));
		float led = (1.0 - smoothstep(0.16, 0.30, abs(fx - 0.5))) * (1.0 - smoothstep(0.12, 0.22, abs(y - 0.40)));
		vec3 lc = h > 0.965 ? vec3(1.0, 0.16, 0.06) : (h > 0.88 ? vec3(1.0, 0.62, 0.10) : mix(tint, vec3(0.2, 1.0, 0.45), step(0.5, kind)));
		c += lc * led * mix(0.12, 1.5, on) * step(0.18, h);
	}
	// Power light per server, breathing slowly.
	float pw = (1.0 - smoothstep(0.012, 0.024, abs(uv.x - 0.925))) * step(0.25, y) * step(y, 0.75);
	c += tint * pw * (1.1 + 0.5 * sin(TIME * 1.6 + u * 0.7 + s * 30.0));
	return c;
}

// Health map of a server fleet: most tiles are fine, some are not.
vec3 fleet_view(vec2 uv, vec3 tint, float s) {
	vec2 cells = vec2(floor(9.0 * ratio), 9.0);
	vec2 q = (uv - vec2(0.03, 0.05)) / vec2(0.94, 0.90);
	if (q.x < 0.0 || q.y < 0.0 || q.x > 1.0 || q.y > 1.0) {
		return tint * 0.05;
	}
	vec2 id = floor(q * cells);
	vec2 f = fract(q * cells);
	float body = step(0.12, f.x) * step(f.x, 0.88) * step(0.14, f.y) * step(f.y, 0.86);
	float h = hash12(id + vec2(floor(TIME * 0.35 + hash12(id) * 7.0), s * 40.0));
	vec3 c = tint * (0.16 + 0.34 * hash12(id * 3.1 + s));
	c = mix(c, vec3(1.0, 0.62, 0.12) * 0.85, step(0.90, h));
	c = mix(c, vec3(1.0, 0.16, 0.06) * (0.7 + 0.5 * step(0.5, fract(TIME * 1.7))), step(0.972, h));
	return c * body + tint * 0.05;
}

// Temperature bars that never look quite right.
vec3 thermo_view(vec2 uv, vec3 tint, float s) {
	float n = floor(6.0 * max(ratio, 0.8));
	float i = floor(uv.x * n);
	float fx = fract(uv.x * n);
	float level = 0.38 + 0.30 * hash12(vec2(i, s * 9.0)) + 0.12 * sin(TIME * 0.7 + i * 1.9 + s * 20.0);
	float y = 1.0 - uv.y;
	float bar = step(0.2, fx) * step(fx, 0.8) * step(0.1, y) * step(y, 0.92);
	vec3 heat = mix(vec3(0.15, 0.75, 1.0), vec3(1.0, 0.30, 0.06), smoothstep(0.25, 0.75, y));
	return vec3(0.02, 0.025, 0.035) + bar * mix(tint * 0.10, heat, step(y, level) * step(0.25, fract(y * 14.0)));
}

vec3 slide_view(vec2 uv, vec3 tint, float s) {
	vec3 c = tint * 0.10;
	float page = floor(TIME * 0.12 + s * 5.0);
	c += tint * 0.85 * step(0.10, uv.y) * step(uv.y, 0.17) * step(0.06, uv.x) * step(uv.x, 0.3 + 0.3 * hash12(vec2(page, 1.0)));
	if (uv.x > 0.52) {
		float b = floor((uv.x - 0.54) * 14.0);
		float h = 0.12 + 0.48 * hash12(vec2(b, page));
		float fx = fract((uv.x - 0.54) * 14.0);
		vec3 bc = b > 3.5 ? vec3(1.0, 0.38, 0.12) : tint;
		c += bc * step(0.18, fx) * step(1.0 - uv.y, 0.12 + h) * step(0.12, 1.0 - uv.y) * step(uv.x, 0.96);
	} else {
		float r = floor(uv.y * 10.0);
		float fy = fract(uv.y * 10.0);
		float len = 0.16 + 0.24 * hash12(vec2(r, page + 4.0));
		c += tint * 0.5 * step(2.5, r) * step(r, 8.0) * step(0.4, fy) * step(fy, 0.68) * step(0.06, uv.x) * step(uv.x, 0.06 + len);
	}
	return c;
}

vec3 radar_view(vec2 uv, vec3 tint) {
	vec2 q = (uv - 0.5) * vec2(ratio, 1.0) * 2.2;
	float r = length(q);
	float ring = 1.0 - smoothstep(0.015, 0.05, abs(fract(r * 3.0) - 0.5) / 3.0);
	float a = fract(atan(q.y, q.x) / TAU - TIME * 0.15);
	vec3 c = tint * (0.06 + 0.35 * ring * step(r, 1.0) + 0.7 * pow(a, 6.0) * step(r, 1.0));
	vec2 g = abs(fract(uv * vec2(6.0 * ratio, 6.0)) - 0.5);
	return c + tint * 0.08 * step(0.47, max(g.x, g.y));
}

void fragment() {
	int mode = int(COLOR.a * 10.0 + 0.5);
	vec3 tint = COLOR.rgb;
	vec3 c;
	if (mode == 0) {
		c = code_view(UV, tint, seed);
	} else if (mode == 1) {
		c = graph_view(UV, tint, seed);
	} else if (mode == 2) {
		c = led_view(UV, tint, seed);
	} else if (mode == 3) {
		c = code_view(UV, vec3(0.25, 1.0, 0.45), seed) * vec3(0.4, 1.0, 0.5);
	} else if (mode == 4) {
		c = slide_view(UV, tint, seed);
	} else if (mode == 5) {
		c = radar_view(UV, tint);
	} else if (mode == 7) {
		c = fleet_view(UV, tint, seed);
	} else if (mode == 8) {
		c = thermo_view(UV, tint, seed);
	} else {
		c = tint * (0.75 + 0.25 * sin(TIME * 2.0 + seed * 20.0));
	}
	// Comms down: tearing and static on every display except rack LEDs.
	if (g_mood.z > 0.0 && mode != 2) {
		float tick = floor(TIME * 14.0);
		float grain = hash12(floor(UV * vec2(46.0 * ratio, 34.0)) + tick * 3.1);
		float roll = step(0.86, fract(UV.y * 1.3 - TIME * 0.9 + seed));
		vec3 st = vec3(0.75, 0.85, 1.0) * (grain * 0.55 + roll * 0.3);
		float cutout = step(0.3, hash12(vec2(floor(TIME * 5.0), seed * 91.0)));
		c = mix(c, st * mix(0.12, 1.0, cutout), g_mood.z);
	}
	// Meltdown: alarm tint wanders over all screens.
	c = mix(c, vec3(1.0, 0.22, 0.06) * (0.25 + dot(c, LUMA)), g_mood.y * 0.65 * g_mood.w);
	c *= mix(1.0, 0.25, g_mood.x);
	float vis = vision_at(wp.xz + (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 0.0)).xz);
	ALBEDO = fog_emission(c * gain, vis, 0.35);
}
