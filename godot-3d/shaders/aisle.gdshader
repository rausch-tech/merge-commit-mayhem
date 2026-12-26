shader_type spatial;
render_mode specular_schlick_ggx;

#include "world_common.gdshaderinc"
#include "occupancy.gdshaderinc"

// Perforated raised floor tiles in front of the racks. Cold aisles breathe
// blue light through the holes, hot aisles glow from below.
// UV metres from the centre, UV2 half size, COLOR.rgb tint, COLOR.a heat 0..1.

const float TILE = 0.6;
varying vec3 wp;
varying vec2 local;
varying vec2 half_size;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	local = UV;
	half_size = UV2;
}

void fragment() {
	vec2 lp = local + half_size;
	vec2 f = fract(lp / TILE);
	vec2 id = floor(lp / TILE);
	float aa = fwidth(lp.x) / TILE * 8.0 + 0.0001;
	vec2 seam = min(f, 1.0 - f) * TILE;
	float grid = 1.0 - smoothstep(0.010, 0.010 + fwidth(lp.x) * 1.5, min(seam.x, seam.y));
	vec2 cell = fract(f * 8.0) - 0.5;
	float inside = step(0.10, f.x) * step(f.x, 0.90) * step(0.10, f.y) * step(f.y, 0.90);
	float hole = 1.0 - smoothstep(0.26, 0.26 + aa, length(cell));
	hole = mix(hole, 0.24, smoothstep(0.4, 1.1, aa)) * inside;
	vec3 col = mix(vec3(0.20, 0.23, 0.27), vec3(0.22, 0.19, 0.17), COLOR.a);
	col *= 0.9 + 0.16 * hash12(id + half_size);
	col = mix(col, vec3(0.008), hole * 0.9);
	col = mix(col, vec3(0.02, 0.025, 0.03), grid);
	// Air moves out of the cold aisle and simmers in the hot one.
	float wave = 0.62 + 0.38 * sin(wp.x * 0.9 + wp.z * 1.7 - TIME * mix(1.5, 3.1, COLOR.a) + hash12(id) * 1.5);
	vec2 ed = half_size - abs(local);
	float line = 1.0 - smoothstep(0.022, 0.022 + fwidth(lp.y) * 1.4, abs(ed.y - 0.09));
	vec3 emi = COLOR.rgb * (hole * 1.15 * wave + line * 0.75 + 0.035);
	float occ = occupied_at(wp.xz);
	col *= 1.0 - 0.6 * occ;
	float vis = vision_at(wp.xz);
	ALBEDO = fog_albedo(col, vis);
	EMISSION = fog_emission(emi, vis, 0.28) * mix(1.0, 0.4, g_mood.x);
	ROUGHNESS = 0.4;
	SPECULAR = 0.4 * vis;
}
