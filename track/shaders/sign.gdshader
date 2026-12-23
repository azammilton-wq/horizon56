shader_type spatial;
render_mode cull_back;
// Sign faces. COLOR is the board, CUSTOM0 the letters, and the mask says which is which.
// CUSTOM0.a above zero makes the letters shine, for LED displays and lit boards.
// UV2.x is how far wind moves the point, for cloth.
#include "res://track/shaders/sway.gdshaderinc"

uniform sampler2D mask : filter_linear_mipmap_anisotropic, repeat_disable;
uniform float roughness = 0.45;
varying vec4 ink;

void vertex() {
	COLOR.rgb = pow(COLOR.rgb, vec3(2.2));
	ink = vec4(pow(CUSTOM0.rgb, vec3(2.2)), CUSTOM0.a);
	VERTEX += sway_offset(MODEL_MATRIX, VERTEX, UV2.x);
}

void fragment() {
	float m = texture(mask, UV).r;
	// Sharpen only when the letters are magnified, so that far text stays calm.
	float size = length(fwidth(UV)) * 2048.0;
	m = mix(smoothstep(0.32, 0.68, m), m, clamp(size - 0.5, 0.0, 1.0));
	ALBEDO = mix(COLOR.rgb, ink.rgb, m);
	EMISSION = mix(COLOR.rgb * (1.0 - COLOR.a), ink.rgb * ink.a, m) * 2.0;
	ROUGHNESS = roughness;
}
