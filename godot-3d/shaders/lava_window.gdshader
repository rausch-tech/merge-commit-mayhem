shader_type spatial;
render_mode unshaded, shadows_disabled;

#include "world_common.gdshaderinc"
#include "lava_common.gdshaderinc"

// Armoured glass in the floor: parallax view down to the lava behind a grate.
// UV in world units from the panel centre, UV2 half size.

uniform float depth = 2.4;
varying vec3 wp;
varying vec2 local;
varying vec2 half_size;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	local = UV;
	half_size = UV2;
}

void fragment() {
	vec3 cam = (INV_VIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 dir = normalize(wp - cam);
	vec2 q = wp.xz + dir.xz / max(-dir.y, 0.2) * depth;
	float heat = lava_heat(q * 1.5, TIME) * 0.92;
	vec3 col = lava_ramp(heat) * 0.62 + vec3(0.030, 0.005, 0.003);
	// Inner walls of the shaft: the lava rect shifts with the view.
	vec2 sh = dir.xz / max(-dir.y, 0.2) * 0.45;
	vec2 inner = half_size - abs(local + sh);
	float shaft = smoothstep(0.0, 0.16, min(inner.x, inner.y));
	col *= mix(0.12, 1.0, shaft);
	// Smoked glass panes in a steel frame, clearly made to be walked on.
	vec2 fw = fwidth(local) * 1.2;
	vec2 pane = abs(fract(local / 0.5 + 0.5) - 0.5) * 0.5;
	float bar = max(1.0 - smoothstep(0.034, 0.034 + fw.x, pane.x), 1.0 - smoothstep(0.034, 0.034 + fw.y, pane.y));
	float e = min(half_size.x - abs(local.x), half_size.y - abs(local.y));
	float frame = 1.0 - smoothstep(0.11, 0.11 + fw.x, e);
	float bevel = 1.0 - smoothstep(0.02, 0.02 + fw.x, abs(e - 0.105));
	vec3 metal = vec3(0.060, 0.064, 0.085);
	col = mix(col, metal, max(bar, frame));
	col += vec3(0.10, 0.11, 0.15) * bevel;
	// Sky-blue sheen of the room lights on the panes.
	float diag = fract((local.x + local.y * 0.7) * 0.42 + 0.2);
	float sheen = smoothstep(0.30, 0.36, diag) * (1.0 - smoothstep(0.50, 0.56, diag)) + 0.5 * smoothstep(0.60, 0.63, diag) * (1.0 - smoothstep(0.67, 0.70, diag));
	col += vec3(0.035, 0.045, 0.075) * sheen * (1.0 - max(bar, frame));
	col += vec3(0.010, 0.013, 0.022);
	float vis = vision_at(wp.xz);
	col *= mix(1.0, 0.8, g_mood.x) * (1.0 + 0.35 * g_mood.y * g_mood.w);
	ALBEDO = mix(mix(vec3(dot(col, LUMA)), col, 0.75) * 0.42, col, vis);
}
