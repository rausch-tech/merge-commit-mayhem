shader_type spatial;
render_mode specular_schlick_ggx;

#include "world_common.gdshaderinc"

// Walls and everything mounted on them. Pieces south of the player sink to a
// low sill so they never cover the player.
// COLOR.rgb albedo, COLOR.a emission share.
// UV2.x cut line z (world), UV2.y full height (0 = never cut).

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, hint_default_white;
uniform float emission_gain = 1.6;
uniform float roughness = 0.75;

varying vec3 wp;
varying vec3 wn;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (UV2.y > 0.0) {
		float cut = smoothstep(-0.95, -0.12, UV2.x - g_cut.x);
		float top = mix(UV2.y, g_cut.y, cut);
		if (VERTEX.y > UV2.y - 0.001) {
			VERTEX.y -= UV2.y - top;
		} else {
			VERTEX.y = min(VERTEX.y, top);
		}
	}
	wp = w;
	wn = NORMAL;
}

void fragment() {
	vec4 t = texture(albedo_tex, UV);
	vec3 col = COLOR.rgb * t.rgb;
	float vis;
	if (wn.y > 0.5) {
		vis = max(max(vision_at(wp.xz + vec2(0.0, 0.2)), vision_at(wp.xz - vec2(0.0, 0.2))),
			max(vision_at(wp.xz + vec2(0.2, 0.0)), vision_at(wp.xz - vec2(0.2, 0.0))));
		vis = max(vis, 0.12);
	} else {
		vis = vision_at(wp.xz + wn.xz * 0.16);
	}
	float h = clamp(wp.y / 1.5, 0.0, 1.0);
	// Meltdown: cool light on every wall top draws the floor plan, hot light
	// climbs up from below.
	float top = step(0.5, wn.y) * step(0.3, wp.y);
	vec3 alarm = (vec3(0.42, 0.62, 0.80) * top * 0.42 + vec3(0.60, 0.10, 0.015) * (1.0 - top) * pow(1.0 - h, 2.0) * 0.55) * g_mood.y;
	ALBEDO = fog_albedo(col * mix(0.62, 1.0, h), vis);
	EMISSION = fog_emission(col * COLOR.a * emission_gain + alarm, vis, 0.3);
	ROUGHNESS = roughness;
	SPECULAR = 0.3 * vis;
}
