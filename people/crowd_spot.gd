class_name CrowdSpot
extends RefCounted
## A place for one person, in the frame of a car or of a platform.

enum Kind { SEAT, STRAP_R, STRAP_L, POLE, DOOR, QUEUE, WALL, BENCH }

var kind: Kind
var at: Vector3
var yaw: float
## Car of the train, or -1 on a platform.
var car := -1
## Nearest door of that car (0 to 3), or door of the whole train on a platform.
var door := 0
## Side of the car, -1 or 1.
var side := 0
var row := 0
var taken: Person


func _init(new_kind: Kind, new_at: Vector3, new_yaw: float) -> void:
	kind = new_kind
	at = new_at
	yaw = new_yaw
