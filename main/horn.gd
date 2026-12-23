class_name Horn
extends AudioStreamPlayer
## A two-note train horn made from sine waves, looped while the button is held.

const RATE := 22050
## Every partial fits a whole number of cycles in this loop, so it has no click.
const LOOP_SECONDS := 0.5
const NOTES: Array[float] = [312.0, 392.0]
const PARTIALS: Array[float] = [1.0, 0.5, 0.32, 0.18]
const ON_DB := -6.0
const OFF_DB := -60.0

var _fade: Tween


func _ready() -> void:
	stream = _make_stream()
	volume_db = OFF_DB


func set_pressed(pressed: bool) -> void:
	if pressed == (playing and volume_db > OFF_DB + 1.0) and _fade == null:
		return
	if _fade != null:
		_fade.kill()
	_fade = create_tween()
	if pressed:
		if not playing:
			play()
		_fade.tween_property(self, "volume_db", ON_DB, 0.06).from(maxf(volume_db, -25.0))
	else:
		_fade.tween_property(self, "volume_db", OFF_DB, 0.25)
		_fade.tween_callback(stop)
	_fade.tween_callback(func() -> void: _fade = null)


static func _make_stream() -> AudioStreamWAV:
	var count := int(RATE * LOOP_SECONDS)
	var data := PackedByteArray()
	data.resize(count * 2)
	var total := 0.0
	for weight in PARTIALS:
		total += weight * NOTES.size()
	for i in count:
		var t := float(i) / RATE
		var value := 0.0
		for note in NOTES:
			for p in PARTIALS.size():
				value += PARTIALS[p] * sin(TAU * note * (p + 1) * t)
		data.encode_s16(i * 2, int(value / total * 32000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = count
	wav.data = data
	return wav
