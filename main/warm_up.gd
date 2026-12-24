class_name WarmUp
extends RefCounted
## Draws every material of the scene once, a few at a time, behind the loading
## screen. The graphics driver translates a shader the first time something is
## drawn with it, which takes from a few milliseconds to a second. Doing it here
## keeps the drive free of those pauses, and one group per frame lets the loading
## screen move.

## How often a group was really drawn, for the tests.
var steps := 0

var _tree: SceneTree
var _layers: Dictionary[GeometryInstance3D, int] = {}


func _init(tree: SceneTree) -> void:
	_tree = tree


## Calls `look` with each view, 0 to views - 1, and draws what that view shows.
## `progress` gets the share done, 0 to 1.
func run(root: Node, views: Array[int], look: Callable, progress: Callable) -> void:
	steps = 0
	look.call(views[0])
	var groups := _groups(root)
	# The first view goes group by group. Nearly every shader is met there, so
	# the others are drawn in one go.
	var total := groups.size() + views.size() - 1
	for geometry: GeometryInstance3D in _layers:
		geometry.layers = 0
	for group: Array in groups:
		_show(group, true)
		await _drawn(progress, total)
		_show(group, false)
	for geometry: GeometryInstance3D in _layers:
		if is_instance_valid(geometry):
			geometry.layers = _layers[geometry]
	_layers.clear()
	for i in range(1, views.size()):
		look.call(views[i])
		await _drawn(progress, total)


func _drawn(progress: Callable, total: int) -> void:
	await _tree.process_frame
	steps += 1
	progress.call(steps / float(total))


func _show(group: Array, on: bool) -> void:
	for geometry: GeometryInstance3D in group:
		if is_instance_valid(geometry):
			geometry.layers = _layers[geometry] if on else 0


## Everything that can be drawn, in groups that use the same kinds of material.
func _groups(root: Node) -> Array:
	var found := {}
	for geometry: GeometryInstance3D in root.find_children("*", "GeometryInstance3D", true, false):
		if not geometry.is_visible_in_tree():
			continue
		_layers[geometry] = geometry.layers
		var key := _kind_of(geometry)
		if not found.has(key):
			found[key] = []
		found[key].append(geometry)
	return found.values()


func _kind_of(geometry: GeometryInstance3D) -> String:
	var mesh: Mesh = null
	if geometry is MeshInstance3D:
		mesh = geometry.mesh
	elif geometry is MultiMeshInstance3D and geometry.multimesh != null:
		mesh = geometry.multimesh.mesh
	if mesh == null:
		return geometry.get_class()
	var kinds := {}
	for i in mesh.get_surface_count():
		var material: Material = geometry.material_override
		if material == null and geometry is MeshInstance3D:
			material = geometry.get_surface_override_material(i)
		if material == null:
			material = mesh.surface_get_material(i)
		kinds[_shader_of(material)] = true
	var names := kinds.keys()
	names.sort()
	return "%s %s" % [geometry.get_class(), ", ".join(names)]


## Materials with the same answer share a shader, near enough.
func _shader_of(material: Material) -> String:
	if material is ShaderMaterial:
		return str(material.shader.get_rid().get_id()) if material.shader != null else "none"
	var m := material as BaseMaterial3D
	if m == null:
		return "none"
	return "standard %d %d %d %d %d %d %d %d" % [m.transparency, m.shading_mode, m.cull_mode, m.billboard_mode,
			int(m.normal_enabled) + 2 * int(m.emission_enabled) + 4 * int(m.clearcoat_enabled) + 8 * int(m.vertex_color_use_as_albedo),
			int(m.albedo_texture != null) + 2 * int(m.roughness_texture != null) + 4 * int(m.emission_texture != null), m.texture_filter, m.blend_mode]
