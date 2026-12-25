class_name CutscenePlayer
extends Node
## The six short films, made in the game's own scene with their own camera.
##
## While one plays, Main stands still: the player steps a stand-in TrainSim and moves the
## train, the track, the city and the weather itself. The real sim is never touched, and at
## the end, watched or skipped, everything is put back.
##
## Extras for play():
##   TRIP_START: "station"   the station index along the route, else the sim's next station
##   TRIP_START, ARRIVAL:    "route" the way the train goes, else the southbound line
##   UNLOCK:     "item"      rain, fog, night, rush, longer, realistic or depot
##               "title"     the name to show, else one made from the item

enum Id { OPENING, TRIP_START, ARRIVAL, BEST_MOMENT, DEPOT, UNLOCK }

const SUNRISE := 5.75
const EARLY := 5.0
const ITEMS := {"rain": "Monsoon rain", "fog": "Winter fog", "night": "Night driving", "rush": "Rush hour",
		"longer": "Longer route", "loop": "The loop", "realistic": "Realistic driving", "depot": "The Diabari depot"}

signal finished(id: int)

var playing := false
var recorder := TripRecorder.new()
var camera: Camera3D
## What the camera is showing now, for the tests.
var subject := Vector3.ZERO
var time := 0.0
var length := 0.0

var _main: Node
var _id := -1
var _screen: FilmScreen
var _stage: TrainSim
var _route: RouteData
var _shots: Array[Dictionary] = []
var _motion := Callable()  # time -> Vector2(front chainage on the train's route, doors)
var _words := Callable()  # time -> [title, caption, title alpha]
var _effect := Callable()  # time -> void
## The train beside the southbound line, for everything that knows only that one.
var _beside: Main.LineSim
var _train_route: RouteData
var _lead: LeadRoute
var _depot: Depot
var _own_depot := false
var _crowd: Node3D
var _saved := {}
var _queued := []
var _first_stop := -1
var _sim_seen: TrainSim
var _last_front := 0.0


func setup(main: Node) -> void:
	_main = main
	process_mode = Node.PROCESS_MODE_ALWAYS
	camera = Camera3D.new()
	camera.name = "FilmCamera"
	camera.far = CameraRig.FAR
	camera.near = 0.5
	add_child(camera)


func has_best_moment() -> bool:
	return recorder.has_best()


func play(id: int, extra := {}) -> void:
	if playing or _main == null:
		return
	if _main.state == Main.State.LOADING:
		# The new look is still being made ready. Start when it is.
		_queued = [id, extra]
		return
	if id == Id.BEST_MOMENT and not recorder.has_best():
		finished.emit.call_deferred(id)
		return
	playing = true
	_id = id
	time = 0.0
	_save()
	_route = extra.get("route", _main.route)
	if id == Id.BEST_MOMENT and recorder.route != null:
		_route = recorder.route
	_train_route = _saved.train_route
	_stage = TrainSim.new(_route, TrainSim.Mode.EASY)
	_beside = null if _route == _main.route else Main.LineSim.new(_main.route, TrainSim.Mode.EASY)
	_stage.doors = TrainSim.Doors.CLOSED
	_stage.door_fraction = 0.0
	_shots.clear()
	_motion = Callable()
	_words = Callable()
	_effect = Callable()
	_screen = FilmScreen.new()
	_screen.tapped.connect(skip)
	add_child(_screen)
	match id:
		Id.OPENING:
			_opening()
		Id.TRIP_START:
			_trip_start(extra.get("station", _main.sim.next_station))
		Id.ARRIVAL:
			_arrival()
		Id.BEST_MOMENT:
			_best_moment()
		Id.DEPOT:
			_wake_up()
		_:
			_unlock(String(extra.get("item", "longer")), extra)
	length = 0.0
	for shot in _shots:
		shot.from = length
		length += shot.d
	_last_front = _motion.call(0.0).x
	camera.make_current()
	_main._apply_graphics()
	advance(0.0)


func skip() -> void:
	if _queued.size() > 0:
		var id: int = _queued[0]
		_queued = []
		finished.emit(id)
	if playing:
		_finish()


func _process(delta: float) -> void:
	if playing:
		advance(delta)
	elif _main != null:
		if not _queued.is_empty() and _main.state != Main.State.LOADING:
			var next := _queued
			_queued = []
			play(next[0], next[1])
		elif _main.state == Main.State.DRIVING:
			_record(delta)


## The screen doors beside the film's train, and the signal in front of it. The
## game puts its own back in the next frame.
func _show_platform(fraction: float) -> void:
	var track: Track = _main._track
	var north := _beside != null
	var way: int = Main.Leg.NORTH if north else Main.Leg.SOUTH
	if _lead != null and _train_route == _lead:
		return
	for i in _route.stations.size():
		if absf(_route.stations[i].stop_m - _stage.position_m) < 3.0:
			track.set_platform_doors(_main.map.station_id(way, i), north, fraction)
	var ahead := {}
	for item: Dictionary in _main.map.signals(way):
		ahead[item.id] = Track.Aspect.RED if item.at_m < _stage.position_m or (item.station >= 0 and fraction > 0.0) else Track.Aspect.GREEN
	track.set_aspects(ahead)


func _record(delta: float) -> void:
	var sim: TrainSim = _main.sim
	if sim != _sim_seen or (_main._driven != recorder.route and Shift.is_run_leg(_main.leg)):
		# The turnbacks of the loop are too short to replace the run before them.
		var is_new := sim != _sim_seen
		_sim_seen = sim
		recorder.reset()
		recorder.route = _main._driven
		var station_count: int = _main.route.stations.size()
		_first_stop = sim.next_station
		if is_new:
			sim.station_stopped.connect(func(station: int, error_m: float) -> void:
				# Not the start, and no stop on the short legs between two runs.
				if sim == _sim_seen and station != _first_stop and station < station_count and _main._driven == recorder.route:
					recorder.stopped(station, error_m))
	if _main._driven == recorder.route:
		recorder.add(delta, sim)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED:
		skip()


## One frame of the film. _process calls it; tests call it too.
func advance(delta: float) -> void:
	if not playing:
		return
	time += delta
	if time >= length:
		_finish()
		return
	var shot := _shots[0]
	for next in _shots:
		if time >= next.from:
			shot = next
	var share := smoothstep(0.0, 1.0, (time - shot.from) / shot.d)

	var move: Vector2 = _motion.call(time)
	var speed := absf(move.x - _last_front) / delta if delta > 0.0 else 0.0
	_last_front = move.x
	_stage.position_m = move.x
	_stage.speed = minf(speed, 28.0)
	_stage.door_fraction = move.y
	_stage.doors = TrainSim.Doors.CLOSED if move.y <= 0.0 else TrainSim.Doors.OPEN if move.y >= 1.0 else TrainSim.Doors.CLOSING
	var view: TrainView = _main._view
	view.update_from(_stage)
	var line_m := move.x
	if _lead != null and _train_route == _lead:
		line_m = _lead.main_chainage(move.x)
	elif _beside != null:
		line_m = _main.map.main_chainage(Main.Leg.NORTH, move.x)
		_beside.position_m = line_m
		_beside.speed = _stage.speed
		_beside.left = _stage.distance_to_stop()
		_beside.door_fraction = _stage.door_fraction
		_beside.doors = _stage.doors
		_beside.next_station = _main.map.station_id(Main.Leg.NORTH, _stage.next_station)
	_show_platform(move.y)
	if _effect.is_valid():
		_effect.call(time)

	var eye: Vector3
	var look: Vector3
	if shot.has("ride"):  # eye travels with the train
		var here := _train_route.transform_at(move.x + shot.ride[0])
		eye = here * (shot.ride[1] as Vector3)
	else:
		eye = (shot.a as Vector3).lerp(shot.b, share)
	if shot.has("watch"):
		look = _train_route.transform_at(move.x + shot.watch[0]) * (shot.watch[1] as Vector3)
	else:
		look = (shot.la as Vector3).lerp(shot.lb, share)
	var aim := Transform3D(Basis.looking_at(look - eye, Vector3.UP), eye)
	if shot.get("into_cab", false):
		# Over the driver's shoulder and down into the seat.
		aim = view.cab_transform().orthonormalized() * Transform3D(Basis.IDENTITY, Vector3(0.15, 0.2, 0.9) * (1.0 - share))
		look = view.cab_transform() * Vector3(0, 0, -8)
	camera.global_transform = aim
	camera.fov = lerpf(shot.fov, shot.get("fov_to", shot.fov), share)
	camera.near = 0.12 if shot.get("into_cab", false) else 0.5
	subject = look

	var city: Node = _main._city
	if city != null:
		city.update_from(line_m)
	var weather: Node = _main._weather
	if weather != null:
		weather.update_from(_beside if _beside != null else _stage, camera, CameraRig.View.OUTSIDE, delta)
	if _crowd != null:
		_crowd.update_from(_beside if _beside != null else _stage, delta)
	RenderingServer.global_shader_parameter_set(&"train_position", _train_route.transform_at(move.x).origin)
	if _words.is_valid():
		var words: Array = _words.call(time)
		_screen.show_text(words[0], words[1], words[2])


# --- Keeping and restoring ---

func _save() -> void:
	var hud: CanvasLayer = _main._hud
	_saved = {
		"processing": _main.is_processing(),
		"hud": hud.visible,
		"hud_mode": hud.process_mode,
		"camera": get_viewport().get_camera_3d(),
		"train_route": _main._view._route,
		"hud_desk": _main._view.hud_desk,
	}
	if _main._weather != null:
		_saved.hour = _main._weather.hour
		_saved.weather = _main._weather.weather
	if _main._crowd != null:
		_saved.crowd = _main._crowd.visible
	_saved.pantographs = _main._view._pantographs.map(func(arm: Pantograph) -> float: return arm._y)
	_saved.beam = (_main._view.find_child("Headlight", true, false) as Node3D).visible
	_main.set_process(false)
	hud.visible = false
	hud.process_mode = Node.PROCESS_MODE_DISABLED
	_main._view.hud_desk = true


func _finish() -> void:
	playing = false
	_screen.queue_free()
	_screen = null
	if _crowd != null:
		_crowd.queue_free()
		_crowd = null
	var view: TrainView = _main._view
	if view._route != _saved.train_route:
		view.setup(_saved.train_route)
	view.hud_desk = _saved.hud_desk
	view.update_from(_main.sim)
	if _depot != null:
		if _own_depot:
			_depot.queue_free()
		else:
			_depot.set_active(_saved.depot_active)
			_depot.update_from(_main.sim, _saved.depot_awake)
		_depot = null
	_lead = null
	if _main._weather != null:
		_main._weather.set_trip(_saved.hour, _saved.weather)
	if _main._crowd != null:
		_main._crowd.visible = _saved.crowd
	if _saved.camera != null:
		_saved.camera.make_current()
	_main._apply_graphics()
	var hud: CanvasLayer = _main._hud
	hud.process_mode = _saved.hud_mode
	hud.visible = _saved.hud
	for i in view._pantographs.size():
		var arm := view._pantographs[i]
		arm._y = _saved.pantographs[i]
		arm._v = 0.0
		arm._pose(arm._y)
		arm._flash.visible = false
	_main._refresh(0.0)
	(view.find_child("Headlight", true, false) as Node3D).visible = _saved.beam
	_main.set_process(_saved.processing)
	finished.emit(_id)


# --- Parts of the sets ---

func _at(side: float, up: float, m: float) -> Vector3:
	return _route.transform_at(m) * Vector3(side, up, 0.0)


func _shot(d: float, a: Vector3, b: Vector3, la: Vector3, lb: Vector3, fov := 50.0, more := {}) -> void:
	var shot := {"d": d, "a": a, "b": b, "la": la, "lb": lb, "fov": fov}
	shot.merge(more, true)
	_shots.append(shot)


## The train goes onto `route` for this film, or stays on the line.
func _train_on(route: RouteData) -> void:
	_train_route = route
	_main._view.setup(route)


func _set_weather(hour: float, weather := -1) -> void:
	if _main._weather != null:
		_main._weather.set_trip(hour, _saved.weather if weather < 0 else weather)


## Passengers of the film's own, so that those of the trip are left as they were.
func _add_crowd(hour: float) -> void:
	if _main._crowd == null:
		return
	_main._crowd.visible = false
	_crowd = load(Main.PEOPLE).new()
	add_child(_crowd)
	_crowd.build(_main.route, _main._view)
	if _beside != null:
		_crowd.set_leg(_main.map, Main.Leg.NORTH)
	_crowd.set_trip(hour, _saved.get("weather", 0))
	_crowd.set_quality(GraphicsQuality.level())


func _use_depot() -> Depot:
	_depot = _main.get("_depot") as Depot
	_own_depot = _depot == null
	if _own_depot:
		_depot = Depot.new()
		add_child(_depot)
		_depot.build(_route)
	else:
		_saved.depot_active = _depot.is_active()
		_saved.depot_awake = _depot.awake
	_depot.set_active(true)
	return _depot


# --- 1: sunrise over Diabari, the city, the train, the title ---

func _opening() -> void:
	var depot := _use_depot()
	_set_weather(SUNRISE, TripSetup.Weather.CLEAR)
	_train_on(_route)
	var stop: float = _route.stations[0].stop_m
	# Aimed just over the shed's roof, which is what is seen from up here.
	_shot(8.0, depot.point(5, 46, -500), depot.point(20, 36, -545), depot.point(62, 11.5, -690), depot.point(61, 11, -660), 55.0)
	_shot(6.5, _at(-9.5, 3.0, 292), _at(-9.5, 5.0, 300), Vector3.ZERO, Vector3.ZERO, 45.0, {"watch": [-12.0, Vector3(0, 2, 0)]})
	_shot(8.0, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, 55.0,
			{"ride": [16.0, Vector3(-9, 7.5, 0)], "watch": [-22.0, Vector3(0, 2, 0)]})
	_motion = func(t: float) -> Vector2:
		var run := maxf(t - 8.0, 0.0)
		return Vector2(stop + 9.0 * run + 0.25 * run * run, 0.0)
	_words = func(t: float) -> Array:
		return ["মেট্রো চালক\nMetro Chalok" if t > 16.0 else "", "Dhaka, sunrise" if t > 1.0 and t < 7.0 else "",
				clampf((t - 16.0) / 2.0, 0.0, 1.0)]


# --- 2: boarding, doors, green signal, into the cab ---

func _trip_start(station: int) -> void:
	station = clampi(station, 0, _route.stations.size() - 1)
	var stop: float = _route.stations[station].stop_m
	_train_on(_route)
	_add_crowd(_saved.get("hour", 8.0))
	var signal_m: float = _route.stations[station].platform_end_m + 6.0
	var lamp := _at(Track.SIGN_X, LineParts.lamp_height(Track.Aspect.GREEN), signal_m)
	_shot(3.4, _at(-4.6, 3.5, stop + 3), _at(-4.2, 3.3, stop - 4), _at(-1.4, 2.0, stop - 17), _at(-1.4, 2.0, stop - 24), 55.0)
	_shot(1.6, _at(-0.3, 2.9, signal_m - 9), _at(-0.8, 3.0, signal_m - 7), lamp, lamp, 38.0)
	_shot(2.6, Vector3.ZERO, Vector3.UP, Vector3.FORWARD, Vector3.FORWARD, 62.0, {"into_cab": true, "fov_to": 58.0})
	_motion = func(_t: float) -> Vector2: return Vector2(stop, 1.0 - smoothstep(2.0, 3.2, _t))
	_stage.next_station = station + 1
	_words = func(t: float) -> Array:
		return ["", _route.stations[station].name_en if t < 3.4 else "", 0.0]


# --- 3: the train rolls in, the crowd walks out ---

func _arrival() -> void:
	var last := _route.stations.size() - 1
	var stop: float = _route.stations[last].stop_m
	_train_on(_route)
	_stage.next_station = last
	_add_crowd(_saved.get("hour", 8.0))
	_shot(5.6, _at(-4.6, 3.6, stop + 4), _at(-4.6, 3.6, stop + 4), Vector3.ZERO, Vector3.ZERO, 50.0,
			{"watch": [-4.0, Vector3(0, 2.0, 0)]})
	_shot(4.4, _at(-5.6, 3.9, stop - 3), _at(-5.4, 4.3, stop - 14), _at(-2.0, 1.8, stop - 38), _at(-2.0, 1.8, stop - 46), 55.0)
	_motion = func(t: float) -> Vector2:
		var left := 1.0 - clampf(t / 5.4, 0.0, 1.0)
		return Vector2(stop - 80.0 * left * left, smoothstep(5.6, 6.8, t))
	_words = func(t: float) -> Array:
		return ["", "%s. Thank you for travelling by metro." % _route.stations[-1].name_en if t > 6.0 else "", 0.0]


# --- 4: the best stop again ---

func _best_moment() -> void:
	var station: int = recorder.best.station
	var stop: float = _route.stations[station].stop_m
	_train_on(_route)
	_stage.next_station = station
	_shot(8.0, _at(-4.6, 3.3, stop + 5), _at(-4.6, 3.3, stop + 5), Vector3.ZERO, Vector3.ZERO, 48.0,
			{"watch": [-3.0, Vector3(0, 1.9, 0)]})
	# The nose at the mark, from between the tracks: the platform has its end fence.
	_shot(4.5, _at(3.3, 2.3, stop + 3.4), _at(2.9, 2.0, stop + 2.8), _at(0.2, 1.2, stop - 3), _at(0.2, 1.2, stop - 3), 52.0)
	_motion = func(t: float) -> Vector2: return Vector2(recorder.at(t - 10.0).x, 0.0)
	var text := "Best stop: %s, %.2f m from the mark" % [_route.stations[station].name_en, absf(recorder.best.error_m)]
	_words = func(_t: float) -> Array: return ["", text, 0.0]


# --- 5: lights, pantograph, spark ---

func _wake_up() -> void:
	var depot := _use_depot()
	_set_weather(EARLY)
	_lead = depot.lead_route() as LeadRoute
	_train_on(_lead)
	var front := LeadRoute.START_M
	var panto_m := front - TrainMesh.CAR_LENGTH * 1.5 - TrainMesh.PANTOGRAPH.z
	_shot(4.5, depot.point(55.5, 3.2, -614), depot.point(56.5, 3.5, -621), depot.point(61, 3.0, -650), depot.point(61, 3.0, -650), 58.0)
	_shot(5.0, depot.point(59.6, 5.7, panto_m + 6.0), depot.point(59.8, 5.9, panto_m + 4.6),
			depot.point(62, 4.9, panto_m), depot.point(62, 5.1, panto_m), 36.0)
	_shot(4.0, depot.point(65.0, 2.0, -612), depot.point(64.2, 2.2, -617), depot.point(62, 2.4, front), depot.point(62, 2.4, front), 48.0)
	_motion = func(_t: float) -> Vector2: return Vector2(_lead.start_m, 0.0)
	_effect = func(t: float) -> void:
		# The lamps come on in three banks.
		_depot.update_from(_stage, 0.0 if t < 1.0 else 0.35 if t < 1.8 else 0.65 if t < 2.6 else 1.0)
		_lower_pantographs(smoothstep(5.2, 7.6, t))
		var beam := _main._view.find_child("Headlight", true, false) as Node3D
		if beam != null:
			beam.visible = t > 10.0
	_words = func(t: float) -> Array:
		return ["", "Diabari depot, 5:00" if t < 4.5 else "Pantograph up" if t > 5.0 and t < 9.5 else "", 0.0]


## Holds the pantographs at `raised`, 0 folded to 1 on the wire, with a spark as they touch.
func _lower_pantographs(raised: float) -> void:
	for arm: Pantograph in _main._view._pantographs:
		var y := lerpf(TrainMesh.PANTOGRAPH.y + 0.45, Pantograph.WIRE_Y, raised)
		var touching := raised >= 1.0 and arm._y < Pantograph.WIRE_Y - 0.001 and playing
		arm._y = y
		arm._v = 0.0
		arm._pose(y)
		if touching:
			arm._sparks.restart()
			arm._sparks.emitting = true
		arm._flash.visible = playing and raised > 0.985 and raised < 1.0


# --- 6: the new thing ---

func _unlock(item: String, extra: Dictionary) -> void:
	var title: String = extra.get("title", ITEMS.get(item, item.capitalize()))
	var hour: float = _saved.get("hour", 9.0)
	_words = func(t: float) -> Array: return ["", "Unlocked: " + title if t > 0.6 else "", 0.0]
	_train_on(_route)
	var from := 320.0
	match item:
		"depot":
			var depot := _use_depot()
			_motion = func(_t: float) -> Vector2: return Vector2(_route.stations[0].stop_m, 0.0)
			# At the open front, with the name over it.
			_shot(6.0, depot.point(80, 14, -568), depot.point(72, 8, -590), depot.point(62, 6, -626), depot.point(62, 6, -626), 55.0)
			return
		"realistic":
			var stop: float = _route.stations[0].stop_m
			_motion = func(_t: float) -> Vector2: return Vector2(stop, 0.0)
			_shot(6.0, Vector3.ZERO, Vector3.UP, Vector3.FORWARD, Vector3.FORWARD, 66.0, {"into_cab": true, "fov_to": 56.0})
			return
		"rain":
			_set_weather(hour, TripSetup.Weather.RAIN)
		"fog":
			_set_weather(7.0, TripSetup.Weather.FOG)
		"night":
			_set_weather(20.5)
		"rush":
			var stop: float = _route.stations[5].stop_m
			_stage.next_station = 5
			_add_crowd(8.5)
			_motion = func(_t: float) -> Vector2: return Vector2(stop, 1.0)
			_shot(6.0, _at(-5.2, 3.8, stop), _at(-5.0, 4.0, stop - 12), _at(-2.4, 1.8, stop - 30), _at(-2.4, 1.8, stop - 42), 58.0)
			return
		_:
			from = 5080.0
	_motion = func(t: float) -> Vector2: return Vector2(from + 14.0 * t, 0.0)
	_shot(6.0, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, 55.0,
			{"ride": [20.0, Vector3(-8.5, 6.0, 0)], "watch": [-16.0, Vector3(0, 2.2, 0)]})
