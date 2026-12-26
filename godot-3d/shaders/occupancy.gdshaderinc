// Soft top view of all furniture, 1 on an object, fading out around it.

uniform sampler2D tex_occ : filter_linear, repeat_disable, hint_default_black;
uniform vec2 occ_size = vec2(1.0);

float occupied_at(vec2 xz) {
	return texture(tex_occ, xz / occ_size).r;
}
