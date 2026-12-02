# Football Manager Clone: Audit Remediation & Engine Hardening Specification (`SPEC_REMEDIATION.md`)

## 1. Purpose, Baseline & Strict Engineering Rules

This document specifies **Phases R1 through R4**: a structured remediation pass fixing confirmed visual, animation, performance, bridge, build-hygiene, physics, and AI/calibration defects discovered in a full codebase audit of the **Stage 4.5B (`v0.4.0-stage4`)** baseline.

### Strict Rules for the Coding LLM
1. **Strict Phase Gating (One Phase Per Session):** Execute **R1**, then **R2**, then **R3**, then **R4** in exact order. Do not mix phases in a single session.
2. **Zero Simulation Changes in R1 and R2:** Phases R1 and R2 must **not** change physics, AI, RNG consumption, `MatchState` layout, or tick outputs in `core/`. All existing `ctest` suites and Stage 4 `fm_sim_cli` numbers must remain **100% byte-identical** after R1 and R2.
3. **Preserve Strict Determinism:** All simulation randomness must remain strictly routed through `MatchState::rng`. Never introduce `std::rand()`, system clocks, unordered-container iteration, or thread-dependent ordering into `core/`.
4. **No Physical Cheating During R4 Recalibration:** When recalibrating in Phase R4 after fixing physics/GK/AI bugs in Phase R3, **obey the Physical Guardrails Table in Section 5.2**. Do not inflate shot scatter back to `> 0.30 rad`, inflate GK dive speed above `8.5 m/s`, or re-introduce 3x asymmetric pass-claim radii to force CSV numbers.
5. **Respect Local Toolchain:** Read `PROGRESS.md` and `CMakePresets.json` for exact MSVC `vcvars64.bat`, Python, CMake preset, and Godot 4.7.2 console executable paths before running verification commands.
6. **Zero Compiler Warnings & Zero Godot Errors:** Every phase must compile with `/W4 /WX` (or `-Wall -Wextra -Wpedantic -Werror`) and pass `godot --headless --path godot_client --quit-after 30` with exit code `0` and zero script, shader, or orphan-node errors.
7. **Update `PROGRESS.md`:** Append a concise summary and verification log to `PROGRESS.md` upon completing each phase.

---

## 2. Phase R1: Client Visual, Animation, Shader & HUD Performance Fixes

**Scope:** `godot_client/` only. **Zero changes to `core/`, `gdextension/`, `cli_harness/`, or `tests/`.**

### R1.1 Fix O(N) Per-Tick Event Scan in `MatchHUD`
* **File:** `godot_client/scripts/match_hud.gd`
* **Defect:** `update_hud(tick, hud_state)` re-iterates `all_events` from index `0` on every single tick, rebuilding hundreds of BBCode strings and reassigning `event_log.text` even when zero new events occurred.
* **Required Fix:**
  1. Replace full-array rescanning with stateful incremental tracking:
     * `var next_event_idx: int = 0`
     * Running counters: `shots_h`, `shots_a`, `passes_h`, `passes_a`, `saves_h`, `saves_a`
     * Ring/tail array `var visible_major_lines: PackedStringArray = []` (capped at `MAX_LOG_LINES = 45`)
  2. In `setup_events(events)`: reset `next_event_idx = 0`, all counters to `0`, `visible_major_lines.clear()`, `last_rendered_tick = -1`, and `event_log.text = ""`.
  3. In `update_hud(tick, hud_state)`:
     * If `tick < last_rendered_tick` (backward scrub, restart, or rollback), reset counters, `visible_major_lines`, and `next_event_idx = 0`, then advance forward cleanly up to `tick`.
     * Advance `while next_event_idx < all_events.size()` while `int(all_events[next_event_idx].get("tick", 0)) <= tick`, updating counters and appending formatted BBCode strings to `visible_major_lines` only for `MAJOR_EVENT_TYPES`.
     * Track `var log_dirty: bool` and `var stats_dirty: bool`.
     * Only update `stats_label.text` if `stats_dirty` (or reset occurred), and only slice `visible_major_lines` to the last `45` entries and assign `event_log.text = "\n".join(visible_major_lines)` when `log_dirty` (or reset occurred).

### R1.2 Fix 2D Classic Vertical Mirroring & Responsive Centering
* **File:** `godot_client/scripts/pitch_renderer.gd`
* **Defect:** `to_screen(sim_x, sim_y)` maps `+sim_y` downward (Godot 2D `+Y` is down), whereas 3D Broadcast maps `(x_sim, z_sim, -y_sim)` so `+sim_y` is the far/top touchline. Toggling `F1` $\leftrightarrow$ `F5` mirrors the entire pitch vertically. Also `pitch_center` and `meter_scale` are hardcoded for `1280x720`.
* **Required Fix:**
  1. Change `to_screen(sim_x, sim_y)` to:
     ```gdscript
     func to_screen(sim_x: float, sim_y: float) -> Vector2:
         return pitch_center + Vector2(sim_x * meter_scale, -sim_y * meter_scale)
     ```
  2. Update `_draw_players()` facing direction vector to match negated Y:
     ```gdscript
     var dir := Vector2(cos(facing), -sin(facing))
     ```
  3. Verify corner arcs in `_draw_boundary_lines()` after Y-flip so all 4 arcs curve **inside** the pitch rectangle:
     * `to_screen(-HALF_LENGTH, +HALF_WIDTH)` is top-left on screen $\to$ arc angles `0.0` to `0.5 * PI`.
     * `to_screen(-HALF_LENGTH, -HALF_WIDTH)` is bottom-left on screen $\to$ arc angles `1.5 * PI` to `2.0 * PI`.
     * `to_screen(+HALF_LENGTH, +HALF_WIDTH)` is top-right on screen $\to$ arc angles `0.5 * PI` to `PI`.
     * `to_screen(+HALF_LENGTH, -HALF_WIDTH)` is bottom-right on screen $\to$ arc angles `PI` to `1.5 * PI`.
  4. Verify penalty arcs (`home_pen_spot` and `away_pen_spot`) remain symmetric across the horizontal centerline.
  5. Compute `pitch_center` and `meter_scale` dynamically from the viewport rect (leaving `350 px` on the right for `TacticalPanel`/`EventPanel`, `92 px` on top for `TopBar` + `ScoreboardBar`, and `64 px` on bottom for `BottomBar`) on `_ready()` and `get_viewport().size_changed`.

### R1.3 Fix Ball Roll Freezing at 8x / 16x Speed
* **File:** `godot_client/scripts/pitch_renderer_3d.gd`
* **Defect:** Line `if has_prev_ball and not p_discontinuous and abs(p_tick - last_ball_tick) <= 2:` evaluates `false` on every rendered frame at `8x` (~2.7 ticks/frame) and `16x` (~5.3 ticks/frame), freezing ball rotation.
* **Required Fix:**
  1. Remove the `abs(p_tick - last_ball_tick) <= 2` condition; rely on `has_prev_ball and not p_discontinuous` and `dist > 0.0005 and dist <= 6.0` (which already guards against kickoff/set-piece teleports).
  2. Dampen visual roll rate modestly when ball is airborne (`p_ball_pos.z > 0.25`) so lobbed balls don't visually spin as if gripping the turf, while keeping full `dist / BALL_RADIUS` rolling on the ground.

### R1.4 Fix `AnimationDirector` Off-by-One GK Dive Side, False Scrub Resets, Throw-In Kicks & Own-Goal Celebrations
* **Files:** `godot_client/scripts/animation_director.gd`, `godot_client/scripts/match_playback_controller.gd`, `godot_client/scripts/pitch_renderer_3d.gd`
* **Defects:**
  1. **Frame index off-by-one + Post-save GK dive lookup:** In `fm_core`, `frames_[k]` stores `state.tick == k + 1`. Calling `bridge.get_frame_data(evt_tick)` reads `state.tick == evt_tick + 1` (one tick *after* the save already snapped the ball to the GK or parried it!). On caught saves, `ball.y ≈ gk.y`, forcing `dot_val >= 0` (`GK_Dive_Right`) nearly every time.
  2. **False scrub reset at 16x speed:** `abs(current_tick - last_processed_tick) > 10` trips during normal `16x` playback on any 35 ms frame hitch, aborting animations and skipping events.
  3. **Throw-in kick animation:** `rules.cpp` currently emits `EventType::Pass` on the same tick as `ThrowIn` completion (`ball.z == 1.4m` near touchline), causing a foot-kick animation on a throw-in.
  4. **Own-goal celebration:** `Goal` event currently carries `ball.last_touch_slot`; on an own goal, the conceding defender and their teammates celebrate.
* **Required Fixes:**
  1. **Exact Frame Index Helper:** Add helper `_event_tick_to_frame_index(evt_tick: int) -> int` returning `maxi(0, evt_tick - 1)`. Use `maxi(0, evt_tick - 1)` when aligning playback frame `t_floor` with `trigger_tick`, OR consistently keep `trigger_tick` in 0-based frame index space (`evt_frame = maxi(0, evt_tick - 1)`).
  2. **Pre-Impact GK Dive Direction (`_resolve_gk_dive_side`):** Sample the ball and GK positions **2 ticks before impact** (`sample_idx = maxi(0, evt_tick - 3)` in 0-based frame indices, with fallback to `evt_tick - 2` if `ball_owner != -1`) so the ball is still in flight approaching the goal plane! Compute `(ball_3d - gk_pos_3d).dot(gk_right)` from that pre-impact frame.
  3. **Explicit Discontinuity Handling:** Pass explicit `is_discontinuous` from `MatchPlaybackController` (true on scrub, jump, restart, rollback, view-mode snap, or `current_tick < last_processed_tick`; false during normal forward `_process` ticks regardless of `16x` delta). Remove the `abs(current_tick - last_processed_tick) > 10` heuristic from `process_tick()`.
  4. **Throw-In Pass Filter (R1 defensive guard before R3 core fix):** In `load_events_packed`, before creating a `&"Pass"` trigger, check `bridge.get_frame_data(maxi(0, evt_tick - 1))`: if the ball elevation `frame[3] > 1.1` and `abs(location.y) >= 33.0` (a throw-in release), skip firing the foot-kick `&"Pass"` one-shot (or map to `&"GK_Throw"` if available).
  5. **Own-Goal Celebration Guard (R1 defensive guard before R3 core fix):** On `EVT_GOAL`, determine the true scoring team from `location.x` and half (`is_first_half = (evt_tick <= 54000)`, `home_scored = (location.x > 0.0) == is_first_half`). If `(primary_slot < 11) != home_scored`, it is an own goal: do **not** celebrate on `primary_slot`; instead, pick the scoring team's closest outfield player to `location` (from `bridge.get_frame_data(maxi(0, evt_tick - 1))`) as the celebration center!

### R1.5 Harden `player_kit.gdshader` & `PlayerVisual3D` Asset / Mirroring Pipeline
* **Files:** `godot_client/shaders/player_kit.gdshader`, `godot_client/scripts/player_visual_3d.gd`
* **Defects:**
  1. `player_kit.gdshader` samples `normal_tex` whenever `use_textures == true`, even when `normal_tex` is unassigned.
  2. `_extract_shared_materials` assumes all 5 body meshes share `Ch38_Shirt`'s single texture atlas and hardcodes `Ch38_*` / `mixamorig5_*` names, breaking generic `footballer.glb` drop-ins.
  3. `_mirror_animation_x` flips `(qx, -qy, -qz, qw)` directly in bone-local space without conjugating by bone rest poses, twisting Mixamo Left/Right limbs on `GK_Dive_Left`.
  4. Dead no-op branch on `clip_name == "Walk"` in `_build_shared_animation_library`.
* **Required Fixes:**
  1. **`player_kit.gdshader`:** Add `uniform bool has_normal_tex = false;` and guard `NORMAL_MAP = texture(normal_tex, UV).rgb; NORMAL_MAP_DEPTH = 0.85;` behind `if (has_normal_tex)`. Set `has_normal_tex` accurately in `player_visual_3d.gd`.
  2. **Per-Texture Material Caching (`player_visual_3d.gd`):** Cache shared `ShaderMaterial`s keyed by `(albedo_tex, normal_tex)` (so meshes sharing the same atlas share 1 material, while meshes with distinct textures—e.g. `Ch38_Body` vs `Ch38_Shirt` vs `Ch38_Shoes`—keep their own texture!).
  3. **Generic Mesh & Bone Name Matching:**
     * Replace exact `Ch38_*` dictionary lookups with case-insensitive substring classification (`"shirt"`/`"jersey"`/`"torso"` $\to 0$, `"short"` $\to 1$, `"sock"` $\to 2$, `"body"`/`"skin"`/`"head"`/`"arm"`/`"leg"` $\to 3$, `"shoe"`/`"boot"`/`"cleat"` $\to 4$, `"hair"` $\to$ hair mat, `"lash"` $\to$ lash mat). If a generic single-mesh `.glb` has none of those names, keep its original albedo texture modulated gently by `kit_primary` rather than painting skin bright blue.
     * In `_build_procedural_celebrate(sk)` and `_sanitize_animation`, resolve bones by suffix/substring matching (`"Hips"`, `"Spine2"`, `"LeftArm"`, `"RightArm"`, `"LeftForeArm"`, `"RightForeArm"`) rather than hardcoding `"mixamorig5_"` prefix.
  4. **Exact Rest-Pose Skeleton-Space Mirroring in `_mirror_animation_x(src, sk)`:**
     Pass `sk: Skeleton3D` into `_mirror_animation_x`. For each `TYPE_ROTATION_3D` bone track mapping source bone `i` to mirrored target bone `j` (swapping `"Left"` $\leftrightarrow$ `"Right"`, or `j = i` for center bones):
     * Let `L_i_rest = sk.get_bone_rest(i).basis.orthonormalized()`, `G_i_rest = sk.get_bone_global_rest(i).basis.orthonormalized()`.
     * Let `L_j_rest = sk.get_bone_rest(j).basis.orthonormalized()`, `G_j_rest = sk.get_bone_global_rest(j).basis.orthonormalized()`.
     * For each key quaternion `q_pose`:
       1. `L_i_pose = Basis(q_pose)`
       2. Local rest-relative delta: `dL_i = L_i_rest.inverse() * L_i_pose`
       3. Convert delta to global skeleton space: `D_global = G_i_rest * dL_i * G_i_rest.inverse()`
       4. Mirror global rotation across YZ plane (`x -> -x`):
          `var q_g := D_global.get_rotation_quaternion()`
          `var D_mir := Basis(Quaternion(q_g.x, -q_g.y, -q_g.z, q_g.w))`
       5. Express mirrored delta back in target bone `j`'s local rest frame:
          `dL_j = G_j_rest.inverse() * D_mir * G_j_rest`
       6. Target local pose: `L_j_pose = (L_j_rest * dL_j).orthonormalized()`
       7. Insert `L_j_pose.get_rotation_quaternion()`.
     * Verify mathematically that feeding rest pose `q_pose = L_i_rest.get_rotation_quaternion()` outputs `L_j_rest.get_rotation_quaternion()` with error `< 1e-4`.
  5. Remove the dead `if clip_name == "Walk" ...: pass` branch.

### R1.6 Fix Responsive UI Anchoring in `main.tscn`
* **File:** `godot_client/scenes/main.tscn`
* **Defect:** `ScoreboardBar`, `TacticalPanel`, and `EventPanel` use fixed pixel offsets (`offset_left = 930.0`, `offset_right = 1260.0`) instead of anchors, breaking layout on any resolution other than `1280x720`.
* **Required Fix:**
  * Anchor `TacticalPanel` to Top-Right (`anchor_left = 1.0`, `anchor_right = 1.0`, `offset_left = -350.0`, `offset_right = -20.0`, `offset_top = 46.0`, `offset_bottom = 310.0`).
  * Anchor `EventPanel` to Right vertical stretch (`anchor_left = 1.0`, `anchor_right = 1.0`, `anchor_top = 0.0`, `anchor_bottom = 1.0`, `offset_left = -350.0`, `offset_right = -20.0`, `offset_top = 318.0`, `offset_bottom = -64.0`).
  * Anchor `ScoreboardBar` to Top horizontal stretch left of the right panel (`anchor_left = 0.0`, `anchor_right = 1.0`, `offset_left = 20.0`, `offset_right = -365.0`, `offset_top = 46.0`, `offset_bottom = 86.0`).

### Phase R1 Definition of Done (DoD)
* `git diff core/ gdextension/ cli_harness/ tests/` is empty.
* `ctest --preset windows-release` passes `100%`.
* Godot headless smoke test (`--headless --path godot_client --quit-after 30`) exits `0` with zero script/shader warnings or errors.
* Automated headless verification script asserts:
  1. `PitchRenderer.to_screen(10.0, 20.0).y < PitchRenderer.to_screen(10.0, -20.0).y` (2D matches 3D `+Y_sim` at top).
  2. `BallMesh.basis` rotates continuously across ticks at `8x` and `16x` playback speeds.
  3. `AnimationDirector` fires both `&"GK_Dive_Left"` and `&"GK_Dive_Right"` across a multi-seed scan (not biased to Right on caught saves) and never triggers `&"Pass"` on throw-ins.
  4. `_mirror_animation_x` maps rest pose to rest pose within `< 1e-4` quaternion distance.
  5. `MatchHUD.update_hud` performs O(1) incremental updates without rebuilding `event_log.text` on no-event ticks.

---

## 3. Phase R2: GDExtension Cleanup, Build Portability, Repo Hygiene & CI

**Scope:** `gdextension/`, `CMakeLists.txt`, `CMakePresets.json`, `core/CMakeLists.txt` (empty stub removal only), `cli_harness/`, `tests/`, `.github/`, `README.md`, `LICENSE`. **Zero changes to `core/` simulation logic or results.**

### R2.1 Optimize & Deduplicate `MatchEngineBridge`
* **Files:** `gdextension/include/match_engine_bridge.hpp`, `gdextension/src/match_engine_bridge.cpp`
* **Required Fixes:**
  1. **`get_frame_data(int tick)`:** Replace the 93-iteration `arr.set(...)` loop with:
     ```cpp
     std::memcpy(arr.ptrw(), span.data(), fm::FLOATS_PER_FRAME * sizeof(float));
     ```
     (include `<cstring>`). Keep zero-initialized return for out-of-range `tick`.
  2. **Deduplicate `rollback_and_resimulate(int target_tick)`:** Remove the duplicated checkpoint lookup, history replay, and `make_tactical_change_event()` helper from `match_engine_bridge.cpp`. Instead, build `home_cfg`/`away_cfg` only when `home_edit.active`/`away_edit.active`, and delegate directly to `simulator_.rollback_and_resimulate(current_state_, recording_, checkpoint_mgr_, clamped_tick, home_ptr, away_ptr, fm::Pitch::TICKS_FULL_TIME)`!
     * *Careful:* Verify that when `edit.has_full_extras == false`, `passing_directness` and `tempo` from the active state at `target_tick` are preserved (either inspect `recording_` / rewind or add an overload taking optional partial-edit structs in `MatchSimulator` if needed, without altering simulation behavior).
  3. **Clarify `get_team_tactics`:** Add `Dictionary get_team_tactics_at_tick(int tick, int team_id) const` reading from `recording_.get_frame_meta(tick)` so callers aren't misled by `get_team_tactics()` returning Full-Time state.

### R2.2 CMake Portability, Optional GDExtension Flag & Empty Stub Cleanup
* **Files:** `CMakeLists.txt`, `CMakePresets.json`, `core/CMakeLists.txt`, `gdextension/SConstruct`
* **Required Fixes:**
  1. Add `option(FM_BUILD_GDEXTENSION "Build Godot 4 GDExtension dynamic library" ON)` to root `CMakeLists.txt` and wrap `add_subdirectory(gdextension)` in `if(FM_BUILD_GDEXTENSION AND EXISTS ...)`.
  2. Add strict FP contraction control on GCC/Clang (`-ffp-contract=off`) and `/fp:precise` on MSVC in `core/CMakeLists.txt` to prevent Debug vs. Release FMA divergence.
  3. Add `linux-debug`, `linux-release`, `macos-debug`, and `macos-release` configure/build/test presets to `CMakePresets.json` (using Ninja, setting `FM_BUILD_GDEXTENSION` default `ON`).
  4. Remove the 6 empty no-op stub files from `core/src/` (`engine/version.cpp`, `engine/pitch.cpp`, `math/curves.cpp`, `math/rng.cpp`, `model/match_state.cpp`, `model/player.cpp`) and remove them from `core/CMakeLists.txt`.
  5. Remove the broken/unmaintained `gdextension/SConstruct` (`Glob("../core/src/**/*.cpp")` does not recurse in SCons) OR fix it to explicitly glob `../core/src/*/*.cpp`. Prefer removing it if CMake is the sole supported build system, and note the change in `PROGRESS.md`.

### R2.3 Deduplicate Batch Calibration Runner & Fix Test Smells
* **Files:** `cli_harness/CMakeLists.txt`, `tests/CMakeLists.txt`, `tests/test_calibration.cpp`, `tests/test_rules.cpp`, `tests/test_framework.hpp`
* **Required Fixes:**
  1. Extract `batch_runner.hpp` / `batch_runner.cpp` into a small static library target `fm_batch` (in `cli_harness/CMakeLists.txt` or a shared target) linked by both `fm_sim_cli` and `fm_tests`. Refactor `tests/test_calibration.cpp` to call `fm::cli::run_headless_batch()` and `fm::cli::check_calibration_targets()` instead of duplicating `splitmix_seed`, `run_parallel_matches`, and `summarize_batch`.
  2. In `tests/test_rules.cpp`, add `state.play_state = fm::PlayState::OpenPlay;` to `"Match Rules - Goal Detection"` (so Phase R3 can safely remove the `Kickoff` goal-detection loophole in `rules.cpp`).
  3. In `tests/test_framework.hpp`, remove the silent no-op `#define SECTION(name)` macro (so nobody accidentally writes Catch2 `SECTION` blocks expecting re-execution isolation).

### R2.4 Update `README.md`, Add `LICENSE` & Add GitHub Actions CI
* **Files:** `README.md`, `LICENSE`, `.github/workflows/ci.yml`
* **Required Fixes:**
  1. **Rewrite `README.md`:**
     * Add a concise project overview, current status (**Stage 4.5B**), feature highlights (deterministic C++20 20 Hz match engine, 90-checkpoint mid-match tactical rollback, multi-threaded 200-match calibration CLI, dual 2D/3D Godot 4.7 viewer with skinned character rigs & look-ahead animations), and a placeholder banner section for a 3D screenshot/GIF.
     * Add an Architecture table linking directly to `SPEC.md`, `SPEC_3D.md`, `SPEC_REMEDIATION.md`, and `PROGRESS.md`.
     * Fix `<repository-url>` to `https://github.com/SathvikHegde/Football-Manager.git`.
     * Update Python prerequisite from `3.4+` to `3.8+`.
     * Document Windows, Linux, and macOS CMake presets, plus `-DFM_BUILD_GDEXTENSION=OFF` for pure C++ headless builds.
     * Update playback controls table (`1–5` for `1x–16x`, `F1–F5` & `V` camera modes, `0'`/`HT`/`60'`/`75'` quick jumps, Tactical Rollback panel, Free Orbit WASD/RMB/Scroll) and `fm_sim_cli` batch calibration flags (`--matches`, `--threads`, `--home-rating`, `--away-rating`, `--out`, `--validate`).
  2. **Add `LICENSE`:** Add a standard MIT `LICENSE` file (copyright Sathvik Hegde, 2026) unless the user specifies another license.
  3. **Add `.github/workflows/ci.yml`:**
     * Trigger on `push` and `pull_request`.
     * Matrix: `windows-latest` (MSVC + Ninja) and `ubuntu-latest` (GCC + Ninja), building with `-DFM_BUILD_GDEXTENSION=OFF` in Release (and Debug on Ubuntu), running `ctest --output-on-failure` and a smoke run of `fm_sim_cli --matches 16 --threads 4`.

### Phase R2 Definition of Done (DoD)
* `ctest --preset windows-release` and `ctest --preset windows-debug` pass `100%` with zero compiler warnings.
* Configuring with `-DFM_BUILD_GDEXTENSION=OFF` builds `fm_core`, `fm_tests`, and `fm_sim_cli` cleanly with zero Python/`godot-cpp` dependency.
* `fm_sim_cli.exe --matches 200 --threads 8 --home-rating 12 --away-rating 12 --validate` and `--home-rating 16 --away-rating 12 --validate` produce outputs **byte-identical** to the Stage 4.5B baseline.
* Godot headless smoke test exits `0` with zero errors.

---

## 4. Phase R3: Core Engine Physics, Rules & AI Realism Overhaul (`core/` v0.5.0)

**Scope:** `core/`, plus corresponding read-only enum/event updates in `gdextension/`, `godot_client/`, and `tests/`.
*(Note: This phase intentionally changes simulation trajectories; Phase R4 immediately recalibrates and locks in the new Stage 4 statistical baselines.)*

### R3.1 Standardize Frame-Tick Alignment & New Event Types
* **Files:** `core/include/fm/model/match_event.hpp`, `core/src/engine/match_simulator.cpp`, `core/src/engine/match_stats.cpp`, `gdextension/src/match_engine_bridge.cpp`, `godot_client/scripts/animation_director.gd`, `godot_client/scripts/match_hud.gd`
* **Required Fixes:**
  1. **Append New `EventType` Values (Preserve `0..17` Indices):**
     ```cpp
     enum class EventType : uint8_t {
         Kickoff = 0, Pass = 1, PassComplete = 2, PassIntercepted = 3, Dribble = 4, TackleWon = 5,
         Shot = 6, ShotOnTarget = 7, Save = 8, Goal = 9, OutTouchline = 10, OutGoalLine = 11,
         Corner = 12, GoalKick = 13, ThrowIn = 14, HalfTime = 15, FullTime = 16, TacticalChange = 17,
         OwnGoal = 18, ShotBlocked = 19, RestartRelease = 20, WoodworkHit = 21
     };
     ```
  2. **Consistent Tick Indexing:** Document explicitly in `match_recording.hpp` that during a match, frame index `idx` (`0..107999`) represents the state at the end of `state.tick == idx + 1`. Update `run_sandbox_demo()` to increment `state.tick++` *before* `add_frame` (or keep `test_physics.cpp` aligned) so sandbox and match modes agree on frame/tick convention.
  3. **Separate Set-Piece Restarts from Open-Play Passes (`rules.cpp`):**
     * On `ThrowIn` execution, emit `EventType::RestartRelease` (with `primary_slot = taker_slot`, `secondary_slot = best_target`, `xg_value = 1.0f` for throw-in / `0.0f` for kick) instead of `EventType::Pass`.
     * On `Kickoff`, `Corner`, and `GoalKick` execution, emit `EventType::Pass` (since they are kicked) or `EventType::RestartRelease` (and update `match_stats.cpp` so open-play pass accuracy isn't artificially inflated by uncontested kickoffs/throw-ins, while `animation_director.gd` plays `&"Pass"` for kicked restarts and `&"GK_Throw"` / neutral throw pose for throw-ins).
  4. **Emit `ShotBlocked` Instead of `TackleWon` (`match_simulator.cpp`):** Outfield defender shot blocks emit `EventType::ShotBlocked` (not `TackleWon`), avoiding false slide-tackle animations and skewed tackle statistics.
  5. **Proper Own-Goal Attribution (`rules.cpp`):**
     * When a goal is detected, check `const bool is_own_goal = (ball.last_touch_team >= 0 && ball.last_touch_team != (home_scored ? 0 : 1));`.
     * If `is_own_goal`, emit `EventType::OwnGoal` with `primary_slot = ball.last_touch_slot`, `secondary_slot = state.shot_shooter_slot` (or `-1`).
     * Update `match_engine_bridge.cpp`, `match_hud.gd`, and `animation_director.gd` to format `"OWN GOAL by ..."` and celebrate only on the **scoring team**, never the conceding team.
  6. **Remove `PlayState::Kickoff` Goal Loophole (`rules.cpp`):** Restrict goal detection strictly to `state.play_state == PlayState::OpenPlay`.
  7. **Emit `OutTouchline` / `OutGoalLine` (`rules.cpp`):** Emit `OutTouchline` immediately before `ThrowIn` and `OutGoalLine` immediately before `Corner`/`GoalKick` so every `EventType` is genuinely wired (and keep `MAJOR_EVENT_TYPES` in `match_hud.gd` excluding them to avoid log spam).

### R3.2 Swept Ball Collisions: Goal Line, Goalposts/Crossbar, Shot Blocks & Interceptions
* **Files:** `core/include/fm/model/match_state.hpp`, `core/include/fm/engine/rules.hpp`, `core/src/engine/rules.cpp`, `core/src/engine/ball_physics.cpp`, `core/src/engine/match_simulator.cpp`
* **Required Fixes:**
  1. **Track `prev_position` in `BallState`:** Store `Vec3 prev_position{0.0f, 0.0f, 0.0f};` inside `BallState` (updated at start of `BallPhysics::step`, reset on teleports/restarts, included in defaulted `operator==`).
  2. **Swept Goal-Line & Woodwork (Post/Crossbar) Collision:**
     * In `MatchSimulator::step_tick()`, immediately after `BallPhysics::step` (while `play_state == OpenPlay`), check if the segment `ball.prev_position -> ball.position` crosses `|x| = Pitch::HALF_LENGTH`:
       * Compute exact crossing parameter `t = (goal_x - prev.x) / (curr.x - prev.x) in [0, 1]`.
       * Evaluate exact plane crossing point `(y_cross, z_cross)`.
       * **Woodwork Hit:** Let post radius `R_wood = 0.06f + 0.11f = 0.17f` (post + ball radius). If:
         * Left/Right Post: `std::abs(std::abs(y_cross) - Pitch::HALF_GOAL_WIDTH) <= R_wood && z_cross <= Pitch::GOAL_HEIGHT + R_wood`, OR
         * Crossbar: `std::abs(z_cross - Pitch::GOAL_HEIGHT) <= R_wood && std::abs(y_cross) <= Pitch::HALF_GOAL_WIDTH + R_wood`
         Then reflect the ball cleanly back onto the pitch (`x = goal_x - sign(goal_x) * 0.20f`, invert `vx` with restitution `0.62f`, add slight realistic y/z deflection), clear `shot_active`, and emit `EventType::WoodworkHit`!
       * **Goal Check (moved/aligned with swept crossing):** In `MatchRules::evaluate()`, evaluate goals using the exact swept `(y_cross, z_cross)` when crossing `|x| = HALF_LENGTH` so dipping shots that passed *over* the crossbar at `x = 52.5` can never falsely score at `x = 53.8`.
  3. **Swept Segment Interception & Shot Blocking (`match_simulator.cpp`):**
     * Compute closest point on 2D segment `prev_ball_2d -> curr_ball_2d` to each defender's `position`, along with interpolated height `z_closest = lerp(prev.z, curr.z, t_seg)`.
     * Use `z_closest` and segment distance for both defender shot blocking (`r ≈ 0.55–0.75m`, `z < 1.85m`) and loose-ball / pass interception claims so `24–35 m/s` balls cannot teleport through defenders.
     * Replace the extreme asymmetric claim radii (`1.20–1.62m` receiver vs. `0.20–0.72m` interceptor) with physically grounded radii:
       * Intended receiver: `0.90f + 0.25f * norm(dribbling)` (`0.90–1.15 m`)
       * Open loose ball: `0.85f + 0.20f * norm(dribbling)` (`0.85–1.05 m`)
       * Opponent interception: `0.60f + 0.35f * norm(tackling)` (`0.60–0.95 m`, scaled slightly down when ball speed `> 18 m/s` so crisp drilled passes are harder to cleanly trap than slow passes).
  4. **Wire Lightweight Spin / Magnus Physics (`ball_physics.cpp` + `execution.cpp`):**
     * In `BallPhysics::step()`: when airborne (`ball.position.z > 0.05f`), apply `a_magnus = C_MAGNUS * cross(ball.spin_rad_s, ball.velocity)` (`C_MAGNUS ≈ 0.0012f`), and decay `spin_rad_s` each tick (`* 0.992f` in air, `* 0.80f` on bounce).
     * Add subtle curl spin (`spin_rad_s.z`) on curved finesse shots and corners in `execution.cpp` / `rules.cpp`.

### R3.3 Fix Set-Piece Exclusion & Kickoff Taker Selection
* **Files:** `core/src/engine/match_simulator.cpp`, `core/src/engine/rules.cpp`
* **Required Fixes:**
  1. **Kickoff Taker (`rules.cpp`):** Select the first player on `kicking_team` with `role == RoleId::Forward` (falling back to slot `9`/`20`) instead of hardcoding slot `9`/`20` (which is a winger in `4-2-3-1`).
  2. **Opponent-Only Exclusion Zones (`match_simulator.cpp`):**
     * `Kickoff`: Everyone in own half; **opponents only** outside `9.15m` center circle.
     * `Corner` / `GoalKick`: **Opponents only** outside `9.15m` from `restart_spot` (teammates may come short up to `3.5m` for short corners / short goal kicks!).
     * `ThrowIn`: **Opponents only** outside `2.5m` from `restart_spot`; teammates may come within `4.0m` for realistic short throw-ins.

### R3.4 Wire Dead Tactical Systems (`TeamPhase`, `tempo`, `Shield`) & Fix Goalkeeper Double-Counting
* **Files:** `core/include/fm/model/match_state.hpp`, `core/src/engine/match_simulator.cpp`, `core/src/ai/tactical_anchors.cpp`, `core/src/ai/utility_ai.cpp`, `core/src/ai/goalkeeper_ai.cpp`, `core/src/ai/execution.cpp`
* **Required Fixes:**
  1. **Consume `TeamPhase` in Layers 2 & 3:**
     * Store `home_phase` and `away_phase` from `AI::classify_phase(state, 0/1)` (no more `(void)` discard!) and pass `TeamPhase` into `compute_dynamic_anchor` and `evaluate_agent_utility`:
       * `AttackingTransition`: boost `Forward Run` utility (`+0.14`) and forward pass progression weight (`+0.10`) for faster counter-attacks.
       * `DefensiveTransition`: boost pressing utility by `+0.12 * pressing_intensity` (counter-pressing / gegenpress) and shift out-of-possession anchors more urgently toward ball.
  2. **Wire `tactics.tempo`:**
     * Higher `tempo` (`0.0 -> 1.0`):
       * Reduces `Shield`/hold utility (`-0.12 * (tempo - 0.5f)`).
       * Reduces first-touch auto-dribble carry duration / increases `Pass` & `Shoot` urgency.
       * Slightly increases pass speed (`0.92 + 0.16 * tempo`) at the cost of a small accuracy/stamina tradeoff (`+12%` stamina drain at `tempo = 1.0`, `±8%` pass dispersion).
  3. **Upgrade `ActionType::Shield`:**
     * When shielding, rotate `player.facing_rad` toward the vector **away** from the nearest defender (placing body between opponent and ball) and apply a `-0.18` modifier to opponent tackle success probability in `match_simulator.cpp` while shielding.
  4. **Fix Goalkeeper Telepathy & Double-Counting (`goalkeeper_ai.cpp`):**
     * Add `uint32_t shot_fired_tick{0};` and `Vec2 shot_gk_start_pos{0.0f, 0.0f};` to `MatchState` (recorded when a shot is struck in `execution.cpp`).
     * **Reaction Delay:** In `update_goalkeeper_position()`, compute `elapsed_s = (state.tick - state.shot_fired_tick) * Pitch::DT` and `t_react = 0.25f - 0.12f * gk.attrs.norm(gk.attrs.positioning)`. Do **not** steer the GK toward `shot_target_pos.y` until `elapsed_s >= t_react`!
     * **Eliminate Double-Counting in `compute_save_margin()`:** Measure `d_dive` from `state.shot_gk_start_pos` (where the GK was when the shot was struck, **not** after already running for 0.7s!) using total `t_flight = d_shot / shot_speed` (no `* 1.08f` inflation), with physically believable parameters:
       * `standing_arm_span = 1.05f + 0.20f * norm(positioning)` (`1.05–1.25 m`)
       * `dive_speed = 4.5f + 3.5f * norm(acceleration)` (`4.5–8.0 m/s`)
       * `reach = standing_arm_span + std::max(0.0f, t_flight - t_react) * dive_speed`
  5. **Restore Realistic Shot Execution (`execution.cpp`):**
     * Replace the `0.62 rad` (`35.5°`) shot dispersion and `7.6 m/s` vertical scatter with physically plausible shooting mechanics (`sigma_theta_base ∈ [0.16, 0.26] rad`, `sigma_vz_base ∈ [1.6, 3.2] m/s`, realistic pressure/angle/stamina penalties).
     * Restore tackle success formula closer to `SPEC.md` (`0.50 + 0.45 * norm(tackling) - 0.40 * norm(dribbling)` clamped to `[0.10, 0.90]`) so attribute edges matter without turning `+4` leads into deterministic 94% steals.

### R3.5 True Cross-OS Floating-Point Determinism (Windows == Linux == macOS)
* **Files:** `core/include/fm/math/det_math.hpp` (new), `core/include/fm/math/rng.hpp`, `core/src/ai/execution.cpp`, `core/src/ai/goalkeeper_ai.cpp`, `core/src/ai/utility_ai.cpp`, `core/src/engine/match_simulator.cpp`, `core/src/engine/player_kinematics.cpp`, `core/src/engine/rules.cpp`, `core/CMakeLists.txt`, `tests/test_determinism.cpp`
* **Defect:** Standard library transcendentals (`std::sin`, `std::cos`, `std::atan2`, `std::log`, `std::hypot`) are not guaranteed bit-identical across MSVC UCRT, glibc `libm`, and macOS `libSystem`. A 1-ULP difference causes chaotic Utility AI branch divergence across operating systems.
* **Required Fixes:**
  1. **Create `core/include/fm/math/det_math.hpp`:** Implement pure-IEEE-754 `float` approximations using **only** `+`, `-`, `*`, `/`, `std::sqrt`, and `std::bit_cast<uint32_t>` (strict left-to-right Horner evaluation, zero `<cmath>` transcendentals):
     * `fm::math::sin(float x)` and `fm::math::cos(float x)`: range-reduce `x` to `[-PI/2, PI/2]` via integer quadrant index, evaluate a 7th/8th-degree minimax polynomial (`max error < 1e-6`).
     * `fm::math::atan2(float y, float x)`: octant reduction onto `[0, 1]` + minimax polynomial for `atan(t)` (`max error < 1e-6`), handling `x == 0, y == 0` returning `0.0f`.
     * `fm::math::log(float x)`: extract IEEE-754 exponent/mantissa via `std::bit_cast<uint32_t>(x)` normalizing mantissa `m ∈ [sqrt(0.5), sqrt(2)]`, evaluate odd-power series in `u = (m - 1) / (m + 1)` (`max error < 1e-6`).
  2. **Replace all `<cmath>` transcendentals in `core/`:**
     * Replace `std::sin`, `std::cos`, `std::atan2`, `std::log` across `core/` with `fm::math::*`.
     * Replace `std::hypot(dy, dz)` in `goalkeeper_ai.cpp` with `std::sqrt(dy * dy + dz * dz)`.
     * Verify zero remaining calls to `std::sin`, `std::cos`, `std::tan`, `std::atan`, `std::atan2`, `std::log`, `std::exp`, `std::pow`, or `std::hypot` anywhere in `core/`.
  3. **Strict Compiler Flags (`core/CMakeLists.txt`):**
     * MSVC: `/fp:precise`
     * GCC/Clang: `-ffp-contract=off -fno-fast-math`
  4. **Cross-OS Determinism Test (`tests/test_determinism.cpp`):**
     * Add unit tests verifying `fm::math::{sin, cos, atan2, log}` match `std::*` within `1e-5f` across their full domain.
     * Compute a deterministic 64-bit FNV-1a hash over the raw bytes of all `MatchRecording` frames for a `2,400`-tick match (seed `0xDEADBEEF`) and print/assert it so GitHub Actions CI (`windows-latest` + `ubuntu-latest`) proves **bit-identical output across Windows and Linux**.

### Phase R3 Definition of Done (DoD)
* `core/src/engine/match_simulator.cpp` has zero `(void)AI::classify_phase(...)` discards.
* New unit tests pass in `tests/`:
  1. **Own-Goal Attribution Test (`test_rules.cpp`):** Defender own goal increments opponent score and emits `EventType::OwnGoal` (not `Goal` attributed to defender).
  2. **Kickoff Loophole Removed (`test_rules.cpp`):** Ball outside goal line during `PlayState::Kickoff` does **not** trigger a goal.
  3. **Swept Goal-Line & Woodwork Test (`test_physics.cpp` / `test_rules.cpp`):**
     * Dipping shot crossing `x = 52.5` at `z = 2.65m` and ending at `x = 53.5, z = 2.30m` is **not** a goal (GoalKick/Corner).
     * Shot hitting `y = 3.66m, z = 1.2m` or `z = 2.44m, y = 0.0m` rebounds into play and emits `EventType::WoodworkHit`.
  4. **Anti-Tunneling Interception Test (`test_physics.cpp`):** A `25 m/s` pass crossing directly through a defender's coordinates within a single `0.05s` tick is intercepted rather than tunneling through.
  5. **GK Reaction Delay & Dive Speed Sanity (`test_rules.cpp`):** GK does not move toward shot arrival point before `t_react` elapses, and `evaluate_shot_save` passes realistic close-range corner tests without `> 8.5 m/s` dive velocities.
  6. **Tactical Wiring Tests (`test_rollback.cpp`):** Changing only `tactics.tempo` (`0.1` vs `0.9`) at minute 60 produces divergent post-minute-60 frames (proving `tempo` is live).
  7. **Set-Piece Teammate Proximity Test (`test_rules.cpp`):** On a `ThrowIn` or `Corner`, teammates are permitted closer than `9.15m` while opponents respect exclusion distance.
* Full 90-minute match (`test_match_loop.cpp`), 108,000-frame determinism (`test_determinism.cpp`), and checkpoint rollback (`test_rollback.cpp`) all pass `100%`.

---

## 5. Phase R4: Physically Grounded Re-Calibration & End-to-End Verification

**Scope:** Parameter tuning in `core/src/ai/` and `core/src/engine/`, verification via `fm_sim_cli` and `ctest`.

### 5.1 Calibration Targets (Must Pass ALL Three Batches)
Run `fm_sim_cli` in Release (`200 matches`, `8 threads`):

| Batch | Command | Goals/Match | Shots/Match | SoT % | Pass Comp % | Possession / Win % |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: |
| **1. Equal (`12 vs 12`)** | `--matches 200 --threads 8 --home-rating 12 --away-rating 12 --validate` | `2.4 - 3.0` | `20.0 - 28.0` | `30% - 42%` | `78% - 86%` | `48% - 52%` Home Poss |
| **2. Lead (`16 vs 12`)** | `--matches 200 --threads 8 --home-rating 16 --away-rating 12 --validate` | `3.2 - 4.1` | `24.0 - 32.0` | `35% - 48%` | `82% - 89%` | `58% - 66%` Poss, `> 65%` Win % |
| **3. Mixed Formations (`12 vs 12`)** | `--matches 200 --threads 8 --home-rating 12 --away-rating 12 --mix-formations --validate` | `2.4 - 3.0` | `20.0 - 28.0` | `30% - 42%` | `78% - 86%` | `48% - 52%` Home Poss |

* Wall-clock time for each 200-match batch on 8 threads must remain **`< 30.0 seconds`** (target `< 10 seconds`).
* Sanity-check secondary telemetry (should look football-like, not degenerate):
  * Woodwork hits: `~0.2 - 1.2 / match`
  * Saves: `~4.0 - 8.5 / match`
  * Blocked shots: `~2.0 - 6.0 / match`
  * Corners: `~6.0 - 14.0 / match`

### 5.2 Physical Guardrails (Hard Constraints — Do NOT Violate to Force Metrics)
Any calibration change in `core/` **must** stay strictly within these bounds:

| Parameter | Allowed Physical Range | Forbidden Shortcut |
| :--- | :--- | :--- |
| Shooting `sigma_theta` base | `0.14 - 0.28 rad` (`8° - 16°`) | No `> 0.30 rad` random shanks |
| Shooting `sigma_vz` base | `1.2 - 3.5 m/s` | No `7.6 m/s` sky-rockets |
| GK standing arm span | `0.95 - 1.30 m` | No `1.80 m` wing-span |
| GK max dive speed | `4.5 - 8.5 m/s` | No `12.2 m/s` sideways teleport |
| GK `t_flight` multiplier | `1.00` (exact) | No `* 1.08` time inflation |
| Receiver vs. Interceptor claim radius ratio | `<= 1.6x` | No `3x+` magnetic pass vacuum |
| Tackle success attribute coefficients | `<= 0.55` | No `0.92` binary steals |

Instead of breaking physical realism, tune **emergent football levers**:
* Shot selection distance/angle/lane-openness thresholds in `utility_ai.cpp`.
* Defensive block compactness, pressing trigger radius, and midfielder tracking in `tactical_anchors.cpp` & `utility_ai.cpp`.
* Pass risk threshold (how willing players are to attempt progressive vs. safe passes) and `passing_directness` / `tempo` interplay.
* GK depth off the goal line and parry vs. catch margin threshold.

### Phase R4 Definition of Done (DoD)
* `ctest --preset windows-release` and `ctest --preset windows-debug` pass `100%` (including the Release 200-match DoD calibration test and all new R3 unit tests).
* All three `fm_sim_cli` calibration batches (Equal, `+4` Lead, Mixed Formations) exit `0` with `--validate` in `< 30 s` while obeying 100% of Section 5.2 Physical Guardrails.
* Godot headless smoke test (`--headless --path godot_client --quit-after 30`) exits `0` with zero script, shader, or resource-leak errors.
* Visual verification checklist confirmed in interactive 3D & 2D viewer:
  1. `F1`–`F5` toggling keeps pitch orientation identical (no vertical flip in 2D).
  2. Ball rolls smoothly at `1x`, `2x`, `4x`, `8x`, and `16x`, and visibly rebounds off posts/crossbar on woodwork hits.
  3. Throw-ins do not trigger kick animations; own goals do not make defenders celebrate; GK dives left and right symmetrically without twisted Mixamo limbs.
  4. `PROGRESS.md` updated with final v0.5.0 calibration metrics and verification results.

---

## 6. Deferred Roadmap Note (Out of Scope Here — Target Stage 5)
Do **not** implement these during Phases R1–R4:
* **Offside Rule** (recommended first feature of Stage 5, as forwards currently face no offside penalty on forward runs).
* Fouls, free kicks, yellow/red cards, and penalties.
* Substitutions & injury-time / stoppage-time clock.
* Stage 4.5C (procedural stadium stands, MultiMesh crowd, celebration camera zoom) — resume cleanly right after Phase R2 (if you want stadium visuals first) or after Phase R4 (if you want hardened `core/` v0.5 first).