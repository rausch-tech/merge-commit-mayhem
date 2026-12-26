shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, cull_disabled;

// One-shot particle burst: every multimesh instance is a camera facing spark.
// INSTANCE_CUSTOM: xyz direction, w random. t runs 0..1.

uniform vec3 tint : source_color = vec3(1.0);
uniform vec3 tint2 : source_color = vec3(1.0);
uniform float t = 0.0;
uniform float reach = 1.6;
uniform float square = 0.0;
varying float rnd;

void vertex() {
	vec3 d = INSTANCE_CUSTOM.xyz;
	rnd = INSTANCE_CUSTOM.w;
	float e = 1.0 - pow(1.0 - t, 3.0);
	vec3 p = MODEL_MATRIX[3].xyz + d * reach * e * (0.5 + rnd * 0.7);
	p.y -= t * t * 1.1 * (0.4 + rnd);
	p.y = max(p.y, 0.05);
	float size = (0.05 + 0.09 * rnd) * (1.0 - t * t);
	vec3 right = INV_VIEW_MATRIX[0].xyz;
	vec3 up = INV_VIEW_MATRIX[1].xyz;
	p += (right * VERTEX.x + up * VERTEX.y) * size * 2.0;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(p, 1.0);
}

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	float a = mix(pow(max(1.0 - r, 0.0), 1.3) * 1.6, 1.0, square);
	ALBEDO = mix(tint, tint2, step(0.6, rnd));
	ALPHA = clamp(a, 0.0, 1.0) * (1.0 - t);
}
