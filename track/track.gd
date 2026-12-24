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

## Signals beside the player's track: at_m, aspect, proceed (not red), and station, the
## index of the station that a departure signal belongs to, or -1.
var signals: Array[Dictionary] = []
## A signal held at red, as a chainage (TripEvents.red_signal_m()), or -1 for none. The
## signal nearest to it shows red and the one before it yellow. main sets it.
var held_signal_m := -1.0

var _route: RouteData
var _stations: Array[Node3D] = []
var _open_station := -1
var _open_fraction := 0.0
var _lamps: MultiMesh


func build(route: RouteData, with_ground: bool = true) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_route = route
	_stations.clear()
	_open_station = -1
	_open_fraction = 0.0
	signals = _place_signals()

	if with_ground:
		_add_ground()
	_add_line()
	_add_overhead()
	_add_depot_branch()
	_add_lead()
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

func _place_signals() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	var count := _route.stations.size()
	for i in count:
		var here := _route.stations[i]
		list.append(_signal(here.platform_end_m + 6.0, i))
		if i == count - 1:
			break
		var ahead: float = _route.stations[i + 1].platform_start_m
		if ahead - here.platform_end_m > 500.0:
			list.append(_signal(roundf((ahead + here.platform_end_m) / 2.0), -1))
		list.append(_signal(ahead - 60.0, -1))
	list[-1].aspect = Aspect.RED
	list[-1].proceed = false
	return list


func _signal(at_m: float, station: int) -> Dictionary:
	var aspect := Aspect.RED if station >= 0 else Aspect.GREEN
	return {"at_m": at_m, "station": station, "aspect": aspect, "proceed": aspect != Aspect.RED}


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
		if aspect != item.aspect:
			item.aspect = aspect
			item.proceed = aspect != Aspect.RED
			_show_lamp(i)


## The index of the signal nearest to chainage m, or -2 when m is negative.
func _signal_near(m: float) -> int:
	var best := -2
	if m < 0.0:
		return best
	for i in signals.size():
		if best < 0 or absf(signals[i].at_m - m) < absf(signals[best].at_m - m):
			best = i
	return best


func _show_lamp(i: int) -> void:
	var item := signals[i]
	item.lamp = _route.transform_at(item.at_m).translated_local(Vector3(SIGN_X, LineParts.lamp_height(item.aspect), 0))
	_lamps.set_instance_transform(i, item.lamp)
	_lamps.set_instance_color(i, LAMPS[item.aspect])


# --- Viaduct ---

func _add_line() -> void:
	var module := LineParts.track_module()
	var module_far := LineParts.track_module_far()
	var clips := LineParts.clips()
	var wall := LineParts.wall_module()
	var wall_far := LineParts.wall_module_far()
	var step := LineParts.MODULE_M
	var start := START_M
	while start < _route.total_length + AFTER_M - 1.0:
		var end := start + CHUNK_M
		var middle := _route.transform_at((start + end) / 2.0).origin
		var tracks: Array[Transform3D] = []
		var walls: Array[Transform3D] = []
		for i in roundi(CHUNK_M / step):
			var m := start + (i + 0.5) * step
			var frame := _route.transform_at(m)
			frame.origin -= middle
			tracks.append(frame)
			if _near_platform(m, 0.0):
				continue
			walls.append(frame)
			if not (m > _depot_open_m() and m < DEPOT_JOIN_TO_M) and not _lead_crosses_wall(m):
				walls.append(frame * StationBuilder.side(true) * Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO))
		var title := "%d" % roundi(start)
		_add_many("Track" + title, module, tracks, middle, NEAR_RANGE)
		_add_many("TrackFar" + title, module_far, tracks, middle, STRUCTURE_RANGE, NEAR_RANGE)
		_add_many("Clips" + title, clips, tracks, middle, CLIP_RANGE)
		if not walls.is_empty():
			_add_many("Walls" + title, wall, walls, middle, NEAR_RANGE)
			_add_many("WallsFar" + title, wall_far, walls, middle, STRUCTURE_RANGE, NEAR_RANGE)
		var kit := MeshKit.new(middle)
		var rings := _rings(start, end)
		var slab := [Vector2(DECK_LEFT, BASE_Y), Vector2(DECK_RIGHT, BASE_Y), Color(0.80, 0.79, 0.76, 0.9)]
		kit.of("concrete").sweep(rings, [slab] + LineParts.girder_strips(MIDDLE, DECK_RIGHT - MIDDLE, GIRDER_HALF), start)
		for centre: float in [0.0, TRACK_SPACING]:
			kit.of("rust").sweep(rings, LineParts.rail_strips(centre), start)
			kit.of("rail").sweep(rings, LineParts.rail_head_strips(centre), start)
		_add_mesh("Line" + title, kit.mesh(), middle, STRUCTURE_RANGE)
		start = end
	var pier := LineParts.pier(-_route.rail_height, MIDDLE, 2.35)
	var joint := LineParts.span_joint(MIDDLE, DECK_RIGHT - MIDDLE, GIRDER_HALF)
	var m := ceilf(START_M / PIER_EVERY_M) * PIER_EVERY_M
	while m < _route.total_length + AFTER_M:
		_add_mesh("Pier%d" % roundi(m), pier, Vector3.ZERO, STRUCTURE_RANGE).transform = _route.transform_at(m)
		_add_mesh("Joint%d" % roundi(m), joint, Vector3.ZERO, DETAIL_RANGE).transform = _route.transform_at(m)
		m += PIER_EVERY_M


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
	var portal := LineParts.portal()
	var hanger := LineParts.roof_hanger(StationParts.chord_y(StationParts.MID) + 0.1)
	var m := ceilf(START_M / POLE_EVERY_M) * POLE_EVERY_M
	while m < _route.total_length + AFTER_M - POLE_EVERY_M:
		var indoors := _near_platform(m, 2.0)
		_add_mesh("Pole%d" % roundi(m), hanger if indoors else portal, Vector3.ZERO, DETAIL_RANGE).transform = _route.transform_at(m)
		var outdoors := not indoors and not _near_platform(m + POLE_EVERY_M, 2.0)
		var wires: Array = [[0.0, 0], [TRACK_SPACING, 0]]
		if outdoors:
			wires += [[LineParts.POST_X - 0.32, 1], [TRACK_SPACING - LineParts.POST_X + 0.32, 1]]
		_add_wires("Wires", m, m + POLE_EVERY_M, wires, func(at: float) -> Transform3D: return _route.transform_at(at))
		m += POLE_EVERY_M


## Contact and carrier wires of both tracks between two supports, with droppers, and the
## return cables on the outside of the posts. `wires` holds [side, 0 track or 1 return].
func _add_wires(title: String, from_m: float, to_m: float, wires: Array, place: Callable) -> void:
	const PARTS := 8
	var origin: Vector3 = place.call((from_m + to_m) / 2.0).origin
	var kit := MeshKit.new(origin)
	var wire := kit.of("cable")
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
	var node := _add_mesh("%s%d" % [title, roundi(from_m)], kit.mesh(), origin, DETAIL_RANGE)
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED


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
	var wall := LineParts.wall_module()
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
				frame.origin -= middle
				sleepers.append(frame)
		if not sleepers.is_empty():
			_add_many("LeadSleepers" + title, sleeper, sleepers, middle, NEAR_RANGE + 60.0)
		var walls: Array[Transform3D] = []
		for i in roundi((end - start) / LineParts.MODULE_M):
			var at := start + (i + 0.5) * LineParts.MODULE_M
			if lead_offset(at) < DECK_RIGHT + 3.5 or depot_offset(at) - lead_offset(at) < 5.5:
				continue
			var frame := lead_transform_at(_route, at)
			frame.origin -= middle
			walls.append(frame * Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO))
			walls.append(frame)
		if not walls.is_empty():
			_add_many("LeadWalls" + title, wall, walls, middle, NEAR_RANGE)
			_add_many("LeadWallsFar" + title, wall_far, walls, middle, STRUCTURE_RANGE, NEAR_RANGE)
		start = end
	var pier := LineParts.pier(-_route.rail_height, 0.0, 1.55)
	var p := SPLIT_M + 20.0
	while p < -45.0:
		if lead_offset(p) > DECK_RIGHT + 2.0 and depot_offset(p) - lead_offset(p) > 4.0:
			_add_mesh("LeadPier%d" % roundi(p), pier, Vector3.ZERO, STRUCTURE_RANGE).transform = lead_transform_at(_route, p)
		p += PIER_EVERY_M
	var m := SPLIT_M
	var place := func(at: float) -> Transform3D: return lead_transform_at(_route, at)
	while m < LEAD_END_M - 1.0:
		_add_wires("LeadWires", m, minf(m + 35.0, LEAD_END_M), [[0.0, 0]], place)
		m += 35.0


## Where the two decks meet, on the track grid.
static func _depot_open_m() -> float:
	var m := DEPOT_JOIN_FROM_M
	while depot_offset(m) - DEPOT_HALF > DECK_RIGHT + 0.02:
		m += LineParts.MODULE_M
	return m


static func _sleeper_mesh() -> ArrayMesh:
	var sleeper := MeshKit.new()
	sleeper.of("concrete").bevel(Vector3(-1.2, -0.30, -0.12), Vector3(1.2, -0.146, 0.12), 0.025, LineParts.CONCRETE, "y")
	for x: float in [-RAIL_X, RAIL_X]:
		for out: float in [-1.0, 1.0]:
			sleeper.of("rust").bevel(Vector3(x + out * 0.10 - 0.035, -0.146, -0.05), Vector3(x + out * 0.10 + 0.035, -0.105, 0.05), 0.01, Color.WHITE, "y")
	return sleeper.mesh()


func _add_depot_branch() -> void:
	var open := _depot_open_m()
	var sleeper_mesh := _sleeper_mesh()
	var wall := LineParts.wall_module()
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
				frame.origin -= middle
				sleepers.append(frame)
			if not sleepers.is_empty():
				_add_many("DepotSleepers" + titles, sleeper_mesh, sleepers, middle, NEAR_RANGE + 60.0)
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
			frame.origin -= middle
			if depot_height(_route, at) < 2.0:
				continue
			walls.append(frame * Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO))
			if at < open and not (at > SPLIT_M and depot_offset(at) - lead_offset(at) < 5.5):
				walls.append(frame)
		if walls.is_empty():
			start = end
			continue
		_add_many("DepotWalls" + titles, wall, walls, middle, NEAR_RANGE)
		_add_many("DepotWallsFar" + titles, wall_far, walls, middle, STRUCTURE_RANGE, NEAR_RANGE)
		start = end
	var pier := LineParts.pier(-_route.rail_height, 0.0, 1.55)
	var m := START_M + 15.0
	while m < DEPOT_JOIN_TO_M - 60.0:
		var tall := depot_height(_route, m)
		if tall > 3.0:
			var frame := depot_transform_at(_route, m)
			frame.basis = Basis(Vector3.UP, atan2(frame.basis.z.x, frame.basis.z.z)).scaled_local(Vector3(1, tall / _route.rail_height, 1))
			_add_mesh("DepotPier%d" % roundi(m), pier, Vector3.ZERO, STRUCTURE_RANGE).transform = frame
		m += PIER_EVERY_M
	var mast := LineParts.mast()
	m = ceilf(START_M / POLE_EVERY_M) * POLE_EVERY_M + 12.5
	var place := func(at: float) -> Transform3D: return depot_transform_at(_route, at)
	while m < DEPOT_JOIN_TO_M - 5.0:
		if m < DEPOT_JOIN_TO_M - 40.0 and not (m > SPLIT_M and depot_offset(m) - lead_offset(m) < 8.0):
			_add_mesh("DepotMast%d" % roundi(m), mast, Vector3.ZERO, DETAIL_RANGE).transform = place.call(m)
		_add_wires("DepotWires", m, minf(m + POLE_EVERY_M, DEPOT_JOIN_TO_M), [[0.0, 0]], place)
		m += POLE_EVERY_M


# --- Signs along the track ---

func _add_signs() -> void:
	var post := LineParts.signal_post()
	var at: Array[Transform3D] = []
	var colors: Array[Color] = []
	for item in signals:
		var frame := _route.transform_at(item.at_m)
		_add_mesh("Signal%d" % roundi(item.at_m), post, Vector3.ZERO, DETAIL_RANGE).transform = frame.translated_local(Vector3(SIGN_X, 0, 0))
		at.append(frame.translated_local(Vector3(SIGN_X, LineParts.lamp_height(item.aspect), 0)))
		colors.append(LAMPS[item.aspect])
	var lamps := many(LineParts.lamp_disc(), at, colors)
	lamps.name = "Lamps"
	lamps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lamps.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_lamps = lamps.multimesh
	add_child(lamps)
	for board in _speed_boards():
		_add_speed_board(_route.transform_at(board.x), roundi(board.y))
	for station in _route.stations:
		_add_stop_marker(station.stop_m)


## Boards stand at every limit change, and after the first station. Next to a platform
## they move clear of it: past the platform end, or just before the platform start.
func _speed_boards() -> Array[Vector2]:
	var first: float = _route.stations[0].platform_end_m + 12.0
	var boards: Array[Vector2] = [Vector2(first, _route.speed_limit_at(first) * 3.6)]
	var change := _route.next_limit_change(first)
	while not change.is_empty():
		var at: float = change.at_m
		var spot := at
		for station in _route.stations:
			if absf(at - station.platform_end_m) < 2.0:
				spot = at + 12.0
			elif absf(at - station.platform_start_m) < 2.0:
				spot = at - 3.0
		boards.append(Vector2(spot, change.limit * 3.6))
		change = _route.next_limit_change(at)
	return boards


func _add_speed_board(frame: Transform3D, kmh: int) -> void:
	var kit := MeshKit.new()
	kit.of("galvanised").tube([Vector3(SIGN_X, BASE_Y, 0), Vector3(SIGN_X, 2.5, 0)], 0.045, 9, LineParts.ZINC)
	var face := Transform3D(Basis.IDENTITY, Vector3(SIGN_X, 2.12, 0.06))
	var p := kit.of("paint")
	p.disc(face, 0.42, RED, 32)
	p.disc(face.translated_local(Vector3(0, 0, 0.008)), 0.33, WHITE, 32)
	p.disc(Transform3D(Basis(Vector3.UP, PI), Vector3(SIGN_X, 2.12, 0.05)), 0.42, Color(0.5, 0.5, 0.5), 32)
	StationBuilder.words(kit.of("sign"), face.translated_local(Vector3(0, 0, 0.016)), "kmh%d" % kmh, Vector2(0, 0.01), 0.50 if kmh < 100 else 0.42, WHITE, BLACK)
	_add_mesh("Speed%d" % kmh, kit.mesh(), Vector3.ZERO, DETAIL_RANGE).transform = frame


## A yellow line across the track where the train front must stop, and a board between
## the tracks just beyond it, so that the driver still sees the board when stopped.
func _add_stop_marker(stop_m: float) -> void:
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
	_add_mesh("Stop%d" % roundi(stop_m), kit.mesh(), Vector3.ZERO, DETAIL_RANGE).transform = _route.transform_at(stop_m)


# --- Nodes ---

func _add_mesh(title: String, mesh: Mesh, at: Vector3, distance: float) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = title
	node.mesh = mesh
	node.position = at
	limit_range(node, distance)
	add_child(node)
	return node


func _add_many(title: String, mesh: Mesh, at: Array[Transform3D], middle: Vector3, distance: float, from := 0.0) -> void:
	var node := many(mesh, at)
	node.name = title
	node.position = middle
	limit_range(node, distance, from)
	if from > 0.0:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)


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
