shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
// Drops on the glass, seen from inside, for the lower levels: each is light at the
// foot and dark at the top, as a real drop shows the world upside down.
#include "drops.gdshaderinc"

varying vec2 place;

void vertex() {
	place = UV;
}

void fragment() {
	vec3 w = water(place, dry_for(place), 1);
	if (w.z < 0.02) {
		discard;
	}
	float up = clamp(w.y * 0.5 + 0.5, 0.0, 1.0);
	vec3 seen = mix(above, below, smoothstep(0.15, 0.85, up));
	float glint = smoothstep(0.25, 0.0, distance(w.xy, vec2(-0.35, 0.55)));
	ALBEDO = seen + above * glint * 0.6;
	ALPHA = w.z * 0.62;
}
