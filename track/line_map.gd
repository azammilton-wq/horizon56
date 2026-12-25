class_name LineMap
extends RefCounted
## The whole railway for driving: every movement of the loop as a route of its own, with
## the blocks and the signals along it. Pure numbers, no nodes.
##
## Chainages named main_m are on the present main route (the player's track southbound).
## The two turnbacks lie on the running line beyond the stations. South of Agargaon a train
## goes straight on along its own track, changes ends, and crosses to the northbound track
## through the points on the way back. North of Uttara North it is the same, mirrored, with
## the points north of the place where the depot lead comes in.
##
## A signal protects its own block and every block after it up to the next signal of the
## leg: a train may pass it only when it has all of them.

enum Leg { SOUTH, TAIL_SOUTH, CROSS_SOUTH, NORTH, TAIL_NORTH, CROSS_NORTH, DEPOT_OUT, DEPOT_IN }

const TRAIN_M := 118.8
const POINTS_M := 65.0  # length of a crossover
const POINTS_KMH := 25.0
## Distance from a platform end to its departure signal.
const DEPART_M := 6.0
const HOME_M := 60.0
const MIDDLE_GAP_M := 500.0

# South end, from the platform end of the last station.
const SOUTH_POINTS := 20.0
const SOUTH_SIGNAL := 92.5
const SOUTH_STOP := 224.5
# North end, main chainages.
const NORTH_POINTS_FROM := -139.5
const NORTH_SIGNAL := -147.0
const NORTH_STOP := -279.0
## The track ends this far beyond a turnback stop mark. A buffer stop stands there.
const TURNBACK_OVERRUN := 22.0

# The depot, main chainages.
const YARD_SIGNAL := -604.0
const LEAD_CLEAR := -185.0  # the lead has left the branch
const LEAD_SIGNAL := -100.0
const BRANCH_SIGNAL := -170.0
const BRANCH_CLEAR := 320.0  # the branch has left the northbound track
const BRANCH_POINTS := 392.0
const DEPOT_STOP := -742.0
const DEPOT_END := -748.5

var _main: RouteData
var _routes: Array[RouteData] = []
var _blocks: Array[Array] = []
var _signals: Array[Array] = []
var _block_ids := {}
var _places := {}
var _signal_ids := {}


func _init(main: RouteData) -> void:
	_main = main
	for leg in Leg.size():
		_routes.append(_make_route(leg))
	# Southbound signals first, so that their ids are their places in Track.signals.
	for leg in Leg.size():
		_signals.append(_make_signals(leg))
		_blocks.append(_make_blocks(leg))
	for leg in Leg.size():
		for item: Dictionary in _signals[leg]:
			item.block = block_at(leg, item.at_m + 0.01)


func route(leg: int) -> RouteData:
	return _routes[leg]


## The movement after this one. to_depot matters only at the last northbound station
## before the branch, where a train on NORTH may take DEPOT_IN instead.
func next_leg(leg: int, to_depot := false) -> int:
	match leg:
		Leg.NORTH:
			return Leg.DEPOT_IN if to_depot else Leg.TAIL_NORTH
		Leg.CROSS_NORTH, Leg.DEPOT_OUT:
			return Leg.SOUTH
		Leg.DEPOT_IN:
			return Leg.DEPOT_OUT
	return leg + 1


## Whether the driver walks to the other cab between the two legs.
func changes_ends(leg: int, next: int) -> bool:
	return is_northbound(leg) != is_northbound(next)


## Which way the train runs. Its platforms are on the left either way.
func is_northbound(leg: int) -> bool:
	return leg in [Leg.CROSS_SOUTH, Leg.NORTH, Leg.TAIL_NORTH, Leg.DEPOT_IN]


## Chainage of the train front where a leg begins.
func start_m(leg: int) -> float:
	return _main.stations[0].stop_m if leg == Leg.SOUTH else float(_routes[leg].start_m)


## Chainage of the front on the next leg for a train that stands with its front at front_m.
## After changing ends the front is where the rear was. Otherwise it is the same place.
func other_end(leg: int, next: int, front_m: float) -> float:
	var at := front_m - TRAIN_M if changes_ends(leg, next) else front_m
	return leg_chainage(next, main_chainage(leg, at))


## The station's number on the whole line, 0 to 8, or -1 for a turnback and the depot.
func station_id(leg: int, index: int) -> int:
	var list := _routes[leg].stations
	return int(list[index].id) - 1 if index >= 0 and index < list.size() else -1


## The place on the present main line beside chainage m of a leg.
func main_chainage(leg: int, m: float) -> float:
	return m if leg == Leg.SOUTH else float(_routes[leg].main_chainage(m))


## The other way round.
func leg_chainage(leg: int, main_m: float) -> float:
	match leg:
		Leg.SOUTH:
			return main_m
		Leg.DEPOT_OUT:
			return (_routes[leg] as LeadRoute).lead_chainage(main_m)
	return (_routes[leg] as LegRoute).chainage(main_m)


## In driving order and without gaps: id, from_m, to_m, station (index of the platform in
## it, or -1) and place, plain words such as "Pallabi" or "the turnback".
func blocks(leg: int) -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	list.assign(_blocks[leg])
	return list


## The signals that face a train on this leg, in driving order: id, at_m, block (the first
## one it protects), station (for a departure signal, or -1), main_m.
func signals(leg: int) -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	list.assign(_signals[leg])
	return list


## The block at chainage m of a leg, or -1.
func block_at(leg: int, m: float) -> int:
	for item: Dictionary in _blocks[leg]:
		if m >= item.from_m and m < item.to_m:
			return item.id
	return -1


## Plain words for a block, for messages: "Pallabi", "the turnback".
func place(block: int) -> String:
	return _places.get(block, "")


# --- Shape of the points ---

static func south_points_from(main: RouteData) -> float:
	return main.stations[-1].platform_end_m + SOUTH_POINTS


## Distance right of the player's track in the crossover south of the last station. The
## bend grows from nothing and fades again, so there is no jolt.
static func south_cross_offset(main: RouteData, m: float) -> float:
	return Track.TRACK_SPACING * (1.0 - _ease((m - south_points_from(main)) / POINTS_M))


static func north_cross_offset(m: float) -> float:
	return Track.TRACK_SPACING * (1.0 - _ease((m - NORTH_POINTS_FROM) / POINTS_M))


static func _ease(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)


# --- Routes ---

func _make_route(leg: int) -> RouteData:
	var last: Dictionary = _main.stations[-1]
	var first: Dictionary = _main.stations[0]
	var south_stop: float = last.platform_end_m + SOUTH_STOP
	var other := func(_m: float) -> float: return Track.TRACK_SPACING
	var slow: Array[Vector2] = [Vector2(0.0, POINTS_KMH)]
	var made: LegRoute
	match leg:
		Leg.SOUTH:
			return _main
		Leg.DEPOT_OUT:
			return LeadRoute.new(_main)
		Leg.TAIL_SOUTH:
			made = LegRoute.new(_main, last.platform_start_m - 40.5, south_stop + TURNBACK_OVERRUN,
					func(_m: float) -> float: return 0.0, 2.0)
			made.start_m = made.chainage(last.stop_m)
			made.stations = [_mark(made, south_stop, "Turnback", "", "turnback")]
		Leg.CROSS_SOUTH:
			made = LegRoute.new(_main, south_stop + TURNBACK_OVERRUN, last.platform_start_m - 25.5,
					func(m: float) -> float: return south_cross_offset(_main, m))
			made.start_m = made.chainage(south_stop - TRAIN_M)
			made.stations = [_station(made, last)]
		Leg.NORTH:
			made = LegRoute.new(_main, roundf((last.platform_end_m + 85.0) / 2.0) * 2.0, -118.0, other, 2.0)
			made.start_m = made.chainage(_north_stop(last))
			for i in range(_main.stations.size() - 1, -1, -1):
				made.stations.append(_station(made, _main.stations[i]))
			slow = _north_limits(made)
		Leg.TAIL_NORTH:
			made = LegRoute.new(_main, 218.0, NORTH_STOP - TURNBACK_OVERRUN, other, 2.0)
			made.start_m = made.chainage(_north_stop(first))
			made.stations = [_mark(made, NORTH_STOP, "Turnback", "", "turnback")]
		Leg.CROSS_NORTH:
			made = LegRoute.new(_main, NORTH_STOP - TURNBACK_OVERRUN, 230.0, north_cross_offset)
			made.start_m = made.chainage(NORTH_STOP + TRAIN_M)
			made.stations = [_station(made, first)]
		Leg.DEPOT_IN:
			var from: Dictionary = _main.stations[1]
			made = LegRoute.new(_main, from.platform_end_m + 14.5, DEPOT_END, Track.depot_offset, 0.5, true)
			made.start_m = made.chainage(_north_stop(from))
			made.stations = [_mark(made, DEPOT_STOP, "Diabari Depot", "দিয়াবাড়ি ডিপো", "depot")]
			slow = [Vector2(from.platform_end_m + 14.5, _main.speed_limit_at(from.platform_start_m - 1.0) * 3.6),
					Vector2(BRANCH_POINTS, POINTS_KMH)]
	if slow.size() == 1:
		slow[0].x = made.main_chainage(0.0)
	made.set_limits(slow)
	return made


## Main chainage where the front of a northbound train stops. The platform is used the
## same way from its other end.
static func _north_stop(station: Dictionary) -> float:
	return station.platform_start_m + station.platform_end_m - station.stop_m


## A station as a leg sees it.
static func _station(leg: LegRoute, station: Dictionary) -> Dictionary:
	var info := station.duplicate()
	var ends: Array[float] = [leg.chainage(station.platform_start_m), leg.chainage(station.platform_end_m)]
	info.platform_start_m = minf(ends[0], ends[1])
	info.platform_end_m = maxf(ends[0], ends[1])
	info.stop_m = leg.chainage(_north_stop(station) if ends[0] > ends[1] else float(station.stop_m))
	return info


## A place to stop that is no station. `kind` is a key set to true: turnback or depot.
static func _mark(leg: LegRoute, main_m: float, english: String, bangla: String, kind: String) -> Dictionary:
	var stop := leg.chainage(main_m)
	return {"id": 0, "name_en": english, "name_bn": bangla, "stop_m": stop,
			"platform_start_m": stop - TRAIN_M - 5.7, "platform_end_m": stop + 5.5, kind: true}


## The same limits as southbound, met from the other side.
func _north_limits(leg: LegRoute) -> Array[Vector2]:
	var changes: Array[Vector2] = [Vector2(0.0, _main.speed_limit_at(0.0) * 3.6)]
	var next := _main.next_limit_change(0.0)
	while not next.is_empty():
		changes.append(Vector2(next.at_m, next.limit * 3.6))
		next = _main.next_limit_change(next.at_m)
	var list: Array[Vector2] = [Vector2(leg.main_chainage(0.0), changes[-1].y)]
	for i in range(changes.size() - 1, 0, -1):
		list.append(Vector2(changes[i].x, changes[i - 1].y))
	return list


# --- Signals ---

## Main chainages of the signals of a track in driving order, as [main_m, station].
func _signal_places(north: bool) -> Array[Array]:
	var list: Array[Array] = []
	var count := _main.stations.size()
	for n in count:
		var i := count - 1 - n if north else n
		var here: Dictionary = _main.stations[i]
		var end: float = here.platform_start_m if north else here.platform_end_m
		var on := -1.0 if north else 1.0
		list.append([end + on * DEPART_M, i])
		if n == count - 1:
			break
		var there: Dictionary = _main.stations[i - 1 if north else i + 1]
		var ahead: float = there.platform_end_m if north else there.platform_start_m
		if absf(ahead - end) > MIDDLE_GAP_M:
			list.append([roundf((ahead + end) / 2.0), -1])
		list.append([ahead - on * HOME_M, -1])
	return list


func _make_signals(leg: int) -> Array[Dictionary]:
	var south := _signal_places(false)
	var north := _signal_places(true)
	var last: Dictionary = _main.stations[-1]
	var places: Array[Array] = []
	match leg:
		Leg.SOUTH:
			places = south
		Leg.TAIL_SOUTH:
			places = [south[-1]]
		Leg.CROSS_SOUTH:
			places = [[last.platform_end_m + SOUTH_SIGNAL, -1], north[0]]
		Leg.NORTH:
			places = north
		Leg.TAIL_NORTH:
			places = [north[-1]]
		Leg.CROSS_NORTH:
			places = [[NORTH_SIGNAL, -1], south[0]]
		Leg.DEPOT_OUT:
			places = [[YARD_SIGNAL, -1], [LEAD_SIGNAL, -1], south[0]]
		Leg.DEPOT_IN:
			for item in north:
				if item[1] == 1:
					places.append(item)
			places.append([BRANCH_SIGNAL, -1])
	var list: Array[Dictionary] = []
	for item in places:
		# A signal is known by its place and the way it faces, whichever leg meets it.
		var key := "%s %.2f" % ["north" if is_northbound(leg) else "south", item[0]]
		if not _signal_ids.has(key):
			_signal_ids[key] = _signal_ids.size()
		list.append({"id": _signal_ids[key], "at_m": leg_chainage(leg, item[0]), "block": -1, "station": item[1], "main_m": item[0]})
	return list


# --- Blocks ---

## The blocks of a leg as [name, where it ends (main chainage), station, words]. They are
## cut at the signals and where two tracks part.
func _make_blocks(leg: int) -> Array[Dictionary]:
	var last: Dictionary = _main.stations[-1]
	var first: Dictionary = _main.stations[0]
	var south_dep: float = last.platform_end_m + DEPART_M
	var south_signal: float = last.platform_end_m + SOUTH_SIGNAL
	var throat := ["north points", first.platform_start_m - DEPART_M, -1, "the points at " + first.name_en]
	var south_points := ["south points", south_signal, -1, "the points at " + last.name_en]
	var south_turnback := ["south turnback", INF, -1, "the turnback"]
	var yard := ["yard", YARD_SIGNAL, -1, "the depot"]
	var climb := ["climb", LEAD_CLEAR, -1, "the depot line"]
	var parts: Array[Array] = []
	match leg:
		Leg.SOUTH:
			parts.append(throat)
			parts.append_array(_line_blocks(false))
			parts.append_array([south_points, south_turnback])
		Leg.TAIL_SOUTH:
			parts = [_line_blocks(false)[-1], south_points, south_turnback]
		Leg.CROSS_SOUTH:
			parts = [_until(south_turnback, south_signal), _until(south_points, south_dep), _line_blocks(true)[0],
					_until(_line_blocks(true)[1], -INF)]
		Leg.NORTH:
			parts.append(_until(south_points, south_dep))
			parts.append_array(_line_blocks(true))
			parts.append(_until(throat, -INF))
		Leg.TAIL_NORTH:
			parts = [_line_blocks(true)[-1], _until(throat, NORTH_SIGNAL), ["north turnback", -INF, -1, "the turnback"]]
		Leg.CROSS_NORTH:
			parts = [["north turnback", NORTH_SIGNAL, -1, "the turnback"], throat]
			parts.append_array(_line_blocks(false).slice(0, 2))
			parts[-1] = _until(parts[-1], INF)
		Leg.DEPOT_OUT:
			parts = [yard, climb, ["lead", LEAD_SIGNAL, -1, "the depot line"], throat]
			parts.append_array(_line_blocks(false).slice(0, 2))
			parts[-1] = _until(parts[-1], INF)
		Leg.DEPOT_IN:
			for item in _line_blocks(true):
				if item[1] < _main.stations[1].platform_end_m and item[1] >= BRANCH_CLEAR:
					parts.append(item)
			parts.append_array([["branch", BRANCH_SIGNAL, -1, "the depot line"], _until(climb, YARD_SIGNAL), _until(yard, -INF)])
	var list: Array[Dictionary] = []
	var from := 0.0
	for part in parts:
		if not _block_ids.has(part[0]):
			_block_ids[part[0]] = _block_ids.size()
			_places[_block_ids[part[0]]] = part[3]
		var to := _routes[leg].total_length
		if is_finite(part[1]):
			to = leg_chainage(leg, part[1])
		list.append({"id": _block_ids[part[0]], "from_m": from, "to_m": to, "station": part[2], "place": part[3]})
		from = to
	return list


static func _until(part: Array, main_m: float) -> Array:
	return [part[0], main_m, part[2], part[3]]


## The blocks of one track from its first platform to its last, cut at the signals.
func _line_blocks(north: bool) -> Array[Array]:
	var list: Array[Array] = []
	var places := _signal_places(north)
	var ahead: int = places[0][1]
	for item in places:
		var here: Dictionary = _main.stations[ahead]
		var words: String = here.name_en
		if north and ahead == 0 and item[1] < 0:
			# The depot branch leaves inside this one: its first part belongs to both.
			list.append(["branch points", BRANCH_CLEAR, -1, "the depot points"])
		list.append(["%s %.1f" % ["north" if north else "south", item[0]], item[0], item[1], words])
		if item[1] >= 0:
			ahead += -1 if north else 1
	return list
