class_name GraphicsQuality
extends RefCounted
## Graphics levels. LOW, MEDIUM and HIGH run on the Compatibility renderer.
## ULTRA needs the Forward+ renderer (Vulkan), which Godot picks at start-up,
## so moving to or from ULTRA saves the choice and needs an app restart.
## A device without Vulkan falls back to Compatibility; level() then says HIGH.

enum Level { LOW, MEDIUM, HIGH, ULTRA }

const FILE := "user://graphics.cfg"  # also application/config/project_settings_override
const NAMES: PackedStringArray = ["Low", "Medium", "High", "Ultra"]


static func is_forward_plus() -> bool:
	return RenderingServer.get_current_rendering_method() == "forward_plus"


static func saved_level() -> int:
	var c := ConfigFile.new()
	if c.load(FILE) != OK:
		return Level.LOW if OS.has_feature("mobile") else Level.MEDIUM
	return clampi(int(c.get_value("metro", "level", Level.LOW)), Level.LOW, Level.ULTRA)


## The level really in use, after any fallback.
static func level() -> int:
	return mini(saved_level(), Level.ULTRA if is_forward_plus() else Level.HIGH)


## Saves the level. Returns true when a restart is needed for it to take effect.
static func save_level(new_level: int) -> bool:
	var ultra := new_level == Level.ULTRA
	var method := "forward_plus" if ultra else "gl_compatibility"
	var c := ConfigFile.new()
	c.set_value("metro", "level", new_level)
	c.set_value("rendering", "renderer/rendering_method", method)
	c.set_value("rendering", "renderer/rendering_method.mobile", method)
	c.set_value("rendering", "lights_and_shadows/directional_shadow/size", 8192 if ultra else 2048)
	c.set_value("rendering", "lights_and_shadows/directional_shadow/size.mobile", 4096 if ultra else 1024)
	c.save(FILE)
	return ultra != is_forward_plus()


## Sets up the environment, sun and camera for a level. Safe to call again.
static func apply(level_now: int, env: Environment, sun: DirectionalLight3D, camera: Camera3D, viewport: Viewport) -> void:
	var ultra := level_now == Level.ULTRA and is_forward_plus()
	# AgX needs the wide range of Forward+. On Compatibility it turns white paint grey.
	if ultra:
		env.tonemap_mode = Environment.TONE_MAPPER_AGX
	else:
		env.tonemap_mode = Environment.TONE_MAPPER_FILMIC if level_now >= Level.MEDIUM else Environment.TONE_MAPPER_LINEAR
	env.tonemap_white = 1.0 if level_now == Level.LOW else 4.0
	env.adjustment_enabled = level_now >= Level.MEDIUM
	env.adjustment_color_correction = _humid_lut() if level_now >= Level.MEDIUM else null
	env.glow_enabled = level_now >= Level.HIGH
	env.glow_intensity = 0.5
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.1
	env.ssao_enabled = level_now >= Level.HIGH
	env.ssao_radius = 1.2
	env.ssao_intensity = 1.6
	# Covered areas need fill. ULTRA takes it from the sky and bounced light,
	# the other levels from a flat colour that shadows make look darker on HIGH.
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY if ultra else Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_energy = [0.55, 0.6, 0.8, 1.0][level_now]
	env.tonemap_agx_contrast = 1.35

	sun.shadow_enabled = level_now >= Level.HIGH
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if ultra else DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 110.0 if ultra else 60.0
	sun.directional_shadow_blend_splits = ultra
	sun.light_angular_distance = 0.5 if ultra else 0.0

	viewport.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X, Viewport.MSAA_2X][level_now]
	viewport.positional_shadow_atlas_size = 2048 if ultra else 0

	env.sdfgi_enabled = ultra
	env.ssr_enabled = ultra
	env.ssil_enabled = ultra
	env.volumetric_fog_enabled = ultra
	if not ultra:
		camera.attributes = null
		return
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.sdfgi_use_occlusion = true
	env.sdfgi_bounce_feedback = 0.5
	env.sdfgi_energy = 1.5
	env.sdfgi_cascades = 4
	env.sdfgi_min_cell_size = 0.2
	env.ssr_max_steps = 64
	env.volumetric_fog_density = 0.0012
	env.volumetric_fog_albedo = Color(0.93, 0.90, 0.84)
	env.volumetric_fog_anisotropy = 0.6
	env.volumetric_fog_length = 160.0
	sun.light_volumetric_fog_energy = 1.6
	# Auto exposure gives the eye adaptation from dark station to bright sun.
	var a := CameraAttributesPractical.new()
	a.auto_exposure_enabled = true
	a.auto_exposure_scale = 0.35
	a.auto_exposure_speed = 0.8
	a.auto_exposure_min_sensitivity = 60.0
	a.auto_exposure_max_sensitivity = 260.0
	camera.attributes = a


## Slightly warm, humid look: lifted warm shadows, soft highlights.
static func _humid_lut() -> ImageTexture3D:
	const N := 17
	var slices: Array[Image] = []
	for b in N:
		var im := Image.create(N, N, false, Image.FORMAT_RGB8)
		for g in N:
			for r in N:
				var c := Vector3(r, g, b) / float(N - 1)
				var luma := c.dot(Vector3(0.2126, 0.7152, 0.0722))
				c = Vector3.ONE * luma + (c - Vector3.ONE * luma) * 1.06
				c += Vector3(0.018, 0.010, -0.004) * (1.0 - luma)
				c *= Vector3(1.015, 1.0, 0.965)
				im.set_pixel(r, g, Color(clampf(c.x, 0, 1), clampf(c.y, 0, 1), clampf(c.z, 0, 1)))
		slices.append(im)
	var t := ImageTexture3D.new()
	t.create(Image.FORMAT_RGB8, N, N, N, false, slices)
	return t
