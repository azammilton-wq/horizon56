class_name TrafficTrain
extends RefCounted
## One train as the signalling sees it, and how a computer driven one moves. Pure logic.
##
## Traffic owns these. The player's train has one too (id PLAYER), filled from TrainSim.
## A computer train moves in steps of Traffic.TICK. between() gives the smooth place in
## between, for the picture.

const LENGTH := 118.8
const PLAYER := 0
const POWER := 0.90
const BASE_SPEED := 50.0 / 3.6
const BRAKE := 0.75
## Driving stays this much under the limit, in m/s.
const UNDER := 0.6
## Metres before a red signal where a computer train stops.
const SIGNAL_GAP := 10.0

enum State { RUNNING, OPENING, DWELL, CLOSING, CHANGING }

var id := 0
var leg := 0
var front_m := 0.0
var speed := 0.0
var accel := 0.0
var state: State = State.RUNNING
var door_fraction := 0.0
## Index of the next stop on the leg's route.
var next_stop := 0
## Seconds left of the present stop. The train leaves when it is over and the signal is clear.
var wait := 0.0
## Goes home at the next chance.
var to_depot := false
## Small differences between drivers: share of the limit and of full power used.
var pace := 1.0
## Chance of a door held open at a stop.
var hold_chance := 0.0
## False while the train has business at a platform, so that its signal stays red.
var may_leave := true
## Seconds stood at a red signal.
var held := 0.0


# Kept by Interlocking: the blocks under the train, as places in the leg's list.
var first_block := 0
var last_block := 0
var block_leg := -1

var _from_m := 0.0
var _from_speed := 0.0
var _from_doors := 0.0


func rear_m() -> float:
	return front_m - LENGTH


## Puts the train somewhere else without showing the way there.
func jump(new_leg: int, m: float) -> void:
	leg = new_leg
	front_m = m
	_from_m = m
	block_leg = -1


func begin_tick() -> void:
	_from_m = front_m
	_from_speed = speed
	_from_doors = door_fraction


## Moves for dt seconds without passing stop_m. `limits` holds x: from chainage, y: m/s.
func move(dt: float, stop_m: float, limits: PackedVector2Array) -> void:
	var v := speed
	var left := stop_m - front_m
	if v == 0.0 and left < 0.05:
		accel = 0.0
		return
	var here := limits[0].y
	var best := INF
	for limit in limits:
		if limit.x <= front_m:
			here = limit.y
		elif limit.x - front_m > 600.0:
			break
		else:
			best = minf(best, _safe(v, dt, limit.x - front_m, (limit.y - UNDER) * pace))
	best = minf(best, maxf((here - UNDER) * pace, v - BRAKE * dt))
	best = minf(best, v + POWER * pace * (1.0 if v < BASE_SPEED else BASE_SPEED / v) * dt)
	if stop_m < INF:
		best = minf(best, _safe(v, dt, maxf(left, 0.0), 0.0))
	# Harder than service braking only happens to a train that was given too little room.
	best = maxf(best, maxf(v - 1.25 * dt, 0.0))
	var step := (v + best) * 0.5 * dt
	if left < 1.0 and best < 0.5:
		# The last metre at a crawl, then dead on the mark.
		best = 0.3
		step = minf(maxf(step, 0.3 * dt), left)
		if left - step < 0.02:
			step = maxf(left, 0.0)
			best = 0.0
	accel = (best - v) / dt
	front_m += step
	speed = best


## Highest speed at the end of a step from which `end` can still be reached after `room` metres.
static func _safe(v: float, dt: float, room: float, end: float) -> float:
	var b := BRAKE * dt * 0.5
	return -b + sqrt(maxf(b * b + end * end + BRAKE * (2.0 * room - v * dt), 0.0))


## The front between the last tick (0) and this one (1), smooth in speed too.
func between(t: float) -> float:
	var d := front_m - _from_m
	if d <= 0.0:
		return front_m
	var u := 1.0 - t
	return _from_m + t * t * (3.0 - 2.0 * t) * d + t * u * Traffic.TICK * (u * _from_speed - t * speed)


func doors_between(t: float) -> float:
	return lerpf(_from_doors, door_fraction, t)
