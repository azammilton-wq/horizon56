class_name Horn
extends AudioStreamPlayer
## The two-note train horn, looped while the button is held.

const SOUND := "res://audio/train/horn.ogg"
const OFF_DB := -60.0

## Loudness while pressed. The cab, saloon and outside views differ.
var on_db := -6.0

var _pressed := false
var _fade: Tween


func _ready() -> void:
	Soundscape.ensure_buses()
	bus = &"Train"
	stream = Soundscape.open(SOUND, true)
	volume_db = OFF_DB


func set_pressed(pressed: bool) -> void:
	if pressed == _pressed:
		return
	_pressed = pressed
	if _fade != null:
		_fade.kill()
	_fade = create_tween()
	if pressed:
		if not playing:
			play()
		_fade.tween_property(self, "volume_db", on_db, 0.06).from(maxf(volume_db, -25.0))
	else:
		_fade.tween_property(self, "volume_db", OFF_DB, 0.25)
		_fade.tween_callback(stop)


## Stops at once, without the short tail.
func silence() -> void:
	_pressed = false
	if _fade != null:
		_fade.kill()
	stop()
