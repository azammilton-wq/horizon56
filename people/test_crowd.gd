extends SceneTree
## Passengers: numbers, places, doors and a whole trip.
## Run: godot --headless --path . --script res://people/test_crowd.gd

const STEP := 1.0 / 20.0

var _failed := 0
var _route: RouteData
var _view: TrainView
var _camera: Camera3D
var _worst := 0.0
var _total := 0.0
var _updates := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_failed += 1


func _run() -> void:
	_route = RouteData.load_default()
	_view = TrainView.new()
	root.add_child(_view)
	_view.setup(_route)
	_camera = Camera3D.new()
	root.add_child(_camera)
	_camera.make_current()
	await process_frame
	_places()
	_numbers()
	for level in 4:
		_trip(level)
	_off_the_mark()
	_events()
	print("%d failed" % _failed)
	quit(1 if _failed > 0 else 0)


func _crowd(level: int, hour: float) -> Crowd:
	var crowd := Crowd.new()
	root.add_child(crowd)
	crowd.build(_route, _view)
	crowd.set_quality(level)
	crowd.set_trip(hour, TripSetup.Weather.CLEAR)
	return crowd


func _update(crowd: Crowd, sim: TrainSim, delta: float) -> void:
	_view.update_from(sim)
	_camera.global_transform = _view.get_node("Car3/Body").global_transform * Transform3D(Basis(Vector3.UP, 0.84), TrainView.PASSENGER_EYE)
	crowd.update_from(sim, delta)


## Places keep clear of each other, of the walls and of the camera.
func _places() -> void:
	var least := INF
	var wide := 0.0
	for car in TrainView.CARS:
		var spots := CrowdPlaces.in_car(car)
		for i in spots.size():
			wide = maxf(wide, absf(spots[i].at.x))
			for k in i:
				if spots[i].kind == CrowdSpot.Kind.SEAT and spots[k].kind == CrowdSpot.Kind.SEAT:
					continue
				least = minf(least, spots[i].at.distance_to(spots[k].at))
	_check(least > 0.38, "places in the train are at least 0.38 m apart (%.2f)" % least)
	_check(wide < TrainMesh.INNER_WIDTH - 0.15, "places in the train are clear of the walls (%.2f)" % wide)
	least = INF
	var spots := CrowdPlaces.on_platform(66.0, true)
	for i in spots.size():
		for k in i:
			least = minf(least, spots[i].at.distance_to(spots[k].at))
	_check(least > 0.44, "places on a platform are at least 0.44 m apart (%.2f)" % least)


func _numbers() -> void:
	var peak := 0
	var riders := 0
	for level in 4:
		var drawn: Array[int] = []
		for hour: float in [6.0, 8.5, 12.0, 23.5]:
			var crowd := _crowd(level, hour)
			var sim := TrainSim.new(_route, TrainSim.Mode.EASY)
			sim.next_station = 3
			sim.position_m = _route.stations[3].stop_m - 300.0
			_update(crowd, sim, 0.02)
			drawn.append(crowd.people.size())
			print("      level %d, %4.1f h: %3d people, %3d on board, %2d waiting" % [level, hour, crowd.people.size(), crowd.on_board, crowd.waiting_at(3)])
			if hour == 8.5:
				peak = crowd.waiting_at(3)
				riders = crowd.on_board
				_check(peak > 35 and riders > 70, "level %d: a busy hour is busy" % level)
			crowd.free()
		_check(drawn[1] > drawn[2] and drawn[2] > drawn[0] and drawn[0] >= drawn[3], "level %d: the crowd follows the hour" % level)
	var a := _crowd(1, 8.5)
	_check(a.waiting_at(0) > 0 and a.waiting_at(99) == 0, "stations far away have waiting passengers too")
	var sim := TrainSim.new(_route, TrainSim.Mode.EASY)
	var shown: Array[int] = []
	for level: int in [3, 0, 2, 1]:
		a.set_quality(level)
		_update(a, sim, 0.02)
		_update(a, sim, 0.02)
		shown.append(a.view.drawn)
	_check(shown.min() > 0 and shown[0] > shown[2] and shown[2] > shown[1], "the level can change during a trip: %s drawn" % [shown])
	a.free()


func _trip(level: int) -> void:
	var crowd := _crowd(level, 8.5)
	var sim := TrainSim.new(_route, TrainSim.Mode.EASY)
	_worst = 0.0
	_total = 0.0
	_updates = 0
	var outside := 0
	var in_door := 0
	var off_floor := 0
	var in_wall := 0
	var close := 0
	var boarded := 0
	var left := 0
	var before := crowd._riders
	var last := TrainSim.Doors.OPEN
	var t := 0.0
	var worst_text := ""
	var wall_text := ""
	var slow_text := ""
	var out_text := ""
	sim.set_go(true)
	while not sim.trip_finished and t < 2000.0:
		sim.step(STEP)
		if sim.can_open_doors() or (sim.can_close_doors() and sim._dwell > 10.0 + 4.0 * (sim.next_station % 3)):
			sim.press_doors()
		_update(crowd, sim, STEP)
		t += STEP
		_updates += 1
		if crowd.spent > _worst:
			_worst = crowd.spent
			slow_text = "%.0f m, doors %d" % [sim.position_m, sim.doors]
		_total += crowd.spent
		if crowd._riders > before:
			boarded += crowd._riders - before
		else:
			left += before - crowd._riders
		before = crowd._riders
		if _updates % 5 != 0 and sim.doors == last:
			continue
		var shut := sim.doors == TrainSim.Doors.CLOSED
		last = sim.doors
		for p in crowd.people:
			var x := p.at.x if p.frame >= 6 else p.at.x * CrowdPlaces.OPEN_SIDE
			if p.frame < 6 and x < 1.95:
				if absf(p.at.z) > 9.7 or x < -1.26 or (shut and x > 1.26):
					outside += 1
					out_text = "%s frame %d door %d step %d does %d" % [p.at, p.frame, p.door, p.step, p.does]
				if absf(p.at.y - CrowdPlaces.FLOOR) > 0.001:
					off_floor += 1
			elif p.frame >= 6:
				if absf(p.at.z) > StationParts.HALF or x > 6.05 or (shut and x < StationParts.EDGE + 0.35):
					outside += 1
					out_text = "%s frame %d door %d step %d does %d" % [p.at, p.frame, p.door, p.step, p.does]
				if absf(p.at.z) < StationParts.STAIR_TOP - 0.05 and absf(p.at.y - CrowdPlaces.FLOOR) > 0.001:
					off_floor += 1
				# Beside a door opening only the screen wall is there.
			if x > 1.30 and x < 1.95 and p.door >= 0:
				@warning_ignore("integer_division")
				var z := p.at.z
				if p.frame >= 6:
					z = (crowd._frames[p.door / 4].affine_inverse() * (crowd._frames[p.frame] * p.at)).z
				if x < 1.5 and absf(z - TrainMesh.DOOR_Z[p.door % 4]) > TrainMesh.DOOR_HALF - 0.18:
					in_wall += 1
					wall_text = "x %.2f z %.2f door %d frame %d does %d step %d" % [x, z, p.door, p.frame, p.does, p.step]
				if shut:
					in_door += 1
					worst_text = "x %.2f door %d does %d" % [x, p.door, p.does]
		if _updates % 30 == 0:
			for i in crowd.people.size():
				var p := crowd.people[i]
				for k in i:
					var q := crowd.people[k]
					if p.frame == q.frame and p.at.distance_squared_to(q.at) < 0.05:
						close += 1
	_check(outside == 0, "level %d: everybody stays on the platform or in the car (%d) %s" % [level, outside, out_text])
	_check(in_door == 0, "level %d: nobody in a doorway with the doors shut (%d) %s" % [level, in_door, worst_text])
	_check(in_wall == 0, "level %d: nobody walks through a door post (%d) %s" % [level, in_wall, wall_text])
	_check(off_floor == 0, "level %d: feet on the floor (%d)" % [level, off_floor])
	_check(boarded > 0 and left > 0, "level %d: %d boarded and %d left on the way" % [level, boarded, left])
	print("      level %d: %d moments of two people closer than 0.22 m; %.0f s, %d people now, next station %d" % [level, close, t, crowd.people.size(), sim.next_station])
	print("      level %d: update %.3f ms on average, %.2f ms at most (%s)" % [level, _total / _updates, _worst, slow_text])
	crowd.free()


## Easy mode opens the doors up to 2 m from the mark, and people still board.
func _off_the_mark() -> void:
	for error: float in [-1.98, 1.98]:
		var crowd := _crowd(2, 8.5)
		var sim := TrainSim.new(_route, TrainSim.Mode.EASY)
		sim.next_station = 3
		sim.doors = TrainSim.Doors.CLOSED
		sim.door_fraction = 0.0
		sim.position_m = _route.stations[3].stop_m + error
		_update(crowd, sim, STEP)
		sim.press_doors()
		var before := crowd._riders
		var boarded := 0
		var in_wall := 0
		for i in 400:
			sim.step(STEP)
			_update(crowd, sim, STEP)
			boarded += maxi(crowd._riders - before, 0)
			before = crowd._riders
			for p in crowd.people:
				if p.door < 0:
					continue
				var at := p.at if p.frame < 6 else crowd._frames[p.door / 4].affine_inverse() * (crowd._frames[p.frame] * p.at)
				var x := absf(at.x)
				if x > 1.30 and x < 1.5 and absf(at.z - TrainMesh.DOOR_Z[p.door % 4]) > TrainMesh.DOOR_HALF - 0.18:
					in_wall += 1
		_check(boarded > 0 and in_wall == 0, "%.2f m off the mark: %d board, %d through a door post" % [error, boarded, in_wall])
		crowd.free()


## A passenger in the doorway and one at the edge, who both go back.
func _events() -> void:
	var crowd := _crowd(2, 8.5)
	var sim := TrainSim.new(_route, TrainSim.Mode.EASY)
	sim.next_station = 3
	sim.doors = TrainSim.Doors.CLOSED
	sim.door_fraction = 0.0
	sim.position_m = _route.stations[3].stop_m
	_update(crowd, sim, STEP)
	for pair: Array in [[&"block_door", &"clear_door", Crowd.BLOCKING_X], [&"near_edge", &"step_back", Crowd.EDGE_X]]:
		crowd.call(pair[0])
		var p: Person = crowd._blocker if pair[0] == &"block_door" else crowd._edge
		var home := p.spot.at if p != null else Vector3.ZERO
		for i in 100:
			_update(crowd, sim, STEP)
		var there := p != null and absf(p.at.x - float(pair[2])) < 0.05
		crowd.call(pair[1])
		for i in 100:
			_update(crowd, sim, STEP)
		_check(there and p.at.distance_to(home) < 0.05, "%s and %s" % [pair[0], pair[1]])
	crowd.free()
