shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
// Drops on the glass for HIGH and ULTRA: each bends the real picture behind it.
#include "drops.gdshaderinc"

uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_linear_mipmap;
varying vec2 place;

void vertex() {
	place = UV;
}

void fragment() {
	float since = dry_for(place);
	vec3 w = water(place, since, 2);
	// The wiper leaves a thin film that dries within a moment.
	float film = smoothstep(0.35, 0.0, since) * wetness * 0.16;
	vec2 bend = w.xy * vec2(-0.075, 0.095);
	vec3 seen = textureLod(screen, clamp(SCREEN_UV + bend + vec2(film * 0.012), 0.002, 0.998), film * 9.0).rgb;
	float rim = dot(w.xy, w.xy);
	seen *= 1.0 - 0.45 * smoothstep(0.45, 1.0, rim);
	float glint = smoothstep(0.22, 0.0, distance(w.xy, vec2(-0.35, 0.55)));
	ALBEDO = seen + above * glint * 0.35;
	ALPHA = clamp(w.z * 0.95 + film, 0.0, 1.0);
}
