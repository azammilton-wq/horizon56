class_name Track
extends Node3D
## Builds everything along the line, and moves its screen doors and signals.
##
## Across the track, x = 0 is the centreline of the player's track, which is the left one
## of two. The other track is at x = TRACK_SPACING. Heights are measured from the rail top.
##
## Repeated pieces are made once (LineParts, StationParts) and drawn with MultiMesh. Every
## part has a visibility range, with a simple version further away.

const TRACK_SPACING := 4.4
const MIDDLE := TRACK_SPACING / 2.0
const RAIL_X := 0.7525  # rail from the track centreline; 1.435 m between the inner faces

const CHUNK_M := 75.0
## Four chunks are one block. Simple pieces far away and the deck itself are drawn by the
## block, because every piece costs the phone a draw call.
const BLOCK_CHUNKS := 4
## Piers, overhead line supports and wires are drawn in groups this long.
const GROUP_M := 150.0
const RING_M := 5.0
## The line is drawn past both ends of the driven track. The start puts every platform on
## the 2.5 m grid of the track pieces.
const START_M := -749.5
const AFTER_M := 750.0
const PIER_EVERY_M := 30.0
const POLE_EVERY_M := 37.5
const SLEEPER_EVERY_M := 0.625

## Each part disappears at this distance from its centre.
const STRUCTURE_RANGE := 1300.0
const NEAR_RANGE := 170.0
const CLIP_RANGE := 95.0
const DETAIL_RANGE := 520.0
## Groups are measured from their middle, so they reach further by half their length.
const GROUP_RANGE := DETAIL_RANGE + GROUP_M / 2.0
const FINE_RANGE := 70.0
const CLIP_FINE_RANGE := 40.0
const PIER_FINE_RANGE := 300.0
const POLE_FINE_RANGE := 200.0
## From here a whole block of simple pieces is one mesh. Every chunk in it is then beyond
## NEAR_RANGE.
const BLOCK_RANGE := 300.0

const BASE_Y := -0.28  # track slab
const PARAPET_Y := 0.75
const DECK_LEFT := -2.75
const DECK_RIGHT := TRACK_SPACING - DECK_LEFT
const GIRDER_Y := -2.3
const GIRDER_HALF := 1.75
const CONTACT_WIRE_Y := 5.0
const CARRIER_WIRE_Y := 5.9
const CARRIER_SAG := 0.42
const SIGN_X := -2.3  # signals and boards beside the player's track
## Signals, boards and marks for the other direction show only their backs southbound.
const BACK_RANGE := 260.0

## The Diabari depot lies at ground level north-west of Uttara North. One track climbs out
## of it and splits: the lead crosses to the player's track north of the station, and the
## branch runs beside the station on its own viaduct and joins the other track south of it.
const DEPOT_X := 14.8
const DEPOT_HALF := 2.75
const YARD_X := 62.0  # the depot's exit track, right of the player's track
const YARD_Y := 0.6  # rail top in the depot
const YARD_M := -590.0  # the climb starts here
const SPLIT_M := -330.0  # at full height; lead and branch part here
const LEAD_END_M := 20.0  # from here on the lead is the player's track
const DEPOT_JOIN_FROM_M := 230.5
const DEPOT_JOIN_TO_M := 390.5

const WIRE := Color(0.30, 0.19, 0.13)
const ROAD := Color(0.27, 0.27, 0.28)
const BLACK := Color(0.05, 0.05, 0.06)
const WHITE := Color(0.95, 0.95, 0.93)
const RED := Color(0.85, 0.08, 0.07)
const YELLOW := Color(0.98, 0.78, 0.08)

enum Aspect { GREEN, YELLOW, RED }
const LAMPS: Array[Color] = [Color(0.02, 1.0, 0.36), Color(1.0, 0.62, 0.0), Color(1.0, 0.03, 0.02)]

## Routes, blocks and signals of the whole railway. Made by build().
var map: LineMap
## Signals beside the player's track southbound: at_m, aspect, proceed (not red), and
## station, the index of the station that a departure signal belongs to, or -1.
var signals: Array[Dictionary] = []
## Every signal of both directions, turnbacks and depot, by its id in LineMap: aspect,
## proceed, frame (the foot of the post, -Z the way of the train) and lamp (the lit one).
## The first ones are those of `signals`.
var all_signals: Array[Dictionary] = []
## Grows with every change of an aspect, so that others need not compare all signals.
var aspect_changes := 0
## A signal held at red, as a chainage (TripEvents.red_signal_m()), or -1 for none. The
## signal nearest to it shows red and the one before it yellow. main sets it.
var held_signal_m := -1.0

var _route: RouteData
var _stations: Array[Node3D] = []
var _open_station := -1
var _open_fraction := 0.0
var _doors_shown := {}
var _lamps: MultiMesh
var _stop_marker: ArrayMesh
var _long_section: ArrayMesh


func build(route: RouteData, with_ground: bool = true) -> void:
	var old := get_children()
	old.reverse()  # far pieces go before the block that hides them
	for child in old:
		remove_child(child)
		child.queue_free()
	_route = route
	_stations.clear()
	_open_station = -1
	_open_fraction = 0.0
	_doors_shown.clear()
	map = LineMap.new(route)
	_place_signals()

	if with_ground:
		_add_ground()
	_add_line()
	_add_overhead()
	_add_depot_branch()
	_add_lead()
	_add_points()
	_add_signs()
	var builder := StationBuilder.new(route)
	for i in route.stations.size():
		var station := builder.build(i)
		add_child(station)
		_stations.append(station)


## Moves the screen doors beside the train and sets the signals. Call it every frame.
func update_from(sim: TrainSim) -> void:
	var at := _station_at(sim.position_m)
	if at != _open_station and _open_station >= 0:
		StationBuilder.set_doors(_stations[_open_station], 0.0)
		_open_fraction = 0.0
	if at >= 0 and (at != _open_station or sim.door_fraction != _open_fraction):
		StationBuilder.set_doors(_stations[at], sim.door_fraction)
		_open_fraction = sim.door_fraction
	_open_station = at
	_update_signals(sim)


## Sets the screen doors of one platform. Several platforms can be open at once. Station
## counts from 0 at Uttara North. Use this or update_from(), not both.
func set_platform_doors(station: int, northbound: bool, fraction: float) -> void:
	var key := station * 2 + int(northbound)
	if station < 0 or station >= _stations.size() or _doors_shown.get(key, 0.0) == fraction:
		return
	_doors_shown[key] = fraction
	StationBuilder.set_doors(_stations[station], fraction, northbound)


## Shows the minutes to the next trains on the platform displays. Station counts from 0 at
## Uttara North. The first number is the upper line; 0 or less reads "Due", and a missing
## one leaves its line empty. Until the first call the displays show 4 min and 7 min.
func set_next_trains(station: int, northbound: bool, minutes: PackedInt32Array) -> void:
	if station >= 0 and station < _stations.size():
		StationBuilder.set_times(_stations[station], northbound, minutes)


## Shows the given aspects: signal id to Aspect. Signals that are not named stay as they are.
func set_aspects(aspects: Dictionary) -> void:
	for id: int in aspects:
		_set_aspect(id, aspects[id])


func _set_aspect(id: int, aspect: int) -> void:
	var item := all_signals[id]
	if aspect != item.aspect:
		item.aspect = aspect
		aspect_changes += 1
		item.proceed = aspect != Aspect.RED
		_show_lamp(id)


## The station whose platform the train front is at, or -1.
func _station_at(m: float) -> int:
	for i in _route.stations.size():
		if m > _route.stations[i].platform_start_m and m <= _route.stations[i].platform_end_m + 5.0:
			return i
	return -1


## Shows a mesh between `from` and `distance` metres away.
static func limit_range(node: GeometryInstance3D, distance: float, from := 0.0) -> void:
	node.visibility_range_end = distance
	node.visibility_range_begin = from


static func many(mesh: Mesh, at: Array[Transform3D], colors: Array[Color] = []) -> MultiMeshInstance3D:
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.use_colors = not colors.is_empty()
	multi.mesh = mesh
	multi.instance_count = at.size()
	for i in at.size():
		multi.set_instance_transform(i, at[i])
		if multi.use_colors:
			multi.set_instance_color(i, colors[i])
	var node := MultiMeshInstance3D.new()
	node.multimesh = multi
	node.set_meta("at", at)  # headless tests cannot read a MultiMesh back
	return node


# --- Signals ---

func _place_signals() -> void:
	signals.clear()
	all_signals.clear()
	for leg: int in LineMap.Leg.values():
		for item in map.signals(leg):
			if int(item.id) < all_signals.size():
				continue  # another leg passes it too
			# The line shows the way ahead free, and platforms, points and depot held.
			var free: bool = leg == LineMap.Leg.SOUTH and item.station < 0
			item.aspect = Aspect.GREEN if free else Aspect.RED
			item.proceed = free
			item.leg = leg
			item.frame = map.route(leg).transform_at(item.at_m).translated_local(Vector3(SIGN_X, 0, 0))
			item.lamp = _lamp_at(item)
			all_signals.append(item)
			if leg == LineMap.Leg.SOUTH:
				signals.append(item)


## Red behind the train front. A departure signal stays red until its station has been
## served and the train doors are closed. The last one before a red signal shows yellow.
func _update_signals(sim: TrainSim) -> void:
	var next_is_red := true
	var held := _signal_near(held_signal_m)
	for i in range(signals.size() - 1, -1, -1):
		var item := signals[i]
		var red: bool = item.at_m < sim.position_m
		if item.station >= 0:
			red = red or item.station == signals[-1].station or sim.next_station <= item.station \
					or sim.doors != TrainSim.Doors.CLOSED
		red = red or i == held
		var warns: bool = next_is_red and (item.station < 0 or i == held - 1)
		var aspect := Aspect.RED if red else Aspect.YELLOW if warns else Aspect.GREEN
		next_is_red = red
		_set_aspect(item.id, aspect)


## The index of the signal nearest to chainage m, or -2 when m is negative.
func _signal_near(m: float) -> int:
	var best := -2
	if m < 0.0:
		return best
	for i in signals.size():
		if best < 0 or absf(signals[i].at_m - m) < absf(signals[best].at_m - m):
			best = i
	return best


func _lamp_at(item: Dictionary) -> Transform3D:
	return (item.frame as Transform3D).translated_local(Vector3(0, LineParts.lamp_height(item.aspect), 0))


func _show_lamp(id: int) -> void:
	var item := all_signals[id]
	item.lamp = _lamp_at(item)
	_lamps.set_instance_transform(id, item.lamp)
	_lamps.set_instance_color(id, LAMPS[item.aspect])


# --- Viaduct ---

func _add_line() -> void:
	var wall_turn := StationBuilder.side(true) * Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)
	var near := {"Track": LineParts.track_module(), "TrackPlain": LineParts.track_module(false)}
	var near_mid := {"Track": LineParts.track_module(true, false), "TrackPlain": LineParts.track_module(false, false)}
	var far := {"Section": LineParts.section_far(), "Track": LineParts.track_module_far(),
			"TrackPlain": LineParts.track_module_far(false), "Walls": LineParts.wall_module_far()}
	_long_section = LineParts.section_far(3)
	var wall := LineParts.wall_module()
	var wall_mid := LineParts.wall_module(false)
	var clips := LineParts.clips()
	var clips_far := LineParts.clips_far()
	var step := LineParts.MODULE_M
	var chunks := ceili((_route.total_length + AFTER_M - 1.0 - START_M) / CHUNK_M)
	for first in range(0, chunks, BLOCK_CHUNKS):
		var last := mini(first + BLOCK_CHUNKS, chunks)
		var parts: Array[Dictionary] = []
		var whole := {}
		for chunk in range(first, last):
			var start := START_M + chunk * CHUNK_M
			var title := "%d" % roundi(start)
			var tracks := {"Track": [] as Array[Transform3D], "TrackPlain": [] as Array[Transform3D]}
			var simple := {}
			for kind: String in far:
				simple[kind] = [] as Array[Transform3D]
			var walls: Array[Transform3D] = []
			var all: Array[Transform3D] = []
			for i in roundi(CHUNK_M / step):
				var m := start + (i + 0.5) * step
				var frame := _route.transform_at(m)
				var kind := "TrackPlain" if _tracks_cross(m) else "Track"
				all.append(frame)
				tracks[kind].append(frame)
				var left := not _near_platform(m, 0.0)
				var right := left and not (m > _depot_open_m() and m < DEPOT_JOIN_TO_M) and not _lead_crosses_wall(m)
				if left:
					walls.append(frame)
				if right:
					walls.append(frame * wall_turn)
				if left and right and kind == "Track":
					simple.Section.append(frame)
					continue
				simple[kind].append(frame)
				if left:
					simple.Walls.append(frame)
				if right:
					simple.Walls.append(frame * wall_turn)
			for kind: String in tracks:
				_add_lods(kind + title, [[near[kind], 0.0, FINE_RANGE], [near_mid[kind], FINE_RANGE, NEAR_RANGE]], tracks[kind])
			_add_lods("Walls" + title, [[wall, 0.0, FINE_RANGE], [wall_mid, FINE_RANGE, NEAR_RANGE]], walls)
			# In thirds, so that few of the fine clips are drawn.
			for third in 3:
				_add_lods("Clips%s_%d" % [title, third], [[clips, 0.0, CLIP_FINE_RANGE], [clips_far, CLIP_FINE_RANGE, CLIP_RANGE + CHUNK_M / 3.0]],
						all.slice(third * 10, third * 10 + 10))
			simple.title = title
			parts.append(simple)
		_add_far_block(far, parts)
		var from := START_M + first * CHUNK_M
		var to := START_M + last * CHUNK_M
		var middle := _route.transform_at((from + to) / 2.0).origin
		var kit := MeshKit.new(middle)
		var rings := _rings(from, to)
		var slab := [Vector2(DECK_LEFT, BASE_Y), Vector2(DECK_RIGHT, BASE_Y), Color(0.80, 0.79, 0.76, 0.9)]
		kit.of("concrete").sweep(rings, [slab] + LineParts.girder_strips(MIDDLE, DECK_RIGHT - MIDDLE, GIRDER_HALF), from)
		for centre: float in [0.0, TRACK_SPACING]:
			kit.of("rust").sweep(rings, LineParts.rail_strips(centre), from)
			kit.of("rail").sweep(rings, LineParts.rail_head_strips(centre), from)
		_add_mesh("Line%d" % roundi(from), kit.mesh(), middle, STRUCTURE_RANGE)
	var at: Array[Transform3D] = []
	var m := ceilf(START_M / PIER_EVERY_M) * PIER_EVERY_M
	while m < _route.total_length + AFTER_M:
		at.append(_route.transform_at(m))
		m += PIER_EVERY_M
	_add_piers("Pier", at, MIDDLE, 2.35,
			LineParts.span_joint(MIDDLE, DECK_RIGHT - MIDDLE, GIRDER_HALF, 2.35))


## The simple pieces of a block: chunk by chunk between NEAR_RANGE and BLOCK_RANGE, as one
## beyond. `parts` holds, for each chunk, the places of every kind of piece.
func _add_far_block(meshes: Dictionary, parts: Array[Dictionary]) -> void:
	var box := AABB()
	var lists := {}
	for kind: String in meshes:
		var places: Array[Transform3D] = []
		for part in parts:
			places.append_array(part[kind])
		if not places.is_empty():
			lists[kind] = places
			var more := _box_of(meshes[kind], places)
			box = more if box.size == Vector3.ZERO else box.merge(more)
	# Whole chunks of open line get pieces of three modules, a third of the triangles.
	if lists.has("Section"):
		var long: Array[Transform3D] = []
		var rest: Array[Transform3D] = []
		for part in parts:
			var all: Array[Transform3D] = part.Section
			if all.size() == roundi(CHUNK_M / LineParts.MODULE_M):
				for i in range(1, all.size(), 3):
					long.append(all[i])
			else:
				rest.append_array(all)
		lists.Section = rest
		lists.SectionLong = long
	var title: String = parts[0].title
	var parent := ""
	for kind: String in lists:
		if lists[kind].is_empty():
			continue
		# The same box for all, so that they come and go together.
		var node := _add_lod(kind + "Block" + title, _long_section if kind == "SectionLong" else meshes[kind], lists[kind], box, BLOCK_RANGE, STRUCTURE_RANGE)
		if parent == "":
			parent = "../" + node.name
	for part in parts:
		for kind: String in meshes:
			if not part[kind].is_empty():
				var node := _add_lod(kind + "Far" + String(part.title), meshes[kind], part[kind], _box_of(meshes[kind], part[kind]), NEAR_RANGE, STRUCTURE_RANGE)
				node.visibility_parent = parent  # hides it while the block is shown


## The same pieces in versions for different distances: [mesh, from, to] each.
func _add_lods(title: String, versions: Array, at: Array[Transform3D]) -> void:
	if at.is_empty():
		return
	var box := _box_of(versions[0][0], at)
	for i in versions.size():
		_add_lod(title if i == 0 else "%s_%d" % [title, i], versions[i][0], at, box, versions[i][1], versions[i][2])


func _add_lod(title: String, mesh: Mesh, at: Array[Transform3D], box: AABB, from: float, to: float) -> MultiMeshInstance3D:
	var middle := box.get_center()
	var local: Array[Transform3D] = []
	for frame in at:
		local.append(Transform3D(frame.basis, frame.origin - middle))
	var node := many(mesh, local)
	node.name = title
	node.position = middle
	node.custom_aabb = AABB(box.position - middle, box.size)
	limit_range(node, to, from)
	if from > 0.0:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node


static func _box_of(mesh: Mesh, at: Array[Transform3D]) -> AABB:
	var one := mesh.get_aabb()
	var box := at[0] * one
	for i in range(1, at.size()):
		box = box.merge(at[i] * one)
	return box


## Pieces that stand far apart, in groups of GROUP_M along the line.
func _add_groups(title: String, versions: Array, at: Array[Transform3D]) -> void:
	var from := 0
	for i in range(1, at.size() + 1):
		if i == at.size() or at[i].origin.distance_to(at[from].origin) > GROUP_M - 1.0:
			_add_lods("%s%d" % [title, from], versions, at.slice(from, i))
			from = i


## Piers to the horizon, and the dark gaps and bearings on them while they can be seen.
func _add_piers(title: String, at: Array[Transform3D], middle: float, head: float, dark: Mesh) -> void:
	_add_groups(title, [[LineParts.pier(-_route.rail_height, middle, head), 0.0, PIER_FINE_RANGE],
			[LineParts.pier(-_route.rail_height, middle, head, false), PIER_FINE_RANGE, STRUCTURE_RANGE + GROUP_M / 2.0]], at)
	_add_groups(title + "Dark", [[dark, 0.0, GROUP_RANGE]], at)


## Track transforms for sweeping: every RING_M in curves, only the ends of straight parts.
func _rings(from_m: float, to_m: float) -> Array[Transform3D]:
	var list: Array[Transform3D] = [_route.transform_at(from_m)]
	var m := from_m + RING_M
	while m < to_m - 0.01:
		if absf(_route.curvature_at(m - RING_M)) + absf(_route.curvature_at(m)) \
				+ absf(_route.curvature_at(m + RING_M)) > 1e-7:
			list.append(_route.transform_at(m))
		m += RING_M
	list.append(_route.transform_at(to_m))
	return list


func _near_platform(m: float, margin: float) -> bool:
	for station in _route.stations:
		if m > station.platform_start_m - margin and m < station.platform_end_m + margin:
			return true
	return false


# --- Overhead line ---

func _add_overhead() -> void:
	var portals: Array[Transform3D] = []
	var hangers: Array[Transform3D] = []
	var spans: Array[Array] = []
	var m := ceilf(START_M / POLE_EVERY_M) * POLE_EVERY_M
	while m < _route.total_length + AFTER_M - POLE_EVERY_M:
		var indoors := _near_platform(m, 2.0)
		# Where the depot branch runs through the place of the right post, the frame spans
		# it too and stands on the branch's outer parapet.
		var past := depot_offset(m) - (TRACK_SPACING - LineParts.POST_X)
		if indoors:
			hangers.append(_route.transform_at(m))
		elif m > DEPOT_JOIN_FROM_M and absf(past) < 2.2:
			var wide: Array[Transform3D] = [_route.transform_at(m)]
			_add_lods("PoleWide", [[LineParts.portal(past - LineParts.POST_X), 0.0, POLE_FINE_RANGE],
					[LineParts.portal(past - LineParts.POST_X, false), POLE_FINE_RANGE, DETAIL_RANGE]], wide)
		else:
			portals.append(_route.transform_at(m))
		var outdoors := not indoors and not _near_platform(m + POLE_EVERY_M, 2.0)
		var wires: Array = [[0.0, 0], [TRACK_SPACING, 0]]
		if outdoors:
			wires += [[LineParts.POST_X - 0.32, 1], [TRACK_SPACING - LineParts.POST_X + 0.32, 1]]
		spans.append([m, m + POLE_EVERY_M, wires])
		m += POLE_EVERY_M
	var top := StationParts.chord_y(StationParts.MID) + 0.1
	_add_groups("Pole", [[LineParts.portal(), 0.0, POLE_FINE_RANGE], [LineParts.portal(0.0, false), POLE_FINE_RANGE, GROUP_RANGE]], portals)
	_add_groups("Hanger", [[LineParts.roof_hanger(top), 0.0, POLE_FINE_RANGE],
			[LineParts.roof_hanger(top, false), POLE_FINE_RANGE, GROUP_RANGE]], hangers)
	_add_wires("Wires", spans, func(at: float) -> Transform3D: return _route.transform_at(at))


## Contact and carrier wires of both tracks between supports, with droppers, and the
## return cables on the outside of the posts. `spans` holds [from_m, to_m, wires], and
## wires holds [side, 0 track or 1 return]. Four spans are one mesh.
func _add_wires(title: String, spans: Array[Array], place: Callable) -> void:
	for first in range(0, spans.size(), 4):
		var part := spans.slice(first, first + 4)
		var origin: Vector3 = place.call((part[0][0] + part[-1][1]) / 2.0).origin
		var kit := MeshKit.new(origin)
		for span: Array in part:
			_wire_span(kit.of("cable"), span[0], span[1], span[2], place)
		var node := _add_mesh("%s%d" % [title, roundi(part[0][0])], kit.mesh(), origin, DETAIL_RANGE + (part[-1][1] - part[0][0]) / 2.0)
		node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED


func _wire_span(wire: MeshBatch, from_m: float, to_m: float, wires: Array, place: Callable) -> void:
	const PARTS := 8
	for item: Array in wires:
		var contact: Array[Vector3] = []
		var carrier: Array[Vector3] = []
		for i in PARTS + 1:
			var t := float(i) / PARTS
			var frame: Transform3D = place.call(lerpf(from_m, to_m, t))
			var sag := 4.0 * t * (1.0 - t)
			if item[1] == 1:
				carrier.append(frame * Vector3(item[0], 5.86 - sag * 0.75, 0))
				continue
			contact.append(frame * Vector3(item[0], CONTACT_WIRE_Y + 0.008, 0))
			carrier.append(frame * Vector3(item[0], CARRIER_WIRE_Y - sag * CARRIER_SAG, 0))
			if i > 0 and i < PARTS:
				_wire(wire, [contact[-1], carrier[-1]], 0.005, WIRE, [0.0, 0.0])
		var still: Array[float] = []
		var swing: Array[float] = []
		for i in PARTS + 1:
			var t := float(i) / PARTS
			still.append(0.0)
			swing.append(4.0 * t * (1.0 - t) * (0.30 if item[1] == 1 else 0.03))
		if item[1] == 0:
			_wire(wire, contact, 0.010, WIRE, still)
			_wire(wire, carrier, 0.011, WIRE, swing)
		else:
			_wire(wire, carrier, 0.016, Color(0.09, 0.09, 0.1), swing)


## A thin tube whose points move with the wind by `sway` metres.
func _wire(batch: MeshBatch, path: Array[Vector3], radius: float, color: Color, sway: Array[float]) -> void:
	for i in path.size() - 1:
		var along := (path[i + 1] - path[i]).normalized()
		var side := along.cross(Vector3.UP if absf(along.y) < 0.9 else Vector3.RIGHT).normalized()
		var up := side.cross(along)
		for k in 4:
			var a := side * cos(TAU * k / 4.0) + up * sin(TAU * k / 4.0)
			var b := side * cos(TAU * (k + 1) / 4.0) + up * sin(TAU * (k + 1) / 4.0)
			var near := Color(color, sway[i])
			var far := Color(color, sway[i + 1])
			batch.corners([path[i] + a * radius, path[i] + b * radius, path[i + 1] + b * radius, path[i + 1] + a * radius],
					[a, b, b, a], [near, near, far, far], [Vector2.ZERO, Vector2(0, 1), Vector2(1, 1), Vector2(1, 0)])


# --- Depot branch ---

## Distance of the depot branch to the right of the player's track.
static func depot_offset(m: float) -> float:
	if m < 0.0:
		return lerpf(YARD_X, DEPOT_X, smoothstep(SPLIT_M, 0.0, m))
	return lerpf(DEPOT_X, TRACK_SPACING, smoothstep(DEPOT_JOIN_FROM_M, DEPOT_JOIN_TO_M, m))


## Distance of the lead track to the right of the player's track.
static func lead_offset(m: float) -> float:
	return YARD_X * (1.0 - smoothstep(SPLIT_M, LEAD_END_M, m))


## Rail height of the depot tracks: ground level in the yard, then a climb to the viaduct.
static func depot_height(route: RouteData, m: float) -> float:
	return lerpf(YARD_Y, route.rail_height, smoothstep(YARD_M, SPLIT_M, m))


## Rail top on the depot branch beside chainage m, with -Z along it.
static func depot_transform_at(route: RouteData, m: float) -> Transform3D:
	return _beside(route, m, depot_offset(m), (depot_offset(m + 0.5) - depot_offset(m - 0.5)))


## Rail top on the lead track beside chainage m, with -Z along it.
static func lead_transform_at(route: RouteData, m: float) -> Transform3D:
	return _beside(route, m, lead_offset(m), (lead_offset(m + 0.5) - lead_offset(m - 0.5)))


static func _beside(route: RouteData, m: float, side: float, slope: float) -> Transform3D:
	var at := route.transform_at(m)
	var rise := depot_height(route, m + 0.5) - depot_height(route, m - 0.5)
	var basis := at.basis * Basis(Vector3.UP, -atan(slope)) * Basis(Vector3.RIGHT, atan(rise / sqrt(1.0 + slope * slope)))
	return Transform3D(basis, at * Vector3(side, depot_height(route, m) - route.rail_height, 0.0))


## Where the lead passes through the right-hand parapet of the line.
static func _lead_crosses_wall(m: float) -> bool:
	var x := lead_offset(m)
	return m < LEAD_END_M and x > TRACK_SPACING - 0.5 and x < DECK_RIGHT + 3.5


## The part of the lead between the depot branch and the line.
func _add_lead() -> void:
	var sleeper := _sleeper_mesh()
	var sleeper_mid := _sleeper_mesh(false)
	var wall := LineParts.wall_module()
	var wall_mid := LineParts.wall_module(false)
	var wall_far := LineParts.wall_module_far()
	var start := SPLIT_M
	while start < LEAD_END_M - 0.01:
		var end := minf(start + 70.0, LEAD_END_M)
		var middle := lead_transform_at(_route, (start + end) / 2.0).origin
		var kit := MeshKit.new(middle)
		var rings: Array[Transform3D] = []
		var m := start
		while m < end - 0.01:
			rings.append(lead_transform_at(_route, m))
			m += RING_M
		rings.append(lead_transform_at(_route, end))
		# Just under the decks that it joins, so that the two never flicker.
		var strips := LineParts.girder_strips(0.0, 2.2, 0.9)
		for strip: Array in strips:
			strip[0].y -= 0.026
			strip[1].y -= 0.026
		var slab := [Vector2(-2.2, BASE_Y - 0.026), Vector2(2.2, BASE_Y - 0.026), LineParts.CONCRETE_LOW]
		kit.of("concrete").sweep(rings, [slab] + strips, start)
		kit.of("rust").sweep(rings, LineParts.rail_strips(0.0), start)
		kit.of("rail").sweep(rings, LineParts.rail_head_strips(0.0), start)
		var title := "%d" % roundi(start)
		_add_mesh("Lead" + title, kit.mesh(), middle, STRUCTURE_RANGE)
		var sleepers: Array[Transform3D] = []
		for i in roundi((end - start) / SLEEPER_EVERY_M):
			var at := start + (i + 0.5) * SLEEPER_EVERY_M
			# Only where it has left the other tracks' sleepers behind.
			if lead_offset(at) > TRACK_SPACING + 2.4 and depot_offset(at) - lead_offset(at) > 2.4:
				var frame := lead_transform_at(_route, at)
				sleepers.append(frame)
		if not sleepers.is_empty():
			_add_lods("LeadSleepers" + title, [[sleeper, 0.0, FINE_RANGE], [sleeper_mid, FINE_RANGE, NEAR_RANGE + 60.0]], sleepers)
		var walls: Array[Transform3D] = []
		for i in roundi((end - start) / LineParts.MODULE_M):
			var at := start + (i + 0.5) * LineParts.MODULE_M
			if lead_offset(at) < DECK_RIGHT + 3.5 or depot_offset(at) - lead_offset(at) < 5.5:
				continue
			var frame := lead_transform_at(_route, at)
			walls.append(frame * Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO))
			walls.append(frame)
		if not walls.is_empty():
			_add_lods("LeadWalls" + title, [[wall, 0.0, FINE_RANGE], [wall_mid, FINE_RANGE, NEAR_RANGE], [wall_far, NEAR_RANGE, STRUCTURE_RANGE]], walls)
		start = end
	var piers: Array[Transform3D] = []
	var p := SPLIT_M + 20.0
	while p < -45.0:
		if lead_offset(p) > DECK_RIGHT + 2.0 and depot_offset(p) - lead_offset(p) > 4.0:
			piers.append(lead_transform_at(_route, p))
		p += PIER_EVERY_M
	_add_piers("LeadPier", piers, 0.0, 1.55, LineParts.bearings(0.0, 1.55))
	var m := SPLIT_M
	var place := func(at: float) -> Transform3D: return lead_transform_at(_route, at)
	var spans: Array[Array] = []
	while m < LEAD_END_M - 1.0:
		spans.append([m, minf(m + 35.0, LEAD_END_M), [[0.0, 0]]])
		m += 35.0
	_add_wires("LeadWires", spans, place)


## Where the two decks meet, on the track grid.
static func _depot_open_m() -> float:
	var m := DEPOT_JOIN_FROM_M
	while depot_offset(m) - DEPOT_HALF > DECK_RIGHT + 0.02:
		m += LineParts.MODULE_M
	return m


static func _sleeper_mesh(fine := true) -> ArrayMesh:
	var sleeper := MeshKit.new()
	if not fine:
		sleeper.of("concrete").box(Vector3(-1.2, -0.30, -0.12), Vector3(1.2, -0.146, 0.12), LineParts.CONCRETE, "y")
		for x: float in [-RAIL_X, RAIL_X]:
			sleeper.of("rust").box(Vector3(x - 0.135, -0.146, -0.05), Vector3(x + 0.135, -0.105, 0.05), Color.WHITE, "y")
		return sleeper.mesh()
	sleeper.of("concrete").bevel(Vector3(-1.2, -0.30, -0.12), Vector3(1.2, -0.146, 0.12), 0.025, LineParts.CONCRETE, "y")
	for x: float in [-RAIL_X, RAIL_X]:
		for out: float in [-1.0, 1.0]:
			sleeper.of("rust").bevel(Vector3(x + out * 0.10 - 0.035, -0.146, -0.05), Vector3(x + out * 0.10 + 0.035, -0.105, 0.05), 0.01, Color.WHITE, "y")
	return sleeper.mesh()


func _add_depot_branch() -> void:
	var open := _depot_open_m()
	var sleeper_mesh := _sleeper_mesh()
	var sleeper_mid := _sleeper_mesh(false)
	var wall := LineParts.wall_module()
	var wall_mid := LineParts.wall_module(false)
	var wall_far := LineParts.wall_module_far()
	var start := START_M
	while start < DEPOT_JOIN_TO_M:
		var end := minf(start + CHUNK_M, DEPOT_JOIN_TO_M)
		var middle := depot_transform_at(_route, (start + end) / 2.0).origin
		var kit := MeshKit.new(middle)
		var rings: Array[Transform3D] = []
		var m := start
		while m < end - 0.01:
			rings.append(depot_transform_at(_route, m))
			m += RING_M
		rings.append(depot_transform_at(_route, end))
		var strips := LineParts.girder_strips(0.0, DEPOT_HALF, 1.0)
		for strip: Array in strips:  # just under the main deck where they overlap
			strip[0].y -= 0.012
			strip[1].y -= 0.012
		var slab := [Vector2(-DEPOT_HALF, BASE_Y - 0.012), Vector2(DEPOT_HALF, BASE_Y - 0.012), LineParts.CONCRETE_LOW]
		kit.of("concrete").sweep(rings, [slab] + strips, start)
		var titles := "%d" % roundi(start)
		if start < open:
			var stones: Array[Transform3D] = []
			for ring in rings:
				if stones.size() * RING_M + start <= open + 0.1:
					stones.append(ring)
			if stones.size() > 1:
				kit.of("ballast").sweep(stones, [[Vector2(-2.05, BASE_Y), Vector2(-1.55, -0.175), Color.WHITE],
						[Vector2(-1.55, -0.175), Vector2(1.55, -0.175), Color.WHITE],
						[Vector2(1.55, -0.175), Vector2(2.05, BASE_Y), Color.WHITE]], start)
			var sleepers: Array[Transform3D] = []
			for i in roundi((minf(end, open) - start) / SLEEPER_EVERY_M):
				var frame := depot_transform_at(_route, start + (i + 0.5) * SLEEPER_EVERY_M)
				sleepers.append(frame)
			if not sleepers.is_empty():
				_add_lods("DepotSleepers" + titles, [[sleeper_mesh, 0.0, FINE_RANGE], [sleeper_mid, FINE_RANGE, NEAR_RANGE + 60.0]], sleepers)
		var tracks: Array[Transform3D] = []
		for ring_m in rings.size():
			if depot_offset(start + ring_m * RING_M) - TRACK_SPACING > 0.09:
				tracks.append(rings[ring_m])
		if tracks.size() > 1:
			kit.of("rust").sweep(tracks, LineParts.rail_strips(0.0), start)
			kit.of("rail").sweep(tracks, LineParts.rail_head_strips(0.0), start)
		_add_mesh("Depot" + titles, kit.mesh(), middle, STRUCTURE_RANGE)
		var walls: Array[Transform3D] = []
		for i in roundi((end - start) / LineParts.MODULE_M):
			var at := start + (i + 0.5) * LineParts.MODULE_M
			var frame := depot_transform_at(_route, at)
			if depot_height(_route, at) < 2.0:
				continue
			walls.append(frame * Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO))
			if at < open and not (at > SPLIT_M and depot_offset(at) - lead_offset(at) < 5.5):
				walls.append(frame)
		if walls.is_empty():
			start = end
			continue
		_add_lods("DepotWalls" + titles, [[wall, 0.0, FINE_RANGE], [wall_mid, FINE_RANGE, NEAR_RANGE], [wall_far, NEAR_RANGE, STRUCTURE_RANGE]], walls)
		start = end
	var piers: Array[Transform3D] = []
	var m := START_M + 15.0
	while m < DEPOT_JOIN_TO_M - 60.0:
		var tall := depot_height(_route, m)
		if tall > 3.0:
			var frame := depot_transform_at(_route, m)
			frame.basis = Basis(Vector3.UP, atan2(frame.basis.z.x, frame.basis.z.z)).scaled_local(Vector3(1, tall / _route.rail_height, 1))
			piers.append(frame)
		m += PIER_EVERY_M
	_add_piers("DepotPier", piers, 0.0, 1.55, LineParts.bearings(0.0, 1.55))
	var masts: Array[Transform3D] = []
	var spans: Array[Array] = []
	m = ceilf(START_M / POLE_EVERY_M) * POLE_EVERY_M + 12.5
	var place := func(at: float) -> Transform3D: return depot_transform_at(_route, at)
	while m < DEPOT_JOIN_TO_M - 5.0:
		if m < DEPOT_JOIN_TO_M - 40.0 and not (m > SPLIT_M and depot_offset(m) - lead_offset(m) < 8.0):
			masts.append(place.call(m))
		spans.append([m, minf(m + POLE_EVERY_M, DEPOT_JOIN_TO_M), [[0.0, 0]]])
		m += POLE_EVERY_M
	_add_wires("DepotWires", spans, place)
	_add_groups("DepotMast", [[LineParts.mast(), 0.0, POLE_FINE_RANGE], [LineParts.mast(false), POLE_FINE_RANGE, GROUP_RANGE]], masts)


# --- Points and turnbacks ---

## Where another track runs across the line, so that there is no room for guard blocks.
func _tracks_cross(m: float) -> bool:
	var south := LineMap.south_points_from(_route)
	return (m > south and m < south + LineMap.POINTS_M) or (m > LineMap.NORTH_POINTS_FROM and m < 20.5)


## The two crossovers, and a buffer stop at the end of each turnback.
func _add_points() -> void:
	for cross: Array in [["South", LineMap.Leg.CROSS_SOUTH, LineMap.south_points_from(_route)],
			["North", LineMap.Leg.CROSS_NORTH, LineMap.NORTH_POINTS_FROM]]:
		var path := map.route(cross[1]) as LegRoute
		var place := func(m: float) -> Transform3D: return path.transform_at(path.chainage(m))
		var from: float = cross[2]
		var middle: Vector3 = place.call(from + LineMap.POINTS_M / 2.0).origin
		var kit := MeshKit.new(middle)
		var rings: Array[Transform3D] = []
		var toes: Array[Transform3D] = []  # where the blades leave the straight rails
		var m := from
		while m <= from + LineMap.POINTS_M:
			var side := absf((_route.transform_at(m).affine_inverse() * (place.call(m) as Transform3D).origin).x)
			if side > 0.085 and side < TRACK_SPACING - 0.085:
				if rings.is_empty():
					toes.append(_route.transform_at(m).translated_local(Vector3(roundf(side / TRACK_SPACING) * TRACK_SPACING, 0, 0)))
				rings.append(place.call(m))
			elif not rings.is_empty():
				toes.append(_route.transform_at(m - 1.25).translated_local(Vector3(roundf(side / TRACK_SPACING) * TRACK_SPACING, 0, 0)))
				break
			m += 1.25
		kit.of("rust").sweep(rings, LineParts.rail_strips(0.0), 0.0)
		kit.of("rail").sweep(rings, LineParts.rail_head_strips(0.0), 0.0)
		var beds := []
		for x: float in [-RAIL_X, RAIL_X]:
			beds.append([Vector2(x - 0.34, BASE_Y), Vector2(x - 0.34, -0.168), LineParts.CONCRETE])
			beds.append([Vector2(x - 0.34, -0.168), Vector2(x + 0.34, -0.168), LineParts.CONCRETE])
			beds.append([Vector2(x + 0.34, -0.168), Vector2(x + 0.34, BASE_Y), LineParts.CONCRETE])
		kit.of("concrete").sweep(rings, beds, 0.0)
		for i in rings.size() - 1:
			for half: float in [0.0, 0.5]:
				kit.at(rings[i].interpolate_with(rings[i + 1], half))
				for x: float in [-RAIL_X, RAIL_X]:
					kit.of("rust").box(Vector3(x - 0.19, -0.17, -0.08), Vector3(x + 0.19, -0.142, 0.08), Color(0.8, 0.8, 0.85), "y")
		for toe in toes:
			LineParts.point_machine(kit, toe, 1.0 if (_route.transform_at(from).affine_inverse() * toe.origin).x > MIDDLE else -1.0)
		kit.at(Transform3D.IDENTITY)
		_add_mesh("Points" + String(cross[0]), kit.mesh(), middle, DETAIL_RANGE)
		var half := from + LineMap.POINTS_M / 2.0
		_add_wires("Points%sWires" % cross[0], [[from, half, [[0.0, 0]]], [half, from + LineMap.POINTS_M, [[0.0, 0]]]], place)
	var stop := LineParts.buffer_stop()
	for leg: int in [LineMap.Leg.TAIL_SOUTH, LineMap.Leg.TAIL_NORTH]:
		var path := map.route(leg)
		_add_mesh("Buffer%d" % leg, stop, Vector3.ZERO, DETAIL_RANGE).transform = path.transform_at(path.total_length + 1.0)


# --- Signs along the track ---

func _add_signs() -> void:
	var post := LineParts.signal_post()
	var at: Array[Transform3D] = []
	var colors: Array[Color] = []
	for item in all_signals:
		var south: bool = item.leg == LineMap.Leg.SOUTH
		_add_mesh("Signal%d" % roundi(item.at_m) if south else "SignalId%d" % item.id, post, Vector3.ZERO,
				DETAIL_RANGE if south else BACK_RANGE).transform = item.frame
		at.append(item.lamp)
		colors.append(LAMPS[item.aspect])
	var lamps := many(LineParts.lamp_disc(), at, colors)
	lamps.name = "Lamps"
	lamps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lamps.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_lamps = lamps.multimesh
	add_child(lamps)
	for board in _speed_boards(_route):
		_add_speed_board(_route.transform_at(board.x), roundi(board.y))
	for station in _route.stations:
		_add_stop_marker("Stop%d" % roundi(station.stop_m), _route.transform_at(station.stop_m), DETAIL_RANGE)
	# The same for the other direction, the turnbacks and the depot.
	var north := map.route(LineMap.Leg.NORTH)
	for board in _speed_boards(north):
		_add_speed_board(north.transform_at(board.x), roundi(board.y), BACK_RANGE)
	for leg: int in [LineMap.Leg.TAIL_SOUTH, LineMap.Leg.TAIL_NORTH]:
		var tail := map.route(leg)
		_add_speed_board(tail.transform_at(map.signals(leg)[0].at_m + 6.0), roundi(LineMap.POINTS_KMH), BACK_RANGE)
	var depot := map.route(LineMap.Leg.DEPOT_IN)
	_add_speed_board(depot.transform_at(depot.next_limit_change(0.0).at_m - 8.0), roundi(LineMap.POINTS_KMH), BACK_RANGE, true)
	for leg: int in [LineMap.Leg.NORTH, LineMap.Leg.TAIL_SOUTH, LineMap.Leg.TAIL_NORTH, LineMap.Leg.DEPOT_IN]:
		for station in map.route(leg).stations:
			_add_stop_marker("StopLeg%d_%d" % [leg, roundi(station.stop_m)], map.route(leg).transform_at(station.stop_m), BACK_RANGE)


## Boards stand at every limit change, and after the first station. Next to a platform
## they move clear of it: past the platform end, or just before the platform start.
func _speed_boards(route: RouteData) -> Array[Vector2]:
	var first: float = route.stations[0].platform_end_m + 12.0
	var boards: Array[Vector2] = [Vector2(first, route.speed_limit_at(first) * 3.6)]
	var change := route.next_limit_change(first)
	while not change.is_empty():
		var at: float = change.at_m
		var spot := at
		for station in route.stations:
			if absf(at - station.platform_end_m) < 2.0:
				spot = at + 12.0
			elif absf(at - station.platform_start_m) < 2.0:
				spot = at - 3.0
		boards.append(Vector2(spot, change.limit * 3.6))
		change = route.next_limit_change(at)
	return boards


## `turning` adds an arrow for a limit that is only for the track to the left.
func _add_speed_board(frame: Transform3D, kmh: int, distance := DETAIL_RANGE, turning := false) -> void:
	var kit := MeshKit.new()
	kit.of("galvanised").tube([Vector3(SIGN_X, BASE_Y, 0), Vector3(SIGN_X, 2.5, 0)], 0.045, 9, LineParts.ZINC)
	var face := Transform3D(Basis.IDENTITY, Vector3(SIGN_X, 2.12, 0.06))
	var p := kit.of("paint")
	p.disc(face, 0.42, RED, 32)
	p.disc(face.translated_local(Vector3(0, 0, 0.008)), 0.33, WHITE, 32)
	p.disc(Transform3D(Basis(Vector3.UP, PI), Vector3(SIGN_X, 2.12, 0.05)), 0.42, Color(0.5, 0.5, 0.5), 32)
	StationBuilder.words(kit.of("sign"), face.translated_local(Vector3(0, 0, 0.016)), "kmh%d" % kmh, Vector2(0, 0.01), 0.50 if kmh < 100 else 0.42, WHITE, BLACK)
	if turning:
		var plate := Transform3D(Basis(Vector3.BACK, PI / 2.0), Vector3(SIGN_X, 1.45, 0.06))
		StationBuilder.plate(kit.of("sign"), plate, Vector2.ZERO, Vector2(0.44, 0.60), WHITE)
		StationBuilder.words(kit.of("sign"), plate.translated_local(Vector3(0, 0, 0.006)), "arrow", Vector2.ZERO, 0.38, WHITE, BLACK)
	_add_mesh("Speed%d" % kmh, kit.mesh(), Vector3.ZERO, distance).transform = frame


## A yellow line across the track where the train front must stop, and a board between
## the tracks just beyond it, so that the driver still sees the board when stopped.
func _add_stop_marker(title: String, frame: Transform3D, distance: float) -> void:
	if _stop_marker != null:
		_add_mesh(title, _stop_marker, Vector3.ZERO, distance).transform = frame
		return
	var kit := MeshKit.new()
	var p := kit.of("paint")
	p.bevel(Vector3(-0.27, BASE_Y, -0.12), Vector3(0.27, BASE_Y + 0.22, 0.12), 0.01, YELLOW, "y")
	for side: float in [-1.0, 1.0]:
		p.bevel(Vector3(side * 1.28 - 0.16, BASE_Y, -0.12), Vector3(side * 1.28 + 0.16, BASE_Y + 0.22, 0.12), 0.01, YELLOW, "y")
	kit.at(Transform3D(Basis.IDENTITY, Vector3(MIDDLE, 0, -4.0)))
	kit.of("galvanised").tube([Vector3(0, BASE_Y, 0), Vector3(0, 1.6, 0)], 0.035, 8, LineParts.ZINC)
	kit.of("paint").bevel(Vector3(-0.36, 1.49, -0.025), Vector3(0.36, 2.21, 0.025), 0.01, BLACK)
	var face := Transform3D(Basis.IDENTITY, Vector3(0, 1.85, 0.028))
	var b := kit.of("sign")
	StationBuilder.plate(b, face, Vector2.ZERO, Vector2(0.66, 0.66), YELLOW)
	StationBuilder.words(b, face.translated_local(Vector3(0, 0, 0.005)), "stop", Vector2(0, 0.10), 0.27, YELLOW, BLACK, 0.58)
	StationBuilder.plate(b, face.translated_local(Vector3(0, 0, 0.005)), Vector2(0, -0.18), Vector2(0.56, 0.07), BLACK)
	_stop_marker = kit.mesh()
	_add_stop_marker(title, frame, distance)


# --- Nodes ---

func _add_mesh(title: String, mesh: Mesh, at: Vector3, distance: float) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = title
	node.mesh = mesh
	node.position = at
	limit_range(node, distance)
	add_child(node)
	return node


## Flat land in soft patches of green and a plain road, for use without the city.
func _add_ground() -> void:
	const CELL := 150.0
	const MARGIN := 2000.0
	var low := Vector3(INF, 0, INF)
	var high := -low
	var m := 0.0
	while m <= _route.total_length:
		var p := _route.transform_at(m).origin
		low = low.min(p)
		high = high.max(p)
		m += 50.0
	var columns := ceili((high.x - low.x + 2.0 * MARGIN) / CELL)
	var rows := ceili((high.z - low.z + 2.0 * MARGIN) / CELL)
	var corner := Vector3(low.x - MARGIN, 0.0, low.z - MARGIN)
	var noise := FastNoiseLite.new()
	noise.seed = 6
	noise.frequency = 0.0025
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for r in rows + 1:
		for c in columns + 1:
			points.append(Vector3(c * CELL, 0.0, r * CELL))
			normals.append(Vector3.UP)
			var shade := noise.get_noise_2d(c * CELL, r * CELL) * 0.5 + 0.5
			colors.append(Color(0.35, 0.44, 0.25).lerp(Color(0.52, 0.53, 0.36), shade))
			if r < rows and c < columns:
				var k := r * (columns + 1) + c
				indices.append_array([k, k + 1, k + columns + 2, k, k + columns + 2, k + columns + 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var plain := StandardMaterial3D.new()
	plain.vertex_color_use_as_albedo = true
	plain.vertex_color_is_srgb = true
	plain.roughness = 1.0
	mesh.surface_set_material(0, plain)
	_add_mesh("Ground", mesh, corner, 0.0)
	var kit := MeshKit.new(_route.transform_at(_route.total_length / 2.0).origin)
	var y := 0.12 - _route.rail_height
	kit.of("rubber").sweep(_rings(START_M, _route.total_length + AFTER_M),
			[[Vector2(MIDDLE - 7.0, y), Vector2(MIDDLE + 7.0, y), ROAD]], START_M)
	_add_mesh("Road", kit.mesh(), _route.transform_at(_route.total_length / 2.0).origin, 0.0)
