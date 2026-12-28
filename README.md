# Rally of Lebanon — Zan (Batroun)

A standalone **Godot 4.8** driving & rally game foundation built on **real-world geographic data** of **Zan (Zane), Batroun, Lebanon** (`34.2239721° N, 35.7556438° E`), featuring a custom-simulated **Mitsubishi Lancer Evolution VIII (Group N4)** rally car.

Built as a modular **Lebanon Driving Platform**:
- **Rally Stage Mode** (`SS1 — Zane Village Sprint`, ~2.16 km descending 160m from `669m` to `509m` ASL straight through Zane village square).
- **Free Roam Mode** (Forza-style open Zan road network with 62 real OpenStreetMap road segments, instant Time-of-Day cycling, and graphics quality presets).

---

## Quick Start & 1-Click Cloud Updates (v0.3)

1. Download **Godot 4.8 (standard build)** from [godotengine.org](https://godotengine.org/download/) and unzip it in your `Downloads` folder.
2. Unzip this project once, then double-click **`Play_Rally_Of_Lebanon.bat`** on Windows to launch **straight into the game** *(no editor UI needed — or import `project.godot` in Godot and click Play `▶`)*.
3. **Never download ZIPs again:** Whenever a new version is pushed, the game alerts you automatically on launch—just press **`Esc`** (or PS3 **`Start`**) → **`Install Cloud Update`**!

> Uses the **`gl_compatibility`** renderer (OpenGL 3 / WebGL-compatible) so it runs smoothly on most laptops and integrated GPUs while keeping crisp PBR tarmac, shadows, fog, and Mediterranean lighting.

---

## Controls

| Action | Keyboard | PS3 Triggers (default) | PS3 Classic (`Esc` / `Start` Menu) |
| :--- | :--- | :--- | :--- |
| Accelerate | `W` / `Up` | `R2` (analog) | `×` (or `R2`) |
| Brake / Reverse | `S` / `Down` | `L2` (analog) | `□` (or `L2`) |
| Steer | `A` / `D` or `Left` / `Right` | Left Stick / D-pad | Left Stick / D-pad |
| Hydraulic Handbrake | `Space` | `○` (Circle) | `○` (Circle) |
| Shift Up / Down (Manual) | `E` / `Q` | `R1` / `L1` | `R1` / `L1` |
| Cycle Camera | `C` | `△` (Triangle) | `△` (Triangle) |
| Reset Car to Road | `R` | `Select` | `Select` |
| Switch Mode (Rally ↔ Free Roam) | `M` | `D-pad Down` | `D-pad Down` |
| Cycle Time of Day | `T` | `D-pad Up` | `D-pad Up` |
| Cycle Graphics Quality | `F1` | — (`Start` Menu) | — (`Start` Menu) |
| Toggle Telemetry Overlay | `F3` | — | — |
| Toggle Audio Mute | `V` | `L3` (click Left Stick) | `L3` (click Left Stick) |
| Pause / Settings Menu | `Esc` | `Start` | `Start` |

> **Windows DualShock 3 Tip:** Windows 10/11 does not include a built-in XInput driver for raw USB PS3 controllers. If Godot doesn't detect your DualShock 3 when plugged in, install **[DsHidMini](https://github.com/nefarius/DsHidMini)** (free/open-source) in **XInput** or **DS4Windows** mode—analog triggers, Left Stick steering, and vibration will then work automatically! If you're using a basic driver without analog `R2`/`L2` triggers, press `Start` and switch **PS3 Layout** to **`PS3 Classic (× / □)`**.

---

## What's Inside (v0.2)

### Real-World Zane Tile (`data/tiles/zan_0_0/`)
Generated automatically by `tools/fetch_zan_map.py` and `tools/build_zan_tile.py`:
- **Elevation:** Real **AWS Terrarium DEM** (`zoom 13`), **`331 × 331`** heightmap (`369.6m – 727.0m` ASL, Zane village center at `583.0m` ASL).
- **Roads:** `62` smoothed **OpenStreetMap** driveable roads with carved roadbeds and **exact triangle-plane clearance verification** (`max(terrain - asphalt) = -0.380m` across all 62 roads & 5 lateral offsets — zero ground poking through asphalt!). Includes tarmac ribbons, dusty tan shoulders, embankment skirts, and **`14` solid W-beam guardrail runs** with deflect `StaticBody3D` collision walls.
- **Stage SS1:** `2157m` along real OSM `way 103145387`, with `12` auto-generated co-driver pacenotes from real road curvature, start/finish gantries, sector splits, best-time persistence (`user://zan_ss1_best.json`), and ghost replay.
- **Buildings & Landmarks:** `86` Lebanese limestone structures (`53` real OSM footprints + `33` village-center stone houses), plus Zane's hero square landmarks:
  - **Church of Saint John the Baptist** (limestone nave, belfry bell tower, brass bell, cross)
  - **Centuries-Old Oak Tree**
  - **Traditional 1860 Triple-Arch Stone House**
  - **Bilingual Village Sign** (`ZANE زان — 580m • BATROUN`)
- **Foliage:** `920` GPU-instanced organic 3-lobe Mediterranean trees (`olive`, `oak`, `cypress`) + `600` shrubs scaled by graphics preset.

### Real 3D Mitsubishi Lancer Evolution (Group N4 Rally Spec)
- **3D Model (`assets/cars/lancer_evo.glb`):** Real **Mitsubishi Lancer Evolution VI (Tommi Mäkinen Edition)** (`CC BY 4.0`, see [CREDITS.md](CREDITS.md)) with interior Recaro seats, hood vents, white rally wheels, red Brembo calipers, working headlights, and dynamic brake lights — rigged with live steering, spinning, and suspension travel! *(Procedural `Evo8MeshBuilder` remains as fallback.)*
- **Data-driven `CarSpec`** (`scripts/vehicles/car_spec.gd`) so adding future cars (Evo VIII, Rally2, Rally4, etc.) only requires a new config + `.glb` model.
- **Custom 120 Hz raycast suspension** (`scripts/vehicles/rally_vehicle.gd`): anti-roll bars, bump/rebound damping, hill-hold start braking, simplified Pacejka combined-slip tire model with friction ellipse, per-surface grip (`tarmac` / `shoulder` / `dirt`), **4G63T turbocharger spool (1.45 bar)**, 5-speed close-ratio rally gearbox, rear-biased **AWD (44/56)**, hydraulic handbrake hairpin breakaway, dust particles, and anti-lag exhaust pops.
- **Warm Procedural Audio** (`scripts/vehicles/rally_audio.gd`): 44.1 kHz 2-pole low-pass filtered **4G63T exhaust synth** (eliminates high-RPM sine whine), soft blow-off valve flutter (`stu-tu-tu`) on throttle lift from boost, deep muffled backfire thumps, band-passed tire scrub noise, gravel rumble, and instant **`V` Mute**.

---

## Project Architecture

```text
rally-of-lebanon/
├── project.godot                    # Godot 4.8 config (gl_compatibility, 120 Hz physics, Input Map)
├── tools/
│   ├── fetch_zan_map.py             # Reusable OSM + AWS Terrarium DEM downloader
│   └── build_zan_tile.py            # Tile builder (heightmap, roads, pacenotes, buildings, foliage)
├── data/tiles/zan_0_0/              # Pre-built real-world Zan tile (JSON + float32 heightmap.bin)
├── scenes/
│   ├── main.tscn
│   └── ui/hud.tscn
├── scripts/
│   ├── core/                        # GameManager (Rally/Free Roam/Ghost), PacenoteSystem
│   ├── world/                       # ProceduralTextures, SkyAndLighting, ZanWorldBuilder
│   ├── vehicles/                    # CarSpec, RallyVehicle, Evo8MeshBuilder, RallyCamera, RallyAudio
│   └── ui/                          # HUDController (incl. live OSM minimap), MenuOverlay
└── tests/
    ├── verify_simulation.gd         # Headless physics & world integrity test suite
    └── capture_screenshots.gd       # Xvfb OpenGL3 automated screenshot QA
```

---

## Expanding to More of Lebanon (Batroun, Tannourine, Jbeil, Faraya…)

The GIS pipeline is reusable for any bounding box in Lebanon:

```bash
python3 tools/fetch_zan_map.py \
  --tile batroun_1_0 \
  --lat 34.2553 --lon 35.6580 \
  --west 35.645 --south 34.244 --east 35.671 --north 34.266

python3 tools/build_zan_tile.py --tile batroun_1_0
```

That outputs a matching tile into `data/tiles/batroun_1_0/` using the exact same `1:1` meter coordinate system (`+X` East, `+Y` Up, `+Z` South).

---

## Running Automated Verification

```bash
# Headless physics, mesh-normal, launch, handbrake & mode test suite
godot4 --headless --audio-driver Dummy --path . --script res://tests/verify_simulation.gd

# Automated OpenGL3 screenshot capture (Linux + Xvfb)
xvfb-run -a -s "-screen 0 1280x720x24" godot4 --rendering-driver opengl3 --audio-driver Dummy --path . --script res://tests/capture_screenshots.gd
```

---

## Attribution & Data Sources
- Map roads, land features & building footprints: © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors.
- Elevation DEM: [AWS Open Data Terrain Tiles (Terrarium)](https://registry.opendata.aws/terrain-tiles/).
- Engine: [Godot Engine 4.8](https://godotengine.org/) (MIT).
