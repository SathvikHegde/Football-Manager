# Football Manager

A deterministic **C++20** 20 Hz football match simulation engine paired with a dual **2D & 3D Godot 4.8** match viewer via GDExtension, checkpointed mid-match tactical rollback, and a multi-threaded headless calibration harness.

> **Current Status:** **Stage 4.7C / Engine `0.6.0`** (All planned Stages 0–4, 4.5A–4.5C, 4.6A–4.6C, 4.7A–4.7C visual broadcast pipeline, Audit Remediation Phases R1–R4, and Match Engine Realism/Laws/Performance Stages **5A–5E** complete)

---

## Visual Preview

![Golden Hour Stadium Flyover](docs/media/stadium_flyover.png)

| Golden Hour Broadcast (Full Matchday UI) | Night Rain — Behind Goal (Wet SSR & Lens Optics) |
| :---: | :---: |
| ![Golden Hour Broadcast View](docs/media/golden_hour_broadcast.png) | ![Night Rain Behind Goal](docs/media/night_rain_behind_goal.png) |

| Floodlit Night — Goal Pyro & Live Jumbotron | 2-Angle Slow-Mo Replay & `GOAL!` Lower-Third |
| :---: | :---: |
| ![Goal Pyro Celebration](docs/media/goal_pyro_night.png) | ![Goal Replay Net Cam](docs/media/goal_replay_cinema.png) |

| Procedural Kits, 3D Grass Blades & Turf Scuffs | Assistant Referee — Raised Checkered Flag |
| :---: | :---: |
| ![Kits and 3D Grass Close-Up](docs/media/kits_closeup.png) | ![Linesman Raised Flag](docs/media/linesman_officials.png) |

| 2D Classic Tactical View (`F5`) |
| :---: |
| ![2D Classic View](docs/media/classic_2d.png) |

---

## Feature Highlights

- **Cross-OS Deterministic C++20 20 Hz Match Engine (`fm_core` `0.6.0`):** Fixed `0.05 s` tick physics (swept collisions, 3D parabolic ball trajectory, drag, Magnus spin, turf bounce/friction, woodwork rebounds, defender shot blocks), pure IEEE-754 transcendental math (`det_math.hpp`), full core football laws (**offside**, **fouls**, **yellow/red cards**, **free-kick walls**, **penalties**, **aerial duels/headers & wing crossing**, **dynamic stoppage time**, **5-sub / 3-window 7-player bench substitutions**), soft player separation, calibrated logistic xG, 4-layer tactical AI with per-tick spatial cache & `0` steady-state heap allocations in `step_tick()`, and strict PRNG routing via `MatchState::rng`.
- **90+ Checkpoint Mid-Match Tactical Rollback (`CheckpointManager`):** Captures full `MatchState` snapshots every `1,200` ticks (1 match minute, including stoppage time) and supports instant mid-match formation, defensive line, pressing, passing directness, and tempo changes with deterministic re-simulation.
- **Multi-Threaded Calibration CLI (`fm_sim_cli`):** Runs 200-match 8-thread calibration batches in ~8 s (including full Stage 5C/5D laws & stoppage time), exports extended per-match telemetry CSVs (shot zones, goal types, turnover taxonomy, discipline, aerials, subs, stoppage), and validates aggregate targets (`--validate`).
- **Godot 4.8 Forward+ Showcase 3D & 2D Viewer (`godot_client/`):**
  - **AgX Lighting & 5 Weather Presets:** `Crisp Daylight`, `Golden Hour` (diagonal roof-truss & lattice shadows), `Overcast` (drifting fBM cloud shadows), `Floodlit Night`, and `Night Rain` (wet-only SSR, puddles, rain streaks, volumetric fog & Fresnel floodlight cones).
  - **Crisp Optics & Turf Fidelity:** `Medium` / `High` / `Ultra` / `Extreme ("Max")` presets (`MSAA` `0`/`2×`/`4×`, `16×` AF, `1.25×` supersampling on `Max`), stacked **3D grass blade shells** (`0`/`4`/`6`/`9` layers with wind & entity flattening), `1024×512` dynamic persistent **turf-scuff canvas** (slide tackles, cuts, GK dives, ball dents), anamorphic floodlight flares, edge CA, vignette, and sliding **rain-on-lens droplets**.
  - **Two-Tier Procedural Stadium Bowl 2.0:** Curved-corner stands with `512×512` procedural PBR maps, illuminated glass executive skyboxes, cantilevered roof trusses, `2` live corner LED **Jumbotrons**, reactive perimeter LED boards/ribbon, dugouts, tunnel, overhead **Spider-Cam**, bending corner flags, `6,267` arm-raising spectators, empty-seat shells, waving ultras flags, and night camera flashes.
  - **Procedural Kits, Animation & Broadcast FX:** Rest-pose `CUSTOM0`-locked procedural kit patterns (Home stripes, Away diagonal sash, GK chevrons), crest/sponsor/collar/cuffs, captain's armband, `6`-color boots, height/build diversity, `Spine2` back-of-shirt numbers, cloth flutter, `29` clips in `BlendSpace2D`, dynamic team-colored **goal pyro `OmniLight3D` flashes**, wet-turf ball **rooster-tails**, and night **cold breath plumes**.
  - **Live Matchday Direction & Officials:** Visual-only Center Referee, `2` Assistant Referees with raised checkered flags, `6` bibbed warm-up substitutes (`30'–90'`), skippable `3.5 s` pre-match **stadium flyover intro**, **2-angle slow-mo goal replay** (`Tight Follow` + `Behind Goal` net cam) with bokeh DOF and animated **`GOAL!` lower-third card**, **Cinema Broadcast Mode (`H`)**, and full **`F5` `2D Classic`** parity.

### Uncapped Forward+ Performance (`1280×720`, `VSYNC_DISABLED`, Godot `4.8-stable`, Intel Arc 130V)

| Preset | Day | Night | Night Rain | Key Features |
| :--- | :---: | :---: | :---: | :--- |
| **`Medium`** | `5.34 ms` (`187.3 FPS`) | — | — | No grass shells, no lens FX, no MSAA, referee only |
| **`High`** | `9.78 ms` (`102.2 FPS`) | `10.45 ms` (`95.6 FPS`) | — | `2× MSAA`, `4` grass shells, scuffs, cloud shadows, basic lens, full officials |
| **`Ultra`** | `15.46 ms` (`64.7 FPS`) | `14.09 ms` (`71.0 FPS`) | `15.23 ms` (`65.7 FPS`) | `4× MSAA`, `6` grass shells, SSIL, wet-SSR, vol fog, full lens & droplets |
| **`Extreme ("Max")`** | `19.90 ms` (`50.3 FPS`) | `21.52 ms` (`46.5 FPS`) | `22.93 ms` (`43.6 FPS`) | `4× MSAA` + `1.25×` supersampling, `9` grass shells, truss shadows |

---

## Architecture & Documentation

| Document | Status | Scope |
| :--- | :--- | :--- |
| [SPEC.md](SPEC.md) | Completed | Core engine architecture, 4-layer AI model, 93-float wire contract & Stages 0–4 plan |
| [SPEC_3D.md](SPEC_3D.md) | Completed | 3D coordinate parity, procedural shaders, camera rig, skinned rigs, look-ahead animation & stadium (4.5A–4.5C) |
| [SPEC_REMEDIATION.md](SPEC_REMEDIATION.md) | Completed | Audit remediation roadmap (Phases R1–R4) and physical calibration guardrails |
| [SPEC_ULTRA_GFX.md](SPEC_ULTRA_GFX.md) | Completed | Self-contained procedural graphics-maxxing blueprint (Stages 4.6A–4.6C, zero downloads) |
| [SPEC_ULTRA_GFX_2.md](SPEC_ULTRA_GFX_2.md) | Completed | Hyper-polish & next-tier graphics spec (Stages 4.7A–4.7C: grass shells, scars, optics, kits, refs, flyover, 2-angle replay; procedural audio reverted per repo history) |
| [SPEC_MATCH_ENGINE.md](SPEC_MATCH_ENGINE.md) | Completed | Match engine realism, core football laws, calibration & hot-loop performance spec (`fm_core` `0.5.0` → `0.6.0`, Stages 5A–5E) |
| [PROGRESS.md](PROGRESS.md) | Living log | Stage-by-stage completion log, verified commands & calibration benchmarks |
| [godot_client/assets/README_ASSETS.md](godot_client/assets/README_ASSETS.md) | Guide | Drop-in Mixamo/glTF character, animation clip & optional `stadium.glb` asset checklist |

---

## Prerequisites

- **C++20 Compiler:** MSVC (Visual Studio 2022 / 2026), GCC 11+, or Clang 16+
- **CMake:** Version 3.20 or newer
- **Ninja:** Build generator (recommended)
- **Python 3:** Version 3.8+ in system `PATH` (required only when building `fm_gdextension` via `godot-cpp`; not needed when `-DFM_BUILD_GDEXTENSION=OFF`)
- **Git:** Required for submodule management (`gdextension/godot-cpp`)
- **Godot Engine:** Version 4.8+ (to run the 2D/3D Pitch Viewer frontend client)

---

## 1. Setup & Submodules

Clone the repository with submodules:

```bash
git clone --recursive https://github.com/SathvikHegde/Football-Manager.git
cd Football-Manager
```

If already cloned without submodules:

```bash
git submodule update --init --recursive
```

---

## 2. Build Instructions

CMake presets are provided for **Windows**, **Linux**, and **macOS**:

| Platform | Debug Preset | Release Preset |
| :--- | :--- | :--- |
| **Windows (MSVC + Ninja)** | `windows-debug` | `windows-release` |
| **Linux (GCC/Clang + Ninja)** | `linux-debug` | `linux-release` |
| **macOS (Clang + Ninja)** | `macos-debug` | `macos-release` |

### Full Build (Engine + CLI + Tests + GDExtension)

```bash
# Configure (replace <preset> with e.g. windows-release, linux-release, macos-release)
cmake --preset <preset>

# Build all targets (fm_core, fm_batch, fm_tests, fm_sim_cli, fm_gdextension)
cmake --build --preset <preset>
```

On Windows, run from a Visual Studio Developer Command Prompt (or initialize `vcvars64.bat`). The compiled GDExtension library (`fm_gdextension.dll` / `libfm_gdextension.so` / `libfm_gdextension.dylib`) is automatically placed into `godot_client/bin/`.

### Pure C++ Headless Build (No Python / `godot-cpp` Required)

Pass `-DFM_BUILD_GDEXTENSION=OFF` to build only `fm_core`, `fm_batch`, `fm_tests`, and `fm_sim_cli`:

```bash
cmake --preset <preset> -DFM_BUILD_GDEXTENSION=OFF
cmake --build --preset <preset>
```

---

## 3. Running the Verification Test Suite

Run unit, determinism, rollback, and calibration tests via CTest:

```bash
ctest --preset <preset> --output-on-failure
```

*(Note: Release presets execute the full 200-match equal & `+4` lead Stage 4 calibration suite; Debug presets run a 16-match multi-threaded calibration smoke check.)*

---

## 4. Running the Headless Calibration CLI (`fm_sim_cli`)

Run multi-threaded calibration batches or export per-match telemetry CSVs:

```bash
# Equal teams (12 vs 12), 200 matches across 8 threads with target validation
./build/release/cli_harness/fm_sim_cli --matches 200 --threads 8 --home-rating 12 --away-rating 12 --out build/release/report.csv --validate

# +4 attribute lead (16 vs 12)
./build/release/cli_harness/fm_sim_cli --matches 200 --threads 8 --home-rating 16 --away-rating 12 --out build/release/report_lead4.csv --validate
```

### `fm_sim_cli` Flags

| Flag | Description |
| :--- | :--- |
| `--matches <N>` | Number of 90-minute matches to simulate (default: `200`) |
| `--threads <T>` | Number of worker threads (default: `8`) |
| `--home-rating <1..20>` | Home base attribute rating (default: `12`) |
| `--away-rating <1..20>` | Away base attribute rating (default: `12`) |
| `--home-formation <F>` | Home formation (`442`, `433`, `4231`, `352`, `532`) |
| `--away-formation <F>` | Away formation (`442`, `433`, `4231`, `352`, `532`) |
| `--mix-formations` | Rotate all 5 formations across the batch |
| `--seed <uint64>` | Base PRNG seed (default: `3735928559`) |
| `--out <path.csv>` | Write per-match telemetry CSV report |
| `--validate` | Exit with code `1` if aggregate metrics fall outside target calibration bands |
| `<single_seed>` | Legacy single-match summary mode (positional seed argument) |

---

## 5. Running the 3D & 2D Match Viewer (Godot Client)

### Headless Smoke Verification

Verify that GDExtension loads, simulates a full 90-minute match, and exits cleanly:

```bash
godot --headless --path godot_client --quit-after 30
```

### Interactive Match Viewer

```bash
godot --path godot_client
```

### Viewer Controls

| Control | Action |
| :--- | :--- |
| **`Space`** or **Play/Pause Button** | Toggle timeline playback |
| **`Left Arrow`** / **`Right Arrow`** or **⏮ / ⏭ Buttons** | Step back / forward by a single tick |
| **`R`** or **↺ Restart Button** | Reset playback to tick `0` |
| **`1` – `5`** or **Speed Dropdown** | Set playback speed (`1x`, `2x`, `4x`, `8x`, `16x`) |
| **`F1`** / **`F2`** / **`F3`** / **`F4`** / **`F5`** or **Top Bar Buttons** | Switch view (`Broadcast (TV)`, `Tactical 3D`, `Behind Goal`, `Free Orbit`, `2D Classic`) |
| **`V`** | Cycle through camera / view modes |
| **`L`** or **`L IDs` Button** | Toggle 3D jersey numbers and active ball-carrier label |
| **`N`** / **`Shift+N`** or **Weather Button** | Cycle 5 weather presets (`Day`, `Gold`, `Over`, `Night`, `Rain`) |
| **Quality Dropdown (`Med` / `High` / `Ultra` / `Max`)** | Switch graphics tier (persisted in `user://graphics_prefs.cfg`) |
| **`G`** or **`G Rep` Button** | Toggle auto 2-angle slow-mo goal replay |
| **`H`** or **`H TV` Button** | Toggle Cinema Broadcast Mode (compact scorebug only) |
| **`Intro` Button** | Toggle skippable pre-match `3.5 s` stadium flyover intro (any key/click skips) |
| **`Esc`** | Exit Cinema Mode or abort active goal replay |
| **`0'` / `HT` / `60'` / `75'` Quick Jump Buttons** | Jump to kickoff, half-time, minute 60, or minute 75 |
| **Scrub Slider (`HSlider`)** | Click or drag to scrub across the full dynamic match duration (including stoppage time) |
| **Tactical Rollback Panel (`Apply & Resim`)** | Edit team formation, defensive line, & pressing at current tick and re-simulate |
| **Free Orbit (`F4`) Camera** | **`W`/`A`/`S`/`D`** to pan, **Right Mouse Drag** to orbit, **Scroll Wheel** to zoom |

---

## License

Licensed under the [MIT License](LICENSE).
