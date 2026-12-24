class_name TrainMaterials
extends RefCounted
## One material for every surface name used by the model builder.

const TEXTURES := "res://train/textures/"
const INTERIOR := preload("res://train/interior.gdshader")
const GLASS := preload("res://train/glass.gdshader")

var table: Dictionary[String, Material] = {}


func _init(livery: TrainLivery) -> void:
	# Brushed stainless steel. Without sky reflections a true metal turns black, so the
	# Compatibility renderer gets a paler, less metallic version.
	var full := GraphicsQuality.is_forward_plus()
	var metal := 0.72 if full else 0.25
	_solid("steel", Color(0.80, 0.81, 0.82), "steel", metal, 0.9, 1.0).normal_scale = 0.45
	_solid("steel_door", Color(0.66, 0.67, 0.68), "steel", metal, 0.8, 1.0).normal_scale = 0.5
	_solid("steel_dark", Color(0.46, 0.47, 0.49), "steel", metal, 0.9, 1.0)
	_solid("chrome", Color(0.82, 0.83, 0.84), "", metal, 0.25)
	_solid("tread", Color(0.72, 0.71, 0.70), "steel", metal, 0.7, 1.0)
	_solid("wheel", Color(0.30, 0.28, 0.27), "coat", 0.3, 0.9, 3.0)

	_paint("stripe", livery.stripe)
	_paint("door_strip", livery.door_strip)
	_paint("skirt", livery.skirt)
	var front := _paint("livery", livery.front if livery.sheet == null else Color.WHITE)
	front.albedo_texture = livery.sheet
	# The sheet is laid out once over the front, so the fine grain needs its own scale.
	front.uv1_scale = Vector3.ONE
	front.normal_enabled = false
	var decal := _paint("decal", Color.WHITE if livery.sheet != null else Color(1, 1, 1, 0))
	decal.albedo_texture = livery.sheet
	decal.normal_enabled = false
	decal.uv1_scale = Vector3.ONE
	decal.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	_solid("roof", Color(0.63, 0.645, 0.655), "coat", 0.0, 1.0, 2.0)
	_solid("coat_light", Color(0.60, 0.61, 0.62), "coat", 0.0, 1.0, 3.0)
	_solid("coat_mid", Color(0.38, 0.39, 0.40), "coat", 0.0, 1.0, 3.0)
	_solid("coat_dark", Color(0.17, 0.175, 0.18), "coat", 0.0, 1.0, 3.0)
	_solid("rubber", Color(0.035, 0.036, 0.038), "coat", 0.0, 0.9, 4.0)
	_solid("carbon", Color(0.06, 0.06, 0.065), "coat", 0.0, 0.8, 4.0)
	_solid("insulator", Color(0.42, 0.13, 0.08), "", 0.0, 0.3)

	_inside("wall", Color(0.86, 0.835, 0.775), "plastic", 3.0, 0.4, 0.35)
	_inside("ceiling", Color(0.92, 0.925, 0.91), "plastic", 3.0, 0.4, 0.25)
	_inside("panel", Color(0.89, 0.90, 0.885), "plastic", 3.0, 0.3, 0.5)
	_inside("fitting", Color(0.88, 0.885, 0.87), "plastic", 4.0, 0.3, 0.45)
	_inside("seat", Color(0.42, 0.80, 0.12), "plastic", 3.0, 0.35, 0.72)
	_inside("frame_in", Color(0.52, 0.53, 0.55), "coat", 4.0, 0.3, 0.35)
	_inside("rubber_in", Color(0.035, 0.036, 0.04), "coat", 4.0, 0.4, 0.3)
	_inside("strap", Color(0.42, 0.43, 0.42), "fabric", 6.0, 0.8, 0.1)
	_inside("fabric", Color(0.055, 0.06, 0.065), "fabric", 5.0, 1.0, 0.1)
	_inside("dark", Color(0.03, 0.04, 0.045), "", 1.0, 0.0, 0.8)
	_inside("button", Color.WHITE, "", 1.0, 0.0, 0.7)
	_inside("steel_in", Color(0.50, 0.505, 0.51), "steel", 1.0, 0.12, 0.35, 0.6)
	_inside("chrome_in", Color(0.86, 0.87, 0.88), "", 1.0, 0.0, 0.9, 1.0)
	var vinyl := _inside("floor", Color.WHITE, "floor", 1.2, 0.5, 0.55)
	vinyl.set_shader_parameter("color_map", _texture("floor_albedo"))
	var sign := _inside("sign", Color.WHITE, "", 1.0, 0.0, 0.5)
	sign.set_shader_parameter("color_map", _texture("signs"))
	# The cab has one small lamp and daylight, not the bright rows of the saloon.
	for name: String in ["cab_wall", "desk"]:
		_inside(name, Color(0.80, 0.80, 0.78) if name == "cab_wall" else Color(0.062, 0.064, 0.072), "coat", 4.0, 0.5, 0.25)
		(table[name] as ShaderMaterial).set_shader_parameter("lamps", 0.75)
		(table[name] as ShaderMaterial).set_shader_parameter("daylight", 0.45)
		(table[name] as ShaderMaterial).set_shader_parameter("night_lamps", 0.22)

	_glow("light", Color(1.0, 0.985, 0.95), 1.7)
	_glow("lamp_off", Color(0.16, 0.05, 0.02), 0.2)
	_glow("lamp_white", Color(1.0, 0.97, 0.90), 16.0)
	_glow("lamp_red", Color(1.0, 0.03, 0.02), 6.0)
	_glow("lamp_ring", Color(0.05, 0.05, 0.055), 0.2)
	_glow("lamp_dim", Color(0.55, 0.56, 0.56), 0.35)
	_glow("led", Color.WHITE, 2.2).emission_texture = _texture("signs")
	_glow("led_in", Color.WHITE, 0.9).emission_texture = _texture("signs")

	for name: String in ["glass", "glass_front"]:
		var glass := ShaderMaterial.new()
		glass.shader = GLASS
		glass.set_shader_parameter("density", 0.62 if name == "glass" else 0.42)
		table[name] = glass


## Gives every surface of a mesh its material, by the name of the surface.
func dress(mesh: Mesh, swap: Dictionary[String, String] = {}) -> void:
	for i in mesh.get_surface_count():
		var name := (mesh as ArrayMesh).surface_get_name(i)
		mesh.surface_set_material(i, table[swap.get(name, name)])


func _texture(name: String) -> Texture2D:
	return load(TEXTURES + name + ".png")


func _solid(name: String, color: Color, grain: String, metallic: float, roughness: float, tiles := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.vertex_color_use_as_albedo = true
	m.metallic = metallic
	m.roughness = roughness
	m.uv1_scale = Vector3(tiles, tiles, tiles)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if grain != "":
		m.normal_enabled = true
		m.normal_texture = _texture(grain + "_normal")
		if ResourceLoader.exists(TEXTURES + grain + "_orm.png"):
			m.roughness_texture = _texture(grain + "_orm")
			m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	table[name] = m
	return m


## Gloss paint: a coloured base under clear lacquer.
func _paint(name: String, color: Color) -> StandardMaterial3D:
	var m := _solid(name, color, "plastic", 0.0, 0.42, 1.5)
	m.normal_scale = 0.35
	m.clearcoat_enabled = GraphicsQuality.is_forward_plus()
	m.clearcoat = 0.6
	m.clearcoat_roughness = 0.12
	return m


func _inside(name: String, color: Color, grain: String, tiles: float, bumps: float, gloss: float, metal := 0.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = INTERIOR
	m.set_shader_parameter("color", color)
	m.set_shader_parameter("tiles", tiles)
	m.set_shader_parameter("bumps", bumps)
	m.set_shader_parameter("gloss", gloss)
	m.set_shader_parameter("metal", metal)
	m.set_shader_parameter("sun", 1.0 if GraphicsQuality.level() >= GraphicsQuality.Level.ULTRA else 0.0)
	if grain != "":
		m.set_shader_parameter("normal_map", _texture(grain + "_normal"))
	table[name] = m
	return m


func _glow(name: String, color: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color.BLACK
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	if name.begins_with("led"):  # these take their picture from the sheet of signs
		m.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	m.roughness = 0.2
	table[name] = m
	return m
