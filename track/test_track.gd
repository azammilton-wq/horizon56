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
	print("INFO built in %.0f ms" % ((Time.get_ticks_usec() - start) / 1000.0))
	_test_parts(route, track)
	_test_cost(route, track)
	_test_clearance(route, track)
	_test_doors()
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
	_check(track.find_children("Station*", "Node3D", false, false).size() == 9, "9 stations built")
	var shadows := false
	var unlimited := 0
	for node: GeometryInstance3D in _geometry(track):
		shadows = shadows or node.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		unlimited += 1 if node.visibility_range_end <= 0.0 else 0
	_check(not shadows, "nothing casts shadows")
	_check(unlimited == 1, "everything but the ground has a visibility range")
	var on_platform := false
	for item in track.signals:
		for station in route.stations:
			on_platform = on_platform or (item.at_m >= station.platform_start_m and item.at_m <= station.platform_end_m)
	_check(track.signals.size() >= 17 and not on_platform, "%d signals, none on a platform" % track.signals.size())
	_check(not track.signals[-1].proceed, "the signal after the last station is red")


## Draw calls and vertices within visibility range, without counting what the camera's
## view cuts away, so the real numbers are lower.
func _test_cost(route: RouteData, track: Track) -> void:
	var materials := {}
	var total := 0
	var list := []
	for node: GeometryInstance3D in _geometry(track):
		var mesh := _mesh_of(node)
		var count := _vertices(mesh)
		total += count
		for i in mesh.get_surface_count():
			materials[mesh.surface_get_material(i)] = true
		var many: int = node.multimesh.instance_count if node is MultiMeshInstance3D else 1
		list.append([node, count * many, mesh.get_surface_count()])
	_check(materials.size() <= 3, "%d materials" % materials.size())
	var worst_draws := 0
	var worst_vertices := 0
	var m := 0.0
	while m <= route.total_length:
		var eye := route.transform_at(m)
		var draws := 0
		var vertices := 0
		for item: Array in list:
			var node: GeometryInstance3D = item[0]
			var away := node.global_position.distance_to(eye.origin)
			var ahead := -(eye.affine_inverse() * node.global_position).z > -node.get_aabb().size.length() / 2.0
			if node.visibility_range_end <= 0.0 or (away < node.visibility_range_end and ahead):
				draws += item[2]
				vertices += item[1]
		worst_draws = maxi(worst_draws, draws)
		worst_vertices = maxi(worst_vertices, vertices)
		m += 50.0
	print("INFO %d vertices stored" % total)
	_check(worst_draws <= 80, "at most %d draw calls ahead of the train" % worst_draws)
	_check(worst_vertices <= 150000, "at most %d vertices ahead of the train" % worst_vertices)


## No corner of any mesh may be inside the space of a car on the player's track.
func _test_clearance(route: RouteData, track: Track) -> void:
	var inside := 0
	var edge := INF
	for node in _geometry(track):
		if node.name == "Ground":
			continue
		var mesh := _mesh_of(node)
		var frames: Array[Transform3D] = [node.global_transform]
		if node is MultiMeshInstance3D:
			frames.clear()
			for i in node.multimesh.instance_count:
				frames.append(node.global_transform * node.multimesh.get_instance_transform(i))
				if node.name.begins_with("Sleepers"):
					break
		for frame in frames:
			var at := _chainage_near(route, frame.origin)
			for i in mesh.get_surface_count():
				var points: PackedVector3Array = mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
				for p in points:
					var world := frame * p
					var y := world.y - route.rail_height
					if y < 0.05 or y > CAR_TOP + 0.1:
						continue
					var x := _offset(route, world, at)
					edge = minf(edge, absf(x))
					if absf(x) < CLEAR_X:
						inside += 1
	_check(inside == 0 and edge < 2.0, "nothing stands in the way of the train, nearest part at %.2f m" % edge)
	_check(StationBuilder.EDGE > HALF_CAR and StationBuilder.EDGE < HALF_CAR + 0.15,
			"platform gap %.3f m" % (StationBuilder.EDGE - HALF_CAR))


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
