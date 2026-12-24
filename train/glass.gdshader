shader_type spatial;
render_mode cull_back, depth_draw_never;
// Tinted window seen from outside: dark when looked at squarely, sky when looked
// at along the car. From inside it is not drawn, so the view out stays clear.

uniform vec3 tint : source_color = vec3(0.035, 0.05, 0.05);
uniform float density : hint_range(0.0, 1.0) = 0.62;
uniform vec3 sky : source_color = vec3(0.62, 0.75, 0.88);
uniform vec3 land : source_color = vec3(0.20, 0.21, 0.20);

global uniform float night_level;

void fragment() {
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	// At night the lit inside shows and there is no sky to mirror.
	float mirror = (0.05 + 0.75 * pow(1.0 - facing, 3.5)) * (1.0 - 0.75 * night_level);
	vec3 ray = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, NORMAL), 0.0)).xyz;
	vec3 seen = mix(land, sky, smoothstep(-0.06, 0.10, ray.y));
	float cover = mix(density * (1.0 - 0.62 * night_level), 1.0, mirror);
	ALBEDO = mix(tint, seen, clamp(mirror / cover, 0.0, 1.0));
	ALPHA = cover;
	ROUGHNESS = 0.04;
	METALLIC = 0.0;
	SPECULAR = 0.7;
}
