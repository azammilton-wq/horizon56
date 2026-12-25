class_name CameraRig
extends Node3D
## The three views: driver's cab, outside and passenger seat.
##
## The camera position is worked out directly from the train position every
## frame, with nothing lagging behind it, so it cannot shake at speed. Only
## changes the player makes (turning, zooming) are smoothed.
##
## Cab: the driver's eye on the sprung car body, plus the seat movement of CabMotion.
##
## Outside, until the player drags or zooms: a chase view from behind that draws
## back gently as the train speeds up, and at each station a camera beside the
## track just past the stop mark, which watches the train come in and leave.
## After a drag or zoom the camera circles the train where the player puts it,
## until the view is changed.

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

const ZOOM_NEAR := 12.0
const ZOOM_FAR := 90.0
const ZOOM_START := 30.0
## The outside view circles a point this far behind the train front.
const FOCUS_BACK := 14.0

## Chase view, standing and at full speed.
const CHASE_YAW := Vector2(-58.0, -42.0)
const CHASE_PITCH := Vector2(10.0, 8.0)
const CHASE_ZOOM := Vector2(27.0, 36.0)
const CHASE_SPEED := 100.0 / 3.6
const CHASE_EASE := 0.35  # share of the difference per second

## Station view: over the other track, past the stop mark.
## Near enough that the stop board does not stand in front of the train.
const TRACKSIDE_AHEAD := 7.0
const TRACKSIDE_SIDE := Track.TRACK_SPACING + 1.2
## Below the wires.
const TRACKSIDE_HEIGHT := 3.9
## Aims this many degrees low, because the desk covers the bottom of the screen.
const TRACKSIDE_DOWN := 6.0
const TRACKSIDE_FOV := 48.0
## Shown while the train front is this far before (x) or past (y) the mark.
const TRACKSIDE_SPAN := Vector2(70.0, 5.0)
const CAB_MOTION_STRENGTH := 0.8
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
## False once the player has moved the outside camera.
var _auto := true
var _trackside := false
var _rush := 0.0
var _motion := CabMotion.new()
var _last_m := INF


func _init() -> void:
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.far = FAR
	add_child(camera)
	_motion.strength = CAB_MOTION_STRENGTH
	_reset_look()


func setup(view: TrainView) -> void:
	_view = view
	camera.make_current()


func next_camera() -> void:
	current = (current + 1) % VIEW_COUNT


## Faces ahead again, as a driver does who sits down in the other cab.
func look_ahead() -> void:
	_reset_look()


func update_from(sim: TrainSim, route: RouteData, delta: float) -> void:
	var t := 1.0 - exp(-SMOOTHING * maxf(delta, 0.0))
	_shown_yaw = lerpf(_shown_yaw, _yaw, t)
	_shown_pitch = lerpf(_shown_pitch, _pitch, t)
	_shown_zoom = lerpf(_shown_zoom, _zoom, t)
	if absf(sim.position_m - _last_m) > 20.0:  # a new trip
		_motion.reset()
		_rush = 0.0
	_last_m = sim.position_m
	_rush = lerpf(_rush, clampf(sim.speed / CHASE_SPEED, 0.0, 1.0), 1.0 - exp(-CHASE_EASE * maxf(delta, 0.0)))

	if current == View.OUTSIDE:
		var stop := _station_shown(sim.position_m, route) if _auto else NAN
		_trackside = not is_nan(stop)
		if _trackside:
			camera.global_transform = _trackside_transform(stop, sim.position_m, route)
		else:
			if _auto:
				_yaw = deg_to_rad(lerpf(CHASE_YAW.x, CHASE_YAW.y, _rush))
				_pitch = deg_to_rad(lerpf(CHASE_PITCH.x, CHASE_PITCH.y, _rush))
				_zoom = lerpf(CHASE_ZOOM.x, CHASE_ZOOM.y, _rush)
				_shown_yaw = _yaw
				_shown_pitch = _pitch
				_shown_zoom = _zoom
			camera.global_transform = _outside_transform(sim.position_m, route)
		camera.fov = TRACKSIDE_FOV if _trackside else 50.0
	elif _view != null:
		var look := Transform3D(Basis(Vector3.UP, _shown_yaw) * Basis(Vector3.RIGHT, _shown_pitch), Vector3.ZERO)
		var eye := _view.cab_transform() if current == View.CAB else _view.passenger_transform()
		if current == View.CAB:
			_motion.update(delta, sim.accel, sim.speed, _view.curvature())
			look = _motion.offset * look
		camera.global_transform = Transform3D(eye.basis.orthonormalized(), eye.origin) * look


## Turns the view by a drag of `by` screen units.
func look_by(by: Vector2) -> void:
	if current == View.OUTSIDE:
		_take_over()
		_yaw -= by.x * ORBIT_SPEED
		_pitch += by.y * ORBIT_SPEED
	else:
		# The scene follows the finger, as in a photo viewer.
		_yaw += by.x * LOOK_SPEED
		_pitch += by.y * LOOK_SPEED
	_limit()


func zoom_by(factor: float) -> void:
	if current == View.OUTSIDE and factor > 0.0:
		_take_over()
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
	_auto = true
	_trackside = false
	_motion.reset()
	_yaw = deg_to_rad(CHASE_YAW.x) if current == View.OUTSIDE else 0.0
	_pitch = deg_to_rad(CHASE_PITCH.x) if current == View.OUTSIDE else 0.0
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


## The player moves the outside camera: go on from what is on the screen.
func _take_over() -> void:
	if not _auto:
		return
	_auto = false
	if _trackside:
		# From here the camera looks back at the front from the right-hand side.
		_yaw = deg_to_rad(148.0)
		_pitch = deg_to_rad(6.0)
		_zoom = 24.0
		_shown_yaw = _yaw
		_shown_pitch = _pitch
		_shown_zoom = _zoom


## The stop mark of the station that the trackside camera shows, or NAN.
func _station_shown(front_m: float, route: RouteData) -> float:
	for station in route.stations:
		if not has_platform(station):
			continue
		var past := front_m - float(station["stop_m"])
		if past > -TRACKSIDE_SPAN.x and past < TRACKSIDE_SPAN.y:
			return station["stop_m"]
	return NAN


## The mark of a turnback is on its route like a station, but has no platform.
static func has_platform(station: Dictionary) -> bool:
	return not station.has("turnback") and not station.has("depot")


func _trackside_transform(stop_m: float, front_m: float, route: RouteData) -> Transform3D:
	var here := route.transform_at(stop_m + TRACKSIDE_AHEAD)
	var eye := here * Vector3(TRACKSIDE_SIDE, TRACKSIDE_HEIGHT, 0.0)
	var target := route.transform_at(front_m - 3.0) * Vector3(0.0, 2.15, 0.0)
	var aim := Basis.looking_at(target - eye, Vector3.UP) * Basis(Vector3.RIGHT, -deg_to_rad(TRACKSIDE_DOWN))
	return Transform3D(aim, eye)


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
		if not has_platform(station):
			continue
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
