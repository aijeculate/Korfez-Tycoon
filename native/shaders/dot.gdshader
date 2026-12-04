// Vehicles zoomed out: a disc kept the same size on screen, like the stops (see ribbon.gdshader). One mesh drawn
// once per vehicle; the rim is white (vertex alpha 0), the middle takes the instance's colour (INSTANCE_CUSTOM).
shader_type spatial;
#include "res://shaders/color.gdshaderinc"
render_mode unshaded, cull_disabled, depth_draw_opaque, skip_vertex_transform;
uniform float mpp = 1.0;
uniform float lift = 0.0;
uniform float depth_bias = 0.0;
varying vec4 col;
void vertex() {
	float w = max(CUSTOM0.w, CUSTOM0.z * mpp) * 0.5;
	vec3 p = VERTEX + vec3(CUSTOM0.x, 0.0, CUSTOM0.y) * w + vec3(0.0, lift, 0.0);
	VERTEX = (MODELVIEW_MATRIX * vec4(p, 1.0)).xyz;
	VERTEX.z += depth_bias;
	col = COLOR.a > 0.5 ? vec4(INSTANCE_CUSTOM.rgb, 1.0) : vec4(1.0);
}
void fragment() {
	ALBEDO = out_color(col.rgb);
}
