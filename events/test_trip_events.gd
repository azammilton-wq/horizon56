extends SceneTree
## Events and penalties, and grip in TrainSim.
## Run: godot --headless --path . --script res://events/test_trip_events.gd

const STEP := 0.05

var _failed := 0
var _route: RouteData
var _log: Array[String] = []


class Stub extends Node:
	var calls: Array[String] = []
	func block_door() -> void: calls.append("block")
	func clear_door() -> void: calls.append("clear")
	func near_edge() -> void: calls.append("edge")
	func step_back() -> void: calls.append("back")


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_failed += 1


func _setup(mode: int, weather: int, hour: float) -> TripSetup:
	var s := TripSetup.new()
	s.mode = mode
	s.weather = weather
	s.hour = hour
	return s


func _events(setup: TripSetup, seed := 1) -> TripEvents:
	var e := TripEvents.new(seed, setup, _route)
	_log.clear()
	e.started.connect(func(k: int, _t: String) -> void: _log.append("start %d" % k))
	e.ended.connect(func(k: int) -> void: _log.append("end %d" % k))
	e.penalty.connect(func(_p: float, t: String) -> void: _log.append(t))
	e.trip_failed.connect(func(t: String) -> void: _log.append(t))
	return e


func _wait(e: TripEvents, sim: TrainSim, crowd: Node, seconds: float) -> void:
	for i in int(seconds / STEP):
		sim.step(STEP)
		e.step(STEP, sim, crowd)


## A train just past station 0, at the given chainage and speed.
func _train(at: float, speed: float) -> TrainSim:
	var sim := TrainSim.new(_route, TrainSim.Mode.REALISTIC)
	sim.doors = TrainSim.Doors.CLOSED
	sim.door_fraction = 0.0
	sim.next_station = 1
	sim.position_m = at
	sim.speed = speed
	return sim


func _run() -> void:
	_route = RouteData.load_default()
	var real := _setup(TrainSim.Mode.REALISTIC, TripSetup.Weather.RAIN, 8.5)
	var easy := _setup(TrainSim.Mode.EASY, TripSetup.Weather.RAIN, 12.0)
	var only_doors := true
	var some_door := false
	var some_red := false
	for seed in 30:
		var e := TripEvents.new(seed, easy, _route)
		only_doors = only_doors and e.edge_at.is_empty() and e.red_after.is_empty() and not e.slippery
		some_door = some_door or not e.blocked_at.is_empty()
		some_red = some_red or not TripEvents.new(seed, real, _route).red_after.is_empty()
	_check(only_doors and some_door and some_red, "easy mode has only rush hour and blocked doors")

	var stub := Stub.new()
	var e := _events(real)
	e.blocked_at = [1]
	e.edge_at = []
	e.red_after = []
	var sim := _train(_route.stations[1].stop_m, 0.0)
	sim.press_doors()
	_wait(e, sim, stub, 3.0)
	_check(e.rush_hour and sim.dwell_left() > 16.0, "rush hour: the doors stay open longer")
	_wait(e, sim, stub, 19.0)
	sim.press_doors()
	_wait(e, sim, stub, 2.0)
	_check(sim.doors != TrainSim.Doors.CLOSING and sim.door_fraction > 0.3 and stub.calls == ["block"], "a blocked door reopens")
	_wait(e, sim, stub, 2.0)
	_check(sim.doors == TrainSim.Doors.OPEN and not sim.can_close_doors(), "and waits a moment")
	_wait(e, sim, stub, 5.0)
	_check(stub.calls == ["block", "clear"] and sim.can_close_doors(), "then may close")
	sim.press_doors()
	_wait(e, sim, stub, 4.0)
	_check(sim.doors == TrainSim.Doors.CLOSED and sim.next_station == 2, "and does close")

	var stop: float = _route.stations[1].stop_m
	for sounded: bool in [true, false]:
		stub.calls.clear()
		e = _events(real)
		e.blocked_at = []
		e.edge_at = [1]
		e.red_after = []
		sim = _train(stop - 230.0, 15.0)
		_wait(e, sim, stub, 1.0)
		if sounded:
			e.horn()
		_wait(e, sim, stub, 12.0)
		_check(stub.calls == ["edge", "back"] and _log.has("No horn for a passenger near the edge") != sounded,
				"near the edge, horn %s" % ["sounded" if sounded else "not sounded"])

	e = _events(real)
	e.blocked_at = []
	e.edge_at = []
	e.red_after = [0]
	var mid := e._signal_after(0)
	sim = _train(mid - 440.0, 15.0)
	_wait(e, sim, stub, 0.2)
	_check(e.signal_red() and e.distance_to_signal() > 400.0, "a red signal is seen ahead")
	sim.set_notch(-2)
	_wait(e, sim, stub, 36.0)
	_check(sim.speed == 0.0 and sim.position_m < mid and e.signal_red(), "there is room to stop (%.0f m left)" % (mid - sim.position_m))
	sim.position_m = mid - 30.0
	_wait(e, sim, stub, 11.0)
	_check(not e.signal_red() and not e.failed, "it clears late")

	e = _events(real)
	e.red_after = [0]
	e.blocked_at = []
	e.edge_at = []
	sim = _train(mid - 300.0, 20.0)
	_wait(e, sim, stub, 20.0)
	_check(e.failed and _log.has("You passed a red signal."), "passing it ends the trip")

	e = _events(real)
	e.red_after = []
	e.edge_at = []
	sim = _train(mid - 300.0, 10.0)
	_wait(e, sim, stub, 0.1)
	for i in 3:
		sim.emergency_brake()
		_wait(e, sim, stub, 15.0)
		sim.set_notch(0)
		_wait(e, sim, stub, 0.2)
	_check(e.failed and e.emergencies == 3, "three emergency brakes end the trip")

	_grip()
	print("%d failed" % _failed)
	quit(1 if _failed > 0 else 0)


func _brake_distance(grip: float) -> float:
	var sim := _train(2000.0, 22.0)
	sim.grip = grip
	sim.set_notch(-4)
	for i in 800:
		sim.step(STEP)
	return sim.position_m - 2000.0


func _speed_after(grip: float, notch: int) -> float:
	var sim := _train(2000.0, 0.0)
	sim.grip = grip
	sim.set_notch(notch)
	for i in 200:
		sim.step(STEP)
	return sim.speed


func _grip() -> void:
	var dry := _brake_distance(1.0)
	var wet := _brake_distance(0.8)
	_check(wet > dry * 1.12, "wet braking is longer: %.0f m against %.0f m" % [wet, dry])
	_check(_speed_after(0.8, 4) < _speed_after(1.0, 4) - 1.0, "full power slips on wet rail")
	_check(is_equal_approx(_speed_after(0.8, 2), _speed_after(1.0, 2)), "half power does not")

	# Easy mode on wet rail, go held all the way or let go early.
	for held: bool in [true, false]:
		var worst: Array[float] = [0.0, 0.0]
		var over := 0.0
		var sim := TrainSim.new(_route, TrainSim.Mode.EASY)
		sim.grip = 0.8
		sim.station_stopped.connect(func(_i: int, err: float) -> void:
			worst[0] = maxf(worst[0], absf(err))
			worst[1] += 1.0)
		var missed: Array[int] = []
		sim.station_missed.connect(func(i: int) -> void: missed.append(i))
		var t := 0.0
		while not sim.trip_finished and t < 2000.0:
			if sim.can_open_doors() or sim.can_close_doors():
				sim.press_doors()
			sim.set_go(sim.doors == TrainSim.Doors.CLOSED and (held or sim.distance_to_stop() > 400.0 or sim.speed < 1.0))
			sim.step(STEP)
			over = maxf(over, sim.speed - _route.speed_limit_at(sim.position_m))
			t += STEP
		_check(sim.trip_finished and missed.is_empty() and worst[1] > 7.0 and worst[0] <= 2.0 and over * 3.6 < 1.0,
				"easy help on wet rail, go %s: worst stop %.2f m, %.1f km/h over" % ["held" if held else "released", worst[0], over * 3.6])
