extends SceneTree
## Pictures of single models: -- OUT.png LEVEL name[:clip] ...

const View := preload("res://people/crowd_view.gd")


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var level := int(args[1])
	var world := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.55, 0.58, 0.6)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.72, 0.78, 0.86)
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	world.environment = env
	root.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 155, 0)
	sun.light_energy = 1.0
	root.add_child(sun)
	var view: CrowdView = View.new()
	root.add_child(view)
	view.set_level(level)
	var frames: Array[Transform3D] = []
	frames.resize(View.FRAMES)
	frames.fill(Transform3D.IDENTITY)
	view.set_frames(frames)
	var close := args[0].contains("face")
	var n := 0
	var heads := Vector3.ZERO
	for a in args.slice(2):
		var parts := a.split(":")
		var p := Person.new()
		for i in CrowdCast.PEOPLE.size():
			if CrowdCast.PEOPLE[i].name == parts[0]:
				p.who = i
		p.height = CrowdCast.PEOPLE[p.who].height
		var list: Array = CrowdCast.PEOPLE[p.who].a
		p.tint_a = list[n % list.size()]
		list = CrowdCast.PEOPLE[p.who].b
		p.tint_b = list[(n + 1) % list.size()]
		var clip_name := parts[1] if parts.size() > 1 else "idle"
		p.seated = clip_name.begins_with("sit") and clip_name != "sit_down"
		p.clip = view.clip(clip_name, p.seated)
		p.clip_before = p.clip
		p.phase = float(parts[2]) if parts.size() > 2 else 0.2
		p.seed = 0.35 + 0.05 * n
		p.frame = 6 if not args[0].contains("inside") else 1
		var wide := 0.42 if close else 0.78
		p.at = Vector3((n - (args.size() - 3) / 2.0) * wide, 0, 0)
		if p.frame < 6:
			p.at += Vector3(0, 1.13, 0)
		p.yaw = float(parts[3]) if parts.size() > 3 else 0.0
		if close:
			p.at.y += 1.6 - p.height * 0.93 + (0.52 * p.height - 0.503 if p.seated else 0.0)
		view.show_at(p, 1.0 if parts.size() < 5 else float(parts[4]))
		n += 1
	var camera := Camera3D.new()
	root.add_child(camera)
	var up := 1.13 if args[0].contains("inside") else 0.0
	var far := 1.5 if close else 3.4
	camera.fov = 26 if close else 32
	camera.look_at_from_position(Vector3(0.0, 1.6 + up, -far) if close else Vector3(0.4, 1.4 + up, -far - 0.4 * n), Vector3(0, 1.58 if close else 0.85, 0) + Vector3(0, up, 0))
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(args[0])
	quit()
