shader_type sky;
render_mode disable_fog;

// Two blends and nothing else, because this covers half the screen on an old GPU.
// The horizon colour is the fog colour, so the far edge of the ground vanishes.
uniform vec3 top_color : source_color = vec3(0.28, 0.52, 0.80);
uniform vec3 horizon_color : source_color = vec3(0.75, 0.83, 0.88);

void sky() {
	float h = clamp(EYEDIR.y * 2.2, 0.0, 1.0);
	COLOR = mix(horizon_color, top_color, h * (2.0 - h));
}
