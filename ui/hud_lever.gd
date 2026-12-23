extends Control
## Master controller: a handle in a slotted gate with engraved notches.
## A thumb can start anywhere on it: the handle moves with the thumb from where
## it stands, so there is no need to look.

signal notch_selected(n: int)

const Style := preload("res://ui/hud_style.gd")

const SIZE := Vector2(182, 292)

const TOP_NOTCH := 4
const EMERGENCY := -5
## The emergency notch sits further away, so full braking does not slip into it.
const EMERGENCY_STEP := 9.6
## Extra travel (in notches) needed to change notch, which stops flicker.
const STICK := 0.2
## Distance between two notches as engraved, and as the thumb moves. The thumb
## travels further than the handle, which makes one notch easy to feel.
const PITCH := 23.0
const THUMB_PITCH := 34.0
const TOP := 36.0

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
	return THUMB_PITCH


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


static func _ink(n: int) -> Color:
	return Color.WHITE if n >= 0 or n == EMERGENCY else Style.YELLOW


func _draw() -> void:
	var slot := 114.0
	var last := TOP + PITCH * EMERGENCY_STEP
	var zero := TOP + PITCH * TOP_NOTCH
	draw_rect(Rect2(3, 3, size.x, size.y), Color(0, 0, 0, 0.35))
	draw_rect(Rect2(Vector2.ZERO, size), Style.PLATE_BLACK)
	Style.across(self, 0, size.x, 1, Color(1, 1, 1, 0.28), 2.0)
	Style.down(self, 1, 0, size.y, Color(1, 1, 1, 0.12), 2.0)
	# The emergency end of the gate is painted red.
	draw_rect(Rect2(0, last - 15, size.x, size.y - last + 15), Style.RED)
	# Slot
	draw_rect(Rect2(slot - 15, TOP - 12, 30, last - TOP + 24), Color(1, 1, 1, 0.20))
	draw_rect(Rect2(slot - 14, TOP - 13, 28, last - TOP + 24), Color("060707"))
	# Power and braking get stronger away from 0, shown by the length of the marks.
	for n in range(EMERGENCY, TOP_NOTCH + 1):
		var y := TOP + PITCH * step_of(n)
		var ink := _ink(n)
		draw_rect(Rect2(56, y - 1.5, 38, 3), ink)
		draw_rect(Rect2(slot + 20, y - 1.5, 8.0 + 8.0 * absi(n) if n != EMERGENCY else 40.0, 3), ink)
	draw_rect(Rect2(slot + 20, zero - 1.5, 40, 3), Color.WHITE)
	for n in range(EMERGENCY, TOP_NOTCH + 1):
		Style.text(self, Rect2(8, TOP + PITCH * step_of(n) - 12, 38, 24), name_of(n), 22, _ink(n), HORIZONTAL_ALIGNMENT_RIGHT, Style.heavy())
	for i in 4:
		Style.screw(self, Vector2(9 if i % 2 == 0 else size.x - 9, 9 if i < 2 else size.y - 9), i % 3 == 0)
	var hy := TOP + PITCH * (step_of(notch) + _lean)
	Style.art(self, "handle_down" if _dragging else "handle_up", Vector2(slot, hy + 26.0))
