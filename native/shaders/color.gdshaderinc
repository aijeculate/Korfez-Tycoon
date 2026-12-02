// Colours in the game's data are sRGB, as written. The Vulkan renderers (phones, Forward Mobile) work in linear
// light and turn it back into sRGB at the end, so they need the colour converted first; the OpenGL Compatibility
// renderer shows it as it is.
vec3 out_color(vec3 c) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return c;
#else
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
#endif
}
