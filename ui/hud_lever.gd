extends Control
## Power and brake lever with notches. A thumb can start anywhere on it: the
## handle moves by as much as the thumb moves, so there is no need to look.

signal notch_selected(n: int)

const Style := preload("res://ui/hud_style.gd")

const TOP_NOTCH := 4
const EMERGENCY := -5
## The emergency notch sits further away, so full braking does not slip into it.
const EMERGENCY_STEP := 9.6
## Extra travel (in notches) needed to change notch, which stops flicker.
const STICK := 0.2
const PAD := 44.0

var notch := 0

var _finger := -1
var _dragging := false
var _anchor_y := 0.0
var _anchor_step := 0.0
var _lean := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


static func step_of(n: int) -> float:
	return EMERGENCY_STEP if n <= EMERGENCY else float(TOP_NOTCH - n)


static func name_of(n: int) -> String:
	if n <= EMERGENCY:
		return "EB"
	if n == 0:
		return "0"
	return "P%d" % n if n > 0 else "B%d" % -n


func step_size() -> float:
	return (size.y - PAD * 2.0) / EMERGENCY_STEP


func is_held() -> bool:
	return _dragging


func hit(point: Vector2) -> bool:
	return is_visible_in_tree() and get_global_rect().has_point(point)


func finger_down(id: int, point: Vector2) -> void:
	if _dragging:
		return
	_dragging = true
	_finger = id
	_anchor(point.y)
	queue_redraw()


func finger_move(id: int, point: Vector2) -> void:
	if not _dragging or id != _finger:
		return
	var target := _anchor_step + (point.y - _anchor_y) / step_size()
	if target < 0.0 or target > EMERGENCY_STEP:
		# At the end of the slot, so moving back responds at once.
		target = clampf(target, 0.0, EMERGENCY_STEP)
		_anchor_y = point.y
		_anchor_step = target
	var best := notch
	for n in range(EMERGENCY, TOP_NOTCH + 1):
		if absf(target - step_of(n)) < absf(target - step_of(best)):
			best = n
	if best != notch and absf(target - step_of(best)) < absf(target - step_of(notch)) - STICK:
		_pick(best)
	_lean = clampf(target - step_of(notch), -0.6, 0.6) * 0.35
	queue_redraw()


func finger_up(id: int, _cancelled: bool) -> void:
	if id == _finger:
		let_go()


func let_go() -> void:
	_dragging = false
	_finger = -1
	_lean = 0.0
	queue_redraw()


## Moves one notch from the keyboard. +1 is towards power.
func nudge(direction: int) -> void:
	var n := clampi(notch + direction, EMERGENCY, TOP_NOTCH)
	if n != notch:
		_pick(n)


## Follows the train without sending a signal.
func show_notch(n: int) -> void:
	n = clampi(n, EMERGENCY, TOP_NOTCH)
	if n == notch:
		return
	if _dragging:
		if n != EMERGENCY:
			return
		let_go()
	notch = n
	queue_redraw()


func _anchor(y: float) -> void:
	_anchor_y = y
	_anchor_step = step_of(notch)


func _pick(n: int) -> void:
	notch = n
	Input.vibrate_handheld(40 if n == EMERGENCY or n == 0 else 15)
	queue_redraw()
	notch_selected.emit(n)


func _draw() -> void:
	draw_style_box(Style.box(Style.PANEL, Style.WHITE if _dragging else Color(1, 1, 1, 0.28), 2), Rect2(Vector2.ZERO, size))
	var step := step_size()
	var slot_x := size.x * 0.62
	var zero_y := PAD + step * TOP_NOTCH
	var eb_y := PAD + step * EMERGENCY_STEP
	draw_rect(Rect2(slot_x - 7, PAD, 14, step * TOP_NOTCH), Style.GREEN.lightened(0.12))
	draw_rect(Rect2(slot_x - 7, zero_y, 14, step * 4.5), Style.BRAKE_FILL.lightened(0.1))
	draw_rect(Rect2(slot_x - 7, zero_y + step * 4.5, 14, eb_y - zero_y - step * 4.5), Style.RED_FILL)
	for n in range(EMERGENCY, TOP_NOTCH + 1):
		var y := PAD + step * step_of(n)
		var on := n == notch
		var c := Style.MINT if n > 0 else (Style.WHITE if n == 0 else (Style.RED if n == EMERGENCY else Style.AMBER))
		draw_line(Vector2(slot_x - 26, y), Vector2(slot_x + 26, y), Color(c, 0.75), 3.0)
		Style.text(self, Rect2(6, y - 18, 48, 36), name_of(n), 30 if on else 22, c if on else Color(c, 0.85))
	var hy := PAD + step * (step_of(notch) + _lean)
	var face := Style.GREEN if notch > 0 else (Color("37474f") if notch == 0 else (Style.RED_FILL if notch == EMERGENCY else Style.BRAKE_FILL))
	var handle := Rect2(slot_x - 58, hy - 36, 116, 72)
	draw_style_box(Style.box(face.lightened(0.15) if _dragging else face, Style.WHITE, 3, 18), handle)
	Style.text(self, handle.grow(-6), name_of(notch), 34, Style.WHITE)
