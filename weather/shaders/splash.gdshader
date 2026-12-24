shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, blend_premul_alpha, fog_disabled;
// Small crowns where drops hit the deck and the train roofs near the camera.
// VERTEX.x is the number of the splash, UV the corner, UV2.x a random number.
#include "shelter.gdshaderinc"

uniform float amount = 1.0;
uniform mat4 deck;             // track space to world, near the camera
uniform vec3 deck_low;         // corner of the deck area in track space
uniform vec3 deck_size;
uniform mat4 car_out[3];
uniform float roof_y = 3.86;
uniform vec3 tint : source_color = vec3(0.75, 0.79, 0.82);

varying float age;
varying float seen;

void vertex() {
	float id = VERTEX.x;
	float clock = mod(TIME, 1800.0) * 3.4 + UV2.x * 57.0;
	float turn = floor(clock);
	age = fract(clock);
	vec3 r = vec3(hash11(id * 3.1 + turn * 0.37), hash11(id * 7.7 + turn * 1.91), hash11(id * 1.3 + turn * 2.77));
	vec3 at;
	bool gone = UV2.x > amount;
	if (UV2.y > 0.5 && cars > 0) {
		int car = min(int(r.y * float(cars)), cars - 1);
		at = (car_out[car] * vec4((r.x - 0.5) * 2.0, roof_y - 0.05 * abs(r.x - 0.5), (r.z - 0.5) * 19.2, 1.0)).xyz;
		gone = gone || under_roof(at - vec3(0.0, 0.3, 0.0));
	} else {
		at = (deck * vec4(deck_low + deck_size * vec3(r.x, 0.0, r.z), 1.0)).xyz;
		gone = gone || under_roof(at) || in_train(at + vec3(0.0, 1.6, 0.0));
	}
	float far = distance(at, CAMERA_POSITION_WORLD);
	if (gone || far > 32.0) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
		seen = 0.0;
	} else {
		float size = mix(0.035, 0.075, r.y) * (0.45 + age);
		vec3 side = normalize(cross(vec3(0.0, 1.0, 0.0), CAMERA_POSITION_WORLD - at));
		vec3 world = at + side * (UV.x - 0.5) * 2.0 * size + vec3(0.0, UV.y * size * 1.3, 0.0);
		POSITION = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(world, 1.0));
		seen = (1.0 - age) * (1.0 - smoothstep(20.0, 32.0, far)) * 0.55;
	}
}

void fragment() {
	// A thin crown that opens and breaks into beads, over a small ring on the ground.
	float x = UV.x * 2.0 - 1.0;
	float top = (0.30 + 0.60 * x * x) * mix(1.0, 0.7, age) + 0.05;
	float beads = 0.5 + 0.5 * cos(x * 16.0);
	float wall = (1.0 - smoothstep(0.03, 0.13, abs(UV.y - top))) * mix(1.0, beads * beads, 0.4 + 0.6 * age);
	float skirt = (1.0 - smoothstep(0.0, top, UV.y)) * 0.18;
	float foot = (1.0 - smoothstep(0.0, 0.09, UV.y)) * 0.5;
	float a = clamp(wall + skirt + foot, 0.0, 1.0) * seen * (1.0 - smoothstep(0.8, 1.0, abs(x)));
	ALBEDO = tint * a;
	ALPHA = a;
}
