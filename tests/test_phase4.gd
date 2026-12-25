extends SceneTree
## Realistic mode and the career through the real main scene: every level can be
## started and finished, the back button works on every new screen, a full
## realistic trip goes from the depot to Agargaon, and films hand back the game.

const DT := 1.0 / 30.0

var _failed := 0
var _main: Main
var _hud: Hud
var _steps := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		_failed += 1


func _run() -> void:
	for path: String in [Career.FILE, Career.BACKUP, TripScore.SAVE_PATH, GameSettings.FILE]:
		DirAccess.remove_absolute(path)
	root.size = Vector2i(1280, 720)
	_main = load("res://main/main.tscn").instantiate()
	root.add_child(_main)
	for i in 900:
		if _main.is_ready_to_play():
			break
		await process_frame
	_main.set_process(false)
	_hud = _main.get_node("Hud")
	# The other trains have tests of their own.
	_main.settings.traffic = false
	if not OS.get_cmdline_user_args().has("short"):
		_back_button()
		await _levels()
		await _depot_trip()
	await _failed_trip()
	await _films()
	print("%d failed" % _failed)
	_main.queue_free()
	await process_frame
	quit(1 if _failed > 0 else 0)


func _step(seconds: float) -> void:
	for i in ceili(seconds / DT):
		_main._process(DT)
		_steps += 1
		if _steps % 120 == 0:
			await process_frame


func _back() -> void:
	_main.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)


func _back_button() -> void:
	_hud._open(Hud.Screen.CAREER)
	_hud._on_card(0)
	_check(_hud.screen == Hud.Screen.LEVEL, "a level sheet opens")
	_back()
	_check(_hud.screen == Hud.Screen.CAREER, "back leaves the level sheet")
	_back()
	_check(_hud.screen == Hud.Screen.START, "back leaves the career")
	_hud._choose(TrainSim.Mode.REALISTIC)
	_hud._on_start()
	_check(_hud.screen == Hud.Screen.DEPOT_START, "realistic mode asks where to start")
	_back()
	_check(_hud.screen == Hud.Screen.START and _main.state == Main.State.START, "back leaves that choice")
	_hud.show_result({"level": 0, "stars": 1, "reached": "", "unlocked": []})
	_main.state = Main.State.FINISHED
	_hud._open(Hud.Screen.FINISHED)
	_back()
	_check(_hud.screen == Hud.Screen.RESULT, "back leaves the trip sheet of a result")
	_back()
	_check(_hud.screen == Hud.Screen.START and _main.state == Main.State.START, "back leaves the result")
	_hud.show_failed("x")
	_main.state = Main.State.FINISHED
	_back()
	_check(_main.state == Main.State.START, "back leaves the failed trip sheet")


## Each level is started from its sheet and finished by standing the train at
## every mark in turn.
func _levels() -> void:
	var all := true
	for i in Career.count():
		if Career.LEVELS[i].get("loop", false):
			continue  # driven in tests/test_loop_easy.gd and test_loop_realistic.gd
		_hud._show(Hud.Screen.START)
		for k in i:
			_main.career.results[Career.LEVELS[k].id] = {"stars": 3, "points": 90.0}
		_hud._open(Hud.Screen.CAREER)
		_hud._on_card(i)
		_hud._on_card_start()
		# The train is moved by hand below, which would jump past a red signal.
		if _main._events != null:
			_main._events.red_after.clear()
		var level: Dictionary = Career.LEVELS[i]
		if _main.in_depot:
			# The last level: the drive out is tested on its own.
			_main.sim.position_m = _main.sim.distance_to_stop() + _main.sim.position_m
			await _step(0.2)
			_main.sim.press_doors()
			await _step(3.0)
		var guard := 0
		while _main.state == Main.State.DRIVING and guard < 40:
			guard += 1
			var sim := _main.sim
			if sim.doors == TrainSim.Doors.CLOSED:
				sim.position_m = _main.route.stations[sim.next_station].stop_m - 0.05
				sim.speed = 0.02
				sim.set_notch(-4)
				sim.set_brake(true)
				await _step(1.0)
				sim.set_brake(false)
				sim.press_doors()
				await _step(3.0)
			else:
				await _step(5.0)
				sim.press_doors()
				await _step(5.0)
		var ok: bool = _main.state == Main.State.FINISHED and _hud.screen == Hud.Screen.RESULT and _main.stops.size() == level.to - level.from
		if not ok:
			print("level %d: state %d screen %d, %d stops %s" % [i + 1, _main.state, _hud.screen, _main.stops.size(), _hud._failed_text])
		all = all and ok
	_check(all, "all single trip levels start, finish and show their result")
	_check(_main.career.stars(0) > 0 and Career.load_saved().total_stars() > 0, "the stars are saved")


func _depot_trip() -> void:
	_main.show_start()
	_hud._on_depot(true)
	var cab: CabSystems = _main._cab
	_check(_main.in_depot and cab != null and not cab.ready_to_drive() and _main._panel.visible,
			"the depot trip starts in a dark train with the switches open")
	_hud.notch_selected.emit(4)
	await _step(3.0)
	_check(_main.sim.speed == 0.0, "a dark train does not move")
	for s: int in [CabSystems.Switch.BATTERY, CabSystems.Switch.KEY, CabSystems.Switch.PANTOGRAPH, CabSystems.Switch.COMPRESSOR]:
		cab.press(s)
	await _step(15.0)
	cab.press(CabSystems.Switch.REVERSER)
	cab.press(CabSystems.Switch.HEADLIGHTS)
	cab.press(CabSystems.Switch.BRAKE_TEST)
	await _step(4.0)
	cab.press(CabSystems.Switch.BRAKE_TEST)
	await _step(1.0)
	_check(cab.ready_to_drive(), "the start-up list makes the train ready")
	_main._panel.close()
	await _drive_to_mark()
	_check(not _main.in_depot and _main.sim.doors == TrainSim.Doors.CLOSED and _main.sim.can_open_doors(),
			"the train leaves the depot and stands at Uttara North, %.2f m from the mark" % _main.sim.distance_to_stop())
	var time := 0.0
	while _main.state == Main.State.DRIVING and time < 1400.0:
		var sim := _main.sim
		if sim.can_open_doors() or sim.can_close_doors():
			_hud.doors_pressed.emit()
			await _step(0.5)
		elif sim.doors == TrainSim.Doors.CLOSED:
			await _drive_to_mark()
		else:
			await _step(0.5)
		time += 0.5
	_check(_main.state == Main.State.FINISHED and _hud.screen == Hud.Screen.FINISHED,
			"a full realistic trip from the depot ends at Agargaon, %d stops" % _main.stops.size())
	var missed := 0
	for row in _main.stops:
		missed += int(row.missed)
	_check(_main.stops.size() == 8 and missed == 0, "no station missed, %.0f points" % _main.score.trip_points())


## A simple driver for realistic mode: keeps under the limit, stops at the mark
## and at a red signal, and sounds the horn.
func _drive_to_mark() -> void:
	var aim := _main.sim
	var time := 0.0
	while _main.state == Main.State.DRIVING and _main.sim == aim and time < 300.0:
		var sim := _main.sim
		var route: RouteData = _main._driven
		var left := sim.distance_to_stop()
		if sim.speed == 0.0 and sim.doors == TrainSim.Doors.CLOSED and absf(left) <= 0.45 and sim.notch < 0:
			return
		if _main._events != null and _main._events.signal_red():
			left = minf(left, _main._events.distance_to_signal() - 8.0)
		var allowed := route.speed_limit_at(sim.position_m) - 0.8
		for ahead: float in [20.0, 60.0, 120.0, 200.0]:
			allowed = minf(allowed, sqrt(pow(route.speed_limit_at(sim.position_m + ahead) - 0.8, 2.0) + 0.8 * ahead))
		# Brake to a creep just short of the mark, then stop on it.
		allowed = minf(allowed, sqrt(maxf(2.0 * 0.5 * (left - 1.5), 0.0)) + 0.5)
		var notch := 0
		if left <= 0.25:
			notch = -3
		elif sim.speed > allowed:
			notch = -clampi(ceili((sim.speed - allowed) * 2.0 + 0.55 / TrainSim.SERVICE_RATE * 2.0), 1, 4)
		elif sim.speed < allowed - 0.6:
			notch = 2
		_hud.notch_selected.emit(notch)
		_hud.horn_changed.emit(true)
		_hud.horn_changed.emit(false)
		await _step(0.1)
		time += 0.1


func _failed_trip() -> void:
	_main.show_start()
	_hud._on_depot(false)
	await _step(0.5)
	for i in 3:
		if _main.state != Main.State.DRIVING:
			break
		_main.sim.emergency_brake()
		await _step(0.5)
		_hud.notch_selected.emit(0)
		await _step(0.5)
		_hud.notch_selected.emit(-1)
	_check(_main.state == Main.State.FINISHED and _hud.screen == Hud.Screen.FAILED, "repeated emergency brakes end the trip")


func _films() -> void:
	if _main._film == null:
		return
	_main.films_without_screen = true
	_main.show_start()
	_hud._on_depot(true)
	_check(_main.state == Main.State.CUTSCENE and not _hud.visible, "the depot trip opens with its film")
	_back()
	await process_frame
	_check(_main.state == Main.State.DRIVING and _hud.visible and _main.in_depot, "the back button skips it and the game is as before (%d %s %s %s)" % [_main.state, _hud.visible, _main.in_depot, _main._away])
	_main.show_start()
	_hud.settings.cutscenes = false
	_hud._on_depot(true)
	_check(_main.state == Main.State.DRIVING, "with cutscenes off there is none")
