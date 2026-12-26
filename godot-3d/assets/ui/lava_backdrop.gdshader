shader_type canvas_item;

// Menu backdrop: release night above a lava sea. Cheap enough for WebGL:
// value noise with three octaves, evaluated only below the horizon.

uniform float horizon : hint_range(0.0, 1.0) = 0.66;
uniform float heat : hint_range(0.0, 2.0) = 1.0;
uniform vec2 rect_size = vec2(1280.0, 720.0);

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	return noise(p) * 0.55 + noise(p * 2.1 + 7.3) * 0.3 + noise(p * 4.3 + 3.1) * 0.15;
}

void fragment() {
	vec2 uv = UV;
	float aspect = rect_size.x / max(rect_size.y, 1.0);
	float wave = sin(uv.x * 9.0 + TIME * 0.5) * 0.004 + sin(uv.x * 23.0 - TIME * 0.8) * 0.002;
	float line = horizon + wave;
	vec3 col;
	if (uv.y < line) {
		float t = uv.y / line;
		col = mix(vec3(0.055, 0.035, 0.15), vec3(0.22, 0.08, 0.27), smoothstep(0.0, 0.75, t));
		col = mix(col, vec3(0.86, 0.25, 0.14), pow(t, 5.0) * 0.75 * heat);
		vec2 grid = vec2(uv.x * aspect, uv.y) * 34.0;
		float star = step(0.985, hash(floor(grid))) * smoothstep(0.16, 0.0, length(fract(grid) - 0.5));
		col += star * (1.0 - t) * (0.6 + 0.4 * sin(TIME * 1.5 + hash(floor(grid)) * 40.0));
		float smoke = fbm(vec2(uv.x * aspect * 2.2 - TIME * 0.02, uv.y * 4.0 + TIME * 0.015));
		col = mix(col, vec3(0.1, 0.05, 0.17), smoothstep(0.5, 0.85, smoke) * 0.55 * t);
	} else {
		float depth = (uv.y - line) / (1.0 - line);
		float persp = 1.0 / (depth * 1.6 + 0.12);
		vec2 p = vec2((uv.x - 0.5) * aspect * persp * 1.6, persp * 2.4);
		float drift = TIME * 0.07;
		float warp = fbm(p * 0.8 + vec2(drift, -drift));
		float crust = fbm(p * 1.3 + warp * 1.7 + vec2(-drift * 0.6, drift));
		float vein = 1.0 - smoothstep(0.0, 0.13, abs(crust - 0.5));
		vec3 rock = mix(vec3(0.17, 0.045, 0.09), vec3(0.35, 0.07, 0.06), crust);
		vec3 glow = mix(vec3(0.95, 0.24, 0.05), vec3(1.0, 0.8, 0.28), vein * vein);
		col = mix(rock, glow, clamp(vein * 1.05 + smoothstep(0.6, 0.72, crust) * 0.9, 0.0, 1.0) * heat);
		col = mix(vec3(0.98, 0.4, 0.13), col, smoothstep(0.0, 0.2, depth));
		col *= mix(1.0, 0.62, smoothstep(0.35, 1.0, depth));
	}
	COLOR = vec4(col, 1.0);
}
