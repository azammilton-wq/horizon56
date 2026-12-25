class_name Main
extends Node3D
## Joins the city, the track, the train, the people, the weather, the sound, the
## cameras and the display, and runs the trip. Building is done in steps behind
## the loading screen. The city, people, weather and sound may be missing.

enum State { LOADING, START, DRIVING, PAUSED, FINISHED, CUTSCENE }
## Cutscene ids, in the order of CutscenePlayer.
enum Film { OPENING, TRIP_START, ARRIVAL, BEST_MOMENT, DEPOT, UNLOCK }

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
const CAB := "res://cab/cab_systems.gd"
const CAB_PANEL := "res://cab/cab_panel.gd"
const EVENTS := "res://events/trip_events.gd"
const DEPOT := "res://depot/depot.gd"
const FILM := "res://cutscenes/cutscene_player.gd"
const TRAFFIC := "res://traffic/traffic.gd"
const Leg := LineMap.Leg
## The depot is put away when the train is this far down the line.
const DEPOT_LEFT_M := 1200.0
## Seconds for the shed lamps to come up.
const WAKE_TIME := 4.0
## CabSystems.Switch.HEADLIGHTS
const CAB_HEADLIGHTS := 5
## Seconds for the picture to go dark, for the walk, and to come back, when the
## driver changes ends: easy, realistic.
const WALK_FADE := 0.45
const WALK_TIME: Array[float] = [0.35, 1.6]
## A red signal is spoken of from this far away.
const RED_SEEN_M := 450.0
## Where the train stands on the line diagram at the mark of a turnback, in stations past the end.
const TURNBACK_AT := 0.42

var state: State = State.LOADING
var mode: int = TrainSim.Mode.EASY
var route: RouteData
## What the player chose for the trip that is running or waiting to start.
var trip := TripSetup.new()
var settings: GameSettings
var sim: TrainSim
var career: Career
## True while the train is on the lead track, on a route of its own.
var in_depot := false
## Cutscenes are not played where nothing is drawn, unless a test asks.
var films_without_screen := false
## Every movement of the line as a route, and the one the train is on.
var map: LineMap
var leg: int = Leg.SOUTH
## The laps of a trip on the loop, null for a single trip.
var shift: Shift
## Null in a free drive, and on the turnbacks of the loop.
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
## The optional parts of Phase 4. All stay null when their files are missing.
var _cab: RefCounted
var _panel: Control
var _panel_layer: CanvasLayer
var _events: RefCounted
var _depot: Node3D
var _film: Node
## The route the sim drives: the lead track in the depot, else the line.
var _driven: RouteData
## Away from the southbound track, a stand-in for everything that knows only that one.
var _shadow: LineSim
var _traffic: Node3D
## The signals when there is no other train.
var _solo: SoloSignals
## Seconds since the driver began to walk to the other cab, -1 while in one.
var _walk := -1.0
var _walked := false
var _dark: ColorRect
## A run of the loop has come to its end and is closed after this frame's step.
var _run_over := false
## The sheet after a lap is open and waits for the player.
var _choosing := false
## The timetable of a run starts with the doors.
var _run_waits := false
## The platforms with open screen doors: x station, y 1 for northbound. To the share they are open.
var _open_doors := {}
var _board := -1
var _board_wait := 0.0
var _awake := 0.0
var _cab_step := -1
var _films: Array = []
var _after_films := Callable()
var _state_after_films: State = State.START
var _trip_start_shown := false


## The train on the southbound line: position beside it, and stations by their
## number on the whole line, but the distance to the stop as the train has it.
class LineSim extends TrainSim:
	var left := INF

	func distance_to_stop() -> float:
		return left


func _ready() -> void:
	get_tree().quit_on_go_back = false
	var started := Time.get_ticks_msec()
	settings = GameSettings.load_saved()
	career = Career.load_saved()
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
	_driven = route
	var with_city := ResourceLoader.exists(CITY)
	_track = Track.new()
	_track.name = "Track"
	add_child(_track)
	_track.build(route, not with_city)
	map = _track.map
	_solo = SoloSignals.new(map)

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

	if ResourceLoader.exists(DEPOT):
		_depot = load(DEPOT).new()
		_depot.name = "Depot"
		add_child(_depot)
		_depot.build(route)
		_depot.set_active(false)

	if ResourceLoader.exists(TRAFFIC):
		_traffic = load(TRAFFIC).new()
		_traffic.name = "Traffic"
		add_child(_traffic)
		_traffic.set_active(false)

	await loading.arrive("Driver")
	_add_dark()
	_hud = Hud.new()
	_hud.name = "Hud"
	add_child(_hud)
	_hud.show_route(route)
	_hud.settings = settings
	_hud.career = career
	_hud.depot_offered = _depot != null and ResourceLoader.exists(CAB) and ResourceLoader.exists(CAB_PANEL)
	if ResourceLoader.exists(FILM):
		_film = load(FILM).new()
		_film.name = "Cutscenes"
		add_child(_film)
		_film.setup(self)
		_film.finished.connect(_on_film_finished)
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
	if state == State.START and not settings.opening_seen and _films_wanted():
		settings.opening_seen = true
		settings.save()
		_play_films([[Film.OPENING, {}]], Callable())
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
		_drive(delta)
	_refresh(delta)


func _drive(delta: float) -> void:
	if shift != null:
		shift.time += delta
		_hud.trip_time = shift.time
	if score != null and not _still_waiting():
		score.update(sim, delta, _time_lost(delta))
	sim.grip = _grip()
	sim.step(delta)
	_signals().step(delta, leg, sim)
	sim.authority_m = _signals().player_authority_m()
	if _cab != null:
		_cab.step(delta, sim)
	if _events != null and state == State.DRIVING and Shift.is_run_leg(leg):
		_events.step(delta, sim, _crowd)
	if state != State.DRIVING:
		return
	if in_depot:
		_check_depot_exit()
	elif shift != null:
		_follow_loop(delta)
	if _cab != null:
		_show_startup()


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
	_stop_films()
	trip = _hud.scored_setup.copy()
	trip.mode = TrainSim.Mode.EASY
	trip.depot = false
	trip.traffic = false
	_new_sim()
	_set_state(State.START)
	_set_look()
	_rig.current = CameraRig.View.OUTSIDE
	_rig.camera.h_offset = START_SHIFT
	_hud.show_start()
	_prepare_look()


## A level of the career.
func start_level(index: int) -> void:
	_start(Career.setup_for(index, _hud.depot_offered))


## A scored trip.
func start_trip(new_mode: int) -> void:
	var setup := _hud.scored_setup.copy()
	setup.mode = new_mode
	_start(setup)


func start_free_drive(setup: TripSetup) -> void:
	setup.free_drive = true
	_start(setup)


func _start(setup: TripSetup) -> void:
	_stop_films()
	trip = setup
	mode = setup.mode
	trip.traffic = _traffic != null and (settings.traffic or (trip.level >= 0 and trip.loop))
	_new_sim()
	_hud.show_paused(false)
	_hud.set_mode(mode)
	_set_state(State.DRIVING)
	_set_look()
	_rig.camera.h_offset = 0.0
	_rig.current = CameraRig.View.CAB
	if in_depot:
		_cab_step = -1
	elif shift != null:
		_hud.show_message("%s to %s, then turn back" % [_driven.stations[sim.next_station].name_en, _driven.stations[-1].name_en], 4.0)
	elif trip.level >= 0:
		_hud.show_message("Drive to %s. Close the doors when the lamp lights" % route.stations[trip.last_station(route)].name_en, 6.0)
	else:
		_hud.show_message("Close the doors when the lamp lights, then " + ("hold GO" if mode == TrainSim.Mode.EASY
				else "move the lever to power"), 6.0)
	Diagnostics.note("%s started, mode %d, from %s at %s, %s" % ["loop" if trip.loop else "free drive" if trip.free_drive else "trip", mode,
			route.stations[trip.start_station].name_en, trip.time_text(), trip.weather_text().to_lower()])
	# A look not seen before is made ready first, then the film may start.
	await _prepare_look()
	_open_trip_film()


## The depot waking, or the boarding before the first trip since the game began.
func _open_trip_film() -> void:
	if not _films_wanted() or state != State.DRIVING:
		return
	if in_depot:
		_play_films([[Film.DEPOT, {}]], Callable())
	elif not _trip_start_shown:
		_trip_start_shown = true
		_play_films([[Film.TRIP_START, {"station": sim.next_station, "route": _driven}]], Callable())


func pause() -> void:
	if state != State.DRIVING:
		return
	_release_controls()
	_set_state(State.PAUSED)
	_hud.show_paused(true)


func resume() -> void:
	if state != State.PAUSED:
		return
	if _choosing:
		_on_lap_chosen(false)
		return
	_set_state(State.DRIVING)
	_hud.show_paused(false)


func _refresh(delta: float) -> void:
	# Without the drawn desk the 3D desk shows the speed itself.
	_view.hud_desk = _hud.screen == Hud.Screen.DRIVING
	var on_line := _on_line()
	_view.update_from(sim)
	_update_track()
	_update_boards(delta)
	_rig.update_from(sim, _driven, delta)
	if _depot != null:
		if in_depot and _cab != null and _cab.state(0) > 0.0:
			_awake = move_toward(_awake, 1.0, delta / WAKE_TIME)
		if shift != null or leg == Leg.NORTH:
			# The turnback at Uttara North looks out over the depot.
			_awake = 1.0
			if _depot.visible != (on_line.position_m <= DEPOT_LEFT_M):
				_depot.set_active(not _depot.visible)
		if _depot.visible:
			_depot.update_from(sim, _awake)
			if not in_depot and on_line.position_m > DEPOT_LEFT_M:
				_depot.set_active(false)
	_update_shader_globals(delta)
	var camera := get_viewport().get_camera_3d()
	if camera != _camera:
		_camera = camera
		_apply_graphics()
	# After the camera has moved, because the city clears the view in front of it.
	if _city != null:
		_city.update_from(on_line.position_m)
	# The world outside the train stands still while the trip is paused, and
	# behind the loading screen.
	var lived := 0.0 if state == State.PAUSED or state == State.LOADING else delta
	if _crowd != null:
		_crowd.update_from(on_line, lived)
	if _weather != null:
		_weather.update_from(on_line, camera, _rig.current, lived)
	_light_headlights(_is_dark())
	if _panel_layer != null:
		_panel_layer.visible = _hud.screen == Hud.Screen.DRIVING and state != State.CUTSCENE
	_hud.panel_open = _panel != null and _panel.visible
	if _sound != null and state != State.LOADING:
		if _crowd != null:
			_sound.set_crowd(_crowd_level())
		_sound.update_from(on_line, _rig.current, lived)
	_tell_hud()
	_hud.update_from(sim, _driven)
	_diagnostics.position_m = on_line.position_m


func _new_sim() -> void:
	in_depot = trip.depot and _hud.depot_offered
	shift = Shift.new(map, trip) if trip.loop else null
	_walk = -1.0
	_dark.visible = false
	_run_over = false
	_choosing = false
	_run_waits = false
	_shadow = LineSim.new(route, trip.mode)
	if _depot != null:
		_depot.set_active(in_depot)
		_awake = 0.0
	_enter(Leg.DEPOT_OUT if in_depot else Leg.NORTH if trip.northbound else Leg.SOUTH)
	sim = TrainSim.new(_driven, trip.mode)
	var first := trip.first_stop(route)
	if in_depot:
		# Standing in the shed, doors shut, with the platform as the next stop.
		sim.position_m = map.start_m(leg)
		_shut_doors()
	elif first > 0:
		sim.next_station = first
		sim.position_m = _driven.stations[first].stop_m
	score = null
	if shift != null:
		score = shift.begin_run(trip.mode, first)
	elif not trip.free_drive:
		score = TripScore.new(map.route(Leg.SOUTH) if in_depot else _driven, trip.mode, first, trip.last_station(route))
		score.start_clock = trip.start_clock()
		score.is_single = not trip.northbound
	if _traffic != null:
		_traffic.set_active(trip.traffic)
		if trip.traffic:
			_traffic.setup(map, randi(), trip)
	_solo = SoloSignals.new(map)
	_signals().step(0.0, leg, sim)
	sim.authority_m = _signals().player_authority_m()
	_hud.trip = trip
	_hud.score = score
	_hud.on_loop = shift != null
	_hud.show_duty("")
	_hud.best_moment_offered = false
	_new_cab()
	_new_events()
	_hud.cab_offered = _panel != null
	_connect_sim()


## The train is on another leg of the line from now on.
func _enter(new_leg: int) -> void:
	leg = new_leg
	in_depot = leg == Leg.DEPOT_OUT
	var way := map.route(leg)
	if way != _driven:
		_driven = way
		_view.setup(way)
	_view.show_destination(map.is_northbound(leg))
	if _crowd != null:
		_crowd.set_leg(map, leg)
	if _sound != null:
		_sound.set_leg(map, leg)


func _shut_doors() -> void:
	sim.doors = TrainSim.Doors.CLOSED
	sim.door_fraction = 0.0


## What happens on this trip, or on this run of the loop.
func _new_events() -> void:
	_events = null
	if (not trip.free_drive or trip.loop) and ResourceLoader.exists(EVENTS):
		var here := trip.copy()
		# The events count the stations along the way the train goes.
		here.start_station = trip.first_stop(route) if score == null else score.first
		_events = load(EVENTS).new(randi(), here, _driven if Shift.is_run_leg(leg) else route)
		_events.started.connect(_on_event_started)
		_events.penalty.connect(_on_penalty)
		_events.ended.connect(_on_event_ended)
		_events.trip_failed.connect(_fail_trip)
		_events.set_traffic(trip.traffic)
	if _view.has_method("set_cab"):
		_view.set_cab(_cab, _events)


func _connect_sim() -> void:
	sim.doors_changed.connect(_on_doors_changed)
	sim.station_stopped.connect(_on_station_stopped)
	sim.station_missed.connect(_on_station_missed)
	sim.passed_red.connect(_on_passed_red)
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
	return clampf(maxf(near * _crowd.waiting_at(_platform_id()) / 60.0, _crowd.on_board / 200.0), 0.0, 1.0)


# --- The cab, the depot and the events ---

## The switches of a realistic trip: cold in the depot, else ready.
func _new_cab() -> void:
	if _panel_layer != null:
		_panel_layer.queue_free()
		_panel_layer = null
		_panel = null
	_cab = null
	_cab_step = -1
	if mode != TrainSim.Mode.REALISTIC or trip.mode != TrainSim.Mode.REALISTIC or not ResourceLoader.exists(CAB):
		return
	_cab = load(CAB).new(in_depot)
	_cab.alarm.connect(func(text: String) -> void: _hud.show_message(text))
	if ResourceLoader.exists(CAB_PANEL):
		_panel_layer = CanvasLayer.new()
		_panel_layer.name = "CabLayer"
		_panel_layer.layer = 11
		add_child(_panel_layer)
		_panel = load(CAB_PANEL).new()
		_panel.name = "CabPanel"
		_panel_layer.add_child(_panel)
		_panel.setup(_cab)
		if "platform_camera" in _view:
			_panel.platform_camera = _view.platform_camera
		if in_depot:
			_panel.open()


func _toggle_cab() -> void:
	if _panel == null or state != State.DRIVING or _walk >= 0.0:
		return
	_poke()
	if _panel.visible:
		_panel.close()
	else:
		_release_controls()
		_panel.open()


## The next line of the start-up list, printed when it changes.
func _show_startup() -> void:
	if not in_depot:
		return
	# The open panel prints the list itself.
	if _panel != null and _panel.visible and not _cab.ready_to_drive():
		return
	var next: int = _cab.next_step()
	var key: int = hash(_cab.step_text(next))
	if key != _cab_step and state == State.DRIVING:
		_cab_step = key
		var done: bool = _cab.ready_to_drive()
		_hud.show_message("Ready. Drive out to Uttara North at 25 km/h" if done else _cab.step_text(next), 8.0)


## A sign of life for the dead man's switch.
func _poke() -> void:
	if _cab != null:
		_cab.poke()


## Where the train is on the line, also while it is on another track.
func _on_line() -> TrainSim:
	if leg == Leg.SOUTH:
		return sim
	_shadow.position_m = map.main_chainage(leg, sim.position_m)
	_shadow.speed = sim.speed
	_shadow.accel = sim.accel
	_shadow.notch = sim.notch
	_shadow.doors = sim.doors
	_shadow.door_fraction = sim.door_fraction
	_shadow.next_station = _platform_id()
	_shadow.left = sim.distance_to_stop()
	if Shift.is_tail(leg) or leg == Leg.DEPOT_IN:
		# Nobody is told of the arrival at a turnback mark.
		_shadow.left = 0.0 if sim.doors != TrainSim.Doors.CLOSED else INF
	return _shadow


## The platform the train is at or goes to, by its number on the whole line. On
## the way out of a platform to a mark it is the one the train leaves.
func _platform_id() -> int:
	match leg:
		Leg.TAIL_SOUTH:
			return route.stations.size() - 1
		Leg.TAIL_NORTH:
			return 0
		Leg.DEPOT_IN:
			return 1
	return map.station_id(leg, clampi(sim.next_station, 0, _driven.stations.size() - 1))


## Signals and screen doors of the whole line, both ways.
func _update_track() -> void:
	var aspects: Dictionary = _signals().aspects()
	var held: float = _events.red_signal_m() if _events != null else -1.0
	if held >= 0.0:
		# The red signal of a trip without other trains, and the yellow one before it.
		aspects = aspects.duplicate()
		var before := -1
		for item in map.signals(leg):
			if absf(item.at_m - held) < 1.0:
				aspects[item.id] = Track.Aspect.RED
				if before >= 0 and aspects.get(before, Track.Aspect.GREEN) == Track.Aspect.GREEN:
					aspects[before] = Track.Aspect.YELLOW
			before = item.id
	_track.set_aspects(aspects)
	var open := {}
	if trip.traffic:
		for item: Dictionary in _traffic.open_platforms():
			open[Vector2i(item.station, int(item.northbound))] = item.fraction
	elif sim.door_fraction > 0.0:
		open[Vector2i(_platform_id(), int(map.is_northbound(leg)))] = sim.door_fraction
	for key: Vector2i in _open_doors:
		if not open.has(key):
			_track.set_platform_doors(key.x, key.y == 1, 0.0)
	for key: Vector2i in open:
		_track.set_platform_doors(key.x, key.y == 1, open[key])
	_open_doors = open


## The minutes to the next trains on the platform displays: one platform at a
## time, all of them in about a second.
func _update_boards(delta: float) -> void:
	if not trip.traffic:
		return
	_board_wait -= delta
	if _board_wait > 0.0:
		return
	_board_wait = 0.05
	_board = (_board + 1) % (route.stations.size() * 2)
	var station := _board / 2
	var north := _board % 2 == 1
	_track.set_next_trains(station, north, _traffic.next_trains(station, north))


## The lead track ends on the platform track, with the same ground under a
## standing train, so the routes change at a standstill and nothing moves.
func _check_depot_exit() -> void:
	var left := sim.distance_to_stop()
	if sim.speed != 0.0 or left > TrainSim.TOLERANCE_REALISTIC or left < -TrainSim.MISS_DISTANCE:
		return
	_change_leg(Leg.SOUTH)
	_hud.show_message("Uttara North. Open the doors" if sim.can_open_doors() else "Past the marker. Drive on to the next station", 6.0)
	Diagnostics.note("left the depot, %.2f m from the marker" % -left)


# --- The loop ---

## Puts the standing train on the next leg. Nothing moves: the routes lie on
## each other here, or the front and the rear of the train change their names.
func _change_leg(to: int) -> void:
	var at := map.other_end(leg, to, sim.position_m)
	_enter(to)
	var next := 0
	if sim.doors != TrainSim.Doors.CLOSED:
		# Still at the platform it came to. The first stop of the leg is the one after it.
		next = -1
	elif Shift.is_run_leg(to) and at > float(_driven.stations[0].stop_m) + TrainSim.MISS_DISTANCE:
		next = 1
	sim.change_route(_driven, at, next)
	_signals().step(0.0, leg, sim)
	if shift != null:
		shift.leg = leg
		score = null
		if shift.is_run():
			score = shift.begin_run(trip.mode, 0)
			_run_waits = true
			_new_events()
		_hud.score = score


## True until the doors open for the first time on a new run. The timetable
## starts then, however long the turnback took.
func _still_waiting() -> bool:
	if _run_waits and sim.doors == TrainSim.Doors.CLOSED and sim.speed == 0.0 and shift != null:
		score.start_clock = shift.clock()
		return true
	_run_waits = false
	return false


func _follow_loop(delta: float) -> void:
	if _run_over:
		_run_over = false
		_finish_run()
		return
	if _walk >= 0.0:
		_go_on_walking(delta)
		return
	if Shift.is_tail(leg):
		if sim.at_mark() and _cab != null and _cab.turn == CabSystems.Turn.NONE:
			_release_controls()
			_cab.begin_turn()
			_panel.open()
	elif leg == Leg.DEPOT_IN:
		if sim.at_mark():
			_end_shift("Train in Diabari depot")
	elif leg == Leg.CROSS_SOUTH or leg == Leg.CROSS_NORTH:
		var left := sim.distance_to_stop()
		if sim.speed == 0.0 and left <= sim.tolerance() and left >= -TrainSim.MISS_DISTANCE:
			_change_leg(shift.next())


## The doors have opened at the end of a run, or the train ran past it.
func _finish_run() -> void:
	if not Shift.is_run_leg(leg):
		if leg == Leg.CROSS_SOUTH or leg == Leg.CROSS_NORTH:
			_change_leg(shift.next())
		else:
			_fail_trip("You ran past the end of the track.")
		return
	if not shift.ends_lap():
		_change_leg(shift.next())
		return
	var lap := shift.close_lap()
	var best := career.best_lap(mode)
	if lap.full:
		career.record_lap(mode, lap.points)
	Diagnostics.note("lap %d: %.0f points in %.0f s, %d missed" % [lap.number, lap.points, lap.seconds, lap.missed])
	if shift.goes_to_depot():
		_hud.show_message("Lap done, %d of 100. This train goes to the depot" % roundi(lap.points), 6.0, lap.stars)
		_change_leg(shift.next())
		return
	if trip.level >= 0:
		_finish_trip(shift.last_lap)
		return
	_release_controls()
	_choosing = true
	_set_state(State.PAUSED)
	_hud.show_lap(lap, shift.last_lap.rows, _depot != null, best)


## The answer to the sheet after a lap.
func _on_lap_chosen(to_depot: bool) -> void:
	if not _choosing:
		return
	_choosing = false
	shift.to_depot = to_depot
	_set_state(State.DRIVING)
	_hud.show_paused(false)
	if to_depot:
		_hud.show_message("One more lap. It ends at Uttara Center, then the depot", 6.0)
	_change_leg(shift.next())


## The end of a shift that was not a career level, with its laps on a sheet.
func _end_shift(note := "") -> void:
	if state == State.FINISHED or shift == null:
		return
	if trip.level >= 0:
		_finish_trip(shift.last_lap)
		return
	_release_controls()
	var arrived := _choosing
	_choosing = false
	_set_state(State.FINISHED)
	var open := shift.open_lap()
	var stops_shown: Array = shift.last_lap.rows if shift.last_lap != null else open.get("rows", [])
	_hud.best_moment_offered = _film != null and _film.has_best_moment()
	Diagnostics.note("shift ended after %d laps, %.0f s" % [shift.laps.size(), shift.time])
	var films: Array = []
	if arrived and _films_wanted():
		films.append([Film.ARRIVAL, {"route": _driven}])
	_play_films(films, _hud.show_shift_end.bind(shift.laps, open, stops_shown, note if note != "" else "Easy" if mode == TrainSim.Mode.EASY else "Realistic",
			career.best_lap(mode)))


## The player takes the train out of service at Uttara Center.
func _on_to_depot() -> void:
	if state == State.DRIVING and _hud.depot_way_offered:
		shift.take_to_depot()
		if sim.doors == TrainSim.Doors.OPEN:
			_run_over = true
		else:
			_hud.show_message("This train goes to the depot after %s" % _driven.stations[sim.next_station].name_en, 5.0)


func _on_change_ends() -> void:
	if state != State.DRIVING or not _hud.change_offered:
		return
	_release_controls()
	if _panel != null:
		_panel.close()
	_walk = 0.0
	_walked = false


## The picture goes dark, the driver walks, and the picture comes back in the
## other cab. The train stands still, and a pause stops the walk too.
func _go_on_walking(delta: float) -> void:
	_walk += delta
	var there := WALK_FADE + WALK_TIME[mode]
	if _walk >= WALK_FADE and not _walked:
		_walked = true
		if _cab != null:
			_cab.arrive_in_cab()
		_change_leg(shift.next())
		_rig.look_ahead()
	_dark.visible = true
	_dark.color.a = clampf(_walk / WALK_FADE, 0.0, 1.0) if _walk < there else 1.0 - clampf((_walk - there) / WALK_FADE, 0.0, 1.0)
	if _walk >= there + WALK_FADE:
		_walk = -1.0
		_dark.visible = false
		if _panel != null:
			_panel.open()


## Under the desk and over everything else.
func _add_dark() -> void:
	var over := CanvasLayer.new()
	over.name = "Dark"
	over.layer = 9
	_dark = ColorRect.new()
	_dark.color = Color(0, 0, 0, 0)
	_dark.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dark.visible = false
	over.add_child(_dark)
	add_child(over)


# --- Red signals of real trains ---

## Who works the signals: the other trains, or nobody but the player.
func _signals() -> Variant:
	return _traffic if trip.traffic else _solo


## Why the signal ahead is red, once it is near enough to matter. Else empty.
func _red_reason() -> String:
	if sim.authority_m == INF or sim.authority_m - sim.position_m > RED_SEEN_M:
		return ""
	# A departure signal is spoken of when the train is about to leave.
	if sim.authority_m > _driven.stations[clampi(sim.next_station, 0, _driven.stations.size() - 1)].stop_m and sim.speed > 0.0:
		return ""
	return _signals().reason_for_red()


## Seconds of this frame that a red signal took from the player.
func _time_lost(delta: float) -> float:
	if _red_reason() == "":
		return 0.0
	if sim.doors != TrainSim.Doors.CLOSED:
		return delta if sim.can_close_doors() else 0.0
	return delta * clampf(1.0 - sim.speed / _driven.speed_limit_at(sim.position_m), 0.0, 1.0)


# --- What the display says about the line ---

func _tell_hud() -> void:
	_hud.northbound = map.is_northbound(leg)
	_hud.line_at = _line_place(leg, sim.position_m)
	_hud.doors_blocked = Shift.is_tail(leg) or leg == Leg.DEPOT_IN
	_hud.stop_label = ""
	_hud.stop_text = ""
	if _hud.doors_blocked:
		if sim.doors != TrainSim.Doors.CLOSED:
			_hud.stop_text = route.stations[_platform_id()].name_en
		else:
			_hud.stop_label = "Stop at"
			_hud.stop_text = "Diabari Depot" if leg == Leg.DEPOT_IN else "Turnback mark"
	_hud.change_offered = shift != null and state == State.DRIVING and Shift.is_tail(leg) and _walk < 0.0 and sim.at_mark() \
			and (_cab == null or _cab.turn == CabSystems.Turn.WALK)
	_hud.depot_way_offered = shift != null and state == State.DRIVING and _depot != null and shift.can_go_to_depot(sim)
	if state != State.DRIVING:
		return
	var red := _red_reason()
	var moving := ""
	if red != "" and sim.speed > 0.0 and sim.doors == TrainSim.Doors.CLOSED:
		moving = "Red signal ahead. %s. %s" % [red, "The train brakes by itself" if mode == TrainSim.Mode.EASY else "Stop before it"]
	if moving != "":
		_hud.show_duty(moving)
	elif shift != null:
		var step := ""
		if _cab != null and _cab.turn != CabSystems.Turn.NONE:
			step = _cab.turn_text()
		elif _cab != null and not _cab.ready_to_drive():
			step = _cab.step_text(_cab.next_step())
		_hud.show_duty(shift.duty(sim, red, step, _walk >= 0.0))
	elif red != "" and (sim.doors == TrainSim.Doors.CLOSED or sim.can_close_doors()):
		_hud.show_duty("Red signal. %s. Wait for green" % red)
	else:
		_hud.show_duty("")
	_hud.other_trains = _other_trains()


## Places of the other trains for the line diagram: see HudLine.others.
func _other_trains() -> PackedVector2Array:
	var out := PackedVector2Array()
	if trip.traffic:
		for item: Dictionary in _traffic.marks():
			out.append(Vector2(_line_place(item.leg, item.m), 1.0 if item.northbound else 0.0))
	return out


## Place on the line diagram in stations: past the ends on a turnback, and in
## front of the first station in the depot.
func _line_place(on: int, m: float) -> float:
	var last := route.stations.size() - 1.0
	var way := map.route(on)
	var done := clampf(inverse_lerp(map.start_m(on), way.stations[-1].stop_m, m), 0.0, 1.0)
	match on:
		Leg.NORTH:
			return last - _hud.place_on_line(m, way)
		Leg.TAIL_SOUTH:
			return last + TURNBACK_AT * done
		Leg.CROSS_SOUTH:
			return last + TURNBACK_AT * (1.0 - done)
		Leg.TAIL_NORTH:
			return -TURNBACK_AT * done
		Leg.CROSS_NORTH, Leg.DEPOT_OUT:
			return -TURNBACK_AT * (1.0 - done)
		Leg.DEPOT_IN:
			return lerpf(1.0, -TURNBACK_AT, done)
	return _hud.place_on_line(m, way)


func _grip() -> float:
	return _weather.grip if _weather != null and "grip" in _weather else 1.0


func _on_event_started(_kind: int, text: String) -> void:
	_hud.show_message(text, 5.0)


## Only what the driver waits for is said. The kinds are those of TripEvents.
func _on_event_ended(kind: int) -> void:
	if kind == 1:
		_hud.show_message("The door is clear. Close the doors", 4.0)
	elif kind == 4:
		_hud.show_message("Signal clear. Drive on", 4.0)


func _on_penalty(points: float, text: String) -> void:
	if score != null or shift != null:
		if shift != null:
			shift.penalise(points)
		else:
			score.penalise(points)
		_hud.show_message("%s: %d points off" % [text, roundi(points)], 4.0)


func _fail_trip(text: String) -> void:
	if state == State.FINISHED:
		return
	_release_controls()
	_set_state(State.FINISHED)
	_hud.show_failed(text)
	Diagnostics.note("trip failed: %s" % text)


# --- Cutscenes ---

func _films_wanted() -> bool:
	return _film != null and settings.cutscenes and (_can_draw() or films_without_screen)


## Plays each [id, extra] in turn and then calls `after`. The trip stands still.
func _play_films(films: Array, after: Callable) -> void:
	if films.is_empty():
		if after.is_valid():
			after.call()
		return
	_release_controls()
	_films = films
	_after_films = after
	_state_after_films = state
	state = State.CUTSCENE
	_next_film()


func _next_film() -> void:
	var film: Array = _films.pop_front()
	# The film stops the frames of Main, so the panel is put away here.
	if _panel_layer != null:
		_panel_layer.visible = false
	_film.play(film[0], film[1])


func _on_film_finished(_id: int) -> void:
	if state != State.CUTSCENE:
		return
	if not _films.is_empty():
		_next_film()
		return
	state = _state_after_films
	_set_look()
	if _after_films.is_valid():
		_after_films.call()
	_diagnostics.reset_window()
	# The phone may have been put away while the film ran.
	if _away:
		pause()


## Leaving a trip also leaves its cutscene.
func _stop_films() -> void:
	_films = []
	_after_films = Callable()
	if _film != null and _film.playing:
		state = State.START
		_film.skip()


func _on_best_moment() -> void:
	if _film != null and state == State.FINISHED:
		_play_films([[Film.BEST_MOMENT, {}]], Callable())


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
		_poke()
		if state == State.DRIVING:
			sim.set_go(pressed and _walk < 0.0))
	_hud.brake_changed.connect(func(pressed: bool) -> void:
		_poke()
		if state == State.DRIVING:
			sim.set_brake(pressed))
	_hud.notch_selected.connect(func(n: int) -> void:
		_poke()
		if state == State.DRIVING:
			sim.set_notch(n if _walk < 0.0 else mini(n, 0)))
	_hud.doors_pressed.connect(func() -> void:
		_poke()
		if state == State.DRIVING and _walk < 0.0 and not (_hud.doors_blocked and sim.doors == TrainSim.Doors.CLOSED):
			sim.press_doors())
	_hud.emergency_pressed.connect(func() -> void:
		if state == State.DRIVING:
			sim.emergency_brake())
	_hud.horn_changed.connect(func(pressed: bool) -> void:
		_poke()
		if pressed and _events != null and state == State.DRIVING:
			_events.horn()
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
	_hud.level_selected.connect(start_level)
	_hud.best_moment_pressed.connect(_on_best_moment)
	_hud.cab_pressed.connect(_toggle_cab)
	_hud.change_ends_pressed.connect(_on_change_ends)
	_hud.depot_way_pressed.connect(_on_to_depot)
	_hud.lap_chosen.connect(_on_lap_chosen)
	_hud.shift_end_pressed.connect(_end_shift)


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
	if state == State.CUTSCENE:
		_film.skip()
		return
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
	if score != null and Shift.is_run_leg(leg):
		_show_result(score.stopped(index, error_m))
	elif Shift.is_run_leg(leg) and index != trip.first_stop(route):
		_hud.show_message("%s: %s" % [_driven.stations[index].name_en, TripScore.error_text(error_m)], 4.0)


## On a run the events say so, and end the trip.
func _on_passed_red() -> void:
	if _events == null or not Shift.is_run_leg(leg):
		_fail_trip.call_deferred("You passed a red signal.")


func _on_station_missed(index: int) -> void:
	if not Shift.is_run_leg(leg):
		return
	if score != null:
		_show_result(score.missed(index))
	else:
		_hud.show_message("%s missed" % _driven.stations[index].name_en, 4.0)
	if index == _last_stop() and index < _driven.stations.size() - 1:
		_on_trip_completed()


## The stop where this run ends, counted along the way the train goes.
func _last_stop() -> int:
	return score.last if score != null else trip.last_station(route)


func _show_result(row: Dictionary) -> void:
	if row.is_empty():
		return
	_hud.show_message(TripScore.result_line(row), 5.0, row.stars)
	Diagnostics.note("%s: %.2f m, %.0f s late, %.0f points" % [row.name, row.error_m, row.late_s, row.points])


func _on_doors_changed(doors: int) -> void:
	if doors == TrainSim.Doors.CLOSED and score != null:
		score.departed()
	# A shorter trip ends as the doors open at its last station.
	var last := _last_stop()
	if doors == TrainSim.Doors.OPEN and Shift.is_run_leg(leg) and sim.next_station == last and last < _driven.stations.size() - 1:
		_on_trip_completed()


func _on_overspeed(active: bool) -> void:
	if active:
		_hud.show_message("Too fast, slow down")


func _on_emergency(reason: String) -> void:
	_hud.show_message(reason)
	if score != null:
		score.emergency_used()
	Diagnostics.note("emergency brake: %s" % reason)


func _on_trip_completed() -> void:
	if state == State.FINISHED:
		return
	if in_depot:
		_fail_trip("You ran past the Uttara North stop marker and off the end of the lead track.")
		return
	if shift != null:
		_run_over = true
		return
	_release_controls()
	if score == null:
		_set_state(State.FINISHED)
		var driven: float = sim.position_m - float(_driven.stations[trip.first_stop(route)].stop_m)
		_hud.show_ended(driven)
		Diagnostics.note("free drive finished after %.0f m" % driven)
		return
	_finish_trip(score)


## Marks a finished trip, or the lap of a career level, and shows its sheets.
func _finish_trip(marked: TripScore) -> void:
	if state == State.FINISHED:
		return
	_release_controls()
	_set_state(State.FINISHED)
	var new_best := marked.save_best()
	var rows := marked.rows
	var summary := {
		"points": marked.trip_points(),
		"stars": marked.trip_stars(),
		"verdict": marked.verdict(),
		"best": TripScore.best(mode) if marked.is_full() else -1.0,
		"new_best": new_best,
	}
	var result := {}
	if trip.level >= 0:
		var won := Career.rate(trip.level, marked)
		var got := career.record(trip.level, won, marked.trip_points())
		result = {"level": trip.level, "stars": won, "reached": Career.reached_text(trip.level, marked), "unlocked": got.unlocked}
	Diagnostics.note("trip finished, %d stops, %.0f points" % [rows.size(), marked.trip_points()])
	var films: Array = []
	if _films_wanted():
		var arrived: bool = not rows.is_empty() and not rows[-1].missed
		if (marked.is_full() or marked.planned > 8) and arrived and Shift.is_run_leg(leg):
			films.append([Film.ARRIVAL, {"route": _driven}])
		if not result.get("unlocked", []).is_empty():
			var opened: int = result.unlocked[0]
			films.append([Film.UNLOCK, {"item": Career.item_of(opened), "title": Career.LEVELS[opened].title}])
	_hud.best_moment_offered = _film != null and _film.has_best_moment()
	_play_films(films, _show_sheets.bind(rows, summary, result))


## The trip sheet, and over it the result of a career level.
func _show_sheets(rows: Array, summary: Dictionary, result: Dictionary) -> void:
	_hud.show_finished(rows, summary)
	if not result.is_empty():
		_hud.show_result(result)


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
	if _traffic != null:
		_traffic.set_level(_level)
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
func _light_headlights(on: bool) -> void:
	var beam := _view.find_child("Headlight", true, false) as Node3D
	if beam != null:
		var switched: bool = _cab == null or _cab.state(CAB_HEADLIGHTS) > 0.0
		beam.visible = switched and (on or _level == GraphicsQuality.Level.ULTRA)


## Cables and tapes near the line move with the train's wind, which outlasts it a little.
func _update_shader_globals(delta: float) -> void:
	_wind = move_toward(_wind, clampf(sim.speed / 22.0, 0.0, 1.0), delta * 0.5)
	RenderingServer.global_shader_parameter_set(&"train_wind", _wind)
	RenderingServer.global_shader_parameter_set(&"train_position", _driven.transform_at(sim.position_m).origin)


func _limit_resolution() -> void:
	if OS.has_feature("mobile"):
		get_viewport().scaling_3d_scale = clampf(MOBILE_3D_LINES[_level] / maxf(get_window().size.y, 1.0), 0.5, 1.0)
