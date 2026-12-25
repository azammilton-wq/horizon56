class_name StationParts
extends RefCounted
## The pieces that all stations share. Each mesh is made once and drawn many times.
##
## Side space: one platform with its track. x = 0 is that track's centreline, the platform
## lies towards +X, and the middle of the station is at x = MID. Heights are from rail top.

const FLOOR_Y := 1.13
const EDGE := 1.55
const BACK := 6.55
const MID := -Track.TRACK_SPACING / 2.0
const HALF := 65.0  # half a platform
const BAY := 10.0
const ROOF_EDGE := 7.15
const ROOF_OVER := 1.0  # roof beyond the platform end
const LANTERN := 1.15  # half width of the glass strip in the roof
const HALL_FLOOR := -6.4
const HALL_LOW := -7.1
const SCREEN_X := 1.62
const SCREEN_THICK := 0.30
const SCREEN_TOP := FLOOR_Y + 1.18
const LEAF_X := SCREEN_X + 0.12
const DOOR_WIDTH := 1.6
const STAIR_X0 := 4.5
const STAIR_X1 := 6.1
const STAIR_TOP := 13.0
const STAIR_END := 27.0

const CREAM := Color(0.95, 0.93, 0.87)
const PURLIN := Color(0.22, 0.23, 0.24, 0.8)
const SHEET_UNDER := Color(0.80, 0.79, 0.76, 0.8)
const SHEET_TOP := Color(0.60, 0.66, 0.65)
const CRIMSON := Color(0.70, 0.10, 0.17)
const GREEN := Color(0.04, 0.50, 0.33)
const PANEL := Color(0.68, 0.63, 0.59, 0.85)
const WHITE := Color(0.95, 0.95, 0.93)
const DARK := Color(0.09, 0.10, 0.11)
const CONCRETE := Color(0.93, 0.92, 0.89)
const STRIPE := Color(1.55, 1.9, 1.9)
const GRANITE := Color(1.14, 1.09, 1.03, 0.8)
const FAR_SHEET := Color(0.88, 0.88, 0.91)
const FAR_BRICK := Color(0.77, 0.46, 0.41)
const GRANITE_DARK := Color(0.52, 0.52, 0.54, 0.8)


## Roof sheet height above rail top.
static func sheet_y(x: float) -> float:
	var d := (x - MID) / (ROOF_EDGE - MID)
	return 7.0 + 1.45 * (1.0 - d * d)


## Lower chord of the roof truss.
static func chord_y(x: float) -> float:
	var d := (x - MID) / 8.5
	return 6.55 + 0.95 * (1.0 - d * d)


# --- Bay: 10 m of roof, columns, outer wall and ticket hall ---

static func bay(ground: float) -> MeshKit:
	var kit := MeshKit.new()
	_roof_sheet(kit, -5.0, 5.0)
	_lantern(kit, -5.0, 5.0)
	_truss(kit, 0.0)
	_rafter(kit, 4.999)
	var cream := kit.of("paint")
	for x: float in [1.2, 3.6]:
		var y := chord_y(x)
		cream.tube([Vector3(x, y, -5), Vector3(x, y, 5)], 0.045, 8, CREAM)
	for z: float in [-5.0, 5.0]:
		cream.tube([Vector3(2.4, chord_y(2.4), 0), Vector3(3.6, sheet_y(3.6) - 0.2, z)], 0.04, 7, CREAM)
		cream.tube([Vector3(-0.6, chord_y(-0.6), 0), Vector3(-1.0, sheet_y(-1.0) - 0.2, z)], 0.04, 7, CREAM)
	_column(kit)
	_tray(kit)
	for z: float in [-2.5, 2.5]:
		_lamp(kit, Vector3(4.0, 6.22, z))
	_outer_wall(kit, ground)
	_hall(kit)
	return kit


static func _roof_sheet(kit: MeshKit, z0: float, z1: float) -> void:
	const PARTS := 10
	var from := MID + LANTERN
	var under := kit.of("roof")
	var arc := 0.0
	for i in PARTS:
		var xa := lerpf(from, ROOF_EDGE, float(i) / PARTS)
		var xb := lerpf(from, ROOF_EDGE, float(i + 1) / PARTS)
		var a := Vector3(xa, sheet_y(xa), 0)
		var b := Vector3(xb, sheet_y(xb), 0)
		var na := _sheet_normal(xa)
		var nb := _sheet_normal(xb)
		var next := arc + a.distance_to(b)
		var t: Array[Vector2] = [Vector2(z0, arc), Vector2(z1, arc), Vector2(z1, next), Vector2(z0, next)]
		var lift := Vector3(0, 0.05, 0)
		var low := Vector3(0, 0, z0)
		var high := Vector3(0, 0, z1)
		under.corners([a + low + lift, b + low + lift, b + high + lift, a + high + lift] as Array[Vector3], [na, nb, nb, na],
				[SHEET_TOP, SHEET_TOP, SHEET_TOP, SHEET_TOP], [t[0], t[3], t[2], t[1]])
		under.corners([a + high, b + high, b + low, a + low] as Array[Vector3], [-na, -nb, -nb, -na],
				[SHEET_UNDER, SHEET_UNDER, SHEET_UNDER, SHEET_UNDER], [t[1], t[2], t[3], t[0]])
		arc = next
	# Purlins under the sheet run along the platform.
	var p := kit.of("paint")
	var x := from + 0.5
	while x < ROOF_EDGE - 0.1:
		var y := sheet_y(x)
		p.box(Vector3(x - 0.035, y - 0.15, z0), Vector3(x + 0.035, y - 0.01, z1), PURLIN, "YzZ")
		x += 1.02
	# Crimson eave with a gutter pipe.
	var e := ROOF_EDGE
	p.bevel(Vector3(e - 0.03, sheet_y(e) - 0.30, z0), Vector3(e + 0.06, sheet_y(e) + 0.10, z1), 0.012, CRIMSON, "zZ")
	kit.of("galvanised").tube([Vector3(e - 0.12, sheet_y(e) - 0.16, z0), Vector3(e - 0.12, sheet_y(e) - 0.16, z1)], 0.07, 8,
			LineParts.ZINC)


static func _sheet_normal(x: float) -> Vector3:
	var span := ROOF_EDGE - MID
	return Vector3(2.0 * 1.45 * (x - MID) / (span * span), 1.0, 0.0).normalized()


## Raised strip of frosted panels, with open louvres at its side.
static func _lantern(kit: MeshKit, z0: float, z1: float) -> void:
	var edge := MID + LANTERN
	var y := sheet_y(edge)
	var p := kit.of("paint")
	p.bevel(Vector3(edge - 0.05, y - 0.20, z0), Vector3(edge + 0.05, y + 0.12, z1), 0.01, CREAM, "zZ")
	p.bevel(Vector3(edge - 0.04, y + 0.50, z0), Vector3(edge + 0.06, y + 0.58, z1), 0.01, CREAM, "zZ")
	for i in 3:
		var h := y + 0.17 + i * 0.115
		p.quad(Vector3(edge - 0.05, h + 0.07, z0), Vector3(edge - 0.05, h + 0.07, z1), Vector3(edge + 0.07, h, z1), Vector3(edge + 0.07, h, z0), CREAM)
		p.quad(Vector3(edge + 0.07, h - 0.008, z0), Vector3(edge + 0.07, h - 0.008, z1), Vector3(edge - 0.05, h + 0.062, z1), Vector3(edge - 0.05, h + 0.062, z0), CREAM)
	var z := z0
	while z < z1 - 0.01:
		p.box(Vector3(edge - 0.02, y + 0.12, z + 0.6), Vector3(edge + 0.03, y + 0.50, z + 0.65), CREAM, "yY")
		# Glazing bars from the edge up to the ridge.
		var a := Vector3(edge, y + 0.60, z)
		var b := Vector3(MID, y + 0.80, z)
		p.tube([a, b], 0.03, 4, CREAM)
		z += 1.25
	p.box(Vector3(MID, y + 0.76, z0), Vector3(MID + 0.04, y + 0.84, z1), CREAM, "xzZ")
	var g := kit.of("skylight")
	g.quad(Vector3(edge + 0.16, y + 0.615, z0), Vector3(MID, y + 0.83, z0), Vector3(MID, y + 0.83, z1), Vector3(edge + 0.16, y + 0.615, z1), Color.WHITE)


## One arched frame: two chords with struts between them, from the middle to the column.
static func _truss(kit: MeshKit, z: float) -> void:
	var p := kit.of("paint")
	var top: Array[Vector3] = []
	var low: Array[Vector3] = []
	for i in 11:
		var x := lerpf(MID, ROOF_EDGE - 0.12, i / 10.0)
		top.append(Vector3(x, sheet_y(x) - 0.24, z))
	for i in 9:
		var x := lerpf(MID, 6.3, i / 8.0)
		low.append(Vector3(x, chord_y(x), z))
	low.append(Vector3(6.95, chord_y(6.95) - 0.02, z))
	p.tube(top, 0.085, 10, CREAM, true)
	p.tube(low, 0.085, 10, CREAM, true)
	var x := MID
	var up := true
	while x < 5.6:
		var next := x + 0.95
		var a := Vector3(x, chord_y(x) if up else sheet_y(x) - 0.24, z)
		var b := Vector3(next, sheet_y(next) - 0.24 if up else chord_y(next), z)
		p.tube([a, b], 0.04, 7, CREAM)
		up = not up
		x = next


static func _rafter(kit: MeshKit, z: float) -> void:
	var path: Array[Vector3] = []
	for i in 11:
		var x := lerpf(MID, ROOF_EDGE - 0.12, i / 10.0)
		path.append(Vector3(x, sheet_y(x) - 0.22, z))
	kit.of("paint").tube(path, 0.06, 8, CREAM)


## Steel tube on a concrete base, with arms that fan out to the roof.
static func _column(kit: MeshKit) -> void:
	var c := kit.of("concrete")
	c.bevel(Vector3(5.86, FLOOR_Y, -0.45), Vector3(6.95, 2.42, 0.45), 0.03, CONCRETE, "y")
	var p := kit.of("paint")
	var x := 6.38
	p.tube([Vector3(x, 2.42, 0), Vector3(x, chord_y(x) - 0.02, 0)], 0.165, 16, CREAM)
	p.tube([Vector3(x, chord_y(x), 0), Vector3(x, sheet_y(x) - 0.2, 0)], 0.10, 10, CREAM)
	p.bevel(Vector3(x - 0.27, 2.42, -0.27), Vector3(x + 0.27, 2.45, 0.27), 0.008, CREAM, "y")
	for k in 4:
		var a := TAU * k / 4.0 + PI / 4.0
		var o := Vector3(cos(a), 0, sin(a))
		var at := Vector3(x, 0, 0)
		p.quad(at + o * 0.16 + Vector3(0, 2.7, 0), at + o * 0.26 + Vector3(0, 2.46, 0), at + Vector3(0, 2.46, 0), at + Vector3(0, 2.7, 0), CREAM)
		p.quad(at + Vector3(0, 2.7, 0), at + Vector3(0, 2.46, 0), at + o * 0.26 + Vector3(0, 2.46, 0), at + o * 0.16 + Vector3(0, 2.7, 0), CREAM)
		kit.of("galvanised").tube([at + o * 0.33 + Vector3(0, 2.42, 0), at + o * 0.33 + Vector3(0, 2.52, 0)], 0.022, 6, LineParts.ZINC, true)
	for arm: Array in [[Vector3(4.55, 0, 0), 4.55], [Vector3(5.7, 0, 3.6), 5.7], [Vector3(5.7, 0, -3.6), 5.7]]:
		var to: Vector3 = arm[0]
		to.y = (chord_y(to.x) if to.z == 0.0 else sheet_y(to.x) - 0.2)
		p.tube([Vector3(x, 5.15, 0), to], 0.075, 9, CREAM)
	p.tube([Vector3(x, 5.5, 0), Vector3(6.98, sheet_y(6.98) - 0.25, 0)], 0.055, 8, CREAM)


## Lattice cable tray over the platform edge.
static func _tray(kit: MeshKit) -> void:
	var g := kit.of("galvanised")
	for x: float in [2.28, 2.62]:
		for y: float in [6.36, 6.62]:
			g.box(Vector3(x - 0.02, y - 0.02, -5), Vector3(x + 0.02, y + 0.02, 5), LineParts.ZINC, "zZ")
		for i in 16:
			var z := -5.0 + i * 0.625
			var a := Vector3(x, 6.36 if i % 2 == 0 else 6.62, z)
			var b := Vector3(x, 6.62 if i % 2 == 0 else 6.36, z + 0.625)
			g.tube([a, b], 0.012, 4, LineParts.ZINC)
	g.box(Vector3(2.28, 6.34, -5), Vector3(2.62, 6.35, 5), LineParts.ZINC * 0.7, "zZ")
	for x: float in [2.36, 2.43, 2.52]:
		kit.of("rubber").tube([Vector3(x, 6.38, -5), Vector3(x, 6.38, 5)], 0.025, 5, LineParts.CABLE)


static func _lamp(kit: MeshKit, at: Vector3) -> void:
	kit.of("paint").bevel(at + Vector3(-0.09, 0, -0.78), at + Vector3(0.09, 0.075, 0.78), 0.012, WHITE, "y")
	kit.of("light").quad(at + Vector3(-0.07, 0.004, -0.76), at + Vector3(-0.07, 0.004, 0.76), at + Vector3(0.07, 0.004, 0.76), at + Vector3(0.07, 0.004, -0.76), Color(1.0, 0.97, 0.90))
	for z: float in [-0.6, 0.6]:
		kit.of("galvanised").tube([at + Vector3(0, 0.07, z), Vector3(at.x, chord_y(at.x), at.z + z)], 0.008, 4, LineParts.ZINC)


## Concrete frame, brick and windows of the long side, seen from the street and the city.
static func _outer_wall(kit: MeshKit, ground: float) -> void:
	var c := kit.of("concrete")
	var b := kit.of("brick")
	c.bevel(Vector3(6.15, ground, -0.45), Vector3(6.95, FLOOR_Y + 0.4, 0.45), 0.03, CONCRETE, "yY")
	# Parapet of the platform: brick outside, light panels inside.
	for s: float in [-1.0, 1.0]:
		var z0 := 0.45 if s > 0.0 else -5.0
		var z1 := 5.0 if s > 0.0 else -0.45
		b.quad(Vector3(BACK, -0.55, z0), Vector3(BACK, -0.55, z1), Vector3(BACK, 2.28, z1), Vector3(BACK, 2.28, z0), Color.WHITE)
		b.quad(Vector3(BACK, -3.0, z0), Vector3(BACK, -3.0, z1), Vector3(BACK, -0.75, z1), Vector3(BACK, -0.75, z0), Color(1, 1, 1, 0.9))
		b.quad(Vector3(BACK, -6.35, z0), Vector3(BACK, -6.35, z1), Vector3(BACK, -5.4, z1), Vector3(BACK, -5.4, z0), Color(1, 1, 1, 0.85))
		for y: float in [-1.9, 0.75]:
			b.box(Vector3(BACK, y, z0), Vector3(BACK + 0.012, y + 0.17, z1), STRIPE, "xzZ")
		c.bevel(Vector3(6.28, 2.28, z0), Vector3(BACK + 0.07, 2.37, z1), 0.015, CONCRETE, "zZ")
		c.bevel(Vector3(6.3, -0.75, z0), Vector3(BACK + 0.10, -0.55, z1), 0.02, CONCRETE, "xzZ")
		c.bevel(Vector3(6.3, -3.08, z0), Vector3(BACK + 0.08, -2.95, z1), 0.02, CONCRETE, "xzZ")
		c.bevel(Vector3(6.2, -5.45, z0), Vector3(BACK + 0.12, -5.32, z1), 0.02, CONCRETE, "zZ")
		var p := kit.of("paint")
		for i in 3:
			var a := z0 + 1.517 * i
			p.bevel(Vector3(6.29, FLOOR_Y + 0.16, a + 0.012), Vector3(6.34, 2.27, a + 1.505), 0.008, PANEL, "X")
		p.box(Vector3(6.30, FLOOR_Y, z0), Vector3(6.36, FLOOR_Y + 0.15, z1), Color(0.10, 0.30, 0.24, 0.7), "yXzZ")
		# Windows with white bars.
		kit.of("glass").quad(Vector3(6.46, -5.32, z0), Vector3(6.46, -5.32, z1), Vector3(6.46, -3.08, z1), Vector3(6.46, -3.08, z0), Color(0.6, 0.75, 0.78))
		for i in 5:
			var z := z0 + 0.03 + i * (z1 - z0 - 0.06) / 4.0
			p.bevel(Vector3(6.40, -5.32, z - 0.03), Vector3(6.53, -3.08, z + 0.03), 0.008, WHITE, "yY")
		p.bevel(Vector3(6.41, -4.0, z0), Vector3(6.52, -3.94, z1), 0.008, WHITE, "zZ")
	var s2 := kit.of("stainless")
	s2.tube([Vector3(6.33, 2.62, -5), Vector3(6.33, 2.62, -0.45)], 0.024, 8, Color.WHITE)
	s2.tube([Vector3(6.33, 2.62, 0.45), Vector3(6.33, 2.62, 5)], 0.024, 8, Color.WHITE)
	for z: float in [-3.7, -1.6, 1.6, 3.7]:
		s2.tube([Vector3(6.33, 2.37, z), Vector3(6.33, 2.62, z)], 0.016, 6, Color.WHITE)
	c.bevel(Vector3(5.9, HALL_LOW, -5.0), Vector3(6.75, -6.35, 5.0), 0.03, CONCRETE, "zZ")


## Inside of the ticket hall, seen through the windows, and its underside over the road.
static func _hall(kit: MeshKit) -> void:
	kit.of("granite").quad(Vector3(MID, HALL_FLOOR, 5), Vector3(MID, HALL_FLOOR, -5), Vector3(6.5, HALL_FLOOR, -5), Vector3(6.5, HALL_FLOOR, 5), GRANITE)
	var p := kit.of("paint")
	p.quad(Vector3(MID, -2.95, -5), Vector3(MID, -2.95, 5), Vector3(6.5, -2.95, 5), Vector3(6.5, -2.95, -5), Color(0.92, 0.92, 0.90, 0.6))
	for x: float in [0.6, 4.2]:
		kit.of("light").box(Vector3(x - 0.1, -2.99, -1.8), Vector3(x + 0.1, -2.96, 1.8), Color(0.8, 0.8, 0.76), "Y")
	var c := kit.of("concrete")
	c.quad(Vector3(MID, -6.6, -5), Vector3(MID, -6.6, 5), Vector3(6.0, -6.6, 5), Vector3(6.0, -6.6, -5), Color(0.7, 0.69, 0.67, 0.45))
	c.bevel(Vector3(MID, HALL_LOW - 0.15, -0.4), Vector3(6.2, -6.6, 0.4), 0.03, Color(0.8, 0.79, 0.77, 0.5), "xXY")
	c.box(Vector3(1.2, HALL_LOW, -5), Vector3(1.7, -6.6, 5), Color(0.8, 0.79, 0.77, 0.5), "YzZ")


# --- Platform: floor, furniture and both ends, 130 m long ---

static func platform(ground: float) -> MeshKit:
	var kit := MeshKit.new()
	_floor(kit)
	for s: float in [-1.0, 1.0]:
		_stairs(kit, s)
		_end(kit, s, ground)
		for z: float in [33.5, 41.0, 48.5]:
			_bench(kit, s * z)
		_bin(kit, Vector3(5.7, FLOOR_Y, s * 37.3))
		_fire_box(kit, s * 31.4)
		for z: float in [21.0, 52.0]:
			_speaker(kit, Vector3(3.0, 6.28, s * z))
		_camera(kit, Vector3(2.45, 6.2, s * 56.5), s)
		_camera(kit, Vector3(2.45, 6.2, s * 11.0), -s)
	_lift(kit)
	return kit


static func _floor(kit: MeshKit) -> void:
	var g := kit.of("granite")
	var bands: Array = [[1.62, 2.10, GRANITE], [2.70, 3.35, GRANITE], [3.35, 3.65, GRANITE_DARK], [3.65, STAIR_X0, GRANITE],
		[STAIR_X1, 6.35, GRANITE_DARK]]
	for band: Array in bands:
		_floor_part(g, band[0], band[1], -HALF, HALF, band[2])
	for part: Vector2 in [Vector2(-HALF, -STAIR_END), Vector2(-STAIR_TOP, STAIR_TOP), Vector2(STAIR_END, HALF)]:
		_floor_part(g, STAIR_X0, STAIR_X1, part.x, part.y, GRANITE)
	kit.of("tactile").box(Vector3(2.10, FLOOR_Y - 0.01, -HALF), Vector3(2.70, FLOOR_Y + 0.006, HALF), Color(1, 1, 1, 0.9), "yzZ")
	# A guiding line of the same tiles leads to the stairs and the lift.
	for s: float in [-1.0, 1.0]:
		var z := minf(s * 11.6, s * 12.2)
		kit.of("tactile").box(Vector3(2.70, FLOOR_Y - 0.01, z), Vector3(5.6, FLOOR_Y + 0.006, z + 0.6), Color(1, 1, 1, 0.9), "yx")
	var c := kit.of("concrete")
	c.bevel(Vector3(EDGE, 0.80, -HALF), Vector3(1.62, FLOOR_Y, HALF), 0.012, CONCRETE, "X")
	c.quad(Vector3(EDGE, 0.80, -HALF), Vector3(EDGE, 0.80, HALF), Vector3(2.05, 0.80, HALF), Vector3(2.05, 0.80, -HALF), Color(0.6, 0.6, 0.58, 0.4))
	c.quad(Vector3(2.05, Track.BASE_Y, -HALF), Vector3(2.05, 0.80, -HALF), Vector3(2.05, 0.80, HALF), Vector3(2.05, Track.BASE_Y, HALF), Color(0.8, 0.79, 0.77, 0.55))
	for at: Vector2 in [Vector2(1.98, 0.5), Vector2(1.98, 0.42), Vector2(1.97, 0.18)]:
		kit.of("rubber").tube([Vector3(at.x, at.y, -HALF), Vector3(at.x, at.y, HALF)], 0.03, 6, LineParts.CABLE)


static func _floor_part(g: MeshBatch, x0: float, x1: float, z0: float, z1: float, color: Color) -> void:
	g.quad(Vector3(x0, FLOOR_Y, z1), Vector3(x0, FLOOR_Y, z0), Vector3(x1, FLOOR_Y, z0), Vector3(x1, FLOOR_Y, z1), color)


## Stairs down to the hall, with solid white sides and a steel rail.
static func _stairs(kit: MeshKit, s: float) -> void:
	const STEPS := 42
	var g := kit.of("granite")
	var p := kit.of("paint")
	var rise := (FLOOR_Y - HALL_FLOOR) / STEPS
	var run := (STAIR_END - STAIR_TOP) / STEPS
	for i in STEPS:
		var y := FLOOR_Y - rise * (i + 1)
		var a := s * (STAIR_TOP + run * i)
		var b := s * (STAIR_TOP + run * (i + 1))
		var tone := Color(0.8, 0.8, 0.8, lerpf(0.8, 0.35, float(i) / STEPS))
		_floor_like(g, y, minf(a, b), maxf(a, b), tone)
		var top := y + rise
		if s > 0.0:
			g.quad(Vector3(STAIR_X0, y, a), Vector3(STAIR_X0, top, a), Vector3(STAIR_X1, top, a), Vector3(STAIR_X1, y, a), tone * Color(0.6, 0.6, 0.6))
		else:
			g.quad(Vector3(STAIR_X1, y, a), Vector3(STAIR_X1, top, a), Vector3(STAIR_X0, top, a), Vector3(STAIR_X0, y, a), tone * Color(0.6, 0.6, 0.6))
	var z0 := minf(s * STAIR_TOP, s * STAIR_END)
	var z1 := maxf(s * STAIR_TOP, s * STAIR_END)
	var deep := Color(0.85, 0.85, 0.82, 0.5)
	p.quad(Vector3(STAIR_X0, HALL_FLOOR, z0), Vector3(STAIR_X0, HALL_FLOOR, z1), Vector3(STAIR_X0, FLOOR_Y, z1), Vector3(STAIR_X0, FLOOR_Y, z0), deep)
	p.quad(Vector3(STAIR_X1, HALL_FLOOR, z1), Vector3(STAIR_X1, HALL_FLOOR, z0), Vector3(STAIR_X1, FLOOR_Y, z0), Vector3(STAIR_X1, FLOOR_Y, z1), deep)
	# Guard walls round the opening, open at the top step.
	var panels := 7
	for i in panels:
		var a := lerpf(z0, z1, float(i) / panels)
		var b := lerpf(z0, z1, float(i + 1) / panels)
		p.bevel(Vector3(STAIR_X0 - 0.09, FLOOR_Y, a + 0.008), Vector3(STAIR_X0, FLOOR_Y + 1.0, b - 0.008), 0.01, WHITE, "y")
	var far := s * STAIR_END
	p.bevel(Vector3(STAIR_X0 - 0.09, FLOOR_Y, minf(far, far + s * 0.09)), Vector3(STAIR_X1 + 0.1, FLOOR_Y + 1.0, maxf(far, far + s * 0.09)), 0.01, WHITE, "y")
	var r := kit.of("stainless")
	var x := STAIR_X0 - 0.045
	var near := s * (STAIR_TOP - 0.25)
	r.tube([Vector3(x, FLOOR_Y, near), Vector3(x, FLOOR_Y + 1.12, near), Vector3(x, FLOOR_Y + 1.14, near + s * 0.04),
			Vector3(x, FLOOR_Y + 1.14, far), Vector3(STAIR_X1 + 0.05, FLOOR_Y + 1.14, far)], 0.024, 8, Color.WHITE)
	for i in 8:
		var z := lerpf(z0 + 0.4, z1 - 0.4, i / 7.0)
		r.tube([Vector3(x, FLOOR_Y + 1.0, z), Vector3(x, FLOOR_Y + 1.13, z)], 0.014, 6, Color.WHITE)
	var top_z := s * STAIR_TOP
	for side_x: float in [STAIR_X0 + 0.09, STAIR_X1 - 0.09]:
		r.tube([Vector3(side_x, FLOOR_Y + 0.9, top_z), Vector3(side_x, HALL_FLOOR + 0.9, far)], 0.021, 7, Color.WHITE)


static func _floor_like(g: MeshBatch, y: float, z0: float, z1: float, color: Color) -> void:
	g.quad(Vector3(STAIR_X0, y, z1), Vector3(STAIR_X0, y, z0), Vector3(STAIR_X1, y, z0), Vector3(STAIR_X1, y, z1), color)


static func _lift(kit: MeshKit) -> void:
	var p := kit.of("paint")
	var s := kit.of("stainless")
	var grey := Color(0.60, 0.62, 0.63)
	var low := Vector3(4.35, FLOOR_Y, -1.15)
	var high := Vector3(6.15, 4.25, 1.15)
	# Clad in panels with open joints.
	p.box(low + Vector3(0.02, 0, 0.02), high - Vector3(0.02, 0.02, 0.02), Color(0.12, 0.12, 0.13), "yY")
	for row in 3:
		var y0 := FLOOR_Y + row * 1.04
		var y1 := y0 + 1.03
		for z: float in [-1.15, 0.0]:
			p.bevel(Vector3(6.12, y0, z + 0.006), Vector3(6.15, y1, z + 1.144), 0.006, grey, "x")
		for face: float in [-1.0, 1.0]:
			for x: float in [4.35, 5.25]:
				var a := face * 1.12
				var b := face * 1.15
				p.bevel(Vector3(x + 0.006, y0, minf(a, b)), Vector3(x + 0.894, y1, maxf(a, b)), 0.006, grey, "z" if face > 0.0 else "Z")
	p.bevel(Vector3(4.28, 4.23, -1.25), Vector3(6.22, 4.33, 1.25), 0.015, WHITE)
	for z: float in [-1.15, 0.62]:
		p.bevel(Vector3(4.35, FLOOR_Y, z), Vector3(4.38, 4.22, z + 0.53), 0.006, grey, "X")
	p.bevel(Vector3(4.35, 3.33, -0.62), Vector3(4.38, 4.22, 0.62), 0.006, Color(0.04, 0.42, 0.28), "X")
	s.bevel(Vector3(4.31, FLOOR_Y, -0.66), Vector3(4.37, 3.35, -0.56), 0.008, Color.WHITE)
	s.bevel(Vector3(4.31, FLOOR_Y, 0.56), Vector3(4.37, 3.35, 0.66), 0.008, Color.WHITE)
	s.bevel(Vector3(4.31, 3.25, -0.66), Vector3(4.37, 3.35, 0.66), 0.008, Color.WHITE)
	s.bevel(Vector3(4.36, FLOOR_Y, -0.56), Vector3(4.40, 3.25, -0.003), 0.004, Color(0.9, 0.9, 0.9), "X")
	s.bevel(Vector3(4.36, FLOOR_Y, 0.003), Vector3(4.40, 3.25, 0.56), 0.004, Color(0.9, 0.9, 0.9), "X")
	s.bevel(Vector3(4.33, 2.05, 0.80), Vector3(4.36, 2.45, 0.92), 0.004, Color.WHITE, "X")
	kit.of("light").disc(Transform3D(Basis(Vector3.UP, -PI / 2.0), Vector3(4.328, 2.32, 0.86)), 0.022, Color(1.0, 0.35, 0.1), 12)


static func _bench(kit: MeshKit, z: float) -> void:
	var s := kit.of("stainless")
	for i in 4:
		var a := z - 1.16 + i * 0.59
		s.bevel(Vector3(5.62, 1.56, a), Vector3(6.05, 1.60, a + 0.55), 0.015, Color(0.95, 0.95, 0.95))
		s.bevel(Vector3(6.07, 1.68, a), Vector3(6.10, 2.05, a + 0.55), 0.012, Color(0.95, 0.95, 0.95))
	s.bevel(Vector3(5.8, 1.50, z - 1.16), Vector3(5.88, 1.56, z + 1.16), 0.01, Color(0.8, 0.8, 0.8))
	for leg: float in [-0.85, 0.85]:
		s.tube([Vector3(5.84, FLOOR_Y, z + leg), Vector3(5.84, 1.52, z + leg)], 0.032, 9, Color.WHITE)
		s.bevel(Vector3(5.60, FLOOR_Y, z + leg - 0.04), Vector3(6.08, FLOOR_Y + 0.025, z + leg + 0.04), 0.008, Color.WHITE, "y")
		s.tube([Vector3(5.84, 1.53, z + leg), Vector3(6.12, 1.55, z + leg), Vector3(6.125, 2.0, z + leg)], 0.016, 6, Color.WHITE)


static func _bin(kit: MeshKit, at: Vector3) -> void:
	for side: float in [-0.24, 0.24]:
		var z := at.z + side
		kit.of("stainless").tube([Vector3(at.x, at.y + 0.04, z), Vector3(at.x, at.y + 0.78, z)], 0.19, 16, Color.WHITE)
		kit.of("paint").tube([Vector3(at.x, at.y + 0.78, z), Vector3(at.x, at.y + 0.86, z)], 0.20, 16,
				Color(0.05, 0.42, 0.27) if side < 0.0 else Color(0.75, 0.55, 0.08), true)
		kit.of("rubber").tube([Vector3(at.x, at.y, z), Vector3(at.x, at.y + 0.05, z)], 0.18, 16, DARK)


static func _fire_box(kit: MeshKit, z: float) -> void:
	var red := Color(0.72, 0.07, 0.06)
	kit.of("paint").bevel(Vector3(5.98, FLOOR_Y + 0.12, z - 0.4), Vector3(6.26, FLOOR_Y + 1.35, z + 0.4), 0.02, red)
	kit.of("gloss").bevel(Vector3(5.97, FLOOR_Y + 0.62, z - 0.3), Vector3(5.99, FLOOR_Y + 1.25, z + 0.3), 0.006, DARK, "X")
	kit.of("stainless").bevel(Vector3(5.95, FLOOR_Y + 0.40, z + 0.28), Vector3(5.98, FLOOR_Y + 0.52, z + 0.32), 0.006, Color.WHITE)


static func _speaker(kit: MeshKit, at: Vector3) -> void:
	kit.of("paint").bevel(at - Vector3(0.09, 0.1, 0.14), at + Vector3(0.09, 0.08, 0.14), 0.02, WHITE)
	kit.of("galvanised").tube([at + Vector3(0, 0.07, 0), Vector3(at.x, sheet_y(at.x) - 0.1, at.z)], 0.012, 5, LineParts.ZINC)


static func _camera(kit: MeshKit, at: Vector3, s: float) -> void:
	kit.of("paint").bevel(at + Vector3(-0.045, -0.05, -0.15), at + Vector3(0.045, 0.045, 0.15), 0.015, WHITE)
	kit.of("gloss").tube([at + Vector3(0, 0, s * 0.14), at + Vector3(0, 0, s * 0.17)], 0.036, 12, DARK, true)
	kit.of("galvanised").tube([at + Vector3(0, 0.04, 0), at + Vector3(0, 0.2, 0)], 0.014, 6, LineParts.ZINC)


## The end that the driver sees: brick wall under the platform, steps down to the track
## walkway, a railing with a staff gate, the last roof frame and the green gable edge.
static func _end(kit: MeshKit, s: float, ground: float) -> void:
	var z := s * HALF
	var out := Transform3D(Basis.IDENTITY if s > 0.0 else Basis(Vector3.UP, PI), Vector3(0, 0, z))
	var b := kit.of("brick")
	var c := kit.of("concrete")
	var p := kit.of("paint")
	var r := kit.of("stainless")
	# Below the deck the wall runs across the station, above it only beside the track.
	_wall_facing(b, out, s, MID, 6.2, -6.35, -0.35, Color.WHITE)
	_wall_facing(b, out, s, 2.55, 6.2, -0.35, 0.98, Color.WHITE)
	_wall_facing(c, out, s, EDGE, 2.55, Track.BASE_Y, 0.98, CONCRETE)
	for y: float in [-4.6, -2.9, -0.9]:
		_block(b, s, MID, 6.2, y, y + 0.17, z, 0.012, 0.0, STRIPE)
	_block(c, s, EDGE, 6.2, 0.96, FLOOR_Y - 0.004, z, 0.07, 0.02, CONCRETE)
	_block(c, s, MID, 6.4, HALL_LOW, -6.35, z, 0.12, 0.02, CONCRETE)
	_block(c, s, 6.15, 6.95, ground, 2.42, z, 0.10, 0.03, CONCRETE)
	_block(c, s, 5.86, 6.2, FLOOR_Y, 2.42, z, 0.0, 0.0, CONCRETE)
	_block(c, s, 3.0, 3.6, -6.35, 0.96, z, 0.06, 0.02, CONCRETE)
	c.bevel(Vector3(5.86, FLOOR_Y - 0.1, minf(z, z - s * 0.8)), Vector3(6.95, 2.42, maxf(z, z - s * 0.8)), 0.03, CONCRETE, "y")
	c.bevel(Vector3(6.15, ground, minf(z, z - s * 0.8)), Vector3(6.95, 1.2, maxf(z, z - s * 0.8)), 0.03, CONCRETE, "yY")
	# Hazard edge on the end wall, then the steps.
	for i in 6:
		var x := 2.62 + i * 0.6
		p.box(Vector3(x, 0.965, minf(z + s * 0.072, z + s * 0.076)), Vector3(x + 0.3, 1.12, maxf(z + s * 0.072, z + s * 0.076)), Color(0.95, 0.72, 0.06), "yY")
	for i in 6:
		var top := FLOOR_Y - 0.235 * (i + 1)
		if top > Track.BASE_Y + 0.05:
			var z0 := z + s * (0.07 + 0.27 * i)
			var z1 := z0 + s * 0.27
			c.bevel(Vector3(1.66, Track.BASE_Y, minf(z0, z1)), Vector3(2.50, top, maxf(z0, z1)), 0.015, CONCRETE, "y")
			p.box(Vector3(1.66, top, minf(z1, z1 - s * 0.05)), Vector3(2.50, top + 0.003, maxf(z1, z1 - s * 0.05)), Color(0.95, 0.72, 0.06), "y")
	var rail: Array[Vector3] = [Vector3(2.52, FLOOR_Y + 1.0, z - s * 0.05), Vector3(2.52, FLOOR_Y + 1.0, z + s * 0.1), Vector3(2.52, 0.85, z + s * 1.45), Vector3(2.52, Track.PARAPET_Y, z + s * 1.5)]
	r.tube(rail, 0.022, 8, Color.WHITE)
	r.tube([Vector3(2.52, FLOOR_Y, z), Vector3(2.52, FLOOR_Y + 1.0, z)], 0.022, 8, Color.WHITE)
	# Railing along the end, with uprights.
	var at := z - s * 0.10
	for y: float in [0.12, 1.10]:
		r.tube([Vector3(2.55, FLOOR_Y + y, at), Vector3(5.9, FLOOR_Y + y, at)], 0.024, 8, Color.WHITE)
	for i in 24:
		var x := 2.55 + i * 0.1455
		r.tube([Vector3(x, FLOOR_Y + (0.0 if i % 6 == 0 else 0.12), at), Vector3(x, FLOOR_Y + 1.1, at)], 0.022 if i % 6 == 0 else 0.009, 6, Color.WHITE)
	# Staff gate over the steps.
	p.bevel(Vector3(1.70, FLOOR_Y + 0.12, at - 0.02), Vector3(2.48, FLOOR_Y + 1.05, at + 0.02), 0.012, Color(0.92, 0.74, 0.10))
	r.tube([Vector3(1.66, FLOOR_Y, at), Vector3(1.66, FLOOR_Y + 1.15, at)], 0.026, 8, Color.WHITE, true)
	_truss(kit, z - s * 0.2)
	_roof_sheet(kit, minf(z, z + s * ROOF_OVER), maxf(z, z + s * ROOF_OVER))
	_lantern(kit, minf(z, z + s * ROOF_OVER), maxf(z, z + s * ROOF_OVER))
	_rafter(kit, z + s * (ROOF_OVER - 0.12))
	_gable(kit, z + s * ROOF_OVER, s)
	# Lattice end of the lantern.
	var edge := MID + LANTERN
	var y0 := sheet_y(edge)
	kit.of("skylight").quad(Vector3(MID, y0, z), Vector3(MID, y0 + 0.8, z), Vector3(edge, y0 + 0.6, z), Vector3(edge, y0, z), Color.WHITE)


## A slab standing out of the end wall by `depth`, facing outwards.
static func _block(batch: MeshBatch, s: float, x0: float, x1: float, y0: float, y1: float, z: float, depth: float, r: float, color: Color) -> void:
	var a := z - s * 0.02
	var b := z + s * depth
	if r > 0.0:
		batch.bevel(Vector3(x0, y0, minf(a, b)), Vector3(x1, y1, maxf(a, b)), r, color, "z" if s > 0.0 else "Z")
	else:
		batch.box(Vector3(x0, y0, minf(a, b)), Vector3(x1, y1, maxf(a, b)), color, "z" if s > 0.0 else "Z")


static func _wall_facing(batch: MeshBatch, _out: Transform3D, s: float, x0: float, x1: float, y0: float, y1: float, color: Color) -> void:
	var z := s * HALF
	if s > 0.0:
		batch.quad(Vector3(x0, y0, z), Vector3(x0, y1, z), Vector3(x1, y1, z), Vector3(x1, y0, z), color)
	else:
		batch.quad(Vector3(x1, y0, z), Vector3(x1, y1, z), Vector3(x0, y1, z), Vector3(x0, y0, z), color)


## Green edge strip that follows the arch.
static func _gable(kit: MeshKit, z: float, s: float) -> void:
	var p := kit.of("paint")
	const PARTS := 14
	var from := MID + LANTERN
	for i in PARTS:
		var xa := lerpf(from, ROOF_EDGE + 0.06, float(i) / PARTS)
		var xb := lerpf(from, ROOF_EDGE + 0.06, float(i + 1) / PARTS)
		var up := Vector3(0, 0.12, 0)
		var down := Vector3(0, -0.30, 0)
		var front := Vector3(0, 0, s * 0.05)
		var a := Vector3(xa, sheet_y(xa), z)
		var b := Vector3(xb, sheet_y(xb), z)
		if s > 0.0:
			p.quad(a + down + front, a + up + front, b + up + front, b + down + front, GREEN)
			p.quad(b + down, b + up, a + up, a + down, GREEN)
			p.quad(a + up + front, a + up, b + up, b + up + front, GREEN)
			p.quad(a + down, a + down + front, b + down + front, b + down, GREEN)
		else:
			p.quad(b + down + front, b + up + front, a + up + front, a + down + front, GREEN)
			p.quad(a + down, a + up, b + up, b + down, GREEN)
			p.quad(a + up, a + up + front, b + up + front, b + up, GREEN)
			p.quad(a + down + front, a + down, b + down, b + down + front, GREEN)
	var y := sheet_y(from)
	p.bevel(Vector3(MID, y + 0.62, minf(z, z + s * 0.05)), Vector3(from + 0.18, y + 0.86, maxf(z, z + s * 0.05)), 0.01, CREAM, "x")


# --- Screen doors ---

## Fixed parts beside one car: steel cases that take the sliding leaves, and glass or a
## poster between them.
static func screen(car_m: float, door_z: Array[float], poster: int) -> MeshKit:
	var kit := MeshKit.new()
	var s := kit.of("stainless")
	var x0 := SCREEN_X
	var x1 := SCREEN_X + SCREEN_THICK
	var from := -car_m / 2.0
	for i in door_z.size() + 1:
		var last := i == door_z.size()
		var to: float = car_m / 2.0 if last else door_z[i] - DOOR_WIDTH / 2.0
		var cases: Array[Vector2] = []
		if i > 0:
			cases.append(Vector2(from, from + 0.95))
		if not last:
			cases.append(Vector2(to - 0.95, to))
		for at in cases:
			_case(kit, at.x, at.y)
		var a := from + (0.95 if i > 0 else 0.0)
		var b := to - (0.95 if not last else 0.0)
		s.bevel(Vector3(x0 + 0.06, FLOOR_Y, a), Vector3(x1 - 0.06, FLOOR_Y + 0.16, b), 0.01, Color(0.8, 0.8, 0.8), "zZ")
		s.bevel(Vector3(x0 + 0.05, SCREEN_TOP - 0.10, a), Vector3(x1 - 0.05, SCREEN_TOP - 0.02, b), 0.012, Color.WHITE, "zZ")
		if i > 0 and not last:
			_poster(kit, a + 0.03, b - 0.03, (poster + i) % 4)
		else:
			kit.of("glass").quad(Vector3(x0 + 0.15, FLOOR_Y + 0.16, b), Vector3(x0 + 0.15, FLOOR_Y + 0.16, a), Vector3(x0 + 0.15, SCREEN_TOP - 0.1, a), Vector3(x0 + 0.15, SCREEN_TOP - 0.1, b), Color(0.8, 0.9, 0.9))
		from = to + DOOR_WIDTH
		if not last:
			# Sill between the cases.
			s.box(Vector3(x0 + 0.02, FLOOR_Y, to), Vector3(x1 - 0.02, FLOOR_Y + 0.012, from), Color(0.7, 0.7, 0.7), "yzZ")
	return kit


static func _case(kit: MeshKit, z0: float, z1: float) -> void:
	var x0 := SCREEN_X
	var x1 := SCREEN_X + SCREEN_THICK
	var s := kit.of("stainless")
	s.bevel(Vector3(x0, FLOOR_Y, z0), Vector3(x1, SCREEN_TOP, z1), 0.018, Color(0.93, 0.93, 0.93), "y")
	# Door for maintenance, lock, and the two white lamps on top.
	s.bevel(Vector3(x1 - 0.002, FLOOR_Y + 0.12, z0 + 0.10), Vector3(x1 + 0.006, SCREEN_TOP - 0.16, z1 - 0.10), 0.004, Color(0.86, 0.86, 0.87), "x")
	kit.of("rubber").box(Vector3(x1, FLOOR_Y, z0 + 0.02), Vector3(x1 + 0.004, FLOOR_Y + 0.08, z1 - 0.02), DARK, "xy")
	for z: float in [z0 + 0.30, z1 - 0.30]:
		var at := Vector3((x0 + x1) / 2.0, SCREEN_TOP, z)
		kit.of("gloss").tube([at, at + Vector3(0, 0.022, 0), at + Vector3(0, 0.038, 0)], 0.036, 12, Color(0.96, 0.96, 0.94), true)
	kit.of("gloss").box(Vector3(x1 + 0.004, SCREEN_TOP - 0.13, (z0 + z1) / 2.0 - 0.13), Vector3(x1 + 0.008, SCREEN_TOP - 0.06, (z0 + z1) / 2.0 + 0.13), WHITE, "x")


static func _poster(kit: MeshKit, z0: float, z1: float, picture: int) -> void:
	var g := kit.of("gloss")
	var y0 := FLOOR_Y + 0.16
	var y1 := SCREEN_TOP - 0.10
	g.box(Vector3(SCREEN_X + 0.11, y0, z0 - 0.03), Vector3(SCREEN_X + 0.19, y1, z1 + 0.03), DARK, "yYzZ")
	var u := Vector2((picture % 2) * 0.5, floorf(picture / 2.0) * 0.5)
	# The picture is cropped to the shape of the panel, never stretched.
	var high := (z1 - z0) / 2.0
	var middle := (y0 + y1) / 2.0
	var h := minf(high, y1 - y0 - 0.06) / 2.0
	var x := SCREEN_X + 0.192
	kit.of("poster").quad_uv(Vector3(x, middle - h, z1), Vector3(x, middle + h, z1), Vector3(x, middle + h, z0), Vector3(x, middle - h, z0), Color.WHITE,
			u + Vector2(0.002, 0.498), u + Vector2(0.002, 0.002), u + Vector2(0.498, 0.002), u + Vector2(0.498, 0.498))
	x = SCREEN_X + 0.108  # and one for the passengers in the train
	kit.of("poster").quad_uv(Vector3(x, middle - h, z0), Vector3(x, middle + h, z0), Vector3(x, middle + h, z1), Vector3(x, middle - h, z1), Color.WHITE,
			u + Vector2(0.002, 0.498), u + Vector2(0.002, 0.002), u + Vector2(0.498, 0.002), u + Vector2(0.498, 0.498))


## The leaves on one side of every door of a car: -1 towards -Z, 1 towards +Z.
static func leaves(door_z: Array[float], half: float, kit := MeshKit.new()) -> MeshKit:
	for door in door_z:
		var a := minf(door, door + half * DOOR_WIDTH / 2.0)
		var b := a + DOOR_WIDTH / 2.0
		var x0 := LEAF_X
		var x1 := LEAF_X + 0.05
		var y0 := FLOOR_Y + 0.02
		var y1 := SCREEN_TOP - 0.05
		var s := kit.of("gloss")
		s.bevel(Vector3(x0, y1 - 0.07, a), Vector3(x1, y1, b), 0.008, DARK)
		s.bevel(Vector3(x0, y0, a), Vector3(x1, y0 + 0.14, b), 0.008, DARK)
		s.bevel(Vector3(x0, y0 + 0.14, a), Vector3(x1, y1 - 0.07, a + 0.06), 0.008, DARK, "yY")
		s.bevel(Vector3(x0, y0 + 0.14, b - 0.06), Vector3(x1, y1 - 0.07, b), 0.008, DARK, "yY")
		var edge := door + half * 0.012
		kit.of("paint").box(Vector3(x0 - 0.002, y0, minf(door, edge)), Vector3(x1 + 0.002, y1, maxf(door, edge)), Color(0.85, 0.65, 0.08))
		kit.of("glass").quad(Vector3(x0 + 0.025, y0 + 0.14, b - 0.06), Vector3(x0 + 0.025, y0 + 0.14, a + 0.06), Vector3(x0 + 0.025, y1 - 0.07, a + 0.06), Vector3(x0 + 0.025, y1 - 0.07, b - 0.06), Color(0.7, 0.8, 0.8))
	return kit


## Railing from the end of the screen doors to the end of the platform, `long` metres.
static func fence(long: float, kit: MeshKit) -> void:
	var p := kit.of("paint")
	var tone := Color(0.33, 0.34, 0.35)
	var x := SCREEN_X + 0.12
	for y: float in [0.10, 1.14]:
		p.bevel(Vector3(x - 0.025, FLOOR_Y + y - 0.02, 0), Vector3(x + 0.025, FLOOR_Y + y + 0.02, long), 0.008, tone)
	var count := roundi(long / 0.11)
	for i in count + 1:
		var z := clampf(i * long / count, 0.02, long - 0.02)
		p.box(Vector3(x - 0.012, FLOOR_Y + 0.1, z - 0.012), Vector3(x + 0.012, FLOOR_Y + 1.12, z + 0.012), tone, "yY")
	for i in 4:
		var z := clampf(i * long / 3.0, 0.05, long - 0.05)
		p.bevel(Vector3(x - 0.03, FLOOR_Y, z - 0.03), Vector3(x + 0.03, FLOOR_Y + 1.12, z + 0.03), 0.008, tone, "y")


# --- Street entrance: stairs under a green barrel roof ---

const ENTRY_HALF := 1.75
const ENTRY_LONG := 17.0

## Ground at y = 0. The opening is at z = 0 and the stairs climb towards +Z, up to `rise`.
static func entrance(rise: float, kit: MeshKit) -> void:
	var c := kit.of("concrete")
	var g := kit.of("granite")
	var p := kit.of("paint")
	var w := ENTRY_HALF
	# A low plinth keeps flood water out: three steps up, then the long flight.
	for i in 3:
		c.bevel(Vector3(-w - 0.1, 0, i * 0.32 - 0.95), Vector3(w + 0.1, 0.16 * (i + 1), 2.6), 0.015, CONCRETE, "y")
	g.quad(Vector3(-w, 0.485, 2.6), Vector3(-w, 0.485, -0.2), Vector3(w, 0.485, -0.2), Vector3(w, 0.485, 2.6), GRANITE)
	const STEPS := 30
	var z0 := 2.6
	var z1 := 13.0
	var up := (rise - 0.485) / STEPS
	var run := (z1 - z0) / STEPS
	for i in STEPS:
		var y := 0.485 + up * i
		var z := z0 + run * i
		g.quad(Vector3(w, y, z), Vector3(w, y + up, z), Vector3(-w, y + up, z), Vector3(-w, y, z), GRANITE_DARK)
		g.quad(Vector3(-w, y + up, z + run), Vector3(-w, y + up, z), Vector3(w, y + up, z), Vector3(w, y + up, z + run), GRANITE)
	g.quad(Vector3(-w, rise, ENTRY_LONG), Vector3(-w, rise, z1), Vector3(w, rise, z1), Vector3(w, rise, ENTRY_LONG), GRANITE)
	# Sloping sides and the underside.
	for x: float in [-w, w]:
		var out := -0.18 if x < 0.0 else 0.18
		var lo := minf(x, x + out)
		var hi := maxf(x, x + out)
		var a := [Vector3(lo, 0, z0), Vector3(hi, 0, z0)]
		for face in 2:
			var at: float = lo if face == 0 else hi
			var q: Array[Vector3] = [Vector3(at, 0.3, z0 - 0.6), Vector3(at, 0.95, z0 - 0.6), Vector3(at, rise + 0.45, z1), Vector3(at, rise - 0.75, z1)]
			if face == 1:
				q.reverse()
			c.quad(q[3], q[2], q[1], q[0], CONCRETE)
		c.quad(Vector3(lo, 0.95, z0 - 0.6), Vector3(lo, rise + 0.45, z1), Vector3(hi, rise + 0.45, z1), Vector3(hi, 0.95, z0 - 0.6), CONCRETE)
		c.box(Vector3(lo, rise - 0.75, z1), Vector3(hi, rise + 0.45, ENTRY_LONG), CONCRETE)
		assert(a.size() == 2)
	c.quad(Vector3(-w, 0.3, z0), Vector3(-w, rise - 0.75, z1), Vector3(w, rise - 0.75, z1), Vector3(w, 0.3, z0), Color(0.7, 0.7, 0.68, 0.5))
	c.box(Vector3(-w, rise - 0.75, z1), Vector3(w, rise - 0.02, ENTRY_LONG), Color(0.8, 0.8, 0.78, 0.6), "Yz")
	c.bevel(Vector3(-w - 0.1, 0, z1 + 0.6), Vector3(-w + 0.5, rise - 0.75, z1 + 1.2), 0.02, CONCRETE, "yY")
	c.bevel(Vector3(w - 0.5, 0, z1 + 0.6), Vector3(w + 0.1, rise - 0.75, z1 + 1.2), 0.02, CONCRETE, "yY")
	_canopy(kit, rise)
	var r := kit.of("stainless")
	for x: float in [-w + 0.1, 0.0, w - 0.1]:
		r.tube([Vector3(x, 0.49, z0 - 0.3), Vector3(x, 1.40, z0 - 0.3), Vector3(x, 1.42, z0), Vector3(x, rise + 0.95, z1), Vector3(x, rise + 0.95, z1 + 0.4)], 0.022, 7, Color.WHITE)


## The barrel follows the stairs like a wave: level over the opening, then rising.
static func _canopy(kit: MeshKit, rise: float) -> void:
	var line: Array[Vector2] = [Vector2(-1.7, 2.95), Vector2(0.0, 3.05), Vector2(1.6, 3.0), Vector2(3.2, 3.2), Vector2(5.0, 3.85),
		Vector2(7.5, 5.05), Vector2(10.0, 6.35), Vector2(12.0, rise + 1.75), Vector2(13.6, rise + 2.15), Vector2(ENTRY_LONG, rise + 2.2)]
	const ARC := 12
	var half := ENTRY_HALF + 0.35
	var roof := kit.of("roof")
	var p := kit.of("paint")
	var run := 0.0
	for i in line.size():
		var arch: Array[Vector3] = []
		for k in ARC + 1:
			arch.append(_barrel(line[i], half - 0.04, PI * k / ARC) - Vector3(0, 0.05, 0))
		p.tube(arch, 0.045, 7, CREAM)
		if i == 0:
			continue
		var length := line[i].distance_to(line[i - 1])
		for k in ARC:
			var a := PI * k / ARC
			var b := PI * (k + 1) / ARC
			var q: Array[Vector3] = [_barrel(line[i - 1], half, a), _barrel(line[i - 1], half, b), _barrel(line[i], half, b), _barrel(line[i], half, a)]
			var slope := (line[i].y - line[i - 1].y) / (line[i].x - line[i - 1].x)
			var na := Vector3(cos(a) * 1.25 / half, sin(a), -slope * 0.7).normalized()
			var nb := Vector3(cos(b) * 1.25 / half, sin(b), -slope * 0.7).normalized()
			var u0 := a * half
			var u1 := b * half
			var t: Array[Vector2] = [Vector2(run, u0), Vector2(run, u1), Vector2(run + length, u1), Vector2(run + length, u0)]
			var tone := Color(0.05, 0.60, 0.38)
			roof.corners([q[3], q[2], q[1], q[0]], [na, nb, nb, na], [tone, tone, tone, tone], [t[3], t[2], t[1], t[0]])
			var under := Color(0.85, 0.80, 0.70, 0.55)
			var down := Vector3(0, -0.03, 0)
			roof.corners([q[0] + down, q[1] + down, q[2] + down, q[3] + down] as Array[Vector3], [-na, -nb, -nb, -na], [under, under, under, under], t)
		for side: float in [-1.0, 1.0]:
			p.tube([Vector3(side * half, line[i - 1].y, line[i - 1].x), Vector3(side * half, line[i].y, line[i].x)], 0.05, 7, GREEN)
		run += length
	# Slanted white posts on the side walls.
	var z := 0.4
	while z < ENTRY_LONG - 0.4:
		var foot := 0.485 if z < 2.0 else lerpf(0.95, rise + 0.45, clampf((z - 2.0) / 11.0, 0.0, 1.0))
		var lean := z - 0.55
		for side: float in [-1.0, 1.0]:
			p.tube([Vector3(side * (ENTRY_HALF + 0.05), foot, z), Vector3(side * half, _line_y(line, lean), lean)], 0.04, 7, CREAM)
		z += 0.85


static func _barrel(at: Vector2, half: float, angle: float) -> Vector3:
	return Vector3(cos(angle) * half, at.y + sin(angle) * 1.25, at.x)


static func _line_y(line: Array[Vector2], z: float) -> float:
	for i in range(1, line.size()):
		if z <= line[i].x:
			return lerpf(line[i - 1].y, line[i].y, (z - line[i - 1].x) / (line[i].x - line[i - 1].x))
	return line[-1].y


## Covered bridge from an entrance to the hall, `long` metres towards +X, walking level y = 0.
static func bridge(long: float, kit: MeshKit) -> void:
	var c := kit.of("concrete")
	var p := kit.of("paint")
	c.bevel(Vector3(0, -0.55, -1.6), Vector3(long, -0.02, 1.6), 0.03, CONCRETE, "xX")
	kit.of("granite").quad(Vector3(0, 0, 1.6), Vector3(0, 0, -1.6), Vector3(long, 0, -1.6), Vector3(long, 0, 1.6), GRANITE)
	for side: float in [-1.0, 1.0]:
		var z := side * 1.55
		kit.of("brick").box(Vector3(0, 0, minf(z, z + side * 0.05)), Vector3(long, 0.75, maxf(z, z + side * 0.05)), Color.WHITE, "xXy")
		c.bevel(Vector3(0, 0.75, z - 0.09), Vector3(long, 0.83, z + 0.09), 0.012, CONCRETE, "xX")
		kit.of("stainless").tube([Vector3(0, 1.05, z), Vector3(long, 1.05, z)], 0.024, 7, Color.WHITE)
		var count := maxi(2, roundi(long / 1.8))
		for i in count + 1:
			var x := clampf(i * long / count, 0.06, long - 0.06)
			p.tube([Vector3(x, 0.8, z), Vector3(x, 2.65, z)], 0.045, 8, CREAM)
			if i < count:
				p.tube([Vector3(x, 2.25, z), Vector3(x + long / count, 2.6, z)], 0.025, 6, CREAM)
		p.bevel(Vector3(-0.1, 2.60, z - 0.06), Vector3(long + 0.1, 2.82, z + 0.06), 0.01, GREEN)
	kit.of("roof").quad(Vector3(-0.1, 2.84, 1.62), Vector3(-0.1, 2.84, -1.62), Vector3(long + 0.1, 2.84, -1.62), Vector3(long + 0.1, 2.84, 1.62), Color(0.05, 0.60, 0.38))
	kit.of("roof").quad(Vector3(-0.1, 2.70, -1.5), Vector3(-0.1, 2.70, 1.5), Vector3(long + 0.1, 2.70, 1.5), Vector3(long + 0.1, 2.70, -1.5), SHEET_UNDER)


# --- Far view of a whole side ---

static func far_side(ground: float) -> ArrayMesh:
	var kit := MeshKit.new()
	var long := HALF + ROOF_OVER
	# Brick, roof sheets, glass and steel are tinted concrete and paint here: from this far
	# their own textures blur into one tone, and each would cost a draw call.
	var roof := kit.of("paint")
	const PARTS := 6
	for i in PARTS:
		var xa := lerpf(MID, ROOF_EDGE, float(i) / PARTS)
		var xb := lerpf(MID, ROOF_EDGE, float(i + 1) / PARTS)
		var a := Vector3(xa, sheet_y(xa), 0)
		var b := Vector3(xb, sheet_y(xb), 0)
		var z := Vector3(0, 0, long)
		roof.quad(a - z, b - z, b + z, a + z, SHEET_TOP * FAR_SHEET)
		roof.quad(a + z, b + z, b - z, a - z, SHEET_UNDER * FAR_SHEET * Color(0.6, 0.6, 0.6))
	var p := kit.of("paint")
	p.box(Vector3(ROOF_EDGE - 0.03, sheet_y(ROOF_EDGE) - 0.3, -long), Vector3(ROOF_EDGE + 0.06, sheet_y(ROOF_EDGE) + 0.1, long), CRIMSON)
	for s: float in [-1.0, 1.0]:
		_gable(kit, s * long, s)
		_wall_facing(kit.of("concrete"), Transform3D.IDENTITY, s, MID, 6.5, -6.35, -0.35, FAR_BRICK)
		_wall_facing(kit.of("concrete"), Transform3D.IDENTITY, s, EDGE, 6.5, -0.35, 0.98, FAR_BRICK)
	var b := kit.of("concrete")
	b.box(Vector3(6.3, -0.55, -HALF), Vector3(BACK, 2.3, HALF), FAR_BRICK)
	b.box(Vector3(6.3, -3.0, -HALF), Vector3(BACK, -0.55, HALF), FAR_BRICK, "Y")
	b.box(Vector3(6.3, -6.35, -HALF), Vector3(BACK, -5.4, HALF), FAR_BRICK)
	kit.of("paint").box(Vector3(6.3, -5.4, -HALF), Vector3(6.45, -3.0, HALF), Color(0.20, 0.27, 0.30), "yYx")
	var c := kit.of("concrete")
	c.box(Vector3(MID, HALL_LOW, -HALF), Vector3(6.75, -6.35, HALF), CONCRETE)
	c.box(Vector3(EDGE, 0.8, -HALF), Vector3(6.3, FLOOR_Y, HALF), CONCRETE)
	c.quad(Vector3(2.05, Track.BASE_Y, -HALF), Vector3(2.05, 0.80, -HALF), Vector3(2.05, 0.80, HALF), Vector3(2.05, Track.BASE_Y, HALF), Color(0.8, 0.79, 0.77, 0.55))
	kit.of("paint").box(Vector3(SCREEN_X, FLOOR_Y, -59.5), Vector3(SCREEN_X + 0.3, SCREEN_TOP, 59.5), Color(0.56, 0.56, 0.57), "y")
	for i in 13:
		var z := (i - 6) * BAY
		c.box(Vector3(6.15, ground, z - 0.45), Vector3(6.95, 2.42, z + 0.45), CONCRETE, "y")
		p.box(Vector3(6.25, 2.4, z - 0.15), Vector3(6.5, 7.0, z + 0.15), CREAM, "yY")
		p.box(Vector3(MID, 6.9, z - 0.08), Vector3(6.9, 7.05, z + 0.08), CREAM)
	return kit.mesh()
