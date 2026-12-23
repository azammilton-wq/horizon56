// Movement of cloth and cables. The air is never still, and a passing train pushes hard.
global uniform float train_wind;
global uniform vec3 train_position;

vec3 sway_offset(mat4 model, vec3 vertex, float weight) {
	if (weight <= 0.0) {
		return vec3(0.0);
	}
	vec3 world = (model * vec4(vertex, 1.0)).xyz;
	float near = exp(-distance(world, train_position) * 0.045);
	float t = TIME;
	float push = 0.12 + train_wind * near * 1.1;
	float a = sin(t * 1.7 + world.x * 0.9 + world.z * 0.7) + 0.5 * sin(t * 4.1 + world.z * 2.3 + world.y * 3.0);
	float b = sin(t * 2.3 + world.z * 0.8) + 0.4 * sin(t * 9.0 + world.y * 5.0) * train_wind * near;
	vec3 move = vec3(a, -0.18 * abs(a), b * 0.8) * push * weight;
	return transpose(mat3(model)) * move;
}
