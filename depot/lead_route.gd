class_name LeadRoute
extends RouteData
## The way out of the Diabari depot as a route of its own: from the shed, up the ramp and
## across to the player's track at Uttara North. Its only station is Uttara North. At and
## behind the stop marker it has the same transforms as the main route, so the two can be
## swapped under a standing train.

const FROM_M := -749.5  # main chainage at lead chainage 0
const TO_M := 215.0
const START_M := -630.0  # main chainage of the train front in the shed
const CELL := 0.5
const KMH_LIMIT := 25.0

## Lead chainage of the train front where the trip starts in the depot.
var start_m := 0.0

var _main: RouteData
var _length: PackedFloat64Array = []  # lead chainage every CELL metres of main chainage


func _init(main: RouteData) -> void:
	_main = main
	var count := roundi((TO_M - FROM_M) / CELL) + 1
	var here := Track.lead_transform_at(main, FROM_M).origin
	var sum := 0.0
	for i in count:
		var next := Track.lead_transform_at(main, FROM_M + i * CELL).origin
		sum += here.distance_to(next)
		here = next
		_length.append(sum)
	total_length = sum
	rail_height = main.rail_height
	credit = main.credit
	start_m = lead_chainage(START_M)
	var first: Dictionary = main.stations[0].duplicate()
	for key: String in ["stop_m", "platform_start_m", "platform_end_m"]:
		first[key] = lead_chainage(first[key])
	stations = [first]
	_limit_m = PackedFloat64Array([0.0])
	_limit_speed = PackedFloat64Array([KMH_LIMIT * KMH])


## The main route's chainage beside lead chainage s. The city, the track's signals and
## anything else that knows only the main line needs this.
func main_chainage(s: float) -> float:
	if s <= 0.0:
		return FROM_M + s
	if s >= total_length:
		return TO_M + s - total_length
	var i := clampi(_length.bsearch(s) - 1, 0, _length.size() - 2)
	return FROM_M + (i + (s - _length[i]) / (_length[i + 1] - _length[i])) * CELL


func lead_chainage(m: float) -> float:
	var t := clampf((m - FROM_M) / CELL, 0.0, _length.size() - 1.0)
	var i := mini(int(t), _length.size() - 2)
	return lerpf(_length[i], _length[i + 1], t - i)


func transform_at(s: float) -> Transform3D:
	return Track.lead_transform_at(_main, main_chainage(s))


func curvature_at(s: float) -> float:
	if s <= 0.0 or s >= total_length:
		return 0.0
	return wrapf(heading_at(s + 1.0) - heading_at(s - 1.0), -PI, PI) / 2.0
