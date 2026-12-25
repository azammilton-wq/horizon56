extends Control
## A printed scale with a pointer that follows the finger: a volume, the time of
## day, or the line with its stations.

## Sent for every new step while the finger moves.
signal changed(step: int)
## Sent once when the finger is lifted.
signal released()

const Style := preload("res://ui/hud_style.gd")
const PAD := 34.0
const FONT := 18

var label := ""
## Steps from 0 to `last`.
var last := 10
## The pointer cannot pass this step. Used for the end of the line.
var limit := 10
## Nor go below this one.
var least := 0
var step := 0: set = _set_step
var value_text := "": set = _set_value_text
## Names under the scale by step. More than that many steps get only ticks.
var marks: Dictionary[int, String] = {}
## Drawn as the line diagram, with the train as the pointer.
var is_line := false
## The train on the line points the other way.
var backwards := false

var _finger := -1


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func hit(point: Vector2) -> bool:
	return is_visible_in_tree() and get_global_rect().has_point(point)


func finger_down(id: int, point: Vector2) -> void:
	if _finger != -1:
		return
	_finger = id
	_follow(point)
	queue_redraw()


func finger_move(id: int, point: Vector2) -> void:
	if id == _finger:
		_follow(point)


func finger_up(id: int, _cancelled: bool) -> void:
	if id == _finger:
		let_go()


func let_go() -> void:
	if _finger != -1:
		_finger = -1
		queue_redraw()
		released.emit()


func x_of(at: float) -> float:
	var pad := _pad()
	return pad + (size.x - pad * 2.0) * at / maxf(last, 1.0)


## The names of the first and last station need more room than a number.
func _pad() -> float:
	return size.x / (last + 1.0) * 0.5 if is_line else PAD


func _follow(point: Vector2) -> void:
	var pad := _pad()
	var share := (point.x - global_position.x - pad) / maxf(size.x - pad * 2.0, 1.0)
	var to := clampi(roundi(share * last), least, mini(limit, last))
	if to != step:
		step = to
		changed.emit(to)


func _set_step(v: int) -> void:
	if v != step:
		step = v
		queue_redraw()


func _set_value_text(v: String) -> void:
	if v != value_text:
		value_text = v
		queue_redraw()


func _draw() -> void:
	Style.across(self, 0, size.x, size.y - 1, Style.RULE, 2.0)
	Style.text(self, Rect2(24, 8, size.x * 0.5 - 24, 34), label, 26, Style.INK, HORIZONTAL_ALIGNMENT_LEFT)
	Style.text(self, Rect2(size.x * 0.4, 8, size.x * 0.6 - 24, 34), value_text, 26, Style.METRO_GREEN, HORIZONTAL_ALIGNMENT_RIGHT, Style.heavy())
	if is_line:
		_draw_line_scale()
	else:
		_draw_ruled_scale()


func _draw_ruled_scale() -> void:
	var y := size.y - 36.0 if marks.is_empty() else size.y - 46.0
	Style.across(self, x_of(0), x_of(last), y, Style.INK_SOFT, 2.0)
	# What is set is inked in.
	Style.across(self, x_of(0), x_of(step), y, Style.METRO_GREEN, 7.0)
	for i in last + 1:
		var long := marks.has(i) or (marks.is_empty() and i % 5 == 0)
		if long or marks.is_empty() or i % 2 == 0:
			Style.down(self, x_of(i), y, y + (14.0 if long else 8.0), Style.INK_SOFT, 2.0)
		if marks.has(i):
			Style.text(self, Rect2(x_of(i) - 40, y + 17, 80, 22), marks[i], 18, Style.INK_SOFT, HORIZONTAL_ALIGNMENT_CENTER, Style.regular())
	var x := x_of(step)
	if _finger != -1:
		draw_rect(Rect2(x - 20, y - 27, 40, 40), Color(Style.METRO_GREEN, 0.18))
	draw_colored_polygon(PackedVector2Array([Vector2(x, y + 4), Vector2(x - 13, y - 9), Vector2(x - 13, y - 24), Vector2(x + 13, y - 24), Vector2(x + 13, y - 9)]), Style.INK)


func _draw_line_scale() -> void:
	var y := 68.0
	Style.across(self, x_of(0) - 9, x_of(last) + 9, y, Style.METRO_GREEN, 18.0)
	var cell := size.x / (last + 1.0)
	for i in last + 1:
		var x := x_of(i)
		draw_rect(Rect2(x - 7, y - 17, 14, 34), Style.INK)
		draw_rect(Rect2(x - 3.5, y - 13.5, 7, 27), Style.INK_SOFT if i > limit or i < least else Style.STRIP)
		var title: String = marks.get(i, "")
		var words := title.split(" ")
		var one_line := words.size() < 2 or Style.width_of(title, FONT, Style.heavy()) <= cell - 4.0
		var ink := Style.INK_SOFT if i > limit or i < least else Style.INK
		var font := Style.heavy() if i == step else Style.bold()
		if one_line:
			Style.text(self, Rect2(x - cell * 0.5 + 2, y + 24, cell - 4, 22), title, FONT, ink, HORIZONTAL_ALIGNMENT_CENTER, font)
		else:
			for k in 2:
				Style.text(self, Rect2(x - cell * 0.5 + 2, y + 21 + k * 20, cell - 4, 20), words[k], FONT, ink, HORIZONTAL_ALIGNMENT_CENTER, font)
	var at := Vector2(x_of(step), y)
	if _finger != -1:
		draw_rect(Rect2(at.x - 48, y - 24, 96, 48), Color(Style.INK, 0.15))
	if backwards:
		draw_set_transform(Vector2(at.x * 2.0, 0.0), 0.0, Vector2(-1.0, 1.0))
	Style.train(self, at, 0.72)
	draw_set_transform(Vector2.ZERO)
