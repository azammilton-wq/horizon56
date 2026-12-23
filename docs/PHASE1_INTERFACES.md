# Phase 1 interfaces

Godot 4.8, typed GDScript, GL Compatibility renderer, landscape. Target: an old Huawei phone with a Mali GPU at 30 FPS or better. Read docs/GAME_PLAN.md first.

Units are metres, seconds and m/s inside the code. Only the display uses km/h. "Chainage" (m) is the distance along the track. Chainage 0 is the start of the track. The train's position is the chainage of its FRONT. Transforms use -Z as forward and +Y as up, with the origin at rail top on the track centreline.

## track/ and data/ (agent 1)

`class_name RouteData extends RefCounted` in track/route_data.gd
- `static func load_default() -> RouteData` (reads data/route.json)
- `var total_length: float`
- `var stations: Array[Dictionary]`, in order, keys: `id: int, name_en: String, name_bn: String, stop_m: float, platform_start_m: float, platform_end_m: float`. `stop_m` is where the train front must stop.
- `func speed_limit_at(m: float) -> float` in m/s
- `func next_limit_change(m: float) -> Dictionary` with `at_m`, `limit` (empty when none)
- `func transform_at(m: float) -> Transform3D`, valid for any m (clamped or extended at the ends)
- `func next_station_index(m: float) -> int`: first station with stop_m >= m - 5.0, or -1

First station stop_m = 200.0. Later stop_m values add the Game distances in the plan (520, 700, 1200, 450, 570, 520, 480, 660). Track continues 200 m past the last stop.

`class_name Track extends Node3D` in track/track.gd with `func build(route: RouteData) -> void`: viaduct, rails, piers, plain platforms, name boards, signals, ground.

## train/ (agent 2)

`class_name TrainSim extends RefCounted` in train/train_sim.gd. Pure logic, no nodes.
- `enum Mode { EASY, REALISTIC }`, `enum Doors { CLOSED, OPENING, OPEN, CLOSING }`
- `func _init(route: RouteData, mode: Mode)`
- `func step(delta: float) -> void`
- state: `position_m, speed, accel: float`, `notch: int` (-5 emergency, -4..-1 brake, 0 coast, 1..4 power), `doors: Doors`, `next_station: int`, `trip_finished: bool`, `emergency_reason: String`
- input: `func set_notch(n: int)`, `func set_go(pressed: bool)`, `func set_brake(pressed: bool)` (easy mode), `func press_doors()`, `func emergency_brake()`
- `func distance_to_stop() -> float` (negative after overshoot), `func can_open_doors() -> bool`
- signals: `doors_changed(state: int)`, `station_stopped(index: int, error_m: float)`, `station_missed(index: int)`, `overspeed(active: bool)`, `emergency(reason: String)`, `trip_completed()`

`class_name TrainView extends Node3D` in train/train_view.gd: `func setup(route: RouteData)`, `func update_from(sim: TrainSim)`. Placeholder six-car train following the curve, plus a simple cab interior. `func cab_transform() -> Transform3D` and `func passenger_transform() -> Transform3D` are global eye positions.

## ui/ and cameras/ (agent 3)

`class_name Hud extends CanvasLayer` in ui/hud.gd
- signals: `go_changed(pressed: bool)`, `brake_changed(pressed: bool)`, `notch_selected(n: int)`, `doors_pressed()`, `horn_changed(pressed: bool)`, `emergency_pressed()`, `camera_pressed()`, `pause_pressed()`, `restart_pressed()`, `mode_selected(mode: int)`
- `func set_mode(mode: int)`, `func update_from(sim: TrainSim, route: RouteData)`, `func show_message(text: String, seconds: float = 2.5)`, `func show_start()`, `func show_paused(on: bool)`, `func show_finished(stops: Array)`

`class_name CameraRig extends Node3D` in cameras/camera_rig.gd
- `func setup(view: TrainView)`, `func next_camera()`, `func update_from(sim: TrainSim, route: RouteData, delta: float)`, `var current: int` (0 cab, 1 outside, 2 passenger)

Drag looks around. The power lever is on the left; doors and horn on the right.

## main/, tests/, tools/build, export_presets.cfg (agent 4)

main/main.tscn and main/main.gd join the parts: start screen, trip, pause, finish, restart. tools/build_apk.sh makes a signed APK. tests/run_tests.sh runs all headless tests.

## Rules for every agent

- Edit only your own folders. If an interface must change, keep the old one working and report it.
- Do not run git commit, push, or any git command that changes state.
- Godot writes a .godot cache, so never run it inside the repo. Copy the repo to your own folder (`rsync -a --delete --exclude .git`) and run there.
- Put your tests in your own folder as `test_*.gd` scripts extending SceneTree that print PASS or FAIL lines and quit with exit code 0 or 1.
- Another agent's part may not exist yet. Use a small stub in your private copy, and swap to the real one when it appears.
- English text only, except Bangla names on station boards. No downloaded assets, copied code or model names in files.
