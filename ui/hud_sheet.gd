extends Control
## The printed matter behind the buttons of every screen but driving: the
## station board and departure list, the pause and graphics forms, the driver's
## trip sheet and the paper under the credits.

const Style := preload("res://ui/hud_style.gd")
const INK_MASK := preload("res://ui/art/ink.png")

## Same numbers as Hud.Screen.
enum Kind { START, DRIVING, PAUSED, FINISHED, GRAPHICS, CREDITS, SETTINGS, FREE, WEATHER, ENDED, CAREER, LEVEL, RESULT, DEPOT_START, FAILED, LAP, SHIFT_END }

const STAMP_SHADER := "shader_type canvas_item;
uniform sampler2D ink : repeat_enable;
varying vec2 at;
void vertex() { at = VERTEX; }
void fragment() { COLOR.a *= texture(ink, at / 190.0).r; }"

var screen: Kind = Kind.START
## Set by the Hud: area clear of cutouts, and where the board and papers are.
var safe := Rect2()
var board := Rect2()
var paper := Rect2()
var side := Rect2()
var stops: Array = []
var summary := {}
## Upright rule between the two groups of boxes on the free drive form.
var split := Rect2()
var split_top := Rect2()
## At the head of the free drive form.
var form_note := ""
## Departure time on the start screen.
var time_text := "08:10"
var held_text := ""
var mode_name := ""
## Restart notice on the graphics form.
var notice := ""
## What the career sheets and the failed trip sheet print: title, note, stars,
## lines (pairs of a label and a text) and text.
var card := {}

var _stamp: Control


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stamp = Control.new()
	_stamp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shader := Shader.new()
	shader.code = STAMP_SHADER
	var ink := ShaderMaterial.new()
	ink.shader = shader
	ink.set_shader_parameter("ink", INK_MASK)
	_stamp.material = ink
	_stamp.draw.connect(_draw_stamp)
	add_child(_stamp)


static func stop_text(stop: Dictionary) -> String:
	if stop.get("missed", false):
		return "Missed"
	var text := TripScore.error_text(float(stop.get("error_m", 0.0)))
	return "0.0 m" if text == "on the mark" else text


func _draw() -> void:
	_stamp.visible = screen == Kind.FINISHED and not summary.is_empty()
	match screen:
		Kind.START: _draw_start()
		Kind.PAUSED: _draw_note("Train held")
		Kind.ENDED: _draw_note("End of the drive")
		Kind.SETTINGS:
			_sheet(paper)
			_heading(paper, "Settings", 84.0)
			Style.text(self, Rect2(paper.get_center().x + 24, paper.position.y, 300, 81), "Volume", 26, Style.INK_SOFT, HORIZONTAL_ALIGNMENT_LEFT, Style.regular())
			Style.down(self, paper.get_center().x, paper.position.y + 84, paper.end.y - Style.MIN_TOUCH, Style.INK, 3.0)
		Kind.FREE:
			_sheet(paper)
			_heading(paper, "Free drive", 84.0, form_note)
			for rule: Rect2 in [split, split_top]:
				Style.down(self, rule.position.x, rule.position.y, rule.end.y, Style.INK, 3.0)
		Kind.WEATHER:
			_sheet(paper)
			_heading(paper, "Time and weather", 84.0)
		Kind.FINISHED: _draw_trip_sheet()
		Kind.GRAPHICS: _draw_graphics()
		Kind.CAREER, Kind.LEVEL, Kind.RESULT, Kind.DEPOT_START, Kind.FAILED, Kind.LAP, Kind.SHIFT_END: _draw_card()
		Kind.CREDITS:
			_sheet(paper)
			_heading(paper, "Credits and licences", 84.0)


func _draw_card() -> void:
	_sheet(paper)
	_heading(paper, card.get("title", ""), 84.0, card.get("note", ""))
	var y := paper.position.y + 84.0
	if card.has("stars"):
		var most: int = card.get("of", 3)
		for i in most:
			Style.star(self, Vector2(paper.get_center().x + (i - (most - 1) * 0.5) * 76, y + 50), 30, i < int(card.stars), Style.INK)
		y += 96.0
	for line: Array in card.get("lines", []):
		Style.text(self, Rect2(paper.position.x + 24, y, 150, 44), line[0], 20, Style.INK_SOFT, HORIZONTAL_ALIGNMENT_LEFT, Style.regular())
		Style.text(self, Rect2(paper.position.x + 184, y, paper.size.x - 208, 44), line[1], 24, Style.INK, HORIZONTAL_ALIGNMENT_LEFT)
		Style.across(self, paper.position.x, paper.end.x, y + 44, Style.RULE, 1.5)
		y += 44.0
	var words: String = card.get("text", "")
	if words != "":
		draw_multiline_string(Style.regular(), Vector2(paper.position.x + 24, y + 44), words, HORIZONTAL_ALIGNMENT_LEFT, paper.size.x - 48, 28, 6, Style.INK)


func _sheet(r: Rect2) -> void:
	draw_rect(Rect2(r.position + Vector2(5, 6), r.size), Color(0, 0, 0, 0.3))
	draw_rect(r, Style.PAPER)


func _heading(r: Rect2, title: String, height: float, note := "") -> void:
	var w := Style.width_of(title, 32, Style.heavy())
	Style.text(self, Rect2(r.position.x + 24, r.position.y, r.size.x - 48, height), title, 32, Style.INK, HORIZONTAL_ALIGNMENT_LEFT, Style.heavy())
	Style.text(self, Rect2(r.position.x + 48 + w, r.position.y, r.size.x - 72 - w, height), note, 22, Style.INK_SOFT, HORIZONTAL_ALIGNMENT_RIGHT, Style.regular())
	draw_rect(Rect2(r.position.x, r.position.y + height - 3, r.size.x, 3), Style.INK)


func _draw_start() -> void:
	# A platform name board on two hangers, like the ones in the stations.
	var b := board
	var plate := Rect2(b.position.x, b.position.y + 46, b.size.x, b.size.y - 46)
	for x: float in [b.position.x + 74, b.end.x - 74]:
		draw_rect(Rect2(x - 4, 0, 8, plate.position.y), Color("59635e"))
		draw_rect(Rect2(x - 4, 0, 3, plate.position.y), Color("a9b3ae"))
		draw_rect(Rect2(x - 15, plate.position.y - 8, 30, 10), Color("454e4a"))
	draw_rect(Rect2(plate.position + Vector2(5, 6), plate.size), Color(0, 0, 0, 0.3))
	draw_rect(plate, Color("c9d0cb"))
	draw_rect(plate.grow(-4), Style.METRO_GREEN)
	var foot := 40.0
	draw_rect(Rect2(plate.position.x + 4, plate.end.y - foot, plate.size.x - 8, foot - 4), Style.STRIP)
	Style.text(self, Rect2(plate.position.x + 24, plate.end.y - foot, plate.size.x - 48, foot - 4), "MRT Line 6", 21, Style.METRO_GREEN, HORIZONTAL_ALIGNMENT_LEFT)
	Style.text(self, Rect2(plate.position.x + 24, plate.end.y - foot, plate.size.x - 48, foot - 4), "Uttara North %s Agargaon" % Style.ARROW, 21, Style.INK, HORIZONTAL_ALIGNMENT_RIGHT)
	var middle := plate.position.y + (plate.size.y - foot) * 0.5
	# Bangla letters hang from their head line, so they are placed by eye.
	draw_string(Style.bangla(), Vector2(plate.position.x, middle + 6), "মেট্রো চালক", HORIZONTAL_ALIGNMENT_CENTER, plate.size.x, 66, Color.WHITE)
	Style.text(self, Rect2(plate.position.x, middle + 22, plate.size.x, 40), "Metro Chalok", 42, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, Style.heavy())

	_sheet(paper)
	Style.text(self, Rect2(paper.position.x + 24, paper.position.y, paper.size.x - 48, 44), "Departures", 24, Style.INK, HORIZONTAL_ALIGNMENT_LEFT, Style.heavy())
	Style.text(self, Rect2(paper.position.x + 24, paper.position.y, paper.size.x - 48, 44), time_text, 24, Style.INK, HORIZONTAL_ALIGNMENT_RIGHT)
	draw_rect(Rect2(paper.position.x, paper.position.y + 41, paper.size.x, 3), Style.INK)
	_sheet(side)


func _draw_note(title: String) -> void:
	_sheet(paper)
	Style.text(self, Rect2(paper.position.x + 24, paper.position.y + 10, paper.size.x - 48, 40), title, 34, Style.INK, HORIZONTAL_ALIGNMENT_LEFT, Style.heavy())
	Style.text(self, Rect2(paper.position.x + 24, paper.position.y + 50, paper.size.x - 48, 30), held_text, 22, Style.INK_SOFT, HORIZONTAL_ALIGNMENT_LEFT, Style.regular())
	draw_rect(Rect2(paper.position.x, paper.position.y + 89, paper.size.x, 3), Style.INK)


func _draw_graphics() -> void:
	_sheet(paper)
	_heading(paper, "Graphics", 84.0)
	if notice != "":
		draw_multiline_string(Style.regular(), paper.position + Vector2(24, 124), notice, HORIZONTAL_ALIGNMENT_LEFT, paper.size.x - 48, 24, 12, Style.INK)


const HEAD := 72.0
const COLUMN_HEAD := 36.0
const FOOT := 126.0
## Right edge of each column as a share of the width. Numbers line up on the right.
const COLUMNS := {"Due": 0.45, "Arrived": 0.60, "Stop": 0.79, "Stars": 0.97}


func _draw_trip_sheet() -> void:
	var p := paper
	_sheet(p)
	_sheet(side)
	_heading(p, "Driver's trip sheet", HEAD, mode_name)
	var x := p.position.x + 24.0
	var y := p.position.y + HEAD
	Style.text(self, Rect2(x, y, 200, COLUMN_HEAD), "Station", 19, Style.INK_SOFT, HORIZONTAL_ALIGNMENT_LEFT, Style.regular())
	for title: String in COLUMNS:
		var right := p.position.x + p.size.x * float(COLUMNS[title])
		Style.text(self, Rect2(right - 150, y, 150, COLUMN_HEAD), title, 19, Style.INK_SOFT, HORIZONTAL_ALIGNMENT_RIGHT, Style.regular())
	y += COLUMN_HEAD
	Style.across(self, p.position.x, p.end.x, y, Style.RULE, 2.0)
	var rows := maxi(stops.size(), 8)
	var h := (p.size.y - HEAD - COLUMN_HEAD - FOOT) / rows
	for i in rows:
		Style.across(self, p.position.x, p.end.x, y + (i + 1) * h, Style.INK if i == rows - 1 else Style.RULE, 3.0 if i == rows - 1 else 1.5)
	for i in stops.size():
		_draw_stop(stops[i], y + i * h, h)
	for i in stops.size():
		for n in 5:
			Style.star(self, Vector2(p.position.x + p.size.x * float(COLUMNS["Stars"]) - 10 - (4 - n) * 24, y + (i + 0.5) * h), 10,
					n < int(stops[i].get("stars", 0)), Style.INK)
	if summary.is_empty():
		return
	var foot := p.end.y - FOOT
	Style.text(self, Rect2(x, foot + 14, 330, 56), "%d of 100" % roundi(summary.points), 46, Style.INK, HORIZONTAL_ALIGNMENT_LEFT, Style.heavy())
	var best := "Your best trip so far" if summary.new_best else "Best %d of 100" % roundi(summary.best) if summary.best >= 0.0 else ""
	Style.text(self, Rect2(x, foot + 74, 330, 34), best, 22, Style.INK_SOFT, HORIZONTAL_ALIGNMENT_LEFT, Style.regular())
	for i in 5:
		Style.star(self, Vector2(x + 285 + i * 42, foot + 44), 18, i < int(summary.stars), Style.INK)
	_stamp.position = Vector2(p.position.x + p.size.x * 0.80, foot + 50)
	_stamp.rotation = deg_to_rad(-6.0)
	_stamp.queue_redraw()


func _draw_stop(stop: Dictionary, y: float, h: float) -> void:
	var p := paper
	var missed: bool = stop.get("missed", false)
	var size_ := mini(24, floori(h * 0.82))
	Style.text(self, Rect2(p.position.x + 24, y, p.size.x * 0.3, h), str(stop.get("name", "")), size_, Style.INK, HORIZONTAL_ALIGNMENT_LEFT)
	var late: bool = stop.get("late", false)
	var cells := {
		"Due": TripScore.clock(stop.due, stop.get("clock", TripScore.START_CLOCK)) if stop.has("due") else "",
		"Arrived": "" if missed or not stop.has("actual") else TripScore.clock(stop.actual, stop.get("clock", TripScore.START_CLOCK)),
		"Stop": stop_text(stop),
	}
	for title: String in cells:
		var right := p.position.x + p.size.x * float(COLUMNS[title])
		var red := (title == "Stop" and missed) or (title == "Arrived" and late)
		Style.text(self, Rect2(right - 170, y, 170, h), cells[title], size_, Style.RED if red else Style.INK, HORIZONTAL_ALIGNMENT_RIGHT, Style.bold() if red or title == "Stop" else Style.regular())


## Rubber stamp with the verdict, in green for a pass and red for a fail.
func _draw_stamp() -> void:
	var words := str(summary.get("verdict", ""))
	var ink := Style.METRO_GREEN if int(summary.get("stars", 0)) >= 3 and words != "STATION MISSED" else Style.RED
	var w := minf(Style.width_of(words, 34, Style.heavy()) + 44.0, paper.size.x * 0.38)
	var r := Rect2(-w * 0.5, -40, w, 80)
	_stamp.draw_rect(r, ink, false, 5.0)
	_stamp.draw_rect(r.grow(-8), ink, false, 1.8)
	Style.text(_stamp, r.grow(-16), words, 34, ink, HORIZONTAL_ALIGNMENT_CENTER, Style.heavy())
