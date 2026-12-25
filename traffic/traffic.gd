class_name Traffic
extends Node3D
## The other trains on the line: when they come, how they drive, what the signals show.
##
## main calls step() after TrainSim.step(), then reads aspects(), player_authority_m() and
## open_platforms(). Trains move in fixed ticks, so the same seed gives the same day. The
## pictures move smoothly in between (see TrafficView).
##
## The plan: trains go round the loop. The departures from Uttara North southbound keep the
## headway: when no train will be there in time, one comes out of the depot, and one that
## comes too soon goes home. A few come out just because, some of them just ahead of the
## player.

const TICK := 0.25
const MOST_TICKS := 40
const PLAYER := TrafficTrain.PLAYER
const HEADWAY := 7.4 * 60.0
const HEADWAY_RUSH := 4.7 * 60.0
## Spread of the wanted headway, as shares of it.
const SPREAD := Vector2(0.9, 1.12)
const DWELL := Vector2(17.0, 26.0)
const DWELL_RUSH := Vector2(22.0, 31.0)
const TURN_DWELL := 28.0
const CHANGE_TIME := Vector2(28.0, 42.0)
const DOOR_TIME := 2.5
## A door held open by a late passenger.
const HOLD_CHANCE := 0.09
const HOLD_TIME := Vector2(15.0, 45.0)
## Chance of a train from the depot just ahead of the player, per lap and at the start.
const EXTRA_CHANCE := 0.3
const START_CHANCE := 0.6
const START_GAP := Vector2(45.0, 85.0)
## The train that starts just ahead of the player is a full one, so the player may catch it up.
const BUSY_HOLD := 0.35
const BUSY_PACE := 0.88
## Chance that a train goes home although it could stay.
const HOME_CHANCE := 0.1
const MAKE_ROOM_CHANCE := 0.85
## A train closer than this share of the headway behind another goes home.
const TOO_CLOSE := 0.66
const SLACK := 1.07
const ASK_REACH := 420.0
## A player kept waiting this long makes the train ahead hurry.
const PATIENCE := 12.0
const NAMES_AT := 30.0

var map: LineMap
var lock: Interlocking
var times: LoopTimes
var player := TrafficTrain.new()
var trains: Array[TrafficTrain] = []

var _views: TrafficView
var _rng := RandomNumberGenerator.new()
var _on := true
var _start_h := 8.0
var _clock := 0.0
var _left := 0.0
var _placed := false
var _ticks := 0
var _next_id := 1
var _due := 0.0
# For the platform displays: see next_trains().
var _known_at := -1.0
var _known: Array[TrafficTrain] = []
var _known_times: PackedFloat64Array = []
var _from_depot := INF
var _last_out := -1e9
var _last_north := -1e9
var _extra_wanted := false
var _extra_rolled := false
var _home_stop := -1
var _sim: TrainSim
var _player_doors := 0.0
var _all: Array = []
var _hurry: Array[int] = []  # trains that keep the player waiting


# --- Set-up ---

func setup(line: LineMap, seed: int, trip: TripSetup) -> void:
	map = line
	times = LoopTimes.new(line)
	_rng.seed = seed
	_find_home_stop()
	start(trip.hour if trip != null else 8.0)


## A new day: the trains are put on the line at the first step, when the player's place is known.
func start(clock_h: float) -> void:
	_start_h = clock_h
	_clock = 0.0
	_left = 0.0
	_ticks = 0
	_known_at = -1.0
	_placed = false
	_sim = null
	trains.clear()
	player.jump(LineMap.Leg.SOUTH, map.start_m(LineMap.Leg.SOUTH))
	player.held = 0.0
	lock = Interlocking.new(map)
	_last_out = -1e9
	_last_north = -1e9
	_extra_rolled = false
	_extra_wanted = false


func set_active(on: bool) -> void:
	_on = on
	visible = on
	if not on and _views != null:
		_views.hide_all()


func set_level(quality: int) -> void:
	if _views == null:
		_views = TrafficView.new()
		_views.name = "Views"
		add_child(_views)
	_views.set_level(quality)


# --- Every frame ---

func step(delta: float, player_leg: int, player_sim: TrainSim) -> void:
	if not _on or map == null:
		return
	if player_sim != _sim or player_leg != player.leg:
		_sim = player_sim
		player.block_leg = -1
		player.held = 0.0
	_read_player(player_leg, player_sim)
	if not _placed:
		_placed = true
		_place_trains()
		_update_lock()
	_left += minf(delta, TICK * MOST_TICKS)
	while _left >= TICK:
		_left -= TICK
		_tick()
	if _views != null:
		_views.update_from(self, _left / TICK, delta)


## Signal id to Track.Aspect. Empty when traffic is off.
func aspects() -> Dictionary:
	return lock.aspects() if _on and _placed else {}


## Chainage on the player's leg of the first red signal ahead, INF when there is none.
func player_authority_m() -> float:
	return lock.authority_m(player.leg, player.front_m) if _on and _placed else INF


## Why the signal ahead of the player is red, in plain words. Empty when it is not.
func reason_for_red() -> String:
	if player_authority_m() == INF:
		return ""
	var by := _train(lock.blocker(player.leg, player.front_m))
	if by == null:
		return "Waiting for the points"
	match by.leg:
		LineMap.Leg.DEPOT_OUT:
			return "Train leaving the depot"
		LineMap.Leg.DEPOT_IN:
			return "Train going into the depot"
		LineMap.Leg.TAIL_SOUTH, LineMap.Leg.CROSS_SOUTH:
			return "Train turning back at " + _name_of(LineMap.Leg.NORTH, 0)
		LineMap.Leg.TAIL_NORTH, LineMap.Leg.CROSS_NORTH:
			return "Train turning back at " + _name_of(LineMap.Leg.SOUTH, 0)
	var stops := map.route(by.leg).stations
	for i in stops.size():
		var stop: float = stops[i].stop_m
		if by.front_m > stop - TrafficTrain.LENGTH and by.front_m < stop + TrafficTrain.LENGTH:
			return "Train ahead at " + _name_of(by.leg, i)
		if by.front_m < stop:
			return "Train ahead near " + _name_of(by.leg, i)
	return "Train ahead"


## Platforms with a train whose doors are not shut, the player's among them.
func open_platforms() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not _on:
		return out
	for train in trains:
		if train.door_fraction > 0.0 or train._from_doors > 0.0:
			_add_platform(out, train, train.doors_between(_left / TICK))
	if _sim != null and _sim.door_fraction > 0.0:
		_add_platform(out, player, _sim.door_fraction)
	return out


## Whole minutes until the next train stops at this station, 0 when it is there or due.
func minutes_to_next(station: int, northbound: bool) -> int:
	return next_trains(station, northbound)[0]


## Whole minutes to the next train at this station and to the one after it, 0 for a train
## that is standing there or due. For the platform displays, about once a second.
func next_trains(station: int, northbound: bool) -> PackedInt32Array:
	var leg := LineMap.Leg.NORTH if northbound else LineMap.Leg.SOUTH
	var stops := map.route(leg).stations
	if station < 0 or station >= stops.size():
		return PackedInt32Array([0, 0])
	if _known_at != _clock:
		_know_times()
	var stop: float = stops[stops.size() - 1 - station if northbound else station].stop_m
	var here := times.at(leg, stop, LoopTimes.DWELL)
	var first := INF
	var second := INF
	if _from_depot < INF:
		first = _from_depot + here
	for i in _known.size():
		var train := _known[i]
		if train.to_depot and not (northbound and train.leg == LineMap.Leg.NORTH and stops[_home_stop].stop_m >= stop):
			continue
		var away := here - _known_times[i]
		if train.leg == leg and train.next_stop < stops.size() and absf(train.front_m - stop) < 2.0:
			away = 0.0
		elif away < 0.0:
			away += times.loop
		if away < first:
			second = first
			first = away
		elif away < second:
			second = away
	if first == INF:
		first = times.loop
	# With one train on the line the same one comes again after a whole loop.
	second = minf(second, first + times.loop)
	return PackedInt32Array([int(first / 60.0 + 0.5), int(second / 60.0 + 0.5)])


## The place of every train in the timetable, worked out once for all the displays.
func _know_times() -> void:
	_known_at = _clock
	_known.clear()
	_known_times.clear()
	# The next train out of the depot, if the trains on the line leave a gap for one.
	_from_depot = maxf(_due - _clock, times.out_time)
	var latest := _due + 0.35 * headway()
	if trains.size() >= _most_trains():
		_from_depot = INF
	for train: TrafficTrain in _all:
		if train.leg == LineMap.Leg.DEPOT_IN or (train == player and (_sim == null or _sim.trip_finished)):
			continue
		_known.append(train)
		_known_times.append(_time_of(train))
		if train.leg == LineMap.Leg.DEPOT_OUT or (not train.to_depot and _back_at(train) < latest):
			_from_depot = INF


## Where the other trains are, for small marks on the line diagram: leg, m and northbound.
func marks() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _on:
		for train in trains:
			out.append({"leg": train.leg, "m": train.between(_left / TICK),
					"northbound": map.is_northbound(train.leg)})
	return out


func is_rush() -> bool:
	var h := hour()
	return (h >= 8.0 and h <= 10.0) or (h >= 16.5 and h <= 19.1)


func hour() -> float:
	return fposmod(_start_h + _clock / 3600.0, 24.0)


func headway() -> float:
	return HEADWAY_RUSH if is_rush() else HEADWAY


# --- The tick ---

func _tick() -> void:
	_clock += TICK
	_ticks += 1
	_track_player()
	for i in range(trains.size() - 1, -1, -1):
		var train := trains[i]
		train.begin_tick()
		_drive(train)
		if train.leg == LineMap.Leg.DEPOT_IN and train.speed == 0.0 and train.front_m >= times.end_m[train.leg] - 0.5:
			trains.remove_at(i)
			lock.cancel(train.id)
	if _ticks % 4 == 0:
		_dispatch()
	_update_lock()


func _update_lock() -> void:
	_all.clear()
	if _sim != null:
		_all.append(player)
	_all.append_array(trains)
	lock.update(_all)


func _read_player(leg: int, sim: TrainSim) -> void:
	player.leg = leg
	player.front_m = sim.position_m
	player.speed = sim.speed
	player.next_stop = sim.next_station
	player.may_leave = sim.doors == TrainSim.Doors.CLOSED


func _track_player() -> void:
	if _sim == null:
		return
	if player.leg == LineMap.Leg.SOUTH and player.front_m > map.start_m(player.leg) + 8.0 \
			and player.front_m < map.start_m(player.leg) + 60.0 and _clock - _last_out > 60.0:
		_left_first_station()
	if not player.may_leave or _sim.trip_finished:
		player.held = 0.0
		return
	lock.ask_ahead(player, ASK_REACH)
	var red := player_authority_m()
	player.held = player.held + TICK if player.speed < 0.1 and red - player.front_m < 40.0 else 0.0
	_hurry.clear()
	if player.held > PATIENCE:
		lock.put_first(PLAYER)
		# The train in the way, and what that one waits for in its turn.
		var by := _train(lock.blocker(player.leg, player.front_m))
		while by != null and not _hurry.has(by.id) and _hurry.size() < 4:
			_hurry.append(by.id)
			by = _train(lock.blocker(by.leg, by.front_m))


func _drive(train: TrafficTrain) -> void:
	match train.state:
		TrafficTrain.State.RUNNING:
			_run(train)
		TrafficTrain.State.OPENING:
			train.door_fraction = minf(train.door_fraction + TICK / DOOR_TIME, 1.0)
			if train.door_fraction >= 1.0:
				train.state = TrafficTrain.State.DWELL
		TrafficTrain.State.DWELL:
			train.wait -= TICK
			if _hurry.has(train.id):
				train.wait = minf(train.wait, 4.0)
			if train.wait <= 0.0:
				_try_to_leave(train)
		TrafficTrain.State.CLOSING:
			train.door_fraction = maxf(train.door_fraction - TICK / DOOR_TIME, 0.0)
			if train.door_fraction <= 0.0:
				train.state = TrafficTrain.State.RUNNING
				train.may_leave = true
				train.next_stop += 1
				if train.leg == LineMap.Leg.SOUTH and train.next_stop == 1:
					_left_first_station()
				_next_leg_in_platform(train)
		TrafficTrain.State.CHANGING:
			train.wait -= TICK
			if _hurry.has(train.id):
				train.wait = minf(train.wait, 12.0)
			if train.wait <= 0.0:
				var next := map.next_leg(train.leg)
				train.jump(next, map.other_end(train.leg, next, train.front_m))
				train.next_stop = 0
				train.state = TrafficTrain.State.RUNNING


func _run(train: TrafficTrain) -> void:
	var stops := map.route(train.leg).stations
	var stop: float = times.end_m[train.leg]
	if train.next_stop < stops.size():
		stop = stops[train.next_stop].stop_m
	if train.speed == 0.0 and absf(stop - train.front_m) < 0.05:
		_arrived(train)
		return
	lock.ask_ahead(train, ASK_REACH)
	var red := lock.authority_m_for(train)
	if red < stop:
		stop = red - TrafficTrain.SIGNAL_GAP
	train.move(TICK, stop, times.limits[train.leg])


func _arrived(train: TrafficTrain) -> void:
	if LoopTimes._is_tail(train.leg):
		train.state = TrafficTrain.State.CHANGING
		train.wait = _rng.randf_range(CHANGE_TIME.x, CHANGE_TIME.y)
		return
	if train.leg == LineMap.Leg.DEPOT_IN:
		return
	if train.next_stop >= map.route(train.leg).stations.size() - 1 and train.leg != LineMap.Leg.SOUTH \
			and train.leg != LineMap.Leg.NORTH:
		# Over the points or out of the depot, and now in the platform of the next leg.
		var next := map.next_leg(train.leg)
		train.jump(next, map.start_m(next))
		train.next_stop = 0
	train.state = TrafficTrain.State.OPENING
	train.may_leave = false
	var span := DWELL_RUSH if is_rush() else DWELL
	train.wait = _rng.randf_range(span.x, span.y)
	if _rng.randf() < train.hold_chance:
		train.wait += _rng.randf_range(HOLD_TIME.x, HOLD_TIME.y)
	var last := train.next_stop == map.route(train.leg).stations.size() - 1
	if last:
		train.hold_chance = HOLD_CHANCE
		train.wait = maxf(train.wait, TURN_DWELL)
	if train.next_stop == 0:
		train.wait = maxf(train.wait, _spacing_wait(train))
	if train.leg == LineMap.Leg.NORTH and train.next_stop == _home_stop:
		train.to_depot = _should_go_home(train)


## The doors close when the time is over and the signal would let the train go.
func _try_to_leave(train: TrafficTrain) -> void:
	var leg := train.leg
	var m := train.front_m
	var stops := map.route(leg).stations
	var swaps := train.next_stop == stops.size() - 1 or (train.to_depot and train.next_stop == _home_stop)
	if swaps:
		# The signal belongs to the next leg, which starts at this very place.
		var next := map.next_leg(leg, train.to_depot)
		var m_next := map.start_m(next)
		train.jump(next, m_next)
		train.block_leg = -1
		lock.ask_ahead(train, NAMES_AT)
		var red := lock.authority_m_for(train)
		train.jump(leg, m)
		if red - m_next < NAMES_AT:
			return
	else:
		var red := lock.authority_m(leg, m)
		if red - m < NAMES_AT:
			return
	train.state = TrafficTrain.State.CLOSING


func _next_leg_in_platform(train: TrafficTrain) -> void:
	var stops := map.route(train.leg).stations
	var home := train.to_depot and train.leg == LineMap.Leg.NORTH and train.next_stop == _home_stop + 1
	if train.next_stop < stops.size() and not home:
		return
	var next := map.next_leg(train.leg, train.to_depot)
	train.jump(next, map.start_m(next))
	train.next_stop = 0


# --- Dispatcher ---

func _left_first_station() -> void:
	_last_out = _clock
	_due = _clock + headway() * _rng.randf_range(SPREAD.x, SPREAD.y)


func _dispatch() -> void:
	_roll_extra()
	for train in trains:
		if train.leg == LineMap.Leg.DEPOT_OUT:
			return
	var out := LineMap.Leg.DEPOT_OUT
	if trains.size() >= _most_trains() or not lock.is_free(out, map.start_m(out), 0):
		return
	if not _extra_wanted:
		if _clock < _due - times.out_time:
			return
		var latest := _due + 0.35 * headway()
		for train: TrafficTrain in _all:
			if train.leg != LineMap.Leg.DEPOT_IN and not train.to_depot and _back_at(train) < latest \
					and not (train == player and _sim.trip_finished):
				return
	_extra_wanted = false
	var train := _new_train()
	train.jump(out, map.start_m(out))
	trains.append(train)


## Now and then a train leaves the depot so that it reaches the points just ahead of the player.
func _roll_extra() -> void:
	if player.leg != LineMap.Leg.NORTH or _sim == null:
		if player.leg == LineMap.Leg.SOUTH or player.leg == LineMap.Leg.DEPOT_OUT:
			_extra_rolled = false
		return
	var left := times.loop - _time_of(player)
	if not _extra_rolled and left < times.out_time + 110.0:
		_extra_rolled = true
		_extra_wanted = _rng.randf() < EXTRA_CHANCE


func _most_trains() -> int:
	return ceili(times.loop / headway()) + 2


func _new_train() -> TrafficTrain:
	var train := TrafficTrain.new()
	train.id = _next_id
	_next_id += 1
	train.pace = _rng.randf_range(0.93, 1.0)
	train.hold_chance = HOLD_CHANCE
	return train


## Seconds since the departure from Uttara North, by the plain timetable.
func _time_of(train: TrafficTrain) -> float:
	if train.leg == LineMap.Leg.SOUTH and train.next_stop == 0:
		return times.loop - clampf(train.wait, 0.0, LoopTimes.DWELL)
	return times.at(train.leg, train.front_m, train.wait if train.state == TrafficTrain.State.DWELL else 0.0)


## When a train will leave Uttara North again. Real trains need a little longer than the
## plain timetable: late passengers, drivers of every kind, red signals.
func _back_at(train: TrafficTrain) -> float:
	return _clock + (times.loop - _time_of(train)) * SLACK


## A train that comes too soon after the one before is not needed. Now and then one that
## has the player close behind makes room.
func _should_go_home(train: TrafficTrain) -> bool:
	if _sim != null and player.leg == LineMap.Leg.DEPOT_OUT:
		return false
	for other: TrafficTrain in _all:
		if other.leg == LineMap.Leg.DEPOT_IN or (other.to_depot and other != train):
			return false
	var mine := _back_at(train)
	var before := _last_out
	for other: TrafficTrain in _all:
		if other != train and _time_of(other) > _time_of(train):
			before = maxf(before, _back_at(other))
	if mine - before < TOO_CLOSE * headway():
		return true
	var behind := _back_at(player) - mine if _sim != null else INF
	return _rng.randf() < (MAKE_ROOM_CHANCE if behind > 0.0 and behind < 0.5 * headway() else HOME_CHANCE)


## At both ends a train waits a little when it is close behind the one before, but not
## with the player behind it.
func _spacing_wait(train: TrafficTrain) -> float:
	var south := train.leg == LineMap.Leg.SOUTH
	var before := _last_out if south else _last_north
	if not south:
		_last_north = _clock
	var behind := _time_of(train) - _time_of(player) if _sim != null else INF
	if behind < 0.0:
		behind += times.loop
	if behind < 260.0:
		return 0.0
	return clampf(before + 0.7 * headway() - _clock, 0.0, 90.0)


# --- The start of the day ---

func _place_trains() -> void:
	_update_lock()
	var h := headway()
	var here := _time_of(player)
	var gap := h * _rng.randf_range(0.45, 1.0)
	var close := _rng.randf() < START_CHANCE
	if close:
		gap = _rng.randf_range(START_GAP.x, START_GAP.y)
	var ahead := gap
	while ahead < times.loop - 0.5 * h:
		_place_one(here + ahead, close and ahead == gap)
		ahead += h * _rng.randf_range(SPREAD.x, SPREAD.y)
	# The next departures follow from the trains on the line.
	for train: TrafficTrain in _all:
		if train.leg == LineMap.Leg.SOUTH and train.next_stop > 0:
			_last_out = maxf(_last_out, _clock - _time_of(train))
	_due = maxf(_last_out + h, _clock)


## Puts a train that far round the loop, or a little further where the track is taken.
func _place_one(seconds: float, busy: bool) -> void:
	var train := _new_train()
	if busy:
		train.pace = BUSY_PACE
		train.hold_chance = BUSY_HOLD
	for k in 12:
		times.put(train, seconds + k * 10.0)
		# Not on the points: nobody has set them yet.
		if (train.leg == LineMap.Leg.SOUTH or train.leg == LineMap.Leg.NORTH) \
				and lock.is_free(train.leg, train.front_m, 2):
			if train.leg == LineMap.Leg.SOUTH and train.next_stop == 0 or train.state == TrafficTrain.State.DWELL:
				train.may_leave = false
			trains.append(train)
			_update_lock()
			return


# --- Helpers ---

func _train(id: int) -> TrafficTrain:
	for train in trains:
		if train.id == id:
			return train
	return null


func _name_of(leg: int, index: int) -> String:
	return map.route(leg).stations[index].name_en


func _add_platform(out: Array[Dictionary], train: TrafficTrain, fraction: float) -> void:
	var stops := map.route(train.leg).stations
	for i in stops.size():
		if map.station_id(train.leg, i) >= 0 and absf(float(stops[i].stop_m) - train.front_m) < 3.0:
			out.append({"station": map.station_id(train.leg, i), "northbound": map.is_northbound(train.leg),
					"fraction": fraction})
			return


## The northbound station that the way into the depot starts from.
func _find_home_stop() -> void:
	var leg := LineMap.Leg.DEPOT_IN
	var start := map.route(leg).transform_at(map.start_m(leg)).origin
	var north := map.route(LineMap.Leg.NORTH)
	var best := INF
	for i in north.stations.size():
		var away := north.transform_at(north.stations[i].stop_m).origin.distance_to(start)
		if away < best:
			best = away
			_home_stop = i
