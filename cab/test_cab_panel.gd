extends SceneTree
## The touch panel, and the cab of the train that shows the same switches.
## Run: godot --headless --path . --script res://cab/test_cab_panel.gd

var _failed := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_failed += 1


func _touch(at: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.position = at
	e.pressed = down
	root.push_input(e, true)


func _run() -> void:
	var route := RouteData.load_default()
	var sim := TrainSim.new(route, TrainSim.Mode.REALISTIC)
	var systems := CabSystems.new(true)
	var panel := CabPanel.new()
	root.add_child(panel)
	panel.setup(systems)
	_check(not panel.visible, "the panel starts closed")
	panel.open()
	await process_frame
	var view := panel.size
	var covered := (view.y - panel._top()) / view.y
	_check(covered <= 0.36, "it covers %.0f%% of the height" % (covered * 100.0))
	var smallest := INF
	for b in panel.buttons + [panel.close_button]:
		smallest = minf(smallest, minf(b.size.x, b.size.y))
	# 720 units are about 62 mm on the phone, and 48 dp are 7.6 mm.
	_check(smallest >= 88.0, "every control is at least 48 dp (%.0f units)" % smallest)
	_check(panel.lit == CabSystems.Switch.BATTERY, "the battery is lit first")
	var battery := panel.buttons[CabSystems.Switch.BATTERY].get_global_rect().get_center()
	_touch(battery, true)
	_touch(battery, false)
	await process_frame
	_check(systems.state(CabSystems.Switch.BATTERY) == 1.0 and panel.lit == CabSystems.Switch.KEY, "a touch switches it, then the key is lit")
	var close := panel.close_button.get_global_rect().get_center()
	_touch(close, true)
	_touch(close, false)
	_check(not panel.visible, "CLOSE closes it")

	var train := TrainView.new()
	root.add_child(train)
	train.setup(route)
	var beam := train.get_node("Car1/Body/Headlight") as Light3D
	var blade := train.get_node("Car1/Body/Shell/Wiper1") as Node3D
	train.set_cab(systems)
	train.update_from(sim)
	await process_frame
	await process_frame
	_check(not beam.visible, "no headlight until it is switched on")
	for i: int in [CabSystems.Switch.KEY, CabSystems.Switch.HEADLIGHTS, CabSystems.Switch.WIPERS]:
		systems.press(i)
	var moved := 0.0
	for i in 20:
		await process_frame
		moved = maxf(moved, absf(blade.rotation.z))
	_check(beam.visible and moved > 0.0, "headlight on and wipers moving")
	sim.doors = TrainSim.Doors.CLOSED
	sim.speed = 10.0
	train.update_from(sim)
	_check("NEXT" in train.dressing.screens[2].text and "LIMIT" in train.dressing.screens[0].text, "the screens show the limit and the next station")
	sim.speed = 0.0
	train.update_from(sim)
	_check(train.platform_camera.showing == (GraphicsQuality.level() > GraphicsQuality.Level.LOW), "the platform camera runs at a station, never on low")
	train.set_cab(null)
	await process_frame
	await process_frame
	_check(beam.visible, "without switches the headlight is on")
	print("%d failed" % _failed)
	quit(1 if _failed > 0 else 0)
