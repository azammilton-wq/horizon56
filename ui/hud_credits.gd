extends Control
## The credits as a long printed list. Only the lines in view are drawn, because
## the Godot notices run to thousands of lines.

const Style := preload("res://ui/hud_style.gd")
const LINE := 28.0
const SIZE := 19
const PAD := 28.0
const TITLES := {"city": "City", "track": "Track and stations", "train": "Train", "ui": "Display", "data": "Route data", "fx": "Effects", "audio": "Sound"}

var scroll := 0.0

var _lines: PackedStringArray = []
var _wrapped_for := -1.0
var _finger := -1
var _last_y := 0.0
var _speed := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true


func hit(point: Vector2) -> bool:
	return is_visible_in_tree() and get_global_rect().has_point(point)


func finger_down(id: int, point: Vector2) -> void:
	_finger = id
	_last_y = point.y
	_speed = 0.0


func finger_move(id: int, point: Vector2) -> void:
	if id == _finger:
		var by := _last_y - point.y
		_last_y = point.y
		_speed = lerpf(_speed, by / maxf(get_process_delta_time(), 0.001), 0.4)
		_scroll_by(by)


func finger_up(id: int, _cancelled: bool) -> void:
	if id == _finger:
		_finger = -1


func let_go() -> void:
	_finger = -1
	_speed = 0.0


func _scroll_by(by: float) -> void:
	scroll = clampf(scroll + by, 0.0, maxf(0.0, _lines.size() * LINE + 40.0 - size.y))
	queue_redraw()


func _process(delta: float) -> void:
	if visible and _finger == -1 and absf(_speed) > 10.0:
		_scroll_by(_speed * delta)
		_speed *= exp(-3.0 * delta)


func _draw() -> void:
	if _wrapped_for != size.x:
		_wrapped_for = size.x
		_lines = wrap_text(credits_text(), size.x - PAD * 2.0 - 20.0)
	var first := maxi(int((scroll - 20.0) / LINE), 0)
	for i in range(first, mini(first + int(size.y / LINE) + 2, _lines.size())):
		var line := _lines[i]
		var heading := line.begins_with("# ")
		var r := Rect2(PAD, 20.0 + i * LINE - scroll, size.x - PAD * 2.0 - 20.0, LINE)
		Style.text(self, r, line.trim_prefix("# "), 23 if heading else SIZE, Style.METRO_GREEN if heading else Style.INK,
				HORIZONTAL_ALIGNMENT_LEFT, Style.heavy() if heading else Style.regular())
	# Where we are in the list.
	var total := _lines.size() * LINE + 40.0
	if total > size.y:
		var h := maxf(40.0, size.y * size.y / total)
		draw_line(Vector2(size.x - 14, 0), Vector2(size.x - 14, size.y), Style.RULE, 2.0)
		draw_rect(Rect2(size.x - 17, (size.y - h) * scroll / (total - size.y), 7, h), Style.INK_SOFT)


## Breaks a text into lines no wider than `width`.
static func wrap_text(text: String, width: float) -> PackedStringArray:
	# Measured per character once, which is much faster than per line.
	var font := Style.regular()
	var widths := {}
	var out := PackedStringArray()
	for paragraph in text.split("\n"):
		var line := ""
		var used := 0.0
		for word in paragraph.replace("\t", "  ").split(" "):
			var w := 0.0
			for c in word + " ":
				if not widths.has(c):
					widths[c] = font.get_string_size(c, HORIZONTAL_ALIGNMENT_LEFT, -1, SIZE).x
				w += widths[c]
			if used + w > width and line != "":
				out.append(line)
				line = ""
				used = 0.0
			line += word + " "
			used += w
		out.append(line.trim_suffix(" "))
	return out


## Our own credits first, then each folder's CREDITS.txt, then the engine.
static func credits_text() -> String:
	var parts := PackedStringArray()
	parts.append("# Metro Chalok\nA free game about driving Dhaka's MRT Line 6. Not made by, or connected with, Dhaka Mass Transit Company Limited.")
	parts.append("# Map data\n© OpenStreetMap contributors. The route, stations and buildings come from OpenStreetMap, under the Open Database License (ODbL) 1.0. See openstreetmap.org/copyright.")
	for folder in DirAccess.get_directories_at("res://"):
		var path := "res://%s/CREDITS.txt" % folder
		if FileAccess.file_exists(path):
			parts.append("# %s\n%s" % [TITLES.get(folder, folder.capitalize()), FileAccess.get_file_as_string(path).strip_edges()])
	for path: String in ["res://ui/fonts/OFL-Overpass.txt", "res://track/fonts/OFL.txt"]:
		if FileAccess.file_exists(path):
			parts.append("# Font licence\n" + FileAccess.get_file_as_string(path).strip_edges())
	parts.append("# Godot Engine\nThis game is made with Godot Engine, under the licence below. godotengine.org/license\n\n" + Engine.get_license_text().strip_edges())
	parts.append("# Parts of Godot made by others")
	for part: Dictionary in Engine.get_copyright_info():
		var lines := PackedStringArray([part.name])
		for item: Dictionary in part.parts:
			lines.append("© " + ", ".join(item.copyright) + ". Licence: " + item.license)
		parts.append("\n".join(lines))
	var licenses := Engine.get_license_info()
	for title: String in licenses:
		parts.append("# Licence: %s\n%s" % [title, String(licenses[title]).strip_edges()])
	return "\n\n".join(parts)
