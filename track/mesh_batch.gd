class_name MeshBatch
extends RefCounted
## Collects faces for one material and turns them into a mesh surface.
##
## Shapes are given in the space of `frame` and stored relative to `origin`. Texture
## coordinates are in metres and follow the shape, so every surface keeps its real scale.
## The alpha of a colour is baked shade: 1 in the open, lower in corners.

var origin: Vector3
var frame := Transform3D.IDENTITY
var _points: PackedVector3Array = []
var _normals: PackedVector3Array = []
var _tangents: PackedFloat32Array = []
var _colors: PackedColorArray = []
var _uvs: PackedVector2Array = []
var _indices: PackedInt32Array = []
# Only for sign faces.
var _ink: PackedByteArray = []
var _sway: PackedVector2Array = []


func _init(at := Vector3.ZERO) -> void:
	origin = at


func is_empty() -> bool:
	return _indices.is_empty()


func vertex_count() -> int:
	return _points.size()


## A flat four-sided face. Corners go clockwise as seen from the front.
func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	var normal := (c - a).cross(d - b)
	normal = -normal.normalized()
	var u := Vector3(0, 0, -1) if absf(normal.y) > 0.7 else Vector3.UP.cross(normal).normalized()
	u = (u - normal * u.dot(normal)).normalized()
	var v := u.cross(normal)  # down on a wall
	quad_uv(a, b, c, d, color, Vector2(a.dot(u), a.dot(v)), Vector2(b.dot(u), b.dot(v)),
			Vector2(c.dot(u), c.dot(v)), Vector2(d.dot(u), d.dot(v)))


## The same with given texture coordinates.
func quad_uv(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color,
		ta: Vector2, tb: Vector2, tc: Vector2, td: Vector2) -> void:
	var normal := (c - a).cross(b - a).normalized()
	if normal == Vector3.ZERO:
		normal = (d - a).cross(c - a).normalized()
	corners([a, b, c, d], [normal, normal, normal, normal], [color, color, color, color], [ta, tb, tc, td])


## A four-sided face with a normal, colour and texture coordinate for each corner.
func corners(p: Array[Vector3], n: Array[Vector3], colors: Array[Color], t: Array[Vector2]) -> void:
	var first := _points.size()
	# The direction in which u grows, from the two edges.
	var e1 := p[1] - p[0]
	var e2 := p[3] - p[0]
	var t1 := t[1] - t[0]
	var t2 := t[3] - t[0]
	var area := t1.x * t2.y - t1.y * t2.x
	if absf(area) < 1e-9:
		e2 = p[2] - p[0]
		t2 = t[2] - t[0]
		area = t1.x * t2.y - t1.y * t2.x
	var u := Vector3.RIGHT if absf(area) < 1e-9 else (e1 * t2.y - e2 * t1.y) / area
	var v := Vector3.UP if absf(area) < 1e-9 else (e2 * t1.x - e1 * t2.x) / area
	for i in 4:
		var normal := n[i]
		var along := u - normal * u.dot(normal)
		along = along.normalized() if along.length_squared() > 1e-12 else normal.cross(Vector3.RIGHT).normalized()
		var hand := 1.0 if normal.cross(along).dot(v) < 0.0 else -1.0
		along = frame.basis * along
		_points.append(frame * p[i] - origin)
		_normals.append(frame.basis * normal)
		_tangents.append_array([along.x, along.y, along.z, hand])
		_colors.append(colors[i])
		_uvs.append(t[i])
	_indices.append_array([first, first + 1, first + 2, first, first + 2, first + 3])


## A plain box. `skip` leaves out faces: any of "x" "X" "y" "Y" "z" "Z", capitals for the
## high side.
func box(low: Vector3, high: Vector3, color: Color, skip := "") -> void:
	var p: Array[Vector3] = []
	for i in 8:
		p.append(Vector3(high.x if i & 1 else low.x, high.y if i & 2 else low.y, high.z if i & 4 else low.z))
	if not skip.contains("Y"):
		quad(p[6], p[2], p[3], p[7], color)
	if not skip.contains("Z"):
		quad(p[4], p[6], p[7], p[5], color)
	if not skip.contains("z"):
		quad(p[1], p[3], p[2], p[0], color)
	if not skip.contains("x"):
		quad(p[0], p[2], p[6], p[4], color)
	if not skip.contains("X"):
		quad(p[5], p[7], p[3], p[1], color)
	if not skip.contains("y"):
		quad(p[0], p[4], p[5], p[1], color)


## A box with cut edges of width r. The cut faces blend the light of their neighbours, so
## the edges catch a highlight like real cast or folded ones.
func bevel(low: Vector3, high: Vector3, r: float, color: Color, skip := "") -> void:
	r = minf(r, minf(high.x - low.x, minf(high.y - low.y, high.z - low.z)) * 0.45)
	var mid := (low + high) * 0.5
	var half := (high - low) * 0.5
	var inner := half - Vector3(r, r, r)
	var shades: Array[Color] = [color, color, color, color]
	for axis in 3:
		var b := (axis + 1) % 3
		var c := (axis + 2) % 3
		for s: float in [-1.0, 1.0]:
			if skip.contains("xXyYzZ"[axis * 2 + (1 if s > 0.0 else 0)]):
				continue
			var p: Array[Vector3] = []
			for k: Vector2 in [Vector2(-1, -1), Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1)]:
				var q := Vector3.ZERO
				q[axis] = half[axis] * s
				q[b] = inner[b] * k.x
				q[c] = inner[c] * k.y
				p.append(mid + q)
			if s < 0.0:
				p.reverse()
			quad(p[0], p[1], p[2], p[3], color)
	# Twelve edges, each between the faces of two axes and running along the third.
	for along in 3:
		var a := (along + 1) % 3
		var b := (along + 2) % 3
		for sa: float in [-1.0, 1.0]:
			if skip.contains("xXyYzZ"[a * 2 + (1 if sa > 0.0 else 0)]):
				continue
			for sb: float in [-1.0, 1.0]:
				if skip.contains("xXyYzZ"[b * 2 + (1 if sb > 0.0 else 0)]):
					continue
				var na := Vector3.ZERO
				na[a] = sa
				var nb := Vector3.ZERO
				nb[b] = sb
				var p: Array[Vector3] = []
				for k: Vector2 in [Vector2(-1, 0), Vector2(1, 0), Vector2(1, 1), Vector2(-1, 1)]:
					var q := Vector3.ZERO
					q[along] = inner[along] * k.x
					q[a] = sa * (half[a] if k.y == 0.0 else inner[a])
					q[b] = sb * (inner[b] if k.y == 0.0 else half[b])
					p.append(mid + q)
				var n: Array[Vector3] = [na, na, nb, nb]
				var t: Array[Vector2] = []
				for q in p:
					t.append(Vector2(q[along], q[b] - q[a]))
				if sa * sb < 0.0:
					p.reverse()
					n.reverse()
					t.reverse()
				corners(p, n, shades, t)
	for i in 8:
		var s := Vector3(1 if i & 1 else -1, 1 if i & 2 else -1, 1 if i & 4 else -1)
		if not (skip.contains("X" if s.x > 0.0 else "x") or skip.contains("Y" if s.y > 0.0 else "y") or skip.contains("Z" if s.z > 0.0 else "z")):
			var p: Array[Vector3] = []
			var n: Array[Vector3] = []
			for axis in 3:
				var q := inner * s
				q[axis] = half[axis] * s[axis]
				var out := Vector3.ZERO
				out[axis] = s[axis]
				p.append(mid + q)
				n.append(out)
			if s.x * s.y * s.z > 0.0:
				p.reverse()
				n.reverse()
			corners([p[0], p[1], p[2], p[2]], [n[0], n[1], n[2], n[2]], shades,
					[Vector2.ZERO, Vector2(0, r), Vector2(r, r), Vector2(r, 0)])


## A round bar through the points of `path`, with smooth light across it.
func tube(path: Array[Vector3], radius: float, sides: int, color: Color, caps := false) -> void:
	var count := path.size()
	var side := Vector3.ZERO
	var rings: Array[Array] = []
	var spokes: Array[Array] = []
	var runs: Array[float] = []
	var run := 0.0
	for i in count:
		var ahead := path[mini(i + 1, count - 1)] - path[maxi(i - 1, 0)]
		ahead = ahead.normalized()
		if side == Vector3.ZERO:
			side = ahead.cross(Vector3.UP if absf(ahead.y) < 0.9 else Vector3.RIGHT).normalized()
		side = (side - ahead * side.dot(ahead)).normalized()
		var up := side.cross(ahead)
		# Widen at a bend so that the bar keeps its thickness.
		var widen := 1.0
		if i > 0 and i < count - 1:
			widen = 1.0 / maxf(ahead.dot((path[i + 1] - path[i]).normalized()), 0.5)
		if i > 0:
			run += path[i].distance_to(path[i - 1])
		var ring: Array[Vector3] = []
		var spoke: Array[Vector3] = []
		for k in sides:
			var angle := TAU * k / sides
			var out := side * cos(angle) + up * sin(angle)
			spoke.append(out)
			ring.append(path[i] + out * radius * widen)
		rings.append(ring)
		spokes.append(spoke)
		runs.append(run)
	var shades: Array[Color] = [color, color, color, color]
	var step := TAU * radius / sides
	for i in count - 1:
		for k in sides:
			var j := (k + 1) % sides
			corners([rings[i][k], rings[i][j], rings[i + 1][j], rings[i + 1][k]],
					[spokes[i][k], spokes[i][j], spokes[i + 1][j], spokes[i + 1][k]], shades,
					[Vector2(k * step, runs[i]), Vector2((k + 1) * step, runs[i]),
					Vector2((k + 1) * step, runs[i + 1]), Vector2(k * step, runs[i + 1])])
	if caps:
		for end in 2:
			var ring: Array = rings[0] if end == 0 else rings[-1]
			for k in range(1, sides - 1, 2):
				var last: Vector3 = ring[mini(k + 2, sides - 1)]
				if end == 0:
					quad(last, ring[k + 1], ring[k], ring[0], color)
				else:
					quad(ring[0], ring[k], ring[k + 1], last, color)


## A flat round plate facing +Z of `face`, or a ring when `hole` is above zero.
func disc(face: Transform3D, radius: float, color: Color, sides := 24, hole := 0.0) -> void:
	for i in sides:
		var a := -TAU * i / sides
		var b := -TAU * (i + 1) / sides
		var pa := Vector3(cos(a), sin(a), 0.0)
		var pb := Vector3(cos(b), sin(b), 0.0)
		quad(face * (pa * hole), face * (pa * radius), face * (pb * radius), face * (pb * hole), color)


## Pulls an outline along the track. `rings` are track transforms in driving order and
## `from_m` is the chainage of the first. Every strip is [from, to, colour] across the
## track, with its outside on the left of the way from `from` to `to`.
func sweep(rings: Array[Transform3D], strips: Array, from_m := 0.0) -> void:
	var runs: Array[float] = [from_m]
	for i in range(1, rings.size()):
		runs.append(runs[-1] + rings[i].origin.distance_to(rings[i - 1].origin))
	var v := 0.0
	for strip: Array in strips:
		var a := Vector3(strip[0].x, strip[0].y, 0.0)
		var b := Vector3(strip[1].x, strip[1].y, 0.0)
		var normal := Vector3(a.y - b.y, b.x - a.x, 0.0).normalized()
		var width := a.distance_to(b)
		var first := _points.size()
		for i in rings.size():
			var ring := rings[i]
			var n := ring.basis * normal
			var along := -ring.basis.z
			# v grows from a to b.
			var hand := 1.0 if n.cross(along).dot(ring.basis * (b - a)) < 0.0 else -1.0
			_points.append(ring * a - origin)
			_points.append(ring * b - origin)
			_normals.append(n)
			_normals.append(n)
			_tangents.append_array([along.x, along.y, along.z, hand, along.x, along.y, along.z, hand])
			_colors.append(strip[2])
			_colors.append(strip[2])
			_uvs.append(Vector2(runs[i], v))
			_uvs.append(Vector2(runs[i], v + width))
		for i in rings.size() - 1:
			var k := first + i * 2
			_indices.append_array([k, k + 2, k + 3, k, k + 3, k + 1])
		v += width


## Part of the sign sheet on a board that faces +Z of `face`. `at` is the middle, `size` the
## width and height in metres. `glow` lets the letters shine. `sway` moves the lower edge.
func sign_quad(face: Transform3D, at: Vector2, size: Vector2, cell: Rect2, board: Color, ink: Color,
		glow := 0.0, sway := 0.0) -> void:
	var rows := 1 if sway == 0.0 else 6
	for r in rows:
		var t0 := float(r) / rows
		var t1 := float(r + 1) / rows
		var left := at.x - size.x * 0.5
		var right := at.x + size.x * 0.5
		var top := at.y + size.y * (0.5 - t0)
		var low := at.y + size.y * (0.5 - t1)
		var u0 := cell.position / SignCells.SHEET
		var u1 := cell.end / SignCells.SHEET
		var v0 := lerpf(u0.y, u1.y, t0)
		var v1 := lerpf(u0.y, u1.y, t1)
		quad_uv(face * Vector3(left, low, 0), face * Vector3(left, top, 0), face * Vector3(right, top, 0),
				face * Vector3(right, low, 0), board,
				Vector2(u0.x, v1), Vector2(u0.x, v0), Vector2(u1.x, v0), Vector2(u1.x, v1))
		for i in 4:
			_ink.append_array([ink.r8, ink.g8, ink.b8, roundi(glow * 255.0)])
		var s0 := sway * t0 * t0
		var s1 := sway * t1 * t1
		_sway.append_array([Vector2(s1, 0), Vector2(s0, 0), Vector2(s0, 0), Vector2(s1, 0)])


func add_to(mesh: ArrayMesh, material: Material) -> void:
	if is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _points
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_TANGENT] = _tangents
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_TEX_UV] = _uvs
	arrays[Mesh.ARRAY_INDEX] = _indices
	var format := 0
	if not _ink.is_empty():
		arrays[Mesh.ARRAY_TEX_UV2] = _sway
		arrays[Mesh.ARRAY_CUSTOM0] = _ink
		format = Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, format)
	mesh.surface_set_material(mesh.get_surface_count() - 1, material)
