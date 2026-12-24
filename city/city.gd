class_name City
extends Node3D
## Dhaka around the line: ground, roads, buildings, trees and landmarks.
##
## All shapes come from data/city.bin, made by tools/city/make_city.py from OpenStreetMap
## outlines (© OpenStreetMap contributors, ODbL). This script turns the data into one mesh
## and a set of repeated parts for every CHUNK metres of line, on each side.

const DATA := "res://data/city.bin"
const ALBEDO := "res://data/city_albedo.webp"
const NORMAL := "res://data/city_normal.webp"
const ORM := "res://data/city_orm.webp"
const CUTOUT := "res://data/city_cutout.webp"
const SIGNS := "res://data/city_signs.webp"

## Chunks further along the line than this are not drawn. The fog is closed by then.
const VIEW_M := 1050.0
## How far away each kind of thing stays visible.
const SIGN_RANGE := 520.0
const WIRE_RANGE := 300.0
const WALL_PART_RANGE := 420.0
const TREE_NEAR := 230.0
const RANGES := {
	"tank": 700.0, "tank_stand": 700.0, "stairhead": 900.0, "mast": 1100.0, "floodlight": 0.0, "pole": 550.0,
	"transformer": 550.0, "washing": 380.0, "pot": 260.0, "dish": 280.0, "column": 500.0, "shrub": 260.0, "kash": 420.0, "reeds": 330.0,
}
## Hidden on the lower graphics levels.
const EXTRAS: Array[String] = ["pot", "dish", "kash", "reeds", "shrub"]
## The outside camera is this far from the middle of the line when the cutaway is complete.
const CUT_FROM_M := 5.0
const CUT_FULL_M := 9.0
const LINE_MIDDLE := 2.2
const FOCUS_BACK := 14.0

var credit := ""
## Numbers and landmark distances from the generator.
var info := {}

var _route: RouteData
var _chunks: Array[Dictionary] = []
var _materials: Array[ShaderMaterial] = []
var _index := PackedInt32Array()
var _wall_parts: Array[GeometryInstance3D] = []
var _near_trees: Array[GeometryInstance3D] = []
var _far_trees: Array[GeometryInstance3D] = []


func build(route: RouteData) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_chunks.clear()
	_materials.clear()
	_wall_parts.clear()
	_near_trees.clear()
	_far_trees.clear()
	_route = route
	var data := FileAccess.get_file_as_bytes(DATA)
	if data.size() < 8 or data.slice(0, 4).get_string_from_ascii() != "MCC1":
		push_error("Cannot read " + DATA)
		return
	var head := data.decode_u32(4)
	info = JSON.parse_string(data.slice(8, 8 + head).get_string_from_utf8())
	credit = info.credit
	var blocks := 8 + head

	var solid := _material("res://city/city_solid.gdshader")
	var parts := _material("res://city/city_kit.gdshader")
	var leaves := _material("res://city/city_leaves.gdshader")
	leaves.set_shader_parameter("cutout_maps", load(CUTOUT))
	var signs := _material("res://city/city_signs.gdshader")
	signs.set_shader_parameter("signs", load(SIGNS))

	var kit := CityKit.new(parts, leaves)
	var models: Array[Mesh] = []
	var simple := {}
	for kind: String in info.kinds:
		models.append(kit.build(kind))
		if kind.begins_with("tree_"):
			simple[kind] = kit.build(kind, true)
	for item: Dictionary in info.chunks:
		_add_chunk(item, data, blocks, solid, signs, models, simple)
	set_quality(GraphicsQuality.level())
	update_from(0.0)


## Fits the city to a GraphicsQuality level. LOW shows windows as pictures on flat walls
## and simple trees; MEDIUM has real windows close to the train only.
func set_quality(level: int) -> void:
	var wall_range: float = [0.0, 170.0, 300.0, WALL_PART_RANGE][level]
	for view in _wall_parts:
		view.visible = wall_range > 0.0
		view.visibility_range_end = wall_range
	var tree_range: float = [0.0, 90.0, 160.0, TREE_NEAR][level]
	for view in _near_trees:
		view.visible = tree_range > 0.0
		view.visibility_range_end = tree_range
	for view in _far_trees:
		view.visibility_range_begin = tree_range


## Shows the stretch around chainage m, and opens a gap for the outside camera.
func update_from(m: float) -> void:
	for chunk in _chunks:
		chunk.node.visible = absf(chunk.middle_m - m) < VIEW_M
	if _route == null or not is_inside_tree():
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var rail := _route.transform_at(m - FOCUS_BACK)
	var eye := camera.global_position
	# Follow the line to the point beside the camera.
	var beside := m - FOCUS_BACK
	for i in 3:
		var here := _route.transform_at(beside)
		beside += (eye - here.origin).dot(-here.basis.z)
	var near := _route.transform_at(beside)
	var side := absf((eye - near.origin).dot(near.basis.x) - LINE_MIDDLE)
	var amount := smoothstep(CUT_FROM_M, CUT_FULL_M, side)
	for material in _materials:
		material.set_shader_parameter("cut_on", amount)
		material.set_shader_parameter("cut_from", eye)
		material.set_shader_parameter("cut_to", rail.origin)


func _material(path: String) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = load(path)
	if not path.ends_with("leaves.gdshader") and not path.ends_with("signs.gdshader"):
		material.set_shader_parameter("albedo_maps", load(ALBEDO))
		material.set_shader_parameter("orm_maps", load(ORM))
		if RenderingServer.get_current_rendering_method() != "gl_compatibility":
			material.set_shader_parameter("normal_maps", load(NORMAL))
	_materials.append(material)
	return material


func _add_chunk(item: Dictionary, data: PackedByteArray, blocks: int, solid: Material, signs: Material,
		models: Array[Mesh], simple: Dictionary) -> void:
	var node := Node3D.new()
	node.name = "Chunk%d%s" % [roundi(item.from_m), "L" if item.side < 0 else "R"]
	node.position = Vector3(item.origin[0], 0, item.origin[1])
	add_child(node)
	var skirt := false
	for title: String in item.surfaces:
		var surface: Dictionary = item.surfaces[title]
		var view := MeshInstance3D.new()
		view.name = title.capitalize()
		view.mesh = _mesh(_block(data, blocks, surface.block), int(surface.quads), signs if title == "signs" else solid)
		match title:
			"signs":
				view.visibility_range_end = SIGN_RANGE
				view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			"wires":
				view.visibility_range_end = WIRE_RANGE
				view.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
				view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				view.add_to_group("ultra_only")
			"ground", "skirt":
				view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if title == "skirt":
			skirt = true
			view.position = node.position
			add_child(view)
		else:
			node.add_child(view)
	for part: Dictionary in item.parts:
		var kind: String = info.kinds[part.kind]
		var many := MultiMesh.new()
		many.transform_format = MultiMesh.TRANSFORM_3D
		many.use_colors = true
		many.use_custom_data = true
		many.mesh = models[part.kind]
		many.instance_count = int(part.count)
		many.buffer = _block(data, blocks, part.block).to_float32_array()
		var view := _add_parts(node, kind, many)
		if simple.has(kind):
			_near_trees.append(view)
			view.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
			var far := many.duplicate() as MultiMesh
			far.mesh = simple[kind]
			var distant := _add_parts(node, kind + "_far", far)
			_far_trees.append(distant)
			distant.visibility_range_end = 0.0
			distant.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
			distant.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_chunks.append({"node": node, "middle_m": item.from_m + info.chunk_m / 2.0, "from_m": item.from_m, "side": item.side,
			"skirt": skirt})


func _add_parts(node: Node3D, kind: String, many: MultiMesh) -> MultiMeshInstance3D:
	var view := MultiMeshInstance3D.new()
	view.name = kind.to_pascal_case()
	view.multimesh = many
	view.set_instance_shader_parameter("chunk_origin", Vector2(node.position.x, node.position.z))
	if RANGES.has(kind):
		view.visibility_range_end = RANGES[kind]
	elif not kind.begins_with("tree_"):
		_wall_parts.append(view)
	if kind in EXTRAS:
		view.add_to_group("ultra_only")
		view.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(view)
	return view


func _block(data: PackedByteArray, blocks: int, place: Array) -> PackedByteArray:
	var from := blocks + int(place[0])
	return data.slice(from, from + int(place[1])).decompress(int(place[2]), FileAccess.COMPRESSION_DEFLATE)


func _mesh(raw: PackedByteArray, quads: int, material: Material) -> ArrayMesh:
	var n := quads * 4
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = raw.slice(0, n * 12).to_vector3_array()
	arrays[Mesh.ARRAY_NORMAL] = raw.slice(n * 12, n * 24).to_vector3_array()
	arrays[Mesh.ARRAY_TEX_UV] = raw.slice(n * 24, n * 32).to_vector2_array()
	arrays[Mesh.ARRAY_CUSTOM0] = raw.slice(n * 32, n * 40)
	arrays[Mesh.ARRAY_CUSTOM1] = raw.slice(n * 40, n * 44)
	arrays[Mesh.ARRAY_INDEX] = _quad_index(quads)
	var format := (Mesh.ARRAY_CUSTOM_RGBA_HALF << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) \
			| (Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, format)
	mesh.surface_set_material(0, material)
	return mesh


## Two triangles for every four corners. The same list serves every mesh.
func _quad_index(quads: int) -> PackedInt32Array:
	var have := _index.size() / 6
	if have < quads:
		_index.resize(quads * 6)
		for i in range(have, quads):
			var k := i * 4
			var at := i * 6
			_index[at] = k
			_index[at + 1] = k + 1
			_index[at + 2] = k + 2
			_index[at + 3] = k
			_index[at + 4] = k + 2
			_index[at + 5] = k + 3
	return _index.slice(0, quads * 6)
