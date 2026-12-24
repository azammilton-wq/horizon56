shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, blend_premul_alpha, fog_disabled;
// Falling rain. Every quad is one drop. The drops fill a box that moves with the
// camera, but each stays where it is in the world and falls there, so one drives
// through them. VERTEX is the place in the box, 0 to 1. UV2.x picks near or far drops,
// UV2.y is a random number.
#include "shelter.gdshaderinc"

uniform float amount = 1.0;
uniform vec3 fall = vec3(1.2, -9.0, 0.6);     // metres a second
uniform vec3 camera_speed = vec3(0.0);
uniform vec3 tint : source_color = vec3(0.72, 0.76, 0.80);
uniform float strength = 0.30;
uniform vec3 beam_at;
uniform vec3 beam_way = vec3(0.0, 0.0, -1.0);
uniform float beam = 0.0;
uniform float ground_y = 0.0;

varying float seen;
varying vec3 light;

void vertex() {
	float layer = UV2.x;
	float size = mix(9.0, 38.0, layer);
	vec3 eye = CAMERA_POSITION_WORLD;
	vec3 middle = eye + CAMERA_DIRECTION_WORLD * size * 0.38;
	vec3 at = VERTEX * size + fall * (0.9 + 0.2 * UV2.y) * mod(TIME, 1800.0);
	at = mod(at - middle + size * 0.5, size) + middle - size * 0.5;
	float far = distance(at, eye);
	vec3 way = fall - camera_speed;
	float speed = max(length(way), 0.1);
	way /= speed;
	bool gone = UV2.y > amount || at.y < ground_y || under_roof(at) || in_train(at);
	if (gone) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
		seen = 0.0;
		light = vec3(0.0);
	} else {
		// Never thinner than about a pixel and a half, or it would flicker away.
		float pixel = 2.0 * far / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
		float wide = max(0.0028, pixel * 0.75);
		vec3 side = normalize(cross(way, at - eye) + vec3(0.0001, 0.0, 0.0));
		float longer = clamp(speed * 0.028, 0.15, 0.75);
		vec3 world = at + side * (UV.x - 0.5) * 2.0 * wide - way * (UV.y - 0.5) * longer;
		POSITION = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(world, 1.0));
		seen = strength * smoothstep(0.5, 1.6, far) * (1.0 - smoothstep(size * 0.42, size * 0.62, far));
		light = tint;
		if (beam > 0.0) {
			vec3 from = at - beam_at;
			float reach = length(from);
			float inside = smoothstep(0.90, 0.985, dot(from / max(reach, 0.01), beam_way));
			light += vec3(1.0, 0.95, 0.84) * inside * beam * 9.0 / (4.0 + reach * 0.5);
		}
	}
}

void fragment() {
	float across = 1.0 - abs(UV.x * 2.0 - 1.0);
	float along = smoothstep(0.0, 0.35, UV.y) * smoothstep(1.0, 0.75, UV.y);
	float a = seen * across * along;
	ALBEDO = light * a;
	ALPHA = a;
}
