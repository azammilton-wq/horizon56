extends SceneTree
## Saves pictures of every screen of the display. Run through render_views.sh.

const DT := 1.0 / 30.0

var _main: Main
var _hud: Hud
var _out: String


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	_out = OS.get_cmdline_user_args()[0]
	var wide := 1600 if OS.get_cmdline_user_args().has("wide") else 1280
	root.size = Vector2i(wide, 720)
	root.content_scale_size = Vector2i(wide, 720)
	_main = load("res://main/main.tscn").instantiate()
	root.add_child(_main)
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s/ui_00_loading.png" % _out)
	var half := false
	while not _main.is_ready_to_play():
		await process_frame
		for page: Loading in _main.get_children().filter(func(node: Node) -> bool: return node is Loading):
			if not half and page.progress() > 0.7:
				half = true
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png("%s/ui_00_loading_later.png" % _out)
	_main.set_process(false)
	_hud = _main.get_node("Hud")
	# No cutscene may run over the screens: the opening starts one frame late.
	_main.settings.cutscenes = false
	for i in 3:
		await process_frame
	if _main._film != null:
		_main._film.skip()
	_main.set_process(false)
	_main._refresh(1.0)
	_hud._message.set_process(false)
	if OS.get_cmdline_user_args().has("career"):
		await _career_screens()
		quit()
		return
	await _save("ui_01_start")
	_hud._open(Hud.Screen.SETTINGS)
	await _save("ui_06_settings")
	_hud._open(Hud.Screen.GRAPHICS)
	await _save("ui_02_graphics")
	_hud._on_level(GraphicsQuality.Level.ULTRA)
	await _save("ui_03_ultra_notice")
	_hud._show(Hud.Screen.START)
	_hud._open(Hud.Screen.CREDITS)
	await _save("ui_04_credits")
	_hud._credits._scroll_by(900.0)
	await _save("ui_05_credits_more")
	_hud._show(Hud.Screen.START)
	_hud._open(Hud.Screen.WEATHER)
	await _save("ui_07_weather")
	_hud._show(Hud.Screen.START)
	_hud.free_setup.start_station = 3
	_hud.free_setup.hour = 17.5
	_hud.free_setup.weather = TripSetup.Weather.FOG
	_hud._open(Hud.Screen.FREE)
	await _save("ui_08_free_drive")
	_hud._show(Hud.Screen.START)

	for mode: int in [TrainSim.Mode.EASY, TrainSim.Mode.REALISTIC]:
		var name_: String = ["easy", "realistic"][mode]
		_hud._show(Hud.Screen.DRIVING)
		_hud.mode_selected.emit(mode)
		_step(1.0)
		await _save("ui_10_%s_station" % name_)
		_step(16.0)
		_hud.doors_pressed.emit()
		_step(3.0)
		if mode == TrainSim.Mode.EASY:
			_hud.go_changed.emit(true)
		else:
			_hud.notch_selected.emit(4)
		_step(14.0)
		_hud.show_message("", 0.0)
		_hud.go_button.finger_down(5, Vector2.ZERO)
		await _save("ui_11_%s_speed" % name_)
		_hud.go_button.let_go()
		if mode == TrainSim.Mode.EASY:
			_hud.go_changed.emit(false)
			for i in 3000:
				if _main.sim.distance_to_stop() < 5.0:
					break
				_main._process(DT)
			await _save("ui_12_easy_stopping")
			_hud.brake_changed.emit(true)
			_step(6.0)
			_hud.brake_changed.emit(false)
			await _save("ui_13_easy_stopped")
			_hud.doors_pressed.emit()
			_step(3.0)
			await _save("ui_14_easy_doors_open")
			_main.pause()
			await _save("ui_15_pause")
			_main.resume()
	_hud.free_setup.weather = TripSetup.Weather.CLEAR
	_hud.free_drive_selected.emit(_hud.free_setup.copy())
	while not _main.is_ready_to_play():
		await process_frame
	_step(1.0)
	_hud.show_message("", 0.0)
	await _save("ui_16_free_station")
	_main.pause()
	await _save("ui_17_free_pause")
	_main.resume()
	_hud.show_ended(6240.0)
	await _save("ui_18_free_ended")
	_hud.trip = TripSetup.new()
	var score := TripScore.new(_main.route, TrainSim.Mode.EASY)
	var errors: Array[float] = [0.2, -0.4, 1.3, 0.1, 0.0, 0.7, -0.2, 0.3]
	for i in range(1, 9):
		score.time = score.due(i) + [-3.0, 4.0, 11.0, 2.0, 0.0, 16.0, 9.0, 6.0][i - 1]
		if i == 5:
			score.missed(i)
		else:
			score.stopped(i, errors[i - 1])
	_hud.mode = TrainSim.Mode.EASY
	_hud.show_finished(score.rows, {"points": score.trip_points(), "stars": score.trip_stars(), "verdict": score.verdict(), "best": 81.0, "new_best": false})
	await _save("ui_20_finish_missed")
	_hud.show_finished(score.rows, {"points": 92.0, "stars": 5, "verdict": "EXCELLENT", "best": 92.0, "new_best": true})
	await _save("ui_21_finish")
	await _career_screens()
	quit()


## The screens of the career and of realistic mode. The career shown is made up
## and never saved.
func _career_screens() -> void:
	var career := Career.new()
	career.read_only = true
	for i in 6:
		career.results[Career.LEVELS[i].id] = {"stars": [3, 2, 3, 1, 2, 1][i], "points": 70.0}
	_main.show_start()
	_main.career = career
	_hud.career = career
	_hud.depot_offered = true
	_hud.show_start()
	await _save("ui_30_start_career")
	_hud._open(Hud.Screen.CAREER)
	await _save("ui_31_career")
	_hud._on_card(5)
	await _save("ui_32_level")
	_hud.best_moment_offered = true
	_hud.show_result({"level": 4, "stars": 2, "reached": "71 of 100 points", "unlocked": [6]})
	await _save("ui_33_result")
	_hud.show_failed("You passed a red signal.")
	await _save("ui_35_failed")
	_main.show_start()
	_hud._choose(TrainSim.Mode.REALISTIC)
	_hud._on_start()
	await _save("ui_36_depot_choice")
	_hud._on_back()
	_hud._open(Hud.Screen.SETTINGS)
	await _save("ui_37_settings")
	_main.show_start()
	_hud._on_depot(true)
	while not _main.is_ready_to_play():
		await process_frame
	_step(1.0)
	await _save("ui_38_depot_dark")
	_main._panel.close()
	_step(0.5)
	await _save("ui_39_depot_desk")


func _step(seconds: float) -> void:
	for i in ceili(seconds / DT):
		_main._process(DT)


func _save(title: String) -> void:
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s/%s.png" % [_out, title])
	var all := Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	_hud.visible = false
	for i in 2:
		await process_frame
	print("%s: %d draw calls, %d of them for the display" % [title, all, all - Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
	_hud.visible = true
