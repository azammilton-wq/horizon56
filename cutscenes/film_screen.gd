class_name FilmScreen
extends CanvasLayer
## Soft bars, a title, a caption and "Tap to skip" over a cutscene. It takes every touch
## and key, so that nothing under it reacts.

signal tapped()

var _title: Label
var _caption: Label
var _hint: Label
var _age := 0.0


func _init() -> void:
	layer = 50
	var screen := Control.new()
	screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	screen.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(screen)
	for top: bool in [true, false]:
		var fade := Gradient.new()
		fade.offsets = PackedFloat32Array([0.0, 0.6, 1.0])
		fade.colors = PackedColorArray([Color.BLACK, Color(0, 0, 0, 0.92), Color(0, 0, 0, 0)])
		var picture := GradientTexture2D.new()
		picture.gradient = fade
		picture.fill_from = Vector2(0, 0.0 if top else 1.0)
		picture.fill_to = Vector2(0, 1.0 if top else 0.0)
		picture.width = 4
		picture.height = 64
		var bar := TextureRect.new()
		bar.texture = picture
		bar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.anchor_right = 1.0
		bar.anchor_top = 0.0 if top else 0.86
		bar.anchor_bottom = 0.14 if top else 1.0
		screen.add_child(bar)
	_title = _label(screen, 0.30, 0.62, 84, HORIZONTAL_ALIGNMENT_CENTER)
	_caption = _label(screen, 0.77, 0.87, 36, HORIZONTAL_ALIGNMENT_CENTER)
	_hint = _label(screen, 0.91, 0.98, 24, HORIZONTAL_ALIGNMENT_RIGHT)
	_hint.text = "Tap to skip"
	_hint.offset_right = -36.0
	_hint.modulate.a = 0.75


func _label(parent: Control, top: float, bottom: float, size: int, align: int) -> Label:
	var label := Label.new()
	label.anchor_right = 1.0
	label.anchor_top = top
	label.anchor_bottom = bottom
	label.horizontal_alignment = align as HorizontalAlignment
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", load("res://track/fonts/HindSiliguri-SemiBold.ttf"))
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.65))
	label.add_theme_constant_override("shadow_offset_y", 3)
	parent.add_child(label)
	return label


func show_text(title: String, caption: String, title_alpha: float) -> void:
	_title.text = title
	_title.modulate.a = title_alpha
	_caption.text = caption


func _process(delta: float) -> void:
	_age += delta


func _input(event: InputEvent) -> void:
	var press: bool = (event is InputEventScreenTouch and event.pressed) \
			or (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) \
			or (event is InputEventKey and event.pressed and not event.echo)
	get_viewport().set_input_as_handled()
	# Not the tap that started the film.
	if press and _age > 0.3:
		tapped.emit()
