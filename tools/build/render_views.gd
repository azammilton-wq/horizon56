extends SceneTree
## Saves pictures of the real main scene. Run through render_views.sh.

const DT := 1.0 / 30.0

var _main: Main
var _hud: Hud
var _out: String


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	_out = OS.get_cmdline_user_args()[0]
	root.size = Vector2i(1560, 720)
	_main = load("res://main/main.tscn").instantiate()
	root.add_child(_main)
	await process_frame
	_main.set_process(false)
	_hud = _main.get_node("Hud")
	_main._refresh(1.0)
	print(Diagnostics.device_summary())
	await _save("01_start")

	_hud.mode_selected.emit(TrainSim.Mode.EASY)
	_step(DT)
	await _save("02_cab_first_station")
	await _views("03_station")
	_step(12.0)
	_hud.doors_pressed.emit()
	_step(4.0)
	_hud.go_changed.emit(true)
	_drive_to(180.0)
	await _save("04_cab_at_speed")
	await _views("05_speed")
	_drive_to(12.0)
	await _save("06_cab_arriving")
	_step(20.0)
	_hud.pause_pressed.emit()
	await _save("07_paused")
	_hud.pause_pressed.emit()

	# The rest of the line, at a spacing that passes stations and open track.
	_hud.show_message("", 0.0)
	for m: float in [900.0, 1330.0, 1900.0, 2500.0, 3400.0, 4100.0, 4560.0, 5150.0, 5299.0]:
		_main.sim.position_m = m
		_main._refresh(DT)
		await _save("08_line_%04d" % m)
	_hud.camera_pressed.emit()
	_main._refresh(1.0)
	await _save("09_end_outside")

	_main.sim.trip_completed.emit()
	await _save("10_finish_empty")
	_hud.mode_selected.emit(TrainSim.Mode.REALISTIC)
	_step(DT)
	await _save("11_realistic")
	quit()


func _views(prefix: String) -> void:
	for view: String in ["outside", "passenger", ""]:
		_hud.camera_pressed.emit()
		_main._refresh(1.0)
		if view != "":
			await _save("%s_%s" % [prefix, view])


func _step(seconds: float) -> void:
	for i in ceili(seconds / DT):
		_main._process(DT)


func _drive_to(distance: float) -> void:
	for i in 6000:
		if _main.sim.distance_to_stop() <= distance:
			return
		_main._process(DT)


func _save(title: String) -> void:
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s/%s.png" % [_out, title])
	print("%s: %d draw calls, %d triangles, camera at %s" % [title,
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		root.get_camera_3d().global_position])
