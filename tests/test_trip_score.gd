extends SceneTree
## Tests the timetable and the marks of TripScore.

const PATH := "user://test_best.cfg"

var _failed := 0
var _route: RouteData


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		_failed += 1


func _run() -> void:
	_route = RouteData.load_default()
	_timetable()
	_single_stops()
	_delays()
	_smoothness()
	_missed()
	_trip()
	_best()
	print("%d failed" % _failed)
	quit(1 if _failed > 0 else 0)


func _new(mode: int = TrainSim.Mode.EASY) -> TripScore:
	return TripScore.new(_route, mode)


## Points for one stop at the second station, on time and smooth unless changed.
func _stop(mode: int, error_m: float, late := 0.0, brake := 0.7, jerk := 1.0) -> Dictionary:
	var score := _new(mode)
	score.time = score.due(1) + late
	score._harshest = brake
	score._jerk = jerk
	return score.stopped(1, error_m)


func _timetable() -> void:
	var score := _new()
	var last := _route.stations.size() - 1
	var steady := true
	for i in range(1, last + 1):
		var run := score.due(i) - score.leave(i - 1)
		var length := float(_route.stations[i].stop_m) - float(_route.stations[i - 1].stop_m)
		var average := length / run * 3.6
		# Shorter than the fastest run on paper would be unfair, longer is dull.
		steady = steady and average > 25.0 and average < 70.0 and is_zero_approx(fmod(score.due(i), 5.0))
	_check(steady, "every section has a sensible time on whole 5 seconds")
	_check(score.due(last) > 480.0 and score.due(last) < 780.0, "the trip is planned at %.0f s" % score.due(last))
	_check(TripScore.clock(0.0) == "08:10:00" and TripScore.clock(3599.9) == "09:09:59", "clock")


func _single_stops() -> void:
	var easy := TrainSim.Mode.EASY
	var real := TrainSim.Mode.REALISTIC
	_check(_stop(easy, 0.0).points == 100.0 and _stop(easy, 0.0).stars == 5, "a perfect stop is 100 points and 5 stars")
	_check(_stop(easy, 0.4).points == 100.0, "easy forgives 0.4 m")
	_check(_stop(easy, -0.8).points == _stop(easy, 0.8).points, "short and past count the same")
	_check(_stop(real, 0.4).points < _stop(easy, 0.4).points - 20.0, "realistic is stricter about accuracy")
	_check(_stop(real, 0.0, 15.0).points < _stop(easy, 0.0, 15.0).points, "realistic is stricter about time")
	_check(_stop(real, 0.0, 0.0, 1.0).points < _stop(easy, 0.0, 0.0, 1.0).points, "realistic is stricter about braking")
	var passive := _stop(easy, 1.4)
	_check(passive.stars >= 2 and passive.stars <= 3, "letting the train stop itself earns %d stars" % passive.stars)
	var before := 101.0
	var falling := true
	for e: float in [0.0, 0.5, 0.9, 1.3, 1.7, 2.0]:
		var points: float = _stop(easy, e).points
		falling = falling and points <= before
		before = points
	_check(falling, "points never rise with a worse stop")
	_check(_stop(easy, 2.0, 100.0, 1.4, 3.9).stars == 1, "the worst stop still earns 1 star")
	_check(_new().stopped(0, 0.0).is_empty(), "the first station is not marked")


func _delays() -> void:
	var score := _new()
	score.time = score.due(1) + 60.0
	var first := score.stopped(1, 0.0)
	score.departed()
	score.time = score.due(2) + 60.0
	var second := score.stopped(2, 0.0)
	_check(first.points == 75.0 and second.points == 100.0, "a carried delay is only counted once")
	score.departed()
	score.time = score.due(3) + 100.0
	_check(score.stopped(3, 0.0).points < 85.0, "a new delay on top counts")
	_check(_stop(TrainSim.Mode.EASY, 0.0, -30.0).points == 100.0, "early costs nothing")
	score = _new()
	score.time = score.due(1) - 40.0
	score.stopped(1, 0.0)
	score.departed()
	score.time = score.due(2) + 2.0
	_check(score.stopped(2, 0.0).points == 100.0, "using up an early arrival is not a delay")


func _smoothness() -> void:
	var easy := TrainSim.Mode.EASY
	_check(_stop(easy, 0.0, 0.0, 1.5).points == 75.0, "harsh braking loses 25 points")
	for mode: int in [easy, TrainSim.Mode.REALISTIC]:
		_check(_stop(mode, 0.0, 0.0, 0.73, 1.72).points == 100.0, "careful driving earns full points in mode %d" % mode)
	_check(_stop(easy, 0.0, 0.0, 0.7, 3.9).points == 75.0, "a sharp jerk loses 25 points, not 50 with braking")
	var score := _new()
	score.time = score.due(1)
	score.emergency_used()
	_check(score.stopped(1, 0.0).points == 75.0, "the emergency brake loses 25 points")
	score.departed()
	score.time = score.due(2)
	_check(score.stopped(2, 0.0).points == 100.0, "it is forgotten after the departure")


func _missed() -> void:
	var score := _new()
	score.time = score.due(1)
	score.stopped(1, 0.1)
	var row := score.missed(1)
	_check(score.rows.size() == 1 and row.points == 0.0 and row.stars == 0, "a missed station has 0 points and replaces its stop")
	_check(TripScore.result_line(row) == "Uttara Center missed", "missed line")
	_check(TripScore.result_line(_stop(0, 0.31, 12.0)) == "Uttara Center: 0.3 m past, 12 s late", "result line")
	_check(TripScore.result_line(_stop(0, -0.01)) == "Uttara Center: on the mark, on time", "result line for a perfect stop")
	_check(score.verdict() == "STATION MISSED", "verdict with a missed station")


func _trip() -> void:
	var score := _new()
	_check(score.trip_stars() == 0, "no stops, no stars")
	for i in range(1, _route.stations.size()):
		score.time = score.due(i)
		if i <= 4:
			score.stopped(i, 0.0)
			score.departed()
		else:
			score.missed(i)
	_check(is_equal_approx(score.trip_points(), 50.0) and score.trip_stars() == 2, "half the stations missed is half the points")
	score = _new()
	score.stopped(1, 0.0)
	score.stopped(1, 1.0)
	_check(score.rows.size() == 1 and score.rows[0].error_m == 1.0, "a corrected stop replaces the first one")


func _best() -> void:
	DirAccess.remove_absolute(PATH)
	_check(TripScore.best(0, PATH) == -1.0, "no best trip at first")
	var good := _new()
	for i in range(1, _route.stations.size()):
		good.time = good.due(i)
		good.stopped(i, 0.0)
		good.departed()
	var weak := _new()
	weak.time = weak.due(1)
	weak.stopped(1, 0.0)
	_check(weak.save_best(PATH) and good.save_best(PATH), "a better trip is saved")
	_check(not weak.save_best(PATH) and TripScore.best(0, PATH) == 100.0, "a weaker one is not")
	_check(TripScore.best(1, PATH) == -1.0, "each mode has its own best")
	DirAccess.remove_absolute(PATH)
