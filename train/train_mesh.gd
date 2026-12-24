class_name TrainMesh
extends RefCounted
## Sizes and shapes of the train, shared by the model builder
## (train/tools/build_model.gd), TrainView and the tests.
##
## Car space: origin at rail top in the middle of the car, -Z forward, +Y up,
## so the driver's left is -X. Metres.

const CAR_LENGTH := 19.8
const HALF_BODY := 9.7
const HALF_WIDTH := 1.475
const INNER_WIDTH := 1.36
const BODY_BOTTOM := 0.95
const FLOOR := 1.13
const CEILING := 3.35
const STRIPE_LOW := 3.2
const SHOULDER := 3.3
const ROOF_TOP := 3.85
const TOP := 4.1
const BOGIE := 6.9
const AXLE := 1.05
const WHEEL_RADIUS := 0.43

## Evenly spaced along the whole train, to match the platform screen doors.
const DOOR_Z: Array[float] = [-7.425, -2.475, 2.475, 7.425]
const DOOR_HALF := 0.7
const DOOR_TOP := 3.05
const WINDOW_Z: Array[float] = [-4.95, 0.0, 4.95]
const WINDOW_HALF := 0.9
const WINDOW_LOW := 1.95
const WINDOW_HIGH := 2.93

const CAB_WALL := -8.18
const FRONT := -9.9
const NOSE_START := -8.9
## The front unrolled: s runs round it from the middle, positive to the right,
## t runs up it. The livery sheet and the windows use the same numbers.
const NOSE_LOW := 0.85
const NOSE_HIGH := 4.2
const NOSE_SIDE := 2.24
const SCREEN_LOW := 2.06
const SCREEN_HIGH := 3.16
const SCREEN_LEFT := Vector2(-1.2, 0.6)
const SCREEN_DOOR := Vector2(0.66, 1.2)

## Wipers at rest: pivot and middle of the blade, unrolled (s, t, s, t). Two on the
## big window, one on the door window.
const WIPERS: Array[Vector4] = [Vector4(-0.05, 1.93, -0.52, 2.17), Vector4(-0.62, 1.93, -1.02, 2.20),
		Vector4(0.84, 1.93, 1.10, 2.62)]

const PANTOGRAPH := Vector3(0.0, 3.92, -7.9)
const ARM_LOW := 1.05
const ARM_HIGH := 1.15


## Half width of the body at a height, with rounded shoulders and a gentle crown.
static func half_width(y: float) -> float:
	if y <= SHOULDER:
		return HALF_WIDTH
	var up := minf((y - SHOULDER) / (ROOF_TOP - SHOULDER), 1.0)
	return HALF_WIDTH * pow(maxf(1.0 - pow(up, 2.6), 0.0), 1.0 / 2.6)


## A point on the front. inset moves it into the cab.
static func nose_point(s: float, t: float, inset := 0.0) -> Vector3:
	var y := t
	var lean := 0.0
	if t > 1.8:
		var over := t - 1.8
		lean = 0.19 * (over - 0.1) if over > 0.2 else 0.19 * over * over / 0.4
	if t > STRIPE_LOW:
		var a := minf((t - STRIPE_LOW) / 1.0, 1.0) * PI / 2.0
		y = STRIPE_LOW + (ROOF_TOP - STRIPE_LOW) * sin(a)
		lean = 0.19 * (y - 1.9) + 0.5 * (1.0 - cos(a))
	var width := half_width(y) / HALF_WIDTH
	var side := absf(s)
	var x := side
	var back := 0.10 * (side / 1.2) * (side / 1.2)
	if side > 1.74:
		x = HALF_WIDTH
		back = 0.5 + side - 1.74
	elif side > 1.2:
		var k := (side - 1.2) / 0.54
		var p := Vector2(1.2, 0.10).lerp(Vector2(1.43, 0.14), k).lerp(Vector2(1.43, 0.14).lerp(Vector2(HALF_WIDTH, 0.5), k), k)
		x = p.x
		back = p.y
	var point := Vector3(signf(s) * x * width, y, FRONT + lean + back * (1.0 - lean))
	if inset > 0.0:
		point -= nose_normal(s, t) * inset
	return point


## The pivot of a wiper, with Z into the cab, so that turning it about Z sweeps the glass.
static func wiper_frame(i: int) -> Transform3D:
	var into := -nose_normal(WIPERS[i].x, 2.4)
	var right := Vector3.UP.cross(into).normalized()
	return Transform3D(Basis(right, into.cross(right), into), nose_point(WIPERS[i].x, WIPERS[i].y))


static func nose_normal(s: float, t: float) -> Vector3:
	var e := 0.01
	var ds := nose_point(s + e, t) - nose_point(s - e, t)
	var top := minf(t, NOSE_HIGH - 0.02)
	var dt := nose_point(s, top + e) - nose_point(s, top - e)
	return dt.cross(ds).normalized()


## Place of a point of the front on the livery sheet, 0 to 1.
static func nose_uv(s: float, t: float) -> Vector2:
	return Vector2(230.0 - 100.0 * s, 425.0 - 100.0 * t) / 460.0
