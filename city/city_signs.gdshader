shader_type spatial;
render_mode cull_back;
// Shop boards and billboards.

#include "surface.gdshaderinc"

uniform sampler2D signs : source_color, filter_linear_mipmap_anisotropic;

varying flat float v_lit;

void vertex() {
	// Two boards in three are lit at night, each a little differently.
	float pick = number(CUSTOM0.xy * 3.1 + floor(VERTEX.y * 0.4));
	v_lit = pick < 0.7 ? 0.55 + pick : 0.10;
	if (cut_on > 0.0 && CUSTOM0.z > 0.0) {
		VERTEX.y *= cutaway(CUSTOM0.xy + NODE_POSITION_WORLD.xz, CUSTOM0.z);
	}
}

void fragment() {
	vec3 board = texture(signs, UV).rgb;
	ALBEDO = board;
	EMISSION = board * v_lit * night_level * 1.15;
	ROUGHNESS = mix(0.5, 0.15, rain_intensity);
	SPECULAR = 0.4;
}
