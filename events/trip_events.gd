class_name TripEvents
extends RefCounted
## What happens on a trip, and what it costs. Pure logic, no nodes of its own.
##
## main calls step() after TrainSim.step(), and horn() when the horn is used.
## What happens where is decided in _init from the seed, so a trip can be
## played again. Nobody is ever hit or hurt: people near the edge step back.

enum Kind { RUSH_HOUR, BLOCKED_DOOR, SLIPPERY, NEAR_EDGE, RED_SIGNAL }

signal started(kind: int, text: String)
signal ended(kind: int)
signal penalty(points: float, text: String)
signal trip_failed(text: String)

const RUSH_DWELL := 18.0
## Seconds after the doors are open again before they may close.
const REOPEN_PAUSE := 4.0
## Metres to the stop marker when somebody is seen at the edge, and when it is too late to sound.
const EDGE_SEEN := 220.0
const EDGE_LATE := 90.0
## Metres before the signal where it is first seen as red.
const SIGNAL_SEEN := Vector2(450.0, 250.0)
## Seconds a stopped train waits, and the longest the signal stays red.
const SIGNAL_WAIT := 10.0
const SIGNAL_LONGEST := 75.0
const EMERGENCY_POINTS := 10.0
const EMERGENCIES_ALLOWED := 2
const HORN_POINTS := 10.0
const SPEED_POINTS := 3.0

var rush_hour := false
var slippery := false
## Stations (arrived at) with a blocked door, and with somebody at the edge.
var blocked_at: Array[int] = []
var edge_at: Array[int] = []
## Stations after which the signal half way to the next one is red.
var red_after: Array[int] = []
var failed := false
var emergencies := 0

var _route: RouteData
var _realistic := false
var _traffic := false
var _active := {}
var _sim: TrainSim
var _crowd: Node
var _done_door := -1
var _done_edge := -1
var _done_red := -1
var _open_time := 0.0
var _signal_m := 0.0
var _red_time := 0.0
var _stood := 0.0


func _init(seed: int, setup: TripSetup, route: RouteData) -> void:
	_route = route
	_realistic = setup.mode == TrainSim.Mode.REALISTIC
	rush_hour = (setup.hour >= 8.15 and setup.hour <= 10.0) or (setup.hour >= 16.5 and setup.hour <= 19.1)
	slippery = _realistic and setup.weather == TripSetup.Weather.RAIN
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var door_chance := (0.3 if _realistic else 0.1) * (1.6 if rush_hour else 1.0)
	for i in range(setup.start_station, route.stations.size() - 1):
		if rng.randf() < door_chance and i > setup.start_station:
			blocked_at.append(i)
		if _realistic and rng.randf() < 0.3 and i > setup.start_station:
			edge_at.append(i)
		if _realistic and rng.randf() < 0.25 and _signal_after(i) > 0.0:
			red_after.append(i)


func is_active(kind: int) -> bool:
	return _active.has(kind)


func signal_red() -> bool:
	return _active.has(Kind.RED_SIGNAL)


## With other trains on the line the signals are red for a reason, so none here.
func set_traffic(on: bool) -> void:
	_traffic = on
	if on and signal_red():
		_end(Kind.RED_SIGNAL)


## Metres to the red signal, INF when there is none.
func distance_to_signal() -> float:
	return _signal_m - _sim.position_m if signal_red() else INF


## Chainage of the red signal, -1 when there is none.
func red_signal_m() -> float:
	return _signal_m if signal_red() else -1.0


## The driver sounded the horn: whoever is near the edge steps back.
func horn() -> void:
	if _active.has(Kind.NEAR_EDGE):
		_step_back()


func step(delta: float, sim: TrainSim, crowd: Node) -> void:
	_crowd = crowd
	if _sim != sim:
		_sim = sim
		sim.emergency.connect(_on_emergency)
		sim.overspeed.connect(_on_overspeed)
		sim.passed_red.connect(_fail.bind("You passed a red signal."))
	if failed or sim.trip_finished:
		return
	if rush_hour and not _active.has(Kind.RUSH_HOUR):
		sim.min_dwell = RUSH_DWELL
		_start(Kind.RUSH_HOUR, "Rush hour. Doors stay open longer")
	if slippery and sim.speed > 0.0 and not _active.has(Kind.SLIPPERY):
		_start(Kind.SLIPPERY, "Wet rails. Brake early and use less power")
	_blocked_door(delta, sim)
	_near_edge(sim)
	if not _traffic:
		_red_signal(delta, sim)


# --- Blocked door ---

func _blocked_door(delta: float, sim: TrainSim) -> void:
	var at := sim.next_station
	if sim.doors == TrainSim.Doors.CLOSING and at != _done_door and blocked_at.has(at):
		if not _active.has(Kind.BLOCKED_DOOR):
			_open_time = 0.0
			_tell_crowd(&"block_door")
			_start(Kind.BLOCKED_DOOR, "Door blocked. Wait, then close again")
		# The passenger is in the doorway by the time the leaves come near.
		if sim.door_fraction < 0.6:
			_done_door = at
			sim.reopen_doors(REOPEN_PAUSE)
	elif _active.has(Kind.BLOCKED_DOOR) and sim.doors == TrainSim.Doors.OPEN:
		_open_time += delta
		if _open_time >= REOPEN_PAUSE - 1.5:
			_tell_crowd(&"clear_door")
			_end(Kind.BLOCKED_DOOR)


# --- Near the edge ---

func _near_edge(sim: TrainSim) -> void:
	var at := sim.next_station
	var left := sim.distance_to_stop()
	if not _active.has(Kind.NEAR_EDGE):
		if at != _done_edge and edge_at.has(at) and sim.doors == TrainSim.Doors.CLOSED \
				and left < EDGE_SEEN and left > EDGE_LATE + 40.0 and sim.speed > 3.0:
			_done_edge = at
			_tell_crowd(&"near_edge")
			_start(Kind.NEAR_EDGE, "Passenger near the edge. Sound the horn")
	elif at != _done_edge or left < EDGE_LATE:
		# A train that stopped or crept has given them time to see it.
		if sim.speed > 5.0:
			penalty.emit(HORN_POINTS, "No horn for a passenger near the edge")
		_step_back()


func _step_back() -> void:
	_tell_crowd(&"step_back")
	_end(Kind.NEAR_EDGE)


# --- Red signal ---

## Where the signal half way to the next station stands, -1 where there is none.
func _signal_after(i: int) -> float:
	var end: float = _route.stations[i].platform_end_m
	var ahead: float = _route.stations[i + 1].platform_start_m
	return roundf((ahead + end) / 2.0) if ahead - end > 500.0 else -1.0


func _red_signal(delta: float, sim: TrainSim) -> void:
	if not _active.has(Kind.RED_SIGNAL):
		var i := sim.next_station - 1
		if i < 0 or i == _done_red or not red_after.has(i) or sim.doors != TrainSim.Doors.CLOSED:
			return
		var m := _signal_after(i)
		var left := m - sim.position_m
		if left <= SIGNAL_SEEN.x and left >= SIGNAL_SEEN.y:
			_done_red = i
			_signal_m = m
			_red_time = 0.0
			_stood = 0.0
			_start(Kind.RED_SIGNAL, "Red signal ahead. Stop before it")
		return
	if sim.position_m > _signal_m + 0.5:
		_fail("You passed a red signal.")
		return
	_red_time += delta
	_stood = _stood + delta if sim.speed == 0.0 and _signal_m - sim.position_m < 250.0 else 0.0
	if _stood >= SIGNAL_WAIT or (_red_time >= SIGNAL_LONGEST and sim.speed < 3.0):
		_end(Kind.RED_SIGNAL)


# --- Penalties ---

func _on_emergency(reason: String) -> void:
	if failed or reason == "Red signal passed":
		return
	emergencies += 1
	penalty.emit(EMERGENCY_POINTS, "Emergency brake")
	if _realistic and emergencies > EMERGENCIES_ALLOWED:
		_fail("The emergency brake came on %d times." % emergencies)


func _on_overspeed(active: bool) -> void:
	if active and _realistic and not failed:
		penalty.emit(SPEED_POINTS, "Over the speed limit")


func _fail(text: String) -> void:
	if not failed:
		failed = true
		trip_failed.emit(text)


# --- Helpers ---

func _start(kind: int, text: String) -> void:
	_active[kind] = true
	started.emit(kind, text)


func _end(kind: int) -> void:
	_active.erase(kind)
	ended.emit(kind)


func _tell_crowd(method: StringName) -> void:
	if _crowd != null and _crowd.has_method(method):
		_crowd.call(method)
