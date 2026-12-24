shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, blend_add, fog_disabled;
// Lightning far away: the cloud lights up, and sometimes one sees the bolt.
uniform float flash = 0.0;
uniform float seed = 0.0;
uniform float bolt = 0.0;
uniform sampler2D clouds : filter_linear_mipmap, repeat_enable;

void vertex() {
	vec4 middle = VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0);
	middle.xy += (UV - 0.5) * vec2(1300.0, -760.0);
	POSITION = PROJECTION_MATRIX * middle;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	vec4 puff = texture(clouds, UV * vec2(0.5, 0.3) + seed);
	float body = max(1.0 - length(p * vec2(1.0, 1.3) - vec2(0.0, -0.35)), 0.0);
	vec3 light = vec3(0.62, 0.68, 0.95) * body * body * (0.35 + 1.1 * puff.r) * 1.2;
	float path = 0.0;
	float size = 0.16;
	float at = UV.y * 3.0 + seed * 9.0;
	for (int i = 0; i < 4; i++) {
		float k = floor(at);
		float a = fract(sin(k * 12.9 + float(i) * 3.7 + seed) * 43758.5);
		float b = fract(sin((k + 1.0) * 12.9 + float(i) * 3.7 + seed) * 43758.5);
		path += (mix(a, b, fract(at)) - 0.5) * size;
		at *= 2.3;
		size *= 0.55;
	}
	float line = smoothstep(0.012, 0.0, abs(p.x - path)) + 0.25 * smoothstep(0.07, 0.0, abs(p.x - path));
	light += vec3(0.9, 0.92, 1.0) * line * bolt * smoothstep(0.30, 0.42, UV.y) * smoothstep(0.97, 0.90, UV.y);
	ALBEDO = light * flash;
}
