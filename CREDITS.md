# Credits & Attribution

## 3D Vehicle Model
- **Mitsubishi Lancer Evolution** (`assets/cars/lancer_evo.glb`):
  `"Mitsubishi Lancer Evolution 6 | www.vecarz.com"` by **vecarz**
  Source: https://sketchfab.com/3d-models/mitsubishi-lancer-evolution-6-wwwvecarzcom-c3d5dcd8ff724bc88c46760d92fc5188
  Mirrored & optimized in [`cadusr/obd-car-models`](https://github.com/cadusr/obd-car-models) (Draco decompressed via `@gltf-transform/cli` for native Godot 4.8 import; wheels, rotors, tires, and brake calipers rigged for live suspension/steering/spin).
  License: **CC BY 4.0** (https://creativecommons.org/licenses/by/4.0/)

## Real-World Geographic Data
- **Roads, Village Layout & Building Footprints:** © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors (ODbL).
- **Elevation DEM:** [AWS Open Data Terrain Tiles (Terrarium)](https://registry.opendata.aws/terrain-tiles/).
- [Microsoft Global ML Building Footprints](https://github.com/microsoft/GlobalMLBuildingFootprints), February 2026 Lebanon extract, quadkey 122112210. The Zane tile contains 309 filtered satellite estimates converted to local coordinates under [CDLA Permissive 2.0](data/tiles/zan_0_0/CDLA-Permissive-2.0.txt).
- [ESA WorldCover 2021 v200](https://esa-worldcover.org/en/data-access), cropped and resampled for ground cover and forest placement under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). © ESA WorldCover project 2021 / Contains modified Copernicus Sentinel data (2021) processed by ESA WorldCover consortium.

## Landscape materials and visual references
- [Poly Haven](https://polyhaven.com/license) provides the 1K diffuse maps in `assets/landscape/` under CC0. These include [Asphalt 02](https://polyhaven.com/a/asphalt_02), [Gravelly Sand](https://polyhaven.com/a/gravelly_sand), [Aerial Grass Rock](https://polyhaven.com/a/aerial_grass_rock) and the bark from [Pine Tree 01](https://polyhaven.com/a/pine_tree_01).
- Visual references for Zane include [Les Plus Beaux Villages du Liban](https://www.pbvliban.org/village/zane/) and [the village square on Wikimedia Commons](https://commons.wikimedia.org/wiki/File:Zan-square-church-tree.jpg). No reference photographs are bundled.

## Audio
- Physical cylinder excitation (`piston_motion`, blowdown `fuel_ignition`, intake/exhaust valve windows) and damped 1D exhaust waveguide concepts in `scripts/vehicles/car_audio_spec.gd` and `scripts/vehicles/rally_audio.gd` are adapted in original GDScript from Baldan, Lachambre, Delle Monache & Rocchesso (2015) (*"Physically informed car engine sound synthesis for virtual and augmented environments"*) and [`DasEtwas/enginesound`](https://github.com/DasEtwas/enginesound) ([MIT license and copyright notice](licenses/enginesound-MIT.txt)). No Rust code is bundled.
- The Evo uses four processed layers from three [CC0](https://creativecommons.org/publicdomain/zero/1.0/) recordings on Freesound. [Car Starting and Accelerating by jackthemurray](https://freesound.org/people/jackthemurray/sounds/433584/) supplies idle and midrange exhaust. [racing honda.aif by Heigh-hoo](https://freesound.org/people/Heigh-hoo/sounds/33192/) supplies high-load K20A exhaust. [Honda Engine Start and Rev.wav by thepodcastdoctor](https://freesound.org/people/thepodcastdoctor/sounds/487553/) supplies engine texture for the induction layer. These are donor recordings. None is identified as an Evo VIII.
- [The offline builder](tools/bake_evo_audio.py) extracts selected portions, tracks firing phase, filters the audio and blends the loop boundaries. The game ships the resulting 256 KiB [sample bank](assets/audio/evo_i4.bin). We reviewed [godot-engineaudio](https://github.com/vivi512/godot-engineaudio) for its approach to RPM loops. Playback uses the existing RallyAudio mixer and includes no third-party plugin code.
- The data-driven dual `Engine/Induction` + `Exhaust` load-mixing model and camera-perspective filtering follow the architecture described in the [BeamNG.drive Engine Sound Tuning documentation](https://documentation.beamng.com/modding/vehicle/sections/sounds/engine_audio/).

## Engine
- The combined slip and wheel torque calculations in `scripts/vehicles/rally_tire.gd` adapt Dechode's [Godot Advanced Vehicle via hoodedice's Godot 4 port](https://github.com/hoodedice/Godot-Advanced-Vehicle-4.x/blob/b9af3d680d40fb0e9a961886e0a572a19172228f/scripts/WheelSuspension.gd). [MIT license and copyright notice](licenses/Godot-Advanced-Vehicle-MIT.txt). No demo models or sounds are included.
- **Godot Engine 4.8** (https://godotengine.org/) — MIT License.
