class_name LoopTimes
extends RefCounted
## How long one computer train takes round the whole line, second by second, when nothing
## is in its way. Used to spread trains at the start and to guess when one will come.
##
## Time 0 is the departure from Uttara North southbound.

const STEP := 1.0
const DWELL := 22.0
const CHANGE_TIME := 35.0
const RING: Array[int] = [LineMap.Leg.SOUTH, LineMap.Leg.TAIL_SOUTH, LineMap.Leg.CROSS_SOUTH,
		LineMap.Leg.NORTH, LineMap.Leg.TAIL_NORTH, LineMap.Leg.CROSS_NORTH]

## Seconds for the whole loop, and from the depot to the first departure.
var loop := 0.0
var out_time := 0.0
## For every leg: speed limits as x: from chainage, y: m/s, and the last place to stop.
var limits: Array[PackedVector2Array] = []
var end_m: PackedFloat64Array = []

var _map: LineMap
var _leg: PackedInt32Array = []
var _front: PackedFloat64Array = []
var _speed: PackedFloat64Array = []
var _next: PackedInt32Array = []
var _wait: PackedFloat64Array = []
var _from := {}  # leg to first and last second
var _out: PackedFloat64Array = []


func _init(map: LineMap) -> void:
	_map = map
	for leg in LineMap.Leg.size():
		limits.append(_read_limits(map.route(leg)))
		end_m.append(map.route(leg).stations[-1].stop_m)
	for leg in RING:
		_from[leg] = Vector2i(_leg.size(), 0)
		_run(leg, leg != LineMap.Leg.CROSS_SOUTH and leg != LineMap.Leg.CROSS_NORTH)
		_from[leg].y = _leg.size() - 1
	# The last stand at Uttara North southbound ends the loop.
	loop = _leg.size() * STEP
	_from[LineMap.Leg.DEPOT_OUT] = Vector2i(_leg.size(), 0)
	_run(LineMap.Leg.DEPOT_OUT, false)
	_from[LineMap.Leg.DEPOT_OUT].y = _leg.size() - 1
	out_time = _leg.size() * STEP - loop


## Seconds since the departure from Uttara North for a place on the line. On the way out
## of the depot it is the loop time less what is left.
func at(leg: int, m: float, wait := 0.0) -> float:
	if leg == LineMap.Leg.DEPOT_IN or not _from.has(leg):
		return 0.0
	var a: int = _from[leg].x
	var b: int = _from[leg].y
	while a < b:
		var middle := (a + b + 1) >> 1
		if _front[middle] <= m + 0.3:
			a = middle
		else:
			b = middle - 1
	var t := a * STEP - minf(wait, DWELL)
	return t - out_time if leg == LineMap.Leg.DEPOT_OUT else t


## The state of a train that left Uttara North `seconds` ago.
func put(train: TrafficTrain, seconds: float) -> void:
	var i := clampi(int(fposmod(seconds, loop) / STEP), 0, int(loop / STEP) - 1)
	train.jump(_leg[i], _front[i])
	train.speed = _speed[i]
	train.next_stop = _next[i]
	train.wait = _wait[i]
	train.state = TrafficTrain.State.DWELL if _wait[i] > 0.0 else TrafficTrain.State.RUNNING
	if train.state == TrafficTrain.State.DWELL and _is_tail(train.leg):
		train.state = TrafficTrain.State.CHANGING
	train.door_fraction = 1.0 if train.state == TrafficTrain.State.DWELL else 0.0


static func _is_tail(leg: int) -> bool:
	return leg == LineMap.Leg.TAIL_SOUTH or leg == LineMap.Leg.TAIL_NORTH


# --- Inside ---

func _run(leg: int, open := true) -> void:
	var train := TrafficTrain.new()
	train.jump(leg, _map.start_m(leg))
	var stops := _map.route(leg).stations
	# A leg that starts in a platform starts when the doors have closed, except northbound,
	# which starts with the stop that the way over the points led to.
	if leg == LineMap.Leg.NORTH:
		_stand(train, DWELL)
	if open and not stops.is_empty() and stops[0].stop_m <= train.front_m + 1.0:
		train.next_stop = 1
	var guard := 0
	while guard < 5000:
		guard += 1
		var stop: float = stops[train.next_stop].stop_m
		if train.front_m >= stop - 0.05:
			if _is_tail(leg):
				_stand(train, CHANGE_TIME)
				return
			if stop >= end_m[leg] - 1.0:
				if leg != LineMap.Leg.CROSS_SOUTH:
					_stand(train, DWELL)
				return
			_stand(train, DWELL)
			train.next_stop += 1
			continue
		train.move(STEP, stop, limits[leg])
		_note(train, 0.0)


func _stand(train: TrafficTrain, seconds: float) -> void:
	var left := seconds
	while left > 0.0:
		_note(train, left)
		left -= STEP


func _note(train: TrafficTrain, wait: float) -> void:
	_leg.append(train.leg)
	_front.append(train.front_m)
	_speed.append(train.speed)
	_next.append(train.next_stop)
	_wait.append(wait)


static func _read_limits(route: RouteData) -> PackedVector2Array:
	var out := PackedVector2Array([Vector2(-1e9, route.speed_limit_at(0.0))])
	var m := 0.0
	while out.size() < 200:
		var change := route.next_limit_change(m)
		if change.is_empty() or float(change.at_m) <= m:
			break
		m = change.at_m
		out.append(Vector2(m, change.limit))
	return out
