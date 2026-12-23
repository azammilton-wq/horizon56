shader_type spatial;
render_mode cull_back;
// Wires and hanging cables. COLOR.a is how far wind moves the point.
#include "res://track/shaders/sway.gdshaderinc"
uniform float roughness = 0.55;
uniform float metallic = 0.3;

void vertex() {
	COLOR.rgb = pow(COLOR.rgb, vec3(2.2));
	VERTEX += sway_offset(MODEL_MATRIX, VERTEX, COLOR.a);
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = roughness;
	METALLIC = metallic;
}
