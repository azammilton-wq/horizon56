shader_type spatial;
render_mode cull_back;
// Shop boards and billboards.

#include "surface.gdshaderinc"

uniform sampler2D signs : source_color, filter_linear_mipmap_anisotropic;

void vertex() {
	if (cut_on > 0.0 && CUSTOM0.z > 0.0) {
		VERTEX.y *= cutaway(CUSTOM0.xy + NODE_POSITION_WORLD.xz, CUSTOM0.z);
	}
}

void fragment() {
	ALBEDO = texture(signs, UV).rgb;
	ROUGHNESS = mix(0.5, 0.15, rain_intensity);
	SPECULAR = 0.4;
}
