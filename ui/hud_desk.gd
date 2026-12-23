extends Control
## The enamelled desk: its outline, the duty card and the indicator lamps.
## The controls on it are separate, so a press does not redraw the desk.

const Style := preload("res://ui/hud_style.gd")
const ENAMEL := preload("res://ui/art/enamel.png")

const CARD_WIDTH := 196.0

## Height of the desk top edge, and of the raised console at the left (0: none).
var top := 0.0
var console_top := 0.0
var console_right := 0.0
## Middle of the speedometer, which stands proud of the desk.
var gauge := Vector2.ZERO
## Top left of the duty card, when there is room for it.
var card := Vector2.ZERO
var card_shown := false

## "Due" on the way, "Leave" at a station.
var due_label := "Due"
var due_text := "": set = _set_due
var now_text := "": set = _set_now
## Legends of the four lamp windows, and which are lit.
var lamps: Array[String] = ["DOORS SHUT", "AUTO", "FAST", "EMERG"]
var lit: Array[bool] = [false, false, false, false]

var _cards: Control


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	_cards = Control.new()
	_cards.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cards.draw.connect(_draw_card)
	add_child(_cards)


func redraw() -> void:
	queue_redraw()
	_cards.queue_redraw()


func set_lamps(now: Array[bool]) -> void:
	if now != lit:
		lit = now
		_cards.queue_redraw()


func _set_due(v: String) -> void:
	if v != due_text:
		due_text = v
		_cards.queue_redraw()


func _set_now(v: String) -> void:
	if v != now_text:
		now_text = v
		_cards.queue_redraw()


## True where the desk covers the view.
func covers(point: Vector2) -> bool:
	if point.y >= top or (point.x < console_right and point.y >= console_top and console_top > 0.0):
		return true
	return gauge != Vector2.ZERO and point.distance_to(gauge) < 112.0


## The upper edge from left to right.
func _outline() -> PackedVector2Array:
	var e := PackedVector2Array()
	if console_top > 0.0:
		_corner(e, Vector2(console_right, console_top), 14.0, 1.0)
		e.append(Vector2(console_right, top - 10.0))
		e.append(Vector2(console_right + 10.0, top))
	else:
		e.append(Vector2(0, top))
	if gauge != Vector2.ZERO:
		var r := 112.0
		var half := acos(clampf((gauge.y - top) / r, -1.0, 1.0))
		for i in 25:
			e.append(gauge + Vector2.from_angle(-PI / 2.0 + lerpf(-half, half, i / 24.0)) * r)
	e.append(Vector2(size.x, top))
	return e


func _corner(e: PackedVector2Array, at: Vector2, r: float, _side: float) -> void:
	e.append(Vector2(0, at.y))
	for i in 7:
		e.append(at + Vector2(-r, r) + Vector2.from_angle(-PI / 2.0 + i / 6.0 * PI / 2.0) * r)


func _draw() -> void:
	var edge := _outline()
	var shape := edge.duplicate()
	shape.append(Vector2(size.x, size.y))
	shape.append(Vector2(0, size.y))
	var uv := PackedVector2Array()
	for p in shape:
		uv.append(p / 170.0)
	var shadow := PackedVector2Array()
	for p in edge:
		shadow.append(p - Vector2(0, 3))
	draw_polyline(shadow, Color(0, 0, 0, 0.35), 7.0, true)
	draw_polygon(shape, PackedColorArray([Color.WHITE]), uv, ENAMEL)
	# The rolled edge of the sheet: bright on the bend, darker below it.
	_offset_line(edge, 12.0, Color(0, 0, 0, 0.13), 9.0)
	_offset_line(edge, 4.0, Color(1, 1, 1, 0.30), 6.0)
	_offset_line(edge, 0.5, Color("2a332e"), 2.0)
	for x: float in [console_right + 26.0 if console_top > 0.0 else 26.0, size.x - 26.0]:
		Style.screw(self, Vector2(x, top + 26.0), x < 100.0)


func _offset_line(edge: PackedVector2Array, by: float, color: Color, width: float) -> void:
	var line := PackedVector2Array()
	for i in edge.size():
		var a := edge[maxi(i - 1, 0)]
		var b := edge[mini(i + 1, edge.size() - 1)]
		line.append(edge[i] + (b - a).normalized().orthogonal() * -by)
	draw_polyline(line, color, width, true)


func _draw_card() -> void:
	if not card_shown:
		return
	# Timetable card in a steel clip, with the time now beneath the time due.
	var r := Rect2(card, Vector2(CARD_WIDTH, 78))
	_cards.draw_rect(Rect2(r.position + Vector2(3, 4), r.size), Color(0, 0, 0, 0.35))
	_cards.draw_rect(r, Style.PAPER)
	Style.across(_cards, r.position.x, r.end.x, r.position.y + 39, Style.RULE, 1.5)
	for i in 2:
		var row := Rect2(r.position.x + 13, r.position.y + i * 39, r.size.x - 26, 39)
		Style.text(_cards, row, [due_label, "Now"][i], 18, Style.INK_SOFT, HORIZONTAL_ALIGNMENT_LEFT, Style.regular())
		Style.text(_cards, row, [due_text, now_text][i], 26, Style.INK, HORIZONTAL_ALIGNMENT_RIGHT)

	# The clip that holds the card.
	for x: float in [r.position.x - 3.0, r.end.x - 5.0]:
		_cards.draw_rect(Rect2(x, r.position.y + 24, 8, 30), Color("7d8682"))
		_cards.draw_rect(Rect2(x, r.position.y + 24, 3, 30), Color("c3cac6"))

	# Indicator windows: dark until lit from behind.
	var colors: Array[Color] = [Color("dfe9dc"), Color("58c98a"), Style.YELLOW, Color("e8352f")]
	var box := Rect2(card + Vector2(0, 86), Vector2(CARD_WIDTH, 72))
	_cards.draw_rect(box, Color("101413"))
	for i in 4:
		var w := Rect2(box.position + Vector2(3, 3), Vector2(CARD_WIDTH - 6, 32))
		if i > 0:
			w = Rect2(box.position + Vector2(3 + (i - 1) * 63.5, 37), Vector2(62.5, 32))
		_cards.draw_rect(w, colors[i] if lit[i] else Color("272e2b"))
		Style.across(_cards, w.position.x, w.end.x, w.position.y, Color(1, 1, 1, 0.22), 1.5)
		Style.text(_cards, w, lamps[i], 18 if i == 0 else 16, Style.INK if lit[i] and i != 3 else Color.WHITE if lit[i] else Color("87918c"), HORIZONTAL_ALIGNMENT_CENTER, Style.heavy())
