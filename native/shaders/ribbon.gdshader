// Roads, railways and the player's lines: a centre line widened in the vertex shader, so a street keeps its real width
// up close and never gets thinner than a hair's breadth when zoomed out. CUSTOM0 = (side x, side z, min width px, width m).
shader_type spatial;
#include "res://shaders/color.gdshaderinc"
render_mode unshaded, cull_disabled, depth_draw_opaque, skip_vertex_transform;
uniform float mpp = 1.0;      // metres per pixel at the current zoom
uniform float lift = 0.0;     // raise everything a little (the player's lines sit above the streets)
uniform float depth_bias = 0.0;  // metres towards the camera: the player's lines and stops show over buildings
varying vec4 col;
void vertex() {
	float w = max(CUSTOM0.w, CUSTOM0.z * mpp) * 0.5;
	vec3 p = VERTEX + vec3(CUSTOM0.x, 0.0, CUSTOM0.y) * w + vec3(0.0, lift, 0.0);
	VERTEX = (MODELVIEW_MATRIX * vec4(p, 1.0)).xyz;
	VERTEX.z += depth_bias;
	col = COLOR;
}
void fragment() {
	ALBEDO = out_color(col.rgb);
}
