extends Control
## The line diagram above the windscreen, like the printed strip over the doors
## of a metro car: next station and distance, then the nine stations with the
## train on the line.

const Style := preload("res://ui/hud_style.gd")
const HEIGHT := 62.0
const PAUSE_WIDTH := 104.0

## Space to keep free at the left and right, for cutouts.
var left := 18.0
var right := 18.0
var names: Array[String] = []
var station_label := "Next station"
var station_text := ""
var distance_text := ""
## Place of the train in stations: 2.5 is halfway from the third to the fourth.
var train_at := 0.0: set = _set_train_at
var pause_held := false: set = _set_pause_held

var _train: Control
var _seen := ""


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_train = Control.new()
	_train.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_train.draw.connect(_draw_train)
	add_child(_train)


## Redraws only when something the player can see has changed.
func refresh() -> void:
	var now := "|".join([station_label, station_text, distance_text, "%d" % floori(train_at + 0.001), names.size()])
	if now != _seen:
		_seen = now
		queue_redraw()


func _set_train_at(v: float) -> void:
	train_at = v
	_train.position = Vector2(x_of(v), LINE_Y).round()


func _set_pause_held(v: bool) -> void:
	pause_held = v
	queue_redraw()


const LINE_Y := 17.0


func _info_width() -> float:
	return clampf(size.x * 0.25, 330.0, 420.0)


func _cell() -> float:
	return (size.x - left - right - _info_width() - PAUSE_WIDTH) / maxf(names.size(), 1.0)


func x_of(station: float) -> float:
	return left + _info_width() + _cell() * (station + 0.5)


func _draw() -> void:
	draw_rect(Rect2(0, HEIGHT, size.x, 4), Color(0, 0, 0, 0.25))
	draw_rect(Rect2(Vector2.ZERO, size), Style.STRIP)

	var info := _info_width() - 24.0
	Style.text(self, Rect2(left, 5, 160, 18), station_label, 16, Style.INK_SOFT, HORIZONTAL_ALIGNMENT_LEFT, Style.regular())
	var dw := Style.width_of("0.00 km", 32)
	Style.text(self, Rect2(left, 24, info - dw - 12, 34), station_text, 32, Style.INK, HORIZONTAL_ALIGNMENT_LEFT, Style.heavy())
	Style.text(self, Rect2(left + info - dw, 24, dw, 34), distance_text, 32, Style.METRO_GREEN, HORIZONTAL_ALIGNMENT_RIGHT)

	if not names.is_empty():
		Style.across(self, x_of(0) - 5, x_of(names.size() - 1) + 5, LINE_Y, Style.METRO_GREEN, 14.0)
		var cell := _cell()
		var font_size := 17
		for n in names:
			for word in n.split(" "):
				while font_size > 11 and Style.width_of(word, font_size) > cell - 4.0:
					font_size -= 1
		for i in names.size():
			var at := Vector2(x_of(i), LINE_Y)
			var passed := i <= train_at + 0.001
			# A white tick in the line for a stop still to come, a solid block once passed.
			if passed:
				draw_rect(Rect2(at - Vector2(5, 13), Vector2(10, 26)), Style.INK_SOFT)
			else:
				draw_rect(Rect2(at - Vector2(5, 13), Vector2(10, 26)), Style.INK)
				draw_rect(Rect2(at - Vector2(2.5, 10.5), Vector2(5, 21)), Style.STRIP)
		for i in names.size():
			var at := Vector2(x_of(i), LINE_Y)
			var ink := Style.INK_SOFT if i <= train_at + 0.001 else Style.INK
			var words := names[i].split(" ")
			var parts: Array[String] = [names[i]]
			if Style.width_of(names[i], font_size) > cell - 4.0 and words.size() == 2:
				parts = [words[0], words[1]]
			for p in parts.size():
				Style.text(self, Rect2(at.x - cell * 0.5, 34.0 if parts.size() == 1 else 31.0 + p * font_size, cell, font_size),
						parts[p], font_size, ink)

	# Pause
	var x := size.x - right - PAUSE_WIDTH
	if pause_held:
		draw_rect(Rect2(x, 0, PAUSE_WIDTH + right, size.y), Color(Style.METRO_GREEN, 0.2))
	Style.down(self, x, 10, size.y - 10, Style.RULE, 2.0)
	var c := x + PAUSE_WIDTH * 0.5
	draw_rect(Rect2(c - 13, 16, 9, 30), Style.INK)
	draw_rect(Rect2(c + 4, 16, 9, 30), Style.INK)


## The train, seen from the side, pointing along the line.
func _draw_train() -> void:
	var shape := PackedVector2Array([Vector2(-24, -10), Vector2(10, -10), Vector2(21, 3), Vector2(21, 10), Vector2(-24, 10)])
	_train.draw_colored_polygon(shape, Style.INK)
	shape.append(shape[0])
	_train.draw_polyline(shape, Style.STRIP, 2.5, true)
	for i in 3:
		_train.draw_rect(Rect2(-19 + i * 9, -5, 6, 6), Style.STRIP)
	_train.draw_colored_polygon(PackedVector2Array([Vector2(8, -5), Vector2(11, 1), Vector2(16, 1), Vector2(10, -5)]), Style.STRIP)
