# Handoff Note — Rally of Lebanon

> **Rule:** Read [`AGENTS.md`](./AGENTS.md) first. Update this file whenever you stop or finish a task, then commit and push.

## Current Status
- **Status:** `PAUSED — READY FOR HANDOFF`
- **Current Owner:** `Unassigned (either Antigravity or ChatGPT may pick up)`
- **Last Updated:** `2026-12-28` (by Antigravity)
- **`main` Branch (playable release):** `v0.4` — commit `f2e0971` (`build: 4` in `version.json`)
- **Active WIP Branch:** `wip/v0.5-ps3-layout` — commit `964c9b5` (**pushed to `origin`**, NOT yet tested or merged into `main`)

---

## What Happened So Far
- **v0.1 – v0.3:** Built the Godot 4.8 rally vertical slice in Zane, Batroun (Lebanon) with Mitsubishi Lancer Evo, terrain/road/barriers, audio, HUD, and built-in 1-click GitHub `CloudUpdater` (`Play_Rally_Of_Lebanon.bat`).
- **v0.4 (`f2e0971`, live on `main`):** Added GT6 PS3 presets, logical PS3 mapping layer, 13-step button mapper wizard, △ reverse, L1 look-back, R1 high beams, Select tap (camera) / hold (reset). All simulation tests passed.
- **User's feedback after v0.4:**
  > *"The mapping is still wrong. Also, I want the R2 to be fuel, the L2 to be brake, the square to be handbrake, the R3 to be steering, and the L3 to be camera to rotate the camera."*
- **Why "still wrong" is unresolved:** We don't yet have details from the user. Most likely Windows DirectInput raw button indices differ from the built-in profile, the v0.4 event-based mapper mishandled analog triggers (Godot may report trigger rest as `0` until first moved even when true rest is `-1`), or the v0.4 update wasn't installed.

---

## Exact v0.5 Work Already Done on `wip/v0.5-ps3-layout` (`964c9b5`)
1. **`scripts/core/gamepad_controller.gd`** (rewritten, NOT yet tested)
   - Added `Layout.YOUR_LAYOUT` as index `0` (default), keeping `GT6_DEFAULT`, `GT6_TRIGGERS`, `GT6_BUMPERS`.
   - Added logical keys: `lstick_up`, `lstick_down`, `rstick_left`, `rstick_right` across all 3 hardware profiles.
   - Added `ANALOG_KEYS`, `bindings_conflict(a, b)` (static de-duplication helper), `get_active_pad()`, `_deadzone_linear()`.
   - Added `camera_orbit: Vector2` (x = +right, y = +up, deadzone `0.15`), active in `YOUR_LAYOUT`.
   - `read_drive_inputs`: in `YOUR_LAYOUT`, steering = `rstick_left - rstick_right`, throttle = `r2`, brake = `l2`, handbrake = `square`; △ reverses in all layouts.
   - Bumped `MAP_FORMAT_VERSION` and `PREFS_FORMAT_VERSION` to `2` so old v0.4 maps are cleanly ignored.
   - Menu nav also accepts left stick up/down.
2. **`scripts/vehicles/rally_camera.gd`** (edited, NOT yet tested)
   - Added `orbit_input: Vector2`, `_orbit_yaw`, `_orbit_pitch` with smooth return-to-center.
   - Hood & bumper rotate look direction via `_orbit_onboard_look()`; chase orbits around car after smoothing so it doesn't lerp through the car; `look_back` overrides orbit.
3. **`scripts/core/game_manager.gd`** (partial edit, NOT yet tested)
   - Passes `gamepad.camera_orbit` to `cam.orbit_input` while driving, and zeros it when menu/wizard is open.
   - **Still missing here:** `_maybe_auto_calibrate()` helper (see next steps).

### User-Requested Controls vs. Choices Still Needing Confirmation
- **User asked for:** R2 = gas, L2 = brake, □ = handbrake, **right stick = steering**, **left stick = rotate/orbit camera**.
- **Chosen for unspecified buttons (ask user to confirm):** R1/L1 = shift up/down, △ = reverse (hold), ○ = look back (hold), × = change camera view, Select tap/hold = camera view / reset car (0.5s), R3 click = high beams, D-pad Up = time of day, D-pad Down = mute, D-pad Left/Right = also steer, Start = pause menu, L3 click = unbound.

---

## Remaining Checklist to Finish v0.5 (do on `wip/v0.5-ps3-layout`)
1. **`scripts/core/game_manager.gd`:**
   - Add `_maybe_auto_calibrate()`: if a pad is connected, `not gamepad.has_custom_map`, and it hasn't auto-opened this session, open the menu and call `menu.start_calibration_wizard()`. Call via `call_deferred` at end of `_ready` and from `controller_status_changed`.
2. **`scripts/ui/menu_overlay.gd`:**
   - Rebuild `WIZARD_STEPS`: `r2`, `l2`, `square`, `cross`, `circle`, `triangle`, `l1`, `r1`, `select`, `start`, `rstick_left` (auto-derive `rstick_right`), `steer_left` (auto-derive `steer_right`), `lstick_up` (auto-derive `lstick_down`), `dpad_left`, `dpad_right`, `dpad_up`, `dpad_down`, `r3`, `l3`.
   - Stick steps accept axes only; triggers & d-pad accept axes or buttons; other steps accept buttons.
   - Poll axes `0..7` every frame in `_process`, tracking per-axis min/max and hold time:
     - `max - min > 1.4` and `|v| > 0.8` held for `0.25s` → `axis_full` (`rest = -1` if `v > 0` else `+1`).
     - Otherwise if `|rest| < 0.45` and `|v| > 0.85` held for `0.3s` → `axis` with `dir = sign(v)`.
   - De-duplicate each newly captured binding against all other keys using `GamepadController.bindings_conflict`.
   - Update fallback version label `"v0.4"` → `"v0.5"`, button text `"Map / Fix PS3 Controller Buttons (30s)"`, and prompt text to `"press and hold"`.
3. **`scripts/ui/hud_controller.gd`:**
   - Add a `YOUR_LAYOUT` control hint line (keep existing GT6 preset hints).
4. **`version.json`:**
   - Bump to `"build": 5`, `"version": "v0.5"`, `"title": "Your PS3 Layout (R2 Gas / R-Stick Steer / L-Stick Camera) + Improved Button Mapper"`.
5. **`tests/verify_simulation.gd`:**
   - Expect default layout = `YOUR_LAYOUT`; layout cycling takes 4 steps.
   - Set `pad.layout = GamepadController.Layout.GT6_DEFAULT` before GT6-specific assertions.
   - Add `YOUR_LAYOUT` assertions (`r2` throttle, `l2` brake, `square` handbrake, `rstick_left` steer, `steer_right` / `lstick_up` camera orbit, camera moves on orbit).
   - Add `bindings_conflict` test; update `CloudUpdater` assertion to `build == 5` / `"v0.5"`.
6. **`README.md`:**
   - Update version to `v0.5`, make "Your Layout" the default controls table, note that the mapper opens automatically on first controller connect.
7. **Verify, merge to `main`, push, and update this file:**
   - Run the Godot 4 headless checks listed in `AGENTS.md`.
   - Merge `wip/v0.5-ps3-layout` → `main` and push `origin/main`.
   - In the reply to the user: ask them to install the in-game update, confirm the title shows `v0.5`, confirm the unspecified button choices, and if mapping is still off, ask what the menu's `"Pad: ... Last Input"` line shows.

---

## Handoff Log (newest first)
- **2026-12-28 — Antigravity:** Created `AGENTS.md` and `HANDOFF.md` on `main`. Saved in-progress v0.5 edits to `origin/wip/v0.5-ps3-layout` (`964c9b5`) so `main` stays playable at `v0.4` (`f2e0971`). Ready for either AI to resume v0.5.

---

## Template for Next Handoff
Copy and update when pausing or finishing:
- **Date / AI:** `YYYY-MM-DD — Antigravity or ChatGPT`
- **Branch / Commit:** `branch @ short-sha`
- **Did:** 2–5 bullets
- **Tested:** Pass / Fail / Not run (include command)
- **Next:** Exact next 1–3 steps
