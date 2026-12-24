// Rain on glass. Works out drops, runs and the arcs that the wipers clear.
// `place` is on the glass in metres.
uniform float amount = 1.0;      // how hard it rains on the glass now
uniform float wetness = 1.0;     // how much is still on it; goes down slowly under a roof
uniform float clock = 0.0;       // seconds, only moves while the game does
uniform vec2 flow = vec2(0.0, -1.0);  // direction in which the drops run on the glass
uniform int wipers = 0;
uniform vec4 wiper_arm[3];       // pivot x and y, inner and outer reach
uniform vec2 wiper_arc[3];       // angle at rest and at the far end
uniform float wiper_period = 1.6;
uniform vec3 above : source_color = vec3(0.75, 0.79, 0.82);
uniform vec3 below : source_color = vec3(0.20, 0.21, 0.20);

float drop_hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

// Seconds since a wiper last passed here, or a long time.
float dry_for(vec2 p) {
	float since = 60.0;
	for (int i = 0; i < wipers; i++) {
		vec2 arm = p - wiper_arm[i].xy;
		float reach = length(arm);
		if (reach < wiper_arm[i].z || reach > wiper_arm[i].w) {
			continue;
		}
		float u = (atan(arm.y, arm.x) - wiper_arc[i].x) / (wiper_arc[i].y - wiper_arc[i].x);
		if (u < 0.0 || u > 1.0) {
			continue;
		}
		float pass = wiper_period * acos(1.0 - 2.0 * u) / 6.2831853;
		float t = mod(clock, wiper_period);
		since = min(since, min(mod(t - pass, wiper_period), mod(t + pass, wiper_period)));
	}
	return since;
}

// Slope of the water in xy and how much of the pixel it covers in z.
vec3 bead(vec2 p, vec2 centre, float r) {
	vec2 d = p - centre;
	float far = length(d) / max(r, 1e-5);
	float in_drop = smoothstep(1.0, 0.82, far);
	return vec3(d / max(r, 1e-5) * in_drop, in_drop);
}

vec3 water(vec2 p, float since, int layers) {
	vec3 all = vec3(0.0);
	float full = wetness * clamp(since * mix(0.03, 0.10, amount), 0.0, 1.0);
	// Standing beads in two sizes.
	for (int k = 0; k < layers; k++) {
		float cell = k == 0 ? 0.021 : 0.0105;
		vec2 q = p / cell + float(k) * 31.7;
		vec2 id = floor(q);
		float life = clock * (k == 0 ? 0.11 : 0.16) + drop_hash(id + 5.7);
		vec2 seed = id + floor(life) * 7.13;
		float r = drop_hash(seed + 1.3);
		if (drop_hash(seed) < full * (k == 0 ? 0.42 : 0.34)) {
			vec2 centre = (id + 0.22 + 0.56 * vec2(drop_hash(seed + 9.1), drop_hash(seed + 4.4)) - float(k) * 31.7) * cell;
			float grown = smoothstep(0.0, 0.05, fract(life)) * smoothstep(1.0, 0.9, fract(life));
			vec2 d = p - centre;
			// Beads hang a little along the way they will run.
			float along = dot(d, flow);
			vec2 bent = d - flow * along * 0.28;
			all += bead(bent, vec2(0.0), cell * mix(0.10, 0.36, r * r * r) * grown);
		}
	}
	// Drops that run, each leaving a wet track behind.
	vec2 across = vec2(-flow.y, flow.x);
	vec2 q = vec2(dot(p, across), dot(p, flow));
	float lane = floor(q.x / 0.034);
	float pick = drop_hash(vec2(lane, 3.0));
	float span = 0.62;
	float t = clock * mix(0.16, 0.42, pick) + pick * 13.0;
	float turn = floor(t + q.y * 0.0);
	float seed = drop_hash(vec2(lane, turn));
	// It creeps, stops and slips on.
	float f = fract(t);
	float head = (f + 0.10 * sin(f * 25.0 + pick * 9.0)) * span * 2.4 - span * 0.4 + pick * 0.3;
	float phase = mod(q.y + pick * 0.7, span * 2.4);
	float wander = 0.006 * sin(q.y * 38.0 + seed * 30.0) + (seed - 0.5) * 0.014;
	float x = q.x - (lane + 0.5) * 0.034 - wander;
	if (seed < 0.75 * amount * wetness * step(0.35, since)) {
		float behind = head - phase;
		vec3 drop = bead(vec2(x, (phase - head) * 0.75), vec2(0.0), 0.0072);
		vec2 slope = across * drop.x + flow * drop.y;
		all += vec3(slope, drop.z);
		float track = smoothstep(0.0048, 0.0015, abs(x)) * smoothstep(0.0, 0.02, behind) * smoothstep(0.34, 0.05, behind);
		all += vec3(across * x / 0.0048 * track * 0.6, track * 0.55);
	}
	all.z = clamp(all.z, 0.0, 1.0);
	return all;
}
