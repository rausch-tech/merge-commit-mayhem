shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, cull_disabled;

#include "world_common.gdshaderinc"

// Endless embers around the camera focus. Positions wrap inside a box, so a
// fixed number of quads covers any map. INSTANCE_CUSTOM holds the seed.

uniform vec3 box = vec3(30.0, 9.0, 24.0);
uniform vec4 slab_rect = vec4(0.0, 0.0, 48.0, 32.0);
varying float glow;
varying float hue;

void vertex() {
	vec4 s = INSTANCE_CUSTOM;
	float speed = 0.35 + s.w * 0.7;
	vec3 p = s.xyz * box;
	p.y += TIME * speed;
	p.x += sin(TIME * 0.6 + s.w * 40.0) * 0.7;
	p.z += cos(TIME * 0.5 + s.x * 40.0) * 0.5 - TIME * 0.12;
	vec3 origin = vec3(g_focus.x, 0.0, g_focus.z) - vec3(box.x * 0.5, 3.0, box.z * 0.55);
	p = origin + mod(p - vec3(origin.x, 0.0, origin.z), box);
	float life = (p.y - origin.y) / box.y;
	vec2 q = abs(p.xz - slab_rect.xy - slab_rect.zw * 0.5) - slab_rect.zw * 0.5;
	float outside = smoothstep(-0.4, 0.6, max(q.x, q.y));
	// Indoors only a few sparks survive, below the floor none.
	float keep = mix(step(0.80, s.w) * 0.45 * step(0.05, p.y), 1.0, outside);
	keep *= 1.0 + g_mood.y * 1.4;
	glow = keep * smoothstep(0.0, 0.1, life) * (1.0 - smoothstep(0.45, 1.0, life));
	glow *= 0.55 + 0.45 * sin(TIME * (5.0 + s.x * 9.0) + s.z * 60.0);
	hue = s.x;
	float size = (0.016 + 0.030 * s.y) * step(0.01, glow);
	vec3 right = INV_VIEW_MATRIX[0].xyz;
	vec3 up = INV_VIEW_MATRIX[1].xyz;
	p += (right * VERTEX.x + up * VERTEX.y) * size * 2.0;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(p, 1.0);
}

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	ALBEDO = mix(vec3(1.0, 0.20, 0.02), vec3(1.0, 0.55, 0.12), hue);
	ALPHA = clamp(pow(max(1.0 - r, 0.0), 1.2) * 1.8, 0.0, 1.0) * glow;
}
