shader_type sky;
render_mode disable_fog;

// A gradient, one or two reads of a cloud picture and a disc for the sun or the moon.
// It covers half the screen on an old GPU, so nothing here is worked out by loops.
// The horizon colour is the fog colour, so the far edge of the ground vanishes.
// There is no TIME here on purpose: a moving sky is drawn again into the reflections
// in every frame. WeatherSystem changes the values a few times a minute instead.
uniform vec3 top_color : source_color = vec3(0.28, 0.52, 0.80);
uniform vec3 horizon_color : source_color = vec3(0.75, 0.83, 0.88);

uniform sampler2D cloud_map : filter_linear_mipmap, repeat_enable, hint_default_black;
uniform float clouds = 0.0;        // 0 none, 0.4 fair weather, 1 closed monsoon cover
uniform float cloud_light = 1.0;
uniform vec3 disc_way = vec3(0.0, 1.0, 0.0);  // towards the sun or the moon
uniform vec3 disc_color : source_color = vec3(1.0, 0.96, 0.88);
uniform float disc = 0.0;          // 0 hides it
uniform float moon = 0.0;          // 1 when the disc is the moon
uniform float glow = 0.0;          // warm light round a low sun
uniform float haze = 0.0;          // light of the city on the night haze
uniform float stars = 0.0;
uniform float detail = 1.0;        // 0 on LOW

void sky() {
	float up = max(EYEDIR.y, 0.0);
	float h = min(up * 2.2, 1.0);
	float rise = h * (2.0 - h);
	vec3 colour = mix(horizon_color, top_color, rise);
	float near = dot(EYEDIR, disc_way);

	if (glow > 0.0) {  // the sunset side is brighter and redder, the other side pink
		float side = max(near * 0.5 + 0.5, 0.0);
		side *= side;
		vec3 fire = mix(vec3(1.0, 0.34, 0.10), vec3(1.0, 0.62, 0.28), side);
		colour += fire * glow * side * side * (1.0 - rise) * 0.55;
		colour += vec3(0.16, 0.05, 0.07) * glow * (1.0 - side) * (1.0 - abs(rise - 0.35)) * 0.5;
	}
	if (haze > 0.0) {
		float low = exp(-up * 5.5);
		colour += vec3(0.105, 0.066, 0.036) * haze * low * (0.8 + 0.2 * sin(EYEDIR.x * 3.0 + EYEDIR.z * 2.0));
	}
	float cover = 0.0;
	if (clouds > 0.0 && up > 0.01 && !AT_CUBEMAP_PASS) {
		vec2 at = EYEDIR.xz / (EYEDIR.y + 0.16);
		vec4 big = texture(cloud_map, at * 0.11);
		float fine = big.b;
		if (detail > 0.5) {
			fine = texture(cloud_map, at * 0.47 + 0.37).g;
		}
		float body = big.r * 0.72 + fine * 0.28;
		float edge = mix(0.80, 0.22, clouds);
		cover = smoothstep(edge, edge + mix(0.30, 0.5, clouds), body) * smoothstep(0.02, 0.22, up);
		// Thick parts are grey below, thin parts are bright, and a low sun colours them.
		float thick = smoothstep(edge + 0.1, edge + 0.6, body);
		vec3 bright = mix(horizon_color * 1.02 + 0.08, vec3(1.0, 0.99, 0.97), 0.55 * (1.0 - glow)) * cloud_light;
		bright += disc_color * glow * 0.55 * max(near, 0.0);
		vec3 dark = mix(horizon_color, top_color, 0.45) * mix(0.92, 0.62, clouds);
		vec3 puff = mix(bright, dark, thick * mix(0.55, 1.0, clouds));
		colour = mix(colour, puff, cover * mix(0.62, 0.92, clouds));
	} else if (AT_CUBEMAP_PASS && clouds > 0.6) {
		colour *= 0.93;
	}
	if (stars > 0.0 && detail > 0.5 && !AT_CUBEMAP_PASS) {
		// Only the brightest come through the haze of Dhaka.
		vec3 cell = floor(EYEDIR * 90.0);
		float pick = fract(sin(dot(cell, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
		vec3 off = fract(EYEDIR * 90.0) - 0.5;
		colour += vec3(0.75, 0.8, 0.9) * stars * step(0.9965, pick) * smoothstep(0.16, 0.0, dot(off, off) * 4.0) * rise * (1.0 - cover);
	}
	if (disc > 0.0) {
		float shown = disc * (1.0 - 0.85 * cover);
		float size = mix(0.99992, 0.99988, moon);
		float round_edge = smoothstep(size - 0.00004, size + 0.00002, near);
		float ring = pow(max(near, 0.0), mix(180.0, 420.0, moon));
		if (moon > 0.5) {
			vec4 face = texture(cloud_map, EYEDIR.xy * 7.0);
			colour = mix(colour, vec3(0.93, 0.92, 0.86) * (0.72 + 0.4 * face.g), round_edge * shown);
			colour += vec3(0.10, 0.11, 0.13) * ring * shown;
		} else {
			colour += disc_color * (round_edge * 5.0 + ring * 0.35 + ring * ring * ring * 0.3) * shown;
		}
	}
	COLOR = colour;
}
