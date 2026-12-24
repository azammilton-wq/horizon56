class_name GameSettings
extends RefCounted
## The player's settings, except the graphics level, which GraphicsQuality keeps
## in its own file because the engine reads that one at start-up.
##
## A missing, damaged or half-written file gives the defaults. Every value is
## checked on its own, so one bad line does not lose the others.

const FILE := "user://settings.cfg"
const FPS_CHOICES: Array[int] = [30, 60]
## The audio buses of Soundscape, in the order they are shown.
const BUSES: Array[StringName] = [&"Train", &"City", &"Voice", &"Music"]
const VOLUMES: Array[float] = [0.8, 0.7, 0.9, 0.6]

## Read by the buttons and the lever, wherever they are.
static var vibration_on := true

var fps := 60
var vibration := true
## Bus name to volume, 0 to 1.
var volumes: Dictionary[StringName, float] = {}


func _init() -> void:
	fps = 30 if OS.has_feature("mobile") else 60
	for i in BUSES.size():
		volumes[BUSES[i]] = VOLUMES[i]


static func load_saved(path: String = FILE) -> GameSettings:
	var out := GameSettings.new()
	if not FileAccess.file_exists(path):
		return out
	var file := ConfigFile.new()
	if file.load(path) != OK:
		push_warning("The settings file cannot be read, so the defaults are used")
		return out
	var frames: Variant = file.get_value("game", "fps", out.fps)
	if frames is int and FPS_CHOICES.has(frames):
		out.fps = frames
	var shakes: Variant = file.get_value("game", "vibration", out.vibration)
	if shakes is bool:
		out.vibration = shakes
	for bus in BUSES:
		var volume: Variant = file.get_value("volume", String(bus).to_lower(), out.volumes[bus])
		if (volume is float or volume is int) and is_finite(float(volume)):
			out.volumes[bus] = clampf(float(volume), 0.0, 1.0)
	return out


## Written to a second file first, so a phone that dies here keeps the old one.
func save(path: String = FILE) -> bool:
	var file := ConfigFile.new()
	file.set_value("game", "fps", fps)
	file.set_value("game", "vibration", vibration)
	for bus in BUSES:
		file.set_value("volume", String(bus).to_lower(), volumes[bus])
	var fresh := path + ".new"
	if file.save(fresh) != OK:
		return false
	return DirAccess.rename_absolute(fresh, path) == OK


static func vibrate(ms: int) -> void:
	if vibration_on:
		Input.vibrate_handheld(ms)
