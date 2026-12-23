class_name TrainLivery
extends Resource
## Colours and paint of the train. The look of the real operator lives only in
## train/brand/: livery.tres, which is one of these, and livery.svg, the sheet
## it uses. Put other files with those names there to change the look. With no
## livery.tres the train gets the plain colours below, which are our own.

const BRAND := "res://train/brand/livery.tres"

@export var stripe := Color(0.16, 0.30, 0.46)
@export var door_strip := Color(0.86, 0.60, 0.13)
@export var skirt := Color(0.20, 0.22, 0.25)
## Colour of the front where there is no paint sheet.
@export var front := Color(0.72, 0.75, 0.78)
## Front of the train and decals. See the notes inside livery.svg.
@export var sheet: Texture2D


static func load_brand(path := BRAND) -> TrainLivery:
	if ResourceLoader.exists(path):
		var livery := load(path) as TrainLivery
		if livery != null:
			return livery
	return TrainLivery.new()
