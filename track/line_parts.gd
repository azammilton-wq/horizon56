class_name LineParts
extends RefCounted
## The repeated pieces of the viaduct: track blocks, parapet panels, piers, overhead line
## supports. Each mesh is made once and drawn many times.
##
## Space: origin at rail top on the player's centreline, -Z forward, as for the track.

const MODULE_M := 2.5
const CONCRETE := Color(0.93, 0.92, 0.89)
const CONCRETE_LOW := Color(0.80, 0.79, 0.76, 0.75)
const DARK := Color(0.55, 0.54, 0.52, 0.6)
const ZINC := Color(0.86, 0.89, 0.92)
const CABLE := Color(0.10, 0.10, 0.11)
const INSULATOR := Color(0.42, 0.24, 0.20)
const BLUE := Color(0.10, 0.28, 0.62)

const POST_X := -2.65
const BEAM_Y := 6.7


## Rail blocks, guard blocks and the drain cover for both tracks, 2.5 m long.
static func track_module() -> ArrayMesh:
	var kit := MeshKit.new()
	var c := kit.of("concrete")
	for track: float in [0.0, Track.TRACK_SPACING]:
		for side: float in [-1.0, 1.0]:
			var x := track + side * Track.RAIL_X
			c.bevel(Vector3(x - 0.34, Track.BASE_Y, -1.2), Vector3(x + 0.34, -0.165, 1.2), 0.02, CONCRETE, "y")
			var g := track + side * 0.40
			# Guard blocks stop a derailed wheel. They are cast in pairs with a gap.
			for z: float in [-0.62, 0.62]:
				c.bevel(Vector3(g - 0.11, -0.19, z - 0.52), Vector3(g + 0.11, 0.02, z + 0.52), 0.025,
						CONCRETE * Color(1, 1, 1, 0.9), "y")
	for z: float in [-0.94, -0.31, 0.31, 0.94]:
		c.bevel(Vector3(Track.MIDDLE - 0.32, Track.BASE_Y, z - 0.305), Vector3(Track.MIDDLE + 0.32, -0.20, z + 0.305),
				0.015, CONCRETE_LOW, "y")
		for hole: float in [-0.16, 0.16]:
			c.box(Vector3(Track.MIDDLE + hole - 0.05, -0.2, z - 0.015), Vector3(Track.MIDDLE + hole + 0.05, -0.198, z + 0.015),
					Color(0.08, 0.08, 0.08), "yxXzZ")
	return kit.mesh()


static func track_module_far() -> ArrayMesh:
	var kit := MeshKit.new()
	var c := kit.of("concrete")
	for track: float in [0.0, Track.TRACK_SPACING]:
		for side: float in [-1.0, 1.0]:
			var x := track + side * Track.RAIL_X
			c.box(Vector3(x - 0.34, Track.BASE_Y, -1.25), Vector3(x + 0.34, -0.165, 1.25), CONCRETE, "yzZ")
			var g := track + side * 0.40
			c.box(Vector3(g - 0.11, -0.19, -1.15), Vector3(g + 0.11, 0.02, 1.15), CONCRETE, "y")
	return kit.mesh()


## Base plates, spring clips and bolts of the four rails, 4 rows in 2.5 m.
static func clips() -> ArrayMesh:
	var kit := MeshKit.new()
	var r := kit.of("rust")
	for track: float in [0.0, Track.TRACK_SPACING]:
		for side: float in [-1.0, 1.0]:
			var x := track + side * Track.RAIL_X
			for row in 4:
				var z := -0.9375 + row * 0.625
				r.bevel(Vector3(x - 0.2, -0.167, z - 0.09), Vector3(x + 0.2, -0.146, z + 0.09), 0.006,
						Color(0.8, 0.8, 0.85), "y")
				for out: float in [-1.0, 1.0]:
					var a := x + out * 0.075
					r.tube([Vector3(a - out * 0.02, -0.122, z - 0.05), Vector3(a + out * 0.05, -0.105, z - 0.055),
							Vector3(a + out * 0.075, -0.115, z), Vector3(a + out * 0.05, -0.105, z + 0.055),
							Vector3(a - out * 0.02, -0.122, z + 0.05)], 0.009, 5, Color(0.95, 0.9, 0.85))
					r.bevel(Vector3(a + out * 0.075 - 0.016, -0.146, z - 0.016), Vector3(a + out * 0.075 + 0.016, -0.09, z + 0.016),
							0.005, Color.WHITE, "y")
	return kit.mesh()


## Parapet panel, cable trough and cable brackets of the left side.
static func wall_module() -> ArrayMesh:
	var kit := MeshKit.new()
	var c := kit.of("concrete")
	var left := Track.DECK_LEFT
	c.bevel(Vector3(left, -0.92, -1.243), Vector3(left + 0.2, Track.PARAPET_Y, 1.243), 0.022, CONCRETE)
	# Two lifting sockets and the joint filler.
	for z: float in [-0.7, 0.7]:
		c.box(Vector3(left - 0.002, 0.42, z - 0.03), Vector3(left, 0.48, z + 0.03), Color(0.35, 0.34, 0.33), "Xyz")
	kit.of("rubber").box(Vector3(left + 0.03, -0.9, 1.243), Vector3(left + 0.17, Track.PARAPET_Y - 0.03, 1.257), CABLE, "yzZ")
	c.bevel(Vector3(-2.52, Track.BASE_Y, -1.245), Vector3(-2.08, -0.03, 1.245), 0.015, CONCRETE_LOW, "yYxzZ")
	for z: float in [-0.625, 0.625]:
		c.bevel(Vector3(-2.53, -0.03, z - 0.615), Vector3(-2.06, 0.025, z + 0.615), 0.012, CONCRETE)
	var g := kit.of("galvanised")
	g.bevel(Vector3(-2.55, 0.10, -0.03), Vector3(-2.52, 0.62, 0.03), 0.006, ZINC, "x")
	for y: float in [0.18, 0.36, 0.54]:
		g.bevel(Vector3(-2.52, y - 0.02, -0.02), Vector3(-2.34, y, 0.02), 0.006, ZINC, "x")
	var k := kit.of("rubber")
	for at: Vector2 in [Vector2(-2.48, 0.205), Vector2(-2.42, 0.205), Vector2(-2.47, 0.385), Vector2(-2.41, 0.38),
			Vector2(-2.46, 0.57)]:
		var thick := 0.026 if at.y < 0.3 else 0.02
		k.tube([Vector3(at.x, at.y, -1.25), Vector3(at.x, at.y - 0.012, -0.6), Vector3(at.x, at.y, 0.0),
				Vector3(at.x, at.y - 0.012, 0.6), Vector3(at.x, at.y, 1.25)], thick, 6, CABLE)
	return kit.mesh()


static func wall_module_far() -> ArrayMesh:
	var kit := MeshKit.new()
	var c := kit.of("concrete")
	var left := Track.DECK_LEFT
	c.box(Vector3(left, -0.92, -1.243), Vector3(left + 0.2, Track.PARAPET_Y, 1.243), CONCRETE)
	c.box(Vector3(-2.53, Track.BASE_Y, -1.25), Vector3(-2.06, 0.025, 1.25), CONCRETE_LOW, "xyzZ")
	kit.of("rubber").box(Vector3(-2.55, 0.18, -1.25), Vector3(-2.40, 0.23, 1.25), CABLE, "xzZ")
	return kit.mesh()


## Outline of the box girder under the deck, from the right edge round to the left.
static func girder_strips(middle: float, half_deck: float, half_box: float) -> Array:
	var points: Array[Vector2] = [Vector2(half_deck, Track.BASE_Y), Vector2(half_deck, -0.62),
		Vector2(half_box + 1.35, -0.82), Vector2(half_box + 0.75, -1.0), Vector2(half_box + 0.35, -1.3),
		Vector2(half_box + 0.18, -1.6), Vector2(half_box, Track.GIRDER_Y)]
	var shade: Array[float] = [1.0, 0.75, 0.68, 0.66, 0.7, 0.75]
	var strips := []
	for i in points.size() - 1:
		strips.append([points[i] + Vector2(middle, 0), points[i + 1] + Vector2(middle, 0), Color(0.92, 0.91, 0.88, shade[i])])
	strips.append([points[-1] + Vector2(middle, 0), Vector2(middle - points[-1].x, points[-1].y), Color(0.85, 0.84, 0.81, 0.55)])
	for i in range(points.size() - 1, 0, -1):
		var a := points[i]
		var b := points[i - 1]
		strips.append([Vector2(middle - a.x, a.y), Vector2(middle - b.x, b.y), Color(0.92, 0.91, 0.88, shade[i - 1])])
	return strips


## Rolled rail section with a worn, shiny head.
static func rail_strips(centre: float) -> Array:
	var rust := []
	for side: float in [-1.0, 1.0]:
		var x := centre + side * Track.RAIL_X
		var outline: Array[Vector2] = [Vector2(-0.075, -0.146), Vector2(-0.075, -0.132), Vector2(-0.012, -0.115),
			Vector2(-0.012, -0.045), Vector2(-0.036, -0.036), Vector2(-0.036, -0.012)]
		for i in outline.size() - 1:
			var shade := Color(1, 1, 1, 0.7)
			rust.append([outline[i] + Vector2(x, 0), outline[i + 1] + Vector2(x, 0), shade])
			rust.append([Vector2(x - outline[i + 1].x, outline[i + 1].y), Vector2(x - outline[i].x, outline[i].y), shade])
	return rust


static func rail_head_strips(centre: float) -> Array:
	var strips := []
	for side: float in [-1.0, 1.0]:
		var x := centre + side * Track.RAIL_X
		var tone := Color(0.98, 0.99, 1.0)
		strips.append([Vector2(x - 0.036, -0.012), Vector2(x - 0.024, 0.0), tone * Color(0.8, 0.8, 0.8)])
		strips.append([Vector2(x - 0.024, 0.0), Vector2(x + 0.024, 0.0), tone])
		strips.append([Vector2(x + 0.024, 0.0), Vector2(x + 0.036, -0.012), tone * Color(0.8, 0.8, 0.8)])
	return strips


## A pier with the curved head of the real line. `ground` is its foot, below rail top.
static func pier(ground: float, middle: float, head: float) -> ArrayMesh:
	var kit := MeshKit.new()
	var c := kit.of("concrete")
	var levels: Array[Vector3] = [Vector3(1.05, ground, 0.9), Vector3(1.05, -6.0, 0.9), Vector3(1.10, -5.4, 0.9),
		Vector3(1.24, -4.9, 0.91), Vector3(1.48, -4.4, 0.93), Vector3(1.80, -4.0, 0.97), Vector3(head - 0.12, -3.65, 1.02),
		Vector3(head, -3.4, 1.05), Vector3(head, -2.75, 1.05)]
	const CUT := 0.16
	for i in levels.size() - 1:
		var a := _octagon(levels[i], CUT)
		var b := _octagon(levels[i + 1], CUT)
		var slope := (levels[i + 1].x - levels[i].x) / maxf(levels[i + 1].y - levels[i].y, 0.01)
		for k in 8:
			var j := (k + 1) % 8
			var p: Array[Vector3] = [a[j] + Vector3(middle, 0, 0), b[j] + Vector3(middle, 0, 0),
				b[k] + Vector3(middle, 0, 0), a[k] + Vector3(middle, 0, 0)]
			var n: Array[Vector3] = []
			for q: int in [j, j, k, k]:
				var angle := TAU * (q - 0.5) / 8.0
				n.append(Vector3(cos(angle), 0, sin(angle)).normalized())
			# Broad faces stay flat; only the cut corners turn the light.
			var flat := (p[2] - p[0]).cross(p[1] - p[0]).normalized()
			for q in 4:
				n[q] = (flat + n[q] * (0.0 if k % 2 == 1 else 0.6) + Vector3(0, -slope * 0.25, 0)).normalized()
			var u := absf(flat.x) > 0.7
			var t: Array[Vector2] = []
			for q in p:
				t.append(Vector2(q.z if u else q.x, -q.y))
			var tone := Color(0.92, 0.91, 0.88, 0.95 if levels[i].y < -5.0 else 0.72)
			c.corners(p, n, [tone, tone, tone, tone], t)
	c.quad(Vector3(middle - head, -2.75, 1.0), Vector3(middle - head, -2.75, -1.0), Vector3(middle + head, -2.75, -1.0),
			Vector3(middle + head, -2.75, 1.0), DARK)
	for face: float in [-1.0, 1.0]:
		for x: float in [-0.5, -0.25, 0.0, 0.25, 0.5]:
			var z := face * 0.9
			c.bevel(Vector3(middle + x - 0.045, ground, minf(z, z + face * 0.02)), Vector3(middle + x + 0.045, -5.8, maxf(z, z + face * 0.02)),
					0.012, Color(0.86, 0.85, 0.82), "zy" if face > 0.0 else "Zy")
	var bearing := head * 0.47
	for x: float in [-bearing, bearing]:
		for z: float in [-0.5, 0.5]:
			c.bevel(Vector3(middle + x - 0.4, -2.75, z - 0.32), Vector3(middle + x + 0.4, -2.48, z + 0.32), 0.03, CONCRETE_LOW, "y")
			kit.of("rubber").box(Vector3(middle + x - 0.24, -2.48, z - 0.24), Vector3(middle + x + 0.24, Track.GIRDER_Y, z + 0.24),
					CABLE, "yY")
	return kit.mesh()


static func _octagon(level: Vector3, cut: float) -> Array[Vector3]:
	var w := level.x
	var d := level.z
	var y := level.y
	return [Vector3(w, y, -d + cut), Vector3(w, y, d - cut), Vector3(w - cut, y, d), Vector3(-w + cut, y, d),
		Vector3(-w, y, d - cut), Vector3(-w, y, -d + cut), Vector3(-w + cut, y, -d), Vector3(w - cut, y, -d)]


## Dark gap between two spans, drawn just outside the girder.
static func span_joint(middle: float, half_deck: float, half_box: float) -> ArrayMesh:
	var kit := MeshKit.new()
	var strips := girder_strips(middle, half_deck + 0.012, half_box + 0.012)
	for strip: Array in strips:
		strip[0].y -= 0.012
		strip[1].y -= 0.012
		strip[2] = Color(0.05, 0.05, 0.05, 0.3)
	var rings: Array[Transform3D] = [Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.05)), Transform3D(Basis.IDENTITY, Vector3(0, 0, -0.05))]
	kit.of("rubber").sweep(rings, strips)
	return kit.mesh()


## A steel tube frame over both tracks, with the arms that hold the wires.
static func portal() -> ArrayMesh:
	var kit := MeshKit.new()
	var g := kit.of("galvanised")
	var right := Track.TRACK_SPACING - POST_X
	var path: Array[Vector3] = [Vector3(POST_X, Track.PARAPET_Y + 0.03, 0), Vector3(POST_X, 5.75, 0)]
	for i in 6:
		var a := PI / 2.0 * i / 5.0
		path.append(Vector3(POST_X + 0.95 - cos(a) * 0.95, BEAM_Y - 0.95 + sin(a) * 0.95, 0))
	for i in range(5, -1, -1):
		var a := PI / 2.0 * i / 5.0
		path.append(Vector3(right - 0.95 + cos(a) * 0.95, BEAM_Y - 0.95 + sin(a) * 0.95, 0))
	path.append(Vector3(right, 5.75, 0))
	path.append(Vector3(right, Track.PARAPET_Y + 0.03, 0))
	g.tube(path, 0.105, 12, ZINC)
	for x: float in [POST_X, right]:
		var y := Track.PARAPET_Y
		g.bevel(Vector3(x - 0.17, y, -0.2), Vector3(x + 0.17, y + 0.035, 0.2), 0.008, ZINC)
		for z: float in [-0.15, 0.15]:
			for off: float in [-0.12, 0.12]:
				g.tube([Vector3(x + off, y + 0.03, z), Vector3(x + off, y + 0.09, z)], 0.018, 6, ZINC, true)
		for k in 4:
			var a := TAU * k / 4.0 + PI / 4.0
			var rib := Vector3(cos(a), 0, sin(a))
			g.quad(Vector3(x, y + 0.035, 0) + rib * 0.17, Vector3(x, y + 0.25, 0) + rib * 0.1, Vector3(x, y + 0.25, 0), Vector3(x, y + 0.035, 0), ZINC)
			g.quad(Vector3(x, y + 0.035, 0), Vector3(x, y + 0.25, 0), Vector3(x, y + 0.25, 0) + rib * 0.1, Vector3(x, y + 0.035, 0) + rib * 0.17, ZINC)
		for band: Array in [[2.35, 0.34, BLUE], [2.69, 0.1, Color(0.95, 0.95, 0.95)], [2.79, 0.1, Color(0.8, 0.1, 0.1)]]:
			kit.of("paint").tube([Vector3(x, band[0], 0), Vector3(x, band[0] + band[1], 0)], 0.111, 12, band[2])
		g.tube([Vector3(x, 5.5, 0), Vector3(x, 5.62, 0)], 0.125, 12, ZINC * 0.9)
	_drop_post(kit, BEAM_Y)
	# Return wire on small insulators at each post.
	for x: float in [POST_X - 0.32, right + 0.32]:
		var inner := POST_X if x < 0.0 else right
		g.tube([Vector3(inner, 6.05, 0), Vector3(x, 6.05, 0)], 0.025, 6, ZINC)
		insulator(kit, Vector3(x, 6.05, 0), Vector3(x, 5.86, 0))
	return kit.mesh()


## A single post on the right parapet of the depot branch.
static func mast() -> ArrayMesh:
	var kit := MeshKit.new()
	var x := -POST_X
	var g := kit.of("galvanised")
	g.tube([Vector3(x, Track.PARAPET_Y, 0), Vector3(x, 6.7, 0)], 0.10, 12, ZINC, true)
	g.bevel(Vector3(x - 0.16, Track.PARAPET_Y, -0.2), Vector3(x + 0.16, Track.PARAPET_Y + 0.035, 0.2), 0.008, ZINC)
	kit.of("paint").tube([Vector3(x, 2.35, 0), Vector3(x, 2.69, 0)], 0.106, 12, BLUE)
	_arms(kit, x - 0.1, 0.0, -1.0)
	return kit.mesh()


## The same arms on a post that hangs from the roof of a station.
static func roof_hanger(top: float) -> ArrayMesh:
	var kit := MeshKit.new()
	_drop_post(kit, top)
	kit.of("galvanised").bevel(Vector3(Track.MIDDLE - 0.22, top - 0.05, -0.22), Vector3(Track.MIDDLE + 0.22, top, 0.22), 0.01, ZINC)
	return kit.mesh()


static func _drop_post(kit: MeshKit, top: float) -> void:
	var g := kit.of("galvanised")
	var middle := Track.MIDDLE
	g.tube([Vector3(middle, top, 0), Vector3(middle, 5.0, 0)], 0.075, 10, ZINC, true)
	g.tube([Vector3(middle, 6.35, 0), Vector3(middle, 6.42, 0)], 0.11, 10, ZINC, true)
	for out: float in [-1.0, 1.0]:
		_arms(kit, middle + out * 0.08, middle + out * Track.MIDDLE, out)


## The arms that hold the wires of one track at `x`, from a post at `post`. `out` is the
## direction from the post to the track.
static func _arms(kit: MeshKit, post: float, x: float, out: float) -> void:
	var g := kit.of("galvanised")
	var carrier := Vector3(x, Track.CARRIER_WIRE_Y, 0)
	var contact := Vector3(x, Track.CONTACT_WIRE_Y, 0)
	# Top arm to the carrier wire, bracket arm below it, and the curved steady arm.
	insulator(kit, Vector3(post, 6.12, 0), Vector3(post + out * 0.42, 6.07, 0))
	g.tube([Vector3(post + out * 0.40, 6.07, 0), carrier + Vector3(out * 0.18, 0.05, 0)], 0.026, 8, ZINC, true)
	insulator(kit, Vector3(post, 5.18, 0), Vector3(post + out * 0.36, 5.36, 0))
	g.tube([Vector3(post + out * 0.34, 5.35, 0), carrier + Vector3(-out * 0.12, 0.05, 0)], 0.026, 8, ZINC, true)
	g.tube([Vector3(post + out * 0.70, 5.52, 0), contact + Vector3(out * 0.55, 0.42, 0), contact + Vector3(out * 0.72, 0.36, 0),
			contact + Vector3(out * 0.74, 0.28, 0), contact + Vector3(out * 0.45, 0.20, 0), contact + Vector3(0, 0.025, 0)], 0.014, 6, ZINC)
	g.bevel(carrier - Vector3(0.04, 0.01, 0.05), carrier + Vector3(0.04, 0.07, 0.05), 0.01, ZINC)


## Ribbed insulator between two points.
static func insulator(kit: MeshKit, a: Vector3, b: Vector3) -> void:
	var p := kit.of("gloss")
	p.tube([a, b], 0.022, 8, INSULATOR)
	var count := maxi(3, roundi(a.distance_to(b) / 0.055))
	var along := (b - a).normalized()
	for i in range(1, count):
		var at := a.lerp(b, float(i) / count)
		p.tube([at - along * 0.004, at + along * 0.018], 0.052, 8, INSULATOR, true)


## A signal post with three lamps under hoods. The lit lamp is drawn separately.
static func signal_post() -> ArrayMesh:
	var kit := MeshKit.new()
	var g := kit.of("galvanised")
	g.tube([Vector3(0, Track.BASE_Y, 0), Vector3(0, 2.2, 0)], 0.055, 10, ZINC)
	g.bevel(Vector3(-0.16, Track.BASE_Y, -0.16), Vector3(0.16, Track.BASE_Y + 0.03, 0.16), 0.008, ZINC, "y")
	var p := kit.of("paint")
	var black := Color(0.055, 0.055, 0.06)
	p.bevel(Vector3(-0.21, 2.12, -0.13), Vector3(0.21, 3.52, 0.07), 0.03, black)
	p.bevel(Vector3(-0.30, 2.03, -0.012), Vector3(0.30, 3.61, 0.012), 0.008, black)
	for i in 3:
		var y := lamp_height(i)
		# Hood: the upper half of a short tube.
		for k in 8:
			var a := PI * k / 8.0
			var b := PI * (k + 1) / 8.0
			var pa := Vector3(cos(a), sin(a), 0) * 0.15 + Vector3(0, y, 0.07)
			var pb := Vector3(cos(b), sin(b), 0) * 0.15 + Vector3(0, y, 0.07)
			var out := Vector3(0, 0, 0.24)
			p.quad(pa, pb, pb + out, pa + out, black)
			p.quad(pa + out, pb + out, pb, pa, black)
		p.disc(Transform3D(Basis.IDENTITY, Vector3(0, y, 0.075)), 0.115, Color(0.10, 0.10, 0.11), 20)
	p.bevel(Vector3(-0.15, 1.45, 0.05), Vector3(0.15, 1.75, 0.075), 0.008, Color(0.95, 0.95, 0.93))
	return kit.mesh()


## Middle of a lamp above rail top: 0 green, 1 yellow, 2 red.
static func lamp_height(lamp: int) -> float:
	return 3.27 - lamp * 0.42


static func lamp_disc() -> ArrayMesh:
	var kit := MeshKit.new()
	kit.of("lamp").disc(Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.085)), 0.105, Color.WHITE, 20)
	return kit.mesh()
