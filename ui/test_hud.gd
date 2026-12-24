extends SceneTree
## Tests the touch controls, signals and layout of the Hud.

var hud: Hud
var log_: Array[String] = []
var free_events := 0
var failed := 0


class Catcher extends Node:
	var seen := 0
	func _unhandled_input(e: InputEvent) -> void:
		if e is InputEventScreenTouch or e is InputEventScreenDrag:
			seen += 1


var catcher := Catcher.new()


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failed += 1


func touch(i: int, p: Vector2, down: bool, cancel := false) -> void:
	var e := InputEventScreenTouch.new()
	e.index = i
	e.position = p
	e.pressed = down
	e.canceled = cancel
	root.push_input(e, true)


func drag(i: int, p: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = i
	e.position = p
	root.push_input(e, true)


func key(code: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = down
	root.push_input(e, true)


func mid(c: Control) -> Vector2:
	return c.get_global_rect().get_center()


func took() -> Array[String]:
	var out := log_.duplicate()
	log_.clear()
	return out


func wait(seconds: float) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < end:
		await process_frame


func _initialize() -> void:
	root.size = Vector2i(1280, 720)
	hud = Hud.new()
	root.add_child(hud)
	root.add_child(catcher)
	hud.go_changed.connect(func(p: bool) -> void: log_.append("go %s" % p))
	hud.brake_changed.connect(func(p: bool) -> void: log_.append("brake %s" % p))
	hud.notch_selected.connect(func(n: int) -> void: log_.append("notch %d" % n))
	hud.doors_pressed.connect(func() -> void: log_.append("doors"))
	hud.horn_changed.connect(func(p: bool) -> void: log_.append("horn %s" % p))
	hud.emergency_pressed.connect(func() -> void: log_.append("emergency"))
	hud.camera_pressed.connect(func() -> void: log_.append("camera"))
	hud.pause_pressed.connect(func() -> void: log_.append("pause"))
	hud.restart_pressed.connect(func() -> void: log_.append("restart"))
	hud.mode_selected.connect(func(m: int) -> void: log_.append("mode %d" % m))
	await process_frame
	await process_frame
	# The headless window takes its own size in the first frame.
	root.size = Vector2i(1280, 720)
	await process_frame
	check(took().is_empty(), "nothing is sent before the first touch")

	test_start()
	await test_easy()
	test_realistic()
	test_screens()
	await test_paused_tree()
	test_update()
	test_formats()
	test_graphics()
	test_settings()
	test_trip_forms()
	await process_frame
	await test_credits()
	await test_layouts()
	print("%d failed" % failed)
	quit(1 if failed > 0 else 0)


func test_start() -> void:
	hud.show_start()
	touch(0, mid(hud.realistic_button), true)
	touch(0, mid(hud.realistic_button), false)
	check(took().is_empty(), "choosing a mode does not start the trip")
	touch(0, mid(hud.start_button), true)
	touch(0, Vector2(5, 5), true)
	touch(0, Vector2(5, 5), false)
	check(took().is_empty(), "sliding off Start does nothing")
	touch(0, mid(hud.start_button), true)
	touch(0, mid(hud.start_button), false)
	check(took() == ["mode 1"], "Start sends the chosen mode")
	check(hud.lever.visible and not hud.go_button.visible, "realistic mode shows the lever")
	check(catcher.seen == 0, "start screen keeps touches from the camera")


func test_easy() -> void:
	hud.set_mode(0)
	hud.show_paused(false)
	touch(0, mid(hud.go_button), true)
	touch(1, mid(hud.horn_button), true)
	touch(2, mid(hud.doors_button), true)
	check(took() == ["go true", "horn true", "doors"], "three controls at once")
	touch(1, mid(hud.horn_button), false)
	check(took() == ["horn false"] and hud.go_button.is_held(), "releasing one keeps the others")
	drag(0, Vector2(640, 500))
	check(took() == ["go false"], "sliding off releases go")
	drag(0, mid(hud.brake_button))
	check(took().is_empty(), "a sliding finger does not press another button")
	drag(0, mid(hud.go_button))
	check(took() == ["go true"], "sliding back presses go again")
	touch(0, mid(hud.go_button), false)
	touch(2, mid(hud.doors_button), false)
	check(took() == ["go false"], "lifting releases go")
	check(catcher.seen == 0, "touches on controls never reach the camera")

	touch(0, Vector2(640, 400), true)
	drag(0, mid(hud.go_button))
	check(took().is_empty() and catcher.seen == 2, "a view drag over a button stays a view drag")
	touch(0, mid(hud.go_button), false)
	catcher.seen = 0
	touch(0, Vector2(640, 60), true)
	drag(0, Vector2(640, 400))
	touch(0, Vector2(640, 400), false)
	check(catcher.seen == 0, "touches on the top panels never reach the camera")

	touch(0, mid(hud.brake_button), true)
	touch(1, mid(hud.brake_button) + Vector2(20, 0), true)
	touch(0, mid(hud.brake_button), false)
	check(took() == ["brake true"], "two fingers on brake: lifting one keeps it")
	touch(1, mid(hud.brake_button), false, true)
	check(took() == ["brake false"], "a cancelled touch releases")

	touch(0, mid(hud.emergency_button), true)
	touch(0, mid(hud.emergency_button), false)
	check(took().is_empty(), "a short tap does not set the emergency brake")
	touch(0, mid(hud.emergency_button), true)
	await wait(0.25)
	check(took().is_empty(), "emergency waits for the hold")
	await wait(0.35)
	check(took() == ["emergency"], "holding sets the emergency brake once")
	touch(0, mid(hud.emergency_button), false)
	touch(0, mid(hud.emergency_button), true)
	drag(0, Vector2(640, 400))
	await wait(0.6)
	check(took().is_empty(), "sliding off cancels the emergency hold")
	touch(0, Vector2(640, 400), false)

	touch(3, mid(hud.go_button), true)
	touch(4, mid(hud.horn_button), true)
	took()
	hud.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	var out := took()
	check(out.has("go false") and out.has("horn false") and out.size() == 2, "focus loss releases everything")
	touch(3, mid(hud.go_button), false)
	touch(4, mid(hud.horn_button), false)
	check(took().is_empty(), "late lifts after focus loss do nothing")

	touch(0, mid(hud.camera_button), true)
	touch(0, mid(hud.camera_button), false)
	touch(0, mid(hud.pause_button), true)
	touch(0, mid(hud.pause_button), false)
	check(took() == ["camera", "pause"], "camera and pause buttons")

	key(KEY_W, true)
	key(KEY_W, false)
	key(KEY_S, true)
	key(KEY_S, false)
	key(KEY_E, true)
	key(KEY_E, false)
	check(took() == ["go true", "go false", "brake true", "brake false", "doors"], "keyboard in easy mode")

	var m := InputEventMouseButton.new()
	m.button_index = MOUSE_BUTTON_LEFT
	m.position = mid(hud.go_button)
	m.pressed = true
	root.push_input(m, true)
	var m2 := m.duplicate()
	m2.pressed = false
	root.push_input(m2, true)
	check(took() == ["go true", "go false"], "mouse works")
	m.device = InputEvent.DEVICE_ID_EMULATION
	root.push_input(m, true)
	check(took().is_empty(), "mouse copies of touches are ignored")


func test_realistic() -> void:
	hud.set_mode(1)
	hud.show_paused(false)
	catcher.seen = 0
	var l := hud.lever
	var step := l.step_size()
	var p := Vector2(mid(l).x, 650)
	touch(0, p, true)
	check(took().is_empty() and l.notch == 0, "touching the lever does not move it")
	drag(0, p + Vector2(0, -step * 0.4))
	check(took().is_empty(), "a small movement stays in the notch")
	drag(0, p + Vector2(0, -step))
	check(took() == ["notch 1"], "one notch up is P1")
	drag(0, p + Vector2(0, -step * 0.45))
	check(took().is_empty(), "the notch holds against a trembling thumb")
	drag(0, p + Vector2(300, -step * 9))
	check(took() == ["notch 4"], "it stops at P4, also with the thumb beside the lever")
	drag(0, p + Vector2(300, -step * 8))
	check(took() == ["notch 3"], "it answers at once when moved back from the end")
	touch(1, mid(hud.doors_button), true)
	touch(1, mid(hud.doors_button), false)
	check(took() == ["doors"], "doors work while the lever is held")
	touch(0, p + Vector2(300, -step * 8), false)
	check(took().is_empty() and l.notch == 3, "letting go keeps the notch")

	touch(0, p, true)
	for i in 71:
		drag(0, p + Vector2(0, step * 0.1 * i))
	check(took() == ["notch 2", "notch 1", "notch 0", "notch -1", "notch -2", "notch -3", "notch -4"], "full sweep to B4")
	drag(0, p + Vector2(0, step * 7.6))
	check(took().is_empty(), "B4 does not slip into emergency")
	drag(0, p + Vector2(0, step * 8.6))
	check(took() == ["notch -5"], "pulling further is emergency")
	touch(0, p, false)
	took()
	l.show_notch(0)
	check(took().is_empty() and l.notch == 0, "following the train sends no signal")
	touch(0, mid(hud.emergency_button), true)
	check(took() == ["emergency"], "emergency is instant in realistic mode")
	touch(0, mid(hud.emergency_button), false)
	key(KEY_UP, true)
	key(KEY_UP, false)
	key(KEY_S, true)
	key(KEY_S, false)
	check(took() == ["notch 1", "notch 0"], "keyboard moves the lever")
	check(catcher.seen == 0, "the lever never moves the camera")


func test_screens() -> void:
	hud.set_mode(0)
	hud.show_paused(false)
	touch(0, mid(hud.go_button), true)
	took()
	hud.show_paused(true)
	check(took() == ["go false"], "the pause screen releases controls")
	touch(0, mid(hud.go_button), false)
	touch(0, mid(hud.resume_button), true)
	touch(0, mid(hud.resume_button), false)
	check(took() == ["pause"], "Resume sends pause_pressed")
	touch(0, mid(hud.restart_button), true)
	touch(0, mid(hud.restart_button), false)
	check(took() == ["restart"], "Restart from pause")
	check(not hud.menu_button.visible, "Change mode stays hidden when not connected")
	hud.show_finished([{"name": "Uttara Center", "error_m": 0.31, "missed": false}, {"name": "Pallabi", "error_m": 0.0, "missed": true}])
	touch(0, mid(hud.restart_button), true)
	touch(0, mid(hud.restart_button), false)
	check(took() == ["restart"], "Restart from finish")
	hud.show_finished([])
	check(hud.restart_button.visible, "an empty stop list is fine")


func test_paused_tree() -> void:
	hud.set_mode(0)
	hud.show_paused(false)
	touch(0, mid(hud.go_button), true)
	took()
	paused = true
	await process_frame
	await process_frame
	check(took() == ["go false"], "pausing the tree releases controls")
	var before := hud.trip_time
	await wait(0.1)
	check(hud.trip_time == before, "the trip clock stands still while paused")
	touch(0, mid(hud.go_button), false)
	hud.show_paused(true)
	touch(0, mid(hud.resume_button), true)
	touch(0, mid(hud.resume_button), false)
	check(took() == ["pause"], "buttons work while the tree is paused")
	paused = false
	hud.show_paused(false)
	await wait(0.1)
	check(hud.trip_time > before, "the trip clock runs again")


func test_update() -> void:
	var route := RouteData.load_default()
	var sim := TrainSim.new(route, TrainSim.Mode.REALISTIC)
	hud.set_mode(1)
	hud.show_paused(false)
	hud.update_from(sim, route)
	check(hud._line.station_text == route.stations[0]["name_en"] and hud._line.station_label == "At station", "station name at the start")
	check(hud.close_button.lamp_on == sim.can_close_doors() and not hud.doors_button.lamp_on, "only the close lamp can light at an open door")
	touch(0, mid(hud.doors_button), true)
	touch(0, mid(hud.doors_button), false)
	check(took().is_empty(), "OPEN does nothing while the doors are open")
	touch(0, mid(hud.close_button), true)
	touch(0, mid(hud.close_button), false)
	check(took() == ["doors"], "CLOSE works while the doors are open")
	for i in 400:
		if sim.can_close_doors():
			break
		sim.step(1.0 / 30.0)
	sim.press_doors()
	for i in 100:
		sim.step(1.0 / 30.0)
	hud.update_from(sim, route)
	check(hud._line.station_text == route.stations[1]["name_en"], "next station after the doors close")
	touch(0, mid(hud.close_button), true)
	touch(0, mid(hud.close_button), false)
	check(took().is_empty(), "CLOSE does nothing while the doors are shut")
	hud.notch_selected.connect(sim.set_notch)
	hud.lever.nudge(1)
	hud.lever.nudge(1)
	sim.step(0.1)
	hud.update_from(sim, route)
	check(hud.lever.notch == 2 and sim.notch == 2, "lever and train agree")
	for i in 90:
		sim.step(1.0 / 30.0)
	sim.emergency_brake()
	hud.update_from(sim, route)
	check(hud.lever.notch == -5 and hud._desk.lit[3], "the lever and the lamp follow an emergency stop")
	for i in 5:
		hud.lever.nudge(1)
	hud.update_from(sim, route)
	check(hud.lever.notch == 0, "the lever can be moved back while still braking")
	for i in 300:
		sim.step(1.0 / 30.0)
	hud.update_from(sim, route)
	check(sim.notch == 0 and hud.lever.notch == 0, "the emergency brake is released at 0")
	sim.position_m = route.stations[1]["stop_m"] - 12.34
	sim.speed = 200.0 / 3.6
	hud.update_from(sim, route)
	check(hud._ruler.visible and hud._gauge.over and hud._line.distance_text == "12.3 m", "stopping ruler and overspeed")
	sim.position_m = route.stations[1]["stop_m"] - 21.0
	hud.update_from(sim, route)
	check(not hud._ruler.visible, "the ruler only shows in the last 20 m")
	var from: float = route.stations[2]["stop_m"]
	check(is_equal_approx(hud._place_on_line((from + route.stations[3]["stop_m"]) * 0.5, route), 2.5), "the train is drawn between two stations")
	hud.notch_selected.disconnect(sim.set_notch)
	took()


func test_formats() -> void:
	check(Hud.format_distance(1234.0) == "1.23 km", "distance in km")
	check(Hud.format_distance(345.4) == "345 m", "distance in m")
	check(Hud.format_distance(4.94) == "4.9 m", "distance in tenths near the stop")
	check(Hud.format_distance(-0.42) == "0.4 m past", "distance past the mark")
	check(Hud.format_distance(-0.001) == "0.0 m", "no minus zero")
	hud.show_message("Hello", 0.5)
	check(hud._message.visible, "message shows")


func test_graphics() -> void:
	hud.graphics_selected.connect(func(level: int) -> void: log_.append("graphics %d" % level))
	hud.show_start()
	hud.show_level(GraphicsQuality.Level.LOW)
	tap(hud.settings_button)
	tap(hud.graphics_button)
	check(hud.screen == Hud.Screen.GRAPHICS and hud.level_buttons[0].selected, "the graphics form marks the level in use")
	touch(0, mid(hud.level_buttons[2]), true)
	touch(0, mid(hud.level_buttons[2]), false)
	check(took() == ["graphics 2"], "High is used at once")
	touch(0, mid(hud.level_buttons[3]), true)
	touch(0, mid(hud.level_buttons[3]), false)
	check(took().is_empty() and hud._sheet.notice.contains("strong phone") and hud._sheet.notice.contains("clear its data"), "Ultra first shows its notice")
	touch(0, mid(hud.back_button), true)
	touch(0, mid(hud.back_button), false)
	check(took().is_empty() and hud.level_buttons[3].visible, "Back leaves the notice without choosing Ultra")
	hud._on_level(3)
	touch(0, mid(hud.confirm_button), true)
	touch(0, mid(hud.confirm_button), false)
	check(took() == ["graphics 3"], "Ultra is chosen after the notice")
	hud.go_back()
	hud.go_back()
	check(hud.screen == Hud.Screen.SETTINGS, "the phone's back button closes the notice, then the form")
	hud.go_back()
	check(hud.screen == Hud.Screen.START and not hud.go_back(), "then the settings")
	hud.show_paused(true)
	tap(hud.settings_button)
	check(hud.screen == Hud.Screen.SETTINGS, "settings open from pause")
	tap(hud.back_button)
	check(hud.screen == Hud.Screen.PAUSED and not hud.go_back(), "and go back to pause")
	took()


func tap(c: Control) -> void:
	touch(0, mid(c), true)
	touch(0, mid(c), false)


func test_settings() -> void:
	var saved := [0]
	hud.settings_changed.connect(func() -> void: log_.append("changed"))
	hud.settings_closed.connect(func() -> void: saved[0] += 1)
	hud.settings = GameSettings.new()
	hud.show_start()
	tap(hud.settings_button)
	tap(hud.fps_buttons[0])
	check(hud.settings.fps == 30 and hud.fps_buttons[0].selected and not hud.fps_buttons[1].selected and took() == ["changed"], "30 FPS can be chosen")
	tap(hud.fps_buttons[1])
	check(hud.settings.fps == 60, "and 60 FPS")
	var was := hud.settings.vibration
	tap(hud.vibration_button)
	check(hud.settings.vibration != was, "vibration switches")
	took()
	for i in 4:
		var scale := hud.volume_scales[i]
		var y := mid(scale).y
		touch(0, Vector2(scale.global_position.x + scale.x_of(3), y), true)
		drag(0, Vector2(scale.global_position.x + scale.x_of(0) - 20.0, y + 300.0))
		check(hud.settings.volumes[GameSettings.BUSES[i]] == 0.0 and scale.value_text == "Off", "%s goes down to off" % scale.label)
		drag(0, Vector2(scale.global_position.x + scale.x_of(10), y))
		touch(0, Vector2(scale.global_position.x + scale.x_of(10), y), false)
		check(hud.settings.volumes[GameSettings.BUSES[i]] == 1.0 and scale.value_text == "10", "%s goes up to 10" % scale.label)
	check(saved[0] == 0, "nothing is saved before the form is closed")
	tap(hud.back_button)
	check(saved[0] == 1, "closing the form saves")
	took()


func test_trip_forms() -> void:
	var chosen: Array[TripSetup] = []
	hud.free_drive_selected.connect(func(setup: TripSetup) -> void: chosen.append(setup))
	hud.weather_selected.connect(func() -> void: log_.append("weather"))
	hud.show_route(RouteData.load_default())
	hud.show_start()
	tap(hud.weather_button)
	tap(hud.weather_buttons[TripSetup.Weather.RAIN])
	touch(0, hud.hour_scale.global_position + Vector2(hud.hour_scale.x_of(37), 60), true)
	touch(0, hud.hour_scale.global_position + Vector2(hud.hour_scale.x_of(37), 60), false)
	tap(hud.back_button)
	check(took() == ["weather"] and hud.scored_setup.weather == TripSetup.Weather.RAIN and hud.scored_setup.hour == 18.5, "hour and weather of the scored trip")
	check(hud.weather_button.note == "18:30, rain" and hud._sheet.time_text == "18:30", "the start screen shows them")
	check(hud.free_setup.weather == TripSetup.Weather.CLEAR, "the free drive keeps its own")
	hud.scored_setup = TripSetup.new()

	tap(hud.free_button)
	touch(0, hud.station_scale.global_position + Vector2(hud.station_scale.x_of(8), 60), true)
	check(hud.free_setup.start_station == 7, "a drive cannot start at the end of the line")
	drag(0, hud.station_scale.global_position + Vector2(hud.station_scale.x_of(4), 60))
	touch(0, hud.station_scale.global_position + Vector2(hud.station_scale.x_of(4), 60), false)
	tap(hud.weather_buttons[TripSetup.Weather.FOG])
	tap(hud.realistic_box)
	tap(hud.free_start_button)
	check(chosen.size() == 1 and chosen[0].free_drive and chosen[0].start_station == 4 and chosen[0].weather == TripSetup.Weather.FOG
			and chosen[0].mode == TrainSim.Mode.REALISTIC, "Start sends what the free drive form shows")
	hud.go_back()
	check(hud.screen == Hud.Screen.START, "back from the free drive form")
	took()


func test_credits() -> void:
	hud.show_start()
	tap(hud.settings_button)
	tap(hud.credits_button)
	check(hud.screen == Hud.Screen.CREDITS, "credits open from the settings")
	var text := hud._credits.credits_text()
	for words: String in ["OpenStreetMap contributors", "Open Database License", "Overpass Project Authors", "SIL OPEN FONT LICENSE", "Godot Engine contributors", "FreeType", "zlib"]:
		check(text.contains(words), "credits name " + words)
	await process_frame
	await process_frame
	var p := mid(hud._credits)
	touch(0, p, true)
	drag(0, p + Vector2(0, -200))
	touch(0, p + Vector2(0, -200), false)
	check(hud._credits.scroll > 150.0, "a finger scrolls the credits")
	hud.go_back()
	hud.go_back()
	check(hud.screen == Hud.Screen.START, "back from the credits")


func test_layouts() -> void:
	hud.menu_pressed.connect(func() -> void: log_.append("menu"))
	for shape: Vector2i in [Vector2i(1280, 720), Vector2i(1600, 720), Vector2i(1440, 720), Vector2i(1280, 800)]:
		root.size = shape
		await process_frame
		for inset: Vector4 in [Vector4.ZERO, Vector4(80, 0, 0, 20), Vector4(0, 30, 80, 20), Vector4(60, 0, 60, 0)]:
			hud.set_safe_insets(inset.x, inset.y, inset.z, inset.w)
			var safe := Rect2(inset.x, inset.y, shape.x - inset.x - inset.z, shape.y - inset.y - inset.w)
			var problems: Array[String] = []
			for m in 2:
				hud.set_mode(m)
				hud.show_paused(false)
				_inspect("mode %d" % m, safe, problems)
			hud.show_start()
			_inspect("start", safe, problems)
			hud.show_paused(true)
			_inspect("pause", safe, problems)
			hud.show_finished([])
			_inspect("finish", safe, problems)
			hud.show_ended(1000.0)
			_inspect("ended", safe, problems)
			for form: Hud.Screen in [Hud.Screen.SETTINGS, Hud.Screen.FREE, Hud.Screen.WEATHER]:
				hud.show_start()
				hud._open(form)
				_inspect(["settings", "free drive", "weather"][form - Hud.Screen.SETTINGS], safe, problems)
			hud._open(Hud.Screen.GRAPHICS)
			_inspect("graphics", safe, problems)
			hud._on_level(3)
			_inspect("notice", safe, problems)
			hud._show(Hud.Screen.CREDITS)
			_inspect("credits", safe, problems)
			check(problems.is_empty(), "layout %dx%d insets %s %s" % [shape.x, shape.y, inset, " ".join(problems)])


func _inspect(name_: String, safe: Rect2, problems: Array[String]) -> void:
	check_size_matches(problems)
	var rects: Array[Rect2] = []
	var names: Array[String] = []
	for b in hud._buttons():
		if b.is_visible_in_tree():
			rects.append(b.get_global_rect())
			names.append(b.label)
			if minf(b.size.x, b.size.y) < 103.9:
				problems.append("%s: %s too small" % [name_, b.label])
	for scale in hud._scales():
		if scale.is_visible_in_tree():
			rects.append(scale.get_global_rect())
			names.append(scale.label)
			if minf(scale.size.x, scale.size.y) < 103.9:
				problems.append("%s: %s too small" % [name_, scale.label])
	if hud.lever.is_visible_in_tree():
		rects.append(hud.lever.get_global_rect())
		names.append("lever")
	if hud._drive.is_visible_in_tree():
		rects.append(hud._gauge.get_global_rect().grow(-4.0))
		names.append("speedometer")
		rects.append(hud._ruler.get_global_rect())
		names.append("ruler")
		if hud._desk.card_shown:
			rects.append(Rect2(hud._desk.card, Vector2(196, 158)))
			names.append("duty card")
		var clear := (hud._desk.top - hud._line.get_global_rect().end.y) / 720.0
		if safe.position.y == 0.0 and safe.end.y >= hud._line.size.y and safe.size.y == root.size.y and clear < 0.65:
			problems.append("%s: only %.2f of the height is clear" % [name_, clear])
	for i in rects.size():
		if not safe.encloses(rects[i]):
			problems.append("%s: %s outside the safe area" % [name_, names[i]])
		for j in range(i + 1, rects.size()):
			if rects[i].intersects(rects[j]):
				problems.append("%s: %s over %s" % [name_, names[i], names[j]])


func check_size_matches(problems: Array[String]) -> void:
	if Vector2i(hud.get_viewport().get_visible_rect().size) != root.size:
		problems.append("viewport is %s" % hud.get_viewport().get_visible_rect().size)
