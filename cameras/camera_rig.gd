class_name CameraRig
extends Node3D
## The three views: driver's cab, outside and passenger seat.
##
## The camera position is worked out directly from the train position every
## frame, with nothing lagging behind it, so it cannot shake at speed. Only
## changes the player makes (turning, zooming) are smoothed.

enum View { CAB, OUTSIDE, PASSENGER }

const VIEW_COUNT := 3
## Radians per screen unit of drag.
const LOOK_SPEED := 0.0032
const ORBIT_SPEED := 0.0050
const SMOOTHING := 18.0

const CAB_YAW := deg_to_rad(80.0)
const CAB_PITCH_DOWN := deg_to_rad(-40.0)
const CAB_PITCH_UP := deg_to_rad(30.0)
const SEAT_YAW := deg_to_rad(110.0)
const SEAT_PITCH_DOWN := deg_to_rad(-35.0)
const SEAT_PITCH_UP := deg_to_rad(30.0)
const ORBIT_PITCH_LOW := deg_to_rad(4.0)
const ORBIT_PITCH_HIGH := deg_to_rad(70.0)

const ZOOM_NEAR := 18.0
const ZOOM_FAR := 90.0
const ZOOM_START := 34.0
## The outside view circles a point this far behind the train front.
const FOCUS_BACK := 14.0
const FOCUS_HEIGHT := 2.4

## Heights are above the rails, sides are measured from the player's track.
## Beside the line the camera may come down low. Over the two tracks it stays
## above the wires and poles.
const LOW_BESIDE := 2.2
const LOW_OVER_LINE := 7.4
const LINE_LEFT := -3.5
const LINE_RIGHT := 8.0
## At a station it goes under the roof instead, or looks in below the roof edge,
## so the roof never hides the train.
const STATION_LEFT := -7.2
const STATION_RIGHT := 11.6
const STATION_LOW := 3.0
const UNDER_ROOF_LOW := 5.45
const UNDER_ROOF_HIGH := 6.2
const STATION_FULL := 12.0
const STATION_EASE := 100.0

## Mali depth buffers are coarse, so the near plane is as far out as each view allows.
const NEAR_INSIDE := 0.12
const NEAR_OUTSIDE := 1.0
const FAR := 1500.0

## 0 cab, 1 outside, 2 passenger.
var current: int = View.CAB: set = _set_current

var camera: Camera3D

var _view: TrainView
var _yaw := 0.0
var _pitch := 0.0
var _zoom := ZOOM_START
var _shown_yaw := 0.0
var _shown_pitch := 0.0
var _shown_zoom := ZOOM_START
var _fingers := {}
var _mouse_down := false


func _init() -> void:
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.far = FAR
	add_child(camera)
	_reset_look()


func setup(view: TrainView) -> void:
	_view = view
	camera.make_current()


func next_camera() -> void:
	current = (current + 1) % VIEW_COUNT


func update_from(sim: TrainSim, route: RouteData, delta: float) -> void:
	var t := 1.0 - exp(-SMOOTHING * maxf(delta, 0.0))
	_shown_yaw = lerpf(_shown_yaw, _yaw, t)
	_shown_pitch = lerpf(_shown_pitch, _pitch, t)
	_shown_zoom = lerpf(_shown_zoom, _zoom, t)
	if current == View.OUTSIDE:
		camera.global_transform = _outside_transform(sim.position_m, route)
	elif _view != null:
		var eye := _view.cab_transform() if current == View.CAB else _view.passenger_transform()
		var look := Basis(Vector3.UP, _shown_yaw) * Basis(Vector3.RIGHT, _shown_pitch)
		camera.global_transform = Transform3D(eye.basis.orthonormalized() * look, eye.origin)


## Turns the view by a drag of `by` screen units.
func look_by(by: Vector2) -> void:
	if current == View.OUTSIDE:
		_yaw -= by.x * ORBIT_SPEED
		_pitch += by.y * ORBIT_SPEED
	else:
		# The scene follows the finger, as in a photo viewer.
		_yaw += by.x * LOOK_SPEED
		_pitch += by.y * LOOK_SPEED
	_limit()


func zoom_by(factor: float) -> void:
	if current == View.OUTSIDE and factor > 0.0:
		_zoom = clampf(_zoom * factor, ZOOM_NEAR, ZOOM_FAR)


func _set_current(v: int) -> void:
	v = posmod(v, VIEW_COUNT)
	if v == current:
		return
	current = v
	_reset_look()


func _reset_look() -> void:
	_fingers.clear()
	_mouse_down = false
	_yaw = deg_to_rad(-28.0) if current == View.OUTSIDE else 0.0
	_pitch = deg_to_rad(12.0) if current == View.OUTSIDE else 0.0
	_zoom = ZOOM_START
	_shown_yaw = _yaw
	_shown_pitch = _pitch
	_shown_zoom = _zoom
	camera.near = NEAR_OUTSIDE if current == View.OUTSIDE else NEAR_INSIDE
	camera.fov = 50.0 if current == View.OUTSIDE else 58.0


func _limit() -> void:
	match current:
		View.CAB:
			_yaw = clampf(_yaw, -CAB_YAW, CAB_YAW)
			_pitch = clampf(_pitch, CAB_PITCH_DOWN, CAB_PITCH_UP)
		View.PASSENGER:
			_yaw = clampf(_yaw, -SEAT_YAW, SEAT_YAW)
			_pitch = clampf(_pitch, SEAT_PITCH_DOWN, SEAT_PITCH_UP)
		_:
			_pitch = clampf(_pitch, ORBIT_PITCH_LOW, ORBIT_PITCH_HIGH)


func _outside_transform(front_m: float, route: RouteData) -> Transform3D:
	var focus_m := front_m - FOCUS_BACK
	var focus := route.transform_at(focus_m).origin + Vector3.UP * FOCUS_HEIGHT
	# Heading from two points far apart, so joints in the track cannot jerk it.
	var ahead := route.transform_at(focus_m + 25.0).origin - route.transform_at(focus_m - 25.0).origin
	var heading := atan2(-ahead.x, -ahead.z)
	var turn := Basis(Vector3.UP, heading + _shown_yaw)
	var eye := focus + turn * Vector3(0.0, sin(_shown_pitch), cos(_shown_pitch)) * _shown_zoom
	eye.y = clear_height(eye, focus_m, route)
	return Transform3D(Basis.looking_at(focus - eye, Vector3.UP), eye)


## Height for a camera at `eye` that keeps it out of the viaduct, the train and
## the stations. Changes smoothly along and across the line.
func clear_height(eye: Vector3, focus_m: float, route: RouteData) -> float:
	var m := focus_m
	var rail := route.transform_at(m)
	for i in 4:
		m += (eye - rail.origin).dot(-rail.basis.z)
		rail = route.transform_at(m)
	var side := (eye - rail.origin).dot(rail.basis.x)
	var height := eye.y - rail.origin.y

	var open := maxf(height, lerpf(LOW_OVER_LINE, LOW_BESIDE, _outside(side, LINE_LEFT, LINE_RIGHT, 3.5)))
	var near := maxf(_station_weight(focus_m, route), _station_weight(m, route))
	if near > 0.0:
		var low := lerpf(UNDER_ROOF_LOW, STATION_LOW, _outside(side, STATION_LEFT, STATION_RIGHT, 3.5))
		var reach := maxf(1.0, side / (STATION_LEFT if side < 0.0 else STATION_RIGHT))
		var high := FOCUS_HEIGHT + (UNDER_ROOF_HIGH - FOCUS_HEIGHT) * reach
		open = lerpf(open, clampf(height, low, high), near)
	return rail.origin.y + open


## 0 between `left` and `right`, rising to 1 at `ease_over` metres outside.
func _outside(side: float, left: float, right: float, ease_over: float) -> float:
	return smoothstep(0.0, ease_over, maxf(left - side, side - right))


## 1 at a station, 0 well away from it.
func _station_weight(m: float, route: RouteData) -> float:
	var away := INF
	for station in route.stations:
		away = minf(away, maxf(float(station["platform_start_m"]) - m, m - float(station["platform_end_m"])))
	return 1.0 - smoothstep(STATION_FULL, STATION_EASE, away)


# --- Input. The Hud takes its own touches first, so these are all free ones. ---

func _unhandled_input(event: InputEvent) -> void:
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventScreenTouch:
		if event.pressed and not event.canceled:
			_fingers[event.index] = event.position
		else:
			_fingers.erase(event.index)
	elif event is InputEventScreenDrag:
		_drag(event.index, event.position)
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_mouse_down = event.pressed
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom_by(0.9)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom_by(1.1)
	elif event is InputEventMouseMotion and _mouse_down:
		look_by(event.relative)


func _drag(index: int, point: Vector2) -> void:
	if not _fingers.has(index):
		return
	var before: Vector2 = _fingers[index]
	if _fingers.size() == 1:
		look_by(point - before)
	elif _fingers.size() == 2:
		for other: int in _fingers:
			if other != index:
				var fixed: Vector2 = _fingers[other]
				zoom_by(maxf(fixed.distance_to(before), 40.0) / maxf(fixed.distance_to(point), 40.0))
	_fingers[index] = point


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_PAUSED, NOTIFICATION_UNPAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			_fingers.clear()
			_mouse_down = false
