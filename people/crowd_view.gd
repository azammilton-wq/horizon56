class_name CrowdView
extends Node3D
## Draws people with one MultiMesh for every model, pose and size.
##
## A person who does not move is written once. Every frame only the frames (six cars,
## four platforms) and those who walk are sent to the graphics card.

const FRAMES := 10
const SIZES: PackedStringArray = ["near", "mid", "far"]
## Metres up to which the near, the middle and the far model are drawn, by graphics level.
const REACH: Array[Vector3] = [Vector3(0, 5, 90), Vector3(0, 9, 140), Vector3(4.5, 16, 200), Vector3(7, 26, 260)]
const MODEL := "res://people/model/%s_%s.res"
const TEXTURE := "res://people/textures/%s_%s_%s.webp"
## Everybody who is drawn is in this box round the camera. It follows in steps.
const BOX := AABB(Vector3(-330, -60, -330), Vector3(660, 120, 660))
const BOX_STEP := 40.0
const HEAD_HEIGHT := 0.897

var level := -1
var drawn := 0

var _clips: Dictionary = CrowdMoves.TABLE
var _shader: Shader = preload("res://people/person.gdshader")
var _loaded := {}
var _box := BOX
var _lists: Array[MultiMesh] = []
var _nodes: Array[MultiMeshInstance3D] = []
var _members: Array[Array] = []
var _materials: Array[ShaderMaterial] = []
## Lists that cast shadows do it with copies of the far model, which has a quarter
## of the triangles and the same outline at the size of a shadow.
var _casters: Array[MultiMeshInstance3D] = []
var _rows := PackedVector4Array()
var _shades: MultiMesh
var _shade_node: MultiMeshInstance3D
var _shade_members: Array[Person] = []
var _shade_material: ShaderMaterial


func _init() -> void:
	name = "CrowdView"
	var count := CrowdCast.PEOPLE.size() * 2 * SIZES.size()
	_lists.resize(count)
	_nodes.resize(count)
	_casters.resize(count)
	for i in count:
		_members.append([])
	_rows.resize(FRAMES * 3)
	_add_shades()


## Clip numbers by name. Standing and sitting models have lists of their own.
func clip(clip_name: String, seated := false) -> int:
	return (_clips["sit" if seated else "stand"] as Dictionary).keys().find(clip_name)


func seconds(clip_name: String) -> float:
	return _clips.stand[clip_name][2]


## Metres walked in one round of the walking clip.
func stride(p: Person) -> float:
	return float(_clips.step) * p.height


func set_level(new_level: int) -> void:
	if new_level == level:
		return
	level = new_level
	_loaded.clear()
	# All at once now, so that nothing is read from storage during a trip.
	for i in _lists.size():
		if REACH[level][i % 3] > 0.0:
			for path in _paths(i):
				_loaded[path] = load(path)
	for i in _nodes.size():
		if _nodes[i] == null:
			continue
		if REACH[level][i % 3] > 0.0:
			_dress(i)
			continue
		# This level does without the closest models.
		for p: Person in _members[i].duplicate():
			_leave(p)
		_drop_caster(i)
		_nodes[i].queue_free()
		_nodes[i] = null
		_lists[i] = null
		_materials[i] = null


func set_frames(frames: Array[Transform3D]) -> void:
	for i in FRAMES:
		var t := frames[i]
		_rows[i * 3] = Vector4(t.basis.x.x, t.basis.y.x, t.basis.z.x, t.origin.x)
		_rows[i * 3 + 1] = Vector4(t.basis.x.y, t.basis.y.y, t.basis.z.y, t.origin.y)
		_rows[i * 3 + 2] = Vector4(t.basis.x.z, t.basis.y.z, t.basis.z.z, t.origin.z)
	for i in _materials.size():
		if _lists[i] != null and not _members[i].is_empty():
			_materials[i].set_shader_parameter(&"frames", _rows)
	_shade_material.set_shader_parameter(&"frames", _rows)


## Moves the box in which people are drawn to the camera.
func follow(eye: Vector3) -> void:
	if eye.distance_to(_box.get_center()) < BOX_STEP:
		return
	_box.position = eye + BOX.position
	for i in _nodes.size():
		if _nodes[i] != null:
			_nodes[i].custom_aabb = _box
		if _casters[i] != null:
			_casters[i].custom_aabb = _box
			_casters[i].multimesh.custom_aabb = _box
	_shade_node.custom_aabb = _box


## Puts a person in the list for his distance, or takes him out of all lists.
func show_at(p: Person, distance: float) -> void:
	var reach := REACH[level]
	var size := -1
	# A little slack, so that nobody flickers between two models.
	var now := p.list % 3 if p.list >= 0 else -1
	for i in 3:
		if distance < reach[i] * (1.12 if now == i else 1.0):
			size = i
			break
	if size < 0:
		hide_person(p)
		return
	var list := (p.who * 2 + (1 if p.seated else 0)) * 3 + size
	if list != p.list:
		_leave(p)
		_join(p, list)


func hide_person(p: Person) -> void:
	_leave(p)


## Sends place and movement of a person to the graphics card.
func write(p: Person) -> void:
	if p.list < 0:
		return
	var basis := Basis(Vector3.UP, p.yaw).scaled_local(Vector3(p.wide, 1.0, p.wide))
	_put(_lists[p.list], p, basis)
	if _casters[p.list] != null:
		_put(_casters[p.list].multimesh, p, basis)
	var ahead := Vector3(0, 0, -0.05) if not p.seated else Vector3(0, 0, -0.22)
	_shades.set_instance_transform(p.shade_slot, Transform3D(Basis(Vector3.UP, p.yaw).scaled_local(Vector3(0.62, 1.0, 0.56 if not p.seated else 0.80)),
			p.at + Basis(Vector3.UP, p.yaw) * ahead + Vector3(0, 0.014, 0)))
	_shades.set_instance_color(p.shade_slot, Color(1, 1, 1, p.frame + 0.5))


func _put(mesh: MultiMesh, p: Person, basis: Basis) -> void:
	mesh.set_instance_transform(p.slot, Transform3D(basis, p.at))
	mesh.set_instance_custom_data(p.slot, Color(p.clip + 16 * p.clip_before, p.phase, p.phase_before, p.mixed))
	mesh.set_instance_color(p.slot, Color(p.tint_a, p.tint_b, p.look, p.frame + p.seed))


func _join(p: Person, list: int) -> void:
	if _lists[list] == null:
		_make(list)
	var mesh := _lists[list]
	var members := _members[list]
	p.list = list
	p.slot = members.size()
	members.append(p)
	p.shade_slot = _shade_members.size()
	_shade_members.append(p)
	drawn += 1
	if members.size() > mesh.instance_count:
		mesh.instance_count = members.size() + 8  # forgets what it held
		if _casters[list] != null:
			_casters[list].multimesh.instance_count = mesh.instance_count
		for other: Person in members:
			write(other)
	else:
		write(p)
	mesh.visible_instance_count = members.size()
	if _casters[list] != null:
		_casters[list].multimesh.visible_instance_count = members.size()
		_casters[list].visible = true
	_shades.visible_instance_count = _shade_members.size()
	if members.size() == 1:
		_materials[list].set_shader_parameter(&"frames", _rows)
		_nodes[list].visible = true


func _leave(p: Person) -> void:
	if p.list < 0:
		return
	var members := _members[p.list]
	var mesh := _lists[p.list]
	var last: Person = members.pop_back()
	var last_shade: Person = _shade_members.pop_back()
	var slot := p.slot
	var shade := p.shade_slot
	if last_shade != p:
		_shade_members[shade] = last_shade
		last_shade.shade_slot = shade
	if last != p:
		members[slot] = last
		last.slot = slot
		write(last)
	if last_shade != p and last_shade != last:
		write(last_shade)
	mesh.visible_instance_count = members.size()
	if _casters[p.list] != null:
		_casters[p.list].multimesh.visible_instance_count = members.size()
		_casters[p.list].visible = not members.is_empty()
	_shades.visible_instance_count = _shade_members.size()
	if members.is_empty():
		_nodes[p.list].visible = false
	p.list = -1
	p.slot = -1
	drawn -= 1


func _make(list: int) -> void:
	var mesh := MultiMesh.new()
	mesh.transform_format = MultiMesh.TRANSFORM_3D
	mesh.use_colors = true
	mesh.use_custom_data = true
	mesh.instance_count = 8
	mesh.visible_instance_count = 0
	mesh.custom_aabb = _box
	_lists[list] = mesh
	var node := MultiMeshInstance3D.new()
	node.name = "People%d" % list
	node.multimesh = mesh
	node.custom_aabb = _box
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_nodes[list] = node
	if _materials.is_empty():
		_materials.resize(_lists.size())
	_dress(list)
	add_child(node)


## Model, movements, picture and relief of a list.
func _paths(list: int) -> PackedStringArray:
	@warning_ignore("integer_division")
	var tag: String = CrowdCast.PEOPLE[list / 6].name + ("_sit" if (list / 3) % 2 == 1 else "")
	var size := SIZES[list % 3]
	if not ResourceLoader.exists(MODEL % [tag, size]):
		return []
	var out: PackedStringArray = [MODEL % [tag, size], MODEL % [tag, "moves"], TEXTURE % [tag, size, "a"]]
	if size != "far":
		out.append(TEXTURE % [tag, size, "n"])
	return out


## Gives a list its model and pictures.
func _dress(list: int) -> void:
	@warning_ignore("integer_division")
	var who := list / 6
	var seated := (list / 3) % 2 == 1
	var size := SIZES[list % 3]
	var paths := _paths(list)
	_lists[list].mesh = _loaded[paths[0]]
	var m := ShaderMaterial.new()
	m.shader = _shader
	m.set_shader_parameter("albedo_map", _loaded[paths[2]])
	if size != "far":
		m.set_shader_parameter("normal_map", _loaded[paths[3]])
	m.set_shader_parameter("moves", _loaded[paths[1]])
	var table := PackedVector4Array()
	for info: Array in (_clips["sit" if seated else "stand"] as Dictionary).values():
		table.append(Vector4(info[0], info[1], info[2], 0))
	table.resize(12)
	m.set_shader_parameter("clips", table)
	m.set_shader_parameter("cloth", CrowdCast.CLOTH)
	m.set_shader_parameter("head_at", _head_at(CrowdCast.PEOPLE[who].height, seated))
	m.set_shader_parameter("frames", _rows)
	m.set_shader_parameter("simple", size == "far")
	var shadows := level >= GraphicsQuality.Level.HIGH
	m.set_shader_parameter("sun_inside", 1.0 if level == GraphicsQuality.Level.ULTRA else 0.0)
	m.set_shader_parameter("sun_platform", 1.0 if shadows else 0.25)
	_materials[list] = m
	_nodes[list].material_override = m
	_nodes[list].cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_nodes[list].visible = not _members[list].is_empty()
	_drop_caster(list)
	if level == GraphicsQuality.Level.ULTRA and size == "mid" and not seated:
		_add_caster(list, _loaded[_paths(list + 1)[0]], m)


func _add_caster(list: int, far: Mesh, material: ShaderMaterial) -> void:
	var mesh := MultiMesh.new()
	mesh.transform_format = MultiMesh.TRANSFORM_3D
	mesh.use_colors = true
	mesh.use_custom_data = true
	mesh.mesh = far
	mesh.instance_count = _lists[list].instance_count
	mesh.visible_instance_count = _members[list].size()
	mesh.custom_aabb = _box
	var node := MultiMeshInstance3D.new()
	node.name = "Shadow%d" % list
	node.multimesh = mesh
	node.custom_aabb = _box
	node.material_override = material
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	node.visible = not _members[list].is_empty()
	_casters[list] = node
	add_child(node)
	for p: Person in _members[list]:
		write(p)


func _drop_caster(list: int) -> void:
	if _casters[list] != null:
		remove_child(_casters[list])
		_casters[list].queue_free()
		_casters[list] = null


func _head_at(height: float, seated: bool) -> Vector3:
	if not seated:
		return Vector3(0, HEAD_HEIGHT * height, 0.012)
	return Vector3(0, HEAD_HEIGHT * height - (0.520 * height - 0.503), 0.03)


func _add_shades() -> void:
	var quad := PlaneMesh.new()
	quad.size = Vector2(1, 1)
	_shades = MultiMesh.new()
	_shades.transform_format = MultiMesh.TRANSFORM_3D
	_shades.use_colors = true
	_shades.mesh = quad
	_shades.instance_count = 320
	_shades.visible_instance_count = 0
	_shades.custom_aabb = _box
	_shade_material = ShaderMaterial.new()
	_shade_material.shader = preload("res://people/foot_shadow.gdshader")
	var node := MultiMeshInstance3D.new()
	node.name = "FootShade"
	_shade_node = node
	node.multimesh = _shades
	node.custom_aabb = _box
	node.material_override = _shade_material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(node)
