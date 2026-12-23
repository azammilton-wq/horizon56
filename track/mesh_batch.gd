class_name MeshBatch
extends RefCounted
## Collects coloured faces and turns them into one mesh surface per material.
## Positions are stored relative to `origin`, which keeps them small and precise.

var origin: Vector3
var _points: PackedVector3Array = []
var _normals: PackedVector3Array = []
var _colors: PackedColorArray = []
var _indices: PackedInt32Array = []


func _init(at: Vector3) -> void:
	origin = at


func is_empty() -> bool:
	return _indices.is_empty()


## A flat four-sided face. Corners go clockwise as seen from the front.
func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	var first := _points.size()
	var normal := (c - a).cross(b - a).normalized()
	for p: Vector3 in [a, b, c, d]:
		_points.append(p - origin)
		_normals.append(normal)
		_colors.append(color)
	_indices.append_array([first, first + 1, first + 2, first, first + 2, first + 3])


## A box between two corners in the space of `frame`. The underside is optional.
func box(frame: Transform3D, low: Vector3, high: Vector3, color: Color, bottom := false) -> void:
	var p: Array[Vector3] = []
	for i in 8:
		p.append(frame * Vector3(high.x if i & 1 else low.x, high.y if i & 2 else low.y,
				high.z if i & 4 else low.z))
	quad(p[6], p[2], p[3], p[7], color)  # top
	quad(p[4], p[6], p[7], p[5], color)  # back, +Z
	quad(p[1], p[3], p[2], p[0], color)  # front, -Z
	quad(p[0], p[2], p[6], p[4], color)  # left, -X
	quad(p[5], p[7], p[3], p[1], color)  # right, +X
	if bottom:
		quad(p[0], p[4], p[5], p[1], color)


## Pulls an outline along the track. `rings` are track transforms in driving order.
## Every strip is [from, to, colour] across the track, with its outside on the left of
## the way from `from` to `to`.
func sweep(rings: Array[Transform3D], strips: Array) -> void:
	for strip: Array in strips:
		var a := Vector3(strip[0].x, strip[0].y, 0.0)
		var b := Vector3(strip[1].x, strip[1].y, 0.0)
		var normal := Vector3(a.y - b.y, b.x - a.x, 0.0).normalized()
		var first := _points.size()
		for ring in rings:
			_points.append(ring * a - origin)
			_points.append(ring * b - origin)
			var n := ring.basis * normal
			_normals.append(n)
			_normals.append(n)
			_colors.append(strip[2])
			_colors.append(strip[2])
		for i in rings.size() - 1:
			var k := first + i * 2
			_indices.append_array([k, k + 2, k + 3, k, k + 3, k + 1])


## Adds a TextMesh, centred on `frame` and facing its +Z.
func text(frame: Transform3D, words: String, font: Font, height: float, color: Color) -> void:
	var mesh := TextMesh.new()
	mesh.font = font
	mesh.text = words
	mesh.font_size = 32
	mesh.pixel_size = height / 32.0
	mesh.curve_step = 3.0
	mesh.depth = 0.0
	mesh.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mesh.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var arrays := mesh.get_mesh_arrays()
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	# TextMesh gives every triangle its own corners. Sharing them saves three in four.
	var shared := {}
	for i: int in arrays[Mesh.ARRAY_INDEX]:
		var p := points[i]
		if not shared.has(p):
			shared[p] = _points.size()
			_points.append(frame * p - origin)
			_normals.append(frame.basis.z)
			_colors.append(color)
		_indices.append(shared[p])


func add_to(mesh: ArrayMesh, material: Material) -> void:
	if is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _points
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_INDEX] = _indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(mesh.get_surface_count() - 1, material)
