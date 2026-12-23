extends SceneTree
## Checks the city data and meshes. Run headless.

## Most draw calls and triangles for each graphics level, without shadows.
const BUDGET := [[400, 450000], [500, 800000], [600, 1100000], [700, 1250000]]

var _failed := false


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var route := RouteData.load_default()
	var city := City.new()
	root.add_child(city)
	var started := Time.get_ticks_msec()
	city.build(route)
	var took := Time.get_ticks_msec() - started
	check(took < 4000, "city builds in %d ms" % took)
	check(not city.info.is_empty(), "data file reads")
	check(city.credit.contains("OpenStreetMap contributors"), "credit is in the data")
	var size := FileAccess.get_file_as_bytes(City.DATA).size()
	check(size < 12000000, "data file is %.1f MB" % (size / 1e6))
	_check_route()
	_check_clearance(city, route)
	_check_models(city)
	for level in 4:
		city.set_quality(level)
		_check_budget(city, route, level)
	_check_same_twice(city, route)
	_check_landmarks(city)
	quit(1 if _failed else 0)


func check(ok: bool, title: String) -> void:
	print("PASS " if ok else "FAIL ", title)
	_failed = _failed or not ok


## The data only fits the line it was made for.
func _check_route() -> void:
	var data := FileAccess.get_file_as_bytes(City.DATA)
	var info: Dictionary = JSON.parse_string(data.slice(8, 8 + data.decode_u32(4)).get_string_from_utf8())
	var json: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/route.json"))
	var same: bool = json.stations.size() == info.route.stops.size() and json.curvature.size() == info.route.curvature.size() \
			and json.total_length_m == info.route.length
	if same:
		for i in json.stations.size():
			same = same and json.stations[i].stop_m == info.route.stops[i]
		for i in json.curvature.size():
			for k in 2:
				same = same and is_equal_approx(json.curvature[i][k], info.route.curvature[i][k])
	check(same, "city was made for this route.json (else run tools/city/make_city.py)")


## Every triangle near the line, in every chunk, against the clearance.
func _check_clearance(city: City, route: RouteData) -> void:
	check(city.info.nearest_m.station >= 14.0 and city.info.nearest_m.line >= 9.0,
			"nearest outlines: %.2f m at stations, %.2f m elsewhere" % [city.info.nearest_m.station, city.info.nearest_m.line])
	var near := {}  # game position every 5 m, to find the chainage of a point quickly
	for i in range(-120, 1260):
		var p := route.transform_at(i * 5.0).origin
		var key := Vector2i(floori(p.x / 25.0), floori(p.z / 25.0))
		if not near.has(key):
			near[key] = []
		near[key].append(i * 5.0)
	var worst := INF
	var count := 0
	for view: MeshInstance3D in city.find_children("Solid", "MeshInstance3D", true, false):
		var origin := view.global_position
		var arrays := view.mesh.surface_get_arrays(0)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var cuts: PackedByteArray = arrays[Mesh.ARRAY_CUSTOM0]
		for i in points.size():
			if cuts.decode_half(i * 8 + 4) == 0.0:
				continue  # not a building
			var gap := _gap(points[i] + origin, near, route)
			if gap < 200.0:
				count += 1
				worst = minf(worst, gap)
	check(count > 1000 and worst >= 0.0, "%d building corners near the line, all outside the clearance by %.2f m" % [count, worst])
	worst = INF
	count = 0
	# The headless renderer keeps no copies, so read them from the file.
	var data := FileAccess.get_file_as_bytes(City.DATA)
	var blocks := 8 + data.decode_u32(4)
	for chunk: Dictionary in city.info.chunks:
		for part: Dictionary in chunk.parts:
			var kind: String = city.info.kinds[part.kind]
			if not (kind.begins_with("balcony") or kind.begins_with("window") or kind.begins_with("shop")):
				continue
			var out := 1.1 if kind.begins_with("balcony") else 1.0 if kind == "shop_open" else 0.55
			var copies := city._block(data, blocks, part.block).to_float32_array()
			for i in range(0, copies.size(), 20):
				var at := Vector3(copies[i + 3] + chunk.origin[0], 0, copies[i + 11] + chunk.origin[1])
				var right := Vector3(copies[i], 0, copies[i + 8])
				var normal := Vector3(copies[i + 2], 0, copies[i + 10])
				for x: float in [-1.6, 1.6]:
					var gap := _gap(at + right * x + normal * out, near, route)
					if gap < 200.0:
						count += 1
						worst = minf(worst, gap)
	check(count > 1000 and worst >= 0.0, "%d balcony and window corners keep clear by %.2f m" % [count, worst])


## Metres outside the clearance, or a large number for points far away.
func _gap(p: Vector3, near: Dictionary, route: RouteData) -> float:
	var key := Vector2i(floori(p.x / 25.0), floori(p.z / 25.0))
	var best := INF
	var found := 0.0
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			for m: float in near.get(key + Vector2i(dx, dz), []):
				var q := route.transform_at(m).origin
				var d := Vector2(p.x - q.x, p.z - q.z).length_squared()
				if d < best:
					best = d
					found = m
	if best == INF:
		return INF
	for i in 2:
		var rail := route.transform_at(found)
		found += (p - rail.origin).dot(-rail.basis.z)
	var here := route.transform_at(found)
	var side := (p - here.origin).dot(here.basis.x)
	var need := 9.0
	for station in route.stations:
		if found > station.platform_start_m - 13.0 and found < station.platform_end_m + 13.0:
			need = 14.0
	return maxf(-side, side - Track.TRACK_SPACING) - need


func _check_models(city: City) -> void:
	var bad := PackedStringArray()
	for view: MultiMeshInstance3D in city.find_children("*", "MultiMeshInstance3D", true, false):
		if view.multimesh.mesh == null or view.multimesh.mesh.get_surface_count() == 0:
			bad.append(view.name)
	check(bad.is_empty(), "every part has a model %s" % ", ".join(bad))
	check(not city.get_tree().get_nodes_in_group("ultra_only").is_empty(), "extras are in the group ultra_only")


## Draw calls and triangles that a camera at each place can see, before hiding by walls.
## Frustum tests on whole chunks give an upper limit.
func _check_budget(city: City, route: RouteData, level: int) -> void:
	var camera := Camera3D.new()
	camera.far = 1500.0
	root.add_child(camera)
	var most := {"calls": 0, "triangles": 0, "calls_at": "", "triangles_at": ""}
	for m in range(100, 5400, 100):
		var rail := route.transform_at(m)
		for view: String in ["cab", "passenger left", "passenger right", "outside"]:
			var turn := {"cab": 0.0, "passenger left": 70.0, "passenger right": -70.0, "outside": -28.0}[view] as float
			camera.fov = 50.0 if view == "outside" else 58.0
			var basis := rail.basis * Basis(Vector3.UP, deg_to_rad(turn))
			camera.global_transform = Transform3D(basis, rail * Vector3(0, 2.6, 0) + (basis.z * 34.0 + Vector3.UP * 7.0 if view == "outside" else Vector3.ZERO))
			var planes := _planes(camera, 2.0)
			var calls := 0
			var triangles := 0
			for chunk in city._chunks:
				if absf(chunk.middle_m - m) >= City.VIEW_M:
					continue
				for child: GeometryInstance3D in chunk.node.get_children():
					if not child.visible or level < 3 and child.is_in_group("ultra_only"):
						continue
					var box := child.global_transform * child.get_aabb()
					var far := camera.global_position.distance_to(box.get_center())
					if child.visibility_range_end > 0.0 and far > child.visibility_range_end or far < child.visibility_range_begin:
						continue
					if not _sees(planes, box):
						continue
					var mesh: Mesh = child.multimesh.mesh if child is MultiMeshInstance3D else child.mesh
					var copies: int = child.multimesh.instance_count if child is MultiMeshInstance3D else 1
					calls += mesh.get_surface_count()
					triangles += _triangles(mesh) * copies
			if calls > most.calls:
				most.calls = calls
				most.calls_at = "%s at %d m" % [view, m]
			if triangles > most.triangles:
				most.triangles = triangles
				most.triangles_at = "%s at %d m" % [view, m]
	camera.queue_free()
	var title: String = GraphicsQuality.NAMES[level]
	check(most.calls <= BUDGET[level][0], "%s: at most %d draw calls (%s)" % [title, most.calls, most.calls_at])
	check(most.triangles <= BUDGET[level][1], "%s: at most %d triangles (%s)" % [title, most.triangles, most.triangles_at])


var _counted := {}


func _triangles(mesh: Mesh) -> int:
	if not _counted.has(mesh):
		var sum := 0
		for i in mesh.get_surface_count():
			sum += mesh.surface_get_array_index_len(i) / 3
		_counted[mesh] = sum
	return _counted[mesh]


## The side planes of the picture. A headless run has no picture, so they are worked out here.
func _planes(camera: Camera3D, aspect: float) -> Array[Plane]:
	var frame := camera.global_transform
	var up := tan(deg_to_rad(camera.fov) / 2.0)
	var right := up * aspect
	var list: Array[Plane] = []
	for way: Vector3 in [Vector3(-1, 0, right), Vector3(1, 0, right), Vector3(0, -1, up), Vector3(0, 1, up)]:
		# Points inside satisfy way . p <= 0 in camera space.
		var normal := (frame.basis * way).normalized()
		list.append(Plane(normal, normal.dot(frame.origin)))
	return list


func _sees(planes: Array[Plane], box: AABB) -> bool:
	for plane in planes:
		if plane.distance_to(box.get_support(-plane.normal)) > 0.0:
			return false
	return true


func _check_same_twice(city: City, route: RouteData) -> void:
	var other := City.new()
	root.add_child(other)
	other.build(route)
	check(_digest(city) == _digest(other), "two builds give the same city")
	other.queue_free()


func _digest(city: City) -> int:
	var sum := 0
	for view: MeshInstance3D in city.find_children("*", "MeshInstance3D", true, false):
		sum = hash([sum, view.mesh.get_aabb(), view.mesh.surface_get_array_len(0)])
	for view: MultiMeshInstance3D in city.find_children("*", "MultiMeshInstance3D", true, false):
		sum = hash([sum, view.multimesh.instance_count, view.multimesh.get_aabb()])
	return sum


func _check_landmarks(city: City) -> void:
	var names := PackedStringArray()
	for place: Dictionary in city.info.landmarks:
		names.append(place.name)
	for wanted: String in ["Mirpur 10 circle", "Sher-e-Bangla National Cricket Stadium", "Election Commission Bhaban"]:
		check(wanted in names, "landmark in place: " + wanted)
