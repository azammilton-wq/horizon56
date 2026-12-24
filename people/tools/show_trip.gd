extends SceneTree
## Pictures of the whole game with people: -- FOLDER HOUR shot ...
## A shot is "metres:view" or "station@view@seconds": stopped at a station with the doors
## open for so many seconds.
## Also prints the draw calls and triangles of the frame, with and without the people.

func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	root.content_scale_size = Vector2i(1280, 720)
	var main: Main = load("res://main/main.tscn").instantiate()
	root.add_child(main)
	while not main.is_ready_to_play():
		await process_frame
	main.set_process(false)
	main._hud.mode_selected.emit(TrainSim.Mode.EASY)
	main._hud._message.present("", 0.0)
	main._hud.visible = false
	var crowd: Crowd = main._crowd
	main.trip.hour = float(args[1])
	main._set_look()
	for i in range(2, args.size()):
		var name := args[i].replace(":", "_").replace("@", "_")
		if args[i].contains("@"):
			var parts := args[i].split("@")
			var station := int(parts[0])
			main.sim.next_station = station
			main._rig.current = int(parts[1])
			main.sim.doors = TrainSim.Doors.CLOSED
			main.sim.door_fraction = 0.0
			main.sim.speed = 3.0
			main.sim.position_m = main.route.stations[station].stop_m - 12.0
			main._refresh(0.0)
			crowd.update_from(main.sim, 0.02)
			for k in 180:
				crowd.update_from(main.sim, 0.05)
			main.sim.position_m = main.route.stations[station].stop_m
			main.sim.speed = 0.0
			main.sim.doors = TrainSim.Doors.OPEN
			main.sim.door_fraction = 1.0
			main._refresh(0.0)
			for k in roundi(float(parts[2]) * 20.0):
				crowd.update_from(main.sim, 0.05)
		else:
			var parts := args[i].split(":")
			main.sim.doors = TrainSim.Doors.CLOSED
			main.sim.door_fraction = 0.0
			main.sim.position_m = float(parts[0])
			main.sim.next_station = maxi(main.route.next_station_index(float(parts[0])), 0)
			main._rig.current = int(parts[1])
			main._refresh(1.0)
			crowd.update_from(main.sim, 0.02)
		for n in 25 if GraphicsQuality.is_forward_plus() else 3:
			await process_frame
		main._refresh(0.0)
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("%s/%s.png" % [args[0], name])
		var counts := await _count()
		crowd.view.visible = false
		var without := await _count()
		crowd.view.visible = true
		print("%s: %d calls, %d triangles; people %d calls, %d triangles; %d drawn, %d on board, %d waiting" % [name, counts.x, counts.y,
				counts.x - without.x, counts.y - without.y, crowd.view.drawn, crowd.on_board, crowd.waiting_at(main.sim.next_station)])
	quit()


func _count() -> Vector2i:
	for i in 2:
		await process_frame
	await RenderingServer.frame_post_draw
	return Vector2i(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
