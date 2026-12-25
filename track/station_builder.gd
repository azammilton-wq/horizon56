class_name StationBuilder
extends RefCounted
## Puts a station together from the shared StationParts, with its own names and extras.
##
## Uttara North, Mirpur 10 and Agargaon get parts of their own. The platform edges, the
## roof underside and the roof edges are the same everywhere, because the cameras rely on
## them.

const FLOOR_Y := StationParts.FLOOR_Y
const EDGE := StationParts.EDGE  # from the track centreline; half a car is 1.475
const CAR_M := 19.8
const CARS := 6
## Middle of each door from the middle of its car. The same numbers as the train model.
const DOOR_Z: Array[float] = [-7.425, -2.475, 2.475, 7.425]
const DOOR_WIDTH := StationParts.DOOR_WIDTH
## How far each leaf slides when the doors are fully open.
const LEAF_TRAVEL := 0.74

const NEAR_RANGE := 320.0
const FAR_RANGE := 1300.0
const SCREEN_RANGE := 260.0
const SIGN_RANGE := 340.0
const STREET_RANGE := 420.0

## Street entrances: middle, from the platform's track centreline, and along the platform.
const ENTRY_X := 10.0
const ENTRY_Z := 50.0
## At Uttara North they stand beyond the depot viaduct.
const ENTRY_X_DEPOT := 17.6
const BUSY_ENTRY_Z := 18.0

const BLANK := Rect2(60, 2030, 8, 8)
const INK := Color(0.10, 0.12, 0.13)
const PAPER := Color(0.96, 0.96, 0.95)
const SIGN_GREEN := Color(0.0, 0.40, 0.28)
## The same colours on boards that are lit from inside: alpha below 1 shines.
const LIT_PAPER := Color(0.96, 0.96, 0.95, 0.84)
const LIT_GREEN := Color(0.0, 0.40, 0.28, 0.88)
const LED := Color(1.0, 0.42, 0.06)
const DISPLAY_AT := Vector3(3.75, 4.15, 0.0)
const DISPLAY_Z: Array[float] = [-36.0, -9.0, 19.0, 55.0]
const LED_BACK := Color(0.02, 0.02, 0.022)
const RED := Color(0.80, 0.11, 0.12)

var _route: RouteData
var _ground: float
var _bay: ArrayMesh
var _bay_glass: ArrayMesh
var _platform: ArrayMesh
var _far: ArrayMesh
var _screen: ArrayMesh
var _leaf_front: ArrayMesh
var _leaf_back: ArrayMesh
var _leaves: ArrayMesh
var _fences: ArrayMesh
var _streets := {}
var _dust: Material


func _init(route: RouteData) -> void:
	_route = route
	_ground = -route.rail_height
	var bay := StationParts.bay(_ground)
	_bay = bay.mesh([], ["skylight", "glass"])
	_bay_glass = bay.mesh(["skylight", "glass"])
	_platform = StationParts.platform(_ground).mesh()
	_far = StationParts.far_side(_ground)
	_screen = StationParts.screen(CAR_M, DOOR_Z, 0).mesh()
	_leaf_front = StationParts.leaves(DOOR_Z, -1.0).mesh()
	_leaf_back = StationParts.leaves(DOOR_Z, 1.0).mesh()
	var both := StationParts.leaves(DOOR_Z, -1.0)
	StationParts.leaves(DOOR_Z, 1.0, both)
	_leaves = both.mesh()


## Distance from the front of a stopped train back to the middle of a screen door.
static func door_offset(car: int, door: int) -> float:
	return (car + 0.5) * CAR_M + DOOR_Z[door]


## A frame in which one platform lies towards +X, with its track centreline at x = 0.
static func side(right: bool) -> Transform3D:
	if right:
		return Transform3D(Basis.IDENTITY, Vector3(Track.TRACK_SPACING, 0, 0))
	return Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)


func build(index: int) -> Node3D:
	var info := _route.stations[index]
	var middle: float = (info.platform_start_m + info.platform_end_m) / 2.0
	# Platforms are straight, so one frame at the middle serves the whole station.
	var node := Node3D.new()
	node.name = "Station%d" % info.id
	node.transform = _route.transform_at(middle)
	var front: float = middle - info.stop_m
	var sides: Array[Transform3D] = [side(false), side(true)]

	var bays: Array[Transform3D] = []
	for s in sides:
		for i in 13:
			bays.append(s * Transform3D(Basis.IDENTITY, Vector3(0, 0, (i - 6) * StationParts.BAY)))
	_many(node, "Bays", _bay, bays, 0.0, NEAR_RANGE)
	var glass := _many(node, "Glass", _bay_glass, bays, 0.0, NEAR_RANGE)
	# Lets in the sun, and the sky for the bounced light.
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	glass.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_many(node, "Platforms", _platform, sides, 0.0, NEAR_RANGE)
	var far := _many(node, "Far", _far, sides, NEAR_RANGE, FAR_RANGE)
	far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_add_screens(node, front)
	_add_streets(node, info)
	_add_signs(node, info)
	_add_ultra(node)
	return node


## Moves the leaves of one platform. 0 closed, 1 open.
static func set_doors(station: Node3D, fraction: float, northbound := false) -> void:
	var travel := smoothstep(0.0, 1.0, fraction) * LEAF_TRAVEL
	var name := "OtherDoors" if northbound else "Doors"
	# The player's side is turned round, so the leaf towards local -Z moves to +Z here.
	if northbound:
		travel = -travel
	station.get_node(name + "Front").position.z = travel
	station.get_node(name + "Back").position.z = -travel
	# A platform with shut doors draws all its leaves as one mesh.
	station.get_node(name + "Front").visible = travel != 0.0
	station.get_node(name + "Back").visible = travel != 0.0
	station.get_node(name + "Shut").visible = travel == 0.0


## `front` is the train front in station coordinates.
func _add_screens(node: Node3D, front: float) -> void:
	var player: Array[Transform3D] = []
	var other: Array[Transform3D] = []
	for car in CARS:
		var z := front + (car + 0.5) * CAR_M
		var left := side(false)
		left.origin.z = z
		var right := side(true)
		right.origin.z = -z  # a train on the other track faces the other way
		player.append(left)
		other.append(right)
	_many(node, "Screens", _screen, player + other, 0.0, SCREEN_RANGE)
	for title: String in ["DoorsFront", "DoorsBack", "DoorsShut", "OtherDoorsFront", "OtherDoorsBack", "OtherDoorsShut"]:
		var leaf := _leaf_front if title.ends_with("Front") else _leaf_back if title.ends_with("Back") else _leaves
		var leaves := _many(node, title, leaf, other if title.begins_with("Other") else player, 0.0, SCREEN_RANGE)
		leaves.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC
		leaves.visible = title.ends_with("Shut")
	# Railings close the rest of the edge at both ends.
	var half := StationParts.HALF
	var ahead := front + half
	var behind := half - front - CARS * CAR_M
	if _fences == null:
		var kit := MeshKit.new()
		for right: bool in [false, true]:
			var lead := behind if right else ahead
			kit.at(side(right) * Transform3D(Basis.IDENTITY, Vector3(0, 0, half - lead)))
			StationParts.fence(lead, kit)
			kit.at(side(right) * Transform3D(Basis.IDENTITY, Vector3(0, 0, -half)))
			StationParts.fence(ahead if right else behind, kit)
		_fences = kit.mesh()
	_single(node, "Fence", _fences, Transform3D.IDENTITY, SCREEN_RANGE)


## Stairs and bridges to the street, as one mesh for a whole side of the station.
func _add_streets(node: Node3D, info: Dictionary) -> void:
	var places := {}
	for entry in entrances(info.id):
		var key := "%s%s" % [entry.long, info.id == 6]
		if not places.has(key):
			places[key] = [] as Array[Transform3D]
		var s := side(entry.right)
		if not places[key].has(s):
			places[key].append(s)
		if _streets.has(key):
			continue
		var kit := MeshKit.new()
		for other in entrances(info.id):
			if other.right == entry.right:
				kit.at(s.affine_inverse() * (other.frame as Transform3D))
				StationParts.entrance(StationParts.HALL_FLOOR - _ground, kit)
				kit.at(s.affine_inverse() * (other.link as Transform3D))
				StationParts.bridge((ENTRY_X_DEPOT if other.long else ENTRY_X) - StationParts.ENTRY_HALF - 6.6, kit)
		_streets[key] = kit.mesh()
	for key: String in places:
		_many(node, "Street" + key, _streets[key], places[key], 0.0, STREET_RANGE)


## The street entrances of a station, in station space: `frame` has the opening at its
## origin on the ground and climbs towards +Z, `link` is the bridge to the hall.
func entrances(id: int) -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	var rows: Array[float] = [-ENTRY_Z, ENTRY_Z]
	if id == 6:
		rows = [-ENTRY_Z, -BUSY_ENTRY_Z, BUSY_ENTRY_Z, ENTRY_Z]
	for right: bool in [false, true]:
		var long := id == 1 and right
		var x := ENTRY_X_DEPOT if long else ENTRY_X
		for z in rows:
			var s := side(right)
			# Stairs climb towards the middle of the station.
			var turn := Basis.IDENTITY if z < 0.0 else Basis(Vector3.UP, PI)
			var top := z - signf(z) * 0.0
			var link_z := top
			var foot := top + signf(z) * 15.2
			list.append({
				"frame": s * Transform3D(turn, Vector3(x, _ground, foot)),
				"link": s * Transform3D(Basis.IDENTITY, Vector3(6.6, StationParts.HALL_FLOOR, link_z)),
				"long": long,
				"right": right,
			})
	return list


# --- Signs ---

func _add_signs(node: Node3D, info: Dictionary) -> void:
	var kit := MeshKit.new()
	for right: bool in [false, true]:
		var s := side(right)
		var to_id := 1 if right else _route.stations.size()
		for z: float in [-61.5, 61.5]:
			_name_board(kit, s, Vector3(4.15, 4.25, z), info.id)
		for z: float in [-45.0, -30.0, -8.0, 8.0, 30.0, 45.0]:
			_roundel(kit, s, Vector3(5.72, 2.95, z + (5.0 if absf(z) != 8.0 else 0.0)), info.id)
		for z in DISPLAY_Z:
			_departures(kit, s, DISPLAY_AT + Vector3(0, 0, z), to_id)
		for z: float in [-26.0, 40.0]:
			_clock(kit, s, Vector3(3.75, 4.25, z))
		for z: float in [-52.5, 15.5 - 18.0 - 3.5, 52.5]:
			_map(kit, s, Vector3(6.2, 2.95, z))
		for z: float in [-12.2, 12.2]:
			_way_out(kit, s, Vector3(5.2, 3.95, z), right)
		_lift_sign(kit, s)
		for z: float in [-46.0, -16.0, 16.0, 46.0]:
			_banner(kit, s, Vector3(5.35, 5.9, z), int(absf(z)) == 16)
		for z: float in [-1.0, 1.0]:
			_end_wall(kit, s, z, info.id)
	var letter := 0
	for entry in entrances(info.id):
		_entrance_sign(kit, entry.frame, info.id, letter % 4)
		letter += 1
	match int(info.id):
		1:
			_uttara_north(kit)
		6:
			_mirpur_10(kit)
		9:
			_agargaon(kit)
	kit.at(Transform3D.IDENTITY)
	_single(node, "Signs", kit.mesh(), Transform3D.IDENTITY, SIGN_RANGE)
	var times := _single(node, "Times", null, Transform3D.IDENTITY, SIGN_RANGE)
	times.set_meta("minutes", [PackedInt32Array(), PackedInt32Array()])
	for right: bool in [false, true]:
		set_times(node, right, PackedInt32Array([4, 7]))


static func _cell(key: String) -> Rect2:
	return SignCells.CELLS[key]


## Words on a board: `high` is the height of the cell, the width follows. `most` limits it.
static func words(batch: MeshBatch, face: Transform3D, key: String, at: Vector2, high: float, board: Color, ink: Color,
		most := 0.0, glow := 0.0) -> float:
	var cell := _cell(key)
	var wide := high * cell.size.x / cell.size.y
	if most > 0.0 and wide > most:
		high *= most / wide
		wide = most
	batch.sign_quad(face, at, Vector2(wide, high), cell, board, ink, glow)
	return wide


static func plate(batch: MeshBatch, face: Transform3D, at: Vector2, size: Vector2, board: Color) -> void:
	batch.sign_quad(face, at, size, BLANK, board, board)


## Our own mark, a red half ring over a green train.
static func emblem(batch: MeshBatch, face: Transform3D, at: Vector2, wide: float, board: Color) -> void:
	var size := Vector2(wide, wide * 130.0 / 256.0)
	batch.sign_quad(face, at, size, _cell("emblem_arc"), board, RED)
	var cell := _cell("emblem_train")
	batch.sign_quad(face.translated_local(Vector3(0, 0, 0.004)), at + Vector2(wide * 0.03, -size.y * 0.235), Vector2(size.x * 0.76, size.y * 0.53),
			Rect2(cell.position + Vector2(18, 56), Vector2(200, 70)), board, Color(0.02, 0.42, 0.28))


## The four faces of a hanging board: towards both ends of the platform.
static func _two_faces(at: Vector3, depth: float) -> Array[Transform3D]:
	return [Transform3D(Basis.IDENTITY, at + Vector3(0, 0, depth)), Transform3D(Basis(Vector3.UP, PI), at - Vector3(0, 0, depth))]


static func _rods(kit: MeshKit, at: Vector3, half: float, from: float) -> void:
	for x: float in [-half, half]:
		var p := Vector3(at.x + x, at.y + from, at.z)
		kit.of("galvanised").tube([p, Vector3(p.x, StationParts.sheet_y(p.x) - 0.12, p.z)], 0.018, 6, LineParts.ZINC)


## Station name across the platform, readable from both directions and from the cab.
func _name_board(kit: MeshKit, s: Transform3D, at: Vector3, id: int) -> void:
	kit.at(s)
	kit.of("paint").bevel(at - Vector3(1.75, 0.52, 0.06), at + Vector3(1.75, 0.52, 0.06), 0.015, Color(0.30, 0.32, 0.33))
	_rods(kit, at, 1.3, 0.52)
	var b := kit.of("sign")
	for face in _two_faces(at, 0.063):
		plate(b, face, Vector2(0, 0.06), Vector2(3.4, 0.86), LIT_PAPER)
		plate(b, face, Vector2(0, -0.43), Vector2(3.4, 0.12), LIT_GREEN)
		var on := face.translated_local(Vector3(0, 0, 0.005))
		words(b, on, "bn%d" % id, Vector2(0.28, 0.25), 0.56, LIT_PAPER, INK, 2.6)
		words(b, on, "en%d" % id, Vector2(0.28, -0.17), 0.42, LIT_PAPER, INK, 2.6)
		emblem(b, on, Vector2(-1.32, 0.02), 0.56, LIT_PAPER)


## Ring and bar on a post by the back wall, as on the real platforms.
func _roundel(kit: MeshKit, s: Transform3D, at: Vector3, id: int) -> void:
	kit.at(s)
	kit.of("paint").tube([Vector3(at.x, FLOOR_Y, at.z), Vector3(at.x, at.y - 0.42, at.z)], 0.05, 10, Color(0.08, 0.09, 0.09))
	kit.of("paint").bevel(Vector3(at.x - 0.13, FLOOR_Y, at.z - 0.13), Vector3(at.x + 0.13, FLOOR_Y + 0.02, at.z + 0.13), 0.006, Color(0.08, 0.09, 0.09), "y")
	var ring: Array[Vector3] = []
	for i in 33:
		var a := TAU * i / 32.0
		ring.append(at + Vector3(0, cos(a), sin(a)) * 0.44)
	var tone := Color(0.03, 0.33, 0.24)
	kit.of("paint").tube(ring, 0.055, 8, tone)
	kit.of("paint").bevel(at - Vector3(0.05, 0.20, 0.74), at + Vector3(0.05, 0.20, 0.74), 0.03, PAPER)
	var b := kit.of("sign")
	for turn: float in [-PI / 2.0, PI / 2.0]:
		var face := Transform3D(Basis(Vector3.UP, turn), at) * Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.053))
		words(b, face, "bn%d" % id, Vector2(0, 0.08), 0.21, PAPER, INK, 1.3)
		plate(b, face, Vector2(0, -0.025), Vector2(1.1, 0.012), tone)
		words(b, face, "en%d" % id, Vector2(0, -0.10), 0.16, PAPER, INK, 1.3)


## LED display of the next two trains, in a cream frame.
func _departures(kit: MeshKit, s: Transform3D, at: Vector3, to_id: int) -> void:
	kit.at(s)
	var p := kit.of("paint")
	p.bevel(at - Vector3(0.95, 0.27, 0.09), at + Vector3(0.95, 0.27, 0.09), 0.015, Color(0.06, 0.06, 0.065))
	for x: float in [-0.5, 0.5]:
		p.box(Vector3(at.x + x - 0.025, at.y + 0.27, at.z - 0.025), Vector3(at.x + x + 0.025, StationParts.chord_y(at.x + x), at.z + 0.025), StationParts.CREAM, "yY")
	p.box(Vector3(at.x - 0.5, at.y + 0.85, at.z - 0.02), Vector3(at.x + 0.5, at.y + 0.90, at.z + 0.02), StationParts.CREAM)
	var b := kit.of("sign")
	for face in _two_faces(at, 0.093):
		plate(b, face, Vector2.ZERO, Vector2(1.84, 0.48), LED_BACK)
		var on := face.translated_local(Vector3(0, 0, 0.004))
		words(b, on, "destination", Vector2(-0.68, 0.195), 0.085, LED_BACK, Color(0.75, 0.75, 0.75), 0.4)
		words(b, on, "time", Vector2(0.72, 0.195), 0.085, LED_BACK, Color(0.75, 0.75, 0.75))
		words(b, on, "bn%d" % to_id, Vector2(-0.42, 0.06), 0.20, LED_BACK, LED, 0.9, 0.9)
		words(b, on, "en%d" % to_id, Vector2(-0.42, -0.14), 0.18, LED_BACK, LED, 0.9, 0.9)


## The minutes on the displays of one platform. They change, so they are a mesh of their own.
static func _times(kit: MeshKit, s: Transform3D, minutes: PackedInt32Array) -> void:
	kit.at(s)
	for z in DISPLAY_Z:
		for face in _two_faces(DISPLAY_AT + Vector3(0, 0, z), 0.093):
			var on := face.translated_local(Vector3(0, 0, 0.004))
			for line in mini(minutes.size(), 2):
				_minutes(kit.of("sign"), on, minutes[line], Vector2(0.68, 0.06 - line * 0.20))


static func _minutes(b: MeshBatch, face: Transform3D, n: int, at: Vector2) -> void:
	const HIGH := 0.18
	if n <= 0 or SignCells.CELLS.has("min_%d" % n):
		words(b, face, "due" if n <= 0 else "min_%d" % n, at, HIGH, LED_BACK, LED, 0.4, 0.9)
		return
	# Digits and "min" side by side. Every cell has 2 pixels of air on both sides.
	var keys: Array[String] = []
	for digit in str(mini(n, 99)):
		keys.append("digit_" + digit)
	keys.append("min")
	var scale: float = HIGH / _cell("min").size.y
	var widths: Array[float] = []
	var total := 20.0  # the space before "min"
	for key in keys:
		widths.append(_cell(key).size.x - 4.0)
		total += widths[-1]
	scale = minf(scale, 0.4 / total)
	var x := at.x - total * scale / 2.0
	for i in keys.size():
		if i == keys.size() - 1:
			x += 20.0 * scale
		words(b, face, keys[i], Vector2(x + widths[i] * scale / 2.0, at.y), _cell("min").size.y * scale, LED_BACK, LED, 0.0, 0.9)
		x += widths[i] * scale


## New minutes on one platform. Nothing happens when they are the ones already shown.
static func set_times(station: Node3D, northbound: bool, minutes: PackedInt32Array) -> void:
	var node: MeshInstance3D = station.get_node("Times")
	var shown: Array = node.get_meta("minutes")
	var side_now := int(northbound)
	if shown[side_now] == minutes:
		return
	shown[side_now] = minutes.duplicate()
	var kit := MeshKit.new()
	for i in 2:
		_times(kit, side(i == 1), shown[i])
	node.mesh = kit.mesh()


func _clock(kit: MeshKit, s: Transform3D, at: Vector3) -> void:
	kit.at(s)
	var p := kit.of("paint")
	p.tube([at - Vector3(0, 0, 0.09), at + Vector3(0, 0, 0.09)], 0.40, 32, Color(0.82, 0.83, 0.83))
	kit.of("galvanised").tube([at + Vector3(0, 0.38, 0), Vector3(at.x, StationParts.chord_y(at.x), at.z)], 0.03, 8, LineParts.ZINC)
	for face in _two_faces(at, 0.088):
		p.disc(face, 0.40, Color(0.12, 0.12, 0.13), 32)
		p.disc(face.translated_local(Vector3(0, 0, 0.003)), 0.375, PAPER, 32)
		kit.of("sign").sign_quad(face.translated_local(Vector3(0, 0, 0.006)), Vector2.ZERO, Vector2(0.72, 0.72), _cell("clock"), PAPER, INK)
		# Ten past eight, the start of the morning peak.
		for hand: Vector3 in [Vector3(245.0, 0.19, 0.014), Vector3(60.0, 0.29, 0.009)]:
			var a := deg_to_rad(hand.x)
			var to := Vector3(sin(a), cos(a), 0)
			var out := Vector3(cos(a), -sin(a), 0) * hand.z
			var lift := Vector3(0, 0, 0.010)
			p.quad(face * (-to * 0.05 - out + lift), face * (to * hand.y - out + lift), face * (to * hand.y + out + lift), face * (-to * 0.05 + out + lift), INK)


## Line map on a lit panel by the back wall.
func _map(kit: MeshKit, s: Transform3D, at: Vector3) -> void:
	kit.at(s)
	kit.of("paint").bevel(at - Vector3(0.04, 0.36, 1.35), at + Vector3(0.04, 0.36, 1.35), 0.015, Color(0.12, 0.13, 0.14))
	for z: float in [-1.1, 1.1]:
		kit.of("paint").box(Vector3(at.x - 0.025, FLOOR_Y, at.z + z - 0.025), Vector3(at.x + 0.025, at.y - 0.3, at.z + z + 0.025), Color(0.12, 0.13, 0.14), "yY")
	var face := Transform3D(Basis(Vector3.UP, -PI / 2.0), at - Vector3(0.044, 0, 0))
	var b := kit.of("sign")
	plate(b, face, Vector2.ZERO, Vector2(2.62, 0.66), LIT_PAPER)
	plate(b, face, Vector2(0, 0.29), Vector2(2.62, 0.08), LIT_GREEN)
	var on := face.translated_local(Vector3(0, 0, 0.004))
	words(b, on, "line_map", Vector2(0.02, -0.05), 0.50, LIT_PAPER, LIT_GREEN)
	words(b, on, "line6", Vector2(-1.08, 0.29), 0.075, LIT_GREEN, PAPER, 0.0, 0.3)


func _way_out(kit: MeshKit, s: Transform3D, at: Vector3, right: bool) -> void:
	kit.at(s)
	kit.of("paint").bevel(at - Vector3(0.95, 0.21, 0.05), at + Vector3(0.95, 0.21, 0.05), 0.012, Color(0.10, 0.12, 0.12))
	_rods(kit, at, 0.7, 0.21)
	var b := kit.of("sign")
	for face in _two_faces(at, 0.053):
		plate(b, face, Vector2.ZERO, Vector2(1.86, 0.38), LIT_GREEN)
		var on := face.translated_local(Vector3(0, 0, 0.005))
		words(b, on, "stairs_icon", Vector2(-0.72, 0), 0.26, LIT_GREEN, PAPER, 0.0, 0.3)
		words(b, on, "way_out", Vector2(-0.22, 0.0), 0.26, LIT_GREEN, PAPER, 0.0, 0.3)
		words(b, on, "platform_2" if right else "platform_1", Vector2(0.52, 0.0), 0.20, LIT_GREEN, Color(0.95, 0.80, 0.25), 0.65, 0.45)


func _lift_sign(kit: MeshKit, s: Transform3D) -> void:
	kit.at(s)
	var face := Transform3D(Basis(Vector3.UP, -PI / 2.0), Vector3(4.346, 3.78, 0))
	var b := kit.of("sign")
	var board := Color(0.04, 0.42, 0.28)
	words(b, face, "lift_icon", Vector2(-0.28, 0), 0.46, board, PAPER)
	words(b, face, "lift", Vector2(0.25, 0), 0.36, board, PAPER)


## Cloth that hangs over the platform and moves when a train passes.
func _banner(kit: MeshKit, s: Transform3D, top: Vector3, red: bool) -> void:
	kit.at(s)
	var cloth := Color(0.72, 0.10, 0.14) if red else Color(0.0, 0.42, 0.29)
	kit.of("galvanised").tube([top - Vector3(0.5, 0, 0), top + Vector3(0.5, 0, 0)], 0.018, 7, LineParts.ZINC, true)
	for x: float in [-0.42, 0.42]:
		kit.of("galvanised").tube([top + Vector3(x, 0, 0), Vector3(top.x + x, StationParts.chord_y(top.x + x), top.z)], 0.006, 4, LineParts.ZINC)
	var b := kit.of("sign")
	for turn: float in [0.0, PI]:
		var face := Transform3D(Basis(Vector3.UP, turn), top)
		b.sign_quad(face, Vector2(0, -0.8), Vector2(0.86, 1.6), BLANK, cloth, cloth, 0.0, 0.20)
		var on := face.translated_local(Vector3(0, 0, 0.012))
		b.sign_quad(on, Vector2(0, -0.45), Vector2(0.6, 0.3), _cell("emblem_arc"), cloth, PAPER, 0.0, 0.017)
		b.sign_quad(on, Vector2(0, -0.95), Vector2(0.74, 0.13), _cell("line6"), cloth, PAPER, 0.0, 0.055)


## The broad white name panel over the road, and the notice on the staff gate.
func _end_wall(kit: MeshKit, s: Transform3D, end: float, id: int) -> void:
	var z := end * StationParts.HALF
	var turn := Basis.IDENTITY if end > 0.0 else Basis(Vector3.UP, PI)
	kit.at(s)
	kit.of("paint").bevel(Vector3(0.6, -7.35, minf(z + end * 0.1, z + end * 0.24)), Vector3(6.1, -6.2, maxf(z + end * 0.1, z + end * 0.24)), 0.02, Color(0.75, 0.76, 0.76))
	var face := Transform3D(turn, Vector3(3.35, -6.775, z + end * 0.243))
	var b := kit.of("sign")
	plate(b, face, Vector2.ZERO, Vector2(5.4, 1.08), PAPER)
	var on := face.translated_local(Vector3(0, 0, 0.012))
	words(b, on, "bn%d" % id, Vector2(-1.62, 0.02), 0.74, PAPER, INK, 1.9)
	emblem(b, on, Vector2(0.0, 0.02), 1.15, PAPER)
	words(b, on, "en%d" % id, Vector2(1.62, 0.0), 0.60, PAPER, INK, 1.9)
	var gate := Transform3D(turn, Vector3(2.09, FLOOR_Y + 0.62, z - end * 0.075))
	words(b, gate, "no_entry", Vector2(0, 0.10), 0.36, Color(0.92, 0.74, 0.10), RED)
	words(b, gate, "no_entry_text", Vector2(0, -0.2), 0.09, Color(0.92, 0.74, 0.10), INK, 0.70)
	# Red and white tape from the gate to the parapet.
	var from := Vector3(1.66, FLOOR_Y + 1.02, z - end * 0.1)
	var to := Vector3(2.50, 1.75, z + end * 0.15)
	var tape := kit.of("cable")
	const PARTS := 10
	for i in PARTS:
		var a := from.lerp(to, float(i) / PARTS) - Vector3(0, sin(PI * i / PARTS) * 0.12, 0)
		var c := from.lerp(to, float(i + 1) / PARTS) - Vector3(0, sin(PI * (i + 1) / PARTS) * 0.12, 0)
		var tone := RED if i % 2 == 0 else PAPER
		tone.a = 0.22 * sin(PI * (i + 0.5) / PARTS)
		var down := Vector3(0, -0.07, 0)
		tape.quad(a + down, a, c, c + down, tone)
		tape.quad(c + down, c, a, a + down, tone)


func _entrance_sign(kit: MeshKit, frame: Transform3D, id: int, letter: int) -> void:
	kit.at(frame)
	var at := Vector3(0, 3.02, -1.55)
	kit.of("paint").bevel(at - Vector3(1.45, 0.29, 0.05), at + Vector3(1.45, 0.29, 0.05), 0.012, Color(0.75, 0.76, 0.76))
	var face := Transform3D(Basis(Vector3.UP, PI), at - Vector3(0, 0, 0.053))
	var b := kit.of("sign")
	plate(b, face, Vector2(0.38, 0), Vector2(2.1, 0.54), SIGN_GREEN)
	plate(b, face, Vector2(-1.05, 0), Vector2(0.76, 0.54), PAPER)
	var on := face.translated_local(Vector3(0, 0, 0.005))
	emblem(b, on, Vector2(-1.05, 0), 0.6, PAPER)
	words(b, on, "bn%d" % id, Vector2(0.16, 0.11), 0.30, SIGN_GREEN, PAPER, 1.4)
	words(b, on, "en%d" % id, Vector2(0.16, -0.14), 0.24, SIGN_GREEN, PAPER, 1.4)
	words(b, on, "gate_" + ["a", "b", "c", "d"][letter], Vector2(1.16, 0), 0.42, SIGN_GREEN, PAPER)


# --- Stations with parts of their own. All of it is outside the shared envelope. ---

## Terminal: a long name board on the roof edge, a glazed crew room over the platform end
## and a waiting-hall front towards the depot line.
func _uttara_north(kit: MeshKit) -> void:
	for right: bool in [false, true]:
		var s := side(right)
		kit.at(s)
		_roof_letters(kit, 1, 0.0, 15.0)
	# Crew room on the back wall, beyond the last stairs, on the departure side.
	kit.at(side(false))
	var p := kit.of("paint")
	for z: float in [30.6, 39.4]:
		p.bevel(Vector3(6.96, FLOOR_Y - 0.9, z - 0.15), Vector3(9.4, 5.2, z + 0.15), 0.02, StationParts.WHITE)
	p.bevel(Vector3(6.96, 5.2, 30.2), Vector3(9.7, 5.42, 39.8), 0.02, StationParts.GREEN)
	p.bevel(Vector3(6.96, FLOOR_Y - 1.1, 30.45), Vector3(9.4, FLOOR_Y - 0.9, 39.55), 0.02, StationParts.WHITE)
	kit.of("brick").box(Vector3(9.2, FLOOR_Y - 0.9, 30.7), Vector3(9.35, FLOOR_Y + 0.9, 39.3), Color.WHITE, "yY")
	kit.of("gloss").box(Vector3(9.2, FLOOR_Y + 0.9, 30.7), Vector3(9.3, 5.2, 39.3), Color(0.14, 0.24, 0.27), "yY")
	for i in 7:
		var z := 30.75 + i * 1.42
		p.bevel(Vector3(9.24, FLOOR_Y + 0.9, z - 0.04), Vector3(9.38, 5.2, z + 0.04), 0.01, StationParts.WHITE, "yY")
	for z: float in [32.0, 38.0]:
		kit.of("concrete").bevel(Vector3(7.0, -2.6, z - 0.25), Vector3(9.2, 0.03, z + 0.25), 0.03, StationParts.CONCRETE)


## Name in tall letters on a frame above the roof edge.
func _roof_letters(kit: MeshKit, id: int, z: float, wide: float) -> void:
	var x := StationParts.ROOF_EDGE - 0.35
	var y := StationParts.sheet_y(x) + 0.1
	var g := kit.of("galvanised")
	for i in 7:
		var at := z - wide / 2.0 + wide * i / 6.0
		g.tube([Vector3(x, y - 0.1, at), Vector3(x, y + 1.7, at)], 0.035, 7, LineParts.ZINC, true)
		g.tube([Vector3(x - 0.9, y + 0.1, at), Vector3(x, y + 1.3, at)], 0.025, 6, LineParts.ZINC)
	kit.of("paint").bevel(Vector3(x + 0.03, y + 0.35, z - wide / 2.0), Vector3(x + 0.11, y + 1.85, z + wide / 2.0), 0.02, Color(0.75, 0.76, 0.76))
	var face := Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(x + 0.113, y + 1.1, z))
	var b := kit.of("sign")
	plate(b, face, Vector2.ZERO, Vector2(wide - 0.1, 1.42), PAPER)
	var on := face.translated_local(Vector3(0, 0, 0.012))
	words(b, on, "bn%d" % id, Vector2(-wide * 0.27, 0.02), 1.0, PAPER, INK, wide * 0.36)
	emblem(b, on, Vector2(0, 0.0), 1.7, PAPER)
	words(b, on, "en%d" % id, Vector2(wide * 0.27, 0.0), 0.84, PAPER, INK, wide * 0.36)


## Busy interchange: twice the entrances, and large lit notices on both street fronts.
func _mirpur_10(kit: MeshKit) -> void:
	for right: bool in [false, true]:
		kit.at(side(right))
		_roof_letters(kit, 6, 0.0, 12.0)
		for i in 4:
			var z := -34.0 + i * 3.4 + (0.0 if i < 2 else 58.0)
			kit.of("paint").bevel(Vector3(6.72, -2.6, z - 1.5), Vector3(6.88, -1.05, z + 1.5), 0.02, Color(0.15, 0.16, 0.17))
			var u := Vector2((i % 2) * 0.5, floorf(i / 2.0) * 0.5)
			kit.of("poster").quad_uv(Vector3(6.885, -2.53, z + 1.42), Vector3(6.885, -1.12, z + 1.42), Vector3(6.885, -1.12, z - 1.42), Vector3(6.885, -2.53, z - 1.42), Color.WHITE,
					u + Vector2(0.002, 0.498), u + Vector2(0.002, 0.002), u + Vector2(0.498, 0.002), u + Vector2(0.498, 0.498))
		# Crowd rails that part the queues for the doors at the stairs.
		var r := kit.of("stainless")
		for z: float in [-9.9, -8.4, 8.4, 9.9]:
			r.tube([Vector3(3.8, FLOOR_Y, z), Vector3(3.8, FLOOR_Y + 1.0, z), Vector3(5.3, FLOOR_Y + 1.0, z), Vector3(5.3, FLOOR_Y, z)], 0.024, 8, Color.WHITE)
			r.tube([Vector3(3.8, FLOOR_Y + 0.5, z), Vector3(5.3, FLOOR_Y + 0.5, z)], 0.016, 7, Color.WHITE)
		# Vending machines.
		for z: float in [-18.0, -19.1]:
			kit.of("paint").bevel(Vector3(3.95 + 2.2, FLOOR_Y, z - 0.45), Vector3(6.3, FLOOR_Y + 1.85, z + 0.45), 0.02, Color(0.05, 0.38, 0.27))


## Government quarter: white sun fins with tall glass along the street fronts, and flags.
func _agargaon(kit: MeshKit) -> void:
	for right: bool in [false, true]:
		kit.at(side(right))
		var p := kit.of("paint")
		for bay in 12:
			var z0 := (bay - 6) * 10.0 + 0.6
			for i in 9:
				var z := z0 + i * 1.1
				p.bevel(Vector3(6.95, -5.2, z - 0.05), Vector3(7.35, 2.6, z + 0.05), 0.012, StationParts.WHITE)
		for y: float in [-5.25, -1.3, 2.55]:
			p.bevel(Vector3(6.70, y, -59.6), Vector3(7.40, y + 0.12, 59.6), 0.015, StationParts.WHITE)
		_roof_letters(kit, 9, 0.0, 12.0)
		if right:
			continue
		# Flagpoles on the pavement by the far entrance.
		for i in 3:
			var at := Vector3(ENTRY_X + 0.6, _ground, 24.0 + i * 3.0)
			kit.of("stainless").tube([at, at + Vector3(0, 9.0, 0)], 0.05, 9, Color.WHITE, true)
			kit.of("concrete").bevel(at - Vector3(0.4, 0, 0.4), at + Vector3(0.4, 0.35, 0.4), 0.03, StationParts.CONCRETE, "y")
			_flag(kit, at + Vector3(0, 8.2, 0))


## Flag of Bangladesh, 10 by 6, sewn in strips that wave.
func _flag(kit: MeshKit, at: Vector3) -> void:
	var c := kit.of("cable")
	const COLS := 30
	const ROWS := 18
	for i in COLS:
		for j in ROWS:
			var tone := Color(0.0, 0.42, 0.31)
			if Vector2((i + 0.5) / COLS * 10.0 - 4.5, (j + 0.5) / ROWS * 6.0 - 3.0).length() < 2.05:
				tone = Color(0.85, 0.10, 0.17)
			tone.a = 0.35 * pow((i + 0.5) / COLS, 1.5)
			var a := at + Vector3(0, j * 1.0 / ROWS, 0.05 + i * 1.66 / COLS)
			var up := Vector3(0, 1.0 / ROWS, 0)
			var on := Vector3(0, 0, 1.66 / COLS)
			c.quad(a, a + up, a + up + on, a + on, tone)
			c.quad(a + on, a + on + up, a + up, a, tone)


# --- Extras for the ULTRA level ---

func _add_ultra(node: Node3D) -> void:
	if RenderingServer.get_current_rendering_method() != "forward_plus":
		return  # that level needs a restart into this renderer
	var extras := Node3D.new()
	extras.name = "Ultra"
	extras.add_to_group("ultra_only")
	node.add_child(extras)
	var size := Vector3(StationParts.ROOF_EDGE * 2.0 + Track.TRACK_SPACING, 7.6, StationParts.HALF * 2.0)
	var middle := Vector3(Track.MIDDLE, FLOOR_Y + size.y / 2.0 - 0.1, 0)

	var probe := ReflectionProbe.new()
	probe.name = "Probe"
	probe.size = size
	probe.position = middle
	probe.box_projection = true
	probe.ambient_mode = ReflectionProbe.AMBIENT_DISABLED  # SDFGI knows better
	probe.enable_shadows = true
	probe.max_distance = 250.0
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	probe.add_to_group("station_mirror")  # WeatherSystem renews it at dusk
	extras.add_child(probe)

	var fog := FogVolume.new()
	fog.name = "Dust"
	fog.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
	fog.size = size
	fog.position = middle
	fog.material = _dust_material()
	extras.add_child(fog)

	var cookie: Texture2D = load("res://track/textures/cookie.webp")
	for right: bool in [false, true]:
		var s := side(right)
		for i in 7:
			var lamp := SpotLight3D.new()
			lamp.name = "Lamp"
			lamp.transform = s * Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), Vector3(4.0, 6.15, (i - 3) * 18.0 + 2.5))
			lamp.spot_range = 9.0
			lamp.spot_angle = 48.0
			lamp.spot_angle_attenuation = 0.8
			lamp.light_energy = 7.0
			lamp.light_color = Color(1.0, 0.95, 0.85)
			lamp.light_projector = cookie
			lamp.shadow_enabled = true  # Godot draws the projector picture only with shadows
			lamp.light_volumetric_fog_energy = 0.4
			lamp.distance_fade_enabled = true
			lamp.distance_fade_begin = 90.0
			lamp.distance_fade_shadow = 45.0
			lamp.distance_fade_length = 30.0
			extras.add_child(lamp)
	# The frosted roof strip spreads daylight over the tracks, more softly than SDFGI can.
	for i in 6:
		var glow := OmniLight3D.new()
		glow.name = "Skylight"
		glow.position = Vector3(Track.MIDDLE, 6.0, (i - 2.5) * 21.0)
		glow.omni_range = 17.0
		glow.omni_attenuation = 0.8
		glow.light_energy = 1.7
		glow.light_color = Color(0.86, 0.93, 1.0)
		glow.light_specular = 0.0
		glow.light_volumetric_fog_energy = 0.0
		glow.distance_fade_enabled = true
		glow.distance_fade_begin = 130.0
		glow.distance_fade_length = 60.0
		glow.add_to_group("roof_daylight")  # WeatherSystem dims it at night
		extras.add_child(glow)


func _dust_material() -> Material:
	const SHADER := "res://fx/dust_fog.gdshader"
	if _dust == null and ResourceLoader.exists(SHADER):
		var noise := FastNoiseLite.new()
		noise.seed = 6
		noise.frequency = 0.035
		noise.fractal_octaves = 3
		var texture := NoiseTexture3D.new()
		texture.width = 64
		texture.height = 64
		texture.depth = 64
		texture.seamless = true
		texture.noise = noise
		var material := ShaderMaterial.new()
		material.shader = load(SHADER)
		material.set_shader_parameter("noise", texture)
		_dust = material
	return _dust


# --- Nodes ---

func _many(node: Node3D, title: String, mesh: Mesh, at: Array[Transform3D], from: float, to: float) -> MultiMeshInstance3D:
	var part := Track.many(mesh, at)
	part.name = title
	Track.limit_range(part, to, from)
	node.add_child(part)
	return part


func _single(node: Node3D, title: String, mesh: Mesh, at: Transform3D, to: float) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.name = title
	part.mesh = mesh
	part.transform = at
	Track.limit_range(part, to)
	node.add_child(part, true)
	return part
