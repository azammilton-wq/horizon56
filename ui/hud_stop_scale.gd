extends Control
## Close-up stopping scale for the last 20 m. Distances are spread out near the
## stop mark, so the final metre is easy to judge.

const Style := preload("res://ui/hud_style.gd")
const RANGE := 20.0
const PAST := 5.0
const TICKS: Array[float] = [20.0, 10.0, 5.0, 2.0, 1.0, 0.0, -1.0, -2.0, -5.0]

var distance := 0.0: set = _set_distance
var tolerance := 2.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## 1 at 20 m, 0 at the mark, negative past it.
static func spread(d: float) -> float:
	return signf(d) * sqrt(absf(d) / RANGE)


func x_of(d: float) -> float:
	var lo := spread(RANGE)
	var hi := spread(-PAST)
	return 34.0 + (size.x - 68.0) * (lo - spread(clampf(d, -PAST, RANGE))) / (lo - hi)


func _set_distance(v: float) -> void:
	if not is_equal_approx(v, distance):
		distance = v
		queue_redraw()


func _draw() -> void:
	var good := absf(distance) <= tolerance
	draw_style_box(Style.box(Style.PANEL, Style.MINT if good else Color(1, 1, 1, 0.22), 3 if good else 2), Rect2(Vector2.ZERO, size))
	var y := 44.0
	draw_rect(Rect2(x_of(RANGE), y - 5, x_of(-PAST) - x_of(RANGE), 10), Color(1, 1, 1, 0.25))
	draw_rect(Rect2(x_of(tolerance), y - 9, x_of(-tolerance) - x_of(tolerance), 18), Style.GREEN.lightened(0.15))
	for t in TICKS:
		var x := x_of(t)
		var zero := t == 0.0
		draw_line(Vector2(x, y - (20 if zero else 11)), Vector2(x, y + (20 if zero else 11)), Style.WHITE, 4.0 if zero else 2.0)
		var caption := "STOP" if zero else "%d" % int(absf(t))
		# Labels beside the mark would run into it, so only the wide gaps get one.
		if zero or absf(t) >= 2.0:
			Style.text(self, Rect2(x - 26, y + 18, 52, 24), caption, 16, Style.WHITE if zero else Style.MUTED)
	var mx := x_of(distance)
	var c := Style.MINT if good else (Style.RED if distance < 0.0 else Style.AMBER)
	draw_colored_polygon([Vector2(mx, y + 2), Vector2(mx - 14, y - 28), Vector2(mx + 14, y - 28)], c)
	draw_polyline([Vector2(mx, y + 2), Vector2(mx - 14, y - 28), Vector2(mx + 14, y - 28), Vector2(mx, y + 2)], Color.BLACK, 2.0)
