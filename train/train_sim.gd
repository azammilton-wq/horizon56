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
## - Release: coast. The help slows the train gently (0.70 m/s2) to a creep of
##   9 km/h, reached 14 m before the marker. A coasting train is also kept
##   rolling, so it cannot die out on the line.
## - The final stop belongs to the player: braking about 4 m before the marker
##   stops the train at it.
## - Player does nothing: the help stops the train by itself about 1.4 m past the
##   marker. The doors still open there, but it scores less than a good stop.
## - Hold brake: full service braking at any time. On release the train rolls
##   on and the help takes over again. Held to a standstill, it stays stopped.
## - Holding go puts off the slowing down, so the player can brake later. At the
##   last point where 0.90 m/s2 is enough the help cuts the power and does the
##   same as above, creep and stop included, even with go held. So go can
##   never carry the train past a station.
## - Stopped short of the marker, go creeps forward and the same rules apply.
##   Stopped at or past the marker, go does nothing until the doors have been used.
## - Once the doors have closed, next_station moves on, the help aims at the
##   next station and go departs as normal.
## - A red signal ahead stops the train in the same way, about 10 m before it.
##
## Realistic mode has no help at all. The notch lever drives the train.
##
## Grip (1 on dry rail) limits what the wheels can pass to the rail. Asking for
## more power than that makes them slip and gives less; braking takes longer.
## The easy mode help plans its braking for the grip there is.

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
## Realistic mode: the front went past authority_m. The emergency brake is on.
signal passed_red()
## Stopped at a mark that is no station: a turnback or the depot.
signal mark_reached(index: int)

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
## A stop at a turnback or depot mark counts from this far before it.
const MARK_SHORT := 5.0
const DOOR_TIME := 2.5
const MIN_DWELL := 10.0

const OVERSPEED_WARN := 0.5 / 3.6
const OVERSPEED_TRIP := 5.0 / 3.6
const OVERSPEED_TIME := 3.0

## Share of full power and braking lost at once when the wheels spin.
const SLIP_LOSS := 0.12
const HELP_GENTLE := 0.70
const HELP_LATE := 0.90
const HELP_END_RATE := 0.25
const HELP_END_JERK := 0.4
const HELP_AT_MARKER := 0.3
const HELP_FINAL := 0.70
## Where the train stops when the player does nothing, past the marker.
const HELP_OVERRUN := 1.4
const CREEP_SPEED := 9.0 / 3.6
const CREEP_FROM := 14.0
const CREEP_BRAKE := 0.5
## The help stops the train this far before a red signal, and does not creep up to it
## from less than SIGNAL_NEAR further back.
const SIGNAL_STOP := 10.0
const SIGNAL_NEAR := 3.0
const LIMIT_GAIN := 0.8
const LIMIT_MARGIN := 0.1
const LIMIT_BRAKE := 0.6
const ROLL_SPEED := 3.0
const ROLL_RATE := 0.3
## Passengers feel a change of acceleration spread over about this time. It makes
## the lurch of a stop with the brakes still hard on countable, as in a real train.
const FEEL_TIME := 0.25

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
## False in the loop: opening the doors at the last station of the route does not end the
## trip, and they can be closed again. Then main puts the train on the next leg with
## change_route().
var ends_trip := true
## Reason for the emergency brake now applied, empty when it is released.
var emergency_reason := ""
var overspeed_active := false
## True while the easy mode help is slowing, creeping or stopping for a station.
var help_active := false
## True while the easy mode help holds the creep and waits for the player's brake.
var creeping := false
## Comfort since the doors last closed. Both already hold the final lurch when
## station_stopped is sent.
## Largest change of felt acceleration in m/s3. Normal driving gives about 1,
## a stop with full service braking held to the end about 3.9.
var peak_jerk_since_departure := 0.0
## Hardest braking in m/s2, as a positive number.
var harshest_brake := 0.0
var mode: Mode
## Set by main from WeatherSystem.grip.
var grip := 1.0
## Chainage of the first red signal ahead, INF when there is none. Set by main from
## Traffic.player_authority_m(). In easy mode the help stops the train before it, and go
## works again as soon as it is green. In realistic mode passing it brings the emergency brake.
var authority_m := INF
## True while the easy mode help brakes or waits for that signal.
var signal_help := false
## True while the wheels slip (under power) or slide (braking).
var slipping := false
## Seconds the doors stay open at least. Longer in the rush hour.
var min_dwell := MIN_DWELL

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
var _signal_rate := 0.0
var _dwell := MIN_DWELL
var _over_time := 0.0
var _ending := false
var _felt := 0.0
var _reopen_pause := -1.0


func _init(route: RouteData, sim_mode: Mode) -> void:
	_route = route
	mode = sim_mode
	position_m = route.stations[0].stop_m
	_read_limits()


## Puts the standing train on another route, for example after changing ends. Doors, mode,
## grip and the length of the stop stay as they are.
func change_route(route: RouteData, at_m: float, next: int) -> void:
	_route = route
	_read_limits()
	position_m = at_m
	next_station = next
	authority_m = INF
	speed = 0.0
	accel = 0.0
	trip_finished = false
	_ending = false
	_ahead = 0.0
	_effort = 0.0
	_over_time = 0.0
	_end_help()
	_reset_comfort()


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


## Something is in the way of the closing doors: they open again, and may be
## closed once more after `pause` seconds.
func reopen_doors(pause: float) -> void:
	if doors == Doors.CLOSING:
		_reopen_pause = pause
		_set_doors(Doors.OPENING)


# --- Questions ---

## Metres to the next stop marker, negative after passing it.
func distance_to_stop() -> float:
	if next_station >= _route.stations.size():
		return INF
	return float(_route.stations[next_station].stop_m) - position_m


## Some routes end at a turnback or in the depot. Such a stop has a mark but no platform:
## the doors stay shut, and the train may stand anywhere from the mark on.
func is_mark(index: int) -> bool:
	return index >= 0 and index < _route.stations.size() \
			and (_route.stations[index].has("turnback") or _route.stations[index].has("depot"))


## Standing at the mark, so that the driver can change ends or switch the train off.
func at_mark() -> bool:
	return speed == 0.0 and doors == Doors.CLOSED and is_mark(next_station) and distance_to_stop() <= MARK_SHORT


func can_open_doors() -> bool:
	return doors == Doors.CLOSED and not is_mark(next_station) and speed == 0.0 and not trip_finished \
			and absf(distance_to_stop()) <= tolerance()


func can_close_doors() -> bool:
	return doors == Doors.OPEN and _dwell >= min_dwell and not trip_finished


## Seconds until the doors may close.
func dwell_left() -> float:
	return maxf(0.0, min_dwell - _dwell) if doors == Doors.OPEN else 0.0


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

	var before := position_m
	_move(target, jerk)
	if mode == Mode.REALISTIC and before <= authority_m and position_m > authority_m:
		_apply_emergency("Red signal passed")
		passed_red.emit()
	_feel()
	_check_overspeed()
	_check_station()
	_check_emergency_release()


func _move(target: float, jerk: float) -> void:
	if speed == 0.0 and target <= 0.0:
		# Standing with the brake held.
		slipping = false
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
	var effort := _adhesion(_effort)
	accel = effort - drag if effort >= 0.0 else minf(effort, -drag)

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


## What reaches the rail of the effort asked for.
func _adhesion(effort: float) -> float:
	slipping = false
	if grip >= 1.0:
		return effort
	var most := (SERVICE_RATE + ROLLING if effort >= 0.0 else EMERGENCY_RATE if _emergency else SERVICE_RATE) * grip
	if absf(effort) <= most + 1e-6:
		return effort
	slipping = true
	# Spinning wheels pull worse. Sliding ones are caught by the brake control.
	return most * (1.0 - SLIP_LOSS) if effort > 0.0 else -most


func _feel() -> void:
	var jerk := (accel - _felt) / FEEL_TIME
	_felt += jerk * TICK
	peak_jerk_since_departure = maxf(peak_jerk_since_departure, absf(jerk))
	harshest_brake = maxf(harshest_brake, -accel)


func _reset_comfort() -> void:
	_felt = 0.0
	peak_jerk_since_departure = 0.0
	harshest_brake = 0.0


func _stop() -> void:
	speed = 0.0
	accel = 0.0
	_effort = 0.0
	_end_help()
	_feel()
	if is_mark(next_station):
		if distance_to_stop() <= MARK_SHORT:
			mark_reached.emit(next_station)
	elif not _ending and absf(distance_to_stop()) <= tolerance():
		station_stopped.emit(next_station, -distance_to_stop())


func _resistance(v: float) -> float:
	return ROLLING + ROLLING_SPEED * v + AIR * v * v


# --- Easy mode ---

func _easy_target() -> float:
	var distance := distance_to_stop()
	if speed == 0.0:
		_signal_target(distance)
		var at_marker := distance <= HELP_AT_MARKER and distance >= -TOLERANCE_EASY
		if _brake or not _go or at_marker or (distance <= HELP_AT_MARKER and is_mark(next_station)):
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
	return minf(target, _signal_target(distance))


## Braking for a red signal that comes before the next stop. INF when it asks for nothing.
func _signal_target(distance: float) -> float:
	var left := authority_m - SIGNAL_STOP - position_m
	signal_help = false
	if left > 1000.0 or distance < left + SIGNAL_NEAR:
		_signal_rate = 0.0
		return INF
	if speed == 0.0:
		_signal_rate = 0.0
		signal_help = left < SIGNAL_NEAR
		return 0.0 if signal_help else INF
	if _signal_rate > 0.0 and _slowing(speed, 0.0, _signal_rate).x < 0.5 * left - 1.0:
		_signal_rate = 0.0
	if _signal_rate == 0.0:
		var rate := (HELP_LATE if _go else HELP_GENTLE) * grip
		if _predicted(0.0, rate) >= left:
			_signal_rate = rate
	if _signal_rate == 0.0:
		return INF
	signal_help = true
	return _follow(0.0, _signal_rate, left)


## Effort that settles just under the limit and slows for lower limits ahead.
func _limit_target() -> float:
	var allowed := INF
	for limit in _limits:
		if limit.x <= position_m:
			allowed = limit.y
		else:
			var ahead := limit.x - position_m
			allowed = minf(allowed, sqrt(limit.y * limit.y + 2.0 * LIMIT_BRAKE * grip * ahead))
	return LIMIT_GAIN * (allowed - LIMIT_MARGIN - speed) + _resistance(speed)


func _end_help() -> void:
	_help_rate = 0.0
	help_active = false
	creeping = false


func _update_help(distance: float) -> void:
	if distance < -TOLERANCE_EASY:
		_end_help()
		return
	var to_creep := distance - CREEP_FROM
	if speed > CREEP_SPEED and to_creep > 0.0:
		creeping = false
		if _go and _help_rate == HELP_GENTLE * grip:
			_help_rate = 0.0
		# The player braked well below the needed speed: roll on for now.
		if _help_rate > 0.0 and _slowing(speed, CREEP_SPEED, _help_rate).x < 0.5 * to_creep:
			_help_rate = 0.0
		if _help_rate == 0.0:
			var rate := (HELP_LATE if _go else HELP_GENTLE) * grip
			if _predicted(CREEP_SPEED, rate) >= to_creep:
				_help_rate = rate
	else:
		_help_rate = 0.0
		creeping = to_creep <= 0.0 and _predicted(0.0, HELP_FINAL * grip) < distance + HELP_OVERRUN
	help_active = _help_rate > 0.0 or to_creep <= 0.0


func _help_target(distance: float) -> float:
	if _help_rate > 0.0:
		return _follow(CREEP_SPEED, _help_rate, distance - CREEP_FROM)
	if creeping:
		return maxf(LIMIT_GAIN * (CREEP_SPEED - speed) + _resistance(speed), -CREEP_BRAKE)
	return _follow(0.0, HELP_FINAL * grip, distance + HELP_OVERRUN)


## Braking that reaches end_speed after `left` metres.
func _follow(end_speed: float, rate: float, left: float) -> float:
	if left < 0.01:
		return -SERVICE_RATE
	var plan := _slowing(speed, end_speed, rate)
	var ratio := plan.x / left
	return -minf(plan.y * ratio * ratio, SERVICE_RATE)


## A plan to slow from v to end_speed: a steady rate that eases off at the end.
## Returns x: distance needed, y: braking rate now.
func _slowing(v: float, end_speed: float, rate: float) -> Vector2:
	var over := maxf(v - end_speed, 0.0)
	var ease_time := (rate - HELP_END_RATE) / HELP_END_JERK
	var ease_drop := HELP_END_RATE * ease_time + 0.5 * HELP_END_JERK * ease_time * ease_time
	var t := ease_time
	if over < ease_drop:
		t = (sqrt(HELP_END_RATE * HELP_END_RATE + 2.0 * HELP_END_JERK * over) - HELP_END_RATE) \
				/ HELP_END_JERK
	var distance := end_speed * t + 0.5 * HELP_END_RATE * t * t + HELP_END_JERK * t * t * t / 6.0
	if over < ease_drop:
		return Vector2(distance, HELP_END_RATE + HELP_END_JERK * t)
	var ease_speed := end_speed + ease_drop
	return Vector2(distance + (v * v - ease_speed * ease_speed) / (2.0 * rate), rate)


## Distance to reach end_speed from now, with the time to cut power and build up braking.
func _predicted(end_speed: float, rate: float) -> float:
	var v := speed
	var used := 0.0
	var brake := -minf(_effort, 0.0)
	if _effort > 0.0:
		var cut := _effort / POWER_CUT_JERK
		used = v * cut + POWER_CUT_JERK * cut * cut * cut / 3.0
		v += 0.5 * _effort * cut
	var wanted := _slowing(v, end_speed, rate).y
	if brake < wanted:
		var build := (wanted - brake) / JERK
		var slower := v - brake * build - 0.5 * JERK * build * build
		if slower > end_speed:
			used += v * build - 0.5 * brake * build * build - JERK * build * build * build / 6.0
			v = slower
	return used + _slowing(v, end_speed, rate).x


func _show_easy_notch(target: float) -> void:
	if target < -0.05:
		notch = -clampi(ceili(-target / SERVICE_RATE * 4.0 - 0.01), 1, 4)
	elif _brake:
		notch = -4
	elif _go and not help_active and not signal_help:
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
				_dwell = 0.0 if _reopen_pause < 0.0 else min_dwell - _reopen_pause
				_reopen_pause = -1.0
				_set_doors(Doors.OPEN)
				if ends_trip and next_station == _route.stations.size() - 1:
					_finish()
		Doors.OPEN:
			_dwell += TICK
		Doors.CLOSING:
			door_fraction = maxf(0.0, door_fraction - TICK / DOOR_TIME)
			if door_fraction <= 1e-6:
				door_fraction = 0.0
				if not is_mark(next_station):
					next_station += 1
				_reset_comfort()
				_set_doors(Doors.CLOSED)


func _set_doors(state: Doors) -> void:
	doors = state
	doors_changed.emit(state)


func _check_station() -> void:
	if is_mark(next_station):
		# No harm in going past, but a buffer stop stands behind it.
		var room := _route.total_length - END_GAP - position_m
		if not _emergency and speed > 0.0 and speed * (speed + 1.0) >= 2.0 * SERVICE_RATE * maxf(room, 0.0):
			_apply_emergency("End of the track")
		return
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
	_end_help()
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
