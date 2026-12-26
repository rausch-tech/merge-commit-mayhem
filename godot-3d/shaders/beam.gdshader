shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, cull_disabled;

// Vertical light column. UV.y 0 at the top. The quad faces the camera.

uniform vec3 tint : source_color = vec3(1.0);
uniform float strength = 1.0;
uniform float stripes = 0.0;

void vertex() {
	// Billboard around the vertical axis only.
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 to_cam = normalize(vec3(INV_VIEW_MATRIX[3].x - origin.x, 0.0, INV_VIEW_MATRIX[3].z - origin.z));
	vec3 side = normalize(cross(vec3(0.0, 1.0, 0.0), to_cam));
	vec3 w = origin + side * VERTEX.x + vec3(0.0, VERTEX.y, 0.0);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(w, 1.0);
}

void fragment() {
	float x = abs(UV.x - 0.5) * 2.0;
	float core = pow(1.0 - x, 3.0) + 0.35 * pow(1.0 - x, 1.2);
	float h = 1.0 - UV.y;
	float fade = pow(1.0 - h, 1.5) * smoothstep(0.0, 0.03, h);
	float s = 1.0 + stripes * 0.6 * sin(h * 46.0 - TIME * 7.0);
	ALBEDO = tint;
	ALPHA = clamp(core * fade * s * strength, 0.0, 1.0);
}
