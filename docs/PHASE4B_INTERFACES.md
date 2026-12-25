# Phase 4B interfaces: other trains and the loop (0.5.0)

Read docs/GAME_PLAN.md (Phase 4B, sections 3 and 5), docs/PHASE4_INTERFACES.md, the UI direction of docs/PHASE2_INTERFACES.md and the rules at the end of docs/PHASE1_INTERFACES.md. This file wins where they differ.

The owner decided: a train every 6 to 8 minutes, closer at rush hour; the loop is in free drive and in the career; other trains also leave the depot at random and cause real red signals.

## Where to work

Shared tree: the git worktree this file was copied into (`loop/`, local branch `loop-wip`). NOT /home/user/horizon56, which is reserved for the 0.4.1 speed update. Work in a private copy, copy your own folders into the shared tree when they load and pass, and commit nothing. Never write outside your folders.

| Agent | Folders | Work |
|---|---|---|
| 1 line | track/, depot/, tools/route/, data/route* | Return track as a route, turnbacks, points, north-facing signals, boards and platform doors, line map and blocks |
| 2 traffic | traffic/ (new), train/, people/, events/, audio/ | Computer trains, dispatcher, interlocking, their looks and sound, passengers and announcements northbound |
| 3 game | game/, ui/, main/, cameras/, cutscenes/, cab/, tests/, tools/build*, project.godot, export_presets.cfg | Loop flow, changing ends, lap score, career levels, HUD both ways, joining |

train/, people/, city/ and weather/ are being optimised right now for 0.4.1. Agent 2 starts with traffic/ and events/, and edits train/ and people/ only after the main session says the 0.4.1 files have been merged into the shared tree. Everybody else reads those folders only. fx/ and docs/ belong to the main session.

First third of your time: put the class skeletons below, with working simple versions, into the shared tree so the others can build on them.

## Routes

Every movement is a RouteData of its own, driven with growing chainage, as LeadRoute already does. Routes are swapped only under a standing train, and where two meet, the transforms match exactly (test it). The northbound track is the other track at TRACK_SPACING. Its platform is on the left as well, so a route turned by 180 degrees keeps side rules, doors and boards the same.

| Id | From | To |
|---|---|---|
| SOUTH | Uttara North, player's track | Agargaon (the present route) |
| TAIL_SOUTH | Agargaon stop marker | Stop mark on the turnback track beyond |
| CROSS_SOUTH | Turnback, other cab, over the points | Agargaon northbound platform marker |
| NORTH | Agargaon northbound | Uttara North northbound |
| TAIL_NORTH | Uttara North northbound marker | Turnback track beyond the station |
| CROSS_NORTH | Turnback, other cab, over the points | Uttara North southbound marker |
| DEPOT_OUT | Diabari depot | Uttara North southbound marker (the present lead route) |
| DEPOT_IN | Last northbound station before the branch | Depot stabling track |

Changing ends: the train does not move. The new route's front chainage is where the old rear was: `front_new = other_end(front_old)`. The line is already drawn 750 m past both ends. Check that the depot lead north of Uttara North and the new points fit together. Points speed 25 km/h.

`class_name LineMap extends RefCounted` in track/line_map.gd (agent 1)
- `enum Leg { SOUTH, TAIL_SOUTH, CROSS_SOUTH, NORTH, TAIL_NORTH, CROSS_NORTH, DEPOT_OUT, DEPOT_IN }`
- `func _init(main: RouteData)`, `func route(leg: int) -> RouteData`
- `func next_leg(leg: int, to_depot := false) -> int`, `func changes_ends(leg: int, next: int) -> bool`, `func start_m(leg: int) -> float`, `func other_end(leg: int, next: int, front_m: float) -> float`
- `func station_id(leg: int, index: int) -> int`: the station's number on the whole line, 0 to 8, for names, signs, voice and crowd
- `func main_chainage(leg: int, m: float) -> float`: place beside the present main line, for city, weather, sound
- `func blocks(leg: int) -> Array[Dictionary]`: ordered `{id, from_m, to_m}`. Track shared by two legs (points, turnback, depot climb, overlapping ends) has the same id in both
- `func signals(leg: int) -> Array[Dictionary]`: `{id, at_m, block, station}`; `block` is the first block it protects. Keep today's southbound signal places

`Track` draws both directions: `func set_aspects(aspects: Dictionary)` (signal id to aspect), `func set_platform_doors(station: int, northbound: bool, fraction: float)`. Several platforms can be open at once. The present `update_from(sim)` keeps working for old tests until agent 3 has switched.

## Traffic

`class_name Interlocking extends RefCounted` in traffic/interlocking.gd (agent 2)
- `func _init(map: LineMap)`, `func update(trains: Array)`: a block is taken from the moment a train's front enters until its rear has left it
- `func aspect(signal_id: int) -> int`, `func authority_m(leg: int, m: float) -> float`: the chainage of the first signal ahead at red, INF when clear
- `func request(train: int, block_ids: Array) -> bool`: single-track sections and points are given to one train at a time, first come first served, all or nothing, so no deadlock

`class_name Traffic extends Node3D` in traffic/traffic.gd
- `func setup(map: LineMap, seed: int, trip: TripSetup)`, `func start(clock_h: float)`, `func set_active(on: bool)`, `func set_level(quality: int)`
- `func step(delta: float, player_leg: int, player_sim: TrainSim)`, `func aspects() -> Dictionary`, `func player_authority_m() -> float`, `func reason_for_red() -> String` ("Train ahead at Pallabi", "Train leaving the depot")
- `func open_platforms() -> Array[Dictionary]`: `{station, northbound, fraction}` for the platform doors
- `func minutes_to_next(station: int, northbound: bool) -> int` for the platform displays
- Computer trains: cheap 1D motion, stepped at a low rate far from the player, smooth when seen. Same speed limits, braking and dwell as the player, with small random differences. Service every 6 to 8 min, about 4 to 5 min at rush hour. Trains leave the depot at random when needed and some go home. Same seed, same day
- The day starts with trains already spread along the line, none closer than two blocks to the player. No train ever stands in a place the player needs for good. A train behind the player waits; a slow player is never rammed or failed for it
- Views: a pool of light train bodies in traffic/, made from the meshes in train/model/, shared materials, no saloon detail beyond near range, no shadow or saloon passengers on LOW. Build only the trains near the player. Report triangles and draw calls on LOW with one and two trains in view, measured against none. The weak target phone is a Kirin 710F (Mali-G51), which already runs slowly
- Sound: one or two pooled 3D players for passing trains

`TrainSim` gets `var authority_m := INF` (agent 2, once train/ is free). Easy mode: the help brakes for a red signal by itself, stops about 10 m before it, and GO works again at green. Realistic mode: the driver brakes; passing red gives the emergency brake and the existing trip-failed rule.
`TripEvents`: with traffic on, the random red signal is off. It stays for when traffic is off.

## Loop

`class_name Shift extends RefCounted` in game/shift.gd (agent 3): laps, current leg, what the driver must do next as one plain line, score per lap and best lap, saved with the career data in a backward-compatible way.

1. Agargaon southbound: doors open, everyone leaves ("This train ends here"), doors close, drive to the turnback at 25 km/h
2. Stop at the mark, press CHANGE ENDS. In easy mode this is one press with a short fade. In realistic mode: reverser off, key out, walk, key in, reverser forward, headlights change over
3. Wait for the points signal, drive to the northbound platform, passengers board, drive to Uttara North, and the same there
4. After any lap: carry on, end the shift, or take the train to the depot

Menu: free drive gets "One way" and "Loop". A single trip stays as easy to start as today. Career: the 14 levels stay as they are and keep their stars; add 3 or 4 loop levels at the end (one lap, rush hour lap with traffic, night rain realistic lap that ends in the depot). A trip may also start northbound from Agargaon. HUD line diagram, next station, signals, announcements, timetable, camera sides and cutscenes work in both directions. The HUD may show other trains as small marks on the line diagram. Traffic is on by default, with an on/off setting.

Do not restyle the approved UI. Do not break old saves. Old tests must pass; when a test has to change because behaviour was meant to change, say which and why.

## Reporting

At most 25 lines: what works, what was measured, what is a guess, what is unfinished, what another agent must know. Save often: a usage limit can stop everyone at any moment. Few picture rounds. Split slow test runs and run the parts side by side, at most two heavy processes per agent, because four agents share the machine.
