extends SceneTree
## godot --headless --script res://track/test_line_map.gd
## Routes, blocks and signals of the loop, as numbers.

const L := LineMap.TRAIN_M

var _failed := 0


func _init() -> void:
	var main := RouteData.load_default()
	var start := Time.get_ticks_usec()
	var map := LineMap.new(main)
	print("INFO made in %.0f ms" % ((Time.get_ticks_usec() - start) / 1000.0))
	for leg: int in LineMap.Leg.values():
		_test_route(map, leg)
		_test_blocks(map, leg)
	_test_joins(map)
	_test_shared(map)
	_test_northbound(map, main)
	_test_old_signals(map, main)
	_test_fouling(map)
	_test_drive(map)
	quit(1 if _failed else 0)


func _check(ok: bool, what: String) -> void:
	print("%s %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_failed += 1


func _name(leg: int) -> String:
	return LineMap.Leg.keys()[leg]


func _test_route(map: LineMap, leg: int) -> void:
	var route := map.route(leg)
	var gap := 0.0
	var turn := 0.0
	var aim := 0.0
	var jolt := 0.0
	var side_force := 0.0
	var climb := 0.0
	var lost := 0.0
	var wrong := 0.0
	var before := route.transform_at(0.0)
	var bend := route.curvature_at(0.5)
	var s := 0.5
	while s <= route.total_length:
		var now := route.transform_at(s)
		gap = maxf(gap, absf(now.origin.distance_to(before.origin) - 0.5))
		turn = maxf(turn, now.basis.z.angle_to(before.basis.z))
		aim = maxf(aim, (now.origin - before.origin).normalized().angle_to(-(now.basis.z + before.basis.z).normalized()))
		climb = maxf(climb, absf(now.origin.y - before.origin.y) / 0.5)
		if s > 1.0 and s < route.total_length - 1.0:
			var k := route.curvature_at(s)
			jolt = maxf(jolt, absf(k - bend))
			bend = k
			side_force = maxf(side_force, absf(k) * pow(route.speed_limit_at(s), 2.0))
			if leg != LineMap.Leg.SOUTH and leg != LineMap.Leg.DEPOT_OUT:
				var seen := wrapf(route.heading_at(s + 1.0) - route.heading_at(s - 1.0), -PI, PI) / 2.0
				wrong = maxf(wrong, absf(seen - k))
		lost = maxf(lost, absf(map.leg_chainage(leg, map.main_chainage(leg, s)) - s))
		before = now
		s += 0.5
	_check(gap < 0.006 and turn < 0.01 and aim < 0.006, "%s has no jump (%.4f m, %.4f rad, aim %.4f)" % [_name(leg), gap, turn, aim])
	# The present main line has 1.59 m/s2 sideways at its limit, on canted track.
	_check(side_force < 1.65 and jolt < 0.0036, "%s curves can be driven (%.2f m/s2 at the limit, step %.5f per m)" % [_name(leg), side_force, jolt])
	_check(lost < 0.01 and wrong < 0.001 and climb < 0.08, "%s chainages, curvature and climb agree (%.4f m, %.5f, %.1f %%)" % [_name(leg), lost, wrong, climb * 100.0])
	_check(map.start_m(leg) >= L or leg == LineMap.Leg.SOUTH or leg == LineMap.Leg.DEPOT_OUT, "%s has room behind the train at the start (%.1f m)" % [_name(leg), map.start_m(leg)])


## Swapping routes must not move any car of a standing train.
func _test_joins(map: LineMap) -> void:
	var pairs: Array[Array] = [[LineMap.Leg.NORTH, LineMap.Leg.DEPOT_IN]]
	for leg: int in LineMap.Leg.values():
		pairs.append([leg, map.next_leg(leg)])
	for pair in pairs:
		var a := map.route(pair[0])
		var b := map.route(pair[1])
		var index: int = a.stations.size() - 1
		if pair[1] == LineMap.Leg.DEPOT_IN:
			index -= 1
		var turned := map.changes_ends(pair[0], pair[1])
		var worst := 0.0
		var twist := 0.0
		var length := 0.0
		for error: float in [-2.0, 0.0, 2.0]:
			var front: float = a.stations[index].stop_m + error
			var on := map.other_end(pair[0], pair[1], front)
			length = maxf(length, absf(map.leg_chainage(pair[0], map.main_chainage(pair[1], on - (L if turned else 0.0))) - front))
			var d := 0.0
			while d <= L:
				var p := a.transform_at(front - d)
				var q := b.transform_at(on - L + d if turned else on - d)
				worst = maxf(worst, p.origin.distance_to(q.origin))
				twist = maxf(twist, p.basis.z.angle_to(-q.basis.z if turned else q.basis.z))
				d += 0.9
			if error == 0.0 and pair[0] != LineMap.Leg.DEPOT_IN and absf(on - map.start_m(pair[1])) > 0.01:
				worst = INF
		_check(worst < 0.003 and twist < 0.0008, "%s to %s: same rails under the train%s (%.4f m, %.5f rad)" % [_name(pair[0]), _name(pair[1]), ", other end" if turned else "", worst, twist])
		_check(length < 0.003, "and the same length of track (%.4f m)" % length)


func _test_blocks(map: LineMap, leg: int) -> void:
	var list := map.blocks(leg)
	var ok: bool = list[0].from_m == 0.0 and absf(list[-1].to_m - map.route(leg).total_length) < 0.001
	for i in list.size():
		ok = ok and list[i].to_m > list[i].from_m and String(list[i].place) != ""
		if i > 0:
			ok = ok and list[i].from_m == list[i - 1].to_m
	_check(ok, "%s blocks follow each other over the whole leg (%d)" % [_name(leg), list.size()])
	var at := -1.0
	var good := true
	for item in map.signals(leg):
		good = good and item.at_m > at and item.block >= 0
		at = item.at_m
		var starts := false
		for block in list:
			if block.id == item.block:
				starts = absf(block.from_m - item.at_m) < 0.001
		good = good and starts
		# Never on a platform, so never beside a stopped train's doors.
		for station in map.route(leg).stations:
			good = good and not (item.at_m > station.platform_start_m and item.at_m < station.platform_end_m)
	_check(good, "%s has %d signals, each at the start of the block it protects" % [_name(leg), map.signals(leg).size()])
	# A train at each stop has its whole length in the block of that stop.
	for station in map.route(leg).stations:
		var front := map.block_at(leg, station.stop_m)
		var rear := map.block_at(leg, station.stop_m - L)
		if front != rear:
			_check(false, "%s: the train at %s stands in one block" % [_name(leg), station.name_en])


## The same id must be the same rails, and tracks that touch must share an id.
func _test_shared(map: LineMap) -> void:
	var samples := {}
	for leg: int in LineMap.Leg.values():
		var route := map.route(leg)
		var s := 1.0
		while s < route.total_length:
			var p := route.transform_at(s).origin
			var cell := Vector2i(roundi(p.x / 4.0), roundi(p.z / 4.0))
			if not samples.has(cell):
				samples[cell] = []
			samples[cell].append([p, map.block_at(leg, s), leg, map.main_chainage(leg, s)])
			s += 2.0
	var bad := {}
	for cell: Vector2i in samples:
		var near: Array = []
		for dx in [-1, 0, 1]:
			for dz in [-1, 0, 1]:
				near += samples.get(cell + Vector2i(dx, dz), [])
		for a: Array in samples[cell]:
			for b: Array in near:
				if a[1] != b[1] and (a[0] as Vector3).distance_to(b[0]) < 3.3 and absf(a[3] - b[3]) < 0.4:
					bad["%s %s / %s %s at %d" % [_name(a[2]), map.place(a[1]), _name(b[2]), map.place(b[1]), roundi(a[3] / 25.0) * 25]] = true
	_check(bad.is_empty(), "tracks closer than two trains side by side share a block %s" % [bad.keys()])


func _test_northbound(map: LineMap, main: RouteData) -> void:
	var north := map.route(LineMap.Leg.NORTH)
	var ok := north.stations.size() == main.stations.size()
	for i in north.stations.size():
		var id := map.station_id(LineMap.Leg.NORTH, i)
		ok = ok and id == main.stations.size() - 1 - i
		var there := main.stations[id]
		var stop: float = there.platform_start_m + there.platform_end_m - there.stop_m
		var train := north.transform_at(north.stations[i].stop_m)
		var seen := main.transform_at(stop)
		var local := seen.affine_inverse() * train.origin
		ok = ok and local.distance_to(Vector3(Track.TRACK_SPACING, 0, 0)) < 0.003 and train.basis.z.angle_to(-seen.basis.z) < 0.001
	_check(ok, "northbound stops at all platforms, on the other track, facing back")
	var limits := true
	var s := 1.0
	while s < north.total_length:
		var m := map.main_chainage(LineMap.Leg.NORTH, s)
		if m > 1.0 and m < main.total_length:
			limits = limits and is_equal_approx(north.speed_limit_at(s), main.speed_limit_at(m)) 
		s += 7.3
	_check(limits, "northbound limits are those of the same places southbound")


func _test_old_signals(map: LineMap, main: RouteData) -> void:
	var track := Track.new()
	track.build(main, false)
	var list := map.signals(LineMap.Leg.SOUTH)
	var same := list.size() == track.signals.size()
	for i in list.size():
		same = same and list[i].id == i and list[i].at_m == track.signals[i].at_m and list[i].station == track.signals[i].station
	_check(same, "the southbound signals stand where they stood")
	track.free()


## A train at a turnback stands clear of the points, and has the signal ahead of it.
func _test_fouling(map: LineMap) -> void:
	for pair: Array in [[LineMap.Leg.TAIL_SOUTH, LineMap.Leg.CROSS_SOUTH], [LineMap.Leg.TAIL_NORTH, LineMap.Leg.CROSS_NORTH]]:
		var stop: float = map.route(pair[0]).stations[0].stop_m
		var on := map.other_end(pair[0], pair[1], stop)
		var ahead: float = map.signals(pair[1])[0].at_m - on
		_check(ahead > 10.0 and ahead < 20.0, "%s starts %.1f m before its signal" % [_name(pair[1]), ahead])
		print("INFO %s: %.0f m to the mark, %.0f m back to the platform" % [_name(pair[0]), stop - map.start_m(pair[0]),
				map.route(pair[1]).stations[0].stop_m - on])


## One lap with the easy mode help only: every leg can be driven to its end.
func _test_drive(map: LineMap) -> void:
	var out: Array[String] = []
	var ok := true
	for leg: int in LineMap.Leg.values():
		var route := map.route(leg)
		var sim := TrainSim.new(route, TrainSim.Mode.EASY)
		sim.position_m = map.start_m(leg)
		sim.doors = TrainSim.Doors.CLOSED
		sim.door_fraction = 0.0
		var errors: Array[float] = []
		sim.station_stopped.connect(func(_i: int, error: float) -> void: errors.append(error))
		# Turnbacks and the depot have a mark instead of a platform.
		sim.mark_reached.connect(func(_i: int) -> void: errors.append(0.0))
		if route.stations.size() > 1:
			sim.next_station = 1
		var time := 0.0
		while time < 900.0 and errors.size() < route.stations.size() - (1 if route.stations.size() > 1 else 0):
			sim.set_go(sim.distance_to_stop() > 20.0)
			if sim.speed == 0.0 and sim.can_open_doors():
				sim.press_doors()
			elif sim.can_close_doors():
				sim.press_doors()
			sim.step(0.1)
			time += 0.1
		var needed := 1 if route.stations.size() == 1 else route.stations.size() - 1
		ok = ok and errors.size() >= needed
		out.append("%s %.0f s" % [_name(leg), time])
	_check(ok, "driven: " + ", ".join(out))
