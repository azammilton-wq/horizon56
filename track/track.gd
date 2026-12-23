class_name Track
extends Node3D
## Builds everything along the line that does not move.
##
## Across the track, x = 0 is the centreline of the player's track, which is the left one
## of two. The other track is at x = TRACK_SPACING. Heights are measured from the rail top.

const TRACK_SPACING := 4.4
const MIDDLE := TRACK_SPACING / 2.0

const CHUNK_M := 150.0
const RING_M := 5.0
## The line is drawn past both ends of the driven track.
const BEFORE_M := 300.0
const AFTER_M := 750.0
const PIER_EVERY_M := 30.0
const POLE_EVERY_M := 37.5
const SLEEPER_EVERY_M := 0.75

## Each part disappears at this distance from its centre.
const STRUCTURE_RANGE := 1000.0
const DETAIL_RANGE := 400.0
const SLEEPER_RANGE := 260.0

const BASE_Y := -0.28  # track slab
const PARAPET_Y := 0.75
const DECK_LEFT := -2.75
const DECK_RIGHT := TRACK_SPACING - DECK_LEFT
const GIRDER_Y := -2.3
const CONTACT_WIRE_Y := 5.0
const CARRIER_WIRE_Y := 5.9
const SIGN_X := -2.3  # signals and boards beside the player's track

const CONCRETE := Color(0.66, 0.65, 0.62)
const CONCRETE_DARK := Color(0.5, 0.49, 0.47)
const SLAB := Color(0.56, 0.55, 0.53)
const SLEEPER := Color(0.4, 0.39, 0.38)
const RAIL_TOP := Color(0.78, 0.79, 0.8)
const RAIL_SIDE := Color(0.36, 0.27, 0.22)
const STEEL := Color(0.45, 0.48, 0.5)
const WIRE := Color(0.16, 0.16, 0.17)
const ROAD := Color(0.27, 0.27, 0.28)
const BLACK := Color(0.05, 0.05, 0.06)
const WHITE := Color(0.95, 0.95, 0.93)
const RED := Color(0.85, 0.08, 0.07)
const YELLOW := Color(0.98, 0.78, 0.08)
const GREEN := Color(0.1, 0.9, 0.35)

## Signals beside the player's track: at_m and proceed (green, otherwise red).
var signals: Array[Dictionary] = []

var _route: RouteData
var _paint: StandardMaterial3D
var _glow: StandardMaterial3D
var _font: Font


func build(route: RouteData) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_route = route
	_font = load("res://track/fonts/HindSiliguri-SemiBold.ttf")
	_paint = _new_material()
	_glow = _new_material()
	_glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	signals = _place_signals()

	_add_ground()
	var sleeper := _sleeper_mesh()
	var start := -BEFORE_M
	while start < route.total_length + AFTER_M - 1.0:
		_add_chunk(start, start + CHUNK_M, sleeper)
		start += CHUNK_M
	var station := StationBuilder.new(route, _paint, _glow, _font)
	for i in route.stations.size():
		add_child(station.build(i))


## Shows a mesh up to `distance` metres away.
static func limit_range(node: GeometryInstance3D, distance: float) -> void:
	node.visibility_range_end = distance
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _new_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	material.roughness = 1.0
	return material


func _place_signals() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	var count := _route.stations.size()
	for i in count:
		var here := _route.stations[i]
		list.append({"at_m": here.platform_end_m + 6.0, "proceed": i < count - 1})
		if i == count - 1:
			break
		var ahead: float = _route.stations[i + 1].platform_start_m
		if ahead - here.platform_end_m > 500.0:
			list.append({"at_m": roundf((ahead + here.platform_end_m) / 2.0), "proceed": true})
		list.append({"at_m": ahead - 60.0, "proceed": true})
	return list


func _add_chunk(from_m: float, to_m: float, sleeper: Mesh) -> void:
	var origin := _route.transform_at((from_m + to_m) / 2.0).origin
	var solid := MeshBatch.new(origin)
	var glow := MeshBatch.new(origin)
	var detail := MeshBatch.new(origin)
	var rings := _rings(from_m, to_m)
	solid.sweep(rings, _deck_strips() + _rail_strips(0.0) + _rail_strips(TRACK_SPACING))
	for part in _outside_platforms(from_m, to_m):
		solid.sweep(_rings(part.x, part.y), _parapet_strips())
	_add_piers(solid, from_m, to_m)
	_add_signs(solid, glow, from_m, to_m)
	_add_overhead(detail, rings, from_m, to_m)

	var mesh := ArrayMesh.new()
	solid.add_to(mesh, _paint)
	glow.add_to(mesh, _glow)
	_add_mesh("Line%d" % roundi(from_m), mesh, origin, STRUCTURE_RANGE)
	var overhead := ArrayMesh.new()
	detail.add_to(overhead, _paint)
	_add_mesh("Overhead%d" % roundi(from_m), overhead, origin, DETAIL_RANGE)
	_add_sleepers(sleeper, origin, from_m, to_m)


func _add_mesh(title: String, mesh: Mesh, at: Vector3, distance: float) -> void:
	var node := MeshInstance3D.new()
	node.name = title
	node.mesh = mesh
	node.position = at
	limit_range(node, distance)
	add_child(node)


## Track transforms for sweeping: every RING_M in curves, only the ends of straight parts.
func _rings(from_m: float, to_m: float) -> Array[Transform3D]:
	var list: Array[Transform3D] = [_route.transform_at(from_m)]
	var m := from_m + RING_M
	while m < to_m - 0.01:
		if absf(_route.curvature_at(m - RING_M)) + absf(_route.curvature_at(m)) \
				+ absf(_route.curvature_at(m + RING_M)) > 1e-7:
			list.append(_route.transform_at(m))
		m += RING_M
	list.append(_route.transform_at(to_m))
	return list


## Parts of a chunk that have no platform, as (from, to).
func _outside_platforms(from_m: float, to_m: float) -> Array[Vector2]:
	var parts: Array[Vector2] = []
	var at := from_m
	for station in _route.stations:
		var a: float = station.platform_start_m
		var b: float = station.platform_end_m
		if b <= at or a >= to_m:
			continue
		if a > at:
			parts.append(Vector2(at, a))
		at = minf(b, to_m)
	if at < to_m:
		parts.append(Vector2(at, to_m))
	return parts


func _deck_strips() -> Array:
	var left := DECK_LEFT
	var right := DECK_RIGHT
	return [
		[Vector2(left, BASE_Y), Vector2(right, BASE_Y), SLAB],
		[Vector2(right, BASE_Y), Vector2(right, -0.6), CONCRETE],
		[Vector2(right, -0.6), Vector2(MIDDLE + 2.6, -0.95), CONCRETE_DARK],
		[Vector2(MIDDLE + 2.6, -0.95), Vector2(MIDDLE + 1.9, GIRDER_Y), CONCRETE],
		[Vector2(MIDDLE + 1.9, GIRDER_Y), Vector2(MIDDLE - 1.9, GIRDER_Y), CONCRETE_DARK],
		[Vector2(MIDDLE - 1.9, GIRDER_Y), Vector2(MIDDLE - 2.6, -0.95), CONCRETE],
		[Vector2(MIDDLE - 2.6, -0.95), Vector2(left, -0.6), CONCRETE_DARK],
		[Vector2(left, -0.6), Vector2(left, BASE_Y), CONCRETE],
		[Vector2(-7.0 + MIDDLE, 0.12 - _route.rail_height),
				Vector2(7.0 + MIDDLE, 0.12 - _route.rail_height), ROAD],
	]


func _parapet_strips() -> Array:
	const THICK := 0.2
	var strips := []
	for x: float in [DECK_LEFT, DECK_RIGHT - THICK]:
		var on_left := x < 0.0
		strips.append([Vector2(x, -0.6 if on_left else BASE_Y), Vector2(x, PARAPET_Y), CONCRETE])
		strips.append([Vector2(x, PARAPET_Y), Vector2(x + THICK, PARAPET_Y), CONCRETE])
		strips.append([Vector2(x + THICK, PARAPET_Y), Vector2(x + THICK, BASE_Y if on_left else -0.6),
				CONCRETE])
	return strips


func _rail_strips(centre: float) -> Array:
	var strips := []
	for side: float in [-1.0, 1.0]:
		var x := centre + side * 0.7525  # 1.435 m between the inner faces
		strips.append([Vector2(x - 0.035, BASE_Y), Vector2(x - 0.035, 0.0), RAIL_SIDE])
		strips.append([Vector2(x - 0.035, 0.0), Vector2(x + 0.035, 0.0), RAIL_TOP])
		strips.append([Vector2(x + 0.035, 0.0), Vector2(x + 0.035, BASE_Y), RAIL_SIDE])
	return strips


func _add_piers(batch: MeshBatch, from_m: float, to_m: float) -> void:
	var m := ceilf(from_m / PIER_EVERY_M) * PIER_EVERY_M
	while m < to_m - 0.01:
		var frame := _route.transform_at(m)
		var ground := -_route.rail_height
		batch.box(frame, Vector3(MIDDLE - 2.3, -3.2, -1.1), Vector3(MIDDLE + 2.3, GIRDER_Y, 1.1),
				CONCRETE, true)
		batch.box(frame, Vector3(MIDDLE - 1.0, ground, -0.9), Vector3(MIDDLE + 1.0, -3.2, 0.9),
				CONCRETE)
		m += PIER_EVERY_M


func _add_overhead(batch: MeshBatch, rings: Array[Transform3D], from_m: float, to_m: float) -> void:
	var strips := []
	for x: float in [0.0, TRACK_SPACING]:
		for y: float in [CONTACT_WIRE_Y, CARRIER_WIRE_Y]:
			var low := y
			var high := y + 0.03
			strips.append([Vector2(x - 0.02, low), Vector2(x, high), WIRE])
			strips.append([Vector2(x, high), Vector2(x + 0.02, low), WIRE])
			strips.append([Vector2(x + 0.02, low), Vector2(x - 0.02, low), WIRE])
	batch.sweep(rings, strips)
	var m := ceilf(from_m / POLE_EVERY_M) * POLE_EVERY_M
	while m < to_m - 0.01:
		if not _near_platform(m, 2.0):
			var frame := _route.transform_at(m)
			_add_pole(batch, frame, DECK_LEFT - 0.12, 0.0)
			_add_pole(batch, frame, DECK_RIGHT + 0.12, TRACK_SPACING)
		m += POLE_EVERY_M


## A mast outside the parapet, with an arm that holds both wires of one track.
func _add_pole(batch: MeshBatch, frame: Transform3D, x: float, track_x: float) -> void:
	batch.box(frame, Vector3(x - 0.1, -0.6, -0.1), Vector3(x + 0.1, 6.6, 0.1), STEEL, true)
	for y: float in [CONTACT_WIRE_Y + 0.25, CARRIER_WIRE_Y]:
		batch.box(frame, Vector3(minf(x, track_x), y + 0.03, -0.03),
				Vector3(maxf(x, track_x), y + 0.09, 0.03), STEEL, true)
	batch.box(frame, Vector3(track_x - 0.02, CONTACT_WIRE_Y + 0.02, -0.02),
			Vector3(track_x + 0.02, CARRIER_WIRE_Y, 0.02), STEEL)


func _near_platform(m: float, margin: float) -> bool:
	for station in _route.stations:
		if m > station.platform_start_m - margin and m < station.platform_end_m + margin:
			return true
	return false


func _add_signs(solid: MeshBatch, glow: MeshBatch, from_m: float, to_m: float) -> void:
	for item in signals:
		if item.at_m >= from_m and item.at_m < to_m:
			_add_signal(solid, glow, _route.transform_at(item.at_m), item.proceed)
	for board in _speed_boards():
		if board.x >= from_m and board.x < to_m:
			_add_speed_board(solid, glow, _route.transform_at(board.x), roundi(board.y))
	for station in _route.stations:
		if station.stop_m >= from_m and station.stop_m < to_m:
			_add_stop_marker(solid, glow, station.stop_m)


func _add_signal(solid: MeshBatch, glow: MeshBatch, frame: Transform3D, proceed: bool) -> void:
	solid.box(frame, Vector3(SIGN_X - 0.06, BASE_Y, -0.06), Vector3(SIGN_X + 0.06, 2.2, 0.06), STEEL)
	solid.box(frame, Vector3(SIGN_X - 0.22, 2.2, -0.12), Vector3(SIGN_X + 0.22, 3.5, 0.12), BLACK, true)
	var colors: Array[Color] = [
		GREEN if proceed else GREEN.darkened(0.85),
		YELLOW.darkened(0.85),
		RED.darkened(0.8) if proceed else RED.lightened(0.15),
	]
	for i in 3:
		_disc(glow, frame.translated_local(Vector3(SIGN_X, 3.28 - i * 0.42, 0.13)), 0.15, colors[i])


## Boards stand at every limit change, and after the first station. Next to a platform
## they move clear of it: past the platform end, or just before the platform start.
func _speed_boards() -> Array[Vector2]:
	var first: float = _route.stations[0].platform_end_m + 12.0
	var boards: Array[Vector2] = [Vector2(first, _route.speed_limit_at(first) * 3.6)]
	var change := _route.next_limit_change(first)
	while not change.is_empty():
		var at: float = change.at_m
		var spot := at
		for station in _route.stations:
			if absf(at - station.platform_end_m) < 2.0:
				spot = at + 12.0
			elif absf(at - station.platform_start_m) < 2.0:
				spot = at - 3.0
		boards.append(Vector2(spot, change.limit * 3.6))
		change = _route.next_limit_change(at)
	return boards


func _add_speed_board(solid: MeshBatch, glow: MeshBatch, frame: Transform3D, kmh: int) -> void:
	solid.box(frame, Vector3(SIGN_X - 0.05, BASE_Y, -0.05), Vector3(SIGN_X + 0.05, 1.7, 0.05), STEEL)
	solid.box(frame, Vector3(SIGN_X - 0.42, 1.7, -0.03), Vector3(SIGN_X + 0.42, 2.54, 0.03), STEEL, true)
	var face := frame.translated_local(Vector3(SIGN_X, 2.12, 0.04))
	_disc(glow, face, 0.41, RED)
	_disc(glow, face.translated_local(Vector3(0, 0, 0.01)), 0.33, WHITE)
	glow.text(face.translated_local(Vector3(0, 0, 0.02)), str(kmh), _font,
			0.4 if kmh < 100 else 0.32, BLACK)


## A yellow line across the track where the train front must stop, and a board between
## the tracks just beyond it, so that the driver still sees the board when stopped.
func _add_stop_marker(solid: MeshBatch, glow: MeshBatch, stop_m: float) -> void:
	var frame := _route.transform_at(stop_m)
	solid.box(frame, Vector3(-1.4, BASE_Y, -0.1), Vector3(1.4, BASE_Y + 0.16, 0.1), YELLOW)
	var board := _route.transform_at(stop_m + 4.0)
	solid.box(board, Vector3(MIDDLE - 0.04, BASE_Y, -0.04), Vector3(MIDDLE + 0.04, 1.5, 0.04), STEEL)
	solid.box(board, Vector3(MIDDLE - 0.35, 1.5, -0.03), Vector3(MIDDLE + 0.35, 2.2, 0.03), BLACK, true)
	var face := board.translated_local(Vector3(MIDDLE, 1.85, 0.04))
	glow.quad(face * Vector3(-0.32, -0.32, 0), face * Vector3(-0.32, 0.32, 0),
			face * Vector3(0.32, 0.32, 0), face * Vector3(0.32, -0.32, 0), YELLOW)
	glow.text(face.translated_local(Vector3(0, 0, 0.01)), "STOP", _font, 0.21, BLACK)


## A round plate facing +Z, towards an arriving driver.
func _disc(batch: MeshBatch, frame: Transform3D, radius: float, color: Color) -> void:
	var rim: Array[Vector3] = []
	for i in 12:
		var angle := -TAU * i / 12.0
		rim.append(frame * Vector3(cos(angle) * radius, sin(angle) * radius, 0.0))
	for i in range(1, 10, 2):
		batch.quad(rim[0], rim[i], rim[i + 1], rim[i + 2], color)


func _sleeper_mesh() -> Mesh:
	var batch := MeshBatch.new(Vector3.ZERO)
	batch.box(Transform3D.IDENTITY, Vector3(-1.2, BASE_Y, -0.13), Vector3(1.2, -0.15, 0.13), SLEEPER)
	var mesh := ArrayMesh.new()
	batch.add_to(mesh, _paint)
	return mesh


func _add_sleepers(mesh: Mesh, origin: Vector3, from_m: float, to_m: float) -> void:
	var count := roundi((to_m - from_m) / SLEEPER_EVERY_M)
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.mesh = mesh
	many.instance_count = count * 2
	for i in count:
		var frame := _route.transform_at(from_m + (i + 0.5) * SLEEPER_EVERY_M)
		frame.origin -= origin
		many.set_instance_transform(i * 2, frame)
		many.set_instance_transform(i * 2 + 1, frame.translated_local(Vector3(TRACK_SPACING, 0, 0)))
	var node := MultiMeshInstance3D.new()
	node.name = "Sleepers%d" % roundi(from_m)
	node.multimesh = many
	node.position = origin
	limit_range(node, SLEEPER_RANGE)
	add_child(node)


## Flat land in soft patches of green, wide enough to fade into the fog.
func _add_ground() -> void:
	const CELL := 150.0
	const MARGIN := 2000.0
	var low := Vector3(INF, 0, INF)
	var high := -low
	var m := 0.0
	while m <= _route.total_length:
		var p := _route.transform_at(m).origin
		low = low.min(p)
		high = high.max(p)
		m += 50.0
	var columns := ceili((high.x - low.x + 2.0 * MARGIN) / CELL)
	var rows := ceili((high.z - low.z + 2.0 * MARGIN) / CELL)
	var corner := Vector3(low.x - MARGIN, 0.0, low.z - MARGIN)
	var noise := FastNoiseLite.new()
	noise.seed = 6
	noise.frequency = 0.0025
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for r in rows + 1:
		for c in columns + 1:
			points.append(Vector3(c * CELL, 0.0, r * CELL))
			normals.append(Vector3.UP)
			var shade := noise.get_noise_2d(c * CELL, r * CELL) * 0.5 + 0.5
			colors.append(Color(0.35, 0.44, 0.25).lerp(Color(0.52, 0.53, 0.36), shade))
			if r < rows and c < columns:
				var k := r * (columns + 1) + c
				indices.append_array([k, k + 1, k + columns + 2, k, k + columns + 2, k + columns + 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _paint)
	_add_mesh("Ground", mesh, corner, 0.0)
