shader_type spatial;
render_mode ambient_light_disabled;
// Saloon and cab surfaces. The two rows of ceiling lights are worked out here as
// endless lines, so the inside looks lit on every renderer, day and night, and
// costs no light nodes. Vertex colours hold the baked shade.
// UV is in metres, positions are in car space.

uniform vec3 color : source_color = vec3(1.0);
uniform sampler2D color_map : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float tiles = 2.0;
uniform float bumps = 0.5;
uniform float gloss : hint_range(0.0, 1.0) = 0.3;
uniform float metal : hint_range(0.0, 1.0) = 0.0;
uniform float lamps = 1.0;
uniform float daylight = 0.25;
// How much of the lamps stays on at night. The driver keeps the cab dark.
uniform float night_lamps = 1.0;
global uniform float night_level;
// 1 when the sun casts shadows, so that it cannot shine through the roof. 0 otherwise.
uniform float sun = 0.0;

const float LAMP_X = 0.70;
const float LAMP_Y = 3.27;

varying vec3 place;
varying vec3 eye;
varying vec3 local_n;
varying vec3 local_t;
varying vec3 local_b;
// The same three in the world. A copy of a shared mesh has its own place, which
// only vertex() knows.
varying vec3 world_n;
varying vec3 world_t;
varying vec3 world_b;

void vertex() {
	place = VERTEX;
	eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	local_n = NORMAL;
	local_t = TANGENT;
	local_b = BINORMAL;
	world_n = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
	world_t = (MODEL_MATRIX * vec4(TANGENT, 0.0)).xyz;
	world_b = (MODEL_MATRIX * vec4(BINORMAL, 0.0)).xyz;
}

void fragment() {
	vec3 bump = texture(normal_map, UV * tiles).xyz * 2.0 - 1.0;
	bump.xy *= bumps;
	vec3 n = normalize(local_t * bump.x + local_b * bump.y + local_n * bump.z);
	vec3 paint = color * texture(color_map, UV * tiles).rgb;
	vec3 look = normalize(place - eye);
	vec3 bounce = reflect(look, n);

	float direct = 0.0;
	float shine = 0.0;
	float spread = mix(0.4, 0.03, gloss);
	for (int i = 0; i < 2; i++) {
		vec2 to = vec2(i == 0 ? -LAMP_X : LAMP_X, LAMP_Y) - place.xy;
		float far = max(length(to), 0.12);
		// The second part is light from along the car, for surfaces that face its ends.
		direct += (max(dot(n.xy, to / far), 0.0) + 0.65 * abs(n.z)) / (0.5 + far);
		// How near the mirrored ray passes to the lamp line.
		float along = dot(to, bounce.xy) / max(dot(bounce.xy, bounce.xy), 0.0004);
		float miss = length(to - bounce.xy * along) / max(along, 0.05);
		shine += step(0.0, along) * exp(-miss * miss / (spread * spread));
	}
	float soft = 0.42 + 0.04 * n.y + daylight * (0.35 + 0.65 * abs(n.x)) * (1.0 - night_level);
	float power = lamps * mix(1.0, night_lamps, night_level);
	vec3 light = vec3(1.0, 0.99, 0.96) * (direct * 0.55 + soft) * power;

	float fresnel = pow(1.0 - clamp(dot(-look, n), 0.0, 1.0), 5.0);
	// What a polished rail mirrors: pale walls above, the darker floor below.
	vec3 room = mix(vec3(0.16, 0.16, 0.18), vec3(0.74, 0.74, 0.70), smoothstep(-0.55, 0.45, bounce.y)) * power;
	vec3 matte = paint * light * (1.0 - metal * 0.85);
	vec3 mirror = mix(vec3(0.04 + 0.5 * fresnel) * gloss, paint * mix(0.45, 1.0, gloss), metal);

	ALBEDO = paint * (1.0 - metal * 0.7) * COLOR.rgb;
	ROUGHNESS = 1.0 - gloss * 0.8;
	SPECULAR = 0.3;
	vec3 turned = world_t * bump.x + world_b * bump.y + world_n * bump.z;
	NORMAL = normalize((VIEW_MATRIX * vec4(turned, 0.0)).xyz);
	EMISSION = (matte + mirror * (room + shine * 1.5 * power)) * COLOR.rgb;
}

void light() {
	float reach = LIGHT_IS_DIRECTIONAL ? sun : 1.0;
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * reach * clamp(dot(NORMAL, LIGHT), 0.0, 1.0) / PI;
}
