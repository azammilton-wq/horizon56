shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, blend_premul_alpha, fog_disabled;
// The glow round a lamp, always turned to the camera. It is drawn without the scene
// fog and fades by its own rule, so a signal stays readable where walls have gone.
// COLOR: light. INSTANCE_CUSTOM: size in metres, smallest size on the screen, share
// that is left outside its beam, reach in fog.
uniform float strength = 1.0;
uniform float sight = 900.0;  // metres after which fog has taken two thirds

varying vec3 light;

void vertex() {
	vec3 at = MODEL_MATRIX[3].xyz;
	vec3 to_eye = CAMERA_POSITION_WORLD - at;
	float far = length(to_eye);
	float ahead = smoothstep(0.02, 0.35, dot(to_eye / max(far, 0.01), normalize(MODEL_MATRIX[2].xyz)));
	float size = max(INSTANCE_CUSTOM.x, far * INSTANCE_CUSTOM.y);
	vec4 middle = VIEW_MATRIX * vec4(at + to_eye / max(far, 0.01) * 0.25, 1.0);
	middle.xy += (UV - 0.5) * vec2(2.0, -2.0) * size;
	POSITION = PROJECTION_MATRIX * middle;
	light = COLOR.rgb * strength * mix(INSTANCE_CUSTOM.z, 1.0, ahead) * exp(-far / (sight * INSTANCE_CUSTOM.w));
	light *= smoothstep(1400.0, 900.0, far);
}

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	float a = max(1.0 - r, 0.0);
	float core = 1.0 - smoothstep(0.16, 0.34, r);
	ALBEDO = light * (a * a * a * 0.45 + core * 0.8);
	// The lamp itself covers bright fog, or a red one would turn pale by day.
	ALPHA = core * min(max(light.r, max(light.g, light.b)) * 1.5, 1.0) * 0.9;
}
