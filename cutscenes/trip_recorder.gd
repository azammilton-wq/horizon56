class_name TripRecorder
extends RefCounted
## The last half hour of the train's movement, ten times a second, in a ring of fixed size
## (under 300 KB), for the replay of the best stop.

const RATE := 10.0
const CAPACITY := 18000
const FIELDS := 4  # position, speed, acceleration, doors

var _data: PackedFloat32Array = []
var _count := 0  # samples written since the last reset
var _wait := 0.0
## The best stop so far: station, error in metres, and its sample number.
var best := {}
## The route the train was on, southbound or northbound.
var route: RouteData


func _init() -> void:
	_data.resize(CAPACITY * FIELDS)


func reset() -> void:
	_count = 0
	_wait = 0.0
	best = {}


func add(delta: float, sim: TrainSim) -> void:
	_wait -= delta
	while _wait <= 0.0:
		_wait += 1.0 / RATE
		var i := (_count % CAPACITY) * FIELDS
		_data[i] = sim.position_m
		_data[i + 1] = sim.speed
		_data[i + 2] = sim.accel
		_data[i + 3] = sim.door_fraction
		_count += 1


func stopped(station: int, error_m: float) -> void:
	# Sent again when the player creeps on at the same station: the last one counts.
	if best.is_empty() or best.station == station or absf(error_m) < absf(best.error_m):
		best = {"station": station, "error_m": error_m, "sample": _count}


## True when the best stop is still in the ring.
func has_best() -> bool:
	return not best.is_empty() and best.sample - (_count - CAPACITY) > 20.0 * RATE


## The values at `seconds` from the best stop: position, speed, acceleration.
func at(seconds: float) -> Vector3:
	var t := clampf(best.sample + seconds * RATE, maxf(_count - CAPACITY, 0.0), _count - 1.0)
	var a := (int(t) % CAPACITY) * FIELDS
	var b := (mini(int(t) + 1, _count - 1) % CAPACITY) * FIELDS
	var f := t - int(t)
	return Vector3(lerpf(_data[a], _data[b], f), lerpf(_data[a + 1], _data[b + 1], f), lerpf(_data[a + 2], _data[b + 2], f))


func byte_size() -> int:
	return _data.size() * 4
