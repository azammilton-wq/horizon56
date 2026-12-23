class_name Diagnostics
extends CanvasLayer
## Writes phone details and frame rate to user://log.txt. Tapping the top left
## corner five times shows the frame rate and a button that copies the log.

const LOG_PATH := "user://log.txt"
const MAX_LOG_BYTES := 200 * 1024
const COPY_BYTES := 30 * 1024
const LOG_EVERY := 10.0
const CORNER := Vector2(120.0, 120.0)
const TAPS := 5
const TAP_WINDOW := 3.0

var position_m := 0.0

var _panel: VBoxContainer
var _label: Label
var _copy: Button
var _taps: Array[float] = []
var _frames := 0
var _seconds := 0.0
var _worst := 0.0
var _label_frames := 0
var _label_seconds := 0.0
var _last_usec := 0


func _ready() -> void:
	layer = 100
	_panel = VBoxContainer.new()
	_panel.position = Vector2(240.0, 320.0)
	_panel.visible = false
	add_child(_panel)
	_label = Label.new()
	_label.add_theme_font_override("font", preload("res://ui/hud_style.gd").bold())
	_label.add_theme_font_size_override("font_size", 18)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 6)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(_label)
	_copy = Button.new()
	_copy.text = "Copy log"
	_copy.custom_minimum_size = Vector2(140.0, 48.0)
	_copy.focus_mode = Control.FOCUS_NONE
	_copy.pressed.connect(_copy_log)
	_panel.add_child(_copy)

	note("app started, version %s, Android/OS %s %s" % [
		ProjectSettings.get_setting("application/config/version", "?"),
		OS.get_name(), OS.get_version()])
	note(device_summary())


func _process(_delta: float) -> void:
	# Real time, so the figures stay right if the engine clamps or scales delta.
	var now := Time.get_ticks_usec()
	var frame := (now - _last_usec) / 1000000.0
	var first := _last_usec == 0
	_last_usec = now
	if first:
		return
	_frames += 1
	_seconds += frame
	_worst = maxf(_worst, frame)
	if _seconds >= LOG_EVERY:
		note("fps %.1f, worst frame %.0f ms, draw calls %d, triangles %d, memory %.0f MB, video memory %.0f MB, at %.0f m" % [
			_frames / _seconds, _worst * 1000.0,
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
			OS.get_static_memory_usage() / 1048576.0,
			Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
			position_m])
		_frames = 0
		_seconds = 0.0
		_worst = 0.0
	if _panel.visible:
		_label_frames += 1
		_label_seconds += frame
		if _label_seconds >= 0.5:
			_label.text = "%.0f FPS, %d draw calls, %d triangles\n%s, %s" % [
				_label_frames / _label_seconds,
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
				Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
				GraphicsQuality.NAMES[GraphicsQuality.level()],
				RenderingServer.get_video_adapter_name()]
			_label_frames = 0
			_label_seconds = 0.0


## Starts a new measuring window, so time in the background is not counted.
func reset_window() -> void:
	_last_usec = 0
	_frames = 0
	_seconds = 0.0
	_worst = 0.0


func _input(event: InputEvent) -> void:
	# Android touches also arrive as mouse events, so only the mouse is read here.
	# Not consumed: anything the corner covers keeps working.
	var click := event as InputEventMouseButton
	if click == null or not click.pressed or click.button_index != MOUSE_BUTTON_LEFT:
		return
	if click.position.x > CORNER.x or click.position.y > CORNER.y:
		return
	var now := Time.get_ticks_msec() / 1000.0
	_taps.append(now)
	while _taps[0] < now - TAP_WINDOW:
		_taps.pop_front()
	if _taps.size() >= TAPS:
		_taps.clear()
		_panel.visible = not _panel.visible


func is_shown() -> bool:
	return _panel.visible


static func device_summary() -> String:
	var info := OS.get_memory_info()
	return "device %s, GPU %s (%s), API %s, renderer %s, driver %s, CPU %s x%d, RAM %.0f MB, screen %s, 3D scale %.2f" % [
		OS.get_model_name(),
		RenderingServer.get_video_adapter_name(),
		RenderingServer.get_video_adapter_vendor(),
		RenderingServer.get_video_adapter_api_version(),
		RenderingServer.get_current_rendering_method(),
		RenderingServer.get_current_rendering_driver_name(),
		OS.get_processor_name(), OS.get_processor_count(),
		float(info.get("physical", 0)) / 1048576.0,
		DisplayServer.screen_get_size(),
		(Engine.get_main_loop() as SceneTree).root.scaling_3d_scale]


## Adds one line. When the file is full, the older half is dropped.
static func note(text: String, path: String = LOG_PATH) -> void:
	var line := "%s %s\n" % [Time.get_datetime_string_from_system(false, true), text]
	var file: FileAccess
	if FileAccess.file_exists(path):
		file = FileAccess.open(path, FileAccess.READ_WRITE)
		if file != null and file.get_length() + line.length() > MAX_LOG_BYTES:
			var kept := _tail(file, MAX_LOG_BYTES / 2)
			file.close()
			file = FileAccess.open(path, FileAccess.WRITE)
			if file != null:
				file.store_buffer(kept)
	else:
		file = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return
	file.seek_end()
	file.store_string(line)
	file.close()


static func _tail(file: FileAccess, bytes: int) -> PackedByteArray:
	var start := maxi(file.get_length() - bytes, 0)
	file.seek(start)
	var data := file.get_buffer(bytes)
	if start > 0:
		data = data.slice(data.find(10) + 1)
	return data


func _copy_log() -> void:
	var text := ""
	# The second file is the engine's own log, which holds any script errors.
	for path: String in [LOG_PATH, "user://logs/godot.log"]:
		var file := FileAccess.open(path, FileAccess.READ)
		if file != null:
			text += "--- %s\n%s\n" % [path, _tail(file, COPY_BYTES).get_string_from_utf8()]
	DisplayServer.clipboard_set(text)
	_copy.text = "Copied"
