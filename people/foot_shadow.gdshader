shader_type spatial;
render_mode skip_vertex_transform, unshaded, blend_mul, depth_draw_never, shadows_disabled, ambient_light_disabled, fog_disabled;
// Soft shade on the floor below a person, so that nobody seems to float.

uniform highp vec4 frames[30];
uniform float strength = 0.55;

void vertex() {
	int f = int(floor(COLOR.a)) * 3;
	vec4 p = MODEL_MATRIX * vec4(VERTEX, 1.0);
	highp vec3 world = vec3(dot(frames[f], p), dot(frames[f + 1], p), dot(frames[f + 2], p));
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	NORMAL = mat3(VIEW_MATRIX) * vec3(0.0, 1.0, 0.0);
}

void fragment() {
	float r = length(UV * 2.0 - 1.0);
	float dark = strength * smoothstep(1.0, 0.1, r);
	ALBEDO = vec3(1.0 - dark);
}
