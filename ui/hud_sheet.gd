extends Control
## Full screen sheet used for start, pause and finish.

const Style := preload("res://ui/hud_style.gd")
enum Kind { START, PAUSE, FINISH }

var kind := Kind.START
## Area clear of cutouts, set by the Hud.
var safe := Rect2()
var stops: Array = []
var tolerance := 2.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


static func stop_text(stop: Dictionary) -> String:
	if stop.get("missed", false):
		return "Missed"
	var e := float(stop.get("error_m", 0.0))
	if absf(e) < 0.005:
		return "0.00 m"
	return "%.2f m %s" % [absf(e), "past" if e > 0.0 else "short"]


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.045, 0.038, 0.95 if kind == Kind.START else 0.82))
	var cx := safe.get_center().x
	match kind:
		Kind.START:
			var y := safe.position.y + safe.size.y * 0.5 - 290
			Style.text(self, Rect2(safe.position.x, y, safe.size.x, 100), "Metro Chalok", 84, Style.WHITE)
			draw_rect(Rect2(cx - 90, y + 104, 180, 6), Style.GREEN.lightened(0.15))
			Style.text(self, Rect2(safe.position.x, y + 122, safe.size.x, 40), "Dhaka MRT Line 6: Uttara North to Agargaon", 26, Style.MUTED)
			Style.text(self, Rect2(safe.position.x, y + 176, safe.size.x, 32), "Choose how to drive", 22, Style.WHITE)
			Style.text(self, Rect2(safe.position.x, safe.end.y - 28, safe.size.x, 26), "Map data: OpenStreetMap contributors", 16, Style.MUTED)
		Kind.PAUSE:
			Style.text(self, Rect2(safe.position.x, safe.get_center().y - 190, safe.size.x, 80), "Paused", 60, Style.WHITE)
		Kind.FINISH:
			_draw_finish(cx)


## The list ends above the button row, which the Hud puts at the bottom.
func _draw_finish(cx: float) -> void:
	var y := safe.position.y
	Style.text(self, Rect2(safe.position.x, y, safe.size.x, 64), "Trip finished", 48, Style.WHITE)
	var made := 0
	var total := 0.0
	for s: Dictionary in stops:
		if not s.get("missed", false):
			made += 1
			total += absf(float(s.get("error_m", 0.0)))
	var line := "Stops made: %d of %d" % [made, stops.size()]
	if made > 0:
		line += "     Average error: %.2f m" % (total / made)
	Style.text(self, Rect2(safe.position.x, y + 62, safe.size.x, 34), line, 24, Style.MUTED)
	var top := y + 106
	var room := safe.end.y - 104 - 16 - top
	var w := minf(760.0, safe.size.x)
	var row := minf(48.0, (room - 16.0) / maxi(stops.size(), 1))
	var box := Rect2(cx - w * 0.5, top, w, minf(room, maxf(row * stops.size() + 16.0, 120.0)))
	draw_style_box(Style.box(Style.PANEL, Color(1, 1, 1, 0.22), 2), box)
	if stops.is_empty():
		Style.text(self, box, "No stops recorded", 24, Style.MUTED)
		return
	var fs := int(clampf(row * 0.6, 12.0, 26.0))
	for i in stops.size():
		var s: Dictionary = stops[i]
		var ry := top + 8 + row * i
		if i % 2 == 1:
			draw_rect(Rect2(box.position.x + 4, ry, w - 8, row), Color(1, 1, 1, 0.05))
		var c := Style.RED if s.get("missed", false) else (Style.MINT if absf(float(s.get("error_m", 0.0))) <= tolerance else Style.AMBER)
		Style.text(self, Rect2(box.position.x + 28, ry, w * 0.55, row), str(s.get("name", "")), fs, Style.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
		Style.text(self, Rect2(box.position.x + w * 0.6, ry, w * 0.4 - 28, row), stop_text(s), fs, c, HORIZONTAL_ALIGNMENT_RIGHT)
