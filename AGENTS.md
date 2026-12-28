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
