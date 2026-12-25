class_name SoloSignals
extends RefCounted
## The signals for a line without other trains: the interlocking with the
## player's train alone in it. The same questions as Traffic, so Main asks
## whichever of the two is on.

const TICK := 0.25
const ASK_REACH := 420.0

var _lock: Interlocking
var _me := TrafficTrain.new()
var _sim: TrainSim
var _left := 0.0


func _init(map: LineMap) -> void:
	_lock = Interlocking.new(map)


func step(delta: float, leg: int, sim: TrainSim) -> void:
	if leg != _me.leg or sim != _sim:
		_me.block_leg = -1
		_left = TICK
	_sim = sim
	_me.leg = leg
	_me.front_m = sim.position_m
	_me.speed = sim.speed
	_me.next_stop = sim.next_station
	_me.may_leave = sim.doors == TrainSim.Doors.CLOSED
	_left += delta
	if _left >= TICK:
		_left = 0.0
		if _me.may_leave and not sim.trip_finished:
			_lock.ask_ahead(_me, ASK_REACH)
		_lock.update([_me])


func aspects() -> Dictionary:
	return _lock.aspects()


func player_authority_m() -> float:
	return _lock.authority_m(_me.leg, _me.front_m)


func reason_for_red() -> String:
	return "Waiting for the points" if player_authority_m() < INF else ""
