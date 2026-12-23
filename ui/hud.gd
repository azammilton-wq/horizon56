class_name Hud
extends CanvasLayer
## Everything drawn over the 3D view: driving controls, trip information and the
## start, pause and finish screens.
##
## Every touch is handled here in _input, so several fingers work at once. A
## finger that starts on a control belongs to the Hud until it is lifted and
## never reaches the camera.

signal go_changed(pressed: bool)
signal brake_changed(pressed: bool)
signal notch_selected(n: int)
signal doors_pressed()
signal horn_changed(pressed: bool)
signal emergency_pressed()
signal camera_pressed()
## Sent by the pause button and by Resume.
signal pause_pressed()
signal restart_pressed()
## Sent when Start is pressed, with the chosen mode.
signal mode_selected(mode: int)
## Sent by "Change mode". That button is hidden while nothing is connected.
signal menu_pressed()

const Style := preload("res://ui/hud_style.gd")
const HudButton := preload("res://ui/hud_button.gd")
const HudLever := preload("res://ui/hud_lever.gd")
const HudTop := preload("res://ui/hud_top.gd")
const HudStopScale := preload("res://ui/hud_stop_scale.gd")
const HudSheet := preload("res://ui/hud_sheet.gd")
const HudMessage := preload("res://ui/hud_message.gd")

enum Screen { START, DRIVING, PAUSED, FINISHED }

const KMH := 3.6
const MARGIN := 18.0
const GAP := 14.0
const LEVER_WIDTH := 190.0
const RIGHT_WIDTH := 164.0
const EMERGENCY_HOLD := 0.4
const MOUSE_ID := -1
const KEY_ID := -1000
const TOLERANCE_EASY := 2.0
const TOLERANCE_REALISTIC := 0.5

## The easy or realistic choice, same numbers as TrainSim.Mode.
var mode := TrainSim.Mode.EASY
var screen := Screen.START
## Seconds driven in this trip. Stands still while paused.
var trip_time := 0.0

var go_button: HudButton
var brake_button: HudButton
var lever: HudLever
var doors_button: HudButton
var horn_button: HudButton
var emergency_button: HudButton
var camera_button: HudButton
var pause_button: HudButton
var easy_button: HudButton
var realistic_button: HudButton
var start_button: HudButton
var resume_button: HudButton
var restart_button: HudButton
var menu_button: HudButton

var _root: Control
var _drive: Control
var _top: HudTop
var _scale: HudStopScale
var _sheet: HudSheet
var _message: HudMessage
## Finger id -> control that owns it, or null when it only touched a panel.
var _owners := {}
var _choice := TrainSim.Mode.EASY
var _insets := Vector4.ZERO
var _insets_fixed := false
var _inset_wait := 0.0
var _was_paused := false
var _near_stop := false
var _sim_notch := 0


func _init() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	_root = Control.new()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	_drive = Control.new()
	_drive.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_drive.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_drive)

	_top = HudTop.new()
	_drive.add_child(_top)
	_scale = HudStopScale.new()
	_scale.visible = false
	_drive.add_child(_scale)
	_build_controls()
	_build_sheet()
	_message = HudMessage.new()
	_root.add_child(_message)

	get_viewport().size_changed.connect(_layout)
	_read_insets()
	_layout()
	_apply_mode()
	_show(Screen.START)


func _build_controls() -> void:
	go_button = _button(_drive, "GO", Style.GREEN, 40, HudButton.Icon.GO)
	go_button.hold_changed.connect(func(down: bool) -> void: go_changed.emit(down))
	brake_button = _button(_drive, "BRAKE", Style.BRAKE_FILL, 40, HudButton.Icon.BRAKE)
	brake_button.hold_changed.connect(func(down: bool) -> void: brake_changed.emit(down))
	lever = HudLever.new()
	lever.notch_selected.connect(func(n: int) -> void: notch_selected.emit(n))
	_drive.add_child(lever)

	doors_button = _button(_drive, "Open doors", Style.PANEL, 24, HudButton.Icon.DOORS)
	doors_button.fired.connect(func() -> void: doors_pressed.emit())
	horn_button = _button(_drive, "Horn", Style.PANEL, 24, HudButton.Icon.HORN)
	horn_button.hold_changed.connect(func(down: bool) -> void: horn_changed.emit(down))
	emergency_button = _button(_drive, "Emergency", Style.RED_FILL, 24, HudButton.Icon.EMERGENCY)
	emergency_button.fired.connect(func() -> void: emergency_pressed.emit())
	camera_button = _button(_drive, "Camera", Style.PANEL, 22, HudButton.Icon.CAMERA)
	camera_button.fired.connect(func() -> void: camera_pressed.emit())
	pause_button = _button(_drive, "Pause", Style.PANEL, 22, HudButton.Icon.PAUSE)
	pause_button.fire = HudButton.Fire.ON_RELEASE
	pause_button.fired.connect(func() -> void: pause_pressed.emit())


func _build_sheet() -> void:
	_sheet = HudSheet.new()
	_sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_sheet)
	easy_button = _button(_sheet, "Easy", Style.SOLID, 36)
	easy_button.detail = "Go and brake buttons"
	easy_button.fired.connect(_choose.bind(TrainSim.Mode.EASY))
	realistic_button = _button(_sheet, "Realistic", Style.SOLID, 36)
	realistic_button.detail = "Power and brake lever"
	realistic_button.fired.connect(_choose.bind(TrainSim.Mode.REALISTIC))
	start_button = _button(_sheet, "Start", Style.GREEN, 38)
	start_button.fired.connect(_on_start)
	resume_button = _button(_sheet, "Resume", Style.GREEN, 32)
	resume_button.fired.connect(func() -> void: pause_pressed.emit())
	restart_button = _button(_sheet, "Restart", Style.SOLID, 32)
	restart_button.fired.connect(_on_restart)
	menu_button = _button(_sheet, "Change mode", Style.SOLID, 28)
	menu_button.fired.connect(func() -> void: menu_pressed.emit())
	for b: HudButton in [easy_button, realistic_button, start_button, resume_button, restart_button, menu_button]:
		b.fire = HudButton.Fire.ON_RELEASE
	_choose(_choice)


func _button(parent: Control, text: String, fill: Color, font_size: int, icon: HudButton.Icon = HudButton.Icon.NONE) -> HudButton:
	var b := HudButton.new()
	b.label = text
	b.fill = fill
	b.font_size = font_size
	b.icon = icon
	parent.add_child(b)
	return b


# --- What the game calls ---------------------------------------------------

## Sets up the controls for a new trip and resets the trip clock.
func set_mode(new_mode: int) -> void:
	mode = new_mode as TrainSim.Mode
	trip_time = 0.0
	_choose(new_mode)
	release_all()
	lever.show_notch(0)
	_sim_notch = 0
	_apply_mode()


func update_from(sim: TrainSim, route: RouteData) -> void:
	var limit := route.speed_limit_at(sim.position_m)
	var kmh := absf(sim.speed) * KMH
	var limit_kmh := limit * KMH
	_top.speed_text = "%d" % roundi(kmh)
	_top.limit_text = "%d" % roundi(limit_kmh)
	_top.over = kmh > limit_kmh + 0.5
	_top.speed_color = Style.RED if _top.over else (Style.AMBER if kmh > limit_kmh - 3.0 else Style.WHITE)
	_top.hint_text = _limit_hint(sim, route, limit)
	_top.drive_text = _drive_state(sim)

	var index := sim.next_station
	var known := index >= 0 and index < route.stations.size()
	var to_stop := sim.distance_to_stop() if known else 0.0
	_top.station_label = "Next station" if sim.doors == TrainSim.Doors.CLOSED else "At station"
	_top.station_text = str(route.stations[index]["name_en"]) if known else "End of line"
	_top.distance_text = format_distance(to_stop) if known else ""

	# A little slack on the way out stops the scale from flickering.
	_near_stop = known and sim.doors == TrainSim.Doors.CLOSED and to_stop <= (20.5 if _near_stop else 20.0) and to_stop > -HudStopScale.PAST - 1.0
	_scale.visible = _near_stop
	if _near_stop:
		_scale.distance = to_stop

	var can_open := sim.can_open_doors()
	var ready := can_open or sim.can_close_doors()
	match sim.doors:
		TrainSim.Doors.OPENING:
			_set_doors("Doors opening", Style.AMBER, "Close doors")
		TrainSim.Doors.OPEN:
			var wait := ceili(sim.dwell_left())
			_set_doors("Doors open" if wait <= 0 else "Doors open, close in %d s" % wait, Style.MINT, "Close doors")
		TrainSim.Doors.CLOSING:
			_set_doors("Doors closing", Style.AMBER, "Open doors")
		_:
			_set_doors("Ready to open doors" if can_open else "Doors closed", Style.MINT if can_open else Style.MUTED, "Open doors")
	doors_button.fill = Style.GREEN if ready else Style.PANEL
	doors_button.border = Style.MINT if ready else Color(1, 1, 1, 0.28)
	# Only a change made by the train moves the lever. After an emergency stop
	# the player can then move it back while the brake is still on.
	if sim.notch != _sim_notch:
		_sim_notch = sim.notch
		lever.show_notch(sim.notch)
	_show_clock()
	_top.refresh()


func show_message(text: String, seconds: float = 2.5) -> void:
	_message.present(text, seconds)


func show_start() -> void:
	trip_time = 0.0
	_message.present("", 0.0)
	_show(Screen.START)


func show_paused(on: bool) -> void:
	_show(Screen.PAUSED if on else Screen.DRIVING)


## `stops` holds one Dictionary per stop: name, error_m (positive is past the
## mark) and missed.
func show_finished(stops: Array) -> void:
	_sheet.stops = stops.duplicate(true)
	_sheet.tolerance = _tolerance()
	_message.present("", 0.0)
	_show(Screen.FINISHED)


## Lets go of every held control. Called on pause, focus loss and screen changes.
func release_all() -> void:
	for b: HudButton in _buttons():
		b.let_go()
	lever.let_go()
	# Fingers still on the glass keep belonging to the Hud but do nothing.
	for id: int in _owners.keys():
		_owners[id] = null


## Fixes the space kept free at each edge, in screen units of this viewport.
## Used by tests; on a phone the cutout is read from the system.
func set_safe_insets(left: float, top: float, right: float, bottom: float) -> void:
	_insets = Vector4(left, top, right, bottom)
	_insets_fixed = true
	_layout()


static func format_distance(m: float) -> String:
	if m < -0.005:
		return "%.2f m past" % -m
	if m < 20.0:
		return "%.2f m" % maxf(m, 0.0)
	if m < 1000.0:
		return "%d m" % roundi(m)
	return "%.2f km" % (m / 1000.0)


static func format_clock(seconds: float) -> String:
	var s := int(seconds)
	return "%d:%02d" % [s / 60, s % 60]


# --- State -----------------------------------------------------------------

func _process(delta: float) -> void:
	var paused := get_tree().paused
	if paused and not _was_paused:
		release_all()
	_was_paused = paused
	if screen == Screen.DRIVING and not paused:
		trip_time += delta
	# Turning the phone upside down moves the cutout without any resize signal.
	_inset_wait += delta
	if _inset_wait > 0.5:
		_inset_wait = 0.0
		if _read_insets():
			_layout()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			if is_node_ready():
				release_all()
				# The system may never report these fingers being lifted.
				_owners.clear()


func _show(new_screen: Screen) -> void:
	screen = new_screen
	release_all()
	_drive.visible = screen == Screen.DRIVING
	_sheet.visible = screen != Screen.DRIVING
	_message.visible = _message.visible and screen == Screen.DRIVING
	match screen:
		Screen.START: _sheet.kind = HudSheet.Kind.START
		Screen.PAUSED: _sheet.kind = HudSheet.Kind.PAUSE
		Screen.FINISHED: _sheet.kind = HudSheet.Kind.FINISH
	var menu := menu_pressed.get_connections().size() > 0
	easy_button.visible = screen == Screen.START
	realistic_button.visible = screen == Screen.START
	start_button.visible = screen == Screen.START
	resume_button.visible = screen == Screen.PAUSED
	restart_button.visible = screen == Screen.PAUSED or screen == Screen.FINISHED
	restart_button.fill = Style.GREEN if screen == Screen.FINISHED else Style.SOLID
	menu_button.visible = menu and restart_button.visible
	_layout()
	_sheet.queue_redraw()


func _choose(new_mode: int) -> void:
	_choice = new_mode as TrainSim.Mode
	easy_button.selected = _choice == TrainSim.Mode.EASY
	realistic_button.selected = _choice == TrainSim.Mode.REALISTIC
	easy_button.fill = Style.GREEN if easy_button.selected else Style.SOLID
	realistic_button.fill = Style.GREEN if realistic_button.selected else Style.SOLID


func _on_start() -> void:
	set_mode(_choice)
	_show(Screen.DRIVING)
	mode_selected.emit(_choice)


func _on_restart() -> void:
	trip_time = 0.0
	_show(Screen.DRIVING)
	restart_pressed.emit()


func _apply_mode() -> void:
	var easy := mode == TrainSim.Mode.EASY
	go_button.visible = easy
	brake_button.visible = easy
	lever.visible = not easy
	emergency_button.hold_time = EMERGENCY_HOLD if easy else 0.0
	emergency_button.detail = "Hold" if easy else ""
	_scale.tolerance = _tolerance()
	_layout()


func _tolerance() -> float:
	return TOLERANCE_EASY if mode == TrainSim.Mode.EASY else TOLERANCE_REALISTIC


func _set_doors(text: String, color: Color, action: String) -> void:
	_top.door_text = text
	_top.door_color = color
	doors_button.label = action


func _show_clock() -> void:
	_top.clock_text = format_clock(trip_time)


func _drive_state(sim: TrainSim) -> String:
	if sim.notch <= -5:
		if sim.speed == 0.0 and sim.mode == TrainSim.Mode.REALISTIC and not sim.trip_finished:
			return "Move lever to 0"
		return "Emergency brake"
	if sim.mode == TrainSim.Mode.EASY:
		if sim.help_active and sim.notch < 0:
			return "Auto brake"
		return "Braking" if sim.notch < 0 else ("Power" if sim.notch > 0 else "Coasting")
	if sim.notch == 0:
		return "Coasting"
	return ("Power %d" if sim.notch > 0 else "Brake %d") % absi(sim.notch)


## Warns about a lower limit ahead, from a little before braking has to start.
func _limit_hint(sim: TrainSim, route: RouteData, limit: float) -> String:
	var next := route.next_limit_change(sim.position_m)
	if next.is_empty() or float(next["limit"]) >= limit:
		return ""
	var away := float(next["at_m"]) - sim.position_m
	if away <= 0.0 or away > 400.0:
		return ""
	return "%d in %d m" % [roundi(float(next["limit"]) * KMH), int(ceilf(away / 10.0) * 10.0)]


# --- Layout ----------------------------------------------------------------

func _buttons() -> Array[HudButton]:
	return [go_button, brake_button, doors_button, horn_button, emergency_button, camera_button, pause_button,
			easy_button, realistic_button, start_button, resume_button, restart_button, menu_button]


## The area clear of cutouts and rounded corners.
func safe_rect() -> Rect2:
	var view := get_viewport().get_visible_rect().size
	var left := maxf(MARGIN, _insets.x + 6.0)
	var top := maxf(MARGIN, _insets.y + 6.0)
	return Rect2(left, top, view.x - left - maxf(MARGIN, _insets.z + 6.0), view.y - top - maxf(MARGIN, _insets.w + 6.0))


func _read_insets() -> bool:
	if _insets_fixed or not OS.has_feature("mobile"):
		return false
	var window := Vector2(DisplayServer.window_get_size())
	var safe := Rect2(DisplayServer.get_display_safe_area())
	if window.x <= 0.0 or window.y <= 0.0 or safe.size.x <= 0.0 or safe.size.y <= 0.0:
		return false
	var k := get_viewport().get_visible_rect().size / window
	var found := Vector4(safe.position.x * k.x, safe.position.y * k.y,
			(window.x - safe.end.x) * k.x, (window.y - safe.end.y) * k.y)
	# A phone cutout is never this deep; a wrong report must not hide controls.
	found = found.clamp(Vector4.ZERO, Vector4(140, 60, 140, 60))
	if found.is_equal_approx(_insets):
		return false
	_insets = found
	return true


func _place(c: Control, r: Rect2) -> void:
	c.position = r.position
	c.size = r.size
	c.queue_redraw()


func _layout() -> void:
	if _root == null or _message == null:
		return
	var s := safe_rect()
	var right_x := s.end.x - RIGHT_WIDTH

	# Right side, bottom to top: the most used control is nearest the thumb.
	_place(pause_button, Rect2(s.end.x - Style.MIN_TOUCH, s.position.y, Style.MIN_TOUCH, Style.MIN_TOUCH))
	var column: Array[HudButton] = [doors_button, horn_button, camera_button, emergency_button]
	var wanted: Array[float] = [164.0, 128.0, 108.0, 116.0]
	var room := s.size.y - Style.MIN_TOUCH - GAP * 4.0
	var total := 0.0
	for h in wanted:
		total += h
	var shrink := clampf((room - Style.MIN_TOUCH * 4.0) / (total - Style.MIN_TOUCH * 4.0), 0.0, 1.0)
	var y := s.end.y
	for i in column.size():
		var h := lerpf(Style.MIN_TOUCH, wanted[i], shrink)
		_place(column[i], Rect2(right_x, y - h, RIGHT_WIDTH, h))
		y -= h + GAP

	# Left side.
	_place(brake_button, Rect2(s.position.x, s.end.y - 200, 210, 200))
	_place(go_button, Rect2(s.position.x, s.end.y - 200 - 18 - 200, 210, 200))
	_place(lever, Rect2(s.position.x, s.position.y, LEVER_WIDTH, s.size.y))

	# Top strip between the left column and the pause button.
	var top_x := s.position.x
	if mode == TrainSim.Mode.REALISTIC:
		top_x += LEVER_WIDTH + GAP
	var top_w := pause_button.position.x - GAP - top_x
	_place(_top, Rect2(top_x, s.position.y, top_w, HudTop.HEIGHT))
	var mid_x := s.position.x + 210 + GAP
	var mid_w := right_x - GAP - mid_x
	var scale_w := minf(620.0, mid_w)
	_place(_scale, Rect2(mid_x + (mid_w - scale_w) * 0.5, s.position.y + HudTop.HEIGHT + GAP, scale_w, 92))
	_place(_message, Rect2(mid_x, s.position.y + HudTop.HEIGHT + GAP * 2 + 92, mid_w, 60))

	# Sheets.
	_sheet.safe = s
	_sheet.queue_redraw()
	var c := s.get_center()
	_place(easy_button, Rect2(c.x - 350, c.y - 70, 340, 160))
	_place(realistic_button, Rect2(c.x + 10, c.y - 70, 340, 160))
	_place(start_button, Rect2(c.x - 170, c.y + 126, 340, 120))
	var row: Array[HudButton] = []
	for b: HudButton in [resume_button, restart_button, menu_button]:
		if b.visible:
			row.append(b)
	var w := 260.0
	var x := c.x - (w * row.size() + 20.0 * (row.size() - 1)) * 0.5
	var row_y := c.y - 60 if screen == Screen.PAUSED else s.end.y - Style.MIN_TOUCH
	for b in row:
		_place(b, Rect2(x, row_y, w, 120.0 if screen == Screen.PAUSED else Style.MIN_TOUCH))
		x += w + 20.0


# --- Touch, mouse and keys -------------------------------------------------

func _input(event: InputEvent) -> void:
	var used := false
	if event is InputEventScreenTouch and event.device != InputEvent.DEVICE_ID_EMULATION:
		if event.pressed:
			used = _down(event.index, event.position)
		else:
			used = _up(event.index, event.position, event.canceled)
	elif event is InputEventScreenDrag and event.device != InputEvent.DEVICE_ID_EMULATION:
		used = _move(event.index, event.position)
	elif event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				used = _down(MOUSE_ID, event.position)
			else:
				used = _up(MOUSE_ID, event.position, event.canceled)
		else:
			used = screen != Screen.DRIVING
	elif event is InputEventMouseMotion and event.device != InputEvent.DEVICE_ID_EMULATION:
		used = _move(MOUSE_ID, event.position)
	elif event is InputEventKey and not event.echo:
		used = _key(event)
	if used:
		get_viewport().set_input_as_handled()


func _down(id: int, point: Vector2) -> bool:
	if _owners.has(id):
		# The end of this finger's last touch was never reported.
		_up(id, point, true)
	var target := _control_at(point)
	if target != null:
		_owners[id] = target
		target.call(&"finger_down", id, point)
		return true
	if screen != Screen.DRIVING or _on_panel(point):
		_owners[id] = null
		return true
	return false


func _move(id: int, point: Vector2) -> bool:
	if not _owners.has(id):
		return false
	if _owners[id] != null:
		_owners[id].call(&"finger_move", id, point)
	return true


func _up(id: int, point: Vector2, cancelled: bool) -> bool:
	if not _owners.has(id):
		return false
	var target: Control = _owners[id]
	if target != null and not cancelled:
		target.call(&"finger_move", id, point)
	# The move may have changed the screen, which takes the control away.
	target = _owners.get(id)
	_owners.erase(id)
	if target != null:
		target.call(&"finger_up", id, cancelled)
	return true


func _control_at(point: Vector2) -> Control:
	if lever.hit(point):
		return lever
	for b in _buttons():
		if b.hit(point):
			return b
	return null


func _on_panel(point: Vector2) -> bool:
	if _scale.visible and _scale.get_global_rect().has_point(point):
		return true
	for r in _top.panels():
		if Rect2(_top.global_position + r.position, r.size).has_point(point):
			return true
	return false


func _key(event: InputEventKey) -> bool:
	var code := event.keycode if event.keycode != KEY_NONE else event.physical_keycode
	var id := KEY_ID - int(code)
	if not event.pressed:
		return _up_key(id)
	match code:
		KEY_W, KEY_UP:
			if screen == Screen.DRIVING and mode == TrainSim.Mode.REALISTIC:
				lever.nudge(1)
				return true
			return _press_key(id, go_button)
		KEY_S, KEY_DOWN:
			if screen == Screen.DRIVING and mode == TrainSim.Mode.REALISTIC:
				lever.nudge(-1)
				return true
			return _press_key(id, brake_button)
		KEY_E:
			return _press_key(id, doors_button)
		KEY_H:
			return _press_key(id, horn_button)
		KEY_X:
			return _press_key(id, emergency_button)
		KEY_C:
			return _press_key(id, camera_button)
		KEY_1:
			return _press_key(id, easy_button)
		KEY_2:
			return _press_key(id, realistic_button)
		KEY_ESCAPE, KEY_P:
			return _press_key(id, resume_button if screen == Screen.PAUSED else pause_button)
		KEY_R:
			return _press_key(id, restart_button)
		KEY_ENTER, KEY_KP_ENTER:
			match screen:
				Screen.START: return _press_key(id, start_button)
				Screen.PAUSED: return _press_key(id, resume_button)
				Screen.FINISHED: return _press_key(id, restart_button)
	return false


func _press_key(id: int, button: HudButton) -> bool:
	if not button.is_visible_in_tree():
		return false
	_owners[id] = button
	button.finger_down(id, button.get_global_rect().get_center())
	return true


func _up_key(id: int) -> bool:
	if not _owners.has(id):
		return false
	var button: Control = _owners[id]
	_owners.erase(id)
	if button != null:
		button.call(&"finger_up", id, false)
	return true
