extends SceneTree
## Builds the train's meshes and saves them in train/model/.
##
##   godot --headless --path . --script res://train/tools/build_model.gd [-- fast]
##
## Run it again after a change here or in train_mesh.gd. The game only loads the
## results, so it starts quickly. Shapes follow photographs of the real train;
## parts that no photograph shows are marked "guess".

const M := preload("res://train/train_mesh.gd")
const OUT := "res://train/model/"
const LIGHT_X := 0.70
const RAIL_X := 0.62
const RAIL_Y := 2.98

# Tints that multiply the material's colour.
const WHITE := Color.WHITE
const DARK := Color(0.45, 0.45, 0.47)
const MID := Color(0.75, 0.75, 0.76)


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var started := Time.get_ticks_msec()
	if OS.get_cmdline_user_args().has("fast"):  # rough shade, for trying shapes
		TrainKit.bake_rays = 6

	var head := _body(true)
	var middle := _body(false)
	var nose := _nose()
	var under := _underframe()
	var bogie := _bogie()
	var axle := _wheelset()
	var leaves: Array[TrainKit] = [_leaves(-1), _leaves(1)]
	var saloon := _interior(false)
	var head_saloon := _interior(true)
	var far_saloon := _simple_interior()
	var cab := _cab()

	var stand := TrainKit.new()  # rails, so that the underside is darker
	stand.box("x", Vector3(-1.6, -0.3, -10), Vector3(1.6, -0.18, 10))
	head.bake([head, nose, under, stand, leaves[0], leaves[1]], 0.5, 0.35, 0.02)
	middle.bake([middle, under, stand, leaves[0], leaves[1]], 0.5, 0.35, 0.02)
	nose.bake([head, nose, under, stand], 0.45, 0.4)
	under.bake([middle, under, stand], 0.8, 0.25)
	bogie.bake([bogie, axle], 0.5, 0.3)
	axle.bake([axle], 0.4, 0.4)
	for kit in leaves:
		kit.bake([middle, kit], 0.15, 0.6)
	saloon.bake([saloon], 1.0, 0.28)
	head_saloon.bake([head_saloon], 1.0, 0.28)
	cab.bake([cab], 0.8, 0.3)

	var all := {"body_head": head, "body_mid": middle, "nose": nose, "under": under, "bogie": bogie, "axle": axle,
		"doors_front": leaves[0], "doors_back": leaves[1], "saloon": saloon, "saloon_head": head_saloon,
		"saloon_far": far_saloon, "cab": cab, "lever": _lever(), "lamps": _lamps(), "display": _display(),
		"wiper1": _wiper(0), "wiper2": _wiper(1), "wiper3": _wiper(2),
		"panto_base": _panto_base(), "panto_low": _panto_low(), "panto_high": _panto_high(), "panto_head": _panto_head()}
	for name: String in all:
		var kit: TrainKit = all[name]
		var error := ResourceSaver.save(kit.mesh(), OUT + name + ".res", ResourceSaver.FLAG_COMPRESS)
		print("%s: %d triangles, %d materials%s" % [name, kit.triangles(), kit.parts.size(),
				"" if error == OK else " NOT SAVED"])
	print("built in %.1f s" % ((Time.get_ticks_msec() - started) / 1000.0))
	quit()


## Panel frame of a car side: x runs along the car, y is up, z points out.
func _side(side: int, x: float) -> Transform3D:
	return Transform3D(Basis(Vector3(0, 0, -side), Vector3.UP, Vector3(side, 0, 0)), Vector3(side * x, 0, 0))


## A rectangle on that panel from z0 to z1 of the car.
func _on_side(side: int, z0: float, z1: float, y0: float, y1: float) -> Rect2:
	return Rect2(minf(-side * z0, -side * z1), y0, absf(z1 - z0), y1 - y0)


# --- Outside ---

func _body(with_cab: bool) -> TrainKit:
	var m := TrainKit.new()
	m.max_edge = 0.7
	var front := M.NOSE_START if with_cab else -M.HALF_BODY
	const LOW := M.BODY_BOTTOM
	const HIGH := M.STRIPE_LOW
	for side: int in [-1, 1]:
		var f := _side(side, M.HALF_WIDTH)
		var out := Vector3(side, 0, 0)
		var x := side * M.HALF_WIDTH
		var at := front
		for door in M.DOOR_Z:
			var z0 := door - M.DOOR_HALF
			var z1 := door + M.DOOR_HALF
			_side_panel(m, side, f, at, z0, with_cab)
			at = z1
			# Lintel, sill and the recess of the doorway.
			_rect(m, "steel", side, x, z0, z1, M.DOOR_TOP, HIGH)
			_rect(m, "steel", side, x, z0, z1, LOW, M.FLOOR)
			var hole := _on_side(side, z0, z1, M.FLOOR, M.DOOR_TOP)
			var loop := TrainKit.rounded(hole, 0.0)
			m.rim("steel_dark", f, loop, 0.0, loop, -0.115, Vector3(1, 0, 0), MID)
			# Slim frame round the doorway, and the door lamp above it.
			var ring := TrainKit.rounded(hole.grow(0.035), 0.0)
			m.rim("steel_dark", f, ring, 0.0, ring, 0.008, Vector3(-1, 0, 0))
			m.rim("steel_dark", f, ring, 0.008, loop, 0.008, Vector3(0, 0, 1))
			m.box("steel_dark", Vector3(minf(x, x + side * 0.05), 1.09, z0), Vector3(maxf(x, x + side * 0.05), M.FLOOR, z1), MID, 0.006)
			m.box("lamp_off", Vector3(minf(x, x + side * 0.02), 3.12, door - 0.03), Vector3(maxf(x, x + side * 0.02), 3.17, door + 0.03), Color(1, 0.35, 0.1), 0.006)
		_side_panel(m, side, f, at, M.HALF_BODY, with_cab)

		# Weld line under the windows, and the lip along the bottom.
		var zs: Array[float] = [front if not with_cab else -8.18]
		for door in M.DOOR_Z:
			zs.append(door - M.DOOR_HALF - 0.035)
			zs.append(door + M.DOOR_HALF + 0.035)
		zs.append(M.HALF_BODY)
		for i in range(0, zs.size(), 2):
			if zs[i + 1] - zs[i] > 0.1:
				m.box("steel", Vector3(minf(x, x + side * 0.005), 1.858, zs[i]), Vector3(maxf(x, x + side * 0.005), 1.874, zs[i + 1]), WHITE, 0.002)
		m.box("steel_dark", Vector3(minf(x - side * 0.05, x), LOW - 0.05, front), Vector3(maxf(x - side * 0.05, x), LOW, M.HALF_BODY), DARK)

		# The roof line stripe, broken by a plain piece beside two of the doors.
		var gaps: Array[float] = [-1.25, 3.7]
		var from := front
		for gap in gaps + ([M.HALF_BODY] as Array[float]):
			_shoulder(m, "stripe", side, from, gap, M.STRIPE_LOW, 3.44)
			if gap < M.HALF_BODY:
				_shoulder(m, "steel", side, gap, gap + 0.16, M.STRIPE_LOW, 3.44)
				from = gap + 0.16
		_shoulder(m, "roof", side, front, M.HALF_BODY, 3.44, M.ROOF_TOP)
		m.box("roof", Vector3(side * 1.36 - 0.03, 3.47, front), Vector3(side * 1.36 + 0.03, 3.50, M.HALF_BODY), MID, 0.008)
		for z: float in [-5.6, 0.9, 5.6]:  # speaker or camera domes in the stripe
			m.lathe("coat_light", Vector3(x, 3.33, z), Vector3(side, 0, 0), [Vector2(0.045, 0.0), Vector2(0.04, 0.02), Vector2(0.0, 0.04)], 12)

	_roof_gear(m, with_cab)
	_end_wall(m, 1)
	if not with_cab:
		_end_wall(m, -1)
	return m


func _rect(m: TrainKit, name: String, side: int, x: float, z0: float, z1: float, y0: float, y1: float, color := WHITE) -> void:
	m.quad(name, Vector3(x, y0, z0), Vector3(x, y0, z1), Vector3(x, y1, z1), Vector3(x, y1, z0), Vector3(side, 0, 0), color)


## The side between two doors: one wide window, or a narrow one at the car end.
func _side_panel(m: TrainKit, side: int, f: Transform3D, z0: float, z1: float, with_cab: bool) -> void:
	var middle := (z0 + z1) / 2.0
	var outer := _on_side(side, z0, z1, M.BODY_BOTTOM, M.STRIPE_LOW)
	if z1 - z0 > 2.0:
		var hole := _on_side(side, middle - M.WINDOW_HALF, middle + M.WINDOW_HALF, M.WINDOW_LOW, M.WINDOW_HIGH)
		m.holed("steel", f, outer, hole, 0.07)
		m.window(f, hole, 0.07, M.HALF_WIDTH - M.INNER_WIDTH, "rubber", 0.018)
	elif with_cab and middle < 0.0:
		_cab_door(m, side, f, z0, z1)
	else:
		middle += 0.05 * signf(middle)
		var hole := _on_side(side, middle - 0.27, middle + 0.27, M.WINDOW_LOW, M.WINDOW_HIGH)
		m.holed("steel", f, outer, hole, 0.07)
		m.window(f, hole, 0.07, M.HALF_WIDTH - M.INNER_WIDTH, "rubber", 0.018)
		# The bar across an opening window.
		var x := side * 1.468
		m.box("steel_dark", Vector3(x - 0.012, 2.60, middle - 0.25), Vector3(x + 0.012, 2.63, middle + 0.25))


func _cab_door(m: TrainKit, side: int, f: Transform3D, z0: float, z1: float) -> void:
	const DEEP := 0.07
	var door := _on_side(side, -8.82, -8.22, 1.0, 3.1)
	m.holed("steel", f, _on_side(side, z0, z1, M.BODY_BOTTOM, M.STRIPE_LOW), door, 0.03)
	var loop := TrainKit.rounded(door, 0.03)
	m.rim("steel_dark", f, loop, 0.0, loop, -DEEP, Vector3(1, 0, 0), MID)
	var back := f.translated_local(Vector3(0, 0, -DEEP))
	var pane := _on_side(side, -8.71, -8.33, 2.0, 2.96)
	m.holed("steel_door", back, door, pane, 0.05)
	m.window(back, pane, 0.05, 0.045, "steel_dark", 0.022)
	# Handle, and grab rails on both sides of the doorway.
	var x := side * (M.HALF_WIDTH - DEEP)
	m.box("chrome", Vector3(minf(x, x + side * 0.04), 1.98, -8.30), Vector3(maxf(x, x + side * 0.04), 2.02, -8.25), WHITE, 0.01)
	m.tube("chrome", [Vector3(x + side * 0.035, 1.995, -8.28), Vector3(x + side * 0.035, 1.99, -8.42)], 0.012, 8)


## A strip along the rounded shoulder and roof between two heights.
func _shoulder(m: TrainKit, name: String, side: int, z0: float, z1: float, y0: float, y1: float) -> void:
	var line: Array[Vector2] = []
	var steps := 3 if y1 < 3.5 else 14
	for i in steps + 1:
		var y := lerpf(y0, y1, float(i) / steps)
		if y1 >= M.ROOF_TOP:  # finer near the crown, where the outline turns flat
			y = lerpf(y0, y1, sin(float(i) / steps * PI / 2.0))
		line.append(Vector2(side * M.half_width(y), y))
	m.sweep(name, line, z0, z1, Vector2(0, 2.0), WHITE, 0.6)


func _roof_gear(m: TrainKit, with_cab: bool) -> void:
	# Two air conditioners: sloped ends, sloped louvred sides, fans on top.
	for z: float in [-3.9, 3.9]:
		var length := 1.75
		var low := 3.74
		var high := M.TOP
		var bottom: Array[Vector2] = [Vector2(-1.12, -length), Vector2(1.12, -length), Vector2(1.12, length), Vector2(-1.12, length)]
		var top: Array[Vector2] = [Vector2(-0.80, -length + 0.62), Vector2(0.80, -length + 0.62), Vector2(0.80, length - 0.25), Vector2(-0.80, length - 0.25)]
		for i in 4:
			var j := (i + 1) % 4
			var a := Vector3(bottom[i].x, low, z + bottom[i].y)
			var b := Vector3(bottom[j].x, low, z + bottom[j].y)
			var c := Vector3(top[j].x, high, z + top[j].y)
			var d := Vector3(top[i].x, high, z + top[i].y)
			var facing := ((a + b) / 2.0 - Vector3(0, low, z)) * 1.0 + Vector3.UP
			m.quad("roof", a, b, c, d, facing)
			if i % 2 == 1:  # louvres on the long sides
				var n := (c - a).cross(d - b).normalized()
				n = n if n.dot(facing) > 0.0 else -n
				var from := a.lerp(b, 0.36).lerp(d.lerp(c, 0.36), 0.14) + n * 0.004
				var to := a.lerp(b, 0.92).lerp(d.lerp(c, 0.92), 0.14) + n * 0.004
				var up := (d.lerp(c, 0.5) - a.lerp(b, 0.5)) * 0.74
				m.quad("rubber", from, to, to + up, from + up, n)
				for k in 8:
					var low_edge := up * (k / 8.0)
					var lift := n * 0.030 + up * 0.075
					m.quad("roof", from + low_edge, to + low_edge, to + low_edge + lift, from + low_edge + lift, n - up, MID)
					m.quad("roof", from + low_edge, to + low_edge, to + low_edge + lift, from + low_edge + lift, up - n, DARK)
		m.quad("roof", Vector3(-0.80, high, z - length + 0.62), Vector3(0.80, high, z - length + 0.62),
				Vector3(0.80, high, z + length - 0.25), Vector3(-0.80, high, z + length - 0.25), Vector3.UP)
		for k: float in [-0.45, 0.65]:
			m.lathe("roof", Vector3(0, high, z + k), Vector3.UP, [Vector2(0.44, 0.0), Vector2(0.42, 0.035), Vector2(0.38, 0.035), Vector2(0.38, 0.0)], 24, MID)
			m.lathe("rubber", Vector3(0, high + 0.004, z + k), Vector3.UP, [Vector2(0.38, 0.0), Vector2(0.0, 0.0)], 24)
			for r: float in [0.13, 0.25]:
				m.lathe("roof", Vector3(0, high + 0.012, z + k), Vector3.UP, [Vector2(r + 0.012, 0.0), Vector2(r, 0.01), Vector2(r - 0.012, 0.0)], 24, MID)
	# Cable duct between them, then aerials over the cab (two show in photographs).
	m.box("roof", Vector3(-0.35, 3.82, -2.1), Vector3(0.35, 3.93, 2.1), MID, 0.02)
	for z: float in [-0.9, 0.9]:
		m.box("roof", Vector3(0.45, 3.78, z - 0.3), Vector3(0.95, 3.93, z + 0.3), WHITE, 0.02)
	if with_cab:
		for x: float in [-0.55, 0.62]:
			m.box("roof", Vector3(x - 0.10, 3.74, -8.66), Vector3(x + 0.10, 3.86, -8.42), MID, 0.02)
			m.lathe("coat_light", Vector3(x, 3.86, -8.54), Vector3.UP, [Vector2(0.075, 0.0), Vector2(0.07, 0.12), Vector2(0.05, 0.16), Vector2(0.0, 0.17)], 14)
		m.lathe("rubber", Vector3(0.0, 3.85, -7.4), Vector3.UP, [Vector2(0.16, 0.0), Vector2(0.15, 0.05), Vector2(0.06, 0.12), Vector2(0.0, 0.12)], 16)


## A closed car end with half of the covered walkway to the next car.
func _end_wall(m: TrainKit, way: int) -> void:
	var z := way * M.HALF_BODY
	var out := Vector3(0, 0, way)
	var line: Array[Vector2] = [Vector2(M.HALF_WIDTH, M.BODY_BOTTOM), Vector2(M.HALF_WIDTH, M.SHOULDER)]
	for i in range(1, 13):
		var y := lerpf(M.SHOULDER, M.ROOF_TOP, sin(i / 12.0 * PI / 2.0))
		line.append(Vector2(M.half_width(y), y))
	for i in line.size() - 1:
		m.quad("steel", Vector3(-line[i].x, line[i].y, z), Vector3(line[i].x, line[i].y, z),
				Vector3(line[i + 1].x, line[i + 1].y, z), Vector3(-line[i + 1].x, line[i + 1].y, z), out, MID)
	# Folded rubber: frames that step in and out.
	for k in 3:
		var a := z + way * (0.035 * k)
		var b := z + way * (0.035 * k + 0.024)
		var grow := 0.0 if k % 2 == 0 else -0.03
		var ring := TrainKit.rounded(Rect2(-0.62 - grow, 1.0, 1.24 + 2.0 * grow, 2.22 + grow), 0.08)
		var f := Transform3D(Basis.IDENTITY if way > 0 else Basis(Vector3.LEFT, Vector3.UP, Vector3.FORWARD), Vector3.ZERO)
		m.rim("rubber", f, ring, a * way, ring, b * way, Vector3(-1, 0, 0))
		m.pane("rubber", f, ring, b * way)
	for x: float in [-1.0, 1.0]:  # cable hoses between the cars
		m.tube("rubber", [Vector3(x, 1.25, z), Vector3(x, 1.0, z + way * 0.09)] as Array[Vector3], 0.03, 8)
	m.box("coat_dark", Vector3(-0.14, 0.55, minf(z - way * 0.6, z + way * 0.1)), Vector3(0.14, 0.82, maxf(z - way * 0.6, z + way * 0.1)), MID, 0.02)


## Two leaves of every doorway on one side: the front (-1) or back (1) halves.
func _leaves(half: int) -> TrainKit:
	var m := TrainKit.new()
	const X := 1.432
	for door in M.DOOR_Z:
		var z0 := door if half > 0 else door - M.DOOR_HALF
		var z1 := z0 + M.DOOR_HALF
		var f := _side(-1, X)
		var leaf := _on_side(-1, z0, z1, M.FLOOR, M.DOOR_TOP)
		# The seal, then the red strip, then the plain steel with the window.
		var seal := door + half * 0.018
		var strip := door + half * 0.085
		_rect(m, "rubber", -1, -X - 0.004, minf(door, seal), maxf(door, seal), M.FLOOR, M.DOOR_TOP)
		_rect(m, "door_strip", -1, -X, minf(seal, strip), maxf(seal, strip), M.FLOOR, M.DOOR_TOP)
		var far := z1 if half > 0 else z0
		var plain := _on_side(-1, minf(strip, far), maxf(strip, far), M.FLOOR, M.DOOR_TOP)
		var middle := door + half * 0.375
		var pane := _on_side(-1, middle - 0.205, middle + 0.205, 1.93, 2.93)
		m.holed("steel_door", f, plain, pane, 0.10)
		m.window(f, pane, 0.10, 0.045, "steel_dark", 0.028)
		# Finger grip near the bottom of the strip.
		m.box("steel_dark", Vector3(-X - 0.006, 1.20, minf(door + half * 0.035, door + half * 0.065)),
				Vector3(-X, 1.36, maxf(door + half * 0.035, door + half * 0.065)), MID, 0.002)
		# Inside face.
		var g := Transform3D(Basis(Vector3(0, 0, -1), Vector3.UP, Vector3(1, 0, 0)), Vector3(-X + 0.045, 0, 0))
		var inner := Rect2(-z1, M.FLOOR, M.DOOR_HALF, M.DOOR_TOP - M.FLOOR)
		var in_pane := Rect2(-middle - 0.205, 1.93, 0.41, 1.0)
		m.holed("steel_in", g, inner, in_pane, 0.10)
		var ring := TrainKit.rounded(in_pane.grow(0.02), 0.12)
		var ring_in := TrainKit.rounded(in_pane, 0.10)
		m.rim("rubber_in", g, ring, 0.0, ring, 0.006, Vector3(-1, 0, 0))
		m.rim("rubber_in", g, ring, 0.006, ring_in, 0.004, Vector3(0, 0, 1))
		m.quad("rubber_in", Vector3(-X, M.FLOOR, door), Vector3(-X + 0.045, M.FLOOR, door), Vector3(-X + 0.045, M.DOOR_TOP, door),
				Vector3(-X, M.DOOR_TOP, door), Vector3(0, 0, -half))
		m.box("rubber_in", Vector3(-X + 0.045, M.FLOOR, minf(door, door + half * 0.02)), Vector3(-X + 0.049, M.DOOR_TOP, maxf(door, door + half * 0.02)))
		m.tube("chrome_in", [Vector3(-X + 0.075, 1.75, door + half * 0.10), Vector3(-X + 0.075, 2.55, door + half * 0.10)] as Array[Vector3], 0.011, 8)
	return m


# --- The front ---

func _nose() -> TrainKit:
	var m := TrainKit.new()
	_nose_skin(m, "livery", 0.0, 1, 0.87, 4.2)
	# Glass, set in slightly.
	for screen: Vector2 in [M.SCREEN_LEFT, M.SCREEN_DOOR]:
		var steps := 12
		for i in steps:
			for j in 6:
				var p: Array = []
				var n: Array = []
				for k: Vector2 in [Vector2(i, j), Vector2(i + 1, j), Vector2(i + 1, j + 1), Vector2(i, j + 1)]:
					var s := lerpf(screen.x, screen.y, k.x / steps)
					var t := lerpf(M.SCREEN_LOW, M.SCREEN_HIGH, k.y / 6.0)
					p.append(M.nose_point(s, t, 0.012))
					n.append(M.nose_normal(s, t))
				m.smooth("glass_front", p, n)

	# Decals: the emblem beside the first door on both sides, the number on the glass.
	for side: int in [-1, 1]:
		var x := side * (M.HALF_WIDTH + 0.003)
		var z := -8.18 + 0.02
		# There is no room between cab door and first door on this model, so it sits above the weld line behind the door.
		z = -6.42
		var a := Vector3(x, 2.62, z + side * 0.145)
		var b := Vector3(x, 2.62, z - side * 0.145)
		m.quad("decal", a, b, b + Vector3(0, 0.19, 0), a + Vector3(0, 0.19, 0), Vector3(side, 0, 0), WHITE,
				Rect2(5.0 / 460, 353.0 / 460, 104.0 / 460, 66.0 / 460))
	var corners: Array[Vector2] = [Vector2(-0.88, 2.98), Vector2(-1.14, 2.98), Vector2(-1.14, 3.08), Vector2(-0.88, 3.08)]
	var pts: Array[Vector3] = []
	for c in corners:
		pts.append(M.nose_point(c.x, c.y, -0.004))
	m.quad("decal", pts[0], pts[1], pts[2], pts[3], M.nose_normal(-1.0, 3.0), WHITE, Rect2(126.0 / 460, 356.0 / 460, 56.0 / 460, 25.0 / 460))

	# Side camera pods above the white panel.
	for side: int in [-1, 1]:
		m.tube("coat_light", [Vector3(side * 1.475, 3.02, -9.12), Vector3(side * 1.52, 3.02, -9.12), Vector3(side * 1.53, 3.0, -9.0)] as Array[Vector3], 0.035, 10)

	# Lamp housings: rims round the four lenses.
	for side: int in [-1, 1]:
		for lamp: Vector3 in [Vector3(1.17, 1.54, 0.066), Vector3(0.89, 1.40, 0.074)]:
			var n := M.nose_normal(side * lamp.x, lamp.y)
			m.lathe("coat_light", M.nose_point(side * lamp.x, lamp.y, 0.004), n, [Vector2(lamp.z + 0.022, 0.0), Vector2(lamp.z + 0.014, 0.016), Vector2(lamp.z, 0.012), Vector2(lamp.z - 0.004, 0.0)], 24)

	# Red skirt: a wrapped plough, open in the middle for the coupler.
	for side: int in [-1, 1]:
		var rows := 5
		var cols := 12
		for i in cols:
			for j in rows:
				var p: Array = []
				for k: Vector2 in [Vector2(i, j), Vector2(i + 1, j), Vector2(i + 1, j + 1), Vector2(i, j + 1)]:
					p.append(_skirt(side, k.x / cols, k.y / rows))
				var n: Vector3 = ((p[2] - p[0]) as Vector3).cross(p[3] - p[1]).normalized()
				if n.dot(Vector3(side * 0.6, 0, -1)) < 0.0:
					n = -n
				m.quad("skirt", p[0], p[1], p[2], p[3], n)
				m.quad("coat_dark", p[0], p[1], p[2], p[3], -n, DARK)
	m.box("skirt", Vector3(-0.80, 0.22, -9.82), Vector3(0.80, 0.33, -9.70), WHITE, 0.015)

	# Automatic coupler with its buffer beam (red and white tagged pin as in photographs).
	m.box("coat_dark", Vector3(-0.78, 0.40, -9.40), Vector3(0.78, 0.86, -9.30), DARK, 0.02)
	m.box("coat_light", Vector3(-0.09, 0.56, -9.72), Vector3(0.09, 0.76, -9.3), MID, 0.02)
	m.box("coat_light", Vector3(-0.17, 0.50, -9.95), Vector3(0.17, 0.80, -9.72), WHITE, 0.03)
	m.lathe("coat_dark", Vector3(0.07, 0.65, -9.95), Vector3.FORWARD, [Vector2(0.09, 0.0), Vector2(0.075, 0.03), Vector2(0.0, 0.10)], 16, MID)
	m.box("rubber", Vector3(-0.13, 0.58, -9.965), Vector3(-0.03, 0.72, -9.95))
	m.box("skirt", Vector3(-0.05, 0.36, -9.88), Vector3(0.05, 0.50, -9.80), WHITE, 0.01)
	for side: int in [-1, 1]:
		m.box("coat_light", Vector3(side * 0.42 - 0.06, 0.52, -9.52), Vector3(side * 0.42 + 0.06, 0.82, -9.38), MID, 0.02)
		m.tube("rubber", [Vector3(side * 0.24, 0.6, -9.7), Vector3(side * 0.34, 0.45, -9.62), Vector3(side * 0.42, 0.55, -9.45)] as Array[Vector3], 0.022, 8)
	m.quad("coat_dark", Vector3(-1.46, 0.90, -8.9), Vector3(1.46, 0.90, -8.9), Vector3(1.2, 0.90, -9.78), Vector3(-1.2, 0.90, -9.78), Vector3.DOWN, DARK)
	return m


## Skirt surface: u from the coupler opening round to the side, v from bottom to top.
## One wiper with its arm at rest, in the frame of TrainMesh.wiper_frame().
func _wiper(i: int) -> TrainKit:
	var m := TrainKit.new()
	var w := M.WIPERS[i]
	var local := M.wiper_frame(i).affine_inverse()
	var on := func(s: float, t: float, out: float) -> Vector3: return local * M.nose_point(s, t, -out)
	m.lathe("rubber", Vector3.ZERO, Vector3(0, 0, -1), [Vector2(0.03, 0.0), Vector2(0.026, 0.035), Vector2(0.0, 0.04)], 12)
	m.tube("rubber", [on.call(w.x, w.y, 0.025), on.call(w.z, w.w, 0.05)] as Array[Vector3], 0.009, 6)
	var dir := Vector2(w.z - w.x, w.w - w.y).normalized() * 0.40
	m.tube("rubber", [on.call(w.z - dir.x * 0.55, w.w - dir.y * 0.55, 0.03), on.call(w.z + dir.x * 0.75, w.w + dir.y * 0.75, 0.03)] as Array[Vector3], 0.011, 6)
	return m


func _skirt(side: int, u: float, v: float) -> Vector3:
	var s := lerpf(0.78, 1.86, u)
	var top := M.nose_point(side * s, 0.88, 0.02)
	var y := lerpf(0.22, 0.87, v)
	var tuck := 1.0 - v
	# It tapers inwards and backwards towards the rails.
	return Vector3(top.x * (1.0 - 0.17 * tuck * smoothstep(0.0, 0.5, u)), y, top.z + tuck * 0.10 + tuck * u * 0.25 * -0.4)


## The curved skin of the front with holes for the windows. facing 1 outside, -1 cab side.
func _nose_skin(m: TrainKit, name: String, inset: float, facing: int, low: float, high: float) -> void:
	var ss: Array[float] = []
	for s: float in [-2.24, -1.99, -1.74, -1.66, -1.56, -1.47, -1.38, -1.29, -1.2, -1.0, -0.8, -0.6, -0.4, -0.2, 0.0, 0.2, 0.4,
			0.6, 0.66, 0.8, 1.0, 1.2, 1.29, 1.38, 1.47, 1.56, 1.66, 1.74, 1.99, 2.24]:
		ss.append(s)
	var ts: Array[float] = [low]
	for t: float in [1.05, 1.3, 1.6, 1.8, 1.93, M.SCREEN_LOW, 2.3, 2.6, 2.9, M.SCREEN_HIGH, 3.2, 3.3, 3.4, 3.5, 3.6, 3.7, 3.8, 3.9, 4.0, 4.1, 4.2]:
		if t > low and t < high:
			ts.append(t)
	ts.append(high)
	for i in ss.size() - 1:
		for j in ts.size() - 1:
			var ms := (ss[i] + ss[i + 1]) / 2.0
			var mt := (ts[j] + ts[j + 1]) / 2.0
			if mt > M.SCREEN_LOW and mt < M.SCREEN_HIGH and ((ms > M.SCREEN_LEFT.x and ms < M.SCREEN_LEFT.y)
					or (ms > M.SCREEN_DOOR.x and ms < M.SCREEN_DOOR.y)):
				continue
			var p: Array = []
			var n: Array = []
			var uv: Array = []
			for k: Vector2 in [Vector2(ss[i], ts[j]), Vector2(ss[i + 1], ts[j]), Vector2(ss[i + 1], ts[j + 1]), Vector2(ss[i], ts[j + 1])]:
				p.append(M.nose_point(k.x, k.y, inset))
				n.append(M.nose_normal(k.x, k.y) * facing)
				uv.append(M.nose_uv(k.x, k.y) if facing > 0 else k)
			m.smooth(name, p, n, WHITE, uv)


func _lamps() -> TrainKit:
	var m := TrainKit.new()
	for side: int in [-1, 1]:
		for lamp: Array in [["lamp_outer", 1.17, 1.54, 0.064], ["lamp_inner", 0.89, 1.40, 0.072]]:
			var s: float = side * (lamp[1] as float)
			var r: float = lamp[3]
			var at := M.nose_point(s, lamp[2])
			var out := M.nose_normal(s, lamp[2])
			m.lathe(lamp[0], at, out, [Vector2(r * 0.74, 0.008), Vector2(r * 0.5, 0.013), Vector2(0.0, 0.016)], 20)
			# A dark ring, so that a lit lamp stands out from the white paint.
			m.lathe("lamp_ring", at, out, [Vector2(r, 0.006), Vector2(r * 0.74, 0.008)], 20)
	return m


func _display() -> TrainKit:
	var m := TrainKit.new()
	# Slightly in front of the paint; the sheet's top left cell is the destination.
	const COLS := 8
	const ROWS := 5
	for i in COLS:
		for j in ROWS:
			var p: Array[Vector3] = []
			for k: Vector2 in [Vector2(i, j), Vector2(i + 1, j), Vector2(i + 1, j + 1), Vector2(i, j + 1)]:
				p.append(M.nose_point(lerpf(0.42, -0.42, k.x / COLS), lerpf(3.255, 3.57, k.y / ROWS), -0.02))
			m.quad("led", p[0], p[1], p[2], p[3], Vector3(0, 0.3, -1), WHITE,
					Rect2(0.375 * i / COLS, 0.25 * (ROWS - 1 - j) / ROWS, 0.375 / COLS, 0.25 / ROWS))
	return m


# --- Below the floor ---

func _underframe() -> TrainKit:
	var m := TrainKit.new()
	m.quad("coat_dark", Vector3(-1.45, 0.92, -9.6), Vector3(1.45, 0.92, -9.6), Vector3(1.45, 0.92, 9.6), Vector3(-1.45, 0.92, 9.6), Vector3.DOWN, DARK)
	# Equipment boxes: sizes and order are a guess, the mix follows photographs.
	for item: Array in [[-1, -4.7, -3.3, 0.36, "coat_light"], [-1, -3.15, -1.2, 0.30, "coat_light"], [-1, 0.9, 2.2, 0.42, "coat_mid"], [-1, 2.35, 4.6, 0.33, "coat_light"],
			[1, -4.6, -2.4, 0.33, "coat_light"], [1, -2.2, -1.5, 0.45, "coat_mid"], [1, 0.4, 2.6, 0.30, "coat_light"], [1, 2.8, 4.6, 0.38, "coat_mid"]]:
		var side: int = item[0]
		var x0 := 0.62 * side
		var x1 := 1.34 * side
		var z0: float = item[1]
		var z1: float = item[2]
		m.box(item[4], Vector3(minf(x0, x1), item[3], z0), Vector3(maxf(x0, x1), 0.93, z1), WHITE, 0.02)
		# Lids with latches on the side that people see.
		var count := maxi(1, roundi((z1 - z0) / 0.65))
		for k in count:
			var a := lerpf(z0, z1, (k + 0.06) / count)
			var b := lerpf(z0, z1, (k + 0.94) / count)
			m.box(item[4], Vector3(minf(x1, x1 + side * 0.014), float(item[3]) + 0.05, a), Vector3(maxf(x1, x1 + side * 0.014), 0.86, b), Color(0.92, 0.92, 0.92), 0.006)
			for h: float in [0.2, 0.8]:
				m.box("chrome", Vector3(minf(x1, x1 + side * 0.028), 0.80, lerpf(a, b, h) - 0.02), Vector3(maxf(x1, x1 + side * 0.028), 0.84, lerpf(a, b, h) + 0.02), MID, 0.004)
	for z: float in [-0.75, -0.15]:  # air tanks
		m.lathe("coat_light", Vector3(-1.05, 0.62, z - 0.1), Vector3(0, 0, 1), [Vector2(0.0, -0.18), Vector2(0.14, -0.15), Vector2(0.2, -0.06), Vector2(0.2, 0.34), Vector2(0.14, 0.43), Vector2(0.0, 0.46)], 18)
	m.lathe("coat_mid", Vector3(1.02, 0.63, -1.2), Vector3(0, 0, 1), [Vector2(0.0, 0.0), Vector2(0.2, 0.02), Vector2(0.2, 1.3), Vector2(0.0, 1.32)], 18)
	for x: float in [-1.40, 1.40]:  # pipes and cable trays
		m.tube("coat_mid", [Vector3(x, 0.88, -9.2), Vector3(x, 0.88, 9.2)] as Array[Vector3], 0.022, 6)
	m.box("coat_mid", Vector3(-0.45, 0.70, -5.0), Vector3(0.45, 0.92, 5.0), MID)
	return m


## A welded bogie at its own origin on rail top: side frames, springs, motors, brakes.
func _bogie() -> TrainKit:
	var m := TrainKit.new()
	for side: int in [-1, 1]:
		var x := side * 0.98
		# Side frame: high over the axles, low in the middle.
		var line: Array[Vector2] = [Vector2(-1.55, 0.66), Vector2(-1.25, 0.72), Vector2(-0.72, 0.70), Vector2(-0.45, 0.50), Vector2(0.45, 0.50), Vector2(0.72, 0.70), Vector2(1.25, 0.72), Vector2(1.55, 0.66)]
		for i in line.size() - 1:
			var a := line[i]
			var b := line[i + 1]
			for edge: Array in [[0.085, 0.085, Vector3.UP, -0.085, 0.085], [-0.085, -0.085, Vector3.DOWN, -0.085, 0.085]]:
				m.quad("coat_light", Vector3(x - 0.085, a.y + float(edge[0]), a.x), Vector3(x + 0.085, a.y + float(edge[0]), a.x),
						Vector3(x + 0.085, b.y + float(edge[0]), b.x), Vector3(x - 0.085, b.y + float(edge[0]), b.x), edge[2])
			for out: int in [-1, 1]:
				m.quad("coat_light", Vector3(x + out * 0.085, a.y - 0.085, a.x), Vector3(x + out * 0.085, b.y - 0.085, b.x),
						Vector3(x + out * 0.085, b.y + 0.085, b.x), Vector3(x + out * 0.085, a.y + 0.085, a.x), Vector3(out, 0, 0))
		for way: int in [-1, 1]:
			var z := way * M.AXLE
			m.box("coat_light", Vector3(x - 0.085, 0.575, way * 1.55 - 0.01), Vector3(x + 0.085, 0.745, way * 1.55 + 0.01))
			# Axle box, its springs and the damper.
			m.box("coat_light", Vector3(x - 0.10, 0.29, z - 0.17), Vector3(x + 0.10, 0.57, z + 0.17), MID, 0.03)
			m.lathe("coat_mid", Vector3(x + side * 0.10, 0.43, z), Vector3(side, 0, 0), [Vector2(0.12, 0.0), Vector2(0.11, 0.035), Vector2(0.03, 0.05), Vector2(0.0, 0.05)], 18)
			for k: float in [-0.26, 0.26]:
				for r in 5:
					m.lathe("rubber", Vector3(x, 0.34 + r * 0.055, z + k), Vector3.UP, [Vector2(0.055, 0.0), Vector2(0.075, 0.02), Vector2(0.055, 0.04)], 12)
				m.box("coat_light", Vector3(x - 0.08, 0.30, z + k - 0.08), Vector3(x + 0.08, 0.34, z + k + 0.08), MID)
			m.tube("coat_mid", [Vector3(x + side * 0.12, 0.42, z + way * 0.18), Vector3(x + side * 0.12, 0.72, z + way * 0.42)] as Array[Vector3], 0.028, 10)
		# Air spring between bogie and body.
		m.lathe("rubber", Vector3(x, 0.585, 0), Vector3.UP, [Vector2(0.20, 0.0), Vector2(0.27, 0.05), Vector2(0.28, 0.12), Vector2(0.24, 0.17), Vector2(0.27, 0.22), Vector2(0.25, 0.28), Vector2(0.16, 0.31)], 24)
		m.lathe("coat_light", Vector3(x, 0.90, 0), Vector3.UP, [Vector2(0.24, 0.0), Vector2(0.24, 0.03)], 24)
		m.tube("coat_mid", [Vector3(x + side * 0.14, 0.52, -0.6), Vector3(x + side * 0.14, 0.62, 0.55)] as Array[Vector3], 0.032, 10)
	m.box("coat_mid", Vector3(-0.92, 0.44, -0.28), Vector3(0.92, 0.66, 0.28), MID, 0.03)
	for way: int in [-1, 1]:  # motors
		m.lathe("coat_mid", Vector3(-0.42, 0.46, way * 0.58), Vector3.RIGHT, [Vector2(0.0, 0.0), Vector2(0.22, 0.01), Vector2(0.22, 0.72), Vector2(0.0, 0.73)], 16, MID)
	return m


## Two wheels on an axle, at the axle's middle, so that the node can turn.
func _wheelset() -> TrainKit:
	var m := TrainKit.new()
	for side: int in [-1, 1]:
		var axis := Vector3(side, 0, 0)
		var from := Vector3(side * 0.655, 0, 0)  # inner face, flange towards the middle
		m.lathe("wheel", from, axis, [Vector2(0.10, 0.02), Vector2(0.34, 0.03), Vector2(0.36, 0.0), Vector2(0.455, 0.0), Vector2(0.458, 0.022), Vector2(0.436, 0.032)], 36, MID)
		m.lathe("tread", from, axis, [Vector2(0.436, 0.032), Vector2(0.430, 0.05), Vector2(0.427, 0.135)], 36)
		m.lathe("wheel", from, axis, [Vector2(0.427, 0.135), Vector2(0.36, 0.135), Vector2(0.345, 0.105), Vector2(0.17, 0.085), Vector2(0.14, 0.14), Vector2(0.0, 0.14)], 36)
		# Balance marks and bolts, so that turning can be seen.
		for k in 6:
			var a := TAU * k / 6.0
			m.lathe("wheel", from + Vector3(side * 0.09, cos(a) * 0.23, sin(a) * 0.23), axis, [Vector2(0.035, 0.0), Vector2(0.03, 0.02), Vector2(0.0, 0.02)], 10, DARK)
		m.box("stripe", Vector3(minf(from.x, from.x + side * 0.137), 0.365, -0.03), Vector3(maxf(from.x, from.x + side * 0.137), 0.42, 0.03))
		m.lathe("tread", Vector3(side * 0.5, 0, 0), axis, [Vector2(0.10, 0.0), Vector2(0.27, 0.0), Vector2(0.27, 0.05), Vector2(0.10, 0.05)], 28, MID)
	m.lathe("wheel", Vector3(-0.8, 0, 0), Vector3.RIGHT, [Vector2(0.07, 0.0), Vector2(0.07, 1.6)], 14)
	return m


# --- Pantograph: single arm (guess), each part at its own hinge ---

func _panto_base() -> TrainKit:
	var m := TrainKit.new()
	m.at = Transform3D(Basis.IDENTITY, M.PANTOGRAPH)
	for x: float in [-0.5, 0.5]:
		m.tube("steel_dark", [Vector3(x, 0.06, -0.75), Vector3(x, 0.06, 0.75)] as Array[Vector3], 0.03, 8)
		for z: float in [-0.65, 0.65]:
			m.lathe("insulator", Vector3(x, -0.16, z), Vector3.UP, [Vector2(0.05, 0.0), Vector2(0.075, 0.03), Vector2(0.045, 0.05), Vector2(0.075, 0.08), Vector2(0.045, 0.10), Vector2(0.075, 0.13), Vector2(0.04, 0.16), Vector2(0.04, 0.2)], 14)
	for z: float in [-0.75, 0.0, 0.62, 0.75]:
		m.tube("steel_dark", [Vector3(-0.5, 0.06, z), Vector3(0.5, 0.06, z)] as Array[Vector3], 0.028, 8)
	m.tube("steel_dark", [Vector3(0.18, 0.10, -0.2), Vector3(0.18, 0.12, 0.5)] as Array[Vector3], 0.05, 10, MID)
	return m


func _panto_low() -> TrainKit:
	var m := TrainKit.new()  # hinge at the origin, the arm points along +Y
	m.tube("steel_dark", [Vector3(0, 0, 0), Vector3(0, M.ARM_LOW, 0)] as Array[Vector3], 0.045, 10)
	m.tube("steel_dark", [Vector3(-0.32, 0, 0), Vector3(0.32, 0, 0)] as Array[Vector3], 0.045, 10)
	m.tube("steel_dark", [Vector3(0.10, 0.05, 0.10), Vector3(0.10, M.ARM_LOW - 0.05, 0.10)] as Array[Vector3], 0.016, 6)
	m.tube("steel_dark", [Vector3(-0.12, M.ARM_LOW, 0), Vector3(0.12, M.ARM_LOW, 0)] as Array[Vector3], 0.05, 10)
	return m


func _panto_high() -> TrainKit:
	var m := TrainKit.new()
	for side: int in [-1, 1]:
		m.tube("steel_dark", [Vector3(side * 0.06, 0, 0), Vector3(side * 0.34, M.ARM_HIGH, 0)] as Array[Vector3], 0.026, 8)
	m.tube("steel_dark", [Vector3(-0.2, M.ARM_HIGH * 0.5, 0), Vector3(0.2, M.ARM_HIGH * 0.5, 0)] as Array[Vector3], 0.018, 6)
	m.tube("steel_dark", [Vector3(-0.42, M.ARM_HIGH, 0), Vector3(0.42, M.ARM_HIGH, 0)] as Array[Vector3], 0.022, 8)
	return m


## Contact head. Its origin is on top of the carbon strips, where the wire runs.
func _panto_head() -> TrainKit:
	var m := TrainKit.new()
	for z: float in [-0.17, 0.17]:
		m.box("carbon", Vector3(-0.50, -0.035, z - 0.03), Vector3(0.50, 0.0, z + 0.03), WHITE, 0.006)
		for side: int in [-1, 1]:  # horns that bend down at the ends
			var horn: Array[Vector3] = []
			for k in 7:
				var a := k / 6.0 * PI / 2.4
				horn.append(Vector3(side * (0.50 + 0.30 * sin(a)), -0.018 - 0.26 * (1.0 - cos(a)), z))
			m.tube("steel_dark", horn, 0.013, 8)
	for side: int in [-1, 1]:
		m.tube("steel_dark", [Vector3(side * 0.40, -0.05, -0.17), Vector3(side * 0.40, -0.12, 0.0), Vector3(side * 0.40, -0.05, 0.17)] as Array[Vector3], 0.012, 6)
	return m


# --- Passenger saloon ---

func _interior(with_cab: bool) -> TrainKit:
	var m := TrainKit.new()
	m.max_edge = 0.6
	_saloon_shell(m, with_cab)
	for z in M.WINDOW_Z:
		for side: int in [-1, 1]:
			_bench(m, side, z)
	# Rails for the straps, cross bars and the middle poles.
	var from := M.CAB_WALL + 0.35 if with_cab else -9.1
	for side: int in [-1, 1]:
		m.tube("chrome_in", [Vector3(side * RAIL_X, RAIL_Y, from), Vector3(side * RAIL_X, RAIL_Y, 9.1)] as Array[Vector3], 0.017, 10)
		var z := from + 0.25
		while z < 9.0:
			_strap(m, Vector3(side * RAIL_X, RAIL_Y, z))
			z += 0.33
	for z: float in [-8.6, -6.2, -4.95, -3.7, -1.24, 0.0, 1.24, 3.7, 4.95, 6.2, 8.6]:
		if z < from:
			continue
		m.tube("chrome_in", [Vector3(-RAIL_X, RAIL_Y, z), Vector3(RAIL_X, RAIL_Y, z)] as Array[Vector3], 0.017, 10)
		for x: float in [-RAIL_X, RAIL_X]:
			m.box("fitting", Vector3(x - 0.028, RAIL_Y - 0.028, z - 0.05), Vector3(x + 0.028, RAIL_Y + 0.028, z + 0.05), WHITE, 0.012)
			m.box("fitting", Vector3(x - 0.012, RAIL_Y + 0.02, z - 0.045), Vector3(x + 0.012, 3.33, z + 0.045), WHITE, 0.006)
		if absf(z) > 0.1 and absf(absf(z) - 4.95) > 0.1 and absf(z) < 8.0:
			m.tube("chrome_in", [Vector3(0, M.FLOOR, z), Vector3(0, RAIL_Y, z)] as Array[Vector3], 0.019, 12)
			m.lathe("fitting", Vector3(0, M.FLOOR, z), Vector3.UP, [Vector2(0.045, 0.0), Vector2(0.032, 0.05), Vector2(0.019, 0.055)], 14)
			m.lathe("fitting", Vector3(0, RAIL_Y - 0.10, z), Vector3.UP, [Vector2(0.024, 0.0), Vector2(0.028, 0.02), Vector2(0.028, 0.12)], 14)
	return m


func _saloon_shell(m: TrainKit, with_cab: bool) -> void:
	var z0 := M.CAB_WALL if with_cab else -9.62
	const Z1 := 9.62
	const WALL_TOP := 2.97
	var openings: Array[Rect2] = []
	for side: int in [-1, 1]:
		var f := Transform3D(Basis(Vector3(0, 0, side), Vector3.UP, Vector3(-side, 0, 0)), Vector3(side * M.INNER_WIDTH, 0, 0))
		var at := z0
		for door in M.DOOR_Z:
			_inner_panel(m, side, f, at, door - M.DOOR_HALF, WALL_TOP)
			at = door + M.DOOR_HALF
			var x := side * M.INNER_WIDTH
			m.quad("wall", Vector3(x, 2.94, door - M.DOOR_HALF), Vector3(x, 2.94, door + M.DOOR_HALF), Vector3(x, WALL_TOP, door + M.DOOR_HALF), Vector3(x, WALL_TOP, door - M.DOOR_HALF), Vector3(-side, 0, 0))
			# Door posts in grey, and the steel threshold with grooves.
			for way: int in [-1, 1]:
				var z := door + way * M.DOOR_HALF
				m.box("frame_in", Vector3(minf(x, x - side * 0.02), M.FLOOR, minf(z, z + way * 0.055)), Vector3(maxf(x, x - side * 0.02), WALL_TOP, maxf(z, z + way * 0.055)), WHITE, 0.006)
			m.quad("steel_in", Vector3(side * 1.12, M.FLOOR + 0.004, door - 0.68), Vector3(side * 1.44, M.FLOOR + 0.004, door - 0.68), Vector3(side * 1.44, M.FLOOR + 0.004, door + 0.68), Vector3(side * 1.12, M.FLOOR + 0.004, door + 0.68), Vector3.UP)
			for k in 6:
				var gx := side * (1.15 + k * 0.045)
				m.box("rubber_in", Vector3(gx - 0.008, M.FLOOR + 0.004, door - 0.66), Vector3(gx + 0.008, M.FLOOR + 0.007, door + 0.66))
			_door_header(m, side, door)
			# Notice beside the door.
			var nz := door + M.DOOR_HALF + 0.17
			var nx := side * (M.INNER_WIDTH - 0.004)
			if nz < Z1 - 0.2:
				_sign(m, Vector3(nx, 2.38, nz), side, Vector2(0.13, 0.26), Rect2(0.75, 0.25, 0.0625, 0.25))
		_inner_panel(m, side, f, at, Z1, WALL_TOP)

		# Grey cornice, then the slanted band and the cove up to the ceiling.
		m.box("frame_in", Vector3(minf(side * 1.36, side * 1.315), WALL_TOP - 0.02, z0), Vector3(maxf(side * 1.36, side * 1.315), WALL_TOP + 0.055, Z1), WHITE, 0.012)
		m.sweep("ceiling", [Vector2(side * 1.34, WALL_TOP + 0.05), Vector2(side * 1.24, 3.14), Vector2(side * 1.12, 3.25), Vector2(side * 0.98, 3.315), Vector2(side * 0.84, 3.34)], z0, Z1, Vector2(side * 0.9, 5.0), WHITE, 0.6)
		m.quad("ceiling", Vector3(side * 0.84, 3.34, z0), Vector3(side * 0.52, 3.35, z0), Vector3(side * 0.52, 3.35, Z1), Vector3(side * 0.84, 3.34, Z1), Vector3.DOWN)
		# Line map above every window, on the slanted band.
		for w in M.WINDOW_Z:
			var a := Vector3(side * 1.322, 3.045, w - side * 0.92)
			var b := Vector3(side * 1.322, 3.045, w + side * 0.92)
			var up := Vector3(-side * 0.112, 0.165, 0) * 1.12
			m.quad("sign", a, b, b + up, a + up, Vector3(-side, -0.6, 0), WHITE, Rect2(0.0, 0.5, 0.75, 0.1875))
		# Lights: a housing with a lit cover, and a dark air slot beside it.
		m.box("fitting", Vector3(side * LIGHT_X - 0.075, 3.31, z0 + 0.15), Vector3(side * LIGHT_X + 0.075, 3.35, Z1 - 0.15), WHITE, 0.008)
		var z := z0 + 0.2
		while z < Z1 - 0.4:
			var e := minf(z + 1.5, Z1 - 0.2)
			m.box("light", Vector3(side * LIGHT_X - 0.055, 3.292, z), Vector3(side * LIGHT_X + 0.055, 3.315, e - 0.03), WHITE, 0.012)
			z = e
		m.box("rubber_in", Vector3(side * 0.54 - 0.022, 3.342, z0 + 0.3), Vector3(side * 0.54 + 0.022, 3.349, Z1 - 0.3))
	m.quad("ceiling", Vector3(-0.52, 3.35, z0), Vector3(0.52, 3.35, z0), Vector3(0.52, 3.35, Z1), Vector3(-0.52, 3.35, Z1), Vector3.DOWN)
	m.quad("floor", Vector3(-M.INNER_WIDTH, M.FLOOR, z0), Vector3(M.INNER_WIDTH, M.FLOOR, z0), Vector3(M.INNER_WIDTH, M.FLOOR, Z1), Vector3(-M.INNER_WIDTH, M.FLOOR, Z1), Vector3.UP)
	for z: float in [-6.2, -2.5, 2.5, 6.2]:  # air conditioning grilles
		m.box("frame_in", Vector3(-0.42, 3.325, z - 0.55), Vector3(0.42, 3.35, z + 0.55), WHITE, 0.01)
		m.box("rubber_in", Vector3(-0.37, 3.322, z - 0.5), Vector3(0.37, 3.326, z + 0.5))
		for k in 15:
			m.box("frame_in", Vector3(-0.37 + k * 0.05, 3.305, z - 0.5), Vector3(-0.355 + k * 0.05, 3.326, z + 0.5), MID)
	for end: int in ([1] if with_cab else [-1, 1]) as Array[int]:
		_saloon_end(m, end * Z1, -end)
	if with_cab:
		_saloon_end(m, z0, 1)


func _inner_panel(m: TrainKit, side: int, f: Transform3D, z0: float, z1: float, top: float) -> void:
	if z1 - z0 < 0.1:
		var x := side * M.INNER_WIDTH
		m.quad("wall", Vector3(x, M.FLOOR, z0), Vector3(x, M.FLOOR, z1), Vector3(x, top, z1), Vector3(x, top, z0), Vector3(-side, 0, 0))
		return
	var wide := z1 - z0 > 2.0
	var half := M.WINDOW_HALF if wide else 0.27
	var middle := (z0 + z1) / 2.0
	if not wide:
		var body0 := -M.HALF_BODY if middle < 0.0 else z0
		var body1 := z1 if middle < 0.0 else M.HALF_BODY
		middle = (body0 + body1) / 2.0 + 0.05 * signf(middle)
	var outer := Rect2(minf(side * z0, side * z1), M.FLOOR, z1 - z0, top - M.FLOOR)
	var hole := Rect2(side * middle - half, M.WINDOW_LOW, 2.0 * half, M.WINDOW_HIGH - M.WINDOW_LOW)
	m.holed("wall", f, outer, hole, 0.07)
	var loop := TrainKit.rounded(hole, 0.07)
	var out := TrainKit.rounded(hole.grow(0.045), 0.09)
	m.rim("frame_in", f, out, 0.0, out, 0.014, Vector3(-1, 0, 0))
	m.rim("frame_in", f, out, 0.014, loop, 0.010, Vector3(0, 0, 1))
	m.rim("frame_in", f, loop, 0.010, loop, -0.02, Vector3(1, 0, 0))


## Slanted housing over a door with the line map screen and the notices.
func _door_header(m: TrainKit, side: int, door: float) -> void:
	const HALF := 0.72
	var low := Vector2(side * 1.17, 2.94)
	var high := Vector2(side * 1.05, 3.24)
	var back := side * 1.36
	var f0 := door - HALF
	var f1 := door + HALF
	var inward := Vector3(-side, -0.4, 0)
	var margin := 0.03
	var a := Vector3(low.x, low.y, door - side * HALF)
	var b := Vector3(low.x, low.y, door + side * HALF)
	var c := Vector3(high.x, high.y, door + side * HALF)
	var d := Vector3(high.x, high.y, door - side * HALF)
	m.quad("fitting", a, b, c, d, inward)
	var n := Vector3(-side * 0.93, -0.37, 0) * 0.004
	m.quad("led_in", a.lerp(b, margin) + n + (d - a) * 0.08, b.lerp(a, margin) + n + (c - b) * 0.08, c.lerp(d, margin) + n - (c - b) * 0.08, d.lerp(c, margin) + n - (d - a) * 0.08, inward, WHITE, Rect2(0.0, 0.25, 0.5, 0.25))
	m.quad("fitting", Vector3(low.x, low.y, f0), Vector3(low.x, low.y, f1), Vector3(back, low.y, f1), Vector3(back, low.y, f0), Vector3.DOWN)
	m.quad("fitting", Vector3(high.x, high.y, f0), Vector3(high.x, high.y, f1), Vector3(high.x + side * 0.1, 3.33, f1), Vector3(high.x + side * 0.1, 3.33, f0), Vector3(-side, 0.6, 0))
	for z: float in [f0, f1]:
		var out := Vector3(0, 0, -1 if z == f0 else 1)
		m.tri("fitting", Vector3(low.x, low.y, z), Vector3(high.x, high.y, z), Vector3(back, low.y, z), out)
		m.tri("fitting", Vector3(high.x, high.y, z), Vector3(back, 3.3, z), Vector3(back, low.y, z), out)


func _sign(m: TrainKit, at: Vector3, side: int, size: Vector2, cell: Rect2) -> void:
	var a := at + Vector3(0, -size.y / 2.0, -side * size.x / 2.0)
	var b := at + Vector3(0, -size.y / 2.0, side * size.x / 2.0)
	m.quad("sign", a, b, b + Vector3(0, size.y, 0), a + Vector3(0, size.y, 0), Vector3(-side, 0, 0), WHITE, cell)


## End of the saloon with the door to the next car or the cab.
func _saloon_end(m: TrainKit, z: float, facing: int) -> void:
	var out := Vector3(0, 0, facing)
	var f := Transform3D(Basis(Vector3(facing, 0, 0), Vector3.UP, out), Vector3(0, 0, z))
	var door := Rect2(-0.42, M.FLOOR, 0.84, 2.0)
	# The wall around the doorway.
	m.quad("wall", Vector3(-1.36, M.FLOOR, z), Vector3(-0.42, M.FLOOR, z), Vector3(-0.42, 3.35, z), Vector3(-1.36, 3.35, z), out)
	m.quad("wall", Vector3(0.42, M.FLOOR, z), Vector3(1.36, M.FLOOR, z), Vector3(1.36, 3.35, z), Vector3(0.42, 3.35, z), out)
	m.quad("wall", Vector3(-0.42, 3.13, z), Vector3(0.42, 3.13, z), Vector3(0.42, 3.35, z), Vector3(-0.42, 3.35, z), out)
	var back := f.translated_local(Vector3(0, 0, -0.03))
	var loop := TrainKit.rounded(door, 0.0)
	m.rim("frame_in", f, loop, 0.012, loop, -0.03, Vector3(1, 0, 0))
	m.rim("frame_in", f, TrainKit.rounded(door.grow(0.05), 0.0), 0.012, loop, 0.012, Vector3(0, 0, 1))
	var pane := Rect2(-0.24, 1.95, 0.48, 0.95)
	m.holed("steel_in", back, door, pane, 0.06)
	m.rim("rubber_in", back, TrainKit.rounded(pane.grow(0.025), 0.08), 0.004, TrainKit.rounded(pane, 0.06), 0.004, Vector3(0, 0, 1))
	m.pane("dark", back, TrainKit.rounded(pane, 0.06), -0.002)
	m.box("chrome_in", Vector3(facing * 0.30 - 0.015, 1.9, minf(z, z + facing * 0.03)), Vector3(facing * 0.30 + 0.015, 2.25, maxf(z, z + facing * 0.03)), WHITE, 0.006)
	# A screen above it, exit and notice signs beside it.
	m.box("fitting", Vector3(-0.38, 3.15, minf(z, z + facing * 0.07)), Vector3(0.38, 3.33, maxf(z, z + facing * 0.07)), WHITE, 0.015)
	for item: Array in [["led_in", Vector2(0.0, 3.24), Vector2(0.60, 0.13), Rect2(0.317, 0.273, 0.1, 0.18), 0.072],
			["sign", Vector2(0.72, 2.92), Vector2(0.34, 0.17), Rect2(0.8125, 0.25, 0.125, 0.125), 0.004],
			["sign", Vector2(-0.68, 2.35), Vector2(0.15, 0.30), Rect2(0.9375, 0.25, 0.0625, 0.25), 0.004]]:
		var c: Vector2 = item[1]
		var h: Vector2 = item[2] / 2.0
		var g := f.translated_local(Vector3(0, 0, item[4]))
		m.quad(item[0], g * Vector3(c.x - h.x, c.y - h.y, 0), g * Vector3(c.x + h.x, c.y - h.y, 0), g * Vector3(c.x + h.x, c.y + h.y, 0), g * Vector3(c.x - h.x, c.y + h.y, 0), out, WHITE, item[3])


## A bench of seven moulded seats with quarter-round end panels and hoop rails.
func _bench(m: TrainKit, side: int, z: float) -> void:
	const HALF := 1.53
	const SEATS := 7
	const PER := 8
	# Seat section from the underside of the front lip, over the pan and up the back. x is from the wall.
	var section: Array[Vector2] = [Vector2(0.42, 1.46), Vector2(0.455, 1.48), Vector2(0.462, 1.525), Vector2(0.44, 1.56), Vector2(0.38, 1.568),
			Vector2(0.24, 1.548), Vector2(0.13, 1.545), Vector2(0.085, 1.575), Vector2(0.068, 1.65), Vector2(0.05, 1.78), Vector2(0.032, 1.90), Vector2(0.015, 1.925), Vector2(0.0, 1.925)]
	# How much each point sinks in the middle of a seat.
	var sink: Array[float] = [0.0, 0.004, 0.014, 0.02, 0.026, 0.030, 0.026, 0.024, 0.024, 0.020, 0.006, 0.0, 0.0]
	var point := func(i: int, k: int) -> Vector3:
		var along := float(k) / (SEATS * PER)
		var in_seat := fposmod(along * SEATS, 1.0)
		var dip := pow(sin(in_seat * PI), 0.55) if in_seat > 0.0 else 0.0
		var p := section[i]
		var d := (section[mini(i + 1, section.size() - 1)] - section[maxi(i - 1, 0)]).normalized()
		p += Vector2(d.y, -d.x) * sink[i] * dip  # d.y, -d.x points into the seat
		return Vector3(side * (M.INNER_WIDTH - p.x), p.y, z + lerpf(-HALF, HALF, along))
	var columns := SEATS * PER
	var normal := func(i: int, k: int) -> Vector3:
		var a: Vector3 = point.call(mini(i + 1, section.size() - 1), k) - point.call(maxi(i - 1, 0), k)
		var b: Vector3 = point.call(i, mini(k + 1, columns)) - point.call(i, maxi(k - 1, 0))
		var n := a.cross(b).normalized()
		# Out of the seat is away from a point behind and below it.
		var core := Vector3(side * (M.INNER_WIDTH - 0.12), 1.40, 0)
		var p: Vector3 = point.call(i, k)
		return n if n.dot(Vector3(p.x - core.x, p.y - core.y, 0) + Vector3(-side * 0.25, 0.2, 0)) > 0.0 else -n
	for i in section.size() - 1:
		for k in columns:
			m.smooth("seat", [point.call(i, k), point.call(i, k + 1), point.call(i + 1, k + 1), point.call(i + 1, k)],
					[normal.call(i, k), normal.call(i, k + 1), normal.call(i + 1, k + 1), normal.call(i + 1, k)])
	# Cantilever frame and heater box under the seat.
	m.box("rubber_in", Vector3(minf(side * 1.36, side * 0.98), 1.40, z - HALF + 0.05), Vector3(maxf(side * 1.36, side * 0.98), 1.47, z + HALF - 0.05), WHITE, 0.01)
	m.box("frame_in", Vector3(minf(side * 1.36, side * 1.12), 1.15, z - 1.2), Vector3(maxf(side * 1.36, side * 1.12), 1.38, z + 1.2), MID, 0.01)

	for way: int in [-1, 1]:
		var e := z + way * (HALF + 0.014)
		# End panel: straight at the wall, a quarter ellipse to the front.
		var edge: Array[Vector2] = [Vector2(0.0, 1.42), Vector2(0.50, 1.42), Vector2(0.52, 1.46)]
		for k in range(0, 13):
			var a := k / 12.0 * PI / 2.0
			edge.append(Vector2(0.05 + 0.475 * cos(a), 1.50 + 0.72 * sin(a)))
		edge.append(Vector2(0.0, 2.22))
		var f := Transform3D(Basis(Vector3(-side, 0, 0), Vector3.UP, Vector3(0, 0, 1)), Vector3(side * M.INNER_WIDTH, 0, e))
		m.pane("panel", f, edge, 0.013, 1.0)
		m.pane("panel", f, edge, -0.013, -1.0)
		m.rim("frame_in", f, edge, 0.013, edge, -0.013, Vector3(-1, 0, 0))
		# Hoop rail from the wall over and down in front of the panel.
		var hoop: Array[Vector3] = [Vector3(side * 1.36, 2.70, e + way * 0.035)]
		for k in 13:
			var a := k / 12.0 * PI / 2.0
			hoop.append(Vector3(side * (1.10 - 0.33 * sin(a)), 2.30 + 0.40 * cos(a), e + way * 0.035))
		hoop.append(Vector3(side * 0.77, 1.62, e + way * 0.035))
		for k in 6:
			var a := (k + 1) / 6.0 * PI / 2.0
			hoop.append(Vector3(side * (0.77 + 0.13 * (1.0 - cos(a))), 1.62 - 0.13 * sin(a), e + way * 0.035))
		hoop.append(Vector3(side * 0.95, 1.49, e))
		m.tube("chrome_in", hoop, 0.017, 10)
		m.lathe("fitting", Vector3(side * 1.36, 2.70, e + way * 0.035), Vector3(-side, 0, 0), [Vector2(0.035, 0.0), Vector2(0.03, 0.015), Vector2(0.017, 0.016)], 14)


func _strap(m: TrainKit, top: Vector3) -> void:
	m.box("fitting", top + Vector3(-0.022, -0.05, -0.018), top + Vector3(0.022, 0.022, 0.018), WHITE, 0.008)
	m.box("strap", top + Vector3(-0.004, -0.19, -0.013), top + Vector3(0.004, -0.04, 0.013))
	m.box("fitting", top + Vector3(-0.012, -0.25, -0.017), top + Vector3(0.012, -0.17, 0.017), WHITE, 0.005)
	var ring: Array[Vector3] = []
	for k in 16:
		var a := TAU * k / 16.0
		ring.append(top + Vector3(0, -0.315 + 0.068 * cos(a), 0.068 * sin(a)))
	m.tube("fitting", ring, 0.0085, 6, WHITE, true)


## What can be seen through the windows of a car that is far away.
func _simple_interior() -> TrainKit:
	var m := TrainKit.new()
	m.max_edge = 30.0
	m.quad("floor", Vector3(-1.36, 1.13, -8.1), Vector3(1.36, 1.13, -8.1), Vector3(1.36, 1.13, 9.6), Vector3(-1.36, 1.13, 9.6), Vector3.UP, MID)
	m.quad("ceiling", Vector3(-1.36, 3.3, -8.1), Vector3(1.36, 3.3, -8.1), Vector3(1.36, 3.3, 9.6), Vector3(-1.36, 3.3, 9.6), Vector3.DOWN)
	for side: int in [-1, 1]:
		m.box("light", Vector3(side * LIGHT_X - 0.055, 3.28, -8.0), Vector3(side * LIGHT_X + 0.055, 3.29, 9.5))
		for z in M.WINDOW_Z:
			m.box("seat", Vector3(minf(side * 1.36, side * 0.90), 1.45, z - 1.53), Vector3(maxf(side * 1.36, side * 0.90), 1.56, z + 1.53))
			m.box("seat", Vector3(minf(side * 1.36, side * 1.29), 1.55, z - 1.53), Vector3(maxf(side * 1.36, side * 1.29), 1.92, z + 1.53))
	for z: float in [-8.1, 9.6]:
		m.quad("wall", Vector3(-1.36, 1.13, z), Vector3(1.36, 1.13, z), Vector3(1.36, 3.3, z), Vector3(-1.36, 3.3, z), Vector3(0, 0, -signf(z)))
	return m


# --- Cab ---

func _cab() -> TrainKit:
	var m := TrainKit.new()
	m.max_edge = 0.35
	const Z := M.CAB_WALL - 0.03
	# White lining, black round the windows.
	_nose_skin(m, "cab_wall", 0.05, -1, M.FLOOR, 3.42)
	for screen: Vector2 in [M.SCREEN_LEFT, M.SCREEN_DOOR]:
		var a := _screen_loop(screen, 0.0, 0.012)
		var b := _screen_loop(screen, 0.0, 0.052)
		var c := _screen_loop(screen, 0.035, 0.054)
		for i in a.size():
			var j := (i + 1) % a.size()
			var middle := M.nose_point((screen.x + screen.y) / 2.0, 2.6)
			m.quad("rubber_in", a[i], a[j], b[j], b[i], middle - (a[i] + a[j]) / 2.0)
			m.quad("rubber_in", b[i], b[j], c[j], c[i], Vector3(0, -0.1, 1))
	for side: int in [-1, 1]:
		var x := side * 1.40
		# Side wall with the door window.
		var f := Transform3D(Basis(Vector3(0, 0, side), Vector3.UP, Vector3(-side, 0, 0)), Vector3(x, 0, 0))
		var outer := Rect2(minf(side * M.NOSE_START, side * Z), M.FLOOR, Z - M.NOSE_START, 2.25)
		var pane := Rect2(side * -8.52 - 0.19, 2.0, 0.38, 0.96)
		m.holed("cab_wall", f, outer, pane, 0.05)
		var loop := TrainKit.rounded(pane, 0.05)
		m.rim("rubber_in", f, TrainKit.rounded(pane.grow(0.03), 0.07), 0.004, loop, 0.004, Vector3(0, 0, 1))
		m.rim("rubber_in", f, loop, 0.004, loop, -0.02, Vector3(1, 0, 0))
		var ring := TrainKit.rounded(Rect2(side * -8.52 - 0.30, 1.16, 0.60, 1.98), 0.03)
		m.rim("steel_in", f, ring, 0.003, TrainKit.rounded(Rect2(side * -8.52 - 0.265, 1.195, 0.53, 1.91), 0.02), 0.003, Vector3(0, 0, 1))
		m.tube("chrome_in", [Vector3(x - side * 0.05, 1.7, -8.24), Vector3(x - side * 0.05, 2.6, -8.24)] as Array[Vector3], 0.013, 8)
	# Clipboard on the left wall, as in the photograph of the real cab.
	m.box("fitting", Vector3(-1.40, 2.10, -8.98), Vector3(-1.375, 2.62, -8.83), WHITE, 0.006)

	# Ceiling, lamp, overhead cupboards and the dark blind over the windscreen.
	m.quad("cab_wall", Vector3(-1.42, 3.38, -9.5), Vector3(1.42, 3.38, -9.5), Vector3(1.42, 3.38, Z), Vector3(-1.42, 3.38, Z), Vector3.DOWN)
	m.box("light", Vector3(-0.35, 3.355, -8.75), Vector3(0.35, 3.375, -8.55), Color(0.35, 0.35, 0.35), 0.008)
	m.box("cab_wall", Vector3(-1.40, 3.10, -9.42), Vector3(1.40, 3.40, -9.12), Color(0.93, 0.93, 0.93), 0.015)
	for x: float in [-0.7, 0.05, 0.8]:
		m.box("rubber_in", Vector3(x - 0.003, 3.11, -9.118), Vector3(x + 0.003, 3.38, -9.116))
		m.lathe("chrome_in", Vector3(x - 0.10, 3.16, -9.118), Vector3(0, 0, 1), [Vector2(0.018, 0.0), Vector2(0.014, 0.012), Vector2(0.0, 0.013)], 12)
	m.box("fabric", Vector3(-1.12, 2.93, -9.50), Vector3(0.10, 3.10, -9.485), WHITE, 0.004)
	m.tube("chrome_in", [Vector3(-1.14, 2.925, -9.4925), Vector3(0.12, 2.925, -9.4925)] as Array[Vector3], 0.008, 8)
	for x: float in [-1.0, 0.0]:
		m.tube("frame_in", [Vector3(x, 3.12, -9.40), Vector3(x, 3.06, -9.47)] as Array[Vector3], 0.012, 8)

	# Emergency door in the front, right of the desk.
	for s: float in [0.63]:
		var post: Array[Vector3] = []
		for k in 8:
			post.append(M.nose_point(s, lerpf(1.2, 3.18, k / 7.0), 0.07))
		m.tube("steel_in", post, 0.026, 8)
	# Rear wall with the door to the saloon.
	m.quad("cab_wall", Vector3(-1.40, M.FLOOR, Z), Vector3(1.40, M.FLOOR, Z), Vector3(1.40, 3.38, Z), Vector3(-1.40, 3.38, Z), Vector3.FORWARD)
	m.box("steel_in", Vector3(-0.42, M.FLOOR, Z - 0.012), Vector3(0.42, 3.08, Z), WHITE, 0.004)
	m.box("dark", Vector3(-0.2, 2.0, Z - 0.016), Vector3(0.2, 2.8, Z - 0.012))
	for i in 12:  # the floor ends at the curved front
		var x0 := lerpf(-1.42, 1.42, i / 12.0)
		var x1 := lerpf(-1.42, 1.42, (i + 1) / 12.0)
		m.quad("floor", _in_nose(x0, M.FLOOR, -9.9), _in_nose(x1, M.FLOOR, -9.9), Vector3(x1, M.FLOOR, Z), Vector3(x0, M.FLOOR, Z), Vector3.UP, MID)

	_desk(m)
	return m


func _screen_loop(screen: Vector2, grow: float, inset: float) -> Array[Vector3]:
	var loop: Array[Vector3] = []
	var s0 := screen.x - grow
	var s1 := screen.y + grow
	var t0 := M.SCREEN_LOW - grow
	var t1 := M.SCREEN_HIGH + grow
	for i in 12:
		loop.append(M.nose_point(lerpf(s0, s1, i / 12.0), t0, inset))
	for i in 6:
		loop.append(M.nose_point(s1, lerpf(t0, t1, i / 6.0), inset))
	for i in 12:
		loop.append(M.nose_point(lerpf(s1, s0, i / 12.0), t1, inset))
	for i in 6:
		loop.append(M.nose_point(s0, lerpf(t1, t0, i / 6.0), inset))
	return loop


## The desk after the photograph: a hood with three screens over a sloping panel.
func _desk(m: TrainKit) -> void:
	const X0 := -1.33
	const X1 := 0.52
	# Section from the glass over the hood, down the screens, along the panel and to the floor: (z, y).
	var line: Array[Vector2] = [Vector2(-9.80, 1.93), Vector2(-9.62, 2.02), Vector2(-9.46, 2.055), Vector2(-9.42, 2.04), Vector2(-9.33, 1.80), Vector2(-9.31, 1.785), Vector2(-8.99, 1.70), Vector2(-8.955, 1.67), Vector2(-8.96, 1.60), Vector2(-9.10, 1.56), Vector2(-9.12, 1.13)]
	for i in line.size() - 1:
		var a := line[i]
		var b := line[i + 1]
		var facing := Vector3(0, b.x - a.x, a.y - b.y)
		for k in 8:
			var x0 := lerpf(X0, X1, k / 8.0)
			var x1 := lerpf(X0, X1, (k + 1) / 8.0)
			m.quad("desk", _in_nose(x0, a.y, a.x), _in_nose(x1, a.y, a.x), _in_nose(x1, b.y, b.x), _in_nose(x0, b.y, b.x), facing)
	for x: float in [X0, X1]:
		for i in range(1, line.size() - 1):
			m.tri("desk", _in_nose(x, 1.13, -9.8), _in_nose(x, line[i].y, line[i].x), _in_nose(x, line[i + 1].y, line[i + 1].x), Vector3(signf(x), 0, 0))
	# Three screens.
	var bottom := Vector2(-9.33, 1.80)
	var top := Vector2(-9.42, 2.04)
	var n := Vector3(0, 0.35, 0.93)
	var cells: Array[Rect2] = [Rect2(0.75, 0, 0.1875, 0.25), Rect2(0.375, 0, 0.1875, 0.25), Rect2(0.5625, 0, 0.1875, 0.25)]
	for i in 3:
		var x0 := -1.20 + i * 0.56
		for ring: Array in [["rubber_in", 0.02, 0.10, 0.003], ["led_in", 0.045, 0.16, 0.006]]:
			var p0 := bottom.lerp(top, ring[2])
			var p1 := bottom.lerp(top, 1.0 - float(ring[2]))
			var lift := n * float(ring[3])
			m.quad(ring[0], Vector3(x0 + ring[1], p0.y, p0.x) + lift, Vector3(x0 + 0.46 - ring[1], p0.y, p0.x) + lift,
					Vector3(x0 + 0.46 - ring[1], p1.y, p1.x) + lift, Vector3(x0 + ring[1], p1.y, p1.x) + lift, n, WHITE, cells[i])
	# Buttons on the sloping panel.
	var colors := {"y": Color(0.95, 0.66, 0.05), "g": Color(0.05, 0.42, 0.22), "b": Color(0.05, 0.16, 0.55), "r": Color(0.62, 0.02, 0.03), "w": Color(0.75, 0.75, 0.75), "k": Color(0.03, 0.03, 0.035)}
	for item: Array in [[-0.42, 0.2, 0.026, "y"], [-0.42, 0.45, 0.016, "g"], [-0.33, 0.45, 0.016, "b"], [-0.24, 0.45, 0.016, "b"], [-0.13, 0.2, 0.016, "y"], [-0.13, 0.45, 0.016, "y"],
			[-0.25, 0.2, 0.014, "k"], [-0.02, 0.2, 0.018, "k"], [-0.02, 0.45, 0.018, "k"], [0.09, 0.2, 0.020, "k"], [0.09, 0.45, 0.020, "k"], [-0.43, 0.75, 0.020, "k"],
			[-0.12, 0.75, 0.018, "w"], [-0.04, 0.75, 0.018, "w"], [0.04, 0.75, 0.018, "w"], [0.24, 0.3, 0.036, "r"], [0.27, 0.72, 0.020, "k"], [-1.15, 0.25, 0.016, "k"], [-1.2, 0.5, 0.02, "k"]]:
		var at := desk_point(item[0], item[1])
		var r: float = item[2]
		m.lathe("chrome_in", at, _desk_up(), [Vector2(r * 1.25, 0.0), Vector2(r * 1.2, 0.006), Vector2(r, 0.007)], 16)
		m.lathe("button", at, _desk_up(), [Vector2(r, 0.004), Vector2(r * (1.1 if item[3] == "r" else 0.95), r * 0.9), Vector2(r * 0.7, r * 1.15), Vector2(0.0, r * 1.2)], 16, colors[item[3]])
	# Housing of the power and brake handle.
	var h := desk_point(-0.85, 0.5)
	m.lathe("desk", h + Vector3(-0.07, -0.03, 0), Vector3.RIGHT, [Vector2(0.0, 0.0), Vector2(0.10, 0.0), Vector2(0.105, 0.01), Vector2(0.105, 0.13), Vector2(0.10, 0.14), Vector2(0.0, 0.14)], 28, Color(1.3, 1.3, 1.3))


## A point in the cab, moved back where it would stick out through the front.
func _in_nose(x: float, y: float, z: float) -> Vector3:
	var s := absf(x)
	if s > 1.2:  # find the place on the rounded corner with this x
		var low := 1.2
		var high := 1.74
		for i in 14:
			var middle := (low + high) / 2.0
			if M.nose_point(middle, y).x < absf(x) + 0.05:
				low = middle
			else:
				high = middle
		s = low
	return Vector3(x, y, maxf(z, M.nose_point(s, y).z + 0.055))


## A point on the sloping desk panel. v runs from the screens (0) to the driver (1).
static func desk_point(x: float, v: float) -> Vector3:
	return Vector3(x, lerpf(1.785, 1.70, v), lerpf(-9.31, -8.99, v))


func _desk_up() -> Vector3:
	return Vector3(0, 0.32, 0.085).normalized()


func _lever() -> TrainKit:
	var m := TrainKit.new()
	m.tube("chrome_in", [Vector3(0, 0.05, 0), Vector3(0, 0.20, 0)] as Array[Vector3], 0.011, 10)
	m.lathe("button", Vector3(-0.03, 0.21, 0), Vector3.RIGHT, [Vector2(0.0, 0.0), Vector2(0.022, 0.0), Vector2(0.024, 0.01), Vector2(0.024, 0.09), Vector2(0.018, 0.10), Vector2(0.0, 0.10)], 16, Color(0.03, 0.03, 0.035))
	return m
