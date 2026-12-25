extends SceneTree
## Free drives from every station, in every weather and at three hours, in the
## real main scene. Also the back button on every screen, and saved settings.

const DT := 1.0 / 30.0
const HOURS: Array[float] = [8.17, 17.75, 23.5]

var _failed := 0
var _main: Main
var _hud: Hud


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		_failed += 1


func _run() -> void:
	DirAccess.remove_absolute(TripScore.SAVE_PATH)
	# A damaged settings file must not stop the game.
	var file := FileAccess.open(GameSettings.FILE, FileAccess.WRITE)
	file.store_string("[game\nfps==")
	file.close()
	await _load()
	_check(_main.settings.fps == GameSettings.new().fps, "a damaged settings file gives the defaults")
	await _every_start()
	await _to_the_end()
	await _scored_weather()
	_back_button()
	await _settings_kept()
	print("%d failed" % _failed)
	_main.queue_free()
	await process_frame
	quit(1 if _failed > 0 else 0)


func _load() -> void:
	root.size = Vector2i(1280, 720)
	_main = load("res://main/main.tscn").instantiate()
	root.add_child(_main)
	while not _main.is_ready_to_play():
		await process_frame
	_main.set_process(false)
	_hud = _main.get_node("Hud")
	# The other trains have tests of their own.
	_main.settings.traffic = false


func _step(seconds: float) -> void:
	for i in ceili(seconds / DT):
		_main._process(DT)


func _setup(station: int, weather: int, hour: float, mode := TrainSim.Mode.EASY) -> TripSetup:
	var setup := TripSetup.new()
	setup.free_drive = true
	setup.start_station = station
	setup.weather = weather
	setup.hour = hour
	setup.mode = mode
	return setup


func _depart() -> void:
	for i in 60:
		if _main.sim.can_close_doors():
			_hud.doors_pressed.emit()
		_step(0.5)
		if _main.sim.doors == TrainSim.Doors.CLOSED:
			return


func _every_start() -> void:
	var stations := _main.route.stations
	for station in stations.size() - 1:
		var bad: Array[String] = []
		for weather: int in TripSetup.Weather.values():
			for hour in HOURS:
				var title := "%s %.1f" % [TripSetup.Weather.keys()[weather], hour]
				_hud.free_drive_selected.emit(_setup(station, weather, hour, (station + weather) % 2))
				if _main.state != Main.State.DRIVING or _main.score != null or not _main.stops.is_empty():
					bad.append(title + " did not start as a free drive")
				if _main.sim.position_m != stations[station].stop_m or _main.sim.next_station != station:
					bad.append(title + " starts at the wrong place")
				_step(0.3)
				if _hud._line.station_text != stations[station].name_en or not _main.sim.doors == TrainSim.Doors.OPEN:
					bad.append(title + " shows the wrong station")
				if hour == HOURS[weather]:
					_depart()
					_hud.go_changed.emit(true)
					_hud.notch_selected.emit(4)
					_step(6.0)
					if _main.sim.next_station != station + 1 or _main.sim.speed < 2.0:
						bad.append(title + " does not drive")
					_hud.go_changed.emit(false)
				_main.pause()
				_step(0.1)
				if _main.state != Main.State.PAUSED or _hud.menu_button.label != "End the drive" or not _hud.menu_button.visible:
					bad.append(title + " cannot be ended from pause")
				_hud.menu_pressed.emit()
				_step(0.1)
				if _main.state != Main.State.START or _hud.screen != Hud.Screen.START:
					bad.append(title + " does not end")
				await process_frame
		_check(bad.is_empty(), "free drives from %s %s" % [stations[station].name_en, "; ".join(bad)])


func _to_the_end() -> void:
	var last := _main.route.stations.size() - 1
	_hud.free_drive_selected.emit(_setup(last - 1, TripSetup.Weather.RAIN, 19.0))
	_depart()
	_hud.go_changed.emit(true)
	for i in 400:
		if _main.sim.can_open_doors():
			_hud.doors_pressed.emit()
		if _main.state == Main.State.FINISHED:
			break
		_step(1.0)
		if i % 20 == 0:
			await process_frame
	_check(_main.state == Main.State.FINISHED and _hud.screen == Hud.Screen.ENDED, "the end of the line ends the free drive")
	_check(_hud._sheet.held_text.contains("Agargaon"), "with a note (%s)" % _hud._sheet.held_text)
	_check(TripScore.best(TrainSim.Mode.EASY) < 0.0, "no result is saved")
	_hud.restart_pressed.emit()
	_check(_main.state == Main.State.DRIVING and _main.trip.free_drive and _main.sim.next_station == last - 1
			and _main.trip.weather == TripSetup.Weather.RAIN, "Drive again keeps the station and the weather")
	_hud.menu_pressed.emit()


func _scored_weather() -> void:
	_hud.scored_setup.hour = 18.5
	_hud.scored_setup.weather = TripSetup.Weather.RAIN
	_hud.weather_selected.emit()
	_hud.mode_selected.emit(TrainSim.Mode.REALISTIC)
	_step(1.0)
	_check(_main.score != null and _main.trip.weather == TripSetup.Weather.RAIN and _main.trip.hour == 18.5
			and _main.sim.next_station == 0, "a scored trip takes its hour and weather")
	_check(_hud._desk.now_text.begins_with("18:30"), "the clock starts at the chosen hour (%s)" % _hud._desk.now_text)
	_check(_hud._desk.due_text.begins_with("18:30"), "and so does the timetable (%s)" % _hud._desk.due_text)
	await process_frame
	_hud.menu_pressed.emit()
	_hud.scored_setup = TripSetup.new()
	_hud.weather_selected.emit()


func _back() -> void:
	_main.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	_step(0.1)


func _back_button() -> void:
	for form: Hud.Screen in [Hud.Screen.FREE, Hud.Screen.WEATHER, Hud.Screen.SETTINGS]:
		_main.show_start()
		_hud._open(form)
		_back()
		_check(_hud.screen == Hud.Screen.START and _main.state == Main.State.START, "back from %s to the start screen" % Hud.Screen.keys()[form])
	for paused_first: bool in [false, true]:
		for form: Hud.Screen in [Hud.Screen.GRAPHICS, Hud.Screen.CREDITS]:
			_main.show_start()
			if paused_first:
				_main.start_trip(TrainSim.Mode.EASY)
				_main.pause()
			_hud._open(Hud.Screen.SETTINGS)
			_hud._open(form)
			_back()
			var middle := _hud.screen == Hud.Screen.SETTINGS
			_back()
			var wanted := Hud.Screen.PAUSED if paused_first else Hud.Screen.START
			_check(middle and _hud.screen == wanted, "back from %s to settings, then to %s" % [Hud.Screen.keys()[form], Hud.Screen.keys()[wanted]])
	for free: bool in [false, true]:
		if free:
			_main.start_free_drive(_setup(2, TripSetup.Weather.FOG, 7.0))
		else:
			_main.start_trip(TrainSim.Mode.EASY)
		_back()
		var held := _main.state == Main.State.PAUSED
		_back()
		_check(held and _main.state == Main.State.DRIVING, "back pauses and resumes a %s" % ("free drive" if free else "trip"))
		_main._on_trip_completed()
		_check(_hud.screen == (Hud.Screen.ENDED if free else Hud.Screen.FINISHED), "the last sheet is shown")
		_back()
		_check(_main.state == Main.State.START, "back from the last sheet")


func _settings_kept() -> void:
	_hud._open(Hud.Screen.SETTINGS)
	_hud._on_fps(0)
	_hud.settings.vibration = true
	_hud._on_vibration()
	_hud._on_volume(3, 1)
	_check(Engine.max_fps == 30 and not GameSettings.vibration_on, "settings work at once")
	if _main._sound != null:
		var bus := AudioServer.get_bus_index(&"City")
		_check(bus >= 0 and absf(db_to_linear(AudioServer.get_bus_volume_db(bus)) - 0.3) < 0.05, "the city volume reaches its bus")
	_back()
	_main.free()
	await _load()
	_check(_main.settings.fps == 30 and not _main.settings.vibration and is_equal_approx(_main.settings.volumes[&"City"], 0.3),
			"settings are there after a restart")
	_check(Engine.max_fps == 30 and _hud.fps_buttons[0].selected and _hud.volume_scales[1].step == 3, "in use and shown on the form")
