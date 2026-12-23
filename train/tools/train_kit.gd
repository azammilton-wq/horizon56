class_name TrainKit
extends RefCounted
## Modelling tools for build_model.gd. Collects triangles by material name, bakes
## soft shade into the vertex colours and gives ArrayMesh resources with LODs.
##
## Car space: origin at rail top in the middle of the car, -Z forward, +Y up.
## UVs are in metres on the main plane of a surface, unless a sheet cell is given.

## Directions tried for the baked shade. Fewer is faster and coarser.
static var bake_rays := 48

class Part:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var c := PackedColorArray()

var parts: Dictionary[String, Part] = {}
## Moves everything added next, for parts that are modelled at their own origin.
var at := Transform3D.IDENTITY
## Longest edge of flat faces. Smaller gives finer baked shade.
var max_edge := 1.2


func _part(name: String) -> Part:
	if not parts.has(name):
		parts[name] = Part.new()
	return parts[name]


# --- Triangles ---

func vert3(name: String, p: Array, n: Array, uv: Array, color: Color) -> void:
	var part := _part(name)
	var a: Vector3 = at * (p[0] as Vector3)
	var b: Vector3 = at * (p[1] as Vector3)
	var c: Vector3 = at * (p[2] as Vector3)
	var cross := (b - a).cross(c - a)
	if cross.length_squared() < 1e-14:
		return
	var order: Array[int] = [0, 1, 2]
	if cross.dot(at.basis * ((n[0] as Vector3) + (n[1] as Vector3) + (n[2] as Vector3))) > 0.0:
		order = [0, 2, 1]
	for i in order:
		part.v.append([a, b, c][i])
		part.n.append((at.basis * (n[i] as Vector3)).normalized())
		part.uv.append(uv[i])
		part.c.append(color)


static func plane_uv(p: Vector3, n: Vector3) -> Vector2:
	var a := n.abs()
	if a.x >= a.y and a.x >= a.z:
		return Vector2(p.z, -p.y)
	if a.y >= a.z:
		return Vector2(p.z, p.x)
	return Vector2(p.x, -p.y)


func tri(name: String, a: Vector3, b: Vector3, c: Vector3, facing: Vector3, color := Color.WHITE) -> void:
	var n := (b - a).cross(c - a).normalized()
	if n.dot(facing) < 0.0:
		n = -n
	vert3(name, [a, b, c], [n, n, n], [plane_uv(a, n), plane_uv(b, n), plane_uv(c, n)], color)


## Smooth quad with a normal at each corner. Corners go round.
func smooth(name: String, p: Array, n: Array, color := Color.WHITE, uv: Array = []) -> void:
	if uv.is_empty():
		var middle: Vector3 = (n[0] as Vector3) + n[1] + n[2] + n[3]
		uv = [plane_uv(p[0], middle), plane_uv(p[1], middle), plane_uv(p[2], middle), plane_uv(p[3], middle)]
	vert3(name, [p[0], p[1], p[2]], [n[0], n[1], n[2]], [uv[0], uv[1], uv[2]], color)
	vert3(name, [p[0], p[2], p[3]], [n[0], n[2], n[3]], [uv[0], uv[2], uv[3]], color)


## Flat quad, corners going round. Split up so that no edge is longer than max_edge.
## cell: part of a texture sheet, 0 to 1, with a at its bottom left and b at its bottom right.
func quad(name: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, facing: Vector3, color := Color.WHITE, cell := Rect2()) -> void:
	var n := (c - a).cross(d - b).normalized()
	if n.dot(facing) < 0.0:
		n = -n
	var nu := maxi(1, ceili(maxf(a.distance_to(b), d.distance_to(c)) / max_edge))
	var nv := maxi(1, ceili(maxf(a.distance_to(d), b.distance_to(c)) / max_edge))
	for i in nu:
		for j in nv:
			var p: Array = []
			var uv: Array = []
			for k: Vector2 in [Vector2(i, j), Vector2(i + 1, j), Vector2(i + 1, j + 1), Vector2(i, j + 1)]:
				var u := k.x / nu
				var v := k.y / nv
				var point := a.lerp(b, u).lerp(d.lerp(c, u), v)
				p.append(point)
				uv.append(plane_uv(point, n) if not cell.has_area()
						else cell.position + Vector2(u, 1.0 - v) * cell.size)
			smooth(name, p, [n, n, n, n], color, uv)


# --- Solids ---

## A box with rounded-looking chamfered edges. skip: faces left out, as "x-", "y+" and so on.
func box(name: String, lo: Vector3, hi: Vector3, color := Color.WHITE, bevel := 0.0, skip := "") -> void:
	var middle := (lo + hi) * 0.5
	var half := (hi - lo) * 0.5
	bevel = minf(bevel, minf(half.x, minf(half.y, half.z)) * 0.95)
	var corner := func(s: Vector3, axis: int) -> Vector3:
		var p := half * s
		for k in 3:
			if k != axis:
				p[k] -= s[k] * bevel
		return middle + p
	for axis in 3:
		var u := (axis + 1) % 3
		var w := (axis + 2) % 3
		for side: float in [-1.0, 1.0]:
			var normal := Vector3.ZERO
			normal[axis] = side
			var points: Array[Vector3] = []
			for k: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				var s := Vector3.ZERO
				s[axis] = side
				s[u] = k.x
				s[w] = k.y
				points.append(corner.call(s, axis))
			if not skip.contains("xyz"[axis] + ("+" if side > 0.0 else "-")):
				quad(name, points[0], points[1], points[2], points[3], normal, color)
	if bevel <= 0.0:
		return
	for axis in 3:  # the edges that run along this axis
		var u := (axis + 1) % 3
		var w := (axis + 2) % 3
		for su: float in [-1.0, 1.0]:
			for sw: float in [-1.0, 1.0]:
				var s0 := Vector3.ZERO
				s0[u] = su
				s0[w] = sw
				s0[axis] = -1.0
				var s1 := s0
				s1[axis] = 1.0
				var nu := Vector3.ZERO
				nu[u] = su
				var nw := Vector3.ZERO
				nw[w] = sw
				smooth(name, [corner.call(s0, u), corner.call(s1, u), corner.call(s1, w), corner.call(s0, w)],
						[nu, nu, nw, nw], color)
	for i in 8:
		var s := Vector3(1 if i & 1 else -1, 1 if i & 2 else -1, 1 if i & 4 else -1)
		vert3(name, [corner.call(s, 0), corner.call(s, 1), corner.call(s, 2)],
				[Vector3(s.x, 0, 0), Vector3(0, s.y, 0), Vector3(0, 0, s.z)], [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO], color)


## A round bar along a path, with closed ends.
func tube(name: String, path: Array[Vector3], radius: float, sides := 10, color := Color.WHITE, closed := false) -> void:
	# Extra rings, so that shade at an end does not spread along the whole bar.
	if not closed:
		var fine: Array[Vector3] = [path[0]]
		for i in path.size() - 1:
			var long := path[i].distance_to(path[i + 1])
			var way := path[i].direction_to(path[i + 1])
			if long > 0.4:
				fine.append(path[i] + way * 0.08)
				var pieces := ceili((long - 0.16) / 0.6)
				for k in range(1, pieces):
					fine.append(path[i] + way * (0.08 + (long - 0.16) * k / pieces))
				fine.append(path[i + 1] - way * 0.08)
			fine.append(path[i + 1])
		path = fine
	var count := path.size()
	var rings: Array = []
	var normals: Array = []
	var side := Vector3.ZERO
	for i in count:
		var before := path[(i - 1 + count) % count] if closed or i > 0 else path[i]
		var after := path[(i + 1) % count] if closed or i < count - 1 else path[i]
		var along := (after - before).normalized()
		if side == Vector3.ZERO:
			side = along.cross(Vector3.UP if absf(along.y) < 0.9 else Vector3.RIGHT)
		side = (side - along * side.dot(along)).normalized()
		var other := along.cross(side)
		var ring: Array[Vector3] = []
		var ring_n: Array[Vector3] = []
		for k in sides:
			var a := TAU * k / sides
			var n := side * cos(a) + other * sin(a)
			ring.append(path[i] + n * radius)
			ring_n.append(n)
		rings.append(ring)
		normals.append(ring_n)
	for i in (count if closed else count - 1):
		var j := (i + 1) % count
		for k in sides:
			var l := (k + 1) % sides
			smooth(name, [rings[i][k], rings[i][l], rings[j][l], rings[j][k]],
					[normals[i][k], normals[i][l], normals[j][l], normals[j][k]], color)
	if not closed:
		for end: int in [0, count - 1]:
			var out := (path[end] - path[1 if end == 0 else count - 2]).normalized()
			for k in range(1, sides - 1):
				tri(name, rings[end][0], rings[end][k], rings[end][k + 1], out, color)


## Turned shape: profile points are (radius, position along axis).
func lathe(name: String, origin: Vector3, axis: Vector3, profile: Array[Vector2], segments := 20, color := Color.WHITE) -> void:
	var u := axis.cross(Vector3.UP if absf(axis.y) < 0.9 else Vector3.RIGHT).normalized()
	var w := axis.cross(u)
	for i in profile.size() - 1:
		var p := profile[i]
		var q := profile[i + 1]
		var slope := Vector2(q.y - p.y, p.x - q.x).normalized()  # outward for profiles that run along +axis
		for k in segments:
			var r0 := u * cos(TAU * k / segments) + w * sin(TAU * k / segments)
			var r1 := u * cos(TAU * (k + 1) / segments) + w * sin(TAU * (k + 1) / segments)
			var n0 := r0 * slope.x + axis * slope.y
			var n1 := r1 * slope.x + axis * slope.y
			smooth(name, [origin + r0 * p.x + axis * p.y, origin + r1 * p.x + axis * p.y,
					origin + r1 * q.x + axis * q.y, origin + r0 * q.x + axis * q.y], [n0, n1, n1, n0], color)


# --- Panels with openings. A frame maps (x, y) of a panel to space, its basis.z is outward. ---

## Corners of a rounded rectangle, going round from the lower left corner.
static func rounded(r: Rect2, radius: float, steps := 5) -> Array[Vector2]:
	var points: Array[Vector2] = []
	if radius <= 0.0:
		return [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	var centres: Array[Vector2] = [r.position + Vector2(radius, radius), Vector2(r.end.x - radius, r.position.y + radius),
			r.end - Vector2(radius, radius), Vector2(r.position.x + radius, r.end.y - radius)]
	for i in 4:
		for k in steps + 1:
			points.append(centres[i] + Vector2.from_angle(PI + PI / 2.0 * (i + float(k) / steps)) * radius)
	return points


## A flat panel with one rounded hole. A margin round the hole and along the edges keeps
## baked shade from spreading over the whole panel.
func holed(name: String, frame: Transform3D, outer: Rect2, hole: Rect2, radius: float, color := Color.WHITE) -> void:
	var room := minf(minf(hole.position.x - outer.position.x, outer.end.x - hole.end.x),
			minf(hole.position.y - outer.position.y, outer.end.y - hole.end.y))
	var margin := minf(room * 0.3, 0.09)
	var core := outer.grow(-margin)
	var n := frame.basis.z
	var put := func(p: Vector2) -> Vector3: return frame * Vector3(p.x, p.y, 0.0)
	var edge := rounded(outer, 0.0)
	var corners := rounded(core, 0.0)
	var loop := rounded(hole.grow(margin), radius + margin)
	rim(name, frame, rounded(hole, radius), 0.0, loop, 0.0, Vector3(0, 0, 1), color)
	var per := loop.size() / 4
	for i in 4:
		var j := (i + 1) % 4
		quad(name, put.call(edge[i]), put.call(edge[j]), put.call(corners[j]), put.call(corners[i]), n, color)
		for k in per - 1:
			tri(name, put.call(corners[i]), put.call(loop[i * per + k]), put.call(loop[i * per + k + 1]), n, color)
		quad(name, put.call(corners[i]), put.call(corners[j]), put.call(loop[j * per]), put.call(loop[i * per + per - 1]), n, color)


## A strip between two loops with the same number of points, each at its own depth.
func rim(name: String, frame: Transform3D, a: Array[Vector2], da: float, b: Array[Vector2], db: float, facing: Vector3, color := Color.WHITE) -> void:
	# facing.z: outward share. facing.x: 1 looks into the opening, -1 looks away from it.
	var count := a.size()
	var middle := Vector2.ZERO
	for p in a:
		middle += p / count
	for i in count:
		var j := (i + 1) % count
		var p := a[i].lerp(a[j], 0.5)
		var edge := (a[j] - a[i]).normalized()
		var inward := Vector2(-edge.y, edge.x)
		if inward.dot(middle - p) < 0.0:
			inward = -inward
		var hint := frame.basis * (Vector3(inward.x, inward.y, 0.0) * facing.x + Vector3(0, 0, facing.z))
		var q: Array[Vector3] = [frame * Vector3(a[i].x, a[i].y, da), frame * Vector3(a[j].x, a[j].y, da),
				frame * Vector3(b[j].x, b[j].y, db), frame * Vector3(b[i].x, b[i].y, db)]
		quad(name, q[0], q[1], q[2], q[3], hint, color)


## A filled rounded rectangle.
func pane(name: String, frame: Transform3D, loop: Array[Vector2], depth: float, outward := 1.0, color := Color.WHITE) -> void:
	for i in range(1, loop.size() - 1):
		tri(name, frame * Vector3(loop[0].x, loop[0].y, depth), frame * Vector3(loop[i].x, loop[i].y, depth),
				frame * Vector3(loop[i + 1].x, loop[i + 1].y, depth), frame.basis.z * outward, color)


## A window: trim ring, rubber, reveal through the wall and the pane.
## depth: wall thickness to the inside.
func window(frame: Transform3D, hole: Rect2, radius: float, depth: float, trim: String, trim_width: float, glass := "glass") -> void:
	var edge := rounded(hole, radius)
	var out := rounded(hole.grow(trim_width), radius + trim_width)
	var in_edge := rounded(hole.grow(-0.022), maxf(radius - 0.022, 0.005))
	rim(trim, frame, out, 0.0, out, 0.006, Vector3(-1, 0, 0))
	rim(trim, frame, out, 0.006, edge, 0.006, Vector3(0, 0, 1))
	rim("rubber", frame, edge, 0.006, in_edge, -0.004, Vector3(1, 0, 1))
	pane(glass, frame, in_edge, -0.004)
	rim("frame_in", frame, in_edge, -0.012, edge, -depth, Vector3(1, 0, -1))


## A 2D outline (x, y) pulled along Z. Normals are smooth where the outline bends gently.
func sweep(name: String, outline: Array[Vector2], z0: float, z1: float, facing_from: Vector2, color := Color.WHITE, sharp := 0.8) -> void:
	var count := outline.size()
	var face: Array[Vector2] = []
	for i in count - 1:
		var e := outline[i + 1] - outline[i]
		var n := Vector2(e.y, -e.x).normalized()
		if n.dot((outline[i] + outline[i + 1]) * 0.5 - facing_from) < 0.0:
			n = -n
		face.append(n)
	var pieces := maxi(1, ceili(absf(z1 - z0) / max_edge))
	var v := 0.0
	for i in count - 1:
		var n0 := face[i]
		var n1 := face[i]
		if i > 0 and face[i - 1].dot(face[i]) > sharp:
			n0 = (face[i - 1] + face[i]).normalized()
		if i < count - 2 and face[i + 1].dot(face[i]) > sharp:
			n1 = (face[i + 1] + face[i]).normalized()
		var step := outline[i].distance_to(outline[i + 1])
		for k in pieces:
			var za := lerpf(z0, z1, float(k) / pieces)
			var zb := lerpf(z0, z1, float(k + 1) / pieces)
			smooth(name, [Vector3(outline[i].x, outline[i].y, za), Vector3(outline[i].x, outline[i].y, zb),
					Vector3(outline[i + 1].x, outline[i + 1].y, zb), Vector3(outline[i + 1].x, outline[i + 1].y, za)],
					[Vector3(n0.x, n0.y, 0), Vector3(n0.x, n0.y, 0), Vector3(n1.x, n1.y, 0), Vector3(n1.x, n1.y, 0)], color,
					[Vector2(za, v), Vector2(zb, v), Vector2(zb, v + step), Vector2(za, v + step)])
		v += step


# --- Shade and output ---

## Darkens the vertex colours where nearby surfaces of `blockers` close off the view.
## Parts that stand out less than `lift` cast no shade.
func bake(blockers: Array[TrainKit], reach: float, floor_shade: float, lift := 0.006) -> void:
	var faces := PackedVector3Array()
	for kit in blockers:
		for name in kit.parts:
			if not name.begins_with("glass") and not name.begins_with("light"):
				faces.append_array(kit.parts[name].v)
	var solid := TriangleMesh.new()
	solid.create_from_faces(faces)
	var rays: Array[Vector3] = []
	for i in bake_rays:  # even spread over a cosine-weighted dome
		var r := sqrt((i + 0.5) / bake_rays)
		var a := i * 2.399963
		rays.append(Vector3(r * cos(a), sqrt(1.0 - r * r), r * sin(a)))
	var done := {}
	for name in parts:
		if name.begins_with("glass") or name.begins_with("light") \
				or name.begins_with("lamp"):
			continue
		var part := parts[name]
		for i in part.v.size():
			var key := "%s%s" % [part.v[i].snappedf(0.004), part.n[i].snappedf(0.05)]
			if not done.has(key):
				var n := part.n[i]
				var side := n.cross(Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT).normalized()
				var basis := Basis(side, n, side.cross(n))
				# Start a little inside the triangle, so that corners do not hide in their neighbours.
				var middle := (part.v[i - i % 3] + part.v[i - i % 3 + 1] + part.v[i - i % 3 + 2]) / 3.0
				var from := part.v[i].move_toward(middle, minf(0.012, 0.2 * part.v[i].distance_to(middle))) + n * lift
				var open := 0.0
				for ray in rays:
					var to := basis * ray
					var hit := solid.intersect_ray(from, to)
					if hit.is_empty():
						open += 1.0
					else:
						open += smoothstep(0.0, reach, from.distance_to(hit["position"]))
				done[key] = lerpf(floor_shade, 1.0, open / bake_rays)
			var shade: float = done[key]
			var c := part.c[i]
			part.c[i] = Color(c.r * shade, c.g * shade, c.b * shade, c.a)


func triangles() -> int:
	var total := 0
	for name in parts:
		total += parts[name].v.size() / 3
	return total


## The finished mesh. Surfaces carry their material's name and no material.
func mesh() -> ArrayMesh:
	var out := ImporterMesh.new()
	var names: Array = parts.keys()
	names.sort()
	for name: String in names:
		var part := parts[name]
		if part.v.is_empty():
			continue
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in part.v.size():
			st.set_normal(part.n[i])
			st.set_uv(part.uv[i])
			st.set_color(part.c[i])
			st.add_vertex(part.v[i])
		st.index()
		st.generate_tangents()
		st.optimize_indices_for_cache()
		out.add_surface(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays(), [], {}, null, name)
	if triangles() > 600:  # small ones are pictures and lamps, which must keep their shape
		out.generate_lods(60.0, 25.0, [])
	return out.get_mesh()
