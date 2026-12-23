class_name RouteData
extends RefCounted
## The line as numbers: stations, speed limits and the shape of the player's track.
##
## The world uses compass axes: +X east, -Z north, ground at y = 0. transform_at() gives
## the rail top on the centreline of the player's track, with -Z forward.

const DEFAULT_PATH := "res://data/route.json"
const KMH := 1.0 / 3.6
const STATION_PASSED_M := 5.0

var total_length: float = 0.0
var stations: Array[Dictionary] = []
var rail_height: float = 0.0
var credit: String = ""

var _step: float = 2.0
var _limit_m: PackedFloat64Array = []
var _limit_speed: PackedFloat64Array = []
# One entry per _step metres of track.
var _x: PackedFloat64Array = []
var _z: PackedFloat64Array = []
var _heading: PackedFloat64Array = []
var _curvature: PackedFloat64Array = []


static func load_default() -> RouteData:
	return load_file(DEFAULT_PATH)


static func load_file(path: String) -> RouteData:
	var route := RouteData.new()
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if data is Dictionary:
		route._read(data)
	else:
		push_error("Cannot read the route file " + path)
	return route


## Speed limit at a chainage, in m/s.
func speed_limit_at(m: float) -> float:
	var limit := _limit_speed[0]
	for i in range(1, _limit_m.size()):
		if m < _limit_m[i]:
			break
		limit = _limit_speed[i]
	return limit


## The first limit change ahead of m: at_m, and limit in m/s. Empty when there is none.
func next_limit_change(m: float) -> Dictionary:
	for i in range(1, _limit_m.size()):
		if _limit_m[i] > m:
			return {"at_m": _limit_m[i], "limit": _limit_speed[i]}
	return {}


## First station whose stop is not yet passed by more than 5 m, or -1.
func next_station_index(m: float) -> int:
	for i in stations.size():
		if stations[i].stop_m >= m - STATION_PASSED_M:
			return i
	return -1


## Rail top at a chainage. Beyond either end the track continues in a straight line.
func transform_at(m: float) -> Transform3D:
	var inside := clampf(m, 0.0, total_length)
	var i := mini(int(inside / _step), _x.size() - 2)
	var d := inside - i * _step
	var t := d / _step
	var h0 := _heading[i]
	var h1 := _heading[i + 1]
	var h := h0 + d * (_curvature[i] + 0.5 * t * (_curvature[i + 1] - _curvature[i]))
	# Cubic Hermite between the samples. The tangents are the exact headings.
	var u := 1.0 - t
	var b := t * t * (3.0 - 2.0 * t)
	var c := t * u * u * _step
	var e := t * t * u * _step
	var x := _x[i] + b * (_x[i + 1] - _x[i]) + c * sin(h0) - e * sin(h1)
	var z := _z[i] + b * (_z[i + 1] - _z[i]) - c * cos(h0) + e * cos(h1)
	var s := sin(h)
	var k := cos(h)
	var beyond := m - inside
	return Transform3D(Vector3(k, 0.0, s), Vector3.UP, Vector3(-s, 0.0, k),
			Vector3(x + beyond * s, rail_height, z - beyond * k))


## Compass heading in radians: 0 north, PI / 2 east.
func heading_at(m: float) -> float:
	var forward := -transform_at(m).basis.z
	return atan2(forward.x, -forward.z)


## Signed curvature in 1/m. Positive turns right.
func curvature_at(m: float) -> float:
	if m <= 0.0 or m >= total_length:
		return 0.0
	var i := mini(int(m / _step), _x.size() - 2)
	return lerpf(_curvature[i], _curvature[i + 1], m / _step - i)


func _read(data: Dictionary) -> void:
	credit = data.credit
	total_length = data.total_length_m
	rail_height = data.rail_height_m
	_step = data.step_m
	for item: Dictionary in data.stations:
		stations.append({
			"id": int(item.id),
			"name_en": String(item.name_en),
			"name_bn": String(item.name_bn),
			"stop_m": float(item.stop_m),
			"platform_start_m": float(item.platform_start_m),
			"platform_end_m": float(item.platform_end_m),
		})
	for item: Dictionary in data.limits:
		_limit_m.append(item.at_m)
		_limit_speed.append(item.kmh * KMH)
	_sample(data.curvature, deg_to_rad(data.start_heading_deg))


## Integrates the curvature, which is linear between breakpoints, into sampled points.
func _sample(breaks: Array, start_heading: float) -> void:
	var count := roundi(total_length / _step) + 1
	for list: PackedFloat64Array in [_x, _z, _heading, _curvature]:
		list.clear()
	var at := 0
	for i in count:
		var m := i * _step
		while at < breaks.size() - 2 and m >= breaks[at + 1][0]:
			at += 1
		var a: Array = breaks[at]
		var b: Array = breaks[at + 1]
		_curvature.append(lerpf(a[1], b[1], (m - a[0]) / (b[0] - a[0])))
	_x.append(0.0)
	_z.append(0.0)
	_heading.append(start_heading)
	for i in count - 1:
		var h0 := _heading[i]
		var k0 := _curvature[i]
		var k1 := _curvature[i + 1]
		var h1 := h0 + _step * 0.5 * (k0 + k1)
		var half := h0 + _step * (0.375 * k0 + 0.125 * k1)
		_heading.append(h1)
		_x.append(_x[i] + _step / 6.0 * (sin(h0) + 4.0 * sin(half) + sin(h1)))
		_z.append(_z[i] - _step / 6.0 * (cos(h0) + 4.0 * cos(half) + cos(h1)))
