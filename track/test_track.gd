extends SceneTree
## Builds the whole line and checks its size, its parts and the free space for the train.

const HALF_CAR := 1.475
const CAR_TOP := 4.1
## A car end swings about 0.09 m out of line in the tightest curve.
const CLEAR_X := HALF_CAR + 0.05

var _failed := 0


func _initialize() -> void:
	var route := RouteData.load_default()
	var track := Track.new()
	root.add_child(track)
	await process_frame
	var start := Time.get_ticks_usec()
	track.build(route)
	var took := (Time.get_ticks_usec() - start) / 1000.0
	_check(took < 6000.0, "built in %.0f ms" % took)
	_test_parts(route, track)
	_test_cost(route, track)
	_test_clearance(route, track)
	_test_doors()
	_test_door_movement(route, track)
	_test_signals(route, track)
	_test_without_ground(route, track)
	_test_font(route)
	var before := track.get_child_count()
	track.build(route)
	_check(track.get_child_count() == before, "building twice leaves one line")
	track.free()
	quit(1 if _failed else 0)


func _check(ok: bool, what: String) -> void:
	print("%s %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_failed += 1


func _geometry(track: Track) -> Array[Node]:
	return track.find_children("*", "GeometryInstance3D", true, false)


func _mesh_of(node: Node) -> Mesh:
	return node.multimesh.mesh if node is MultiMeshInstance3D else node.mesh


func _vertices(mesh: Mesh) -> int:
	var total := 0
	for i in mesh.get_surface_count():
		total += mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX].size()
	return total


func _test_parts(route: RouteData, track: Track) -> void:
	_check(track.find_children("Station?", "Node3D", false, false).size() == 9, "9 stations built")
	var unlimited: Array[String] = []
	var far_shadows := 0
	for node: GeometryInstance3D in _geometry(track):
		if node.visibility_range_end <= 0.0:
			unlimited.append(node.name)
		if node.visibility_range_begin > 0.0 and node.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			far_shadows += 1
	unlimited.sort()
	_check(", ".join(unlimited) == "Ground, Lamps, Road", "only %s have no visibility range" % ", ".join(unlimited))
	_check(far_shadows == 0, "far versions cast no shadows")
	var on_platform := false
	for item in track.signals:
		for station in route.stations:
			on_platform = on_platform or (item.at_m >= station.platform_start_m and item.at_m <= station.platform_end_m)
	_check(track.signals.size() >= 17 and not on_platform, "%d signals, none on a platform" % track.signals.size())
	_check(not track.signals[-1].proceed, "the signal after the last station is red")
	_check(track.has_node("Pier5490") and track.has_node("Depot-750"), "line and depot branch reach past both ends")


## The city brings its own ground and roads.
func _test_without_ground(route: RouteData, track: Track) -> void:
	track.build(route, false)
	_check(not track.has_node("Ground") and not track.has_node("Road"), "no ground when the city supplies it")
	_check(track.has_node("Station1") and track.has_node("Lamps"), "the line is complete without ground")
	track.build(route)


## Draw calls and triangles within visibility range ahead of the driver. The camera's view
## cuts away more, so the real numbers are lower. Shadows are not counted.
func _test_cost(route: RouteData, track: Track) -> void:
	var materials := {}
	var meshes := {}
	var list := []
	for node: GeometryInstance3D in _geometry(track):
		var mesh := _mesh_of(node)
		if not meshes.has(mesh):
			var triangles := 0
			for i in mesh.get_surface_count():
				materials[mesh.surface_get_material(i)] = true
				triangles += roundi(mesh.surface_get_arrays(i)[Mesh.ARRAY_INDEX].size() / 3.0)
			meshes[mesh] = Vector2i(mesh.get_surface_count(), triangles)
		var many: int = node.multimesh.instance_count if node is MultiMeshInstance3D else 1
		list.append([node, node.global_transform * node.get_aabb().get_center(), meshes[mesh], many])
	var stored := 0
	for mesh: Mesh in meshes:
		stored += _vertices(mesh)
	_check(materials.size() <= 24, "%d materials" % materials.size())
	var worst_draws := 0
	var worst_triangles := 0
	var m := 0.0
	while m <= route.total_length:
		var eye := route.transform_at(m)
		var draws := 0
		var triangles := 0
		for item: Array in list:
			var node: GeometryInstance3D = item[0]
			var middle: Vector3 = item[1]
			var away := middle.distance_to(eye.origin)
			if node.visibility_range_end > 0.0 and (away > node.visibility_range_end or away < node.visibility_range_begin):
				continue
			if -(eye.affine_inverse() * middle).z > -node.get_aabb().size.length() / 2.0:
				draws += item[2].x
				triangles += item[2].y * item[3]
		worst_draws = maxi(worst_draws, draws)
		worst_triangles = maxi(worst_triangles, triangles)
		m += 25.0
	print("INFO %d nodes, %d vertices stored" % [list.size(), stored])
	_check(worst_draws <= 500, "at most %d draw calls ahead of the train" % worst_draws)
	_check(worst_triangles <= 1000000, "at most %d triangles ahead of the train" % worst_triangles)


## No corner of any mesh may be inside the space of a car on the player's track. Shared
## station parts are the same everywhere, so two stations and a stretch of line will do.
func _test_clearance(route: RouteData, track: Track) -> void:
	var inside := {}
	var edge := INF
	for node in _geometry(track):
		var title := String(node.name)
		if title in ["Ground", "Road"]:
			continue
		var parent := String(node.get_parent().name)
		if parent.begins_with("Station") and parent not in ["Station1", "Station6", "Station9"]:
			continue
		var frames: Array[Transform3D] = [node.global_transform]
		if node is MultiMeshInstance3D:
			frames.clear()
			var step := 7 if title.begins_with("Clips") or title.begins_with("Track") else 1
			for i in range(0, node.multimesh.instance_count, step):
				frames.append(node.global_transform * node.get_meta("at")[i])
		var mesh := _mesh_of(node)
		var all := PackedVector3Array()
		for i in mesh.get_surface_count():
			all.append_array(mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX])
		for frame in frames:
			var at := _chainage_near(route, frame.origin)
			var near := route.transform_at(at)
			for p in all:
				var world := frame * p
				var y := world.y - route.rail_height
				if y < 0.05 or y > CAR_TOP + 0.1:
					continue
				# A rough test first, because most corners are far to the side.
				if absf((world - near.origin).dot(near.basis.x)) > 25.0:
					continue
				var x := absf(_offset(route, world, at))
				edge = minf(edge, x)
				if x < CLEAR_X:
					inside[title] = true
	_check(inside.is_empty() and edge < 2.0, "nothing stands in the way of the train, nearest part at %.2f m %s" % [edge, inside.keys()])
	_check(StationBuilder.EDGE > HALF_CAR and StationBuilder.EDGE < HALF_CAR + 0.15,
			"platform gap %.3f m" % (StationBuilder.EDGE - HALF_CAR))
	_check(StationParts.chord_y(6.95) > 6.2 and StationParts.sheet_y(StationParts.ROOF_EDGE) >= 6.85,
			"the roof keeps clear of the outside camera")


## Every screen door opens in front of a train door, and only at the station with the train.
func _test_door_movement(route: RouteData, track: Track) -> void:
	var worst := 0.0
	var narrowest := INF
	for i in route.stations.size():
		var stop: float = route.stations[i].stop_m
		var station: Node3D = track.get_node("Station%d" % route.stations[i].id)
		var sim := TrainSim.new(route, TrainSim.Mode.EASY)
		sim.position_m = stop
		sim.door_fraction = 1.0
		sim.doors = TrainSim.Doors.OPEN
		track.update_from(sim)
		var front: MultiMeshInstance3D = station.get_node("DoorsFront")
		var back: MultiMeshInstance3D = station.get_node("DoorsBack")
		var reach := StationBuilder.DOOR_WIDTH / 2.0
		for car in StationBuilder.CARS:
			for door in StationBuilder.DOOR_Z.size():
				var train := route.transform_at(stop - StationBuilder.door_offset(car, door))
				# The inner edges of the two leaves, seen from the middle of the train door.
				var z: float = StationBuilder.DOOR_Z[StationBuilder.DOOR_Z.size() - 1 - door]
				var a: Vector3 = train.affine_inverse() * (front.global_transform * front.get_meta("at")[car] * Vector3(StationParts.LEAF_X, 1.13, z))
				var b: Vector3 = train.affine_inverse() * (back.global_transform * back.get_meta("at")[car] * Vector3(StationParts.LEAF_X, 1.13, z))
				worst = maxf(worst, absf(a.z + b.z) / 2.0)
				narrowest = minf(narrowest, minf(absf(a.z - b.z), 2.0 * reach))
				if a.x > -1.5 or b.x > -1.5 or a.z < b.z:
					worst = INF  # wrong side, or the leaves run through each other
		if i > 0:
			var before: Node3D = track.get_node("Station%d" % route.stations[i - 1].id)
			if before.get_node("DoorsFront").position.z != 0.0:
				worst = INF  # the doors behind the train must be shut
	_check(worst < 0.03, "open screen doors are centred on the train doors within %.3f m" % worst)
	_check(narrowest >= 1.4, "screen doors open %.2f m wide" % narrowest)
	var sim := TrainSim.new(route, TrainSim.Mode.EASY)
	sim.position_m = route.stations[0].stop_m
	sim.door_fraction = 1.0
	track.update_from(sim)
	var leaf: Node3D = track.get_node("Station1/DoorsFront")
	var open := leaf.position.z
	sim.door_fraction = 0.5
	track.update_from(sim)
	var middle := leaf.position.z
	sim.door_fraction = 0.0
	track.update_from(sim)
	_check(open > middle and middle > 0.0 and leaf.position.z == 0.0, "screen doors follow the train doors")


func _test_signals(route: RouteData, track: Track) -> void:
	var sim := TrainSim.new(route, TrainSim.Mode.EASY)
	sim.position_m = route.stations[0].stop_m
	sim.next_station = 0
	sim.doors = TrainSim.Doors.OPEN
	track.update_from(sim)
	var first := track.signals[0]
	_check(first.aspect == Track.Aspect.RED, "departure signal is red with open doors")
	sim.doors = TrainSim.Doors.CLOSED
	sim.next_station = 1
	track.update_from(sim)
	_check(first.aspect == Track.Aspect.GREEN and first.proceed, "and green once they are closed")
	sim.position_m = first.at_m + 30.0
	track.update_from(sim)
	_check(first.aspect == Track.Aspect.RED, "red again behind the train")
	var second := -1
	for i in track.signals.size():
		if track.signals[i].station == 1:
			second = i
	_check(track.signals[second].aspect == Track.Aspect.RED, "the next departure signal waits for the stop")
	_check(track.signals[second - 1].aspect == Track.Aspect.YELLOW, "the signal before it warns with yellow")
	var lamps: MultiMesh = track.get_node("Lamps").multimesh
	var at: Vector3 = route.transform_at(first.at_m).affine_inverse() * first.lamp.origin
	_check(absf(at.y - LineParts.lamp_height(Track.Aspect.RED)) < 0.01 and lamps.instance_count == track.signals.size(), "the lit lamp is the lower one")


## Screen doors must stand where the train model has its doors.
func _test_doors() -> void:
	const TRAIN_MESH := "res://train/train_mesh.gd"
	if not ResourceLoader.exists(TRAIN_MESH):
		print("INFO no train model, door positions not compared")
		return
	var train: Dictionary = load(TRAIN_MESH).get_script_constant_map()
	_check(train.DOOR_Z == StationBuilder.DOOR_Z and train.CAR_LENGTH == StationBuilder.CAR_M,
			"screen doors line up with the train doors")
	_check(StationBuilder.DOOR_WIDTH >= train.DOOR_HALF * 2.0, "screen doors are as wide as the train doors")
	_check(absf(StationBuilder.FLOOR_Y - train.FLOOR) < 0.03, "platform is level with the train floor")


func _chainage_near(route: RouteData, point: Vector3) -> float:
	var best := 0.0
	var least := INF
	var m := -300.0
	while m <= route.total_length + 800.0:
		var away := route.transform_at(m).origin.distance_squared_to(point)
		if away < least:
			least = away
			best = m
		m += 50.0
	return best


func _offset(route: RouteData, point: Vector3, start: float) -> float:
	var m := start
	var local := Vector3.ZERO
	for i in 4:
		local = route.transform_at(m).affine_inverse() * point
		m -= local.z
	return local.x


func _test_font(route: RouteData) -> void:
	var font: Font = load("res://track/fonts/HindSiliguri-SemiBold.ttf")
	var server := TextServerManager.get_primary_interface()
	var missing := 0
	var joined := 0
	for station in route.stations:
		for words: String in [station.name_bn, station.name_en]:
			var line := TextLine.new()
			line.add_string(words, font, 32)
			var glyphs := server.shaped_text_get_glyphs(line.get_rid())
			for glyph in glyphs:
				if glyph.index == 0 or not glyph.font_rid.is_valid():
					missing += 1
			if words == station.name_bn and glyphs.size() < words.length():
				joined += 1
	_check(missing == 0, "every station name letter is in the font")
	# উত্তরা, মধ্য, দক্ষিণ and পল্লবী contain letters that must join into one shape.
	_check(joined >= 4, "%d Bangla names use joined letters" % joined)
	_check(FileAccess.file_exists("res://track/fonts/OFL.txt") or OS.has_feature("template"), "font licence is present")
