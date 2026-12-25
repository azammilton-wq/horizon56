extends SceneTree
## Sound files, buses, loops, and the announcements in a full easy trip.

const DT := 1.0 / 30.0
const LOOPS: Array[String] = ["train/motor", "train/inverter", "train/roll", "train/wind", "train/squeal", "train/brake_rub", "train/aircon", "train/horn",
		"city/crowd", "city/hall", "city/street", "city/birds", "city/crickets", "city/rain_open", "city/rain_roof", "music/menu"]

var _failed := 0
var _route: RouteData
var _sound: Soundscape
var _said: Array[Dictionary] = []
var _sim: TrainSim


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		_failed += 1


func _run() -> void:
	_route = RouteData.load_default()
	_files()
	_sound = Soundscape.new()
	root.add_child(_sound)
	_sound.setup(_route)
	_buses()
	await _menu()
	await _easy_trip()
	_loop()
	await _pause()
	_views()
	_missed()
	_weather()
	print("%d failed" % _failed)
	_sound.queue_free()
	await process_frame
	quit(1 if _failed > 0 else 0)


func _files() -> void:
	var count := 0
	var bytes := 0
	var broken: Array[String] = []
	for folder in ["train", "city", "voice", "music"]:
		for file in DirAccess.get_files_at("res://audio/" + folder):
			if not file.ends_with(".ogg"):
				continue
			var path := "res://audio/%s/%s" % [folder, file]
			count += 1
			bytes += FileAccess.get_file_as_bytes(path).size()
			var looped := "%s/%s" % [folder, file.get_basename()] in LOOPS
			var sound := Soundscape.open(path, looped)
			if sound == null or sound.get_length() < 0.3 or sound.loop != looped:
				broken.append(file)
				continue
			if not looped:
				var frames := _mix(sound, 0.0, sound.get_length() + 0.2)
				# Silent first and last 2 ms, no clipping, and it ends.
				if _peak(frames, 0, 30) > 0.05 or _peak(frames, int((sound.get_length() - 0.002) * AudioServer.get_mix_rate()), frames.size()) > 0.02 \
						or _peak(frames, 0, frames.size()) > 0.99:
					broken.append(file)
	_check(count >= 60 and broken.is_empty(), "%d sound files load, start and end in silence, do not clip %s" % [count, broken])
	_check(bytes < 40_000_000, "all sounds take %.1f MB" % (bytes / 1e6))
	for name in LOOPS:
		_seam(name)


## The jump over the loop point is compared with the jumps inside the sound.
func _seam(name: String) -> void:
	var sound := Soundscape.open("res://audio/%s.ogg" % name, true)
	var rate := AudioServer.get_mix_rate()
	var length := sound.get_length()
	var frames := _mix(sound, length - 0.5, 1.0)
	var middle := int(0.5 * rate)
	var inside := 0.0
	var across := 0.0
	var level := 0.0
	var quiet := INF
	for i in range(2, frames.size()):
		# The second difference shows a click better than the first.
		var step := absf(frames[i].x - 2.0 * frames[i - 1].x + frames[i - 2].x)
		if absi(i - middle) < 500:
			across = maxf(across, step)
		else:
			inside = maxf(inside, step)
	var window := int(0.01 * rate)
	for w in frames.size() / window:
		var sum := 0.0
		for i in window:
			sum += frames[w * window + i].length_squared()
		var rms := sqrt(sum / window)
		level += rms * window / frames.size()
		if absi(w * window + window / 2 - middle) < 1500:
			quiet = minf(quiet, rms)
	_check(frames.size() > 0 and across < inside * 1.6 + 0.0005 and quiet > level * 0.25,
			"%s loops without a click (jump %.4f, elsewhere %.4f) or a gap (%.0f%%)" % [name, across, inside, 100.0 * quiet / level])


func _mix(sound: AudioStream, from: float, seconds: float) -> PackedVector2Array:
	var playback := sound.instantiate_playback()
	playback.start(from)
	return playback.mix_audio(1.0, int(seconds * AudioServer.get_mix_rate()))


func _peak(frames: PackedVector2Array, from: int, to: int) -> float:
	var peak := 0.0
	for i in range(from, mini(to, frames.size())):
		peak = maxf(peak, maxf(absf(frames[i].x), absf(frames[i].y)))
	return peak


func _buses() -> void:
	for bus in Soundscape.BUSES:
		_sound.set_volume(bus, 0.5)
		var at := AudioServer.get_bus_index(bus)
		var half := at > 0 and is_equal_approx(AudioServer.get_bus_volume_linear(at), 0.5)
		_sound.set_volume(bus, 0.0)
		var off := at > 0 and AudioServer.is_bus_mute(at)
		_sound.set_volume(bus, 1.0)
		_check(half and off and not AudioServer.is_bus_mute(at), "bus %s exists and follows its volume" % bus)
	var count := AudioServer.bus_count
	Soundscape.new().free()
	_check(AudioServer.bus_count == count, "a second Soundscape adds no buses")
	var sent := true
	for child in _sound.get_children():
		sent = sent and AudioServer.get_bus_index((child as AudioStreamPlayer).bus) > 0
	_check(sent, "every player uses one of the buses")


func _menu() -> void:
	var music: AudioStreamPlayer = _sound.get_node("music")
	_sim = TrainSim.new(_route, TrainSim.Mode.EASY)
	_check(not music.playing, "no music before the menu")
	_sound.set_menu(true)
	_check(music.playing, "the menu starts the music")
	_sound.announced.connect(func(kind: StringName, station: int) -> void:
		_said.append({"kind": kind, "station": station, "m": _sim.position_m, "speed": _sim.speed, "doors": _sim.doors}))
	_step(5.0)
	_check(_said.is_empty(), "no announcements in the menu")
	_sound.set_menu(false)
	await create_timer(1.0).timeout
	_check(not music.playing, "the music stops when the trip starts")


func _step(seconds: float, view: int = 0) -> void:
	for i in ceili(seconds / DT):
		_sim.step(DT)
		_sound.update_from(_sim, view, DT)


func _easy_trip() -> void:
	_sim = TrainSim.new(_route, TrainSim.Mode.EASY)
	_said.clear()
	_step(6.0)
	_check(_said.size() == 1 and _said[0].kind == &"start" and _said[0].station == 0, "the first station is named at the start")
	var time := 0.0
	var most := 0
	var sum := 0.0
	var steps := 0
	var worst_usec := 0
	var used := 0
	while not _sim.trip_finished and time < 1200.0:
		if _sim.can_close_doors() or _sim.can_open_doors():
			_sim.press_doors()
		_sim.set_go(_sim.doors == TrainSim.Doors.CLOSED and _sim.distance_to_stop() > 250.0)
		_sim.step(DT)
		var before := Time.get_ticks_usec()
		_sound.update_from(_sim, (steps / 300) % 3, DT)
		var took := Time.get_ticks_usec() - before
		used += took
		worst_usec = maxi(worst_usec, took)
		# Only the loops: a short sound cannot end here, because this runs faster than real time.
		var playing := 0
		for player in _sound._players:
			playing += int(player.playing)
		most = maxi(most, playing)
		sum += playing
		steps += 1
		time += DT
		if steps % 60 == 0:
			await process_frame
	_check(_sim.trip_finished, "the trip ends after %d s" % time)

	var expected: Array[String] = ["start 0"]
	for i in range(1, 9):
		expected.append_array(["doors %d" % (i - 1), "next %d" % i, "arrive %d" % i])
	var heard: Array[String] = []
	var right := true
	for item in _said:
		heard.append("%s %d" % [item.kind, item.station])
		var stop: float = _route.stations[item.station].stop_m
		match item.kind:
			&"doors":
				right = right and item.doors == TrainSim.Doors.CLOSING and item.speed == 0.0
			&"next":
				right = right and item.speed >= 3.0 and stop - item.m > 350.0
			&"arrive":
				right = right and item.speed > 0.0 and stop - item.m < 125.0 and stop - item.m > 60.0
	_check(heard == expected, "each announcement is made once and in order (%d)" % heard.size())
	if heard != expected:
		print(heard)
	_check(right, "each announcement comes at the right moment")
	print("INFO loops at once: most %d, average %.1f; update %.0f us on average, worst %d us" % [most, sum / steps, float(used) / steps, worst_usec])
	_check(most <= 12 and sum / steps < 9.5, "few loops play at once")


## The end of the line, the turnback and the first stations northbound.
func _loop() -> void:
	var map := LineMap.new(RouteData.load_default())
	var line := TrainSim.new(_route, TrainSim.Mode.EASY)  # the train as the main line sees it
	_sim = line
	_sound.set_leg(map, LineMap.Leg.SOUTH)
	_sound.set_trip(8.0, TripSetup.Weather.CLEAR)
	line.next_station = 8
	line.position_m = _route.stations[8].stop_m - 200.0
	line.doors = TrainSim.Doors.CLOSED
	_said.clear()
	var say := func(seconds: float) -> void:
		for i in ceili(seconds / DT):
			_sound.update_from(_sim, 0, DT)
	line.speed = 8.0
	say.call(0.1)
	line.position_m += 100.0
	say.call(6.0)
	line.speed = 0.0
	line.position_m = _route.stations[8].stop_m
	line.doors = TrainSim.Doors.OPENING
	say.call(0.1)
	line = TrainSim.new(_route, TrainSim.Mode.EASY)
	_sim = line
	line.next_station = 8
	line.position_m = _route.stations[8].stop_m
	_sound.set_leg(map, LineMap.Leg.TAIL_SOUTH)
	say.call(12.0)
	line.doors = TrainSim.Doors.CLOSED
	line.speed = 8.0
	say.call(10.0)
	_sound.set_leg(map, LineMap.Leg.CROSS_SOUTH)
	say.call(10.0)
	line.speed = 0.0
	_sound.set_leg(map, LineMap.Leg.NORTH)
	say.call(2.0)
	line.doors = TrainSim.Doors.OPEN
	say.call(8.0)
	line.doors = TrainSim.Doors.CLOSED
	line.next_station = 0
	line.speed = 8.0
	say.call(8.0)
	var kinds := _said.map(func(item: Dictionary) -> String: return "%s %d" % [item.kind, item.station])
	var whole := true
	for sound: String in ["next_0", "arrive_0", "start_north_1", "start_north_8", "ends_here"]:
		whole = whole and _sound._sounds.has(StringName("voice/" + sound)) and _sound._sounds[StringName("voice/" + sound)] != null
	_check(whole and kinds == ["arrive 8", "ends 8", "start 8", "next 0"], "announcements at the turnback and northbound %s" % [kinds])
	_sound.set_leg(map, LineMap.Leg.SOUTH)
	_sound.set_trip(8.0, TripSetup.Weather.CLEAR)


## Waits for the sound thread, which starts and stops the players.
func _pause() -> void:
	_sim = TrainSim.new(_route, TrainSim.Mode.EASY)
	_step(1.5)
	_sound.set_horn(true)
	await create_timer(0.2).timeout
	var horn: AudioStreamPlayer = _sound.get_node("horn")
	var voice: AudioStreamPlayer = _sound.get_node("voice")
	var street: AudioStreamPlayer = _sound.get_node("street")
	_check(horn.playing and voice.playing and street.playing, "horn, voice and street play before the pause")
	_sound.set_running(false)
	await create_timer(0.2).timeout
	var heard := voice.get_playback_position()
	var said := _said.size()
	_step(3.0)
	await create_timer(0.3).timeout
	var quiet := true
	for child in _sound.get_children():
		quiet = quiet and (child == _sound.get_node("music") or not (child as AudioStreamPlayer).playing or (child as AudioStreamPlayer).stream_paused)
	_check(quiet and not horn.playing and voice.get_playback_position() == heard and _said.size() == said, "a pause holds every sound and ends the horn")
	_sound.set_running(true)
	await create_timer(0.3).timeout
	_check(voice.get_playback_position() > heard, "the announcement goes on after the pause")


func _views() -> void:
	_sim = TrainSim.new(_route, TrainSim.Mode.REALISTIC)
	_sim.press_doors()
	_step(4.0)
	_sim.set_notch(4)
	_step(16.0)
	var gains: Array[PackedFloat32Array] = []
	var walls: Array[float] = []
	for view in 3:
		_step(1.0, view)
		gains.append(_sound._gains.duplicate())
		var bus := AudioServer.get_bus_index(&"Outside")
		walls.append((AudioServer.get_bus_effect(bus, 0) as AudioEffectLowPassFilter).cutoff_hz if AudioServer.is_bus_effect_enabled(bus, 0) else 20000.0)
	_check(gains[2][Soundscape.Loop.MOTOR] > gains[0][Soundscape.Loop.MOTOR] * 1.4 and gains[0][Soundscape.Loop.WIND] > gains[2][Soundscape.Loop.WIND]
			and gains[1][Soundscape.Loop.STREET] > gains[0][Soundscape.Loop.STREET] * 1.5 and walls[1] > walls[0] and walls[0] > walls[2],
			"cab, saloon and outside sound different")
	var slow := _sound._pitches[Soundscape.Loop.MOTOR]
	var speed := _sim.speed
	_step(4.0)
	_check(is_equal_approx(_sound._pitches[Soundscape.Loop.MOTOR] / slow, _sim.speed / speed), "motor pitch is in step with the speed")


func _missed() -> void:
	_sim = TrainSim.new(_route, TrainSim.Mode.REALISTIC)
	_step(4.0)
	_sim.press_doors()
	_step(4.0)
	_said.clear()
	_sim.set_notch(2)
	while _sim.next_station < 2 and _sim.position_m < 1000.0:
		_step(DT)
	_step(6.0)
	var kinds := _said.map(func(item: Dictionary) -> String: return "%s %d" % [item.kind, item.station])
	_check(kinds == ["next 1", "arrive 1", "next 2"], "after a missed station the next one is announced %s" % [kinds])


func _weather() -> void:
	_sound.set_trip(8.0, TripSetup.Weather.RAIN)
	_step(2.0)
	var rain: AudioStreamPlayer = _sound.get_node("rain_roof")
	_check(rain.playing, "rain is heard on the roof")
	_step(3.0, 1)
	_check(_sound.get_node("rain_open").playing and not rain.playing, "outside the rain falls in the open")
	_sound.set_rain(0.0)
	_step(3.0, 1)
	_check(not _sound.get_node("rain_open").playing, "the rain stops with set_rain")
	_sound.thunder(1.0)
	_check(_sound.get_node("thunder").playing, "thunder can be called for a flash")
	_sound.set_trip(22.0, TripSetup.Weather.CLEAR)
	_check(_sound.get_node("birds").stream.resource_path.ends_with("crickets.ogg"), "crickets sing at night")
