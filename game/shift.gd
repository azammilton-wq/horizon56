class_name Shift
extends RefCounted
## A shift on the loop: which part of it the train is on, the laps and their
## marks, and the one thing the driver has to do next.
##
## A lap is a run to Agargaon and a run back to Uttara North, with the turnback
## between them. It is done when the doors open at the end of the second run.
## The turnback after it belongs to the next lap. A shift that starts northbound
## has its laps the other way round, from Agargaon to Agargaon.
##
## The way into Diabari depot leaves the line behind Uttara Center, so a lap that
## ends in the depot has its last stop there and not at Uttara North.
##
## Pure logic, no nodes. Main moves the train from one route to the next.

const Leg := LineMap.Leg

var map: LineMap
var setup: TripSetup
var leg: int = Leg.SOUTH
## Seconds since the start of the shift.
var time := 0.0
## The runs of the lap being driven.
var runs: Array[TripScore] = []
## The finished laps: number, points, stars, verdict, seconds, stops, missed, full.
var laps: Array[Dictionary] = []
## The rows of the last finished lap, for its sheet, and its joined score.
var last_lap: TripScore
## After this run to Uttara North the train goes into the depot.
var to_depot := false

## The last run ended at Uttara Center, where the way to the depot begins.
var _on_depot_way := false
var _lap_started := 0.0
## Points lost on a turnback, taken off the next run.
var _owed := 0.0


func _init(line: LineMap, trip: TripSetup) -> void:
	map = line
	setup = trip
	to_depot = trip.depot_end
	leg = Leg.NORTH if trip.northbound else Leg.SOUTH


## The run being driven, null on a turnback.
func score() -> TripScore:
	return runs[-1] if is_run() and not runs.is_empty() else null


## True on the way between the stations, false on the short legs.
func is_run() -> bool:
	return is_run_leg(leg)


static func is_run_leg(which: int) -> bool:
	return which == Leg.SOUTH or which == Leg.NORTH


static func is_tail(which: int) -> bool:
	return which == Leg.TAIL_SOUTH or which == Leg.TAIL_NORTH


func number() -> int:
	return laps.size() + 1


func clock() -> int:
	return setup.start_clock() + floori(time)


## A new run begins with the train at its first station.
func begin_run(mode: int, from: int) -> TripScore:
	var run := TripScore.new(map.route(leg), mode, from, _last_stop())
	run.is_single = false
	run.start_clock = clock()
	run.penalise(_owed)
	_owed = 0.0
	runs.append(run)
	return run


## The stop of this run where the shift or the run ends. A level may end on the way.
func _last_stop() -> int:
	if to_depot and leg == Leg.NORTH:
		return _depot_stop()
	if setup.end_station >= 0 and leg == _closing_leg():
		return map.route(leg).stations.size() - 1 - setup.end_station if leg == Leg.NORTH else setup.end_station
	return -1


## Uttara Center, counted along the northbound way.
func _depot_stop() -> int:
	return map.route(Leg.NORTH).stations.size() - 2


## From Uttara South until the doors close at Uttara Center, where the way to the
## depot begins, the driver may take it.
func can_go_to_depot(sim: TrainSim) -> bool:
	return leg == Leg.NORTH and not to_depot and setup.level < 0 and sim.doors != TrainSim.Doors.CLOSING \
			and sim.next_station == _depot_stop() and runs[-1].first < _depot_stop()


## The run that was to go on to Uttara North ends here.
func take_to_depot() -> void:
	to_depot = true
	runs[-1].last = _depot_stop()
	runs[-1].planned = _depot_stop() - runs[-1].first


func _closing_leg() -> int:
	if to_depot and leg == Leg.NORTH:
		return Leg.NORTH
	return Leg.SOUTH if setup.northbound else Leg.NORTH


func penalise(points: float) -> void:
	if score() != null:
		score().penalise(points)
	else:
		_owed += points


## The run that is ending also ends the lap.
func ends_lap() -> bool:
	return leg == _closing_leg()


## Closes the lap and returns its entry.
func close_lap() -> Dictionary:
	last_lap = TripScore.joined(runs)
	last_lap.penalise(_owed)
	_owed = 0.0
	var both: int = (map.route(Leg.SOUTH).stations.size() - 1) * 2
	var missed := 0
	for row in last_lap.rows:
		missed += int(row.missed)
	var entry := {
		"number": number(),
		"points": last_lap.trip_points(),
		"stars": last_lap.trip_stars(),
		"verdict": last_lap.verdict(),
		"seconds": time - _lap_started,
		"stops": last_lap.rows.size(),
		"missed": missed,
		"full": last_lap.planned >= both - int(to_depot),
	}
	laps.append(entry)
	_on_depot_way = to_depot and leg == Leg.NORTH and runs[-1].last == _depot_stop()
	runs.clear()
	_lap_started = time
	return entry


## The lap that is still being driven, for the sheet at the end. Empty when no
## station of it was reached.
func open_lap() -> Dictionary:
	if runs.is_empty():
		return {}
	var so_far := TripScore.joined(runs)
	if so_far.rows.is_empty():
		return {}
	so_far.planned = so_far.rows.size()
	return {"number": number(), "points": so_far.trip_points(), "stops": so_far.rows.size(), "rows": so_far.rows}


func best_lap() -> float:
	var best := -1.0
	for lap in laps:
		if lap.full:
			best = maxf(best, lap.points)
	return best


## The next leg after this one.
func next() -> int:
	return map.next_leg(leg, _on_depot_way)


func goes_to_depot() -> bool:
	return _on_depot_way


## The end of the line this leg is at or going to, by its name.
func _end_name() -> String:
	var line := map.route(Leg.SOUTH).stations
	if leg == Leg.DEPOT_IN:
		return line[1].name_en
	return line[-1].name_en if leg in [Leg.SOUTH, Leg.TAIL_SOUTH, Leg.CROSS_SOUTH] else line[0].name_en


## The one thing to do now, in plain words. Empty while there is nothing to say.
## `red` is the reason of a red signal ahead, and `cab_step` what the cab of a
## realistic trip still needs. `turning` is true while the driver walks.
func duty(sim: TrainSim, red := "", cab_step := "", turning := false) -> String:
	var easy := sim.mode == TrainSim.Mode.EASY
	var go := "Hold GO" if easy else "Move the lever to power"
	if turning:
		return "Walking to the other cab"
	if sim.doors == TrainSim.Doors.OPENING:
		return ""
	if sim.doors == TrainSim.Doors.OPEN:
		if sim.can_close_doors():
			return "Close the doors"
		if is_tail(leg) or leg == Leg.DEPOT_IN:
			return "%s. This train ends here. Everyone gets off" % _end_name()
		return "Passengers get on. Wait for the lamp over CLOSE"
	if sim.doors == TrainSim.Doors.CLOSING:
		return "The doors are closing"
	if is_tail(leg) and sim.at_mark():
		return cab_step if cab_step != "" else "Press CHANGE ENDS"
	if cab_step != "":
		return cab_step
	if red != "":
		return "Red signal. %s. Wait for green" % red
	if sim.can_open_doors():
		return "Open the doors"
	if sim.speed > 1.5:
		match leg:
			Leg.TAIL_SOUTH, Leg.TAIL_NORTH:
				return "Drive to the turnback mark, then stop"
			Leg.CROSS_SOUTH, Leg.CROSS_NORTH:
				return "Drive to the platform of %s, then stop" % _end_name()
			Leg.DEPOT_IN:
				return "Drive into Diabari depot and stop at the mark"
		return ""
	match leg:
		Leg.TAIL_SOUTH, Leg.TAIL_NORTH:
			return "%s. Drive to the turnback mark" % go
		Leg.CROSS_SOUTH, Leg.CROSS_NORTH:
			return "%s. Drive to the platform" % go
		Leg.DEPOT_IN:
			return "%s. Drive into the depot" % go
	return "%s. Next stop %s" % [go, map.route(leg).stations[clampi(sim.next_station, 0, map.route(leg).stations.size() - 1)].name_en]
