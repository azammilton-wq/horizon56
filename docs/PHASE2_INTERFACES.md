# Phase 2 interfaces and direction

Read docs/GAME_PLAN.md and docs/PHASE1_INTERFACES.md first. Everything in Phase 1 still holds unless changed here. Phase 1 runs on the owner's Huawei phone (exact model and frame rate unknown).

## Whole-scene budget

At most 150 draw calls and 150,000 triangles in any view, 30 FPS on an old Mali GPU, no real-time shadows, textures at most 1024 px with mipmaps. Shares: stations and track 40 calls and 45k triangles, train 30 and 35k, city 60 and 60k, the rest for sky and UI. Bake shade into vertex colours. APK stays under 100 MB in this phase. Loading should stay under about 5 seconds on a slow phone.

## Ownership

| Agent | Folders |
|---|---|
| 1 stations | track/, data/route.json, tools/route/ |
| 2 train | train/, cameras/ |
| 3 city | city/, data/city*, tools/city/ |
| 4 game and UI | ui/, main/, game/, tests/, tools/build*, project.godot, export_presets.cfg |

## New interfaces

- `Track.build(route: RouteData, with_ground: bool = true)`. When City is present main passes false, and City supplies the ground and roads.
- `Track.update_from(sim: TrainSim)`: moves the screen doors of the current station by `sim.door_fraction`, and sets signals (departure signal red until the train doors are closed, then green; red behind the train).
- `class_name City extends Node3D` in city/city.gd: `func build(route: RouteData)`, and `func update_from(m: float)` for any streaming or hiding by chainage.
- `TrainSim` easy mode: the help slows the train to a creep of about 8 to 10 km/h near the marker, and the PLAYER makes the final stop with the brake. If the player does nothing, the train stops by itself 1.0 to 1.8 m past the marker, still inside the 2 m limit. So a good player scores better than a passive one. Add `var peak_jerk_since_departure: float` and `var harshest_brake: float` for comfort scoring, reset at departure.
- `class_name TripScore extends RefCounted` in game/trip_score.gd (agent 4): timetable for each section, stop accuracy, punctuality and smoothness, 0 to 5 stars per stop and for the trip.
- Station envelope: keep the platform edges, roof underside and roof edge positions of Phase 1, because cameras/ depends on them. Special stations differ in what is above and outside that envelope.

## UI direction (agent 4)

The owner called the Phase 1 UI generic and "AI slop". Dark translucent rounded cards with an icon above a label are banned, and so are glass effects, gradients for decoration, glowing outlines, pill shapes and evenly sized button tiles.

The interface should look like things that exist in the Dhaka metro and in a train cab:
- Driving: one solid driver's desk along the bottom edge, in matt grey-green enamelled metal with engraved labels. On it a round analogue speedometer with a needle, a coloured limit bug on the rim and a small numeric readout; a physical master controller on the left (metal handle in a slotted gate, notches engraved); on the right real push buttons: a pair of door buttons with a lamp that lights when doors may open, a horn button, and a red mushroom emergency button. Easy mode uses the same desk with two large pedals or push buttons for GO and BRAKE. Different controls have different shapes and sizes according to importance. They visibly press down.
- Top: a thin, flat in-car line diagram on white, green line, 9 station ticks with English names, a marker for the train, passed stations filled. Next station and distance belong to it. No boxes around each number.
- Stopping: a platform-edge style ruler with the stop mark, shown only in the last 20 m.
- Start: the real 3D scene at Uttara North, uncovered, with the title on a hanging station board (Bangla মেট্রো চালক above, English Metro Chalok below) and the choices as a printed departure list.
- Finish: a paper driver's trip sheet with ruled rows for each stop, scheduled and actual time, stop error, stars, and a stamp for the overall result. Pause is a small sheet of the same kind.
- Type: a signage-style SIL OFL Latin font with real character that suits transport signs, paired with the Hind Siliguri already in track/fonts for Bangla. Tabular figures for changing numbers.
- Colour: enamel grey-green, white, metro green #006747, signal yellow and signal red, used the way railways use them.
- Copy: short and plain, as a railway would write it. The 3D view must keep at least 65% of the screen height clear while driving.

## Shared rules

The rules at the end of docs/PHASE1_INTERFACES.md still apply: own folders only, no git changes, never run godot in the repo. Downloads allowed: OpenStreetMap data, OFL fonts, reference pictures for your own eyes only. Record every third-party item in a CREDITS.txt in your folder. Do not copy photographs or other people's models into the repo.

## Change of direction: desktop quality first (this overrides the budgets above)

The owner decided: build at desktop grade now, optimise later. The main target is the Forward+ renderer (GraphicsQuality.Level.ULTRA). The Compatibility renderer stays as the fallback for LOW to HIGH and must still run and look correct, but it no longer limits what we make.

- The 150 draw call and 150k triangle limits are gone. Working limits for ULTRA: about 1.5 million triangles and 1,500 draw calls in view, textures up to 2048 px, APK under 400 MB. Still merge meshes, use MultiMesh, and set LOD or visibility ranges, so later optimisation is possible.
- Real PBR materials: albedo, normal, roughness, metallic, height and AO maps, generated by our own code, tiled in world scale, with separate materials per surface type. Bevel edges that the camera sees close up. Vertex colours may add dirt and variation on top.
- Tag heavy extras with the group "ultra_only", so main can hide them on other levels. Static geometry uses GI_MODE_STATIC, moving parts GI_MODE_DYNAMIC. SDFGI only takes bounce light from static geometry.
- Shader globals, declared in project.godot by agent 4: `rain_intensity`, `puddle_level`, `train_wind` (floats 0 to 1), `train_position` (vec3). Outdoor surfaces darken with rain_intensity, and flat ones form puddles (roughness 0.02 with ripples) with puddle_level. Both default to 0; the weather itself comes in Phase 3.
- fx/ belongs to the main session: GraphicsQuality (levels, environment, saving), CabMotion (suspension), lens.gdshader, dust_fog.gdshader.

| Agent | Extra work |
|---|---|
| 1 | Parallax height maps on ballast, tactile tiles and weathered concrete. Polished granite platform and concourse floors for SSR, plus a box-projected ReflectionProbe per station. Roof louvres and translucent panels that let sunbeams in, with a FogVolume using fx/dust_fog.gdshader. Station spotlights with projector textures. Overhead cables, tapes and banners that sway from train_wind (vertex shader, not SoftBody3D). Ripple and puddle shader |
| 2 | Brushed steel, glass, rubber and seat fabric with detail normal maps. Headlights as SpotLight3D with our own projector texture. Emissive LED displays and tail lights. Pantograph with sprung contact on the wire, and small spark particles. CabMotion joined to the cab camera, and spring-damped car bodies on their bogies |
| 3 | Dhaka facades with real depth: recessed windows, balconies, grilles, air conditioners, signs and wires near the track. PBR walls and roads with puddles. Foliage with translucency and wind |
| 4 | A Graphics choice (Low, Medium, High, Ultra) in pause and start, in the new visual language, using fx/graphics_quality.gd. Ultra shows a short restart notice. project_settings_override set to user://graphics.cfg. The lens shader under the HUD. Shader globals. The budget test uses the new limits for ULTRA |
