extends SceneTree
## Headless checks of the train model: placing, doors, eye points and cost.

var _failed := 0


func _initialize() -> void:
	var route := RouteData.load_default()
	var view := TrainView.new()
	root.add_child(view)
	view.setup(route)
	var sim := TrainSim.new(route, TrainSim.Mode.EASY)
	await process_frame

	var worst_gap := 0.0
	var worst_side := 0.0
	for m in range(200, 5500, 7):
		sim.position_m = m
		view.update_from(sim)
		for i in TrainView.CARS:
			var car := view.get_node("Car%d" % (i + 1)) as Node3D
			var middle := route.transform_at(m - TrainMesh.CAR_LENGTH * (i + 0.5))
			worst_side = maxf(worst_side, absf((middle.affine_inverse() * car.global_position).x))
			if i > 0:
				var ahead := view.get_node("Car%d" % i) as Node3D
				var ours := car.global_transform * Vector3(0.0, 2.0, -9.9)
				var theirs := ahead.global_transform * Vector3(0.0, 2.0, 9.9)
				worst_gap = maxf(worst_gap, ours.distance_to(theirs))
	_check(worst_gap < 0.1, "cars stay joined on the whole line, worst gap %.3f m" % worst_gap)
	_check(worst_side < 0.2, "car middles stay near the track centre, worst %.3f m" % worst_side)

	sim.position_m = route.stations[1].stop_m
	view.update_from(sim)
	var front := route.transform_at(sim.position_m)
	var nose := (view.get_node("Car1") as Node3D).global_transform * Vector3(0.0, 0.0, -9.9)
	_check(nose.distance_to(front.origin) < 0.02, "the train front is at position_m")
	var eye := front.affine_inverse() * view.cab_transform()
	_check(eye.origin.z > 0.5 and eye.origin.z < 2.0 and (-eye.basis.z).z < -0.99, "the driver sits behind the front and looks ahead")
	var seat := front.affine_inverse() * view.passenger_transform()
	_check(seat.origin.z > 40.0 and seat.origin.z < 60.0 and absf(seat.origin.x) < 1.3 and (-seat.basis.z).x < -0.5,
			"the passenger sits in the third car and looks to the platform side")

	var half := view.get_node("Car3/DoorsFront") as Node3D
	var other := view.get_node("Car3/DoorsBack") as Node3D
	sim.door_fraction = 0.0
	view.update_from(sim)
	var closed := half.position.z
	sim.door_fraction = 1.0
	view.update_from(sim)
	_check(closed == 0.0 and half.position.z < -0.6 and other.position.z > 0.6, "door halves slide apart")

	var triangles := 0
	var surfaces := 0
	for node: MeshInstance3D in view.find_children("*", "MeshInstance3D", true, false):
		surfaces += node.mesh.get_surface_count()
		for s in node.mesh.get_surface_count():
			triangles += (node.mesh as ArrayMesh).surface_get_array_len(s) / 3
	_check(triangles < 25000 and surfaces < 80, "whole train: %d triangles in %d surfaces" % [triangles, surfaces])
	view.free()
	quit(1 if _failed > 0 else 0)


func _check(ok: bool, text: String) -> void:
	print(("PASS " if ok else "FAIL ") + text)
	if not ok:
		_failed += 1
