class_name RainEffects
extends Node3D
## Falling drops, splashes and wet windows. Everything moves in the shaders; this
## script only says where the camera, the roofs and the cars are.

const DROPS: Array[int] = [500, 1400, 3200, 7000]
const SPLASHES: Array[int] = [0, 140, 360, 700]
const FALL := Vector3(1.3, -9.2, 0.7)
## The sheltered boxes. Station space is that of StationBuilder; car space that of TrainMesh.
const STATION_MIDDLE := Vector3(Track.MIDDLE, 3.4, 0.0)
const STATION_HALF := Vector3(StationParts.ROOF_EDGE + Track.MIDDLE, 4.4, StationParts.HALF + StationParts.ROOF_OVER)
const CAR_MIDDLE := Vector3(0.0, 2.4, 0.0)
const CAR_HALF := Vector3(1.5, 1.52, 9.95)
const AREA := AABB(Vector3(-9000, -600, -9000), Vector3(18000, 1200, 18000))

## Seconds that the glass takes to lose its drops under a roof.
const DRY_SECONDS := 26.0
## Wiper pivots, reach of the blade and arcs on the front glass; see build_model.gd.
const WIPER_ARMS: Array[Vector4] = [Vector4(-0.05, 1.93, 0.30, 0.84), Vector4(-0.62, 1.93, 0.25, 0.79), Vector4(0.84, 1.93, 0.52, 1.05)]
const WIPER_ARCS: Array[Vector2] = [Vector2(2.67, 1.36), Vector2(2.55, 1.30), Vector2(1.21, 1.74)]

var amount := 0.0

var _drops: MeshInstance3D
var _splashes: MeshInstance3D
var _screen: MeshInstance3D
var _windows: MeshInstance3D
var _materials: Array[ShaderMaterial] = []
var _made := -1
var _route: RouteData
var _train: TrainView
var _bodies: Array[Node3D] = []
var _wipers: Array[Node3D] = []
var _stations: Array[Transform3D] = []
var _clock := 0.0
var _wetness := 0.0
var _last_eye := Vector3.INF
var _camera_speed := Vector3.ZERO
var _tint := Color(0.72, 0.76, 0.80)


func setup(route: RouteData) -> void:
	_route = route
	_stations.clear()
	for station in route.stations:
		_stations.append(route.transform_at((station.platform_start_m + station.platform_end_m) / 2.0))


## Makes the parts that this level needs. Called when rain is chosen, never while driving.
func prepare(level: int, train: TrainView) -> void:
	if level == _made and train == _train:
		return
	clear()
	_made = level
	_train = train
	_drops = _part("Drops", _drop_mesh(DROPS[level]), "rain")
	if SPLASHES[level] > 0:
		_splashes = _part("Splashes", _splash_mesh(SPLASHES[level]), "splash")
	if train != null:
		for i in TrainView.CARS:
			_bodies.append(train.get_node("Car%d/Body" % (i + 1)))
		var glass := "windscreen_clear" if level >= GraphicsQuality.Level.HIGH else "windscreen"
		_screen = _pane(train, "Car1/Body/Shell/Nose", "glass_front", glass, true)
		_windows = _pane(train, "Car%d/Body/Shell/Side" % (TrainView.PASSENGER_CAR + 1), "glass", glass, false)
		for i in 3:
			var wiper := train.get_node_or_null("Car1/Body/Shell/Wiper%d" % (i + 1)) as Node3D
			if wiper != null:
				_wipers.append(wiper)


func clear() -> void:
	for node: Node in [_drops, _splashes, _screen, _windows]:
		if is_instance_valid(node):
			node.get_parent().remove_child(node)
			node.queue_free()
	_drops = null
	_splashes = null
	_screen = null
	_windows = null
	_wipers.clear()
	_bodies.clear()
	_materials.clear()
	_made = -1


## Starts a trip with this much rain already on the glass.
func reset(rain: float) -> void:
	amount = rain
	_wetness = rain
	_last_eye = Vector3.INF
	visible = rain > 0.0
	for part: MeshInstance3D in [_screen, _windows]:
		if part != null:
			part.visible = false
	for wiper in _wipers:  # at rest
		wiper.rotation.z = 0.0


func set_tint(sky_low: Color, day: float) -> void:
	_tint = sky_low.lerp(Color(0.86, 0.89, 0.92), 0.55 * day)
	for part: MeshInstance3D in [_screen, _windows]:
		if part != null:
			var m := part.material_override as ShaderMaterial
			m.set_shader_parameter("above", sky_low.lerp(Color(0.9, 0.93, 0.95), 0.4 * day))
			m.set_shader_parameter("below", sky_low.darkened(0.72))
	if _drops != null:
		var rain := _drops.material_override as ShaderMaterial
		rain.set_shader_parameter("tint", _tint)
		rain.set_shader_parameter("strength", lerpf(0.34, 0.60, day))
	if _splashes != null:
		(_splashes.material_override as ShaderMaterial).set_shader_parameter("tint", _tint.lerp(Color(0.25, 0.24, 0.24), 0.5 * (1.0 - day)))


## True where neither a station roof nor the train keeps the rain off. The shaders use the same boxes.
func falls_at(world: Vector3) -> bool:
	for frame in _stations:
		if _inside(frame.affine_inverse() * world, STATION_MIDDLE, STATION_HALF):
			return false
	for body in _bodies:
		if _inside(body.global_transform.affine_inverse() * world, CAR_MIDDLE, CAR_HALF):
			return false
	return true


func update_from(sim: TrainSim, camera: Camera3D, view: int, delta: float, beam: float) -> void:
	if amount <= 0.0 or _made < 0 or _train == null:
		return
	_clock += delta
	var eye := camera.global_position
	# After a jump to another place or view the camera has no speed for a moment.
	if delta > 0.0 and eye.distance_to(_last_eye) < 60.0 * delta + 0.05:
		_camera_speed = _camera_speed.lerp((eye - _last_eye) / delta, minf(1.0, delta * 12.0))
	else:
		_camera_speed = Vector3.ZERO if view == CameraRig.View.OUTSIDE else -_bodies[0].global_basis.z * sim.speed
	_last_eye = eye

	var near := _nearest_cars(eye)
	var cars_in: Array[Projection] = []
	var cars_out: Array[Projection] = []
	for i in near:
		cars_out.append(Projection(_bodies[i].global_transform))
		cars_in.append(Projection(_bodies[i].global_transform.affine_inverse()))
	var stations := _nearest_stations(eye)
	for m in _materials:
		m.set_shader_parameter("station_in", stations)
		m.set_shader_parameter("car_in", cars_in)
		m.set_shader_parameter("cars", near.size())
		m.set_shader_parameter("amount", amount)
	var rain := _drops.material_override as ShaderMaterial
	rain.set_shader_parameter("camera_speed", _camera_speed)
	var head := _bodies[0].global_transform
	rain.set_shader_parameter("beam", beam)
	rain.set_shader_parameter("beam_at", head * Vector3(0, 1.4, -10.0))
	rain.set_shader_parameter("beam_way", -(head.basis * Basis(Vector3.RIGHT, deg_to_rad(-2.0))).z)
	if _splashes != null:
		var splash := _splashes.material_override as ShaderMaterial
		splash.set_shader_parameter("car_out", cars_out)
		splash.set_shader_parameter("deck", Projection(_deck_near(sim.position_m, camera)))

	_wet_glass(sim, view, delta)


func _wet_glass(sim: TrainSim, view: int, delta: float) -> void:
	var cab := view == CameraRig.View.CAB
	var inside := cab or view == CameraRig.View.PASSENGER
	var place := _bodies[0 if cab else TrainView.PASSENGER_CAR].global_transform * Vector3(0, 4.6, -9.0 if cab else 0.0)
	var raining := falls_at(place)
	_wetness = move_toward(_wetness, amount if raining else 0.0, delta / (3.0 if raining else DRY_SECONDS))
	_screen.visible = cab
	_windows.visible = inside and not cab
	# The wipers stop at rest when the glass has been under a roof for a while.
	var period := lerpf(3.2, 1.7, amount)
	var wiping := _wetness > 0.35 or fposmod(_clock, period) > 0.08
	if not wiping:
		_clock -= delta
	var speed := clampf(sim.speed / 22.0, 0.0, 1.0)
	for part: MeshInstance3D in [_screen, _windows]:
		if not part.visible:
			continue
		var m := part.material_override as ShaderMaterial
		m.set_shader_parameter("clock", _clock)
		m.set_shader_parameter("wetness", _wetness)
		m.set_shader_parameter("amount", _wetness if raining else 0.15 * _wetness)
		m.set_shader_parameter("wiper_period", period)
	for i in _wipers.size():
		var arc := WIPER_ARCS[i]
		var u := 0.5 - 0.5 * cos(TAU * fposmod(_clock, period) / period)
		_wipers[i].rotation.z = (arc.y - arc.x) * u
	(_windows.material_override as ShaderMaterial).set_shader_parameter("flow", Vector2(speed * 1.6, -1.0).normalized())


static func _inside(p: Vector3, middle: Vector3, half: Vector3) -> bool:
	var d := (p - middle).abs()
	return d.x < half.x and d.y < half.y and d.z < half.z


func _nearest_cars(eye: Vector3) -> Array[int]:
	var best := 0
	var least := INF
	for i in TrainView.CARS:
		var far := _bodies[i].global_position.distance_squared_to(eye)
		if far < least:
			least = far
			best = i
	var first := clampi(best - 1, 0, TrainView.CARS - 3)
	return [first, first + 1, first + 2]


func _nearest_stations(eye: Vector3) -> Array[Projection]:
	var first := 0
	for i in _stations.size():
		if _stations[i].origin.distance_squared_to(eye) < _stations[first].origin.distance_squared_to(eye):
			first = i
	var second := maxi(first - 1, 0)
	if first + 1 < _stations.size() and _stations[first + 1].origin.distance_squared_to(eye) < _stations[second].origin.distance_squared_to(eye) or second == first:
		second = first + 1
	return [Projection(_stations[first].affine_inverse()), Projection(_stations[second].affine_inverse())]


## A frame of the track near what the camera sees.
func _deck_near(front_m: float, camera: Camera3D) -> Transform3D:
	var m := front_m
	var ahead := camera.global_position - camera.global_basis.z * 9.0
	for i in 2:
		var here := _route.transform_at(m)
		m += (ahead - here.origin).dot(-here.basis.z)
	return _route.transform_at(m)


# --- Making the parts ---

func _part(title: String, mesh: ArrayMesh, shader: String) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = title
	node.mesh = mesh
	node.custom_aabb = AREA
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var m := ShaderMaterial.new()
	m.shader = load("res://weather/shaders/%s.gdshader" % shader)
	m.set_shader_parameter("station_middle", STATION_MIDDLE)
	m.set_shader_parameter("station_half", STATION_HALF)
	m.set_shader_parameter("car_middle", CAR_MIDDLE)
	m.set_shader_parameter("car_half", CAR_HALF)
	if shader == "rain":
		m.set_shader_parameter("fall", FALL)
	else:
		m.set_shader_parameter("deck_low", Vector3(Track.DECK_LEFT + 0.15, Track.BASE_Y + 0.02, -17.0))
		m.set_shader_parameter("deck_size", Vector3(Track.DECK_RIGHT - Track.DECK_LEFT - 0.3, 0.0, 34.0))
	node.material_override = m
	_materials.append(m)
	add_child(node)
	return node


static func _drop_mesh(count: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 56
	var points := PackedVector3Array()
	var picks := PackedVector2Array()
	for i in count:
		points.append(Vector3(rng.randf(), rng.randf(), rng.randf()))
		picks.append(Vector2(pow(rng.randf(), 0.8), rng.randf()))
	return _quads(points, picks)


static func _splash_mesh(count: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 57
	var points := PackedVector3Array()
	var picks := PackedVector2Array()
	for i in count:
		points.append(Vector3(i, 0, 0))
		picks.append(Vector2(rng.randf(), 1.0 if i % 5 < 2 else 0.0))
	return _quads(points, picks)


static func _quads(at: PackedVector3Array, picks: PackedVector2Array) -> ArrayMesh:
	const CORNERS: Array[Vector2] = [Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0)]
	var points := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var indices := PackedInt32Array()
	for i in at.size():
		for c in CORNERS:
			points.append(at[i])
			uvs.append(c)
			uv2s.append(picks[i])
		indices.append_array([i * 4, i * 4 + 1, i * 4 + 2, i * 4, i * 4 + 2, i * 4 + 3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## The glass of a car once more, with drops on it. UV is the place on the glass in metres.
func _pane(train: TrainView, path: String, surface: String, shader: String, front: bool) -> MeshInstance3D:
	var from := train.get_node(path) as MeshInstance3D
	var source := from.mesh as ArrayMesh
	var arrays := source.surface_get_arrays(source.surface_find_by_name(surface))
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs := PackedVector2Array()
	for p in points:
		uvs.append(Vector2(p.x, p.y) if front else Vector2(p.z + (40.0 if p.x > 0.0 else 0.0), p.y))
	var made := []
	made.resize(Mesh.ARRAY_MAX)
	made[Mesh.ARRAY_VERTEX] = points
	made[Mesh.ARRAY_TEX_UV] = uvs
	made[Mesh.ARRAY_INDEX] = arrays[Mesh.ARRAY_INDEX]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, made)
	var node := MeshInstance3D.new()
	node.name = "Drops" + ("Front" if front else "Side")
	node.mesh = mesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var m := ShaderMaterial.new()
	m.shader = load("res://weather/shaders/%s.gdshader" % shader)
	if front:
		m.set_shader_parameter("wipers", 3)
		m.set_shader_parameter("wiper_arm", WIPER_ARMS)
		m.set_shader_parameter("wiper_arc", WIPER_ARCS)
	node.material_override = m
	node.visible = false
	from.get_parent().add_child(node)
	return node
