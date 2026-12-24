extends SceneTree
## Hour and weather with the real scene: sane values, the same result twice, back to
## the base look, no rain under roofs or in the train, and a trip in every weather.
##
##   godot --headless --path . --script res://weather/test_weather.gd

const NAMES: Array[String] = ["clear", "rain", "fog"]

var _failed := 0
var _env: Environment
var _sun: DirectionalLight3D
var _sky: ShaderMaterial
var _lens: ShaderMaterial
var _camera: Camera3D


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var route := RouteData.load_default()
	var world := Node3D.new()
	root.add_child(world)
	_make_scene(world)
	var track := Track.new()
	world.add_child(track)
	track.build(route, false)
	var city := City.new()
	city.name = "City"
	world.add_child(city)
	city.build(route)
	var train := TrainView.new()
	world.add_child(train)
	train.setup(route)
	var weather := WeatherSystem.new()
	world.add_child(weather)
	weather.setup(route, _env, _sun, _sky, _lens)

	_check_looks()
	for level: int in [GraphicsQuality.Level.LOW, GraphicsQuality.Level.HIGH]:
		_check_apply(weather, level)
	_check_new_base(weather)
	_check_shelter(weather, route, train)
	for kind in 3:
		_check_trip(weather, route, train, track, kind)
	await process_frame
	print("%s" % ("ALL PASS" if _failed == 0 else "%d FAILED" % _failed))
	quit(0 if _failed == 0 else 1)


func check(ok: bool, title: String) -> void:
	print("%s: %s" % ["PASS" if ok else "FAIL", title])
	if not ok:
		_failed += 1


func _make_scene(world: Node3D) -> void:
	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY
	_env.ambient_light_color = Color(0.72, 0.78, 0.86)
	_env.fog_enabled = true
	_env.fog_mode = Environment.FOG_MODE_DEPTH
	_env.fog_light_color = Color(0.75, 0.83, 0.88)
	_env.fog_depth_begin = 150.0
	_env.fog_depth_end = 900.0
	_sun = DirectionalLight3D.new()
	_sun.rotation_degrees = Vector3(-52.0, 35.0, 0.0)
	_sun.light_color = Color(1.0, 0.96, 0.88)
	world.add_child(_sun)
	_sky = ShaderMaterial.new()
	_sky.shader = load("res://main/sky.gdshader")
	_sky.set_shader_parameter("horizon_color", Color(0.75, 0.83, 0.88))
	_lens = ShaderMaterial.new()
	_lens.shader = load("res://fx/lens.gdshader")
	_lens.set_shader_parameter("haze", 0.35)
	_camera = Camera3D.new()
	world.add_child(_camera)
	_camera.make_current()


func _graphics(level: int) -> void:
	GraphicsQuality.apply(level, _env, _sun, _camera, root)


## Everything in the shared objects that the weather may change.
func _state() -> Dictionary:
	var out := {"sun_turn": _sun.rotation_degrees, "sun_colour": _sun.light_color, "sun_energy": _sun.light_energy,
		"sun_shadow": _sun.shadow_enabled}
	for item in _env.get_property_list():
		if item.usage & PROPERTY_USAGE_STORAGE and item.type in [TYPE_FLOAT, TYPE_COLOR, TYPE_BOOL, TYPE_INT, TYPE_VECTOR3]:
			out["env " + item.name] = _env.get(item.name)
	for name: String in ["top_color", "horizon_color"]:
		out["sky " + name] = _sky.get_shader_parameter(name)
	out["lens haze"] = _lens.get_shader_parameter("haze")
	return out


func _difference(a: Dictionary, b: Dictionary) -> String:
	var list := PackedStringArray()
	for key: String in a:
		var x: Variant = a[key]
		var y: Variant = b[key]
		var same: bool = x == y
		if x is float and y is float:
			same = is_equal_approx(x, y)
		elif (x is Color or x is Vector3) and y != null:
			same = x.is_equal_approx(y)
		if not same:
			list.append("%s %s -> %s" % [key, x, y])
	return ", ".join(list)


func _check_looks() -> void:
	var base := {"sky_top": Color(0.28, 0.52, 0.80), "sky_low": Color(0.75, 0.83, 0.88), "sun_turn": Vector3(-52, 35, 0),
		"sun_colour": Color(1, 0.96, 0.88), "ambient_colour": Color(0.72, 0.78, 0.86), "fog_begin": 150.0, "fog_end": 900.0}
	for kind in 3:
		var bad := PackedStringArray()
		var before := {}
		for step in 24 * 12 + 1:
			var hour := step / 12.0
			var look := WeatherLook.at(hour, kind, base)
			for key: String in look:
				var value: Variant = look[key]
				if value is float and (not is_finite(value) or value < 0.0 or value > 2.0):
					bad.append("%s %.2f h = %s" % [key, hour, value])
				if value is Color and (not is_finite(value.r + value.g + value.b) or minf(value.r, minf(value.g, value.b)) < 0.0 \
						or maxf(value.r, maxf(value.g, value.b)) > 1.05):
					bad.append("%s %.2f h = %s" % [key, hour, value])
				# Five minutes never change much, except for the turn from sun to moon, which is dark.
				if not before.is_empty() and value is float and key not in ["moon", "disc"] and absf(value - before[key]) > 0.25:
					bad.append("%s jumps at %.2f h" % [key, hour])
			var fog := WeatherLook.fog_range(look, base)
			if fog.x < 0.0 or fog.y < fog.x + 100.0:
				bad.append("fog %s at %.2f h" % [fog, hour])
			if look.sun_turn.x > 0.01 and look.sun_power > 0.02:
				bad.append("sun from below at %.2f h" % hour)
			before = look
		check(bad.is_empty(), "%s: every hour is sane and smooth %s" % [NAMES[kind], ", ".join(bad.slice(0, 5))])
	check(WeatherLook.at(8.17, 0, base).night == 0.0 and WeatherLook.at(21.0, 0, base).night == 1.0 \
			and WeatherLook.at(3.0, 0, base).night == 1.0, "lamps are off in the morning and on at night")
	var fog := WeatherLook.fog_range(WeatherLook.at(8.0, 2, base), base, 0.0)
	check(fog.y < 220.0 and fog.y > 140.0, "winter fog hides walls beyond %d m" % roundi(fog.y))


func _check_apply(weather: WeatherSystem, level: int) -> void:
	weather.set_trip(8.17, TripSetup.Weather.CLEAR)
	_graphics(level)
	var base := _state()
	weather.apply(level)
	var title: String = GraphicsQuality.NAMES[level]
	check(_difference(base, _state()) == "", "%s: a clear morning is the base look %s" % [title, _difference(base, _state())])
	for kind in 3:
		var twice := ""
		for hour: float in [0.0, 6.0, 8.17, 12.0, 17.5, 18.1, 20.0]:
			weather.set_trip(hour, kind)
			_graphics(level)
			weather.apply(level)
			var first := _state()
			weather.apply(level)
			twice += _difference(first, _state())
			_graphics(level)
			weather.apply(level)
			twice += _difference(first, _state())
		check(twice == "", "%s, %s: apply twice gives the same %s" % [title, NAMES[kind], twice.left(300)])
	weather.set_trip(8.17, TripSetup.Weather.CLEAR)
	_graphics(level)
	weather.apply(level)
	check(_difference(base, _state()) == "", "%s: back to the base look %s" % [title, _difference(base, _state())])
	weather.set_trip(21.0, TripSetup.Weather.RAIN)
	weather.set_trip(8.17, TripSetup.Weather.CLEAR)
	check(_difference(base, _state()) == "", "%s: the same without GraphicsQuality between %s" % [title, _difference(base, _state())])


## The main session may tune its numbers; the weather has to follow.
func _check_new_base(weather: WeatherSystem) -> void:
	weather.set_trip(20.0, TripSetup.Weather.CLEAR)
	_sun.light_energy = 1.7
	_env.ambient_light_energy = 0.9
	weather.apply(1)
	weather.set_trip(8.17, TripSetup.Weather.CLEAR)
	check(is_equal_approx(_sun.light_energy, 1.7) and is_equal_approx(_env.ambient_light_energy, 0.9), "a new base is taken over")
	_sun.light_energy = 1.0
	_graphics(1)
	weather.apply(1)


func _check_shelter(weather: WeatherSystem, route: RouteData, train: TrainView) -> void:
	weather.set_trip(9.0, TripSetup.Weather.RAIN)
	weather.apply(GraphicsQuality.Level.HIGH)
	var sim := TrainSim.new(route, TrainSim.Mode.EASY)
	var dry := true
	var wet := true
	for station in route.stations:
		for m: float in [station.platform_start_m + 1.0, station.stop_m, station.platform_end_m - 1.0]:
			for x: float in [-6.0, 0.0, 2.2, 4.4, 10.0]:
				for y: float in [0.0, 1.2, 3.0, 6.0]:
					dry = dry and not weather._rain.falls_at(route.transform_at(m) * Vector3(x, y, 0))
		wet = wet and weather._rain.falls_at(route.transform_at(station.platform_start_m - 12.0) * Vector3(2.2, 3.0, 0))
		wet = wet and weather._rain.falls_at(route.transform_at(station.platform_start_m + 60.0) * Vector3(2.2, 9.5, 0))
	check(dry, "no rain under any station roof")
	check(wet, "rain before the platforms and above the roofs")
	sim.position_m = 450.0
	train.update_from(sim)
	check(not weather._rain.falls_at(train.cab_transform().origin) and not weather._rain.falls_at(train.passenger_transform().origin),
			"no rain in the cab and the saloon")
	check(weather._rain.falls_at(route.transform_at(452.0) * Vector3(0, 2.5, 0)), "rain in front of the train")
	check(is_equal_approx(weather.grip, 0.8) and weather.is_dark, "wet rails are slippery and the lamps are on")
	weather.set_trip(9.0, TripSetup.Weather.CLEAR)
	check(weather.grip == 1.0 and not weather.is_dark and not weather._rain.visible, "all of that ends with the rain")


func _check_trip(weather: WeatherSystem, route: RouteData, train: TrainView, track: Track, kind: int) -> void:
	weather.set_trip(17.4, kind)
	_graphics(GraphicsQuality.Level.HIGH)
	weather.apply(GraphicsQuality.Level.HIGH)
	var sim := TrainSim.new(route, TrainSim.Mode.EASY)
	var delta := 0.1
	var steps := 0
	var nodes := -1
	while sim.position_m < route.total_length - 5.0 and steps < 20000:
		sim.position_m += (4.0 if absf(fposmod(sim.position_m, 500.0) - 250.0) < 30.0 else 26.0) * delta
		sim.speed = 26.0
		train.update_from(sim)
		track.update_from(sim)
		_camera.global_transform = train.cab_transform() if steps % 900 < 600 else train.passenger_transform()
		weather.update_from(sim, _camera, 0 if steps % 900 < 600 else 2, delta)
		steps += 1
		if steps == 10:
			nodes = Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
	check(sim.position_m > route.total_length - 6.0 and int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)) == nodes,
			"%s: a trip of %d steps makes no new nodes" % [NAMES[kind], steps])
	check(weather.hour > 17.4 and weather.hour < 18.0, "%s: the hour moved on to %.2f" % [NAMES[kind], weather.hour])
