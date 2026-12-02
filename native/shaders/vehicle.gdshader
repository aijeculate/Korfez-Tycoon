// Vehicles and stops: vertex colours, and where a vertex's alpha is 1 the per-instance colour paints it (a line's
// livery). Lit by the same fixed sun as the buildings, and pulled towards the camera a little so streets between tall
// buildings don't hide them.
shader_type spatial;
render_mode unshaded, cull_disabled, skip_vertex_transform;
uniform vec3 sun = vec3(-0.45, 0.8, 0.4);
uniform float depth_bias = 70.0;
varying vec3 col;
void vertex() {
	vec3 base = mix(COLOR.rgb, INSTANCE_CUSTOM.rgb * COLOR.rgb, COLOR.a);
	vec3 n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	col = base * (0.62 + 0.38 * max(0.0, dot(n, normalize(sun))));
	VERTEX = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.z += depth_bias;
}
void fragment() {
	ALBEDO = col;
}
