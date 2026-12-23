// Rain on outdoor surfaces. rain_intensity darkens porous material, puddle_level fills the
// low places with still water and draws ripples on it. Both are 0 in dry weather.
global uniform float rain_intensity;
global uniform float puddle_level;

float hash12(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

// Slope of rings that spread from random points, one drop in every cell.
vec2 ripple_slope(vec2 p, float amount) {
	vec2 slope = vec2(0.0);
	for (int layer = 0; layer < 2; layer++) {
		vec2 q = p * (layer == 0 ? 5.0 : 7.3) + float(layer) * 17.7;
		vec2 cell = floor(q);
		float phase = TIME * (layer == 0 ? 1.1 : 1.45) + hash12(cell) * 9.0;
		float age = fract(phase);
		vec2 centre = vec2(hash12(cell + floor(phase) * 1.7), hash12(cell + 41.3 - floor(phase) * 2.3)) * 0.4 + 0.3;
		vec2 d = fract(q) - centre;
		float r = length(d);
		float ring = sin((r - age * 0.45) * 60.0) * smoothstep(0.09, 0.0, abs(r - age * 0.45 + 0.05));
		slope += d / max(r, 0.001) * ring * (1.0 - age) * step(hash12(cell + 3.1), amount);
	}
	return slope;
}
