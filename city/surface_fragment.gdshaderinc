// The fragment stage of walls, roofs, roads and ground.

varying vec3 v_tint;
varying vec3 v_world;
varying vec3 v_right;  // directions of the map in world space
varying vec3 v_up;
varying vec3 v_face;
varying flat vec4 v_kind;  // layer, 1 for blended ground, bias, number of the room or building (-1: a street lamp)
varying float v_grass;
varying float v_low;

// What shines by itself at night.
vec3 night_light(int layer, vec2 uv, float spread, vec3 paint, float mask) {
	if (v_kind.w < -0.5) {
		return vec3(1.0, 0.74, 0.42) * 3.0;
	}
	// Street lamps, shops and traffic colour the feet of the walls.
	vec3 light = paint * vec3(1.0, 0.68, 0.40) * 0.16 * exp(-max(v_world.y, 0.0) * 0.09);
	if (layer >= FLAT_A && layer <= FLAT_OFFICE) {
		vec2 grid = uv * 4.0;
		vec2 cell = floor(grid);
		vec2 in_cell = fract(grid);
		float side = floor(v_face.x * 3.0) + 7.0 * floor(v_face.z * 3.0);
		float home = floor(v_kind.w * 997.0) + side;
		// An office lights whole floors, a house single rooms.
		float pick = layer == FLAT_OFFICE ? number(vec2(floor(cell.x / 3.0) + home, cell.y * 5.3)) : number(cell + vec2(home, home * 0.37));
		vec3 room = room_light(pick, layer == FLAT_OFFICE ? 0.30 : 0.40);
		float pane = step(0.10, in_cell.y) * step(in_cell.y, 0.76) * (1.0 - smoothstep(0.3, 0.6, mask));
		// Far away the windows are smaller than a pixel: show their average.
		float blur = smoothstep(0.5, 1.6, spread);
		room = mix(room, vec3(0.30, 0.25, 0.19), blur);
		light += room * pane * mix(0.35 + 2.2 * dot(paint, vec3(0.33)), 0.7, blur) * 0.85;
	} else if (layer == PANES && !(uv.x > 0.5 && uv.y < 0.5)) {
		light += room_light(v_kind.w, 0.42) * (0.35 + 2.4 * dot(paint, vec3(0.33))) * 0.9;
	} else if (layer == GOODS) {
		light += paint * vec3(1.0, 0.93, 0.80) * 1.25;
	}
	return light;
}

void fragment() {
	int layer = int(v_kind.x + 0.5);
	vec3 at = vec3(UV, float(layer));
	if (layer == WATER) {
		at.xy += vec2(TIME * 0.004, TIME * 0.002);
	}
	vec4 colour = texture(albedo_maps, at);
	vec3 paint = colour.rgb * mix(vec3(1.0), v_tint, colour.a);
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
	vec4 orm = texture(orm_maps, at);
	vec3 bump = texture(normal_maps, at).xyz * 2.0 - 1.0;
#else
	vec4 orm = vec4(1.0, 0.9, 0.0, 0.5);
	vec3 bump = vec3(0.0, 0.0, 1.0);
#endif
	float level = step(0.9, v_face.y);
	float broad = 0.5;
	if (level > 0.5) {
		broad = texture(orm_maps, vec3(v_world.xz * 0.011, float(ROOF))).a;
	}
	if (v_kind.y > 0.5) {  // soil that turns to grass, with ragged edges
		vec3 at2 = vec3(v_world.xz / 6.0, float(GRASS));
		vec4 green = texture(albedo_maps, at2);
		float share = smoothstep(-0.16, 0.16, v_grass * 1.3 - 0.15 - orm.a * 0.35 - broad * 0.65);
		paint = mix(paint, green.rgb * mix(vec3(1.0), v_tint, 0.6), share);
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
		orm = mix(orm, texture(orm_maps, at2), share);
		bump = mix(bump, texture(normal_maps, at2).xyz * 2.0 - 1.0, share);
#endif
	}
	if (level > 0.5 && layer != WATER) {
		paint *= 0.78 + 0.44 * broad;
	}
	// Walls are darker and dustier towards the street.
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	paint *= mix(0.72, 1.0, v_low);
#else
	paint *= mix(0.88, 1.0, v_low);
#endif

	float rough = orm.g;
	float wet = rain_intensity * mix(0.45, 1.0, level);
	paint *= 1.0 - 0.34 * wet * orm.g;
	rough = mix(rough, rough * 0.45, wet);
	bool holds = layer == ASPHALT || layer == PAVER || layer == DIRT || layer == CONCRETE || layer == ROOF;
	if (level > 0.5 && holds && puddle_level > 0.0) {
		// Water stands in the hollows only, so that most of the road stays a road.
		float hollow = texture(orm_maps, vec3(v_world.xz * vec2(0.057, 0.041) + 0.31, float(ROOF))).a;
		float deep = broad * 0.45 + hollow * 0.45 + orm.a * 0.10;
		float puddle = smoothstep(0.0, 0.12, puddle_level * 0.47 - deep) * (1.0 - v_grass);
		paint = mix(paint, paint * 0.55, puddle);
		rough = mix(rough, 0.03, puddle);
		vec2 rings = ripples(v_world.xz, TIME) * rain_intensity * 0.25;
		bump = normalize(mix(bump, vec3(rings, 1.0), puddle));
	}
	if (layer == WATER) {
		rough = mix(0.05, 0.9, smoothstep(0.3, 0.7, orm.g));
		bump.xy += ripples(v_world.xz, TIME) * rain_intensity * 0.2;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		// No reflections here, so tint the water with the sky at low angles.
		float glance = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		paint = mix(paint, vec3(0.45, 0.56, 0.64), pow(glance, 3.0) * 0.8);
#endif
	}
	if (night_level > 0.0) {
		EMISSION = night_light(layer, UV, max(fwidth(UV.x), fwidth(UV.y)) * 4.0, paint, colour.a) * night_level;
	}
	ALBEDO = paint;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
	NORMAL = normalize((VIEW_MATRIX * vec4(v_right * bump.x + v_up * bump.y + v_face * max(bump.z, 0.05), 0.0)).xyz);
	AO = orm.r * mix(0.8, 1.0, v_low);
	AO_LIGHT_AFFECT = 0.25;
	METALLIC = orm.b;
	SPECULAR = 0.4;
#endif
	ROUGHNESS = rough;
}
