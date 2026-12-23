extends Control
## Platform-edge ruler for the last 20 m, with the stop mark. Distances are
## spread out near the mark, so the final metre is easy to judge.

const Style := preload("res://ui/hud_style.gd")
const HEIGHT := 70.0
const RANGE := 20.0
const PAST := 5.0
const NUMBERS: Array[float] = [20.0, 15.0, 10.0, 5.0, 3.0, 2.0, 1.0, -1.0, -2.0, -5.0]

var distance := 0.0: set = _set_distance
var tolerance := 2.0: set = _set_tolerance


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## 1 at 20 m, 0 at the mark, negative past it.
static func spread(d: float) -> float:
	return signf(d) * pow(absf(d) / RANGE, 0.6)


func x_of(d: float) -> float:
	var lo := spread(RANGE)
	var hi := spread(-PAST)
	return 26.0 + (size.x - 52.0) * (lo - spread(clampf(d, -PAST, RANGE))) / (lo - hi)


func _set_distance(v: float) -> void:
	if not is_equal_approx(v, distance):
		distance = v
		queue_redraw()


func _set_tolerance(v: float) -> void:
	tolerance = v
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(4, 5, size.x, size.y), Color(0, 0, 0, 0.3))
	draw_rect(Rect2(Vector2.ZERO, size), Style.STRIP)
	# Where the doors may open.
	var a := x_of(tolerance)
	var b := x_of(-tolerance)
	draw_rect(Rect2(a, 0, b - a, 40), Style.METRO_GREEN)
	draw_rect(Rect2(0, 0, a, 8), Style.YELLOW)
	draw_rect(Rect2(b, 0, size.x - b, 8), Style.YELLOW)
	for m in range(-int(PAST), int(RANGE) + 1):
		var x := x_of(m)
		var on_green := absf(m) <= tolerance
		var long := 16.0 if m % 5 == 0 else 10.0
		Style.down(self, x, 40 - long, 40, Style.STRIP if on_green else Style.INK, 2.5 if m % 5 == 0 else 1.6)
	for n in NUMBERS:
		Style.text(self, Rect2(x_of(n) - 20, 45, 40, 20), "%d" % int(absf(n)), 18, Style.INK)
	# The stop mark, as on the platform: a red board across the line.
	var zero := x_of(0.0)
	draw_rect(Rect2(zero - 3.5, 0, 7, 42), Style.RED)
	draw_rect(Rect2(zero - 27, 44, 54, 22), Style.RED)
	Style.text(self, Rect2(zero - 27, 44, 54, 22), "STOP", 18, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, Style.heavy())
	# The front of the train.
	var x := x_of(distance)
	var shape := PackedVector2Array([Vector2(x, 36), Vector2(x - 15, 10), Vector2(x - 15, 0), Vector2(x + 15, 0), Vector2(x + 15, 10)])
	draw_colored_polygon(shape, Style.INK)
	shape.append(shape[0])
	draw_polyline(shape, Style.STRIP, 2.5, true)
