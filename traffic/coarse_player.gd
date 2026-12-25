extends TrainSim
## A stand-in for the player in the traffic tests: drives the loop by itself in coarse
## steps, keeps to the signals, and can be slow or stop for a long time.

enum Manner { NORMAL, SLOW, PARKED }

var leg := 0
var map: LineMap
var times: LoopTimes
var body := TrafficTrain.new()
var rng := RandomNumberGenerator.new()
var manner := Manner.NORMAL
var to_depot := false
var wait := 0.0
var parked := false
var laps := 0
var legs_done := 0
var gone := false


func _init(line: LineMap, line_times: LoopTimes, seed: int, how: int, start_leg: int) -> void:
	super(line.route(0), TrainSim.Mode.EASY)
	map = line
	times = line_times
	rng.seed = seed * 7 + 3
	manner = how
	body.pace = 0.72 if how == Manner.SLOW else rng.randf_range(0.95, 1.0)
	_enter(start_leg, map.start_m(start_leg))
	if start_leg == LineMap.Leg.DEPOT_OUT:
		doors = Doors.CLOSED
		door_fraction = 0.0
	else:
		wait = 25.0


func _enter(new_leg: int, m: float) -> void:
	leg = new_leg
	body.jump(leg, m)
	position_m = m
	next_station = 0


func _pause() -> float:
	if manner == Manner.PARKED and rng.randf() < 0.05:
		return rng.randf_range(300.0, 1800.0)
	return rng.randf_range(45.0, 100.0) if manner == Manner.SLOW else rng.randf_range(16.0, 30.0)


func drive(dt: float, red: float) -> void:
	if gone:
		return
	var stops := map.route(leg).stations
	if wait > 0.0:
		wait -= dt
		parked = wait > 0.0
		return
	if doors == Doors.OPEN:
		doors = Doors.CLOSED
		door_fraction = 0.0
		next_station += 1
		var home := to_depot and leg == LineMap.Leg.NORTH and next_station == stops.size() - 1
		if next_station >= stops.size() or home:
			var next := map.next_leg(leg, home)
			_enter(next, map.start_m(next))
		return
	var stop: float = stops[next_station].stop_m if next_station < stops.size() else times.end_m[leg]
	if absf(position_m - stop) < 0.1 and speed == 0.0:
		legs_done += 1
		if LoopTimes._is_tail(leg):
			var next := map.next_leg(leg)
			wait = _pause() + 15.0
			_enter(next, map.other_end(leg, next, position_m))
			return
		if leg == LineMap.Leg.DEPOT_IN:
			gone = true
			return
		if leg == LineMap.Leg.CROSS_NORTH:
			laps += 1
		if next_station == stops.size() - 1 and leg != LineMap.Leg.SOUTH and leg != LineMap.Leg.NORTH:
			var next := map.next_leg(leg)
			_enter(next, map.start_m(next))
		doors = Doors.OPEN
		door_fraction = 1.0
		wait = _pause()
		return
	if manner == Manner.PARKED and speed == 0.0 and rng.randf() < 0.0005:
		wait = rng.randf_range(120.0, 900.0)
	body.move(dt, minf(stop, red - 10.0), times.limits[leg])
	position_m = body.front_m
	speed = body.speed
	accel = body.accel
