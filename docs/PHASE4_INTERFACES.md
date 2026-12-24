# Phase 4 interfaces: realistic mode, career and cutscenes

Read docs/GAME_PLAN.md (sections 3, 5 and Phase 4 with its cutscene table), then docs/PHASE3_INTERFACES.md, the "desktop quality first" section and UI direction of docs/PHASE2_INTERFACES.md, and the rules at the end of docs/PHASE1_INTERFACES.md. This file wins where they differ.

Version 0.3.0 has everything of Phases 1 to 3. Easy mode must stay exactly as simple as it is, and every old test must keep passing.

## Ownership

| Agent | Folders | Work |
|---|---|---|
| 1 depot | depot/, track/, tools/route/ | Diabari depot, the run to Uttara North, cutscene 5 scene content |
| 2 cab | cab/, train/, cameras/ | Cab systems, start-up, real controls, cab screens, platform camera, grip |
| 3 events | events/, cutscenes/, people/ | Events and penalties, the cutscene player and cutscenes 1 to 6 |
| 4 game | game/, ui/, main/, tests/, tools/build*, project.godot, export_presets.cfg | Career, saving, realistic trip flow, joining |

city/, weather/ and audio/ are finished. Agent 1 may change city/ data near the depot, agent 2 may add sounds in audio/ (switches, compressor, pantograph, buzzer). Say so in the report. The main session owns fx/ and docs/.

Copy a first working version into the shared repo within the first third of your time, and never leave it in a state that does not load. The account has a usage limit that can stop everyone at any moment, so save often and keep picture rounds few.

## Realistic trip

1. Start in the depot, train dark. Start-up list: battery on, key in, pantograph up, compressor builds main air, reverser forward, headlights on, brake test (full service, check pressure, release).
2. Drive out on the lead track at 25 km/h at most, and stop at the Uttara North platform marker.
3. The scored trip to Agargaon: stop within 0.5 m, doors on the correct side, platform camera check, departure signal.
4. Speeding triggers the emergency brake. A serious mistake (passing a red signal, leaving with a passenger caught in the doors, repeated emergency brakes) ends the trip with a plain explanation.

The player may also start a realistic trip at Uttara North with the train ready, as in 0.3.0.

## New classes

`class_name Depot extends Node3D` in depot/depot.gd
- `func build(route: RouteData)`, `func set_active(on: bool)`: costs nothing when off
- `func lead_route() -> RouteData`: a route of its own that ends exactly on the platform track of Uttara North, so a train standing at its stop marker has the same transforms as one standing at station 0 of the main route. main then swaps routes at a standstill, unseen
- `func update_from(sim: TrainSim, awake: float)`: awake from 0 to 1 brings up the shed lights

`class_name CabSystems extends RefCounted` in cab/cab_systems.gd: no nodes, testable headless
- `func _init(cold: bool)`, `func step(delta: float, sim: TrainSim)`
- Switches as an enum and `func press(control: int)`, `func set_control(control: int, value: float)`, `func state(control: int) -> float`
- `func ready_to_drive() -> bool`, `func next_step() -> int`, `func step_text(step: int) -> String` for the start-up list
- `signal changed(control: int)`, `signal alarm(text: String)`
- Dead man's switch: a warning after about 30 s without any control input, brakes 5 s later. Fair on a touch screen
`class_name CabPanel extends Control` in cab/cab_panel.gd: the touch panel for these systems in the approved enamel desk style, opened from the desk, never covering the track ahead while driving. `func setup(systems: CabSystems)`

`TrainSim` gets `var grip := 1.0` (set by main from WeatherSystem.grip): lower grip means wheel slip at high power and longer braking. In easy mode the help allows for it.

`class_name TripEvents extends RefCounted` in events/trip_events.gd
- `func _init(seed: int, setup: TripSetup, route: RouteData)`, `func step(delta: float, sim: TrainSim, crowd: Node)`
- Rush hour (longer dwell), blocked door (the doors reopen, the player closes again after a pause), slippery track in rain, a passenger or object near the edge that needs the horn, a red signal ahead that clears late. In easy mode: only rush hour, and blocked door now and then
- `signal started(kind: int, text: String)`, `signal ended(kind: int)`, `signal penalty(points: float, text: String)`, `signal trip_failed(text: String)`
- Nobody is ever hit or hurt. No such picture, sound or text

`class_name CutscenePlayer extends Node` in cutscenes/cutscene_player.gd
- `func setup(main: Node)`, `func play(id: int, extra := {})`, `func skip()`, `var playing: bool`, `signal finished(id: int)`
- Ids as an enum: OPENING, TRIP_START, ARRIVAL, BEST_MOMENT, DEPOT, UNLOCK. It has its own camera, hides the HUD, uses soft bars and a small "Tap to skip", and leaves the game exactly as it found it, also when skipped or when the app is paused
- Best moment: a small ring recorder of the sim's values, a few hundred KB at most, never per-frame allocation
- Shots avoid walls and buildings: test the line of sight from the camera to its subject

`class_name Career extends RefCounted` in game/career.gd
- Saved in user://career.cfg with a version number and a backup copy. Safe when missing, damaged or from a newer version
- About 12 to 15 levels: short clear trips first, then longer routes, rush hour, rain, fog, night, realistic driving, and last a full realistic trip from the depot in a monsoon night. Each has a goal and up to 3 stars. Stars open the next ones
- Free drive stays fully open from the first day
- Best scores of earlier versions are kept

## Small fixes to include

- Agent 3: people board only when the train is within 1.5 m of the marker, but easy mode accepts 2 m. Make boarding work up to the easy limit without anyone walking through a door post.
- Agent 1: Uttara Center has a vaulted roof in reality. Only if time allows.

## Reporting

Hand back a short report: what works, what was measured, what is a guess, what is unfinished. Tests go in your own folder as test_*.gd.
