# Handoff Note — Rally of Lebanon

> **Rule:** Read [`AGENTS.md`](./AGENTS.md) first. Update this file whenever you stop or finish a task, then commit and push.

## Current Status
- **Status:** `RELEASED — WAITING FOR PLAYER FEEDBACK`
- **Current Owner:** `Unassigned (either Antigravity or ChatGPT may pick up)`
- **Last Updated:** `2026-12-28` (by ChatGPT)
- **Playable release on main:** `v0.5`, build 5, merge commit `5ff9647`
- **Active WIP:** None. `wip/v0.5-ps3-layout` at `79c2985` was merged and retained for history.

## v0.5 controls and setup
- The player reported incorrect mapping in v0.4 and requested R2 gas, L2 brake, Square handbrake, right stick steering and left stick camera rotation. These are now the default in **Your Layout**. The three GT6 presets are still available from **Layout** in the pause menu.
- Other defaults await player feedback. R1/L1 shift up/down, hold Triangle for reverse, hold Circle to look back, Cross or tap Select for the next view, hold Select 0.5 s to reset. R3 click toggles beams, D-pad up/down changes time/mute, D-pad left/right also steers, Start opens the menu and L3 click is unused in this layout.
- Version 2 maps and layout preferences supersede v0.4. A connected controller without a compatible saved map opens the 19-step wizard once per session. Manual setup is under **Map / Fix PS3 Controller Buttons (30s)**. Hold each input until the status turns green, then release. Tab skips a step, Esc cancels, Backspace restores automatic mapping.
- The wizard samples axes 0–7, handles button or analog triggers, learns opposite stick directions and clears duplicate inputs. Drivers that report both button and axis get a short window for analog capture. Full-range pedals wait for a nonzero reading after connection to avoid false half-throttle at startup.

## Verification and next steps
- Godot 4.8 stable on Windows. Both commands in [AGENTS.md](./AGENTS.md) exited 0 on the feature branch and after merging. The simulation printed `=== ALL SIMULATION CHECKS PASSED ===`. Coverage includes independent steering and camera orbit, recentering in all four views, calibration, saved maps, GT6 controls, driving physics and build 5 ZIP extraction.
- A separate local smoke test injected joypad events through all 19 steps, saved and reloaded the map and checked analog pressure and remapped axes. No physical PS3 controller was tested. The installed player copy was left for the in-game updater.
- Next, wait for player feedback after **Install Cloud Update** and setup. Confirm the menu title shows **v0.5** and check whether the extra button choices work for the player. For a mismatch ask which physical input they used, what happened and the exact **Pad / Last Input** line in the menu. Start further work from the latest `main`.

## Handoff Log (newest first)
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
