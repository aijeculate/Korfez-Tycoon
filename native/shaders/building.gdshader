// Buildings: colours with the sun's light already baked in (see map_chunk.gd), so a phone draws thousands of them
// cheaply. `rise` grows them out of the ground as you zoom in close enough to see them.
shader_type spatial;
#include "res://shaders/color.gdshaderinc"
render_mode unshaded, cull_disabled;
uniform float rise = 1.0;
varying vec3 col;
void vertex() {
	col = COLOR.rgb;
	VERTEX.y *= rise;
}
void fragment() {
	ALBEDO = out_color(col);
}
