shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, shadows_disabled, blend_add;
// The light that a street lamp throws on the road, without a real light. On a wet
// road it also shows the long mirror picture of the lamp.
global uniform float night_level;
global uniform float rain_intensity;

uniform vec3 light : source_color = vec3(1.0, 0.74, 0.42);
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform float strength = 0.55;
uniform float lamp_height = 8.8;

varying vec3 world;
varying vec3 lamp;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	lamp = MODEL_MATRIX[3].xyz + vec3(0.0, lamp_height, 0.0);
	// A little towards the eye, so that it wins over the road and its markings.
	VERTEX += transpose(mat3(MODEL_MATRIX)) * (CAMERA_POSITION_WORLD - world) * 0.006;
}

void fragment() {
	vec2 flat_way = UV * 2.0 - 1.0;
	float r = length(flat_way);
	float pool = max(1.0 - r, 0.0);
	pool = pool * pool * (0.6 + 0.4 * pool);
	vec4 grain = texture(noise, world.xz * 0.07);
	float lit = pool * mix(0.7, 1.15, grain.b) * (1.0 - 0.45 * rain_intensity);
	if (rain_intensity > 0.0) {
		vec3 look = normalize(world - CAMERA_POSITION_WORLD);
		vec2 wave = (texture(noise, world.xz * 0.9).rg - 0.5) * 0.10;
		vec3 back = reflect(look, normalize(vec3(wave.x, 1.0, wave.y)));
		vec3 to_lamp = normalize(lamp - world);
		// Rough water stretches the picture towards the eye.
		float streak = pow(max(dot(normalize(back * vec3(1.0, 0.55, 1.0)), normalize(to_lamp * vec3(1.0, 0.55, 1.0))), 0.0), 220.0);
		lit += streak * 2.4 * rain_intensity * smoothstep(1.0, 0.75, r);
	}
	ALBEDO = light * lit * strength * night_level;
}
