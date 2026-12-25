class_name CabSystems
extends RefCounted
## The switches of the cab, the start-up list and the dead man's switch.
## Pure logic, no nodes.
##
## main calls step() every frame after TrainSim.step(). Until the train is ready,
## step() takes away traction in realistic mode, so main need not. It also
## watches the notch, so moving the lever counts as a sign of life; any other
## control input can be reported with poke() (the horn, the doors, the brake).

enum Switch { BATTERY, KEY, PANTOGRAPH, COMPRESSOR, REVERSER, HEADLIGHTS, WIPERS, BRAKE_TEST, VIGILANCE }
enum Step { BATTERY, KEY, PANTOGRAPH, AIR, REVERSER, HEADLIGHTS, BRAKE_TEST, DONE }

## Changing ends: this cab is shut down, the driver walks, the other one is set up.
enum Turn { NONE, REVERSER_OFF, KEY_OUT, WALK, KEY_IN, REVERSER_ON, HEADLIGHTS }

signal changed(control: int)
signal alarm(text: String)

const PANTOGRAPH_TIME := 4.0
## Main reservoir in bar.
const AIR_COLD := 2.0
const AIR_READY := 7.0
const AIR_CUT_IN := 7.5
const AIR_CUT_OUT := 9.0
const AIR_RATE := 0.6
## Brake cylinder in bar at full service.
const BRAKE_FULL := 3.6
const BRAKE_RATE := 2.0
## Dead man's switch: seconds without any input, then seconds of warning.
const VIGILANCE_TIME := 30.0
const WARNING_TIME := 5.0

var main_air := AIR_COLD
var brake_pressure := 0.0
## 0 down to 1 touching the wire.
var pantograph_up := 0.0
var compressor_running := false
var brake_tested := false
## Where the change of ends has got to.
var turn := Turn.NONE

var _values: Array[float] = []
var _latched := false
var _speed := 0.0
var _idle := 0.0
var _notch := 0
var _warned := false
var _full_reached := false


func _init(cold: bool) -> void:
	_values.resize(Switch.size())
	_values.fill(0.0)
	if not cold:
		for s: int in [Switch.BATTERY, Switch.KEY, Switch.PANTOGRAPH, Switch.COMPRESSOR, Switch.REVERSER, Switch.HEADLIGHTS]:
			_values[s] = 1.0
		pantograph_up = 1.0
		main_air = AIR_CUT_OUT - 0.4
		brake_tested = true
		_latched = true


# --- Switches ---

func state(control: int) -> float:
	return _values[control]


## One touch: toggles a switch. The reverser goes between off and forward
## (back is only reached with set_control),
## the wipers off, slow, fast. VIGILANCE only shows the driver is there.
func press(control: int) -> void:
	match control:
		Switch.VIGILANCE:
			poke()
		Switch.REVERSER:
			set_control(control, 1.0 if _values[control] < 0.0 else (0.0 if _values[control] > 0.0 else 1.0))
		Switch.WIPERS:
			set_control(control, fmod(_values[control] + 1.0, 3.0))
		_:
			set_control(control, 0.0 if _values[control] > 0.5 else 1.0)


func set_control(control: int, value: float) -> void:
	poke()
	match control:
		Switch.VIGILANCE:
			return
		Switch.REVERSER:
			value = clampf(roundf(value), -1.0, 1.0)
		Switch.WIPERS:
			value = clampf(roundf(value), 0.0, 2.0)
		_:
			value = 1.0 if value > 0.5 else 0.0
	if value == _values[control]:
		return
	var refused := _refusal(control, value)
	if not refused.is_empty():
		alarm.emit(refused)
		return
	_put(control, value)
	if control == Switch.BATTERY and value == 0.0:
		for s: int in [Switch.KEY, Switch.PANTOGRAPH, Switch.COMPRESSOR, Switch.REVERSER, Switch.HEADLIGHTS, Switch.WIPERS, Switch.BRAKE_TEST]:
			_put(s, 0.0)
		brake_tested = false
		_latched = false
	elif control == Switch.KEY and value == 0.0:
		_put(Switch.REVERSER, 0.0)
		_latched = false
	if turn != Turn.NONE:
		_next_turn()


func _refusal(control: int, value: float) -> String:
	if _speed > 0.0 and control in [Switch.BATTERY, Switch.KEY, Switch.PANTOGRAPH, Switch.REVERSER, Switch.BRAKE_TEST]:
		return "Stop the train first"
	if value != 0.0 and control != Switch.BATTERY:
		if _values[Switch.BATTERY] == 0.0:
			return "Battery is off"
		if control in [Switch.PANTOGRAPH, Switch.REVERSER, Switch.BRAKE_TEST] and _values[Switch.KEY] == 0.0:
			return "Key is not in"
	return ""


func _put(control: int, value: float) -> void:
	if _values[control] != value:
		_values[control] = value
		changed.emit(control)


# --- Start-up ---

func step_done(s: int) -> bool:
	match s:
		Step.BATTERY:
			return _values[Switch.BATTERY] > 0.0
		Step.KEY:
			return _values[Switch.KEY] > 0.0
		Step.PANTOGRAPH:
			return pantograph_up >= 1.0
		Step.AIR:
			return main_air >= AIR_READY
		Step.REVERSER:
			return _values[Switch.REVERSER] > 0.0
		Step.HEADLIGHTS:
			return _values[Switch.HEADLIGHTS] > 0.0
		Step.BRAKE_TEST:
			return brake_tested and _values[Switch.BRAKE_TEST] == 0.0
	return true


## The first thing still to do, or Step.DONE.
func next_step() -> int:
	if ready_to_drive():
		return Step.DONE
	for s in Step.DONE:
		if not step_done(s):
			return s
	return Step.DONE


func step_text(s: int) -> String:
	match s:
		Step.BATTERY:
			return "Switch the battery on"
		Step.KEY:
			return "Put the key in"
		Step.PANTOGRAPH:
			if _values[Switch.PANTOGRAPH] > 0.0:
				return "Pantograph going up"
			return "Raise the pantograph"
		Step.AIR:
			if compressor_running:
				return "Wait for main air"
			return "Start the compressor"
		Step.REVERSER:
			return "Set the reverser to forward"
		Step.HEADLIGHTS:
			return "Switch the headlights on"
		Step.BRAKE_TEST:
			if _values[Switch.BRAKE_TEST] > 0.0:
				return "Check the brake pressure, then release" if _full_reached else "Brake applying"
			return "Brake test: apply full service"
	return "Ready to drive"


# --- Changing ends ---

## The train stands at the turnback mark and the driver has to go to the other cab.
func begin_turn() -> void:
	if turn == Turn.NONE:
		turn = Turn.REVERSER_OFF
		_next_turn()


## The driver has walked: the cab is dark, with the brake on by the lost key.
func arrive_in_cab() -> void:
	if turn != Turn.WALK:
		return
	_put(Switch.HEADLIGHTS, 0.0)
	_put(Switch.WIPERS, 0.0)
	turn = Turn.KEY_IN
	poke()


func turn_text() -> String:
	match turn:
		Turn.REVERSER_OFF:
			return "Set the reverser to off"
		Turn.KEY_OUT:
			return "Take the key out"
		Turn.WALK:
			return "Press CHANGE ENDS to walk to the other cab"
		Turn.KEY_IN:
			return "Put the key in"
		Turn.REVERSER_ON:
			return "Set the reverser to forward"
		Turn.HEADLIGHTS:
			return "Switch the headlights on"
	return ""


## The switch to touch now, -1 for none.
func turn_switch() -> int:
	match turn:
		Turn.REVERSER_OFF, Turn.REVERSER_ON:
			return Switch.REVERSER
		Turn.KEY_OUT, Turn.KEY_IN:
			return Switch.KEY
		Turn.HEADLIGHTS:
			return Switch.HEADLIGHTS
	return -1


## Moves past every step that is done, in whatever order it was done.
func _next_turn() -> void:
	if turn == Turn.REVERSER_OFF and _values[Switch.REVERSER] == 0.0:
		turn = Turn.KEY_OUT
	if turn == Turn.KEY_OUT and _values[Switch.KEY] == 0.0:
		turn = Turn.WALK
	elif turn == Turn.WALK and _values[Switch.KEY] > 0.0:
		turn = Turn.REVERSER_OFF
		_next_turn()
		return
	if turn == Turn.KEY_IN and _values[Switch.KEY] > 0.0:
		turn = Turn.REVERSER_ON
	if turn == Turn.REVERSER_ON and _values[Switch.REVERSER] > 0.0:
		turn = Turn.HEADLIGHTS
	if turn == Turn.HEADLIGHTS and _values[Switch.HEADLIGHTS] > 0.0:
		turn = Turn.NONE


## The headlights are asked for when starting, not while driving.
func ready_to_drive() -> bool:
	return _values[Switch.BATTERY] > 0.0 and _values[Switch.KEY] > 0.0 and pantograph_up >= 1.0 \
			and main_air >= 5.5 and _values[Switch.REVERSER] > 0.0 and _values[Switch.BRAKE_TEST] == 0.0 \
			and (_latched or (brake_tested and main_air >= AIR_READY and _values[Switch.HEADLIGHTS] > 0.0))


# --- Time ---

func poke() -> void:
	_idle = 0.0
	if _warned:
		_warned = false
		_put(Switch.VIGILANCE, 0.0)


func step(delta: float, sim: TrainSim) -> void:
	_speed = sim.speed
	if sim.notch != _notch:
		_notch = sim.notch
		# The emergency brake moves the notch by itself.
		if sim.emergency_reason.is_empty():
			poke()

	pantograph_up = move_toward(pantograph_up, _values[Switch.PANTOGRAPH], delta / PANTOGRAPH_TIME)

	var powered := pantograph_up >= 1.0 and _values[Switch.COMPRESSOR] > 0.0
	if not powered or main_air >= AIR_CUT_OUT:
		compressor_running = false
	elif main_air < AIR_CUT_IN:
		compressor_running = true
	if compressor_running:
		main_air = minf(main_air + AIR_RATE * delta, AIR_CUT_OUT)

	var applied := _values[Switch.BRAKE_TEST] > 0.0
	var full := BRAKE_FULL * clampf(main_air / AIR_READY, 0.0, 1.0)
	brake_pressure = move_toward(brake_pressure, full if applied or sim.notch <= -4 else maxf(-sim.notch / 4.0 * full, 0.0), BRAKE_RATE * delta)
	if applied and brake_pressure >= BRAKE_FULL - 0.01:
		_full_reached = true
		brake_tested = true
	elif not applied:
		_full_reached = false

	if ready_to_drive():
		_latched = true
	elif sim.mode == TrainSim.Mode.REALISTIC and sim.notch > 0:
		sim.set_notch(0)
		alarm.emit("Not ready to drive")

	_watch_driver(delta, sim)


func _watch_driver(delta: float, sim: TrainSim) -> void:
	if sim.mode != TrainSim.Mode.REALISTIC or sim.speed < 0.5 or not sim.emergency_reason.is_empty():
		poke()
		return
	_idle += delta
	if not _warned and _idle >= VIGILANCE_TIME:
		_warned = true
		_put(Switch.VIGILANCE, 1.0)
		alarm.emit("Are you there? Touch a control")
	if _idle >= VIGILANCE_TIME + WARNING_TIME:
		poke()
		sim.emergency_brake()
