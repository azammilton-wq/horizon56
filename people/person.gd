class_name Person
extends RefCounted
## One passenger: who, where and what he or she is doing. Crowd moves them.

enum Does { REST, WALK, TURN, SIT_DOWN, GET_UP }

## Number in CrowdCast.
var who := 0
var height := 1.6
var seated := false
## Car 0 to 5, or one of the platform frames from 6.
var frame := 0
var at := Vector3.ZERO
var yaw := 0.0
var wide := 1.0
var tint_a := 0
var tint_b := 0
var look := 0.0
var seed := 0.0

var does: Does = Does.REST
## Clip now, clip before, and how much of the one before is still mixed in.
var clip := 0
var clip_before := 0
var mixed := 0.0
## Phase of the clip, or -1 when it runs by itself.
var phase := -1.0
var phase_before := -1.0

var path := PackedVector3Array()
var step := 0
var speed := 1.15
## Slows down behind others: share of the speed now, wanted, and seconds until the next look.
var pace := 1.0
var hold := 1.0
var look_out := 0.0
## Where the present walk ends.
var spot: CrowdSpot
var final_yaw := 0.0
var final_clip := 0
## Called when the walk is over.
var then := Callable()

## Door of the train, counted from the front, while boarding or leaving. -1 otherwise.
var door := -1
## Place in the drawing lists: see CrowdView.
var list := -1
var slot := -1
var shade_slot := -1
