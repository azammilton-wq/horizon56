class_name LightCar
extends RefCounted
## Makes the two cheap cars of the computer trains, one with a front and one without, from
## the sizes and the front shape in TrainMesh. Each is one surface with one material.

## Stored in the alpha of the vertex colour.
const PAINT := 1.0
const GLASS := 0.8
const DOOR := 0.6
const SHEET := 0.4
const LAMP_WHITE := 0.2
const LAMP_RED := 0.1
const PANTOGRAPH := 0.0

const STEEL := Color(0.79, 0.80, 0.80)
const STEEL_LOW := Color(0.68, 0.69, 0.70)
const ROOF := Color(0.70, 0.71, 0.72)
const DARK := Color(0.10, 0.105, 0.11)
const RIM := Color(0.22, 0.22, 0.23)

var _tool := SurfaceTool.new()


## The shared material, with the operator's colours.
static func material(livery: TrainLivery) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://traffic/light_train.gdshader")
	m.set_shader_parameter("sheet", livery.sheet)
	m.set_shader_parameter("edge", livery.door_strip)
	return m


static func build(with_front: bool, livery: TrainLivery) -> ArrayMesh:
	var car := LightCar.new()
	car._tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var front := TrainMesh.NOSE_START if with_front else -TrainMesh.HALF_BODY
	for side: float in [-1.0, 1.0]:
		car._side(side, front, livery)
	car._roof(front, livery)
	car._end(1.0, livery)
	if with_front:
		car._nose(livery)
	else:
		car._end(-1.0, livery)
		car._pantograph()
	car._below()
	return car._tool.commit()


# --- Parts ---

func _side(side: float, front: float, livery: TrainLivery) -> void:
	var w := TrainMesh.HALF_WIDTH
	var back := TrainMesh.HALF_BODY
	var low := TrainMesh.BODY_BOTTOM
	var foot := TrainMesh.FLOOR + 0.02
	var top := TrainMesh.DOOR_TOP
	_wall(side, front, back, low, foot, STEEL_LOW)
	_wall(side, front, back, top, TrainMesh.STRIPE_LOW, STEEL)
	_wall(side, front, back, TrainMesh.STRIPE_LOW, TrainMesh.SHOULDER, livery.stripe)
	var z := front
	for i in TrainMesh.DOOR_Z.size():
		var door := TrainMesh.DOOR_Z[i]
		var half := TrainMesh.DOOR_HALF
		_wall_with_window(side, z, door - half, foot, top, i > 0)
		var at: Array[Vector3] = [Vector3(side * w, foot, door - half), Vector3(side * w, foot, door + half),
				Vector3(side * w, top, door + half), Vector3(side * w, top, door - half)]
		_quad(at, Vector3(side, 0, 0), Color.WHITE, DOOR, [Vector2(-1, 0), Vector2(1, 0), Vector2(1, 1), Vector2(-1, 1)], side)
		z = door + half
	_wall_with_window(side, z, back, foot, top, false)


func _wall(side: float, from: float, to: float, low: float, high: float, color: Color, kind := PAINT) -> void:
	var x := side * TrainMesh.HALF_WIDTH
	_quad([Vector3(x, low, from), Vector3(x, low, to), Vector3(x, high, to), Vector3(x, high, from)], Vector3(side, 0, 0), color, kind,
			[Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])


func _wall_with_window(side: float, from: float, to: float, low: float, high: float, window: bool) -> void:
	if not window:
		_wall(side, from, to, low, high, STEEL)
		return
	var middle := (from + to) * 0.5
	var a := middle - TrainMesh.WINDOW_HALF
	var b := middle + TrainMesh.WINDOW_HALF
	_wall(side, from, a, low, high, STEEL)
	_wall(side, b, to, low, high, STEEL)
	_wall(side, a, b, low, TrainMesh.WINDOW_LOW, STEEL)
	_wall(side, a, b, TrainMesh.WINDOW_HIGH, high, STEEL)
	_wall(side, a, b, TrainMesh.WINDOW_LOW, TrainMesh.WINDOW_HIGH, DARK, GLASS)


func _roof(front: float, _livery: TrainLivery) -> void:
	var heights: Array[float] = [3.3, 3.5, 3.66, 3.77, 3.835, 3.85]
	var points: Array[Vector2] = []
	for y in heights:
		points.append(Vector2(TrainMesh.half_width(y), y))
	points[-1].x = 0.0
	for side: float in [-1.0, 1.0]:
		for i in points.size() - 1:
			var a := points[i]
			var b := points[i + 1]
			var n := Vector3(side * (b.y - a.y), a.x - b.x, 0.0).normalized()
			_quad([Vector3(side * a.x, a.y, front), Vector3(side * a.x, a.y, TrainMesh.HALF_BODY),
					Vector3(side * b.x, b.y, TrainMesh.HALF_BODY), Vector3(side * b.x, b.y, front)], n, ROOF, PAINT)
	for z: float in [-3.6, 3.6]:
		_box(Vector3(-0.8, 3.75, z - 1.6), Vector3(0.8, 4.06, z + 1.6), ROOF * 0.88)


func _end(way: float, _livery: TrainLivery) -> void:
	var z := way * TrainMesh.HALF_BODY
	var w := TrainMesh.HALF_WIDTH
	_quad([Vector3(-w, 0.95, z), Vector3(w, 0.95, z), Vector3(w, 3.3, z), Vector3(-w, 3.3, z)], Vector3(0, 0, way), DARK, PAINT)
	_quad([Vector3(-w, 3.3, z), Vector3(w, 3.3, z), Vector3(0.9, 3.72, z), Vector3(-0.9, 3.72, z)], Vector3(0, 0, way), DARK, PAINT)
	if way > 0.0:  # the gangway to the next car
		_box(Vector3(-0.75, 1.1, z), Vector3(0.75, 3.35, z + 0.24), DARK * 0.8)


func _nose(livery: TrainLivery) -> void:
	var s: Array[float] = [-2.24, -1.74, -1.2, -0.6, 0.0, 0.6, 0.66, 1.2, 1.74, 2.24]
	var t: Array[float] = [0.85, 1.25, 1.8, 2.06, 2.6, 3.16, 3.4, 3.75, 4.2]
	for i in s.size() - 1:
		for k in t.size() - 1:
			var left := TrainMesh.SCREEN_LEFT
			var door := TrainMesh.SCREEN_DOOR
			var glass := t[k] >= TrainMesh.SCREEN_LOW and t[k + 1] <= TrainMesh.SCREEN_HIGH \
					and (s[i] >= left.x and s[i + 1] <= left.y or s[i] >= door.x and s[i + 1] <= door.y)
			var corners: Array[Vector2] = [Vector2(s[i], t[k]), Vector2(s[i + 1], t[k]), Vector2(s[i + 1], t[k + 1]), Vector2(s[i], t[k + 1])]
			var at: Array[Vector3] = []
			var uv: Array[Vector2] = []
			var normals: Array[Vector3] = []
			for c in corners:
				at.append(TrainMesh.nose_point(c.x, c.y))
				normals.append(TrainMesh.nose_normal(c.x, c.y))
				uv.append(TrainMesh.nose_uv(c.x, c.y))
			var kind := GLASS if glass else SHEET if livery.sheet != null else PAINT
			_quad(at, normals[0], Color.WHITE if glass else livery.front, kind, uv, 0.0, normals)
	# The lamps, from the real model's places.
	var lamps := load("res://train/model/lamps.res") as ArrayMesh
	for surface in lamps.get_surface_count():
		var title := lamps.surface_get_name(surface)
		if title == "lamp_ring":
			continue
		var points: PackedVector3Array = lamps.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
		for side: float in [-1.0, 1.0]:
			var box := AABB()
			var first := true
			for p in points:
				if p.x * side > 0.0:
					box = AABB(p, Vector3.ZERO) if first else box.expand(p)
					first = false
			var c := box.get_center()
			var h := box.size * 0.5
			var z := box.position.z - 0.02
			_quad([Vector3(c.x - h.x, c.y - h.y, z), Vector3(c.x + h.x, c.y - h.y, z), Vector3(c.x + h.x, c.y + h.y, z), Vector3(c.x - h.x, c.y + h.y, z)],
					Vector3(0, 0, -1), Color.WHITE, LAMP_WHITE if title == "lamp_inner" else LAMP_RED)


## Boxes under the floor, bogies and wheels.
func _below() -> void:
	_box(Vector3(-1.2, 0.35, -4.3), Vector3(1.2, 0.95, -0.4), DARK * 1.5)
	_box(Vector3(-1.2, 0.42, 0.5), Vector3(1.2, 0.95, 4.2), DARK * 1.3)
	for way: float in [-1.0, 1.0]:
		var z := way * TrainMesh.BOGIE
		_box(Vector3(-1.2, 0.42, z - 1.5), Vector3(1.2, 0.74, z + 1.5), RIM)
		for axle: float in [-TrainMesh.AXLE, TrainMesh.AXLE]:
			for side: float in [-1.0, 1.0]:
				_wheel(side * 0.8, z + axle)


func _wheel(x: float, z: float) -> void:
	var r := TrainMesh.WHEEL_RADIUS
	var middle := Vector3(x, r, z)
	for i in 8:
		var a := TAU * i / 8.0
		var b := TAU * (i + 1) / 8.0
		var p := middle + Vector3(0.0, sin(a) * r, cos(a) * r)
		var q := middle + Vector3(0.0, sin(b) * r, cos(b) * r)
		_triangle(middle, p, q, Vector3(signf(x), 0, 0), RIM)


## Two arms and the head, up on the wire. Folded into nothing on cars without one.
func _pantograph() -> void:
	var foot := TrainMesh.PANTOGRAPH + Vector3(0.0, 0.05, 0.45)
	var knee := foot + Vector3(0.0, 0.52, 0.85)
	var top := Vector3(0.0, Pantograph.WIRE_Y - 0.03, TrainMesh.PANTOGRAPH.z + 0.35)
	_bar(foot, knee, 0.05)
	_bar(knee, top, 0.035)
	_bar(top + Vector3(-0.8, 0.0, 0.0), top + Vector3(0.8, 0.0, 0.0), 0.04)
	_bar(foot + Vector3(-0.5, 0.0, 0.0), foot + Vector3(0.5, 0.0, 0.0), 0.05)


func _bar(a: Vector3, b: Vector3, r: float) -> void:
	var along := (b - a).normalized()
	var u := along.cross(Vector3.RIGHT if absf(along.x) < 0.9 else Vector3.UP).normalized() * r
	var v := along.cross(u).normalized() * r
	var ring: Array[Vector3] = [u + v, v - u, -u - v, u - v]
	for i in 4:
		var p := ring[i]
		var q := ring[(i + 1) % 4]
		_quad([a + p, a + q, b + q, b + p], (p + q).normalized(), DARK, PANTOGRAPH)


# --- Tools ---

func _box(low: Vector3, high: Vector3, color: Color) -> void:
	for axis in 3:
		var u := (axis + 1) % 3
		var v := (axis + 2) % 3
		for way in 2:
			if axis == 1 and way == 0:
				continue  # nobody looks from below
			var at: Array[Vector3] = []
			for k in 4:
				var p := Vector3.ZERO
				p[axis] = high[axis] if way == 1 else low[axis]
				p[u] = high[u] if k == 1 or k == 2 else low[u]
				p[v] = high[v] if k >= 2 else low[v]
				at.append(p)
			var n := Vector3.ZERO
			n[axis] = 1.0 if way == 1 else -1.0
			_quad(at, n, color * (1.0 if axis != 1 else 1.1), PAINT)


## Four corners in order round the quad. It is turned to face its normal.
func _quad(at: Array[Vector3], normal: Vector3, color: Color, kind: float, uv: Array[Vector2] = [], side := 0.0,
		normals: Array[Vector3] = []) -> void:
	var order: Array[int] = [0, 1, 2, 0, 2, 3]
	# Godot's front faces go clockwise.
	if (at[1] - at[0]).cross(at[2] - at[0]).dot(normal) > 0.0:
		order = [0, 2, 1, 0, 3, 2]
	for k in order:
		_vertex(at[k], normals[k] if not normals.is_empty() else normal, color, kind, uv[k] if not uv.is_empty() else Vector2.ZERO, side)


func _triangle(a: Vector3, b: Vector3, c: Vector3, normal: Vector3, color: Color) -> void:
	var turned := (b - a).cross(c - a).dot(normal) > 0.0
	for p: Vector3 in [a, c, b] if turned else [a, b, c]:
		_vertex(p, normal, color, PAINT, Vector2.ZERO, 0.0)


func _vertex(at: Vector3, normal: Vector3, color: Color, kind: float, uv: Vector2, side: float) -> void:
	_tool.set_normal(normal)
	_tool.set_color(Color(color.r, color.g, color.b, kind))
	_tool.set_uv(uv)
	_tool.set_uv2(Vector2(side, 0.0))
	_tool.add_vertex(at)
