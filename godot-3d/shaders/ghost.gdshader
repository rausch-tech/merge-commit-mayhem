shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled;

// Hologram look for coredumped players.

#include "figure_pose.gdshaderinc"

uniform vec3 player_color : source_color = vec3(0.5);
uniform float fade = 1.0;

void vertex() {
	pose_figure(CUSTOM0.x, VERTEX, NORMAL);
	VERTEX.x += sin(VERTEX.y * 14.0 + TIME * 3.0) * 0.006;
}

void fragment() {
	float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float rim = pow(1.0 - ndv, 1.6);
	float scan = 0.78 + 0.22 * sin(FRAGCOORD.y * 1.6 - TIME * 9.0);
	ALBEDO = mix(player_color, vec3(0.55, 0.78, 1.0), 0.45) * (0.16 + rim * 0.95) * scan;
	ALPHA = 0.72 * fade;
}
