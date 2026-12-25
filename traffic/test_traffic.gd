extends SceneTree
## Many hours of traffic with players of every kind. Prints what the player meets.
## Run: godot --headless --path . --script res://traffic/test_traffic.gd -- [seeds] [first seed]

const Player := preload("res://traffic/coarse_player.gd")
const DT := 0.5

var _failed := 0
var _map: LineMap


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_failed += 1


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var seeds := int(args[0]) if args.size() > 0 else 2
	var first := int(args[1]) if args.size() > 1 else 1
	_map = LineMap.new(RouteData.load_default())
	var began := Time.get_ticks_usec()
	var times := LoopTimes.new(_map)
	print("loop %.0f s, out of the depot %.0f s, table made in %.1f ms" % [times.loop, times.out_time, (Time.get_ticks_usec() - began) / 1000.0])
	print("%-26s %5s %6s %7s %7s %7s %7s %8s %8s" % ["player", "hours", "reds/h", "mean s", "p90 s", "worst s", "headway", "in range", "depot/h"])
	for how in 3:
		for hour: float in [8.2, 12.0]:
			_long_shift(how, hour, seeds, first)
	_one_way(seeds * 6, first)
	_same_day()
	_displays()
	print("ALL PASS" if _failed == 0 else "%d FAILED" % _failed)
	quit(mini(_failed, 1))


func _long_shift(how: int, hour: float, seeds: int, first: int) -> void:
	var name := "%s, %s" % [["keeps time", "slow", "parks"][how], "rush hour" if hour < 10.0 else "midday"]
	var waits: Array[float] = []
	var gaps: Array[float] = []
	var hours := 0.0
	var clashes := 0
	var outs := 0
	var homes := 0
	var worst_idle := 0.0
	var laps := 0
	var spent := 0
	var steps := 0
	for seed in range(first, first + seeds):
		var trip := TripSetup.new()
		trip.hour = hour
		var traffic := Traffic.new()
		traffic.setup(_map, seed, trip)
		var player := Player.new(_map, traffic.times, seed, how, 0)
		var idle := {}
		var passed := {}
		var last_pass := [-1.0, -1.0]
		var known := {}
		var held := 0.0
		var t := 0.0
		var span := 1.7 * 3600.0 if hour < 10.0 else 5.0 * 3600.0
		while t < span:
			var a := Time.get_ticks_usec()
			traffic.step(DT, player.leg, player)
			spent += Time.get_ticks_usec() - a
			steps += 1
			t += DT
			var red := traffic.player_authority_m()
			player.drive(DT, red)
			if player.speed == 0.0 and player.wait <= 0.0 and player.doors == TrainSim.Doors.CLOSED and red - player.position_m < 40.0:
				held += DT
				if held == 75.0:
					print("   long wait, seed %d at %.0f s, player leg %d: %s" % [seed, t, player.leg, traffic.reason_for_red()])
			elif held > 0.0:
				if held > 2.0:
					waits.append(held)
				held = 0.0
			for train in traffic.trains:
				if not known.has(train.id):
					known[train.id] = true
					if t > 1.0:
						outs += 1
				# Standing on the line although the signal is clear and the time is over.
				if train.speed == 0.0 and train.state == TrafficTrain.State.RUNNING \
						and traffic.lock.authority_m(train.leg, train.front_m) - train.front_m > 40.0:
					idle[train.id] = idle.get(train.id, 0.0) + DT
					worst_idle = maxf(worst_idle, idle[train.id])
				else:
					idle[train.id] = 0.0
			for id: int in known.keys():
				if traffic._train(id) == null:
					known.erase(id)
					homes += 1
			# Headway in the middle of the line, both ways.
			for train: TrafficTrain in traffic._all:
				var way := 0 if train.leg == LineMap.Leg.SOUTH else 1 if train.leg == LineMap.Leg.NORTH else -1
				var key := "%d %d" % [train.id, way]
				var over: bool = way >= 0 and train.front_m > _map.route(train.leg).stations[4].stop_m + 20.0
				if over and not passed.get(key, false):
					if last_pass[way] >= 0.0:
						gaps.append((t - last_pass[way]) / 60.0)
					last_pass[way] = t
				if way >= 0:
					passed[key] = over
				else:
					passed["%d 0" % train.id] = false
					passed["%d 1" % train.id] = false
		if held > 600.0:
			_check(false, "seed %d: the player still waits after %.0f s, %s" % [seed, held, traffic.reason_for_red()])
		waits.append_array([] if held < 2.0 else [held])
		clashes += traffic.lock.clashes
		hours += span / 3600.0
		laps += player.laps
		traffic.free()
	waits.sort()
	gaps.sort()
	var sum := 0.0
	for w in waits:
		sum += w
	var low := 3.0 if hour < 10.0 else 4.5
	var high := 7.0 if hour < 10.0 else 10.0
	var good := 0
	for g in gaps:
		good += int(g >= low and g <= high)
	var middle := gaps[gaps.size() / 2]
	print("%-26s %5.0f %6.1f %7.0f %7.0f %7.0f %7.1f %7.0f%% %8.1f   laps %d, home/h %.1f, %.0f us a step, waiting %.1f%%, gaps %.1f to %.1f" % [name, hours, waits.size() / hours,
			sum / maxf(waits.size(), 1), waits[int(waits.size() * 0.9)] if waits.size() > 0 else 0.0, waits[-1] if waits.size() > 0 else 0.0, middle,
			100.0 * good / gaps.size(), outs / hours, laps, homes / hours, float(spent) / steps, sum / hours / 36.0, gaps[int(gaps.size() * 0.05)], gaps[int(gaps.size() * 0.95)]])
	_check(clashes == 0, "%s: no two trains in one block (%d)" % [name, clashes])
	_check(worst_idle < 5.0, "%s: every train moves when it can (longest stand %.1f s)" % [name, worst_idle])
	_check(outs > 0, "%s: trains come out of the depot (%d)" % [name, outs])
	_check(laps > 0, "%s: the player gets round (%d laps)" % [name, laps])
	if how != Player.Manner.PARKED:
		_check(waits.is_empty() or waits[-1] < 240.0, "%s: no red lasts for ever (%.0f s)" % [name, waits[-1] if waits.size() > 0 else 0.0])


## The first lap from Uttara North, as a new player meets it.
func _one_way(seeds: int, first: int) -> void:
	for hour: float in [8.2, 12.0]:
		var trips := 0
		var with_red := 0
		var with_yellow := 0
		var total := 0.0
		var worst := 0.0
		var reasons := {}
		for seed in range(first, first + seeds):
			var trip := TripSetup.new()
			trip.hour = hour
			var traffic := Traffic.new()
			traffic.setup(_map, seed * 31, trip)
			var player := Player.new(_map, traffic.times, seed, 0, 0)
			var held := 0.0
			var slowed := false
			var t := 0.0
			while t < 3000.0 and player.leg == 0 and player.next_station < 8 or player.speed > 0.0:
				traffic.step(DT, player.leg, player)
				t += DT
				var red := traffic.player_authority_m()
				player.drive(DT, red)
				if player.speed == 0.0 and player.wait <= 0.0 and player.doors == TrainSim.Doors.CLOSED and red - player.position_m < 40.0:
					held += DT
					var why := traffic.reason_for_red()
					reasons[why] = reasons.get(why, 0) + DT
				elif player.speed > 1.0 and red - player.position_m < 150.0 and player.next_station < 8:
					slowed = true
			trips += 1
			with_red += int(held > 2.0)
			with_yellow += int(slowed and held <= 2.0)
			total += held
			worst = maxf(worst, held)
			traffic.free()
		print("one way at %.1f h: %d trips, %d stopped at red, %d more slowed by one, %.0f s a trip, worst %.0f s" % [hour, trips, with_red, with_yellow, total / trips, worst])
		print("   ", reasons)


func _same_day() -> void:
	var seen: Array[String] = []
	for k in 2:
		var traffic := Traffic.new()
		traffic.setup(_map, 5, TripSetup.new())
		var player := Player.new(_map, traffic.times, 5, 0, 0)
		var log := ""
		for i in 4000:
			traffic.step(DT, player.leg, player)
			player.drive(DT, traffic.player_authority_m())
			if i % 500 == 0:
				for train in traffic.trains:
					log += "%d %.3f " % [train.leg, train.front_m]
		seen.append(log)
		traffic.free()
	_check(seen[0] == seen[1], "the same seed gives the same day")


## What the platform displays say, against the trains that then came.
func _displays() -> void:
	for hour: float in [8.2, 12.0]:
		var trip := TripSetup.new()
		trip.hour = hour
		var traffic := Traffic.new()
		traffic.setup(_map, 9, trip)
		var player := Player.new(_map, traffic.times, 9, 0, 0)
		var told: Array[Dictionary] = []
		var came := {}  # platform to the times at which trains stopped there
		var there := {}
		var cost := 0
		var calls := 0
		var order := true
		for i in int(3.0 * 3600.0 / DT):
			traffic.step(DT, player.leg, player)
			player.drive(DT, traffic.player_authority_m())
			var now := {}
			for item: Dictionary in traffic.open_platforms():
				var key := Vector2i(item.station, int(item.northbound))
				now[key] = true
				if not there.has(key):
					if not came.has(key):
						came[key] = []
					came[key].append(i * DT)
			there = now
			if i % 60 == 30:
				var began := Time.get_ticks_usec()
				for station in 9:
					for way in 2:
						var minutes := traffic.next_trains(station, way == 1)
						order = order and minutes.size() == 2 and minutes[0] <= minutes[1] and minutes[0] >= 0
						if station > 0 and station < 8:
							told.append({"key": Vector2i(station, way), "at": i * DT, "minutes": minutes})
				cost += Time.get_ticks_usec() - began
				calls += 1
		var off: Array[Array] = [[], []]
		for item in told:
			var next: Array = came[item.key].filter(func(t: float) -> bool: return t >= item.at - 1.0)
			# A train that stands there now is the first one.
			if item.minutes[0] == 0 and (next.is_empty() or next[0] > item.at + 60.0):
				next.push_front(item.at)
			for k in 2:
				if next.size() > k and item.at < 2.0 * 3600.0:
					off[k].append(absf((next[k] - item.at) / 60.0 - item.minutes[k]))
		var text := ""
		for k in 2:
			off[k].sort()
			text += "%s train: half within %.1f min, nine in ten within %.1f min. " % [["next", "second"][k], off[k][off[k].size() / 2], off[k][off[k].size() * 9 / 10]]
		_check(order and off[0][off[0].size() / 2] < 1.0, "displays at %.1f h, %s%.2f ms for all 18" % [hour, text, cost / 1000.0 / calls])
		traffic.free()
