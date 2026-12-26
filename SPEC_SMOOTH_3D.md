# Football Manager Clone: Anti-Aliasing, Motion Smoothing & Animation Polish Specification (`SPEC_SMOOTH_3D.md`)

## 1. Purpose, Baseline & Strict Engineering Rules

This document specifies **Stages 4.8A through 4.8D**: eliminating jagged edges/shimmering and janky/robotic motion in the Godot `4.8-stable` Forward+ 3D match viewer. It extends `SPEC_3D.md`, `SPEC_ULTRA_GFX.md`, and `SPEC_ULTRA_GFX_2.md`, while keeping `fm_core` `0.6.0` **100% untouched**.

### Current Baseline (Stage 5E / `fm_core` `0.6.0` + Stage 4.7C on Godot `4.8-stable`)
* **Backend (`core/`, `gdextension/`, `cli_harness/`, `tests/`):** Cross-OS deterministic C++20 `20 Hz` (`DT = 0.05 s`) simulation (`0.6.0`), `0` steady-state heap allocations in `step_tick()`, `65/65` `ctest` passing in Release and Debug, FNV-1a determinism hash `0xc39a06ab8c98b2cbULL`, 93-float `FrameSnapshot`, 6-float packed event buffer.
* **Frontend (`godot_client/`):** Godot `4.8-stable` Forward+ (`0` leaked RIDs on shutdown), `29` clips in the shared `AnimationLibrary` (`23` local Mixamo `.fbx` files + mirrored variants + procedural `Celebrate`/`FlagRaise`), `Medium` / `High` / `Ultra` / `Extreme ("Max")` presets, 5 weather presets, stacked 3D grass shells, dynamic turf scuff canvas, billowing goal nets, broadcast lens optics, visual officials, warm-up substitutes, pre-match flyover, and 2-angle slow-mo goal replays.
* **Uncapped Forward+ Reference Benchmarks (`1280×720`, `VSYNC_DISABLED`, Godot `4.8-stable`, Intel Arc 130V — from `PROGRESS.md`):**
  * `Medium Day`: `5.34 ms` (`187.3 FPS`)
  * `High Day / Night`: `9.78 ms` (`102.2 FPS`) / `10.45 ms` (`95.6 FPS`)
  * `Ultra Day / Night / Night Rain`: `15.46 ms` (`64.7 FPS`, first-pass shader warmup) / `14.09 ms` (`71.0 FPS`) / `15.23 ms` (`65.7 FPS`)
  * `Extreme Day / Night / Night Rain`: `19.90 ms` (`50.3 FPS`) / `21.52 ms` (`46.5 FPS`) / `22.93 ms` (`43.6 FPS`)

### Confirmed Visual & Motion Defects Audited in `godot_client/`
1. **No Temporal or Post Anti-Aliasing (`graphics_settings_3d.gd`):** `vp.use_taa = false` is hardcoded, `vp.screen_space_aa` is never set (no FXAA/SMAA), `Medium` disables MSAA, and `Extreme` downscales `1.25×` with `SCALING_3D_MODE_BILINEAR`. Even `MSAA_4X` only smooths polygon silhouettes — leaving alpha-scissor grass blades, hair/eyelashes, procedural pitch lines, goal-net twine, roof trusses, spider-cam cables, crowd cutouts, and wet specular highlights shimmering.
2. **Oversized Shadow Splits & Missing Normal Bias (`weather_lighting_controller.gd`, `pitch_3d.tscn`):** `directional_shadow_max_distance = 160.0` with default split ratios spreads texels across distant stands instead of focusing density on the active pitch; `shadow_normal_bias` and `directional_shadow_soft_shadow_filter_quality` are not explicitly tuned.
3. **Sub-Pixel Shader Hard Cuts & Grass Pop-In (`grass_shell.gdshader`, `goal_net.gdshader`, `player_kit.gdshader`, `crowd_spectator.gdshader`):** Hard `discard` cutoff past `cam_dist > 44.5 m`, `ALPHA_SCISSOR_THRESHOLD = 0.40` across 24–33 cells/m, `line_thickness = 0.013 m` on goal nets (sub-pixel from Broadcast), and raw `step()` calls on the procedural sponsor glyph and crowd hair cap.
4. **Hero Character Auto-LODs & `30 fps` Clip Resampling (`player.fbx.import`, `*.fbx.import`):** `meshes/generate_lods=true` can pop/facet the 22 player silhouettes at 35–55 m Broadcast distance; `animation/fps=30` adds slight stepping during `0.45×` / `0.55×` slow-mo replays.
5. **Linear `20 Hz` Interpolation & Stepped Velocities (`match_playback_controller.gd`):** Player positions, ball height/arcs, and facing angles use linear `lerp` / `lerp_angle` across `50 ms` ticks. Curved passes, bounces, and sharp cuts facet visibly, and `vel_arr[i]` / `speed_arr[i]` jump as step functions every `50 ms`.
6. **Direct Facing Snap & Rigid Dribble Attachment (`player_visual_3d.gd`, `match_simulator.cpp`):** `rotation.y = p_facing_rad - PI * 0.5` applies zero visual angular damping (while `PlayerKinematics::MAX_TURN_RATE = 8.0 rad/s ≈ 458°/s`). Because `sync_ball_to_carrier()` pins the ball `0.55 m` ahead of `carrier.facing_rad` on `z = 0`, dribbling spins rigidly with facing pivots instead of feeling tapped/carried.
7. **Asynchronous Playback vs. Camera `_process()` Order (`match_playback_controller.gd`, `camera_rig_3d.gd`):** Playback updates `target_ball_pos` in one `_process()` while `CameraRig3D` consumes it in a separate `_process()`, risking inconsistent 1-frame camera lag/micro-stutter depending on scene-tree ordering.
8. **Unsynchronized `BlendSpace2D` & Missing `Walk` / Off-Ball `Sprint` (`player_visual_3d.gd`):** `BlendSpace2D` leaves `sync = false`, blending mismatched foot phases across directional clips; no `Walk` clip sits between `Idle` (`0.0`) and `Jog_Forward` (`4.2 m/s`); and `Sprint` (`7.2 m/s`) reuses `Run with ball.fbx` for off-ball players.
9. **Single Unfiltered `OneShot` with Aggressive Time Scales (`player_visual_3d.gd`):** Extreme `ACTION_TIME_SCALES` (`Receive: 3.4×`, `GK_DropKick: 2.5×`, `GK_Throw: 2.4×`, `GK_Dive_*: 2.35×`, `GK_Pass: 2.3×`, `Pass/Shoot/Header: 2.2×`) look twitchy; a single `AnimationNodeOneShot` has linear `0.08 s` / `0.16 s` fades, zero ease curves, zero bone filtering (freezing running legs during `FlagRaise` / `Receive` / `Pass`), and mutates `action_node.animation` directly on fire (hard-cutting back-to-back or interrupted actions like `Trip → StandingUp`).
10. **Fixed Lead-Tick Event Timing (`animation_director.gd`):** `PASS_LEAD_TICKS = 4`, `SHOT_LEAD_TICKS = 5`, `TACKLE_LEAD_TICKS = 4`, `SAVE_LEAD_TICKS = 5`, and `RECEIVE_LEAD_TICKS = 2` fire independently of each clip's true foot/hand/head contact timestamp.

### Strict Rules for the Coding LLM
1. **Zero C++ / Engine Changes:** Do **not** modify `core/`, `gdextension/`, `cli_harness/`, or `tests/`. All smoothing, dribble offset, damping, anti-aliasing, spline interpolation, and animation upgrades live strictly in `godot_client/`. Existing `65/65` `ctest` suites and determinism hash `0xc39a06ab8c98b2cbULL` must remain untouched.
2. **Stage-Gated Execution (One Sub-Stage Per Session):** Execute **4.8A**, then **4.8B**, then **4.8C** in exact order (and **4.8D** only when/if optional Mixamo assets are provided). Do not mix stages in a single session.
3. **Stages 4.8A–4.8C Are 100% Self-Contained:** Zero external downloads are required for `4.8A`, `4.8B`, and `4.8C`. Only optional `4.8D` uses user-supplied Mixamo `.fbx` files (with clean fallbacks if absent).
4. **Preserve Presets, `2D Classic` & Headless Safety:** Keep `Medium` (`0`), `High` (`1`), `Ultra` (`2`), `Extreme` (`3`) enum indices backward-compatible with `user://graphics_prefs.cfg`. Keep `F5` (`2D Classic`) pixel-parity intact and guard GPU-only calls under headless mode so `--headless --path godot_client --quit-after 30` exits `0` with zero warnings, script/shader errors, or leaked RIDs.
5. **Measure Uncapped Frame Times (`VSYNC_DISABLED`):** Record before/after frame times at `1280×720` on Intel Arc 130V after each sub-stage. Never degrade `Ultra` below `50 FPS` without documenting trade-offs and adjusting tier knobs first.
6. **Direct Visual QA Before Completion:** Capture live Forward+ screenshots (and short sequential frame strips for motion/contact checks) after each sub-stage; inspect for TAA ghosting, shadow acne, foot sliding, ball-foot sync, and grass pop-in.
7. **Update `PROGRESS.md`:** Append a concise summary and verification log to `PROGRESS.md` upon completing each sub-stage.

---

## 2. Target File & Resource Architecture

Changes stay strictly inside `godot_client/` (plus `PROGRESS.md`):

```text
godot_client/
├── project.godot                            # Verify shadow filter defaults & AA flags (keep 16x AF & shader_globals)
├── assets/
│   ├── models/
│   │   └── player.fbx.import                # Disable/tune auto-LODs for hero 22 players
│   └── animations/                          # Stage 4.8D optional: Walk.fbx, Sprint.fbx, Shoot.fbx, Celebrate.fbx; 60 fps key clips
├── shaders/
│   ├── grass_shell.gdshader                 # Softer fwidth micro-fade, wider distance melt, reduced shimmer
│   ├── goal_net.gdshader                    # Minimum pixel-width thickness clamp + sub-pixel alpha fade
│   ├── player_kit.gdshader                  # Replace raw step() sponsor glyph with smoothstep + fwidth()
│   ├── crowd_spectator.gdshader             # Replace raw step() hair cap with smoothstep + fwidth()
│   └── broadcast_lens.gdshader              # Optional slight edge CA tune so un-aliased edges don't fringe
└── scripts/
    ├── graphics_settings_3d.gd              # TAA / SMAA / MSAA / scaling_3d_mode (FSR2 test vs Bilinear) per preset
    ├── weather_lighting_controller.gd       # Tighter directional_shadow_split_1/2/3, max_distance, normal_bias, soft filter quality
    ├── match_playback_controller.gd         # Catmull-Rom / cubic Hermite interpolation + bounce guard + explicit camera step()
    ├── pitch_renderer_3d.gd                 # Visual dribble touch offset + stride-coupled ball lag/lead + ball roll smoothing
    ├── camera_rig_3d.gd                     # Explicit step_camera(delta) called immediately after update_frame_data()
    ├── player_visual_3d.gd                  # Visual facing damping, turn lean, BlendSpace2D sync, dual OneShot/StateMachine, bone filter, relaxed scales
    └── animation_director.gd                # Per-clip CONTACT_TIME_SEC table + exact lookahead trigger tick alignment
```

---

## 3. Technical Specifications by Subsystem

### 3.1 Anti-Aliasing, Temporal Upscaling & Rendering Crispness (`graphics_settings_3d.gd`)
Evaluate and configure AA per quality tier on Godot `4.8-stable` Forward+ (guarded against headless Dummy renderer):
* **AA Strategy (Benchmark Both `TAA` vs `MSAA + SMAA` in 4.8A):**
  * **Primary candidate:** `vp.use_taa = true` + `vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED` on `High` / `Ultra` / `Extreme` (paired with `MSAA_2X` or `MSAA_DISABLED` if TAA alone is cleaner and faster — note in Godot 4 MSAA + TAA has extra cost and limited benefit on shaders, so benchmark `TAA only` vs `MSAA 2× + TAA` vs `MSAA 4× + FXAA/SMAA`!).
  * **Ghosting Guard:** Verify fast-moving ball (`> 25 m/s` shots/punts against dark crowd or green stripes) and back-of-shirt numbers for TAA smearing. If ball ghosting is noticeable, fall back to `MSAA_4X` + `SCREEN_SPACE_AA_FXAA` (or Godot 4.8 `SCREEN_SPACE_AA_SMAA` if available) and keep TAA optional via config key `aa_mode` in `user://graphics_prefs.cfg`.
  * **Resolution Scaling (`Extreme`):** Test `SCALING_3D_MODE_FSR2` (or bilinear `1.25×` if sharper without HUD/text softening) in `Extreme` (`"Max"`).
* **Preset Target Matrix (starting point — lock final values after 4.8A benchmark):**

| Preset | `msaa_3d` | `use_taa` | `screen_space_aa` | `scaling_3d_scale` | `shadow_atlas_size` | `shadow_max_dist` |
| :--- | :--- | :---: | :--- | :---: | :---: | :---: |
| **`Medium`** | `MSAA_DISABLED` | `false` | `FXAA` | `1.0` | `1024` | `110.0` |
| **`High`** | `MSAA_2X` *(or `DISABLED` w/ TAA)* | `true` *(after ghost check)* | `DISABLED` | `1.0` | `2048` | `110.0` |
| **`Ultra`** | `MSAA_2X` *(or `4X` if no TAA)* | `true` *(after ghost check)* | `DISABLED` | `1.0` | `4096` | `105.0` |
| **`Extreme ("Max")`** | `MSAA_4X` *(or `2X` w/ TAA)* | `true` *(after ghost check)* | `DISABLED` | `1.25` | `4096` | `100.0` |

### 3.2 Shadow Split Tightening & Quality (`weather_lighting_controller.gd`, `pitch_3d.tscn`)
* Replace `directional_shadow_max_distance = 160.0` (`weather_lighting_controller.gd:477`) with tight, preset- and camera-aware values (`100–115 m` in `Broadcast`/`Behind Goal`, expanding to `145–160 m` only in `Tactical 3D` / `Free Orbit` / `IntroFlyover`).
* Explicitly tune PSSM 4-split fractions so Split 1 & 2 pack dense shadow texels across the visible midfield and penalty boxes:
  * `sun_light.directional_shadow_split_1 = 0.08`
  * `sun_light.directional_shadow_split_2 = 0.22`
  * `sun_light.directional_shadow_split_3 = 0.48`
  * `sun_light.directional_shadow_blend_splits = true`
  * `sun_light.shadow_bias = 0.025` (reduce peter-panning at cleats)
  * `sun_light.shadow_normal_bias = 1.15` (kill shadow acne without floating boots; tune visually!)
* Call `RenderingServer.directional_soft_shadow_filter_set_quality(...)` per preset (`SOFT_LOW` on `Medium`, `SOFT_MEDIUM` on `High`, `SOFT_HIGH` on `Ultra`/`Extreme`).
* Verify `Golden Hour` / `Crisp Daylight` roof-truss shadows don't create aliased zebra stripes across the pitch; soften or disable truss casting if shimmer persists even with TAA.

### 3.3 Anti-Moire Shaders & Hero LOD Hygiene
* **`grass_shell.gdshader`:**
  * Soften distant blade high-frequency contrast earlier (`blade_fw` fade range tightened slightly so shells never sparkle like TV static).
  * Widen distance fade band (start fading by `22 m` and hit `0.0` cleanly before `44.5 m` with subtle top-layer-first shortening so the camera-following shell ring disappears!).
  * Retain `ALPHA_ANTIALIASING_EDGE` and test alpha-to-coverage interaction under chosen AA mode.
* **`goal_net.gdshader`:**
  * Clamp effective line thickness from below using screen-space derivatives: `float eff_thick = max(line_thickness, aa * 0.85);` and attenuate strand alpha gently when `eff_thick > line_thickness` (energy-conserving anti-aliasing so distant nets stay translucent instead of strobing/moire-ing or turning solid white!).
* **`player_kit.gdshader` & `crowd_spectator.gdshader`:**
  * Replace raw `step(0.24, fract((sp.x + 0.042) * 26.0))` in `player_kit.gdshader` sponsor glyph with `smoothstep` + `fwidth()`.
  * Replace raw `step(0.58 + 0.10 * ..., v_arm_t)` in `crowd_spectator.gdshader` hair cap with `smoothstep(edge - 0.04, edge + 0.04, v_arm_t)`.
* **`broadcast_lens.gdshader`:**
  * Reduce `ca_strength` slightly (e.g., `0.0011 → 0.0005` or `0.0` on `High`) if chromatic fringing amplifies perceived edge jaggedness on wide shots.
* **`player.fbx.import`:**
  * Set `meshes/generate_lods=false` on the hero player mesh (`22` players + `3` officials + `6` subs = low instance count, shared meshes) so Broadcast silhouettes never step down to faceted LODs. Confirm `Ultra`/`Extreme` frame time stays inside budget.

### 3.4 Pre-Simulated Cubic Spline Interpolation & Lockstep Camera (`match_playback_controller.gd`, `camera_rig_3d.gd`)
Because `fm_core` pre-simulates the full match before playback, `get_frame_data(t)` provides true `[t-1, t, t+1, t+2]` random access with zero latency!

* **Catmull-Rom Spline Helper (Centripetal or Uniform with Discontinuity Fallbacks):**
  * Fetch `f0 = max(0, t - 1)`, `f1 = t`, `f2 = min(N - 1, t + 1)`, `f3 = min(N - 1, t + 2)`.
  * Guard **each** adjacent span (`(f0, f1)`, `(f1, f2)`, `(f2, f3)`) with the existing `> 6.0 m` teleport guard:
    * If `(f1, f2)` teleports, snap strictly to `f2`.
    * If `(f0, f1)` or `(f2, f3)` teleports, clamp/mirror the missing endpoint (`p0 = p1` or `p3 = p2`) so set pieces and kickoffs never overshoot.
  * **Player Positions (`x, y`):** Evaluate smooth Catmull-Rom position `p(u)` for `u ∈ [0, 1)`. Derive **continuous velocity** `v(u)` from the analytic spline derivative divided by `DT = 0.05 s` (eliminating `50 ms` step-function spikes in `speed_arr` and `vel_arr`!).
  * **Ball Position (`x, y, z`):**
    * Evaluate Catmull-Rom on `x, y, z` **except** break the spline back to linear lerp (or clamped endpoint) on hard ground bounces where `z` hits near `0.0` (`p1.z <= 0.08` or `p2.z <= 0.08` with velocity sign flip in `z`, i.e. `vz` reverses from negative to positive) — prevents underground dipping and floating overshoots!
    * Always clamp final `ball_result.z = maxf(0.0, ball_result.z)`.
  * **Player Facing (`theta`):** Unwrap `theta0, theta1, theta2, theta3` continuously around `theta1` using shortest signed angle delta (`wrapf(dx, -PI, PI)`) before spline interpolation — zero `±PI` wrap pops!
  * **Fast-Forward Fallback:** At `playback_speed > 4.0`, fall back cleanly to the cheaper linear `lerp` path.
* **Lockstep Camera Update (`camera_rig_3d.gd`):**
  * Add `func step_camera(delta: float) -> void:` containing the smoothing/transform logic currently inside `CameraRig3D._process()`.
  * Disable automatic `_process()` chasing when driven by `MatchPlaybackController` (keep fallback safe for standalone scene testing), and invoke `camera_rig.step_camera(dt)` **immediately after** `pitch_3d.update_frame_data(...)` inside `_update_views_for_frame()` (and replay step). Ball, players, and camera always render from the exact same timestamp!

### 3.5 Visual Facing Damping, Turn Banking & Dribble Feel (`player_visual_3d.gd`, `pitch_renderer_3d.gd`)
Purely visual polish — zero effect on `fm_core`:
* **Damped Visual Heading:**
  * Maintain `var visual_yaw: float = 0.0` on `PlayerVisual3D`, snapped on `p_discontinuous`, otherwise smoothed via `lerp_angle(visual_yaw, target_yaw, 1.0 - exp(-14.0 * delta))`.
  * Project `world_vel` into the **visual** facing basis so `BlendSpace2D` strafe/forward vectors stay consistent with the rendered torso.
* **Subtle Body Lean / Banking:**
  * Compute smoothed lateral acceleration / angular turn rate (`clampf(turn_rate * speed_norm * 0.032, -0.14, 0.14)` roll, `clampf(accel_fwd * 0.015, -0.10, 0.10)` forward pitch) applied on `model_pivot.rotation.z` / `x` (when using skinned rig — keep fallback rig lean intact; suppress during `GK_Dive`, `Trip`, `StandingUp`, and `Tackle`).
* **Stride-Synced Visual Dribble Offset (`pitch_renderer_3d.gd`):**
  * When `p_ball_owner >= 0` and not `p_discontinuous` / `p_ball_teleported` (and play state is `OpenPlay`):
    * Keep a lightweight smoothed visual ball position offset (`visual_dribble_pos`) so that when a carrier whips around sharply, the ball smoothly eases across their stride arc instead of teleporting sideways on a rigid `0.55 m` stick!
    * Add a subtle forward tap oscillation (`0.08–0.18 m` along carrier velocity when `speed > 2.0 m/s`, synced to the carrier's stride phase) so the ball looks nudged forward naturally while dribbling.
    * Strictly fade offset back to `0.0` within `2` ticks of release/pass/shot (`p_ball_owner == -1`) or during set pieces so exact `core/` contact positions remain visually faithful.

### 3.6 Animation Tree Overhaul & Contact-Frame Alignment (`player_visual_3d.gd`, `animation_director.gd`)
* **Phase-Synchronized `BlendSpace2D`:**
  * Set `bs.sync = true` on `AnimationNodeBlendSpace2D` so `Idle`, `Jog_Forward`, `Jog_Backward`, `Jog_Fwd_*`, `Jog_Back_*`, `Jog_Strafe_*`, and `Sprint` keep foot cycles locked in phase while blending!
  * Measure and store each locomotion clip's **true natural ground speed** (or calibrated constant per clip) in a `CLIP_REF_SPEEDS` dictionary instead of `lerpf(3.1, 6.2, ...)` so `LocoTimeScale` matches ground speed more tightly (less ice-skating). Tighten `loco_mult` clamp carefully (e.g., `0.62–1.55`).
* **Off-Ball vs. On-Ball Locomotion Split:**
  * Until a dedicated `Sprint.fbx` is added in Stage 4.8D, avoid visually over-driving the dribbling arm pose (`Run with ball.fbx`) for off-ball sprinters (or accept temporary fallback only on `has_ball`, blending `Jog_Forward` at faster `TimeScale` for off-ball sprints if cleaner — verify visually!).
* **Relaxed `ACTION_TIME_SCALES` + Smooth Ease Curves:**
  * Tune down twitchy playback speeds (starting targets — verify against contact-frame timings):
    * `Receive`: `3.4 → 1.75`
    * `Pass`: `2.2 → 1.45`
    * `Shoot`: `2.2 → 1.50`
    * `Header`: `2.2 → 1.55`
    * `GK_DropKick`: `2.5 → 1.70`
    * `GK_Throw`: `2.4 → 1.65`
    * `GK_Pass`: `2.3 → 1.60`
    * `GK_Dive_Left / Right`: `2.35 → 1.75`
    * `Tackle`: `1.9 → 1.50`
  * Assign smooth S-curve `Curve` resources to `fadein_curve` and `fadeout_curve` on `OneShot` nodes (slightly softer fades: `fadein_time = 0.12 s`, `fadeout_time = 0.22 s`, keeping `Tackle`/`GK_Dive` snappy at `~0.08 s`).
* **Dual Alternating `OneShot` Cross-Fading + Bone-Filtered Upper Body:**
  * Replace the single mutated `ActionAnim` → `ActionOneShot` node with **two alternating slots** (`OneShotA` + `OneShotB`, each with its own `AnimationNodeAnimation` + `TimeScale`), fading the previous action smoothly out as the next fires — eliminating hard cuts on `Trip → StandingUp`, `Receive → Pass`, or priority overrides!
  * Add a dedicated **upper-body `OneShot`** with `filter_enabled = true` covering spine/shoulders/arms/hands/neck/head for **`FlagRaise`** (and optionally subtle upper-body celebration arms while jogging), so the Assistant Referees keep running cleanly down the touchline while raising their flag!
  * Ensure procedural `Celebrate` keys gentle leg bounce or runs through upper-body filter so legs don't freeze mid-stride.
* **Per-Clip Contact-Frame Alignment (`animation_director.gd`):**
  * Measure the exact unscaled timestamp (`contact_time_sec`) where ball/foot/hand/head contact occurs inside each Mixamo FBX clip (probe script or editor scrub logged in `PROGRESS.md`).
  * Store `const CLIP_CONTACT_TIME_SEC: Dictionary` alongside `ACTION_TIME_SCALES`, and compute each trigger's exact lookahead lead ticks dynamically:
    $$\text{lead\_ticks} = \text{round}\!\left(\frac{\text{contact\_time\_sec}}{\text{action\_scale}} \times 20.0\right)$$
  * Verify `Pass`, `Shoot`, `Header`, `GK_Catch`, `GK_Dive_*`, and `Receive` visually hit the ball on the exact release/impact frame!

### 3.7 Optional Mixamo Asset Drop-In Pass (Stage 4.8D)
Not required for `4.8A–4.8C`, zero code rewrite needed (slots already wired in `player_visual_3d.gd`):
* Drop in `Without Skin` Mixamo FBX clips into `godot_client/assets/animations/` matching the `mixamorig5_*` rig:
  1. **`Walk.fbx`** — bridges `Idle (0.0)` and `Jog_Forward (4.2 m/s)` to eliminate slow-movement ice-skating (add `BlendSpace2D` point at `(0.0, 1.8)`).
  2. **`Sprint.fbx` / `Fast Run.fbx`** — replaces `Run with ball.fbx` for off-ball sprinting (keeping `Run with ball.fbx` strictly for the ball carrier!).
  3. **`Shoot.fbx` / `Soccer Shot.fbx`** — replaces the `Chip.fbx` fallback on driven shots.
  4. **`Celebrate.fbx` / `Victory.fbx`** — replaces the procedural arm-raise fallback.
* Raise `animation/fps=60` in `.fbx.import` for hero action clips (`Shoot`, `Pass`, `Goalkeeper Diving Save`, `Soccer Header`, `Soccer Tackle`, `Receive Soccerball`) if the source Mixamo FBX contains 60 FPS keys, eliminating micro-stepping inside `0.45×` / `0.55×` slow-mo replays.

---

## 4. Phased Implementation Plan (Stages 4.8A – 4.8D)

### Stage 4.8A: Anti-Aliasing, Shadow Tightening, Anti-Moire Shaders & Hero LOD Hygiene
**Scope:** `godot_client/` only. Zero `core/` / `gdextension/` / `tests/` edits. Immediate elimination of jagged lines, shimmering grass/nets, and stair-stepped shadows.

#### Tasks
1. Benchmark `TAA` vs `MSAA + FXAA/SMAA` (uncapped `VSYNC_DISABLED`, `1280×720`, Intel Arc 130V) and wire chosen `use_taa`, `screen_space_aa`, `msaa_3d`, and `Extreme` scaling mode (`FSR2` vs `Bilinear`) into `graphics_settings_3d.gd`.
2. Tighten `directional_shadow_split_1/2/3`, camera-aware `directional_shadow_max_distance`, `shadow_bias`, `shadow_normal_bias`, and `directional_soft_shadow_filter_quality` in `weather_lighting_controller.gd` / `pitch_3d.tscn`.
3. Harden `grass_shell.gdshader` (softer shimmer fade + seamless distance melt), `goal_net.gdshader` (derivative minimum line width + energy-conserving alpha), `player_kit.gdshader` + `crowd_spectator.gdshader` (`step()` → `smoothstep` + `fwidth`), and tune `broadcast_lens.gdshader` `ca_strength`.
4. Disable `meshes/generate_lods=false` in `player.fbx.import` (re-import) and verify performance & silhouette crispness.

#### Definition of Done (DoD)
* `git diff core/ gdextension/ cli_harness/ tests/` is empty.
* Headless smoke test (`--headless --path godot_client --quit-after 30`) exits `0` with zero warnings, errors, or leaked RIDs.
* Uncapped GPU benchmark table recorded across `Medium` / `High` / `Ultra` / `Extreme` (comparing before vs. after `PROGRESS.md` Godot `4.8-stable` numbers).
* Forward+ screenshots verified across `Daylight`, `Golden Hour`, `Floodlit Night`, and `Night Rain`: crisp pitch lines, non-shimmering grass shells without a visible pop-in circle, clean goal-net twine, zero shadow acne/peter-panning, and zero distracting ball ghosting under chosen AA mode.

---

### Stage 4.8B: Spline Interpolation, Lockstep Camera, Facing Damping & Dribble Feel
**Scope:** `godot_client/` only. Zero `core/` / `gdextension/` / `tests/` edits. Eliminates `20 Hz` faceting, camera micro-lag, robotic snaps, and magnetized ball dribbling.

#### Tasks
1. Implement guarded Catmull-Rom interpolation (positions, ball XYZ with bounce-frame linear fallback, unwrapped facing angles, analytic spline velocity derivative) in `match_playback_controller.gd` (bypassed cleanly at `> 4×` speed).
2. Add explicit `step_camera(delta)` to `camera_rig_3d.gd` and call it immediately after `pitch_3d.update_frame_data()` in playback & replay loops so ball, players, and camera stay in strict lockstep.
3. Add damped `visual_yaw` + subtle acceleration/turn banking lean on `PlayerVisual3D` (suppressed on dives/tackles/trips/fallback rig conflicts).
4. Add subtle stride-synced visual dribble lag/lead offset in `pitch_renderer_3d.gd` for `p_ball_owner >= 0` in `OpenPlay`, snapping cleanly back to `0` on release/set-piece/discontinuity.

#### Definition of Done (DoD)
* `git diff core/ gdextension/ cli_harness/ tests/` is empty.
* Headless verification script confirms: zero underground ball dips (`ball_y >= 0.11 m`), zero spline overshoots across kickoff/goal-kick/set-piece teleports (`max jump <= 6.0 m`), smooth velocity continuity between ticks, and zero camera-target 1-frame lag.
* Headless smoke test exits `0` with zero warnings/errors/leaks.
* Live playback inspected across curved passes, bounces, sharp cuts, dribbling turns, and `0.45×` / `0.55×` slow-mo replays.

---

### Stage 4.8C: Synchronized `BlendSpace2D`, Dual `OneShot`, Bone Filtering & Contact-Frame Alignment
**Scope:** `godot_client/` only. Zero `core/` / `gdextension/` / `tests/` edits. Eliminates foot-phase popping, twitchy action speeds, leg-freezing one-shots, and ball-kick desync.

#### Tasks
1. Enable `bs.sync = true` on `BlendSpace2D`, calibrate `CLIP_REF_SPEEDS` per locomotion clip, and fix off-ball `Run with ball.fbx` reuse until `4.8D`.
2. Replace the single mutated `ActionOneShot` with **two alternating `OneShot` slots** + S-curve `fadein_curve`/`fadeout_curve` for smooth cross-fades on back-to-back actions (`Trip → StandingUp`, `Receive → Pass`).
3. Add an **upper-body bone-filtered `OneShot`** so `FlagRaise` (and jogging `Celebrate` arms) never freeze running legs.
4. Probe exact unscaled contact timestamps inside the local Mixamo clips, relax `ACTION_TIME_SCALES`, and replace fixed `*_LEAD_TICKS` in `animation_director.gd` with dynamic `CLIP_CONTACT_TIME_SEC`-driven lead ticks.

#### Definition of Done (DoD)
* `git diff core/ gdextension/ cli_harness/ tests/` is empty.
* Headless probe logs measured contact timestamps & confirms zero missing clips or invalid bone-filter paths across all 22 players + 3 officials + 6 warm-up subs.
* Sequential Forward+ screenshot strips verify: boot/ball alignment on `Pass`/`Shoot`, hand/ball alignment on `GK_Catch`/`GK_Dive_*`, running legs preserved during linesman `FlagRaise`, and smooth `Trip → StandingUp` transition with zero T-pose flash.

---

### Stage 4.8D *(Optional)*: Dedicated Mixamo Clips & `60 fps` Action Re-Import
**Scope:** User-supplied Mixamo `.fbx` clips + minimal `BlendSpace2D` point insertion (`Walk`) + `.fbx.import` FPS update.

#### Tasks
1. Wire `Walk.fbx` at `BlendSpace2D` `(0.0, 1.8)` when present; wire off-ball `Sprint.fbx`, `Shoot.fbx`, and `Celebrate.fbx` via existing slot priorities in `player_visual_3d.gd` (`Run with ball.fbx` reserved for ball carrier).
2. Re-import key action clips at `animation/fps=60` where source keys support it and re-verify `CLIP_CONTACT_TIME_SEC` timestamps for new files.

#### Definition of Done (DoD)
* Zero regressions when optional clips are absent (clean fallback verified).
* Slow-movement ice-skating, off-ball dribbling posture, and slow-mo replay crispness visually verified in Forward+.

---

## 5. Performance Budget, Verification Commands & QA Checklist

### Uncapped Performance Budget (`1280×720`, `VSYNC_DISABLED`, Intel Arc 130V)

| Preset | Baseline (`4.8-stable` `PROGRESS.md`) | Target Max Frame Time | Target Min FPS |
| :--- | :---: | :---: | :---: |
| **`Medium`** | `5.34 ms` (`187.3 FPS`) | `≤ 8.3 ms` | `≥ 120 FPS` |
| **`High`** | `9.78–10.45 ms` (`95–102 FPS`) | `≤ 13.3 ms` | `≥ 75 FPS` |
| **`Ultra`** | `14.09–15.46 ms` (`65–71 FPS`) | `≤ 18.2 ms` | `≥ 55 FPS` |
| **`Extreme ("Max")`** | `19.90–22.93 ms` (`43–50 FPS`) | `≤ 25.0 ms` | `≥ 40 FPS` |

### Working Verification Commands (from `PROGRESS.md`)
```powershell
# Confirm backend & determinism untouched (only needed if any C++ file was accidentally touched)
cmd.exe /c "call `"C:\Program Files\Microsoft Visual Studio\18\Community\VC\Auxiliary\Build\vcvars64.bat`" && ctest --preset windows-release --output-on-failure"

# Godot 4.8-stable headless smoke test (must exit 0, zero script/shader/orphan errors, 0 leaked RIDs)
& "C:\Programs\Godot\Godot_v4.8-stable_win64_console.exe" --headless --path godot_client --quit-after 30

# Launch interactive 3D & 2D Match Viewer
& "C:\Programs\Godot\Godot_v4.8-stable_win64_console.exe" --path godot_client
```

### Mandatory Visual & Motion QA Checklist (After Each Sub-Stage)
* **Anti-Aliasing:** Zero stair-stepping on white pitch lines, halfway circle, penalty arcs, or goalposts; zero shimmering static on grass shells, goal nets, roof trusses, spider-cam cables, or crowd heads during camera pans.
* **No TAA Ghosting:** Fast shots (`> 25 m/s`) and moving back-of-shirt jersey numbers remain crisp without long trails/smears.
* **Shadows:** Grounded cleats (no floating / peter-panning), zero zebra acne across turf, crisp soft edges on Broadcast & Behind Goal.
* **Motion Continuity:** Curved aerial balls trace smooth arcs with no underground dips on bounces; zero teleport overshoot on kickoffs/throw-ins/free kicks; camera tracks ball smoothly with zero micro-stutter.
* **Animation Polish:** Synchronized stride blending without rubbery leg crosses; no twitchy `3.4×` snap actions; ball leaves boot/hand/head cleanly on contact frame; linesman legs keep running during `FlagRaise`; zero T-pose flashes on `Trip → StandingUp` or scrub resets.
* **Mode Parity:** `F5` (`2D Classic`), `Cinema Mode` (`H`), `2-Angle Replay` (`G`), `Free Orbit` (`F4`), and all 5 weather presets (`N`) remain clean and unobstructed.

