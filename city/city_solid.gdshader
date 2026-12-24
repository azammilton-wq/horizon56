shader_type spatial;
render_mode cull_back;
// Building shells, roofs, roads and ground.
// CUSTOM0: building centre x, z and radius, draw order of layers that lie on each other.
// CUSTOM1: paint colour and map layer.

#include "surface.gdshaderinc"
#include "surface_fragment.gdshaderinc"

void vertex() {
	v_kind = vec4(round(CUSTOM1.a * 255.0), 0.0, CUSTOM0.w, number(CUSTOM0.xy * 1.7));
	v_tint = to_linear(CUSTOM1.rgb);
	v_face = NORMAL;
	v_grass = 0.0;
	if (abs(NORMAL.y) > 0.98) {
		v_right = vec3(1.0, 0.0, 0.0);
		v_up = vec3(0.0, 0.0, -1.0);
	} else {
		v_right = normalize(vec3(NORMAL.z, 0.0, -NORMAL.x));
		v_up = cross(NORMAL, v_right);
	}
	v_low = 1.0;
	if (CUSTOM0.z > 0.0) {
		if (cut_on > 0.0) {
			VERTEX.y *= cutaway(CUSTOM0.xy + NODE_POSITION_WORLD.xz, CUSTOM0.z);
		}
		v_low = smoothstep(-1.0, 9.0, VERTEX.y);
	} else if (int(v_kind.x) == DIRT && CUSTOM0.w == 0.0) {
		v_kind.y = 1.0;
		v_grass = CUSTOM0.x;
	}
	v_world = VERTEX + NODE_POSITION_WORLD;
	// Markings lie on the road and the road on the ground. Each layer moves a little
	// towards the eye, which keeps its place on screen but wins the depth test.
	VERTEX += (CAMERA_POSITION_WORLD - v_world) * CUSTOM0.w * 0.0012;
}
