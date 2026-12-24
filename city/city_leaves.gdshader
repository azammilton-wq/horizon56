shader_type spatial;
render_mode cull_disabled;
// Leaves, grass, window grilles, washing and rebar: pictures with holes.
// CUSTOM0: picture, kind (0 stiff metal, 1 leaves, 2 cloth), shade, how far it sways.
// CUSTOM1: own colour. COLOR and INSTANCE_CUSTOM as in city_kit.gdshader.

uniform sampler2DArray cutout_maps : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 cut_from;
uniform vec3 cut_to;
uniform float cut_on = 0.0;
instance uniform vec2 chunk_origin;  // see city_kit.gdshader

global uniform float rain_intensity;
global uniform float night_level;
global uniform float train_wind;
global uniform vec3 train_position;

varying flat vec2 v_kind;
varying vec3 v_tint;
varying vec3 v_normal;
varying float v_shade;

float cutaway(vec2 centre, float radius) {
	vec2 way = cut_to.xz - cut_from.xz;
	float t = clamp(dot(centre - cut_from.xz, way) / max(dot(way, way), 0.01), 0.0, 1.0);
	float gap = distance(centre, cut_from.xz + way * t) - radius;
	return mix(1.0, smoothstep(1.0, 9.0, gap) * 0.97 + 0.03, cut_on);
}

void vertex() {
	v_kind = round(CUSTOM0.rg * 255.0);
	v_shade = CUSTOM0.b;
	v_tint = pow(CUSTOM1.rgb, vec3(2.2)) * (v_kind.y == 1.0 ? pow(COLOR.rgb, vec3(2.2)) : vec3(1.0));
	vec3 place = MODEL_MATRIX[3].xyz;
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	mat3 turn = mat3(normalize(MODEL_MATRIX[0].xyz), normalize(MODEL_MATRIX[1].xyz), normalize(MODEL_MATRIX[2].xyz));
	v_normal = turn * NORMAL;
	float sway = CUSTOM0.a;
	if (sway > 0.0) {
		float gust = 0.5 + 0.5 * sin(TIME * 0.7 + place.x * 0.05 + place.z * 0.03);
		float rush = train_wind * smoothstep(45.0, 8.0, distance(world, train_position));
		float strength = (0.10 + 0.14 * gust + 0.6 * rush + 0.25 * rain_intensity) * sway;
		vec3 push = vec3(sin(TIME * 1.9 + world.x * 0.8 + world.y * 0.6), 0.35 * sin(TIME * 2.7 + world.z),
				cos(TIME * 1.6 + world.z * 0.7 + world.y * 0.5)) * strength;
		VERTEX += (push * turn) / vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	}
	if (v_kind.y == 2.0) {  // washing hangs on some balconies only, and never the same twice
		float chance = fract(INSTANCE_CUSTOM.w * 9.1 + place.x * 0.71 + place.y * 0.43 + place.z * 0.53);
		v_tint *= mix(vec3(0.75, 0.8, 0.95), vec3(1.0, 0.92, 0.8), fract(chance * 11.0)) * 0.85;
		if (chance > (INSTANCE_CUSTOM.w == 0.0 ? 1.0 : 0.38)) {
			VERTEX = vec3(0.0);
		}
	}
	if (cut_on > 0.0 && INSTANCE_CUSTOM.z > 0.0) {
		float keep = cutaway(INSTANCE_CUSTOM.xy + chunk_origin, INSTANCE_CUSTOM.z);
		VERTEX.y = (VERTEX.y * length(MODEL_MATRIX[1].xyz) + place.y) * keep / length(MODEL_MATRIX[1].xyz)
				- place.y / length(MODEL_MATRIX[1].xyz);
	}
}

void fragment() {
	vec4 colour = texture(cutout_maps, vec3(UV, v_kind.x));
	// Small mip levels lose their solid parts, so ask for less there.
	ALPHA = colour.a;
	ALPHA_SCISSOR_THRESHOLD = v_kind.y == 1.0 ? 0.33 : 0.22;
	ALBEDO = colour.rgb * v_tint * mix(0.45, 1.0, v_shade) * (1.0 - 0.3 * rain_intensity);
	ROUGHNESS = mix(v_kind.y == 1.0 ? 0.62 : 0.8, 0.3, rain_intensity);
	SPECULAR = 0.3;
	if (v_kind.y == 1.0) {
		NORMAL = normalize((VIEW_MATRIX * vec4(v_normal, 0.0)).xyz);
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
		BACKLIGHT = colour.rgb * v_tint * vec3(0.9, 1.0, 0.45) * v_shade;
#endif
	} else if (v_kind.y == 2.0) {
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
		BACKLIGHT = colour.rgb * 0.5;
#endif
	}
	if (night_level > 0.0) {  // the street lamps reach the lower leaves
		EMISSION = colour.rgb * v_tint * vec3(1.0, 0.70, 0.40) * v_shade * 0.045 * night_level;
	}
	AO = v_shade;
}
