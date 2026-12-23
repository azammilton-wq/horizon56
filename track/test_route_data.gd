extends SceneTree
## Checks the numbers of the line: distances, curves, platforms and limits.

const SECTIONS: Array[float] = [520.0, 700.0, 1200.0, 450.0, 570.0, 520.0, 480.0, 660.0]
const NAMES: Array[String] = ["Uttara North", "Uttara Center", "Uttara South", "Pallabi",
	"Mirpur 11", "Mirpur 10", "Kazipara", "Shewrapara", "Agargaon"]
## Real headings at the stations, from OpenStreetMap (compass degrees).
const HEADINGS: Array[float] = [191.9, 188.0, 178.0, 178.0, 165.4, 165.9, 158.9, 158.5, 164.6]
const KMH := 1.0 / 3.6

var _failed := 0


func _initialize() -> void:
	var route := RouteData.load_default()
	_test_stations(route)
	_test_shape(route)
	_test_smoothness(route)
	_test_platforms(route)
	_test_limits(route)
	_test_next_station(route)
	_test_speed(route)
	quit(1 if _failed else 0)


func _check(ok: bool, what: String) -> void:
	print("%s %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_failed += 1


func _test_stations(route: RouteData) -> void:
	_check(route.stations.size() == 9, "9 stations")
	var stop := 200.0
	var right := true
	for i in route.stations.size():
		var station := route.stations[i]
		if i > 0:
			stop += SECTIONS[i - 1]
		right = right and station.id == i + 1 and station.name_en == NAMES[i]
		right = right and is_equal_approx(station.stop_m, stop) and not station.name_bn.is_empty()
	_check(right, "station order, names and stops")
	_check(is_equal_approx(stop, 5300.0), "last stop at %.0f m" % stop)
	_check(is_equal_approx(route.total_length, 5500.0), "length %.0f m" % route.total_length)
	_check("OpenStreetMap" in route.credit and "ODbL" in route.credit, "OpenStreetMap credit")
	_check(route.rail_height > 8.0 and route.rail_height <= 13.0, "rail height %.1f m" % route.rail_height)


func _test_shape(route: RouteData) -> void:
	var worst := 0.0
	var worst_fast := 0.0
	var m := 0.0
	while m <= route.total_length:
		var k := absf(route.curvature_at(m))
		worst = maxf(worst, k)
		if route.speed_limit_at(m) > 80.5 * KMH:
			worst_fast = maxf(worst_fast, k)
		m += 1.0
	_check(1.0 / worst >= 300.0, "smallest radius %.1f m, limit 300" % (1.0 / worst))
	_check(1.0 / worst_fast >= 500.0, "smallest radius at 100 km/h %.1f m, limit 500" % (1.0 / worst_fast))
	# The radius measured from three positions must agree with the curvature data.
	var measured := INF
	m = 20.0
	while m < route.total_length - 20.0:
		var a := route.transform_at(m - 10.0).origin
		var b := route.transform_at(m).origin
		var c := route.transform_at(m + 10.0).origin
		var area2 := (b - a).cross(c - a).length()
		if area2 > 0.01:
			measured = minf(measured, (b - a).length() * (c - b).length() * (c - a).length() / (2.0 * area2))
		m += 5.0
	_check(measured >= 299.0, "smallest radius from positions %.1f m" % measured)
	var off := 0.0
	for i in route.stations.size():
		off = maxf(off, absf(rad_to_deg(route.heading_at(route.stations[i].stop_m)) - _signed(HEADINGS[i])))
	_check(off < 1.5, "station headings within %.2f degrees of the real line" % off)


func _signed(degrees: float) -> float:
	return degrees - 360.0 if degrees > 180.0 else degrees


func _test_smoothness(route: RouteData) -> void:
	const STEP := 1.0
	var previous := route.transform_at(-50.0)
	var low := INF
	var high := 0.0
	var turn := 0.0
	var drift := 0.0
	var forward := true
	var m := -50.0 + STEP
	while m <= route.total_length + 50.0:
		var here := route.transform_at(m)
		var move := here.origin - previous.origin
		low = minf(low, move.length())
		high = maxf(high, move.length())
		forward = forward and move.dot(-previous.basis.z) > 0.0
		turn = maxf(turn, previous.basis.z.angle_to(here.basis.z))
		var middle := -(previous.basis.z + here.basis.z).normalized()
		drift = maxf(drift, move.normalized().angle_to(middle))
		previous = here
		m += STEP
	_check(low > 0.998 and high < 1.002, "1 m of chainage moves %.5f to %.5f m" % [low, high])
	_check(forward, "the track always runs forward")
	_check(turn < STEP / 299.0, "heading changes at most %.4f degrees per metre" % rad_to_deg(turn))
	_check(drift < 0.001, "heading matches the direction of travel within %.5f rad" % drift)

	# Centimetre steps across curve starts, sample edges and both ends. Vector3 is
	# 32 bit, so about 0.5 mm of rounding is expected far from the origin.
	var jump := 0.0
	var kink := 0.0
	for start: float in [-1.0, 217.0, 257.0, 377.0, 1229.0, 2009.0, 2851.0, 5109.0, 5499.0]:
		var last := route.transform_at(start)
		for i in range(1, 201):
			var next := route.transform_at(start + i * 0.01)
			jump = maxf(jump, absf(last.origin.distance_to(next.origin) - 0.01))
			kink = maxf(kink, last.basis.z.angle_to(next.basis.z))
			last = next
	_check(jump < 0.001, "1 cm steps are even within %.2f mm" % (jump * 1000.0))
	_check(kink < 0.0006, "1 cm steps turn at most %.5f degrees" % rad_to_deg(kink))
	var frame := route.transform_at(2100.0)
	_check(frame.basis.is_equal_approx(frame.basis.orthonormalized()) and frame.basis.determinant() > 0.99
			and frame.basis.y.is_equal_approx(Vector3.UP), "transforms are upright and unscaled")
	_check(route.transform_at(-100.0).origin.distance_to(route.transform_at(0.0).origin) > 99.9
			and route.transform_at(5700.0).origin.distance_to(route.transform_at(5500.0).origin) > 199.9,
			"the track continues beyond both ends")


func _test_platforms(route: RouteData) -> void:
	var length_ok := true
	var bend := 0.0
	for station in route.stations:
		var a: float = station.platform_start_m
		var b: float = station.platform_end_m
		length_ok = length_ok and is_equal_approx(b - a, 130.0)
		length_ok = length_ok and a < station.stop_m - 119.0 and b > station.stop_m
		var first := route.transform_at(a)
		var m := a
		while m <= b:
			var side := first.affine_inverse() * route.transform_at(m).origin
			bend = maxf(bend, absf(side.x))
			m += 1.0
	_check(length_ok, "130 m platforms hold the 119 m train")
	_check(bend < 0.005, "platforms are straight within %.2f mm" % (bend * 1000.0))


func _test_limits(route: RouteData) -> void:
	var south: Dictionary = route.stations[2]
	var pallabi: Dictionary = route.stations[3]
	var right := true
	for m: float in [-10.0, 0.0, 200.0, 1420.0, 2620.0, 3000.0, 5500.0, 9999.0]:
		right = right and is_equal_approx(route.speed_limit_at(m), 80.0 * KMH)
	_check(right, "80 km/h outside the fast section")
	_check(is_equal_approx(route.speed_limit_at(2000.0), 100.0 * KMH), "100 km/h after Uttara South")
	var up := route.next_limit_change(0.0)
	_check(is_equal_approx(up.at_m, south.platform_end_m) and is_equal_approx(up.limit, 100.0 * KMH),
			"limit rises at %.1f m" % up.at_m)
	var down := route.next_limit_change(up.at_m)
	_check(is_equal_approx(down.at_m, pallabi.platform_start_m) and is_equal_approx(down.limit, 80.0 * KMH),
			"limit falls at %.1f m" % down.at_m)
	_check(route.next_limit_change(down.at_m).is_empty(), "no change after the last one")
	_check(is_equal_approx(route.speed_limit_at(up.at_m), up.limit)
			and is_equal_approx(route.speed_limit_at(up.at_m - 0.01), 80.0 * KMH), "a limit starts exactly at at_m")


func _test_next_station(route: RouteData) -> void:
	var cases := {
		-100.0: 0, 0.0: 0, 200.0: 0, 205.0: 0, 205.01: 1, 720.0: 1, 725.0: 1, 725.1: 2,
		5300.0: 8, 5305.0: 8, 5305.01: -1, 5500.0: -1,
	}
	var right := true
	for m: float in cases:
		right = right and route.next_station_index(m) == cases[m]
	_check(right, "next station at %d edge positions" % cases.size())


func _test_speed(route: RouteData) -> void:
	const CALLS := 20000
	var start := Time.get_ticks_usec()
	for i in CALLS:
		route.transform_at(i * 0.27)
	var each := float(Time.get_ticks_usec() - start) / CALLS
	_check(each < 20.0, "transform_at takes %.2f microseconds" % each)
	start = Time.get_ticks_usec()
	RouteData.load_default()
	print("INFO route loads in %.1f ms" % ((Time.get_ticks_usec() - start) / 1000.0))
