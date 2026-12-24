shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, blend_add;
// Light without a lamp: the headlight beam in wet or misty air, and the light that
// falls from the train windows on the deck. COLOR is the light at that corner.
uniform float strength = 0.0;
uniform float beam = 0.0;  // 1 for the beam, which is soft at its outline

varying float edge;

void vertex() {
	edge = 1.0;
	if (beam > 0.5) {
		vec3 n = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
		vec3 v = normalize((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
		edge = abs(dot(n, v));
	}
}

void fragment() {
	float soft = beam > 0.5 ? edge * edge : smoothstep(0.0, 0.25, UV.x) * smoothstep(1.0, 0.75, UV.x)
			* smoothstep(0.0, 0.2, UV.y) * smoothstep(1.0, 0.3, UV.y);
	ALBEDO = COLOR.rgb * soft * strength;
}
