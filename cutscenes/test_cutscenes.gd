extends SceneTree
## godot --headless --script res://cutscenes/test_cutscenes.gd

const STEP := 1.0 / 20.0

var _failed := 0
var _main: Main
var _film: CutscenePlayer
var _done: Array[int] = []


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		_failed += 1


## Everything a film may change.
func _state() -> Dictionary:
	var view := _main._view
	var sim := _main.sim
	var out := {
		"camera": root.get_camera_3d(), "camera_at": root.get_camera_3d().global_transform,
		"hud": _main._hud.visible, "hud_mode": _main._hud.process_mode, "processing": _main.is_processing(),
		"state": _main.state,
		"sim": [sim.position_m, sim.speed, sim.accel, sim.doors, sim.door_fraction, sim.next_station],
		"route": view._route, "car": view._cars[0].global_transform, "desk": view.hud_desk,
		"panto": view._pantographs[0]._y, "beam": (view.find_child("Headlight", true, false) as Node3D).visible,
		"children": _main.get_child_count(),
	}
	if _main._weather != null:
		out.weather = [_main._weather.hour, _main._weather.weather]
	if _main._crowd != null:
		out.crowd = [_main._crowd.visible, _main._crowd.on_board]
	return out


func _same(a: Dictionary, b: Dictionary) -> String:
	for key: String in a:
		var x: Variant = a[key]
		var ok: bool
		if x is Transform3D:
			ok = (x as Transform3D).is_equal_approx(b[key])
		elif key == "weather":
			ok = absf(x[0] - b[key][0]) < 0.001 and x[1] == b[key][1]
		else:
			ok = x == b[key]
		if not ok:
			return "%s: %s, then %s" % [key, x, b[key]]
	return ""


## Plays a film to the end, or skips it after `stop_at` seconds, and looks after it.
func _play(id: int, extra: Dictionary, stop_at: float, title: String) -> void:
	var before := _state()
	_done.clear()
	_film.play(id, extra)
	var worst_hidden := 0.0
	var hidden := 0.0
	var inside := 0
	var outside := 0
	var shown := 0.0
	while _film.playing and shown < 60.0:
		if stop_at >= 0.0 and shown >= stop_at:
			_film.skip()
			break
		if stop_at < 0.0:
			var eye := _film.camera.global_position
			var guess := CutsceneSight.locate(_main.route, eye, _near(eye)).z
			if CutsceneSight.solid(_main.route, eye, guess):
				inside += 1
			if not CutsceneSight.in_corridor(_main.route, eye, guess):
				outside += 1
			hidden = hidden + STEP if CutsceneSight.blocked(_main.route, eye, _film.subject, guess) else 0.0
			worst_hidden = maxf(worst_hidden, hidden)
		_film.advance(STEP)
		shown += STEP
	await process_frame
	await process_frame
	var changed := _same(before, _state())
	_check(_done == [id] and not _film.playing and changed == "", "%s ends after %.1f s and leaves the game as it was %s" % [title, shown, changed])
	if stop_at < 0.0:
		_check(inside == 0 and outside == 0 and worst_hidden < 0.6,
				"%s: camera in walls %d, out of the clear strip %d, subject hidden %.2f s" % [title, inside, outside, worst_hidden])


## A first guess of the chainage beside a point.
func _near(point: Vector3) -> float:
	var best := 0.0
	var far := INF
	var m := -750.0
	while m < _main.route.total_length:
		var d := _main.route.transform_at(m).origin.distance_squared_to(point)
		if d < far:
			far = d
			best = m
		m += 50.0
	return best


func _run() -> void:
	_main = load("res://main/main.tscn").instantiate()
	root.add_child(_main)
	while not _main.is_ready_to_play():
		await process_frame
	_film = CutscenePlayer.new()
	root.add_child(_film)
	_film.setup(_main)
	_film.set_process(false)
	_film.finished.connect(func(id: int) -> void: _done.append(id))
	# Let the loading screen go, then hold the game still: what it does by itself, such
	# as people boarding, must not be taken for something a film left behind.
	for i in 3:
		await process_frame
	_film.play(1)
	_film.skip()
	_check(_main.is_processing(), "the game goes on after a film")
	_main.set_process(false)

	# A stop to replay, from a short made-up run.
	var sim := _main.sim
	_film._sim_seen = sim
	for i in 250:
		sim.position_m = 720.0 - 0.02 * (250 - i) * (250 - i) / 50.0
		_film.recorder.add(0.1, sim)
	_film.recorder.stopped(1, 0.12)
	sim.position_m = 200.0
	_check(_film.has_best_moment() and _film.recorder.byte_size() < 400000, "recorder keeps the best stop in %d KB" % (_film.recorder.byte_size() / 1024))
	_main._refresh(0.0)

	var films := [["opening", 0, {}], ["trip start", 1, {}], ["arrival", 2, {}], ["best moment", 3, {}], ["depot", 4, {}]]
	for item: String in CutscenePlayer.ITEMS:
		films.append(["unlock " + item, 5, {"item": item}])
	for film: Array in films:
		await _play(film[1], film[2], -1.0, film[0])
	for film: Array in films:
		for at: float in [0.0, 2.7, 5.5]:
			await _play(film[1], film[2], at, "%s skipped at %.1f s" % [film[0], at])

	# Rain at night on the LOW level. The player's saved choice is put back after.
	var had := FileAccess.file_exists(GraphicsQuality.FILE)
	var kept := FileAccess.get_file_as_bytes(GraphicsQuality.FILE) if had else PackedByteArray()
	var low := ConfigFile.new()
	low.set_value("metro", "level", GraphicsQuality.Level.LOW)
	low.save(GraphicsQuality.FILE)
	_main._apply_graphics()
	_check(GraphicsQuality.level() == GraphicsQuality.Level.LOW, "on LOW")
	_main._weather.set_trip(21.0, TripSetup.Weather.RAIN)
	_main._refresh(0.0)
	for film: Array in films.slice(0, 5):
		await _play(film[1], film[2], -1.0, film[0] + " in night rain")

	if had:
		FileAccess.open(GraphicsQuality.FILE, FileAccess.WRITE).store_buffer(kept)
	else:
		DirAccess.remove_absolute(GraphicsQuality.FILE)

	_film.play(0)
	_film.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	_check(not _film.playing and _main._hud.visible, "ends when the app is paused")
	quit(1 if _failed else 0)
