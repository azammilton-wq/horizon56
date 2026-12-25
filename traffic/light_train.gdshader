shader_type spatial;
// A whole computer train in one material, so that it costs one draw call per kind of car.
// COLOR.a says what a surface is, see LightCar.Kind. INSTANCE_CUSTOM: x 1 for the leading
// car and 2 for the last one, y how far the doors are open, z which side they open on
// (-1 left, 1 right), w 1 for a car with a pantograph.

global uniform float night_level;
uniform sampler2D sheet : source_color, filter_linear_mipmap;
uniform vec3 leaf : source_color = vec3(0.68, 0.69, 0.70);
uniform vec3 edge : source_color = vec3(0.86, 0.1, 0.1);
uniform vec3 sky : source_color = vec3(0.62, 0.75, 0.88);
uniform vec3 land : source_color = vec3(0.20, 0.21, 0.20);

varying flat vec4 car;

void vertex() {
	car = INSTANCE_CUSTOM;
	if (COLOR.a < 0.05 && car.w < 0.5) {
		VERTEX = vec3(0.0, 3.0, 0.0);
	}
}

void fragment() {
	float kind = COLOR.a;
	vec3 inside = vec3(0.95, 0.90, 0.78) * (0.22 + 0.55 * night_level);
	bool glass = kind > 0.7 && kind < 0.9;
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.55;
	METALLIC = 0.0;
	SPECULAR = 0.5;
	if (kind > 0.5 && kind < 0.7) {
		// A pair of door leaves. UV is -1 to 1 across and 0 to 1 up, UV2.x the side.
		float open = UV2.x * car.z > 0.0 ? car.y * 0.94 : 0.0;
		float u = abs(UV.x) - open;
		float up = UV.y;
		if (u < 0.0) {
			ALBEDO = vec3(0.10);
			EMISSION = inside * mix(0.55, 1.0, up);
		} else if (u > 0.20 && u < 0.76 && up > 0.44 && up < 0.92) {
			glass = true;
			ALBEDO = vec3(0.03, 0.04, 0.04);
		} else {
			ALBEDO = u < 0.045 ? vec3(0.03) : u < 0.10 ? edge : leaf * (0.82 + 0.18 * up);
		}
	} else if (kind > 0.3 && kind < 0.5) {
		ALBEDO = texture(sheet, UV).rgb;
		ROUGHNESS = 0.4;
	} else if (kind > 0.05 && kind < 0.3) {
		// White lamps in front, red ones behind.
		bool white = kind > 0.15;
		bool lit = white ? abs(car.x - 1.0) < 0.5 : abs(car.x - 2.0) < 0.5;
		ALBEDO = vec3(0.3);
		EMISSION = lit ? (white ? vec3(1.0, 0.97, 0.9) * 8.0 : vec3(1.0, 0.03, 0.02) * 5.0) : vec3(0.0);
	}
	if (glass) {
		float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		float mirror = (0.05 + 0.75 * pow(1.0 - facing, 3.5)) * (1.0 - 0.75 * night_level);
		vec3 ray = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, NORMAL), 0.0)).xyz;
		ALBEDO = vec3(0.03, 0.045, 0.045);
		// The front window belongs to the dark cab. The saloon has its bench below the window.
		vec3 behind = COLOR.r > 0.5 ? vec3(0.01) : inside * (kind > 0.75 ? 0.15 + 0.75 * night_level : 0.1 + 0.5 * night_level);
		if (kind > 0.75 && COLOR.r < 0.5) {
			behind *= mix(vec3(0.30, 0.62, 0.10), vec3(1.0), step(0.32, UV.y));
			behind *= 0.8 + 0.2 * UV.y;
		}
		if (kind < 0.75) {
			behind = inside * (0.1 + 0.5 * night_level);
		}
		EMISSION = mix(behind, mix(land, sky, smoothstep(-0.06, 0.10, ray.y)), mirror);
		ROUGHNESS = 0.1;
	}
}
