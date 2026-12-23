extends Control
## A touch button that can be held by any finger. The Hud routes touches to it.

signal hold_changed(down: bool)
signal fired()

const Style := preload("res://ui/hud_style.gd")

enum Fire { ON_PRESS, ON_RELEASE }
enum Icon { NONE, GO, BRAKE, DOORS, HORN, EMERGENCY, CAMERA, PAUSE }

## How far a finger may drift outside before the button lets go.
const SLOP := 18.0

var label := "": set = _set_label
var detail := "": set = _set_detail
var icon := Icon.NONE
var fill := Style.PANEL: set = _set_fill
var border := Color(1, 1, 1, 0.28): set = _set_border
var ink := Style.WHITE
var font_size := 24
var fire := Fire.ON_PRESS
## Seconds the button must be held before it fires. 0 fires at once.
var hold_time := 0.0
var selected := false: set = _set_selected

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
		fired.emit()


func _set_label(v: String) -> void:
	if v != label:
		label = v
		queue_redraw()


func _set_detail(v: String) -> void:
	if v != detail:
		detail = v
		queue_redraw()


func _set_fill(v: Color) -> void:
	if v != fill:
		fill = v
		queue_redraw()


func _set_border(v: Color) -> void:
	if v != border:
		border = v
		queue_redraw()


func _set_selected(v: bool) -> void:
	if v != selected:
		selected = v
		queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var c := fill
	var edge := border
	var edge_width := 2
	if selected:
		edge = Style.MINT
		edge_width = 4
	if is_held():
		c = fill.lightened(0.22)
		c.a = maxf(fill.a, 0.9)
		edge = Style.WHITE
		edge_width = 4
	draw_style_box(Style.box(c, edge, edge_width), r)
	if hold_time > 0.0 and is_held():
		var part := clampf(_held / hold_time, 0.0, 1.0)
		draw_style_box(Style.box(Style.WHITE, Color.TRANSPARENT, 0, 5),
				Rect2(14, size.y - 18, (size.x - 28) * part, 9))
	if icon == Icon.PAUSE:
		_draw_icon(size * 0.5, 22.0)
		return
	if icon != Icon.NONE:
		var icon_half := 20.0 if detail.is_empty() else 17.0
		var line := font_size * 1.25
		var total := icon_half * 2.0 + 6.0 + line + (0.0 if detail.is_empty() else 22.0)
		var y := (size.y - total) * 0.5
		_draw_icon(Vector2(size.x * 0.5, y + icon_half), icon_half)
		y += icon_half * 2.0 + 6.0
		Style.text(self, Rect2(8, y, size.x - 16, line), label, font_size, ink)
		if not detail.is_empty():
			Style.text(self, Rect2(8, y + line - 2.0, size.x - 16, 22), detail, 18, Style.WHITE)
	elif detail.is_empty():
		Style.text(self, r.grow(-10), label, font_size, ink)
	else:
		Style.text(self, Rect2(16, size.y * 0.5 - font_size * 1.35, size.x - 32, font_size * 1.4), label, font_size, ink)
		Style.text(self, Rect2(16, size.y * 0.5 + 8, size.x - 32, 30), detail, 20, Style.MUTED)


func _draw_icon(c: Vector2, s: float) -> void:
	match icon:
		Icon.GO:
			draw_colored_polygon([c + Vector2(0, -s), c + Vector2(s * 1.15, s * 0.8), c + Vector2(-s * 1.15, s * 0.8)], ink)
		Icon.BRAKE:
			draw_rect(Rect2(c - Vector2(s, s) * 0.85, Vector2(s, s) * 1.7), ink)
		Icon.PAUSE:
			draw_rect(Rect2(c + Vector2(-s * 0.75, -s), Vector2(s * 0.5, s * 2)), ink)
			draw_rect(Rect2(c + Vector2(s * 0.25, -s), Vector2(s * 0.5, s * 2)), ink)
		Icon.DOORS:
			draw_rect(Rect2(c.x - s * 1.1, c.y - s, s * 0.9, s * 1.9), ink, false, 3.0)
			draw_rect(Rect2(c.x + s * 0.2, c.y - s, s * 0.9, s * 1.9), ink, false, 3.0)
		Icon.HORN:
			draw_colored_polygon([c + Vector2(-s, -s * 0.35), c + Vector2(-s * 0.3, -s * 0.35), c + Vector2(s * 0.5, -s),
					c + Vector2(s * 0.5, s), c + Vector2(-s * 0.3, s * 0.35), c + Vector2(-s, s * 0.35)], ink)
			draw_arc(c + Vector2(s * 0.5, 0), s * 0.7, -0.9, 0.9, 10, ink, 3.0)
		Icon.EMERGENCY:
			draw_arc(c, s, 0, TAU, 28, ink, 3.0)
			draw_line(c + Vector2(0, -s * 0.55), c + Vector2(0, s * 0.15), ink, 5.0)
			draw_circle(c + Vector2(0, s * 0.55), 3.0, ink)
		Icon.CAMERA:
			draw_rect(Rect2(c.x - s * 1.2, c.y - s * 0.65, s * 2.4, s * 1.5), ink, false, 3.0)
			draw_rect(Rect2(c.x - s * 0.45, c.y - s, s * 0.9, s * 0.35), ink)
			draw_arc(c + Vector2(0, s * 0.1), s * 0.42, 0, TAU, 20, ink, 3.0)
