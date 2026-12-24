class_name Loading
extends CanvasLayer
## Loading screen: a short line whose stops are the parts of the game. The train
## stands at a part while that part is built. The last stretch, to Ready, is the
## longest: there every material of the scene is drawn once, and the train moves
## on by one step for each of them.

const Style := preload("res://ui/hud_style.gd")
## Share of the line for the parts. The rest is the stretch to Ready.
const PARTS_SHARE := 0.66

## Seconds spent on each part, for the log.
var times := ""
## A line of text under the diagram.
var note := "": set = _set_note

var _stops: Array[String] = []
var _page: Control
var _at := 0
var _share := 0.0
var _since := 0


func _init(stops: Array[String] = ["Track", "Ready"]) -> void:
	_stops = stops
	layer = 90
	_page = Control.new()
	_page.set_anchors_preset(Control.PRESET_FULL_RECT)
	_page.draw.connect(_draw_page)
	add_child(_page)


## No touch goes through to what is being built.
func _input(_event: InputEvent) -> void:
	get_viewport().set_input_as_handled()


## Shows the train at a stop and waits until the picture is on the screen.
func arrive(stop: String) -> void:
	_note_time()
	_at = _stops.find(stop)
	_share = 0.0
	_page.queue_redraw()
	await get_tree().process_frame
	await get_tree().process_frame


## Moves the train on towards the next stop, `share` from 0 to 1.
func move_on(share: float) -> void:
	_share = share
	_page.queue_redraw()


func finish() -> void:
	_note_time()
	queue_free()


func progress() -> float:
	return lerpf(_place(_at), _place(_at + 1), _share) if _at < _stops.size() - 1 else 1.0


func _set_note(v: String) -> void:
	note = v
	_page.queue_redraw()


func _note_time() -> void:
	var now := Time.get_ticks_msec()
	if _since > 0:
		times += " %s %.1f" % [_stops[_at], (now - _since) / 1000.0]
	_since = now


## Where a stop lies on the line, 0 to 1.
func _place(stop: int) -> float:
	var last := _stops.size() - 1
	if stop >= last:
		return 1.0
	return PARTS_SHARE * stop / maxf(last - 1, 1.0)


func _draw_page() -> void:
	var size := _page.size
	_page.draw_rect(Rect2(Vector2.ZERO, size), Style.STRIP)
	var left := size.x * 0.12
	var right := size.x * 0.88
	var y := size.y * 0.58
	_page.draw_string(Style.bangla(), Vector2(left, size.y * 0.30), "মেট্রো চালক", HORIZONTAL_ALIGNMENT_LEFT, -1, 72, Style.METRO_GREEN)
	Style.text(_page, Rect2(left, size.y * 0.33, 600, 60), "Metro Chalok", 48, Style.INK, HORIZONTAL_ALIGNMENT_LEFT, Style.heavy())
	_page.draw_rect(Rect2(left, y - 13, right - left, 26), Style.METRO_GREEN)
	var last := _stops.size() - 1
	for i in _stops.size():
		var x := lerpf(left + 9, right - 9, _place(i))
		_page.draw_rect(Rect2(x - 9, y - 24, 18, 48), Style.INK)
		if i > _at:
			_page.draw_rect(Rect2(x - 4.5, y - 19.5, 9, 39), Style.STRIP)
		var w := 200.0
		var align := HORIZONTAL_ALIGNMENT_RIGHT if i == last else HORIZONTAL_ALIGNMENT_CENTER
		var from := right - w if i == last else x - w * 0.5
		Style.text(_page, Rect2(from, y + 40, w, 40), _stops[i], 23, Style.INK if i >= _at else Style.INK_SOFT, align)
	Style.train(_page, Vector2(lerpf(left + 9, right - 9, progress()), y))
	Style.text(_page, Rect2(left, y + 96, right - left, 30), note, 22, Style.INK_SOFT, HORIZONTAL_ALIGNMENT_LEFT, Style.regular())
	Style.text(_page, Rect2(left, size.y - 60, right - left, 24), "Map data © OpenStreetMap contributors", 18, Style.INK_SOFT, HORIZONTAL_ALIGNMENT_LEFT, Style.regular())
