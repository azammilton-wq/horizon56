extends SceneTree
## Headless checks of the train model: placing, doors, wheels, springs, pantograph,
## eye points, livery folder and cost.

var _failed := 0
var _route: RouteData
var _view: TrainView
var _sim: TrainSim


func _initialize() -> void:
	_route = RouteData.load_default()
	_view = TrainView.new()
	root.add_child(_view)
	var started := Time.get_ticks_msec()
	_view.setup(_route)
	var build_time := Time.get_ticks_msec() - started
	_check(build_time < 3000, "the train is ready in %d ms" % build_time)
	_sim = TrainSim.new(_route, TrainSim.Mode.EASY)
	await process_frame

	_test_placing()
	_test_eyes()
	_test_doors()
	_test_wheels()
	_test_springs()
	_test_pantograph()
	_test_lowered()
	_test_desk()
	_test_livery()
	_test_budget()
	print("%d failed" % _failed)
	_view.free()
	quit(1 if _failed > 0 else 0)


func _show(m: float, speed := 0.0) -> void:
	_sim.position_m = m
	_sim.speed = speed
	_view.update_from(_sim)


func _test_placing() -> void:
	var worst_gap := 0.0
	var worst_side := 0.0
	var worst_bogie := 0.0
	for m in range(200, 5500, 7):
		_show(m)
		for i in TrainView.CARS:
			var car := _view.get_node("Car%d" % (i + 1)) as Node3D
			var middle := _route.transform_at(m - TrainMesh.CAR_LENGTH * (i + 0.5))
			worst_side = maxf(worst_side, absf((middle.affine_inverse() * car.global_position).x))
			for k in 2:
				var bogie := car.get_node("Bogie%d" % (k + 1)) as Node3D
				var rail := _route.transform_at(m - TrainMesh.CAR_LENGTH * (i + 0.5) + (TrainMesh.BOGIE if k == 0 else -TrainMesh.BOGIE))
				worst_bogie = maxf(worst_bogie, bogie.global_position.distance_to(rail.origin))
			if i > 0:
				var ahead := _view.get_node("Car%d" % i) as Node3D
				var ours := car.global_transform * Vector3(0.0, 2.0, -9.9)
				var theirs := ahead.global_transform * Vector3(0.0, 2.0, 9.9)
				worst_gap = maxf(worst_gap, ours.distance_to(theirs))
	_check(worst_gap < 0.1, "cars stay joined on the whole line, worst gap %.3f m" % worst_gap)
	_check(worst_side < 0.2, "car middles stay near the track centre, worst %.3f m" % worst_side)
	_check(worst_bogie < 0.001, "bogies stand on the rails, worst %.4f m" % worst_bogie)


func _test_eyes() -> void:
	_show(_route.stations[1].stop_m)
	var front := _route.transform_at(_sim.position_m)
	var nose := (_view.get_node("Car1") as Node3D).global_transform * Vector3(0.0, 0.0, TrainMesh.FRONT)
	_check(nose.distance_to(front.origin) < 0.02, "the train front is at position_m")
	var eye := front.affine_inverse() * _view.cab_transform()
	var down := rad_to_deg(asin(eye.basis.z.y))
	_check(eye.origin.z > 0.5 and eye.origin.z < 2.0 and absf(eye.basis.z.x) < 0.01 and down > 5.0 and down < 12.0,
			"the driver sits behind the front and looks ahead, %.1f degrees down" % down)
	var seat := front.affine_inverse() * _view.passenger_transform()
	_check(seat.origin.z > 40.0 and seat.origin.z < 60.0 and absf(seat.origin.x) < 1.3 and (-seat.basis.z).x < -0.5,
			"the passenger sits in the third car and looks to the platform side")


func _test_doors() -> void:
	var half := _view.get_node("Car3/Body/DoorsFront") as Node3D
	var other := _view.get_node("Car3/Body/DoorsBack") as Node3D
	_sim.door_fraction = 0.0
	_view.update_from(_sim)
	var closed := half.position.z
	_sim.door_fraction = 1.0
	_view.update_from(_sim)
	_check(closed == 0.0 and half.position.z < -0.6 and other.position.z > 0.6, "door halves slide apart")
	var box := half.transform * (half as MeshInstance3D).get_aabb()  # in the car's space
	_check(box.get_center().x < -1.3, "the sliding doors are on the left")
	_check(box.position.x > -TrainMesh.HALF_WIDTH, "open doors slide inside the wall")
	_sim.door_fraction = 0.0
	_view.update_from(_sim)


func _test_wheels() -> void:
	var axle := _view.get_node("Car2/Bogie1/Axle") as Node3D
	_show(1000.0)
	var top := axle.global_basis.y
	var ahead := -axle.global_basis.orthonormalized().z
	_show(1000.0 + 0.1)
	var turned := rad_to_deg(top.angle_to(axle.global_basis.y))
	_check(absf(turned - rad_to_deg(0.1 / TrainMesh.WHEEL_RADIUS)) < 0.5, "wheels turn %.1f degrees in 0.1 m" % turned)
	_check(axle.global_basis.y.dot((_view.get_node("Car2") as Node3D).global_basis.z) \
			< top.dot((_view.get_node("Car2") as Node3D).global_basis.z), "wheels roll forwards")


## Drives at a steady speed and returns the largest tilt of the first car in degrees.
func _ride(from: float, speed: float, accel: float, seconds: float) -> Vector2:
	_show(from, speed)
	_sim.accel = accel
	var body := _view.get_node("Car1/Body") as Node3D
	var most := Vector2.ZERO
	for i in roundi(seconds * 60.0):
		_show(_sim.position_m + speed / 60.0, speed)
		var turn := body.basis.get_euler()
		most.x = turn.x if absf(turn.x) > absf(most.x) else most.x
		most.y = turn.z if absf(turn.z) > absf(most.y) else most.y
	_sim.accel = 0.0
	return Vector2(rad_to_deg(most.x), rad_to_deg(most.y))


func _test_springs() -> void:
	var dip := _ride(1000.0, 15.0, -0.97, 3.0)
	_check(dip.x < -0.05 and dip.x > -1.0, "the car dips %.2f degrees under braking" % dip.x)
	# The sharpest bend on the line, and which way it goes.
	var bend_at := 0.0
	var bend := 0.0
	for m in range(300, 5200, 5):
		_show(m)
		if absf(_view.curvature()) > absf(bend):
			bend = _view.curvature()
			bend_at = m
	var lean := _ride(bend_at - 30.0, 20.0, 0.0, 3.0)
	_check(signf(lean.y) == -signf(bend) and absf(lean.y) < 2.0,
			"the car leans out of a %.0f m curve by %.2f degrees" % [1.0 / absf(bend), absf(lean.y)])


func _test_pantograph() -> void:
	var arm := _view._pantographs[0]
	_show(1000.0)
	_show(1000.0)
	var car := (_view.get_node("Car2") as Node3D).global_transform.affine_inverse()
	var head := car * arm._head.global_position
	_check(absf(head.y - Pantograph.WIRE_Y) < 0.005 and absf(head.x) < 0.02, "the pantograph touches the wire, %.4f m off" % (head.y - Pantograph.WIRE_Y))
	var widest := 0.0
	var above := 0.0
	var touching := 0
	for i in 1200:
		_show(1000.0 + i * 27.0 / 60.0, 27.0)
		widest = maxf(widest, arm.gap())
		touching += int(arm.gap() < 0.001)
		car = (_view.get_node("Car2") as Node3D).global_transform.affine_inverse()
		above = maxf(above, (car * arm._head.global_position).y - Pantograph.WIRE_Y)
	_check(above < 0.002 and widest > 0.002 and widest < 0.04 and touching > 600,
			"at 97 km/h it bounces at most %.1f mm and touches %d%% of the time" % [widest * 1000.0, touching / 12])
	_check(arm.get_node("Sparks").is_in_group("ultra_only"), "sparks are tagged for the top graphics level")


func _test_desk() -> void:
	_check(_view.hud_desk and not _view._desk_text.visible, "no second speed readout while the screen has its own desk")
	_view.hud_desk = false
	_sim.speed = 10.0
	_view.update_from(_sim)
	_check(_view._desk_text.visible and _view._desk_text.text.begins_with("36 km/h"), "the 3D desk shows the speed without it")
	_view.hud_desk = true


func _test_livery() -> void:
	var brand := TrainLivery.load_brand()
	_check(brand.sheet != null and brand.sheet.get_width() >= 1024 and _view.livery == brand, "the livery comes from train/brand/")
	var plain := TrainLivery.load_brand("res://train/brand/no_such_file.tres")
	_check(plain != null and plain.sheet == null and plain.stripe != brand.stripe, "without the folder there is a plain livery")
	var other := TrainView.new()
	other.use_livery(plain)
	root.add_child(other)
	other.setup(_route)
	var painted := _surface(other.get_node("Car1/Body/Shell/Nose"), "livery")
	var stripe := _surface(other.get_node("Car1/Body/Shell/Side"), "stripe")
	_check(painted.albedo_texture == null and painted.albedo_color == plain.front and stripe.albedo_color == plain.stripe,
			"a train with the plain livery uses its colours and no sheet")
	_check(_surface(_view.get_node("Car1/Body/Shell/Side"), "stripe").albedo_color == brand.stripe, "two trains can have different liveries")
	other.free()


func _test_lowered() -> void:
	var arm := _view._pantographs[0]
	var systems := CabSystems.new(true)
	_view.set_cab(systems)
	_show(1000.0)
	_check(arm.gap() > 0.5, "a cold train has its pantograph down, %.2f m under the wire" % arm.gap())
	_show(1000.5, 3.0)
	_check(arm.gap() < 0.07, "a moving train has it up")
	_view.set_cab(null)
	_show(1000.5)
	_check(arm.gap() < 0.001, "without a cab it is up")


func _surface(node: MeshInstance3D, title: String) -> StandardMaterial3D:
	for s in node.mesh.get_surface_count():
		if (node.mesh as ArrayMesh).surface_get_name(s) == title:
			return node.mesh.surface_get_material(s)
	return null


func _test_budget() -> void:
	var triangles := 0
	var surfaces := 0
	var bare := 0
	for node: MeshInstance3D in _view.find_children("*", "MeshInstance3D", true, false):
		if node.visibility_range_begin > 0.0:
			continue  # only drawn in place of the full saloon
		surfaces += node.mesh.get_surface_count()
		for s in node.mesh.get_surface_count():
			triangles += (node.mesh as ArrayMesh).surface_get_array_index_len(s) / 3
			if node.get_active_material(s) == null:
				bare += 1
	_check(bare == 0, "every surface has a material")
	_check(triangles > 100000 and triangles < 700000 and surfaces < 700, "whole train close up: %d triangles in %d surfaces" % [triangles, surfaces])


func _check(ok: bool, text: String) -> void:
	print(("PASS " if ok else "FAIL ") + text)
	if not ok:
		_failed += 1
