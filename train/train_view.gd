class_name TrainView
extends Node3D
## Placeholder six-car train that follows the curve, with a simple cab in the
## first car and a plain passenger interior in every car.

const CARS := 6
## Platforms are on the left of the player's track, so only these doors move.
const PLATFORM_SIDE := -1
const DOOR_TRAVEL := 0.66
const PASSENGER_CAR := 2
const PANTOGRAPH_CARS: Array[int] = [1, 4]
const CAB_EYE := Vector3(-0.4, 2.62, -8.6)
const PASSENGER_EYE := Vector3(-0.3, 2.42, 0.6)
const PASSENGER_TURN := deg_to_rad(52.0)

var _route: RouteData
var _cars: Array[Node3D] = []
var _front_halves: Array[MeshInstance3D] = []
var _back_halves: Array[MeshInstance3D] = []
var _lever: MeshInstance3D
var _speed_text: Label3D
var _state_text: Label3D
var _door_shown := -1.0
var _speed_shown := -1
var _state_shown := ""


func setup(route: RouteData) -> void:
	_route = route
	if _cars.is_empty():
		_build()
	_place(route.stations[0].stop_m)


func update_from(sim: TrainSim) -> void:
	_place(sim.position_m)
	_move_doors(sim.door_fraction)
	_update_desk(sim)


## Global eye position of the driver, looking ahead.
func cab_transform() -> Transform3D:
	return _cars[0].global_transform * Transform3D(Basis.IDENTITY, CAB_EYE)


## Global eye position of a passenger by a window, looking ahead and to the left.
func passenger_transform() -> Transform3D:
	return _cars[PASSENGER_CAR].global_transform * Transform3D(Basis(Vector3.UP, PASSENGER_TURN), PASSENGER_EYE)


## Each car stands on two points of the track, like on its two bogies.
func _place(front_m: float) -> void:
	for i in CARS:
		var middle := front_m - TrainMesh.CAR_LENGTH * (i + 0.5)
		var front := _route.transform_at(middle + TrainMesh.BOGIE)
		var back := _route.transform_at(middle - TrainMesh.BOGIE)
		var up := (front.basis.y + back.basis.y).normalized()
		_cars[i].transform = Transform3D(Basis.looking_at(front.origin - back.origin, up),
				(front.origin + back.origin) * 0.5)


func _move_doors(fraction: float) -> void:
	if fraction == _door_shown:
		return
	_door_shown = fraction
	var travel := smoothstep(0.0, 1.0, fraction) * DOOR_TRAVEL
	for i in CARS:
		_front_halves[i].position.z = -travel
		_back_halves[i].position.z = travel


func _update_desk(sim: TrainSim) -> void:
	_lever.rotation.x = deg_to_rad(-9.0 * sim.notch)
	var kmh := roundi(sim.speed * 3.6)
	if kmh != _speed_shown:
		_speed_shown = kmh
		_speed_text.text = str(kmh)
	var state := "EMERGENCY" if sim.notch == -5 else "DOORS" if sim.doors != TrainSim.Doors.CLOSED \
			else "P%d" % sim.notch if sim.notch > 0 else "B%d" % -sim.notch if sim.notch < 0 else "COAST"
	if state != _state_shown:
		_state_shown = state
		_state_text.text = state


func _build() -> void:
	var fixed := -PLATFORM_SIDE
	var head := TrainMesh.body(-1, fixed)
	var middle := TrainMesh.body(0, fixed)
	var tail := TrainMesh.body(1, fixed)
	var front_half := TrainMesh.door_halves(PLATFORM_SIDE, -1)
	var back_half := TrainMesh.door_halves(PLATFORM_SIDE, 1)
	for i in CARS:
		var car := Node3D.new()
		car.name = "Car%d" % (i + 1)
		add_child(car)
		_cars.append(car)
		_add_mesh(car, head if i == 0 else tail if i == CARS - 1 else middle, "Body")
		_front_halves.append(_add_mesh(car, front_half, "DoorsFront"))
		_back_halves.append(_add_mesh(car, back_half, "DoorsBack"))
	_add_mesh(_cars[0], TrainMesh.lamps(Color(1.0, 0.98, 0.9), false), "Headlamps")
	_add_mesh(_cars[CARS - 1], TrainMesh.lamps(Color(0.85, 0.05, 0.04), true), "Taillamps")

	var pantograph := TrainMesh.pantograph()
	for i in PANTOGRAPH_CARS:
		_add_mesh(_cars[i], pantograph, "Pantograph")

	_add_mesh(_cars[0], TrainMesh.cab(), "Cab")
	_lever = _add_mesh(_cars[0], TrainMesh.lever(), "Lever")
	_lever.position = TrainMesh.desk_point(-0.85, 0.55, 0.0)
	_speed_text = _add_text(-0.4, 0.42, 110, Color(0.85, 1.0, 0.92))
	_state_text = _add_text(0.2, 0.5, 44, Color(0.55, 0.9, 1.0))
	var unit := _add_text(-0.4, 0.82, 34, Color(0.5, 0.75, 0.68))
	unit.text = "km/h"


func _add_mesh(parent: Node3D, mesh: Mesh, node_name: String) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = node_name
	node.mesh = mesh
	parent.add_child(node)
	return node


func _add_text(x: float, v: float, size: int, color: Color) -> Label3D:
	var label := Label3D.new()
	label.font_size = size
	label.pixel_size = 0.0018
	label.modulate = color
	label.outline_size = 0
	label.position = TrainMesh.desk_point(x, v, 0.012)
	# Lies on the desk slope, facing the driver.
	label.rotation.x = -PI / 2.0 + atan2(0.18, 0.45)
	_cars[0].add_child(label)
	return label
