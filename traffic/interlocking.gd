class_name Interlocking
extends RefCounted
## Which train has which piece of track, and what the signals show. Pure logic.
##
## A block is taken from the moment a train's front enters it until its rear has left it.
## Blocks that can be entered from more than one side (points, turnbacks, the climb to the
## depot, the platforms behind them) are locked: they must also be asked for, all the
## pieces up to the next place where a train may wait, all or nothing. So a train never
## stands where another one needs to pass, and nobody can block each other.
##
## Trains are TrafficTrain objects. Block and signal ids are those of LineMap.

const NONE := -1
const TWO := -2
## A train that has not asked again for this many updates has given up its place in the queue.
const FORGET := 12

var _map: LineMap
var _ids: Array = []  # block number to LineMap id
var _number := {}  # LineMap id to block number
var _locked: PackedByteArray = []
# For every leg: the blocks in order and the signals in order.
var _leg_blocks: Array[PackedInt32Array] = []
var _leg_from: Array[PackedFloat64Array] = []
var _signals: Array = []
var _places := {}  # signal id to its [leg, index] pairs

var _in: PackedInt32Array = []  # the train in each block, NONE, or TWO
var _owner: PackedInt32Array = []  # the train a locked block is given to
var _used: PackedByteArray = []  # 1 once the owner has been in it
var _trains: Array = []
var _queue: Array[Dictionary] = []
var _clock := 0
var _aspects := {}
var _fresh := false
## Set when two trains were ever found in one block, for the tests.
var clashes := 0


func _init(map: LineMap) -> void:
	_map = map
	for leg in LineMap.Leg.size():
		var numbers := PackedInt32Array()
		var from := PackedFloat64Array()
		for block in map.blocks(leg):
			if not _number.has(block.id):
				_number[block.id] = _ids.size()
				_ids.append(block.id)
			numbers.append(_number[block.id])
			from.append(block.from_m)
		_leg_blocks.append(numbers)
		_leg_from.append(from)
	_in.resize(_ids.size())
	_in.fill(NONE)
	_owner.resize(_ids.size())
	_owner.fill(NONE)
	_used.resize(_ids.size())
	_find_locked()
	for leg in LineMap.Leg.size():
		_signals.append(_read_signals(leg))


# --- Every tick ---

func update(trains: Array) -> void:
	_trains = trains
	_clock += 1
	_fresh = false
	_in.fill(NONE)
	for train: TrafficTrain in trains:
		var blocks := _leg_blocks[train.leg]
		_find_blocks(train)
		for i in range(train.first_block, train.last_block + 1):
			var b := blocks[i]
			if _in[b] != NONE and _in[b] != train.id:
				_in[b] = TWO
				clashes += 1
				continue
			_in[b] = train.id
			if _locked[b] and _owner[b] == NONE:
				_owner[b] = train.id  # it was put there
			if _owner[b] == train.id:
				_used[b] = 1
	for b in _owner.size():
		if _owner[b] != NONE and _used[b] and _in[b] != _owner[b]:
			_owner[b] = NONE
			_used[b] = 0
	for i in range(_queue.size() - 1, -1, -1):
		if _clock - int(_queue[i].at) > FORGET:
			_queue.remove_at(i)


## Asks for blocks, by LineMap id, for one train. True when it has them all.
func request(train: int, block_ids: Array) -> bool:
	var numbers := PackedInt32Array()
	for id: Variant in block_ids:
		numbers.append(_number[id])
	return _request(train, numbers)


## Gives back everything a train was given and has not entered yet.
func cancel(train: int) -> void:
	for b in _owner.size():
		if _owner[b] == train and _in[b] != train:
			_owner[b] = NONE
			_used[b] = 0
	_queue = _queue.filter(func(q: Dictionary) -> bool: return q.train != train)
	_fresh = false


## A train that has waited long goes to the head of the queue.
func put_first(train: int) -> void:
	for i in range(1, _queue.size()):
		if _queue[i].train == train:
			_queue.insert(0, _queue.pop_at(i))
			return


## Asks for the locked track after the next signals within `reach` metres.
func ask_ahead(train: TrafficTrain, reach: float) -> void:
	for signal_: Dictionary in _signals[train.leg]:
		if signal_.at_m < train.front_m:
			continue
		if signal_.at_m - train.front_m > reach:
			return
		if not (signal_.ask as PackedInt32Array).is_empty():
			_request(train.id, signal_.ask)
			return


# --- Questions ---

func aspect(signal_id: int) -> int:
	return aspects().get(signal_id, Track.Aspect.RED)


## Every signal id with its aspect.
func aspects() -> Dictionary:
	if not _fresh:
		_fresh = true
		_set_aspects()
	return _aspects


## Chainage of the first red signal ahead, INF when there is none. A platform signal that
## is red only because a train stands there with open doors does not count.
func authority_m(leg: int, m: float) -> float:
	var found := _red_ahead(_train_at(leg, m), leg, m)
	return INF if found.is_empty() else float(found.at_m)


## The same for one train, also when it is not at the place it last reported.
func authority_m_for(train: TrafficTrain) -> float:
	var found := _red_ahead(train, train.leg, train.front_m)
	return INF if found.is_empty() else float(found.at_m)


## The train that keeps the next red signal at red, or NONE.
func blocker(leg: int, m: float) -> int:
	var train := _train_at(leg, m)
	var found := _red_ahead(train, leg, m)
	if found.is_empty():
		return NONE
	var id := train.id if train != null else NONE
	for b: int in found.section:
		if _in[b] != NONE and _in[b] != id:
			return _in[b]
		if _owner[b] != NONE and _owner[b] != id:
			return _owner[b]
	# Free, but promised to somebody who asked earlier.
	for q in _queue:
		if q.train == id:
			return NONE
		for b: int in found.section:
			if (q.blocks as PackedInt32Array).has(b):
				return q.train
	return NONE


## True when nobody but this train is in, or was given, the blocks under and `more` blocks around this place.
func is_free(leg: int, front_m: float, more: int, me := NONE) -> bool:
	var probe := TrafficTrain.new()
	probe.jump(leg, front_m)
	_find_blocks(probe)
	var blocks := _leg_blocks[leg]
	for i in range(maxi(probe.first_block - more, 0), mini(probe.last_block + more, blocks.size() - 1) + 1):
		for by: int in [_in[blocks[i]], _owner[blocks[i]]]:
			if by != NONE and by != me:
				return false
	return true


## Blocks and signals of a leg, for the tests.
func signal_list(leg: int) -> Array:
	return _signals[leg]


# --- Inside ---

func _find_blocks(train: TrafficTrain) -> void:
	var from := _leg_from[train.leg]
	var last := from.size() - 1
	if train.block_leg != train.leg:
		train.block_leg = train.leg
		train.first_block = 0
		train.last_block = 0
	while train.last_block < last and train.front_m > from[train.last_block + 1]:
		train.last_block += 1
	while train.last_block > 0 and train.front_m <= from[train.last_block]:
		train.last_block -= 1
	var rear := train.rear_m()
	train.first_block = mini(train.first_block, train.last_block)
	while train.first_block < train.last_block and rear >= from[train.first_block + 1]:
		train.first_block += 1
	while train.first_block > 0 and rear < from[train.first_block]:
		train.first_block -= 1


func _request(train: int, blocks: PackedInt32Array) -> bool:
	var missing := false
	var taken := PackedInt32Array()
	for b in blocks:
		if _owner[b] == train:
			continue
		missing = true
		if (_in[b] != NONE and _in[b] != train) or _owner[b] != NONE:
			taken.append(b)
	if not missing:
		return true
	var can := taken.is_empty()
	var place := -1
	for i in _queue.size():
		var q := _queue[i]
		if q.train == train:
			place = i
			break
		# First come first served, unless the earlier train has to wait for something
		# that this one leaves alone.
		if can and _share(q.blocks, blocks) and (q.taken.is_empty() or _share(q.taken, blocks)):
			can = false
	if not can:
		var entry := {"train": train, "blocks": blocks, "taken": taken, "at": _clock}
		if place < 0:
			_queue.append(entry)
		else:
			_queue[place] = entry
		return false
	if place >= 0:
		_queue.remove_at(place)
	for b in blocks:
		if _owner[b] != train:
			_owner[b] = train
			_used[b] = 1 if _in[b] == train else 0
	_fresh = false
	return true


static func _share(a: PackedInt32Array, b: PackedInt32Array) -> bool:
	for x in a:
		if b.has(x):
			return true
	return false


func _train_at(leg: int, m: float) -> TrafficTrain:
	var best: TrafficTrain = null
	for train: TrafficTrain in _trains:
		if train.leg == leg and absf(train.front_m - m) < 25.0 \
				and (best == null or absf(train.front_m - m) < absf(best.front_m - m)):
			best = train
	return best


func _red_ahead(train: TrafficTrain, leg: int, m: float) -> Dictionary:
	for signal_: Dictionary in _signals[leg]:
		if signal_.at_m >= m and not _clear(signal_, train):
			return signal_
	return {}


## Free for this train to pass.
func _clear(signal_: Dictionary, train: TrafficTrain) -> bool:
	var me := train.id if train != null else NONE
	for b: int in signal_.section:
		if _in[b] != NONE and _in[b] != me:
			return false
		if _owner[b] != NONE and _owner[b] != me:
			return false
		if _locked[b] and _owner[b] != me:
			return false
	return true


func _set_aspects() -> void:
	# The train that comes to each signal first.
	var coming := {}
	for train: TrafficTrain in _trains:
		for i in (_signals[train.leg] as Array).size():
			if _signals[train.leg][i].at_m >= train.front_m:
				var key := train.leg * 1000 + i
				if not coming.has(key) or coming[key].front_m < train.front_m:
					coming[key] = train
				break
	for id: int in _places:
		var shown: int = Track.Aspect.RED
		for place: Vector2i in _places[id]:
			shown = mini(shown, _aspect_here(place, coming))
		_aspects[id] = shown


func _aspect_here(place: Vector2i, coming: Dictionary) -> int:
	var list: Array = _signals[place.x]
	var here: Dictionary = list[place.y]
	var train: TrafficTrain = coming.get(place.x * 1000 + place.y)
	if here.station >= 0:
		# Red until the train in the platform has finished there.
		if train == null or not train.may_leave or here.first_stop_after > train.next_stop:
			return Track.Aspect.RED
	elif train == null:
		train = _owner_behind(here, place.x)
	if not _clear(here, train):
		return Track.Aspect.RED
	if place.y + 1 < list.size():
		var next: Dictionary = list[place.y + 1]
		if next.station >= 0 or not _clear(next, _owner_behind(next, place.x)):
			return Track.Aspect.YELLOW
	return Track.Aspect.GREEN


## The train that was given the track after a signal further ahead and is on its way to it.
func _owner_behind(signal_: Dictionary, leg: int) -> TrafficTrain:
	for b: int in signal_.section:
		if _owner[b] != NONE:
			for train: TrafficTrain in _trains:
				if train.id == _owner[b]:
					return train if train.leg == leg and train.front_m <= signal_.at_m else null
	return null


# --- Reading the map ---

## A plain block lies between the first platform and the last one of a direction, and is
## always entered from the same block. All others are locked.
func _find_locked() -> void:
	_locked.resize(_ids.size())
	_locked.fill(1)
	for leg: int in [LineMap.Leg.SOUTH, LineMap.Leg.NORTH]:
		var stops := _map.route(leg).stations
		var first := _block_index(leg, stops[0].stop_m)
		for i in range(first + 1, _block_index(leg, stops[-1].stop_m) + 1):
			_locked[_leg_blocks[leg][i]] = 0
	var before := {}
	for leg in _leg_blocks.size():
		for i in range(1, _leg_blocks[leg].size()):
			var b := _leg_blocks[leg][i]
			var from := _leg_blocks[leg][i - 1]
			if before.get(b, from) != from:
				_locked[b] = 1
			before[b] = from


func _block_index(leg: int, m: float) -> int:
	return maxi(_leg_from[leg].bsearch(m) - 1, 0)


func _read_signals(leg: int) -> Array:
	var out: Array = []
	var given := _map.signals(leg)
	var blocks := _leg_blocks[leg]
	var from := _leg_from[leg]
	var stops := _map.route(leg).stations
	for k in given.size():
		var at: float = given[k].at_m
		var end: float = given[k + 1].at_m if k + 1 < given.size() else INF
		var section := PackedInt32Array()
		var first := blocks.find(_number.get(given[k].block, -1))
		if first < 0:
			push_error("Signal %s protects a block that is not on its leg" % given[k].id)
			continue
		section.append(blocks[first])
		for i in range(first + 1, blocks.size()):
			if from[i] >= end - 1.0:
				break
			section.append(blocks[i])
		var after := 0
		while after < stops.size() and float(stops[after].stop_m) < at:
			after += 1
		out.append({"id": given[k].id, "at_m": at, "section": section, "station": given[k].station,
				"first_stop_after": after, "ask": PackedInt32Array()})
		if not _places.has(given[k].id):
			_places[given[k].id] = []
		_places[given[k].id].append(Vector2i(leg, k))
	for k in out.size():
		out[k].ask = _pieces_to_ask(leg, out, k)
	return out


func _pieces_to_ask(leg: int, list: Array, k: int) -> PackedInt32Array:
	var ask := PackedInt32Array()
	if leg == LineMap.Leg.SOUTH or leg == LineMap.Leg.NORTH:
		return ask
	for i in range(k, list.size()):
		if i > k and _may_wait_at(leg, list[i].at_m):
			break
		for b: int in list[i].section:
			if _locked[b]:
				ask.append(b)
	return ask


## Only the depot lines have places to wait: a train there is in nobody's way, because the
## ways out and in wait on two different tracks.
func _may_wait_at(leg: int, at_m: float) -> bool:
	var probe := TrafficTrain.new()
	probe.jump(leg, at_m - TrafficTrain.SIGNAL_GAP)
	_find_blocks(probe)
	for i in range(probe.first_block, probe.last_block + 1):
		var b := _leg_blocks[leg][i]
		for other in _leg_blocks.size():
			if other != LineMap.Leg.DEPOT_OUT and other != LineMap.Leg.DEPOT_IN and _leg_blocks[other].has(b):
				return false
	return true
