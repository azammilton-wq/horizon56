shader_type spatial;
render_mode cull_disabled, blend_mix, depth_draw_never, shadows_disabled;
// Frosted polycarbonate in the roof: glows with the sky behind it and lets the sun through.
uniform sampler2D macro : filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(0.80, 0.93, 0.95, 0.55);

void fragment() {
	float dirt = texture(macro, UV * 0.11).g;
	vec3 color = tint.rgb * (1.0 - 0.35 * smoothstep(0.5, 0.85, dirt));
	ALBEDO = color;
	BACKLIGHT = color * 0.85;
	ROUGHNESS = 0.35;
	SPECULAR = 0.4;
	ALPHA = tint.a + 0.3 * smoothstep(0.5, 0.85, dirt);
}
