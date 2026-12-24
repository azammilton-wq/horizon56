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


## The start as clock time in whole minutes, in seconds after midnight.
func start_clock() -> int:
	return posmod(roundi(hour * 60.0), 24 * 60) * 60


func time_text() -> String:
	return TripScore.clock(0.0, start_clock()).left(5)


func weather_text() -> String:
	return ["Clear", "Rain", "Fog"][weather]


func copy() -> TripSetup:
	var out := TripSetup.new()
	out.mode = mode
	out.free_drive = free_drive
	out.start_station = start_station
	out.weather = weather
	out.hour = hour
	return out
