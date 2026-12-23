extends SceneTree
## Draws the whole scene at every station and midway between stations, in all
## three views, and checks draw calls and triangles. Needs a real renderer, so
## tests/run_budget.sh starts it; the quick headless tests leave it out.
##
## The limits are for the ULTRA level. Triangles count the camera and the shadow
## passes together: above WARN_TRIANGLES is a warning, above MAX_TRIANGLES fails.
## Draw calls are those of the camera and the display. The shadow passes are also
## printed alone.

const MAX_DRAW_CALLS := 1500
const WARN_TRIANGLES := 1500000
const MAX_TRIANGLES := 4500000

var _main: Main


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	_main = load("res://main/main.tscn").instantiate()
	root.add_child(_main)
	while not _main.is_ready_to_play():
		await process_frame
	_main.set_process(false)
	var ultra := GraphicsQuality.level() == GraphicsQuality.Level.ULTRA
	print("level %s, %s" % [GraphicsQuality.NAMES[GraphicsQuality.level()], RenderingServer.get_current_rendering_method()])
	_main._hud.mode_selected.emit(TrainSim.Mode.EASY)
	var stations := _main.route.stations
	var places := {}
	for i in stations.size():
		places[String(stations[i].name_en)] = float(stations[i].stop_m)
		if i > 0:
			places["before " + String(stations[i].name_en)] = (float(stations[i - 1].stop_m) + float(stations[i].stop_m)) * 0.5
	var most_calls := 0
	var most_triangles := 0
	var bad := 0
	var warned := 0
	var only := OS.get_cmdline_user_args()
	for place: String in places:
		if not only.is_empty() and not place in only:
			continue
		for view in CameraRig.VIEW_COUNT:
			_main.sim.position_m = places[place]
			_main._rig.current = view
			_main._refresh(1.0)
			for i in 2:
				await process_frame
			await RenderingServer.frame_post_draw
			var calls := _count(RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME) \
					+ _count(RenderingServer.VIEWPORT_RENDER_INFO_TYPE_CANVAS, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
			var triangles := _count(RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)
			var shadow_calls := _count(RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
			var shadow_triangles := _count(RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)
			triangles += shadow_triangles
			most_calls = maxi(most_calls, calls)
			most_triangles = maxi(most_triangles, triangles)
			var ok := calls > 0 and calls <= MAX_DRAW_CALLS and triangles <= MAX_TRIANGLES
			bad += int(not ok)
			warned += int(ok and triangles > WARN_TRIANGLES)
			print("%s %s, %s: %d draw calls, %d triangles, of which %d in shadows, with %d more draw calls" % ["FAIL" if not ok else "WARN" if triangles > WARN_TRIANGLES else "PASS", place, ["cab", "outside", "passenger"][view], calls, triangles, shadow_triangles, shadow_calls])
	print("most: %d draw calls, %d triangles, %d failed, %d warnings" % [most_calls, most_triangles, bad, warned])
	if not ultra:
		print("note: measured below ULTRA")
	quit(1 if bad > 0 else 0)


func _count(type: RenderingServer.ViewportRenderInfoType, info: RenderingServer.ViewportRenderInfo) -> int:
	return RenderingServer.viewport_get_render_info(root.get_viewport_rid(), type, info)
