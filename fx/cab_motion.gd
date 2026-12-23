class_name CabMotion
extends RefCounted
## Spring-damped cab suspension, for every graphics level. The cab dips under
## braking, leans in curves and picks up a light rail-joint shake with speed.
## Apply `offset` to the camera's local transform.

const STIFFNESS := 42.0
const DAMPING := 7.0
const MAX_STEP := 1.0 / 120.0

var offset := Transform3D.IDENTITY
var strength := 1.0

var _x := Vector3.ZERO  # pitch (rad), roll (rad), heave (m)
var _v := Vector3.ZERO
var _travel := 0.0


## accel in m/s2, speed in m/s, curvature in 1/m (positive turns left).
func update(delta: float, accel: float, speed: float, curvature: float) -> void:
	var lateral := clampf(speed * speed * curvature, -1.6, 1.6)
	var target := Vector3(clampf(accel, -1.4, 1.4) * 0.008, -lateral * 0.010, 0.0)
	var left := minf(delta, 0.1)
	while left > 0.0:
		var h := minf(left, MAX_STEP)
		_travel += speed * h
		# Rail joints every 25 m, felt as a short vertical knock.
		var knock := exp(-fmod(_travel, 25.0) * 1.8) * clampf(speed / 22.0, 0.0, 1.0)
		_v += ((target - _x) * STIFFNESS - _v * DAMPING) * h
		_v.z -= knock * 0.12 * h * 10.0
		_x += _v * h
		left -= h
	offset = Transform3D(Basis.from_euler(Vector3(_x.x, 0.0, _x.y) * strength), Vector3(0.0, _x.z * strength, 0.0))


func reset() -> void:
	_x = Vector3.ZERO
	_v = Vector3.ZERO
	_travel = 0.0
	offset = Transform3D.IDENTITY
