class_name TripScore
extends RefCounted
## Timetable and marks for one trip.
##
## Each stop after the first station earns up to 100 points:
##
##   50  Accuracy. How far the train front stands from the stop mark.
##   25  Punctuality. Delay added since the last stop. A delay carried over from
##       an earlier stop is not counted twice, and being early costs nothing.
##   25  Smoothness. The strongest braking and the sharpest jerk on the way.
##       Using the emergency brake loses all 25.
##
## Each part gives full points inside a small limit, then falls in a straight
## line to nothing at a larger one (see EASY and REALISTIC below). In easy mode
## a train that stops by itself, 1.0 to 1.8 m past the mark, loses most of the
## accuracy points, so stopping it by hand always pays.
##
##   90 points 5 stars, 75 4 stars, 60 3 stars, 40 2 stars, less 1 star.
##   A missed station gets 0 points and 0 stars.
##
## Time lost to a red signal is not the driver's fault: it moves the rest of the
## timetable back.
##
## The trip gets the average of all its stops, with the same star limits. A trip
## with no stop made gets 0 stars. The best trip of each mode is saved.

## Clock time when the doors open at the first station, if the player chooses no
## other: a weekday morning peak.
const START_CLOCK := 8 * 3600 + 10 * 60
## Time planned from standing at the mark to moving off again.
const DWELL := 20.0
## Departures and arrivals in the timetable fall on whole 5 seconds.
const ROUND_TO := 5.0

const ACCURACY_POINTS := 50.0
const TIME_POINTS := 25.0
const SMOOTH_POINTS := 25.0
const STAR_LIMITS: Array[float] = [90.0, 75.0, 60.0, 40.0]

## x: full points up to here, y: none from here on.
## Jerk: ordinary driving and a stop with braking help reach 1.4 to 1.7. A brake
## held to a standstill gives 3.9 in easy mode, and B3 held to the end 2.9.
const EASY := {
	"error_m": Vector2(0.4, 2.0),
	"delay_s": Vector2(8.0, 60.0),
	"brake": Vector2(1.00, 1.30),
	"jerk": Vector2(1.75, 3.60),
}
const REALISTIC := {
	"error_m": Vector2(0.15, 0.6),
	"delay_s": Vector2(4.0, 30.0),
	"brake": Vector2(0.80, 1.10),
	"jerk": Vector2(1.75, 2.90),
}

# The driver the timetable is made for: keeps a little under the limit, brakes
# gently and needs a few seconds to creep up to the mark.
const PLAN_POWER := 0.93
const PLAN_BASE_SPEED := 50.0 / 3.6
const PLAN_BRAKE := 0.65
const PLAN_LIMIT := 0.97
const PLAN_SPARE := 4.0

const SAVE_PATH := "user://best.cfg"

var mode: int
## Clock time at the start of this trip, in seconds after midnight.
var start_clock := START_CLOCK
## Seconds since the trip began.
var time := 0.0
## One entry per station from the second on, in order, as they are reached:
## index, name, due, actual, clock (the start of the trip), late_s, late (enough to matter), error_m, missed,
## points, stars.
var rows: Array[Dictionary] = []
## The stations where the trip starts and ends.
var first := 0
var last := 0
## Points taken off the trip for what went wrong on the way.
var penalties := 0.0
## Seconds lost to red signals so far.
var held := 0.0
## The stops of a full result. More than one run counts together in a lap.
var planned := 0
## False for a run that is part of a lap, whose best is kept in the career file.
var is_single := true

var _route: RouteData
var _arrive: Array[float] = []
var _emergency_used := false
var _harshest := 0.0
var _jerk := 0.0


func _init(route: RouteData, trip_mode: int, from := 0, to := -1) -> void:
	_route = route
	mode = trip_mode
	var end := route.stations.size() - 1
	first = clampi(from, 0, end - 1)
	last = end if to < 0 else clampi(to, first + 1, end)
	planned = last - first
	# The timetable begins at the first station of the trip.
	_arrive.resize(end + 1)
	_arrive.fill(0.0)
	for i in range(first + 1, end + 1):
		var run := _run_time(float(route.stations[i - 1].stop_m), float(route.stations[i].stop_m))
		_arrive[i] = ceilf((_arrive[i - 1] + DWELL + run) / ROUND_TO) * ROUND_TO


## True for a trip over the whole line, the only kind whose best is kept.
func is_full() -> bool:
	return is_single and first == 0 and last == _route.stations.size() - 1


func penalise(points: float) -> void:
	penalties += maxf(points, 0.0)


# --- Timetable ---

## Seconds after the start at which the train should stand at a station.
func due(index: int) -> float:
	return _arrive[clampi(index, 0, _arrive.size() - 1)] + held


## Planned time for the doors to be shut and the train to move off.
func leave(index: int) -> float:
	return due(index) + DWELL


static func clock(seconds: float, from := START_CLOCK) -> String:
	var s := from + floori(seconds)
	return "%02d:%02d:%02d" % [s / 3600 % 24, s / 60 % 60, s % 60]


## Fastest run that obeys the planned driver's limits, worked out metre by metre.
func _run_time(from_m: float, to_m: float) -> float:
	var count := maxi(int(to_m - from_m), 2)
	var step := (to_m - from_m) / count
	var speeds := PackedFloat64Array()
	speeds.resize(count + 1)
	for i in range(1, count + 1):
		var v := speeds[i - 1]
		var power := PLAN_POWER * minf(1.0, PLAN_BASE_SPEED / maxf(v, 0.1))
		speeds[i] = minf(sqrt(v * v + 2.0 * power * step), _route.speed_limit_at(from_m + i * step) * PLAN_LIMIT)
	speeds[count] = 0.0
	for i in range(count - 1, -1, -1):
		speeds[i] = minf(speeds[i], sqrt(speeds[i + 1] * speeds[i + 1] + 2.0 * PLAN_BRAKE * step))
	var total := PLAN_SPARE
	for i in count:
		total += 2.0 * step / maxf(speeds[i] + speeds[i + 1], 0.01)
	return total


# --- What happens on the trip ---

## Call once per frame while driving, after the train has moved.
## `lost` is the part of it that a red signal took.
func update(sim: TrainSim, delta: float, lost := 0.0) -> void:
	time += delta
	held += lost
	if sim.doors == TrainSim.Doors.CLOSED and sim.speed > 0.0:
		_harshest = maxf(_harshest, sim.harshest_brake)
		_jerk = maxf(_jerk, sim.peak_jerk_since_departure)


func emergency_used() -> void:
	_emergency_used = true


## The train stands at a station. Called again if it creeps to a better place.
func stopped(index: int, error_m: float) -> Dictionary:
	if index <= first or index > last:
		return {}
	_drop(index)
	var late := time - due(index)
	var before := float(rows[-1].late_s) if not rows.is_empty() else 0.0
	var added := late - maxf(before, 0.0)
	var limits := _limits()
	var points := ACCURACY_POINTS * share(absf(error_m), limits.error_m)
	points += TIME_POINTS * share(minf(late, added), limits.delay_s)
	if not _emergency_used:
		points += SMOOTH_POINTS * minf(share(_harshest, limits.brake), share(_jerk, limits.jerk))
	return _add(index, late, error_m, false, points)


## The train went past a station, or left it without opening the doors.
func missed(index: int) -> Dictionary:
	if index <= first or index > last:
		return {}
	_drop(index)
	var row := _add(index, time - due(index), 0.0, true, 0.0)
	departed()
	return row


## The doors have closed and the next section begins.
func departed() -> void:
	_emergency_used = false
	_harshest = 0.0
	_jerk = 0.0


func _limits() -> Dictionary:
	return EASY if mode == TrainSim.Mode.EASY else REALISTIC


func _drop(index: int) -> void:
	if not rows.is_empty() and rows[-1].index == index:
		rows.pop_back()


func _add(index: int, late: float, error_m: float, was_missed: bool, points: float) -> Dictionary:
	var row := {
		"index": index,
		"name": String(_route.stations[index].name_en),
		"due": due(index),
		"actual": time,
		"clock": start_clock,
		"late_s": late,
		"late": late > _limits().delay_s.x,
		"error_m": error_m,
		"missed": was_missed,
		"points": points,
		"stars": 0 if was_missed else stars_for(points),
	}
	rows.append(row)
	return row


# --- Marks ---

## 1 up to limits.x, falling to 0 at limits.y.
static func share(value: float, limits: Vector2) -> float:
	return clampf((limits.y - value) / (limits.y - limits.x), 0.0, 1.0)


static func stars_for(points: float) -> int:
	for i in STAR_LIMITS.size():
		if points >= STAR_LIMITS[i] - 0.001:
			return 5 - i
	return 1


## Average points over every station of the trip, with missed ones as 0, less
## the penalties.
func trip_points() -> float:
	var total := 0.0
	for row in rows:
		total += row.points
	return maxf(total / maxf(planned, 1.0) - penalties, 0.0)


func trip_stars() -> int:
	for row in rows:
		if not row.missed:
			return stars_for(trip_points())
	return 0


## The words stamped on the trip sheet.
func verdict() -> String:
	for row in rows:
		if row.missed:
			return "STATION MISSED"
	return ["NOT RUN", "POOR", "FAIR", "GOOD", "VERY GOOD", "EXCELLENT"][trip_stars()]


static func error_text(error_m: float) -> String:
	if absf(error_m) < 0.05:
		return "on the mark"
	return "%.1f m %s" % [absf(error_m), "past" if error_m > 0.0 else "short"]


static func late_text(late_s: float) -> String:
	var s := roundi(late_s)
	if s <= 0:
		return "on time"
	return "%d s late" % s if s < 60 else "%d min %02d s late" % [s / 60, s % 60]


## One line for the driver after a stop.
static func result_line(row: Dictionary) -> String:
	if row.is_empty():
		return ""
	if row.missed:
		return "%s missed" % row.name
	return "%s: %s, %s" % [row.name, error_text(row.error_m), late_text(row.late_s)]


## Several runs as one result, with the timetable of each run on its own rows.
static func joined(runs: Array[TripScore]) -> TripScore:
	var out := TripScore.new(runs[0]._route, runs[0].mode)
	out.is_single = false
	out.planned = 0
	for run in runs:
		out.rows.append_array(run.rows)
		out.planned += run.planned
		out.penalties += run.penalties
	return out


# --- Best result ---

## Points of the best saved trip in a mode, or -1 when there is none.
static func best(for_mode: int, path: String = SAVE_PATH) -> float:
	var file := ConfigFile.new()
	if file.load(path) != OK:
		return -1.0
	return float(file.get_value("best", _key(for_mode), -1.0))


## Saves this trip if it beats the best one. Returns true when it did.
func save_best(path: String = SAVE_PATH) -> bool:
	var points := trip_points()
	if not is_full() or trip_stars() == 0 or points <= best(mode, path):
		return false
	var file := ConfigFile.new()
	file.load(path)
	file.set_value("best", _key(mode), snappedf(points, 0.1))
	return file.save(path) == OK


static func _key(for_mode: int) -> String:
	return "easy" if for_mode == TrainSim.Mode.EASY else "realistic"
