shader_type spatial;
render_mode specular_schlick_ggx;

#include "world_common.gdshaderinc"
#include "occupancy.gdshaderinc"

// Procedural floor. kind: 0 carpet, 1 kitchen tiles, 2 raised server floor,
// 3 war room, 4 legacy basement, 5 parquet, 6 polished concrete, 7 pale data
// centre floor.
uniform int kind = 0;
uniform vec3 base_color : source_color = vec3(0.2, 0.24, 0.32);
uniform vec3 base2 : source_color = vec3(0.2, 0.24, 0.32);
uniform vec3 accent : source_color = vec3(0.3, 0.6, 1.0);
uniform vec4 room_rect = vec4(0.0, 0.0, 16.0, 16.0); // x, z, width, depth
uniform sampler2D tex_fbm : filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_cell : filter_linear_mipmap, repeat_enable;

varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float line_aa(float d, float w) {
	float f = fwidth(d) * 1.2;
	return 1.0 - smoothstep(w, w + f, abs(d));
}

float grid_line(vec2 p, float size, float w) {
	vec2 g = abs(fract(p / size - 0.5) - 0.5) * size;
	vec2 f = fwidth(p) * 1.2;
	vec2 l = 1.0 - smoothstep(vec2(w), vec2(w) + f, g);
	return max(l.x, l.y);
}

void fragment() {
	vec2 p = wp.xz;
	vec2 lp = p - room_rect.xy;
	vec2 c = room_rect.zw * 0.5;
	vec2 rel = lp - c;
	float n = texture(tex_fbm, p * 0.11).r;
	float n2 = texture(tex_fbm, p * 0.53 + 0.3).r;
	vec3 col = base_color;
	float rough = 0.9;
	float spec = 0.25;
	vec3 emi = vec3(0.0);

	if (kind == 0) {
		// Quarter-turned carpet tiles. A lighter island with rounded corners marks
		// the working area, the outer lane stays dark.
		vec2 q = abs(rel) - (c - vec2(1.75)) + 1.2;
		float sd = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - 1.2;
		float island = 1.0 - smoothstep(-0.02, 0.02, sd);
		col = mix(col, base2, island);
		emi += accent * (line_aa(sd - 0.12, 0.018) * 0.30 + line_aa(sd - 0.24, 0.010) * 0.14);
		vec2 id = floor(lp / 0.8);
		vec2 f = fract(lp / 0.8);
		float turn = mod(id.x + id.y, 2.0);
		float s = turn > 0.5 ? f.x : f.y;
		float stripe = 0.5 + 0.5 * sin(s * 50.0);
		float h = hash12(id + room_rect.xy);
		col *= 0.88 + 0.16 * h + 0.07 * stripe * (0.5 + turn * 0.5);
		col = mix(col, accent * 0.42, step(0.965, h) * 0.45 * (1.0 - island * 0.6));
		col *= 1.0 - 0.32 * grid_line(lp, 0.8, 0.006);
		rough = 0.96;
		spec = 0.12;
	} else if (kind == 1) {
		// Glossy checker tiles.
		vec2 id = floor(lp / 0.5);
		float ch = mod(id.x + id.y, 2.0);
		float h = hash12(id);
		col = mix(col, col * 0.5 + accent * 0.055, ch);
		col *= 0.93 + 0.1 * h;
		float g = grid_line(lp, 0.5, 0.012);
		col = mix(col, vec3(0.10, 0.10, 0.12), g * 0.85);
		rough = mix(0.22 + 0.12 * n2, 0.9, g);
		spec = 0.55;
	} else if (kind == 2) {
		// Raised floor: steel panels, some perforated with light underneath.
		vec2 id = floor(lp / 1.0);
		vec2 f = fract(lp);
		float h = hash12(id + 7.0);
		col *= 0.86 + 0.2 * h + 0.06 * (n2 - 0.5);
		float perf = step(0.74, h);
		vec2 dots = fract(f * 9.0) - 0.5;
		float inside = step(0.09, f.x) * step(f.x, 0.91) * step(0.09, f.y) * step(f.y, 0.91);
		float aa = fwidth(lp.x) * 9.0;
		float hole = (1.0 - smoothstep(0.24, 0.24 + aa, length(dots))) * perf * inside;
		float fade = 1.0 - smoothstep(0.35, 0.9, aa);
		hole = mix(perf * inside * 0.18, hole, fade);
		col = mix(col, vec3(0.01, 0.015, 0.02), hole);
		float breathe = 0.65 + 0.35 * sin(TIME * 0.8 + h * 40.0);
		emi += accent * hole * 0.55 * breathe;
		float g = grid_line(lp, 1.0, 0.014);
		col = mix(col, vec3(0.03, 0.04, 0.055), g);
		rough = 0.42 + 0.25 * n2;
		spec = 0.5;
	} else if (kind == 3) {
		// Tactical floor: grid, rings and a slow radar sweep.
		float r = length(rel);
		col *= 0.9 + 0.18 * n;
		float g1 = grid_line(rel, 1.0, 0.007);
		float g2 = grid_line(rel, 4.0, 0.016);
		float ring = 0.0;
		for (int i = 1; i <= 3; i++) {
			ring = max(ring, line_aa(r - float(i) * 1.9, 0.022));
		}
		float inring = step(r, 5.7);
		float ang = atan(rel.y, rel.x);
		float sweep = fract((ang / TAU) - TIME * 0.05);
		sweep = pow(sweep, 7.0) * inring * smoothstep(0.2, 1.4, r);
		float ticks = line_aa(r - 5.85, 0.07) * step(0.55, fract(ang * 72.0 / TAU));
		emi += accent * (g1 * 0.035 + g2 * 0.07 + ring * 0.38 + sweep * 0.17 + ticks * 0.3);
		rough = 0.38;
		spec = 0.45;
	} else if (kind == 4) {
		// Damp concrete with cracks and moss.
		float cr = texture(tex_cell, p * 0.05 + vec2(n * 0.05)).r;
		float crack = 1.0 - smoothstep(0.02, 0.055, cr);
		float moss = smoothstep(0.52, 0.7, texture(tex_fbm, p * 0.06 + 0.2).r);
		col *= 0.62 + 0.34 * n;
		col = mix(col, vec3(0.030, 0.075, 0.022), moss * 0.7);
		col = mix(col, vec3(0.012, 0.02, 0.012), crack * 0.8);
		emi += accent * crack * moss * 0.5 * (0.7 + 0.3 * sin(TIME * 1.3 + n * 12.0));
		float puddle = smoothstep(0.6, 0.68, texture(tex_fbm, p * 0.045 + 0.61).r) * 0.7;
		col = mix(col, col * 0.45, puddle);
		rough = mix(0.95, 0.3, puddle);
		spec = mix(0.2, 0.45, puddle);
	} else if (kind == 5) {
		// Herringbone parquet.
		vec2 q = mat2(vec2(0.7071, 0.7071), vec2(-0.7071, 0.7071)) * lp / 0.26;
		float k = 4.0;
		vec2 i = floor(q);
		float m = mod(i.x + i.y, 2.0 * k);
		bool horiz = mod(i.x - i.y, 2.0 * k) < k;
		vec2 id;
		float across;
		if (horiz) {
			id = vec2(floor((i.x - i.y - mod(i.x - i.y, 2.0 * k)) / (2.0 * k)), i.y);
			across = fract(q.y);
		} else {
			id = vec2(i.x, floor((i.x - i.y - mod(i.x - i.y, 2.0 * k)) / (2.0 * k)) + 57.0);
			across = fract(q.x);
		}
		float h = hash12(id);
		float grain = texture(tex_fbm, horiz ? vec2(q.x * 0.03 + h, q.y * 0.4) : vec2(q.y * 0.03 + h, q.x * 0.4)).r;
		col *= 0.68 + 0.42 * h + 0.35 * (grain - 0.5);
		float edge = min(across, 1.0 - across);
		col *= mix(0.55, 1.0, smoothstep(0.0, 0.09, edge));
		rough = 0.42 + 0.2 * grain;
		spec = 0.4;
		m = m + 0.0;
	} else if (kind == 7) {
		// Pale raised floor: laminated steel tiles with bevelled seams.
		const float T = 1.2;
		vec2 id = floor(lp / T);
		vec2 f = fract(lp / T);
		float h = hash12(id + 3.0);
		col *= 0.90 + 0.13 * h + 0.10 * (n2 - 0.5);
		col *= mix(1.0, 0.72, step(0.965, h));
		vec2 d = min(f, 1.0 - f) * T;
		float fine = fwidth(lp.x) * 1.3;
		float seam = 1.0 - smoothstep(0.006, 0.006 + fine, min(d.x, d.y));
		float light_edge = (1.0 - smoothstep(0.018, 0.018 + fine, f.y * T)) * (1.0 - seam);
		col = mix(col, vec3(0.035, 0.045, 0.055), seam * 0.72);
		col += vec3(0.05, 0.06, 0.07) * light_edge;
		// Trolley tracks and scuffs.
		col *= 1.0 - 0.10 * smoothstep(0.55, 0.75, n);
		rough = 0.26 + 0.22 * n2;
		spec = 0.55;
	} else {
		// Polished concrete with a guiding double stripe along the long axis.
		vec2 id = floor(lp / 2.0);
		col *= 0.8 + 0.3 * n + 0.06 * hash12(id);
		col *= 1.0 - 0.4 * grid_line(lp, 2.0, 0.008);
		float axis = room_rect.z > room_rect.w ? rel.y : rel.x;
		float along = room_rect.z > room_rect.w ? lp.x : lp.y;
		float st = line_aa(abs(axis) - 0.62, 0.035);
		float dash = line_aa(axis, 0.03) * step(0.5, fract(along * 0.5));
		col = mix(col, accent * 0.6, st * 0.5);
		emi += accent * (st * 0.16 + dash * 0.12);
		rough = 0.35 + 0.3 * n2;
		spec = 0.45;
	}

	// Contact shade and a thin accent inlay along the walls.
	vec2 ed = min(lp, room_rect.zw - lp);
	float e = min(ed.x, ed.y);
	col *= mix(0.42, 1.0, smoothstep(0.0, 1.1, e));
	float inlay = line_aa(e - 0.42, 0.018);
	emi += accent * inlay * 0.32;

	// Contact shade below the furniture.
	float occ = occupied_at(p);
	col *= 1.0 - 0.62 * occ;
	emi *= 1.0 - 0.7 * occ;

	float vis = vision_at(p);
	ALBEDO = fog_albedo(col, vis);
	EMISSION = fog_emission(emi, vis, 0.22);
	ROUGHNESS = mix(1.0, rough, vis);
	SPECULAR = spec * vis;
}
