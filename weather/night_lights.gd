class_name NightLights
extends Node3D
## The lamps of the night that are not part of a model: glows round signals, street
## lamps and the train's own lamps, pools of light on the road, light in the stations
## and the headlight beam in wet air. Hidden and free of cost by day in clear weather.

const STREET := Color(1.0, 0.72, 0.40)
## Lamp of a street pole in the space of the pole; see CityKit.
const POLE_LAMP := Vector3(0.0, 8.78, 2.1)
const POOL_SIZE := 13.0
const HEAD_LAMP := Vector3(0.89, 1.40, -9.86)
const TAIL_LAMP := Vector3(1.17, 1.54, -9.80)
## Real lights in the station where the train is, for each graphics level. ULTRA also has its own lamps.
const STATION_LIGHTS: Array[int] = [2, 3, 4, 3]
const HEADLIGHT_NIGHT := 60.0
## Beyond this the halo shader draws nothing.
const SIGNAL_REACH := 1410.0
const FAR_AWAY := AABB(Vector3(-9000, -600, -9000), Vector3(18000, 1200, 18000))

var _route: RouteData
var _track: Track
var _train: TrainView
var _level := -1
var _halos: MultiMesh
var _halo_material: ShaderMaterial
var _pools: MultiMeshInstance3D
var _pool_material: ShaderMaterial
var _train_halos: MultiMesh
var _train_halo_node: MultiMeshInstance3D
var _halo_node: MultiMeshInstance3D
var _street_node: MultiMeshInstance3D
var _beam: MeshInstance3D
var _beam_material: ShaderMaterial
var _spill_material: ShaderMaterial
var _spills: Array[GeometryInstance3D] = []
var _station_lights: Array[OmniLight3D] = []
## Track.aspect_changes and the camera's place when the signal glows were last chosen.
var _aspects_seen := -1
var _chosen_from := Vector3.INF
var _station := -1
var _headlight: SpotLight3D
var _night := 0.0
var _mist := 0.0


func setup(route: RouteData) -> void:
	_route = route


## Finds the lamps of the scene and makes the glows. Safe to call again.
func prepare(level: int, track: Track, train: TrainView, city: Node) -> void:
	if level == _level and track == _track and train == _train:
		return
	_clear()
	_level = level
	_track = track
	_train = train
	_halo_material = _material("halo")
	if track != null:
		_aspects_seen = -1
		var node := _halo_batch("Signals", track.all_signals.size())
		_halos = node.multimesh
		_halo_node = node
	if city != null:
		_add_street_lamps(city)
	if train != null:
		_add_train_lamps(level)
	for i in STATION_LIGHTS[level]:
		var light := OmniLight3D.new()
		light.name = "Station%d" % i
		light.light_color = Color(1.0, 0.95, 0.86)
		light.omni_range = 34.0
		light.omni_attenuation = 0.9
		light.light_specular = 0.8 if level == GraphicsQuality.Level.ULTRA else 0.25
		light.shadow_enabled = false
		light.light_volumetric_fog_energy = 0.0
		add_child(light)
		_station_lights.append(light)
	_station = -1


func set_look(look: Dictionary, sight: float) -> void:
	_night = look.night
	# How much water or dust hangs in the air and catches the light.
	_mist = maxf(maxf(look.fog, look.rain * 0.7), 0.25)
	var dark := maxf(_night, 0.35 * look.fog + 0.25 * look.rain)
	if _halo_material != null:
		_halo_material.set_shader_parameter("strength", lerpf(0.55, 1.0, maxf(_night, look.fog)) * (1.0 + 0.25 * _mist))
		_halo_material.set_shader_parameter("sight", sight)
	if _halo_node != null:
		_halo_node.visible = dark > 0.02
	if _train_halo_node != null:
		_train_halo_node.visible = dark > 0.02
	if _street_node != null:
		_street_node.visible = _night > 0.3
		_pools.visible = _night > 0.02
	if _beam != null:
		_beam_material.set_shader_parameter("strength", dark * _mist * 0.55)
		_spill_material.set_shader_parameter("strength", _night * 0.35)
	if _headlight != null:
		# A lamp so low only grazes the track. At night it stands higher and is stronger,
		# so that the rails show for the first hundred metres.
		var day: Array = _headlight.get_meta("day")
		_headlight.light_energy = lerpf(day[0], HEADLIGHT_NIGHT * (0.45 if _level == GraphicsQuality.Level.ULTRA else 1.0) \
				* (1.0 + 0.9 * look.rain * _night), dark)  # wet concrete gives little light back
		_headlight.spot_attenuation = lerpf(day[1], 0.3, dark)
		_headlight.rotation.x = deg_to_rad(lerpf(day[6], -1.6, dark))
		_headlight.position.y = lerpf(day[2], 3.0, dark)
		_headlight.spot_angle = lerpf(day[3], 26.0, dark)
		_headlight.spot_angle_attenuation = lerpf(day[4], 4.0, dark)
		_headlight.light_projector = day[5] if dark < 0.5 else null  # its narrow picture leaves the rails dark
		_headlight.light_volumetric_fog_energy = lerpf(1.0, 0.08, dark)
	for spill in _spills:
		spill.visible = _night > 0.02
	for light in _station_lights:
		light.visible = _night > 0.02
		light.light_energy = (4.0 if _level == GraphicsQuality.Level.ULTRA else 8.0) * _night * (2.0 / maxf(_station_lights.size(), 2.0) * 0.4 + 0.6)


func update_from(sim: TrainSim, camera: Camera3D, view: int) -> void:
	if _track != null and _halo_node != null and _halo_node.visible:
		var eye := camera.global_position if camera != null else Vector3.INF
		if _track.aspect_changes != _aspects_seen or eye.distance_squared_to(_chosen_from) > 4.0:
			_aspects_seen = _track.aspect_changes
			_chosen_from = eye
			_choose_signals(eye)
	if _beam != null:
		# From the cab one looks along the beam, where a cone looks wrong.
		_beam.visible = view == CameraRig.View.OUTSIDE and maxf(_night, _mist - 0.3) > 0.02
	if _night > 0.02 and not _station_lights.is_empty():
		_move_station_lights(sim.position_m)


## Glows only for the signals that shine towards the camera within the reach of the glow.
## The line has more than forty, for both directions, and a glow seen from behind would
## still cost its pixels.
func _choose_signals(eye: Vector3) -> void:
	var count := 0
	for item in _track.all_signals:
		var at: Transform3D = item.frame.translated_local(Vector3(0.0, LineParts.lamp_height(item.aspect), 0.12))
		if eye.is_finite():
			var to_eye := eye - at.origin
			var far := to_eye.length()
			if far > SIGNAL_REACH or (far > 20.0 and to_eye.dot(at.basis.z) < 0.0):
				continue
		_halos.set_instance_transform(count, at)
		_halos.set_instance_color(count, Track.LAMPS[item.aspect])
		_halos.set_instance_custom_data(count, Color(0.42, 0.0135, 0.0, 3.5))
		count += 1
	_halos.visible_instance_count = count


## The lights stand in the station that the train is in, or the next one.
func _move_station_lights(m: float) -> void:
	var at := _route.stations.size() - 1
	for i in _route.stations.size():
		if m < float(_route.stations[i].platform_end_m) + 130.0:
			at = i
			break
	if at == _station:
		return
	_station = at
	var info := _route.stations[at]
	var frame := _route.transform_at((info.platform_start_m + info.platform_end_m) / 2.0)
	var count := _station_lights.size()
	for i in count:
		_station_lights[i].transform = frame * Transform3D(Basis.IDENTITY,
				Vector3(Track.MIDDLE, 5.6, ((i + 0.5) / count - 0.5) * StationParts.HALF * 2.0))
		_station_lights[i].omni_range = 26.0 + 32.0 / count


func _clear() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	for spill in _spills:
		if is_instance_valid(spill):
			spill.queue_free()
	if is_instance_valid(_beam):
		_beam.queue_free()
	if is_instance_valid(_train_halo_node):
		_train_halo_node.queue_free()
	_spills.clear()
	_station_lights.clear()
	_beam = null
	_train_halo_node = null
	_halo_node = null
	_street_node = null
	_pools = null
	_halos = null


func _add_street_lamps(city: Node) -> void:
	var lamps: Array[Transform3D] = []
	for node: MultiMeshInstance3D in city.find_children("*", "MultiMeshInstance3D", true, false):
		if not (node.name.begins_with("Pole") or node.name.begins_with("Transformer")):
			continue
		for i in node.multimesh.instance_count:
			lamps.append(node.global_transform * node.multimesh.get_instance_transform(i))
	if lamps.is_empty():
		return
	var node := _halo_batch("StreetLamps", lamps.size())
	_street_node = node
	_pools = MultiMeshInstance3D.new()
	_pools.name = "Pools"
	_pools.multimesh = MultiMesh.new()
	_pools.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_pools.multimesh.mesh = _pool_mesh()
	_pools.multimesh.instance_count = lamps.size()
	_pools.custom_aabb = FAR_AWAY
	_pool_material = _material("lamp_pool")
	_pool_material.set_shader_parameter("noise", load("res://weather/textures/clouds.webp"))
	_pool_material.set_shader_parameter("light", STREET)
	_pools.material_override = _pool_material
	_plain(_pools)
	add_child(_pools)
	for i in lamps.size():
		var at := lamps[i] * POLE_LAMP
		node.multimesh.set_instance_transform(i, Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), at))
		node.multimesh.set_instance_color(i, STREET)
		node.multimesh.set_instance_custom_data(i, Color(0.75, 0.0022, 1.0, 0.8))
		_pools.multimesh.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(at.x, lamps[i].origin.y + 0.10, at.z)))


func _add_train_lamps(level: int) -> void:
	_headlight = _train.get_node_or_null("Car1/Body/Headlight")
	if _headlight != null and not _headlight.has_meta("day"):
		_headlight.set_meta("day", [_headlight.light_energy, _headlight.spot_attenuation, _headlight.position.y,
				_headlight.spot_angle, _headlight.spot_angle_attenuation, _headlight.light_projector, _headlight.rotation_degrees.x])
	var shell := _train.get_node("Car1/Body/Shell")
	var tail := _train.get_node("Car%d/Body/Shell" % TrainView.CARS)
	# Two head lamps and two tail lamps as one batch each, so that they lean with their car.
	_train_halo_node = _halo_batch("HeadGlow", 2, shell)
	var red := _halo_batch("TailGlow", 2, tail)
	_spills.append(red)  # shown at night only
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var back := Basis(Vector3.UP, PI)
		_train_halo_node.multimesh.set_instance_transform(i, Transform3D(back, HEAD_LAMP * Vector3(side, 1, 1)))
		_train_halo_node.multimesh.set_instance_color(i, Color(1.0, 0.96, 0.86))
		_train_halo_node.multimesh.set_instance_custom_data(i, Color(0.62, 0.0040, 0.0, 1.2))
		red.multimesh.set_instance_transform(i, Transform3D(back, TAIL_LAMP * Vector3(side, 1, 1)))
		red.multimesh.set_instance_color(i, Color(1.0, 0.05, 0.03))
		red.multimesh.set_instance_custom_data(i, Color(0.36, 0.0030, 0.0, 1.2))

	_beam_material = _material("glow")
	_beam_material.set_shader_parameter("beam", 1.0)
	_beam = MeshInstance3D.new()
	_beam.name = "Beam"
	_beam.mesh = _beam_mesh()
	_beam.material_override = _beam_material
	_plain(_beam)
	shell.add_child(_beam)

	_spill_material = _material("glow")
	if level == GraphicsQuality.Level.LOW:
		return
	var spill := _spill_mesh()
	for i in TrainView.CARS:
		var node := MeshInstance3D.new()
		node.name = "WindowLight"
		node.mesh = spill
		node.material_override = _spill_material
		node.visibility_range_end = 120.0
		_plain(node)
		_train.get_node("Car%d" % (i + 1)).add_child(node)
		_spills.append(node)


func _halo_batch(title: String, count: int, parent: Node = self) -> MultiMeshInstance3D:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var node := MultiMeshInstance3D.new()
	node.name = title
	node.multimesh = MultiMesh.new()
	node.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	node.multimesh.use_colors = true
	node.multimesh.use_custom_data = true
	node.multimesh.mesh = quad
	node.multimesh.instance_count = count
	node.custom_aabb = FAR_AWAY
	node.material_override = _halo_material
	_plain(node)
	parent.add_child(node)
	return node


static func _plain(node: GeometryInstance3D) -> void:
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED


static func _material(file: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://weather/shaders/%s.gdshader" % file)
	return m


static func _pool_mesh() -> ArrayMesh:
	var mesh := PlaneMesh.new()
	mesh.size = Vector2.ONE * POOL_SIZE * 2.0
	mesh.subdivide_width = 2
	mesh.subdivide_depth = 2
	var made := ArrayMesh.new()
	made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mesh.get_mesh_arrays())
	return made


## An open cone from between the head lamps, bright at the lamps and fading ahead.
static func _beam_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const SIDES := 20
	const RINGS: Array[Vector3] = [Vector3(0.0, 0.10, 0.50), Vector3(3.0, 0.65, 0.34), Vector3(9.0, 1.7, 0.16), Vector3(22.0, 3.8, 0.05), Vector3(42.0, 6.6, 0.0)]
	for lamp: float in [-HEAD_LAMP.x, HEAD_LAMP.x]:
		for r in RINGS.size() - 1:
			for i in SIDES:
				var quad: Array = []
				for k: Vector2i in [Vector2i(r, i), Vector2i(r, i + 1), Vector2i(r + 1, i + 1), Vector2i(r, i), Vector2i(r + 1, i + 1), Vector2i(r + 1, i)]:
					var ring := RINGS[k.x]
					var a := TAU * k.y / SIDES
					quad.append([Vector3(lamp + cos(a) * ring.y, HEAD_LAMP.y - 0.035 * ring.x + sin(a) * ring.y * 0.8, HEAD_LAMP.z - ring.x),
							Vector3(cos(a), sin(a), 0.15).normalized(), ring.z])
				for corner: Array in quad:
					st.set_color(Color(1.0, 0.95, 0.84) * corner[2])
					st.set_normal(corner[1])
					st.add_vertex(corner[0])
	return st.commit()


## Patches of light beside a car: on the deck and on the parapet, below each window.
static func _spill_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var places: Array[Vector2] = []
	for z in TrainMesh.WINDOW_Z:
		places.append(Vector2(z, TrainMesh.WINDOW_HALF))
	for z in TrainMesh.DOOR_Z:
		places.append(Vector2(z, TrainMesh.DOOR_HALF * 0.7))
	var y := Track.BASE_Y + 0.05
	for place in places:
		var a := place.x - place.y * 1.35
		var b := place.x + place.y * 1.35
		# Left: a narrow strip of deck, then up the parapet. Right: across the other track.
		_patch(st, Vector3(-1.75, y, a), Vector3(-1.75, y, b), Vector3(-2.52, y, b), Vector3(-2.52, y, a), 0.5)
		_patch(st, Vector3(-2.54, y, a), Vector3(-2.54, y, b), Vector3(-2.54, Track.PARAPET_Y, b), Vector3(-2.54, Track.PARAPET_Y, a), 0.8)
		_patch(st, Vector3(2.0, y, a), Vector3(2.0, y, b), Vector3(5.2, y, b + 0.5), Vector3(5.2, y, a - 0.5), 0.55)
	return st.commit()


static func _patch(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, light: float) -> void:
	var tone := Color(1.0, 0.97, 0.90) * light
	for corner: Array in [[a, Vector2(0, 0)], [b, Vector2(1, 0)], [c, Vector2(1, 1)], [a, Vector2(0, 0)], [c, Vector2(1, 1)], [d, Vector2(0, 1)]]:
		st.set_color(tone)
		st.set_uv(corner[1])
		st.set_normal(Vector3.UP)
		st.add_vertex(corner[0])
