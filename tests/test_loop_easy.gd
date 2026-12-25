extends "res://tests/loop_driver.gd"
## Two laps of the loop in easy mode with other trains, each way to leave after
## a lap, pausing in the middle of a turnback, and the loop levels.

const Leg := LineMap.Leg


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	for path: String in [Career.FILE, Career.BACKUP, TripScore.SAVE_PATH, GameSettings.FILE]:
		DirAccess.remove_absolute(path)
	await load_game()
	await _two_laps()
	await _northbound()
	await _levels()
	await done()


func _poses() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for car in main._view._cars:
		out.append(car.global_position)
	return out


func _two_laps() -> void:
	hud.free_drive_selected.emit(setup(TrainSim.Mode.EASY))
	check(main.shift != null and main.trip.traffic and main.score != null, "the loop starts, with other trains and points")
	check(await drive(func() -> bool: return main.leg == Leg.TAIL_SOUTH), "Uttara North to Agargaon, %.0f s" % driven)
	check(main.sim.doors == TrainSim.Doors.OPEN and main.score == null, "everybody gets off, with no timetable for the turnback")
	check(await drive(func() -> bool: return hud.change_offered), "the train stands at the turnback mark, %.1f m from it" % main.sim.distance_to_stop())
	hud.doors_pressed.emit()
	check(main.sim.doors == TrainSim.Doors.CLOSED, "the doors stay shut there")
	var before := _poses()
	hud.change_ends_pressed.emit()
	await step(0.3)
	main.pause()
	var held := main._walk
	await step(3.0)
	check(main._walk == held and main.state == Main.State.PAUSED and hud.screen == Hud.Screen.PAUSED, "a pause stops the walk")
	main.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	main.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	await step(1.0)
	main.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	check(main.state == Main.State.DRIVING, "the back button goes on with it")
	hud.go_changed.emit(true)
	await step(3.0)
	hud.go_changed.emit(false)
	var after := _poses()
	after.reverse()
	var off := 0.0
	for i in before.size():
		off = maxf(off, before[i].distance_to(after[i]))
	check(main.leg == Leg.CROSS_SOUTH and main._walk < 0.0 and not main._dark.visible, "the driver is in the other cab and the picture is back")
	check(off < 0.35, "the train did not move, only its ends changed (%.2f m)" % off)
	check(await drive(func() -> bool: return main.leg == Leg.NORTH and main.sim.doors == TrainSim.Doors.OPEN), "over the points to the northbound platform")
	check(hud._line.station_text == "Agargaon" and hud._line.northbound, "the line diagram points north")
	check(await drive(func() -> bool: return main._choosing), "back at Uttara North, %.0f s" % driven)
	var lap: Dictionary = main.shift.laps[-1] if not main.shift.laps.is_empty() else {}
	check(hud.screen == Hud.Screen.LAP and lap.get("stops", 0) == 16 and lap.missed == 0 and lap.full and lap.points > 40.0,
			"lap 1: %d stops, %.0f points, %.0f s" % [lap.stops, lap.points, lap.seconds])
	check(is_equal_approx(Career.load_saved().best_lap(TrainSim.Mode.EASY), snappedf(lap.points, 0.1)), "the best lap is saved")
	hud._open(Hud.Screen.FINISHED)
	check(hud._sheet.stops.size() == 16, "the sheet lists all 16 stops")
	main.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	check(hud.screen == Hud.Screen.LAP, "back from it to the lap")
	main.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	main.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	check(hud.screen == Hud.Screen.LAP and main._choosing, "leaving the app keeps the choice open")
	main.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	check(main.state == Main.State.DRIVING and main.leg == Leg.TAIL_NORTH, "the back button carries on")
	check(await drive(func() -> bool: return main._choosing), "lap 2 done")
	check(main.shift.laps.size() == 2 and main.shift.laps[1].stops == 16, "2 laps kept, the second %.0f points in %.0f s" % [main.shift.laps[-1].points, main.shift.laps[-1].seconds])
	print("told: ", told.slice(0, 40))
	print("reds: ", reds)
	hud.shift_end_pressed.emit()
	check(main.state == Main.State.FINISHED and hud.screen == Hud.Screen.SHIFT_END, "the shift ends with its sheet")
	hud.restart_pressed.emit()
	check(main.state == Main.State.DRIVING and main.shift.laps.is_empty() and main.leg == Leg.SOUTH, "drive again starts a new shift")
	main.pause()
	check(hud.end_shift_button.visible and not hud.menu_button.visible, "the pause form can end the shift")
	hud.end_shift_button.fired.emit()
	check(hud.screen == Hud.Screen.SHIFT_END, "also with no lap done")
	main.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	check(main.state == Main.State.START, "back to the start screen")


## From Agargaon, with the depot at the end.
func _northbound() -> void:
	hud.free_drive_selected.emit(setup(TrainSim.Mode.EASY, 3, true, 14.0))
	check(main.leg == Leg.NORTH and hud._line.station_text == "" or main.sim.next_station == 5, "a shift can start northbound from Pallabi")
	check(await drive(func() -> bool: return hud.depot_way_offered), "the depot is offered at Uttara Center")
	check(main.sim.next_station <= 7 and main.sim.doors != TrainSim.Doors.CLOSING, "in good time, before the train has left there")
	hud.depot_way_pressed.emit()
	check(await drive(func() -> bool: return main.leg != Leg.NORTH), "the run goes on to Uttara Center")
	check(main.leg == Leg.DEPOT_IN and main.shift.laps.size() == 1 and not main.shift.laps[0].full, "the way into the depot is set")
	check(await drive(func() -> bool: return main.state == Main.State.FINISHED), "the train stands in the depot")
	check(hud.screen == Hud.Screen.SHIFT_END and hud._sheet.card.note == "Train in Diabari depot", "and the shift ends")
	# One way, northbound.
	var one := setup(TrainSim.Mode.EASY, 1, true)
	one.loop = false
	hud.free_drive_selected.emit(one)
	check(await drive(func() -> bool: return main.state == Main.State.FINISHED) and hud.screen == Hud.Screen.ENDED
			and hud._sheet.held_text.contains("Uttara North"), "a single northbound drive ends at Uttara North (%s)" % hud._sheet.held_text)


func _levels() -> void:
	for i in Career.count():
		if not Career.LEVELS[i].get("loop", false):
			main.career.results[Career.LEVELS[i].id] = {"stars": 3, "points": 90.0}
	main.show_start()
	hud.level_selected.emit(14)
	check(await drive(func() -> bool: return main.state == Main.State.FINISHED), "level 15 can be driven")
	check(hud.screen == Hud.Screen.RESULT and main.career.stars(14) > 0 and main.career.is_unlocked(15), "it is passed with %d stars and opens level 16" % main.career.stars(14))
