class_name LegRoute
extends RouteData
## One movement of the loop as a route of its own, with growing chainage: the other track
## northbound, a turnback, a crossover, or the way into the depot. It follows the main
## route at a distance to the side that may change, in either direction. LineMap makes them.

const SMALL := 0.05

## Chainage of the train front where this movement begins.
var start_m := 0.0

var _main: RouteData
var _from: float  # main chainage at chainage 0
var _to: float
var _way: float  # 1 with growing main chainage, -1 against it
var _side: Callable  # metres right of the player's track at a main chainage
var _climbs: bool
var _cell: float
var _length: PackedFloat64Array = []  # chainage every _cell metres of main chainage


## `cell` may be coarse only where the distance to the side is constant.
func _init(main: RouteData, from_m: float, to_m: float, side: Callable, cell := 0.5, climbs := false) -> void:
	_main = main
	_from = from_m
	_to = to_m
	_way = signf(to_m - from_m)
	_side = side
	_climbs = climbs
	rail_height = main.rail_height
	credit = main.credit
	var count := ceili(absf(to_m - from_m) / cell)
	_cell = absf(to_m - from_m) / count
	var sum := 0.0
	var before := _pace(from_m)
	_length.append(0.0)
	for i in range(1, count + 1):
		var now := _pace(from_m + i * _cell * _way)
		sum += (before + now) / 2.0 * _cell
		before = now
		_length.append(sum)
	total_length = sum


## The main route's chainage beside chainage s.
func main_chainage(s: float) -> float:
	if s <= 0.0:
		return _from + s * _way
	if s >= total_length:
		return _to + (s - total_length) * _way
	var i := clampi(_length.bsearch(s) - 1, 0, _length.size() - 2)
	return _from + (i + (s - _length[i]) / (_length[i + 1] - _length[i])) * _cell * _way


## The other way round: this route's chainage beside main chainage m.
func chainage(m: float) -> float:
	var t := (m - _from) * _way / _cell
	if t <= 0.0:
		return t * _cell
	var last := _length.size() - 1
	if t >= last:
		return total_length + (t - last) * _cell
	var i := mini(int(t), last - 1)
	return lerpf(_length[i], _length[i + 1], t - i)


func transform_at(s: float) -> Transform3D:
	var m := main_chainage(s)
	var at := _main.transform_at(m)
	var side: float = _side.call(m)
	var lean := _lean(m)
	var origin := at * Vector3(side, _height(m), 0.0)
	var basis := at.basis
	if lean != 0.0:
		basis *= Basis(Vector3.UP, -lean)
	if _climbs:
		basis *= Basis(Vector3.RIGHT, atan(_slope(_height, m) / Vector2(1.0 - side * _main.curvature_at(m), _slope(_side, m)).length()))
	if _way < 0.0:
		basis = Basis(-basis.x, basis.y, -basis.z)
	return Transform3D(basis, origin)


func curvature_at(s: float) -> float:
	if s <= 0.0 or s >= total_length:
		return 0.0
	var m := main_chainage(s)
	var turn := (_lean(m + 0.25) - _lean(m - 0.25)) / 0.5
	return _way * (_main.curvature_at(m) + turn) / _pace(m)


## Fills in the limits: main chainage and km/h, in driving order.
func set_limits(list: Array[Vector2]) -> void:
	_limit_m.clear()
	_limit_speed.clear()
	for item in list:
		_limit_m.append(maxf(chainage(item.x), 0.0))
		_limit_speed.append(item.y * KMH)


## Metres of this track beside one metre of the main route.
func _pace(m: float) -> float:
	var along := 1.0 - float(_side.call(m)) * _main.curvature_at(m)
	var across := _slope(_side, m)
	var rise := _slope(_height, m) if _climbs else 0.0
	return sqrt(along * along + across * across + rise * rise)


## Angle away from the main route, to the right of growing main chainage.
func _lean(m: float) -> float:
	var across := _slope(_side, m)
	return 0.0 if across == 0.0 else atan2(across, 1.0 - float(_side.call(m)) * _main.curvature_at(m))


func _height(m: float) -> float:
	return Track.depot_height(_main, m) - _main.rail_height if _climbs else 0.0


static func _slope(of: Callable, m: float) -> float:
	return (float(of.call(m + SMALL)) - float(of.call(m - SMALL))) / (2.0 * SMALL)
