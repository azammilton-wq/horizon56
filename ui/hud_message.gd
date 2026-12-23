extends Control
## Short message shown over the view for a few seconds.

const Style := preload("res://ui/hud_style.gd")

var text := ""
var time_left := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


func present(value: String, seconds: float) -> void:
	text = value
	time_left = seconds
	visible = not value.is_empty() and seconds > 0.0
	queue_redraw()


func _process(delta: float) -> void:
	if visible:
		time_left -= delta
		if time_left <= 0.0:
			visible = false


func _draw() -> void:
	var w := ThemeDB.fallback_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 28).x
	w = minf(w + 56.0, size.x)
	var r := Rect2((size.x - w) * 0.5, 0, w, size.y)
	draw_style_box(Style.box(Color(0.02, 0.05, 0.04, 0.88), Style.MINT, 2), r)
	Style.text(self, r.grow_individual(-20, 0, -20, 0), text, 28, Style.WHITE)
