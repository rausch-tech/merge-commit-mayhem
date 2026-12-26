shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, cull_disabled;

uniform vec3 tint : source_color = vec3(1.0);
uniform float t = 0.0;

void fragment() {
	float r = length(UV * 2.0 - 1.0);
	float e = 1.0 - pow(1.0 - t, 2.4);
	float w = mix(0.22, 0.03, t);
	float ring = 1.0 - smoothstep(0.0, w, abs(r - e * 0.92));
	float fill = (1.0 - smoothstep(0.0, e, r)) * 0.25 * (1.0 - t);
	ALBEDO = tint;
	ALPHA = clamp(ring * ring + fill, 0.0, 1.0) * pow(1.0 - t, 1.3);
}
