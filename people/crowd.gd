class_name Crowd
extends Node3D
## The passengers of the line: who waits, who rides, who gets on and off.
##
## People board and leave only while the doors are open, one after another at each door,
## those who leave first. When the doors begin to close, whoever is in a doorway hurries
## through and the rest stay where they are.
##
## on_board and waiting_at() count passengers and do not depend on the graphics level.
## Lower levels only draw fewer of them.
##
## Stations are counted along the whole line, and update_from() wants the train as the
## present main line sees it, whichever way it goes. set_leg() says which way that is.

const PLATFORM := 6  # first platform frame
## People drawn at most, by graphics level.
const SHOWN_ON_BOARD: Array[int] = [14, 44, 100, 170]
const SHOWN_WAITING: Array[int] = [12, 26, 44, 64]
const SHOWN_OPPOSITE: Array[int] = [0, 0, 10, 22]
## How the drawn passengers are spread over the cars. The passenger camera is in the third.
const SPREAD: Array[Array] = [[0.6, 0.4, 5.0, 0.4, 0.0, 0.0], [1.0, 1.0, 4.0, 1.0, 0.5, 0.4],
	[1.0, 1.0, 2.6, 1.0, 0.8, 0.6], [1.0, 1.05, 1.7, 1.05, 1.0, 0.8]]
## Share of the places taken on arrival at each station, at the busiest hour.
const LOAD: Array[float] = [0.30, 0.55, 0.60, 0.62, 0.78, 0.88, 0.80, 0.80, 0.80]
## With the train further than this from the mark, nobody gets on or off. Easy mode
## opens the doors up to TrainSim.TOLERANCE_EASY, a little inside this.
const MOST_ERROR := 2.05
## From the track centreline: standing in a screen doorway, and on the yellow tiles.
const BLOCKING_X := 1.68
const EDGE_X := 2.35
const GAP := 0.85  # seconds between two people in a door
const HURRY := 2.3
const REFRESH := 8  # frames in which everybody's distance is looked at once
const THRESHOLD := 1.95  # platform side of a doorway, from the track centreline
const INSIDE := 0.90  # car side of it


## One platform pair near the train.
class Halt:
	var index := -1
	var frame := 6
	var front := 0.0
	var near: Array[CrowdSpot] = []
	var opposite: Array[CrowdSpot] = []


class Gate:
	var leave: Array[Person] = []
	var board: Array[Person] = []
	var wait := 0.0


var on_board: int:
	get:
		return roundi(float(_riders) * CrowdCast.MOST_ON_BOARD / SHOWN_ON_BOARD[_level])

var people: Array[Person] = []
var view: CrowdView
## Time of the last update in milliseconds, for the tests.
var spent := 0.0

var _last_stop := -1  # the platform where everybody has to get off
var _north := false
var _turned := false  # the train changed ends or tracks: it did not jump
var _more_wait := 0.0
var _in_service := true  # on the line, not on the points or in the depot

var _route: RouteData
var _train: TrainView
var _bodies: Array[Node3D] = []
var _hour := 8.17
var _weather := 0
var _level := 0
var _fresh := true
var _rng := RandomNumberGenerator.new()
var _cast: CrowdCast
var _frames: Array[Transform3D] = []
var _halts: Array[Halt] = [Halt.new(), Halt.new()]
var _car_spots: Array[Array] = []
var _gates: Array[Gate] = []
var _movers: Array[Person] = []
var _riders := 0
var _next := 0
var _blocker: Person
var _edge: Person
var _last_m := 0.0
var _last_doors := TrainSim.Doors.CLOSED
var _ready_for := -1
var _ready_car := TrainView.CARS
var _first_gate := 0
var _turn := 0
var _eye := Transform3D.IDENTITY


func build(route: RouteData, train: TrainView) -> void:
	_route = route
	_train = train
	for i in TrainView.CARS:
		_bodies.append(train.get_node("Car%d/Body" % (i + 1)))
		_car_spots.append(CrowdPlaces.in_car(i))
	_frames.resize(CrowdView.FRAMES)
	_frames.fill(Transform3D.IDENTITY)
	_halts[1].frame = PLATFORM + 2
	for halt in _halts:
		_mark_places(halt, 0)
	for i in CrowdPlaces.DOORS:
		_gates.append(Gate.new())
	view = CrowdView.new()
	add_child(view)
	_level = GraphicsQuality.level()
	view.set_level(_level)


## Crowd size by hour. The same trip always has the same people.
func set_trip(hour: float, weather: int) -> void:
	_hour = hour
	_weather = weather
	_fresh = true


## Call when the train goes on to another leg, also with the doors open. On the way to a
## turnback mark or into the depot everybody gets off first, and nobody rides along.
func set_leg(map: LineMap, leg: int) -> void:
	_turned = true
	_in_service = leg == LineMap.Leg.SOUTH or leg == LineMap.Leg.NORTH
	_last_stop = -1
	var north := map.is_northbound(leg)
	if north == _north:
		return
	_north = north
	# The platforms change roles: the near one is now on the other side.
	for halt in _halts:
		for i in range(people.size() - 1, -1, -1):
			if people[i].frame == halt.frame or people[i].frame == halt.frame + 1:
				_remove(people[i])
		halt.index = -1
	_ready_for = -1


func set_quality(level: int) -> void:
	if level == _level and view.level == level:
		return
	_level = level
	view.set_level(level)
	_fresh = true


## Passengers on the player's platform of a station.
func waiting_at(index: int) -> int:
	if index < 0 or index >= _route.stations.size():
		return 0
	for halt in _halts:
		if halt.index == index and not _fresh:
			var n := 0
			for spot in halt.near:
				if spot.taken != null:
					n += 1
			return roundi(float(n) * CrowdCast.MOST_WAITING / SHOWN_WAITING[_level])
	return roundi(CrowdCast.MOST_WAITING * _busy(index))


func update_from(sim: TrainSim, delta: float) -> void:
	var began := Time.get_ticks_usec()
	var m := sim.position_m
	if _fresh or (absf(m - _last_m) > 30.0 and not _turned):
		_start(sim)
	_turned = false
	_last_m = m
	_next = sim.next_station
	if not _in_service:
		if sim.doors != TrainSim.Doors.CLOSED:
			_last_stop = _next
		elif on_board > 0:
			_empty_train()
	_open_station(_station_ahead(m))
	for i in _bodies.size():
		_frames[i] = _bodies[i].global_transform
	_watch_doors(sim, delta)
	for i in range(_movers.size() - 1, -1, -1):
		_move(_movers[i], delta)
	view.set_frames(_frames)
	_refresh(sim)
	spent = (Time.get_ticks_usec() - began) / 1000.0


# --- A new trip and new stations ---

func _start(sim: TrainSim) -> void:
	_fresh = false
	for p in people:
		view.hide_person(p)
		_forget(p)
	people.clear()
	_movers.clear()
	_riders = 0
	_blocker = null
	_edge = null
	for halt in _halts:
		halt.index = -1
		for spot in halt.near + halt.opposite:
			spot.taken = null
	for list in _car_spots:
		for spot: CrowdSpot in list:
			spot.taken = null
	for gate in _gates:
		gate.leave.clear()
		gate.board.clear()
	_rng.seed = hash([roundi(_hour * 100.0), _weather])
	_cast = CrowdCast.new(_rng)
	_ready_for = -1
	_ready_car = TrainView.CARS
	_last_doors = TrainSim.Doors.CLOSED
	_eye = Transform3D.IDENTITY.translated(Vector3.UP * 1.0e6)
	for i in _bodies.size():
		_frames[i] = _bodies[i].global_transform
	var next := _station_ahead(sim.position_m)
	if _in_service:
		_fill_train(LOAD[clampi(_step_of(next), 0, LOAD.size() - 1)] if next >= 0 else 0.3)
	_open_station(next)


## The first station that is not yet behind the train, or -1.
func _station_ahead(m: float) -> int:
	if not _north:
		return _route.next_station_index(m)
	for i in range(_route.stations.size() - 1, -1, -1):
		var info := _route.stations[i]
		if float(info.platform_start_m) + float(info.platform_end_m) - float(info.stop_m) <= m + RouteData.STATION_PASSED_M:
			return i
	return -1


## The how-manieth stop of this direction a station is.
func _step_of(index: int) -> int:
	return _route.stations.size() - 1 - index if _north else index


func _is_last(index: int) -> bool:
	return index == _last_stop or _step_of(index) >= _route.stations.size() - 1


## Nobody rides over the points or into the depot.
func _empty_train() -> void:
	for i in range(people.size() - 1, -1, -1):
		if people[i].frame < PLATFORM:
			_remove(people[i])
	_riders = 0
	for gate in _gates:
		gate.leave.clear()
		gate.board.clear()


func _busy(index: int) -> float:
	return CrowdCast.demand(_hour, _weather) * CrowdCast.STATIONS[index % CrowdCast.STATIONS.size()]


func _fill_train(load_share: float) -> void:
	var wanted := roundi(SHOWN_ON_BOARD[_level] * CrowdCast.demand(_hour, _weather) * load_share)
	var spread := SPREAD[_level]
	var total := 0.0
	for s: float in spread:
		total += s
	for car in _car_spots.size():
		var seats: Array[CrowdSpot] = []
		var stands: Array[CrowdSpot] = []
		for spot: CrowdSpot in _car_spots[car]:
			(seats if spot.kind == CrowdSpot.Kind.SEAT else stands).append(spot)
		_shuffle(seats)
		_shuffle(stands)
		if car == TrainView.PASSENGER_CAR:
			# The bench the passenger looks at fills up first.
			seats.sort_custom(func(a: CrowdSpot, b: CrowdSpot) -> bool: return _shyness(a) > _shyness(b))
		var count := roundi(wanted * float(spread[car]) / total)
		for i in count:
			var from := seats if (_rng.randf() < 0.70 or stands.is_empty()) and not seats.is_empty() else stands
			if from.is_empty():
				break
			_new_person(car == 0, from.pop_back(), car)
			_riders += 1


## Small for seats in front of the passenger camera, with some chance in it.
static func _shyness(spot: CrowdSpot) -> float:
	var at := spot.at - TrainView.PASSENGER_EYE
	return (0.0 if at.x < -1.0 and at.z < 0.8 and at.z > -6.0 else 3.0) + fposmod(spot.at.z * 7.3 + spot.at.x, 1.0) * 3.6


func _open_station(index: int) -> void:
	if index < 0 or _halts[0].index == index or _halts[1].index == index:
		return
	var first := _halts[0].index
	var second := _halts[1].index
	var halt := _halts[0] if first < 0 or (second >= 0 and absi(first - index) >= absi(second - index)) else _halts[1]
	for i in range(people.size() - 1, -1, -1):
		if people[i].frame == halt.frame or people[i].frame == halt.frame + 1:
			_remove(people[i])
	halt.index = index
	_mark_places(halt, index)
	var info := _route.stations[index]
	var station := _route.transform_at((info.platform_start_m + info.platform_end_m) / 2.0)
	_frames[halt.frame] = station * StationBuilder.side(_north)
	_frames[halt.frame + 1] = station * StationBuilder.side(not _north)
	_fill_platform(halt.near, roundi(SHOWN_WAITING[_level] * _busy(index)), halt.frame, true)
	_fill_platform(halt.opposite, roundi(SHOWN_OPPOSITE[_level] * _busy(index)), halt.frame + 1, false)


func _mark_places(halt: Halt, index: int) -> void:
	var info := _route.stations[index]
	var front: float = (info.platform_start_m + info.platform_end_m) / 2.0 - info.stop_m
	if halt.near.is_empty() or absf(halt.front - front) > 0.01:
		halt.front = front
		halt.near = CrowdPlaces.on_platform(front, true)
		halt.opposite = CrowdPlaces.on_platform(front, false)


func _fill_platform(spots: Array[CrowdSpot], count: int, frame: int, near: bool) -> void:
	var free: Array[CrowdSpot] = spots.duplicate()
	_shuffle(free)
	# The first to come stand in front, and few people means they are near the front of the train.
	var doors := CrowdPlaces.DOORS if _level >= GraphicsQuality.Level.HIGH else 10
	var cost := func(s: CrowdSpot) -> float:
		if s.kind != CrowdSpot.Kind.QUEUE:
			return 1.1 if s.kind == CrowdSpot.Kind.BENCH else 1.6
		return s.row * 0.62 + (0.0 if s.door < doors else 20.0)
	var ranks := {}
	for s in free:
		ranks[s] = cost.call(s) + _rng.randf() * 1.5
	free.sort_custom(func(a: CrowdSpot, b: CrowdSpot) -> bool: return ranks[a] < ranks[b])
	for i in mini(count, free.size()):
		var women := near and free[i].kind == CrowdSpot.Kind.QUEUE and free[i].door < 4
		_new_person(women, free[i], frame)


func _new_person(women_only: bool, spot: CrowdSpot, frame: int) -> Person:
	var near: Array[int] = []
	for other in people:
		if other.frame == frame and other.at.distance_squared_to(spot.at) < 5.0:
			near.append(other.who)
	var p := _cast.pick(women_only, near)
	p.frame = frame
	p.spot = spot
	spot.taken = p
	p.at = spot.at
	p.yaw = spot.yaw
	p.seated = spot.kind == CrowdSpot.Kind.SEAT or spot.kind == CrowdSpot.Kind.BENCH
	p.clip = _rest_clip(p)
	if spot.kind == CrowdSpot.Kind.QUEUE or spot.kind == CrowdSpot.Kind.WALL:
		p.yaw += _rng.randf_range(-0.45, 0.45)
	people.append(p)
	return p


func _remove(p: Person) -> void:
	view.hide_person(p)
	if p.spot != null and p.spot.taken == p:
		p.spot.taken = null
	if p == _blocker:
		_blocker = null
	if p == _edge:
		_edge = null
	people.erase(p)
	_movers.erase(p)
	_forget(p)


## People and places hold each other, so the last hold is let go by hand.
func _forget(p: Person) -> void:
	p.spot = null
	p.then = Callable()


func _exit_tree() -> void:
	for p in people:
		if p.spot != null:
			p.spot.taken = null
		_forget(p)


func _shuffle(list: Array) -> void:
	for i in range(list.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var kept: Variant = list[i]
		list[i] = list[j]
		list[j] = kept


func _rest_clip(p: Person) -> int:
	var phone := fmod(p.seed * 37.0, 1.0) < 0.34
	match p.spot.kind:
		CrowdSpot.Kind.SEAT:
			return view.clip("sit_phone" if phone else "sit", true)
		CrowdSpot.Kind.BENCH:
			return view.clip("sit_high_phone" if phone else "sit_high", true)
		CrowdSpot.Kind.STRAP_R:
			return view.clip("strap_r")
		CrowdSpot.Kind.STRAP_L:
			return view.clip("strap_l")
		CrowdSpot.Kind.POLE:
			return view.clip("pole")
	return view.clip("phone" if phone else "shift" if fmod(p.seed * 91.0, 1.0) < 0.5 else "idle")


# --- Doors ---

func _halt_of(index: int) -> Halt:
	for halt in _halts:
		if halt.index == index:
			return halt
	return null


func _watch_doors(sim: TrainSim, delta: float) -> void:
	var halt := _halt_of(sim.next_station)
	if halt != null and _ready_for != halt.index and sim.doors == TrainSim.Doors.CLOSED \
			and sim.distance_to_stop() < 45.0 and sim.distance_to_stop() > -5.0 and sim.speed < 9.0:
		_ready_for = halt.index
		_ready_car = 0
	if _ready_car < TrainView.CARS and halt != null:
		_get_ready(halt.index, _ready_car)  # one car in a frame
		_ready_car += 1
	if sim.doors != _last_doors:
		if sim.doors == TrainSim.Doors.OPENING or (sim.doors == TrainSim.Doors.OPEN and _last_doors == TrainSim.Doors.CLOSED):
			_doors_open(halt, sim)
		elif sim.doors == TrainSim.Doors.CLOSING:
			_doors_close(halt)
		_last_doors = sim.doors
	if halt != null and sim.doors == TrainSim.Doors.OPEN and halt.index == _last_stop:
		# Everybody has to leave, so more come to the doors as the first ones go.
		_more_wait -= delta
		if _more_wait <= 0.0:
			_more_wait = 0.25
			_ready_car = (_ready_car + 1) % TrainView.CARS
			_get_ready(halt.index, _ready_car)
			_ready_car += TrainView.CARS
	if halt == null or sim.doors != TrainSim.Doors.OPEN or absf(sim.distance_to_stop()) > MOST_ERROR:
		return
	# Not all doors in the same frame.
	_first_gate = (_first_gate + 1) % 4
	for i in range(_first_gate, _gates.size(), 4):
		_let_through(i, halt, delta * 4.0)


## Those who want to get off come to the doors before the train stops.
func _get_ready(index: int, car: int) -> void:
	var riders: Array[Person] = []
	for p in people:
		if p.frame == car and p.does == Person.Does.REST and p.spot != null and (p.door < 0 or not _gates[p.door].leave.has(p)):
			riders.append(p)
	var share := 1.0 if index == _last_stop else CrowdCast.LEAVING[_step_of(index) % CrowdCast.LEAVING.size()]
	var wanted := floori(riders.size() * share + _rng.randf())
	_shuffle(riders)
	for p in riders:
		if wanted <= 0:
			break
		var door := p.frame * 4 + p.spot.door
		var gate := _gates[door]
		if gate.leave.size() >= 4 or _shut_in(p.spot):
			continue
		wanted -= 1
		var k := gate.leave.size()
		gate.leave.append(p)
		p.door = door
		var place := Vector3(CrowdPlaces.OPEN_SIDE * (0.30 if k < 2 else -0.28), CrowdPlaces.FLOOR,
				CrowdPlaces.door_z(door) + (-0.28 if k % 2 == 0 else 0.28))
		var way := CrowdPlaces.way_out(p.at, p.frame, door)
		way[-1] = place
		_go(p, way, -CrowdPlaces.OPEN_SIDE * PI / 2.0, "idle")


## Somebody holding a strap stands in front of this seat.
func _shut_in(spot: CrowdSpot) -> bool:
	if spot.kind != CrowdSpot.Kind.SEAT:
		return false
	for other: CrowdSpot in _car_spots[spot.car]:
		if other.taken != null and other.side == spot.side and absf(other.at.z - spot.at.z) < 0.42 \
				and (other.kind == CrowdSpot.Kind.STRAP_R or other.kind == CrowdSpot.Kind.STRAP_L):
			return true
	return false


func _doors_open(halt: Halt, sim: TrainSim) -> void:
	for gate in _gates:
		gate.board.clear()
		gate.wait = _rng.randf_range(0.0, 0.6)
	if halt == null or _is_last(sim.next_station):
		return  # nobody boards at the last station
	for spot in halt.near:
		if spot.kind == CrowdSpot.Kind.QUEUE and spot.taken != null and spot.taken.does == Person.Does.REST \
				and spot.taken != _blocker:
			_gates[spot.door].board.append(spot.taken)
	for gate in _gates:
		gate.board.sort_custom(func(a: Person, b: Person) -> bool: return a.spot.row < b.spot.row)


func _let_through(door: int, halt: Halt, delta: float) -> void:
	var gate := _gates[door]
	gate.wait -= delta
	if gate.wait > 0.0 or (gate.leave.is_empty() and gate.board.is_empty()):
		return
	@warning_ignore("integer_division")
	var car := door / 4
	var to_car := _frames[car].affine_inverse() * _frames[halt.frame]
	var in_train := (to_car.affine_inverse() * Vector3(0, 0, CrowdPlaces.door_z(door))).z
	var screen := CrowdPlaces.screen_z(halt.front, door)
	# The two doors seldom stand exactly opposite each other.
	var low := maxf(in_train - TrainMesh.DOOR_HALF, screen - StationParts.DOOR_WIDTH / 2.0)
	var high := minf(in_train + TrainMesh.DOOR_HALF, screen + StationParts.DOOR_WIDTH / 2.0)
	var z0 := clampf((low + high) / 2.0, screen - 0.52, screen + 0.52)
	var z1 := clampf((low + high) / 2.0, in_train - 0.42, in_train + 0.42)

	if not gate.leave.is_empty():
		var p := gate.leave[0]
		if p.does != Person.Does.REST:
			if p.does != Person.Does.TURN:
				gate.wait = 0.1
				return
		gate.leave.pop_front()
		gate.wait = GAP + (0.75 if gate.leave.is_empty() else 0.0)
		if p.spot != null:
			p.spot.taken = null
			p.spot = null
		_change_frame(p, halt.frame)
		var way := PackedVector3Array([Vector3(0.95, CrowdPlaces.FLOOR, z1), Vector3(1.50, CrowdPlaces.FLOOR, z1),
				Vector3(1.86, CrowdPlaces.FLOOR, z0), Vector3(2.75, CrowdPlaces.FLOOR, z0)])
		way.append_array(CrowdPlaces.way_to_stairs(z0, _rng.randf_range(CrowdPlaces.LANE_X.x, CrowdPlaces.LANE_X.y), _rng.randf_range(-0.35, 0.35)))
		_riders -= 1
		_go(p, way, 0.0, "idle", _remove.bind(p))
		return

	var p: Person = gate.board.pop_front()
	var spot := _free_spot(car, door % 4)
	if spot == null or _riders >= SHOWN_ON_BOARD[_level]:
		return  # full: waits for the next train
	gate.wait = GAP
	p.spot.taken = null
	p.spot = spot
	spot.taken = p
	p.door = door
	_riders += 1
	_change_frame(p, car)
	var way := PackedVector3Array()
	for q: Vector3 in [Vector3(2.72, CrowdPlaces.FLOOR, z0), Vector3(1.86, CrowdPlaces.FLOOR, z0), Vector3(1.50, CrowdPlaces.FLOOR, z1), Vector3(0.95, CrowdPlaces.FLOOR, z1)]:
		var inside := to_car * q
		inside.y = CrowdPlaces.FLOOR
		way.append(inside)
	way.append_array(CrowdPlaces.way_in(spot, door))
	if spot.kind == CrowdSpot.Kind.SEAT:
		way[-1] = _before_seat(p, spot)
		_go(p, way, spot.yaw, "idle", _sit_down.bind(p))
	else:
		_go(p, way, spot.yaw, "")


## Where the feet are when a person has just got up from a seat.
func _before_seat(p: Person, spot: CrowdSpot) -> Vector3:
	return spot.at + Basis(Vector3.UP, spot.yaw) * Vector3(0, 0, -(0.2299 * p.height + 0.01))


func _free_spot(car: int, door: int) -> CrowdSpot:
	var best: CrowdSpot = null
	var least := INF
	for spot: CrowdSpot in _car_spots[car]:
		if spot.taken != null:
			continue
		var far := absf(spot.at.z - TrainMesh.DOOR_Z[door])
		if far > 5.0:
			continue
		var cost := far * 0.5 + _rng.randf() * 1.2 + (0.0 if spot.kind == CrowdSpot.Kind.SEAT else 0.9)
		if cost < least and not _shut_in(spot):
			least = cost
			best = spot
	return best


## Nobody stays in a doorway: those in it hurry through, the others keep out.
func _doors_close(halt: Halt) -> void:
	for gate in _gates:
		for p in gate.leave:
			_stay_on(p)
		gate.leave.clear()
		gate.board.clear()
	for p in _movers.duplicate() as Array[Person]:
		if p.door < 0:
			continue
		var out := p.at.x if p.frame >= PLATFORM else p.at.x * CrowdPlaces.OPEN_SIDE
		if p.frame < PLATFORM and out > THRESHOLD and halt != null:
			_go_back(p, halt)
		elif p.frame >= PLATFORM and out < INSIDE:
			_change_frame(p, _car_of(p.door))
			_riders += 1
			_stay_on(p)
		elif out > INSIDE - 0.3 and out < THRESHOLD + 0.5:
			p.speed = HURRY


static func _car_of(door: int) -> int:
	@warning_ignore("integer_division")
	return door / 4


## Did not get out in time: finds a place again.
func _stay_on(p: Person) -> void:
	var door := p.door
	p.door = -1
	if p.spot != null and p.spot.taken == p:
		p.spot.taken = null
	var spot := _free_spot(p.frame, door % 4)
	if spot == null:
		_go(p, PackedVector3Array([Vector3(0.0, CrowdPlaces.FLOOR, p.at.z)]), 0.0, "idle")
		return
	p.spot = spot
	spot.taken = p
	var way := CrowdPlaces.way_in(spot, door)
	if spot.kind == CrowdSpot.Kind.SEAT:
		way[-1] = _before_seat(p, spot)
		_go(p, way, spot.yaw, "idle", _sit_down.bind(p))
	else:
		_go(p, way, spot.yaw, "")


## Too late to board: back to the queue.
func _go_back(p: Person, halt: Halt) -> void:
	p.spot.taken = null
	_riders -= 1
	_change_frame(p, halt.frame)
	var door := p.door
	p.door = -1
	for spot in halt.near:
		if spot.kind == CrowdSpot.Kind.QUEUE and spot.door == door and spot.taken == null:
			spot.taken = p
			p.spot = spot
			break
	_go(p, PackedVector3Array([p.spot.at]), p.spot.yaw, "idle")


# --- Events ---

## Somebody stands in a doorway, so the doors cannot close. Undone by clear_door().
func block_door() -> void:
	var halt := _halt_of(_next)
	if halt == null or _blocker != null:
		return
	_blocker = _nearest_queuer(halt)
	if _blocker == null:
		return
	var z := CrowdPlaces.screen_z(halt.front, _blocker.spot.door)
	_go(_blocker, PackedVector3Array([Vector3(1.95, CrowdPlaces.FLOOR, z + 0.2), Vector3(BLOCKING_X, CrowdPlaces.FLOOR, z + 0.2)]), PI / 2.0, "idle")
	_blocker.speed = HURRY


func clear_door() -> void:
	_send_back(_blocker)
	_blocker = null


## Somebody steps up close to the screen doors before the train comes in.
func near_edge() -> void:
	var halt := _halt_of(_next)
	if halt == null or _edge != null:
		return
	_edge = _nearest_queuer(halt)
	if _edge == null:
		return
	var z := CrowdPlaces.screen_z(halt.front, _edge.spot.door)
	_go(_edge, PackedVector3Array([Vector3(EDGE_X, CrowdPlaces.FLOOR, z)]), PI / 2.0, "phone")


func step_back() -> void:
	_send_back(_edge)
	_edge = null


## Whoever waits nearest the front of the train, or a late arrival if nobody does.
func _nearest_queuer(halt: Halt) -> Person:
	var best: CrowdSpot = null
	for spot in halt.near:
		if spot.kind == CrowdSpot.Kind.QUEUE and spot.taken != null and spot.taken.does == Person.Does.REST \
				and spot.taken != _blocker and spot.taken != _edge \
				and (best == null or spot.door * 10 + spot.row < best.door * 10 + best.row):
			best = spot
	if best != null:
		return best.taken
	for spot in halt.near:
		if spot.kind == CrowdSpot.Kind.QUEUE and spot.taken == null:
			return _new_person(false, spot, halt.frame)
	return null


func _send_back(p: Person) -> void:
	if p != null and p.spot != null:
		_go(p, PackedVector3Array([p.spot.at]), p.spot.yaw, "idle")


# --- Movement ---

func _change_frame(p: Person, frame: int) -> void:
	var t := _frames[frame].affine_inverse() * _frames[p.frame]
	p.at = t * p.at
	p.at.y = CrowdPlaces.FLOOR
	var ahead := t.basis * (Basis(Vector3.UP, p.yaw) * Vector3.FORWARD)
	p.yaw = atan2(-ahead.x, -ahead.z)
	p.frame = frame


## Sends a person along a way. `rest` names the clip at its end, empty for the one of the place.
func _go(p: Person, way: PackedVector3Array, yaw: float, rest: String, then := Callable()) -> void:
	p.path = way
	p.step = 0
	p.final_yaw = yaw
	p.final_clip = view.clip(rest) if rest != "" else _rest_clip(p)
	p.then = then
	if not _movers.has(p):
		_movers.append(p)
	if p.seated:
		p.seated = false
		view.hide_person(p)  # comes back with the standing model
		p.does = Person.Does.GET_UP
		p.clip = view.clip("sit_down")
		p.clip_before = p.clip
		p.phase = 1.0
		p.phase_before = 1.0
		p.mixed = 0.0
		_show(p)
	else:
		_change_clip(p, view.clip("walk"), fmod(p.seed * 5.0, 1.0) if p.clip != view.clip("walk") else p.phase)
		p.does = Person.Does.WALK


func _change_clip(p: Person, clip: int, phase: float) -> void:
	if p.clip == clip:
		return
	p.clip_before = p.clip
	p.phase_before = p.phase
	p.clip = clip
	p.phase = phase
	p.mixed = 1.0


func _sit_down(p: Person) -> void:
	p.does = Person.Does.SIT_DOWN
	p.at = p.spot.at
	p.yaw = p.spot.yaw
	p.clip = view.clip("sit_down")
	p.phase = 0.0
	p.mixed = 0.0
	if not _movers.has(p):
		_movers.append(p)


func _move(p: Person, delta: float) -> void:
	if delta <= 0.0:
		return
	p.mixed = maxf(p.mixed - delta * (4.0 if p.does == Person.Does.WALK else 2.6), 0.0)
	match p.does:
		Person.Does.WALK:
			_walk(p, delta)
		Person.Does.TURN:
			p.yaw = rotate_toward(p.yaw, p.final_yaw, delta * 4.5)
			if p.mixed == 0.0 and absf(angle_difference(p.yaw, p.final_yaw)) < 0.01:
				_arrived(p)
		Person.Does.SIT_DOWN:
			p.phase = minf(p.phase + delta / view.seconds("sit_down"), 1.0)
			if p.phase >= 1.0:
				view.hide_person(p)
				p.seated = true
				p.clip = _rest_clip(p)
				p.clip_before = p.clip
				p.phase = -1.0
				p.does = Person.Does.REST
				p.door = -1
				_movers.erase(p)
				_show(p)
		Person.Does.GET_UP:
			p.phase = maxf(p.phase - delta / (view.seconds("sit_down") * 0.85), 0.0)
			if p.phase <= 0.0:
				if p.spot != null:
					p.at = _before_seat(p, p.spot)
				p.clip = view.clip("idle")
				p.clip_before = p.clip
				p.phase = 0.0
				_change_clip(p, view.clip("walk"), fmod(p.seed * 5.0, 1.0))
				p.does = Person.Does.WALK
	if p.list >= 0:
		view.write(p)


func _walk(p: Person, delta: float) -> void:
	p.look_out -= delta
	if p.look_out <= 0.0:
		p.look_out = 0.25
		p.hold = 0.35 if p.speed < HURRY and _somebody_ahead(p) else 1.0
	p.pace = move_toward(p.pace, p.hold, delta * 2.0)
	var left := p.speed * delta * (1.0 - 0.75 * p.mixed) * p.pace
	p.phase = fposmod(p.phase + left / view.stride(p), 1.0)
	while left > 0.0 and p.step < p.path.size():
		var to := p.path[p.step] - p.at
		var far := to.length()
		if far > 0.02:
			var ahead := atan2(-to.x, -to.z)
			p.yaw = rotate_toward(p.yaw, ahead, delta * 6.5)
		if far > left:
			p.at += to / far * left
			return
		p.at = p.path[p.step]
		left -= far
		p.step += 1
	if p.step >= p.path.size():
		if p.path.size() > 0 and p.at.y < CrowdPlaces.FLOOR - 1.0:
			_arrived(p)
			return
		p.does = Person.Does.TURN
		_change_clip(p, p.final_clip, -1.0)


## Someone going the same way is close in front.
func _somebody_ahead(p: Person) -> bool:
	var ahead := Basis(Vector3.UP, p.yaw) * Vector3.FORWARD
	for q in _movers:
		if q.frame == p.frame and q != p:
			var to := q.at - p.at
			var far := to.dot(ahead)
			if far > 0.0 and far < 0.75 and to.length_squared() < 0.62 and (to - ahead * far).length_squared() < 0.12 \
					and cos(q.yaw - p.yaw) > 0.3:
				return true
	return false


func _arrived(p: Person) -> void:
	p.does = Person.Does.REST
	p.speed = clampf(p.speed, 1.1, 1.25)
	_movers.erase(p)
	if p.spot != null and p.door >= 0 and not _gates[p.door].leave.has(p):
		p.door = -1
	if p.then.is_valid():
		var then := p.then
		p.then = Callable()
		then.call()


# --- Drawing ---

func _refresh(sim: TrainSim) -> void:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null:
		return
	var eye := camera.global_transform
	view.follow(eye.origin)
	# After a cut or a quick turn everybody is looked at again.
	var own := _frames[0].affine_inverse() * eye
	var cut := own.origin.distance_to(_eye.origin) > 3.0 or own.basis.z.dot(_eye.basis.z) < 0.9
	if cut:
		_eye = own
	_turn = (_turn + 1) % REFRESH
	var from := 0 if cut else _turn
	var by := 1 if cut else REFRESH
	var coming := _frames[0].origin
	var moving := sim.speed > 1.0
	for i in range(from, people.size(), by):
		var p := people[i]
		if p.frame == _halts[0].frame or p.frame == _halts[1].frame:
			_look_at_train(p, coming, moving)
		_show(p, eye)


## People on the platform turn their heads to a train that comes in.
func _look_at_train(p: Person, train: Vector3, moving: bool) -> void:
	if p.does != Person.Does.REST or fmod(p.seed * 37.0, 1.0) < 0.34:
		return
	var wanted := (p.seed - 0.5) * 0.6
	var to := _frames[p.frame].affine_inverse() * train - p.at
	if moving and to.length() < 90.0 and to.length() > 6.0:
		wanted = clampf(angle_difference(p.yaw, atan2(-to.x, -to.z)), -1.0, 1.0)
	if absf(wanted - p.look) > 0.03:
		p.look = lerpf(p.look, wanted, 0.35)
		if p.list >= 0:
			view.write(p)


func _show(p: Person, eye := Transform3D.IDENTITY) -> void:
	if eye == Transform3D.IDENTITY:
		var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
		if camera == null:
			return
		eye = camera.global_transform
	var to := _frames[p.frame] * p.at + Vector3.UP - eye.origin
	if to.dot(-eye.basis.z) < -2.5:
		view.hide_person(p)
	else:
		view.show_at(p, to.length())
