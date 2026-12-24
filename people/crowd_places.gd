class_name CrowdPlaces
extends RefCounted
## Where people can be, worked out from the sizes of the train and of the stations.
##
## Car space is that of TrainMesh. Platform space is the side space of StationParts:
## the track centreline at x = 0, the platform towards +X, z along it.

const FLOOR := TrainMesh.FLOOR
const CAR := TrainMesh.CAR_LENGTH
const CARS := TrainView.CARS
const DOORS := 24
## Only the doors on the platform side open.
const OPEN_SIDE := TrainView.PLATFORM_SIDE

## Benches of train/tools/build_model.gd: seven seats, 3.06 m, one below every window.
const SEATS := 7
const SEAT_PITCH := 3.06 / SEATS
## From the wall to a point below the hips of a sitting person.
const SEAT_IN := 0.215
## Straps: rails at this x, every 0.33 m, starting 0.25 m from the end of the rail.
const STRAP_X := 0.62
const STRAP_PITCH := 0.33
## Reach of the strap and pole poses in tools/clips.py.
const STRAP_REACH := Vector2(0.115, 0.32)
const POLE_REACH := Vector2(0.10, 0.33)
const POLES: Array[float] = [-6.2, -3.7, -1.24, 1.24, 3.7, 6.2]
## Walkers keep to this side of the middle, away from those who stand.
const LANE := 0.24

## Platform: the yellow tiles end at 2.70. Queues stand behind them, walkers behind the queues.
const QUEUE_X: Array[float] = [2.98, 3.50]
const QUEUE_Z: Array[float] = [0.80, 1.28]
const LANE_X := Vector2(3.90, 4.20)
const STAIR_X := 5.3
const STAIR_GONE := 6.5  # this far down the stairs nobody can be seen
const BENCH_Z: Array[float] = [33.5, 41.0, 48.5]


static func strap_zs(car: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var with_cab := car == 0 or car == CARS - 1
	var from := TrainMesh.CAB_WALL + 0.35 if with_cab else -9.1
	var z := from + 0.25
	while z < 9.0:
		out.append(-z if car == CARS - 1 else z)  # the last car is turned round
		z += STRAP_PITCH
	return out


## Side on which people hold the straps in each part of a car. The other side stays free to walk.
static func standing_side(car: int, z: float) -> int:
	return 1 if (roundi(z / 4.95) + car) % 2 == 0 else -1


static func nearest_door(z: float) -> int:
	return clampi(roundi((z - TrainMesh.DOOR_Z[0]) / 4.95), 0, 3)


## All places in a car. The passenger camera's seat and the view in front of it stay free.
static func in_car(car: int) -> Array[CrowdSpot]:
	var out: Array[CrowdSpot] = []
	var eye := TrainView.PASSENGER_EYE
	for bench in TrainMesh.WINDOW_Z:
		for side: int in [-1, 1]:
			for i in SEATS:
				var z := bench + (i - 3) * SEAT_PITCH
				if car == TrainView.PASSENGER_CAR and side == 1 and absf(z - eye.z) < 0.5:
					continue
				_add(out, CrowdSpot.Kind.SEAT, Vector3(side * (TrainMesh.INNER_WIDTH - SEAT_IN), FLOOR, z), side * PI / 2.0, car, side)
		# Every second or third strap has somebody, on one side.
		var hold := standing_side(car, bench)
		var straps := strap_zs(car)
		var last := -INF
		for z in straps:
			if absf(z - bench) > 1.35 or absf(z - last) < 0.60:
				continue
			var hand := 1 if (out.size() % 3) != 0 else -1
			var at := Vector3(hold * (STRAP_X - STRAP_REACH.y), FLOOR, z - hand * hold * STRAP_REACH.x)
			if _in_view(car, at, eye):
				continue
			last = z
			_add(out, CrowdSpot.Kind.STRAP_R if hand == 1 else CrowdSpot.Kind.STRAP_L, at, -hold * PI / 2.0, car, hold)
	for pole in POLES:
		var hold := standing_side(car, pole)
		var yaw := hold * PI / 2.0  # across the car, facing the pole
		var reach := Vector3(POLE_REACH.x, 0.0, -POLE_REACH.y)
		var at := Vector3(0.0, FLOOR, pole) - Basis(Vector3.UP, yaw) * reach
		if not _in_view(car, at, eye) and absf(pole) > 2.0:
			_add(out, CrowdSpot.Kind.POLE, at, yaw, car, hold)
	# By the doors that never open on this line.
	for door in TrainMesh.DOOR_Z:
		for way: int in [-1, 1]:
			var at := Vector3(-OPEN_SIDE * 0.97, FLOOR, door + way * 0.33)
			if not _in_view(car, at, eye):
				_add(out, CrowdSpot.Kind.DOOR, at, -OPEN_SIDE * (PI / 2.0) + way * 0.35, car, -OPEN_SIDE)
	return out


static func _in_view(car: int, at: Vector3, eye: Vector3) -> bool:
	return car == TrainView.PASSENGER_CAR and at.x > -0.45 and at.z > eye.z - 1.9 and at.z < eye.z + 1.0


static func _add(out: Array[CrowdSpot], kind: CrowdSpot.Kind, at: Vector3, yaw: float, car: int, side: int) -> void:
	if kind != CrowdSpot.Kind.SEAT:
		for other in out:
			if other.at.distance_squared_to(at) < (0.20 if other.kind != CrowdSpot.Kind.SEAT else 0.15):
				return
	var spot := CrowdSpot.new(kind, at, yaw)
	spot.car = car
	spot.side = side
	spot.door = nearest_door(at.z)
	out.append(spot)


## Where a door of the train is, in the car: x of the wall, middle z.
static func door_z(door: int) -> float:
	return TrainMesh.DOOR_Z[door % 4]


## Way from a door to a place in the same car, without the doorway itself.
static func way_in(spot: CrowdSpot, door: int) -> PackedVector3Array:
	var from := door_z(door)
	var out := PackedVector3Array()
	_lane(out, spot.car, from, spot.at.z)
	var near := spot.at
	if spot.kind == CrowdSpot.Kind.SEAT:
		near.x = spot.side * 0.70  # stands here, then turns and sits
	elif spot.kind == CrowdSpot.Kind.DOOR:
		out.append(Vector3(0.1, FLOOR, spot.at.z))
	out.append(near)
	return out


## The lane through a car from z0 to z1, which changes sides where people stand.
static func _lane(out: PackedVector3Array, car: int, z0: float, z1: float) -> void:
	var way := signf(z1 - z0)
	out.append(Vector3(OPEN_SIDE * 0.35, FLOOR, z0 + way * 0.05))
	if absf(z1 - z0) < 0.7:
		return
	var z := z0 + way * 0.75
	while (z1 - z) * way > 0.0:
		var side := -standing_side(car, z)
		out.append(Vector3(side * LANE, FLOOR, z))
		z += way * 0.9
	out.append(Vector3(-standing_side(car, z1) * LANE, FLOOR, z1))


static func way_out(from: Vector3, car: int, door: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	_lane(out, car, door_z(door), from.z)
	out.reverse()
	return out


# --- Platforms ---

## Middle of a screen door in platform space on the player's side.
static func screen_z(middle_to_front: float, door: int) -> float:
	return -(middle_to_front + (floorf(door / 4.0) + 0.5) * CAR + TrainMesh.DOOR_Z[door % 4])


## Places on a platform: `front` is the front of a stopped train in station space.
static func on_platform(front: float, player_side: bool) -> Array[CrowdSpot]:
	var out: Array[CrowdSpot] = []
	for door in DOORS:
		var z := screen_z(front, door)
		if not player_side:
			z = -z
		for row in QUEUE_X.size():
			for k in QUEUE_Z.size():
				for way: int in [-1, 1]:
					var spot := CrowdSpot.new(CrowdSpot.Kind.QUEUE, Vector3(QUEUE_X[row], FLOOR, z + way * QUEUE_Z[k]), PI / 2.0)
					spot.door = door
					spot.row = row * 2 + k
					out.append(spot)
	# Along the back wall, clear of the columns, the bins, the fire boxes and the signs.
	for z: float in [4.4, 6.1, 29.0, 45.2, 46.0, 52.0, 56.6, 57.5]:
		for way: int in [-1, 1]:
			out.append(CrowdSpot.new(CrowdSpot.Kind.WALL, Vector3(5.62, FLOOR, way * z), PI / 2.0))
	for z in BENCH_Z:
		for way: int in [-1, 1]:
			for i in 4:
				out.append(CrowdSpot.new(CrowdSpot.Kind.BENCH, Vector3(5.92, FLOOR, way * z - 0.885 + i * 0.59), PI / 2.0))
	return out


## From the train to the nearest stairs and down them.
static func way_to_stairs(from_z: float, lane: float, wobble: float) -> PackedVector3Array:
	var way := signf(from_z)
	var top := way * (StationParts.STAIR_TOP - 0.7)
	var out := PackedVector3Array()
	out.append(Vector3(lane, FLOOR, from_z + signf(top - from_z) * 0.6))
	out.append(Vector3(lane, FLOOR, top - way * 0.3))
	var x := STAIR_X + wobble
	out.append(Vector3(x, FLOOR, top))
	out.append(Vector3(x, FLOOR, way * StationParts.STAIR_TOP))
	var slope := (StationParts.HALL_FLOOR - FLOOR) / (StationParts.STAIR_END - StationParts.STAIR_TOP)
	out.append(Vector3(x, FLOOR + slope * STAIR_GONE, way * (StationParts.STAIR_TOP + STAIR_GONE)))
	return out
