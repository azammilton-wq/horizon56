class_name Hud
extends CanvasLayer
## Everything drawn over the 3D view. While driving: the driver's desk along the
## bottom, the line diagram along the top and the stopping ruler near a stop.
## Otherwise: the station board, the departure list and the printed forms.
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
## Sent when a graphics level is chosen, after the restart notice if it needs one.
signal graphics_selected(level: int)

const Style := preload("res://ui/hud_style.gd")
const HudButton := preload("res://ui/hud_button.gd")
const HudLever := preload("res://ui/hud_lever.gd")
const HudLine := preload("res://ui/hud_line.gd")
const HudRuler := preload("res://ui/hud_ruler.gd")
const HudGauge := preload("res://ui/hud_gauge.gd")
const HudDesk := preload("res://ui/hud_desk.gd")
const HudSheet := preload("res://ui/hud_sheet.gd")
const HudMessage := preload("res://ui/hud_message.gd")
const HudCredits := preload("res://ui/hud_credits.gd")

enum Screen { START, DRIVING, PAUSED, FINISHED, GRAPHICS, CREDITS }

const KMH := 3.6
const MARGIN := 18.0
## Desk above the bottom margin. With the line diagram it leaves 65% of a
## 720 unit high screen for the view.
const DESK_HEIGHT := 172.0
const EMERGENCY_HOLD := 0.4
const MOUSE_ID := -1
const KEY_ID := -1000
const TOLERANCE_EASY := 2.0
const TOLERANCE_REALISTIC := 0.5
const LEVELS := 4

## The easy or realistic choice, same numbers as TrainSim.Mode.
var mode := TrainSim.Mode.EASY
var screen := Screen.START
## Seconds driven in this trip. Stands still while paused.
var trip_time := 0.0
## Timetable for the duty card. Without it the card shows only the time.
var score: TripScore

var go_button: HudButton
var brake_button: HudButton
var lever: HudLever
## OPEN. The keyboard and close_button use the same signal.
var doors_button: HudButton
var close_button: HudButton
var horn_button: HudButton
var emergency_button: HudButton
var camera_button: HudButton
var pause_button: HudButton
var easy_button: HudButton
var realistic_button: HudButton
var start_button: HudButton
var graphics_button: HudButton
var credits_button: HudButton
var resume_button: HudButton
var restart_button: HudButton
var menu_button: HudButton
var level_buttons: Array[HudButton] = []
var confirm_button: HudButton
var back_button: HudButton

var _root: Control
var _drive: Control
var _desk: HudDesk
var _gauge: HudGauge
var _line: HudLine
var _ruler: HudRuler
var _sheet: HudSheet
var _credits: HudCredits
var _message: HudMessage

var _owners := {}
var _choice := TrainSim.Mode.EASY
var _insets := Vector4.ZERO
var _insets_fixed := false
var _inset_wait := 0.0
var _was_paused := false
var _near_stop := false
var _sim_notch := 0
var _doors := TrainSim.Doors.CLOSED
var _back_to := Screen.START
var _wanted_level := -1


func _init() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	_root = _holder(self)
	_drive = _holder(_root)
	_desk = HudDesk.new()
	_desk.set_anchors_preset(Control.PRESET_FULL_RECT)
	_drive.add_child(_desk)
	_gauge = HudGauge.new()
	_drive.add_child(_gauge)
	_line = HudLine.new()
	_drive.add_child(_line)
	_ruler = HudRuler.new()
	_ruler.visible = false
	_drive.add_child(_ruler)
	_build_controls()
	_build_sheet()
	_message = HudMessage.new()
	_drive.add_child(_message)

	get_viewport().size_changed.connect(_layout)
	_read_insets()
	_layout()
	_apply_mode()
	_show(Screen.START)


func _holder(parent: Node) -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	parent.add_child(c)
	return c


func _build_controls() -> void:
	go_button = _control("GO", "go")
	go_button.cap_text = "GO"
	go_button.cap_size = 46
	go_button.cap_rise = Vector2(13, 6)
	go_button.hold_changed.connect(func(down: bool) -> void: go_changed.emit(down))
	brake_button = _control("BRAKE", "brake")
	brake_button.cap_text = "BRAKE"
	brake_button.cap_size = 36
	brake_button.cap_ink = Style.INK
	brake_button.cap_rise = Vector2(12, 6)
	brake_button.hold_changed.connect(func(down: bool) -> void: brake_changed.emit(down))
	lever = HudLever.new()
	lever.notch_selected.connect(func(n: int) -> void: notch_selected.emit(n))
	_drive.add_child(lever)

	doors_button = _control("Open doors", "open")
	doors_button.cap_text = "OPEN"
	doors_button.cap_size = 24
	doors_button.cap_rise = Vector2(8, 3)
	doors_button.has_lamp = true
	doors_button.fired.connect(func() -> void:
		if _doors == TrainSim.Doors.CLOSED:
			doors_pressed.emit())
	close_button = _control("Close doors", "close")
	close_button.cap_text = "CLOSE"
	close_button.cap_size = 23
	close_button.cap_ink = Style.INK
	close_button.cap_rise = Vector2(8, 3)
	close_button.has_lamp = true
	close_button.fired.connect(func() -> void:
		if _doors != TrainSim.Doors.CLOSED:
			doors_pressed.emit())
	horn_button = _control("Horn", "horn")
	horn_button.plate_text = "HORN"
	horn_button.hold_changed.connect(func(down: bool) -> void: horn_changed.emit(down))
	emergency_button = _control("Emergency", "stop")
	emergency_button.plate_fill = Style.RED
	emergency_button.plate_ink = Color.WHITE
	emergency_button.fired.connect(func() -> void: emergency_pressed.emit())
	emergency_button.too_short.connect(func() -> void: show_message("Hold the button for the emergency brake"))
	camera_button = _control("View", "small")
	camera_button.plate_text = "VIEW"
	camera_button.fired.connect(func() -> void: camera_pressed.emit())
	pause_button = _control("Pause", "")
	pause_button.look = HudButton.Look.MARK
	pause_button.fire = HudButton.Fire.ON_RELEASE
	pause_button.hold_changed.connect(func(down: bool) -> void: _line.pause_held = down)
	pause_button.fired.connect(func() -> void: pause_pressed.emit())


func _build_sheet() -> void:
	_sheet = HudSheet.new()
	_sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_sheet)
	_credits = HudCredits.new()
	_root.add_child(_credits)
	easy_button = _row("Easy", _choose.bind(TrainSim.Mode.EASY))
	realistic_button = _row("Realistic", _choose.bind(TrainSim.Mode.REALISTIC))
	start_button = _row("Start", _on_start, true)
	graphics_button = _row("Graphics", func() -> void: _open(Screen.GRAPHICS))
	credits_button = _row("Credits", func() -> void: _open(Screen.CREDITS))
	resume_button = _row("Resume", func() -> void: pause_pressed.emit(), true)
	restart_button = _row("Start again", _on_restart)
	menu_button = _row("Change mode", func() -> void: menu_pressed.emit())
	var notes: Array[String] = ["For weak phones", "Better colours and smooth edges", "Shadows and glow", "Everything on. For strong phones only"]
	for i in LEVELS:
		var b := _row(GraphicsQuality.NAMES[i], _on_level.bind(i))
		b.note = notes[i]
		b.can_select = true
		level_buttons.append(b)
	easy_button.can_select = true
	realistic_button.can_select = true
	confirm_button = _row("Close the game", _on_confirm, true)
	back_button = _row("Back", _on_back)
	_choose(_choice)


func _control(text: String, art: String) -> HudButton:
	var b := HudButton.new()
	b.label = text
	b.art = art
	_drive.add_child(b)
	return b


func _row(text: String, action: Callable, solid := false) -> HudButton:
	var b := HudButton.new()
	b.label = text
	b.look = HudButton.Look.SOLID if solid else HudButton.Look.ROW
	b.fire = HudButton.Fire.ON_RELEASE
	b.fired.connect(action)
	_root.add_child(b)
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
	if _line.names.is_empty():
		for station in route.stations:
			_line.names.append(str(station["name_en"]))
	var limit := route.speed_limit_at(sim.position_m) * KMH
	var kmh := absf(sim.speed) * KMH
	var over := kmh > limit + 0.5
	_gauge.show_speed(kmh, limit, _lower_limit_ahead(sim, route, limit), over)

	var index := sim.next_station
	var known := index >= 0 and index < route.stations.size()
	var to_stop := sim.distance_to_stop() if known else 0.0
	_doors = sim.doors
	var standing := sim.doors != TrainSim.Doors.CLOSED
	_line.station_label = "At station" if standing else "Next station"
	_line.station_text = str(route.stations[index]["name_en"]) if known else "End of line"
	_line.distance_text = format_distance(to_stop) if known and not standing else ""
	_line.train_at = _place_on_line(sim.position_m, route)
	_line.refresh()

	# A little slack on the way out stops the ruler from flickering.
	_near_stop = known and not standing and to_stop <= (20.5 if _near_stop else 20.0) and to_stop > -HudRuler.PAST - 1.0
	_ruler.visible = _near_stop
	if _near_stop:
		_ruler.distance = to_stop

	doors_button.lamp_on = sim.can_open_doors()
	close_button.lamp_on = sim.can_close_doors()
	_desk.set_lamps([sim.doors == TrainSim.Doors.CLOSED, sim.help_active and sim.notch < 0, over, sim.notch <= -5])
	# Only a change made by the train moves the lever. After an emergency stop
	# the player can then move it back while the brake is still on.
	if sim.notch != _sim_notch:
		_sim_notch = sim.notch
		lever.show_notch(sim.notch)
	_show_clock(index if known else -1)


## `stars` from 0 to 5 are printed after the text, -1 for none.
func show_message(text: String, seconds: float = 2.5, stars: int = -1) -> void:
	_message.present(text, seconds, stars)


func show_start() -> void:
	trip_time = 0.0
	_message.present("", 0.0)
	easy_button.note = _best_text(TrainSim.Mode.EASY)
	realistic_button.note = _best_text(TrainSim.Mode.REALISTIC)
	_show(Screen.START)


func show_paused(on: bool) -> void:
	_show(Screen.PAUSED if on else Screen.DRIVING)


## `stops` holds one Dictionary per stop: name, error_m (positive is past the
## mark) and missed, and from TripScore also due, actual, late_s and stars.
## `summary` holds points, stars, verdict, best and new_best.
func show_finished(stops: Array, summary: Dictionary = {}) -> void:
	_sheet.stops = stops.duplicate(true)
	_sheet.summary = summary
	_sheet.mode_name = "Easy" if mode == TrainSim.Mode.EASY else "Realistic"
	_message.present("", 0.0)
	_show(Screen.FINISHED)


## Marks the graphics level in use.
func show_level(level: int) -> void:
	for i in level_buttons.size():
		level_buttons[i].selected = i == level
	graphics_button.note = GraphicsQuality.NAMES[level]


## Lets go of every held control. Called on pause, focus loss and screen changes.
func release_all() -> void:
	for b: HudButton in _buttons():
		b.let_go()
	lever.let_go()
	_credits.let_go()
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
	if m < -0.05:
		return "%.1f m past" % -m
	if m < 20.0:
		return "%.1f m" % maxf(m, 0.0)
	if m < 1000.0:
		return "%d m" % roundi(m)
	return "%.2f km" % (m / 1000.0)


## Back button of the phone. Returns true when a sheet over another was closed.
func go_back() -> bool:
	if screen != Screen.GRAPHICS and screen != Screen.CREDITS:
		return false
	_on_back()
	return true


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
	_wanted_level = -1
	_sheet.notice = ""
	_refresh_screen()


func _refresh_screen() -> void:
	_drive.visible = screen == Screen.DRIVING
	_sheet.visible = screen != Screen.DRIVING
	_credits.visible = screen == Screen.CREDITS
	_sheet.screen = int(screen) as HudSheet.Kind
	var menu := menu_pressed.get_connections().size() > 0
	easy_button.visible = screen == Screen.START
	realistic_button.visible = screen == Screen.START
	start_button.visible = screen == Screen.START
	credits_button.visible = screen == Screen.START
	graphics_button.visible = screen == Screen.START or screen == Screen.PAUSED
	resume_button.visible = screen == Screen.PAUSED
	restart_button.visible = screen == Screen.PAUSED or screen == Screen.FINISHED
	restart_button.look = HudButton.Look.SOLID if screen == Screen.FINISHED else HudButton.Look.ROW
	menu_button.visible = menu and restart_button.visible
	for b in level_buttons:
		b.visible = screen == Screen.GRAPHICS and _wanted_level < 0
	confirm_button.visible = screen == Screen.GRAPHICS and _wanted_level >= 0
	back_button.visible = screen == Screen.GRAPHICS or screen == Screen.CREDITS
	_layout()


func _open(new_screen: Screen) -> void:
	_back_to = screen
	_show(new_screen)


func _on_back() -> void:
	if screen == Screen.GRAPHICS and _wanted_level >= 0:
		_show(Screen.GRAPHICS)
	else:
		_show(_back_to)


func _on_level(level: int) -> void:
	if level_buttons[level].selected:
		return
	# Moving to or from Ultra changes the renderer, which happens at start-up.
	if (level == GraphicsQuality.Level.ULTRA) == GraphicsQuality.is_forward_plus():
		graphics_selected.emit(level)
		return
	_wanted_level = level
	if level == GraphicsQuality.Level.ULTRA:
		_sheet.notice = "Ultra needs a strong phone.\n\nThe game closes now. Open it again to use Ultra.\n\nIf the game no longer opens, clear its data in the Android settings: Apps, Metro Chalok, Storage, Clear data. This also clears your best results."
	else:
		_sheet.notice = "The game closes now. Open it again to use %s." % GraphicsQuality.NAMES[level]
	_refresh_screen()


func _on_confirm() -> void:
	if _wanted_level >= 0:
		graphics_selected.emit(_wanted_level)


func _choose(new_mode: int) -> void:
	_choice = new_mode as TrainSim.Mode
	easy_button.selected = _choice == TrainSim.Mode.EASY
	realistic_button.selected = _choice == TrainSim.Mode.REALISTIC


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
	emergency_button.plate_text = "EMERGENCY"
	_ruler.tolerance = TOLERANCE_EASY if easy else TOLERANCE_REALISTIC
	_layout()


func _show_clock(index: int) -> void:
	var now := score.time if score != null else trip_time
	_desk.now_text = TripScore.clock(now)
	_sheet.held_text = "%s %s, %s" % ["At" if _doors != TrainSim.Doors.CLOSED else "On the way to", _line.station_text, _desk.now_text]
	var standing := _doors != TrainSim.Doors.CLOSED
	_desk.due_label = "Leave" if standing else "Due"
	if score != null and index >= 0:
		_desk.due_text = TripScore.clock(score.leave(index) if standing else score.due(index))
	else:
		_desk.due_text = "--:--:--"


func _best_text(for_mode: int) -> String:
	var controls := "GO and BRAKE, with braking help" if for_mode == TrainSim.Mode.EASY else "Master controller, no help"
	var best := TripScore.best(for_mode)
	return controls if best < 0.0 else "%s. Best %d" % [controls, roundi(best)]


func _place_on_line(m: float, route: RouteData) -> float:
	var last := route.stations.size() - 1
	for i in range(1, last + 1):
		var to: float = route.stations[i]["stop_m"]
		if m < to:
			var from: float = route.stations[i - 1]["stop_m"]
			return i - 1 + clampf((m - from) / (to - from), 0.0, 1.0)
	return last


## A lower limit in km/h that the driver should prepare for now, or 0.
func _lower_limit_ahead(sim: TrainSim, route: RouteData, limit: float) -> float:
	var next := route.next_limit_change(sim.position_m)
	if next.is_empty() or float(next["limit"]) * KMH >= limit or float(next["at_m"]) - sim.position_m > 400.0:
		return 0.0
	return float(next["limit"]) * KMH


# --- Layout ----------------------------------------------------------------

func _buttons() -> Array[HudButton]:
	var out: Array[HudButton] = [go_button, brake_button, doors_button, close_button, horn_button, emergency_button,
			camera_button, pause_button, easy_button, realistic_button, start_button, graphics_button, credits_button,
			resume_button, restart_button, menu_button, confirm_button, back_button]
	out.append_array(level_buttons)
	return out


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
	var view := get_viewport().get_visible_rect().size
	var s := safe_rect()
	_layout_desk(view, s)
	_layout_forms(view, s)


func _layout_desk(view: Vector2, s: Rect2) -> void:
	# The strip is flush with the top edge. A cutout at the top pushes it down.
	var strip_y := _insets.y
	_line.left = s.position.x
	_line.right = view.x - s.end.x
	_place(_line, Rect2(0, strip_y, view.x, HudLine.HEIGHT))
	_place(pause_button, Rect2(s.end.x - HudLine.PAUSE_WIDTH, maxf(strip_y, s.position.y), HudLine.PAUSE_WIDTH, Style.MIN_TOUCH))

	var bottom := s.end.y
	var top := bottom - DESK_HEIGHT
	_desk.top = top
	var tight := s.size.x < 1200.0
	var gap := 6.0 if tight else 14.0

	# Left hand: power and brake.
	var left := s.position.x
	var brake_w := 176.0 if tight else 196.0
	brake_button.art_scale = 0.9 if tight else 1.0
	_place(brake_button, Rect2(left, bottom - 158, brake_w, 158))
	_place(go_button, Rect2(left + brake_w + 4, bottom - 166, 164, 166))
	_place(lever, Rect2(left, bottom - HudLever.SIZE.y, HudLever.SIZE.x, HudLever.SIZE.y))
	var left_end := go_button.position.x + go_button.size.x
	_desk.console_top = 0.0
	_desk.console_right = 0.0
	if mode == TrainSim.Mode.REALISTIC:
		left_end = lever.position.x + lever.size.x + 16.0
		_desk.console_top = lever.position.y - 14.0
		_desk.console_right = left_end

	# Right hand, from the edge inwards: the most used control is nearest the thumb.
	var x := s.end.x
	for item: Array in [[close_button, 110.0, 108.0, 0.0], [doors_button, 110.0, 108.0, gap], [horn_button, 110.0, 146.0, gap],
			[emergency_button, 130.0, 160.0, gap], [camera_button, 104.0, 120.0, 0.0]]:
		x -= item[1]
		_place(item[0], Rect2(x, bottom - item[2], item[1], item[2]))
		x -= item[3]
	var right_start := camera_button.position.x
	horn_button.art_at = Vector2(0.5, 0.42)
	emergency_button.art_at = Vector2(0.5, 0.43)
	camera_button.art_at = Vector2(0.5, 0.42)

	# The dial stands in the middle of the desk if it can, with the duty card beside it.
	var room := right_start - left_end
	var card := HudDesk.CARD_WIDTH + 20.0
	_desk.card_shown = room >= HudGauge.DIAMETER + card + 10.0
	var half := HudGauge.DIAMETER * 0.5 + 6.0
	var first := left_end + half + (card if _desk.card_shown else 0.0)
	var gauge := Vector2(clampf(view.x * 0.5, first, maxf(first, right_start - half)), bottom - HudGauge.DIAMETER * 0.5 + 4.0)
	_desk.card = Vector2(gauge.x - half + 6.0 - card, top + 9.0)
	_place(_gauge, Rect2(gauge - Vector2.ONE * HudGauge.DIAMETER * 0.5, Vector2.ONE * HudGauge.DIAMETER))
	_desk.gauge = gauge
	_desk.redraw()

	var ruler_w := minf(700.0, s.size.x - 260.0)
	# The ruler hangs from the line diagram, clear of the track and the real stop mark.
	var y := strip_y + HudLine.HEIGHT
	_place(_ruler, Rect2((view.x - ruler_w) * 0.5, y, ruler_w, HudRuler.HEIGHT))
	_place(_message, Rect2(s.position.x, y + HudRuler.HEIGHT + 12.0, s.size.x, HudMessage.HEIGHT))


func _layout_forms(view: Vector2, s: Rect2) -> void:
	_sheet.safe = s
	var row := Style.MIN_TOUCH
	match screen:
		Screen.START:
			var w := 520.0
			var x := s.position.x + 10.0
			var y := s.end.y - row * 3.0
			_sheet.board = Rect2(x, 0, w, y - 60.0 - 24.0)
			_sheet.paper = Rect2(x, y - 44.0, w, row * 3.0 + 44.0)
			_place(easy_button, Rect2(x, y, w, row))
			_place(realistic_button, Rect2(x, y + row, w, row))
			_place(start_button, Rect2(x, y + row * 2.0, w, row))
			var small := Rect2(s.end.x - 250.0, s.end.y - row * 2.0, 250.0, row)
			_sheet.side = Rect2(small.position, Vector2(small.size.x, row * 2.0))
			_place(graphics_button, small)
			_place(credits_button, Rect2(small.position + Vector2(0, row), small.size))
		Screen.PAUSED:
			var w := 460.0
			var rows: Array[HudButton] = [resume_button, restart_button]
			if menu_button.visible:
				rows.append(menu_button)
			rows.append(graphics_button)
			var h := 92.0 + row * rows.size()
			var at := Vector2(s.get_center().x - w * 0.5, s.get_center().y - h * 0.5)
			_sheet.paper = Rect2(at, Vector2(w, h))
			for i in rows.size():
				_place(rows[i], Rect2(at.x, at.y + 92.0 + i * row, w, row))
		Screen.FINISHED:
			var side := 270.0
			var w := minf(s.size.x - side - 24.0, 1000.0)
			var x := s.position.x + (s.size.x - w - side - 24.0) * 0.5
			_sheet.paper = Rect2(x, s.position.y, w, s.size.y)
			var rows: Array[HudButton] = [restart_button]
			if menu_button.visible:
				rows.append(menu_button)
			_sheet.side = Rect2(x + w + 24.0, s.end.y - row * rows.size(), side, row * rows.size())
			for i in rows.size():
				_place(rows[i], Rect2(_sheet.side.position + Vector2(0, i * row), Vector2(side, row)))
		Screen.GRAPHICS:
			var w := 640.0
			var h := 84.0 + row * (LEVELS + 1)
			var at := Vector2(s.get_center().x - w * 0.5, s.get_center().y - h * 0.5)
			_sheet.paper = Rect2(at, Vector2(w, h))
			for i in LEVELS:
				_place(level_buttons[i], Rect2(at.x, at.y + 84.0 + i * row, w, row))
			_place(confirm_button, Rect2(at.x, at.y + 84.0 + (LEVELS - 1) * row, w, row))
			_place(back_button, Rect2(at.x, at.y + 84.0 + LEVELS * row, w, row))
		Screen.CREDITS:
			var w := minf(s.size.x, 1100.0)
			var paper := Rect2(s.get_center().x - w * 0.5, s.position.y, w, s.size.y)
			_sheet.paper = paper
			_place(_credits, Rect2(paper.position + Vector2(0, 84), Vector2(w, paper.size.y - 84.0 - row)))
			_place(back_button, Rect2(paper.position.x, paper.end.y - row, w, row))
	_sheet.queue_redraw()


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
	if _credits.hit(point):
		return _credits
	return null


func _on_panel(point: Vector2) -> bool:
	return (_ruler.visible and _ruler.get_global_rect().has_point(point)) \
			or _line.get_global_rect().has_point(point) or _desk.covers(point)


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
			return _press_key(id, doors_button if _doors == TrainSim.Doors.CLOSED else close_button)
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
			return _press_key(id, pause_button if screen == Screen.DRIVING else resume_button if screen == Screen.PAUSED else back_button)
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
