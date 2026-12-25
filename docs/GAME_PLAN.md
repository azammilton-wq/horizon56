# Metro Chalok (মেট্রো চালক): game design plan

Version 1 plan, 23 December 2026. Status: approved.

## 1. The game

Metro Chalok is a 3D train driving game for Android, set on Dhaka's MRT Line 6. The player drives a six-car train from Uttara North to Agargaon, stops at 9 stations and is scored on accuracy, timing and smooth driving.

It is a free passion project, made in Godot 4 and tested on the owner's Huawei phone. It works offline and shows no ads.

## 2. Decisions

| Area | Decision |
|---|---|
| Players | General players and train fans |
| Modes | Free drive and career. Daily challenge can come later |
| Difficulty | Easy by default, with a realistic mode |
| Trip length | About 10 minutes for the full run, using shortened distances |
| Scoring | Stars for stopping, punctuality and smooth braking |
| Cameras | Cab, outside and passenger seat |
| City | Real building outlines from OpenStreetMap |
| Roads | Empty in version 1, traffic later |
| Depot | Realistic mode starts in the Diabari depot |
| Passengers | Detailed people, reduced with distance |
| Language | English only. Station name boards show Bangla and English, like the real ones |
| Voice | Computer voice, in English |
| Weather | Clear, monsoon rain, winter fog, sunset and night |
| Music | Menu only |
| Screen | Landscape. Power lever on the left, doors and horn on the right |
| Frame rate | Player chooses 30 or 60 FPS. Starts at 30 on weak phones |
| APK size | 200 to 400 MB, aiming for close to 200 |
| Budget | Tk 0 |

## 3. The route

Real distances were measured along the track in OpenStreetMap. Game distances are shortened to fit a 10-minute trip.

| Section | Real | Game | Speed limit |
|---|---|---|---|
| Uttara North to Uttara Center | 1,088 m | 520 m | 80 km/h |
| Uttara Center to Uttara South | 1,543 m | 700 m | 80 km/h |
| Uttara South to Pallabi | 2,211 m | 1,200 m | 100 km/h |
| Pallabi to Mirpur 11 | 794 m | 450 m | 80 km/h |
| Mirpur 11 to Mirpur 10 | 1,227 m | 570 m | 80 km/h |
| Mirpur 10 to Kazipara | 1,081 m | 520 m | 80 km/h |
| Kazipara to Shewrapara | 985 m | 480 m | 80 km/h |
| Shewrapara to Agargaon | 1,467 m | 660 m | 80 km/h |
| Total | 10,396 m | 5,100 m | |

The speed limits are game design choices. The order and direction of curves follow the real line.

Uttara North, Mirpur 10 and Agargaon get their own station models. The other six share one design with their own name boards.

Places to include: Diabari open land, Mirpur 10 circle, Sher-e-Bangla cricket stadium and the Agargaon government offices. Their view from the train still needs checking.

Because the route is shortened, real buildings will be placed relative to the nearest station, and some between stations will be left out. About 6% of the buildings sampled have a mapped height, so the rest will be estimated.

## 4. The train

| Item | Value | Source |
|---|---|---|
| Cars | 6, each 19.8 x 2.95 x 4.1 m | Published |
| Top speed | 100 km/h | Published |
| Acceleration and braking | 3.5 km/h per second | One source |
| Emergency braking | About 4.5 km/h per second | Our estimate |
| Cab layout | Our own design | No published details found |

The train copies the real livery and logo, for private play. These files stay in one folder, so they can be replaced with our own design if the game is ever shared.

## 5. Driving

Easy mode has a go button, a brake button and doors. The game helps with braking and accepts a stop within 2 m.

Realistic mode has:

1. Start-up: key, reverser, battery, pantograph and brake test
2. Driving: P1 to P4, B1 to B4, emergency brake, horn, headlights, wipers and dead man's switch
3. Screens: speed limit, next station, distance to stop, power and brake level
4. Stations: doors, platform camera, announcements and departure signal
5. A stop within 0.5 m before the doors can open

In easy mode a mistake costs points. In realistic mode speeding triggers the emergency brake, and a serious mistake ends the trip.

Version 1 events are rush hour crowds, blocked doors, and rain with a slippery track. Signal faults and power cuts are the first addition after that, and Phase 4 includes them only if the rest is finished.

Crowds follow the real weekday timetable, with peaks at about 08:10 to 10:00 and 16:30 to 19:05 for trains leaving Uttara North.

## 6. Build phases

Each phase uses up to 4 Opus agents. Each agent owns its own folders. The main session combines the work, tests it and sends an APK. The next phase starts after the owner has played that APK and agreed.

### Phase 1: core

| Agent | Work |
|---|---|
| 1 | Track, curves, distances and signals |
| 2 | Train physics and stopping |
| 3 | Touch controls, cameras and basic screen display |
| 4 | Godot project, Android build and automatic tests |

Done when the train drives from Uttara North to Agargaon on a plain track on the Huawei.

### Phase 2: line

| Agent | Work |
|---|---|
| 1 | Stations and screen doors |
| 2 | Train model, livery and cab |
| 3 | City buildings and landmarks |
| 4 | Doors, timetable, scoring and results screen |

Done when all 9 stations can be played with scoring, at 30 FPS on the Huawei.

### Phase 3: life

| Agent | Work |
|---|---|
| 1 | Passengers and crowds |
| 2 | Train and city sounds, computer voice, menu music |
| 3 | Rain, fog, sunset and night |
| 4 | Menus, settings and free drive |

Done when crowds, sound and every weather type run at 30 FPS on the Huawei.

### Phase 4: realistic mode

Three agents, at the owner's request.

| Agent | Work |
|---|---|
| 1 | Depot and cutscenes |
| 2 | Full cab controls, screens, events and penalties |
| 3 | Career, unlocks, saving and joining |

Done when a player can take a train from the depot to Agargaon in realistic mode, and career progress is saved.

#### Cutscenes

Approved by the owner on 24 December 2026. All use the game's own scene, take the chosen weather and hour, and can be skipped with a tap. Settings has an on/off switch.

| # | Cutscene | When | Length | Built |
|---|---|---|---|---|
| 1 | Opening: sunrise over Diabari, the city, the train, the title | First start of the game | 20 to 25 s | Start of Phase 4 |
| 2 | Trip start: boarding, doors, green signal, into the cab | First trip of each session | 6 to 8 s | Start of Phase 4 |
| 3 | Arrival at Agargaon: the train rolls in, the crowd walks out | End of a full trip | 8 to 10 s | Start of Phase 4 |
| 4 | Best moments: replay of the best stop | On request after the trip sheet | 10 to 15 s | Start of Phase 4 |
| 5 | Depot wake-up: lights, pantograph, spark | Realistic mode | 12 to 15 s | With the depot |
| 6 | Career unlocks: a shot of the new item | On each unlock | 5 to 8 s | With the career |

### Phase 4B: other trains and the loop

Asked for by the owner on 25 December 2026. Status: built as 0.5.0 on 25 December 2026, waiting for the owner's phone test. Details in docs/PHASE4B_INTERFACES.md. Comes after 0.4.1 and before Phase 5, as 0.5.0, because the final speed work has to count the extra trains.

Other trains:

- Computer-driven trains run on both tracks, stop at the stations, open doors and carry on, each with its own small random delays.
- Some come out of the Diabari depot at random times, and some go back in.
- Signals turn red because a train is really in the section ahead. The player also waits at red when another train leaves the depot or uses the points. This replaces most of the random red signals of 0.4.0.
- Two trains never share a section, and no train may block the player for ever.

Loop:

- At Agargaon all passengers get off, the player drives past the station to a turnback track, changes to the cab at the other end, and comes back to the northbound platform.
- The player then drives Agargaon to Uttara North, turns back there the same way, and starts again. Going into the depot ends the loop.
- The score is kept per lap, and the loop can be ended at any station.

New work: points and turnback tracks at both ends, driving the line northbound (signals, stop marks, platform side, announcements, passengers, timetable), and changing ends in the cab.

Decided: a train every 6 to 8 minutes, closer at rush hour. The loop is in free drive and in the career.

### Phase 5: finish

| Agent | Work |
|---|---|
| 1 | Speed, memory and APK size |
| 2 | Full play testing and bug fixes |
| 3 | Look, icon and first-time tutorial |
| 4 | Text check, credits and final APK |

Done when the full trip runs three times in a row on the Huawei without a crash.

Phase 5 also makes a Windows version (zip, no installer) with full keyboard and mouse controls. The owner tests the final version on Windows.

### Phase 6: more lines

Added by the owner on 24 December 2026. One line at a time, starting with Line 5, after the speed work of Phase 5.

| Line | Route | Map source |
|---|---|---|
| 6 | Uttara North to Agargaon as built, then Agargaon to Motijheel | OpenStreetMap track |
| 5 North | Hemayetpur, Gabtoli, Mirpur 10, Banani, Gulshan 2, Bhatara (14 stations) | OpenStreetMap track under construction, relation 22366340 |
| 1 | Airport, Badda, Rampura, Kamalapur, and the Purbachal branch | Published station lists, drawn along real roads |
| 2 | Gabtoli, Mohammadpur, Old Dhaka, Kamalapur, Demra, Tarabo | Latest government proposal, details ours |
| 4 | Kamalapur to Madanpur, about 16 km | Latest government proposal, details ours |
| 3 | Gazipur, Tongi, Uttara, Airport | Our own line along real roads |
| 7 | Basila, Lalbagh, Sadarghat, Postagola | Our own line along real roads |

New work: tunnels and underground stations, a colour for each line, interchanges, a line choice. Distances are shortened as on Line 6. The owner sees each station list before it is built, because published names differ between sources.

## 7. Risks

| Risk | What we do |
|---|---|
| The Huawei may be too slow for detailed people and real buildings | Measure speed in every phase, simplify distant objects and add a low graphics setting |
| Godot has not been tested on this phone yet | Phase 1 is the test. If it fails, we stop and rethink before building more |
| The computer voice may say Bangla station names badly | Choose from 2 or 3 samples. Family recordings are the backup |
| Free models may not match Dhaka | Build the train and stations ourselves and check the licence of everything else |
| Updates fail to install over the old version | Use one signing key for every build and keep it out of the repository |

## 8. Credits and licences

The game must show a credit to OpenStreetMap contributors. Every free sound, model and voice will be listed with its licence in the credits screen.

## 9. Needed from the owner

1. Huawei model name and RAM (received: STK-L21, Kirin 710F, 6 GB, 2340 x 1080)
2. The repository set to private
3. Photos of the train, cab, stations and view, where photography is allowed
4. About 15 minutes of play testing after each phase

## 10. After version 1

Road traffic, signal faults if not already done, daily challenge, the Agargaon to Motijheel section with the Farmgate curve, and Kamalapur once it opens.
