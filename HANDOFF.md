# Handoff Note — Rally of Lebanon

> **Rule:** Read [`AGENTS.md`](./AGENTS.md) first. Update this file whenever you stop or finish a task, then commit and push.

## Current Status
- **Status:** `RELEASED — WAITING FOR PLAYER FEEDBACK`
- **Current Owner:** `Unassigned (either Antigravity or ChatGPT may pick up)`
- **Last Updated:** `2026-12-29` (by ChatGPT)
- **Playable release on main:** `v0.9`, build 10, merge commit `2822272`
- **Active WIP:** None. Retained `wip/v0.9-telemetry` at `5228158` after merging.

## Current priority — measure grip and tune recovery
- Read [ROADMAP.md](ROADMAP.md) for v0.9 procedure, reference link and limitations. Keep graphics on hold. The player reports working L2/R2 but physical half travel feels nonlinear. The pause screen now reports raw → adjusted and distinct values observed for each trigger. Hold one halfway and choose the halfway button with ×, then repeat for the other. Saved GUO HUA midpoints default to linear. Reset is separate from the PS3 map. Tested independent values 204/100 → 50%/50% after preferences reload. The pad was absent during the v0.9 rendered check. Actual travel resolution still needs player feedback.
- **Driving** — Adaptive advisory chevrons on SS1 and the Cedar Field circuit with GO, LIFT, BRAKE and target speed. Optional via pause. Free Roam and dedicated bump runs have no line. Next test selects 4/6, 22/30 or 36/52°C air/road when entering either field mode. Zane stays mild. Reset restores tires to air temperature. Test laps are per climate and car. New HUD reports wheel RPM, tread °C, compression, g and 100–0 km/h distance. Select Bump Test for a direct spawn, hold Select to repeat. Driver comparison at 30 and 60 km/h is next.
- **Evidence** — Godot 4.8 import and verify_simulation passed. Handling, three SS1 drives, three circuit laps, racing line, tires, bumps and measure_evo passed. Rendered SS1, menu, a 165 km/h red braking cue and the bump lane on Iris Xe. Scripted TC-off RWD donuts at 20 s measured FL 23.8°C and RL 126.8°C, RL grip 0.858. The 40 km/h bump drive gave 48.7 mm front compression difference vs zero flat. Thermal constants are estimates, with no wear or pressure changes. See README for test commands.
- **Next** — v0.9 Evo 0–60 mph 4.50 s, 60–0 mph 37.58 m and best three-second circle 0.822 g in each direction. The published stock car used a different setup and procedure. Investigate tire force, driver path, brake bias and ABS before tuning around the 32.31 m and 0.96 g comparison values. Ask for pedal midpoint feel, slide recovery and braking cue timing.

## Prior v0.8 Cedar Field feedback
- Read [ROADMAP.md](ROADMAP.md) first. The player liked v0.7 and wanted more realistic breakaway, launches and partial pedal input. Continue handling work before graphics. Ask about the feel of power oversteer, front push, recovery and pedal range on the player's pad.
- Install Cloud Update → Start → Test car → Test Circuit • Cedar Field. Try RWD with traction control off at rest. Hold L2 firmly, apply full R2 and release L2. Compare TC on and the other cars. The original airfield has a timed lap, 0–100 straight and a skid pad off the first left. Hold Select or R to reset. Watch front/rear slip, wheelspin and pedal readings. The three setups still share the Evo body.
- Adjusted transient grip and sliding friction, tire scrub, AWD coupling and brake launches. Added wheelspin cues and circuit marks. Godot 4.8 editor import and verify_simulation passed. All three cars completed the Zane and Cedar Field scripted drives. verify_airfield covered TC on/off and pressure replay. RWD launch peak wheel overspeed was 66 km/h with TC off and 12.3 with it on. These are simulation checks. Subjective realism needs a player drive.
- **GUO HUA correction** — The Windows mapping reports buttons 8/9, but live 49-byte USB reports showed variable L2/R2 at offsets 18/19. Observed 15 L2 levels and R2 values 0, 196, 255. The read-only Windows helper in tools/GuoHuaTriggers.cs compiles on demand for this pad and falls back to normal mapping if unavailable. No driver install. The live link was seen at rest on Windows. Replaying 110/196 in Godot gave 43% brake and 77% gas together. Still confirm partial presses during actual play via the pause menu or circuit HUD. Preserve left stick steering, right camera, R2 gas, L2 brake and Square handbrake.

## Prior v0.7 handling trial
- **Read [ROADMAP.md](ROADMAP.md) before planning work.** The player wants realistic controllable driving and a deliberate pace. Hold graphics and map expansion through the handling feedback cycle. Start with player feedback on the AWD Evo, then compare the FWD hatch and RWD coupe on the same bend. Use smaller agents for scoped tasks, one release owner and tests with measurements.
- **Player workflow** — Install Cloud Update (v0.7), then Start → Test car → Restart SS1 or Switch to Free Roam. Resume keeps the current car. Default is the Evo. Three distinct physics setups share the existing Evo body, wheelbase and sound system. Old saves are untouched and new ghosts and times are per car. No controller mapping changes. Pause now stops the physics while allowing menu input and the updater.
- **Physics** — Adopted the combined-slip and wheel torque approach from Godot Advanced Vehicle 4.x under MIT, see CREDITS.md. New wheel inertia, tire load sensitivity, contact point forces, torque routing, axle coupling, steering geometry, progressive pedals, engine drag and shift cuts. v0.7 read only GUO HUA trigger buttons. Switchable traction control defaults on. Simplified service ABS stays on. No physical pad drive this session. Model parameters are estimates.
- **Verified on Windows Godot 4.8** — Both AGENTS.md commands exited 0 with the simulation pass banner. New `tests/verify_handling.gd` and `tests/verify_stage_drive.gd` passed with `--fixed-fps 120`. SS1 completed without resets on all three cars with TC on, peak 53.5 km/h and maximum centerline distance 1.64 m. Checked pad menu navigation, viewport fit, stationary pause and isolated per-car save/ghost reload. The first RWD run without traction control spun under sustained power around point 217. Turning TC off still allows power oversteer. Full-pace driving and subjective feedback remain open.
- **Next** — Work from latest main on 1B in the roadmap. Compare player reports against flat braking, coast, turn and power-exit tests. Keep threshold changes evidence-based and retain the same test route. The previous visual priorities below are deferred.

## v0.6 Zane village and approaches
- **Live update check:** Simulated v0.5.1 saw build 7, downloaded the main archive and extracted 110 files to an isolated folder. Compared map binaries and textures by SHA-256 and checked scripts against the release. Fresh editor import and simulation from the download passed. The first request hit the old 90 s timeout. A retry with the game's User-Agent succeeded. v0.6 increases the timeout to 180 s for subsequent updates. Keep archive size in mind as assets grow.
- The player wants the atmosphere of a Lebanese rally stage, especially what passes near the car. Aim for PS3-era racing realism over time. Look for reusable open assets and village photos first. Fill gaps where surveys are unavailable. Keep the one-click update and the preferred v0.5.1 controls below.
- All 62 roads now share joined pavement, shoulders, clipped paint and banks. The visible road and collision triangles match. The bake smooths connectors, lowers terrain locally and splits barriers around junctions. This tile assumes at-grade crossings. Separate bridges by layer before applying the same approach elsewhere.
- Replaced 33 random houses with 309 Microsoft satellite outlines, retaining 53 OSM buildings. Two outlines were trimmed away from the roads. Added terrain foundations, facade details, roofs and water tanks. Heights, architecture and individual tree locations are approximate.
- Added 23,046 pine and broadleaf trees using a cropped ESA WorldCover 2021 layer, plus existing olive/oak stands and other foliage. Species are artistic choices. Woodland trunks are scenery. Added four Poly Haven CC0 ground and bark maps, adjusted lighting and batched barriers. See CREDITS.md and the rebuild order in README.md. Keep *.bin binary since the tree-cover class is byte 10.
- **Verification:** Godot 4.8 Windows editor import and simulation both exited 0 with `=== ALL SIMULATION CHECKS PASSED ===` before merge. Verified 362 building colliders, 23,776 crowns, 75 tarmac raycasts across three junctions, launch, guardrail, controls, camera, build 7 and ZIP extraction. Captured 12 views including eight SS1 positions. A short stationary start-line render test with the car frozen on Iris Xe at 1280 × 720 measured roughly 43/47/53 FPS on High/Medium/Low. No complete timed drive or all-junction survey. Tests used an isolated profile.
- **Next:** Start from latest main. Prioritize player feedback on junctions and performance. Next visual candidates are Lebanese stone retaining walls, roadside verges, greater tree variety and distant mountain silhouettes. Detailed trim cuts out around 205 m. Avoid assuming open imagery identifies individual species.

## v0.5.1 controls and setup
- The player clarified their preferred controls after v0.5. **Left stick steers, right stick orbits the camera**, R2 gas, L2 brake, Square handbrake. This supersedes the earlier stick directions. Your Layout is still the default. All three GT6 presets remain selectable.
- R1/L1 shift up/down, hold Triangle for reverse, hold Circle to look back, Cross or tap Select for the next view, hold Select 0.5 s to reset. R3 click toggles beams, D-pad up/down changes time/mute, D-pad left/right also steers, Start opens the menu and L3 click is unused in this layout.
- The player reported × and □ stuck on “Waiting for controller input” in v0.5. Windows identifies their controller as **GUO HUA PS3 GamePad** with 19 buttons and four axes. The generic PS3 profile omits the actual × and □ button numbers. The launcher loads `data/controllers/guo_hua_windows.txt` before SDL starts. The old updater launches Godot directly, so a guarded restart covers the first launch with this pad. No Windows driver changes are needed.
- On this physical controller, simultaneous Windows and Godot checks with the new profile confirmed × 14 → 0, □ 15 → 2, ○ 13 → 1, △ 12 → 3, R2 9 → axis 5 and L2 8 → axis 4. This mapping exposed only digital values. See the v0.8 USB findings above. The sticks and other buttons were not physically tested.
- Setup checks button events and held state, ignores buttons already held at step start and prevents repeated presses from stealing previous steps. It calibrates both axes of each stick in 20 steps. Compatible v2 saves remain valid. Use **Map / Fix PS3 Controller Buttons (30s)** to redo a skipped or incomplete map. Tab skips a step, Esc cancels, Backspace restores automatic mapping.

## Prior controller verification
- Godot 4.8 stable on Windows. Both commands in [AGENTS.md](./AGENTS.md) exited 0 before merging and the simulation printed `=== ALL SIMULATION CHECKS PASSED ===`. Tests cover missing events, repeated button presses, the verified hardware bindings, steering, independent two-axis camera movement, recentering, GT6, driving and build 6 ZIP extraction.
- Additional isolated smoke checks exercised the Windows launcher profile and injected button events with the detected pad. A simulated 20-step setup saved and reloaded correctly. No player saves or installed files were changed.
- If setup is in the way on v0.5, Esc cancels it. After updating, setup should show **Listening on GUO HUA PS3 GamePad (Rally)**. If there is still a mismatch, ask which setup step and what device/status text appeared.
- The player prefers small, clearly scoped tasks delegated to lighter models when useful to conserve credits. Keep one release owner.

## Handoff Log (newest first)
- **2026-12-29 — ChatGPT:** Released v0.9 build 10 in `5228158`, merged as `2822272`. Added reference measurements, thermal tires, per-wheel display, pedal midpoints, adaptive racing line and suspension lane.
- **2026-12-29 — ChatGPT:** Released v0.8 build 9 in `ac9b848`, merged as `2baca3f`. Cedar Field, handling changes, GUO HUA analog pedal support and regression tests. Waiting for player feedback.
- **2026-12-29 — ChatGPT:** Released v0.7 handling trial in `6baaadd`, merged as `d25f24a`. Added the development roadmap, per-wheel dynamics, three test car setups, a pause fix and driving regression tests.
- **2026-12-28 — ChatGPT:** Released v0.6 build 7 in `f5b5769`, merged as `de5ea68`. Joined roads, enriched mapped buildings and woodland, added open textures and verified simulation and rendered views.
- **2026-12-28 — ChatGPT:** Fixed PS3 setup in `3cf4e4a`, merged as `d46cc1a`. Confirmed the player's updated stick preference and merged `898e41a` as `a7509d3`. Both changes ship together in build 6.
- **2026-12-28 — ChatGPT:** Completed the v0.5 checklist from `964c9b5` in `79c2985`. Merged release `5ff9647` after Godot verification, then repeated both checks on main.
- **2026-12-28 — Antigravity:** Created `AGENTS.md` and `HANDOFF.md` on `main`. Saved in-progress v0.5 edits to `origin/wip/v0.5-ps3-layout` (`964c9b5`) so `main` stays playable at `v0.4` (`f2e0971`). Ready for either AI to resume v0.5.

---

## Template for Next Handoff
Copy and update when pausing or finishing:
- **Date / AI:** `YYYY-MM-DD — Antigravity or ChatGPT`
- **Branch / Commit:** `branch @ short-sha`
- **Did:** 2–5 bullets
- **Tested:** Pass / Fail / Not run (include command)
- **Next:** Exact next 1–3 steps
