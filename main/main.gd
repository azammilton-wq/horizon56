class_name Main
extends Node3D
## Joins the city, the track, the train, the people, the weather, the sound, the
## cameras and the display, and runs the trip. Building is done in steps behind
## the loading screen. The city, people, weather and sound may be missing.

enum State { LOADING, START, DRIVING, PAUSED, FINISHED }

const FOG_COLOR := Color(0.75, 0.83, 0.88)
## 3D is drawn at no more than this many lines on a phone, for each graphics
## level. Text stays sharp.
const MOBILE_3D_LINES: Array[float] = [720.0, 720.0, 900.0, 1080.0]
## Moves the train to the right of the start screen, clear of the paper.
const START_SHIFT := -1.6
## Time for one trip along the whole line, in hours of the day.
const TRIP_HOURS := 0.35
const CITY := "res://city/city.gd"
const PEOPLE := "res://people/crowd.gd"
const WEATHER := "res://weather/weather_system.gd"
const SOUND := "res://audio/soundscape.gd"

var state: State = State.LOADING
var mode: int = TrainSim.Mode.EASY
var route: RouteData
## What the player chose for the trip that is running or waiting to start.
var trip := TripSetup.new()
var settings: GameSettings
var sim: TrainSim
## Null in a free drive.
var score: TripScore
## The stops so far, from the timetable: see TripScore.rows.
var stops: Array[Dictionary]:
	get:
		return score.rows if score != null else ([] as Array[Dictionary])

var _env: Environment
var _sun: DirectionalLight3D
var _lens: CanvasLayer
var _camera: Camera3D
var _level := 0
var _wind := 0.0
var _sky: ShaderMaterial
var _lens_look: ShaderMaterial
## Level, darkness and weather of the looks whose shaders are ready.
var _prepared := {}
var _away := false
var _beam_on := false
var _city: Node3D
var _crowd: Node3D
var _weather: Node3D
var _sound: Node
var _track: Track
var _view: TrainView
var _rig: CameraRig
var _hud: Hud
var _horn: Horn
var _diagnostics: Diagnostics


func _ready() -> void:
	get_tree().quit_on_go_back = false
	var started := Time.get_ticks_msec()
	settings = GameSettings.load_saved()
	var loading := Loading.new(_parts())
	add_child(loading)
	_diagnostics = Diagnostics.new()
	_diagnostics.name = "Diagnostics"
	add_child(_diagnostics)
	# Nothing of the scene is drawn before all of it is there. Otherwise its
	# shaders are made in one long step, with the loading screen standing still.
	get_viewport().disable_3d = true
	_add_environment()
	_add_lens()
	_level = GraphicsQuality.level()
	var first_time := not FileAccess.file_exists(_shader_mark())
	if first_time:
		loading.note = "The first start takes longer than the next ones."

	await loading.arrive("Track")
	route = RouteData.load_default()
	var with_city := ResourceLoader.exists(CITY)
	_track = Track.new()
	_track.name = "Track"
	add_child(_track)
	_track.build(route, not with_city)

	if with_city:
		await loading.arrive("City")
		_city = load(CITY).new()
		_city.name = "City"
		add_child(_city)
		_city.build(route)

	await loading.arrive("Train")
	_view = TrainView.new()
	_view.name = "TrainView"
	add_child(_view)
	_view.setup(route)
	_rig = CameraRig.new()
	_rig.name = "CameraRig"
	add_child(_rig)
	_rig.setup(_view)

	if ResourceLoader.exists(PEOPLE):
		await loading.arrive("People")
		_crowd = load(PEOPLE).new()
		_crowd.name = "Crowd"
		add_child(_crowd)
		_crowd.build(route, _view)

	if ResourceLoader.exists(WEATHER):
		await loading.arrive("Weather")
		_weather = load(WEATHER).new()
		_weather.name = "Weather"
		add_child(_weather)
		_weather.setup(route, _env, _sun, _sky, _lens_look)

	if ResourceLoader.exists(SOUND):
		await loading.arrive("Sound")
		_sound = load(SOUND).new()
		_sound.name = "Sound"
		add_child(_sound)
		_sound.setup(route)
		if _weather != null and _weather.has_signal(&"lightning"):
			_weather.connect(&"lightning", _on_lightning)
	else:
		_horn = Horn.new()
		_horn.name = "Horn"
		add_child(_horn)

	await loading.arrive("Driver")
	_hud = Hud.new()
	_hud.name = "Hud"
	add_child(_hud)
	_hud.show_route(route)
	_hud.settings = settings
	_connect_hud()
	_new_sim()
	_apply_graphics()
	get_viewport().size_changed.connect(_limit_resolution)
	_set_look()
	get_viewport().disable_3d = false
	if _can_draw():
		_hud.visible = false
		await _draw_everything(loading)
		_hud.visible = true
	show_start()
	await get_tree().process_frame
	loading.finish()
	_use_settings()
	_diagnostics.reset_window()
	Diagnostics.note("ready after %.1f s (%s), graphics %s%s" % [(Time.get_ticks_msec() - started) / 1000.0, loading.times.strip_edges(),
			GraphicsQuality.NAMES[_level], ", first time" if first_time else ""])


## The stops of the loading screen: only the parts that exist.
func _parts() -> Array[String]:
	var out: Array[String] = ["Track"]
	for part: Array in [["City", CITY], ["Train", ""], ["People", PEOPLE], ["Weather", WEATHER], ["Sound", SOUND], ["Driver", ""], ["Ready", ""]]:
		if part[1] == "" or ResourceLoader.exists(part[1]):
			out.append(part[0])
	return out


func is_ready_to_play() -> bool:
	return state != State.LOADING


func _process(delta: float) -> void:
	if state == State.LOADING:
		return
	if state == State.DRIVING:
		if score != null:
			score.update(sim, delta)
		sim.step(delta)
	_refresh(delta)


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT:
			_away = true
			pause()
			if _diagnostics != null:
				_diagnostics.reset_window()
		NOTIFICATION_APPLICATION_RESUMED, NOTIFICATION_APPLICATION_FOCUS_IN:
			_away = false
			if _diagnostics != null:
				_diagnostics.reset_window()
		NOTIFICATION_WM_GO_BACK_REQUEST:
			_on_back()


## Shows the start screen with the train waiting at the first station, at the hour
## and in the weather chosen for the scored trip.
func show_start() -> void:
	trip = _hud.scored_setup.copy()
	trip.mode = TrainSim.Mode.EASY
	_new_sim()
	_set_state(State.START)
	_set_look()
	_rig.current = CameraRig.View.OUTSIDE
	_rig.camera.h_offset = START_SHIFT
	_hud.show_start()
	_prepare_look()


## A scored trip.
func start_trip(new_mode: int) -> void:
	var setup := _hud.scored_setup.copy()
	setup.mode = new_mode
	_start(setup)


func start_free_drive(setup: TripSetup) -> void:
	setup.free_drive = true
	_start(setup)


func _start(setup: TripSetup) -> void:
	trip = setup
	mode = setup.mode
	_new_sim()
	_hud.show_paused(false)
	_hud.set_mode(mode)
	_set_state(State.DRIVING)
	_set_look()
	_rig.camera.h_offset = 0.0
	_rig.current = CameraRig.View.CAB
	_hud.show_message("Close the doors when the lamp lights, then " + ("hold GO" if mode == TrainSim.Mode.EASY
			else "move the lever to power"), 6.0)
	Diagnostics.note("%s started, mode %d, from %s at %s, %s" % ["free drive" if trip.free_drive else "trip", mode,
			route.stations[trip.start_station].name_en, trip.time_text(), trip.weather_text().to_lower()])
	_prepare_look()


func pause() -> void:
	if state != State.DRIVING:
		return
	_release_controls()
	_set_state(State.PAUSED)
	_hud.show_paused(true)


func resume() -> void:
	if state != State.PAUSED:
		return
	_set_state(State.DRIVING)
	_hud.show_paused(false)


func _refresh(delta: float) -> void:
	# Without the drawn desk the 3D desk shows the speed itself.
	_view.hud_desk = _hud.screen == Hud.Screen.DRIVING
	_view.update_from(sim)
	_track.update_from(sim)
	_rig.update_from(sim, route, delta)
	_update_shader_globals(delta)
	var camera := get_viewport().get_camera_3d()
	if camera != _camera:
		_camera = camera
		_apply_graphics()
	# After the camera has moved, because the city clears the view in front of it.
	if _city != null:
		_city.update_from(sim.position_m)
	# The world outside the train stands still while the trip is paused, and
	# behind the loading screen.
	var lived := 0.0 if state == State.PAUSED or state == State.LOADING else delta
	if _crowd != null:
		_crowd.update_from(sim, lived)
	if _weather != null:
		_weather.update_from(sim, camera, _rig.current, lived)
		if _is_dark() != _beam_on:
			_light_headlights(_is_dark())
	if _sound != null and state != State.LOADING:
		if _crowd != null:
			_sound.set_crowd(_crowd_level())
		_sound.update_from(sim, _rig.current, lived)
	_hud.update_from(sim, route)
	_diagnostics.position_m = sim.position_m


func _new_sim() -> void:
	sim = TrainSim.new(route, trip.mode)
	if trip.start_station > 0:
		sim.next_station = trip.start_station
		sim.position_m = route.stations[trip.start_station].stop_m
	score = null
	if not trip.free_drive:
		score = TripScore.new(route, trip.mode)
		score.start_clock = trip.start_clock()
	_hud.trip = trip
	_hud.score = score
	sim.doors_changed.connect(_on_doors_changed)
	sim.station_stopped.connect(_on_station_stopped)
	sim.station_missed.connect(_on_station_missed)
	sim.overspeed.connect(_on_overspeed)
	sim.emergency.connect(_on_emergency)
	sim.trip_completed.connect(_on_trip_completed)


func _set_state(new_state: State) -> void:
	state = new_state
	_sound_horn(false)
	if _sound != null:
		_sound.set_running(state != State.PAUSED)
		_sound.set_menu(state == State.START)
	DisplayServer.screen_set_keep_on(state == State.DRIVING)


func _release_controls() -> void:
	sim.set_go(false)
	sim.set_brake(false)
	_sound_horn(false)


func _sound_horn(pressed: bool) -> void:
	if _sound != null:
		_sound.set_horn(pressed)
	elif _horn != null:
		_horn.set_pressed(pressed)


## Thunder comes after the flash, by the distance.
func _on_lightning(distance_m: float) -> void:
	await get_tree().create_timer(distance_m / 340.0).timeout
	if state != State.PAUSED and trip.weather == TripSetup.Weather.RAIN:
		_sound.thunder(clampf(1.0 - distance_m / 8000.0, 0.1, 1.0))


## How many people are heard, 0 to 1: those on the platform or those on board.
func _crowd_level() -> float:
	var near := clampf(1.5 - absf(sim.distance_to_stop()) / 100.0, 0.0, 1.0)
	return clampf(maxf(near * _crowd.waiting_at(sim.next_station) / 60.0, _crowd.on_board / 200.0), 0.0, 1.0)


# --- The hour and the weather ---

func _set_look() -> void:
	if _crowd != null:
		_crowd.set_trip(trip.hour, trip.weather)
	if _sound != null:
		_sound.set_trip(trip.hour, trip.weather)
	if _weather != null:
		_weather.set_trip(trip.hour, trip.weather)
		_apply_graphics()


func _is_dark() -> bool:
	return _weather != null and _weather.is_dark


## Looks with the same key need the same shaders: by day, with the first lamps
## lit, and in the dark.
func _look_key() -> String:
	var night: float = _weather.look.night if _weather != null else 0.0
	return "%d %d %d" % [_level, 0 if night <= 0.02 else 1 if not _is_dark() else 2, trip.weather]


func _look_is_ready() -> bool:
	if _weather == null:
		return _prepared.has(_look_key())
	for later: float in [TRIP_HOURS, 0.0]:
		_weather.set_trip(trip.hour + later, trip.weather)
		if not _prepared.has(_look_key()):
			_weather.set_trip(trip.hour, trip.weather)
			return false
	return true


## False in the headless tests, where nothing is drawn and nothing needs to be ready.
func _can_draw() -> bool:
	return DisplayServer.get_name() != "headless"


## A look not seen before brings new shaders. They are made ready behind the
## loading screen, so the drive itself does not stop for them.
func _prepare_look() -> void:
	if state == State.LOADING or not _can_draw() or _look_is_ready():
		return
	var then := state
	state = State.LOADING
	var view := _rig.current
	var shift := _rig.camera.h_offset
	var loading := Loading.new(["Weather", "Ready"] as Array[String])
	if not FileAccess.file_exists(_shader_mark()):
		loading.note = "The first drive in this light and weather takes longer to get ready."
	add_child(loading)
	await loading.arrive("Weather")
	_hud.visible = false
	await _draw_everything(loading)
	_hud.visible = true
	loading.finish()
	_rig.current = view
	_rig.camera.h_offset = shift
	state = then
	_hud.trip_time = 0.0
	Diagnostics.note("new look ready (%s)" % loading.times.strip_edges())
	_diagnostics.reset_window()
	if _away:
		pause()


func _draw_everything(loading: Loading) -> void:
	Engine.max_fps = 0
	# Which shaders are needed does not depend on the size of the picture here.
	if GraphicsQuality.is_forward_plus():
		get_viewport().scaling_3d_scale = 0.25
	# The start screen comes first, so its view is the one drawn group by group.
	var views: Array[int] = [CameraRig.View.OUTSIDE, CameraRig.View.CAB, CameraRig.View.PASSENGER]
	# Dusk may fall during the trip, so the look at its end is made ready too.
	var hours: Array[float] = [trip.hour]
	if _weather != null:
		hours.push_front(trip.hour + TRIP_HOURS)
	for i in hours.size():
		if _weather != null:
			_weather.set_trip(hours[i], trip.weather)
			_apply_graphics()
		if _prepared.has(_look_key()):
			continue
		await WarmUp.new(get_tree()).run(self, views, func(view: int) -> void:
			_rig.current = view
			_refresh(1.0), func(share: float) -> void: loading.move_on((i + share) / hours.size()))
		_prepared[_look_key()] = true
		var file := FileAccess.open(_shader_mark(), FileAccess.WRITE)
		if file != null:
			file.store_line("The shaders of this look are in the cache.")
	Engine.max_fps = settings.fps
	if GraphicsQuality.is_forward_plus():
		get_viewport().scaling_3d_scale = 1.0
	_limit_resolution()


## Exists when this version has drawn this look once, so its shaders are in the cache.
func _shader_mark() -> String:
	return "user://shaders_%s_%s.txt" % [ProjectSettings.get_setting("application/config/version", ""), _look_key().replace(" ", "_")]


func _connect_hud() -> void:
	_hud.go_changed.connect(func(pressed: bool) -> void:
		if state == State.DRIVING:
			sim.set_go(pressed))
	_hud.brake_changed.connect(func(pressed: bool) -> void:
		if state == State.DRIVING:
			sim.set_brake(pressed))
	_hud.notch_selected.connect(func(n: int) -> void:
		if state == State.DRIVING:
			sim.set_notch(n))
	_hud.doors_pressed.connect(func() -> void:
		if state == State.DRIVING:
			sim.press_doors())
	_hud.emergency_pressed.connect(func() -> void:
		if state == State.DRIVING:
			sim.emergency_brake())
	_hud.horn_changed.connect(func(pressed: bool) -> void:
		_sound_horn(pressed and state == State.DRIVING))
	_hud.camera_pressed.connect(_rig.next_camera)
	_hud.pause_pressed.connect(_toggle_pause)
	_hud.restart_pressed.connect(_on_restart)
	_hud.menu_pressed.connect(show_start)
	_hud.mode_selected.connect(start_trip)
	_hud.graphics_selected.connect(_on_graphics_selected)
	_hud.free_drive_selected.connect(start_free_drive)
	_hud.weather_selected.connect(show_start)
	_hud.settings_changed.connect(_use_settings)
	_hud.settings_closed.connect(func() -> void: settings.save())


func _use_settings() -> void:
	Engine.max_fps = settings.fps
	GameSettings.vibration_on = settings.vibration
	if _sound != null:
		for bus: StringName in settings.volumes:
			_sound.set_volume(bus, settings.volumes[bus])


func _toggle_pause() -> void:
	if state == State.PAUSED:
		resume()
	else:
		pause()


func _on_restart() -> void:
	if state != State.START and state != State.LOADING:
		_start(trip)


func _on_back() -> void:
	if state == State.LOADING or _hud.go_back():
		return
	match state:
		State.START:
			get_tree().quit()
		State.FINISHED:
			show_start()
		_:
			_toggle_pause()


func _on_station_stopped(index: int, error_m: float) -> void:
	if score != null:
		_show_result(score.stopped(index, error_m))
	elif index != trip.start_station:
		_hud.show_message("%s: %s" % [route.stations[index].name_en, TripScore.error_text(error_m)], 4.0)


func _on_station_missed(index: int) -> void:
	if score != null:
		_show_result(score.missed(index))
	else:
		_hud.show_message("%s missed" % route.stations[index].name_en, 4.0)


func _show_result(row: Dictionary) -> void:
	if row.is_empty():
		return
	_hud.show_message(TripScore.result_line(row), 5.0, row.stars)
	Diagnostics.note("%s: %.2f m, %.0f s late, %.0f points" % [row.name, row.error_m, row.late_s, row.points])


func _on_doors_changed(doors: int) -> void:
	if doors == TrainSim.Doors.CLOSED and score != null:
		score.departed()


func _on_overspeed(active: bool) -> void:
	if active:
		_hud.show_message("Too fast, slow down")


func _on_emergency(reason: String) -> void:
	_hud.show_message(reason)
	if score != null:
		score.emergency_used()
	Diagnostics.note("emergency brake: %s" % reason)


func _on_trip_completed() -> void:
	_release_controls()
	_set_state(State.FINISHED)
	if score == null:
		var driven: float = sim.position_m - float(route.stations[trip.start_station].stop_m)
		_hud.show_ended(driven)
		Diagnostics.note("free drive finished after %.0f m" % driven)
		return
	var new_best := score.save_best()
	_hud.show_finished(stops, {
		"points": score.trip_points(),
		"stars": score.trip_stars(),
		"verdict": score.verdict(),
		"best": TripScore.best(mode),
		"new_best": new_best,
	})
	Diagnostics.note("trip finished, %d stops, %.0f points" % [stops.size(), score.trip_points()])


func _add_environment() -> void:
	var sky_material := ShaderMaterial.new()
	_sky = sky_material
	sky_material.shader = preload("res://main/sky.gdshader")
	sky_material.set_shader_parameter("horizon_color", FOG_COLOR)
	var sky := Sky.new()
	sky.sky_material = sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_128

	var env := Environment.new()
	_env = env
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.72, 0.78, 0.86)
	env.ambient_light_energy = 0.55
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = FOG_COLOR
	env.fog_depth_begin = 150.0
	env.fog_depth_end = 900.0
	env.fog_sky_affect = 0.0
	var world := WorldEnvironment.new()
	world.name = "Environment"
	world.environment = env
	add_child(world)

	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-52.0, 35.0, 0.0)
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.light_energy = 1.0
	sun.shadow_enabled = false
	add_child(sun)
	_sun = sun


# --- Graphics ---

## The lens pass is drawn over the 3D view and under the driver's desk.
func _add_lens() -> void:
	_lens = CanvasLayer.new()
	_lens.name = "Lens"
	_lens.layer = 5
	var glass := ColorRect.new()
	glass.set_anchors_preset(Control.PRESET_FULL_RECT)
	glass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var look := ShaderMaterial.new()
	look.shader = preload("res://fx/lens.gdshader")
	look.set_shader_parameter("haze", 0.35)
	glass.material = look
	_lens_look = look
	_lens.add_child(glass)
	add_child(_lens)


func _apply_graphics() -> void:
	_level = GraphicsQuality.level()
	_camera = get_viewport().get_camera_3d()
	GraphicsQuality.apply(_level, _env, _sun, _camera, get_viewport())
	if _weather != null:
		_weather.apply(_level)
	_light_headlights(_is_dark())
	_lens.visible = _level >= GraphicsQuality.Level.HIGH
	if _city != null:
		_city.set_quality(_level)
	if _crowd != null:
		_crowd.set_quality(_level)
	for node in get_tree().get_nodes_in_group("ultra_only"):
		if node is Node3D:
			node.visible = _level == GraphicsQuality.Level.ULTRA
	_limit_resolution()
	_hud.show_level(_level)


func _on_graphics_selected(level: int) -> void:
	Diagnostics.note("graphics chosen: %s" % GraphicsQuality.NAMES[level])
	if GraphicsQuality.save_level(level):
		get_tree().quit()
	else:
		_apply_graphics()
		_prepare_look()


## By day the beam cannot be seen, but every surface it touches needs a second
## shader and more work for each pixel. ULTRA keeps it for the glint on the rails.
func _light_headlights(dark: bool) -> void:
	_beam_on = dark
	var beam := _view.find_child("Headlight", true, false) as Node3D
	if beam != null:
		beam.visible = dark or _level == GraphicsQuality.Level.ULTRA


## Cables and tapes near the line move with the train's wind, which outlasts it a little.
func _update_shader_globals(delta: float) -> void:
	_wind = move_toward(_wind, clampf(sim.speed / 22.0, 0.0, 1.0), delta * 0.5)
	RenderingServer.global_shader_parameter_set(&"train_wind", _wind)
	RenderingServer.global_shader_parameter_set(&"train_position", route.transform_at(sim.position_m).origin)


func _limit_resolution() -> void:
	if OS.has_feature("mobile"):
		get_viewport().scaling_3d_scale = clampf(MOBILE_3D_LINES[_level] / maxf(get_window().size.y, 1.0), 0.5, 1.0)
