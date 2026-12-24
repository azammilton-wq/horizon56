class_name TripSetup
extends RefCounted
## What the player chose before the trip: how to drive, where from, when, and
## in what weather.

enum Weather { CLEAR, RAIN, FOG }

## TrainSim.Mode
var mode: int = TrainSim.Mode.EASY
## No score and no timetable.
var free_drive := false
var start_station := 0
var weather: int = Weather.CLEAR
## Dhaka time at the start of the trip, 0 to 24 in decimal hours.
var hour := 8.17
