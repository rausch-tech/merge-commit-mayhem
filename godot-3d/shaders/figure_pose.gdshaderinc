// Poses the rigid parts of a figure, see scripts/fx/figure_mesh.gd. CUSTOM0.x is
// the bone of the vertex, CUSTOM0.y tells body (1) from head (0). Every bone is
// the upper three rows of its matrix.

uniform vec4 bones[21];

void pose_figure(float part, inout vec3 vertex, inout vec3 normal) {
	int i = int(part + 0.5) * 3;
	vec4 p = vec4(vertex, 1.0);
	vertex = vec3(dot(bones[i], p), dot(bones[i + 1], p), dot(bones[i + 2], p));
	normal = normalize(vec3(dot(bones[i].xyz, normal), dot(bones[i + 1].xyz, normal), dot(bones[i + 2].xyz, normal)));
}
