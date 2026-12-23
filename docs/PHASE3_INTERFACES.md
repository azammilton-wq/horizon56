# Phase 3 interfaces: life

Read docs/GAME_PLAN.md, then the last section of docs/PHASE2_INTERFACES.md (desktop quality first) and its UI direction, then the rules at the end of docs/PHASE1_INTERFACES.md. This file wins where they differ.

## What we know from the owner's phone

Version 0.2.0 runs on an old Huawei at 10 to 12 FPS on Medium. The owner accepts that: quality first, optimising in Phase 5. Still, every new system must scale by graphics level and cost almost nothing on LOW. Nothing may allocate nodes or rebuild meshes every frame.

## Ownership

| Agent | Folders | Work |
|---|---|---|
| 1 people | people/ | Passengers and crowds |
| 2 sound | audio/, main/horn.gd | Train and city sounds, computer voice, menu music |
| 3 weather | weather/, main/sky.gdshader, and light edits in city/ and track/ and train/ for night and wet looks | Rain, winter fog, sunset, night |
| 4 game | ui/, main/ (except above), game/, tests/, tools/build*, project.godot, export_presets.cfg | Free drive, settings, joining everything |

The main session owns fx/ and docs/. Copy finished work into the shared repo early (a working first version within the first third of your time), then again when it improves. Never leave the repo in a state that does not load.

## Shared values

`class_name TripSetup extends RefCounted` in game/trip_setup.gd (agent 4, written first):

- `enum Weather { CLEAR, RAIN, FOG }`
- `var mode: int` (TrainSim.Mode), `var free_drive := false`, `var start_station := 0`
- `var weather: int = Weather.CLEAR`
- `var hour := 8.17` (0 to 24, decimal hours, Dhaka time, at the start of the trip)

Shader globals, declared in project.godot by agent 4: the four from Phase 2, plus `night_level` (float, 0 by day to 1 at night). Agent 3 sets night_level, rain_intensity and puddle_level at run time. main sets train_wind and train_position. In a private copy, add night_level to project.godot yourself until agent 4 has delivered it.

## New classes

`class_name Crowd extends Node3D` in people/crowd.gd
- `func build(route: RouteData, view: TrainView)`
- `func set_trip(hour: float, weather: int)`: crowd size by hour for each station, from the weekday peaks in the plan. The seed is fixed per trip.
- `func update_from(sim: TrainSim, delta: float)`: people wait behind the yellow line, board and leave through the open doors, then sit or stand inside. Works from sim.doors, sim.door_fraction and sim.next_station.
- `func set_quality(level: int)`
- `var on_board: int`, `func waiting_at(index: int) -> int`

`class_name Soundscape extends Node` in audio/soundscape.gd
- `func setup(route: RouteData)`
- `func update_from(sim: TrainSim, view: int, delta: float)`: view is CameraRig.View, so cab, saloon and outside sound different
- `func set_trip(hour: float, weather: int)`, `func set_crowd(level: float)` (0 to 1)
- `func set_horn(pressed: bool)`, `func set_running(on: bool)` (false in pause), `func set_menu(on: bool)` (menu music, only there)
- `func set_volume(bus: StringName, linear: float)` with buses `Train`, `City`, `Voice`, `Music`, created in code

`class_name WeatherSystem extends Node3D` in weather/weather_system.gd
- `func setup(route: RouteData, env: Environment, sun: DirectionalLight3D, sky: ShaderMaterial, lens: ShaderMaterial)`
- `func set_trip(hour: float, weather: int)`
- `func apply(level: int)`: called right after GraphicsQuality.apply, and on top of it. It may change light, fog, sky, ambient light and exposure, and must give the same result when called twice.
- `func update_from(sim: TrainSim, camera: Camera3D, view: int, delta: float)`: time moves slowly during a trip. No rain falls under station roofs or inside the train.
- `var grip: float` (1 dry, about 0.8 in rain) for later use, `var is_dark: bool` for headlights and lamps

Until a class exists, main checks with ResourceLoader.exists and goes on without it.

## People

Dhaka commuters: men and women of different ages, office shirts, panjabi, saree, salwar kameez, hijab and burqa, students with bags. Respectful and ordinary, no caricature, no real person's face. Fully clothed, natural proportions. Our own meshes and textures made by code, with skinned or vertex-shader animation (walk, idle, look at phone, sit, hold a strap). Near people have detailed meshes with several body shapes; far ones are cheap. Counts by level: LOW about 12 in view, ULTRA up to about 250. Use MultiMesh with the animation baked to a texture where it helps. Feet must stay on the floor.

## Sound

Everything is synthesised by our own code or comes from CC0 sources with the licence recorded. Motor and inverter pitch follow speed, rail joints and curve squeal follow the track, brakes hiss, doors chime and slide, air conditioning hums. Station halls reverberate and open viaduct does not. Below, a Dhaka street: rickshaw bells, horns, a distant call to prayer only if it can be done respectfully and at the right hour, otherwise leave it out. Voice: English, clear and calm, with station names as Dhaka people say them ("Uttara North", "Pallabi", "Mirpur Ten"). Announce the next station after departure, arrival and "doors closing". Use a free text-to-speech engine offline and ship the sound files. Record engine, voice and licence. Menu music is an original piece made by our code. Total under 40 MB.

## Weather

Four looks asked for by the owner: clear day, monsoon rain, winter fog, and the hours of sunset and night. Rain has falling streaks, drops on the windscreen that the wipers clear, wet surfaces and puddles, a grey sky and distant lightning. Fog is thick enough to change how one drives, with the signals still readable at braking distance. At night windows, shop signs, street lamps, station lamps, signals and the train's own lights carry the picture, and the headlights light the track. Lights must look right on Compatibility too, mostly through emission and a few real lights. At full rain the road must show puddles and still look like a road, which it does not at present.

## Free drive and settings

Free drive: choose the start station, hour and weather, no score and no timetable. Career comes in Phase 4, so leave no dead buttons for it. Settings: graphics, 30 or 60 FPS, four volumes, vibration. Settings are saved. The visual language is the approved enamel desk and printed paper of version 0.2.0. The owner likes it, so extend it and do not restyle it.

## Reporting

Hand back a short report: what works, what was measured, what is a guess, what is unfinished. Tests go in your own folder as test_*.gd.
