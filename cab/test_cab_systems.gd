extends SceneTree
## Start-up list, interlocks, air, brake test and the dead man's switch.
## Run: godot --headless --path . --script res://cab/test_cab_systems.gd

const STEP := 0.05

var _failed := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_failed += 1


func _wait(c: CabSystems, sim: TrainSim, seconds: float) -> void:
	for i in int(seconds / STEP):
		sim.step(STEP)
		c.step(STEP, sim)


func _run() -> void:
	var route := RouteData.load_default()
	var sim := TrainSim.new(route, TrainSim.Mode.REALISTIC)
	var c := CabSystems.new(true)
	var alarms: Array[String] = []
	c.alarm.connect(func(t: String) -> void: alarms.append(t))
	_check(not c.ready_to_drive() and c.next_step() == CabSystems.Step.BATTERY, "cold: battery first")
	c.press(CabSystems.Switch.PANTOGRAPH)
	_check(c.state(CabSystems.Switch.PANTOGRAPH) == 0.0 and alarms.size() == 1, "nothing works without the battery")
	var seen: Array[int] = []
	var t := 0.0
	while not c.ready_to_drive() and t < 120.0:
		var s := c.next_step()
		if not seen.has(s):
			seen.append(s)
		match s:
			CabSystems.Step.BATTERY:
				c.press(CabSystems.Switch.BATTERY)
			CabSystems.Step.KEY:
				c.press(CabSystems.Switch.KEY)
			CabSystems.Step.PANTOGRAPH:
				c.set_control(CabSystems.Switch.PANTOGRAPH, 1.0)
			CabSystems.Step.AIR:
				c.set_control(CabSystems.Switch.COMPRESSOR, 1.0)
			CabSystems.Step.REVERSER:
				c.set_control(CabSystems.Switch.REVERSER, 1.0)
			CabSystems.Step.HEADLIGHTS:
				c.set_control(CabSystems.Switch.HEADLIGHTS, 1.0)
			CabSystems.Step.BRAKE_TEST:
				if c.state(CabSystems.Switch.BRAKE_TEST) == 0.0 and not c.brake_tested:
					c.press(CabSystems.Switch.BRAKE_TEST)
				elif c.brake_tested:
					c.press(CabSystems.Switch.BRAKE_TEST)
		_wait(c, sim, STEP)
		t += STEP
	_check(c.ready_to_drive() and str(seen) == str(range(CabSystems.Step.DONE)), "start-up in order %s, %.0f s" % [seen, t])
	_check(t < 40.0, "start-up takes under 40 s")

	var cold := CabSystems.new(true)
	sim.set_notch(3)
	_wait(cold, sim, 1.0)
	_check(sim.speed == 0.0 and sim.notch == 0, "no traction before the train is ready")

	sim.press_doors()
	_wait(c, sim, 12.0)
	sim.press_doors()
	_wait(c, sim, 4.0)
	sim.set_notch(1)
	_wait(c, sim, 8.0)
	c.press(CabSystems.Switch.PANTOGRAPH)
	_check(c.state(CabSystems.Switch.PANTOGRAPH) == 1.0, "the pantograph stays up while moving")
	c.press(CabSystems.Switch.HEADLIGHTS)
	_check(c.ready_to_drive(), "headlights are only asked for at the start")
	sim.set_notch(0)
	alarms.clear()
	_wait(c, sim, 31.0)
	_check(c.state(CabSystems.Switch.VIGILANCE) == 1.0 and sim.emergency_reason.is_empty(), "warning after 30 s")
	c.press(CabSystems.Switch.VIGILANCE)
	_wait(c, sim, 4.0)
	_check(c.state(CabSystems.Switch.VIGILANCE) == 0.0 and sim.emergency_reason.is_empty(), "a touch clears it")
	_wait(c, sim, 33.0)
	_check(not sim.emergency_reason.is_empty(), "brakes 5 s after the warning")

	var warm := CabSystems.new(false)
	_check(warm.ready_to_drive() and warm.next_step() == CabSystems.Step.DONE, "a ready train is ready")
	warm.press(CabSystems.Switch.WIPERS)
	warm.press(CabSystems.Switch.WIPERS)
	_check(warm.state(CabSystems.Switch.WIPERS) == 2.0, "wipers have two speeds")
	_wait(warm, TrainSim.new(route, TrainSim.Mode.EASY), 100.0)
	_check(warm.main_air >= CabSystems.AIR_CUT_IN - 0.01, "the compressor keeps the air up")
	print("%d failed" % _failed)
	quit(1 if _failed > 0 else 0)
