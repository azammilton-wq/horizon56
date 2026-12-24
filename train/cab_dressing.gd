extends Node3D
## The working parts on the 3D desk: switches and their lamps, two air gauges,
## three screens, and the wipers and headlights when the driver has switches for
## them. Child of the shell of the first car, so it is in car space.

const NAMES: Array[String] = ["BATT", "KEY", "PANTO", "COMP", "REV", "LIGHT", "WIPER", "TEST", "ALERT"]
const GREEN := Color(0.2, 1.0, 0.45)
const AMBER := Color(1.0, 0.7, 0.15)
const WHITE := Color(0.92, 0.96, 1.0)
const RED := Color(1.0, 0.18, 0.12)
const SEEN_TO := 30.0

## null: the train is ready and its wipers and lamps look after themselves.
var systems: CabSystems
var events: TripEvents
var platform_camera: PlatformCamera

var screens: Array[Label3D] = []

var _view: TrainView
var _picture: MeshInstance3D
var _levers: Array[Node3D] = []
var _lamps: Array[MeshInstance3D] = []
var _needles: Array[Node3D] = []
var _dark: StandardMaterial3D
var _lit: StandardMaterial3D
var _glass: ShaderMaterial
var _glass_node: MeshInstance3D
var _sweep := 0.0
var _lights_on := true


func setup(view: TrainView) -> void:
	_view = view
	# After main has moved everything, so that the switches have the last word.
	process_priority = 100
	_dark = _flat(Color(0.05, 0.07, 0.06), false)
	_lit = _flat(GREEN, true)
	var tilt := deg_to_rad(-20.6)
	var lift := Vector3(0, 0.35, 0.93)
	for i in 3:
		var at := Vector3(-0.97 + i * 0.56, 1.92, -9.375)
		var back := _quad(Vector2(0.38, 0.205), _flat(Color(0.015, 0.03, 0.04), true))
		back.position = at + lift * 0.009
		back.rotation.x = tilt
		var label := _label(at + lift * 0.012, 0.00062, 58, WHITE)
		label.rotation.x = tilt
		screens.append(label)
	_picture = _quad(Vector2(0.36, 0.2025), _flat(Color.WHITE, true))
	_picture.position = Vector3(-0.97, 1.92, -9.375) + lift * 0.014
	_picture.rotation.x = tilt
	_picture.visible = false

	var up := Vector3(0, 0.32, 0.085).normalized()
	var on_desk := Basis(Vector3.RIGHT, up, Vector3.RIGHT.cross(up))
	for i in NAMES.size():
		var base := Node3D.new()
		base.transform = Transform3D(on_desk, _desk(-0.72 + i * 0.105, 0.90))
		add_child(base)
		var lever := Node3D.new()
		base.add_child(lever)
		var stick := _mesh(_cylinder(0.008, 0.006, 0.05), _flat(Color(0.75, 0.77, 0.78), false), lever)
		stick.position.y = 0.025
		_levers.append(lever)
		var lamp := _mesh(_cylinder(0.006, 0.009, 0.008), _dark, base)
		lamp.position = Vector3(0, 0.004, -0.04)
		_lamps.append(lamp)
		var name_label := _label(Vector3.ZERO, 0.00035, 48, Color(0.05, 0.08, 0.06))
		_move(name_label, base)
		name_label.position = Vector3(0, 0.003, 0.033)
		name_label.rotation.x = -PI / 2.0

	for i in 2:
		var dial := Node3D.new()
		dial.transform = Transform3D(on_desk, _desk(-0.66 + i * 0.12, 0.35))
		add_child(dial)
		var face := _mesh(_cylinder(0.048, 0.054, 0.012), _flat(Color(0.93, 0.94, 0.9), false), dial)
		var needle := Node3D.new()
		needle.position.y = 0.009
		dial.add_child(needle)
		var box := BoxMesh.new()
		box.size = Vector3(0.005, 0.003, 0.042)
		var hand := _mesh(_solid(box), _flat(Color(0.75, 0.05, 0.03), false), needle)
		hand.position.z = -0.018
		_needles.append(needle)
		var title := _label(Vector3.ZERO, 0.00032, 48, Color(0.05, 0.08, 0.06))
		title.text = ["AIR", "BRAKE"][i]
		_move(title, dial)
		title.position = Vector3(0, 0.0075, 0.022)
		title.rotation.x = -PI / 2.0
	for i in NAMES.size():
		(_levers[i].get_parent().get_child(2) as Label3D).text = NAMES[i]


func update_from(sim: TrainSim, route: RouteData) -> void:
	for i in _levers.size():
		var v := systems.state(i) if systems != null else (1.0 if i not in [6, 7, 8] else 0.0)
		_levers[i].rotation.x = deg_to_rad(28.0 - 56.0 * clampf(absf(v), 0.0, 1.0))
		_lamps[i].material_override = _lit if v != 0.0 else _dark
	var air := systems.main_air if systems != null else 8.6
	var brake := systems.brake_pressure if systems != null else maxf(-sim.notch / 4.0, 0.0) * CabSystems.BRAKE_FULL
	_needles[0].rotation.y = deg_to_rad(135.0 - 270.0 * air / 10.0)
	_needles[1].rotation.y = deg_to_rad(135.0 - 270.0 * brake / 5.0)
	_show_screens(sim, route, air, brake)


func _show_screens(sim: TrainSim, route: RouteData, air: float, brake: float) -> void:
	var on := systems == null or systems.state(CabSystems.Switch.BATTERY) > 0.0
	var limit := "LIMIT\n%d\nkm/h" % roundi(route.speed_limit_at(sim.position_m) * 3.6)
	var colour := WHITE
	if events != null and events.signal_red():
		limit = "SIGNAL RED\n%d m" % maxi(roundi(events.distance_to_signal()), 0)
		colour = RED
	var effort := "EMERGENCY" if sim.notch == -5 else "POWER %d" % sim.notch if sim.notch > 0 \
			else "BRAKE %d" % -sim.notch if sim.notch < 0 else "COAST"
	if sim.slipping:
		effort = "WHEEL SLIP"
		colour = AMBER if colour == WHITE else colour
	var drive := "%d km/h\n%s\nair %.1f  brake %.1f" % [roundi(sim.speed * 3.6), effort, air, brake]
	var next := ""
	if sim.next_station < route.stations.size():
		var far := sim.distance_to_stop()
		var far_text := "%.1f km" % (far / 1000.0) if far >= 1000.0 else "%d m" % roundi(far)
		next = "NEXT\n%s\n%s" % [route.stations[sim.next_station].name_en, far_text]
	var texts: Array[String] = [limit, drive, next]
	for i in 3:
		screens[i].text = texts[i] if on else ""
	screens[0].modulate = colour
	var texture := platform_camera.texture() if platform_camera != null else null
	_picture.visible = on and texture != null
	if _picture.visible:
		(_picture.material_override as StandardMaterial3D).albedo_texture = texture
		screens[0].text = ""


func _process(delta: float) -> void:
	if systems == null:
		if not _lights_on:
			_set_lights(true)
		return
	_set_lights(systems.state(CabSystems.Switch.HEADLIGHTS) > 0.0)
	_wipe(delta)


func _set_lights(on: bool) -> void:
	var shell := get_parent() as Node3D
	var beam := shell.get_node_or_null("Beam") as Node3D
	if not on and beam != null:
		beam.visible = false
	if on == _lights_on:
		return
	_lights_on = on
	(shell.get_parent().get_node("Headlight") as Light3D).visible = on
	var lamps := shell.get_node("Lamps") as MeshInstance3D
	for s in lamps.mesh.get_surface_count():
		if (lamps.mesh as ArrayMesh).surface_get_name(s) == "lamp_inner":
			lamps.set_surface_override_material(s, _view.lamp_material(on))


## The rain effect sweeps the blades whenever the glass is wet. Here the switch
## decides, and the blades also move on a dry glass.
func _wipe(delta: float) -> void:
	var speed := systems.state(CabSystems.Switch.WIPERS)
	var shell := get_parent() as Node3D
	if _glass == null:
		for node in shell.get_parent().find_children("*", "MeshInstance3D", true, false):
			var m := (node as MeshInstance3D).material_override as ShaderMaterial
			if m != null and m.get_shader_parameter("wiper_arm") != null:
				_glass = m
				_glass_node = node
	if _glass != null:
		_glass.set_shader_parameter("wipers", 3 if speed > 0.0 else 0)
	var period := 3.2 if speed < 1.5 else 1.7
	var u := 0.0
	if speed > 0.0 and is_instance_valid(_glass_node) and _glass_node.visible:
		# In rain the blades keep in step with what they wipe off the glass.
		_glass.set_shader_parameter("wiper_period", period)
		var clock: Variant = _glass.get_shader_parameter("clock")
		_sweep = fposmod(float(clock) if clock != null else 0.0, period) / period
	elif speed > 0.0 or _sweep > 0.0:
		# A sweep in hand is finished, so the blades come to rest at the bottom.
		var next := _sweep + delta / period
		_sweep = fposmod(next, 1.0) if speed > 0.0 else (0.0 if next >= 1.0 else next)
	u = 0.5 - 0.5 * cos(TAU * _sweep)
	for i in TrainMesh.WIPERS.size():
		var blade := shell.get_node("Wiper%d" % (i + 1)) as Node3D
		var arc: Vector2 = RainEffects.WIPER_ARCS[i]
		blade.rotation.z = (arc.y - arc.x) * u


# --- Building ---

func _move(node: Node, to: Node) -> void:
	node.get_parent().remove_child(node)
	to.add_child(node)


static func _desk(x: float, v: float) -> Vector3:
	return Vector3(x, lerpf(1.785, 1.70, v) + 0.006, lerpf(-9.31, -8.99, v))


func _flat(colour: Color, unshaded: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.roughness = 0.5
	return m


func _mesh(mesh: Mesh, material: Material, parent: Node3D) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC
	node.visibility_range_end = SEEN_TO
	parent.add_child(node)
	return node


func _quad(size: Vector2, material: Material) -> MeshInstance3D:
	var mesh := QuadMesh.new()
	mesh.size = size
	return _mesh(_solid(mesh), material, self)


## As an ArrayMesh, like the rest of the train.
static func _solid(shape: PrimitiveMesh) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, shape.get_mesh_arrays())
	return mesh


static func _cylinder(top: float, bottom: float, height: float) -> ArrayMesh:
	var shape := CylinderMesh.new()
	shape.top_radius = top
	shape.bottom_radius = bottom
	shape.height = height
	shape.radial_segments = 16
	shape.rings = 1
	return _solid(shape)


func _label(at: Vector3, pixel: float, font_size: int, colour: Color) -> Label3D:
	var label := Label3D.new()
	label.position = at
	label.pixel_size = pixel
	label.font_size = font_size
	label.outline_size = 0
	label.modulate = colour
	label.visibility_range_end = SEEN_TO
	add_child(label)
	return label
