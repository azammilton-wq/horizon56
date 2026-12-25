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
## The station where the trip ends, -1 for the end of the line.
var end_station := -1
## A realistic trip that starts in Diabari depot with the train dark.
var depot := false
## The first run goes from Agargaon to Uttara North. The stations above and below
## keep their numbers on the whole line, 0 for Uttara North.
var northbound := false
## Round and round: turn back at each end and carry on.
var loop := false
## The last lap ends in Diabari depot.
var depot_end := false
## Other trains run on the line.
var traffic := false
## The career level, -1 outside the career.
var level := -1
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
	out.end_station = end_station
	out.depot = depot
	out.northbound = northbound
	out.loop = loop
	out.depot_end = depot_end
	out.traffic = traffic
	out.level = level
	out.weather = weather
	out.hour = hour
	return out


## Where the first run starts, counted along the way it goes.
func first_stop(route: RouteData) -> int:
	return route.stations.size() - 1 - start_station if northbound else start_station


## Where a single trip ends, counted along the way it goes.
func last_station(route: RouteData) -> int:
	var last := route.stations.size() - 1
	if end_station < 0:
		return last
	return clampi(last - end_station if northbound else end_station, 1, last)
