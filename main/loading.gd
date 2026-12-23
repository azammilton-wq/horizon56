class_name Loading
extends CanvasLayer
## Loading screen: a short line whose stops are the parts of the game. The
## train arrives at each one just before that part is built.

const Style := preload("res://ui/hud_style.gd")
const STOPS: Array[String] = ["Track", "City", "Train", "Driver"]

var _page: Control
var _at := 0
var _since := 0
## Seconds spent on each part, for the log.
var times := ""


func _init() -> void:
	layer = 90
	_page = Control.new()
	_page.set_anchors_preset(Control.PRESET_FULL_RECT)
	_page.draw.connect(_draw_page)
	add_child(_page)


## Shows the train at a stop and waits until the picture is on the screen.
func arrive(stop: String) -> void:
	_note_time()
	_at = STOPS.find(stop)
	_page.queue_redraw()
	await get_tree().process_frame
	await get_tree().process_frame


func finish() -> void:
	_note_time()
	queue_free()


func _note_time() -> void:
	var now := Time.get_ticks_msec()
	if _since > 0:
		times += " %s %.1f" % [STOPS[_at], (now - _since) / 1000.0]
	_since = now


func _draw_page() -> void:
	var size := _page.size
	_page.draw_rect(Rect2(Vector2.ZERO, size), Style.STRIP)
	var left := size.x * 0.12
	var right := size.x * 0.88
	var y := size.y * 0.58
	_page.draw_string(Style.bangla(), Vector2(left, size.y * 0.30), "মেট্রো চালক", HORIZONTAL_ALIGNMENT_LEFT, -1, 72, Style.METRO_GREEN)
	Style.text(_page, Rect2(left, size.y * 0.33, 600, 60), "Metro Chalok", 48, Style.INK, HORIZONTAL_ALIGNMENT_LEFT, Style.heavy())
	_page.draw_rect(Rect2(left, y - 13, right - left, 26), Style.METRO_GREEN)
	for i in STOPS.size():
		var x := lerpf(left + 9, right - 9, i / float(STOPS.size() - 1))
		_page.draw_rect(Rect2(x - 9, y - 24, 18, 48), Style.INK)
		if i > _at:
			_page.draw_rect(Rect2(x - 4.5, y - 19.5, 9, 39), Style.STRIP)
		var w := 200.0
		var align := HORIZONTAL_ALIGNMENT_LEFT if i == 0 else HORIZONTAL_ALIGNMENT_RIGHT if i == STOPS.size() - 1 else HORIZONTAL_ALIGNMENT_CENTER
		var from := left if i == 0 else right - w if i == STOPS.size() - 1 else x - w * 0.5
		Style.text(_page, Rect2(from, y + 40, w, 40), STOPS[i], 28, Style.INK if i >= _at else Style.INK_SOFT, align)
	var train := Vector2(lerpf(left + 9, right - 9, _at / float(STOPS.size() - 1)), y)
	var body := PackedVector2Array([Vector2(-58, -24), Vector2(24, -24), Vector2(50, 7), Vector2(50, 24), Vector2(-58, 24)])
	for i in body.size():
		body[i] += train
	_page.draw_colored_polygon(body, Style.INK)
	body.append(body[0])
	_page.draw_polyline(body, Style.STRIP, 5.0, true)
	for i in 3:
		_page.draw_rect(Rect2(train + Vector2(-46 + i * 22, -12), Vector2(15, 14)), Style.STRIP)
	_page.draw_colored_polygon(PackedVector2Array([train + Vector2(20, -12), train + Vector2(26, 2), train + Vector2(39, 2), train + Vector2(27, -12)]), Style.STRIP)
	Style.text(_page, Rect2(left, size.y - 60, right - left, 24), "Map data © OpenStreetMap contributors", 18, Style.INK_SOFT, HORIZONTAL_ALIGNMENT_LEFT, Style.regular())
