extends Control
## A touch control that can be held by any finger. The Hud routes touches to it.
## It is drawn as a real control on the desk, or as a printed row on paper.

signal hold_changed(down: bool)
signal fired()
## Let go before hold_time was over.
signal too_short()

const Style := preload("res://ui/hud_style.gd")

enum Fire { ON_PRESS, ON_RELEASE }
## DESK: a drawn control. ROW: a ruled line of a printed form. SOLID: the main
## action of a form, in solid ink. MARK: drawn by something else.
enum Look { DESK, ROW, SOLID, MARK }

## How far a finger may drift outside before the button lets go.
const SLOP := 18.0

var label := "": set = _set_label
var look := Look.DESK
var fire := Fire.ON_PRESS
## Seconds the button must be held before it fires. 0 fires at once.
var hold_time := 0.0

# Look.DESK
## Name of the picture without "_up" or "_down".
var art := ""
## Where the middle of the control sits in this rectangle, 0 to 1.
var art_at := Vector2(0.5, 0.5)
var art_scale := 1.0
## Letters on the moving cap, and how far the cap rises over the desk.
var cap_text := ""
var cap_size := 26
var cap_ink := Color.WHITE
var cap_rise := Vector2(13.0, 6.0)  # up, down
## Engraved plate below the control.
var plate_text := "": set = _set_plate_text
var plate_fill := Style.ENGRAVED
var plate_ink := Style.INK
## Pilot lamp above the control.
var has_lamp := false
var lamp_on := false: set = _set_lamp_on

# Look.ROW and Look.SOLID
var note := "": set = _set_note
var selected := false: set = _set_selected
## One of several to choose from, so there is room for the pointer.
var can_select := false
var font_size := 30
## Printed at the right-hand end of the row, like a figure in a form.
var value := "": set = _set_value
## A rule at the right-hand side, between boxes that stand next to each other.
var ruled_right := false
## Stars of a career level at the right-hand end, 0 to 3, -1 for none.
var stars := -1: set = _set_stars

var _inside := {}
var _held := 0.0
var _done := false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	# Godot turns _process on just before _ready, so this cannot go in _init.
	set_process(false)


func is_held() -> bool:
	return not _inside.is_empty()


func hit(point: Vector2) -> bool:
	return is_visible_in_tree() and get_global_rect().has_point(point)


func finger_down(id: int, _point: Vector2) -> void:
	_enter(id)


func finger_move(id: int, point: Vector2) -> void:
	var now_in := get_global_rect().grow(SLOP).has_point(point)
	if now_in and not _inside.has(id):
		# Only held controls pick a returning finger up again. A press-once
		# button must not fire twice from one touch.
		if fire == Fire.ON_RELEASE or hold_changed.has_connections():
			_enter(id)
	elif not now_in and _inside.has(id):
		_leave(id)


func finger_up(id: int, cancelled: bool) -> void:
	if not _inside.has(id):
		return
	_leave(id)
	if fire == Fire.ON_RELEASE and not cancelled and not is_held():
		fired.emit()


func let_go() -> void:
	if is_held():
		_inside.clear()
		_released()


func _enter(id: int) -> void:
	var was := is_held()
	_inside[id] = true
	if was:
		return
	_held = 0.0
	_done = false
	queue_redraw()
	hold_changed.emit(true)
	if fire == Fire.ON_PRESS:
		if hold_time <= 0.0:
			fired.emit()
		else:
			set_process(true)


func _leave(id: int) -> void:
	_inside.erase(id)
	if not is_held():
		if hold_time > 0.0 and not _done:
			too_short.emit()
		_released()


func _released() -> void:
	set_process(false)
	_held = 0.0
	queue_redraw()
	hold_changed.emit(false)


func _process(delta: float) -> void:
	_held += delta
	queue_redraw()
	if _held >= hold_time and not _done:
		_done = true
		set_process(false)
		GameSettings.vibrate(40)
		fired.emit()


func _set_label(v: String) -> void:
	label = v
	queue_redraw()


func _set_plate_text(v: String) -> void:
	plate_text = v
	queue_redraw()


func _set_note(v: String) -> void:
	if v != note:
		note = v
		queue_redraw()


func _set_value(v: String) -> void:
	if v != value:
		value = v
		queue_redraw()


func _set_stars(v: int) -> void:
	stars = v
	queue_redraw()


func _set_selected(v: bool) -> void:
	selected = v
	queue_redraw()


func _set_lamp_on(v: bool) -> void:
	if v != lamp_on:
		lamp_on = v
		queue_redraw()


func _draw() -> void:
	match look:
		Look.DESK: _draw_desk()
		Look.ROW: _draw_row()
		Look.SOLID: _draw_solid()


func _draw_desk() -> void:
	var down := is_held()
	# A mushroom that needs holding sinks as the time runs, then stays down.
	var at := size * art_at
	Style.art(self, art + ("_down" if down else "_up"), at, art_scale)
	if cap_text != "":
		var rise := (cap_rise.y if down else cap_rise.x) * art_scale
		var r := Rect2(0, at.y - rise - 30, size.x, 60)
		var ink := cap_ink
		Style.text(self, Rect2(r.position + Vector2(0, 1.5), r.size), cap_text, cap_size, Color(0, 0, 0, 0.35) if ink.v > 0.5 else Color(1, 1, 1, 0.35), HORIZONTAL_ALIGNMENT_CENTER, Style.heavy())
		Style.text(self, r, cap_text, cap_size, ink, HORIZONTAL_ALIGNMENT_CENTER, Style.heavy())
	if has_lamp:
		Style.art(self, "lamp_on" if lamp_on else "lamp_off", Vector2(at.x, at.y - 60.0))
	if plate_text != "":
		Style.plate(self, Vector2(at.x, size.y - 12.0), plate_text, 17, plate_fill, plate_ink)
	if hold_time > 0.0 and _held > 0.0:
		# The hold time fills a line along the plate.
		var w := size.x - 20.0
		draw_rect(Rect2(10, size.y - 1, w, 5), Style.DESK_DARK)
		draw_rect(Rect2(10, size.y - 1, w * clampf(_held / hold_time, 0.0, 1.0), 5), Style.YELLOW)


func _draw_row() -> void:
	var ink := Style.INK
	if is_held():
		draw_rect(Rect2(Vector2.ZERO, size), Color(Style.METRO_GREEN, 0.16))
	if selected:
		var c := Vector2(28, size.y * 0.5)
		draw_colored_polygon(PackedVector2Array([c + Vector2(-9, -13), c + Vector2(12, 0), c + Vector2(-9, 13)]), Style.METRO_GREEN)
	Style.across(self, 0, size.x, size.y - 1, Style.RULE, 2.0)
	if ruled_right:
		Style.down(self, size.x - 1, 0, size.y, Style.RULE, 2.0)
	if value != "":
		Style.text(self, Rect2(size.x * 0.5, 0, size.x * 0.5 - 24, size.y), value, font_size - 4, Style.METRO_GREEN, HORIZONTAL_ALIGNMENT_RIGHT, Style.heavy())
	var x := 56.0 if can_select else 24.0
	var right := 16.0
	if stars >= 0:
		right = 122.0
		for i in 3:
			Style.star(self, Vector2(size.x - 92 + i * 32, size.y * 0.5), 13, i < stars, Style.INK)
	if note == "":
		Style.text(self, Rect2(x, 0, size.x - x - right, size.y), label, font_size, ink, HORIZONTAL_ALIGNMENT_LEFT)
		return
	Style.text(self, Rect2(x, size.y * 0.5 - 38, size.x - x - right, 40), label, font_size, ink, HORIZONTAL_ALIGNMENT_LEFT)
	Style.text(self, Rect2(x, size.y * 0.5 + 6, size.x - x - right, 26), note, 20, Style.INK_SOFT, HORIZONTAL_ALIGNMENT_LEFT, Style.regular())


func _draw_solid() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Style.METRO_GREEN.darkened(0.25) if is_held() else Style.METRO_GREEN)
	Style.text(self, Rect2(24, 0, size.x - 48, size.y), label, font_size, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, Style.heavy())
	# The arrow of a platform sign points the way on.
	var c := Vector2(size.x - 42, size.y * 0.5)
	draw_line(c - Vector2(18, 0), c + Vector2(12, 0), Color.WHITE, 5.0)
	draw_polyline([c + Vector2(0, -13), c + Vector2(13, 0), c + Vector2(0, 13)], Color.WHITE, 5.0)
