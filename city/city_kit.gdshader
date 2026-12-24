shader_type spatial;
render_mode cull_back;
// Ready-made parts, drawn many times: windows, balconies, tanks, poles.
// CUSTOM0: map layer, paint mode, shade, share of the copies that have it (0: all). CUSTOM1: own colour.
// COLOR: colour of this copy. INSTANCE_CUSTOM: building centre x, z, radius, wall layer + chance.
// Paint modes: 0 own colour, 1 colour of the copy, 2 building wall in world scale,
// 3 one of four pictures by chance, 4 colour by chance, 5 street lamp.

#include "surface.gdshaderinc"
#include "surface_fragment.gdshaderinc"

// World x and z of the chunk. NODE_POSITION_WORLD will not do: in a MultiMesh the
// Compatibility renderer gives the place of the copy there.
instance uniform vec2 chunk_origin;

const float TILE[24] = float[](5.0, 6.0, 3.0, 4.0, 12.8, 12.8, 12.8, 12.8, 12.8, 10.0, 5.0, 8.0,
		6.0, 2.4, 3.0, 3.2, 6.4, 3.0, 2.4, 2.0, 10.0, 3.2, 1.5, 10.0);

void vertex() {
	int mode = int(CUSTOM0.g * 255.0 + 0.5);
	float chance = fract(INSTANCE_CUSTOM.w) / 0.9;
	vec3 place = MODEL_MATRIX[3].xyz;
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 across = normalize(MODEL_MATRIX[0].xyz);
	vec3 out_way = normalize(MODEL_MATRIX[2].xyz);
	v_face = normalize(across * NORMAL.x + vec3(0.0, NORMAL.y, 0.0) + out_way * NORMAL.z);
	v_kind = vec4(round(CUSTOM0.r * 255.0), 0.0, 0.0, 0.0);
	v_tint = to_linear(CUSTOM1.rgb);
	v_grass = 0.0;
	if (abs(v_face.y) > 0.98) {
		v_right = across;
		v_up = -out_way;
	} else {
		v_right = normalize(vec3(v_face.z, 0.0, -v_face.x));
		v_up = cross(v_face, v_right);
	}
	if (mode == 1) {
		v_tint = to_linear(COLOR.rgb);
	} else if (mode == 2) {
		v_tint = to_linear(COLOR.rgb);
		v_kind.x = floor(INSTANCE_CUSTOM.w);
		UV = vec2(dot(world, v_right), -dot(world, v_up)) / TILE[int(v_kind.x)];
	} else if (mode == 3) {
		float pick = fract(chance * 7.31 + place.x * 0.37 + place.z * 0.61);
		UV += vec2(step(0.5, fract(pick * 2.0)), step(0.5, pick)) * 0.5;
	} else if (mode == 4) {
		float pick = fract(chance * 5.17 + place.x * 0.43 + place.z * 0.29);
		vec3 hue = pick < 0.3 ? vec3(0.62, 0.64, 0.64) : pick < 0.45 ? vec3(0.20, 0.36, 0.55)
				: pick < 0.6 ? vec3(0.22, 0.44, 0.32) : pick < 0.72 ? vec3(0.62, 0.28, 0.20)
				: pick < 0.85 ? vec3(0.70, 0.62, 0.40) : vec3(0.44, 0.44, 0.46);
		v_tint = hue * (0.8 + 0.3 * fract(pick * 13.0));
	}
	v_kind.w = mode == 5 ? -1.0 : number(vec2(chance * 91.0 + place.y * 3.7, place.x * 0.73 + place.z * 1.31));
	v_low = smoothstep(-1.0, 9.0, world.y) * CUSTOM0.b;
	if (cut_on > 0.0 && INSTANCE_CUSTOM.z > 0.0) {
		vec2 centre = INSTANCE_CUSTOM.xy + chunk_origin;
		float keep = cutaway(centre, INSTANCE_CUSTOM.z);
		VERTEX.y = (world.y * keep - place.y) / length(MODEL_MATRIX[1].xyz);
	}
	if (CUSTOM0.a > 0.0 && fract(chance * 3.77 + place.x * 0.71 + place.y * 0.37 + place.z * 0.53) > CUSTOM0.a) {
		VERTEX = vec3(0.0);
	}
	v_world = world;
}
