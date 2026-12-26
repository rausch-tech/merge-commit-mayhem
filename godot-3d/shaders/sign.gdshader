shader_type spatial;
render_mode unshaded, shadows_disabled, cull_disabled;

#include "world_common.gdshaderinc"

// Neon lettering on walls and light inlays on the floor, one mesh per room.
// COLOR.rgb tint, UV.x gain, UV.y neon 0..1, UV2.x cut line z (0 = never cut).

varying vec3 wp;
varying flat vec2 look;
varying flat float cut_z;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	look = UV;
	cut_z = UV2.x;
	if (cut_z != 0.0) {
		VERTEX.y -= smoothstep(-0.95, -0.12, cut_z - g_cut.x) * 6.0;
	}
}

void fragment() {
	float neon = look.y;
	float vis = vision_at(wp.xz + vec2(0.0, 0.12 * neon));
	vec3 c = COLOR.rgb * look.x;
	float buzz = 1.0 - neon * 0.35 * step(0.985, hash12(vec2(floor(TIME * 17.0), cut_z)));
	c = mix(c, vec3(1.0), neon * 0.35);
	c = mix(c, vec3(1.0, 0.25, 0.1) * look.x, g_mood.y * neon * 0.7);
	ALBEDO = fog_emission(c * buzz, vis, mix(0.42, 0.62, neon)) * mix(1.0, 0.38, g_mood.x);
}
