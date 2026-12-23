shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
// Every solid surface of the track and the stations. UV is in metres.
// COLOR.rgb tints, COLOR.a is baked shade (1 open, 0 hidden).
#include "res://track/shaders/weather.gdshaderinc"

uniform sampler2D tex_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_r : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_n : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D macro : filter_linear_mipmap, repeat_enable;
uniform float tile = 2.5;           // metres
uniform float relief = 0.0;         // parallax depth in metres, 0 is off
uniform float bump = 1.0;
uniform float detail_tile = 0.31;   // metres
uniform float detail_bump = 0.0;
uniform float macro_dirt = 0.25;    // large stains that hide the repeating
uniform float rough_scale = 1.0;
uniform float metal_scale = 1.0;
uniform float specular = 0.5;
uniform float porous = 1.0;         // how much rain darkens it
uniform float outdoor = 1.0;        // 0 under a roof

varying vec3 world;
varying float up;

void vertex() {
	COLOR.rgb = pow(COLOR.rgb, vec3(2.2));
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	up = normalize(MODEL_NORMAL_MATRIX * NORMAL).y;
}

void fragment() {
	vec2 uv = UV / tile;
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
	float near = 1.0 - smoothstep(9.0, 16.0, length(VERTEX));
	if (relief > 0.0 && near > 0.0) {
		// Walk down the height map until the view ray is below the surface.
		vec3 v = vec3(dot(VIEW, TANGENT), dot(VIEW, BINORMAL), dot(VIEW, NORMAL));
		float layers = mix(32.0, 16.0, clamp(v.z, 0.0, 1.0));
		vec2 run = -vec2(v.x, -v.y) / max(v.z, 0.18) * relief * near / tile / layers;
		vec2 gx = dFdx(uv);
		vec2 gy = dFdy(uv);
		float depth = 0.0;
		float hole = 1.0 - textureGrad(tex_a, uv, gx, gy).a;
		float hole_before = hole;
		for (float i = 0.0; i < layers && depth < hole; i += 1.0) {
			uv += run;
			depth += 1.0 / layers;
			hole_before = hole;
			hole = 1.0 - textureGrad(tex_a, uv, gx, gy).a;
		}
		float after = hole - depth;
		float before = hole_before - depth + 1.0 / layers;
		uv -= run * clamp(after / min(after - before, -1e-4), 0.0, 1.0);
	}
#endif
	vec4 base = texture(tex_a, uv);
	vec3 orm = texture(tex_r, uv).rgb;
	vec3 n = texture(tex_n, uv).rgb;
	vec3 big = texture(macro, world.xz * 0.043 + world.y * vec2(0.031, 0.047)).rgb;
	vec3 mid = texture(macro, world.zx * 0.21 + world.y * vec2(0.13, 0.19)).rgb;

	vec3 color = base.rgb * COLOR.rgb;
	color *= 1.0 + ((big.r - 0.5) * 1.6 + (mid.g - 0.5) * 0.9) * macro_dirt;
	float rough = clamp(orm.g * rough_scale + (mid.g - 0.5) * macro_dirt * 0.4, 0.02, 1.0);
	float shade = COLOR.a * orm.r;

	if (detail_bump > 0.0) {
		n.xy += (texture(detail_n, UV / detail_tile).xy - 0.5) * detail_bump;
	}
	float wet = rain_intensity * outdoor;
	color *= 1.0 - 0.45 * wet * porous;
	rough = mix(rough, rough * 0.45, wet * 0.8);
	vec3 normal = NORMAL;
	float pool = 0.0;
	if (puddle_level * outdoor > 0.0) {
		float low = big.b * 0.75 + (1.0 - base.a) * 0.18 + mid.b * 0.15;
		pool = smoothstep(0.98, 0.985, up) * smoothstep(0.0, 0.06, low - 0.95 + puddle_level * outdoor * 0.62);
	}
	NORMAL_MAP = n;
	NORMAL_MAP_DEPTH = bump * (1.0 - pool);
	if (pool > 0.0) {
		vec2 s = ripple_slope(world.xz, rain_intensity) * 0.35 * smoothstep(40.0, 10.0, length(VERTEX));
		normal = normalize(NORMAL + (VIEW_MATRIX * vec4(s.x, 0.0, s.y, 0.0)).xyz);
		NORMAL = normal;
		color *= 1.0 - 0.45 * pool;
		rough = mix(rough, 0.02, pool);
	}
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	// No light bounces here and often no shadows, so the baked shade also dims the sun.
	color *= mix(0.42, 1.0, shade);
#endif
	ALBEDO = color;
	float metal = orm.b * metal_scale * (1.0 - pool);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	metal *= 0.3;  // the lower levels have nothing for metal to reflect
#endif
	METALLIC = metal;
	ROUGHNESS = rough;
	SPECULAR = specular;
	AO = shade;
	AO_LIGHT_AFFECT = 0.15;
}
