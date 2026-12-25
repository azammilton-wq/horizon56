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
## Sent by Start on the free drive form.
signal free_drive_selected(setup: TripSetup)
## Sent when the hour or weather of the scored trip was changed and the form is closed.
signal weather_selected()
## Sent for every change on the settings form, and once more to save it.
signal settings_changed()
signal settings_closed()
## Sent by Start on the sheet of a career level.
signal level_selected(index: int)
signal best_moment_pressed()
## Opens and shuts the switch panel of a realistic trip.
signal cab_pressed()
## The driver goes to the cab at the other end.
signal change_ends_pressed()
## The train goes to the depot from this station instead of to the end of the line.
signal depot_way_pressed()
## After a lap: carry on, or take the train to the depot.
signal lap_chosen(to_depot: bool)
## Ends the shift on the loop, after a lap or from the pause form.
signal shift_end_pressed()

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
const HudScale := preload("res://ui/hud_scale.gd")

enum Screen { START, DRIVING, PAUSED, FINISHED, GRAPHICS, CREDITS, SETTINGS, FREE, WEATHER, ENDED, CAREER, LEVEL, RESULT, DEPOT_START, FAILED, LAP, SHIFT_END }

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
const WEATHERS := 3
## The time of day is set in half hours.
const HOUR_STEP := 0.5
const VOLUME_STEPS := 10
const LEVELS_PER_PAGE := 8

## The easy or realistic choice, same numbers as TrainSim.Mode.
var mode := TrainSim.Mode.EASY
var screen := Screen.START
## Seconds driven in this trip. Stands still while paused.
var trip_time := 0.0
## Timetable for the duty card. Without it the card shows only the time.
var score: TripScore
## The trip being driven. The two below are what the forms are filled in with.
var trip := TripSetup.new()
var scored_setup := TripSetup.new()
var free_setup := TripSetup.new()
var settings: GameSettings: set = _set_settings
## Set by the game. Without it the start screen has no career.
var career: Career: set = _set_career
## The depot can be chosen as the start of a realistic trip.
var depot_offered := false
## There is a recording of the trip that can be played back.
var best_moment_offered := false
## The switch panel lies over the desk, so the lever is put away under it.
var panel_open := false: set = _set_panel_open
## The trip has a switch panel.
var cab_offered := false: set = _set_cab_offered
## The train stands at the turnback mark and the driver may walk to the other cab.
var change_offered := false: set = _set_change_offered
## The train stands where the way to the depot begins, and may take it.
var depot_way_offered := false: set = _set_depot_way_offered
## Set for a trip on the loop: the clock and the timetable of the shift go here.
var on_loop := false
## Where the train is on the whole line, in stations, for the legs that are not
## the southbound line itself. NAN: worked out from the sim.
var line_at := NAN
var northbound := false
## Printed in place of the next station: a turnback mark or the depot.
var stop_label := ""
var stop_text := ""
## The doors stay shut here, whatever the sim allows.
var doors_blocked := false
var other_trains: PackedVector2Array = []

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
var free_button: HudButton
var weather_button: HudButton
var settings_button: HudButton
var fps_buttons: Array[HudButton] = []
var vibration_button: HudButton
var volume_scales: Array[HudScale] = []
var station_scale: HudScale
var hour_scale: HudScale
var weather_buttons: Array[HudButton] = []
var easy_box: HudButton
var realistic_box: HudButton
var free_start_button: HudButton
var level_buttons: Array[HudButton] = []
var confirm_button: HudButton
var back_button: HudButton
var cab_button: HudButton
var career_button: HudButton
var page_button: HudButton
var card_start_button: HudButton
var card_buttons: Array[HudButton] = []
var next_button: HudButton
var retry_button: HudButton
var career_back_button: HudButton
var sheet_button: HudButton
var best_button: HudButton
var depot_button: HudButton
var platform_button: HudButton
var cutscene_button: HudButton
var traffic_button: HudButton
var change_button: HudButton
var depot_way_button: HudButton
var way_buttons: Array[HudButton] = []
var direction_buttons: Array[HudButton] = []
var carry_on_button: HudButton
var to_depot_button: HudButton
var end_shift_button: HudButton
var again_button: HudButton
var lap_sheet_button: HudButton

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
## The screens below the open form.
var _under: Array[Screen] = []
var _wanted_level := -1
var _page := 0
## The level on the open level sheet, and the one of the result sheet.
var _card_level := 0
var _result := {}
var _failed_text := ""
## What the sheets of the loop print, and whether the train can go to the depot.
var _lap := {}
var _depot_open := false
var _route: RouteData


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
	cab_button = _control("Cab", "small")
	cab_button.plate_text = "SWITCHES"
	cab_button.art_scale = 0.7
	cab_button.art_at = Vector2(0.5, 0.4)
	cab_button.visible = false
	cab_button.fired.connect(func() -> void: cab_pressed.emit())
	change_button = _control("CHANGE ENDS", "")
	change_button.look = HudButton.Look.SOLID
	change_button.fire = HudButton.Fire.ON_RELEASE
	change_button.visible = false
	change_button.fired.connect(func() -> void: change_ends_pressed.emit())
	depot_way_button = _control("To the depot", "")
	depot_way_button.look = HudButton.Look.SOLID
	depot_way_button.fire = HudButton.Fire.ON_RELEASE
	depot_way_button.visible = false
	depot_way_button.fired.connect(func() -> void: depot_way_pressed.emit())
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
	free_button = _row("Free drive", func() -> void: _open(Screen.FREE))
	free_button.note = "One way or the loop"
	weather_button = _row("Weather", func() -> void: _open(Screen.WEATHER))
	settings_button = _row("Settings", func() -> void: _open(Screen.SETTINGS))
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
	_build_settings()
	_build_trip_forms()
	_build_career()
	_build_shift()
	confirm_button = _row("Close the game", _on_confirm, true)
	back_button = _row("Back", _on_back)
	settings = GameSettings.new()
	_choose(_choice)


func _build_settings() -> void:
	for i in GameSettings.FPS_CHOICES.size():
		var b := _row("%d FPS" % GameSettings.FPS_CHOICES[i], _on_fps.bind(i))
		b.note = ["Cooler phone", "Smoother"][i]
		b.can_select = true
		b.ruled_right = i == 0
		fps_buttons.append(b)
	vibration_button = _row("Vibration", _on_vibration)
	cutscene_button = _row("Cutscenes", func() -> void:
		settings.cutscenes = not settings.cutscenes
		settings = settings
		settings_changed.emit())
	traffic_button = _row("Other trains", func() -> void:
		settings.traffic = not settings.traffic
		settings = settings
		settings_changed.emit())
	traffic_button.note = "From the next trip on"
	for i in GameSettings.BUSES.size():
		var scale := _scale(["Train", "City", "Announcements", "Music"][i], VOLUME_STEPS)
		scale.changed.connect(_on_volume.bind(i))
		volume_scales.append(scale)


func _build_career() -> void:
	career_button = _row("Career", func() -> void:
		_page = career.furthest() / LEVELS_PER_PAGE
		_open(Screen.CAREER))
	for i in Career.count():
		var b := _row("%d. %s" % [i + 1, Career.LEVELS[i].title], _on_card.bind(i))
		b.font_size = 26
		card_buttons.append(b)
	page_button = _row("More levels", func() -> void:
		_page = (_page + 1) % ceili(Career.count() / float(LEVELS_PER_PAGE))
		_refresh_screen())
	card_start_button = _row("Start", _on_card_start, true)
	next_button = _row("Next level", func() -> void:
		_card_level = _result.next
		_open(Screen.LEVEL), true)
	retry_button = _row("Try again", _on_restart)
	career_back_button = _row("Career", func() -> void:
		_page = _result.level / LEVELS_PER_PAGE
		_open(Screen.CAREER))
	sheet_button = _row("Trip sheet", func() -> void: _open(Screen.FINISHED))
	best_button = _row("Best moment", func() -> void: best_moment_pressed.emit())
	depot_button = _row("Diabari depot", _on_depot.bind(true))
	depot_button.note = "Train dark: start it up and drive out"
	platform_button = _row("Uttara North platform", _on_depot.bind(false))
	platform_button.note = "Train ready at the platform"


func _build_shift() -> void:
	carry_on_button = _row("Carry on", func() -> void: _on_lap_choice(false), true)
	to_depot_button = _row("One more lap, then the depot", func() -> void: _on_lap_choice(true))
	end_shift_button = _row("End the shift", func() -> void: shift_end_pressed.emit())
	again_button = _row("Drive again", _on_restart, true)
	lap_sheet_button = _row("Stops of the last lap", func() -> void: _open(Screen.FINISHED))


func _build_trip_forms() -> void:
	station_scale = _scale("Start from", 1)
	station_scale.is_line = true
	station_scale.changed.connect(func(at: int) -> void:
		free_setup.start_station = at
		_show_trip_form())
	hour_scale = _scale("Time", roundi(24.0 / HOUR_STEP) - 1)
	for h in range(0, 24, 3):
		hour_scale.marks[roundi(h / HOUR_STEP)] = "%02d" % h
	hour_scale.changed.connect(func(at: int) -> void:
		_form_setup().hour = at * HOUR_STEP
		_show_trip_form())
	for i in WEATHERS:
		var b := _row(["Clear", "Rain", "Fog"][i], func() -> void:
			_form_setup().weather = i
			_show_trip_form())
		b.can_select = true
		b.ruled_right = i < WEATHERS - 1
		weather_buttons.append(b)
	for i in 2:
		var way := _row(["One way", "Loop"][i], func() -> void:
			free_setup.loop = i == 1
			_show_trip_form())
		way.can_select = true
		way.ruled_right = i == 0
		way_buttons.append(way)
		var direction := _row(["To Agargaon", "To Uttara North"][i], func() -> void:
			free_setup.northbound = i == 1
			_show_trip_form())
		direction.can_select = true
		direction.ruled_right = i == 0
		direction.font_size = 27
		direction_buttons.append(direction)
	easy_box = _row("Easy", _on_free_mode.bind(TrainSim.Mode.EASY))
	realistic_box = _row("Realistic", _on_free_mode.bind(TrainSim.Mode.REALISTIC))
	easy_box.can_select = true
	easy_box.ruled_right = true
	realistic_box.can_select = true
	free_start_button = _row("Start", _on_free_start, true)
	free_setup.free_drive = true


func _scale(text: String, last: int) -> HudScale:
	var scale := HudScale.new()
	scale.label = text
	scale.last = last
	scale.limit = last
	_root.add_child(scale)
	return scale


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
		show_route(route)
	var limit := route.speed_limit_at(sim.position_m) * KMH
	var kmh := absf(sim.speed) * KMH
	var over := kmh > limit + 0.5
	_gauge.show_speed(kmh, limit, _lower_limit_ahead(sim, route, limit), over)

	var index := sim.next_station
	var known := index >= 0 and index < route.stations.size()
	var to_stop := sim.distance_to_stop() if known else 0.0
	_doors = sim.doors
	var standing := sim.doors != TrainSim.Doors.CLOSED
	_line.station_label = "At station" if standing else stop_label if stop_label != "" else "Next station"
	_line.station_text = stop_text if stop_text != "" else str(route.stations[index]["name_en"]) if known else "End of line"
	_line.distance_text = format_distance(to_stop) if known and not standing else ""
	_line.northbound = northbound
	_line.train_at = place_on_line(sim.position_m, route) if is_nan(line_at) else line_at
	_line.others = other_trains
	_line.refresh()

	# A little slack on the way out stops the ruler from flickering.
	_near_stop = known and not standing and to_stop <= (20.5 if _near_stop else 20.0) and to_stop > -HudRuler.PAST - 1.0
	_ruler.visible = _near_stop
	if _near_stop:
		_ruler.distance = to_stop

	doors_button.lamp_on = sim.can_open_doors() and not doors_blocked
	close_button.lamp_on = sim.can_close_doors()
	_desk.set_lamps([sim.doors == TrainSim.Doors.CLOSED, sim.help_active and sim.notch < 0, over, sim.notch <= -5])
	# Only a change made by the train moves the lever. After an emergency stop
	# the player can then move it back while the brake is still on.
	if sim.notch != _sim_notch:
		_sim_notch = sim.notch
		lever.show_notch(sim.notch)
	_show_clock(index if known else -1)


## Prints the stations on the line diagram and on the free drive form.
func show_route(route: RouteData) -> void:
	_route = route
	_line.names.clear()
	station_scale.marks.clear()
	for station in route.stations:
		station_scale.marks[_line.names.size()] = str(station["name_en"])
		_line.names.append(str(station["name_en"]))
	station_scale.last = route.stations.size() - 1
	station_scale.limit = route.stations.size() - 2
	station_scale.queue_redraw()


## `stars` from 0 to 5 are printed after the text, -1 for none.
func show_message(text: String, seconds: float = 2.5, stars: int = -1) -> void:
	_message.present(text, seconds, stars)


## What the driver has to do next. It stands on the message board whenever there
## is no message, until it changes. Empty takes it away.
func show_duty(text: String) -> void:
	_message.duty = text


## After a lap: `lap` as Shift keeps it, and `best` the best points before it or -1.
func show_lap(lap: Dictionary, stops: Array, depot_open: bool, best := -1.0) -> void:
	_lap = {"lap": lap, "best": best}
	_lap_stops(stops)
	to_depot_button.visible = depot_open
	_depot_open = depot_open
	_message.present("", 0.0)
	_show(Screen.LAP)


## The end of a shift. `note` says how it ended.
func show_shift_end(laps: Array, open_lap: Dictionary, stops: Array, note: String, best := -1.0) -> void:
	_lap = {"laps": laps, "open": open_lap, "note": note, "best": best}
	_lap_stops(stops)
	_message.present("", 0.0)
	_show(Screen.SHIFT_END)


func _lap_stops(stops: Array) -> void:
	_sheet.stops = stops.duplicate(true)
	_sheet.summary = {}
	_sheet.mode_name = "Easy" if mode == TrainSim.Mode.EASY else "Realistic"


func _on_lap_choice(to_depot: bool) -> void:
	_show(Screen.DRIVING)
	lap_chosen.emit(to_depot)


func show_start() -> void:
	trip_time = 0.0
	show_duty("")
	_message.present("", 0.0)
	easy_button.note = _best_text(TrainSim.Mode.EASY)
	realistic_button.note = _best_text(TrainSim.Mode.REALISTIC)
	weather_button.note = "%s, %s" % [scored_setup.time_text(), scored_setup.weather_text().to_lower()]
	_sheet.time_text = scored_setup.time_text()
	if career != null:
		career_button.note = "%d of %d stars" % [career.total_stars(), Career.count() * 3]
	_show(Screen.START)


## The end of a free drive, with no marks. `driven_m` is the distance covered.
func show_ended(driven_m: float) -> void:
	_message.present("", 0.0)
	_sheet.held_text = "%s, %s. You drove %.1f km" % [_line.station_text, _desk.now_text.left(5), driven_m / 1000.0]
	_show(Screen.ENDED)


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


## The end of a career level. `result` holds level, stars, reached, unlocked
## (an Array of level numbers).
func show_result(result: Dictionary) -> void:
	_result = result.duplicate()
	var next: int = result.level + 1
	_result.next = next if next < Career.count() and career.is_unlocked(next) else -1
	_message.present("", 0.0)
	_show(Screen.RESULT)


## A trip that was stopped by a serious mistake, explained in plain words.
func show_failed(text: String) -> void:
	_failed_text = text
	_message.present("", 0.0)
	_show(Screen.FAILED)


## Marks the graphics level in use.
func show_level(level: int) -> void:
	for i in level_buttons.size():
		level_buttons[i].selected = i == level
	graphics_button.value = GraphicsQuality.NAMES[level]


## Lets go of every held control. Called on pause, focus loss and screen changes.
func release_all() -> void:
	for b: HudButton in _buttons():
		b.let_go()
	lever.let_go()
	_credits.let_go()
	for scale in _scales():
		scale.let_go()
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
	if _under.is_empty():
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
	# The trip sheet lies over the level result when it is opened from there.
	var over_result: bool = new_screen == Screen.FINISHED and not _under.is_empty() and _under.back() in [Screen.RESULT, Screen.LAP, Screen.SHIFT_END]
	if new_screen in [Screen.START, Screen.DRIVING, Screen.PAUSED, Screen.RESULT, Screen.FAILED, Screen.ENDED, Screen.LAP, Screen.SHIFT_END] \
			or (new_screen == Screen.FINISHED and not over_result):
		_under.clear()
	if screen == Screen.SETTINGS and new_screen != Screen.SETTINGS:
		settings_closed.emit()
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
	var start := screen == Screen.START
	var free := trip.free_drive
	easy_button.visible = start
	realistic_button.visible = start
	start_button.visible = start
	free_button.visible = start
	weather_button.visible = start
	settings_button.visible = start or screen == Screen.PAUSED
	resume_button.visible = screen == Screen.PAUSED
	var sheet_only := screen == Screen.FINISHED and not _under.is_empty()
	restart_button.visible = screen in [Screen.PAUSED, Screen.ENDED, Screen.FAILED] or (screen == Screen.FINISHED and not sheet_only)
	restart_button.look = HudButton.Look.ROW if screen == Screen.PAUSED else HudButton.Look.SOLID
	restart_button.label = "Drive again" if screen == Screen.ENDED else "Start again"
	menu_button.visible = menu_pressed.get_connections().size() > 0 and (restart_button.visible or screen in [Screen.RESULT, Screen.SHIFT_END]) \
			and not (screen == Screen.PAUSED and on_loop and trip.level < 0)
	menu_button.label = "Start screen" if screen in [Screen.ENDED, Screen.SHIFT_END] or on_loop else "End the drive" if free else "Start screen" if trip.level >= 0 else "Change mode"
	graphics_button.visible = screen == Screen.SETTINGS
	credits_button.visible = screen == Screen.SETTINGS
	vibration_button.visible = screen == Screen.SETTINGS
	cutscene_button.visible = screen == Screen.SETTINGS
	traffic_button.visible = screen == Screen.SETTINGS
	carry_on_button.visible = screen == Screen.LAP
	to_depot_button.visible = screen == Screen.LAP and _depot_open
	end_shift_button.visible = screen == Screen.LAP or (screen == Screen.PAUSED and on_loop and trip.level < 0)
	again_button.visible = screen == Screen.SHIFT_END
	lap_sheet_button.visible = screen in [Screen.LAP, Screen.SHIFT_END] and not _sheet.stops.is_empty()
	for b in way_buttons + direction_buttons:
		b.visible = screen == Screen.FREE
	career_button.visible = start and career != null
	page_button.visible = screen == Screen.CAREER
	for i in card_buttons.size():
		card_buttons[i].visible = screen == Screen.CAREER and i / LEVELS_PER_PAGE == _page
	card_start_button.visible = screen == Screen.LEVEL
	next_button.visible = screen == Screen.RESULT and _result.next >= 0
	for b: HudButton in [retry_button, career_back_button, sheet_button]:
		b.visible = screen == Screen.RESULT
	best_button.visible = best_moment_offered and (screen in [Screen.RESULT, Screen.SHIFT_END] or (screen == Screen.FINISHED and not sheet_only))
	depot_button.visible = screen == Screen.DEPOT_START
	platform_button.visible = screen == Screen.DEPOT_START
	for b in fps_buttons:
		b.visible = screen == Screen.SETTINGS
	for scale in volume_scales:
		scale.visible = screen == Screen.SETTINGS
	station_scale.visible = screen == Screen.FREE
	easy_box.visible = screen == Screen.FREE
	realistic_box.visible = screen == Screen.FREE
	free_start_button.visible = screen == Screen.FREE
	hour_scale.visible = screen == Screen.FREE or screen == Screen.WEATHER
	for b in weather_buttons:
		b.visible = hour_scale.visible
	if hour_scale.visible:
		_show_trip_form()
	for b in level_buttons:
		b.visible = screen == Screen.GRAPHICS and _wanted_level < 0
	confirm_button.visible = screen == Screen.GRAPHICS and _wanted_level >= 0
	back_button.visible = not _under.is_empty()
	_fill_card()
	_layout()


func _fill_card() -> void:
	match screen:
		Screen.CAREER:
			_sheet.card = {"title": "Career", "note": "%d of %d stars" % [career.total_stars(), Career.count() * 3]}
			page_button.label = "Earlier levels" if (_page + 1) * LEVELS_PER_PAGE >= Career.count() else "More levels"
			for i in card_buttons.size():
				var b := card_buttons[i]
				var level: Dictionary = Career.LEVELS[i]
				var open := career.is_unlocked(i)
				b.stars = career.stars(i) if open else -1
				if open:
					b.note = "%s %s %s" % [_station(level.from), Style.ARROW, _station(level.to)]
				elif career.total_stars() < int(level.need):
					b.note = "Closed. Needs %d stars" % level.need
				else:
					b.note = "Closed. Pass level %d" % (Career.before(i) + 1)
				if open and level.get("loop", false):
					b.note = _loop_text(level)
		Screen.LEVEL:
			var level: Dictionary = Career.LEVELS[_card_level]
			var setup := Career.setup_for(_card_level, depot_offered)
			var goal: int = level.goal
			var from := "Diabari depot, then %s" % _station(level.from) if setup.depot else _station(level.from)
			var limits: Array = level.limits
			var to := _station(level.to)
			if setup.loop:
				to = "%s, then back to %s" % [_station(_line.names.size() - 1), "Diabari depot" if setup.depot_end else to]
			_sheet.card = {"title": "%d. %s" % [_card_level + 1, level.title], "lines": [
				["From", from], ["To", to],
				["Controls", "Easy" if level.mode == TrainSim.Mode.EASY else "Realistic"],
				["Time", "%s, %s" % [setup.time_text(), setup.weather_text().to_lower()]],
				["Goal", Career.goal_text(_card_level)],
				["Stars", "1: %s   2: %s   3: %s" % [Career.number_text(goal, limits[0]),
						Career.number_text(goal, limits[1]), Career.number_text(goal, limits[2])]],
				["Your best", "%d of 3 stars" % career.stars(_card_level)]]}
		Screen.RESULT:
			var i: int = _result.level
			var unlocked: Array = _result.get("unlocked", [])
			var lines: Array = [["Goal", Career.goal_text(i)], ["You", _result.reached]]
			if not unlocked.is_empty():
				lines.append(["Now open", "Level %d, %s" % [unlocked[0] + 1, Career.LEVELS[unlocked[0]].title]])
			_sheet.card = {"title": "%d. %s" % [i + 1, Career.LEVELS[i].title],
					"note": "Passed" if _result.stars > 0 else "Not passed", "stars": _result.stars, "lines": lines}
		Screen.DEPOT_START:
			_sheet.card = {"title": "Where do you start?", "note": "Realistic"}
		Screen.FAILED:
			_sheet.card = {"title": "Trip ended", "text": _failed_text}
		Screen.LAP:
			var lap: Dictionary = _lap.lap
			var lines: Array = [["Points", "%d of 100, %s" % [roundi(lap.points), str(lap.verdict).to_lower()]], ["Time", _minutes(lap.seconds)]]
			lines.append(["Best lap", _best_lap_text(lap)])
			_sheet.card = {"title": "Lap %d done" % lap.number, "note": "Doors open at %s" % _line.station_text, "stars": lap.stars, "of": 5, "lines": lines}
		Screen.SHIFT_END:
			_sheet.card = {"title": "End of the shift", "note": _lap.note, "lines": _shift_lines()}


func _loop_text(level: Dictionary) -> String:
	if level.get("depot_end", false):
		return "There and back, then to the depot"
	return "%s, there and back" % _station(level.from)


func _best_lap_text(lap: Dictionary) -> String:
	if not lap.full:
		return "Not a full lap, so it is not kept"
	if lap.points > _lap.best:
		return "This one is your best so far"
	return "%d of 100" % roundi(_lap.best)


static func _minutes(seconds: float) -> String:
	return "%d min %02d s" % [floori(seconds / 60.0), int(seconds) % 60]


## One line for each lap, the newest last, then the lap that was not finished.
func _shift_lines() -> Array:
	var lines: Array = []
	var laps: Array = _lap.laps
	for i in range(maxi(laps.size() - 4, 0), laps.size()):
		var lap: Dictionary = laps[i]
		lines.append(["Lap %d" % lap.number, "%d of 100, %d of 5 stars, %s" % [roundi(lap.points), lap.stars, _minutes(lap.seconds)]])
	if not _lap.open.is_empty():
		var stops: int = _lap.open.stops
		lines.append(["Lap %d" % _lap.open.number, "Not finished. %d of 100 for %d %s" % [roundi(_lap.open.points), stops, "stop" if stops == 1 else "stops"]])
	if lines.is_empty():
		lines.append(["Laps", "No station reached"])
	lines.append(["Best lap", "%d of 100" % roundi(_lap.best) if _lap.best >= 0.0 else "No full lap yet"])
	return lines


func _station(index: int) -> String:
	return _line.names[index] if index < _line.names.size() else ""


func _set_panel_open(on: bool) -> void:
	if on == panel_open:
		return
	panel_open = on
	if _root != null:
		lever.let_go()
		lever.visible = mode == TrainSim.Mode.REALISTIC and not on


func _set_cab_offered(on: bool) -> void:
	cab_offered = on
	if _root != null:
		cab_button.visible = on
		_layout()


func _set_change_offered(on: bool) -> void:
	if on == change_offered:
		return
	change_offered = on
	if _root != null:
		change_button.visible = on
		change_button.let_go()


func _set_depot_way_offered(on: bool) -> void:
	if on == depot_way_offered:
		return
	depot_way_offered = on
	if _root != null:
		depot_way_button.visible = on
		depot_way_button.let_go()


func _set_career(new_career: Career) -> void:
	career = new_career
	if _root != null:
		_refresh_screen()


func _on_card(index: int) -> void:
	if career.is_unlocked(index):
		_card_level = index
		_open(Screen.LEVEL)


func _on_card_start() -> void:
	set_mode(Career.LEVELS[_card_level].mode)
	_show(Screen.DRIVING)
	level_selected.emit(_card_level)


func _on_depot(depot: bool) -> void:
	scored_setup.depot = depot
	set_mode(TrainSim.Mode.REALISTIC)
	_show(Screen.DRIVING)
	mode_selected.emit(TrainSim.Mode.REALISTIC)


func _open(new_screen: Screen) -> void:
	_under.append(screen)
	_show(new_screen)


func _on_back() -> void:
	if screen == Screen.GRAPHICS and _wanted_level >= 0:
		_show(Screen.GRAPHICS)
		return
	var left := screen
	var to: Screen = _under.pop_back() if not _under.is_empty() else Screen.START
	if to == Screen.START:
		show_start()
	else:
		_show(to)
	if left == Screen.WEATHER:
		weather_selected.emit()


# --- Settings ---

func _set_settings(new_settings: GameSettings) -> void:
	settings = new_settings
	for i in fps_buttons.size():
		fps_buttons[i].selected = GameSettings.FPS_CHOICES[i] == settings.fps
	vibration_button.value = "On" if settings.vibration else "Off"
	cutscene_button.value = "On" if settings.cutscenes else "Off"
	traffic_button.value = "On" if settings.traffic else "Off"
	for i in volume_scales.size():
		var volume := settings.volumes[GameSettings.BUSES[i]]
		volume_scales[i].step = roundi(volume * VOLUME_STEPS)
		volume_scales[i].value_text = "Off" if volume_scales[i].step == 0 else str(volume_scales[i].step)


func _on_fps(i: int) -> void:
	settings.fps = GameSettings.FPS_CHOICES[i]
	settings = settings
	settings_changed.emit()


func _on_vibration() -> void:
	settings.vibration = not settings.vibration
	settings = settings
	settings_changed.emit()
	GameSettings.vibrate(40)


func _on_volume(step: int, i: int) -> void:
	settings.volumes[GameSettings.BUSES[i]] = step / float(VOLUME_STEPS)
	settings = settings
	settings_changed.emit()


# --- The free drive and weather forms ---

func _form_setup() -> TripSetup:
	return free_setup if screen == Screen.FREE else scored_setup


func _show_trip_form() -> void:
	var setup := _form_setup()
	if screen == Screen.FREE:
		# Nothing to drive to from the end of the line.
		station_scale.least = 1 if setup.northbound else 0
		station_scale.limit = station_scale.last if setup.northbound else station_scale.last - 1
		station_scale.backwards = setup.northbound
		var at := clampi(setup.start_station, station_scale.least, station_scale.limit)
		# From one end of the line to the other when the way is turned round.
		if at != setup.start_station:
			setup.start_station = at if setup.start_station != 0 and setup.start_station != station_scale.last else station_scale.last if setup.northbound else 0
		for i in 2:
			way_buttons[i].selected = setup.loop == (i == 1)
			direction_buttons[i].selected = setup.northbound == (i == 1)
		_sheet.form_note = "Turn back at each end. Every lap gets points" if setup.loop else "No score, no timetable"
		_sheet.queue_redraw()
		station_scale.queue_redraw()
	station_scale.step = setup.start_station
	station_scale.value_text = station_scale.marks.get(setup.start_station, "")
	hour_scale.step = clampi(roundi(setup.hour / HOUR_STEP), 0, hour_scale.last)
	hour_scale.value_text = setup.time_text()
	for i in WEATHERS:
		weather_buttons[i].selected = i == setup.weather
	easy_box.selected = setup.mode == TrainSim.Mode.EASY
	realistic_box.selected = setup.mode == TrainSim.Mode.REALISTIC


func _on_free_mode(new_mode: int) -> void:
	free_setup.mode = new_mode
	_show_trip_form()


func _on_free_start() -> void:
	free_drive_selected.emit(free_setup.copy())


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
	if _choice == TrainSim.Mode.REALISTIC and depot_offered:
		_open(Screen.DEPOT_START)
		return
	scored_setup.depot = false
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
	lever.visible = not easy and not panel_open
	emergency_button.hold_time = EMERGENCY_HOLD if easy else 0.0
	emergency_button.plate_text = "EMERGENCY"
	_ruler.tolerance = TOLERANCE_EASY if easy else TOLERANCE_REALISTIC
	_layout()


func _show_clock(index: int) -> void:
	var from := score.start_clock if score != null else trip.start_clock()
	_desk.now_text = TripScore.clock(score.time if score != null else trip_time, from)
	if screen == Screen.DRIVING:
		_sheet.held_text = "%s %s, %s" % ["At" if _doors != TrainSim.Doors.CLOSED else "On the way to", _line.station_text, _desk.now_text]
	var standing := _doors != TrainSim.Doors.CLOSED
	_desk.due_label = "Leave" if standing else "Due"
	if score != null and index >= 0:
		_desk.due_text = TripScore.clock(score.leave(index) if standing else score.due(index), from)
	elif trip.free_drive or on_loop:
		_desk.due_label = "Weather"
		_desk.due_text = trip.weather_text()
	else:
		_desk.due_text = "--:--:--"


func _best_text(for_mode: int) -> String:
	var controls := "GO and BRAKE, with braking help" if for_mode == TrainSim.Mode.EASY else "Master controller, no help"
	var best := TripScore.best(for_mode)
	return controls if best < 0.0 else "%s. Best %d" % [controls, roundi(best)]


func place_on_line(m: float, route: RouteData) -> float:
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
			camera_button, cab_button, pause_button, career_button, page_button, card_start_button, next_button, retry_button,
			career_back_button, sheet_button, best_button, depot_button, platform_button, cutscene_button, traffic_button, change_button, depot_way_button, carry_on_button, to_depot_button, end_shift_button, again_button, lap_sheet_button, easy_button, realistic_button, start_button, free_button, weather_button,
			settings_button, graphics_button, credits_button, vibration_button, easy_box, realistic_box, free_start_button, resume_button, restart_button, menu_button, confirm_button, back_button]
	out.append_array(level_buttons)
	out.append_array(fps_buttons)
	out.append_array(weather_buttons)
	out.append_array(card_buttons)
	out.append_array(way_buttons)
	out.append_array(direction_buttons)
	return out


func _scales() -> Array[HudScale]:
	var out: Array[HudScale] = [station_scale, hour_scale]
	out.append_array(volume_scales)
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

	# The switch panel is called from a corner of the sky, clear of the track.
	_place(cab_button, Rect2(s.end.x - 110.0, strip_y + HudLine.HEIGHT + 4.0, 110.0, Style.MIN_TOUCH))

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
	# Right under the line that asks for it.
	_place(change_button, Rect2(view.x * 0.5 - 190.0, y + HudRuler.HEIGHT + HudMessage.HEIGHT + 24.0, 380.0, Style.MIN_TOUCH))
	# Beside the view ahead, because most laps go past it.
	_place(depot_way_button, Rect2(s.position.x, y + HudRuler.HEIGHT + HudMessage.HEIGHT + 24.0, 300.0, Style.MIN_TOUCH))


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
			var side_rows: Array[HudButton] = [free_button, weather_button, settings_button]
			if career_button.visible:
				side_rows.push_front(career_button)
			_sheet.side = Rect2(s.end.x - 270.0, s.end.y - row * side_rows.size(), 270.0, row * side_rows.size())
			_place_rows(side_rows, _sheet.side.position, _sheet.side.size.x)
		Screen.PAUSED, Screen.ENDED, Screen.FAILED:
			var w := 460.0
			var rows: Array[HudButton] = [resume_button, restart_button]
			if screen != Screen.PAUSED:
				rows = [restart_button]
			if end_shift_button.visible:
				rows.append(end_shift_button)
			if menu_button.visible:
				rows.append(menu_button)
			if screen == Screen.PAUSED:
				rows.append(settings_button)
			var head := 92.0
			if screen == Screen.FAILED:
				w = 700.0
				head = 84.0 + 200.0
			_sheet.paper = _centred(s, w, head + row * rows.size())
			_place_rows(rows, _sheet.paper.position + Vector2(0, head), w)
		Screen.FINISHED:
			var side := 270.0
			var w := minf(s.size.x - side - 24.0, 1000.0)
			var x := s.position.x + (s.size.x - w - side - 24.0) * 0.5
			_sheet.paper = Rect2(x, s.position.y, w, s.size.y)
			var rows: Array[HudButton] = []
			for b: HudButton in [best_button, restart_button, menu_button, back_button]:
				if b.visible:
					rows.append(b)
			_sheet.side = Rect2(x + w + 24.0, s.end.y - row * rows.size(), side, row * rows.size())
			_place_rows(rows, _sheet.side.position, side)
		Screen.GRAPHICS:
			var w := 640.0
			_sheet.paper = _centred(s, w, 84.0 + row * (LEVELS + 1))
			var at := _sheet.paper.position
			_place_rows(level_buttons, at + Vector2(0, 84), w)
			_place(confirm_button, Rect2(at.x, at.y + 84.0 + (LEVELS - 1) * row, w, row))
			_place(back_button, Rect2(at.x, at.y + 84.0 + LEVELS * row, w, row))
		Screen.SETTINGS:
			_sheet.paper = _centred(s, minf(s.size.x, 1120.0), 84.0 + row * 5.0)
			var half := _sheet.paper.size.x * 0.5
			var at := _sheet.paper.position + Vector2(0, 84)
			_place(graphics_button, Rect2(at, Vector2(half, row)))
			_place_boxes(fps_buttons, Rect2(at.x, at.y + row, half, row))
			_place(vibration_button, Rect2(at.x, at.y + row * 2.0, half, row))
			_place(traffic_button, Rect2(at.x, at.y + row * 3.0, half, row))
			_place(credits_button, Rect2(at.x + half, at.y + row * 4.0, half * 0.5, row))
			for i in volume_scales.size():
				_place(volume_scales[i], Rect2(at.x + half, at.y + row * i, half, row))
			_place(cutscene_button, Rect2(at.x, at.y + row * 4.0, half, row))
			_place(back_button, Rect2(at.x + half * 1.5, at.y + row * 4.0, half * 0.5, row))
		Screen.FREE:
			var line_h := 136.0
			_sheet.paper = _centred(s, minf(s.size.x, 1120.0), 84.0 + line_h + row * 4.0)
			var w := _sheet.paper.size.x
			var at := _sheet.paper.position + Vector2(0, 84)
			_place(station_scale, Rect2(at, Vector2(w, line_h)))
			at.y += line_h
			_place_boxes(way_buttons, Rect2(at.x, at.y, w * 0.42, row))
			_place_boxes(direction_buttons, Rect2(at.x + w * 0.42, at.y, w * 0.58, row))
			_sheet.split_top = Rect2(at.x + w * 0.42, at.y, 0, row)
			at.y += row
			_place(hour_scale, Rect2(at, Vector2(w, row)))
			var split := w * 0.58
			_place_boxes(weather_buttons, Rect2(at.x, at.y + row, split, row))
			_place_boxes([easy_box, realistic_box], Rect2(at.x + split, at.y + row, w - split, row))
			_sheet.split = Rect2(at.x + split, at.y + row, 0, row)
			_place(back_button, Rect2(at.x, at.y + row * 2.0, split, row))
			_place(free_start_button, Rect2(at.x + split, at.y + row * 2.0, w - split, row))
		Screen.WEATHER:
			var w := 760.0
			_sheet.paper = _centred(s, w, 84.0 + row * 3.0)
			var at := _sheet.paper.position + Vector2(0, 84)
			_place(hour_scale, Rect2(at, Vector2(w, row)))
			_place_boxes(weather_buttons, Rect2(at.x, at.y + row, w, row))
			_place(back_button, Rect2(at.x, at.y + row * 2.0, w, row))
		Screen.CAREER:
			var w := minf(s.size.x, 1120.0)
			var per_column := LEVELS_PER_PAGE / 2
			_sheet.paper = _centred(s, w, 84.0 + row * (per_column + 1))
			var at := _sheet.paper.position + Vector2(0, 84)
			for i in card_buttons.size():
				var n := i % LEVELS_PER_PAGE
				_place(card_buttons[i], Rect2(at.x + (n / per_column) * w * 0.5, at.y + (n % per_column) * row, w * 0.5, row))
				card_buttons[i].ruled_right = n < per_column
			_place(back_button, Rect2(at.x, at.y + per_column * row, w * 0.5, row))
			_place(page_button, Rect2(at.x + w * 0.5, at.y + per_column * row, w * 0.5, row))
		Screen.LEVEL:
			var w := 820.0
			_sheet.paper = _centred(s, w, 84.0 + 44.0 * 7 + row)
			var at := Vector2(_sheet.paper.position.x, _sheet.paper.end.y - row)
			_place(back_button, Rect2(at, Vector2(w * 0.4, row)))
			_place(card_start_button, Rect2(at.x + w * 0.4, at.y, w * 0.6, row))
		Screen.RESULT:
			var w := 820.0
			var rows := 2
			_sheet.paper = _centred(s, w, 84.0 + 96.0 + 44.0 * 3 + row * rows)
			var at := Vector2(_sheet.paper.position.x, _sheet.paper.end.y - row * rows)
			var top: Array[HudButton] = [retry_button]
			if next_button.visible:
				top.append(next_button)
			var under: Array[HudButton] = [career_back_button, sheet_button]
			if best_button.visible:
				under.append(best_button)
			under.append(menu_button)
			_place_boxes(under, Rect2(at.x, at.y, w, row))
			_place_boxes(top, Rect2(at.x, at.y + row, w, row))
		Screen.DEPOT_START:
			var w := 700.0
			_sheet.paper = _centred(s, w, 84.0 + row * 3.0)
			_place_rows([depot_button, platform_button, back_button], _sheet.paper.position + Vector2(0, 84), w)
		Screen.LAP:
			var w := 820.0
			var rows: Array[HudButton] = [carry_on_button]
			if to_depot_button.visible:
				rows.append(to_depot_button)
			_sheet.paper = _centred(s, w, 84.0 + 96.0 + 44.0 * 3 + row * (rows.size() + 1))
			var at := Vector2(_sheet.paper.position.x, _sheet.paper.end.y - row * (rows.size() + 1))
			_place_rows(rows, at, w)
			_place_boxes([end_shift_button, lap_sheet_button], Rect2(at.x, _sheet.paper.end.y - row, w, row))
		Screen.SHIFT_END:
			var w := 820.0
			_sheet.paper = _centred(s, w, 84.0 + 44.0 * _shift_lines().size() + row * 2.0)
			var boxes: Array[HudButton] = []
			for b: HudButton in [lap_sheet_button, best_button, menu_button]:
				if b.visible:
					boxes.append(b)
			_place_boxes(boxes, Rect2(_sheet.paper.position.x, _sheet.paper.end.y - row, w, row))
			_place(again_button, Rect2(_sheet.paper.position.x, _sheet.paper.end.y - row * 2.0, w, row))
		Screen.CREDITS:
			var w := minf(s.size.x, 1100.0)
			var paper := Rect2(s.get_center().x - w * 0.5, s.position.y, w, s.size.y)
			_sheet.paper = paper
			_place(_credits, Rect2(paper.position + Vector2(0, 84), Vector2(w, paper.size.y - 84.0 - row)))
			_place(back_button, Rect2(paper.position.x, paper.end.y - row, w, row))
	_sheet.queue_redraw()


func _centred(s: Rect2, w: float, h: float) -> Rect2:
	return Rect2(s.get_center() - Vector2(w, h) * 0.5, Vector2(w, h))


func _place_rows(rows: Array[HudButton], at: Vector2, w: float) -> void:
	for i in rows.size():
		_place(rows[i], Rect2(at.x, at.y + i * Style.MIN_TOUCH, w, Style.MIN_TOUCH))


func _place_boxes(boxes: Array[HudButton], r: Rect2) -> void:
	var w := r.size.x / boxes.size()
	for i in boxes.size():
		_place(boxes[i], Rect2(r.position.x + i * w, r.position.y, w, r.size.y))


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
	for scale in _scales():
		if scale.hit(point):
			return scale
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
		KEY_T:
			return _press_key(id, change_button)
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
				Screen.FREE: return _press_key(id, free_start_button)
				Screen.FINISHED, Screen.ENDED, Screen.FAILED: return _press_key(id, restart_button)
				Screen.LEVEL: return _press_key(id, card_start_button)
				Screen.LAP: return _press_key(id, carry_on_button)
				Screen.SHIFT_END: return _press_key(id, again_button)
				Screen.RESULT: return _press_key(id, next_button if next_button.visible else retry_button)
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
