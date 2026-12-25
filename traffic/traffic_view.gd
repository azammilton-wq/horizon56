class_name TrafficView
extends Node3D
## Pictures and sound of the computer trains near the camera. A few train bodies are kept
## and lent to the nearest trains, so nothing is made while the game runs.
##
## A body is the light train: two batches, one of cars with a front and one without. From
## HIGH up the nearest train gets the real model instead, still without passengers.

const CARS := 6
const BODIES := 3
## How far trains are drawn, by level.
const RANGES: Array[float] = [900.0, 1200.0, 1500.0, 1800.0]
const FINE_LEVEL := 2
const FINE_RANGE := 75.0
const FINE_LEAVE := 95.0
const PANTOGRAPH_CARS: Array[int] = [1, 4]
const HEAR := 130.0

class Body:
	var node := Node3D.new()
	var heads := MultiMesh.new()
	var middles := MultiMesh.new()
	var views: Array[MultiMeshInstance3D] = []
	var train := -1
	var doors := -1.0

var _bodies: Array[Body] = []
var _fine: FineTrain
var _fine_train := -1
var _players: Array[AudioStreamPlayer3D] = []
var _idle := 0.0  # seconds since the last update_from
var _held := false
var _heard: Array[int] = []
var _level := 0
var _places: Array[Transform3D] = []
var _order: Array[Dictionary] = []


func _init() -> void:
	_places.resize(CARS)
	var livery := TrainLivery.load_brand()
	var material := LightCar.material(livery)
	var meshes: Array[ArrayMesh] = [LightCar.build(true, livery), LightCar.build(false, livery)]
	for i in BODIES:
		var body := Body.new()
		for k in 2:
			var many := body.heads if k == 0 else body.middles
			many.transform_format = MultiMesh.TRANSFORM_3D
			many.use_custom_data = true
			many.use_colors = true  # without it the Compatibility renderer gives every copy black
			many.mesh = meshes[k]
			many.instance_count = 2 if k == 0 else 4
			for c in many.instance_count:
				many.set_instance_color(c, Color.WHITE)
			var view := MultiMeshInstance3D.new()
			view.multimesh = many
			view.material_override = material
			view.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC
			# The train is 119 m long and its cars stand round the middle.
			view.custom_aabb = AABB(Vector3(-62.0, -8.0, -62.0), Vector3(124.0, 20.0, 124.0))
			body.node.add_child(view)
			body.views.append(view)
		body.node.name = "Train%d" % (i + 1)
		body.node.visible = false
		add_child(body.node)
		_bodies.append(body)
	for i in 2:
		var player := AudioStreamPlayer3D.new()
		player.name = "Passing%d" % (i + 1)
		player.unit_size = 14.0
		player.max_distance = HEAR + 20.0
		player.attenuation_filter_cutoff_hz = 9000.0
		add_child(player)
		_players.append(player)
		_heard.append(-1)


func set_level(quality: int) -> void:
	_level = clampi(quality, 0, RANGES.size() - 1)
	for body in _bodies:
		for view in body.views:
			view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if _level == 0 \
					else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	if _level >= FINE_LEVEL and _fine == null:
		_fine = FineTrain.new()
		_fine.name = "FineTrain"
		_fine.visible = false
		add_child(_fine)
	if _level < FINE_LEVEL and _fine != null:
		_fine.queue_free()
		_fine = null
		_fine_train = -1


func hide_all() -> void:
	for body in _bodies:
		body.node.visible = false
		body.train = -1
	if _fine != null:
		_fine.visible = false
	_fine_train = -1
	for i in _players.size():
		_players[i].stop()
		_heard[i] = -1


## Nobody updates the trains in a pause or a cutscene, so the passing sound is held too.
func _process(delta: float) -> void:
	_idle += delta
	if _idle > 0.2 and not _held:
		_held = true
		for player in _players:
			player.stream_paused = true


## t: how far the picture is between the last tick and the next one, 0 to 1.
func update_from(traffic: Traffic, t: float, _delta: float) -> void:
	_idle = 0.0
	if _held:
		_held = false
		for player in _players:
			player.stream_paused = false
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null:
		return
	var eye := camera.global_position
	_order.clear()
	for train in traffic.trains:
		var route := traffic.map.route(train.leg)
		var front := train.between(t)
		var away := minf(_away(eye, route, front), minf(_away(eye, route, front - 59.0), _away(eye, route, front - 118.0)))
		if away < RANGES[_level]:
			_order.append({"train": train, "front": front, "away": away})
	if _order.size() > 1:
		_order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.away < b.away)

	if _fine != null:
		var close: Dictionary = _order[0] if not _order.is_empty() else {}
		var limit := FINE_LEAVE if not close.is_empty() and close.train.id == _fine_train else FINE_RANGE
		_fine_train = close.train.id if not close.is_empty() and close.away < limit else -1
		_fine.visible = _fine_train >= 0
	for i in BODIES:
		_show(_bodies[i], _order[i] if i < _order.size() else {}, traffic, t)
	_sound(traffic, t, eye)


static func _away(eye: Vector3, route: RouteData, m: float) -> float:
	return eye.distance_to(route.transform_at(m).origin)


func _show(body: Body, item: Dictionary, traffic: Traffic, t: float) -> void:
	if item.is_empty():
		body.node.visible = false
		body.train = -1
		return
	var train: TrafficTrain = item.train
	if train.speed == 0.0 and train.accel == 0.0 and body.train == train.id and body.node.visible and train.id != _fine_train \
			and body.doors == train.doors_between(t):
		return  # standing: everything is where it was
	var route := traffic.map.route(train.leg)
	var doors := train.doors_between(t)
	for i in CARS:
		var middle: float = item.front - TrainMesh.CAR_LENGTH * (i + 0.5)
		var a := route.transform_at(middle + TrainMesh.BOGIE)
		var b := route.transform_at(middle - TrainMesh.BOGIE)
		_places[i] = Transform3D(Basis.looking_at(a.origin - b.origin, (a.basis.y + b.basis.y).normalized()), (a.origin + b.origin) * 0.5)
	if train.id == _fine_train:
		body.node.visible = false
		body.train = -1
		_fine.place(_places, item.front, doors)
		return
	body.node.visible = true
	body.train = train.id
	body.doors = doors
	var centre := _places[2].origin
	body.node.position = centre
	for i in CARS:
		var at := _places[i]
		at.origin -= centre
		var end := i == 0 or i == CARS - 1
		if i == CARS - 1:
			at.basis = at.basis.rotated(at.basis.y.normalized(), PI)
		var many := body.heads if end else body.middles
		var k := (0 if i == 0 else 1) if end else i - 1
		many.set_instance_transform(k, at)
		# Platforms are on the left. The last car is turned round, so there it is the right.
		many.set_instance_custom_data(k, Color(1.0 if i == 0 else 2.0 if i == CARS - 1 else 0.0, doors,
				1.0 if i == CARS - 1 else -1.0, 1.0 if PANTOGRAPH_CARS.has(i) else 0.0))


# --- Sound ---

## A moving train nearby rolls past. The player sits at the part of the train nearest to the ear.
func _sound(traffic: Traffic, t: float, eye: Vector3) -> void:
	for i in _players.size():
		var player := _players[i]
		if player.stream == null:
			player.bus = &"Outside" if AudioServer.get_bus_index(&"Outside") >= 0 else &"Master"
			player.stream = Soundscape.open("res://audio/train/%s.ogg" % ["roll", "motor"][i], true)
		var item: Dictionary = _order[0] if not _order.is_empty() else {}
		if item.is_empty() or item.away > HEAR or item.train.speed < 0.5:
			if player.playing:
				player.volume_db -= 1.5
				if player.volume_db < -45.0:
					player.stop()
			continue
		var train: TrafficTrain = item.train
		var route := traffic.map.route(train.leg)
		var near := Vector3.ZERO
		var best := INF
		for k in 5:
			var p := route.transform_at(item.front - TrafficTrain.LENGTH * k / 4.0).origin
			if p.distance_squared_to(eye) < best:
				best = p.distance_squared_to(eye)
				near = p
		var v := train.speed
		player.global_position = near if not player.playing else player.global_position.lerp(near, 0.3)
		var loud := pow(minf(v / 22.0, 1.2), 0.9) if i == 0 else 0.15 + 0.5 * clampf(absf(train.accel), 0.0, 1.0)
		player.volume_db = move_toward(player.volume_db if player.playing else -30.0, linear_to_db(maxf(loud, 0.01)), 2.0)
		player.pitch_scale = 0.62 + 0.42 * minf(v / 22.0, 1.3) if i == 0 else clampf(v / 11.11, 0.12, 2.6)
		if not player.playing:
			player.play()
