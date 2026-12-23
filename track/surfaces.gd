class_name TrackSurfaces
extends RefCounted
## The materials of the track and the stations, one for each kind of surface.

const FOLDER := "res://track/textures/"

## tile: metres covered by one texture. relief: parallax depth in metres.
const KINDS := {
	"concrete": {"tex": "concrete", "tile": 2.5, "relief": 0.012, "detail": 0.25, "dirt": 0.5},
	"brick": {"tex": "brick", "tile": 2.5, "relief": 0.010, "detail": 0.2, "dirt": 0.3},
	"granite": {"tex": "granite", "tile": 2.5, "outdoor": 0.0, "dirt": 0.12},
	"tactile": {"tex": "tactile", "tile": 0.6, "relief": 0.006, "outdoor": 0.0, "dirt": 0.2, "porous": 0.4},
	"roof": {"tex": "corrugated", "tile": 1.25, "relief": 0.0, "porous": 0.3, "bump": 1.0},
	"paint": {"tex": "paint", "tile": 1.6, "porous": 0.2, "dirt": 0.12},
	"stainless": {"tex": "stainless", "tile": 0.8, "metal": 0.6, "porous": 0.0, "dirt": 0.05, "outdoor": 0.3},
	"galvanised": {"tex": "galvanised", "tile": 0.7, "porous": 0.2, "dirt": 0.2},
	"rust": {"tex": "rust", "tile": 0.5, "dirt": 0.3},
	"rail": {"tex": "stainless", "tile": 0.6, "metal": 0.55, "porous": 0.0, "dirt": 0.05, "rough": 0.8},
	"ballast": {"tex": "ballast", "tile": 1.5, "relief": 0.055, "dirt": 0.3},
	"rubber": {"tex": "paint", "tile": 0.9, "rough": 1.7, "porous": 0.1, "dirt": 0.15},
}

static var _made := {}


static func clear() -> void:
	_made.clear()


## The material of that name. Materials are made once and shared.
static func of(name: String) -> Material:
	if not _made.has(name):
		_made[name] = _make(name)
	return _made[name]


static func _make(name: String) -> Material:
	match name:
		"sign":
			return _shader("sign", {"mask": _texture("signs")})
		"cable":
			return _shader("cable", {})
		"skylight":
			return _shader("skylight", {"macro": _texture("macro")})
		"poster":
			var poster := StandardMaterial3D.new()
			poster.albedo_texture = _texture("posters")
			poster.roughness = 0.25
			poster.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			return poster
		"glass":
			var glass := StandardMaterial3D.new()
			glass.vertex_color_use_as_albedo = true
			glass.albedo_color = Color(0.55, 0.68, 0.68, 0.30)
			glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			glass.roughness = 0.06
			glass.metallic_specular = 0.7
			glass.cull_mode = BaseMaterial3D.CULL_DISABLED
			return glass
		"gloss":
			var gloss := StandardMaterial3D.new()
			gloss.vertex_color_use_as_albedo = true
			gloss.vertex_color_is_srgb = true
			gloss.roughness = 0.12
			return gloss
		"light", "lamp":
			var light := StandardMaterial3D.new()
			light.vertex_color_use_as_albedo = true
			light.vertex_color_is_srgb = true
			# Signal lamps stay near 1, so that their colour is not bleached.
			light.albedo_color = Color(2.5, 2.5, 2.5) if name == "light" else Color(1.25, 1.25, 1.25)
			light.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			return light
	var kind: Dictionary = KINDS[name]
	return _shader("surface", {
		"tex_a": _texture(kind.tex + "_a"), "tex_n": _texture(kind.tex + "_n"), "tex_r": _texture(kind.tex + "_r"),
		"detail_n": _texture("concrete_n"), "macro": _texture("macro"),
		"tile": kind.tile, "relief": kind.get("relief", 0.0), "bump": kind.get("bump", 1.0),
		"detail_bump": kind.get("detail", 0.0), "macro_dirt": kind.get("dirt", 0.25),
		"rough_scale": kind.get("rough", 1.0), "metal_scale": kind.get("metal", 1.0), "porous": kind.get("porous", 1.0),
		"outdoor": kind.get("outdoor", 1.0),
	})


static func _shader(file: String, values: Dictionary) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = load("res://track/shaders/%s.gdshader" % file)
	for key: String in values:
		material.set_shader_parameter(key, values[key])
	return material


static func _texture(file: String) -> Texture2D:
	return load(FOLDER + file + ".webp")
