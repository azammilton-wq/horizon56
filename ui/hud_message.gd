extends Control
## One line of text on a white board below the line diagram. A message is shown
## for its time. When there is none, the duty stands there: what to do next.

const Style := preload("res://ui/hud_style.gd")
const HEIGHT := 48.0

var text := ""
var stars := -1
var time_left := 0.0
var duty := "": set = _set_duty


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


## `new_stars` from 0 to 5 are printed after the text, -1 for none.
func present(value: String, seconds: float, new_stars: int = -1) -> void:
	text = value
	stars = new_stars
	time_left = seconds
	if seconds <= 0.0:
		text = ""
	_refresh()


func _set_duty(value: String) -> void:
	if value != duty:
		duty = value
		_refresh()


func _refresh() -> void:
	visible = text != "" or duty != ""
	queue_redraw()


func _process(delta: float) -> void:
	if text != "":
		time_left -= delta
		if time_left <= 0.0:
			text = ""
			_refresh()


func _draw() -> void:
	var shown := text if text != "" else duty
	var marks := stars if text != "" else -1
	var star_w := 0.0 if marks < 0 else 150.0
	var w := minf(Style.width_of(shown, 26) + 56.0 + star_w, size.x)
	var r := Rect2((size.x - w) * 0.5, 0, w, HEIGHT)
	draw_rect(Rect2(r.position + Vector2(3, 4), r.size), Color(0, 0, 0, 0.3))
	draw_rect(r, Style.STRIP)
	Style.text(self, Rect2(r.position.x + 28, 0, w - 56 - star_w, HEIGHT), shown, 26, Style.INK, HORIZONTAL_ALIGNMENT_LEFT)
	for i in 0 if marks < 0 else 5:
		Style.star(self, Vector2(r.end.x - 142 + i * 27, 24), 11, i < marks, Style.INK)
