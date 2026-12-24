class_name CrowdCast
extends RefCounted
## The people in the models, what they may wear, and how many come at which hour.

## name, height as in tools/folk.py, woman, how often seen, colours of the first and second garment.
const PEOPLE: Array[Dictionary] = [
	{"name": "office_man", "height": 1.67, "woman": false, "often": 1.3, "a": [0, 1, 2, 3, 4, 9], "b": [20, 21, 22, 23]},
	{"name": "manager", "height": 1.64, "woman": false, "often": 0.9, "a": [0, 1, 2, 5, 7], "b": [20, 21, 22, 23]},
	{"name": "checked", "height": 1.70, "woman": false, "often": 1.2, "a": [0, 1, 4, 5, 6, 8], "b": [20, 21, 22, 23]},
	{"name": "student", "height": 1.73, "woman": false, "often": 1.1, "a": [0, 6, 9, 10, 11, 12, 13], "b": [20]},
	{"name": "polo", "height": 1.62, "woman": false, "often": 1.1, "a": [3, 6, 9, 10, 11, 12, 15], "b": [20, 21, 22, 23]},
	{"name": "elder", "height": 1.62, "woman": false, "often": 0.6, "a": [0, 0, 1, 5, 7], "b": [20]},
	{"name": "young_panjabi", "height": 1.69, "woman": false, "often": 0.7, "a": [0, 3, 9, 11, 14, 16], "b": [20]},
	{"name": "saree", "height": 1.55, "woman": true, "often": 0.6, "a": [24, 25, 26, 27, 28, 29], "b": [30, 31, 32, 33]},
	{"name": "saree_elder", "height": 1.50, "woman": true, "often": 0.3, "a": [0, 7, 5, 28, 8], "b": [30, 32, 34]},
	{"name": "kameez", "height": 1.56, "woman": true, "often": 0.8, "a": [24, 25, 26, 27, 28, 29, 12], "b": [30, 31, 33, 35, 36]},
	{"name": "hijab", "height": 1.54, "woman": true, "often": 0.9, "a": [16, 17, 25, 27, 28, 35, 14], "b": [30, 34, 36, 37, 38]},
	{"name": "student_girl", "height": 1.57, "woman": true, "often": 0.7, "a": [24, 26, 27, 29, 12, 13, 36], "b": [30, 31, 35, 37]},
	{"name": "burqa", "height": 1.56, "woman": true, "often": 0.6, "a": [0], "b": [0]},
	{"name": "niqab", "height": 1.53, "woman": true, "often": 0.3, "a": [0], "b": [0]},
]

## Cloth colours. The first 20 are mostly shirts, 20 to 23 trousers (these only shift the
## woven colour), the rest women's clothes.
const CLOTH: PackedColorArray = [
	Color(1.0, 1.0, 1.0), Color(0.80, 0.90, 1.0), Color(1.0, 0.93, 0.93), Color(0.52, 0.66, 0.86),
	Color(0.80, 0.80, 0.82), Color(0.94, 0.90, 0.78), Color(0.62, 0.70, 0.60), Color(0.86, 0.80, 0.70),
	Color(0.70, 0.62, 0.56), Color(0.24, 0.32, 0.50), Color(0.16, 0.17, 0.20), Color(0.50, 0.14, 0.16),
	Color(0.16, 0.36, 0.32), Color(0.76, 0.56, 0.18), Color(0.20, 0.28, 0.24), Color(0.30, 0.32, 0.36),
	Color(0.34, 0.24, 0.36), Color(0.48, 0.52, 0.60), Color(0.72, 0.44, 0.36), Color(0.60, 0.60, 0.44),
	Color(1.0, 1.0, 1.0), Color(1.0, 0.93, 0.80), Color(0.80, 0.88, 1.0), Color(0.70, 0.70, 0.70),
	Color(0.70, 0.16, 0.24), Color(0.10, 0.42, 0.44), Color(0.82, 0.50, 0.16), Color(0.46, 0.18, 0.42),
	Color(0.18, 0.28, 0.54), Color(0.88, 0.58, 0.62), Color(0.92, 0.88, 0.80), Color(0.72, 0.18, 0.26),
	Color(0.14, 0.14, 0.17), Color(0.80, 0.62, 0.22), Color(0.44, 0.40, 0.38), Color(0.66, 0.80, 0.74),
	Color(0.32, 0.46, 0.38), Color(0.62, 0.46, 0.50), Color(0.24, 0.26, 0.38), Color(1.0, 1.0, 1.0),
]

## Weekday crowd by hour, 0 to 1, with the peaks of the plan: 08:10 to 10:00 and 16:30 to 19:05.
const HOURS: Array[Vector2] = [Vector2(0.0, 0.08), Vector2(5.5, 0.08), Vector2(6.5, 0.32), Vector2(7.5, 0.72), Vector2(8.17, 1.0),
	Vector2(10.0, 1.0), Vector2(11.0, 0.60), Vector2(13.0, 0.48), Vector2(15.5, 0.62), Vector2(16.5, 1.0), Vector2(19.08, 1.0),
	Vector2(20.5, 0.55), Vector2(22.0, 0.25), Vector2(24.0, 0.08)]
## How busy each station is, in the order of the route. A guess, apart from Mirpur 10.
const STATIONS: Array[float] = [0.90, 0.40, 0.35, 0.80, 0.75, 1.0, 0.60, 0.60, 0.75]
## Share of the people on board who leave at each station. Also a guess.
const LEAVING: Array[float] = [0.0, 0.05, 0.06, 0.12, 0.14, 0.28, 0.14, 0.14, 0.40]

const MOST_ON_BOARD := 170
const MOST_WAITING := 64

var _rng: RandomNumberGenerator
var _bag_men: Array[int] = []
var _bag_women: Array[int] = []


func _init(rng: RandomNumberGenerator) -> void:
	_rng = rng


static func demand(hour: float, weather: int) -> float:
	hour = fposmod(hour, 24.0)
	var out := HOURS[-1].y
	for i in range(1, HOURS.size()):
		if hour <= HOURS[i].x:
			out = lerpf(HOURS[i - 1].y, HOURS[i].y, inverse_lerp(HOURS[i - 1].x, HOURS[i].x, hour))
			break
	return out * (0.9 if weather == TripSetup.Weather.RAIN else 1.0)


## The next person. The first car is for women only, as on the real line.
func pick(women_only: bool, not_these: Array[int] = []) -> Person:
	var woman := women_only or _rng.randf() < 0.30
	var bag := _bag_women if woman else _bag_men
	if bag.is_empty():
		_fill(bag, woman)
	var p := Person.new()
	p.who = bag.pop_back()
	# Nobody sits next to a double.
	if p.who in not_these:
		for i in range(bag.size() - 1, -1, -1):
			if not bag[i] in not_these:
				var kept := bag[i]
				bag[i] = p.who
				p.who = kept
				break
	var info := PEOPLE[p.who]
	p.height = info.height
	p.wide = _rng.randf_range(0.97, 1.05)
	p.tint_a = info.a[_rng.randi() % info.a.size()]
	p.tint_b = info.b[_rng.randi() % info.b.size()]
	p.seed = _rng.randf_range(0.02, 0.97)
	p.look = _rng.randf_range(-0.30, 0.30)
	p.speed = _rng.randf_range(1.12, 1.24)
	return p


## Two rounds of everybody, by how often they are seen, well mixed.
func _fill(bag: Array[int], woman: bool) -> void:
	for i in PEOPLE.size():
		if PEOPLE[i].woman == woman and ResourceLoader.exists(CrowdView.MODEL % [PEOPLE[i].name, "near"]):
			for k in roundi(PEOPLE[i].often * 3.3):
				bag.append(i)
	for i in range(bag.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var kept := bag[i]
		bag[i] = bag[j]
		bag[j] = kept
	# The same person never comes twice in a row.
	for i in range(1, bag.size() - 1):
		if bag[i] == bag[i - 1]:
			var kept := bag[i]
			bag[i] = bag[(i + 5) % bag.size()]
			bag[(i + 5) % bag.size()] = kept
