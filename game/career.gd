class_name Career
extends RefCounted
## The career: its levels, the stars won and the file that keeps them.
##
## A level needs the one before it passed with at least one star, and a total
## of stars. The loop levels follow the whole line instead of the last realistic
## level, so a player who likes easy mode reaches them too. Free drive and the
## scored trip are always open.
##
## The best laps of the loop are kept in the same file, in a part of their own
## that earlier versions of the game do not read.
##
## The file is written to a second file first and the old good one is kept as a
## backup. A damaged file is read from the backup. A file from a newer version
## of the game is read as far as it is understood and never written over.

const FILE := "user://career.cfg"
const BACKUP := "user://career.bak.cfg"
const VERSION := 1

## What a level is judged by.
## POINTS: the average points of its stops.
## STOPS: the worst stop, in metres from the mark, with no station missed.
## TIME: how late the train reaches the last station, in seconds.
enum Goal { POINTS, STOPS, TIME }

const EASY := TrainSim.Mode.EASY
const HARD := TrainSim.Mode.REALISTIC
const CLEAR := TripSetup.Weather.CLEAR
const RAIN := TripSetup.Weather.RAIN
const FOG := TripSetup.Weather.FOG

## `need` is the total of stars that opens the level. `limits` are for 1, 2 and 3
## stars. The id is what the file stores, so it never changes.
const LEVELS: Array[Dictionary] = [
	{"id": "first_stop", "title": "First stop", "from": 0, "to": 1, "mode": EASY, "weather": CLEAR, "hour": 10.5,
			"goal": Goal.POINTS, "limits": [30.0, 60.0, 80.0], "need": 0},
	{"id": "two_more", "title": "Two more", "from": 1, "to": 3, "mode": EASY, "weather": CLEAR, "hour": 11.0,
			"goal": Goal.POINTS, "limits": [40.0, 65.0, 80.0], "need": 1},
	{"id": "mind_the_mark", "title": "Mind the mark", "from": 3, "to": 4, "mode": EASY, "weather": CLEAR, "hour": 15.0,
			"goal": Goal.STOPS, "limits": [1.8, 0.9, 0.4], "need": 2},
	{"id": "timetable", "title": "Keep the time", "from": 0, "to": 3, "mode": EASY, "weather": CLEAR, "hour": 12.0,
			"goal": Goal.TIME, "limits": [60.0, 30.0, 10.0], "need": 3},
	{"id": "rush_hour", "title": "Rush hour", "from": 2, "to": 5, "mode": EASY, "weather": CLEAR, "hour": 17.5,
			"goal": Goal.POINTS, "limits": [40.0, 65.0, 80.0], "need": 5},
	{"id": "monsoon", "title": "Monsoon", "from": 3, "to": 6, "mode": EASY, "weather": RAIN, "hour": 14.0,
			"goal": Goal.POINTS, "limits": [40.0, 65.0, 80.0], "need": 7},
	{"id": "winter_fog", "title": "Winter fog", "from": 5, "to": 8, "mode": EASY, "weather": FOG, "hour": 7.0,
			"goal": Goal.STOPS, "limits": [2.0, 1.2, 0.6], "need": 9},
	{"id": "night_run", "title": "Night run", "from": 4, "to": 8, "mode": EASY, "weather": CLEAR, "hour": 21.0,
			"goal": Goal.POINTS, "limits": [45.0, 70.0, 85.0], "need": 11},
	{"id": "whole_line", "title": "The whole line", "from": 0, "to": 8, "mode": EASY, "weather": CLEAR, "hour": 14.0,
			"goal": Goal.POINTS, "limits": [45.0, 70.0, 85.0], "need": 13},
	{"id": "controller", "title": "Master controller", "from": 0, "to": 2, "mode": HARD, "weather": CLEAR, "hour": 11.0,
			"goal": Goal.POINTS, "limits": [25.0, 50.0, 70.0], "need": 15},
	{"id": "half_metre", "title": "Half a metre", "from": 2, "to": 5, "mode": HARD, "weather": CLEAR, "hour": 16.0,
			"goal": Goal.STOPS, "limits": [0.5, 0.35, 0.2], "need": 17},
	{"id": "morning_peak", "title": "Morning peak", "from": 0, "to": 8, "mode": HARD, "weather": CLEAR, "hour": 8.0,
			"goal": Goal.POINTS, "limits": [35.0, 55.0, 75.0], "need": 19},
	{"id": "wet_rails", "title": "Wet rails", "from": 4, "to": 8, "mode": HARD, "weather": RAIN, "hour": 18.0,
			"goal": Goal.POINTS, "limits": [35.0, 55.0, 75.0], "need": 22},
	{"id": "first_train", "title": "Monsoon night", "from": 0, "to": 8, "mode": HARD, "weather": RAIN, "hour": 21.5,
			"goal": Goal.POINTS, "limits": [30.0, 55.0, 75.0], "need": 25, "depot": true},
	{"id": "change_ends", "title": "Change ends", "from": 7, "to": 7, "mode": EASY, "weather": CLEAR, "hour": 11.0,
			"goal": Goal.POINTS, "limits": [40.0, 65.0, 80.0], "need": 14, "loop": true, "after": "whole_line"},
	{"id": "one_lap", "title": "One lap", "from": 0, "to": 0, "mode": EASY, "weather": CLEAR, "hour": 13.0,
			"goal": Goal.POINTS, "limits": [45.0, 70.0, 85.0], "need": 16, "loop": true},
	{"id": "rush_lap", "title": "Rush hour lap", "from": 0, "to": 0, "mode": EASY, "weather": CLEAR, "hour": 17.0,
			"goal": Goal.POINTS, "limits": [45.0, 70.0, 85.0], "need": 18, "loop": true},
	{"id": "last_train", "title": "Last train home", "from": 0, "to": 0, "mode": HARD, "weather": RAIN, "hour": 22.0,
			"goal": Goal.POINTS, "limits": [30.0, 55.0, 75.0], "need": 28, "loop": true, "depot_end": true, "after": "first_train"},
]

## Level id to {"stars": int, "points": float}.
var results: Dictionary = {}
## Best points of a full lap, by the name of the mode.
var best_laps: Dictionary = {}
## True after loading a file of a newer version: nothing is written.
var read_only := false

var _path := FILE
var _backup := BACKUP


static func count() -> int:
	return LEVELS.size()


static func load_saved(path: String = FILE, backup: String = BACKUP) -> Career:
	var out := Career.new()
	out._path = path
	out._backup = backup
	var found := _read(path)
	if found.is_empty():
		found = _read(backup)
		if not found.is_empty():
			push_warning("The career file cannot be read, so the backup is used")
	if not found.is_empty():
		out.results = found.results
		out.best_laps = found.laps
		out.read_only = found.version > VERSION
	return out


## Empty when the file is missing or damaged.
static func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := ConfigFile.new()
	if file.load(path) != OK:
		return {}
	var version: Variant = file.get_value("career", "version", 0)
	var stored: Variant = file.get_value("career", "levels", false)
	if not version is int or version < 1 or not stored is Dictionary:
		return {}
	# A newer version may mark its file in another way.
	if version == VERSION and not _is_whole(path, "levels", stored, str(file.get_value("career", "check", ""))):
		return {}
	var out := {}
	for level in LEVELS:
		var row: Variant = stored.get(level.id)
		if not row is Dictionary:
			continue
		var stars: Variant = row.get("stars", 0)
		var points: Variant = row.get("points", 0.0)
		if (stars is int or stars is float) and (points is int or points is float) and is_finite(float(points)):
			out[level.id] = {"stars": clampi(int(stars), 0, 3), "points": clampf(float(points), 0.0, 100.0)}
	return {"version": version, "results": out, "laps": _read_laps(path, file)}


## Files of earlier versions have no laps. Damaged ones lose only the laps.
static func _read_laps(path: String, file: ConfigFile) -> Dictionary:
	var stored: Variant = file.get_value("loop", "best_laps", {})
	var out := {}
	if not stored is Dictionary or not _is_whole(path, "best_laps", stored, str(file.get_value("loop", "check", ""))):
		return out
	for key: String in ["easy", "realistic"]:
		var value: Variant = stored.get(key, -1.0)
		if (value is float or value is int) and is_finite(float(value)) and float(value) >= 0.0:
			out[key] = minf(float(value), 100.0)
	return out


## True when a stored value is what was written. The engine writes 99.1 as
## 99.10000000000001 and reads it back as 99.1, so the check is made on the text
## of the file too. Files of 0.4 with such a number were taken for damaged.
static func _is_whole(path: String, key: String, stored: Dictionary, check: String) -> bool:
	if check == _check_of(stored):
		return true
	var text := FileAccess.get_file_as_string(path)
	var from := text.find("\n%s=" % key)
	var to := text.find("\ncheck=", from)
	return from >= 0 and to > from and text.substr(from + key.length() + 2, to - from - key.length() - 2).md5_text() == check


static func _check_of(levels: Dictionary) -> String:
	return var_to_str(levels).md5_text()


func save() -> bool:
	if read_only:
		return false
	var file := ConfigFile.new()
	file.set_value("career", "version", VERSION)
	file.set_value("career", "levels", results)
	file.set_value("career", "check", _check_of(results))
	file.set_value("loop", "best_laps", best_laps)
	file.set_value("loop", "check", _check_of(best_laps))
	var fresh := _path + ".new"
	if file.save(fresh) != OK:
		return false
	if not _read(_path).is_empty():
		DirAccess.copy_absolute(_path, _backup)
	return DirAccess.rename_absolute(fresh, _path) == OK


func stars(index: int) -> int:
	return int(results.get(LEVELS[index].id, {}).get("stars", 0))


func points(index: int) -> float:
	return float(results.get(LEVELS[index].id, {}).get("points", -1.0))


func total_stars() -> int:
	var out := 0
	for i in count():
		out += stars(i)
	return out


func is_unlocked(index: int) -> bool:
	if index <= 0:
		return index == 0
	if index >= count():
		return false
	# A level already won stays open, whatever the rules become.
	return stars(index) > 0 or (stars(before(index)) > 0 and total_stars() >= int(LEVELS[index].need))


## The level that has to be passed before this one.
static func before(index: int) -> int:
	for i in count():
		if LEVELS[i].id == LEVELS[index].get("after", ""):
			return i
	return index - 1


## The level to offer first: the furthest open one.
func furthest() -> int:
	for i in range(count() - 1, -1, -1):
		if is_unlocked(i):
			return i
	return 0


## Keeps the better of the old and new result and saves. Returns "unlocked",
## the levels opened by this result, and "better", true for more stars.
func record(index: int, won: int, scored: float) -> Dictionary:
	var open: Array[bool] = []
	for i in count():
		open.append(is_unlocked(i))
	var had := stars(index)
	if won > 0:
		results[LEVELS[index].id] = {"stars": maxi(had, won), "points": snappedf(maxf(points(index), scored), 0.1)}
		save()
	var unlocked: Array[int] = []
	for i in count():
		if is_unlocked(i) and not open[i]:
			unlocked.append(i)
	return {"unlocked": unlocked, "better": won > had}


## Best points of a full lap in a mode, or -1.
func best_lap(mode: int) -> float:
	return float(best_laps.get("easy" if mode == EASY else "realistic", -1.0))


## Keeps a lap that beats the best one. Returns true when it does.
func record_lap(mode: int, scored: float) -> bool:
	if scored <= best_lap(mode):
		return false
	best_laps["easy" if mode == EASY else "realistic"] = snappedf(scored, 0.1)
	save()
	return true


## The trip of a level. Without the depot the last level starts on the platform.
static func setup_for(index: int, depot_available := true) -> TripSetup:
	var level: Dictionary = LEVELS[index]
	var out := TripSetup.new()
	out.level = index
	out.mode = level.mode
	out.weather = level.weather
	out.hour = level.hour
	out.start_station = level.from
	out.end_station = level.to
	out.depot = depot_available and level.get("depot", false)
	out.loop = level.get("loop", false)
	out.depot_end = level.get("depot_end", false)
	out.traffic = out.loop
	return out


## What a level brings that is new, by the names of CutscenePlayer's UNLOCK.
static func item_of(index: int) -> String:
	var level: Dictionary = LEVELS[index]
	if level.get("depot", false):
		return "depot"
	if level.get("loop", false):
		return "loop"
	if level.mode == TrainSim.Mode.REALISTIC and LEVELS[index - 1].mode != TrainSim.Mode.REALISTIC:
		return "realistic"
	if level.weather != CLEAR:
		return "rain" if level.weather == RAIN else "fog"
	if level.hour >= 19.0:
		return "night"
	return "rush" if level.id == "rush_hour" else "longer"


## Stars for a finished trip, 0 to 3.
static func rate(index: int, score: TripScore, failed := false) -> int:
	if failed or score.trip_stars() == 0:
		return 0
	var level: Dictionary = LEVELS[index]
	var limits: Array = level.limits
	var value := score.trip_points()
	if level.goal == Goal.STOPS:
		value = 0.0
		for row in score.rows:
			if row.missed:
				return 0
			value = maxf(value, absf(row.error_m))
	elif level.goal == Goal.TIME:
		if score.rows.is_empty() or score.rows[-1].missed or score.rows.size() != score.planned:
			return 0
		value = maxf(score.rows[-1].late_s, 0.0)
	var won := 0
	for limit: float in limits:
		# Points must reach the limit, metres and seconds must stay within it.
		if (value >= limit - 0.001) if level.goal == Goal.POINTS else (value <= limit + 0.001):
			won += 1
	return won


static func goal_text(index: int) -> String:
	var level: Dictionary = LEVELS[index]
	var first := number_text(level.goal, level.limits[0])
	match level.goal:
		Goal.STOPS: return "Stop at every station within %s of the mark" % first
		Goal.TIME: return "Arrive no more than %s late" % first
		_: return "Score %s points or more" % first


static func number_text(goal: int, value: float) -> String:
	match goal:
		Goal.STOPS: return "%s m" % String.num(value, 2)
		Goal.TIME: return "%d s" % roundi(value)
		_: return "%d" % roundi(value)


## What the trip reached, for the result sheet.
static func reached_text(index: int, score: TripScore) -> String:
	match int(LEVELS[index].goal):
		Goal.STOPS:
			var worst := 0.0
			for row in score.rows:
				if row.missed:
					return "A station was missed"
				worst = maxf(worst, absf(row.error_m))
			return "Worst stop %.2f m from the mark" % worst
		Goal.TIME:
			if score.rows.is_empty() or score.rows[-1].missed:
				return "The last station was missed"
			return "Arrived %s" % TripScore.late_text(score.rows[-1].late_s)
		_:
			return "%d of 100 points" % roundi(score.trip_points())
