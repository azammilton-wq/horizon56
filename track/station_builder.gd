class_name StationBuilder
extends RefCounted
## Builds a plain station: a platform on the outside of each track, screen doors, a roof,
## name boards and the hall below the tracks. Heights are measured from the rail top.

const FLOOR_Y := 1.13
const EDGE := 1.55  # from the track centreline; half a car is 1.475
const PLATFORM_WIDTH := 5.0
const SCREEN_EDGE := 1.62
const SCREEN_HEIGHT := 1.15
const SCREEN_THICK := 0.12
const CAR_M := 19.8
const CARS := 6
## Middle of each door from the middle of its car. The same numbers as the train model.
const DOOR_Z: Array[float] = [-7.425, -2.475, 2.475, 7.425]
const DOOR_WIDTH := 1.6
const ROOF_LOW := 6.7
const ROOF_HIGH := 8.4

const STATION_RANGE := 1000.0
const SCREEN_RANGE := 350.0
const SIGN_RANGE := 260.0

const TILE := Color(0.72, 0.71, 0.68)
const WALL := Color(0.8, 0.8, 0.77)
const HALL := Color(0.7, 0.72, 0.72)
const GLASS := Color(0.42, 0.55, 0.6)
const ROOF := Color(0.82, 0.84, 0.85)
const ROOF_UNDER := Color(0.6, 0.62, 0.63)
const COLUMN := Color(0.62, 0.65, 0.66)
const LEAF := Color(0.62, 0.74, 0.78)
const FRAME := Color(0.55, 0.59, 0.61)
const LINE_GREEN := Color("006e34")

var _route: RouteData
var _paint: Material
var _glow: Material
var _font: Font
var _screen: Mesh


func _init(route: RouteData, paint: Material, glow: Material, font: Font) -> void:
	_route = route
	_paint = paint
	_glow = glow
	_font = font
	_screen = _screen_mesh()


func build(index: int) -> Node3D:
	var info := _route.stations[index]
	var length: float = info.platform_end_m - info.platform_start_m
	# Platforms are straight, so one frame at the middle serves the whole station.
	var frame := _route.transform_at((info.platform_start_m + info.platform_end_m) / 2.0)
	var node := Node3D.new()
	node.name = "Station%d" % info.id
	node.transform = frame

	var solid := MeshBatch.new(Vector3.ZERO)
	var signs := MeshBatch.new(Vector3.ZERO)
	for right: bool in [false, true]:
		_add_platform(solid, _side(right), length / 2.0)
		_add_boards(solid, signs, right, length / 2.0, info)
	_add_roof(solid, length / 2.0)
	_add_hall(solid, length / 2.0)

	_add_mesh(node, "Building", solid, _paint, STATION_RANGE)
	_add_mesh(node, "Signs", signs, _glow, SIGN_RANGE)
	var front: float = (info.platform_start_m + info.platform_end_m) / 2.0 - info.stop_m
	_add_screens(node, front, length / 2.0)
	return node


## Distance from the front of a stopped train back to the middle of a screen door.
static func door_offset(car: int, door: int) -> float:
	return (car + 0.5) * CAR_M + DOOR_Z[door]


## A frame in which one platform lies towards +X, with its track centreline at x = 0.
func _side(right: bool) -> Transform3D:
	if right:
		return Transform3D(Basis.IDENTITY, Vector3(Track.TRACK_SPACING, 0, 0))
	return Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)


func _add_platform(batch: MeshBatch, side: Transform3D, half: float) -> void:
	var back := EDGE + PLATFORM_WIDTH
	batch.box(side, Vector3(EDGE, -0.6, -half), Vector3(back, FLOOR_Y, half), TILE, true)
	batch.box(side, Vector3(2.15, FLOOR_Y, -half), Vector3(2.45, FLOOR_Y + 0.01, half), Track.YELLOW)
	batch.box(side, Vector3(back - 0.15, FLOOR_Y, -half), Vector3(back, FLOOR_Y + 1.2, half), WALL)
	for end: float in [-half, half - 0.12]:
		batch.box(side, Vector3(SCREEN_EDGE, FLOOR_Y, end),
				Vector3(back - 0.15, FLOOR_Y + SCREEN_HEIGHT, end + 0.12), FRAME)
	var z := -half + 5.0
	while z < half:
		batch.box(side, Vector3(back - 0.55, FLOOR_Y, z - 0.2), Vector3(back - 0.15, ROOF_LOW, z + 0.2),
				COLUMN)
		batch.box(side, Vector3(-Track.MIDDLE, ROOF_LOW + 0.05, z - 0.12),
				Vector3(back, ROOF_LOW + 0.3, z + 0.12), COLUMN, true)
		z += 15.0


func _add_roof(batch: MeshBatch, half: float) -> void:
	var out := EDGE + PLATFORM_WIDTH + 0.6
	var left := Vector2(-out, ROOF_LOW + 0.3)
	var top := Vector2(Track.MIDDLE, ROOF_HIGH)
	var right := Vector2(Track.TRACK_SPACING + out, ROOF_LOW + 0.3)
	var under := Vector2(0, -0.15)
	var ends: Array[Transform3D] = [
		Transform3D(Basis.IDENTITY, Vector3(0, 0, half + 1.0)),
		Transform3D(Basis.IDENTITY, Vector3(0, 0, -half - 1.0)),
	]
	batch.sweep(ends, [
		[left, top, ROOF], [top, right, ROOF],
		[right, right + under, ROOF], [left + under, left, ROOF],
		[right + under, top + under, ROOF_UNDER], [top + under, left + under, ROOF_UNDER],
	])
	# Gable ends, with a green band like the line's own colour.
	for z: float in [half + 1.0, -half - 1.0]:
		var p: Array[Vector3] = []
		for corner: Vector2 in [left + under, left, top, right, right + under, top + under]:
			p.append(Vector3(corner.x, corner.y, z))
		if z > 0.0:
			batch.quad(p[0], p[1], p[2], p[5], LINE_GREEN)
			batch.quad(p[5], p[2], p[3], p[4], LINE_GREEN)
		else:
			batch.quad(p[5], p[2], p[1], p[0], LINE_GREEN)
			batch.quad(p[4], p[3], p[2], p[5], LINE_GREEN)


## The ticket hall hangs below the tracks, with legs down to the road side.
func _add_hall(batch: MeshBatch, half: float) -> void:
	var out := EDGE + PLATFORM_WIDTH
	var left := -out
	var right := Track.TRACK_SPACING + out
	var here := Transform3D.IDENTITY
	batch.box(here, Vector3(left, -6.9, -half), Vector3(right, -0.6, half), HALL, true)
	batch.box(here, Vector3(left - 0.05, -5.4, -half + 3.0), Vector3(right + 0.05, -3.6, half - 3.0), GLASS)
	batch.box(here, Vector3(left - 0.1, -1.6, -half - 0.05), Vector3(right + 0.1, -1.1, half + 0.05),
			LINE_GREEN, true)
	var z := -half + 5.0
	while z < half:
		for x: float in [left + 0.6, right - 0.6]:
			batch.box(here, Vector3(x - 0.5, -_route.rail_height, z - 0.5), Vector3(x + 0.5, -6.9, z + 0.5),
					Track.CONCRETE)
		z += 24.0


func _add_boards(solid: MeshBatch, signs: MeshBatch, right: bool, half: float, info: Dictionary) -> void:
	var side := _side(right)
	var back := EDGE + PLATFORM_WIDTH
	# On the back wall, facing the train.
	for z: float in [-45.0, -15.0, 15.0, 45.0]:
		var face := side * Transform3D(Basis(Vector3.UP, -PI / 2.0), Vector3(back - 0.62, FLOOR_Y + 2.2, z))
		_add_board(solid, signs, face, info, 4.0)
	# Across the platform, facing an arriving train on that side.
	var turn := Basis.IDENTITY if not right else Basis(Vector3.UP, PI)
	var x := Track.TRACK_SPACING + EDGE + 2.2 if right else -EDGE - 2.2
	var arrive := -half + 1.5 if right else half - 1.5
	var hung := Transform3D(turn, Vector3(x, FLOOR_Y + 3.4, arrive))
	_add_board(solid, signs, hung, info, 3.6)
	for rod: float in [-1.4, 1.4]:
		solid.box(hung, Vector3(rod - 0.03, 0.55, -0.08), Vector3(rod + 0.03, 2.9, -0.02), COLUMN)


func _add_board(solid: MeshBatch, signs: MeshBatch, face: Transform3D, info: Dictionary, width: float) -> void:
	var w := width / 2.0
	solid.box(face, Vector3(-w, -0.55, -0.1), Vector3(w, 0.55, -0.01), LINE_GREEN, true)
	signs.quad(face * Vector3(-w, -0.55, 0), face * Vector3(-w, 0.55, 0), face * Vector3(w, 0.55, 0),
			face * Vector3(w, -0.55, 0), LINE_GREEN)
	signs.text(face.translated_local(Vector3(0, 0.17, 0.01)), info.name_bn, _font, 0.42, Track.WHITE)
	signs.text(face.translated_local(Vector3(0, -0.3, 0.01)), info.name_en, _font, 0.32, Track.WHITE)


## The barrier beside one car: four doors with fixed wall between them. The platform
## lies towards +X.
func _screen_mesh() -> Mesh:
	var batch := MeshBatch.new(Vector3.ZERO)
	var here := Transform3D.IDENTITY
	var x0 := SCREEN_EDGE
	var x1 := SCREEN_EDGE + SCREEN_THICK
	var top := FLOOR_Y + SCREEN_HEIGHT
	var wall_from := -CAR_M / 2.0
	for i in DOOR_Z.size() + 1:
		var last := i == DOOR_Z.size()
		var wall_to: float = CAR_M / 2.0 if last else DOOR_Z[i] - DOOR_WIDTH / 2.0
		batch.box(here, Vector3(x0, FLOOR_Y, wall_from), Vector3(x1, top, wall_to), FRAME)
		batch.box(here, Vector3(x0 - 0.01, FLOOR_Y + 0.35, wall_from + 0.12),
				Vector3(x1 + 0.01, top - 0.12, wall_to - 0.12), GLASS)
		if not last:
			wall_from = wall_to + DOOR_WIDTH
			batch.box(here, Vector3(x0 + 0.03, FLOOR_Y, wall_to), Vector3(x1 - 0.03, top - 0.08, wall_from), LEAF)
	var mesh := ArrayMesh.new()
	batch.add_to(mesh, _paint)
	return mesh


## Screen doors for both platforms. `front` is the train front in station coordinates.
func _add_screens(node: Node3D, front: float, half: float) -> void:
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.mesh = _screen
	many.instance_count = CARS * 2
	for car in CARS:
		var z := front + (car + 0.5) * CAR_M
		var left := _side(false)
		left.origin.z = z
		var right := _side(true)
		right.origin.z = -z  # a train on the other track faces the other way
		many.set_instance_transform(car * 2, left)
		many.set_instance_transform(car * 2 + 1, right)
	var screens := MultiMeshInstance3D.new()
	screens.name = "Screens"
	screens.multimesh = many
	Track.limit_range(screens, SCREEN_RANGE)
	node.add_child(screens)
	# Plain wall between the last door and the end of the platform.
	var batch := MeshBatch.new(Vector3.ZERO)
	var to := front + CARS * CAR_M
	for right: bool in [false, true]:
		for z: Array in [[-half, front], [to, half]]:
			var flip := -1.0 if right else 1.0
			var a := minf(z[0] * flip, z[1] * flip)
			var b := maxf(z[0] * flip, z[1] * flip)
			var x := Track.TRACK_SPACING + SCREEN_EDGE if right else -SCREEN_EDGE - SCREEN_THICK
			batch.box(Transform3D.IDENTITY, Vector3(x, FLOOR_Y, a),
					Vector3(x + SCREEN_THICK, FLOOR_Y + SCREEN_HEIGHT, b), FRAME)
	_add_mesh(node, "ScreenEnds", batch, _paint, SCREEN_RANGE)


func _add_mesh(node: Node3D, title: String, batch: MeshBatch, material: Material, distance: float) -> void:
	var mesh := ArrayMesh.new()
	batch.add_to(mesh, material)
	var part := MeshInstance3D.new()
	part.name = title
	part.mesh = mesh
	Track.limit_range(part, distance)
	node.add_child(part)
