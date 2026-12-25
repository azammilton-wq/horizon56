extends SceneTree
## The real TrainSim in traffic: a player who holds go in easy mode, one lap from each kind
## of start, with the signals of Traffic. Run:
## godot --headless --path . --script res://traffic/test_traffic_drive.gd

const DT := 1.0 / 30.0

var _failed := 0
var _map: LineMap
var _passed := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_failed += 1


func _run() -> void:
	_map = LineMap.new(RouteData.load_default())
	var leg := LineMap.Leg
	_drive(3, leg.SOUTH, 1500.0)
	_drive(4, leg.NORTH, 1500.0)
	_drive(5, leg.DEPOT_OUT, 700.0)
	_drive(6, leg.SOUTH, 1500.0)
	_events()
	print("ALL PASS" if _failed == 0 else "%d FAILED" % _failed)
	quit(mini(_failed, 1))


func _drive(seed: int, leg: int, seconds: float) -> void:
	var trip := TripSetup.new()
	trip.hour = 8.2
	var traffic := Traffic.new()
	traffic.setup(_map, seed, trip)
	var sim := TrainSim.new(_map.route(leg), TrainSim.Mode.EASY)
	sim.position_m = _map.start_m(leg)
	if leg == LineMap.Leg.DEPOT_OUT:
		sim.doors = TrainSim.Doors.CLOSED
		sim.door_fraction = 0.0
	sim.ends_trip = false
	var before := -1
	var held := 0.0
	var changing := 0.0
	var over := 0.0
	var clear_wait := 0.0
	var worst_clear := 0.0
	var stops := 0
	var t := 0.0
	var legs: Array[int] = [leg]
	while t < seconds:
		t += DT
		sim.step(DT)
		traffic.step(DT, leg, sim)
		var red := traffic.player_authority_m()
		sim.authority_m = red
		if before >= 0 and sim.position_m > red:
			over = maxf(over, sim.position_m - red)
		before = leg
		sim.set_go(sim.doors == TrainSim.Doors.CLOSED and changing <= 0.0)
		if sim.signal_help and sim.speed == 0.0:
			held += DT
		clear_wait = clear_wait + DT if sim.speed == 0.0 and red == INF and sim.doors == TrainSim.Doors.CLOSED and changing <= 0.0 else 0.0
		worst_clear = maxf(worst_clear, clear_wait if not sim.can_open_doors() else 0.0)
		var at_end: bool = sim.next_station == _map.route(leg).stations.size() - 1
		if sim.at_mark():
			changing += DT
			if changing > 20.0:
				changing = 0.0
				var next := _map.next_leg(leg)
				sim.change_route(_map.route(next), _map.other_end(leg, next, sim.position_m), 0)
				leg = next
				legs.append(leg)
			continue
		if sim.can_open_doors():
			sim.press_doors()
			stops += 1
			if at_end and leg != LineMap.Leg.SOUTH and leg != LineMap.Leg.NORTH:
				# Over the points and into the platform of the next leg.
				var next := _map.next_leg(leg)
				sim.change_route(_map.route(next), _map.start_m(next), 0)
				leg = next
				legs.append(leg)
		elif sim.can_close_doors():
			sim.press_doors()
		elif sim.doors == TrainSim.Doors.CLOSED and sim.next_station >= _map.route(leg).stations.size():
			var next := _map.next_leg(leg)
			sim.change_route(_map.route(next), _map.start_m(next), 0)
			leg = next
			legs.append(leg)
	print("seed %d: legs %s, %d stops, %.0f s held at red, now on leg %d at %.0f m, %d trains" % [seed, legs, stops, held, leg, sim.position_m, traffic.trains.size()])
	_check(over == 0.0, "seed %d: the help never passes a red signal (%.1f m)" % [seed, over])
	_check(traffic.lock.clashes == 0, "seed %d: no block is shared (%d)" % [seed, traffic.lock.clashes])
	_check(worst_clear < 3.0, "seed %d: go works at green (%.1f s)" % [seed, worst_clear])
	_check(legs.size() > (3 if leg != LineMap.Leg.SOUTH or seconds > 1000.0 else 1), "seed %d: got round the ends" % seed)
	traffic.free()


func _events() -> void:
	var setup := TripSetup.new()
	setup.mode = TrainSim.Mode.REALISTIC
	var route := _map.route(LineMap.Leg.SOUTH)
	var events: TripEvents
	for seed in 100:
		events = TripEvents.new(seed, setup, route)
		if events.red_after.has(2):
			break
	events.set_traffic(true)
	var sim := TrainSim.new(route, setup.mode)
	sim.doors = TrainSim.Doors.CLOSED
	sim.next_station = 3
	sim.position_m = 1500.0
	sim.speed = 15.0
	sim.authority_m = 2400.0
	events.trip_failed.connect(func(_t: String) -> void: _passed += 1)
	var red := false
	for i in 4000:
		sim.step(DT)
		events.step(DT, sim, null)
		red = red or events.signal_red()
	_check(not red, "with traffic on there is no red signal by chance")
	_check(_passed == 1 and events.failed and sim.speed == 0.0, "passing a real red signal ends the realistic trip")
