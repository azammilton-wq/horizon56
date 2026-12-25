class_name CutsceneSight
extends RefCounted
## What a cutscene camera may not stand in or look through, worked out from the line's
## shape: the ground, the viaduct, the station platforms and roofs, and the depot. The city
## has no shapes to ask, so cameras also stay in the strip along the line that it keeps
## clear, or high above the roofs.

const STEP := 0.3
const CORRIDOR := Vector2(-11.0, 16.0)  # side of the player's track
const ABOVE_ROOFS := 35.0
const STATION := Vector2(-7.3, 11.7)


## (side, height above the rails, chainage) of a world point beside the line.
static func locate(route: RouteData, point: Vector3, guess: float) -> Vector3:
	var m := guess
	var rail := route.transform_at(m)
	for i in 5:
		m += (point - rail.origin).dot(-rail.basis.z)
		rail = route.transform_at(m)
	return Vector3((point - rail.origin).dot(rail.basis.x), point.y - rail.origin.y, m)


static func solid(route: RouteData, point: Vector3, guess: float) -> bool:
	if point.y < 0.15:
		return true
	var at := locate(route, point, guess)
	var side := at.x
	var up := at.y
	var m := at.z
	if m > -340.0 and side > -2.8 and side < 7.2 and up < -0.3 and up > -2.4:
		return true  # viaduct
	for station in route.stations:
		if m > station.platform_start_m - 1.0 and m < station.platform_end_m + 1.0 and side > STATION.x and side < STATION.y:
			if up > 6.6 and up < 10.0:
				return true  # roof
			if up > -0.5 and up < 1.05 and (side < -1.75 or side > 6.15):
				return true  # platform
	if m > Depot.SHED_FROM_M and m < Depot.SHED_TO_M and side > Depot.SHED_X.x - 0.2 and side < Depot.SHED_X.y + 0.2:
		if point.y > Depot.ROOF_Y - 0.9 and point.y < Depot.ROOF_Y + 1.7:
			return true  # trusses and sheets; over them is open air
		if point.y < 2.2 and (side < Depot.SHED_X.x + 0.2 or side > Depot.SHED_X.y - 0.2):
			return true
		for x: float in Depot.PARKED_X:
			if absf(side - x) < 1.55 and point.y > 1.4 and point.y < 4.8:
				return true
	return false


## True when something solid stands between the two points.
static func blocked(route: RouteData, eye: Vector3, target: Vector3, guess: float) -> bool:
	var length := eye.distance_to(target)
	var walked := STEP
	while walked < length - 1.0:
		if solid(route, eye.lerp(target, walked / length), guess):
			return true
		walked += STEP * (1.0 if walked < 40.0 else 4.0)
	return false


static func in_corridor(route: RouteData, eye: Vector3, guess: float) -> bool:
	var at := locate(route, eye, guess)
	if eye.y >= ABOVE_ROOFS or (at.z < -450.0 and at.x > -12.0 and at.x < 115.0):
		return true
	return at.x > CORRIDOR.x and at.x < CORRIDOR.y
