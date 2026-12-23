extends Control
## Round speedometer. The dial is drawn once; only the needle layer changes.

const Style := preload("res://ui/hud_style.gd")

const DIAMETER := 200.0
const FACE := 86.0
const MAX_KMH := 120.0
const FROM_ANGLE := deg_to_rad(150.0)
const SWEEP := deg_to_rad(240.0)

var kmh := 0.0
var limit := 80.0
## The next lower limit ahead, or 0 when there is none to prepare for.
var next_limit := 0.0
var over := false

var _needle: Control
var _seen := ""


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_needle = Control.new()
	_needle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_needle.set_anchors_preset(Control.PRESET_FULL_RECT)
	_needle.draw.connect(_draw_needle)
	add_child(_needle)


func show_speed(new_kmh: float, new_limit: float, new_next: float, is_over: bool) -> void:
	# A quarter of a km/h is less than a pixel at the needle tip.
	var now := "%d %d %d %s" % [roundi(new_kmh * 4.0), roundi(new_limit), roundi(new_next), is_over]
	if now == _seen:
		return
	_seen = now
	kmh = new_kmh
	limit = new_limit
	next_limit = new_next
	over = is_over
	_needle.queue_redraw()


func angle_of(speed: float) -> float:
	return FROM_ANGLE + SWEEP * clampf(speed, 0.0, MAX_KMH + 3.0) / MAX_KMH


func _draw() -> void:
	var c := size * 0.5
	Style.art(self, "dial", c)
	draw_arc(c, FACE - 6, FROM_ANGLE, FROM_ANGLE + SWEEP, 64, Style.INK, 1.5, true)
	var thin := PackedVector2Array()
	var thick := PackedVector2Array()
	for v in range(0, 121, 5):
		var d := Vector2.from_angle(angle_of(v))
		var big := v % 20 == 0
		var long := 17.0 if big else 12.0 if v % 10 == 0 else 7.0
		(thick if big else thin).append_array([c + d * (FACE - 6), c + d * (FACE - 6 - long)])
		if big:
			Style.text(self, Rect2(c + d * (FACE - 40) - Vector2(20, 12), Vector2(40, 24)), str(v), 18, Style.INK)
	draw_multiline(thin, Style.INK, 1.8, true)
	draw_multiline(thick, Style.INK, 3.6, true)
	Style.text(self, Rect2(c + Vector2(-30, 64), Vector2(60, 16)), "km/h", 15, Style.INK_SOFT)


func _draw_needle() -> void:
	var c := size * 0.5
	# Above the limit the scale is red, as painted on a gauge glass.
	_needle.draw_arc(c, FACE - 3, angle_of(limit), angle_of(MAX_KMH), 32, Style.RED, 6.0, true)
	if next_limit > 0.0:
		_bug(c, angle_of(next_limit), Style.YELLOW)
	_bug(c, angle_of(limit), Style.RED)
	Style.text(_needle, Rect2(c + Vector2(-34, 32), Vector2(68, 34)), "%d" % roundi(kmh), 33, Style.RED if over else Style.INK,
			HORIZONTAL_ALIGNMENT_CENTER, Style.heavy())
	var d := Vector2.from_angle(angle_of(kmh))
	var side := d.orthogonal()
	var shape := PackedVector2Array([c - d * 20 + side * 5, c - d * 20 - side * 5, c + d * (FACE - 12) - side * 1.3, c + d * (FACE - 12) + side * 1.3])
	var shadow := PackedVector2Array()
	for p in shape:
		shadow.append(p + Vector2(3, 5))
	_needle.draw_colored_polygon(shadow, Color(0, 0, 0, 0.22))
	_needle.draw_colored_polygon(shape, Style.INK)
	_needle.draw_circle(c + Vector2(1.5, 2.5), 11, Color(0, 0, 0, 0.25))
	_needle.draw_circle(c, 10, Color("2b302e"), true, -1.0, true)
	_needle.draw_circle(c - Vector2(1, 1.5), 6.5, Color("454b48"), true, -1.0, true)


## Pointer clipped to the rim of the dial.
func _bug(c: Vector2, angle: float, color: Color) -> void:
	var d := Vector2.from_angle(angle)
	var side := d.orthogonal()
	var shape := PackedVector2Array([c + d * (FACE - 17), c + d * (FACE + 9) + side * 9.5, c + d * (FACE + 9) - side * 9.5])
	_needle.draw_colored_polygon(shape, color)
	shape.append(shape[0])
	_needle.draw_polyline(shape, Style.DESK_DARK, 1.6, true)
