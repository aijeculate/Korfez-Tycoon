// Vehicles: vertex colours, and where a vertex's alpha is 1 the line's colour (per instance) paints it.
// Lit by the same fixed sun as the buildings.
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform vec3 sun = vec3(-0.45, 0.8, 0.4);
varying vec3 col;
void vertex() {
	vec3 base = mix(COLOR.rgb, INSTANCE_CUSTOM.rgb * COLOR.rgb, COLOR.a);
	vec3 n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	col = base * (0.62 + 0.38 * max(0.0, dot(n, normalize(sun))));
}
void fragment() {
	ALBEDO = col;
}
