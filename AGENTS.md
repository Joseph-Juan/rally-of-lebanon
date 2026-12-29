# AI Co-Development Rules — Rally of Lebanon

This repository (`Joseph-Juan/rally-of-lebanon`) is co-developed by **Antigravity** and **ChatGPT** (and any future AI assistant).
These rules keep both assistants in sync and prevent overwriting each other's work.

## 1. Golden Rule: One Source of Truth
- **GitHub (`origin`) is the single source of truth.** Never rely on chat memory alone.
- **Always read [`HANDOFF.md`](./HANDOFF.md) first** before making any changes, and pull the latest commits (`git pull`).
- **Always update [`HANDOFF.md`](./HANDOFF.md) last** when you pause or finish a session, then commit and push.

## 2. Turn-Taking / Avoiding Collisions
- **Only one AI works on a task at a time.** Check the `Status` / `Current Owner` block at the top of `HANDOFF.md`.
- **Keep `main` playable at all times.** The user's Windows game includes a built-in 1-click updater (`CloudUpdater`) that pulls from `main` whenever `version.json` increases its `build` number.
  - Never push half-finished or untested code to `main`.
  - If you stop mid-task, commit and push your work to a branch like `wip/v0.5-ps3-layout` and point `HANDOFF.md` to that branch.
  - When a feature is tested and ready for the user, merge it into `main`, bump `version.json`, and push.
- **Never force-push (`git push --force`)** to `main` or delete another assistant's WIP branch without the user asking.
- **Only touch this repository (`Joseph-Juan/rally-of-lebanon`).**

### Parallel work and usage

The player authorizes background Antigravity work and wants uninterrupted use of the laptop. Use the Antigravity CLI for delegation. Do not use desktop automation to contact another agent. No agent needs to be running while the player drives.

- **Codex** owns the plan, physics, integration, Windows/Godot tests, the release decision and the final handoff. Before a large task and at checkpoints, check both Codex usage windows with `get_usage_limits` when available. Keep time and allowance to verify and push a clean checkpoint.
- **Gemini Helium** (`gemini-helium-low` for routine work) handles small, verifiable deliverables such as edge cases for a single test or a draft helper. **Carbon** (`gemini-pro-orchestrator`) reviews harder questions such as which measurement would separate a physics defect from a driver error. Choose one appropriate model per job. A second opinion should add evidence. Avoid duplicating the entire task.
- Start parallel tasks from a named commit. Give each task an owner, a narrow scope and an acceptance test. For example, while Codex builds the v0.12 slalom driver, Helium can draft cone-clearance test cases. Codex should reject any scoring rule that accepts a skipped cone, contact or the wrong alternating side. Use a separate worktree and WIP branch for any independently authorized edits. Keep `main`, `version.json` and `HANDOFF.md` under the integrating owner's control.
- Run `python tools/agy_review.py` to check Gemini quotas without a model request. For a bounded task, pipe an explicit brief into `python tools/agy_review.py --model <Gemini-ID>`, using an exact eligible ID from `agy models`. The helper runs in an empty temporary folder in plan mode. Request a text answer or a proposed patch. Review, apply and test it locally. Never send credentials, private data or unrelated files.
- The helper checks both Gemini windows before and after each request. It skips delegation when either window has 20% or less remaining, when quota data is unavailable or when credit overages are enabled. The three-minute timeout limits waiting time. It cannot guarantee a token budget during a request. Keep jobs small enough to checkpoint. Avoid paid overages and automatic retries. Treat a low Codex allowance as a signal to prioritize verification and handoff. The local `.godot/review-usage.jsonl` contains usage metadata only. No setup is needed to run the game.

## 3. Release & User Experience Rules
- **No technical homework for the user.** The user plays on a Windows laptop using `Play_Rally_Of_Lebanon.bat`, updates in one click inside the game (`Esc` / `Start` → `Install Cloud Update`), and reports feedback in chat. Do not ask them to run git, terminals, or edit files manually.
- **Always bump `version.json`** (`build` integer +1, `version` string e.g. `"v0.5"`, short `title`) when releasing a change to `main`, so the in-game updater offers the update automatically.

## 4. Verification Before Merging to `main`
Run Godot 4 headless checks and make sure they exit `0` and print `=== ALL SIMULATION CHECKS PASSED ===`:

```bash
godot4 --headless --editor --quit --path .
godot4 --headless --audio-driver Dummy --path . --script res://tests/verify_simulation.gd
```

(On the Antigravity VM, Godot is installed at `/home/antigravity/.local/bin/godot4`.)

## 5. Project Tech & Coding Notes
- **Engine:** Godot 4.8 (GDScript), vertical slice in **Zan (Zane), Batroun, Lebanon** (`34.2239721° N, 35.7556438° E`) with a Mitsubishi Lancer Evo.
- **GDScript typing:** Use explicit types when reading untyped `Dictionary` / `Array` values (e.g. `var x: float = float(d["k"])`) to avoid "Cannot infer the type" errors.
- **Headless controller testing:** There is no physical PS3 pad on headless VMs; inject test inputs via `gamepad.test_logical_override` in `tests/verify_simulation.gd`.
- **Versioning rule for controller maps:** Saved user maps (`user://ps3_button_map.json`) use `"__version"` so old incompatible maps can be cleanly ignored after mapper changes.
- **Keep comments & docstrings intact** unless directly tied to your change.

## 6. Key Files Map
| Area | File |
|---|---|
| Version / updater metadata | `version.json` |
| Cloud updater | `scripts/core/cloud_updater.gd` (or under `scripts/core/`) |
| Game loop & wiring | `scripts/core/game_manager.gd` |
| PS3 controller layer | `scripts/core/gamepad_controller.gd` |
| Camera | `scripts/vehicles/rally_camera.gd` |
| Pause menu & button mapper | `scripts/ui/menu_overlay.gd` |
| HUD & control hints | `scripts/ui/hud_controller.gd` |
| Headless verification tests | `tests/verify_simulation.gd` |
| Windows launcher | `Play_Rally_Of_Lebanon.bat` |
