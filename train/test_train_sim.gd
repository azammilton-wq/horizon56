extends SceneTree
## Headless tests for TrainSim. Prints PASS or FAIL lines.

const FRAME := 1.0 / 60.0
const DWELL := 20.0
const DELTAS: Array[float] = [1.0 / 120.0, 1.0 / 60.0, 1.0 / 30.0, 1.0 / 24.0, 1.0 / 10.0]
const EASY := TrainSim.Mode.EASY
const REALISTIC := TrainSim.Mode.REALISTIC

var _failed := 0
var _route: RouteData


func _init() -> void:
	_route = RouteData.load_default()
	_test_start_and_doors()
	_test_red_signal()
	_test_marks()
	_test_acceleration_and_braking()
	_test_frame_independence()
	_test_long_section()
	_test_easy_line()
	_test_easy_player_choices()
	_test_easy_coast_from_anywhere()
	_test_easy_creep()
	_test_easy_passive_stop()
	_test_easy_skilled_stop()
	_test_easy_overrun_impossible()
	_test_comfort()
	_test_realistic_line()
	_test_overspeed()
	_test_emergency()
	_test_realistic_tolerance()
	_test_miss()
	_test_last_station_missed()
	_test_end_of_track()
	print("%d checks failed" % _failed)
	quit(1 if _failed > 0 else 0)


func _check(ok: bool, text: String) -> void:
	print(("PASS " if ok else "FAIL ") + text)
	if not ok:
		_failed += 1


func _near(value: float, wanted: float, margin: float, text: String) -> void:
	_check(absf(value - wanted) <= margin, "%s: %.3f (expected %.3f +/- %.3f)" % [text, value, wanted, margin])


func _run(sim: TrainSim, seconds: float, delta := FRAME) -> void:
	for i in roundi(seconds / delta):
		sim.step(delta)


func _run_until(sim: TrainSim, done: Callable, max_seconds := 200.0, delta := FRAME) -> float:
	var time := 0.0
	while time < max_seconds and not done.call():
		sim.step(delta)
		time += delta
	return time


## A train with closed doors aiming at next_station, at a chosen place and speed.
func _train(mode: int, station: int, at: float, speed := 0.0) -> TrainSim:
	var sim := TrainSim.new(_route, mode)
	sim.doors = TrainSim.Doors.CLOSED
	sim.door_fraction = 0.0
	sim.next_station = station
	sim.position_m = at
	sim.speed = speed
	return sim


func _stop_m(index: int) -> float:
	return _route.stations[index].stop_m


func _test_red_signal() -> void:
	# Easy mode: go held or released, dry or wet, the help stops about 10 m before the red.
	for go: bool in [true, false]:
		for grip: float in [1.0, 0.75]:
			var sim := _train(EASY, 3, 1500.0, 22.0)
			sim.grip = grip
			sim.authority_m = 2130.0
			sim.set_go(go)
			var time := _run_until(sim, func() -> bool: return sim.speed == 0.0)
			var left := 2130.0 - sim.position_m
			_check(left > 7.0 and left < 14.0 and sim.signal_help and sim.emergency_reason == "",
					"easy, go %s, grip %.2f: stops %.1f m before the red signal after %.0f s, braking at most %.2f" % [go, grip, left, time, sim.harshest_brake])
			sim.set_go(true)
			_run(sim, 5.0)
			_check(sim.speed == 0.0, "go does nothing at the red signal")
			sim.authority_m = INF
			_run(sim, 5.0)
			_check(sim.speed > 2.0 and not sim.signal_help, "go works again at green")
	# At the platform the red departure signal keeps the train where it is.
	var stand := _train(EASY, 1, _stop_m(0))
	stand.authority_m = _route.stations[0].platform_end_m + 6.0
	stand.set_go(true)
	_run(stand, 5.0)
	_check(stand.position_m == _stop_m(0), "a red departure signal keeps the train at the marker")
	# A signal behind the marker does not spoil the stop at the station.
	var stop := _train(EASY, 3, 2300.0, 15.0)
	stop.authority_m = _route.stations[3].platform_end_m + 6.0
	_run_until(stop, func() -> bool: return stop.speed == 0.0)
	_check(absf(stop.distance_to_stop()) < 2.0, "the stop is as good with a red departure signal (%.2f m)" % -stop.distance_to_stop())
	# Realistic mode: the driver brakes, or passes it.
	var real := _train(REALISTIC, 3, 1500.0, 15.0)
	real.authority_m = 1600.0
	var passed: Array[int] = [0]
	real.passed_red.connect(func() -> void: passed[0] += 1)
	_run_until(real, func() -> bool: return real.speed == 0.0)
	_check(passed[0] == 1 and real.harshest_brake > 1.2 and real.position_m > 1600.0, "realistic: passing red brings the emergency brake once")


func _test_marks() -> void:
	var map := LineMap.new(_route)
	for leg: int in [LineMap.Leg.TAIL_SOUTH, LineMap.Leg.TAIL_NORTH, LineMap.Leg.DEPOT_IN]:
		for go: bool in [true, false]:
			var sim := TrainSim.new(map.route(leg), EASY)
			sim.doors = TrainSim.Doors.CLOSED
			sim.door_fraction = 0.0
			sim.position_m = map.start_m(leg)
			var reached: Array[int] = [0]
			sim.mark_reached.connect(func(_i: int) -> void: reached[0] += 1)
			sim.set_go(true)
			_run(sim, 8.0)
			sim.set_go(go)
			_run(sim, 300.0)
			var past := -sim.distance_to_stop()
			_check(sim.at_mark() and reached[0] == 1 and past > -1.0 and past < 2.0 and not sim.can_open_doors() and not sim.trip_finished,
					"leg %d, go %s: stands %.2f m from the mark, doors shut, trip not over" % [leg, go, past])
	var fast := TrainSim.new(map.route(LineMap.Leg.TAIL_SOUTH), REALISTIC)
	fast.doors = TrainSim.Doors.CLOSED
	fast.set_notch(1)
	fast.position_m = map.start_m(LineMap.Leg.TAIL_SOUTH)
	_run(fast, 120.0)
	_check(fast.speed == 0.0 and fast.position_m < map.route(LineMap.Leg.TAIL_SOUTH).total_length - 0.5 and not fast.trip_finished,
			"realistic: the emergency brake holds the train off the buffer stop (%.1f m left)" % (map.route(LineMap.Leg.TAIL_SOUTH).total_length - fast.position_m))
	# The loop: the last station does not end the trip, and the doors close again.
	var sim := _train(EASY, _route.stations.size() - 1, _stop_m(_route.stations.size() - 1))
	sim.ends_trip = false
	sim.press_doors()
	_run(sim, 20.0)
	sim.press_doors()
	_run(sim, 5.0)
	_check(not sim.trip_finished and sim.doors == TrainSim.Doors.CLOSED, "in the loop the doors close again at the last station")
	sim.change_route(map.route(LineMap.Leg.TAIL_SOUTH), map.start_m(LineMap.Leg.TAIL_SOUTH), 0)
	sim.set_go(true)
	_run(sim, 200.0)
	_check(sim.at_mark(), "and the train goes on to the turnback")


func _test_start_and_doors() -> void:
	var sim := TrainSim.new(_route, EASY)
	_check(sim.doors == TrainSim.Doors.OPEN and sim.next_station == 0 and sim.speed == 0.0
			and sim.position_m == _stop_m(0), "starts stopped at the first station with doors open")
	sim.set_go(true)
	_run(sim, 5.0)
	_check(sim.position_m == _stop_m(0), "no traction with doors open")
	sim.press_doors()
	_check(sim.doors == TrainSim.Doors.CLOSING, "first action closes the doors")
	_run(sim, 2.4)
	_check(sim.speed == 0.0 and sim.doors == TrainSim.Doors.CLOSING, "no traction while doors close")
	_run(sim, 0.2)
	_check(sim.doors == TrainSim.Doors.CLOSED and sim.next_station == 1, "doors closed after 2.5 s, next station is 1")
	_run(sim, 3.0)
	_check(sim.speed > 1.0, "departs once the doors are closed")
	sim.press_doors()
	_check(sim.doors == TrainSim.Doors.CLOSED, "doors stay closed while moving")
	sim.set_go(false)
	sim.set_brake(true)
	_run_until(sim, func() -> bool: return sim.speed == 0.0)
	sim.press_doors()
	_check(sim.doors == TrainSim.Doors.CLOSED, "doors stay closed away from a station")

	sim = _train(EASY, 1, _stop_m(1) - 1.9)
	sim.press_doors()
	_check(sim.doors == TrainSim.Doors.OPENING, "doors open 1.9 m short in easy mode")
	_run(sim, 2.6)
	_check(sim.doors == TrainSim.Doors.OPEN, "doors open after 2.5 s")
	sim.press_doors()
	_check(sim.doors == TrainSim.Doors.OPEN, "doors cannot close straight away")
	var wait := _run_until(sim, sim.can_close_doors)
	_near(wait, 10.0, 0.15, "minimum dwell in seconds")


func _test_acceleration_and_braking() -> void:
	var rate := 3.5 / 3.6
	var sim := _train(REALISTIC, 3, 1500.0)
	sim.set_notch(4)
	_run(sim, 5.0)
	# Speed after a jerk ramp at 1 m/s3 up to the full rate a: v = a (t - a / 2).
	_near(sim.speed, rate * (5.0 - rate / 2.0), 0.05, "speed after 5 s on P4 in m/s")
	_near(sim.accel * 3.6, 3.5, 0.03, "full service acceleration in km/h/s")

	var v := 80.0 / 3.6
	sim = _train(REALISTIC, 3, 1500.0, v)
	var start := sim.position_m
	sim.set_notch(-4)
	_run_until(sim, func() -> bool: return sim.speed == 0.0)
	# v^2 / 2a, plus v a / 2j - a^3 / 24 j^2 for the ramp.
	_near(sim.position_m - start, v * v / (2.0 * rate) + v * rate / 2.0 - pow(rate, 3) / 24.0, 0.7,
			"B4 stopping distance from 80 km/h in m")

	rate = 4.5 / 3.6
	sim = _train(REALISTIC, 3, 1500.0, v)
	start = sim.position_m
	sim.emergency_brake()
	_run_until(sim, func() -> bool: return sim.speed == 0.0)
	_near(sim.position_m - start, v * v / (2.0 * rate) + v * rate / 5.0 - pow(rate, 3) / 150.0, 0.7,
			"emergency stopping distance from 80 km/h in m")

	sim = _train(REALISTIC, 3, 1500.0, 10.0)
	_run(sim, 10.0)
	_check(sim.speed < 10.0 and sim.speed > 9.5, "coasting loses little speed: %.2f m/s after 10 s from 10" % sim.speed)

	# Largest change of acceleration while driving with hard lever moves.
	sim = _train(REALISTIC, 3, 1500.0)
	var worst := 0.0
	var before := 0.0
	sim.set_notch(4)
	for i in 1200:
		if i == 600:
			sim.set_notch(-4)
		sim.step(1.0 / 120.0)
		if sim.speed > 0.0:
			worst = maxf(worst, absf(sim.accel - before) * 120.0)
		before = sim.accel
	_check(worst <= 4.0, "acceleration changes smoothly: worst %.2f m/s3" % worst)


func _test_frame_independence() -> void:
	var results: Array[float] = []
	var speeds: Array[float] = []
	for delta in DELTAS:
		var sim := _train(REALISTIC, 3, 1500.0)
		for part: Array in [[4, 30.0], [0, 5.0], [-2, 10.0], [3, 5.0]]:
			sim.set_notch(part[0])
			_run(sim, part[1], delta)
		results.append(sim.position_m)
		speeds.append(sim.speed)
	_check(results.max() - results.min() < 0.01 and speeds.max() - speeds.min() < 0.001,
			"same result for steps from 1/120 to 1/10 s: spread %.6f m, %.6f m/s" % [
			results.max() - results.min(), speeds.max() - speeds.min()])

	# Uneven frames: the shown position never goes back.
	var random := RandomNumberGenerator.new()
	random.seed = 6
	var uneven := _train(REALISTIC, 3, 1500.0, 15.0)
	uneven.set_notch(-3)
	var back := 0.0
	var last := uneven.position_m
	for i in 3000:
		uneven.step(random.randf_range(0.001, 0.02))
		back = maxf(back, last - uneven.position_m)
		last = uneven.position_m
	_check(back == 0.0 and uneven.speed == 0.0, "never rolls back with uneven frames")


func _test_long_section() -> void:
	var sim := _train(REALISTIC, 3, _stop_m(2))
	sim.set_notch(4)
	_run_until(sim, func() -> bool: return sim.speed >= 100.0 / 3.6)
	var used := sim.position_m - _stop_m(2)
	sim.set_notch(-4)
	_run_until(sim, func() -> bool: return sim.speed == 0.0)
	var total := sim.position_m - _stop_m(2)
	_check(total < 1200.0, "100 km/h reached after %.0f m, stopped after %.0f m of 1200 m" % [used, total])


## Drives all stations. The driver holds go until `release`, then does nothing.
func _easy_trip(delta: float, hold_go: bool) -> Dictionary:
	var sim := TrainSim.new(_route, EASY)
	var errors: Array[float] = []
	var seen := {"over": false, "finished": 0, "worst_over": 0.0, "top": 0.0}
	sim.station_stopped.connect(func(_i: int, error: float) -> void: errors.append(error))
	sim.overspeed.connect(func(_a: bool) -> void: seen.over = true)
	sim.trip_completed.connect(func() -> void: seen.finished += 1)
	var time := 0.0
	var open_time := 0.0
	while not sim.trip_finished and time < 1200.0:
		if sim.doors == TrainSim.Doors.OPEN:
			open_time += delta
			# 20 s standing, with 2.5 s opening and 2.5 s closing in it.
			if open_time >= DWELL - 5.0:
				open_time = 0.0
				sim.set_go(false)
				sim.press_doors()
		elif sim.can_open_doors():
			sim.press_doors()
		elif sim.doors == TrainSim.Doors.CLOSED:
			# Without hold_go the player lets go 250 m before the marker.
			sim.set_go(hold_go or sim.distance_to_stop() > 250.0)
		sim.step(delta)
		time += delta
		seen.top = maxf(seen.top, sim.speed)
		seen.worst_over = maxf(seen.worst_over, sim.speed - _route.speed_limit_at(sim.position_m))
	return {"time": time, "errors": errors, "over": seen.over, "finished": seen.finished,
			"worst_over": seen.worst_over, "top": seen.top}


func _worst(errors: Array[float]) -> float:
	var worst := 0.0
	for error in errors:
		worst = maxf(worst, absf(error))
	return worst


func _test_easy_line() -> void:
	for delta in DELTAS:
		var trip := _easy_trip(delta, false)
		_check(trip.finished == 1 and trip.errors.size() == 8 and _worst(trip.errors) < 2.0 and not trip.over,
				"easy, go released early, step %.4f: %.1f s (%.2f min), 8 stops, worst error %.4f m" % [
				delta, trip.time, trip.time / 60.0, _worst(trip.errors)])
	var held := _easy_trip(FRAME, true)
	_check(held.finished == 1 and held.errors.size() == 8 and _worst(held.errors) < 2.0 and not held.over,
			"easy, go always held: %.1f s (%.2f min), worst error %.4f m, top %.1f km/h, over limit by %.2f km/h" % [
			held.time, held.time / 60.0, _worst(held.errors), held.top * 3.6, maxf(0.0, held.worst_over * 3.6)])
	print("     stop errors: ", held.errors)


func _test_easy_player_choices() -> void:
	# Brake early to a standstill, then go again.
	var sim := _train(EASY, 1, _stop_m(1) - 300.0, 20.0)
	sim.set_brake(true)
	_run_until(sim, func() -> bool: return sim.speed == 0.0)
	var short := sim.distance_to_stop()
	sim.set_brake(false)
	_run(sim, 5.0)
	_check(sim.speed == 0.0 and short > 20.0, "early brake stops %.0f m short and the train stays there" % short)
	sim.set_go(true)
	_run(sim, 3.0)
	sim.set_go(false)
	_run_until(sim, func() -> bool: return sim.speed == 0.0)
	_check(sim.can_open_doors(), "then go and release still ends at the marker: %.3f m" % sim.distance_to_stop())

	# Brake late: go held past the point where the help would start.
	sim = _train(EASY, 1, _stop_m(1) - 400.0, 21.0)
	_run_until(sim, func() -> bool: return sim.help_active)
	var gentle := sim.distance_to_stop()
	sim = _train(EASY, 1, _stop_m(1) - 400.0, 21.0)
	sim.set_go(true)
	_run_until(sim, func() -> bool: return sim.help_active)
	var late := sim.distance_to_stop()
	_check(late < gentle - 30.0, "go held moves the braking point from %.0f m to %.0f m" % [gentle, late])

	# Brake released half way: the help finishes the stop.
	sim = _train(EASY, 1, _stop_m(1) - 300.0, 21.0)
	sim.set_brake(true)
	_run(sim, 8.0)
	sim.set_brake(false)
	_run_until(sim, func() -> bool: return sim.speed == 0.0)
	_check(sim.can_open_doors(), "brake released half way, stop error %.3f m" % -sim.distance_to_stop())

	# At the marker go waits for the doors.
	sim.set_go(true)
	_run(sim, 5.0)
	_check(sim.speed == 0.0, "go at the marker waits for the doors")
	sim.set_go(false)
	sim.press_doors()
	_run(sim, 13.0)
	sim.press_doors()
	_run(sim, 2.6)
	sim.set_go(true)
	_run(sim, 10.0)
	_check(sim.speed > 7.0 and sim.next_station == 2, "departs again after the doors close")


func _test_easy_coast_from_anywhere() -> void:
	var worst := 0.0
	var count := 0
	for v: float in [0.5, 2.0, 4.0, 8.0, 14.0, 22.0]:
		for d: float in [5.0, 20.0, 50.0, 120.0, 250.0, 400.0]:
			# Skip starts that are already too fast to stop at 0.7 m/s2.
			if v * v / 1.4 + v * 2.0 > d:
				continue
			var sim := _train(EASY, 1, _stop_m(1) - d, v)
			_run_until(sim, func() -> bool: return sim.speed == 0.0, 400.0)
			worst = maxf(worst, absf(sim.distance_to_stop()))
			count += 1
	_check(worst < 1.8, "coasting from %d speeds and distances, worst stop error %.3f m" % [count, worst])


func _test_easy_creep() -> void:
	var worst := 0.0
	var speed_seen := {"top": 0.0}
	for d: float in [0.5, 1.0, 1.9, 2.5, 4.0, 7.0, 12.0, 25.0, 60.0]:
		var sim := _train(EASY, 1, _stop_m(1) - d)
		sim.set_go(true)
		_run_until(sim, func() -> bool:
			speed_seen.top = maxf(speed_seen.top, sim.speed)
			return sim.speed == 0.0 and sim.distance_to_stop() < d - 0.05, 60.0)
		_run(sim, 10.0)
		worst = maxf(worst, absf(sim.distance_to_stop()))
	_check(worst < 1.8, "go held from standstill just short of the marker, worst stop error %.3f m" % worst)


## The player drives normally, lets go at `coast_from` and touches nothing after that.
func _passive_error(station: int, coast_from: float, delta := FRAME) -> float:
	var sim := _train(EASY, station, _stop_m(station - 1))
	sim.set_go(true)
	_run(sim, 4.0, delta)
	_run_until(sim, func() -> bool:
		if sim.distance_to_stop() < coast_from:
			sim.set_go(false)
		return sim.speed == 0.0, 200.0, delta)
	return -sim.distance_to_stop()


func _test_easy_passive_stop() -> void:
	var low := INF
	var high := -INF
	for station in range(1, _route.stations.size()):
		for coast_from: float in [-10.0, 30.0, 150.0, 400.0]:  # -10: go is never let go
			var error := _passive_error(station, coast_from)
			low = minf(low, error)
			high = maxf(high, error)
	for delta in DELTAS:
		var error := _passive_error(1, 200.0, delta)
		low = minf(low, error)
		high = maxf(high, error)
	_check(low >= 1.0 and high <= 1.8, "doing nothing stops %.3f to %.3f m past the marker" % [low, high])

	# The creep before the final stop.
	var sim := _train(EASY, 1, _stop_m(1) - 300.0, 20.0)
	_run_until(sim, func() -> bool: return sim.creeping)
	_run(sim, 1.5)
	_check(sim.creeping and sim.speed * 3.6 > 8.0 and sim.speed * 3.6 < 10.0 and sim.distance_to_stop() > 6.0,
			"the help creeps at %.1f km/h, %.1f m before the marker" % [sim.speed * 3.6, sim.distance_to_stop()])


## A player who holds the brake from a chosen distance during the creep.
func _braked_error(brake_at: float, delta := FRAME) -> float:
	var sim := _train(EASY, 1, _stop_m(1) - 300.0, 20.0)
	_run_until(sim, func() -> bool:
		if sim.distance_to_stop() <= brake_at:
			sim.set_brake(true)
		return sim.speed == 0.0, 200.0, delta)
	return -sim.distance_to_stop()


func _test_easy_skilled_stop() -> void:
	# The brake point is what the player learns. A small delay costs little.
	var best := INF
	var best_at := 0.0
	for k in range(20, 80):
		var error := absf(_braked_error(k * 0.1))
		if error < best:
			best = error
			best_at = k * 0.1
	_check(best < 0.05, "braking %.1f m before the marker stops %.3f m from it" % [best_at, best])
	var delay := 0.1 * TrainSim.CREEP_SPEED
	var early := _braked_error(best_at + delay)
	var late := _braked_error(best_at - delay)
	_check(absf(early) <= 0.3 and absf(late) <= 0.3,
			"a player within 0.1 s of the right moment stops within 0.3 m (%.2f, %.2f m)" % [early, late])
	var slow := _braked_error(best_at - 3.5 * delay)
	_check(slow < 1.2, "a player 0.35 s late still beats a passive one (%.2f m)" % slow)


## No mix of buttons in easy mode, short of steady braking, may pass a station.
func _test_easy_overrun_impossible() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 6
	var furthest := -INF
	var missed := {"count": 0}
	for trip in 60:
		var station := random.randi_range(1, _route.stations.size() - 1)
		var sim := _train(EASY, station, _stop_m(station) - random.randf_range(3.0, 350.0))
		sim.station_missed.connect(func(_i: int) -> void: missed.count += 1)
		for change in 60:
			var pick := random.randi_range(0, 3)
			sim.set_go(pick >= 2)
			sim.set_brake(pick == 1)
			_run(sim, random.randf_range(0.1, 3.0))
		sim.set_brake(false)
		sim.set_go(true)
		_run(sim, 90.0)
		furthest = maxf(furthest, -sim.distance_to_stop())
	_check(missed.count == 0 and furthest <= 1.8, "60 trips with random buttons, then go held: furthest %.2f m past the marker" % furthest)


func _test_comfort() -> void:
	var sim := _train(EASY, 1, _stop_m(1) - 300.0, 20.0)
	_run_until(sim, func() -> bool: return sim.speed == 0.0)
	var easy_jerk := sim.peak_jerk_since_departure
	_check(sim.harshest_brake > 0.6 and sim.harshest_brake < 0.8, "help braking counts as %.2f m/s2" % sim.harshest_brake)

	var held := {"jerk": 0.0}
	sim = _train(EASY, 1, _stop_m(1) - 300.0, 20.0)
	sim.station_stopped.connect(func(_i: int, _e: float) -> void: held.jerk = sim.peak_jerk_since_departure)
	_run_until(sim, func() -> bool:
		if sim.distance_to_stop() <= 6.0:
			sim.set_brake(true)
		return sim.speed == 0.0)
	_near(sim.harshest_brake, TrainSim.SERVICE_RATE, 0.02, "held brake counts as full service braking")
	_check(easy_jerk < 1.6 and sim.peak_jerk_since_departure > 3.0,
			"a stop with the brake held to the end jerks more: %.2f against %.2f m/s3" % [sim.peak_jerk_since_departure, easy_jerk])

	# Scoring reads the values when the stop is reported.
	sim = _train(REALISTIC, 1, _stop_m(1) - 1.4, 1.0)
	sim.station_stopped.connect(func(_i: int, _e: float) -> void: held.jerk = sim.peak_jerk_since_departure)
	held.jerk = 0.0
	sim.set_notch(-2)
	_run_until(sim, func() -> bool: return sim.speed == 0.0)
	_check(held.jerk > 1.5 and held.jerk == sim.peak_jerk_since_departure, "the final lurch is counted before station_stopped")

	sim.press_doors()
	_run(sim, 13.0)
	sim.press_doors()
	_run(sim, 2.6)
	_check(sim.doors == TrainSim.Doors.CLOSED and sim.peak_jerk_since_departure == 0.0 and sim.harshest_brake == 0.0,
			"comfort values start again when the doors have closed")


## Simple scripted driver: full power to just under the limit, then the brake
## notch nearest to the rate needed to stop at the marker.
func _drive_realistic(sim: TrainSim) -> void:
	var d := sim.distance_to_stop()
	var v := sim.speed
	var needed := v * v / (2.0 * maxf(d, 0.05))
	if sim.notch < 0 or needed + 0.02 >= 0.70 - minf(0.3, v * 0.35 / maxf(d, 1.0)):
		sim.set_notch(-clampi(roundi(needed / TrainSim.SERVICE_RATE * 4.0), 1, 4))
	elif v < _route.speed_limit_at(sim.position_m) - 0.8:
		sim.set_notch(4)
	else:
		sim.set_notch(0)


func _test_realistic_line() -> void:
	var sim := TrainSim.new(_route, REALISTIC)
	var errors: Array[float] = []
	var seen := {"finished": 0, "emergency": 0}
	sim.station_stopped.connect(func(_i: int, error: float) -> void: errors.append(error))
	sim.trip_completed.connect(func() -> void: seen.finished += 1)
	sim.emergency.connect(func(_r: String) -> void: seen.emergency += 1)
	var time := 0.0
	var open_time := 0.0
	while not sim.trip_finished and time < 1200.0:
		if sim.doors == TrainSim.Doors.OPEN:
			open_time += FRAME
			if open_time >= DWELL - 5.0:
				open_time = 0.0
				sim.press_doors()
				sim.set_notch(0)
		elif sim.can_open_doors():
			sim.press_doors()
		elif sim.doors == TrainSim.Doors.CLOSED:
			_drive_realistic(sim)
		sim.step(FRAME)
		time += FRAME
	_check(seen.finished == 1 and errors.size() == 8 and _worst(errors) <= 0.5 and seen.emergency == 0,
			"realistic scripted driver: %.1f s (%.2f min), %d stops, worst error %.3f m" % [
			time, time / 60.0, errors.size(), _worst(errors)])
	print("     stop errors: ", errors)


func _test_overspeed() -> void:
	var limit := _route.speed_limit_at(1500.0)
	var log: Array = []
	var sim := _train(REALISTIC, 3, 1500.0, limit + 6.5 / 3.6)
	sim.overspeed.connect(func(active: bool) -> void: log.append(active))
	sim.emergency.connect(func(reason: String) -> void: log.append(reason))
	sim.set_notch(1)
	_run(sim, 2.9)
	_check(log == [true] and sim.notch == 1, "overspeed warns first")
	_run(sim, 0.2)
	_check(log == [true, "Overspeed"] and sim.notch == -5, "emergency brake after 3 s at more than 5 km/h over")
	_run(sim, 60.0)
	_check(sim.speed == 0.0 and sim.notch == -5 and log == [true, "Overspeed", false],
			"stays braked at standstill while the lever is on power")
	sim.set_notch(0)
	_run(sim, 0.1)
	_check(sim.notch == 0 and sim.emergency_reason == "", "released with the lever at 0")
	sim.set_notch(2)
	_run(sim, 3.0)
	_check(sim.speed > 0.5, "drives on after the release")

	sim = _train(REALISTIC, 3, 1500.0, limit + 3.0 / 3.6)
	sim.set_notch(1)
	_run(sim, 5.0)
	_check(sim.emergency_reason == "" and sim.overspeed_active, "3 km/h over only warns")


func _test_emergency() -> void:
	var sim := _train(REALISTIC, 3, 1500.0, 15.0)
	sim.set_notch(3)
	sim.set_notch(-5)
	_run(sim, 2.0)
	sim.set_notch(0)
	_run(sim, 1.0)
	_check(sim.notch == -5 and sim.accel < -1.2, "emergency brake holds while moving")
	_run(sim, 30.0)
	_check(sim.speed == 0.0 and sim.notch == 0, "lever already at 0, released at standstill")

	sim = _train(EASY, 3, 1500.0, 15.0)
	sim.set_go(true)
	sim.emergency_brake()
	_run(sim, 30.0)
	_check(sim.speed == 0.0 and sim.notch == -5, "easy: stays braked while go is held")
	sim.set_go(false)
	_run(sim, 0.1)
	sim.set_go(true)
	_run(sim, 3.0)
	_check(sim.speed > 1.0, "easy: go works again after letting go once")


func _test_realistic_tolerance() -> void:
	for error: float in [-0.6, -0.4, 0.4, 0.6]:
		var sim := _train(REALISTIC, 1, _stop_m(1) + error)
		sim.press_doors()
		var opened := sim.doors == TrainSim.Doors.OPENING
		_check(opened == (absf(error) <= 0.5), "realistic doors at %+.1f m: %s" % [error, "open" if opened else "locked"])


func _test_miss() -> void:
	for mode: int in [EASY, REALISTIC]:
		var missed: Array[int] = []
		var sim := _train(mode, 1, _stop_m(1) + 5.0)
		sim.station_missed.connect(func(i: int) -> void: missed.append(i))
		sim.press_doors()
		_run(sim, 1.0)
		_check(sim.doors == TrainSim.Doors.CLOSED and missed.is_empty(), "5 m past: doors locked, not missed yet")
		sim.set_go(true)
		sim.set_notch(4)
		_run_until(sim, func() -> bool: return not missed.is_empty(), 30.0)
		_check(missed == [1] and sim.next_station == 2 and sim.position_m - _stop_m(1) < 10.2,
				"departing counts as a miss, %.2f m past" % (sim.position_m - _stop_m(1)))


func _test_last_station_missed() -> void:
	var log: Array = []
	var sim := _train(REALISTIC, 8, _stop_m(8) - 50.0, 80.0 / 3.6)
	sim.station_missed.connect(func(i: int) -> void: log.append(i))
	sim.emergency.connect(func(reason: String) -> void: log.append(reason))
	sim.trip_completed.connect(func() -> void: log.append("completed at %.0f m/s" % sim.speed))
	_run(sim, 60.0)
	_check(log == [8, "Last station missed", "completed at 0 m/s"] and sim.trip_finished
			and sim.position_m < _route.total_length - 1.0,
			"last station missed at 80 km/h: %s, %.1f m of track left" % [log, _route.total_length - sim.position_m])


func _test_end_of_track() -> void:
	var sim := _train(REALISTIC, 8, _stop_m(8) + 5.0, 27.0)
	_run(sim, 60.0)
	_check(sim.position_m <= _route.total_length and sim.speed == 0.0 and sim.trip_finished, "never leaves the track")
