// Land, water and land use: flat colours from the vertex, a touch of light from the sun so the iso view has depth.
shader_type spatial;
#include "res://shaders/color.gdshaderinc"
render_mode unshaded, cull_disabled;
varying vec3 col;
void vertex() { col = COLOR.rgb; }
void fragment() { ALBEDO = out_color(col); }
