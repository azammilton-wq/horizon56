extends SceneTree
## A scripted driver for the loop, through the Hud's signals only. The two
## test_loop files drive with it, in easy and in realistic mode.

const DT := 1.0 / 15.0

var failed := 0
var main: Main
var hud: Hud
var steps := 0
var driven := 0.0
## What the driver was told, without repeats.
var told: Array[String] = []
var reds: Array[String] = []
var _go := false
var _brake := false


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failed += 1


func load_game() -> void:
	root.size = Vector2i(1280, 720)
	main = load("res://main/main.tscn").instantiate()
	root.add_child(main)
	while not main.is_ready_to_play():
		await process_frame
	main.set_process(false)
	hud = main.get_node("Hud")


func done() -> void:
	print("%d failed" % failed)
	main.queue_free()
	await process_frame
	quit(1 if failed > 0 else 0)


func setup(mode: int, start := 0, north := false, hour := 9.0) -> TripSetup:
	var out := TripSetup.new()
	out.free_drive = true
	out.loop = true
	out.mode = mode
	out.start_station = start
	out.northbound = north
	out.hour = hour
	return out


func step(seconds: float) -> void:
	for i in ceili(seconds / DT):
		main._process(DT)
		driven += DT
		steps += 1
		var duty: String = hud._message.duty
		if duty != "" and (told.is_empty() or told[-1] != duty):
			told.append(duty)
			if duty.begins_with("Red signal") and not reds.has(duty):
				reds.append(duty)
		if steps % 200 == 0:
			await process_frame


## Drives until `until` is true, or the game waits for the player on a sheet.
func drive(until: Callable, limit := 3000.0) -> bool:
	var from := driven
	while main.state == Main.State.DRIVING and driven - from < limit:
		if until.call():
			return true
		if main.mode == TrainSim.Mode.EASY:
			await _easy()
		else:
			await _realistic()
	return until.call()


func _hold(go: bool, brake: bool) -> void:
	if go != _go:
		_go = go
		hud.go_changed.emit(go)
	if brake != _brake:
		_brake = brake
		hud.brake_changed.emit(brake)


## GO until the help takes over, the brake at the mark, and every button when it is lit.
func _easy() -> void:
	var sim := main.sim
	if hud.change_offered:
		_hold(false, false)
		hud.change_ends_pressed.emit()
		await step(3.0)
		return
	if sim.doors == TrainSim.Doors.CLOSED and hud.doors_button.lamp_on or sim.can_close_doors():
		_hold(false, false)
		hud.doors_pressed.emit()
		await step(0.5)
		return
	if sim.doors != TrainSim.Doors.CLOSED:
		_hold(false, false)
		await step(0.5)
		return
	var left := sim.distance_to_stop()
	# A finger that is lifted and set down again, as on a phone.
	_hold(left > 20.0, left < 4.0 and left > -1.0)
	await step(0.2 if left < 40.0 else 1.0)
	if sim.speed == 0.0 and left > 0.5 and left < 40.0:
		_hold(true, false)
		await step(0.4)
	if sim.speed == 0.0 and _go and left >= 40.0:
		_hold(false, false)
		await step(0.1)


func _realistic() -> void:
	var sim := main.sim
	var cab: CabSystems = main._cab
	hud.horn_changed.emit(true)
	hud.horn_changed.emit(false)
	if hud.change_offered:
		hud.change_ends_pressed.emit()
		await step(4.0)
		return
	if cab.turn != CabSystems.Turn.NONE:
		if cab.turn_switch() >= 0:
			cab.press(cab.turn_switch())
		if cab.turn == CabSystems.Turn.NONE:
			main._panel.close()
		await step(0.5)
		return
	if sim.doors == TrainSim.Doors.CLOSED and hud.doors_button.lamp_on or sim.can_close_doors():
		hud.notch_selected.emit(-2)
		hud.doors_pressed.emit()
		await step(0.5)
		return
	if sim.doors != TrainSim.Doors.CLOSED:
		await step(0.5)
		return
	var route: RouteData = main._driven
	var left := sim.distance_to_stop()
	if main._events != null and main._events.signal_red():
		left = minf(left, main._events.distance_to_signal() - 8.0)
	left = minf(left, sim.authority_m - 8.0 - sim.position_m)
	var allowed := route.speed_limit_at(sim.position_m) - 0.8
	for ahead: float in [20.0, 60.0, 120.0, 200.0]:
		allowed = minf(allowed, sqrt(pow(route.speed_limit_at(sim.position_m + ahead) - 0.8, 2.0) + 0.8 * ahead))
	allowed = minf(allowed, sqrt(maxf(2.0 * (0.5 if sim.grip >= 1.0 else 0.35) * (left - 1.5), 0.0)) + 0.5)
	var notch := 0
	if sim.speed == 0.0 and sim.distance_to_stop() < -sim.tolerance():
		notch = 2  # past the mark: there is no way back, so on to the next one
	elif left <= 0.25:
		notch = -3
	elif sim.speed > allowed:
		notch = -clampi(ceili((sim.speed - allowed) * 2.0 + 0.55 / TrainSim.SERVICE_RATE * 2.0), 1, 4)
	elif sim.speed < allowed - 0.6:
		notch = 2
	hud.notch_selected.emit(notch)
	await step(0.13)
