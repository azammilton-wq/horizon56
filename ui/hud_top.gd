extends Control
## The strip along the top: speed, next stop, trip clock.

const Style := preload("res://ui/hud_style.gd")
const HEIGHT := 104.0
const GAP := 12.0

var speed_text := "0"
var limit_text := "--"
var hint_text := ""
var drive_text := "Coasting"
var speed_color := Style.WHITE
var over := false
var station_label := "Next station"
var station_text := ""
var distance_text := ""
var door_text := "Doors closed"
var door_color := Style.MUTED
var clock_text := "0:00"

var _seen := ""


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Redraws only when something the player can see has changed.
func refresh() -> void:
	var now := "|".join([speed_text, limit_text, hint_text, drive_text, speed_color.to_html(), station_label, station_text,
			distance_text, door_text, door_color.to_html(), clock_text])
	if now != _seen:
		_seen = now
		queue_redraw()


## Rectangles of the three panels, in local coordinates.
func panels() -> Array[Rect2]:
	var speed_w := 286.0
	var clock_w := 124.0
	var out: Array[Rect2] = []
	out.append(Rect2(0, 0, speed_w, HEIGHT))
	out.append(Rect2(speed_w + GAP, 0, size.x - speed_w - clock_w - GAP * 2.0, HEIGHT))
	out.append(Rect2(size.x - clock_w, 0, clock_w, HEIGHT))
	return out


func _draw() -> void:
	var p := panels()
	var edge := Color(1, 1, 1, 0.22)
	draw_style_box(Style.box(Style.PANEL, Style.RED if over else edge, 4 if over else 2), p[0])
	draw_style_box(Style.box(Style.PANEL, edge, 2), p[1])
	draw_style_box(Style.box(Style.PANEL, edge, 2), p[2])

	var a := p[0]
	Style.text(self, Rect2(8, -2, 108, 72), speed_text, 58, speed_color, HORIZONTAL_ALIGNMENT_RIGHT)
	Style.text(self, Rect2(122, 26, 60, 36), "km/h", 20, Style.MUTED, HORIZONTAL_ALIGNMENT_LEFT)
	Style.text(self, Rect2(16, 68, a.size.x - 112, 28), drive_text, 20, Style.MUTED, HORIZONTAL_ALIGNMENT_LEFT)
	var sign_c := Vector2(a.size.x - 50, 40)
	draw_circle(sign_c, 32, Color.WHITE)
	draw_arc(sign_c, 29, 0, TAU, 40, Style.RED_FILL.lightened(0.1), 6.0)
	Style.text(self, Rect2(sign_c - Vector2(23, 20), Vector2(46, 40)), limit_text, 26, Color.BLACK)
	Style.text(self, Rect2(a.size.x - 152, 72, 146, 26), hint_text, 17, Style.AMBER, HORIZONTAL_ALIGNMENT_RIGHT)

	var b := p[1]
	draw_rect(Rect2(b.position.x + 14, 14, 6, HEIGHT - 28), Style.GREEN.lightened(0.2))
	var bx := b.position.x + 34
	var bw := b.size.x - 48
	Style.text(self, Rect2(bx, 6, bw * 0.5, 26), station_label, 18, Style.MUTED, HORIZONTAL_ALIGNMENT_LEFT)
	Style.text(self, Rect2(bx, 28, bw * 0.55, 42), station_text, 32, Style.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	Style.text(self, Rect2(bx + bw * 0.57, 8, bw * 0.43, 60), distance_text, 40, Style.WHITE, HORIZONTAL_ALIGNMENT_RIGHT)
	Style.text(self, Rect2(bx, 70, bw, 26), door_text, 20, door_color, HORIZONTAL_ALIGNMENT_LEFT)

	var c := p[2]
	Style.text(self, Rect2(c.position.x + 8, 10, c.size.x - 16, 26), "Trip time", 18, Style.MUTED)
	Style.text(self, Rect2(c.position.x + 8, 38, c.size.x - 16, 50), clock_text, 36, Style.WHITE)
