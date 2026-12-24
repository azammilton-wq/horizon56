class_name WeatherSystem
extends Node3D
## Hour and weather: sky, sun, moon, fog, rain and the lights of the night.
##
## Call order: setup() once, then set_trip() at the start of a trip, apply() after every
## GraphicsQuality.apply(), and update_from() in every frame.
##
## main and GraphicsQuality own the base look, a clear morning. This class keeps that
## base and lays the weather over it, so their numbers may change without a change here.
## By day in clear weather everything is back at the base.

## The sky flashes; thunder should follow after distance_m / 340 seconds.
signal lightning(distance_m: float)

## How much faster than the trip clock the hour moves.
const HOUR_RATE := 1.0
## The look follows the hour in steps, because a changed sky is drawn into the reflections again.
const LOOK_SECONDS: Array[float] = [12.0, 6.0, 4.0, 4.0]
const PUDDLES := 0.85
const GRIP_RAIN := 0.8
## A change of night_level above this renews the mirrors.
const MIRROR_STEP := 0.25
const NIGHT_EXPOSURE := 1.2
const ULTRA_NIGHT := 0.6

## 1 dry, less on wet rails.
var grip := 1.0
## True when headlights and lamps should be on.
var is_dark := false
## The hour now, 0 to 24.
var hour := 8.17
var weather: int = TripSetup.Weather.CLEAR
## The look in use: see WeatherLook.at().
var look := {}

var _route: RouteData
var _env: Environment
var _sun: DirectionalLight3D
var _sky: ShaderMaterial
var _lens: ShaderMaterial
var _level := 0
## Base value and last value written, for everything that this class changes in shared objects.
var _base := {}
var _written := {}
var _since_look := 0.0
var _patch := 0.5
var _rain: RainEffects
var _night: NightLights
var _bolt: MeshInstance3D
var _bolt_material: ShaderMaterial
var _rng := RandomNumberGenerator.new()
var _next_flash := 8.0
var _flash_age := INF
var _flash_power := 0.0
var _train: TrainView
var _track: Track
var _city: Node
var _mirror_night := 0.0


func setup(route: RouteData, env: Environment, sun: DirectionalLight3D, sky: ShaderMaterial, lens: ShaderMaterial) -> void:
	_route = route
	_env = env
	_sun = sun
	_sky = sky
	_lens = lens
	_sky.set_shader_parameter("cloud_map", load("res://weather/textures/clouds.webp"))
	for part: Array in [["sky_top", "top_color", Color(0.28, 0.52, 0.80)], ["sky_low", "horizon_color", Color(0.75, 0.83, 0.88)]]:
		var given: Variant = sky.get_shader_parameter(part[1])
		_base[part[0]] = given if given != null else part[2]
	_rain = RainEffects.new()
	_rain.name = "Rain"
	_rain.visible = false
	add_child(_rain)
	_rain.setup(route)
	_night = NightLights.new()
	_night.name = "NightLights"
	add_child(_night)
	_night.setup(route)
	_look_again()


## Chooses hour and weather for a new trip. The change shows at once.
func set_trip(new_hour: float, new_weather: int) -> void:
	hour = fposmod(new_hour, 24.0)
	weather = new_weather
	_rng.seed = hash([roundi(new_hour * 60.0), new_weather])
	_next_flash = _rng.randf_range(5.0, 12.0)
	_flash_age = INF
	_find_scene()
	_look_again()
	if _env != null:
		apply(_level)
	_rain.reset(look.rain)


## Lays hour and weather over the base look of a graphics level.
func apply(level: int) -> void:
	_level = level
	_find_scene()
	if look.rain > 0.0:
		_rain.prepare(level, _train)
	_night.prepare(level, _track, _train, _city)
	_make_bolt()
	_write_look()


## Moves the hour, the drops and the lamps. Call it in every frame.
func update_from(sim: TrainSim, camera: Camera3D, view: int, delta: float) -> void:
	if camera == null:
		return
	hour = fposmod(hour + delta * HOUR_RATE / 3600.0, 24.0)
	_since_look += delta
	if weather == TripSetup.Weather.FOG:
		# Fog lies in banks along the line.
		_patch = 0.5 + 0.5 * sin(sim.position_m * 0.0041) * cos(sim.position_m * 0.0017 + 1.0)
		_write_fog()
	if _since_look >= LOOK_SECONDS[_level]:
		_look_again()
		_write_look()
	_rain.update_from(sim, camera, view, delta, look.night)
	_night.update_from(sim, camera, view)
	_flash(camera, delta)
	_renew_mirrors()


# --- The look ---

func _look_again() -> void:
	_since_look = 0.0
	if _env != null:
		_read_base()
	look = WeatherLook.at(hour, weather, _base)
	is_dark = look.night > 0.35 or look.rain > 0.5 or look.fog > 0.5
	grip = lerpf(1.0, GRIP_RAIN, look.rain)


## A value that differs from what was last written here is a new base from outside.
func _read_base() -> void:
	_take("sun_turn", _sun.rotation_degrees)
	_take("sun_colour", _sun.light_color)
	_take("sun_energy", _sun.light_energy)
	_take("sun_shadow", _sun.shadow_enabled)
	_take("ambient_colour", _env.ambient_light_color)
	_take("ambient_energy", _env.ambient_light_energy)
	_take("fog_colour", _env.fog_light_color)
	_take("fog_begin", _env.fog_depth_begin)
	_take("fog_end", _env.fog_depth_end)
	_take("exposure", _env.tonemap_exposure)
	_take("volume_density", _env.volumetric_fog_density)
	_take("volume_albedo", _env.volumetric_fog_albedo)
	_take("glow_threshold", _env.glow_hdr_threshold)
	_take("glow_bloom", _env.glow_bloom)
	var haze: Variant = _lens.get_shader_parameter("haze") if _lens != null else null
	_take("lens_haze", haze if haze != null else 0.0)
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	var eye := camera.attributes as CameraAttributesPractical if camera != null else null
	if eye != null and eye.auto_exposure_enabled:
		_take("eye_most", eye.auto_exposure_max_sensitivity)
		_take("eye_least", eye.auto_exposure_min_sensitivity)


func _take(name: String, now: Variant) -> void:
	if not _base.has(name) or not _same(now, _written.get(name)):
		_base[name] = now


static func _same(a: Variant, b: Variant) -> bool:
	if b == null:
		return false
	if a is float:
		return is_equal_approx(a, b)
	if a is Color or a is Vector3:
		return a.is_equal_approx(b)
	return a == b


func _write_look() -> void:
	_read_base()
	look = WeatherLook.at(hour, weather, _base)
	var night: float = look.night

	_sun.rotation_degrees = _put("sun_turn", look.sun_turn)
	_sun.light_color = _put("sun_colour", look.sun_colour)
	_sun.light_energy = _put("sun_energy", _base.sun_energy * look.sun_power)
	_sun.shadow_enabled = _put("sun_shadow", _base.sun_shadow and look.sun_shadow)
	_env.ambient_light_color = _put("ambient_colour", look.ambient_colour)
	# Light taken from the sky is already darker at night.
	var from_sky := _env.ambient_light_source == Environment.AMBIENT_SOURCE_SKY
	var ambient: float = lerpf(1.9, 1.0, look.day) if from_sky else look.ambient
	if _level == GraphicsQuality.Level.ULTRA and not from_sky:
		ambient *= lerpf(ULTRA_NIGHT, 1.0, look.day)  # auto exposure brightens it as well
	_env.ambient_light_energy = _put("ambient_energy", _base.ambient_energy * ambient)
	_env.tonemap_exposure = _put("exposure", _base.exposure * lerpf(1.0, NIGHT_EXPOSURE, night))
	_env.volumetric_fog_density = _put("volume_density", _base.volume_density * (1.0 + 1.5 * look.rain + 4.0 * look.fog + 0.5 * night))
	_env.volumetric_fog_albedo = _put("volume_albedo", (_base.volume_albedo as Color).lerp(Color(0.85, 0.87, 0.9), look.rain))
	_env.glow_hdr_threshold = _put("glow_threshold", lerpf(_base.glow_threshold, 0.85, night))
	_env.glow_bloom = _put("glow_bloom", _base.glow_bloom + 0.02 * night)
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	var eye := camera.attributes as CameraAttributesPractical if camera != null else null
	if eye != null and eye.auto_exposure_enabled and _base.has("eye_most"):
		# The eye must not turn night into day.
		# The lower limit is the darkest picture that the eye still brightens fully.
		eye.auto_exposure_max_sensitivity = _put("eye_most", _base.eye_most)
		eye.auto_exposure_min_sensitivity = _put("eye_least", lerpf(_base.eye_least, _base.eye_most * 0.9, night))
	if _lens != null:
		# The hot shimmer over the track needs sun.
		_lens.set_shader_parameter("haze", _put("lens_haze", _base.lens_haze * look.day * (1.0 - look.rain) * (1.0 - look.fog)))
		_lens.set_shader_parameter("streak", 0.22 * night)

	var way := Basis.from_euler(Vector3(deg_to_rad(look.disc_turn.x), deg_to_rad(look.disc_turn.y), 0.0)).z
	for item: Array in [["top_color", look.sky_top], ["horizon_color", look.sky_low], ["clouds", look.clouds],
			["cloud_light", look.cloud_light], ["disc_way", way], ["disc_color", look.sun_colour], ["disc", look.disc],
			["moon", look.moon], ["glow", look.glow], ["haze", look.haze], ["stars", look.stars],
			["detail", 0.0 if _level == GraphicsQuality.Level.LOW else 1.0]]:
		# Only real changes, because each one draws the reflections again.
		if _sky.get_shader_parameter(item[0]) != item[1]:
			_sky.set_shader_parameter(item[0], item[1])

	RenderingServer.global_shader_parameter_set(&"night_level", night)
	RenderingServer.global_shader_parameter_set(&"rain_intensity", look.rain)
	RenderingServer.global_shader_parameter_set(&"puddle_level", look.rain * PUDDLES)
	_write_fog()
	_night.set_look(look, _env.fog_depth_end * 0.62)
	_rain.set_tint(_fog_colour(), look.day)
	_tell_stations(night)


func _write_fog() -> void:
	var span := WeatherLook.fog_range(look, _base, _patch)
	_env.fog_depth_begin = _put("fog_begin", span.x)
	_env.fog_depth_end = _put("fog_end", span.y)
	_env.fog_light_color = _put("fog_colour", _fog_colour())


## The colour of the sky at the horizon, with the glow of the city in it, so that far things vanish into it.
func _fog_colour() -> Color:
	var clear_day: bool = look.day >= 1.0 and look.rain + look.fog == 0.0 and look.gold == 0.0
	if clear_day:
		return _base.fog_colour
	var low: Color = look.sky_low.srgb_to_linear()
	low += Color(0.105, 0.066, 0.036, 0.0) * look.haze * 0.85
	low += Color(1.0, 0.48, 0.19, 0.0) * look.glow * 0.10
	return low.linear_to_srgb()


func _put(name: String, value: Variant) -> Variant:
	_written[name] = value
	return value


## The daylight lamps under the frosted roofs go out at night, and the mirrors look again.
func _tell_stations(night: float) -> void:
	for node in get_tree().get_nodes_in_group("roof_daylight") if is_inside_tree() else []:
		var light := node as OmniLight3D
		if not light.has_meta("day_energy"):
			light.set_meta("day_energy", light.light_energy)
			light.set_meta("day_colour", light.light_color)
		light.light_energy = light.get_meta("day_energy") * lerpf(1.0, 0.15, night) * (1.0 - 0.3 * maxf(look.rain, look.fog))
		light.light_color = (light.get_meta("day_colour") as Color).lerp(Color(1.0, 0.93, 0.82), night)


## The mirrors of the ULTRA stations keep the first light that they saw. After a big
## change of light they look again.
func _renew_mirrors() -> void:
	if _level != GraphicsQuality.Level.ULTRA or absf(look.night - _mirror_night) < MIRROR_STEP:
		return
	_mirror_night = look.night
	for node in get_tree().get_nodes_in_group("station_mirror"):
		(node as ReflectionProbe).update_mode = ReflectionProbe.UPDATE_ONCE


func _find_scene() -> void:
	if not is_inside_tree() or is_instance_valid(_train) and is_instance_valid(_track) and is_instance_valid(_city):
		return
	var root := get_parent()
	for node in root.get_children():
		if node is TrainView:
			_train = node
		elif node is Track:
			_track = node
		elif node.name == &"City":
			_city = node


# --- Lightning ---

func _make_bolt() -> void:
	if _bolt != null or look.rain <= 0.0:
		return
	_bolt = MeshInstance3D.new()
	_bolt.name = "Lightning"
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	_bolt.mesh = quad
	_bolt.extra_cull_margin = 800.0
	_bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bolt.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_bolt_material = ShaderMaterial.new()
	_bolt_material.shader = load("res://weather/shaders/lightning.gdshader")
	_bolt_material.set_shader_parameter("clouds", load("res://weather/textures/clouds.webp"))
	_bolt.material_override = _bolt_material
	_bolt.visible = false
	add_child(_bolt)


func _flash(camera: Camera3D, delta: float) -> void:
	if look.rain <= 0.0 or _bolt == null:
		if _env.background_energy_multiplier != 1.0 and _flash_age != INF:
			_env.background_energy_multiplier = 1.0
		_flash_age = INF
		return
	_next_flash -= delta
	if _next_flash <= 0.0:
		_next_flash = _rng.randf_range(9.0, 34.0)
		start_flash(camera)
	if _flash_age == INF:
		return
	_flash_age += delta
	# Two or three strokes in half a second.
	var light := 0.0
	for stroke: Vector2 in [Vector2(0.0, 0.7), Vector2(0.14, 1.0), Vector2(0.33, 0.45)]:
		var t := _flash_age - stroke.x
		if t >= 0.0:
			light = maxf(light, stroke.y * exp(-t * 11.0))
	if _flash_age > 0.9:
		light = 0.0
		_flash_age = INF
	_bolt.visible = light > 0.0
	_bolt_material.set_shader_parameter("flash", light)
	_env.background_energy_multiplier = 1.0 + light * _flash_power * lerpf(1.6, 0.35, look.day)


## Lightning somewhere on the horizon, more often where the player looks.
func start_flash(camera: Camera3D) -> void:
	var far := _rng.randf_range(2000.0, 6000.0)
	var turn := _rng.randf_range(-0.9, 0.9) if _rng.randf() < 0.6 else _rng.randf_range(-PI, PI)
	var way := (-camera.global_basis.z * Vector3(1, 0, 1)).normalized().rotated(Vector3.UP, turn)
	_bolt.position = camera.global_position + way * 1250.0 + Vector3.UP * _rng.randf_range(210.0, 300.0)
	_bolt_material.set_shader_parameter("seed", _rng.randf())
	_bolt_material.set_shader_parameter("bolt", 1.0 if _rng.randf() < 0.45 else 0.0)
	_flash_power = 1.0 - far / 8000.0
	_flash_age = 0.0
	lightning.emit(far)
