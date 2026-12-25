class_name FineTrain
extends Node3D
## The real train model for the computer train next to the player, from HIGH up. Equal
## parts of the six cars are drawn as one batch. No passengers, no cab and no lights.

const MODEL := "res://train/model/%s.res"
const CARS := 6
const HEAD: Array[int] = [0, 5]
const MIDDLE: Array[int] = [1, 2, 3, 4]

class Part:
	var many := MultiMesh.new()
	## Places in the cars, and the car of each copy. Kind: 0 fixed, 1 wheel, 2 and 3 door leaves.
	var at: Array[Transform3D] = []
	var car: Array[int] = []
	var kind := 0

var _parts: Array[Part] = []
var _materials: TrainMaterials


func _init() -> void:
	_materials = TrainMaterials.new(TrainLivery.load_brand())
	var none: Array[Transform3D] = [Transform3D.IDENTITY]
	var turned := Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)
	_add("body_head", HEAD, none)
	_add("nose", HEAD, none)
	_add("display", HEAD, none)
	_add("body_mid", MIDDLE, none)
	_add("under", HEAD + MIDDLE, none)
	_add("saloon_far", HEAD + MIDDLE, none)
	var bogies: Array[Transform3D] = []
	var axles: Array[Transform3D] = []
	for way: float in [-1.0, 1.0]:
		bogies.append(Transform3D(Basis.IDENTITY, Vector3(0, 0, way * TrainMesh.BOGIE)))
		for axle: float in [-1.0, 1.0]:
			axles.append(Transform3D(Basis.IDENTITY, Vector3(0, TrainMesh.WHEEL_RADIUS, way * TrainMesh.BOGIE + axle * TrainMesh.AXLE)))
	_add("bogie", HEAD + MIDDLE, bogies)
	_add("axle", HEAD + MIDDLE, axles, 1)
	# The leaves on the platform side slide, those on the other side stay shut.
	_add("doors_front", HEAD + MIDDLE, none, 2)
	_add("doors_back", HEAD + MIDDLE, none, 3)
	_add("doors_front", HEAD + MIDDLE, [turned])
	_add("doors_back", HEAD + MIDDLE, [turned])
	_add("panto_base", TrafficView.PANTOGRAPH_CARS, none)
	var arm: Array[Transform3D] = []
	for piece: String in ["Low", "High", "Head"]:
		arm = [_arm_piece(piece)]
		_add("panto_" + piece.to_lower(), TrafficView.PANTOGRAPH_CARS, arm)
	_add_lamps()


func place(cars: Array[Transform3D], front_m: float, doors: float) -> void:
	var centre := cars[2].origin
	position = centre
	var slide := smoothstep(0.0, 1.0, doors) * TrainView.DOOR_TRAVEL
	var turn := Basis(Vector3.RIGHT, -fmod(front_m, TAU * TrainMesh.WHEEL_RADIUS) / TrainMesh.WHEEL_RADIUS)
	for part in _parts:
		for i in part.at.size():
			var car := cars[part.car[i]]
			car.origin -= centre
			var at := part.at[i]
			if part.kind == 1:
				at.basis = turn
			elif part.kind > 1:
				at.origin.z = -slide if part.kind == 2 else slide
			part.many.set_instance_transform(i, car * at)


func _add(mesh_name: String, cars: Array[int], places: Array[Transform3D], kind := 0) -> void:
	var mesh := (load(MODEL % mesh_name) as ArrayMesh).duplicate() as ArrayMesh
	_materials.dress(mesh)
	_add_part(mesh, cars, places, kind, mesh_name.begins_with("doors"))


func _add_part(mesh: ArrayMesh, cars: Array[int], places: Array[Transform3D], kind := 0, whole_car := false) -> void:
	var part := Part.new()
	part.kind = kind
	for car in cars:
		for at in places:
			# The last car is the same car turned round, but its doors open on the same side.
			part.at.append(at if car != CARS - 1 or whole_car else Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO) * at)
			part.car.append(car)
	part.many.transform_format = MultiMesh.TRANSFORM_3D
	part.many.mesh = mesh
	part.many.instance_count = part.at.size()
	var view := MultiMeshInstance3D.new()
	view.multimesh = part.many
	view.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC
	view.custom_aabb = AABB(Vector3(-62.0, -8.0, -62.0), Vector3(124.0, 20.0, 124.0))
	add_child(view)
	_parts.append(part)


## Leading end: white inner lamps. Trailing end: red outer lamps.
func _add_lamps() -> void:
	for car in HEAD:
		var mesh := (load(MODEL % "lamps") as ArrayMesh).duplicate() as ArrayMesh
		for i in mesh.get_surface_count():
			var title := mesh.surface_get_name(i)
			var lit := "lamp_ring" if title == "lamp_ring" else "lamp_white" if title == "lamp_inner" and car == 0 \
					else "lamp_red" if title == "lamp_outer" and car != 0 else "lamp_dim"
			mesh.surface_set_material(i, _materials.table[lit])
		_add_part(mesh, [car], [Transform3D.IDENTITY])


## Where a pantograph that pushes on the wire holds its pieces.
func _arm_piece(piece: String) -> Transform3D:
	var arm := Pantograph.new()
	var none: Dictionary[String, ArrayMesh] = {"panto_low": null, "panto_high": null, "panto_head": null}
	arm.build(none, null)
	var node: Node3D = arm.get("_" + piece.to_lower())
	var at := Transform3D(Basis.IDENTITY, TrainMesh.PANTOGRAPH) * node.transform
	arm.free()
	return at
