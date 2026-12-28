# Handoff Note — Rally of Lebanon

> **Rule:** Read [`AGENTS.md`](./AGENTS.md) first. Update this file whenever you stop or finish a task, then commit and push.

## Current Status
- **Status:** `RELEASED — WAITING FOR PLAYER FEEDBACK`
- **Current Owner:** `Unassigned (either Antigravity or ChatGPT may pick up)`
- **Last Updated:** `2026-12-28` (by ChatGPT)
- **Playable release on main:** `v0.6`, build 7, merge commit `de5ea68`
- **Active WIP:** None. Retained `wip/v0.6-zan-map` at `f5b5769` after merging.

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
- On this physical controller, simultaneous Windows and Godot checks with the new profile confirmed × 14 → 0, □ 15 → 2, ○ 13 → 1, △ 12 → 3, R2 9 → axis 5 and L2 8 → axis 4. Triggers are digital on this device. The sticks and other buttons were not physically tested.
- Setup checks button events and held state, ignores buttons already held at step start and prevents repeated presses from stealing previous steps. It calibrates both axes of each stick in 20 steps. Compatible v2 saves remain valid. Use **Map / Fix PS3 Controller Buttons (30s)** to redo a skipped or incomplete map. Tab skips a step, Esc cancels, Backspace restores automatic mapping.

## Prior controller verification
- Godot 4.8 stable on Windows. Both commands in [AGENTS.md](./AGENTS.md) exited 0 before merging and the simulation printed `=== ALL SIMULATION CHECKS PASSED ===`. Tests cover missing events, repeated button presses, the verified hardware bindings, steering, independent two-axis camera movement, recentering, GT6, driving and build 6 ZIP extraction.
- Additional isolated smoke checks exercised the Windows launcher profile and injected button events with the detected pad. A simulated 20-step setup saved and reloaded correctly. No player saves or installed files were changed.
- If setup is in the way on v0.5, Esc cancels it. After updating, setup should show **Listening on GUO HUA PS3 GamePad (Rally)**. If there is still a mismatch, ask which setup step and what device/status text appeared.
- The player prefers small, clearly scoped tasks delegated to lighter models when useful to conserve credits. Keep one release owner.

## Handoff Log (newest first)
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
