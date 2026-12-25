extends SceneTree
## Loads the real main scene and plays it through the Hud signals.
##
## The main script is stepped by hand at 1/30 s per step, so ten minutes of
## driving take seconds and the result does not depend on the machine.

const DT := 1.0 / 30.0
const MAX_TRIP_SECONDS := 1500.0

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
	DirAccess.remove_absolute(Diagnostics.LOG_PATH)
	DirAccess.remove_absolute(TripScore.SAVE_PATH)
	DirAccess.remove_absolute(GraphicsQuality.FILE)
	root.size = Vector2i(1280, 720)
	_main = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(_main)
	for i in 600:
		if _main.is_ready_to_play():
			break
		await process_frame
	_check(_main.is_ready_to_play(), "loading ends")
	_main.set_process(false)
	_hud = _main.get_node("Hud")
	# The other trains have tests of their own.
	_main.settings.traffic = false

	if _main._city != null:
		var credits: String = _main._hud._credits.credits_text()
		_check(_main._city.credit.contains("OpenStreetMap") and credits.contains("OpenStreetMap contributors") and credits.contains("ODbL"),
				"the credits name the map data (%s)" % _main._city.credit)
	_check(_main.route.stations.size() == 9, "the route has 9 stations")
	_check(ResourceLoader.exists("res://city/city.gd") == (_main.get_node_or_null("City") != null), "the city is there when its part exists")
	await _start_and_pause()
	await _corner_taps()
	await _easy_trip()
	await _restart()
	await _realistic_smoke()
	await _realistic_missed_station()
	await _stop_corrected()
	await _stop_then_left()
	_log_file()

	print("%d failed" % _failed)
	_main.queue_free()
	await process_frame
	quit(1 if _failed > 0 else 0)


func _step(seconds: float) -> void:
	for i in ceili(seconds / DT):
		_main._process(DT)
		_steps += 1
		if _steps % 60 == 0:
			await process_frame


func _start_and_pause() -> void:
	_check(_main.state == Main.State.START, "opens on the start screen")
	var start := _main.sim.position_m
	_hud.go_changed.emit(true)
	_hud.doors_pressed.emit()
	await _step(20.0)
	_check(_main.sim.position_m == start, "the train waits on the start screen")

	await _tap(_hud.easy_button)
	await _tap(_hud.start_button)
	_check(_main.state == Main.State.DRIVING and _main.mode == TrainSim.Mode.EASY,
			"touching Easy and Start starts the trip")
	await _depart()
	_hud.go_changed.emit(true)
	await _step(8.0)
	_check(_main.sim.speed > 3.0, "go moves the train")

	_hud.horn_changed.emit(true)
	var horns := _main.find_children("*", "AudioStreamPlayer", true, false).filter(func(node: Node) -> bool: return node is Horn)
	_check(horns.size() == 1 and horns[0].playing, "the horn sounds")
	_main.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	_check(_main.state == Main.State.PAUSED, "going to the background pauses")
	var held := _main.sim.position_m
	await _step(5.0)
	_check(_main.sim.position_m == held, "the train stands still while paused")
	_main.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_check(_main.state == Main.State.PAUSED, "coming back leaves it paused")
	_hud.pause_pressed.emit()
	_check(_main.state == Main.State.DRIVING, "the pause button resumes")
	_main.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	_check(_main.state == Main.State.PAUSED, "the back button pauses")
	_hud.menu_pressed.emit()
	_check(_main.state == Main.State.START and _hud.screen == Hud.Screen.START, "change mode opens the start screen")
	_hud.mode_selected.emit(TrainSim.Mode.EASY)
	_main.pause()
	_hud.restart_pressed.emit()
	_check(_main.state == Main.State.DRIVING and _main.sim.position_m == start, "restart from pause")

	var rig: CameraRig = _main.get_node("CameraRig")
	var seen: Array[int] = [rig.current]
	for i in 2:
		_hud.camera_pressed.emit()
		await _step(0.5)
		seen.append(rig.current)
	_hud.camera_pressed.emit()
	seen.sort()
	_check(seen == ([0, 1, 2] as Array[int]), "the camera button gives all 3 views")


func _corner_taps() -> void:
	var diagnostics: Diagnostics = _main.get_node("Diagnostics")
	_check(not diagnostics.is_shown(), "the frame rate is hidden at first")
	# Through Input, because that is what turns a touch into a mouse event.
	for i in 10:
		var touch := InputEventScreenTouch.new()
		touch.pressed = i % 2 == 0
		touch.position = Vector2(40.0, 40.0)
		Input.parse_input_event(touch)
		Input.flush_buffered_events()
	await process_frame
	_check(diagnostics.is_shown(), "five taps in the top left corner show the frame rate")


func _easy_trip() -> void:
	_hud.restart_pressed.emit()
	var time := 0.0
	var handled := {}
	var go := false
	while _main.state == Main.State.DRIVING and time < MAX_TRIP_SECONDS:
		var sim := _main.sim
		if sim.doors == TrainSim.Doors.OPEN:
			handled[sim.next_station] = true
			_hud.doors_pressed.emit()
		elif sim.can_open_doors():
			_hud.doors_pressed.emit()
		# Odd stations: let go early and let the train stop itself.
		# Even stations: keep go held, so the help has to cut the power.
		var want := sim.doors == TrainSim.Doors.CLOSED and \
				(sim.next_station % 2 == 0 or sim.distance_to_stop() > 250.0)
		if want != go:
			go = want
			_hud.go_changed.emit(go)
		await _step(DT)
		time += DT
	# The trip ends when the last doors open, so that station is seen here.
	if _main.sim.trip_finished:
		handled[_main.sim.next_station] = true

	_check(_main.state == Main.State.FINISHED, "easy trip finishes, in %d s of driving" % time)
	_check(handled.size() == 9, "doors used at %d of 9 stations" % handled.size())
	_check(_main.stops.size() == 8, "%d of 8 stops listed after the departure" % _main.stops.size())
	var worst := 0.0
	var missed := 0
	for stop in _main.stops:
		worst = maxf(worst, absf(stop["error_m"]))
		missed += int(stop["missed"])
	_check(missed == 0 and worst <= 2.0, "no missed stop, worst error %.2f m" % worst)
	_check(time > 300.0 and time < 900.0, "trip length is near the planned 10 minutes")
	_check(_finish_shown(), "the finish screen is shown")
	var marked := true
	for i in _main.stops.size():
		var stop := _main.stops[i]
		marked = marked and stop.index == i + 1 and stop.stars >= 1 and stop.points > 0.0
	_check(marked, "every stop has points and stars")
	var late: float = _main.stops[-1].late_s
	_check(late < 90.0 and late > -150.0, "the timetable fits an easy trip (%+.0f s at the end)" % late)
	_check(_main.score.trip_stars() >= 2, "a passive trip earns %d stars, %.0f points" % [_main.score.trip_stars(), _main.score.trip_points()])
	_check(is_equal_approx(TripScore.best(TrainSim.Mode.EASY), snappedf(_main.score.trip_points(), 0.1)), "the best trip is saved")


func _restart() -> void:
	_hud.restart_pressed.emit()
	_check(_main.state == Main.State.DRIVING and _main.stops.is_empty()
			and _main.sim.position_m == _main.route.stations[0]["stop_m"], "restart begins a new trip")
	await _step(DT)
	_check(not _finish_shown(), "the finish screen is gone after restart")
	await _depart()
	_hud.go_changed.emit(true)
	await _step(5.0)
	_hud.go_changed.emit(false)
	_check(_main.sim.speed > 1.0, "the new trip can be driven")


func _realistic_smoke() -> void:
	_hud.mode_selected.emit(TrainSim.Mode.REALISTIC)
	_check(_main.sim.mode == TrainSim.Mode.REALISTIC, "realistic mode starts")
	await _depart()
	_hud.notch_selected.emit(4)
	await _step(10.0)
	_check(_main.sim.speed > 5.0, "P4 moves the train")
	_hud.notch_selected.emit(-3)
	await _step(20.0)
	_check(_main.sim.speed == 0.0, "B3 stops the train")
	_hud.notch_selected.emit(4)
	await _step(8.0)
	_hud.emergency_pressed.emit()
	await _step(1.0)
	_check(_main.sim.emergency_reason != "", "the emergency button applies the emergency brake")
	await _step(15.0)
	_check(_main.sim.speed == 0.0, "the emergency brake stops the train")


func _realistic_missed_station() -> void:
	_hud.mode_selected.emit(TrainSim.Mode.REALISTIC)
	await _depart()
	_hud.notch_selected.emit(2)
	var time := 0.0
	while _main.stops.is_empty() and time < 120.0:
		await _step(DT)
		time += DT
		# Any touch keeps the dead man's switch quiet.
		_hud.horn_changed.emit(false)
	_check(_main.stops.size() == 1 and _main.stops[0]["missed"], "driving past a station lists it as missed")


func _stop_corrected() -> void:
	await _roll_to_stop(TrainSim.Mode.EASY, 1.5, 0.3)
	_check(_main.stops.size() == 1 and _main.stops[0]["error_m"] < -1.0, "a stop short of the mark is listed")
	_hud.brake_changed.emit(false)
	_hud.go_changed.emit(true)
	await _step(15.0)
	_check(_main.stops.size() == 1 and absf(_main.stops[0]["error_m"]) < 1.9
			and not _main.stops[0]["missed"], "creeping to a better position replaces it")


func _stop_then_left() -> void:
	await _roll_to_stop(TrainSim.Mode.REALISTIC, 0.4, 0.2)
	_check(_main.stops.size() == 1 and not _main.stops[0]["missed"], "a realistic stop is listed")
	_hud.notch_selected.emit(4)
	await _step(12.0)
	_check(_main.stops.size() == 1 and _main.stops[0]["index"] == 1 and _main.stops[0]["missed"],
			"leaving without opening the doors turns it into a missed station")


## Puts the train just before the second station and brakes it to a stand.
func _roll_to_stop(mode: int, short_m: float, speed: float) -> void:
	_hud.mode_selected.emit(mode)
	await _depart()
	_main.sim.position_m = _main.route.stations[1]["stop_m"] - short_m
	_main.sim.speed = speed
	if mode == TrainSim.Mode.EASY:
		_hud.brake_changed.emit(true)
	else:
		_hud.notch_selected.emit(-4)
	await _step(3.0)


## Closes the doors as soon as the train allows it.
func _depart() -> void:
	for i in 60:
		if _main.sim.doors == TrainSim.Doors.OPEN:
			_hud.doors_pressed.emit()
		await _step(0.5)
		if _main.sim.doors == TrainSim.Doors.CLOSED:
			return
	_check(false, "the doors close at the first station")


func _finish_shown() -> bool:
	return _hud.screen == Hud.Screen.FINISHED and _hud.restart_button.is_visible_in_tree()


## A finger on the glass, through the engine's own input path.
func _tap(control: Control) -> void:
	for pressed: bool in [true, false]:
		var touch := InputEventScreenTouch.new()
		touch.index = 0
		touch.pressed = pressed
		touch.position = control.get_global_rect().get_center()
		root.push_input(touch, true)
		await process_frame


func _log_file() -> void:
	var text := FileAccess.get_file_as_string(Diagnostics.LOG_PATH)
	_check(text.contains("GPU") and text.contains("trip finished"), "the log has the device and the trip")
	var path := "user://log_size_test.txt"
	var line := "x".repeat(20000)
	for i in 30:
		Diagnostics.note(line, path)
	Diagnostics.note("last line", path)
	var size := FileAccess.get_file_as_bytes(path).size()
	_check(size <= Diagnostics.MAX_LOG_BYTES and size > 50000, "the log stays under its limit (%d bytes)" % size)
	_check(FileAccess.get_file_as_string(path).ends_with("last line\n"), "the newest line is kept")
