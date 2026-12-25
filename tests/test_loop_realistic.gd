extends "res://tests/loop_driver.gd"
## Two laps of the loop in realistic mode, changing ends with the switches of
## the cab, a red signal held and one passed, and the last loop level.

const Leg := LineMap.Leg


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	for path: String in [Career.FILE, Career.BACKUP, TripScore.SAVE_PATH, GameSettings.FILE]:
		DirAccess.remove_absolute(path)
	await load_game()
	await _two_laps()
	await _last_level()
	await _red_passed()
	await done()


func _two_laps() -> void:
	# Nothing at random stands in the way of a check here but the other trains.
	seed(4)
	hud.free_drive_selected.emit(setup(TrainSim.Mode.REALISTIC, 0, false, 13.0))
	check(await drive(func() -> bool: return main.leg == Leg.TAIL_SOUTH), "Uttara North to Agargaon, %.0f s" % driven)
	check(await drive(func() -> bool: return main._cab.turn != CabSystems.Turn.NONE), "the train stands at the turnback mark, %.2f m from it" % main.sim.distance_to_stop())
	var cab: CabSystems = main._cab
	check(main._panel.visible and not hud.change_offered and hud._message.duty == "Set the reverser to off", "the switches open: %s" % hud._message.duty)
	cab.press(CabSystems.Switch.REVERSER)
	await step(0.1)
	check(hud._message.duty == "Take the key out", hud._message.duty)
	cab.press(CabSystems.Switch.KEY)
	await step(0.1)
	check(hud.change_offered, "then the driver may walk: %s" % hud._message.duty)
	hud.change_ends_pressed.emit()
	await step(1.0)
	main.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	await step(2.0)
	main.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	main.resume()
	await step(3.0)
	check(main.leg == Leg.CROSS_SOUTH and cab.turn == CabSystems.Turn.KEY_IN and cab.state(CabSystems.Switch.HEADLIGHTS) == 0.0, "the other cab is dark")
	hud.notch_selected.emit(2)
	await step(1.0)
	check(main.sim.speed == 0.0, "it does not drive without the key")
	check(await drive(func() -> bool: return main._choosing), "back at Uttara North, %.0f s" % driven)
	check(not main.shift.laps.is_empty(), "the lap is kept")
	if main.shift.laps.is_empty():
		print("state %d, %s, leg %d, told %s" % [main.state, hud._failed_text, main.leg, str(told.slice(-6))])
		return
	var lap: Dictionary = main.shift.laps[-1]
	check(lap.stops == 16 and lap.missed == 0, "lap 1: %.0f points in %.0f s, %d missed" % [lap.points, lap.seconds, lap.missed])
	hud._on_lap_choice(true)
	check(main.leg == Leg.TAIL_NORTH and main.shift.to_depot, "one more lap, then the depot")
	check(await drive(func() -> bool: return main.state == Main.State.FINISHED), "the train stands in the depot")
	check(hud.screen == Hud.Screen.SHIFT_END and main.shift.laps.size() == 2 and main.shift.laps[-1].stops == 15,
			"2 laps, the second %.0f points with %d stops" % [main.shift.laps[-1].points, main.shift.laps[-1].stops])
	print("reds: ", reds)


func _last_level() -> void:
	main.show_start()
	hud.level_selected.emit(17)
	check(main.trip.depot_end and main.trip.weather == TripSetup.Weather.RAIN and main.shift != null, "the last loop level is a wet night with the depot at its end")
	check(await drive(func() -> bool: return main.state == Main.State.FINISHED), "it can be driven")
	check(hud.screen == Hud.Screen.RESULT and main.career.stars(17) > 0, "and won with %d stars, %s" % [main.career.stars(17), hud._failed_text])


## The train is pushed past the next red signal, on a run and on a turnback.
func _red_passed() -> void:
	for leg: int in [Leg.SOUTH, Leg.CROSS_SOUTH]:
		main.show_start()
		hud.free_drive_selected.emit(setup(TrainSim.Mode.REALISTIC, 7, false, 13.0))
		check(await drive(func() -> bool: return main.leg == leg and main.sim.doors == TrainSim.Doors.CLOSED), "on leg %d" % leg)
		var guard := 0
		while main.sim.authority_m == INF and guard < 400 and main.state == Main.State.DRIVING:
			# Another train takes the track ahead.
			guard += 1
			main._traffic.lock._owner.fill(77)
			await step(0.1)
		main.sim.position_m = main.sim.authority_m - 1.0
		main.sim.speed = 6.0
		await step(1.0)
		check(main.state == Main.State.FINISHED and hud.screen == Hud.Screen.FAILED and hud._failed_text == "You passed a red signal.", "a red signal passed ends the drive: %s" % hud._failed_text)
	main.show_start()
