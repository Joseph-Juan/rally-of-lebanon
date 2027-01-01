# Rally of Lebanon — Zan (Batroun)

A standalone **Godot 4.8** driving & rally game foundation built on **real-world geographic data** of **Zan (Zane), Batroun, Lebanon** (`34.2239721° N, 35.7556438° E`), featuring a custom-simulated **Mitsubishi Lancer Evolution VIII (Group N4)** rally car.

Built as a modular **Lebanon Driving Platform**:
- **Rally Stage Mode** (`SS1 — Zane Village Sprint`, ~2.16 km descending 160m from `669m` to `509m` ASL straight through Zane village square).
- **Free Roam Mode** (Forza-style open Zan road network with 62 real OpenStreetMap road segments, instant Time-of-Day cycling, and graphics quality presets).

---

## Quick Start & 1-Click Cloud Updates

1. Download **Godot 4.8 (standard build)** from [godotengine.org](https://godotengine.org/download/) and unzip it in your `Downloads` folder.
2. Unzip this project once, then double-click **`Play_Rally_Of_Lebanon.bat`** on Windows to launch **straight into the game** *(no editor UI needed — or import `project.godot` in Godot and click Play `▶`)*.
3. **Never download ZIPs again:** Whenever a new version is pushed, the game alerts you automatically on launch—just press **`Esc`** (or PS3 **`Start`**) → **`Install Cloud Update`**!

> Uses the **`gl_compatibility`** renderer (OpenGL 3 / WebGL-compatible) so it runs smoothly on most laptops and integrated GPUs while keeping crisp PBR tarmac, shadows, fog, and Mediterranean lighting.

---

## Handling trial

Open the pause menu with **Start** or **Esc**. Press **Test car** to cycle between the Evo VIII (AWD), Hatch 1.6 (FWD) and Coupe 2.4 (RWD). Choose **Test Circuit**, **Restart SS1** or **Switch to Free Roam** to drive the selected car. **Resume Driving** keeps the current car. Best times and ghosts are separate for each prototype.

All three use the same Evo body for now. Traction control defaults on and can be switched off in the menu. The foot brake regulates each wheel separately. The handbrake can lock the rear wheels. See the [development plan](ROADMAP.md) for the driving tests, measurements and goals.

**Brake and tire feedback.** ABS appears beside the RPM reading while pressure is reduced. F3 shows applied brake torque and the percentage of pressure cut, left then right on each axle. Front tire scrub gives a higher sound and lighter buzz. Rear slip gives a lower growl and deeper rumble. ABS adds short pulses. Vibration can be turned off from Start / Esc.

In v0.11 the front wheels respond sooner when you ease off deep countersteer. Try the Evo at Cedar Field, then unwind the stick as the car straightens. Holding opposite lock too long can still send the car into a slide the other way. All three cars use the same steering update on Zane, where the road surface and camera motion are smoother.

## Testing the engine and gearbox

- **Launch the Evo.** At rest on Cedar Field, hold L2, squeeze R2, then release L2. With traction control on, the automatic clutch feeds in power. With it off, a hard launch can spin the tires. No clutch button is needed.
- **Listen for the gears.** Power pauses during an upshift. The engine blips on downshifts, and the gearbox refuses a lower gear if it would push the engine past redline.
- **Compare throttle response.** In the Evo, lift briefly and get back on R2, then try again after a longer coast. A spinning turbo rebuilds boost faster. The hatch and coupe have naturally aspirated engines.
- **Press F3 for details.** Clutch percentage shows engagement. Slip in rpm is the difference between the engine and gearbox input speeds. Negative clutch torque means the wheels are driving the engine. Turbo percentage shows spool, while the boost gauge shows intake pressure.

## Testing grip and suspension

- **Tire wear** starts on. Choose **Start / Esc → Tire Wear** under Traction Control to switch it off for all three cars. Your choice is saved. OFF pauses tread loss and removes the grip and heat-capacity effects of wear. Tires still heat up, cool down and change pressure. Switching back on restores the previous tread condition. Starting a fresh run resets the tires.

- **Adaptive racing line** is available on the Zane stage and Cedar Field lap. Green means go, amber means lift and red means brake. The speed above the road is a guide for the approaching section. It updates with speed, route curvature and estimated tire grip. The player controls all braking and steering. Turn the line off in the pause menu.
- **Next test** cycles air and road temperature presets. Then enter **Test Circuit** or **Bump Test**. New runs and resets start each tire at air temperature. Zane uses the mild preset. Cold tires warm with use. Sustained scrubbing or wheelspin can overheat a tire, and gentle driving allows it to cool.
- **Bump Test** starts on a dedicated Cedar Field lane. Compare two speeds over the same bumps. Watch peak vertical acceleration and peak suspension compression. Hold Select or press R to repeat.
- **Wheel display** shows signed RPM, tread temperature, pressure, remaining tread and spring compression for each wheel. AIR means the wheel is off the road. It appears at Cedar Field and with F3 telemetry on Zane. Brake continuously from above 100 km/h to a stop to measure 100–0 distance on the test field.
- **L2/R2** on the GUO HUA Windows pad show raw and adjusted percentages while paused. Squeeze slowly and watch the count of different readings seen since connection. This is a sample count of distinct values, not the hardware's rated resolution. To adjust one, hold it at your preferred halfway point, leave the other released and choose **Hold L2 or R2 halfway, then press here** with ×. Repeat for the other trigger. Each saved midpoint maps to 50% and retains full range. **Reset L2 and R2 to linear** undoes both.

## Cedar Field test circuit

For a handling drill, open **Start / Esc**, select a test car and choose **Slalom** or **Double Lane Change**. Start around 60 km/h. The usual racing line gives way to a close-up cone map. The time between the START and TIME boards determines your average speed. Straighten the car and pass through EXIT to confirm the score. Hold Select or press R to try again. Session bests are separate for each drill, car, climate and traction control setting.

- **Slalom** spans 600 ft (182.88 m). Pass the first orange cone on either side, then alternate for all seven. Teal dots show which side to aim for. A touch anywhere on the car invalidates the run.
- **Double Lane Change** has nine pairs of cones. Drive through the center lane, move left for the middle three pairs, then come back to center. Stay between each pair.
- **Tire load** shows how the load shifts forward under braking and to the outside in a turn. Press F3 to see tire flex in millimeters, left then right on each axle. The tires and springs share each bump. F3 also shows camber relative to the road and torque transferred across the front, center and rear differentials in Nm.

Drive across the start line for a timed lap of the 1.74 km loop. Follow the red route on the minimap. Yellow marks the bump lane. Missing checkpoints or leaving the pavement can invalidate a lap. Best laps are separate by drivetrain and test climate for this session. Hold Select or press R to return to the grid.

- **Launch** — Hold L2 firmly at rest on the straight, add R2 to build revs, then release L2. The timer shows your result when you reach 100 km/h. Traction control limits wheelspin.
- **Cornering** — Take the first left to the circular pad. Follow the teal ring in either direction at a radius of 58–62 m and gradually increase speed. The highest three-second average lateral g stays on screen until reset. Cutting across the circle or leaving the band restarts the three-second window.
- **Recovery** — With the rear-drive coupe and traction control off, feed in throttle on the pad to start a slide. Ease off and steer into the slide, then unwind as the car straightens. There is now more steering travel when you countersteer at speed. See the [handling measurements](ROADMAP.md) for the braking, suspension and skid pad results.
- **Pedals** — On the tested GUO HUA Windows controller, the pause menu displays raw L2 and R2 percentages. The circuit shows gas and brake commands for the selected layout.

### Controller implementation

SDL reports the tested GUO HUA triggers as buttons, but its 49-byte USB report also includes pressure bytes 18 and 19. For one matching controller, the game builds [a small reader](tools/GuoHuaTriggers.cs) locally with the Windows .NET Framework compiler. It reads the controller and passes only the trigger pair through a local pipe. It exits with the game. If unavailable, the game uses the standard bindings. See [SDL's PS3 report handling](https://github.com/libsdl-org/SDL/blob/main/src/joystick/hidapi/SDL_hidapi_ps3.c) and [Windows HID device access](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-getrawinputdeviceinfow).

Developers can rebuild `data/test_airfield.json` with `python tools/bake_airfield.py` and Shapely 2.1+. The surface and collision share the same triangles.

## Controls

**Your Layout** is the default. Move the left stick to steer and the right stick to look around. Release the right stick to center the camera. Use **Layout** in the pause menu to cycle through all four presets.

### Set up your PS3 controller

If v0.5 setup is stuck on × or □, press **Esc** to leave setup and open the pause menu with **Esc** if needed. Choose **Install Cloud Update**. On Windows the launcher supplies a dedicated profile for the 19-button GUO HUA PS3 GamePad. Setup checks for held buttons as well as quick taps. If setup already finished with skipped buttons, reopen it from the pause menu.

Setup opens automatically the first time the game detects a controller without a compatible saved map. If you used v0.4, map your controller once more. Press and hold each control until the prompt turns green, then release it. Move each stick fully in the direction shown. The game learns the opposite direction automatically.

After the last step, choose **Resume Driving**. The game saves the map for all four layouts in `user://ps3_button_map.json`. To repeat setup, press **Esc** or **Start** and choose **Map / Fix PS3 Controller Buttons (30s)**. During setup, **Tab** skips a step, **Esc** cancels and **Backspace** restores automatic mapping. If a button still feels wrong, check **Pad** and **Last Input** in the pause menu.

| Action | Keyboard | **Your Layout (default)** | GT6 Default | GT6 Triggers (`×/□` Shift) | GT6 Bumpers (`L1/R1` Shift) |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Steer | `A` / `D` or `Left` / `Right` | **Left stick** / D-pad | Left Stick / D-pad | Left Stick / D-pad | Left Stick / D-pad |
| Rotate camera | — | **Right stick** | — | — | — |
| Accelerate | `W` / `Up` | **R2** | **`×` (Cross)** / R-Stick Up | **`R2`** (analog) / R-Stick Up | **`R2`** (analog) / R-Stick Up |
| Brake | `S` / `Down` *(auto-rev at 0)* | **L2** | **`□` (Square)** / R-Stick Down | **`L2`** (analog) / R-Stick Down | **`L2`** (analog) / R-Stick Down |
| Handbrake | `Space` | **□ Square** | **`○` (Circle)** | **`○` (Circle)** | **`○` (Circle)** |
| Reverse (hold) | `S` / `Down` | △ Triangle | **`△` (Triangle)** | **`△` (Triangle)** | **`△` (Triangle)** |
| Shift Up / Down | `E` / `Q` | R1 / L1 | **`R2` / `L2`** | **`×` / `□`** | **`R1` / `L1`** |
| Rear View (Look Back) | `B` (hold) | Hold ○ Circle | **`L1`** (hold) | **`L1`** (hold) | **`R3`** (hold) |
| High / Low Beams | `H` | R3 click | **`R1`** | **`R1`** | **`L3`** |
| Change Camera View | `C` | × Cross or tap Select | **Tap `Select`** | **Tap `Select`** | **Tap `Select`** |
| Reset Car to Road | `R` | Hold Select (0.5s) | **Hold `Select` (0.5s)** | **Hold `Select` (0.5s)** | **Hold `Select` (0.5s)** |
| Switch Mode (Rally ↔ Free Roam) | `M` | Start menu | `Start` Menu | `Start` Menu | `Start` Menu |
| Cycle Time of Day | `T` | D-pad Up | `R3` | `R3` | `D-pad Up` |
| Cycle Graphics Quality | `F1` | Start menu | `Start` Menu | `Start` Menu | `Start` Menu |
| Toggle Telemetry Overlay | `F3` | — | — | — | — |
| Toggle Audio Mute | `V` | D-pad Down | `L3` | `L3` | `D-pad Down` |
| Pause / Settings Menu | `Esc` | Start (○ to close) | **`Start`** *(or `○` to close)* | **`Start`** | **`Start`** |

L3 (left stick click) has no driving action in Your Layout. Setup includes it for the GT6 presets.

---

## What's Inside

### Real-World Zane Tile (`data/tiles/zan_0_0/`)
The game loads prebuilt local data. Scenery follows the available maps, with estimated details where coverage is incomplete.
- **Elevation:** Real **AWS Terrarium DEM** (`zoom 13`), **`331 × 331`** heightmap (`369.6m – 727.0m` ASL, Zane village center at `583.0m` ASL).
- The **62 OpenStreetMap roads** share a continuous tarmac mesh at junctions. Visible pavement and tire collision use the same triangles. Gravel shoulders, bank skirts and 19 guardrail runs follow the joined surface.
- **Stage SS1:** `2157m` along real OSM `way 103145387`, with `12` auto-generated co-driver pacenotes from real road curvature, start/finish gantries, sector splits, best-time persistence (`user://zan_ss1_physics2_car%d_best.json`), and ghost replay.
- The **362 buildings** use 53 OpenStreetMap footprints and 309 satellite estimates from Microsoft. Facades, roof shapes and some heights are inferred. The square also includes these landmarks.
  - **Church of Saint John the Baptist** (limestone nave, belfry bell tower, brass bell, cross)
  - **Centuries-Old Oak Tree**
  - **Traditional 1860 Triple-Arch Stone House**
  - **Bilingual Village Sign** (`ZANE زان — 580m • BATROUN`)
- **Woodland** follows 10 m ESA WorldCover cells. The full tile contains 23,046 new pine and broadleaf trees alongside the existing groves, cypresses and shrubs. Species and individual positions are estimates. Graphics quality controls how many trees appear.

### Real 3D Mitsubishi Lancer Evolution (Group N4 Rally Spec)
- **3D Model (`assets/cars/lancer_evo.glb`):** Real **Mitsubishi Lancer Evolution VI (Tommi Mäkinen Edition)** (`CC BY 4.0`, see [CREDITS.md](CREDITS.md)) with interior Recaro seats, hood vents, white rally wheels, red Brembo calipers, working headlights, and dynamic brake lights — rigged with live steering, spinning, and suspension travel! *(Procedural `Evo8MeshBuilder` remains as fallback.)*
- **Data-driven `CarSpec`** (`scripts/vehicles/car_spec.gd`) so adding future cars (Evo VIII, Rally2, Rally4, etc.) only requires a new config + `.glb` model.
- **Custom 120 Hz raycast suspension** (`scripts/vehicles/rally_vehicle.gd`): anti-roll bars, bump/rebound damping, hill-hold start braking, combined-slip tires with individual wheel inertia and load sensitivity, per-surface grip (`tarmac` / `shoulder` / `dirt`), **4G63T turbocharger spool (1.45 bar)**, 5-speed close-ratio rally gearbox, rear-biased **AWD (48/52)**, hydraulic handbrake hairpin breakaway, dust particles, and anti-lag exhaust pops.
- **Warm Procedural Audio** (`scripts/vehicles/rally_audio.gd`): 44.1 kHz 2-pole low-pass filtered **4G63T exhaust synth** (eliminates high-RPM sine whine), soft blow-off valve flutter (`stu-tu-tu`) on throttle lift from boost, deep muffled backfire thumps, band-passed tire scrub noise, gravel rumble, and instant **`V` Mute**.

---

## Project Architecture

```text
rally-of-lebanon/
├── project.godot                    # Godot 4.8 config (gl_compatibility, 120 Hz physics, Input Map)
├── tools/
│   ├── fetch_zan_map.py             # Reusable OSM + AWS Terrarium DEM downloader
│   └── build_zan_tile.py            # Tile builder (heightmap, roads, pacenotes, buildings, foliage)
├── data/tiles/zan_0_0/              # Zane JSON, elevation, road meshes, cover and woodland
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

For developers rebuilding the current Zane tile, run the following after `tools/fetch_zan_map.py` and `tools/build_zan_tile.py`. These offline steps use NumPy, SciPy, Shapely 2.1+ and Pillow. Run them in order so roads, houses and woodland stay in sync.

```bash
python3 tools/bake_road_mesh.py
python3 tools/enrich_zan_buildings.py
python3 tools/fetch_zan_cover.py
python3 tools/bake_woodland.py
```

The four additional scripts currently target Zane. To prepare the base data for another bounding box in Lebanon, use the original two tools.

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

# Flat handling checks and full SS1 drives with each car
godot4 --headless --audio-driver Dummy --path . --fixed-fps 120 --script res://tests/verify_handling.gd
godot4 --headless --audio-driver Dummy --path . --fixed-fps 120 --script res://tests/verify_recovery.gd
godot4 --headless --audio-driver Dummy --path . --fixed-fps 55 --script res://tests/verify_camera.gd
godot4 --headless --audio-driver Dummy --path . --fixed-fps 120 --script res://tests/verify_stage_drive.gd
godot4 --headless --audio-driver Dummy --path . --fixed-fps 120 --script res://tests/verify_airfield.gd
godot4 --headless --audio-driver Dummy --path . --fixed-fps 120 --script res://tests/verify_bumps.gd
godot4 --headless --audio-driver Dummy --path . --fixed-fps 120 --script res://tests/verify_suspension.gd
godot4 --headless --audio-driver Dummy --path . --fixed-fps 120 --script res://tests/verify_powertrain.gd
godot4 --headless --audio-driver Dummy --path . --fixed-fps 120 --script res://tests/verify_braking.gd -- --trace
godot4 --headless --path . --fixed-fps 120 --script res://tests/verify_tires.gd
godot4 --headless --path . --script res://tests/verify_racing_line.gd
godot4 --headless --path . --fixed-fps 120 --script res://tests/measure_evo.gd
godot4 --headless --path . --fixed-fps 120 --script res://tests/measure_turn_one.gd
godot4 --headless --path . --fixed-fps 120 --script res://tests/verify_trials.gd
godot4 --headless --path . --fixed-fps 120 --script res://tests/measure_maneuvers.gd

# Automated OpenGL3 screenshot capture (Linux + Xvfb)
xvfb-run -a -s "-screen 0 1280x720x24" godot4 --rendering-driver opengl3 --audio-driver Dummy --path . --script res://tests/capture_screenshots.gd
```

---

## Attribution & Data Sources
- See [CREDITS.md](CREDITS.md) for the Microsoft building data, ESA WorldCover attribution, Poly Haven materials and licenses.
- Map roads, land features & building footprints: © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors.
- Elevation DEM: [AWS Open Data Terrain Tiles (Terrarium)](https://registry.opendata.aws/terrain-tiles/).
- Engine: [Godot Engine 4.8](https://godotengine.org/) (MIT).
