class_name WeatherLook
extends RefCounted
## What the sky, the light and the fog look like at an hour and in a weather.
## Pure numbers: the same hour, weather and base always give the same look.
##
## `base` holds the look that main and GraphicsQuality set up for a clear morning.
## By day in clear weather the result is exactly that base.

## Light from everywhere at night, as a share of the day's. Much more than the eye would
## have: the picture should look like a photo by a phone, in which every shape can be read.
const NIGHT_AMBIENT := 1.05
const HAZE_NIGHT := Color(0.15, 0.112, 0.085)

## Height of the sun by the hour, in degrees, for a day in spring or autumn.
const SUN_HEIGHT: Array[Vector2] = [Vector2(0.0, -50), Vector2(4.6, -18), Vector2(5.8, 0), Vector2(6.5, 13),
	Vector2(7.3, 33), Vector2(8.0, 50), Vector2(9.0, 54), Vector2(12.0, 66), Vector2(14.5, 54), Vector2(15.6, 40),
	Vector2(16.5, 26), Vector2(17.3, 12), Vector2(18.0, 0), Vector2(18.35, -6), Vector2(19.2, -18), Vector2(24.0, -50)]
## Its direction, as the turn of the light about the vertical. East is 90.
const SUN_TURN: Array[Vector2] = [Vector2(0.0, 90), Vector2(5.8, 80), Vector2(8.0, 37), Vector2(9.0, 28),
	Vector2(12.0, -5), Vector2(15.6, -52), Vector2(18.0, -72), Vector2(24.0, -90)]
## The base sun stands still for this long, then eases into the tables above.
const BASE_HOURS := Vector2(7.9, 8.6)
const BASE_EASE := 1.2
const MOON_HEIGHT := 47.0
const MOON_TURN := 142.0

## Sky colours by the height of the sun, for clear weather: height, top, horizon.
## Above DAY_HEIGHT the base colours apply.
const DAY_HEIGHT := 30.0
const CLEAR_SKY: Array = [
	[-14.0, Color(0.036, 0.046, 0.090), HAZE_NIGHT],
	[-6.0, Color(0.095, 0.115, 0.235), Color(0.36, 0.235, 0.20)],
	[-1.0, Color(0.19, 0.24, 0.42), Color(0.74, 0.47, 0.34)],
	[5.0, Color(0.30, 0.41, 0.60), Color(0.93, 0.70, 0.48)],
	[14.0, Color(0.31, 0.48, 0.70), Color(0.90, 0.80, 0.66)],
]
const RAIN_TOP := Color(0.37, 0.41, 0.455)
const RAIN_LOW := Color(0.60, 0.635, 0.655)
const RAIN_NIGHT_TOP := Color(0.050, 0.046, 0.052)
const RAIN_NIGHT_LOW := Color(0.125, 0.100, 0.085)
const FOG_TOP := Color(0.70, 0.735, 0.76)
const FOG_LOW := Color(0.795, 0.805, 0.80)
const FOG_NIGHT_TOP := Color(0.070, 0.062, 0.058)
const FOG_NIGHT_LOW := Color(0.155, 0.130, 0.108)

## How far one sees in winter fog, in metres. It varies along the line between these.
const FOG_SIGHT := Vector2(160.0, 270.0)


static func at(hour: float, weather: int, base: Dictionary) -> Dictionary:
	hour = fposmod(hour, 24.0)
	var height := _table(SUN_HEIGHT, hour)
	var turn := _table(SUN_TURN, hour)
	var rain := 1.0 if weather == TripSetup.Weather.RAIN else 0.0
	var fog := 1.0 if weather == TripSetup.Weather.FOG else 0.0
	var clear := 1.0 - rain - fog

	# 1 in full daylight, 0 when the last light has gone.
	var day := smoothstep(-10.0, 12.0, height)
	var night := 1.0 - smoothstep(-6.0, 3.0, height)
	# In rain and fog the lamps come on earlier.
	night = maxf(night, (1.0 - smoothstep(-2.0, 16.0, height)) * (1.0 - clear))
	var gold := smoothstep(-13.0, 2.0, height) * (1.0 - smoothstep(8.0, DAY_HEIGHT, height))

	# --- Sky and fog colour ---
	var top: Color = base.sky_top
	var low: Color = base.sky_low
	var colours := _clear_sky(height, top, low)
	top = colours[0]
	low = colours[1]
	var dim := smoothstep(-9.0, 14.0, height)
	if rain > 0.0:
		top = RAIN_NIGHT_TOP.lerp(RAIN_TOP, dim)
		low = RAIN_NIGHT_LOW.lerp(RAIN_LOW, dim)
	elif fog > 0.0:
		top = FOG_NIGHT_TOP.lerp(FOG_TOP, dim).lerp(FOG_TOP * Color(1.0, 0.86, 0.70), gold * 0.7 * dim)
		low = FOG_NIGHT_LOW.lerp(FOG_LOW, dim).lerp(FOG_LOW * Color(1.02, 0.84, 0.66), gold * 0.7 * dim)

	# --- Sun, or the moon after dusk ---
	var near_base := 1.0 - smoothstep(0.0, BASE_EASE, maxf(BASE_HOURS.x - hour, hour - BASE_HOURS.y))
	var base_turn: Vector3 = base.sun_turn
	var sun_turn := Vector3(lerpf(-height, base_turn.x, near_base), lerpf(turn, base_turn.y, near_base), 0.0)
	var warm := Color(1.0, 0.36, 0.13).lerp(Color(1.0, 0.72, 0.42), smoothstep(0.0, 12.0, height))
	var base_colour: Color = base.sun_colour
	var sun_colour := warm.lerp(base_colour, smoothstep(6.0, DAY_HEIGHT, height))
	var sun_power := smoothstep(-1.5, 16.0, height)
	var moon := height < -4.0
	var disc_turn := sun_turn
	if moon:
		sun_turn = Vector3(-MOON_HEIGHT, MOON_TURN, 0.0)
		disc_turn = sun_turn
		sun_colour = Color(0.60, 0.72, 1.0)
		sun_power = 0.24 * smoothstep(-4.0, -12.0, height)
	sun_power *= 1.0 - 0.80 * rain - 0.72 * fog
	sun_colour = sun_colour.lerp(Color(0.92, 0.95, 1.0) if rain > 0.0 else Color(1.0, 0.97, 0.92), (1.0 - clear) * 0.7 * dim)

	# --- Light from everywhere ---
	var ambient_colour: Color = base.ambient_colour
	var dusk_colour := Color(0.66, 0.62, 0.72)
	# A clear night is lit by the moon, low cloud and fog by the lamps of the city.
	var night_colour := Color(0.50, 0.53, 0.66).lerp(Color(0.66, 0.57, 0.49), 1.0 - clear)
	ambient_colour = ambient_colour.lerp(dusk_colour, gold * 0.8).lerp(night_colour, 1.0 - day)
	ambient_colour = ambient_colour.lerp(Color(0.78, 0.81, 0.84), (1.0 - clear) * day)
	var ambient := lerpf(NIGHT_AMBIENT, 1.0, day) * (1.0 + lerpf(0.75, 0.40, day) * rain + 0.35 * fog)

	return {
		"sky_top": top,
		"sky_low": low,
		"sun_turn": sun_turn,
		"disc_turn": disc_turn,
		"sun_colour": sun_colour,
		"sun_power": sun_power,
		# Sharp shadows only from a clear sun that is well up.
		"sun_shadow": clear > 0.0 and height > 2.0,
		"ambient_colour": ambient_colour,
		"ambient": ambient,
		"moon": 1.0 if moon else 0.0,
		"disc": (smoothstep(-2.0, 1.0, height) if not moon else smoothstep(-6.0, -12.0, height)) * (1.0 - rain) * (1.0 - 0.65 * fog),
		"glow": gold * (1.0 - 0.8 * (1.0 - clear)),
		"clouds": 0.42 * clear + 1.0 * rain,
		"cloud_light": lerpf(0.10, 1.0, dim),
		"stars": smoothstep(-5.0, -18.0, height) * clear,
		"haze": night * (1.0 - 0.3 * rain),
		"night": night,
		"day": day,
		"gold": gold,
		"rain": rain,
		"fog": fog,
	}


## Fog from x to y metres. `patch` from 0 to 1 is how thin the winter fog is just here.
static func fog_range(look: Dictionary, base: Dictionary, patch := 0.5) -> Vector2:
	var clear := Vector2(base.fog_begin, base.fog_end)
	clear = clear.lerp(Vector2(clear.x * 0.6, clear.y * 0.95), 1.0 - look.day)
	var wet := Vector2(45.0, 620.0)
	var thick := Vector2(6.0, lerpf(FOG_SIGHT.x, FOG_SIGHT.y, patch))
	return clear.lerp(wet, look.rain).lerp(thick, look.fog)


static func _clear_sky(height: float, top: Color, low: Color) -> Array[Color]:
	if height >= DAY_HEIGHT:
		return [top, low]
	var from: Array = CLEAR_SKY[0]
	for item: Array in CLEAR_SKY:
		if height < item[0]:
			var t := inverse_lerp(from[0], item[0], height) if item != from else 0.0
			return [(from[1] as Color).lerp(item[1], t), (from[2] as Color).lerp(item[2], t)]
		from = item
	var t := inverse_lerp(from[0], DAY_HEIGHT, height)
	return [(from[1] as Color).lerp(top, t), (from[2] as Color).lerp(low, t)]


static func _table(points: Array[Vector2], x: float) -> float:
	for i in range(1, points.size()):
		if x <= points[i].x:
			return lerpf(points[i - 1].y, points[i].y, inverse_lerp(points[i - 1].x, points[i].x, x))
	return points[-1].y
