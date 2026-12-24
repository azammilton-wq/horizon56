extends SceneTree
## godot --headless --script res://depot/test_depot.gd

var _failed := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		_failed += 1


func _run() -> void:
	var main := RouteData.load_default()
	var depot := Depot.new()
	root.add_child(depot)
	depot.build(main)
	var lead := depot.lead_route() as LeadRoute
	_check(lead != null and lead.stations.size() == 1, "lead route with one station")
	var stop: float = lead.stations[0].stop_m
	var main_stop: float = main.stations[0].stop_m

	var worst := 0.0
	var turn := 0.0
	var d := -5.0
	while d <= 180.0:
		var a := lead.transform_at(stop - d)
		var b := main.transform_at(main_stop - d)
		worst = maxf(worst, a.origin.distance_to(b.origin))
		turn = maxf(turn, a.basis.z.angle_to(b.basis.z))
		d += 0.5
	_check(worst < 0.002 and turn < 0.001, "same transforms at and behind the stop (%.4f m, %.5f rad)" % [worst, turn])

	var gap := 0.0
	var bend := 0.0
	var tight := 0.0
	var climb := 0.0
	var before := lead.transform_at(0.0)
	var s := 0.5
	while s <= lead.total_length:
		var now := lead.transform_at(s)
		gap = maxf(gap, absf(now.origin.distance_to(before.origin) - 0.5))
		bend = maxf(bend, (-now.basis.z).angle_to(-before.basis.z))
		# The direction of the frames must be the direction of travel.
		tight = maxf(tight, (now.origin - before.origin).normalized().angle_to(-now.basis.z))
		climb = maxf(climb, absf(now.origin.y - before.origin.y) / 0.5)
		before = now
		s += 0.5
	_check(gap < 0.005, "no jump in position (%.4f m)" % gap)
	_check(bend < 0.01 and tight < 0.01, "no jump in direction (%.4f, %.4f rad per 0.5 m)" % [bend, tight])
	_check(climb < 0.08, "steepest climb %.1f %%" % (climb * 100.0))
	_check(lead.start_m > 119.0 and lead.transform_at(lead.start_m).origin.y < 1.0, "train starts whole, at ground level, %.0f m, %.0f m to run" % [lead.start_m, stop - lead.start_m])
	_check(absf(lead.speed_limit_at(300.0) * 3.6 - 25.0) < 0.01, "25 km/h")
	var round_trip := absf(lead.lead_chainage(lead.main_chainage(400.0)) - 400.0)
	_check(round_trip < 0.01, "chainages convert both ways")

	var sim := TrainSim.new(lead, TrainSim.Mode.REALISTIC)
	sim.position_m = lead.start_m
	sim.doors = TrainSim.Doors.CLOSED
	sim.door_fraction = 0.0
	var stopped := [INF]
	sim.station_stopped.connect(func(_i: int, error: float) -> void: stopped[0] = error)
	for i in 60 * 300:
		var left := sim.distance_to_stop()
		var v := sim.speed
		if left < v * v / 1.2 + 0.3:
			sim.set_notch(-clampi(ceili(v * v / (2.0 * maxf(left, 0.3)) / TrainSim.SERVICE_RATE * 4.0), 1, 4))
		else:
			sim.set_notch(1 if v < 6.0 else 0)
		sim.step(1.0 / 60.0)
		if stopped[0] != INF:
			break
	_check(stopped[0] != INF and absf(stopped[0]) < 1.0, "driven from the shed to the platform (%s m off)" % str(stopped[0]))

	# Nothing of the depot stands where the train runs.
	var clear := true
	for node in depot.find_children("*", "OmniLight3D", true, false):
		clear = clear and node.position.y > 5.0
	_check(clear, "lights above the trains")
	depot.set_active(false)
	_check(not depot.visible and depot.process_mode == Node.PROCESS_MODE_DISABLED, "off when not active")
	depot.queue_free()
	quit(1 if _failed else 0)
