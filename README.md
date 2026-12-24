# Football Manager

A deterministic **C++20** 20 Hz football match simulation engine paired with a dual **2D & 3D Godot 4.7** match viewer via GDExtension, checkpointed mid-match tactical rollback, and a multi-threaded headless calibration harness.

> **Current Status:** **Stage 4.5C / Engine `0.5.0`** (All planned Stages 0–4, 4.5A–4.5C, and Audit Remediation Phases R1–R4 complete)

---

## Visual Preview

| Broadcast (Daylight) | Behind Goal (Floodlit Evening) |
| :---: | :---: |
| ![Broadcast Daylight View](docs/media/broadcast_day.png) | ![Behind Goal Evening View](docs/media/behind_goal_evening.png) |

| Free Orbit Stadium Bowl | Goal Celebration Focus |
| :---: | :---: |
| ![Free Orbit Stadium Bowl](docs/media/stadium_orbit.png) | ![Goal Celebration Focus](docs/media/goal_celebration.png) |

---

## Feature Highlights

- **Cross-OS Deterministic C++20 20 Hz Match Engine (`fm_core` `0.5.0`):** Fixed `0.05 s` tick physics (swept collisions, 3D parabolic ball trajectory, drag, Magnus spin, turf bounce/friction, woodwork rebounds), pure IEEE-754 transcendental math (`det_math.hpp`), 4-layer tactical AI (`TeamPhase`, dynamic anchors, utility scoring, goalkeeper angle-bisector positioning & save evaluation), and strict PRNG routing via `MatchState::rng`.
- **90-Checkpoint Mid-Match Tactical Rollback (`CheckpointManager`):** Captures full `MatchState` snapshots every `1,200` ticks (1 match minute) and supports instant mid-match formation, defensive line, and pressing changes with deterministic re-simulation.
- **Multi-Threaded Calibration CLI (`fm_sim_cli`):** Runs 200-match 8-thread calibration batches in ~6 seconds, outputs per-match telemetry CSVs, and validates aggregate targets (`--validate`).
- **Dual 2D / 3D Godot 4.7 Viewer (`godot_client/`):** Real-time interpolated playback (`1x`–`16x`), 5 camera/view modes (`Broadcast`, `Tactical 3D`, `Behind Goal`, `Free Orbit`, `2D Classic`), procedural pitch & goal-net shaders, per-instance kit shader, look-ahead `AnimationDirector` driving skinned Mixamo character rigs, procedural 4-stand stadium bowl with corner floodlights, `3,069`-spectator single-draw-call `MultiMeshInstance3D` crowd with `crowd_excitement` cheer shader, Daylight ↔ Floodlit Evening toggle, toggleable 3D player labels, and brief goal celebration camera focus.

---

## Architecture & Documentation

| Document | Status | Scope |
| :--- | :--- | :--- |
| [SPEC.md](SPEC.md) | Completed | Core engine architecture, 4-layer AI model, 93-float wire contract & Stages 0–4 plan |
| [SPEC_3D.md](SPEC_3D.md) | Completed | 3D coordinate parity, procedural shaders, camera rig, skinned rigs, look-ahead animation & stadium (4.5A–4.5C) |
| [SPEC_REMEDIATION.md](SPEC_REMEDIATION.md) | Completed | Audit remediation roadmap (Phases R1–R4) and physical calibration guardrails |
| [SPEC_ULTRA_GFX.md](SPEC_ULTRA_GFX.md) | Completed | Self-contained procedural graphics-maxxing blueprint (Stages 4.6A–4.6C, zero downloads) |
| [SPEC_ULTRA_GFX_2.md](SPEC_ULTRA_GFX_2.md) | Planned | Hyper-polish & next-tier graphics spec (Stages 4.7A–4.7C: grass shells, scars, optics, kits, refs, audio) |
| [PROGRESS.md](PROGRESS.md) | Living log | Stage-by-stage completion log, verified commands & calibration benchmarks |
| [godot_client/assets/README_ASSETS.md](godot_client/assets/README_ASSETS.md) | Guide | Drop-in Mixamo/glTF character, animation clip & optional `stadium.glb` asset checklist |

---

## Prerequisites

- **C++20 Compiler:** MSVC (Visual Studio 2022 / 2026), GCC 11+, or Clang 16+
- **CMake:** Version 3.20 or newer
- **Ninja:** Build generator (recommended)
- **Python 3:** Version 3.8+ in system `PATH` (required only when building `fm_gdextension` via `godot-cpp`; not needed when `-DFM_BUILD_GDEXTENSION=OFF`)
- **Git:** Required for submodule management (`gdextension/godot-cpp`)
- **Godot Engine:** Version 4.7+ (to run the 2D/3D Pitch Viewer frontend client)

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
| **`N`** or **`N Eve` / `N Day` Button** | Toggle Daylight / Floodlit Evening stadium lighting |
| **`0'` / `HT` / `60'` / `75'` Quick Jump Buttons** | Jump to kickoff, half-time, minute 60, or minute 75 |
| **Scrub Slider (`HSlider`)** | Click or drag to scrub across all `108,000` frames |
| **Tactical Rollback Panel (`Apply & Resim`)** | Edit team formation, defensive line, & pressing at current tick and re-simulate |
| **Free Orbit (`F4`) Camera** | **`W`/`A`/`S`/`D`** to pan, **Right Mouse Drag** to orbit, **Scroll Wheel** to zoom |

---

## License

Licensed under the [MIT License](LICENSE).
