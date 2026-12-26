// The two directional lights and the ambient light of scripts/fx/atmosphere.gd
// as a formula, without shadows and lamps. For surfaces that mostly glow: an
// unshaded shader compiles in a fraction of the time of a lit one.
// Needs world_common.gdshaderinc and a normal in world space.

vec3 office_light(vec3 n) {
	float key = mix(0.80, 0.22, g_mood.x) * mix(1.0, 0.62, g_mood.y);
	float bounce = mix(0.34, 0.20, g_mood.x) + g_mood.y * (0.35 + 0.35 * g_mood.w);
	vec3 light = vec3(0.115, 0.128, 0.191);
	light += vec3(0.651, 0.708, 0.913) * key * max(dot(n, vec3(-0.413, 0.833, -0.367)), 0.0);
	light += vec3(1.0, 0.195, 0.027) * bounce * max(dot(n, vec3(0.249, -0.617, 0.746)), 0.0);
	return light;
}
