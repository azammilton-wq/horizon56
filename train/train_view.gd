class_name TrainView
extends Node3D
## The six-car train on the track: bodies on springs, bogies with turning wheels,
## sliding doors, pantographs, lamps, saloons and the cab.
##
## Meshes come ready-made from train/model/ (see train/tools/build_model.gd).
## Colours and the operator's look come from train/brand/ (see train_livery.gd).
##
## CarN follows the rails. CarN/Body leans and dips on the springs.

const CARS := 6
const CabDressing := preload("res://train/cab_dressing.gd")
## Platforms are on the left of the player's track, so only these doors move.
const PLATFORM_SIDE := -1
const DOOR_TRAVEL := 0.66
const PASSENGER_CAR := 2
const PANTOGRAPH_CARS: Array[int] = [1, 4]
## The driver sits on the left. The view points slightly down, so that the rails
## and the stop mark stay above a desk that covers the bottom 35% of the screen.
const CAB_EYE := Vector3(-0.42, 2.66, -8.62)
const CAB_PITCH := deg_to_rad(-8.5)
const PASSENGER_EYE := Vector3(0.80, 2.40, 1.05)
const PASSENGER_TURN := deg_to_rad(48.0)
const PASSENGER_PITCH := deg_to_rad(-3.0)
## Full saloons are drawn up to this distance from the camera, plain ones beyond.
const SALOON_RANGE := 45.0
## Meshes that all cars share. Each is drawn once for the whole train, as copies,
## so it costs one draw call per surface and not one per car.
const SHARED: PackedStringArray = ["bogie", "axle", "doors_front", "doors_back", "under", "body_mid",
		"body_head", "nose", "panto_base"]
const MODEL := "res://train/model/%s.res"
const MODELS: PackedStringArray = ["body_head", "body_mid", "nose", "under", "bogie", "axle", "doors_front",
	"doors_back", "wiper1", "wiper2", "wiper3", "saloon", "saloon_head", "saloon_far", "cab", "lever", "lamps", "display", "panto_base",
	"panto_low", "panto_high", "panto_head"]

## True while the display on the screen has its own driver's desk. When false, the
## speed and the lever position are written on the middle screen of the 3D desk.
var hud_desk := true: set = _set_hud_desk
var livery: TrainLivery
## The working parts of the cab, and the camera that looks along the platform.
var dressing: CabDressing
var platform_camera: PlatformCamera

var _route: RouteData
var _materials: TrainMaterials
var _meshes: Dictionary[String, ArrayMesh] = {}
var _cars: Array[Node3D] = []
var _bodies: Array[Node3D] = []
var _springs: Array[CarSprings] = []
var _bogies: Array[Node3D] = []
var _axles: Array[Node3D] = []
var _front_halves: Array[Node3D] = []
var _back_halves: Array[Node3D] = []
var _pantographs: Array[Pantograph] = []
var _curves: Array[float] = []
var _lever: Node3D
var _desk_text: Label3D
var _door_shown := -1.0
var _text_shown := ""
var _last_m := INF


## Call before setup() to use another livery than the one in train/brand/.
## Shared mesh name: [MultiMesh, the hidden nodes its copies follow].
var _batches := {}
## False while the camera is in the leading cab. From there the cars behind are
## out of sight, and drawn one by one they are left out.
var _copies := true


func use_livery(new_livery: TrainLivery) -> void:
	livery = new_livery


func setup(route: RouteData) -> void:
	_route = route
	if _cars.is_empty():
		_build()
	_place(route.stations[0].stop_m)
	_place_copies()


func update_from(sim: TrainSim) -> void:
	_place(sim.position_m)
	# A cold train stands with its pantographs down. A moving one has them up.
	var cold := dressing.systems != null and sim.speed < 0.1
	set_pantograph(dressing.systems.pantograph_up if cold else 1.0)
	_move_springs(sim)
	_move_doors(sim.door_fraction)
	_update_desk(sim)
	_choose_copies()
	_place_copies()
	# The platform camera is part of realistic driving only.
	if dressing.systems != null:
		platform_camera.update_from(sim, _route)
	dressing.update_from(sim, _route)


## Realistic mode: the cab shows these switches, and the headlights and wipers
## follow them. Call with null for a train that looks after itself. `events`
## puts a red signal on the cab screen.
func set_cab(systems: CabSystems, events: TripEvents = null) -> void:
	dressing.systems = systems
	dressing.events = events
	if systems == null:
		platform_camera.showing = false
		set_pantograph(1.0)
	else:
		set_pantograph(systems.pantograph_up)


## 0 folded down to 1 on the wire. Trains are up unless the cab says otherwise.
func set_pantograph(raised: float) -> void:
	for arm in _pantographs:
		arm.set_raised(raised)


func lamp_material(lit: bool) -> Material:
	return _materials.table["lamp_white" if lit else "lamp_dim"]


## What the display over the front window says: Uttara North or Agargaon.
func show_destination(northbound: bool) -> void:
	(_materials.table["led"] as StandardMaterial3D).uv1_offset = Vector3(0.5625, 0.71875, 0.0) if northbound else Vector3.ZERO


## Global eye position of the driver, looking ahead and slightly down.
func cab_transform() -> Transform3D:
	return _bodies[0].global_transform * Transform3D(Basis(Vector3.RIGHT, CAB_PITCH), CAB_EYE)


## Global eye position of a passenger on the right-hand bench, looking across the
## car, ahead and out of the left windows.
func passenger_transform() -> Transform3D:
	return _bodies[PASSENGER_CAR].global_transform * Transform3D(
			Basis(Vector3.UP, PASSENGER_TURN) * Basis(Vector3.RIGHT, PASSENGER_PITCH), PASSENGER_EYE)


## Bend of the track under the first car in 1/m, positive to the left.
func curvature() -> float:
	return _curves[0]


# --- Movement ---

## Each car stands on two points of the track, one over each bogie.
func _place(front_m: float) -> void:
	for i in CARS:
		var middle := front_m - TrainMesh.CAR_LENGTH * (i + 0.5)
		var ends: Array[Transform3D] = [_route.transform_at(middle + TrainMesh.BOGIE), _route.transform_at(middle - TrainMesh.BOGIE)]
		var up := (ends[0].basis.y + ends[1].basis.y).normalized()
		var car := Transform3D(Basis.looking_at(ends[0].origin - ends[1].origin, up),
				(ends[0].origin + ends[1].origin) * 0.5)
		_cars[i].transform = car
		_curves[i] = ends[1].basis.z.signed_angle_to(ends[0].basis.z, Vector3.UP) / (2.0 * TrainMesh.BOGIE)
		var into := car.affine_inverse()
		for k in 2:
			_bogies[i * 2 + k].transform = into * ends[k]
	# Wheels roll exactly as far as the train moves. Rolling forwards turns the top to -Z.
	var turn := Basis(Vector3.RIGHT, -fmod(front_m, TAU * TrainMesh.WHEEL_RADIUS) / TrainMesh.WHEEL_RADIUS)
	for axle in _axles:
		axle.basis = turn


func _move_springs(sim: TrainSim) -> void:
	var moved := sim.position_m - _last_m
	_last_m = sim.position_m
	if absf(moved) > 20.0:  # a new trip, or the first frame
		for i in CARS:
			_springs[i].settle()
			_bodies[i].transform = Transform3D.IDENTITY
		return
	# Time from the distance covered, so that it matches the train whoever steps it.
	var delta := clampf(moved / sim.speed, 0.0, 0.1) if sim.speed > 0.2 else get_process_delta_time()
	for i in CARS:
		_springs[i].update(delta, sim.accel, sim.speed, _curves[i], sim.position_m - i * TrainMesh.CAR_LENGTH)
		_bodies[i].transform = _springs[i].offset
	for k in PANTOGRAPH_CARS.size():
		var i := PANTOGRAPH_CARS[k]
		_pantographs[k].update(delta, sim.speed, sim.position_m - i * TrainMesh.CAR_LENGTH, _springs[i].offset)


func _move_doors(fraction: float) -> void:
	if fraction == _door_shown:
		return
	_door_shown = fraction
	var travel := smoothstep(0.0, 1.0, fraction) * DOOR_TRAVEL
	for i in CARS:
		_front_halves[i].position.z = -travel
		_back_halves[i].position.z = travel


func _update_desk(sim: TrainSim) -> void:
	_lever.rotation.x = deg_to_rad(-8.0 * sim.notch)
	if hud_desk:
		return
	var state := "EMERGENCY" if sim.notch == -5 else "P%d" % sim.notch if sim.notch > 0 \
			else "B%d" % -sim.notch if sim.notch < 0 else "N"
	var text := "%d km/h\n%s" % [roundi(sim.speed * 3.6), state]
	if text != _text_shown:
		_text_shown = text
		_desk_text.text = text


func _set_hud_desk(shown: bool) -> void:
	hud_desk = shown
	if _desk_text != null:
		_desk_text.visible = not shown


# --- Building ---

func _build() -> void:
	if livery == null:
		livery = TrainLivery.load_brand()
	_materials = TrainMaterials.new(livery)
	for name in MODELS:
		# A copy, because the materials belong to this train and its livery.
		_meshes[name] = (load(MODEL % name) as ArrayMesh).duplicate()
		if name != "lamps":
			_materials.dress(_meshes[name])

	for i in CARS:
		var car := Node3D.new()
		car.name = "Car%d" % (i + 1)
		add_child(car)
		_cars.append(car)
		_curves.append(0.0)
		for k in 2:
			_add_bogie(car, "Bogie%d" % (k + 1))
		var body := Node3D.new()
		body.name = "Body"
		car.add_child(body)
		_bodies.append(body)
		_springs.append(CarSprings.new(i))
		_add_body(i, body)
	_add_lights()
	# Forward+ already draws equal meshes together. Compatibility, which phones
	# use, needs one draw call for each, unless they are copies of one batch.
	if not GraphicsQuality.is_forward_plus():
		_batch_shared()


## The nodes stay where they were. They lend their places to the copies and still
## cast the shadows, each car by itself, so the shadow passes skip the far cars.
func _batch_shared() -> void:
	for name in SHARED:
		var nodes: Array[Node3D] = []
		for node: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
			if node.mesh == _meshes[name]:
				nodes.append(node)
				node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		var many := MultiMesh.new()
		many.transform_format = MultiMesh.TRANSFORM_3D
		many.mesh = _meshes[name]
		many.instance_count = nodes.size()
		var view := MultiMeshInstance3D.new()
		view.name = "All" + name.to_pascal_case()
		view.multimesh = many
		view.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC
		view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(view)
		_batches[name] = [many, nodes]
	_place_copies()


func _choose_copies() -> void:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	var wanted := true
	if camera != null:
		var at := _bodies[0].global_transform.affine_inverse() * camera.global_position
		wanted = not (at.z > TrainMesh.FRONT and at.z < TrainMesh.CAB_WALL and at.y > TrainMesh.FLOOR
				and at.y < TrainMesh.CEILING and absf(at.x) < TrainMesh.INNER_WIDTH)
	if wanted == _copies:
		return
	_copies = wanted
	for name: String in _batches:
		(get_node("All" + name.to_pascal_case()) as Node3D).visible = wanted
		for node: Node3D in _batches[name][1]:
			(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY \
					if wanted else GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func _place_copies() -> void:
	if not _copies:
		return
	for batch: Array in _batches.values():
		var many: MultiMesh = batch[0]
		for i in batch[1].size():
			var node: Node3D = batch[1][i]
			var place := node.transform
			var up := node.get_parent() as Node3D
			while up != self:
				place = up.transform * place
				up = up.get_parent() as Node3D
			many.set_instance_transform(i, place)


func _add_bogie(car: Node3D, node_name: String) -> void:
	var bogie := _add_mesh(car, "bogie", node_name)
	_bogies.append(bogie)
	for way: int in [-1, 1]:
		var axle := _add_mesh(bogie, "axle", "Axle")
		axle.position = Vector3(0.0, TrainMesh.WHEEL_RADIUS, way * TrainMesh.AXLE)
		_axles.append(axle)


func _add_body(i: int, body: Node3D) -> void:
	var last := i == CARS - 1
	var with_cab := i == 0 or last
	# The last car is the same car turned round.
	var shell := Node3D.new()
	shell.name = "Shell"
	if last:
		shell.rotation.y = PI
	body.add_child(shell)
	_add_mesh(shell, "body_head" if with_cab else "body_mid", "Side")
	_add_mesh(shell, "under", "Under")

	var saloon := _add_mesh(shell, "saloon_head" if with_cab else "saloon", "Saloon")
	saloon.visibility_range_end = SALOON_RANGE
	saloon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var far := _add_mesh(shell, "saloon_far", "SaloonFar")
	far.visibility_range_begin = SALOON_RANGE
	far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	if with_cab:
		_add_mesh(shell, "nose", "Nose")
		for w in TrainMesh.WIPERS.size():  # RainEffects turns them about their Z axis
			_add_mesh(shell, "wiper%d" % (w + 1), "Wiper%d" % (w + 1)).transform = TrainMesh.wiper_frame(w)
		_add_mesh(shell, "display", "Display")
		_add_mesh(shell, "cab", "Cab")
		var lamps := _add_mesh(shell, "lamps", "Lamps")
		for s in lamps.mesh.get_surface_count():
			if (lamps.mesh as ArrayMesh).surface_get_name(s) == "lamp_ring":
				lamps.set_surface_override_material(s, _materials.table["lamp_ring"])
				continue
			# Leading end: white inner lamps. Trailing end: red outer lamps.
			var inner := (lamps.mesh as ArrayMesh).surface_get_name(s) == "lamp_inner"
			var lit := "lamp_white" if inner and i == 0 else "lamp_red" if not inner and last else "lamp_dim"
			lamps.set_surface_override_material(s, _materials.table[lit])
	if i == 0:
		_lever = _add_mesh(shell, "lever", "Lever")
		_lever.position = Vector3(-0.85, 1.71, -9.15)
		_desk_text = Label3D.new()
		_desk_text.position = Vector3(-0.41, 1.925, -9.365)
		_desk_text.rotation.x = deg_to_rad(-20.6)
		_desk_text.pixel_size = 0.0011
		_desk_text.font_size = 64
		_desk_text.outline_size = 0
		_desk_text.visible = not hud_desk
		shell.add_child(_desk_text)
		platform_camera = PlatformCamera.new()
		add_child(platform_camera)
		dressing = CabDressing.new()
		dressing.name = "Dressing"
		dressing.platform_camera = platform_camera
		shell.add_child(dressing)
		dressing.setup(self)
	if PANTOGRAPH_CARS.has(i):
		_add_mesh(shell, "panto_base", "PantographBase")
		var arm := Pantograph.new()
		arm.name = "Pantograph"
		arm.position = TrainMesh.PANTOGRAPH
		shell.add_child(arm)
		arm.build(_meshes, load("res://train/textures/glow.png"))
		_pantographs.append(arm)

	# Doors on the platform side slide. The others stay shut.
	_front_halves.append(_add_mesh(body, "doors_front", "DoorsFront"))
	_back_halves.append(_add_mesh(body, "doors_back", "DoorsBack"))
	var shut := Node3D.new()
	shut.name = "DoorsShut"
	shut.rotation.y = PI
	body.add_child(shut)
	_add_mesh(shut, "doors_front", "Front")
	_add_mesh(shut, "doors_back", "Back")


func _add_lights() -> void:
	# One light for the pair of headlights, with the beam shape as its picture.
	var beam := SpotLight3D.new()
	beam.name = "Headlight"
	beam.position = Vector3(0.0, 1.40, -10.0)
	beam.rotation.x = deg_to_rad(-2.0)
	beam.light_color = Color(1.0, 0.96, 0.88)
	beam.light_energy = 9.0
	beam.spot_range = 130.0
	beam.spot_angle = 19.0
	beam.spot_attenuation = 0.9
	beam.light_volumetric_fog_energy = 1.0
	if GraphicsQuality.is_forward_plus():
		beam.light_projector = load("res://train/textures/headlight_beam.png")
	_bodies[0].add_child(beam)

	var tail := OmniLight3D.new()
	tail.name = "TailGlow"
	tail.position = Vector3(0.0, 1.5, 10.5)
	tail.light_color = Color(1.0, 0.05, 0.03)
	tail.light_energy = 0.12
	tail.omni_range = 6.0
	tail.add_to_group("ultra_only")
	_bodies[CARS - 1].add_child(tail)


func _add_mesh(parent: Node3D, mesh: String, node_name: String) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = node_name
	node.mesh = _meshes[mesh]
	# The train moves, so it takes bounced light but does not feed SDFGI.
	node.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC
	parent.add_child(node, true)
	return node
