# Rally of Lebanon development plan

**First goal** — Make the same stretch of road enjoyable to drive repeatedly in three cars. Keep Zane as the reference stage. Pause scenery expansion until the player likes the steering, braking and grip transitions on their controller.

**Long-term simulation goal** — Match the breadth and depth of the driving systems in the reference games. Treat every simplified model as an intermediate step. Track what each model omits and what evidence would show that it behaves correctly. Keep the controller usable without hiding the limits of the car. An individual road-test result cannot establish parity with another simulator.

## 1. Get the car right

| Order | What we build | What lets us move on |
| --- | --- | --- |
| 1A · v0.7 handling trial | One chassis simulation, independent wheel speeds, suspension loads, shared grip for cornering and braking, axle torque, progressive pedals and three car setups | All three finish SS1 under scripted control. Braking, coast, cornering, power delivery and controller checks pass. The player found v0.7 better and asked for more natural slides and launches. |
| 1B · Tune the driver's inputs | Run the Evo through the same fast bend and tight village turn. Tune steering range, response time, return to center, throttle pickup and brake release one at a time. Compare the player's digital triggers with analog input. | The player can place the car on a line, make a small correction and release the brakes into a bend without fighting the controls. |
| 1C · Tune grip and recovery | Check weight transfer while braking into a bend, lift-off rotation, off-camber crests, split tarmac/dirt, suspension bottoming, handbrake release and countersteering. Compare forces and wheel speeds with reference measurements when available. | Predictable breakaway, a useful recovery window and no abrupt grip spikes over a crest. Validate in both directions, with traction control on and off. |
| 1D · Give each car a clear character | Refine torque curves, shift and clutch behaviour, wheel inertia, coast and power differential behaviour, and brake bias. Evaluate adjustable ABS separately. Recheck on a common chassis with only axle drive changed to isolate causes. | The player can tell which axle is driven through corner exit and can enjoy all three. Choose final real-world references and obtain dimensions and performance data before naming production cars. |

**Keep graphics on hold through 1D.** Fix a collision, sightline, frame pacing or camera problem earlier if it prevents judging the car. A new map or body model can otherwise mask what actually changed.

### The three test cars

| Prototype | Design target | What to try on the same bend |
| --- | --- | --- |
| Evo VIII · AWD | 1,380 kg turbo, 48% front and 52% rear torque | Reference car. Brake straight, ease off into the bend and feed in power toward the exit. |
| Hatch 1.6 · FWD | 1,070 kg, naturally aspirated, front-heavy | Accelerate while still turning. The front tires share steering and drive. Lifting should help the car tighten its line. |
| Coupe 2.4 · RWD | 1,210 kg, naturally aspirated, near even axle loads | Squeeze the throttle and feel the rear rotate. Try traction control off after the first run. |

The test fleet shares the existing Evo visual, wheelbase, collision shell and audio system. The power curves and masses are tuning assumptions. AWD is the third layout. A selectable locked off-road transfer case is outside this tarmac trial.

### Evidence from the first pass

These are measurements from the game on a flat test surface, not real-world vehicle validation. Each test uses 120 physics ticks per second. Steering commands enter after stick shaping. Numbers are rounded.

| Evo check | v0.6 | v0.7 with traction control |
| --- | ---: | ---: |
| Speed after lifting for 1 s from 80 km/h | 67.8 km/h | 77.8 km/h |
| Heading change after 1 s of quarter steering from 60 km/h | 30.3° | 17.1° |
| Lateral acceleration magnitude at that point | 0.94 g | 0.60 g |
| Braking distance from 80 to 1 km/h | 19.9 m | 27.1 m |

The earlier code used chassis speed for wheel rotation and allowed 18% extra combined grip. It also applied forces partway toward the body origin. The new tires share a force limit, react to engine and brake torque and apply forces at the contact patch. A simplified ABS function remains on service brakes. The rear handbrake bypasses it. Traction control reduces torque when the driven wheels spin. It defaults on. The v0.7 SDL profile reported digital trigger states. The v0.8 hardware check found genuine pressure data on the same controller.

The full-stage test drives conservatively with a peak around 53 km/h. It checks continuity and basic controllability. It cannot assess steering feel, driving at rally pace or fidelity to a real car. Next feedback should name the car and whether a problem starts on braking, turn-in, mid-corner, acceleration or recovery. A short ordinary description is enough.

### v0.8 handling lab

The player requested a repeatable test circuit. Cedar Field isolates cornering and launches from Zane's elevation changes. Try a brake launch, circles in both directions and a corner exit on the same line in all three cars. Compare with and without traction control. Keep Zane as the bumpy-road regression. Check the on-screen pedal percentages before tuning around the controller. Keep 1B and 1C open for driver feedback on the transition between grip and sliding.

### v0.9 comparison protocol

Use the same car, assists, surface, air/road preset, tire starting state and input script. Log the error for each maneuver separately. The first real-world reference is [MotorTrend's 2003 Evolution long-term test](https://www.motortrend.com/reviews/2003-mitsubishi-lancer-evolution-3). Reproduce the simulated column with `tests/measure_evo.gd` at 120 Hz on flat dry tarmac with TC on, 22°C air and 30°C road.

| Check | Production Evo reference | AWD prototype | Interpretation |
| --- | ---: | ---: | --- |
| 0–60 mph | 4.6 s | 4.50 s | Game starts timing at brake release after a one-second rev hold. Launch and rollout procedures may differ. |
| Braking 60–0 mph | 106 ft (32.31 m) | 37.58 m | Game crosses 60 mph under full braking and ends below 0.05 m/s. Inspect load transfer, ABS and brake bias before tuning grip. |
| Lateral acceleration | 0.96 g skidpad | 0.822 g in each direction | Game uses the best three-second average during a 60 m radius speed sweep within ±2 m. A directional comparison only. The controller and trajectory affect this number. |

These numbers compare a road test with a rally prototype of different mass, gearing, tires and surface. Avoid fitting one grip multiplier to three results. Next, record yaw rate, front/rear slip, steering input and recovery after a lift on a matched bend. Compare bump runs at equal speeds by wheel contact loss, peak compression, acceleration and settling time. Find matched physical data before treating those trends as validated.

The thermal model estimates separate tread and core temperatures per tire from slip work, rolling losses, air and road exchange. Temperature scales tire force capacity. The dry working window and thermal constants are tuning assumptions. Pressure, tread wear, track evolution and weather changes are outside this test. The racing line uses a smoothed corridor, curvature limits and a backward braking pass. Advisory limits assume dry roads and simplify slope, combined braking and turning, and driver reaction. Recheck at rally speed with the player.

Research references include [FTire thermal modeling](https://www.cosin.eu/wp-content/uploads/ftire_model.pdf), [LibreRally tire simulation](https://github.com/LibreRally/LibreRally/blob/main/LibreRally/Vehicle/Physics/TyreModel.cs) and [TUM trajectory planning helpers](https://github.com/TUMFTM/trajectory_planning_helpers). The game uses its existing Godot tire solver and road geometry with original GDScript for these additions.

### v0.10 handling results

The v0.9 straight-stop trace showed both axles already using almost all available tire force. Increasing brake torque alone had little headroom. Dry tires now have separate peak longitudinal and lateral coefficients (1.17 and 1.10 at reference load and working temperature), shared through one force ellipse. Loose surfaces retain their previous coefficients. Full boost torque on the Evo was trimmed to keep acceleration close to the reference after improving traction. Slide loss builds and recovers over time. These parameters are estimates. The test targets above guided tuning, so this comparison is calibration evidence.

| Identical scripted test | v0.9 | v0.10 |
| --- | ---: | ---: |
| Evo brake launch, 0–60 mph | 4.50 s | 4.57 s |
| Evo 60–0 mph, brakes already applied | 37.58 m | 33.38 m |
| 60 m circle, original 13.8 m steering lookahead | 0.822 g | 0.885 g |
| Same sweep, 8.7 m steering lookahead | 0.899 g | 0.962 g |
| Bumps, 30 km/h target, peak vertical acceleration | 0.545 g | 0.471 g |
| Bumps, 60 km/h target, peak vertical acceleration | 0.780 g | 0.580 g |
| Near-unloaded wheel samples at 30 / 60 km/h targets | 204 / 486 | 106 / 269 |
| Settling time at 30 / 60 km/h targets | 0.375 / 0.358 s | 0.400 / 0.325 s |

The shorter lookahead reduces path drift before the driver crosses the ±2 m boundary. Both directions agree in v0.10. The longer lookahead keeps the original comparison intact. The new teal ring at Cedar Field uses the same three-second signed lateral acceleration average. The UI shows its magnitude.

The damper has a softer rate above 0.22 m/s shaft speed and a progressive stop in the last 20% of travel. Actual entry speeds were 29.2 and 57.6–57.7 km/h. Each wheel below 100 N counts once per physics tick. Settling starts at z = −49 m and ends at the start of 24 quiet ticks with all four wheel loads at least 100 N and stroke changes at most 0.1 mm per tick. The slower run takes three extra ticks to settle.

The controller now releases more of the steering rack on a deliberate countersteer input. In the TC-off coupe a scripted lift and decisive correction after a 14.2° rear slip angle settled in 1.08 s in each direction. A weak correction still allowed a spin. Next compare human feedback on entry braking, mid-corner grip and unwinding the steering after a slide. Continue to distinguish controllability from physical accuracy. See the [Project Chrono overview of tire models](https://api.projectchrono.org/development/wheeled_tire.html) for background on handling models and terrain contact. No new plugin or external code is needed.

### v0.11 — Steering return and ride quality

When the driver eased off deep countersteer, the available steering range shrank immediately. The wheels were still turned far beyond that range and returned too slowly. The return rate now accounts for the angle already applied. All three cars keep their existing steering limits, tire forces, drivetrain and traction control. The driver still has to unwind the steering.

The AWD test in `tests/verify_recovery.gd` starts a slide with a short handbrake pull. At about 102 km/h the driver releases the handbrake, applies throttle and countersteers. Once yaw rate falls below 60% of its value at release, the driver holds the correction for the stated delay before unwinding in proportion to yaw rate. Angles below are peak body sideslip, measured between the car's heading and direction of travel.

| Input, throttle, delay | Initial slide in both builds | Opposite swing v0.10 | Opposite swing v0.11 |
| --- | ---: | ---: | ---: |
| Simulated stick and R2, 65%, 150 ms | 17.9° | 4.1° | 2.1° |
| Simulated stick and R2, 100%, 150 ms | 17.4° | 5.1° | 2.8° |
| Simulated stick and R2, 65%, 300 ms | 17.9° | 13.0° | 11.3° |
| External driver, 65%, 150 ms | 20.3° | 13.9° | 3.1° |

The external driver uses the slower steering and pedal rates. These comparisons measure the effect of input timing in the game. Real vehicle telemetry and player feedback are still needed to judge accuracy.

On Zane, the road bake filters short grade and heading changes over roughly 5 m. The asphalt, collision and paint share the same surface. The conservative AWD stage drive peaked at 53.1 km/h with 0.491 g peak absolute vertical acceleration, down from 0.679 g at 53.2 km/h. The dedicated bump lane remains unchanged.

The vehicle and cameras use [Godot physics interpolation](https://docs.godotengine.org/en/stable/tutorials/physics/interpolation/using_physics_interpolation.html) between 120 Hz physics ticks. The camera test isolates frame timing at a constant 90 km/h and checks all four views and resets at 47, 55, 60 and 144 fps. Check the feel on the player's laptop before tuning suspension further.

### Cedar Field Turn 1 baseline before v0.12

The previous lap check targets 46.8 km/h through this bend. Use `tests/measure_turn_one.gd` at 120 fps to reproduce the player's high-speed understeer report. Start on the grid with the mild preset, fresh tires and traction control on. The driver follows the displayed path with steering, throttle and brake through simulated stick and analog trigger inputs. The test uses no position or velocity corrections.

| Evo run | Turn-in | First apex | Largest distance from guide | Front / rear slip |
| --- | ---: | ---: | ---: | ---: |
| Target 90 km/h | 89.4 | 88.8 | 1.17 m | 5.5° / 4.3° |
| Target 95 km/h | 94.4 | 93.6 | 1.83 m | 7.1° / 4.8° |
| Target 100 km/h | 99.3 | 98.3 | 3.20 m | 9.7° / 5.2° |
| Target 110 km/h | 109.1 | 107.8 | 11.41 m | 13.6° / 5.5° |
| Target 120 km/h | 118.9 | 117.4 | 12.64 m, off tarmac | 14.1° / 5.9° |
| Target 95, full R2 at turn-in | 94.4 | 113.8 | 12.66 m, off tarmac | 13.6° / 5.6° |
| Follow HUD speed | 113.5 | 93.3 | 2.48 m | 8.1° / 6.5° |

Speeds are km/h at path samples 147 and 175. Each run ends at sample 297 or the first wheel off tarmac. These are axle averages of absolute slip angles at the instant front slip peaks. Path error includes the driver's choices and can exceed the distance to the centerline because the guide cuts inside the turn.

The guide tightens to about 80 m radius near the first apex. Holding that radius requires about 0.89 g at 95 km/h and 1.19 g at 110 km/h. The front tires reach 98.5% of modeled lateral capacity in the 100 km/h run. At 110 km/h the steering reaches 9.6° and increasing front slip produces less lateral force relative to capacity. This is consistent with saturation. Increasing steering lock or adding grip globally would need independent evidence.

With the Evo accelerating from the grid, braking at the 100 m board from about 160 km/h to a target of 90 km/h kept the driver within 1.1 m. In the delayed cue run, the driver lifts on amber, waits 0.4 s after the first red brake cue, then tracks the speed target continuously. This tests the guide under specific inputs. It does not establish the player's speed, inputs, tire state or controller feel.

The FWD hatch and RWD coupe also ran wide at a 110 km/h target. Maximum deviations were 11.06 and 10.36 m, compared with 1.73 and 1.60 m at 95 km/h. All three cars completed the delayed cue run within 2.7 m of the guide. Recheck turn-in response, power application and differences between axles under matched inputs during v0.12. Record steering, speed, slip and pedal traces from actual runs if the player still experiences heavy push at 90–95 km/h.

### How far are we from the references?

Use public game documentation to decide what to simulate. Use instrumented road tests to judge how the car behaves. A listed feature tells us very little about accuracy. The commercial games' internal equations and tuning data are unknown here.

| Reference | What we can check publicly | Rally of Lebanon v0.11 | Useful next comparison |
| --- | --- | --- | --- |
| [Gran Turismo 7 physics update](https://www.gran-turismo.com/us/news/00_5537934) | Suspension, cornering weight transfer, tire heating and wear | Wheel loads, springs, dampers, anti-roll bars, tire surface and core temperatures. No wear or inflation pressure model. | Compare warm-up, sustained slip and cooling with the same inputs. |
| [GT7 setup manual](https://www.gran-turismo.com/sg/gt7/manual/carsettings/02) | Alignment, differential settings under power and braking, adjustable AWD split on suitable cars | Fixed alignment, one ground ray per wheel, coupling based on wheel speed differences, fixed nominal AWD split. | Measure steering reversal and yaw on power and lift before tuning differentials. |
| [DiRT Rally 2.0 developer interview](https://www.redbull.com/int-en/dirt-rally2-interview-codemasters) | Weather affects surfaces. Running order changes grip as the road evolves. | Tarmac, shoulder and dirt grip, air and road temperatures, fixed road surfaces. | Check braking with two wheels on dirt before adding changing conditions. |
| [LibreRally tire source](https://github.com/LibreRally/LibreRally/blob/main/LibreRally/Vehicle/Physics/TyreModel.cs) | Open implementation of contact patch deflection and high-slip behavior | Per-wheel speed and combined slip, delayed lateral response and grip recovery. | Compare force buildup and release under identical input changes. |

#### Evo scorecard

Run `tests/measure_evo.gd` at 120 fps. The [MotorTrend Evo VIII test](https://www.motortrend.com/reviews/2003-mitsubishi-lancer-evolution-3) used a production car without traction control. Our prototype differs in mass, tires and drivetrain. Keep launch procedure, assists and driver settings visible with each result.

| Measurement | MotorTrend | v0.11 | Difference |
| --- | ---: | ---: | ---: |
| 0–60 mph | 4.6 s | 4.57 s, TC on | 0.03 s quicker |
| 60–0 mph | 32.31 m | 33.38 m | 1.07 m longer |
| Skidpad | 0.96 g | 0.885–0.962 g | Depends on driver lookahead |
| Quarter mile | 13.1 s at 105.1 mph | 13.238 s at 103.09 mph, TC off | 0.138 s slower, 2.01 mph lower |
| 600 ft slalom | 71.4 mph | Added in v0.12 | See below |

The first three figures guided tuning. The quarter mile is a separate check added after v0.11 shipped. Time starts at brake release after a one-second throttle hold. Speed is instantaneous at 402.336 m. Rollout and speed measurement methods may differ. With TC on the same test gives 13.290 s at 103.07 mph.

### v0.12 — Slalom, lane changes and differential response

The [600 ft slalom with 100 ft cone spacing](https://www.motortrend.com/reviews/track-testing-event-part2) uses seven cones. The second drill is an original double lane change with a 3.5 m offset and 3.6 m gate spacing across each lane. Both check the swept 1.80 × 4.26 m chassis rectangle against 0.15 m cone bases. The timer interpolates center crossings. A 20 m exit zone requires the car to finish within 3 m of center and 15° of straight. Cone contact invalidates a score without applying a collision impulse.

Run `tests/measure_maneuvers.gd` at 120 fps. The driver follows a fixed preview path with ordinary controls. All three cars completed both mirrored drills with TC on at a 60 km/h target. With TC off the Evo averaged 78.6 km/h (48.8 mph) on the slalom and 78.9 km/h on the lane change at an 80 km/h target. It clipped cones at 85 and 115. The published Evo speed is 71.4 mph. The driver, exit criteria and timing may differ. Improve preview and measure human runs before judging the size of the physical gap. Inspect `.godot/trial_trace.csv` for steering, yaw rate, body sideslip and wheel loads. The slalom peaked at 79% load on one side on the clean 80 km/h target run.

#### How much can steering change the slalom result?

Run `godot4 --headless --path . --audio-driver Dummy --fixed-fps 120 --script res://tests/measure_maneuvers.gd -- --slalom-ab`. Compare `.godot/slalom_baseline.csv` and `.godot/slalom_early.csv`. Both profiles use the same Evo, TC off, pedal logic, surface and scoring. The experimental driver uses 0.49 s preview instead of 0.52 s, samples the lateral target 5 m earlier and scales its amplitude by 0.8. Each cell shows the clean average in km/h or a failure, identical from either starting side.

| Target km/h | 80 | 85 | 90 | 92 | 94 | 115 |
| --- | --- | --- | --- | --- | --- | --- |
| Baseline | 78.6 | Contact | Contact | Contact | Contact | Contact |
| Earlier steering | Contact | Contact | 88.6 | 90.5 | Contact | Contact |

At the same 91.4 km/h entry, the first steering reversal after cone one moved from about 15.4 m to 10.1 m past it. The baseline clipped cone three. Earlier steering cleared all seven and peaked at 0.99 g. This profile was tuned on this course and clips cone one at lower speeds. Neither profile measures the car's absolute limit.

Our timer spans seven cone centers. [MotorTrend describes six cones in another 600 ft test](https://www.motortrend.com/reviews/2000-porsche-carrera-4). The Evo article does not confirm identical timing gates, cone count or exit rules. Check these and compare speed-dependent steering and human traces before using the 114.9 km/h figure to tune grip.

The driven axles use a speed-sensitive clutch model with a preload and separate capacity limits on power and overrun, informed by [KAAZ's differential explanation](https://kaazusa.com/tech-library/the-kaaz-advantage-kaazs-clutch-type-lsd/). The parameters are prototype estimates. Plate friction, wear and heat remain uncalibrated. Center coupling fades as braking increases and releases on handbrake use. No tire grip boost or automatic steering was added. On the Evo the 95 km/h Turn 1 target produced 1.82 m maximum guide error and the 110 target produced 11.44 m. Next compare human throttle and steering timing against the scripted driver.

## 2. Make the feedback match the car

After handling sign-off, tie tire sound, road rumble and controller vibration to measured slip and surface changes. Tune camera damping, horizon behaviour and speed cues while preserving independent right-stick orbit. Test if the driver can hear or feel an approaching slide before the car spins. Keep feedback independent of the force calculations.

## 3. Finish the three cars and one stage

Source reusable, licensed meshes before building assets. Match the wheels, wheelbase, collision bounds, seating position and suspension travel to each car. Compare sound and instruments with the chosen engines. Review SS1 pace notes and corners at speed. Test resets, flying finish, individual records, ghosts, free roam and repeated restarts on the player's laptop. Measure frame times during driving.

## 4. Resume graphics, then grow the game

Use a short Zane section with a village junction, retaining walls and a wooded bend as the visual reference. Start with materials, tree silhouettes, lighting and mountain depth. Compare the same camera positions in motion at 720p on the Iris Xe. Target at least 30 FPS during a representative drive and check for stutters. Keep whichever changes improve the view without hurting steering response. Preserve Lebanese character where precise data is sparse. Expand to another stage only after this section and the full SS1 loop hold up. Later candidates include surface/weather variants, multi-stage events and cumulative times.

### v0.13 frame pacing investigation

Run `godot4 --path . --resolution 1280x720 --max-fps 120 --disable-vsync --audio-driver Dummy --script res://tests/trace_frames.gd` after editor import. Append `-- cedar` to start at Cedar Field. Use a real renderer. For the background Windows measurements the window was positioned at `--position -1600,0`. Keep the same window placement, frame cap and power state for comparisons. This diagnostic bypasses the player's score history and writes `.godot/frame_times.csv` after the drive. It uses the same benchmark driver, 120 Hz physics, four-second warm-up and 50 ms hitch threshold.

Each row spans two process-frame signals. The four intervals are update until [frame_pre_draw](https://docs.godotengine.org/en/stable/classes/class_renderingserver.html#class-renderingserver-signal-frame-pre-draw), draw until frame_post_draw, gap until the first physics tick, and physics through the next frame signal. Without ticks the last interval is zero. Draw includes waits. The physics interval includes engine work. Viewport CPU and GPU readouts may lag and overlap. Distances are cumulative metres, time columns have explicit units. Leg 0 is Zan, 1 is Cedar.

On the Iris Xe at High, the two release tests had 41 and 89 Cedar hitches at different locations. A new trace recorded 62 Zan hitches, all dominated by drawing, and zero Cedar hitches. Cedar alone averaged 66.8 FPS with a 42.0 FPS 1% low and no hitches. A separate 60 FPS capped run also had none at Cedar. These runs vary too much to attribute the improvement to the cap.

Another ordinary two-route run without the competing test scene reproduced the issue. Zan had 69 hitches and Cedar had 64. Cedar averaged 52.1 FPS with a 6.9 FPS 1% low. All 64 slow frames spent the largest interval between the draw signals, averaging 77.5 ms there versus 4.7 ms in the physics interval. The worst frame near 284 m took 256.6 ms, including 245.6 ms drawing. This points to intermittent rendering stalls on both routes. It does not distinguish GPU execution from synchronization, OS scheduling or driver waits.

A further Cedar-only run with the default sync setting and no explicit cap averaged 48.2 FPS, with 40 hitches, all draw-dominated. Loading Zan first is not required. These are background development runs with dummy audio, not measurements of the player's foreground session.

| Cedar segment | Standalone, FPS / hitches | With temporary competing renderer, FPS / hitches |
| --- | ---: | ---: |
| 70–250 m | 65.9 / 0 | 21.6 / 48 while drawing |
| 265–550 m | 68.1 / 0 | 67.8 / 0 after drawing stopped |

The comparison used a second local Godot process rendering a stationary view of the airfield and sky at 720p, capped at 30 FPS. It enabled rendering for a bounded interval during the drive. The trace showed a mean 180 ms between draw signals versus 4.3 ms in the physics interval across the 48 hitches. All 48 were dominated by drawing. Competing rendering can reproduce the symptom. The original v0.13 summary logs cannot identify a culprit. Check visible, foreground play before changing defaults. Preserve tire physics and compare the same segment with and without competing graphics work.

### v0.13.1 frame pacing and handling parity

Balanced is the new startup preset. It retains all foliage with 2× MSAA and one sun shadow projection out to 110 m. High restores 4× MSAA and two shadow splits out to 180 m. Medium draws 75% foliage with 2× MSAA and 75 m shadows. Low draws 45% foliage with no MSAA or sun shadows. Start or Esc opens the graphics controls. The optional 60 FPS limiter applies for the session. It leaves VSync and the 120 Hz physics clock alone. Benchmark records include the cap and the fraction of measured frames with window focus.

The Evo casts a single combined shadow for its opaque double-sided body panels. Wheel rigs, glass and cutouts remain separate. Flat runway paint, asphalt, grass and the far backdrop no longer cast shadows. The SS1 minimap reuses its projected road points. No changes to tire forces, vehicle integration, collisions or controls.

Two 720p Iris Xe background traces used the same 60 FPS cap, VSync off and dummy audio. Run `tests/trace_frames.gd` with `--max-fps 60` in place of 120. Compare like-for-like caps, focus and workloads across repeats.

| Route | Preset | FPS / 1% low | Frames over 50 ms | Median GPU time | Median draw calls |
| --- | --- | ---: | ---: | ---: | ---: |
| Zan | v0.13 High | 56.3 / 11.8 | 16 | 10.26 ms | 543.5 |
| Zan | v0.13.1 Balanced | 60.0 / 50.3 | 0 | 9.14 ms | 482 |
| Cedar | v0.13 High | 60.0 / 48.6 | 0 | 8.89 ms | 371 |
| Cedar | v0.13.1 Balanced | 60.0 / 56.3 | 0 | 5.82 ms | 207 |

This compares the old and new defaults. Background workloads vary. A single zero-hitch run does not establish that all stalls are gone. The 120 Hz Evo, Turn 1, bumps and recovery logs matched build 14, as did all 48,402 adaptive maneuver samples. The release report now includes Turn 1 and bump rows that the earlier parser omitted.

### v0.14 — Four-tire contact physics, surface slip, alignment, pressure and wear

#### Three-release vehicle physics plan (`v0.14` → `v0.15` → `v0.16`)

| Milestone | Focus | Scope boundaries |
| --- | --- | --- |
| **v0.14 (released)** | Tires, grip, sliding, understeer/oversteer and recovery | Four independent contact patches (`FL`, `FR`, `RL`, `RR`), surface-specific Pacejka slip and slide-loss curves (`tarmac`, `shoulder`, `dirt`), per-surface ABS windows, smooth `tanh` load sensitivity, load/pressure-dependent lateral carcass relaxation, 3D dynamic camber & static toe per car, Pacejka sign-crossing pneumatic trail `Mz`, gas-law hot inflation pressure (`bar`), slip-work tread wear (`%`), split-grip tarmac/dirt braking verification, and 5-column `WheelTable` + `F3` telemetry. |
| **v0.15 (released)** | Suspension and chassis | Dynamic weight-transfer geometry (roll centers, anti-dive/anti-squat pitch), rough-road bump absorption and rebound control on Lebanese mountain tarmac, body roll coupling, and high-speed chassis stability. |
| **v0.16 (current)** | Engine and drivetrain | Transmission ratio and shift-cut dynamics, clutch engagement and flywheel inertia, front/center/rear differential lock and coast refinement, turbocharger boost transient/lag fidelity, and closed-throttle engine braking. |

#### v0.13.2 vs v0.14 headless 120 Hz comparison (`tools/validate_driving.py --headless`)

| Metric | Reference | v0.13.2 (build 16) | v0.14 (build 17) | Gap vs ref |
| --- | ---: | ---: | ---: | ---: |
| 0–60 mph TC on (s) | 4.60 | 4.570 | 4.570 | −0.65% |
| 60–0 mph TC on (m) | 32.31 | 33.380 | 33.480 | +3.62% |
| Best 3 s lateral TC on (g) | 0.960 | 0.962 | 0.956 | −0.42% |
| Quarter mile TC off (s) | 13.100 | 13.238 | 13.239 | +1.06% |
| Quarter mile TC off (mph) | 105.10 | 103.09 | 103.09 | −1.91% |
| Slalom TC off, adaptive both ways (km/h, protocols differ) | 114.91 | 90.48 | 89.68 | −21.95% |
| Double lane change, adaptive both ways (km/h) | — | 80.84 | 78.92 | — |
| Turn 1 AWD 95 / 110 km/h max error (m) | — | 1.82 / 11.44 | 2.01 / 11.89 | — |
| Turn 1 AWD delayed cue max error (m) | — | 2.74 | 2.63 | — |
| AWD stick recovery hold 18 / 36 opposite slip (°) | — | 2.1–2.9 / 11.5 | 2.4–2.8 / 11.5 | — |

New `tests/verify_tires.gd` checks (120 Hz):
- **Surface slip peaks & slide loss:** `tarmac` peaks at `10°` (loss `0.063`), `shoulder` at `18°` (loss `0.014`), `dirt` at `24°` (loss `0.002`) — loose gravel builds progressively without a brittle tarmac drop-off.
- **Hot pressure & tread wear (22 s loaded spin from 4°C):** `1.94 → 2.18 bar`, tread health `93.7%` (unspun idle tire stayed `100.0%`).
- **Camber/toe symmetry & aligning moment:** level `FL`/`FR` net lateral force `0.000 N`; outer lean increased left-turn force `-3485 → -3638 N`; `Mz = -52.7 Nm` opposing slip.
- **Split-grip 90–0 braking (`FL`/`RL` tarmac, `FR`/`RR` dirt):** `FL 5438 N` vs `FR 2500 N`, max yaw `10.9°`, clean stop at `0.90 km/h` keeping `["tarmac", "dirt", "tarmac", "dirt"]` throughout.
- **RWD 20 s donuts (TC off):** `FL 23.9°C / 1.97 b / 100.0%` vs `RL 138.0°C / 2.23 b / 93.5%` (grip `0.801`); reset clears temperature, wear, and pressure across all four wheels.

### v0.15 — Suspension and chassis

The 120 Hz model now splits road movement between tire deflection and suspension travel. Each wheel solves the spring, damper bypass, progressive stop and pressure-dependent tire stiffness together. A rebounding wheel carries no load until it reaches the road. The anti-roll bars use the previous pair of spring positions. The front and rear roll centers transfer part of the previous tick's lateral force through the links. Anti-dive and anti-squat use longitudinal contact force and current ride height. All external forces still act at the road. No corrective steering, yaw torque or change to the grip curves was added.

These are estimated effective link heights and damper rates. The model uses a massless vertical hub and one ray per tire. It does not resolve unsprung wheel hop, individual link motion or contact across the width of a tire. F3 reports tire flex separately from the spring travel, shows road-relative camber and clears the last surface on lift.

#### Same-input suspension checks

Run `tests/verify_suspension.gd` at 120 Hz or use `tools/validate_driving.py`. Both runs use the new tire and damper model. Only the link geometry changes. The test launches each car, turns left at 100 km/h, releases steering and brakes. It checks that the body settles and that the total load moved to the outside stays within 6% of the run with the links disabled.

| Car | Roll off → on | Outside transfer (N) | Dive | Squat |
| --- | ---: | ---: | ---: | ---: |
| Evo AWD | 2.05° → 1.79° | 2662 → 2648 | 2.12° → 1.80° | 1.75° → 1.56° |
| Hatch FWD | 1.92° → 1.69° | 2084 → 2075 | 2.10° → 1.83° | 0.99° → 0.94° |
| Coupe RWD | 1.91° → 1.68° | 2351 → 2347 | 1.89° → 1.63° | 1.16° → 0.93° |

#### Windows Godot 4.8 results

| Measurement | v0.14 | v0.15 |
| --- | ---: | ---: |
| Evo bump lane at 29.2 km/h, peak vertical acceleration | 0.471 g | 0.455 g |
| Evo bump lane at 57.6 km/h, peak vertical acceleration | 0.580 g | 0.488 g |
| Wheel samples under 100 N at those speeds | 106 / 267 | 68 / 98 |
| Settling ticks after last bump, 120 Hz | 48 / 39 | 50 / 40 |
| Zan SS1 peak vertical acceleration, AWD / FWD / RWD | 0.488 / 0.426 / 0.534 g | 0.451 / 0.372 / 0.462 g |
| Evo 0–60 mph / 60–0 mph | 4.57 s / 33.48 m | 4.57 s / 33.46 m |
| Best three seconds of lateral acceleration | 0.956 g | 0.957 g |
| Evo quarter mile, TC off | 13.239 s at 103.09 mph | 13.240 s at 103.09 mph |
| Adaptive slalom / double lane change, both directions | 89.68 / 78.92 km/h | 89.66 / 78.91 km/h |
| Turn 1 max line error at 95 / 110 km/h | 2.01 / 11.89 m | 2.00 / 11.76 m |

Unloaded samples count each wheel on each physics tick. The softer impacts cost one or two ticks of settling time. The driving scores include the scripted driver's behavior. They cannot certify real-car fidelity.

### v0.16 — Engine and drivetrain

The player confirmed the v0.15 driving feel, steady 30% and 50% trigger inputs and working vibration on the Sony pad. This release leaves the controller, tire curves, chassis, camera and 120 Hz tick rate intact.

#### Reference choices

- [VDrift's parameter guide](https://github.com/VDrift/vdrift/blob/master/docs/Car_parameters.md) separates engine inertia, clutch torque capacity and timed shifts. [BeamNG's manual gearbox controller](https://documentation.beamng.com/modding/vehicle/vehicle_system/controller/main/vehiclecontroller/shiftlogic-manualgearbox/) describes clutch assistance and rev matching. [Rigs of Rods](https://docs.rigsofrods.org/vehicle-creation/fileformat-truck/) documents turbo lag and bypass behavior. We used these as design references. The implementation is local GDScript.
- The Evo uses the [Mitsubishi Evolution VIII RS W5M51 five-speed ratios](https://www.tuningevo.club/manuals/EVO_8/2003_Lancer_Evo_8_Technical_Infomation_Manual.pdf#page=23). The full-load curve is anchored to the US road car's [published torque and power peaks](https://www.motortrend.com/reviews/2003-mitsubishi-lancer-evolution-3) of 273 lb-ft at 3,500 rpm and 271 hp at 6,500 rpm. The RS gearbox and US reference engine are a hybrid setup. Intermediate torque samples, inertia, clutch capacity, differential settings and the hatch and coupe curves are estimates.

#### Model and limitations

The crank accelerates from net engine torque and flywheel inertia. The clutch predicts a torque from shaft speed and previous road resistance, then corrects the angular impulse using the measured wheel response. Positive and negative torque include driveline losses in the direction of power flow. The automatic clutch limits torque near idle. The launch limiter estimates exhaust flow with reduced combustion torque. With traction control active, a held launch meters clutch engagement as the tires spin up. Ordinary starts let the engine build revs from idle.

Shifts open the clutch, interrupt torque and progressively re-engage. Downshifts use a throttle blip and reject a target gear above redline. The Evo tracks turbo spool separately from manifold pressure. The center coupling and front/rear plates have different drive and coast responses. The one-way front differential on the hatch retains preload on lift. The model still uses a rigid shaft, fixed transmission efficiency and estimated turbo time constants. It omits clutch heating, wear and gearbox damage.

#### Windows Godot 4.8 comparison

| Evo measurement | v0.15 | v0.16 |
| --- | ---: | ---: |
| 0–60 mph TC on, timed from brake release | 4.57 s | 4.55 s |
| 60–0 mph with brakes already applied | 33.46 m | 33.72 m |
| Best 3 s lateral acceleration | 0.957 g | 0.961 g |
| Quarter mile TC off | 13.240 s at 103.09 mph | 13.169 s at 105.99 mph |
| Adaptive slalom / double lane change | 89.66 / 78.91 km/h | 89.51 / 79.07 km/h |
| Turn 1 max error holding 95 / 110 km/h | 2.00 / 11.76 m | 2.00 / 12.04 m |
| Turn 1 delayed braking cue error | 2.62 m | 2.55 m |

The 60–0 distance is still 1.41 m longer than the road test. The slalom driver and timing protocol still differ from the reference. Neither result warrants a global grip change.

Run `tests/verify_powertrain.gd` at 120 Hz or use `tools/validate_driving.py`. The checks cover passive coasting energy in forward and reverse, clutch capacity, boost decay, partial pedals, shift interruption, re-engagement and downshift protection. After 83 ms at 4,000 rpm the Evo reached 0.97 bar following a brief lift and 0.37 bar from a stopped rotor. On Cedar Field the Evo's peak wheel overspeed during the brake launch was 3.2 km/h with traction control and 37.0 km/h without it.

### v0.16.1 — Optional tire wear

The pause menu stores the player's tire wear choice across sessions and car changes. With wear off the four tires retain their tread history, exchange heat as full-depth tires and experience no grip penalty from wear. Temperature, pressure, surface and slip still affect grip. The automatic benchmark uses standard wear and restores the player's selection on completion or cancellation.

### v0.17 — Braking and driver feedback

At 120 Hz the foot brake now reduces, holds and reapplies pressure independently at each wheel, following the [Bosch ABS operating principle](https://www.bosch-mobility.com/en/solutions/braking-systems/antilock-braking-system/). The model uses simulated contact speed, surface-specific slip thresholds and estimated valve rates. It does not simulate a complete hydraulic circuit or wheel speed sensors. The rear handbrake still bypasses ABS. Above 45% pedal the rear pressure rises more slowly, especially on the front-heavy hatch. Tire grip curves and steering are unchanged.

The straight stop starts braking at 110 km/h and interpolates the 100 km/h crossing. Pressure reduction is averaged over 90–50 km/h. Run `tests/verify_braking.gd` at 120 Hz with `-- --trace` for per-wheel samples in `.godot/braking.csv`.

| Car | Tarmac 100–0 m before → after | Rear ABS reduction before → after | Dirt 100–0 m | Trail braking heading left / right |
| --- | ---: | ---: | ---: | ---: |
| Evo | 36.11 → 36.01 | 24.2% → 11.9% | 75.42 | 25.05° / 25.05° |
| Hatch | 36.42 → 36.17 | 33.9% → 13.8% | 74.79 | 25.57° / 25.57° |
| Coupe | 35.58 → 35.25 | 11.0% → 6.4% | 73.60 | 26.97° / 26.97° |

Front and rear cues use measured slip power, load and combined force demand. Only the output signals are smoothed. Check the sound and vibration balance with the player before moving to the Zan graphics reference section.

#### Original scope

Make this the last focused driving pass before the first graphics milestone, subject to player feedback on v0.16. Keep the current handling as the reference. The Evo's 60–0 mph result is 1.41 m longer than the published road test. A different test setup or tire could account for some of the gap. The slalom comparison also needs equivalent timing gates and driver inputs before it can justify any grip change.

1. Compare straight stops, split-grip stops and easing off the brake into a bend on each car. Log per-wheel slip, load, brake torque, ABS intervention, yaw and stopping distance. Check brake balance and the existing ABS response. Only change the physics when the traces show a problem.
2. Check that tire sound and vibration let the player tell front push from rear breakaway. Preserve the approved trigger range, vibration and camera orbit. Adjust cues only where needed.
3. Repeat the bump, turn, recovery, SS1 and frame-time checks. If the cars remain predictable on the player's controller, start v0.18 with the short Zan village junction and pine bend described in section 4. Keep longer-term investigations such as clutch heat and wheel hop separate from the first visual pass.

### v0.18 — Stop-rock dynamics, 3-ray circular wheel contact, left-foot braking and gentler PS3 vibration

Following player review of `v0.17`, the driving feel was approved with four targeted refinements before moving past physics: subtle chassis rock-and-settle when stopping (both straight forward braking and broadside sideways slides), smoother round-wheel contact over sharp curbs and ridges, left-foot braking boost/coupling retention, and gentler Sony PS3 DualShock 3 vibration without constant buzzing on mild corners.

#### Changes and model limits

1. **Force-continuous 2D stop-rock (`RallyTire.apply_stop_anchor`):** Replaced the pure viscous low-speed hold dashpot with a friction-ellipse-clamped 2D contact-patch sidewall/bushing spring-damper (`stop_stiffness_lon/lat`, `stop_damping_lon/lat`) scaled by hot inflation pressure. Pre-loading the locked patch displacement as `(slope_n - force - c * local_vel) / k` eliminates the force jump at low-speed lockup so cars rebound cleanly past level and settle on both pitch (hard braking to `0 km/h`) and roll (braked or unbraked sideways slides to `0 km/h`). During initial spawn settling (`_settling > 0.0`), the anchor stays zeroed with a clamped viscous hold so all three cars land cleanly on static axle weights. Rebound/bump dampers sit near `v0.17` values (`5200/5850` Evo, `4100/5000` Hatch, `5050/5550` Coupe).
2. **3-ray circular tread-arc contact (`RallyVehicle` Pass 1):** Each moving wheel (`speed_mps > 0.25`) queries center (`0°`), leading (`+16°`), and trailing (`-16°`) rays in its steered rolling plane, subtracting the circular arc rise `free_r * (1 - cos α)` from the outer rays so flat roads keep `0.00 mm` closure parity while sharp curbs and ridges engage smoothly ahead of bottom-dead-center. Still uses a massless vertical hub without full pneumatic enveloping.
3. **Left-foot braking (`RallyVehicle._lfb_overlap`):** During intentional moderate `L2 + R2` overlap at speed (`> 3.5 m/s`, `throttle > 0.15`, `brake 0.05..0.75`), AWD preserves up to `35%` center coupling and TC adds `+0.045` slip allowance so turbo boost stays alive and weight loads the nose. Zero-throttle pure braking and launch hold are unchanged.
4. **Sony PS3 DualShock 3 vibration recalibration & 4-level menu preset (`GamepadController`):** Tightened `RallyTire.scrub_intensity()` onset (`80%` combined force demand and `0.95 m/s` slip power per unit load), softened vibration curves, added 14 Hz (`72 ms`) PWM duty-cycle pulsing for the DS3's binary ON/OFF small motor, and added a saved `Controller Vibration  •  OFF / LOW / MEDIUM / HIGH  ›` selector in `Start / Esc` (default `MEDIUM = 0.65×`). `toggle_vibration()` remains backward-compatible.

#### Linux Godot 4.8 headless measurements (120 Hz, build 22)

| Measurement | v0.18 |
| --- | ---: |
| Evo 0–60 mph (TC on) / 60–0 mph | 4.55 s / 33.63 m |
| Evo best 3 s lateral acceleration (TC on) | 0.961 g |
| Evo 1/4 mile (TC off) | 13.169 s at 105.99 mph |
| Adaptive slalom / double lane change | 89.51 / 79.07 km/h |
| Turn 1 delayed cue max error (AWD / FWD / RWD) | 2.54 / 3.04 / 1.98 m |
| Bump lane 29.2 km/h (flat / bumps peak, unloaded ticks, recovery) | 0.000 / 0.452 g, 64 ticks, 52 ticks |
| Bump lane 57.9 km/h (flat / bumps peak, unloaded ticks, recovery) | 0.007 / 0.471 g, 70 ticks, 43 ticks |
| Brake stop-rock (dive → nose-up overshoot → settled) | 1.94° → 0.44° → 0.015° (0.00 km/h) |
| Sideways braked stop-rock (roll → opposite overshoot → settled) | 2.90° → 0.80° → 0.007° (0.01 km/h) |
| Sideways unbraked stop-rock (roll → opposite overshoot → settled) | 2.90° → 0.78° → 0.006° (0.01 km/h) |
| 3-ray tread arc curb climb (45 mm curb) | 0.063 m early (+32.7 mm closure) |
| LFB boost / center coupling (brake-only vs `55%` gas + `28%` brake) | 0.00 bar / 0.0 Nm vs 0.89 bar / 68.3 Nm |
| Tarmac 100–0 m (AWD / FWD / RWD) | 35.99 / 36.16 / 35.30 m |
| Dirt 100–0 m (AWD / FWD / RWD) | 75.47 / 75.04 / 73.49 m |

#### Agreed Post-Physics Milestone Order (v0.19+)

| Milestone | Focus | Key Deliverables |
| --- | --- | --- |
| `v0.19` | **Audio Overhaul** | Replace flat white-noise "rustling" tire sound with resonant stick-slip scrub/squeal, distinct tarmac/shoulder/dirt surface layers, and richer engine/turbo/exhaust synthesis. |
| `v0.20` | **Optimization & Smoothness (before graphics)** | CPU physics/raycast budget, particle/allocation cleanup, draw-call/shadow/frame-pacing tuning so the game runs smoothly and fast prior to visual upgrades. |
| `v0.21+` | **Lebanese Walls, Props & Textures** | Dry-stone retaining walls, concrete barriers, weathered asphalt/dirt materials, and roadside village props. |
| Final Phase | **New Realistic Lebanese Map** | Built after physics, audio, and performance optimization are signed off. |

### v0.19 — Data-driven vehicle audio architecture, stick-slip tire squeal and surface synthesis

After approving `v0.18`, the player requested an audio overhaul designed so **adding new cars later requires only data configuration without redesigning the audio system**, grounded in real racing sims and open-source GitHub implementations.

#### Research & Architecture

- **Engine excitation & exhaust pipe concepts:** Adapted in original GDScript from Baldan, Lachambre, Delle Monache & Rocchesso (2015) and [`DasEtwas/enginesound`](https://github.com/DasEtwas/enginesound) ([MIT license](licenses/enginesound-MIT.txt)). No external audio samples or Rust code are bundled.
- **Data-driven vehicle layering:** Every `CarSpec` now carries `@export var audio: CarAudioSpec` ([`scripts/vehicles/car_audio_spec.gd`](scripts/vehicles/car_audio_spec.gd)), inspired by the dual `Engine/Induction` + `Exhaust` load-mixing model in [BeamNG.drive Engine Sound Tuning documentation](https://documentation.beamng.com/modding/vehicle/sections/sounds/engine_audio/). Adding future cars (`I3`, `I4`, `Boxer-4`, `I5`, `I6`, `V8`) requires assigning or creating a `CarAudioSpec` resource with zero changes to `RallyAudio`.
- **O(1) runtime DSP (`scripts/vehicles/rally_audio.gd`):** Pre-bakes 512-sample zero-mean 720° Otto-cycle wavetables (`exhaust_load`, `exhaust_coast`, `intake_load`) on car load, feeds them through a fixed-length 256-sample 1D muffler waveguide ring buffer and trapezoidal zero-delay SVF resonators (coefficients computed once per buffer, zero per-frame allocations during playback), and applies camera-perspective weighting (`Chase`, `Close Chase`, `Hood`, `Bumper`).
- **Tire, surface & mechanical layers:** Replaced `v0.18`'s flat filtered white-noise "rustling" with 3 tarmac tire regimes per wheel — rolling cavity hum (`215 Hz`), low-mid rubber tread-shear scrub (`< 820 Hz` LP, `0.1%` hiss), and dual-axle detuned asymmetric stick-slip formant squeal (front understeer pitched higher than rear drift, stereo-panned L/R by wheel slip work). Added loose-surface dirt/shoulder rumble, crushed-gravel slide crunch, stochastic metallic wheel-arch stone-spray pings (`2450 Hz`), curb/shift chassis thuds (`74 Hz`), turbo spool + decaying-rate BOV flutter, clutch-coupled rally gearbox whine, overrun burble, stereo wind rush, and a saved 4-level pause-menu volume control (`100% / 70% / 40% / MUTED`).

#### Linux Godot 4.8 spectral measurements (`tests/verify_audio.gd`, build 23)

| Check | Measured v0.19 |
| --- | ---: |
| Engine firing order peaks at 3,600 RPM (`I4` / `I3` / `I6`) | 120.0 / 90.0 / 180.0 Hz (exact targets) |
| Unequal-header `Boxer-4` vs even-header `I4` (`60 / 120 Hz` ratio) | 0.230 vs 0.009 (`25.6×` stronger 1× crank rumble) |
| 4,500 RPM WOT / coast RMS (`AWD` / `FWD` / `RWD`) | 3.88× / 3.06× / 3.38× (`16.8–17.7×` mid power) |
| Turbo `BOV` lift (`900–2200 Hz` ratio, `AWD` vs NA `FWD`/`RWD`) | 3.13× (`AWD`), zero fake BOV on NA cars |
| Tarmac heavy slide tire squeal (`spectral crest` / `scrub hiss > 2.2 kHz`) | 39.27× resonant peak / 0.1% hiss |
| Front vs rear axle squeal pitch (`peak` / `centroid`) | 1170 / 1089 Hz (front) vs 850 / 857 Hz (rear) |
| Stereo slide panning (`L/R` RMS on left / right slide) | 0.3481 / 0.0882 (left) · 0.0904 / 0.3630 (right) |
| Dirt debris (`1.8–3.6 kHz` vs tarmac / pebble temporal crest) | 59.2× energy / 4.75 crest |
| Curb / bump `< 130 Hz` thump ratio | 36.21× |

**Next up:** `v0.20` — **Optimization & Smoothness Pass (before graphics)**.

## Development practice

- Keep one release owner. Give small audits and independent test or UI tasks to lighter agents. Read the latest handoff, work on a branch, review the diff and finish with a pushed handoff. Keep the player on the one-click updater.
- Record a reproducible example before tuning. Change one cause at a time, compare measurements and let player feedback settle questions of feel. This follows the test-and-feedback approach described in [OpenAI's guidance on long-running Codex tasks](https://developers.openai.com/blog/run-long-horizon-tasks-with-codex/).
- Follow [AGENTS.md](AGENTS.md) and run the two additional driving checks in [README.md](README.md). Keep saves isolated in automated work. A passing test permits a handling trial. Player feedback determines when handling is ready for graphics work.
- Review open projects before adding a dependency. Check license, Godot version, tick rate, input assumptions and whether code can be reused independently of demo assets. Record attribution in [CREDITS.md](CREDITS.md).

### Controller research

[Godot Advanced Vehicle 4.x](https://github.com/hoodedice/Godot-Advanced-Vehicle-4.x) is the closest match. We adapted its MIT combined-slip and wheel torque approach, kept our suspension queries, gearbox, camera, PS3 mapping and updater, and added smaller integration steps for wheel motion. The port uses some older Godot API names, so importing the entire demo would add migration work.

[Godot Easy Vehicle Physics](https://github.com/DAShoe1/Godot-Easy-Vehicle-Physics) is a useful alternative for suspension setup, automatic shifting and adjustable assists. Keep it as a comparison if driving tests expose persistent problems. The exact Godot Car Controller attributed to `yashever75021` could not be verified. No code from similarly named projects was imported.
