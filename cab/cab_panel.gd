class_name CabPanel
extends Control
## The switch panel of the cab, an enamelled flap like the driver's desk. It
## takes the lower third of the screen, so the track ahead stays clear.
##
## Add it over the whole screen, after the Hud, so that it gets touches first.
## It starts closed: open() and close(), and `closed` when the player shuts it.

signal closed()

const Style := preload("res://ui/hud_style.gd")
const HudButton := preload("res://ui/hud_button.gd")
const ENAMEL := preload("res://ui/art/enamel.png")

const HEIGHT := 252.0
const LEFT := 330.0
const HEADER := 40.0
const NAMES: Array[String] = ["BATTERY", "KEY", "PANTOGRAPH", "COMPRESSOR", "REVERSER", "HEADLIGHTS", "WIPERS", "BRAKE TEST", "ALERT"]
## The button that does each start-up step.
const STEP_SWITCH: Array[int] = [CabSystems.Switch.BATTERY, CabSystems.Switch.KEY, CabSystems.Switch.PANTOGRAPH,
	CabSystems.Switch.COMPRESSOR, CabSystems.Switch.REVERSER, CabSystems.Switch.HEADLIGHTS, CabSystems.Switch.BRAKE_TEST]

var buttons: Array[HudButton] = []
var close_button: HudButton
## Set by main: its picture is shown above the panel at stations.
var platform_camera: PlatformCamera
## The button that is lit as the next thing to do, -1 for none.
var lit := -1
## The notch and bottom safe area of the phone, in screen units.
var safe_bottom := 0.0

var _systems: CabSystems
var _picture: TextureRect
var _fingers := {}


func setup(systems: CabSystems) -> void:
	_systems = systems
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for i in NAMES.size():
		var b := _button(NAMES[i])
		b.fired.connect(_press.bind(i))
		buttons.append(b)
	close_button = _button("CLOSE")
	close_button.fire = HudButton.Fire.ON_RELEASE
	close_button.fired.connect(close)
	_picture = TextureRect.new()
	_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.visible = false
	add_child(_picture)
	resized.connect(_layout)
	_layout()
	hide()


func open() -> void:
	show()
	_refresh()


func close() -> void:
	if not visible:
		return
	_fingers.clear()
	for b in buttons:
		b.let_go()
	close_button.let_go()
	hide()
	closed.emit()


## True where the panel covers the view.
func covers(point: Vector2) -> bool:
	return visible and point.y >= _top()


func _button(text: String) -> HudButton:
	var b := HudButton.new()
	b.art = "small"
	b.art_at = Vector2(0.5, 0.42)
	b.art_scale = 0.72
	b.plate_text = text
	add_child(b)
	return b


func _press(control: int) -> void:
	_systems.press(control)
	_refresh()


func _top() -> float:
	return size.y - HEIGHT - safe_bottom


func _layout() -> void:
	var cell := Vector2((size.x - LEFT - 24.0) / 5.0, (HEIGHT - HEADER) / 2.0)
	var all: Array[HudButton] = buttons.duplicate()
	all.append(close_button)
	for i in all.size():
		@warning_ignore("integer_division")
		all[i].position = Vector2(LEFT + (i % 5) * cell.x, _top() + HEADER + (i / 5) * cell.y)
		all[i].size = cell
	_picture.size = Vector2(384, 216)
	_picture.position = Vector2(size.x - 408.0, _top() - 232.0)
	queue_redraw()


func _process(_delta: float) -> void:
	if visible and _systems != null:
		_refresh()


func _refresh() -> void:
	var step := _systems.next_step()
	lit = -1
	if step < CabSystems.Step.DONE and not (step == CabSystems.Step.AIR and _systems.compressor_running):
		lit = STEP_SWITCH[step]
		# Nothing to touch while the pantograph rises or the brake pressure builds.
		if (step == CabSystems.Step.PANTOGRAPH and _systems.state(lit) > 0.0) \
				or (step == CabSystems.Step.BRAKE_TEST and _systems.state(lit) > 0.0 and not _systems.brake_tested):
			lit = -1
	if _systems.turn != CabSystems.Turn.NONE:
		lit = _systems.turn_switch()
	if _systems.state(CabSystems.Switch.VIGILANCE) > 0.0:
		lit = CabSystems.Switch.VIGILANCE
	for i in buttons.size():
		var v := _systems.state(i)
		var b := buttons[i]
		var text := NAMES[i]
		if i == CabSystems.Switch.REVERSER:
			text = "REVERSER " + ("FWD" if v > 0.0 else "BACK" if v < 0.0 else "OFF")
		elif i == CabSystems.Switch.WIPERS:
			text = "WIPERS " + ["OFF", "SLOW", "FAST"][int(v)]
		if b.plate_text != text:
			b.plate_text = text
		var fill := Style.YELLOW if i == lit else Style.ENGRAVED
		if b.plate_fill != fill:
			b.plate_fill = fill
			b.queue_redraw()
	var texture := platform_camera.texture() if platform_camera != null else null
	_picture.visible = texture != null
	_picture.texture = texture
	queue_redraw()


func _draw() -> void:
	if _systems == null:
		return
	var top := _top()
	var shape := PackedVector2Array([Vector2(0, top), Vector2(size.x, top), size, Vector2(0, size.y)])
	var uv := PackedVector2Array()
	for p in shape:
		uv.append(p / 170.0)
	draw_polygon(shape, PackedColorArray([Color.WHITE]), uv, ENAMEL)
	Style.across(self, 0, size.x, top + 1.0, Color("2a332e"), 2.0)
	Style.across(self, 0, size.x, top + 5.0, Color(1, 1, 1, 0.30), 5.0)

	# The duty of the moment, on a printed strip.
	var strip := Rect2(LEFT, top + 10.0, size.x - LEFT - 24.0, 30.0)
	draw_rect(strip, Style.PAPER)
	var step := _systems.next_step()
	var text := _systems.step_text(step)
	if _systems.turn != CabSystems.Turn.NONE:
		text = "Changing ends %d of %d   %s" % [_systems.turn, CabSystems.Turn.HEADLIGHTS, _systems.turn_text()]
	elif step < CabSystems.Step.DONE:
		text = "Start-up %d of %d   %s" % [step + 1, CabSystems.Step.DONE, text]
	Style.text(self, strip.grow_individual(-14, 0, -14, 0), text, 22, Style.INK, HORIZONTAL_ALIGNMENT_LEFT)

	# A pilot lamp beside each switch.
	for i in CabSystems.Switch.VIGILANCE:
		var b := buttons[i]
		Style.art(self, "lamp_on" if _systems.state(i) != 0.0 else "lamp_off", b.position + Vector2(b.size.x * 0.5 - 56.0, b.size.y * 0.44))

	_dial(Vector2(90, top + 112.0), _systems.main_air, 10.0, "MAIN AIR")
	_dial(Vector2(240, top + 112.0), _systems.brake_pressure, 5.0, "BRAKE")
	if platform_camera != null and _picture.visible:
		draw_rect(Rect2(_picture.position - Vector2(6, 6), _picture.size + Vector2(12, 12)), Style.PLATE_BLACK)
		Style.plate(self, _picture.position + Vector2(_picture.size.x * 0.5, -8), "PLATFORM CAMERA")

	if lit >= 0 and fmod(Time.get_ticks_msec() / 1000.0, 1.0) < 0.7:
		var b := buttons[lit]
		draw_rect(Rect2(b.position + Vector2(8, 2), b.size - Vector2(16, 3)), Style.YELLOW, false, 4.0)


func _dial(at: Vector2, value: float, full: float, title: String) -> void:
	draw_circle(at, 66.0, Style.DESK_DARK, true, -1.0, true)
	draw_circle(at, 59.0, Style.PAPER, true, -1.0, true)
	for i in 11:
		var a := deg_to_rad(135.0 + 27.0 * i)
		draw_line(at + Vector2.from_angle(a) * (45.0 if i % 5 == 0 else 50.0), at + Vector2.from_angle(a) * 56.0, Style.INK, 2.0, true)
	var angle := deg_to_rad(135.0 + 270.0 * clampf(value / full, 0.0, 1.0))
	draw_line(at, at + Vector2.from_angle(angle) * 48.0, Style.RED, 4.0, true)
	draw_circle(at, 7.0, Style.INK, true, -1.0, true)
	Style.text(self, Rect2(at.x - 40, at.y + 18, 80, 24), "%.1f bar" % value, 18, Style.INK)
	Style.plate(self, at + Vector2(0, 86), title)


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventScreenTouch:
		_finger(event.index, event.position, event.pressed, event.canceled)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_finger(-1, event.position, event.pressed, false)
	elif (event is InputEventScreenDrag and _fingers.has(event.index)):
		if _fingers[event.index] != null:
			_fingers[event.index].finger_move(event.index, event.position)
		get_viewport().set_input_as_handled()


func _finger(id: int, point: Vector2, down: bool, cancelled: bool) -> void:
	if down:
		if not covers(point):
			return
		var all: Array[HudButton] = buttons.duplicate()
		all.append(close_button)
		_fingers[id] = null
		for b in all:
			if b.hit(point):
				_fingers[id] = b
				_systems.poke()
				b.finger_down(id, point)
				break
	else:
		if not _fingers.has(id):
			return
		var b: HudButton = _fingers[id]
		_fingers.erase(id)
		if b != null:
			b.finger_up(id, cancelled)
	get_viewport().set_input_as_handled()
