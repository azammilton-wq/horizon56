shader_type canvas_item;
// Lens pass for HIGH and ULTRA, drawn under the driver's desk. Works on every renderer.
uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_linear;
uniform float aberration = 0.0012;
uniform float grain = 0.025;
uniform float haze = 0.0;      // hot track shimmer, 0 to 1
uniform float streak = 0.0;    // horizontal flare from bright lamps, 0 to 1
uniform float horizon = 0.45;

float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }

void fragment() {
	vec2 uv = SCREEN_UV;
	float band = smoothstep(0.10, 0.0, abs(uv.y - horizon - 0.04));
	uv.x += sin(uv.y * 420.0 + TIME * 7.0) * 0.0011 * haze * band;
	vec2 d = (uv - 0.5) * dot(uv - 0.5, uv - 0.5) * 4.0 * aberration;
	vec3 c = vec3(texture(screen, uv + d).r, texture(screen, uv).g, texture(screen, uv - d).b);
	if (streak > 0.0) {
		vec3 s = vec3(0.0);
		for (int i = -6; i <= 6; i++) {
			vec3 k = texture(screen, uv + vec2(float(i) * 0.018, 0.0)).rgb;
			s += max(k - 0.92, 0.0) * (1.0 - abs(float(i)) / 7.0);
		}
		c += s * vec3(0.55, 0.75, 1.0) * streak;
	}
	float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));
	c += (hash(FRAGCOORD.xy + fract(TIME) * 61.0) - 0.5) * grain * (1.0 - smoothstep(0.0, 0.6, luma));
	COLOR = vec4(c, 1.0);
}
