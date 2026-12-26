// Molten surface built from two tileable noise textures.
// tex_cell: cellular distance (dark seams = cracks), tex_fbm: soft fractal noise.

uniform sampler2D tex_cell : filter_linear_mipmap, repeat_enable, hint_default_black;
uniform sampler2D tex_fbm : filter_linear_mipmap, repeat_enable, hint_default_black;

float lava_heat(vec2 p, float t) {
	vec2 flow = vec2(t * 0.012, t * 0.007);
	float warp_a = textureLod(tex_fbm, p * 0.047 + flow, 0.0).r;
	float warp_b = textureLod(tex_fbm, p * 0.053 - flow.yx + 0.4, 0.0).r;
	vec2 q = p + (vec2(warp_a, warp_b) - 0.5) * 2.2;
	float plates = texture(tex_cell, q * 0.12 + flow * 1.4).r;
	float fine = texture(tex_cell, q * 0.36 - flow * 2.0).r;
	float zone = textureLod(tex_fbm, p * 0.026 - flow * 0.8, 0.0).r;
	float hot = smoothstep(0.42, 0.78, zone);
	// Crack width breathes with the temperature of the zone.
	float seam = 1.0 - smoothstep(0.0, mix(0.10, 0.34, hot), plates);
	float seam_fine = 1.0 - smoothstep(0.0, mix(0.05, 0.20, hot), fine);
	float heat = seam * mix(0.62, 0.95, hot) + seam_fine * mix(0.16, 0.34, hot) + hot * 0.22;
	heat += (warp_b - 0.5) * 0.22;
	return clamp(heat, 0.0, 1.25);
}

// Linear colours.
vec3 lava_ramp(float h) {
	vec3 c = mix(vec3(0.010, 0.005, 0.008), vec3(0.060, 0.007, 0.004), smoothstep(0.05, 0.30, h));
	c = mix(c, vec3(0.50, 0.040, 0.004), smoothstep(0.26, 0.58, h));
	c = mix(c, vec3(1.0, 0.20, 0.015), smoothstep(0.54, 0.86, h));
	c = mix(c, vec3(1.0, 0.56, 0.13), smoothstep(0.88, 1.18, h));
	return c;
}
