class_name TrainMesh
extends RefCounted
## Builds the placeholder train meshes from flat panels with vertex colours.
##
## Car space: origin at rail top in the middle of the car, -Z forward, +Y up.
## Up to three surfaces per mesh: outside (lit), inside (unlit, shading is in
## the colours) and glass. Glass is seen from outside only, so looking out of
## the train costs no blending.

const CAR_LENGTH := 19.8
const HALF_BODY := 9.7
const HALF_WIDTH := 1.475
const INNER_WIDTH := 1.36
const BODY_BOTTOM := 0.95
const FLOOR := 1.13
const CEILING := 3.35
const ROOF_EDGE := 3.45
const ROOF_TOP := 3.85
const TOP := 4.1
const BOGIE := 6.9

## Evenly spaced along the whole train, to match the platform screen doors.
const DOOR_Z: Array[float] = [-7.425, -2.475, 2.475, 7.425]
const DOOR_HALF := 0.7
const DOOR_TOP := 3.05
const WINDOW_Z: Array[float] = [-4.95, 0.0, 4.95]
const WINDOW_HALF := 0.9
const WINDOW_LOW := 1.95
const WINDOW_HIGH := 2.85

const CAB_WALL := -8.18
const NOSE_START := -8.85
## Side view of the front, as (z, y), from the bottom to the roof.
const NOSE: Array[Vector2] = [Vector2(-9.86, 0.95), Vector2(-9.9, 1.95), Vector2(-9.5, 3.45), Vector2(-8.85, 3.8)]
const NOSE_HALF := 1.3

const STEEL := Color(0.70, 0.72, 0.74)
const GREEN := Color(0.0, 0.42, 0.27)
const BLACK := Color(0.05, 0.055, 0.06)
const UNDER := Color(0.16, 0.17, 0.18)
const ROOF := Color(0.52, 0.54, 0.56)
const WALL_IN := Color(0.86, 0.88, 0.87)
const FLOOR_IN := Color(0.42, 0.45, 0.47)
const SEAT := Color(0.05, 0.50, 0.34)
const POLE := Color(0.78, 0.80, 0.82)
const LIGHT := Color(1.0, 1.0, 0.97)
const CAB_IN := Color(0.40, 0.43, 0.45)
const DESK := Color(0.17, 0.19, 0.21)
const GLASS := Color(0.07, 0.11, 0.13, 0.62)

enum { OUTSIDE, INSIDE, GLASS_PART }

static var _materials: Array[StandardMaterial3D] = []

var _mirror := false
var _vertices: Array[PackedVector3Array] = [[], [], []]
var _normals: Array[PackedVector3Array] = [[], [], []]
var _colors: Array[PackedColorArray] = [[], [], []]


# --- Parts of the train ---

## A car body. cab_end: -1 cab in front, 1 cab at the back, 0 no cab.
## The closed doors on fixed_door_side (-1 left, 1 right) are part of it.
static func body(cab_end: int, fixed_door_side: int) -> ArrayMesh:
	var m := TrainMesh.new()
	m._mirror = cab_end > 0
	m._body(cab_end != 0)
	for door in DOOR_Z.size():
		for half: int in [-1, 1]:
			m._leaf(fixed_door_side, DOOR_Z[door], half)
	return m.finish()


## The four front (-1) or back (1) door halves of one side, in one mesh.
static func door_halves(side: int, half: int) -> ArrayMesh:
	var m := TrainMesh.new()
	for z in DOOR_Z:
		m._leaf(side, z, half)
	return m.finish()


static func cab() -> ArrayMesh:
	var m := TrainMesh.new()
	m._cab()
	return m.finish()


static func lever() -> ArrayMesh:
	var m := TrainMesh.new()
	m.box(INSIDE, Vector3(-0.015, 0.0, -0.015), Vector3(0.015, 0.14, 0.015), POLE)
	m.box(INSIDE, Vector3(-0.05, 0.14, -0.025), Vector3(0.05, 0.19, 0.025), Color(0.7, 0.08, 0.06))
	return m.finish()


## Two lamps for the front of a cab car, or for the back when at_back is true.
static func lamps(color: Color, at_back: bool) -> ArrayMesh:
	var m := TrainMesh.new()
	m._mirror = at_back
	for side: int in [-1, 1]:
		var x := side * 0.95
		m.quad(INSIDE, Vector3(x - 0.17, 1.62, -9.91), Vector3(x + 0.17, 1.62, -9.91),
				Vector3(x + 0.17, 1.8, -9.915), Vector3(x - 0.17, 1.8, -9.915), Vector3.FORWARD, color)
	return m.finish()


## A raised pantograph that touches the contact wire 5 m above the rails.
static func pantograph() -> ArrayMesh:
	var m := TrainMesh.new()
	m.box(OUTSIDE, Vector3(-0.6, ROOF_TOP - 0.05, -0.5), Vector3(0.6, ROOF_TOP + 0.1, 0.5), UNDER)
	for x: float in [-0.35, 0.35]:
		m._bar(Vector3(x, 3.95, 0.4), Vector3(x, 4.4, -0.55), 0.03)
		m._bar(Vector3(x, 4.4, -0.55), Vector3(x, 4.94, 0.2), 0.025)
	m.box(OUTSIDE, Vector3(-0.8, 4.93, 0.1), Vector3(0.8, 4.98, 0.16), UNDER)
	m.box(OUTSIDE, Vector3(-0.8, 4.93, 0.28), Vector3(0.8, 4.98, 0.34), UNDER)
	return m.finish()


# --- Building ---

func _body(with_cab: bool) -> void:
	var front := NOSE_START if with_cab else -HALF_BODY
	var saloon := CAB_WALL if with_cab else -HALF_BODY + 0.08
	var back := HALF_BODY - 0.08

	var holes: Array[Rect2] = []
	for z in DOOR_Z:
		holes.append(Rect2(z - DOOR_HALF, FLOOR, 2.0 * DOOR_HALF, DOOR_TOP - FLOOR))
	var windows: Array[Rect2] = []
	for z in WINDOW_Z:
		windows.append(Rect2(z - WINDOW_HALF, WINDOW_LOW, 2.0 * WINDOW_HALF, WINDOW_HIGH - WINDOW_LOW))
	var all: Array[Rect2] = holes + windows

	for side: int in [-1, 1]:
		var out := Vector3(side, 0.0, 0.0)
		var bands: Array = [[BODY_BOTTOM, 1.5, STEEL], [1.5, 1.8, GREEN], [1.8, 3.2, STEEL], [3.2, ROOF_EDGE, GREEN]]
		wall(OUTSIDE, side * HALF_WIDTH, out, front, HALF_BODY, bands, all)
		wall(INSIDE, side * INNER_WIDTH, -out, saloon, back, [[FLOOR, CEILING, WALL_IN * 0.92]], all)
		for hole in all:
			_reveal(side, hole)
		for w in windows:
			quad(GLASS_PART, Vector3(side * 1.45, w.position.y, w.position.x), Vector3(side * 1.45, w.position.y, w.end.x),
					Vector3(side * 1.45, w.end.y, w.end.x), Vector3(side * 1.45, w.end.y, w.position.x), out, GLASS)

		# Seats between the doors, handrail and poles.
		for z in WINDOW_Z:
			var x0 := minf(side * 0.92, side * INNER_WIDTH)
			box(INSIDE, Vector3(x0, FLOOR, z - 1.55), Vector3(x0 + 0.44, 1.58, z + 1.55), SEAT)
			x0 = minf(side * 1.28, side * INNER_WIDTH)
			box(INSIDE, Vector3(x0, 1.58, z - 1.55), Vector3(x0 + 0.08, 1.93, z + 1.55), SEAT * 0.9)
			for end: int in [-1, 1]:
				var p := Vector3(side * 0.92, 0.0, z + end * 1.58)
				box(INSIDE, p + Vector3(-0.018, FLOOR, -0.018), p + Vector3(0.018, CEILING, 0.018), POLE)
			box(INSIDE, Vector3(side * 0.92 - 0.016, 3.0, z - 1.58), Vector3(side * 0.92 + 0.016, 3.032, z + 1.58), POLE)
		quad(INSIDE, Vector3(side * 0.55, 3.345, saloon + 0.2), Vector3(side * 0.75, 3.345, saloon + 0.2),
				Vector3(side * 0.75, 3.345, back - 0.2), Vector3(side * 0.55, 3.345, back - 0.2), Vector3.DOWN, LIGHT)

		# Roof, in three steps on each side.
		var arc: Array[Vector2] = [Vector2(HALF_WIDTH, ROOF_EDGE), Vector2(1.3, 3.66), Vector2(0.8, 3.8), Vector2(0.0, ROOF_TOP)]
		for i in 3:
			var a := arc[i]
			var b := arc[i + 1]
			quad(OUTSIDE, Vector3(side * a.x, a.y, front), Vector3(side * a.x, a.y, HALF_BODY),
					Vector3(side * b.x, b.y, HALF_BODY), Vector3(side * b.x, b.y, front),
					Vector3(side * (a.y - b.y) * -1.0, a.x - b.x, 0.0), ROOF)

		# Wheels and their frames.
		for bogie: int in [-1, 1]:
			for axle: int in [-1, 1]:
				_wheel(Vector3(side * 0.72, 0.43, bogie * BOGIE + axle * 1.05), side)
			box(OUTSIDE, Vector3(side * 0.95 - 0.08, 0.38, bogie * BOGIE - 1.4),
					Vector3(side * 0.95 + 0.08, 0.68, bogie * BOGIE + 1.4), UNDER)

	flat(INSIDE, -INNER_WIDTH, INNER_WIDTH, saloon, back, FLOOR, 1, FLOOR_IN)
	flat(INSIDE, -INNER_WIDTH, INNER_WIDTH, saloon, back, CEILING, -1, WALL_IN)
	for bogie: int in [-1, 1]:
		box(OUTSIDE, Vector3(-0.85, 0.42, bogie * BOGIE - 0.5), Vector3(0.85, 0.9, bogie * BOGIE + 0.5), UNDER)
	box(OUTSIDE, Vector3(-1.2, 0.4, -4.6), Vector3(1.2, BODY_BOTTOM, 4.6), UNDER)
	flat(OUTSIDE, -HALF_WIDTH, HALF_WIDTH, front, HALF_BODY, BODY_BOTTOM, -1, UNDER)
	for z: float in [-4.6, 4.6]:
		box(OUTSIDE, Vector3(-0.8, 3.75, z - 1.3), Vector3(0.8, TOP, z + 1.3), ROOF * 0.9)

	_end(HALF_BODY, back, 1)
	if with_cab:
		_nose()
		_end_inside(CAB_WALL, 1)
	else:
		_end(-HALF_BODY, saloon, -1)


## Closes a car end and adds half of the walkway to the next car.
func _end(z: float, inside_z: float, direction: int) -> void:
	var out := Vector3(0.0, 0.0, direction)
	quad(OUTSIDE, Vector3(-HALF_WIDTH, BODY_BOTTOM, z), Vector3(HALF_WIDTH, BODY_BOTTOM, z),
			Vector3(HALF_WIDTH, ROOF_EDGE, z), Vector3(-HALF_WIDTH, ROOF_EDGE, z), out, STEEL * 0.8)
	quad(OUTSIDE, Vector3(-HALF_WIDTH, ROOF_EDGE, z), Vector3(HALF_WIDTH, ROOF_EDGE, z),
			Vector3(0.8, 3.82, z), Vector3(-0.8, 3.82, z), out, STEEL * 0.8)
	box(OUTSIDE, Vector3(-0.75, 1.05, minf(z, z + direction * 0.21)), Vector3(0.75, 3.3, maxf(z, z + direction * 0.21)), BLACK)
	_end_inside(inside_z, -direction)


func _end_inside(z: float, facing: int) -> void:
	var out := Vector3(0.0, 0.0, facing)
	quad(INSIDE, Vector3(-INNER_WIDTH, FLOOR, z), Vector3(INNER_WIDTH, FLOOR, z),
			Vector3(INNER_WIDTH, CEILING, z), Vector3(-INNER_WIDTH, CEILING, z), out, WALL_IN * 0.8)
	var y := z + facing * 0.01
	quad(INSIDE, Vector3(-0.45, FLOOR, y), Vector3(0.45, FLOOR, y),
			Vector3(0.45, 3.1, y), Vector3(-0.45, 3.1, y), out, POLE * 0.75)


func _nose() -> void:
	for i in 3:
		var a := NOSE[i]
		var b := NOSE[i + 1]
		# The middle panel holds the windscreen.
		var hole := Rect2(0.04, 0.07, 0.92, 0.86) if i == 1 else Rect2()
		var color := STEEL if i == 0 else BLACK
		if i == 0:
			var low := a.lerp(b, 0.55)
			var high := a.lerp(b, 0.85)
			_front_panel(a, low, STEEL)
			_front_panel(low, high, GREEN)
			_front_panel(high, b, BLACK)
		else:
			panel(OUTSIDE, Vector3(-NOSE_HALF, a.y, a.x), Vector3(2.0 * NOSE_HALF, 0.0, 0.0),
					Vector3(0.0, b.y - a.y, b.x - a.x), Vector3(0.0, 0.3, -1.0), color, hole)
	var top := NOSE[3]
	quad(OUTSIDE, Vector3(-NOSE_HALF, top.y, top.x), Vector3(NOSE_HALF, top.y, top.x),
			Vector3(0.8, 3.82, NOSE_START), Vector3(-0.8, 3.82, NOSE_START), Vector3.UP, ROOF)
	for side: int in [-1, 1]:
		# From the side wall to the narrower front.
		var heights: Array[Vector2] = [Vector2(BODY_BOTTOM, 1.5), Vector2(1.5, 1.8), Vector2(1.8, 1.95)]
		var colors: Array[Color] = [STEEL, GREEN, BLACK]
		for i in heights.size():
			var h := heights[i]
			quad(OUTSIDE, Vector3(side * HALF_WIDTH, h.x, NOSE_START), Vector3(side * HALF_WIDTH, h.y, NOSE_START),
					Vector3(side * NOSE_HALF, h.y, nose_z(h.y)), Vector3(side * NOSE_HALF, h.x, nose_z(h.x)),
					Vector3(side, 0.0, -0.3), colors[i])
		_cheek(OUTSIDE, side, HALF_WIDTH, Vector3(side, 0.0, -0.3), BLACK, 0.0)
		var g := _cheek_window(side, HALF_WIDTH, 0.0)
		quad(GLASS_PART, g[0], g[1], g[2], g[3], Vector3(side, 0.0, -0.3), GLASS)
		triangle(OUTSIDE, Vector3(side * HALF_WIDTH, 3.45, NOSE_START), Vector3(side * NOSE_HALF, 3.45, nose_z(3.45)),
				Vector3(side * NOSE_HALF, 3.8, NOSE_START), Vector3(side, 0.5, -0.3), BLACK)
	flat(OUTSIDE, -NOSE_HALF, NOSE_HALF, -9.86, NOSE_START, BODY_BOTTOM, -1, UNDER)
	box(OUTSIDE, Vector3(-0.15, 0.6, -9.95), Vector3(0.15, 0.85, -9.2), UNDER)
	var glass := _windscreen()
	quad(GLASS_PART, glass[0], glass[1], glass[2], glass[3], Vector3(0.0, 0.3, -1.0), GLASS)


## Upper corner of the front, with a side window for the driver.
func _cheek(part: int, side: int, wall_x: float, facing: Vector3, color: Color, inset: float) -> void:
	var o := _cheek_corners(side, wall_x, inset)
	var w := _cheek_window(side, wall_x, inset)
	for i in 4:
		var j := (i + 1) % 4
		quad(part, o[i], o[j], w[j], w[i], facing, color)


func _cheek_corners(side: int, wall_x: float, inset: float) -> Array[Vector3]:
	return [Vector3(side * wall_x, 1.95, NOSE_START), Vector3(side * NOSE_HALF, 1.95, nose_z(1.95) + inset),
			Vector3(side * NOSE_HALF, 3.45, nose_z(3.45) + inset), Vector3(side * wall_x, 3.45, NOSE_START)]


func _cheek_window(side: int, wall_x: float, inset: float) -> Array[Vector3]:
	var o := _cheek_corners(side, wall_x, inset)
	var points: Array[Vector3] = []
	for at: Vector2 in [Vector2(0.1, 0.08), Vector2(0.82, 0.08), Vector2(0.78, 0.72), Vector2(0.1, 0.72)]:
		points.append(o[0].lerp(o[1], at.x).lerp(o[3].lerp(o[2], at.x), at.y))
	return points


func _front_panel(a: Vector2, b: Vector2, color: Color) -> void:
	quad(OUTSIDE, Vector3(-NOSE_HALF, a.y, a.x), Vector3(NOSE_HALF, a.y, a.x),
			Vector3(NOSE_HALF, b.y, b.x), Vector3(-NOSE_HALF, b.y, b.x), Vector3.FORWARD, color)


func _windscreen() -> Array[Vector3]:
	var a := NOSE[1].lerp(NOSE[2], 0.07)
	var b := NOSE[1].lerp(NOSE[2], 0.93)
	var x := NOSE_HALF * 0.92
	return [Vector3(-x, a.y, a.x), Vector3(x, a.y, a.x),
			Vector3(x, b.y, b.x), Vector3(-x, b.y, b.x)]


## Depth of the front at a height.
static func nose_z(y: float) -> float:
	for i in 3:
		if y <= NOSE[i + 1].y:
			return lerpf(NOSE[i].x, NOSE[i + 1].x, inverse_lerp(NOSE[i].y, NOSE[i + 1].y, y))
	return NOSE_START


func _cab() -> void:
	for side: int in [-1, 1]:
		wall(INSIDE, side * INNER_WIDTH, Vector3(-side, 0.0, 0.0), NOSE_START, CAB_WALL - 0.02, [[FLOOR, CEILING, CAB_IN]], [])
		quad(INSIDE, Vector3(side * INNER_WIDTH, FLOOR, NOSE_START), Vector3(side * INNER_WIDTH, 1.95, NOSE_START),
				Vector3(side * NOSE_HALF, 1.95, -9.87), Vector3(side * NOSE_HALF, FLOOR, -9.83), Vector3(-side, 0.0, 0.0), CAB_IN * 0.8)
		_cheek(INSIDE, side, INNER_WIDTH, Vector3(-side, 0.0, 0.0), CAB_IN * 0.8, 0.03)
	# Frame round the windscreen, seen from inside.
	var a := NOSE[1]
	var b := NOSE[2]
	panel(INSIDE, Vector3(-NOSE_HALF, a.y, a.x + 0.03), Vector3(2.0 * NOSE_HALF, 0.0, 0.0),
			Vector3(0.0, b.y - a.y, b.x - a.x), Vector3(0.0, -0.3, 1.0), DESK, Rect2(0.04, 0.07, 0.92, 0.86))
	flat(INSIDE, -INNER_WIDTH, INNER_WIDTH, NOSE_START, CAB_WALL, FLOOR, 1, FLOOR_IN * 0.6)
	flat(INSIDE, -INNER_WIDTH, INNER_WIDTH, -9.5, CAB_WALL, CEILING, -1, CAB_IN * 1.1)
	flat(INSIDE, -0.5, 0.5, -8.9, -8.5, CEILING - 0.01, -1, LIGHT * 0.8)
	var wall_z := CAB_WALL - 0.02
	quad(INSIDE, Vector3(-INNER_WIDTH, FLOOR, wall_z), Vector3(INNER_WIDTH, FLOOR, wall_z),
			Vector3(INNER_WIDTH, CEILING, wall_z), Vector3(-INNER_WIDTH, CEILING, wall_z), Vector3.FORWARD, CAB_IN * 0.85)
	quad(INSIDE, Vector3(-0.45, FLOOR, wall_z - 0.01), Vector3(0.45, FLOOR, wall_z - 0.01),
			Vector3(0.45, 3.1, wall_z - 0.01), Vector3(-0.45, 3.1, wall_z - 0.01), Vector3.FORWARD, CAB_IN * 1.15)

	# Desk: a shelf under the glass, a sloping panel and the front.
	flat(INSIDE, -NOSE_HALF, NOSE_HALF, -9.88, -9.45, 2.0, 1, DESK * 0.7)
	quad(INSIDE, Vector3(-INNER_WIDTH, 2.0, -9.45), Vector3(INNER_WIDTH, 2.0, -9.45),
			Vector3(INNER_WIDTH, 1.82, -9.0), Vector3(-INNER_WIDTH, 1.82, -9.0), Vector3(0.0, 1.0, 0.3), DESK)
	quad(INSIDE, Vector3(-INNER_WIDTH, 1.82, -9.0), Vector3(INNER_WIDTH, 1.82, -9.0),
			Vector3(INNER_WIDTH, FLOOR, -9.0), Vector3(-INNER_WIDTH, FLOOR, -9.0), Vector3.BACK, DESK * 0.6)
	_desk_plate(-0.4, 0.44, 0.06, 0.94, Color(0.02, 0.05, 0.06))
	_desk_plate(0.2, 0.44, 0.06, 0.94, Color(0.02, 0.05, 0.06))
	var buttons: Array[Color] = [Color(0.1, 0.7, 0.3), Color(0.9, 0.75, 0.1), Color(0.8, 0.12, 0.1), Color(0.8, 0.82, 0.84)]
	for i in 8:
		_desk_plate(0.62 + (i % 4) * 0.11, 0.06, 0.22 + 0.36 * floori(i / 4.0), 0.36 + 0.36 * floori(i / 4.0), buttons[i % 4])


## A plate on the sloping desk. v runs from the far edge (0) to the near one (1).
func _desk_plate(x: float, width: float, v0: float, v1: float, color: Color) -> void:
	quad(INSIDE, desk_point(x - width / 2.0, v0), desk_point(x + width / 2.0, v0),
			desk_point(x + width / 2.0, v1), desk_point(x - width / 2.0, v1), Vector3(0.0, 1.0, 0.3), color)


static func desk_point(x: float, v: float, lift := 0.004) -> Vector3:
	return Vector3(x, 2.0 - 0.18 * v + lift, -9.45 + 0.45 * v + lift * 0.4)


func _leaf(side: int, door_z: float, half: int) -> void:
	var z0 := minf(door_z, door_z + half * DOOR_HALF)
	var z1 := z0 + DOOR_HALF
	var hole := Rect2(z0 + 0.14, WINDOW_LOW, DOOR_HALF - 0.28, WINDOW_HIGH - WINDOW_LOW)
	var out := Vector3(side, 0.0, 0.0)
	var x := side * 1.435
	wall(OUTSIDE, x, out, z0, z1, [[FLOOR, 1.5, STEEL * 0.88], [1.5, 1.8, GREEN], [1.8, DOOR_TOP, STEEL * 0.88]], [hole])
	wall(INSIDE, side * 1.40, -out, z0, z1, [[FLOOR, DOOR_TOP, POLE * 0.95]], [hole])
	quad(GLASS_PART, Vector3(x, hole.position.y, hole.position.x), Vector3(x, hole.position.y, hole.end.x),
			Vector3(x, hole.end.y, hole.end.x), Vector3(x, hole.end.y, hole.position.x), out, GLASS)
	# Rubber edge where the halves meet.
	var inner := side * 1.40
	quad(INSIDE, Vector3(x, FLOOR, door_z), Vector3(inner, FLOOR, door_z), Vector3(inner, DOOR_TOP, door_z),
			Vector3(x, DOOR_TOP, door_z), Vector3(0.0, 0.0, -half), BLACK)
	var edge := door_z + half * 0.025
	var strip := side * 1.398
	quad(INSIDE, Vector3(strip, FLOOR, door_z), Vector3(strip, FLOOR, edge), Vector3(strip, DOOR_TOP, edge),
			Vector3(strip, DOOR_TOP, door_z), -out, BLACK)


## The thickness of the wall round a hole.
func _reveal(side: int, r: Rect2) -> void:
	var a := side * HALF_WIDTH
	var b := side * INNER_WIDTH
	var color := STEEL * 0.6
	for z: float in [r.position.x, r.end.x]:
		quad(INSIDE, Vector3(a, r.position.y, z), Vector3(b, r.position.y, z), Vector3(b, r.end.y, z), Vector3(a, r.end.y, z),
				Vector3(0.0, 0.0, 1.0 if z == r.position.x else -1.0), color)
	for y: float in [r.position.y, r.end.y]:
		quad(INSIDE, Vector3(a, y, r.position.x), Vector3(b, y, r.position.x), Vector3(b, y, r.end.x), Vector3(a, y, r.end.x),
				Vector3(0.0, 1.0 if y == r.position.y else -1.0, 0.0), color)


func _wheel(at: Vector3, side: int) -> void:
	const PARTS := 10
	var x0 := at.x - 0.07
	var x1 := at.x + 0.07
	for i in PARTS:
		var a := Vector2.from_angle(TAU * i / PARTS) * 0.43
		var b := Vector2.from_angle(TAU * (i + 1) / PARTS) * 0.43
		var p0 := Vector3(0.0, at.y + a.y, at.z + a.x)
		var p1 := Vector3(0.0, at.y + b.y, at.z + b.x)
		var middle := Vector3(0.0, a.y + b.y, a.x + b.x)
		quad(OUTSIDE, p0 + Vector3(x0, 0, 0), p0 + Vector3(x1, 0, 0), p1 + Vector3(x1, 0, 0), p1 + Vector3(x0, 0, 0), middle, UNDER * 1.4)
		var face := x1 if side > 0 else x0
		triangle(OUTSIDE, p0 + Vector3(face, 0, 0), p1 + Vector3(face, 0, 0), Vector3(face, at.y, at.z), Vector3(side, 0, 0), UNDER * 1.4)


# --- Shapes ---

## An upright wall along Z at x, cut by holes. Rect2 x is z, and y is height.
## bands: [low, high, color] from the bottom up.
func wall(part: int, x: float, normal: Vector3, z0: float, z1: float, bands: Array, holes: Array[Rect2]) -> void:
	var cuts: Array[float] = []
	for hole in holes:
		cuts.append(hole.position.y)
		cuts.append(hole.end.y)
	for band: Array in bands:
		var levels: Array[float] = [band[0], band[1]]
		for y in cuts:
			if y > band[0] and y < band[1] and not levels.has(y):
				levels.append(y)
		levels.sort()
		for i in levels.size() - 1:
			var middle := (levels[i] + levels[i + 1]) / 2.0
			var gaps: Array[Vector2] = []
			for hole in holes:
				if middle > hole.position.y and middle < hole.end.y and hole.end.x > z0 and hole.position.x < z1:
					gaps.append(Vector2(hole.position.x, hole.end.x))
			gaps.sort()
			gaps.append(Vector2(z1, z1))
			var at := z0
			for gap in gaps:
				if gap.x > at:
					quad(part, Vector3(x, levels[i], at), Vector3(x, levels[i], gap.x),
							Vector3(x, levels[i + 1], gap.x), Vector3(x, levels[i + 1], at), normal, band[2])
				at = maxf(at, gap.y)


## A flat panel at origin with edges u and v, and a hole given in 0..1 of them.
func panel(part: int, origin: Vector3, u: Vector3, v: Vector3, normal: Vector3, color: Color, hole := Rect2()) -> void:
	if not hole.has_area():
		quad(part, origin, origin + u, origin + u + v, origin + v, normal, color)
		return
	for r: Rect2 in [Rect2(0, 0, 1, hole.position.y), Rect2(0, hole.end.y, 1, 1.0 - hole.end.y),
			Rect2(0, hole.position.y, hole.position.x, hole.size.y),
			Rect2(hole.end.x, hole.position.y, 1.0 - hole.end.x, hole.size.y)]:
		quad(part, origin + u * r.position.x + v * r.position.y, origin + u * r.end.x + v * r.position.y,
				origin + u * r.end.x + v * r.end.y, origin + u * r.position.x + v * r.end.y, normal, color)


func flat(part: int, x0: float, x1: float, z0: float, z1: float, y: float, up: int, color: Color) -> void:
	quad(part, Vector3(x0, y, z0), Vector3(x1, y, z0), Vector3(x1, y, z1), Vector3(x0, y, z1), Vector3(0.0, up, 0.0), color)


## A square bar between two points that share the same x.
func _bar(a: Vector3, b: Vector3, half: float) -> void:
	var side := Vector3(half, 0.0, 0.0)
	var up := (b - a).cross(Vector3.RIGHT).normalized() * half
	for pair: Array in [[side, up], [up, side], [-side, up], [-up, side]]:
		var n: Vector3 = pair[0]
		var t: Vector3 = pair[1]
		quad(OUTSIDE, a + n - t, a + n + t, b + n + t, b + n - t, n, UNDER)


func box(part: int, low: Vector3, high: Vector3, color: Color) -> void:
	for axis in 3:
		for direction: int in [-1, 1]:
			var u := Vector3.ZERO
			var v := Vector3.ZERO
			u[(axis + 1) % 3] = high[(axis + 1) % 3] - low[(axis + 1) % 3]
			v[(axis + 2) % 3] = high[(axis + 2) % 3] - low[(axis + 2) % 3]
			var origin := low
			if direction > 0:
				origin[axis] = high[axis]
			var normal := Vector3.ZERO
			normal[axis] = direction
			quad(part, origin, origin + u, origin + u + v, origin + v, normal, color)


func quad(part: int, a: Vector3, b: Vector3, c: Vector3, d: Vector3, facing: Vector3, color: Color) -> void:
	triangle(part, a, b, c, facing, color)
	triangle(part, a, c, d, facing, color)


## facing only chooses the visible side. The exact normal comes from the shape.
func triangle(part: int, a: Vector3, b: Vector3, c: Vector3, facing: Vector3, color: Color) -> void:
	if _mirror:
		a.z = -a.z
		b.z = -b.z
		c.z = -c.z
		facing.z = -facing.z
	var normal := (b - a).cross(c - a).normalized()
	if normal.dot(facing) > 0.0:
		var swap := b
		b = c
		c = swap
	else:
		normal = -normal
	var shade := color
	if part == INSIDE:
		shade = color * (0.88 + 0.12 * normal.y - 0.06 * absf(normal.z))
	if part != GLASS_PART:
		shade.a = 1.0
	for p: Vector3 in [a, b, c]:
		_vertices[part].append(p)
		_normals[part].append(normal)
		_colors[part].append(shade)


func finish() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for part in 3:
		if _vertices[part].is_empty():
			continue
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _vertices[part]
		arrays[Mesh.ARRAY_NORMAL] = _normals[part]
		arrays[Mesh.ARRAY_COLOR] = _colors[part]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, _material(part))
	return mesh


static func _material(part: int) -> StandardMaterial3D:
	if _materials.is_empty():
		for i in 3:
			var material := StandardMaterial3D.new()
			material.vertex_color_use_as_albedo = true
			material.vertex_color_is_srgb = true
			if i == OUTSIDE:
				material.roughness = 0.45
				material.metallic_specular = 0.6
			else:
				material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			if i == GLASS_PART:
				material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			_materials.append(material)
	return _materials[part]
