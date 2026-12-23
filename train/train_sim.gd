class_name TrainSim
extends RefCounted
## Train physics, doors and station logic. Pure logic, no nodes.
##
## Time: step() runs fixed 1/120 s ticks, so results do not depend on the frame
## rate. The part of a tick left over is shown by moving position_m ahead at
## the current speed, so the picture stays smooth.
##
## Easy mode, how the buttons and the braking help work together:
## - Hold go: full power, eased off so the speed limit is never passed.
## - Release: coast. The help starts a gentle stop (0.70 m/s2) at the right
##   place, so a player who does nothing stops at the marker. A coasting train
##   is also kept rolling at 11 km/h, so it cannot die out on the line.
## - Hold brake: full service braking at any time. On release the train rolls
##   on and the help takes over again. Held to a standstill, it stays stopped.
## - Holding go puts off the gentle stop, so the player can brake later.
##   At the last point where 0.90 m/s2 still stops at the marker the help cuts
##   the power and stops the train, even with go held.
## - Stopped short of the marker, go creeps forward and the help stops again.
##   Stopped at the marker, go does nothing until the doors have been used.
## - Once the doors have closed, next_station moves on, the help aims at the
##   next station and go departs as normal.
##
## Realistic mode has no help at all. The notch lever drives the train.

enum Mode { EASY, REALISTIC }
enum Doors { CLOSED, OPENING, OPEN, CLOSING }

signal doors_changed(state: int)
## The train stands inside the door tolerance. error_m is position minus
## marker: positive is too far, negative is short. Sent again for the same
## index if the player creeps forward and stops again, so keep the last value.
signal station_stopped(index: int, error_m: float)
signal station_missed(index: int)
signal overspeed(active: bool)
signal emergency(reason: String)
signal trip_completed()

const TICK := 1.0 / 120.0
const MAX_DELTA := 0.25

const SERVICE_RATE := 3.5 / 3.6
const EMERGENCY_RATE := 4.5 / 3.6
## Full power is available up to this speed, then it falls as 1 / speed.
const BASE_SPEED := 50.0 / 3.6
const JERK := 1.0
const POWER_CUT_JERK := 2.0
const EMERGENCY_JERK := 2.5
const ROLLING := 0.015
const ROLLING_SPEED := 0.0003
const AIR := 0.00005

const TOLERANCE_EASY := 2.0
const TOLERANCE_REALISTIC := 0.5
const MISS_DISTANCE := 10.0
const END_GAP := 3.0
const DOOR_TIME := 2.5
const MIN_DWELL := 10.0

const OVERSPEED_WARN := 0.5 / 3.6
const OVERSPEED_TRIP := 5.0 / 3.6
const OVERSPEED_TIME := 3.0

const HELP_GENTLE := 0.70
const HELP_LATE := 0.90
const HELP_END_RATE := 0.25
const HELP_END_JERK := 0.4
const HELP_AT_MARKER := 0.3
const LIMIT_GAIN := 0.8
const LIMIT_MARGIN := 0.1
const LIMIT_BRAKE := 0.6
const ROLL_SPEED := 3.0
const ROLL_RATE := 0.3

var position_m: float
var speed := 0.0
var accel := 0.0
## In easy mode this shows what the train is doing: 4 for go, down to -4 for
## the strength of player or automatic braking.
var notch := 0
var doors: Doors = Doors.OPEN
## 0 closed to 1 fully open.
var door_fraction := 1.0
var next_station := 0
var trip_finished := false
## Reason for the emergency brake now applied, empty when it is released.
var emergency_reason := ""
var overspeed_active := false
## True while the easy mode help is braking for a station.
var help_active := false
var mode: Mode

var _route: RouteData
var _limits: Array[Vector2] = []  # x: start chainage, y: limit in m/s
var _time_left := 0.0
var _ahead := 0.0
var _effort := 0.0
var _emergency := false
var _lever := 0
var _go := false
var _brake := false
var _help_rate := 0.0
var _dwell := MIN_DWELL
var _over_time := 0.0
var _ending := false


func _init(route: RouteData, sim_mode: Mode) -> void:
	_route = route
	mode = sim_mode
	position_m = route.stations[0].stop_m
	_read_limits()


# --- Input ---

## Realistic mode. -5 is the emergency brake and works in both modes.
func set_notch(n: int) -> void:
	n = clampi(n, -5, 4)
	if trip_finished:
		return
	if n == -5:
		emergency_brake()
	elif mode == Mode.REALISTIC:
		_lever = n
		if not _emergency:
			notch = n


func set_go(pressed: bool) -> void:
	_go = pressed


func set_brake(pressed: bool) -> void:
	_brake = pressed


## Opens or closes the doors when that is allowed. Otherwise does nothing.
func press_doors() -> void:
	if can_open_doors():
		_set_doors(Doors.OPENING)
	elif can_close_doors():
		_set_doors(Doors.CLOSING)


func emergency_brake() -> void:
	if trip_finished:
		return
	_lever = -5
	_apply_emergency("Emergency brake used")


# --- Questions ---

## Metres to the next stop marker, negative after passing it.
func distance_to_stop() -> float:
	if next_station >= _route.stations.size():
		return INF
	return float(_route.stations[next_station].stop_m) - position_m


func can_open_doors() -> bool:
	return doors == Doors.CLOSED and speed == 0.0 and not trip_finished \
			and absf(distance_to_stop()) <= tolerance()


func can_close_doors() -> bool:
	return doors == Doors.OPEN and _dwell >= MIN_DWELL and not trip_finished


## Seconds until the doors may close.
func dwell_left() -> float:
	return maxf(0.0, MIN_DWELL - _dwell) if doors == Doors.OPEN else 0.0


func tolerance() -> float:
	return TOLERANCE_EASY if mode == Mode.EASY else TOLERANCE_REALISTIC


# --- Simulation ---

func step(delta: float) -> void:
	if delta <= 0.0:
		return
	var shown := position_m
	position_m -= _ahead
	_time_left += minf(delta, MAX_DELTA)
	while _time_left >= TICK - 1e-9:
		_time_left -= TICK
		_tick()
	_time_left = maxf(_time_left, 0.0)
	# The shown position never moves back, not even by a fraction of a tick.
	_ahead = maxf(speed * _time_left, shown - position_m)
	position_m += _ahead


func _tick() -> void:
	_tick_doors()

	var target := 0.0
	var jerk := JERK
	if _emergency:
		target = -EMERGENCY_RATE
		jerk = EMERGENCY_JERK
		if _ending:
			# Brake harder if needed, to stand clear of the end of the track.
			var left := maxf(_route.total_length - END_GAP - position_m, 0.1)
			target = minf(target, -speed * speed / (2.0 * left))
	elif doors != Doors.CLOSED or trip_finished:
		target = -SERVICE_RATE
	elif mode == Mode.EASY:
		target = _easy_target()
		_show_easy_notch(target)
	elif notch > 0:
		target = notch / 4.0 * (SERVICE_RATE + ROLLING)
	else:
		target = notch / 4.0 * SERVICE_RATE

	_move(target, jerk)
	_check_overspeed()
	_check_station()
	_check_emergency_release()


func _move(target: float, jerk: float) -> void:
	if speed == 0.0 and target <= 0.0:
		# Standing with the brake held.
		_effort = 0.0
		accel = 0.0
		return

	if _effort > 0.0 and target < _effort:
		_effort = move_toward(_effort, maxf(target, 0.0), maxf(jerk, POWER_CUT_JERK) * TICK)
	else:
		_effort = move_toward(_effort, target, jerk * TICK)
	if speed > BASE_SPEED:
		_effort = minf(_effort, (SERVICE_RATE + ROLLING) * BASE_SPEED / speed)

	# The brakes are controlled to give the asked rate, so resistance is part
	# of it. Under power, resistance is taken off.
	var drag := _resistance(speed)
	accel = _effort - drag if _effort >= 0.0 else minf(_effort, -drag)

	var new_speed := speed + accel * TICK
	if new_speed <= 0.0:
		if speed > 0.0:
			position_m += speed * speed / (2.0 * -accel)
			_stop()
		else:
			accel = 0.0
	else:
		position_m += (speed + new_speed) * 0.5 * TICK
		speed = new_speed
	if position_m >= _route.total_length:
		position_m = _route.total_length
		if speed > 0.0:
			_stop()


func _stop() -> void:
	speed = 0.0
	accel = 0.0
	_effort = 0.0
	_help_rate = 0.0
	help_active = false
	if not _ending and absf(distance_to_stop()) <= tolerance():
		station_stopped.emit(next_station, -distance_to_stop())


func _resistance(v: float) -> float:
	return ROLLING + ROLLING_SPEED * v + AIR * v * v


# --- Easy mode ---

func _easy_target() -> float:
	var distance := distance_to_stop()
	if speed == 0.0:
		var at_marker := distance <= HELP_AT_MARKER and distance >= -TOLERANCE_EASY
		if _brake or not _go or at_marker:
			return 0.0

	var target := 0.0
	if _brake:
		target = -SERVICE_RATE
	elif _go:
		target = SERVICE_RATE + ROLLING
	elif speed < ROLL_SPEED:
		target = minf(ROLL_RATE, LIMIT_GAIN * (ROLL_SPEED - speed) + _resistance(speed))

	target = minf(target, _limit_target())
	_update_help(distance)
	if help_active:
		target = minf(target, _help_target(distance))
	return target


## Effort that settles just under the limit and slows for lower limits ahead.
func _limit_target() -> float:
	var allowed := INF
	for limit in _limits:
		if limit.x <= position_m:
			allowed = limit.y
		else:
			var ahead := limit.x - position_m
			allowed = minf(allowed, sqrt(limit.y * limit.y + 2.0 * LIMIT_BRAKE * ahead))
	return LIMIT_GAIN * (allowed - LIMIT_MARGIN - speed) + _resistance(speed)


func _update_help(distance: float) -> void:
	if distance < -TOLERANCE_EASY:
		_help_rate = 0.0
	else:
		if _go and _help_rate == HELP_GENTLE:
			_help_rate = 0.0
		# The player braked well below the needed speed: roll on for now.
		if _help_rate > 0.0 and _help_stop(speed, _help_rate).x < 0.5 * distance:
			_help_rate = 0.0
		if _help_rate == 0.0:
			var rate := HELP_LATE if _go else HELP_GENTLE
			if _predicted_stop(rate) >= distance:
				_help_rate = rate
	help_active = _help_rate > 0.0


func _help_target(distance: float) -> float:
	if distance < 0.01:
		return -SERVICE_RATE
	var plan := _help_stop(speed, _help_rate)
	var ratio := plan.x / distance
	return -minf(plan.y * ratio * ratio, SERVICE_RATE)


## The planned stop brakes at a steady rate and eases off at the end.
## Returns x: distance needed from speed v, y: braking rate now.
func _help_stop(v: float, rate: float) -> Vector2:
	var ease_time := (rate - HELP_END_RATE) / HELP_END_JERK
	var ease_speed := HELP_END_RATE * ease_time + 0.5 * HELP_END_JERK * ease_time * ease_time
	var t := ease_time
	if v < ease_speed:
		t = (sqrt(HELP_END_RATE * HELP_END_RATE + 2.0 * HELP_END_JERK * v) - HELP_END_RATE) \
				/ HELP_END_JERK
	var distance := 0.5 * HELP_END_RATE * t * t + HELP_END_JERK * t * t * t / 6.0
	if v < ease_speed:
		return Vector2(distance, HELP_END_RATE + HELP_END_JERK * t)
	return Vector2(distance + (v * v - ease_speed * ease_speed) / (2.0 * rate), rate)


## Distance to stop from now, with the time to cut power and build up braking.
func _predicted_stop(rate: float) -> float:
	var v := speed
	var used := 0.0
	var brake := -minf(_effort, 0.0)
	if _effort > 0.0:
		var cut := _effort / POWER_CUT_JERK
		used = v * cut + POWER_CUT_JERK * cut * cut * cut / 3.0
		v += 0.5 * _effort * cut
	var wanted := _help_stop(v, rate).y
	if brake < wanted:
		var build := (wanted - brake) / JERK
		var end_speed := v - brake * build - 0.5 * JERK * build * build
		if end_speed > 0.0:
			used += v * build - 0.5 * brake * build * build - JERK * build * build * build / 6.0
			v = end_speed
	return used + _help_stop(v, rate).x


func _show_easy_notch(target: float) -> void:
	if target < -0.05:
		notch = -clampi(ceili(-target / SERVICE_RATE * 4.0 - 0.01), 1, 4)
	elif _brake:
		notch = -4
	elif _go and not help_active:
		notch = 4
	else:
		notch = 0


# --- Doors and stations ---

func _tick_doors() -> void:
	match doors:
		Doors.OPENING:
			door_fraction = minf(1.0, door_fraction + TICK / DOOR_TIME)
			if door_fraction >= 1.0 - 1e-6:
				door_fraction = 1.0
				_dwell = 0.0
				_set_doors(Doors.OPEN)
				if next_station == _route.stations.size() - 1:
					_finish()
		Doors.OPEN:
			_dwell += TICK
		Doors.CLOSING:
			door_fraction = maxf(0.0, door_fraction - TICK / DOOR_TIME)
			if door_fraction <= 1e-6:
				door_fraction = 0.0
				next_station += 1
				_set_doors(Doors.CLOSED)


func _set_doors(state: Doors) -> void:
	doors = state
	doors_changed.emit(state)


func _check_station() -> void:
	if _ending:
		if speed == 0.0 and not trip_finished:
			_finish()
		return
	if doors != Doors.CLOSED or distance_to_stop() >= -MISS_DISTANCE:
		return
	var missed := next_station
	if missed == _route.stations.size() - 1:
		# next_station stays on the last station, so it is always valid.
		_ending = true
		station_missed.emit(missed)
		_apply_emergency("Last station missed")
	else:
		next_station += 1
		station_missed.emit(missed)


func _finish() -> void:
	trip_finished = true
	notch = 0 if not _emergency else -5
	trip_completed.emit()


# --- Safety ---

func _apply_emergency(reason: String) -> void:
	if _emergency:
		return
	_emergency = true
	emergency_reason = reason
	notch = -5
	_help_rate = 0.0
	help_active = false
	emergency.emit(reason)


## Released at a standstill once the lever is at 0 or a brake notch. In easy
## mode, once go is released.
func _check_emergency_release() -> void:
	if not _emergency or speed > 0.0 or _ending:
		return
	var ready := not _go if mode == Mode.EASY else (_lever <= 0 and _lever >= -4)
	if ready:
		_emergency = false
		emergency_reason = ""
		notch = _lever if mode == Mode.REALISTIC else 0


func _check_overspeed() -> void:
	var over := speed - _limit_here()
	var active := over > OVERSPEED_WARN
	if active != overspeed_active:
		overspeed_active = active
		overspeed.emit(active)
	if over > OVERSPEED_TRIP and mode == Mode.REALISTIC and not _emergency:
		_over_time += TICK
		if _over_time >= OVERSPEED_TIME - 1e-6:
			_over_time = 0.0
			_apply_emergency("Overspeed")
	else:
		_over_time = 0.0


func _limit_here() -> float:
	var here := _limits[0].y
	for limit in _limits:
		if limit.x > position_m:
			break
		here = limit.y
	return here


func _read_limits() -> void:
	_limits = [Vector2(-INF, _route.speed_limit_at(0.0))]
	var at := 0.0
	while _limits.size() < 200:
		var change := _route.next_limit_change(at)
		if change.is_empty() or float(change.at_m) <= at:
			break
		at = change.at_m
		_limits.append(Vector2(at, change.limit))
