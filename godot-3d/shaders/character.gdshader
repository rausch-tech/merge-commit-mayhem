shader_type spatial;
render_mode specular_schlick_ggx;

#include "world_common.gdshaderinc"
#include "figure_pose.gdshaderinc"

// Recolours the clothing of the Kenney figures to the player colour. Skin and
// hair keep their palette cells. Fades by dithering, so no sorting is needed.

uniform sampler2D albedo_tex : source_color, filter_nearest;
uniform vec3 player_color : source_color = vec3(0.5);
uniform float fade = 1.0;      // 0 invisible, 1 solid
uniform float glitch = 0.0;    // 1 for coredumped bodies
uniform float busy = 0.0;      // terminal light on the face

varying flat float is_body;

void vertex() {
	is_body = CUSTOM0.y;
	pose_figure(CUSTOM0.x, VERTEX, NORMAL);
	if (glitch > 0.0) {
		float slice = floor(VERTEX.x * 22.0) + floor(VERTEX.z * 18.0);
		float tick = floor(TIME * 9.0);
		float r = hash12(vec2(slice, tick));
		float burst = step(0.62, hash12(vec2(tick, 5.0)));
		VERTEX.x += (r - 0.5) * 0.16 * step(0.72, r) * burst * glitch;
	}
}

void fragment() {
	if (fade < 1.0 && fade <= bayer4(FRAGCOORD.xy)) {
		discard;
	}
	vec3 tex = texture(albedo_tex, UV).rgb;
	bool skin_a = UV.y > 0.5 && UV.y < 0.75 && UV.x < 0.125;
	bool skin_b = UV.y >= 0.75 && UV.x > 0.625;
	vec3 col = tex;
	float cloth = 0.0;
	if (is_body > 0.5 && !skin_a && !skin_b) {
		float l = dot(tex, LUMA);
		// Dark cells (trousers, shoes) become a deep shade of the same colour.
		col = player_color * mix(0.30, 1.05, smoothstep(0.02, 0.35, l));
		cloth = 1.0;
	}
	float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float rim = pow(1.0 - ndv, 2.4);
	// A little own light keeps skin and clothes readable in dark corners.
	vec3 emi = player_color * rim * 0.55 + col * mix(0.16, 0.12, cloth);
	emi += vec3(0.25, 0.6, 1.0) * busy * 0.22 * (0.7 + 0.3 * sin(TIME * 11.0));
	if (glitch > 0.0) {
		float tick = floor(TIME * 9.0);
		float band = step(0.80, hash12(vec2(floor(FRAGCOORD.y * 0.16), tick)));
		col = mix(col, vec3(dot(col, LUMA)), 0.55);
		emi += mix(vec3(0.0, 0.9, 1.0), vec3(1.0, 0.05, 0.35), step(0.5, hash12(vec2(floor(FRAGCOORD.y * 0.16), 3.0)))) * band * 0.7 * glitch;
	}
	ALBEDO = col;
	EMISSION = emi * mix(1.0, 0.6, g_mood.x);
	ROUGHNESS = 0.75;
	SPECULAR = 0.25;
}
