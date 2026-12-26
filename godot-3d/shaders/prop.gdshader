shader_type spatial;
render_mode specular_schlick_ggx;

#include "world_common.gdshaderinc"

// Furniture. Fragments that stand between camera and player are dithered away.
// COLOR.rgb tint, COLOR.a emission share.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, hint_default_white;
uniform float saturation = 1.0;
uniform float value = 1.0;
uniform float roughness = 0.7;
uniform float emission_gain = 1.8;

varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// See-through window around the local player.
	vec3 chest = g_focus.xyz + vec3(0.0, 0.7, 0.0);
	vec4 cv = VIEW_MATRIX * vec4(chest, 1.0);
	vec2 off = VERTEX.xy * (cv.z / VERTEX.z) - cv.xy;
	float front = VERTEX.z - cv.z; // > 0: closer to the camera
	float hole = (1.0 - smoothstep(0.45, 0.95, length(off))) * smoothstep(0.1, 0.35, front);
	hole *= smoothstep(0.62, 0.82, wp.y);
	if (hole * 0.8 > bayer4(FRAGCOORD.xy)) {
		discard;
	}
	vec3 col = texture(albedo_tex, UV).rgb * COLOR.rgb;
	col = mix(vec3(dot(col, LUMA)), col, saturation) * value;
	float vis = vision_at(wp.xz);
	ALBEDO = fog_albedo(col, vis);
	// Meltdown: glow from below, so silhouettes stay clear in flooded rooms.
	vec3 under = vec3(0.75, 0.13, 0.02) * pow(1.0 - clamp(wp.y / 0.55, 0.0, 1.0), 2.0) * 0.5 * g_mood.y;
	EMISSION = fog_emission(col * COLOR.a * emission_gain + under, vis, 0.3);
	ROUGHNESS = roughness;
	SPECULAR = 0.35 * vis;
}
