class_name Main
extends Node3D
## Joins the city, the track, the train, the cameras and the display, and runs
## the trip. Building is done in steps behind the loading screen.

enum State { LOADING, START, DRIVING, PAUSED, FINISHED }

const FOG_COLOR := Color(0.75, 0.83, 0.88)
## 3D is drawn at no more than this many lines on a phone, for each graphics
## level. Text stays sharp.
const MOBILE_3D_LINES: Array[float] = [720.0, 720.0, 900.0, 1080.0]
## Moves the train to the right of the start screen, clear of the paper.
const START_SHIFT := -2.0

var state: State = State.LOADING
var mode: int = TrainSim.Mode.EASY
var route: RouteData
var sim: TrainSim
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
var _city: Node3D
var _track: Track
var _view: TrainView
var _rig: CameraRig
var _hud: Hud
var _horn: Horn
var _diagnostics: Diagnostics


func _ready() -> void:
	get_tree().quit_on_go_back = false
	var started := Time.get_ticks_msec()
	var loading := Loading.new()
	add_child(loading)
	_diagnostics = Diagnostics.new()
	_diagnostics.name = "Diagnostics"
	add_child(_diagnostics)
	_add_environment()
	_add_lens()

	await loading.arrive("Track")
	route = RouteData.load_default()
	var with_city := ResourceLoader.exists("res://city/city.gd")
	_track = Track.new()
	_track.name = "Track"
	add_child(_track)
	_track.build(route, not with_city)

	await loading.arrive("City")
	if with_city:
		_city = load("res://city/city.gd").new()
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
	_horn = Horn.new()
	_horn.name = "Horn"
	add_child(_horn)

	await loading.arrive("Driver")
	_hud = Hud.new()
	_hud.name = "Hud"
	add_child(_hud)
	_connect_hud()
	_apply_graphics()
	get_viewport().size_changed.connect(_limit_resolution)
	_new_sim(TrainSim.Mode.EASY)
	# Each view is drawn once out of sight, so its shaders are ready in time.
	for i in CameraRig.VIEW_COUNT:
		_rig.current = i
		_refresh(1.0)
		await get_tree().process_frame
	show_start()
	await get_tree().process_frame
	loading.finish()
	_diagnostics.reset_window()
	Diagnostics.note("ready after %.1f s (%s), graphics %s" % [(Time.get_ticks_msec() - started) / 1000.0, loading.times.strip_edges(), GraphicsQuality.NAMES[_level]])


func is_ready_to_play() -> bool:
	return state != State.LOADING


func _process(delta: float) -> void:
	if state == State.LOADING:
		return
	if state == State.DRIVING:
		score.update(sim, delta)
		sim.step(delta)
	_refresh(delta)


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT:
			pause()
			if _diagnostics != null:
				_diagnostics.reset_window()
		NOTIFICATION_APPLICATION_RESUMED:
			if _diagnostics != null:
				_diagnostics.reset_window()
		NOTIFICATION_WM_GO_BACK_REQUEST:
			_on_back()


## Shows the mode choice with the train waiting at the first station.
func show_start() -> void:
	_new_sim(TrainSim.Mode.EASY)
	_set_state(State.START)
	_rig.current = CameraRig.View.OUTSIDE
	_rig.camera.h_offset = START_SHIFT
	_hud.show_start()


func start_trip(new_mode: int) -> void:
	mode = new_mode
	_new_sim(mode)
	_hud.show_paused(false)
	_hud.set_mode(mode)
	_set_state(State.DRIVING)
	_rig.camera.h_offset = 0.0
	_rig.current = CameraRig.View.CAB
	_hud.show_message("Close the doors when the lamp lights, then " + ("hold GO" if mode == TrainSim.Mode.EASY
			else "move the lever to power"), 6.0)
	Diagnostics.note("trip started, mode %d" % mode)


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
	if _city != null:
		_city.update_from(sim.position_m)
	_rig.update_from(sim, route, delta)
	_update_shader_globals(delta)
	var camera := get_viewport().get_camera_3d()
	if camera != _camera:
		_camera = camera
		_apply_graphics()
	_hud.update_from(sim, route)
	_diagnostics.position_m = sim.position_m


func _new_sim(new_mode: int) -> void:
	sim = TrainSim.new(route, new_mode)
	score = TripScore.new(route, new_mode)
	_hud.score = score
	sim.doors_changed.connect(_on_doors_changed)
	sim.station_stopped.connect(_on_station_stopped)
	sim.station_missed.connect(_on_station_missed)
	sim.overspeed.connect(_on_overspeed)
	sim.emergency.connect(_on_emergency)
	sim.trip_completed.connect(_on_trip_completed)


func _set_state(new_state: State) -> void:
	state = new_state
	_horn.set_pressed(false)
	DisplayServer.screen_set_keep_on(state == State.DRIVING)


func _release_controls() -> void:
	sim.set_go(false)
	sim.set_brake(false)
	_horn.set_pressed(false)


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
		_horn.set_pressed(pressed and state == State.DRIVING))
	_hud.camera_pressed.connect(_rig.next_camera)
	_hud.pause_pressed.connect(_toggle_pause)
	_hud.restart_pressed.connect(_on_restart)
	_hud.menu_pressed.connect(show_start)
	_hud.mode_selected.connect(start_trip)
	_hud.graphics_selected.connect(_on_graphics_selected)


func _toggle_pause() -> void:
	if state == State.PAUSED:
		resume()
	else:
		pause()


func _on_restart() -> void:
	if state != State.START:
		start_trip(mode)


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
	_show_result(score.stopped(index, error_m))


func _on_station_missed(index: int) -> void:
	_show_result(score.missed(index))


func _show_result(row: Dictionary) -> void:
	if row.is_empty():
		return
	_hud.show_message(TripScore.result_line(row), 5.0, row.stars)
	Diagnostics.note("%s: %.2f m, %.0f s late, %.0f points" % [row.name, row.error_m, row.late_s, row.points])


func _on_doors_changed(doors: int) -> void:
	if doors == TrainSim.Doors.CLOSED:
		score.departed()


func _on_overspeed(active: bool) -> void:
	if active:
		_hud.show_message("Too fast, slow down")


func _on_emergency(reason: String) -> void:
	_hud.show_message(reason)
	score.emergency_used()
	Diagnostics.note("emergency brake: %s" % reason)


func _on_trip_completed() -> void:
	_release_controls()
	_set_state(State.FINISHED)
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
	_lens.add_child(glass)
	add_child(_lens)


func _apply_graphics() -> void:
	_level = GraphicsQuality.level()
	_camera = get_viewport().get_camera_3d()
	GraphicsQuality.apply(_level, _env, _sun, _camera, get_viewport())
	_lens.visible = _level >= GraphicsQuality.Level.HIGH
	if _city != null:
		_city.set_quality(_level)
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


## Cables and tapes near the line move with the train's wind, which outlasts it a little.
func _update_shader_globals(delta: float) -> void:
	_wind = move_toward(_wind, clampf(sim.speed / 22.0, 0.0, 1.0), delta * 0.5)
	RenderingServer.global_shader_parameter_set(&"train_wind", _wind)
	RenderingServer.global_shader_parameter_set(&"train_position", route.transform_at(sim.position_m).origin)


func _limit_resolution() -> void:
	if OS.has_feature("mobile"):
		get_viewport().scaling_3d_scale = clampf(MOBILE_3D_LINES[_level] / maxf(get_window().size.y, 1.0), 0.5, 1.0)
