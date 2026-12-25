extends SceneTree
## Passengers on the way north and at the turnbacks.
## Run: godot --headless --path . --script res://people/test_crowd_loop.gd

const STEP := 1.0 / 20.0

class LineSim extends TrainSim:
	var left := INF
	func distance_to_stop() -> float:
		return left

var _failed := 0
var _map: LineMap
var _view: TrainView
var _shadow: LineSim


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_failed += 1


func _run() -> void:
	_map = LineMap.new(RouteData.load_default())
	_view = TrainView.new()
	root.add_child(_view)
	_view.setup(_map.route(LineMap.Leg.NORTH))
	_shadow = LineSim.new(_map.route(0), TrainSim.Mode.EASY)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.make_current()
	await process_frame
	for level: int in [0, 2]:
		_north(level, camera)
		_turnback(level, camera)
	print("%d failed" % _failed)
	quit(1 if _failed > 0 else 0)


## The train as the main line sees it, like Main does it.
func _update(crowd: Crowd, sim: TrainSim, leg: int, camera: Camera3D) -> void:
	_view.update_from(sim)
	camera.global_transform = _view.passenger_transform()
	_shadow.position_m = _map.main_chainage(leg, sim.position_m)
	_shadow.speed = sim.speed
	_shadow.accel = sim.accel
	_shadow.doors = sim.doors
	_shadow.door_fraction = sim.door_fraction
	match leg:
		LineMap.Leg.TAIL_SOUTH:
			_shadow.next_station = 8
		LineMap.Leg.DEPOT_IN:
			_shadow.next_station = 1
		_:
			_shadow.next_station = _map.station_id(leg, mini(sim.next_station, _map.route(leg).stations.size() - 1))
	_shadow.left = sim.distance_to_stop()
	if leg == LineMap.Leg.TAIL_SOUTH or leg == LineMap.Leg.DEPOT_IN:
		_shadow.left = 0.0 if sim.doors != TrainSim.Doors.CLOSED else INF
	crowd.update_from(_shadow, STEP)


func _north(level: int, camera: Camera3D) -> void:
	var north := LineMap.Leg.NORTH
	var crowd := Crowd.new()
	root.add_child(crowd)
	crowd.build(_map.route(0), _view)
	crowd.set_quality(level)
	crowd.set_trip(17.5, TripSetup.Weather.CLEAR)
	crowd.set_leg(_map, north)
	var sim := TrainSim.new(_map.route(north), TrainSim.Mode.EASY)
	sim.ends_trip = false
	_view.setup(_map.route(north))
	_update(crowd, sim, north, camera)
	var at_start := crowd.on_board
	var before := crowd._riders
	var boarded := 0
	var left := 0
	var wrong_side := 0
	var in_wall := 0
	var stops := 0
	var t := 0.0
	while t < 1200.0:
		if sim.can_open_doors():
			stops += 1
			if sim.next_station < 7:
				sim.press_doors()
			else:
				break
		elif sim.can_close_doors() and sim.min_dwell <= sim._dwell - 6.0:
			sim.press_doors()
		sim.set_go(sim.doors == TrainSim.Doors.CLOSED)
		sim.step(STEP)
		t += STEP
		_update(crowd, sim, north, camera)
		boarded += maxi(crowd._riders - before, 0)
		left += maxi(before - crowd._riders, 0)
		before = crowd._riders
		var to_train := _view.get_node("Car1/Body") as Node3D
		for p in crowd.people:
			if p.door >= 0 and sim.doors != TrainSim.Doors.CLOSED:
				var at := p.at if p.frame < 6 else crowd._frames[p.door / 4].affine_inverse() * (crowd._frames[p.frame] * p.at)
				if absf(at.x) > 1.30 and absf(at.x) < 1.5 and absf(at.z - TrainMesh.DOOR_Z[p.door % 4]) > TrainMesh.DOOR_HALF - 0.18:
					in_wall += 1
		if sim.doors == TrainSim.Doors.OPENING:
			for spot in crowd._halt_of(_shadow.next_station).near:
				if spot.taken != null and spot.taken.frame >= 6 and (to_train.global_transform.affine_inverse() * (crowd._frames[spot.taken.frame] * spot.taken.at)).x > -2.0:
					wrong_side += 1
	_check(stops >= 7, "level %d: %d stops northbound in %.0f s" % [level, stops, t])
	_check(boarded > 5 and left > 5, "level %d: %d on board at first, %d boarded and %d left" % [level, at_start, boarded, left])
	_check(wrong_side == 0, "level %d: people wait on the train's left (%d)" % [level, wrong_side])
	_check(in_wall == 0, "level %d: nobody walks through a door post (%d)" % [level, in_wall])
	# Uttara Center is the last stop before the depot. The leg changes as the doors open.
	sim.press_doors()
	sim.step(STEP)
	crowd.set_leg(_map, LineMap.Leg.DEPOT_IN)
	sim.change_route(_map.route(LineMap.Leg.DEPOT_IN), _map.other_end(north, LineMap.Leg.DEPOT_IN, sim.position_m), -1)
	var got := _stand(crowd, sim, LineMap.Leg.DEPOT_IN, camera, 30.0)
	_check(crowd._riders <= 2 and got.on == 0, "level %d: before the depot all leave in 30 s (%d still on, %d got on)" % [level, crowd._riders, got.on])
	sim.doors = TrainSim.Doors.CLOSED
	sim.door_fraction = 0.0
	_stand(crowd, sim, LineMap.Leg.DEPOT_IN, camera, 0.1)
	_check(crowd.on_board == 0, "level %d: nobody rides into the depot" % level)
	crowd.free()


## The turnback behind Agargaon: all get off, an empty train changes ends, new people get on.
func _turnback(level: int, camera: Camera3D) -> void:
	var crowd := Crowd.new()
	root.add_child(crowd)
	crowd.build(_map.route(0), _view)
	crowd.set_quality(level)
	crowd.set_trip(8.5, TripSetup.Weather.CLEAR)
	var leg: int = LineMap.Leg.SOUTH
	crowd.set_leg(_map, leg)
	_view.setup(_map.route(leg))
	var sim := TrainSim.new(_map.route(leg), TrainSim.Mode.EASY)
	sim.ends_trip = false
	sim.next_station = 8
	sim.doors = TrainSim.Doors.CLOSED
	sim.door_fraction = 0.0
	sim.position_m = _map.route(leg).stations[8].stop_m
	_stand(crowd, sim, leg, camera, 0.2)
	var came := crowd._riders
	sim.press_doors()
	sim.step(STEP)
	leg = _change(crowd, sim, leg, LineMap.Leg.TAIL_SOUTH, -1)
	var got := _stand(crowd, sim, leg, camera, 25.0)
	_check(came > 5 and crowd._riders <= 2 and got.on == 0, "level %d: at Agargaon %d of %d are still on after 25 s, %d got on" % [level, crowd._riders, came, got.on])
	sim.press_doors()
	var riding := 0
	var t := 0.0
	while not sim.at_mark() and t < 200.0:
		sim.set_go(true)
		sim.step(STEP)
		_update(crowd, sim, leg, camera)
		if sim.doors == TrainSim.Doors.CLOSED:
			riding = maxi(riding, crowd.on_board)
		t += STEP
	var at_mark := t
	leg = _change(crowd, sim, leg, LineMap.Leg.CROSS_SOUTH, 0)
	t = 0.0
	while t < 200.0 and not (sim.speed == 0.0 and absf(sim.distance_to_stop()) <= sim.tolerance()):
		sim.set_go(true)
		sim.step(STEP)
		_update(crowd, sim, leg, camera)
		riding = maxi(riding, crowd.on_board)
		t += STEP
	_check(at_mark < 200.0 and t < 200.0 and riding == 0, "level %d: the train turns back empty, %.0f s to the mark and %.0f s to the platform" % [level, at_mark, t])
	leg = _change(crowd, sim, leg, LineMap.Leg.NORTH, 0)
	sim.press_doors()
	got = _stand(crowd, sim, leg, camera, 25.0)
	_check(got.on > 3, "level %d: %d people get on for the way north" % [level, got.on])
	crowd.free()


func _change(crowd: Crowd, sim: TrainSim, from: int, to: int, next: int) -> int:
	crowd.set_leg(_map, to)
	_view.setup(_map.route(to))
	sim.change_route(_map.route(to), _map.other_end(from, to, sim.position_m), next)
	return to


func _stand(crowd: Crowd, sim: TrainSim, leg: int, camera: Camera3D, seconds: float) -> Dictionary:
	var on := 0
	for i in ceili(seconds / STEP):
		sim.step(STEP)
		var before := crowd._riders
		_update(crowd, sim, leg, camera)
		on += maxi(crowd._riders - before, 0)
	return {"on": on}
