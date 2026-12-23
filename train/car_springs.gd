class_name CarSprings
extends RefCounted
## Sprung movement of one car body on its bogies: it leans out of curves, dips
## under braking, squats under power and floats a little at speed.

const STIFFNESS := 46.0
const DAMPING := 5.0
const MAX_STEP := 1.0 / 120.0
const LEAN := 0.011  # rad per m/s2
const DIP := 0.0035
## The body turns about this height when it leans.
const ROLL_CENTRE := 0.75

var offset := Transform3D.IDENTITY

var _x := Vector3.ZERO  # pitch, roll, heave
var _v := Vector3.ZERO
var _phase: float


func _init(index: int) -> void:
	_phase = index * 2.3


## curvature in 1/m, positive to the left. travel in m keeps the floating in step with the track.
func update(delta: float, accel: float, speed: float, curvature: float, travel: float) -> void:
	var lateral := clampf(speed * speed * curvature, -1.6, 1.6)
	var rush := clampf(speed / 28.0, 0.0, 1.0)
	var target := Vector3(clampf(accel, -1.4, 1.4) * DIP,
			-lateral * LEAN + sin(travel * 0.17 + _phase) * 0.0016 * rush,
			sin(travel * 0.23 + _phase * 1.7) * 0.005 * rush)
	var left := minf(delta, 0.1)
	while left > 0.0:
		var h := minf(left, MAX_STEP)
		_v += ((target - _x) * STIFFNESS - _v * DAMPING) * h
		_x += _v * h
		left -= h
	var turn := Basis.from_euler(Vector3(_x.x, 0.0, _x.y))
	var centre := Vector3(0.0, ROLL_CENTRE, 0.0)
	offset = Transform3D(turn, centre - turn * centre + Vector3(0.0, _x.z, 0.0))


func settle() -> void:
	_x = Vector3.ZERO
	_v = Vector3.ZERO
	offset = Transform3D.IDENTITY
