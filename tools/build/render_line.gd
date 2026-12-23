extends SceneTree
## Saves the start screen and pictures along the line, given as "metres:view".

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
	main._refresh(1.0)
	for i in 12:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(args[0] + "/line_start.png")
	main._hud.mode_selected.emit(TrainSim.Mode.EASY)
	main._hud._message.present("", 0.0)
	for i in range(1, args.size()):
		var parts := args[i].split(":")
		main.sim.position_m = float(parts[0])
		main._rig.current = int(parts[1])
		main._refresh(1.0)
		# Global light and eye adaptation need some frames to settle.
		for n in 25 if GraphicsQuality.is_forward_plus() else 3:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("%s/line_%s_%s.png" % [args[0], parts[0], parts[1]])
	quit()
