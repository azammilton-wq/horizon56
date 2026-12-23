class_name Main
extends Node3D
## Joins the track, the train, the cameras and the display, and runs the trip.

enum State { START, DRIVING, PAUSED, FINISHED }

const FOG_COLOR := Color(0.75, 0.83, 0.88)
## 3D is drawn at no more than this many lines on a phone. Text stays sharp.
const MOBILE_3D_LINES := 720.0

var state: State = State.START
var mode: int = TrainSim.Mode.EASY
var route: RouteData
var sim: TrainSim
var stops: Array[Dictionary] = []

var _track: Track
var _view: TrainView
var _rig: CameraRig
var _hud: Hud
var _horn: Horn
var _diagnostics: Diagnostics


func _ready() -> void:
	get_tree().quit_on_go_back = false
	_add_environment()
	_limit_resolution()
	get_viewport().size_changed.connect(_limit_resolution)

	route = RouteData.load_default()
	_track = Track.new()
	_track.name = "Track"
	add_child(_track)
	_track.build(route)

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

	_hud = Hud.new()
	_hud.name = "Hud"
	add_child(_hud)
	_connect_hud()

	_diagnostics = Diagnostics.new()
	_diagnostics.name = "Diagnostics"
	add_child(_diagnostics)

	show_start()


func _process(delta: float) -> void:
	if state == State.DRIVING:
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
	_hud.show_start()


func start_trip(new_mode: int) -> void:
	mode = new_mode
	_new_sim(mode)
	_hud.show_paused(false)
	_hud.set_mode(mode)
	_set_state(State.DRIVING)
	_hud.show_message("Close the doors, then " + ("hold GO" if mode == TrainSim.Mode.EASY
			else "move the lever to power"), 4.0)
	_diagnostics.note("trip started, mode %d" % mode)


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
	_view.update_from(sim)
	_rig.update_from(sim, route, delta)
	_hud.update_from(sim, route)
	_diagnostics.position_m = sim.position_m


func _new_sim(new_mode: int) -> void:
	stops = []
	sim = TrainSim.new(route, new_mode)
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


func _toggle_pause() -> void:
	if state == State.PAUSED:
		resume()
	else:
		pause()


func _on_restart() -> void:
	if state != State.START:
		start_trip(mode)


func _on_back() -> void:
	match state:
		State.START:
			get_tree().quit()
		State.FINISHED:
			show_start()
		_:
			_toggle_pause()


func _on_station_stopped(index: int, error_m: float) -> void:
	_record_stop(index, false, error_m)
	_hud.show_message("%s: stopped %.2f m %s" % [route.stations[index]["name_en"], absf(error_m),
			"past the mark" if error_m > 0.0 else "short of the mark"], 4.0)


func _on_station_missed(index: int) -> void:
	_record_stop(index, true, 0.0)
	_hud.show_message("Missed %s" % route.stations[index]["name_en"])


func _record_stop(index: int, missed: bool, error_m: float) -> void:
	# A stop is reported again after creeping forward, and can still be missed
	# after that. The last report counts.
	if not stops.is_empty() and stops[-1]["index"] == index:
		stops.pop_back()
	stops.append({
		"index": index,
		"name": route.stations[index]["name_en"],
		"error_m": error_m,
		"missed": missed,
	})


func _on_overspeed(active: bool) -> void:
	if active:
		_hud.show_message("Too fast, slow down")


func _on_emergency(reason: String) -> void:
	_hud.show_message(reason)
	_diagnostics.note("emergency brake: %s" % reason)


func _on_trip_completed() -> void:
	_release_controls()
	_set_state(State.FINISHED)
	_hud.show_finished(stops)
	_diagnostics.note("trip finished, %d stops" % stops.size())


func _add_environment() -> void:
	var sky_material := ShaderMaterial.new()
	sky_material.shader = preload("res://main/sky.gdshader")
	sky_material.set_shader_parameter("horizon_color", FOG_COLOR)
	var sky := Sky.new()
	sky.sky_material = sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_32

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.72, 0.78, 0.86)
	env.ambient_light_energy = 0.55
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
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


func _limit_resolution() -> void:
	if not OS.has_feature("mobile"):
		return
	var lines := float(get_window().size.y)
	get_viewport().scaling_3d_scale = clampf(MOBILE_3D_LINES / maxf(lines, 1.0), 0.5, 1.0)
