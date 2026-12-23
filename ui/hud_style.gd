extends RefCounted
## Shared colours and drawing helpers for the screen display.

const GREEN := Color("006747")
const MINT := Color("58d6a4")
const WHITE := Color("f7faf8")
const MUTED := Color("c3d0ca")
const AMBER := Color("ffc247")
const RED := Color("ff5c5c")
const RED_FILL := Color("b3161f")
const BRAKE_FILL := Color("9a4a06")
const PANEL := Color(0.03, 0.065, 0.055, 0.78)
## For buttons on the full screen sheets, so nothing shows through them.
const SOLID := Color("12261f")

## Smallest side of anything the player must hit. A 6 inch 20:9 phone is about
## 62.5 mm high, so 720 units give 0.087 mm each and 104 units are 9 mm.
const MIN_TOUCH := 104.0


static func box(fill: Color, border: Color = Color.TRANSPARENT, border_width: int = 0, radius: int = 14) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = border
	s.set_border_width_all(border_width)
	s.set_corner_radius_all(radius)
	return s


## Draws one line of text inside `rect`, centred vertically. Shrinks to fit.
static func text(ci: CanvasItem, rect: Rect2, value: String, size: int, color: Color,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER) -> void:
	if value.is_empty():
		return
	var font := ThemeDB.fallback_font
	var width := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	if width > rect.size.x and width > 0.0:
		size = maxi(12, int(floorf(size * rect.size.x / width)))
	var ascent := font.get_ascent(size)
	var y := rect.position.y + (rect.size.y - ascent - font.get_descent(size)) * 0.5 + ascent
	ci.draw_string(font, Vector2(rect.position.x, y), value, align, rect.size.x, size, color)
