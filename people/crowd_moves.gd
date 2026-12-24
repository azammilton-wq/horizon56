class_name CrowdMoves
extends RefCounted
## Written by tools/pack.gd: first row, number of steps and seconds of every movement.

const TABLE := {
	"stand": {
		"idle": [
			0.0,
			32.0,
			5.0
		],
		"shift": [
			33.0,
			32.0,
			7.0
		],
		"phone": [
			66.0,
			24.0,
			6.0
		],
		"walk": [
			91.0,
			32.0,
			1.0
		],
		"strap_r": [
			124.0,
			24.0,
			5.0
		],
		"strap_l": [
			149.0,
			24.0,
			5.0
		],
		"pole": [
			174.0,
			24.0,
			5.0
		],
		"sit_down": [
			199.0,
			20.0,
			1.3
		]
	},
	"sit": {
		"sit": [
			0.0,
			24.0,
			6.0
		],
		"sit_phone": [
			25.0,
			24.0,
			6.0
		],
		"sit_high": [
			50.0,
			24.0,
			6.0
		],
		"sit_high_phone": [
			75.0,
			24.0,
			6.0
		]
	},
	"bones": 22.0,
	"step": 0.77
}
