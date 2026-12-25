extends SceneTree
## Settings: saved, restored, and safe with a missing or damaged file.

const PATH := "user://settings_test.cfg"

var _failed := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		_failed += 1


func _same(a: GameSettings, b: GameSettings) -> bool:
	return a.fps == b.fps and a.vibration == b.vibration and a.volumes == b.volumes


func _write(text: String) -> GameSettings:
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	file.store_string(text)
	file.close()
	return GameSettings.load_saved(PATH)


func _init() -> void:
	var fresh := GameSettings.new()
	DirAccess.remove_absolute(PATH)
	_check(_same(GameSettings.load_saved(PATH), fresh), "no file gives the defaults")

	var mine := GameSettings.new()
	mine.fps = 30 if fresh.fps == 60 else 60
	mine.vibration = false
	mine.volumes[&"Train"] = 0.0
	mine.volumes[&"City"] = 0.3
	mine.volumes[&"Voice"] = 1.0
	mine.volumes[&"Music"] = 0.1
	_check(mine.save(PATH) and _same(GameSettings.load_saved(PATH), mine), "every setting comes back")
	mine.vibration = true
	_check(mine.save(PATH) and _same(GameSettings.load_saved(PATH), mine), "saving again replaces the file")
	_check(not FileAccess.file_exists(PATH + ".new"), "no half-written file stays behind")

	_check(_same(_write(""), fresh), "an empty file gives the defaults")
	_check(_same(_write("[game\nfps=="), fresh), "a broken file gives the defaults")
	_check(_same(_write("\u0001\u0002 no settings at all }{"), fresh), "rubbish gives the defaults")
	var odd := _write("[game]\nfps=\"fast\"\nvibration=12\n[volume]\ntrain=\"loud\"\ncity=7.5\nvoice=-3\nmusic=nan\n")
	_check(odd.fps == fresh.fps and odd.vibration == fresh.vibration and odd.volumes[&"Train"] == fresh.volumes[&"Train"]
			and odd.volumes[&"Music"] == fresh.volumes[&"Music"], "values of the wrong kind are left out")
	_check(odd.volumes[&"City"] == 1.0 and odd.volumes[&"Voice"] == 0.0, "volumes stay between 0 and 1")
	_check(_write("[game]\nfps=1000\n").fps == fresh.fps, "only 30 or 60 FPS")
	var part := _write("[game]\nvibration=false\n")
	_check(not part.vibration and part.fps == fresh.fps and part.volumes == fresh.volumes, "missing lines keep their defaults")
	_check(part.traffic and not _write("[game]\ntraffic=false\n").traffic, "a file of 0.4 has the other trains on, and they can be switched off")
	DirAccess.remove_absolute(PATH)

	var setup := TripSetup.new()
	_check(setup.time_text() == "08:10" and setup.start_clock() == TripScore.START_CLOCK, "a trip starts at 08:10")
	setup.hour = 23.999
	_check(setup.time_text() == "00:00", "the clock turns over at midnight")
	print("%d failed" % _failed)
	quit(1 if _failed > 0 else 0)
