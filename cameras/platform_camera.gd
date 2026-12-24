class_name PlatformCamera
extends Node
## The driver's view along the platform: a small picture of the doors, taken a
## few times a second while the train stands at a station. On the lowest
## graphics level there is none, and nothing is made or drawn.

const SIZE := Vector2i(384, 216)
const EVERY := 6  # frames between pictures
## Beside the train front, over the platform, in metres.
const EYE := Vector3(-2.1, 3.5, 0.0)
const AHEAD := -9.0
const BACK := 55.0

var showing := false

var _viewport: SubViewport
var _camera: Camera3D
var _frame := 0


func update_from(sim: TrainSim, route: RouteData) -> void:
	var at_station := sim.speed == 0.0 and (sim.doors != TrainSim.Doors.CLOSED or absf(sim.distance_to_stop()) <= sim.tolerance() + 1.0)
	showing = at_station and GraphicsQuality.level() > GraphicsQuality.Level.LOW and is_inside_tree()
	if not showing:
		if _viewport != null:
			_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_frame = 0
		return
	if _viewport == null:
		_build()
	_frame += 1
	if _frame % EVERY != 1:
		return
	var front := sim.position_m
	var eye := route.transform_at(front + AHEAD) * EYE
	var target := route.transform_at(front - BACK) * Vector3(-1.7, 2.2, 0.0)
	_camera.look_at_from_position(eye, target, Vector3.UP)
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


## The picture, or null when there is none.
func texture() -> Texture2D:
	return _viewport.get_texture() if showing and _viewport != null else null


func _build() -> void:
	_viewport = SubViewport.new()
	_viewport.size = SIZE
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_viewport)
	_camera = Camera3D.new()
	_camera.fov = 42.0
	_camera.far = 250.0
	_viewport.add_child(_camera)
	_camera.make_current()
