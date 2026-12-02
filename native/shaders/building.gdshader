// Buildings: vertex colours lit by a fixed sun, darker towards the ground; no real-time lights, so a phone draws
// thousands of them cheaply. `rise` grows them out of the ground as you zoom in close enough to see them.
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform float rise = 1.0;
uniform vec3 sun = vec3(-0.45, 0.8, 0.4);
varying vec3 col;
void vertex() {
	float l = 0.58 + 0.42 * max(0.0, dot(normalize(NORMAL), normalize(sun)));
	float base = clamp(VERTEX.y / 25.0, 0.0, 1.0);
	col = COLOR.rgb * l * (0.8 + 0.2 * base);
	VERTEX.y *= rise;
}
void fragment() {
	ALBEDO = col;
}
