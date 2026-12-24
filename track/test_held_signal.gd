extends SceneTree
## godot --headless --script res://track/test_held_signal.gd


func _init() -> void:
	var route := RouteData.load_default()
	var track := Track.new()
	track.build(route)
	var sim := TrainSim.new(route, TrainSim.Mode.REALISTIC)
	sim.doors = TrainSim.Doors.CLOSED
	sim.next_station = 1
	track.update_from(sim)
	var before: Array = track.signals.map(func(s: Dictionary) -> int: return s.aspect)
	var k := 1
	while before[k] == Track.Aspect.RED or before[k - 1] == Track.Aspect.RED:
		k += 1
	track.held_signal_m = track.signals[k].at_m + 1.0
	track.update_from(sim)
	var held: bool = track.signals[k].aspect == Track.Aspect.RED and not track.signals[k].proceed \
			and track.signals[k - 1].aspect == Track.Aspect.YELLOW
	track.held_signal_m = -1.0
	track.update_from(sim)
	var after: Array = track.signals.map(func(s: Dictionary) -> int: return s.aspect)
	print(("PASS " if held else "FAIL ") + "held signal red, the one before yellow")
	print(("PASS " if before == after else "FAIL ") + "normal again at -1")
	track.free()
	quit(0 if held and before == after else 1)
