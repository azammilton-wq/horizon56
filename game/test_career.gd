extends SceneTree
## The career: levels, stars, unlocks, the file and its backup, and scoring of
## trips that start and end on the way.

const PATH := "user://career_test.cfg"
const BACKUP := "user://career_test.bak.cfg"

var _failed := 0


func _init() -> void:
	_clean()
	_levels()
	_unlocks()
	_saving()
	_scoring()
	_clean()
	print("%d failed" % _failed)
	quit(1 if _failed > 0 else 0)


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		_failed += 1


func _clean() -> void:
	for path: String in [PATH, BACKUP, PATH + ".new", "user://best_test.cfg"]:
		DirAccess.remove_absolute(path)


func _load() -> Career:
	return Career.load_saved(PATH, BACKUP)


func _levels() -> void:
	var route := RouteData.load_default()
	var ids := {}
	var sound := Career.count() == 18
	var reachable := true
	for i in Career.count():
		var level: Dictionary = Career.LEVELS[i]
		ids[level.id] = true
		sound = sound and level.from >= 0 and (level.from < level.to or level.get("loop", false)) and level.to < route.stations.size() \
				and level.limits.size() == 3
		reachable = reachable and int(level.need) <= i * 3
		var down: bool = level.goal != Career.Goal.POINTS
		sound = sound and (level.limits[0] > level.limits[2]) == down
	_check(sound and ids.size() == Career.count(), "%d sound levels with their own ids" % Career.count())
	_check(reachable, "every level can be opened with the stars before it")
	var last: Dictionary = Career.LEVELS[13]
	_check(last.get("depot", false) and last.mode == TrainSim.Mode.REALISTIC and last.weather == TripSetup.Weather.RAIN
			and last.from == 0 and last.to == route.stations.size() - 1, "level 14 is a full trip from the depot in the rain")

	for i in range(14, Career.count()):
		var trip := Career.setup_for(i)
		_check(trip.loop and trip.traffic, "level %d is on the loop with other trains" % (i + 1))
	_check(Career.setup_for(17).depot_end and Career.setup_for(17).mode == TrainSim.Mode.REALISTIC, "the last one ends in the depot")


func _unlocks() -> void:
	var career := _load()
	_check(career.total_stars() == 0 and career.is_unlocked(0) and not career.is_unlocked(1), "a new career has one level open")
	var got := career.record(0, 0, 20.0)
	_check(got.unlocked.is_empty() and career.stars(0) == 0, "a failed level opens nothing")
	got = career.record(0, 2, 70.0)
	_check(got.unlocked == ([1] as Array[int]) and got.better and career.furthest() == 1, "2 stars open level 2")
	got = career.record(0, 1, 40.0)
	_check(career.stars(0) == 2 and career.points(0) == 70.0 and not got.better, "a worse run keeps the best")
	for i in range(1, Career.count()):
		_check(career.is_unlocked(i), "level %d opens when all before it have 3 stars" % (i + 1))
		career.record(i, 3, 90.0)
	_clean()
	career = _load()
	for i in 9:
		career.record(i, 2, 70.0)
	_check(career.is_unlocked(14) and not career.is_unlocked(15) and career.stars(9) == 0, "the first loop level opens after the whole line in easy mode")
	_clean()


func _saving() -> void:
	# A file of 0.4.0, as that version wrote it, with a number that the engine
	# reads back a little different.
	var old := "[career]\n\nversion=1\nlevels=%s\ncheck=\"%s\"\n"
	var levels := var_to_str({"first_stop": {"stars": 3, "points": snappedf(99.123456, 0.1)}})
	FileAccess.open(PATH, FileAccess.WRITE).store_string(old % [levels, levels.md5_text()])
	_check(_load().stars(0) == 3 and _load().best_lap(TrainSim.Mode.EASY) < 0.0, "a career file of 0.4 keeps its stars")
	var laps := _load()
	_check(laps.record_lap(TrainSim.Mode.EASY, 78.26) and not laps.record_lap(TrainSim.Mode.EASY, 70.0), "a better lap is kept, a worse one not")
	_check(is_equal_approx(_load().best_lap(TrainSim.Mode.EASY), 78.3) and _load().stars(0) == 3, "in the same file as the stars")
	FileAccess.open(PATH, FileAccess.WRITE).store_string(FileAccess.get_file_as_string(PATH).replace("\"easy\": 78", "\"easy\": 99"))
	_check(_load().best_lap(TrainSim.Mode.EASY) < 0.0 and _load().stars(0) == 3, "a damaged lap does not touch the stars")
	_clean()
	var career := _load()
	career.record(0, 3, 88.0)
	career.record(1, 2, 70.0)
	_check(_load().stars(0) == 3 and _load().stars(1) == 2, "results are saved and loaded")
	_check(FileAccess.file_exists(BACKUP), "a backup copy is kept")
	var good := FileAccess.get_file_as_string(PATH)
	for damage: String in ["", "[career]\nversion=1\nlevels={", good.left(good.length() / 2), good.replace("\"stars\": 3", "\"stars\": 1"), "\u0001 rubbish ="]:
		FileAccess.open(PATH, FileAccess.WRITE).store_string(damage)
		_check(_load().stars(0) == 3, "a damaged file is restored from the backup (%d bytes)" % damage.length())
	# Saving over a damaged file must not spoil the backup with it.
	career = _load()
	career.save()
	_check(_load().stars(0) == 3 and Career._read(BACKUP).results.size() > 0, "saving after damage keeps a good backup")
	DirAccess.remove_absolute(PATH)
	_check(_load().stars(0) == 3, "a missing file is restored from the backup")
	DirAccess.remove_absolute(BACKUP)
	_check(_load().total_stars() == 0, "with both gone the career starts again")
	var newer := "[career]\nversion=2\nlevels={\"first_stop\": {\"stars\": 2, \"points\": 60.0, \"new\": 1}, \"other\": 4}\n"
	FileAccess.open(PATH, FileAccess.WRITE).store_string(newer)
	career = _load()
	career.record(1, 3, 90.0)
	_check(career.read_only and career.stars(0) == 2 and FileAccess.get_file_as_string(PATH) == newer,
			"a file of a newer version is read and left as it is")
	_clean()


func _scoring() -> void:
	var route := RouteData.load_default()
	var score := TripScore.new(route, TrainSim.Mode.EASY, 3, 5)
	_check(score.due(3) == 0.0 and score.due(4) > 30.0 and score.due(5) > score.due(4), "the timetable starts at the first station of the trip")
	_check(score.stopped(3, 0.0).is_empty() and score.stopped(6, 0.0).is_empty(), "stations outside the trip do not count")
	for i: int in [4, 5]:
		score.time = score.due(i)
		score.stopped(i, 0.1)
	_check(is_equal_approx(score.trip_points(), 100.0), "a perfect short trip gets %.0f points" % score.trip_points())
	_check(not score.save_best("user://best_test.cfg"), "a short trip does not replace the best of the whole line")
	score.penalise(15.0)
	_check(is_equal_approx(score.trip_points(), 85.0), "a penalty comes off the trip")
	_check(Career.rate(0, score) == 3 and Career.rate(0, score, true) == 0, "stars by points, none for a failed trip")
	_check(Career.rate(2, score) == 3, "stars by stopping error")
	_check(Career.rate(3, TripScore.new(route, 0, 0, 3)) == 0, "no stars for a trip not run")
	# A file of 0.3.0 holds only the best points, and stays as it is.
	var old := ConfigFile.new()
	old.set_value("best", "easy", 77.0)
	old.save("user://best_test.cfg")
	_load().record(0, 3, 90.0)
	_check(TripScore.best(TrainSim.Mode.EASY, "user://best_test.cfg") == 77.0, "old best scores are kept")
	var setup := Career.setup_for(13, false)
	_check(not setup.depot and setup.copy().end_station == 8 and setup.level == 13, "without the depot level 14 starts on the platform")
