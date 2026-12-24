class_name Depot
extends Node3D
## The Diabari depot beside Uttara North: the stabling shed, parked trains, the wash
## plant, the workshop, yard lamps, fence and signs. The climb out of it and the lead
## track are part of Track, which draws the whole line.
##
## Inside this node, x is the distance to the right of the player's track, y the height
## above the ground and -z runs towards Uttara North. point() gives the same in the world.

const SHED_FROM_M := -748.0
const SHED_TO_M := -624.0
const SHED_X := Vector2(45.0, 79.0)
const ROOF_Y := 8.6
const RAIL := Track.YARD_Y
## Stabling tracks. The one at Track.YARD_X leads out, and Track draws it.
const TRACKS_X: Array[float] = [50.0, 56.0, 68.0, 74.0]
const PIT_X: Array[float] = [50.0, 56.0]
const PARKED_X: Array[float] = [50.0, 68.0, 74.0]
const WASH_X := 90.0
const YARD_FROM_M := -749.5
const YARD_TO_M := -565.0
const YARD_X := Vector2(38.0, 110.0)
const MIDDLE_M := -660.0
const SHOWN_RANGE := 1100.0

const STEEL := Color(0.55, 0.60, 0.62)
const SHEET := Color(0.62, 0.70, 0.72)
const BRICK := Color(0.86, 0.62, 0.52)
const DARK := Color(0.10, 0.10, 0.11)
const BLUE := Color(0.10, 0.28, 0.62)
const GREEN := Color(0.0, 0.40, 0.30)

var _route: RouteData
var _lead: LeadRoute
var _anchor: Transform3D
var _lamp_glow: StandardMaterial3D
var _lights: Array[OmniLight3D] = []
var _active := true
## How far the shed is lit, 0 to 1, as last set.
var awake := 1.0


func build(route: RouteData) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_route = route
	_lead = null
	_lights.clear()
	_anchor = route.transform_at(MIDDLE_M)
	_anchor.origin.y = 0.0
	transform = _anchor
	_lamp_glow = StandardMaterial3D.new()
	_lamp_glow.albedo_color = Color(0.75, 0.75, 0.72)
	_lamp_glow.emission_enabled = true
	_lamp_glow.emission = Color(1.0, 0.95, 0.82)
	_add_ground()
	_add_tracks()
	_add_shed()
	_add_workshop()
	_add_wash_plant()
	_add_yard()
	_add_parked()
	_set_awake(1.0)
	set_active(_active)


## A route that ends exactly on the platform track of Uttara North. See LeadRoute.
func lead_route() -> RouteData:
	if _lead == null:
		_lead = LeadRoute.new(_route)
	return _lead


func set_active(on: bool) -> void:
	_active = on
	visible = on
	process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED


## awake runs from 0, only the night lamps, to 1, every lamp in the shed lit.
func update_from(_sim: TrainSim, amount: float) -> void:
	_set_awake(amount)


func is_active() -> bool:
	return _active


## The world position x metres right of the player's track, y above ground, at chainage m.
func point(x: float, y: float, m: float) -> Vector3:
	return _anchor * Vector3(x, y, MIDDLE_M - m)


func _set_awake(amount: float) -> void:
	var lit := clampf(amount, 0.0, 1.0)
	awake = lit
	_lamp_glow.emission_energy_multiplier = lerpf(0.05, 2.2, lit)
	for light in _lights:
		light.light_energy = lerpf(0.15, 1.6, lit)


func _z(m: float) -> float:
	return MIDDLE_M - m


func _add(title: String, mesh: Mesh, far := SHOWN_RANGE) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = title
	node.mesh = mesh
	Track.limit_range(node, far)
	add_child(node)
	return node


## A box by x, height and chainage.
func _box(batch: MeshBatch, x0: float, x1: float, y0: float, y1: float, m0: float, m1: float, color: Color) -> void:
	batch.box(Vector3(x0, y0, _z(m1)), Vector3(x1, y1, _z(m0)), color)


func _add_ground() -> void:
	var kit := MeshKit.new()
	_box(kit.of("concrete"), YARD_X.x, YARD_X.y, -0.2, 0.06, YARD_FROM_M, YARD_TO_M, Color(0.72, 0.71, 0.68))
	# A road for staff and lorries between the shed and the workshop.
	_box(kit.of("rubber"), 81.0, 86.0, 0.05, 0.09, YARD_FROM_M, YARD_TO_M, Track.ROAD)
	var m := YARD_FROM_M + 4.0
	while m < YARD_TO_M - 4.0:
		_box(kit.of("paint"), 83.42, 83.58, 0.09, 0.095, m, m + 2.0, Track.WHITE)
		m += 5.0
	_add("YardGround", kit.mesh())


func _add_tracks() -> void:
	var kit := MeshKit.new()
	var concrete := kit.of("concrete")
	var world := global_transform if is_inside_tree() else transform
	var local := world.affine_inverse()
	var paths: Array[Array] = []
	for x: float in TRACKS_X + [WASH_X]:
		var rings: Array[Transform3D] = []
		var m := YARD_FROM_M
		var last := YARD_TO_M if x != WASH_X else YARD_TO_M - 12.0
		while m <= last + 0.01:
			# Past the shed the stabling tracks curve into the exit track.
			var side := x if x == WASH_X else lerpf(x, Track.YARD_X, smoothstep(SHED_TO_M + 2.0, YARD_TO_M, m))
			rings.append(Transform3D(Basis.IDENTITY, Vector3(side, RAIL, _z(m))))
			m += 4.0
		for i in rings.size():
			var ahead := rings[mini(i + 1, rings.size() - 1)].origin - rings[maxi(i - 1, 0)].origin
			rings[i].basis = Basis.looking_at(ahead, Vector3.UP)
		kit.of("rust").sweep(rings, LineParts.rail_strips(0.0), 0.0)
		kit.of("rail").sweep(rings, LineParts.rail_head_strips(0.0), 0.0)
		paths.append(rings)
		# Buffer stop.
		var back := rings[0].origin
		for dx: float in [-Track.RAIL_X, Track.RAIL_X]:
			concrete.box(back + Vector3(dx - 0.12, -0.5, -1.0), back + Vector3(dx + 0.12, 0.75, -0.6), Color(0.7, 0.68, 0.6))
		kit.of("paint").box(back + Vector3(-1.2, 0.45, -0.95), back + Vector3(1.2, 0.85, -0.75), Track.RED)
	# Sleepers, under every track.
	var sleepers: Array[Transform3D] = []
	for rings: Array in paths:
		for i in rings.size() - 1:
			var a: Transform3D = rings[i]
			for k in 5:
				var frame := a
				frame.origin = a.origin.lerp(rings[i + 1].origin, k / 5.0)
				sleepers.append(frame)
	var one := MeshKit.new()
	one.of("concrete").box(Vector3(-1.2, -0.55, -0.12), Vector3(1.2, -0.146, 0.12), LineParts.CONCRETE)
	var many := Track.many(one.mesh(), sleepers)
	many.name = "YardSleepers"
	Track.limit_range(many, 320.0)
	add_child(many)
	# Inspection pits: a dark channel between the rails with a yellow edge.
	for x: float in PIT_X:
		_box(kit.of("rubber"), x - 0.55, x + 0.55, 0.06, 0.09, SHED_FROM_M + 6.0, SHED_TO_M - 4.0, DARK)
		for side: float in [-1.0, 1.0]:
			_box(kit.of("paint"), x + side * 1.45 - 0.08, x + side * 1.45 + 0.08, 0.06, 0.12,
					SHED_FROM_M + 6.0, SHED_TO_M - 4.0, Track.YELLOW)
	# Contact wires, from hangers on the roof.
	var wire := kit.of("cable")
	for x: float in TRACKS_X + [Track.YARD_X]:
		var from := Vector3(x, RAIL + Track.CONTACT_WIRE_Y, _z(SHED_FROM_M))
		var to := Vector3(x, RAIL + Track.CONTACT_WIRE_Y, _z(SHED_TO_M))
		wire.tube([from, to], 0.012, 4, Track.WIRE)
		var m := SHED_FROM_M + 4.0
		while m < SHED_TO_M:
			kit.of("galvanised").tube([Vector3(x, RAIL + Track.CONTACT_WIRE_Y, _z(m)), Vector3(x, ROOF_Y - 0.5, _z(m))], 0.02, 6, LineParts.ZINC)
			m += 12.0
	_add("YardTracks", kit.mesh())


func _add_shed() -> void:
	var kit := MeshKit.new()
	var steel := kit.of("paint")
	var sheet := kit.of("roof")
	var lamps := SurfaceTool.new()
	lamps.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tube := BoxMesh.new()
	tube.size = Vector3(0.22, 0.08, 2.4)
	var middle := (SHED_X.x + SHED_X.y) / 2.0
	var columns: Array[float] = [SHED_X.x, 53.0, 59.0, 65.0, 71.0, SHED_X.y]
	var m := SHED_FROM_M
	while m <= SHED_TO_M + 0.1:
		for x in columns:
			_box(steel, x - 0.16, x + 0.16, 0.0, ROOF_Y - 0.4, m - 0.16, m + 0.16, STEEL)
			_box(kit.of("concrete"), x - 0.32, x + 0.32, 0.0, 0.5, m - 0.32, m + 0.32, LineParts.CONCRETE)
			_box(steel, x - 0.18, x + 0.18, 0.5, 1.4, m - 0.18, m + 0.18, Track.YELLOW)
		# A truss across.
		for y: float in [ROOF_Y - 0.9, ROOF_Y - 0.1]:
			_box(steel, SHED_X.x, SHED_X.y, y, y + 0.1, m - 0.05, m + 0.05, STEEL)
		var x := SHED_X.x
		while x < SHED_X.y - 0.5:
			steel.tube([Vector3(x, ROOF_Y - 0.85, _z(m)), Vector3(x + 1.0, ROOF_Y - 0.05, _z(m)),
					Vector3(x + 2.0, ROOF_Y - 0.85, _z(m))], 0.04, 4, STEEL)
			x += 2.0
		m += 12.4
	# Roof of corrugated sheets in two shallow slopes, with a row of skylights.
	for side: float in [-1.0, 1.0]:
		var eave := middle + side * ((SHED_X.y - SHED_X.x) / 2.0 + 1.0)
		var low := Vector3(eave, ROOF_Y, _z(SHED_FROM_M - 1.0))
		var high := Vector3(middle, ROOF_Y + 1.6, _z(SHED_FROM_M - 1.0))
		var along := Vector3(0, 0, _z(SHED_TO_M + 1.0) - _z(SHED_FROM_M - 1.0))
		var up := Vector3(0, 0.08, 0)
		if side < 0.0:
			sheet.quad(low + up, high + up, high + up + along, low + up + along, SHEET)
			sheet.quad(high, low, low + along, high + along, SHEET.darkened(0.25))
		else:
			sheet.quad(high + up, low + up, low + up + along, high + up + along, SHEET)
			sheet.quad(low, high, high + along, low + along, SHEET.darkened(0.25))
		var x := eave - side * 0.9
		_box(steel, x - 0.1, x + 0.1, ROOF_Y - 0.3, ROOF_Y + 0.02, SHED_FROM_M - 1.0, SHED_TO_M + 1.0, GREEN)
	# Side walls: brick below, sheet louvres above, open between.
	for x: float in [SHED_X.x, SHED_X.y]:
		_box(kit.of("brick"), x - 0.15, x + 0.15, 0.0, 2.2, SHED_FROM_M, SHED_TO_M, BRICK)
		for k in 4:
			_box(sheet, x - 0.06, x + 0.06, 5.6 + k * 0.7, 6.1 + k * 0.7, SHED_FROM_M, SHED_TO_M, SHEET)
	# The closed back end, and a green beam over the open front.
	_box(kit.of("brick"), SHED_X.x, SHED_X.y, 0.0, ROOF_Y, SHED_FROM_M - 1.2, SHED_FROM_M - 0.9, BRICK)
	_box(steel, SHED_X.x - 0.3, SHED_X.y + 0.3, ROOF_Y - 1.0, ROOF_Y + 0.1, SHED_TO_M + 0.2, SHED_TO_M + 0.5, GREEN)
	_add("Shed", kit.mesh())
	# Lamp tubes over the walkways.
	for x: float in [47.0, 53.0, 59.0, 65.0, 71.0, 77.0]:
		var z := SHED_FROM_M + 6.0
		while z < SHED_TO_M:
			lamps.append_from(tube, 0, Transform3D(Basis.IDENTITY, Vector3(x, ROOF_Y - 1.05, _z(z))))
			z += 12.4
	var lit := lamps.commit()
	lit.surface_set_material(0, _lamp_glow)
	_add("ShedLamps", lit, 500.0)
	for lm: float in [-730.0, -700.0, -670.0, -640.0]:
		for x: float in [56.0, 68.0]:
			var light := OmniLight3D.new()
			light.position = Vector3(x, 6.8, _z(lm))
			light.omni_range = 17.0
			light.light_color = Color(1.0, 0.94, 0.80)
			light.distance_fade_enabled = true
			light.distance_fade_begin = 180.0
			add_child(light)
			_lights.append(light)
	_sign("DIABARI DEPOT", "দিয়াবাড়ি ডিপো", Vector3(Track.YARD_X, ROOF_Y - 0.45, _z(SHED_TO_M + 0.56)), PI, 0.62)


func _add_workshop() -> void:
	var kit := MeshKit.new()
	var from := -742.0
	var to := -668.0
	_box(kit.of("brick"), 96.0, 108.0, 0.0, 6.5, from, to, BRICK)
	_box(kit.of("concrete"), 95.6, 108.4, 6.5, 6.9, from - 0.4, to + 0.4, LineParts.CONCRETE)
	_box(kit.of("roof"), 97.0, 107.0, 6.9, 7.7, from + 1.0, to - 1.0, SHEET)
	var m := from + 5.0
	while m < to - 4.0:
		_box(kit.of("paint"), 95.9, 96.0, 0.0, 4.2, m, m + 4.6, BLUE)
		_box(kit.of("gloss"), 95.92, 96.0, 4.7, 5.9, m + 0.3, m + 4.3, Color(0.12, 0.18, 0.24))
		_box(kit.of("concrete"), 95.3, 96.0, 4.3, 4.5, m - 0.3, m + 4.9, LineParts.CONCRETE)
		m += 8.0
	_add("Workshop", kit.mesh())


func _add_wash_plant() -> void:
	var kit := MeshKit.new()
	var steel := kit.of("galvanised")
	for m: float in [-668.0, -660.0, -652.0]:
		for side: float in [-2.6, 2.6]:
			_box(steel, WASH_X + side - 0.14, WASH_X + side + 0.14, 0.0, 5.6, m - 0.14, m + 0.14, LineParts.ZINC)
		_box(steel, WASH_X - 2.74, WASH_X + 2.74, 5.4, 5.65, m - 0.14, m + 0.14, LineParts.ZINC)
	for side: float in [-1.0, 1.0]:
		for m: float in [-664.0, -656.0]:
			var x := WASH_X + side * 2.15
			kit.of("paint").tube([Vector3(x, 0.9, _z(m)), Vector3(x, 4.4, _z(m))], 0.42, 14, BLUE, true)
		steel.tube([Vector3(WASH_X + side * 2.5, 4.9, _z(-668.0)), Vector3(WASH_X + side * 2.5, 4.9, _z(-652.0))], 0.06, 8, LineParts.ZINC)
	_box(kit.of("roof"), WASH_X - 3.0, WASH_X + 3.0, 5.65, 5.8, -669.0, -651.0, SHEET)
	# Water tanks on a stand.
	for m: float in [-640.0, -635.0]:
		kit.of("paint").tube([Vector3(93.0, 2.6, _z(m)), Vector3(93.0, 5.0, _z(m))], 1.6, 18, Color(0.12, 0.12, 0.13), true)
		for side: float in [-1.0, 1.0]:
			_box(steel, 93.0 + side - 0.08, 93.0 + side + 0.08, 0.0, 2.6, m - 0.08, m + 0.08, LineParts.ZINC)
	_add("WashPlant", kit.mesh())
	_sign("TRAIN WASH", "ট্রেন ধোয়া", Vector3(WASH_X, 6.3, _z(-650.9)), PI, 0.5)


func _add_yard() -> void:
	var kit := MeshKit.new()
	var wall := kit.of("concrete")
	var bar := kit.of("galvanised")
	var corners: Array[Vector2] = [Vector2(YARD_X.x, YARD_FROM_M), Vector2(YARD_X.x, YARD_TO_M),
			Vector2(YARD_X.y, YARD_TO_M), Vector2(YARD_X.y, YARD_FROM_M), Vector2(YARD_X.x, YARD_FROM_M)]
	for i in 4:
		var a := corners[i]
		var b := corners[i + 1]
		var count := ceili(a.distance_to(b) / 3.0)
		for k in count:
			var p := a.lerp(b, float(k) / count)
			var q := a.lerp(b, float(k + 1) / count)
			# The gap where the track leaves.
			if p.y == YARD_TO_M and absf((p.x + q.x) / 2.0 - Track.YARD_X) < 4.5:
				continue
			_box(wall, minf(p.x, q.x) - 0.1, maxf(p.x, q.x) + 0.1, 0.0, 1.3, minf(p.y, q.y) - 0.1, maxf(p.y, q.y) + 0.1, LineParts.CONCRETE)
			_box(bar, p.x - 0.05, p.x + 0.05, 1.3, 2.5, p.y - 0.05, p.y + 0.05, LineParts.ZINC)
			for y: float in [1.7, 2.1, 2.45]:
				bar.tube([Vector3(p.x, y, _z(p.y)), Vector3(q.x, y, _z(q.y))], 0.025, 4, LineParts.ZINC)
	_add("Fence", kit.mesh())
	var posts := MeshKit.new()
	var heads := SurfaceTool.new()
	heads.begin(Mesh.PRIMITIVE_TRIANGLES)
	var head := BoxMesh.new()
	head.size = Vector3(1.0, 0.18, 0.4)
	var at: Array[Vector2] = []
	for m: float in [-735.0, -700.0, -665.0, -630.0, -595.0]:
		at.append_array([Vector2(40.0, m), Vector2(87.0, m)])
	for p in at:
		posts.of("galvanised").tube([Vector3(p.x, 0.0, _z(p.y)), Vector3(p.x, 9.0, _z(p.y))], 0.11, 8, LineParts.ZINC)
		heads.append_from(head, 0, Transform3D(Basis.IDENTITY, Vector3(p.x + 0.4, 9.05, _z(p.y))))
	_add("LampPosts", posts.mesh())
	var lit := heads.commit()
	lit.surface_set_material(0, _lamp_glow)
	_add("LampHeads", lit)
	_sign("DIABARI DEPOT", "দিয়াবাড়ি ডিপো", Vector3(YARD_X.x - 0.2, 2.2, _z(-640.0)), -PI / 2.0, 0.9)
	_sign("STOP · 10 km/h", "থামুন", Vector3(Track.YARD_X - 3.0, 2.0, _z(SHED_TO_M + 14.0)), 0.0, 0.32)


## A green board with white writing, facing `turn` radians from +Z.
func _sign(english: String, bangla: String, at: Vector3, turn: float, size: float) -> void:
	var board := MeshKit.new()
	var wide := size * maxf(english.length(), bangla.length()) * 0.72
	board.of("paint").box(Vector3(-wide / 2.0, -size * 1.35, -0.06), Vector3(wide / 2.0, size * 1.35, 0.0), GREEN)
	var node := _add("Sign", board.mesh(), 400.0)
	node.position = at
	node.rotation.y = turn
	for line: Array in [[bangla, 0.6], [english, -0.6]]:
		var text := Label3D.new()
		text.text = line[0]
		text.font = preload("res://track/fonts/HindSiliguri-SemiBold.ttf")
		text.font_size = 96
		text.outline_size = 0
		text.pixel_size = size / 96.0
		text.position = Vector3(0.0, size * line[1], 0.02)
		text.double_sided = false
		node.add_child(text)


## Parked trains: the train's own model without its insides, one draw per part.
func _add_parked() -> void:
	var materials := TrainMaterials.new(TrainLivery.load_brand())
	var ends: Array[Transform3D] = []
	var backs: Array[Transform3D] = []
	var middles: Array[Transform3D] = []
	var cars: Array[Transform3D] = []
	var doors: Array[Transform3D] = []
	var bogies: Array[Transform3D] = []
	var turned := Basis(Vector3.UP, PI)
	for x in PARKED_X:
		for i in TrainView.CARS:
			var frame := Transform3D(Basis.IDENTITY, Vector3(x, RAIL, _z(-627.0 - TrainMesh.CAR_LENGTH * (i + 0.5))))
			var last := i == TrainView.CARS - 1
			var shell := Transform3D(turned if last else Basis.IDENTITY, frame.origin)
			cars.append(shell)
			if i == 0:
				ends.append(shell)
			elif last:
				backs.append(shell)
			else:
				middles.append(shell)
			doors.append(frame)
			doors.append(frame * Transform3D(turned, Vector3.ZERO))
			for side: float in [-TrainMesh.BOGIE, TrainMesh.BOGIE]:
				bogies.append(frame.translated_local(Vector3(0, 0, side)))
	var cabs := ends + backs
	for part: Array in [["body_head", cabs], ["nose", cabs], ["body_mid", middles], ["under", cars],
			["saloon_far", cars], ["doors_front", doors], ["doors_back", doors], ["bogie", bogies]]:
		var mesh := (load(TrainView.MODEL % part[0]) as ArrayMesh).duplicate() as ArrayMesh
		materials.dress(mesh)
		var list: Array[Transform3D] = []
		list.assign(part[1])
		var node := Track.many(mesh, list)
		node.name = "Parked_" + String(part[0])
		Track.limit_range(node, 600.0)
		add_child(node)
