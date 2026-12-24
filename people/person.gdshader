shader_type spatial;
render_mode skip_vertex_transform;
// One passenger of a MultiMesh. The movement comes from a table of bone matrices, so a
// person who stands or sits costs the processor nothing.
//
// Instance transform: place in the frame of a car or of a platform.
// Instance custom:    x clip A + 16 * clip B, y and z their phases (negative: runs by
//                     itself), w share of clip B.
// Instance colour:    r and g numbers in the list of cloth colours, b turn of the head,
//                     a number of the frame + a random share.
// CUSTOM0 bones, CUSTOM1 weights, CUSTOM2 first tint, second tint, kind of surface, shade.

global uniform float night_level;

uniform sampler2D albedo_map : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform highp sampler2D moves : filter_nearest, repeat_disable;
// Rows of the transforms of six cars and four platforms.
uniform highp vec4 frames[30];
// First row, number of steps, seconds.
uniform vec4 clips[12];
uniform vec3 cloth[40] : source_color;
uniform vec3 head_at = vec3(0.0, 1.5, 0.0);
// How much sun reaches people inside the train and on the platforms.
uniform float sun_inside = 0.0;
uniform float sun_platform = 0.25;
uniform bool simple = false;

const float LAMP_X = 0.70;
const float LAMP_Y = 3.27;

varying vec3 place;
varying vec3 car_n;
varying vec3 car_t;
varying vec3 car_b;
varying vec3 tint;
varying vec4 kind;  // surface, shade, inside the train, random share

void add_pose(int row, float share, uvec4 bones, vec4 weights, inout vec4 a, inout vec4 b, inout vec4 c) {
	for (int i = 0; i < 4; i++) {
		float w = weights[i] * share;
		if (w > 0.002) {
			int x = int(bones[i]) * 3;
			a += texelFetch(moves, ivec2(x, row), 0) * w;
			b += texelFetch(moves, ivec2(x + 1, row), 0) * w;
			c += texelFetch(moves, ivec2(x + 2, row), 0) * w;
		}
	}
}

void add_clip(int clip, float phase, float seed, float share, uvec4 bones, vec4 weights, inout vec4 a, inout vec4 b, inout vec4 c) {
	vec4 info = clips[clip];
	float t = phase < 0.0 ? fract(TIME / (info.z * (0.85 + 0.3 * seed)) + seed * 7.0) : clamp(phase, 0.0, 1.0);
	float at = t * info.y;
	float whole = min(floor(at), info.y - 1.0);
	float part = at - whole;
	int row = int(info.x + whole + 0.5);
	if (simple) {
		add_pose(row, share, bones, weights, a, b, c);
	} else {
		add_pose(row, share * (1.0 - part), bones, weights, a, b, c);
		add_pose(row + 1, share * part, bones, weights, a, b, c);
	}
}

void vertex() {
	uvec4 bones = uvec4(CUSTOM0 * 255.0 + 0.5);
	vec4 weights = CUSTOM1;
	weights /= max(dot(weights, vec4(1.0)), 0.01);
	float frame_and_seed = COLOR.a;
	int frame = int(floor(frame_and_seed));
	float seed = fract(frame_and_seed);

	// The head looks about.
	float head = 0.0;
	for (int i = 0; i < 4; i++) {
		head += bones[i] == 4u ? weights[i] : bones[i] == 3u ? weights[i] * 0.4 : 0.0;
	}
	float turn = (COLOR.b + 0.16 * sin(TIME * 0.23 + seed * 50.0) + 0.10 * sin(TIME * 0.41 + seed * 31.0)) * head;
	float ct = cos(turn);
	float st = sin(turn);
	mat3 look = mat3(vec3(ct, 0.0, -st), vec3(0.0, 1.0, 0.0), vec3(st, 0.0, ct));
	float flip = dot(cross(NORMAL, TANGENT), BINORMAL) < 0.0 ? -1.0 : 1.0;
	vec4 v = vec4(look * (VERTEX - head_at) + head_at, 1.0);
	vec3 n = look * NORMAL;
	vec3 t = look * TANGENT;

	int code = int(INSTANCE_CUSTOM.x + 0.5);
	float mixed = clamp(INSTANCE_CUSTOM.w, 0.0, 1.0);
	vec4 a = vec4(0.0);
	vec4 b = vec4(0.0);
	vec4 c = vec4(0.0);
	if (mixed < 0.999) {
		add_clip(code % 16, INSTANCE_CUSTOM.y, seed, 1.0 - mixed, bones, weights, a, b, c);
	}
	if (mixed > 0.001) {
		add_clip(code / 16, INSTANCE_CUSTOM.z, seed, mixed, bones, weights, a, b, c);
	}
	vec4 p = MODEL_MATRIX * vec4(dot(a, v), dot(b, v), dot(c, v), 1.0);
	mat3 own = mat3(MODEL_MATRIX);
	n = normalize(own * vec3(dot(a.xyz, n), dot(b.xyz, n), dot(c.xyz, n)));
	t = normalize(own * vec3(dot(a.xyz, t), dot(b.xyz, t), dot(c.xyz, t)));

	place = p.xyz;
	car_n = n;
	car_t = t;
	car_b = cross(n, t) * flip;
	int f = frame * 3;
	highp vec3 world = vec3(dot(frames[f], p), dot(frames[f + 1], p), dot(frames[f + 2], p));
	mat3 turned = transpose(mat3(frames[f].xyz, frames[f + 1].xyz, frames[f + 2].xyz));
	mat3 to_view = mat3(VIEW_MATRIX);
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	NORMAL = to_view * (turned * n);
	TANGENT = to_view * (turned * t);
	BINORMAL = to_view * (turned * car_b);

	tint = mix(vec3(1.0), cloth[int(COLOR.r + 0.5)], CUSTOM2.r) * mix(vec3(1.0), cloth[int(COLOR.g + 0.5)], CUSTOM2.g);
	kind = vec4(CUSTOM2.b, CUSTOM2.a, frame < 6 ? 1.0 : 0.0, seed);
}

void fragment() {
	bool skin = kind.x > 0.25 && kind.x < 0.45;
	vec3 paint = texture(albedo_map, UV).rgb * tint;
	if (skin) {
		// People differ in tone.
		paint *= mix(vec3(0.80, 0.78, 0.77), vec3(1.08, 1.08, 1.07), fract(kind.w * 13.7));
	}
	vec2 bump = texture(normal_map, UV).xy * 2.0 - 1.0;
	vec3 n = normalize(car_t * bump.x + car_b * bump.y + car_n * sqrt(max(1.0 - dot(bump, bump), 0.05)));
	NORMAL = normalize(TANGENT * bump.x + BINORMAL * bump.y + NORMAL * sqrt(max(1.0 - dot(bump, bump), 0.05)));

	float gloss = skin ? 0.42 : kind.x > 0.5 && kind.x < 0.72 ? 0.34 : kind.x > 0.72 ? 0.75 : 0.12;
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	ALBEDO = paint;
	ROUGHNESS = 1.0 - gloss * 0.85;
	SPECULAR = 0.25 + 0.25 * gloss;
	float shade = kind.y;
	vec3 glow = vec3(0.0);
	if (kind.z > 0.5) {
		// The saloon lights, worked out as in interior.gdshader.
		vec3 direct = vec3(0.0);
		for (int i = 0; i < 2; i++) {
			vec2 to = vec2(i == 0 ? -LAMP_X : LAMP_X, LAMP_Y) - place.xy;
			float far = max(length(to), 0.25);
			float face = dot(n.xy, to / far);
			vec3 lit = vec3(max(face, 0.0));
			if (skin) {
				// Light goes a little way into skin and comes out warmer.
				lit = clamp((vec3(face) + vec3(0.42, 0.20, 0.14)) / vec3(1.42, 1.20, 1.14), 0.0, 1.0);
			}
			direct += (lit + 0.45 * abs(n.z)) / (0.5 + far);
		}
		float day = 1.0 - night_level;
		float soft = 0.34 + 0.08 * n.y + 0.22 * day * (0.35 + 0.65 * abs(n.x));
		// Less of it gets down between the people.
		float deep = mix(0.62, 1.0, smoothstep(1.2, 2.4, place.y));
		glow = paint * vec3(1.0, 0.99, 0.96) * (direct * 0.52 + soft * deep) * mix(0.35, 1.0, shade);
		glow += paint * rim * 0.10 + vec3(0.05) * gloss * gloss * smoothstep(0.55, 1.0, n.y * 0.8 + 0.3) * shade;
		AO = 0.0;
	} else {
		// Lamps under the station roof, in the evening.
		vec2 to = vec2(4.0, 6.22) - place.xy;
		float far = length(to);
		float face = clamp(dot(n.xy, to / far) * 0.8 + 0.2 + 0.25 * abs(n.z), 0.0, 1.0);
		glow = paint * vec3(1.0, 0.97, 0.90) * night_level * (0.75 * face + 0.16) * mix(0.35, 1.0, shade);
		glow += paint * rim * 0.05 * (1.0 - night_level);
		AO = shade;
	}
	EMISSION = glow;
}

void light() {
	float reach = LIGHT_IS_DIRECTIONAL ? (kind.z > 0.5 ? sun_inside : sun_platform) : 1.0;
	float face = dot(NORMAL, LIGHT);
	vec3 lit = vec3(clamp(face, 0.0, 1.0));
	if (kind.x > 0.25 && kind.x < 0.45) {
		lit = clamp((vec3(face) + vec3(0.42, 0.20, 0.14)) / vec3(1.42, 1.20, 1.14), 0.0, 1.0);
	}
	vec3 light = LIGHT_COLOR * ATTENUATION * reach;
	DIFFUSE_LIGHT += light * lit / PI;
	float sharp = exp2(10.0 * (1.0 - ROUGHNESS) + 1.0);
	float mirror = pow(clamp(dot(NORMAL, normalize(LIGHT + VIEW)), 0.0, 1.0), sharp);
	SPECULAR_LIGHT += light * mirror * (sharp + 8.0) / (8.0 * PI) * 0.045 * clamp(face * 4.0, 0.0, 1.0);
}
