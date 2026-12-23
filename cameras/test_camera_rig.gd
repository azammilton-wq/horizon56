extends SceneTree
## Tests the camera limits, the outside view and its smoothness.

var failed := 0
var rig: CameraRig
var view: TrainView
var route: RouteData
var sim: TrainSim


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failed += 1


func touch(i: int, p: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = i
	e.position = p
	e.pressed = down
	root.push_input(e, true)


func drag(i: int, p: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = i
	e.position = p
	root.push_input(e, true)


func settle() -> void:
	for i in 60:
		rig.update_from(sim, route, 0.05)


func turned() -> Vector2:
	var eye := view.cab_transform() if rig.current == 0 else view.passenger_transform()
	var f := eye.basis.orthonormalized().inverse() * -rig.camera.global_basis.z
	return Vector2(rad_to_deg(atan2(-f.x, -f.z)), rad_to_deg(asin(clampf(f.y, -1, 1))))


func _initialize() -> void:
	route = RouteData.load_default()
	sim = TrainSim.new(route, TrainSim.Mode.EASY)
	view = TrainView.new()
	root.add_child(view)
	view.setup(route)
	rig = CameraRig.new()
	root.add_child(rig)
	rig.setup(view)
	await process_frame
	sim.position_m = 900.0
	view.update_from(sim)
	settle()

	check(rig.current == 0 and rig.camera.is_current(), "starts in the cab")
	check(rig.camera.global_position.distance_to(view.cab_transform().origin) < 0.001, "cab camera is at the driver's eye")
	check(turned().length() < 0.1, "cab view looks ahead")
	touch(0, Vector2(600, 400), true)
	drag(0, Vector2(700, 400))
	settle()
	check(turned().x > 5.0, "dragging right turns the view")
	drag(0, Vector2(90000, 90000))
	settle()
	check(absf(turned().x - 80.0) < 0.5 and absf(turned().y - 30.0) < 0.5, "cab limits, left and up %s" % turned())
	drag(0, Vector2(-90000, -90000))
	settle()
	check(absf(turned().x + 80.0) < 0.5 and absf(turned().y + 40.0) < 0.5, "cab limits, right and down %s" % turned())
	touch(0, Vector2.ZERO, false)
	var before := turned()
	drag(0, Vector2(500, 500))
	settle()
	check(turned().distance_to(before) < 0.01, "a lifted finger does not turn the view")
	drag(5, Vector2(500, 500))
	check(turned().distance_to(before) < 0.01, "a drag that began on a control is ignored")

	rig.next_camera()
	check(rig.current == 1, "outside is next")
	test_outside()
	rig.next_camera()
	check(rig.current == 2, "passenger is last")
	view.update_from(sim)
	settle()
	check(rig.camera.global_position.distance_to(view.passenger_transform().origin) < 0.001, "passenger camera is at the seat")
	rig.look_by(Vector2(90000, 90000))
	settle()
	check(turned().x <= 110.5 and turned().y <= 30.5, "passenger limits %s" % turned())
	rig.next_camera()
	check(rig.current == 0, "back to the cab")
	test_smooth()
	print("%d failed" % failed)
	quit(1 if failed > 0 else 0)


func at_station(m: float) -> bool:
	for s in route.stations:
		if m > s["platform_start_m"] and m < s["platform_end_m"]:
			return true
	return false


func test_outside() -> void:
	var low := INF
	var inside := 0
	var out_of_view := 0
	var in_roof := 0
	var hidden := 0
	for front: float in [150.0, 720.0, 900.0, 2100.0, 3400.0, 5200.0, 5300.0]:
		sim.position_m = front
		for zoom: float in [0.01, 100.0]:
			rig.zoom_by(zoom)
			for pitch: float in [-9000.0, 60.0, 9000.0]:
				rig.look_by(Vector2(0, pitch))
				for turn in 24:
					rig.look_by(Vector2(deg_to_rad(15.0) / CameraRig.ORBIT_SPEED, 0))
					settle()
					var eye := rig.camera.global_position
					var best := INF
					var closest := 0.0
					var rail := Transform3D.IDENTITY
					for m in range(int(front) - 220, int(front) + 200, 1):
						var t := route.transform_at(m)
						var d := Vector2(t.origin.x - eye.x, t.origin.z - eye.z).length()
						if d < best:
							best = d
							rail = t
							closest = m
					var up := eye.y - rail.origin.y
					low = minf(low, up)
					if best < 2.0 and up < 4.6:
						inside += 1
					var side := (eye - rail.origin).dot(rail.basis.x)
					if at_station(front) or at_station(closest):
						if side > -7.2 and side < 11.6 and up > 6.7 and at_station(closest):
							in_roof += 1
						var edge := 7.2 if side < 0.0 else 11.6
						if absf(side) > edge and 2.4 + (up - 2.4) * edge / absf(side) > 6.8:
							hidden += 1
					elif absf(side) < 3.0 and up < 6.7:
						in_roof += 1
					var focus := route.transform_at(front - 14.0).origin
					if rig.camera.global_basis.z.dot((eye - focus).normalized()) < 0.95:
						out_of_view += 1
	check(low >= 2.0, "outside view never drops under the viaduct (lowest %.2f m above the rails)" % low)
	check(inside == 0, "outside view never enters the train (%d)" % inside)
	check(in_roof == 0, "outside view stays clear of station roofs, wires and poles (%d)" % in_roof)
	check(hidden == 0, "station roofs never hide the train (%d)" % hidden)
	check(out_of_view == 0, "outside view always faces the train (%d)" % out_of_view)
	rig.zoom_by(0.0001)
	check(rig._zoom == CameraRig.ZOOM_NEAR, "zoom limit")
	touch(0, Vector2(500, 300), true)
	touch(1, Vector2(600, 300), true)
	drag(1, Vector2(550, 300))
	check(rig._zoom > CameraRig.ZOOM_NEAR * 1.5, "pinching in moves the camera away")
	touch(0, Vector2(500, 300), false)
	touch(1, Vector2(550, 300), false)


## At a steady 100 km/h the camera must move evenly, also when frames do not.
func test_smooth() -> void:
	for view_index in 3:
		var worst_climb := 0.0
		rig.current = view_index
		sim.position_m = 1250.0
		sim.speed = 100.0 / 3.6
		view.update_from(sim)
		settle()
		var worst_move := 0.0
		var worst_turn := 0.0
		var last := rig.camera.global_transform
		var last_rate := INF
		var worst_speed := 0.0
		for i in 1500:
			var dt := 1.0 / 60.0 if i % 3 != 0 else 1.0 / 30.0
			sim.position_m += sim.speed * dt
			view.update_from(sim)
			rig.update_from(sim, route, dt)
			var now := rig.camera.global_transform
			var speed := last.origin.distance_to(now.origin) / dt
			worst_speed = maxf(worst_speed, absf(speed - sim.speed) / sim.speed)
			worst_climb = maxf(worst_climb, absf(now.origin.y - last.origin.y) / dt)
			var rate := rad_to_deg(last.basis.z.cross(now.basis.z).length()) / dt
			if last_rate != INF:
				worst_turn = maxf(worst_turn, absf(rate - last_rate))
			last_rate = rate
			worst_move = maxf(worst_move, speed)
			last = now
		check(worst_speed < 0.12, "view %d moves evenly at 100 km/h (off by %.1f%%)" % [view_index, worst_speed * 100.0])
		check(worst_climb < 3.0, "view %d rises and falls gently (%.2f m/s)" % [view_index, worst_climb])
		check(worst_turn < 1.5, "view %d turns evenly (largest step %.2f deg/s)" % [view_index, worst_turn])
