shader_type spatial;
render_mode unshaded, shadows_disabled, depth_draw_opaque;

#include "world_common.gdshaderinc"
#include "lava_common.gdshaderinc"
#include "occupancy.gdshaderinc"

// Lava that fills a room. progress 0..1 grows from the walls to the middle.
// Much brighter than the sea outside, with the seams of the drowned floor and a
// cooled crust around walls and furniture, so it still reads as a room.
// UV in metres from the room centre, UV2 half size.

uniform float progress = 1.0;
varying vec3 wp;
varying vec2 local;
varying vec2 half_size;

void vertex() {
	local = UV;
	half_size = UV2;
	float bulge = sin(VERTEX.x * 1.7 + TIME * 1.1) * sin(VERTEX.z * 1.3 - TIME * 0.9) * 0.025;
	VERTEX.y += bulge * progress;
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float n = texture(tex_fbm, wp.xz * 0.09).r;
	float n2 = texture(tex_fbm, wp.xz * 0.31 + TIME * 0.01).r;
	vec2 ed = half_size - abs(local);
	float e = min(ed.x, ed.y);
	float reach = progress * (min(half_size.x, half_size.y) + 2.2);
	float front = reach - e - (n - 0.5) * 3.4 - (n2 - 0.5) * 0.8;
	if (front < 0.0) {
		discard;
	}
	float flow = lava_heat(wp.xz * 1.1, TIME * 2.2);
	float heat = 0.66 + flow * 0.36;
	// Charred floor slabs drift just below the surface.
	vec2 slab = wp.xz + (vec2(n, n2) - 0.5) * 0.35;
	vec2 id = floor(slab);
	vec2 g = min(fract(slab), 1.0 - fract(slab));
	float plate = step(0.60, hash12(id + 11.0)) * smoothstep(0.05, 0.13, min(g.x, g.y));
	plate *= 0.75 + 0.25 * sin(TIME * 0.8 + hash12(id) * 20.0);
	heat = mix(heat, 0.30 + flow * 0.20, plate * 0.80);
	// Crust: dark against walls and furniture, with a glowing rim.
	float occ = occupied_at(wp.xz);
	float crust = max(smoothstep(0.34, 0.80, occ), 1.0 - smoothstep(0.16, 0.42, e + (n2 - 0.5) * 0.25));
	float rim = smoothstep(0.02, 0.22, occ) * (1.0 - smoothstep(0.30, 0.55, occ));
	heat = mix(heat, 0.16, crust * 0.92) + rim * 0.30;
	heat += (1.0 - smoothstep(0.0, 0.7, front)) * 0.45;
	heat = min(heat, 1.02);
	vec3 col = lava_ramp(heat) * 0.86 + vec3(0.03, 0.005, 0.002);
	col *= 0.92 + 0.16 * g_mood.w;
	float vis = vision_at(wp.xz);
	ALBEDO = mix(col * 0.55, col, vis);
}
