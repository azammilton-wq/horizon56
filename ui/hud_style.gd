extends RefCounted
## Colours, type and drawing helpers shared by the whole display.
##
## Two materials only: the enamelled steel desk with engraved plates, and
## printed white paper with ruled lines. Colours mean what they mean on a
## railway: green is clear or the line itself, yellow is caution, red is stop.

const METRO_GREEN := Color("006747")
const YELLOW := Color("f2b705")
const RED := Color("c4161c")
const INK := Color("16201b")
const INK_SOFT := Color("55615a")
const PAPER := Color("f3f6f1")
const RULE := Color("9fb3a7")
const STRIP := Color("fbfcfa")
const ENGRAVED := Color("f1f4ee")
const DESK_DARK := Color("1c2420")
const PLATE_BLACK := Color("191c1c")

## Smallest side of anything the player must hit. A 6 inch 20:9 phone is about
## 62.5 mm high, so 720 units give 0.087 mm each and 104 units are 9 mm.
const MIN_TOUCH := 104.0

## Pixels in the art for each screen unit.
const ART_SCALE := 1.5

const ARROW := "\u2192"

static var _regular: Font
static var _bold: Font
static var _heavy: Font
static var _bangla: Font
static var _art: Texture2D
static var _places := {}


static func regular() -> Font:
	_load_fonts()
	return _regular


static func bold() -> Font:
	_load_fonts()
	return _bold


static func heavy() -> Font:
	_load_fonts()
	return _heavy


static func bangla() -> Font:
	_load_fonts()
	return _bangla


static func _load_fonts() -> void:
	if _regular != null:
		return
	var file: FontFile = load("res://ui/fonts/Overpass.ttf")
	# One set of glyph shapes serves every size, so the text of a whole screen
	# shares a texture and stays sharp at any resolution.
	file.multichannel_signed_distance_field = true
	file.msdf_size = 48
	file.msdf_pixel_range = 8
	_regular = _weight(file, 500)
	_bold = _weight(file, 700)
	_heavy = _weight(file, 850)
	var hind: FontFile = load("res://track/fonts/HindSiliguri-SemiBold.ttf")
	_bangla = hind


static func _weight(file: FontFile, weight: int) -> Font:
	var tags := TextServerManager.get_primary_interface()
	var v := FontVariation.new()
	v.base_font = file
	v.variation_opentype = {tags.name_to_tag("wght"): weight}
	# Tabular figures, so changing numbers do not jump about.
	v.opentype_features = {tags.name_to_tag("tnum"): 1}
	return v


static func width_of(value: String, size: int, font: Font = null) -> float:
	return (font if font != null else bold()).get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


## Draws one line of text inside `rect`, centred vertically on the capitals.
## Shrinks to fit the width.
static func text(ci: CanvasItem, rect: Rect2, value: String, size: int, color: Color,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER, font: Font = null) -> void:
	if value.is_empty():
		return
	if font == null:
		font = bold()
	var width := width_of(value, size, font)
	if width > rect.size.x and width > 0.0:
		size = maxi(8, int(floorf(size * rect.size.x / width)))
	# Overpass capitals are 0.7 of the size high.
	var y := rect.get_center().y + size * 0.35
	ci.draw_string(font, Vector2(rect.position.x, y).round(), value, align, rect.size.x, size, color)


## One of the drawn controls, centred on `at` in the plane of the desk.
static func art(ci: CanvasItem, title: String, at: Vector2, scale: float = 1.0, tint := Color.WHITE) -> void:
	if _art == null:
		_art = load("res://ui/art/controls.png")
		_places = JSON.parse_string(FileAccess.get_file_as_string("res://ui/art/controls.json"))
	var p: Array = _places[title]
	var size := Vector2(p[2], p[3]) / ART_SCALE * scale
	var middle := at - Vector2(0, float(p[4])) * scale
	ci.draw_texture_rect_region(_art, Rect2(middle - size * 0.5, size), Rect2(p[0], p[1], p[2], p[3]), tint)


## Plastic name plate with engraved letters.
static func plate(ci: CanvasItem, centre: Vector2, value: String, size: int = 17, fill: Color = ENGRAVED, ink: Color = INK) -> void:
	var w := width_of(value, size) + 18.0
	var r := Rect2(centre - Vector2(w, size + 7.0) * 0.5, Vector2(w, size + 7.0))
	ci.draw_rect(Rect2(r.position + Vector2(0, 1.5), r.size), Color(0, 0, 0, 0.45))
	ci.draw_rect(r, fill)
	across(ci, r.position.x, r.end.x, r.position.y + 0.75, fill.lightened(0.6), 1.5)
	text(ci, r, value, size, ink)


static func screw(ci: CanvasItem, at: Vector2, turned: bool) -> void:
	art(ci, "screw_a" if turned else "screw_b", at)


## A five-pointed star as printed on the trip sheet, solid or in outline.
static func star(ci: CanvasItem, at: Vector2, radius: float, filled: bool, ink: Color) -> void:
	# The star in the art has a radius of 30 pixels.
	art(ci, "star_full" if filled else "star_empty", at, radius * ART_SCALE / 30.0, ink)


## The train from the side, pointing along the line, about 108 units long.
static func train(ci: CanvasItem, at: Vector2, scale: float = 1.0) -> void:
	var body := PackedVector2Array([Vector2(-58, -24), Vector2(24, -24), Vector2(50, 7), Vector2(50, 24), Vector2(-58, 24)])
	for i in body.size():
		body[i] = at + body[i] * scale
	ci.draw_colored_polygon(body, INK)
	body.append(body[0])
	ci.draw_polyline(body, STRIP, 5.0 * scale, true)
	for i in 3:
		ci.draw_rect(Rect2(at + Vector2(-46 + i * 22, -12) * scale, Vector2(15, 14) * scale), STRIP)
	var pane := PackedVector2Array([Vector2(20, -12), Vector2(26, 2), Vector2(39, 2), Vector2(27, -12)])
	for i in pane.size():
		pane[i] = at + pane[i] * scale
	ci.draw_colored_polygon(pane, STRIP)


## Straight lines as rectangles, which the renderer joins into one draw call.
static func across(ci: CanvasItem, x0: float, x1: float, y: float, color: Color, width: float) -> void:
	ci.draw_rect(Rect2(x0, y - width * 0.5, x1 - x0, width), color)


static func down(ci: CanvasItem, x: float, y0: float, y1: float, color: Color, width: float) -> void:
	ci.draw_rect(Rect2(x - width * 0.5, y0, width, y1 - y0), color)
