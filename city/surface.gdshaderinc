// Shared by every city surface: the map layers, wet weather and the camera cutaway.

uniform sampler2DArray albedo_maps : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray normal_maps : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray orm_maps : hint_default_white, filter_linear_mipmap, repeat_enable;

global uniform float rain_intensity;
global uniform float puddle_level;
global uniform float night_level;

// Buildings between the outside camera and the train sink away, so they never hide it.
uniform vec3 cut_from;
uniform vec3 cut_to;
uniform float cut_on = 0.0;

const int WEATHERED = 1;
const int CONCRETE = 3;
const int FLAT_A = 4;
const int FLAT_OFFICE = 8;
const int ROOF = 9;
const int ASPHALT = 10;
const int DIRT = 11;
const int GRASS = 12;
const int PAVER = 13;
const int GOODS = 16;
const int PANES = 17;
const int WATER = 20;

// How much of the height of a building at `centre` stays.
float cutaway(vec2 centre, float radius) {
	vec2 way = cut_to.xz - cut_from.xz;
	float t = clamp(dot(centre - cut_from.xz, way) / max(dot(way, way), 0.01), 0.0, 1.0);
	float gap = distance(centre, cut_from.xz + way * t) - radius;
	return mix(1.0, smoothstep(1.0, 9.0, gap) * 0.97 + 0.03, cut_on);
}

vec3 to_linear(vec3 c) {
	return c * (c * (c * 0.305306011 + 0.682171111) + 0.012522878);
}

// Rings from raindrops, as a slope.
vec2 ripples(vec2 p, float time) {
	vec2 slope = vec2(0.0);
	for (int i = 0; i < 2; i++) {
		vec2 q = p * (i == 0 ? 2.3 : 3.7) + float(i) * 17.3;
		vec2 cell = floor(q);
		vec3 r = fract(sin(vec3(dot(cell, vec2(127.1, 311.7)), dot(cell, vec2(269.5, 183.3)),
				dot(cell, vec2(419.2, 371.9)))) * 43758.5453);
		float age = fract(time * 1.1 + r.z);
		vec2 off = fract(q) - 0.25 - 0.5 * r.xy;
		float far = length(off);
		float wave = sin((far - age * 0.45) * 60.0) * smoothstep(0.09, 0.0, abs(far - age * 0.45)) * (1.0 - age);
		slope += off / max(far, 0.01) * wave;
	}
	return slope;
}

float number(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

// The light of a room at night: tubes, warm bulbs, now and then a television. Black
// when nobody is in. `share` is how many are lit.
vec3 room_light(float pick, float share) {
	if (pick > share) {
		return vec3(0.0);
	}
	float hue = fract(pick * 91.7);
	vec3 tone = hue < 0.34 ? vec3(1.0, 0.70, 0.36) : hue < 0.62 ? vec3(1.0, 0.86, 0.62) : hue < 0.86 ? vec3(0.80, 0.94, 1.0)
			: hue < 0.93 ? vec3(0.62, 0.95, 0.72) : hue < 0.97 ? vec3(0.45, 0.58, 1.0) : vec3(1.0, 0.45, 0.40);
	return tone * (0.45 + 0.75 * fract(pick * 37.3));
}
