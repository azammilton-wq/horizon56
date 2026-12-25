class_name Soundscape
extends Node
## Every sound of the game: train, stations, street, weather, announcements and menu music.
##
## The long sounds are loops whose loudness and pitch follow the train. A loop that cannot
## be heard is stopped, so about seven play at once. Short sounds start on events.
##
## Buses: Train, City, Voice and Music carry the player's volumes. TrainBody (into Train)
## and Outside (into City) sit under them and change with the view: walls take away the
## high tones, and a station hall adds reverb. Those effects are switched off when idle.
##
## Announcements: the first station when a trip starts, "next station" when the train has
## left, "arriving at" when its front reaches the platform, and "doors closing". Where the
## train turns back or goes to the depot, "this train ends here", and then silence until
## the doors open for the next run. Stations are counted along the whole line, both ways.

## Sent when an announcement starts: &"start", &"next", &"arrive", &"ends" or &"doors", and the station.
signal announced(kind: StringName, station: int)

enum Loop { MOTOR, INVERTER, ROLL, WIND, SQUEAL, RUB, AIRCON, CROWD, HALL, STREET, NATURE, RAIN_OPEN, RAIN_ROOF }

const DIR := "res://audio/"
const BUSES: Array[StringName] = [&"Train", &"City", &"Voice", &"Music"]
const LOOP_COUNT := 13
const LOOP_FILES: PackedStringArray = ["train/motor", "train/inverter", "train/roll", "train/wind", "train/squeal", "train/brake_rub",
		"train/aircon", "city/crowd", "city/hall", "city/street", "city/birds", "city/rain_open", "city/rain_roof"]
const LOOP_BUS: Array[StringName] = [&"TrainBody", &"TrainBody", &"TrainBody", &"TrainBody", &"TrainBody", &"TrainBody",
		&"Train", &"Outside", &"Outside", &"Outside", &"Outside", &"Outside", &"City"]
## Loudness of each loop in the cab, outside and in the saloon, in the order of CameraRig.View.
const VIEW_GAINS: Array[float] = [
	0.36, 0.30, 0.50, 0.52, 0.30, 0.32, 0.28, 0.35, 0.60, 0.55, 0.30, 0.0, 0.85,
	0.52, 0.40, 0.68, 0.00, 0.50, 0.50, 0.08, 0.90, 0.90, 0.85, 0.80, 0.9, 0.00,
	0.55, 0.38, 0.46, 0.14, 0.27, 0.30, 0.42, 0.40, 0.45, 0.35, 0.20, 0.0, 0.60,
]
## Highest frequency that gets through the walls: x train sounds, y outside sounds. 0 is no wall.
const WALLS: Array[Vector2] = [Vector2(4200.0, 1900.0), Vector2.ZERO, Vector2(2300.0, 1300.0)]
const DOOR_OPEN_HZ := 9000.0
const HALL_WET: Array[float] = [0.10, 0.30, 0.08]
const VOICE_DB: Array[float] = [-1.0, -6.0, 0.0]
const HORN_DB: Array[float] = [-7.0, -5.0, -14.0]
const EVENT_DB: Array[float] = [-8.0, -6.0, -6.0]

const MENU_LEVEL := 0.35
const DUCK := 0.6
const QUIET := 0.003
const EASE := 9.0

## Metres from the front of the train to the ear in the cab and the saloon.
const EAR_BACK: Array[float] = [1.5, 30.0, 49.0]
const TRAIN_LENGTH := 119.0
const NEAR_CAMERA := 16.0
## A joint between two spans of the viaduct, and the two bogies nearest to the ear.
const JOINT_EVERY := 30.0
const BOGIES: Array[Vector2] = [Vector2(3.0, 16.8), Vector2(3.0, 42.0), Vector2(42.6, 56.4)]
const AXLE_GAP := 2.1
const JOINT_GAPS: Array[float] = [0.075, 0.105, 0.15, 0.24, 0.42]

const NEXT_SPEED := 3.0
const ARRIVE_M := 124.0
const START_WAIT := 1.2
const DOORS_WAIT := 0.75
const VOICE_GAP := 0.4
const ENDS_WAIT := 1.5

## Street loudness by chainage: open land at Diabari, busiest at Mirpur 10.
const STREET: Array[Vector2] = [Vector2(0, 0.28), Vector2(1400, 0.36), Vector2(2500, 0.75), Vector2(3640, 1.0), Vector2(4700, 0.9), Vector2(5300, 0.75)]
## Traffic and crowds by hour.
const TRAFFIC: Array[Vector2] = [Vector2(0, 0.35), Vector2(4.5, 0.25), Vector2(6.5, 0.6), Vector2(8.2, 1.0), Vector2(20, 1.0), Vector2(23, 0.5), Vector2(24, 0.35)]
const COMMUTERS: Array[Vector2] = [Vector2(5, 0.1), Vector2(7, 0.45), Vector2(8.2, 1.0), Vector2(10, 0.9), Vector2(12, 0.45), Vector2(16, 0.55), Vector2(17, 1.0), Vector2(19, 1.0), Vector2(22, 0.3)]
## Tone of the motor drive by km/h: x speed, y pitch. It drops where the switching pattern changes.
const DRIVE_TONE: Array[Vector2] = [Vector2(0, 1.0), Vector2(6, 1.0), Vector2(6, 0.78), Vector2(24, 1.45), Vector2(24, 0.92), Vector2(48, 1.5), Vector2(48, 1.08), Vector2(110, 1.7)]

var _route: RouteData
var _sim: TrainSim
var _players: Array[AudioStreamPlayer] = []
var _gains: PackedFloat32Array = []
var _targets: PackedFloat32Array = []
var _pitches: PackedFloat32Array = []

var _chime: AudioStreamPlayer
var _doors: AudioStreamPlayer
var _air: AudioStreamPlayer
var _joints: Array[AudioStreamPlayer] = []
var _shot: AudioStreamPlayer
var _thunder: AudioStreamPlayer
var _voice: AudioStreamPlayer
var _music: AudioStreamPlayer
var _horn: Horn
var _sounds: Dictionary[StringName, AudioStreamOggVorbis] = {}
var _birds: AudioStreamOggVorbis
var _crickets: AudioStreamOggVorbis

var _running := true
var _menu := false
var _hour := 8.17
var _weather: int = TripSetup.Weather.CLEAR
var _rain := 0.0
var _crowd := 1.0
var _traffic := 1.0
var _daylight := 1.0
var _view := -1

var _old_doors: int = TrainSim.Doors.OPEN
var _old_speed := 0.0
var _braking := false
var _air_wait := 0.0
var _joint_at := Vector2i.ZERO
var _next_joint := 0
var _shot_wait := 6.0
var _thunder_wait := 12.0
var _own_thunder := true
var _duck := 1.0
var _wall := Vector2.ZERO
var _wet := 0.0

var _said_next := -1
var _said_arrive := -1
var _north := false
var _in_service := true  # with passengers, not on the points or in the depot
var _new_run := false
var _ends_here := false
var _same_trip := false  # another TrainSim after set_leg is still the same train
var _voice_left := 0.0
var _voice_kind := &""
var _queue_kind := &""
var _queue_station := 0
var _queue_wait := 0.0


# --- Set-up ---

func _init() -> void:
	ensure_buses()


## Makes the buses once. The player's volumes stay when a new Soundscape is made.
static func ensure_buses() -> void:
	if AudioServer.get_bus_index(&"Train") >= 0:
		return
	var limit := AudioEffectHardLimiter.new()
	limit.ceiling_db = -1.0
	AudioServer.add_bus_effect(0, limit)
	for bus in BUSES:
		_add_bus(bus, &"Master")
	for bus: StringName in [&"TrainBody", &"Outside"]:
		var at := _add_bus(bus, &"Train" if bus == &"TrainBody" else &"City")
		var wall := AudioEffectLowPassFilter.new()
		AudioServer.add_bus_effect(at, wall)
		AudioServer.set_bus_effect_enabled(at, 0, false)
		if bus == &"TrainBody":
			var hall := AudioEffectReverb.new()
			hall.room_size = 0.78
			hall.damping = 0.55
			hall.predelay_msec = 40.0
			hall.predelay_feedback = 0.2
			hall.hipass = 0.15
			hall.wet = 0.0
			AudioServer.add_bus_effect(at, hall)
			AudioServer.set_bus_effect_enabled(at, 1, false)


static func _add_bus(bus: StringName, into: StringName) -> int:
	var at := AudioServer.bus_count
	AudioServer.add_bus(at)
	AudioServer.set_bus_name(at, bus)
	AudioServer.set_bus_send(at, into)
	return at


static func open(path: String, looped: bool) -> AudioStreamOggVorbis:
	var sound: AudioStreamOggVorbis = load(path)
	if sound != null:
		sound.loop = looped
	return sound


func setup(route: RouteData) -> void:
	_route = route
	if not _players.is_empty():
		return
	for i in LOOP_COUNT:
		_players.append(_add_player(LOOP_FILES[i].get_file(), LOOP_BUS[i], open(DIR + LOOP_FILES[i] + ".ogg", true)))
	_gains.resize(LOOP_COUNT)
	_targets.resize(LOOP_COUNT)
	_pitches.resize(LOOP_COUNT)
	_pitches.fill(1.0)
	_birds = _players[Loop.NATURE].stream
	_crickets = open(DIR + "city/crickets.ogg", true)

	_chime = _add_player("chime", &"Train")
	_doors = _add_player("doors", &"TrainBody")
	_air = _add_player("air", &"TrainBody")
	for i in 2:
		_joints.append(_add_player("joint%d" % i, &"TrainBody"))
	_shot = _add_player("shot", &"Outside")
	_thunder = _add_player("thunder", &"Outside")
	_voice = _add_player("voice", &"Voice")
	_music = _add_player("music", &"Music", open(DIR + "music/menu.ogg", true))
	_horn = Horn.new()
	_horn.name = "horn"
	add_child(_horn)

	for sound in ["train/chime_open", "train/chime_close", "train/doors_open", "train/doors_close", "train/brake_apply", "train/brake_release"]:
		_keep(sound)
	for i in JOINT_GAPS.size():
		_keep("train/joint_%d" % i)
	for i in 6:
		_keep("city/shot_%d" % i)
	for i in 3:
		_keep("city/thunder_%d" % i)
	_keep("voice/doors_closing")
	_keep("voice/ends_here")
	for i in route.stations.size():
		for kind in ["start", "start_north", "next", "arrive"]:
			var sound: String = "voice/%s_%d" % [kind, i]
			if ResourceLoader.exists(DIR + sound + ".ogg"):
				_keep(sound)
	set_trip(_hour, _weather)


func _keep(sound: String) -> void:
	_sounds[StringName(sound)] = open(DIR + sound + ".ogg", false)


func _add_player(title: String, bus: StringName, sound: AudioStream = null) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.name = title
	player.bus = bus
	player.stream = sound
	add_child(player)
	return player


# --- Settings and state ---

func set_trip(hour: float, weather: int) -> void:
	_hour = fposmod(hour, 24.0)
	_weather = weather
	_same_trip = false
	_rain = 0.85 if weather == TripSetup.Weather.RAIN else 0.0
	_traffic = _along(TRAFFIC, _hour) * (0.6 if weather == TripSetup.Weather.FOG else 1.0)
	_crowd = _along(COMMUTERS, _hour)
	_daylight = smoothstep(5.0, 6.5, _hour) * (1.0 - smoothstep(17.8, 19.0, _hour))
	_thunder_wait = randf_range(10.0, 25.0)
	if not _players.is_empty():
		var song := _birds if _daylight > 0.5 else _crickets
		if _players[Loop.NATURE].stream != song:
			_players[Loop.NATURE].stream = song
			_gains[Loop.NATURE] = 0.0


## How full the platforms and the train are, 0 to 1. set_trip gives a value for the hour.
func set_crowd(level: float) -> void:
	_crowd = clampf(level, 0.0, 1.0)


## The same value as the shader global rain_intensity. set_trip gives a first value.
func set_rain(level: float) -> void:
	_rain = clampf(level, 0.0, 1.0)


## One roll of thunder, for a lightning flash: 0 far and soft, 1 close. After the first
## call the Soundscape makes none of its own.
func thunder(strength: float) -> void:
	_own_thunder = false
	_roll_thunder(strength)


## Call when the train goes on to another leg, also with the doors open.
func set_leg(map: LineMap, leg: int) -> void:
	_north = map.is_northbound(leg)
	_in_service = leg == LineMap.Leg.SOUTH or leg == LineMap.Leg.NORTH
	_new_run = _in_service
	_same_trip = true
	_ends_here = leg in [LineMap.Leg.TAIL_SOUTH, LineMap.Leg.TAIL_NORTH, LineMap.Leg.DEPOT_IN]


func set_horn(pressed: bool) -> void:
	if _horn != null:
		_horn.set_pressed(pressed and _running and not _menu)


## False in a pause: everything but the menu music is held where it is.
func set_running(on: bool) -> void:
	if on == _running:
		return
	_running = on
	if not on and _horn != null:
		_horn.silence()
	for child in get_children():
		if child != _music:
			(child as AudioStreamPlayer).stream_paused = not on


func set_menu(on: bool) -> void:
	if on == _menu or _music == null:
		return
	_menu = on
	_stop_events()
	var fade := create_tween()
	if on:
		_horn.silence()
		_music.volume_db = -30.0
		_music.play()
		fade.tween_property(_music, "volume_db", 0.0, 1.2)
	else:
		_sim = null  # the trip that starts now is a new one
		fade.tween_property(_music, "volume_db", -40.0, 0.7)
		fade.tween_callback(func() -> void:
			if not _menu:
				_music.stop())


## Volume of one of BUSES, 0 to 1.
func set_volume(bus: StringName, linear: float) -> void:
	var at := AudioServer.get_bus_index(bus)
	if at < 0:
		push_warning("No sound bus " + bus)
		return
	AudioServer.set_bus_volume_linear(at, clampf(linear, 0.0, 1.0))
	AudioServer.set_bus_mute(at, linear <= 0.001)


# --- Every frame ---

func update_from(sim: TrainSim, view: int, delta: float) -> void:
	if not _running or _players.is_empty():
		return
	if sim != _sim:
		if _sim == null or not _same_trip:
			_begin(sim)
		_sim = sim
	_same_trip = false
	if view != _view:
		_view = view
		_horn.on_db = HORN_DB[view]
		_wall = Vector2(-1.0, -1.0)
	var hall := _hall_at(sim.position_m - EAR_BACK[view])
	var near := _nearness(sim) if view == CameraRig.View.OUTSIDE else 1.0
	_aim_loops(sim, view, hall, near)
	_play_loops(delta)
	_shape_buses(sim, view, hall)
	if _menu:
		return
	_train_events(sim, view, near, delta)
	_street_events(sim, view, delta)
	_announce(sim, delta)


func _begin(sim: TrainSim) -> void:
	_stop_events()
	_sim = sim
	_old_doors = sim.doors
	_old_speed = sim.speed
	_braking = false
	_view = -1
	_said_next = sim.next_station
	_said_arrive = -1
	if not _menu and sim.doors == TrainSim.Doors.OPEN and _in_service:
		_new_run = false
		_ask(&"start", sim.next_station, START_WAIT)


func _stop_events() -> void:
	_queue_kind = &""
	_voice_left = 0.0
	_voice_kind = &""
	for player: AudioStreamPlayer in [_chime, _doors, _air, _joints[0], _joints[1], _shot, _thunder, _voice]:
		player.stop()


func _aim_loops(sim: TrainSim, view: int, hall: float, near: float) -> void:
	var v := sim.speed
	var pull := clampf(absf(sim.accel) / 0.97, 0.0, 1.0)
	var m := sim.position_m
	var bend := maxf(absf(_route.curvature_at(m - 5.0)), absf(_route.curvature_at(m - 60.0)))
	var street := _along(STREET, m) * _traffic
	var open_land := 1.0 - smoothstep(1300.0, 2500.0, m)
	var moving := smoothstep(0.0, 2.0, v)
	var inside := 0.0 if view == CameraRig.View.OUTSIDE else 1.0

	_targets[Loop.MOTOR] = moving * (0.22 + 0.68 * pull) * near
	_pitches[Loop.MOTOR] = clampf(v / 11.11, 0.12, 2.6)
	_targets[Loop.INVERTER] = 0.8 * pull * (1.0 - 0.8 * smoothstep(12.0, 19.0, v)) * near
	_pitches[Loop.INVERTER] = _along(DRIVE_TONE, v * 3.6)
	_targets[Loop.ROLL] = pow(minf(v / 22.0, 1.25), 0.9) * near
	_pitches[Loop.ROLL] = 0.62 + 0.42 * minf(v / 22.0, 1.3)
	_targets[Loop.WIND] = minf(v * v / 625.0, 1.2)
	_pitches[Loop.WIND] = 0.8 + 0.25 * minf(v / 22.0, 1.3)
	_targets[Loop.SQUEAL] = 0.7 * smoothstep(0.0014, 0.0032, bend) * smoothstep(3.0, 9.0, v) * (1.0 - 0.6 * _rain) * near
	_pitches[Loop.SQUEAL] = 0.88 + 0.12 * minf(v / 20.0, 1.2)
	_targets[Loop.RUB] = (0.7 * pull * smoothstep(0.0, 0.8, v) * (1.0 - smoothstep(5.0, 10.0, v)) * near) if sim.accel < -0.1 else 0.0
	_pitches[Loop.RUB] = 0.75 + 0.03 * minf(v, 10.0)
	_targets[Loop.AIRCON] = near
	# The saloon has its own murmur; elsewhere the crowd is heard at stations.
	_targets[Loop.CROWD] = _crowd * (maxf(hall, 0.45) if view == CameraRig.View.PASSENGER else hall)
	_targets[Loop.HALL] = hall
	_targets[Loop.STREET] = street * (1.0 - 0.45 * hall)
	_targets[Loop.NATURE] = open_land * (1.0 - _rain) * (1.0 - 0.7 * hall)
	_targets[Loop.RAIN_OPEN] = _rain * (1.0 - 0.6 * hall)
	_targets[Loop.RAIN_ROOF] = _rain * (1.0 - 0.9 * hall)

	var opened := 1.0 + 0.8 * sim.door_fraction * inside
	var all := MENU_LEVEL if _menu else _duck
	for i in LOOP_COUNT:
		var gain := _targets[i] * VIEW_GAINS[view * LOOP_COUNT + i] * all
		_targets[i] = gain * opened if i >= Loop.CROWD and i <= Loop.NATURE else gain


func _play_loops(delta: float) -> void:
	var t := 1.0 - exp(-EASE * delta)
	for i in LOOP_COUNT:
		var player := _players[i]
		var gain := lerpf(_gains[i], _targets[i], t)
		_gains[i] = gain
		if gain < QUIET:
			if player.playing and _targets[i] < QUIET:
				player.stop()
			continue
		if not player.playing:
			player.play(randf() * player.stream.get_length() if i >= Loop.CROWD else 0.0)
		player.volume_linear = gain
		player.pitch_scale = _pitches[i]


## Walls, open doors and the station hall. Effects that do nothing are switched off.
func _shape_buses(sim: TrainSim, view: int, hall: float) -> void:
	var wall := WALLS[view]
	if wall.y > 0.0:
		wall.y = lerpf(wall.y, DOOR_OPEN_HZ, sim.door_fraction)
	if absf(wall.y - _wall.y) > 60.0 or wall.x != _wall.x:
		_wall = wall
		_set_wall(&"TrainBody", wall.x)
		_set_wall(&"Outside", wall.y)
	var wet := snappedf(hall * HALL_WET[view], 0.01)
	if wet != _wet:
		_wet = wet
		var bus := AudioServer.get_bus_index(&"TrainBody")
		(AudioServer.get_bus_effect(bus, 1) as AudioEffectReverb).wet = wet
		AudioServer.set_bus_effect_enabled(bus, 1, wet > 0.0)


func _set_wall(bus: StringName, hertz: float) -> void:
	var at := AudioServer.get_bus_index(bus)
	AudioServer.set_bus_effect_enabled(at, 0, hertz > 0.0)
	if hertz > 0.0:
		(AudioServer.get_bus_effect(at, 0) as AudioEffectLowPassFilter).cutoff_hz = hertz


## 1 when the ear is inside a station, fading out over 25 m.
func _hall_at(m: float) -> float:
	var away := INF
	for station in _route.stations:
		var start: float = station.platform_start_m
		var end: float = station.platform_end_m
		away = minf(away, maxf(start - m, m - end))
	return 1.0 - smoothstep(0.0, 25.0, away)


## Loudness of the train at the outside camera, from the nearest part of the train.
func _nearness(sim: TrainSim) -> float:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return 1.0
	var ear := camera.global_position
	var nearest := INF
	for i in 5:
		nearest = minf(nearest, ear.distance_squared_to(_route.transform_at(sim.position_m - TRAIN_LENGTH * i / 4.0).origin))
	return pow(NEAR_CAMERA / maxf(sqrt(nearest), NEAR_CAMERA), 0.8)


# --- Short sounds ---

func _train_events(sim: TrainSim, view: int, near: float, delta: float) -> void:
	var level := db_to_linear(EVENT_DB[view]) * near
	if sim.doors != _old_doors:
		_old_doors = sim.doors
		if sim.doors == TrainSim.Doors.OPENING or sim.doors == TrainSim.Doors.CLOSING:
			var opening := sim.doors == TrainSim.Doors.OPENING
			_start(_chime, &"train/chime_open" if opening else &"train/chime_close", level * 0.6)
			_start(_doors, &"train/doors_open" if opening else &"train/doors_close", level)
			if not opening:
				_ask(&"doors", sim.next_station, DOORS_WAIT)

	_air_wait -= delta
	if (sim.speed == 0.0) != (_old_speed == 0.0):
		_start(_air, &"train/brake_release", level * 0.8)
		_air_wait = 2.0
	elif _braking != (sim.accel < (-0.15 if _braking else -0.35)):
		_braking = not _braking
		if _braking and _air_wait <= 0.0:
			_start(_air, &"train/brake_apply", level * 0.8)
			_air_wait = 2.0
	_old_speed = sim.speed

	var bogies := BOGIES[view]
	var at := Vector2i(floori((sim.position_m - bogies.x) / JOINT_EVERY), floori((sim.position_m - bogies.y) / JOINT_EVERY))
	if at != _joint_at:
		if sim.speed > 1.0 and absi(at.x - _joint_at.x) <= 1 and absi(at.y - _joint_at.y) <= 1:
			var gap := AXLE_GAP / sim.speed
			var pick := 0
			while pick < JOINT_GAPS.size() - 1 and gap > sqrt(JOINT_GAPS[pick] * JOINT_GAPS[pick + 1]):
				pick += 1
			var hit := lerpf(0.3, 0.9, minf(sim.speed / 20.0, 1.0)) * level
			if at.x == _joint_at.x and view == CameraRig.View.CAB:
				hit *= 0.5  # the rear bogie
			_next_joint = 1 - _next_joint
			_start(_joints[_next_joint], _joint_name(pick), hit)
		_joint_at = at


func _joint_name(pick: int) -> StringName:
	match pick:
		0: return &"train/joint_0"
		1: return &"train/joint_1"
		2: return &"train/joint_2"
		3: return &"train/joint_3"
	return &"train/joint_4"


func _street_events(sim: TrainSim, view: int, delta: float) -> void:
	var street := _along(STREET, sim.position_m) * _traffic
	var level: float = VIEW_GAINS[view * LOOP_COUNT + Loop.STREET]
	_shot_wait -= delta * street
	if _shot_wait <= 0.0:
		_shot_wait = randf_range(4.0, 11.0)
		_start(_shot, StringName("city/shot_%d" % (randi() % 6)), level * street * randf_range(0.6, 1.2))
	if _own_thunder and _rain > 0.5:
		_thunder_wait -= delta
		if _thunder_wait <= 0.0:
			_thunder_wait = randf_range(25.0, 60.0)
			_roll_thunder(randf())


func _roll_thunder(strength: float) -> void:
	if _thunder == null or not _running or _menu:
		return
	var inside := 1.0 if _view == CameraRig.View.OUTSIDE else 1.5
	_start(_thunder, StringName("city/thunder_%d" % clampi(floori(strength * 3.0), 0, 2)), inside * lerpf(0.6, 1.0, strength))


func _start(player: AudioStreamPlayer, sound: StringName, gain: float) -> void:
	player.stream = _sounds[sound]
	player.volume_linear = gain
	player.play()


# --- Announcements ---

func _announce(sim: TrainSim, delta: float) -> void:
	if not _in_service:
		_said_next = sim.next_station
		_said_arrive = sim.next_station
		if _ends_here and sim.doors != TrainSim.Doors.CLOSED:
			_ends_here = false
			_ask(&"ends", sim.next_station, ENDS_WAIT)
	elif _new_run and sim.doors != TrainSim.Doors.CLOSED:
		_new_run = false
		_said_next = sim.next_station
		_ask(&"start", sim.next_station, START_WAIT)
	elif sim.doors == TrainSim.Doors.CLOSED and sim.speed > 0.0:
		if sim.next_station != _said_next and sim.speed > NEXT_SPEED:
			_said_next = sim.next_station
			_ask(&"next", sim.next_station, 0.0)
		elif sim.next_station != _said_arrive and sim.next_station == _said_next:
			var left := sim.distance_to_stop()
			if left < ARRIVE_M and left > 5.0:
				_said_arrive = sim.next_station
				_ask(&"arrive", sim.next_station, 0.0)

	_voice_left = maxf(_voice_left - delta, -VOICE_GAP)
	_queue_wait -= delta
	if _queue_kind != &"" and _queue_wait <= 0.0 and (_voice_left <= -VOICE_GAP or _queue_kind == &"doors"):
		_speak()
	_duck = move_toward(_duck, DUCK if _voice_left > 0.0 else 1.0, delta * 1.6)


## One announcement can wait. A newer one takes its place, because it is the one that matters.
func _ask(kind: StringName, station: int, wait: float) -> void:
	_queue_kind = kind
	_queue_station = station
	_queue_wait = wait


func _speak() -> void:
	var kind := _queue_kind
	_queue_kind = &""
	var sound := StringName("voice/%s_%d" % ["start_north" if kind == &"start" and _north else String(kind), _queue_station])
	if kind == &"doors":
		sound = &"voice/doors_closing"
	elif kind == &"ends":
		sound = &"voice/ends_here"
	if not _sounds.has(sound):
		return
	_start(_voice, sound, db_to_linear(VOICE_DB[_view]))
	_voice_kind = kind
	_voice_left = _voice.stream.get_length()
	announced.emit(kind, _queue_station)


## Reads a curve of points with rising x. Two points with the same x make a step.
static func _along(points: Array[Vector2], x: float) -> float:
	if x <= points[0].x:
		return points[0].y
	for i in range(1, points.size()):
		if x < points[i].x:
			return remap(x, points[i - 1].x, points[i].x, points[i - 1].y, points[i].y)
	return points[-1].y
