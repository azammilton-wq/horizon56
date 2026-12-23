shader_type fog;
// Drifting dust inside stations, so sunbeams through the roof become visible. ULTRA only.
uniform sampler3D noise : repeat_enable;
uniform float density = 0.05;

void fog() {
	float n = texture(noise, WORLD_POSITION * 0.045 + vec3(0.012, 0.004, 0.009) * TIME).r;
	DENSITY = density * smoothstep(0.35, 0.8, n) * smoothstep(0.0, 0.25, -SDF / max(SIZE.y, 0.01));
	ALBEDO = vec3(0.95, 0.91, 0.83);
}
