class_name CityKit
extends RefCounted
## Models of the parts that repeat all over the city: windows, balconies, shops, water
## tanks, poles and trees. Data in city.bin says where each copy stands.
##
## A wall part fills one bay of one storey: x from -HALF to HALF, y from 0 to STOREY, and
## the wall face at z = 0 with +Z to the street. City scales it to the real bay.

const STOREY := 3.2
const HALF := 1.6

## Map layers, in the order of tools/city/make_textures.py.
enum Map { PLASTER, WEATHERED, BRICK, CONCRETE, FLAT_A, FLAT_B, FLAT_C, FLAT_SHOP, FLAT_OFFICE, ROOF, ASPHALT,
	DIRT, GRASS, PAVER, TIN, SHUTTER, GOODS, PANES, TILES, METAL, WATER, GATE, BARK, SEATS }
## Pictures with holes.
enum Cut { LEAVES, FEATHER, FROND, GRILLE, ODDMENTS, TUFT }
## Where a colour comes from; see city_kit.gdshader.
enum Paint { OWN, COPY, WALL, PICTURE, CHANCE, LAMP }
enum Stuff { STIFF, LEAF, CLOTH }

const WHITE := Color(1, 1, 1)
const DARK := Color(0.42, 0.38, 0.35)
const CONCRETE := Color(0.80, 0.78, 0.74)
const GREY := Color(0.62, 0.62, 0.60)

const QUARTERS: Array[Rect2] = [Rect2(0, 0, 0.5, 0.5), Rect2(0.5, 0, 0.5, 0.5), Rect2(0, 0.5, 0.5, 0.5),
		Rect2(0.5, 0.5, 0.5, 0.5)]


## Collects faces for one surface.
class Faces:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var kinds := PackedByteArray()
	var paints := PackedByteArray()
	var indices := PackedInt32Array()

	func corner(at: Vector3, normal: Vector3, uv: Vector2, kind: Array, color: Color) -> void:
		points.append(at)
		normals.append(normal)
		uvs.append(uv)
		kinds.append_array([kind[0], kind[1], roundi(clampf(kind[2], 0.0, 1.0) * 255.0), roundi(clampf(kind[3], 0.0, 1.0) * 255.0)])
		paints.append_array([color.r8, color.g8, color.b8, 255])

	func add_quad_indices() -> void:
		var k := points.size() - 4
		indices.append_array([k, k + 1, k + 2, k, k + 2, k + 3])

	## `low` draws the same thing with fewer triangles, and is used from the distance
	## at which it is `error` metres or less from this one, under a pixel.
	func add_to(mesh: ArrayMesh, material: Material, low: Faces = null, error := 0.0) -> void:
		if points.is_empty():
			return
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = points
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_CUSTOM0] = kinds
		arrays[Mesh.ARRAY_CUSTOM1] = paints
		arrays[Mesh.ARRAY_INDEX] = indices
		var lods := {}
		if low != null and low.indices.size() * 10 < indices.size() * 9:
			arrays[Mesh.ARRAY_VERTEX] = points + low.points
			arrays[Mesh.ARRAY_NORMAL] = normals + low.normals
			arrays[Mesh.ARRAY_TEX_UV] = uvs + low.uvs
			arrays[Mesh.ARRAY_CUSTOM0] = kinds + low.kinds
			arrays[Mesh.ARRAY_CUSTOM1] = paints + low.paints
			var far := low.indices.duplicate()
			for i in far.size():
				far[i] += points.size()
			lods[error] = far
		var format := (Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) \
				| (Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], lods, format)
		mesh.surface_set_material(mesh.get_surface_count() - 1, material)


var _solid: Faces
var _cut: Faces
var _solid_material: Material
var _cut_material: Material
var _rng := RandomNumberGenerator.new()
## Share of the copies that show the faces being added now. 0 means all of them.
var _share := 0.0
## True while the low version of a part is made: round things get half the sides.
var _low := false
## The furthest the low version strays from the full one, in metres.
var _error := 0.0


func _init(solid_material: Material, cut_material: Material) -> void:
	_solid_material = solid_material
	_cut_material = cut_material


## The mesh of a part, or null for an unknown name. Trees also come in a `simple` version.
func build(kind: String, simple := false) -> ArrayMesh:
	if not has_method("_" + kind):
		push_error("No model for the city part " + kind)
		return null
	# Trees are left alone: their leaf cards are nearly all of them.
	var low: Faces = null
	_error = 0.0
	if not kind.begins_with("tree_"):
		_make(kind, simple, true)
		low = _solid
	_make(kind, simple, false)
	var mesh := ArrayMesh.new()
	_solid.add_to(mesh, _solid_material, low, _error)
	_cut.add_to(mesh, _cut_material)
	return mesh


func _make(kind: String, simple: bool, low: bool) -> void:
	_solid = Faces.new()
	_cut = Faces.new()
	_low = low
	_rng.seed = hash(kind)
	if kind.begins_with("tree_"):
		call("_" + kind, simple)
	else:
		call("_" + kind)


## Fewer sides for a round thing of radius r, noting how far that strays.
func _sides(sides: int, r: float) -> int:
	if not _low:
		return sides
	var fewer := mini(sides, maxi(3, ceili(sides * 0.5)))
	if fewer < sides:
		_error = maxf(_error, r * (1.0 - cos(PI / fewer)))
	return fewer


# --- Building blocks ---

## A flat face. Corners go clockwise as seen from the front, from the bottom left.
func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, map: int, paint: int, color := WHITE,
		uv := Rect2(0, 0, 1, 1), shade := 1.0) -> void:
	var normal := (c - a).cross(b - a).normalized()
	var kind := [map, paint, shade, _share]
	_solid.corner(a, normal, Vector2(uv.position.x, uv.end.y), kind, color)
	_solid.corner(b, normal, uv.position, kind, color)
	_solid.corner(c, normal, Vector2(uv.end.x, uv.position.y), kind, color)
	_solid.corner(d, normal, uv.end, kind, color)
	_solid.add_quad_indices()


## A face towards +Z.
func _front(x0: float, x1: float, y0: float, y1: float, z: float, map: int, paint: int, color := WHITE,
		uv := Rect2(0, 0, 1, 1), shade := 1.0) -> void:
	if x1 - x0 > 0.001 and y1 - y0 > 0.001:
		_quad(Vector3(x0, y0, z), Vector3(x0, y1, z), Vector3(x1, y1, z), Vector3(x1, y0, z), map, paint, color, uv, shade)


func _wall(x0: float, x1: float, y0: float, y1: float, z := 0.0, shade := 1.0) -> void:
	_front(x0, x1, y0, y1, z, Map.PLASTER, Paint.WALL, WHITE, Rect2(0, 0, 1, 1), shade)


## Box between two corners. `tile` is the size of one map in metres; 0 stretches it once.
func _box(low: Vector3, high: Vector3, map: int, paint: int, color := WHITE, tile := 0.0, shade := 1.0,
		back := true) -> void:
	var s := high - low
	var fx := Rect2(0, 0, 1, 1) if tile == 0.0 else Rect2(0, 0, s.x / tile, s.y / tile)
	var fz := Rect2(0, 0, 1, 1) if tile == 0.0 else Rect2(0, 0, s.z / tile, s.y / tile)
	var fy := Rect2(0, 0, 1, 1) if tile == 0.0 else Rect2(0, 0, s.x / tile, s.z / tile)
	_quad(Vector3(low.x, low.y, high.z), Vector3(low.x, high.y, high.z), high, Vector3(high.x, low.y, high.z),
			map, paint, color, fx, shade)
	if back:
		_quad(Vector3(high.x, low.y, low.z), Vector3(high.x, high.y, low.z), Vector3(low.x, high.y, low.z), low,
				map, paint, color, fx, shade)
	_quad(low, Vector3(low.x, high.y, low.z), Vector3(low.x, high.y, high.z), Vector3(low.x, low.y, high.z),
			map, paint, color, fz, shade)
	_quad(Vector3(high.x, low.y, high.z), Vector3(high.x, high.y, high.z), Vector3(high.x, high.y, low.z),
			Vector3(high.x, low.y, low.z), map, paint, color, fz, shade)
	_quad(Vector3(low.x, high.y, high.z), Vector3(low.x, high.y, low.z), Vector3(high.x, high.y, low.z), high,
			map, paint, color, fy, shade)
	_quad(low, Vector3(low.x, low.y, high.z), Vector3(high.x, low.y, high.z), Vector3(high.x, low.y, low.z),
			map, paint, color, fy, shade * 0.75)


## An upright or leaning tube between two points, smooth all round.
func _tube(from: Vector3, to: Vector3, r0: float, r1: float, sides: int, map: int, paint: int, color := WHITE,
		tile := Vector2(1, 1), shade := 1.0, capped := false) -> void:
	sides = _sides(sides, maxf(r0, r1))
	var way := (to - from).normalized()
	var u := way.cross(Vector3.FORWARD if absf(way.z) < 0.9 else Vector3.RIGHT).normalized()
	var v := way.cross(u)
	var kind := [map, paint, shade, _share]
	var first := _solid.points.size()
	for i in sides + 1:
		var t := TAU * i / sides
		var out := u * cos(t) + v * sin(t)
		_solid.corner(from + out * r0, out, Vector2(tile.x * i / sides, tile.y), kind, color)
		_solid.corner(to + out * r1, out, Vector2(tile.x * i / sides, 0), kind, color)
	for i in sides:
		var k := first + i * 2
		_solid.indices.append_array([k, k + 2, k + 1, k + 1, k + 2, k + 3])
	if capped:
		var centre := _solid.points.size()
		_solid.corner(to, way, Vector2(0.5, 0.5), kind, color)
		for i in sides + 1:
			var t := TAU * i / sides
			_solid.corner(to + (u * cos(t) + v * sin(t)) * r1, way, Vector2(0.5 + 0.5 * cos(t), 0.5 + 0.5 * sin(t)), kind, color)
		for i in sides:
			_solid.indices.append_array([centre, centre + i + 2, centre + i + 1])


## A picture with holes on a flat card, seen from both sides.
func _card(a: Vector3, b: Vector3, c: Vector3, d: Vector3, picture: int, stuff: int, color := WHITE,
		uv := Rect2(0, 0, 1, 1), shade := 1.0, sway := 0.0, normal := Vector3.ZERO, foot_still := false) -> void:
	var n := normal if normal != Vector3.ZERO else (c - a).cross(b - a).normalized()
	var top := [picture, stuff, shade, sway]
	var low := [picture, stuff, shade * (0.6 if foot_still else 1.0), 0.0 if foot_still else sway]
	_cut.corner(a, n, Vector2(uv.position.x, uv.end.y), low, color)
	_cut.corner(b, n, uv.position, top, color)
	_cut.corner(c, n, Vector2(uv.end.x, uv.position.y), top, color)
	_cut.corner(d, n, uv.end, low, color)
	_cut.add_quad_indices()


func _grille(x0: float, x1: float, y0: float, y1: float, z: float, pattern: int, color := DARK) -> void:
	_card(Vector3(x0, y0, z), Vector3(x0, y1, z), Vector3(x1, y1, z), Vector3(x1, y0, z), Cut.GRILLE, Stuff.STIFF,
			color, QUARTERS[pattern])


## A wall with a hole, the sides of the hole and a window at the back of it.
func _hole(x0: float, x1: float, y0: float, y1: float, depth: float, pane: Rect2, map := Map.PANES,
		paint := Paint.OWN, color := WHITE) -> void:
	_wall(-HALF, x0, 0.0, STOREY)
	_wall(x1, HALF, 0.0, STOREY)
	_wall(x0, x1, 0.0, y0)
	_wall(x0, x1, y1, STOREY)
	var z := -depth
	var side := Rect2(0, 0, 1, 1)
	_quad(Vector3(x0, y0, 0), Vector3(x0, y1, 0), Vector3(x0, y1, z), Vector3(x0, y0, z), Map.PLASTER, Paint.WALL, WHITE, side, 0.7)
	_quad(Vector3(x1, y0, z), Vector3(x1, y1, z), Vector3(x1, y1, 0), Vector3(x1, y0, 0), Map.PLASTER, Paint.WALL, WHITE, side, 0.7)
	_quad(Vector3(x0, y0, 0), Vector3(x0, y0, z), Vector3(x1, y0, z), Vector3(x1, y0, 0), Map.PLASTER, Paint.WALL, WHITE, side, 0.9)
	_quad(Vector3(x0, y1, z), Vector3(x0, y1, 0), Vector3(x1, y1, 0), Vector3(x1, y1, z), Map.PLASTER, Paint.WALL, WHITE, side, 0.5)
	_front(x0, x1, y0, y1, z, map, paint, color, pane, 0.8)


## Concrete sunshade over a window.
func _shade(x0: float, x1: float, y: float, out := 0.5) -> void:
	_box(Vector3(x0, y, 0.0), Vector3(x1, y + 0.08, out), Map.WEATHERED, Paint.COPY, WHITE, 6.0, 0.95, false)


func _ledge(y := STOREY - 0.14, out := 0.08) -> void:
	_box(Vector3(-HALF, y, 0.0), Vector3(HALF, y + 0.14, out), Map.WEATHERED, Paint.COPY, WHITE, 6.0, 0.9, false)


func _pipe(x: float, r := 0.055) -> void:
	_tube(Vector3(x, 0, r + 0.03), Vector3(x, STOREY, r + 0.03), r, r, 7, Map.PLASTER, Paint.OWN, GREY, Vector2(0.1, 0.6))
	_box(Vector3(x - r - 0.02, 1.5, 0.0), Vector3(x + r + 0.02, 1.58, r * 2.0 + 0.05), Map.PLASTER, Paint.OWN, GREY, 0.0, 1.0, false)


## The outdoor half of an air conditioner on two brackets, on some of the copies.
func _cooler(x: float, y: float, share := 0.45) -> void:
	_share = share
	var low := Vector3(x - 0.42, y, 0.12)
	var high := Vector3(x + 0.42, y + 0.56, 0.44)
	_box(low, high, Map.PLASTER, Paint.OWN, Color(0.90, 0.90, 0.86), 3.0)
	_tube(Vector3(x - 0.1, y + 0.28, 0.43), Vector3(x - 0.1, y + 0.28, 0.455), 0.24, 0.24, 14, Map.METAL, Paint.OWN,
			Color(0.16, 0.17, 0.18), Vector2(1, 0.1), 1.0, true)
	_tube(Vector3(x - 0.1, y + 0.28, 0.44), Vector3(x - 0.1, y + 0.28, 0.475), 0.07, 0.07, 8, Map.PLASTER, Paint.OWN,
			GREY, Vector2(0.1, 0.1), 1.0, true)
	for side: float in [-0.3, 0.3]:
		_box(Vector3(x + side - 0.02, y - 0.05, 0.0), Vector3(x + side + 0.02, y, 0.42), Map.METAL, Paint.OWN, DARK, 2.0)
	_tube(Vector3(x + 0.5, y + 0.2, 0.05), Vector3(x + 0.5, y + 0.95, 0.03), 0.025, 0.025, 5, Map.PLASTER, Paint.OWN,
			Color(0.85, 0.85, 0.8), Vector2(0.1, 0.3))
	_share = 0.0


# --- Wall parts ---

func _blank() -> void:
	_wall(-HALF, HALF, 0.0, STOREY)
	_ledge()


func _vent() -> void:
	_hole(-0.75, -0.15, 1.75, 2.25, 0.16, Rect2(0, 0.5, 0.25, 0.25))
	_grille(-0.75, -0.15, 1.75, 2.25, -0.03, 0)
	_shade(-0.9, 0.0, 2.32, 0.3)
	_pipe(0.7)
	_pipe(0.95, 0.04)
	_ledge()


func _window_a() -> void:
	_hole(-1.05, 1.05, 0.95, 2.35, 0.18, Rect2(0.0, 0.0, 0.5, 0.5))
	# A box grille standing out from the wall, with room for a flower pot.
	_grille(-1.1, 1.1, 0.9, 2.4, 0.26, 0)
	for x: float in [-1.1, 1.1]:
		_card(Vector3(x, 0.9, 0.0), Vector3(x, 2.4, 0.0), Vector3(x, 2.4, 0.26), Vector3(x, 0.9, 0.26), Cut.GRILLE,
				Stuff.STIFF, DARK, Rect2(0, 0, 0.09, 0.5))
	_shade(-1.3, 1.3, 2.5, 0.55)
	_box(Vector3(-1.1, 0.84, 0.0), Vector3(1.1, 0.9, 0.28), Map.CONCRETE, Paint.OWN, CONCRETE, 4.0, 1.0, false)
	_ledge()


func _window_ac() -> void:
	_window_a()
	_cooler(0.45, 0.14, 0.85)


func _window_b() -> void:
	_hole(-0.75, 0.75, 0.95, 2.3, 0.2, Rect2(0.0, 0.0, 0.333, 0.5))
	_grille(-0.75, 0.75, 0.95, 2.3, -0.05, 2)
	_shade(-0.95, 0.95, 2.4, 0.45)
	_box(Vector3(-0.85, 0.88, 0.0), Vector3(0.85, 0.95, 0.1), Map.CONCRETE, Paint.OWN, CONCRETE, 4.0, 1.0, false)
	_ledge()


func _window_c() -> void:
	_hole(-0.6, 0.6, 0.9, 2.3, 0.2, Rect2(0.0, 0.5, 0.5, 0.5))
	_grille(-0.6, 0.6, 0.9, 2.3, -0.08, 0)
	# Wooden shutters, folded back.
	for side: float in [-1.0, 1.0]:
		var hinge := Vector3(side * 0.6, 0.9, 0.02)
		var edge := hinge + Vector3(side * 0.52, 0, 0.24)
		var up := Vector3(0, 1.4, 0)
		var uv := Rect2(0.5, 0.0, 0.125, 0.5)
		if side < 0.0:
			_quad(edge, edge + up, hinge + up, hinge, Map.PANES, Paint.CHANCE, WHITE, uv)
			_quad(hinge, hinge + up, edge + up, edge, Map.PANES, Paint.CHANCE, WHITE, uv, 0.7)
		else:
			_quad(hinge, hinge + up, edge + up, edge, Map.PANES, Paint.CHANCE, WHITE, uv)
			_quad(edge, edge + up, hinge + up, hinge, Map.PANES, Paint.CHANCE, WHITE, uv, 0.7)
	_shade(-0.8, 0.8, 2.4, 0.4)
	_ledge()


func _band() -> void:
	_hole(-1.5, 1.5, 0.75, 2.55, 0.16, Rect2(0.0, 0.5, 0.5, 0.5))
	for x: float in [-1.5, -0.5, 0.5, 1.44]:
		_box(Vector3(x, 0.75, -0.16), Vector3(x + 0.06, 2.55, -0.06), Map.METAL, Paint.OWN, GREY, 2.0, 1.0, false)
	_box(Vector3(-1.5, 1.9, -0.16), Vector3(1.5, 1.95, -0.08), Map.METAL, Paint.OWN, GREY, 2.0, 1.0, false)
	_cooler(-0.8, 0.08)
	_ledge(2.75, 0.3)


func _office() -> void:
	_hole(-1.35, 1.35, 0.8, 2.6, 0.35, Rect2(0.5, 0.5, 0.5, 0.5))
	for x: float in [-HALF, HALF - 0.2]:
		_box(Vector3(x, 0.0, 0.0), Vector3(x + 0.2, STOREY, 0.45), Map.CONCRETE, Paint.COPY, WHITE, 4.0, 1.0, false)
	_box(Vector3(-1.4, 2.62, 0.0), Vector3(1.4, 2.74, 0.6), Map.CONCRETE, Paint.COPY, WHITE, 4.0, 0.95, false)
	_box(Vector3(-1.4, 0.66, 0.0), Vector3(1.4, 0.76, 0.3), Map.CONCRETE, Paint.COPY, WHITE, 4.0, 1.0, false)


## Slab, door and the parts every balcony has.
func _balcony_base() -> void:
	_hole(-0.75, 0.55, 0.12, 2.3, 0.14, Rect2(0.5, 0.0, 0.25, 0.5), Map.PANES, Paint.CHANCE)
	_box(Vector3(-1.5, 0.0, 0.0), Vector3(1.5, 0.14, 1.08), Map.CONCRETE, Paint.COPY, WHITE, 4.0, 0.9, false)
	_box(Vector3(-1.5, 3.02, 0.0), Vector3(1.5, 3.2, 1.08), Map.CONCRETE, Paint.COPY, WHITE, 4.0, 0.9, false)


func _parapet(high: float) -> void:
	_box(Vector3(-1.5, 0.14, 0.98), Vector3(1.5, high, 1.08), Map.WEATHERED, Paint.COPY, WHITE, 6.0)
	_box(Vector3(-1.5, 0.14, 0.0), Vector3(-1.4, high, 0.98), Map.WEATHERED, Paint.COPY, WHITE, 6.0)
	_box(Vector3(1.4, 0.14, 0.0), Vector3(1.5, high, 0.98), Map.WEATHERED, Paint.COPY, WHITE, 6.0)


func _balcony_cage(y0: float, pattern: int, color: Color) -> void:
	_grille(-1.46, 1.46, y0, 3.02, 1.03, pattern, color)
	for x: float in [-1.45, 1.45]:
		_card(Vector3(x, y0, 0.0), Vector3(x, 3.02, 0.0), Vector3(x, 3.02, 1.03), Vector3(x, y0, 1.03), Cut.GRILLE,
				Stuff.STIFF, color, Rect2(QUARTERS[pattern].position, Vector2(0.18, 0.5)))


func _clothes(z: float, x0 := -1.3, x1 := 1.3, y1 := 2.75, high := 1.5) -> void:
	_card(Vector3(x0, y1 - high, z), Vector3(x0, y1, z), Vector3(x1, y1, z), Vector3(x1, y1 - high, z), Cut.ODDMENTS,
			Stuff.CLOTH, WHITE, Rect2(0.01, 0.0, 0.47, 0.42), 1.0, 0.25)


func _balcony_a() -> void:
	_balcony_base()
	_parapet(0.85)
	_balcony_cage(0.85, 0, DARK)
	_clothes(0.72)


func _balcony_b() -> void:
	_balcony_base()
	_balcony_cage(0.14, 1, Color(0.75, 0.74, 0.70))
	_clothes(0.62, -0.2, 1.35, 2.7, 1.2)


func _balcony_c() -> void:
	_balcony_base()
	_parapet(0.55)
	_grille(-1.46, 1.46, 0.55, 1.1, 1.03, 3, DARK)
	_tube(Vector3(-1.48, 1.1, 1.03), Vector3(1.48, 1.1, 1.03), 0.03, 0.03, 6, Map.METAL, Paint.OWN, DARK, Vector2(0.1, 1))
	_clothes(0.85, -1.4, 0.3, 2.85, 1.3)
	for x: float in [0.6, 0.95, 1.2]:
		_leaf_ball(Vector3(x, 0.75, 0.8), 0.3, 4, Cut.LEAVES, 0.5)


func _shop_open() -> void:
	const DEEP := 1.35
	const HIGH := 2.95
	_wall(-HALF, -1.45, 0.0, STOREY)
	_wall(1.45, HALF, 0.0, STOREY)
	_wall(-1.45, 1.45, HIGH, STOREY)
	_front(-1.45, 1.45, 0.0, HIGH, -DEEP, Map.GOODS, Paint.PICTURE, WHITE, QUARTERS[0])
	for x: float in [-1.45, 1.45]:
		var a := Vector3(x, 0.0, 0.0 if x < 0.0 else -DEEP)
		var d := Vector3(x, 0.0, -DEEP if x < 0.0 else 0.0)
		_quad(a, a + Vector3(0, HIGH, 0), d + Vector3(0, HIGH, 0), d, Map.GOODS, Paint.PICTURE, Color.WHITE,
				Rect2(0.05, 0.05, 0.2, 0.42), 0.7)
	_quad(Vector3(-1.45, 0.12, 0), Vector3(-1.45, 0.12, -DEEP), Vector3(1.45, 0.12, -DEEP), Vector3(1.45, 0.12, 0),
			Map.TILES, Paint.OWN, WHITE, Rect2(0, 0, 1.2, 0.6), 0.8)
	_quad(Vector3(-1.45, HIGH, -DEEP), Vector3(-1.45, HIGH, 0), Vector3(1.45, HIGH, 0), Vector3(1.45, HIGH, -DEEP),
			Map.PLASTER, Paint.OWN, WHITE, Rect2(0, 0, 0.6, 0.3), 0.6)
	_box(Vector3(-1.45, 0.0, -0.1), Vector3(1.45, 0.12, 0.25), Map.CONCRETE, Paint.OWN, CONCRETE, 4.0, 1.0, false)
	# Rolled-up shutter box and a tin awning.
	_box(Vector3(-1.45, HIGH - 0.35, -0.3), Vector3(1.45, HIGH, -0.02), Map.METAL, Paint.OWN, GREY, 2.0)
	var y := 2.62
	_quad(Vector3(-1.5, y - 0.35, 1.0), Vector3(-1.5, y, 0.0), Vector3(1.5, y, 0.0), Vector3(1.5, y - 0.35, 1.0), Map.TIN,
			Paint.CHANCE, WHITE, Rect2(0, 0, 1, 0.35))
	_quad(Vector3(1.5, y - 0.36, 1.0), Vector3(1.5, y - 0.01, 0.0), Vector3(-1.5, y - 0.01, 0.0), Vector3(-1.5, y - 0.36, 1.0),
			Map.TIN, Paint.CHANCE, WHITE, Rect2(0, 0, 1, 0.35), 0.5)
	# Goods put out in front.
	_box(Vector3(-1.3, 0.0, 0.3), Vector3(-0.5, 0.7, 0.8), Map.GOODS, Paint.PICTURE, WHITE, 8.0)
	_box(Vector3(0.7, 0.0, 0.3), Vector3(1.25, 0.45, 0.75), Map.GOODS, Paint.PICTURE, WHITE, 8.0)


func _shop_shutter() -> void:
	_hole(-1.45, 1.45, 0.05, 2.9, 0.22, Rect2(0, 0, 1, 1), Map.SHUTTER, Paint.CHANCE)
	_box(Vector3(-1.5, 2.72, 0.0), Vector3(1.5, 2.95, 0.12), Map.METAL, Paint.OWN, GREY, 2.0, 1.0, false)
	_box(Vector3(-1.5, 0.0, 0.0), Vector3(1.5, 0.06, 0.3), Map.CONCRETE, Paint.OWN, CONCRETE, 4.0, 1.0, false)


func _gate() -> void:
	_hole(-1.35, 1.35, 0.03, 2.5, 0.25, Rect2(0, 0, 1, 1), Map.GATE, Paint.CHANCE)
	_box(Vector3(-1.5, 2.6, 0.0), Vector3(1.5, 2.72, 0.7), Map.CONCRETE, Paint.COPY, WHITE, 4.0, 1.0, false)


# --- On the roof ---

func _stairhead() -> void:
	var paint := Paint.WALL
	var low := Vector3(-1.5, 0.0, -2.0)
	var high := Vector3(1.5, 2.45, 2.0)
	_box(low, high, Map.PLASTER, paint)
	_box(Vector3(-1.75, 2.45, -2.25), Vector3(1.75, 2.6, 2.25), Map.CONCRETE, Paint.OWN, CONCRETE, 4.0)
	_front(-1.0, 0.0, 0.0, 2.0, 2.02, Map.GATE, Paint.CHANCE, WHITE, Rect2(0, 0, 0.5, 1))


func _drum(y: float, r := 0.62, high := 1.25) -> void:
	var at := Vector3(0, y, 0)
	var up := Vector3.UP
	var step := high / 4.0
	if _low:  # one smooth drum for the ribs
		_error = maxf(_error, r * 0.045)
		_tube(at, at + up * high, r, r, 16, Map.PLASTER, Paint.COPY, WHITE, Vector2(0.8, 0.24))
	for i in (0 if _low else 4):  # ribs
		_tube(at + up * (i * step), at + up * ((i + 0.86) * step), r, r, 16, Map.PLASTER, Paint.COPY, WHITE, Vector2(0.8, 0.06))
		_tube(at + up * ((i + 0.86) * step), at + up * ((i + 1) * step), r * 0.955, r * 0.955, 16, Map.PLASTER, Paint.COPY,
				WHITE, Vector2(0.8, 0.02), 0.7)
	var top := at + up * high
	_tube(top, top + up * 0.2, r, r * 0.42, 16, Map.PLASTER, Paint.COPY, WHITE, Vector2(0.8, 0.1))
	_tube(top + up * 0.2, top + up * 0.27, r * 0.36, r * 0.36, 12, Map.PLASTER, Paint.COPY, WHITE, Vector2(0.3, 0.02), 1.0, true)


func _tank() -> void:
	_drum(0.0)


func _tank_stand() -> void:
	for x: float in [-0.5, 0.5]:
		for z: float in [-0.5, 0.5]:
			_box(Vector3(x - 0.12, 0, z - 0.12), Vector3(x + 0.12, 0.85, z + 0.12), Map.BRICK, Paint.OWN, WHITE, 3.0)
	_box(Vector3(-0.8, 0.85, -0.8), Vector3(0.8, 0.95, 0.8), Map.CONCRETE, Paint.OWN, CONCRETE, 4.0)
	_drum(0.95)
	_tube(Vector3(0.68, 0.0, 0.0), Vector3(0.68, 2.0, 0.0), 0.03, 0.03, 6, Map.PLASTER, Paint.OWN, Color(0.8, 0.8, 0.78), Vector2(0.1, 0.4))


func _washing() -> void:
	for x: float in [-2.6, 2.6]:
		_tube(Vector3(x, 0, 0), Vector3(x, 2.1, 0), 0.04, 0.03, 6, Map.METAL, Paint.OWN, GREY, Vector2(0.1, 1))
	_clothes(0.0, -2.6, 0.0, 2.25, 1.55)
	_clothes(0.04, 0.0, 2.6, 2.25, 1.55)


func _pot() -> void:
	_tube(Vector3.ZERO, Vector3(0, 0.45, 0), 0.24, 0.3, 10, Map.PLASTER, Paint.CHANCE, WHITE, Vector2(0.4, 0.1), 1.0, true)
	_leaf_ball(Vector3(0, 0.95, 0), 0.6, 9, Cut.LEAVES, 0.8)


func _dish() -> void:
	_tube(Vector3.ZERO, Vector3(0, 1.0, 0), 0.035, 0.035, 6, Map.METAL, Paint.OWN, GREY, Vector2(0.1, 0.5))
	var way := Vector3(0, 0.75, 0.66).normalized()
	var at := Vector3(0, 1.05, 0.05)
	_tube(at, at + way * 0.16, 0.08, 0.5, 14, Map.PLASTER, Paint.COPY, WHITE, Vector2(0.4, 0.1), 0.8)
	_tube(at + way * 0.16, at + way * 0.01, 0.5, 0.05, 14, Map.PLASTER, Paint.COPY, WHITE, Vector2(0.4, 0.1))
	_tube(at, at + way * 0.55, 0.012, 0.03, 5, Map.METAL, Paint.OWN, DARK, Vector2(0.1, 0.3))


func _column() -> void:
	_box(Vector3(-0.17, 0, -0.17), Vector3(0.17, 1.9, 0.17), Map.CONCRETE, Paint.OWN, CONCRETE, 4.0)
	var uv := Rect2(0.52, 0.5, 0.46, 0.5)
	_card(Vector3(-0.2, 1.8, 0), Vector3(-0.2, 2.9, 0), Vector3(0.2, 2.9, 0), Vector3(0.2, 1.8, 0), Cut.ODDMENTS, Stuff.STIFF, WHITE, uv)
	_card(Vector3(0, 1.8, 0.2), Vector3(0, 2.9, 0.2), Vector3(0, 2.9, -0.2), Vector3(0, 1.8, -0.2), Cut.ODDMENTS, Stuff.STIFF, WHITE, uv)


## A phone mast: a three-sided lattice with aerials.
func _mast() -> void:
	const HIGH := 14.0
	var legs: Array[Vector3] = []
	for i in 3:
		legs.append(Vector3(cos(TAU * i / 3.0), 0, sin(TAU * i / 3.0)) * 0.62)
	for i in 3:
		var a := legs[i]
		var b := legs[(i + 1) % 3]
		var up := Vector3(0, HIGH, 0)
		_card(a, a * 0.6 + up, b * 0.6 + up, b, Cut.ODDMENTS, Stuff.STIFF, Color(0.86, 0.36, 0.26) if i != 1 else WHITE,
				Rect2(0.5, 0, 0.5, 0.5))
		_tube(a, a * 0.6 + up, 0.04, 0.03, 6, Map.METAL, Paint.COPY, WHITE, Vector2(0.1, 7))
		var out := (a + b).normalized()
		for y: float in [HIGH - 2.2, HIGH - 5.0]:
			var at := out * 0.75 + Vector3(0, y, 0)
			_tube(at, at + Vector3(0, 1.9, 0), 0.13, 0.13, 7, Map.PLASTER, Paint.OWN, WHITE, Vector2(0.2, 0.4), 1.0, true)


# --- Along the street ---

func _pole_body() -> void:
	_tube(Vector3.ZERO, Vector3(0, 9.0, 0), 0.17, 0.1, 10, Map.CONCRETE, Paint.COPY, WHITE, Vector2(0.3, 2.2), 1.0, true)
	for y: float in [8.55]:
		_box(Vector3(-0.06, y, -0.85), Vector3(0.06, y + 0.12, 0.85), Map.METAL, Paint.OWN, GREY, 2.0)
	for z: float in [-0.65, 0.0, 0.65]:
		_tube(Vector3(0, 8.6, z), Vector3(0, 8.78, z), 0.05, 0.035, 7, Map.TILES, Paint.OWN, Color(0.42, 0.24, 0.16), Vector2(0.1, 0.1))
	# Loops of spare cable, as on every pole in Dhaka.
	for k in 3:
		var centre := Vector3(0.1 - 0.12 * k, 5.9 - 0.5 * k, 0.22 + 0.05 * k)
		var r := 0.36 - 0.05 * k
		var bits := _sides(12, r)
		for i in bits:
			var a := TAU * i / bits
			var b := TAU * (i + 1) / bits
			_tube(centre + Vector3(cos(a), sin(a), 0) * r, centre + Vector3(cos(b), sin(b), 0) * r, 0.05, 0.05, 5, Map.METAL,
					Paint.OWN, Color(0.09, 0.09, 0.1), Vector2(0.1, 0.1))
	for y: float in [5.3, 6.4]:
		_box(Vector3(-0.2, y, 0.1), Vector3(0.14, y + 0.42, 0.32), Map.METAL, Paint.CHANCE, WHITE, 2.0)


func _pole() -> void:
	_pole_body()
	_street_lamp()


## Lamp over the road. NightLights puts the light under it.
func _street_lamp() -> void:
	_tube(Vector3(0, 8.0, 0), Vector3(0, 8.9, 1.9), 0.035, 0.03, 6, Map.METAL, Paint.OWN, GREY, Vector2(0.1, 1))
	_box(Vector3(-0.12, 8.84, 1.8), Vector3(0.12, 8.95, 2.4), Map.PLASTER, Paint.OWN, Color(0.75, 0.76, 0.76))
	_box(Vector3(-0.09, 8.825, 1.84), Vector3(0.09, 8.84, 2.36), Map.PLASTER, Paint.LAMP, Color(0.85, 0.84, 0.80))


func _transformer() -> void:
	_pole_body()
	_street_lamp()
	_tube(Vector3(2.4, 0, 0), Vector3(2.4, 9.0, 0), 0.17, 0.1, 10, Map.CONCRETE, Paint.COPY, WHITE, Vector2(0.3, 2.2), 1.0, true)
	_box(Vector3(-0.2, 3.5, -0.45), Vector3(2.6, 3.65, 0.45), Map.METAL, Paint.OWN, GREY, 2.0)
	_box(Vector3(0.6, 3.75, -0.36), Vector3(1.8, 5.0, 0.36), Map.METAL, Paint.OWN, Color(0.52, 0.56, 0.55), 2.0)
	for i in 9:
		var x := 0.66 + i * 0.135
		_box(Vector3(x, 3.95, 0.36), Vector3(x + 0.03, 4.8, 0.58), Map.METAL, Paint.OWN, Color(0.52, 0.56, 0.55), 2.0)
		_box(Vector3(x, 3.95, -0.58), Vector3(x + 0.03, 4.8, -0.36), Map.METAL, Paint.OWN, Color(0.52, 0.56, 0.55), 2.0)
	for x: float in [0.85, 1.2, 1.55]:
		_tube(Vector3(x, 5.0, 0), Vector3(x, 5.4, 0), 0.07, 0.04, 8, Map.TILES, Paint.OWN, Color(0.42, 0.24, 0.16), Vector2(0.1, 0.2))


## Stadium light tower: four-sided lattice and a bank of lamps. Its height is a guess.
func _floodlight() -> void:
	const HIGH := 38.0
	var corners: Array[Vector3] = [Vector3(-1.7, 0, 1.7), Vector3(1.7, 0, 1.7), Vector3(1.7, 0, -1.7), Vector3(-1.7, 0, -1.7)]
	var up := Vector3(0, HIGH, 0)
	for i in 4:
		var a := corners[i]
		var b := corners[(i + 1) % 4]
		_tube(a, a * 0.5 + up, 0.16, 0.1, 6, Map.METAL, Paint.COPY, WHITE, Vector2(0.4, 18))
		for k in 3:
			var t0 := k / 3.0
			var t1 := (k + 1) / 3.0
			_card(a.lerp(a * 0.5 + up, t0), a.lerp(a * 0.5 + up, t1), b.lerp(b * 0.5 + up, t1), b.lerp(b * 0.5 + up, t0),
					Cut.ODDMENTS, Stuff.STIFF, WHITE, Rect2(0.5, 0, 0.5, 0.5))
	_box(Vector3(-5.0, HIGH, -0.5), Vector3(5.0, HIGH + 8.0, 0.2), Map.METAL, Paint.OWN, GREY, 2.0)
	for r in 6:
		for c in 8:
			var at := Vector3(-4.4 + c * 1.25, HIGH + 0.8 + r * 1.3, 0.2)
			_tube(at, at + Vector3(0, -0.08, 0.3), 0.25, 0.42, 9, Map.PLASTER, Paint.OWN, Color(0.95, 0.96, 0.98), Vector2(0.2, 0.1), 1.0, true)


# --- Plants ---

## Leaf cards over a ball. Normals point outwards, which gives a full, soft crown.
func _leaf_ball(centre: Vector3, r: float, count: int, picture: int, card := 1.0, flat := 1.0, tint := WHITE) -> void:
	for i in count:
		# Even spread over the ball, then a little disorder.
		var y := 1.0 - 2.0 * (i + 0.5) / count
		var t := i * 2.39996 + _rng.randf_range(-0.3, 0.3)
		var side := sqrt(maxf(0.0, 1.0 - y * y))
		var way := Vector3(cos(t) * side, y, sin(t) * side)
		var far := _rng.randf_range(0.55, 1.0)
		var at := centre + Vector3(way.x * r, way.y * r * flat, way.z * r) * far
		var face := (way + Vector3(_rng.randf_range(-0.7, 0.7), _rng.randf_range(-0.2, 0.8), _rng.randf_range(-0.7, 0.7))).normalized()
		var u := face.cross(Vector3.UP if absf(face.y) < 0.95 else Vector3.RIGHT).normalized().rotated(face, _rng.randf() * TAU)
		var v := face.cross(u)
		var half := card * _rng.randf_range(0.75, 1.15) * 0.5
		var normal := (way + Vector3.UP * 0.35).normalized()
		var shade := clampf(0.35 + 0.4 * far + 0.3 * way.y, 0.15, 1.0)
		_card(at - u * half - v * half, at - u * half + v * half, at + u * half + v * half, at + u * half - v * half, picture,
				Stuff.LEAF, tint, Rect2(0, 0, 1, 1), shade, 0.5, normal)


func _branch(from: Vector3, to: Vector3, r0: float, r1: float, sides := 8) -> void:
	_tube(from, to, r0, r1, sides, Map.BARK, Paint.OWN, WHITE, Vector2(maxf(1.0, roundf(r0 * 4.0)), from.distance_to(to) / 1.5))


func _tree_rain(simple: bool) -> void:
	var fork := Vector3(0.2, 3.6, 0.1)
	_branch(Vector3.ZERO, fork, 0.42, 0.3, 6 if simple else 10)
	for i in 6:
		var t := TAU * i / 6.0 + 0.4
		var mid := fork + Vector3(cos(t) * 1.8, 1.7, sin(t) * 1.8)
		var tip := fork + Vector3(cos(t) * 4.2, 3.0 + 0.5 * (i % 2), sin(t) * 4.2)
		if not simple:
			_branch(fork, mid, 0.2, 0.13)
			_branch(mid, tip, 0.13, 0.05, 6)
		_leaf_ball(tip, 2.3, 8 if simple else 34, Cut.FEATHER, 3.2 if simple else 1.9, 0.5)
	_leaf_ball(fork + Vector3(0, 4.0, 0), 2.9, 10 if simple else 44, Cut.FEATHER, 3.4 if simple else 2.0, 0.45)


func _tree_mango(simple: bool) -> void:
	var fork := Vector3(0, 2.3, 0)
	_branch(Vector3.ZERO, fork, 0.28, 0.2, 6 if simple else 9)
	var tint := Color(0.80, 0.86, 0.78)
	for i in 5:
		var t := TAU * i / 5.0
		var tip := fork + Vector3(cos(t) * 1.6, 1.7 + 0.4 * (i % 2), sin(t) * 1.6)
		if not simple:
			_branch(fork, tip, 0.12, 0.04, 6)
		_leaf_ball(tip, 1.7, 8 if simple else 30, Cut.LEAVES, 2.1 if simple else 1.25, 0.8, tint)
	_leaf_ball(fork + Vector3(0, 3.3, 0), 2.0, 10 if simple else 40, Cut.LEAVES, 2.2 if simple else 1.3, 0.8, tint)


func _tree_krishna(simple: bool) -> void:
	var fork := Vector3(-0.1, 2.8, 0.1)
	_branch(Vector3.ZERO, fork, 0.24, 0.17, 6 if simple else 9)
	for i in 5:
		var t := TAU * i / 5.0 + 0.2
		var tip := fork + Vector3(cos(t) * 2.6, 2.0 + 0.4 * (i % 2), sin(t) * 2.6)
		if not simple:
			_branch(fork, tip, 0.12, 0.04, 6)
		_leaf_ball(tip, 1.7, 7 if simple else 26, Cut.FEATHER, 2.4 if simple else 1.6, 0.45, Color(1.0, 1.0, 0.86))
	_leaf_ball(fork + Vector3(0, 2.7, 0), 1.9, 8 if simple else 28, Cut.FEATHER, 2.4 if simple else 1.6, 0.45, Color(1.0, 1.0, 0.86))


## Mast tree, planted in rows along walls and gates.
func _tree_debdaru(simple: bool) -> void:
	_branch(Vector3.ZERO, Vector3(0, 8.5, 0), 0.16, 0.05, 6 if simple else 8)
	var rows := 7 if simple else 17
	for i in rows:
		var t := i / float(rows - 1)
		var r := lerpf(1.05, 0.25, t)
		_leaf_ball(Vector3(0, 1.4 + 7.4 * t, 0), r, 5 if simple else 10, Cut.LEAVES, (1.9 if simple else 1.2) * lerpf(1.0, 0.6, t),
				0.7, Color(0.72, 0.82, 0.66))


func _tree_coconut(simple: bool) -> void:
	var points: Array[Vector3] = []
	for i in 6:
		var t := i / 5.0
		points.append(Vector3(1.1 * t * t, 8.2 * t, 0.3 * t))
	for i in 5:
		_branch(points[i], points[i + 1], lerpf(0.2, 0.12, i / 5.0), lerpf(0.2, 0.12, (i + 1) / 5.0), 6 if simple else 9)
	var top := points[5]
	var fronds := 11 if simple else 22
	for i in fronds:
		var t := i * 2.39996
		var lift := lerpf(1.1, -0.7, i / float(fronds))
		var out := Vector3(cos(t), 0, sin(t))
		var side := Vector3(-sin(t), 0, cos(t))
		var at := top
		var parts := 2 if simple else 4
		for k in parts:
			var bend := lift - 1.35 * k / parts
			var next := at + (out * cos(bend) + Vector3.UP * sin(bend)) * (3.4 / parts)
			var wide := 0.72
			var uv := Rect2(k / float(parts), 0.5 if i > fronds - 5 else 0.0, 1.0 / parts, 0.5)
			var sway := 0.35 + 0.6 * k / parts
			var normal := (Vector3.UP * cos(bend) - out * sin(bend) * 0.5).normalized()
			# The picture lies along the frond, so u runs from the trunk outwards.
			_cut.corner(at + side * wide, normal, Vector2(uv.position.x, uv.end.y), [Cut.FROND, Stuff.LEAF, 0.85, sway], WHITE)
			_cut.corner(at - side * wide, normal, uv.position, [Cut.FROND, Stuff.LEAF, 0.85, sway], WHITE)
			_cut.corner(next - side * wide, normal, Vector2(uv.end.x, uv.position.y), [Cut.FROND, Stuff.LEAF, 1.0, sway], WHITE)
			_cut.corner(next + side * wide, normal, uv.end, [Cut.FROND, Stuff.LEAF, 1.0, sway], WHITE)
			_cut.add_quad_indices()
			at = next


func _shrub() -> void:
	_leaf_ball(Vector3(0, 0.55, 0), 0.6, 16, Cut.LEAVES, 0.8, 0.8)


func _reeds() -> void:
	for i in 9:
		var t := TAU * i / 7.0 + _rng.randf_range(-0.3, 0.3)
		var u := Vector3(cos(t), 0, sin(t))
		var at := Vector3(_rng.randf_range(-0.7, 0.7), 0, _rng.randf_range(-0.7, 0.7))
		var high := _rng.randf_range(1.3, 1.9)
		_card(at - u * 0.8, at - u * 0.8 + Vector3(0, high, 0), at + u * 0.8 + Vector3(0, high, 0), at + u * 0.8, Cut.TUFT,
				Stuff.LEAF, WHITE, Rect2(0, 0, 1, 1), 1.0, 0.8, Vector3.UP, true)


## Kash, the tall white autumn grass of the open land at Diabari.
func _kash() -> void:
	_reeds()
	for i in 22:  # plumes
		var x := _rng.randf_range(-1.0, 1.0)
		var z := _rng.randf_range(-1.0, 1.0)
		var high := _rng.randf_range(1.7, 2.5)
		var lean := Vector3(_rng.randf_range(0.1, 0.5), 0, _rng.randf_range(-0.2, 0.2))
		var foot := Vector3(x, high - 0.75, z)
		_tube(foot, foot + Vector3(0, 0.4, 0) + lean * 0.4, 0.02, 0.07, 5, Map.PLASTER, Paint.OWN, Color(0.94, 0.91, 0.84), Vector2(0.1, 0.1))
		_tube(foot + Vector3(0, 0.4, 0) + lean * 0.4, foot + Vector3(0, 0.8, 0) + lean, 0.07, 0.01, 5, Map.PLASTER, Paint.OWN,
				Color(0.98, 0.95, 0.88), Vector2(0.1, 0.1))
		_tube(Vector3(x, 0, z), foot, 0.012, 0.012, 3, Map.PLASTER, Paint.OWN, Color(0.62, 0.6, 0.36), Vector2(0.1, 0.4))
