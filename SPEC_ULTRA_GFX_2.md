# Football Manager Clone: Hyper-Polish & Next-Tier Graphics Specification (`SPEC_ULTRA_GFX_2.md`)

## 1. Purpose, Baseline & Strict Engineering Rules

This document specifies **Stages 4.7A through 4.7C**: pushing the Godot 4.7 Forward+ 3D match viewer past `SPEC_ULTRA_GFX.md` into true showcase/broadcast fidelity using **100% self-contained procedural geometry, shaders, textures, audio synthesis, and existing local assets**.

### Current Baseline (Stage 4.6C / Engine `0.5.0`)
* **Backend (`core/`, `gdextension/`, `cli_harness/`, `tests/`):** Cross-OS deterministic C++20 20 Hz engine (`0.5.0`), 90-checkpoint rollback, Phase R4 recalibrated (`44/44` `ctest` passing).
* **Frontend (`godot_client/`):** Godot 4.7.2 Forward+ (Vulkan 1.4), currently measuring **`8.06–9.33 ms/frame` (`107–124 FPS`, likely vsync-capped near `120 Hz`)** at `1280×720` on **Intel Arc 130V (8 GB)** with:
  * `AgX` tonemapping, `SSAO`, `SSIL`, wet-only `SSR`, baked `ReflectionProbe`, volumetric fog + Fresnel floodlight cones, **5 weather presets** (`Crisp Daylight`, `Golden Hour`, `Overcast`, `Floodlit Night`, `Night Rain`).
  * Anisotropic mowed turf + static/progress wear + wetness/puddles/rain ripples, `22` contact shadows, subdivided billowing goal nets, stitched-leather ball + shot trail, turf/chalk/woodwork/pyro/rain particles.
  * Two-tier curved-corner procedural stadium bowl (`512×512` procedural PBR textures), North skyboxes, roof trusses, `2` live corner Jumbotrons, dugouts, tunnel, reactive LED boards/ribbon, `6,267` arm-raising spectators, empty-seat shells, ultras flags, and night camera flashes.
  * Knit-fabric kit shader with Fresnel rim/wetness/late-match stains, `22` `Spine2`-attached back-of-shirt jersey numbers, all `23` local `.fbx` clips wired into `BlendSpace2D` (`28` total clips), `0.50×` auto slow-mo goal replay, bokeh DOF, Cinema Mode (`H`), and `Medium`/`High`/`Ultra` presets (`user://graphics_prefs.cfg`).
* **Known Minor Issue Carried Forward:** `7` pre-existing `Texture` RIDs reported leaked on renderer shutdown (must be audited and fixed in Stage 4.7A).

### Strict Rules for the Coding LLM
1. **100% Self-Contained — Zero External Downloads:** Do **not** ask the user to download models, stadium `.glb`s, PBR texture packs, HDRIs, audio files, or Mixamo clips. Everything in Stages 4.7A–4.7C is synthesized purely in GDScript/shaders or reuses the existing local `res://assets/models/player.fbx` and `res://assets/animations/*.fbx`.
2. **Zero C++ / Engine Changes:** Do **not** modify `core/`, `gdextension/`, `cli_harness/`, or `tests/`. Officials, warm-up subs, turf scars, flyover cameras, multi-angle replays, and synthesized audio are 100% presentation-layer systems driven by `get_frame_data()`, `get_tick_hud_state()`, and `get_events_packed()`.
3. **Measure Uncapped Frame Times First:** Benchmarks in Stage 4.7 must run with **`DisplayServer.VSYNC_DISABLED`** (or `--disable-vsync`) so raw GPU frame cost on Intel Arc 130V is measured accurately instead of hitting a `120 Hz` ceiling.
4. **Preserve `Medium` / `High` / `Ultra` + Add `Extreme` (`"Max"`):** Keep existing `Medium` (`0`), `High` (`1`), and `Ultra` (`2`) enum indices backward-compatible with `user://graphics_prefs.cfg`, and add **`Extreme` (`3`, short label `"Max"`)** for no-holds-barred supersampling, MSAA `4×`, thickest grass shells, and full lens optics.
5. **Headless & 2D Classic Safety:** `godot --headless --path godot_client --quit-after 30` must exit `0` with zero script/shader errors and zero audio-server errors. `F5` (`2D Classic`) stays intact and hides all 3D lens post-processing overlays.
6. **Camera Sightline Discipline:** No spider-cam cables, official models, roof trusses, or pyro lights may clip into or obstruct `Broadcast (TV)`, `Tactical 3D`, or `Behind Goal`.
7. **Stage-Gated Visual QA:** Execute strictly one sub-stage per session (`4.7A`, then `4.7B`, then `4.7C`). Capture and directly inspect live Forward+ GPU screenshots after each sub-stage.

---

## 2. Target File & Resource Architecture

Additions and upgrades inside `godot_client/` (no changes outside `godot_client/` except `PROGRESS.md`):

```text
godot_client/
├── project.godot                            # Add anisotropic filtering (16x) + shader_global: cloud_cover
├── shaders/
│   ├── pitch_surface.gdshader               # Upgrade: sample dynamic scuff_map_tex + scrolling cloud_shadows
│   ├── grass_shell.gdshader                 # New: stacked alpha-cutout 3D grass blades + wind + entity flattening
│   ├── broadcast_lens.gdshader              # New: anamorphic floodlight flares, edge CA, vignette, sliding rain-on-lens
│   ├── player_kit.gdshader                  # Upgrade: procedural kit patterns, crest/sponsor, collar/cuffs, armband, boot palette, vertex cloth flutter
│   ├── stadium_cloud_shadow.gdshader        # Optional helper / shared cloud shadow function via pitch & concrete shaders
│   └── spider_cam_cable.gdshader            # Optional thin metallic cable shading (or StandardMaterial3D)
└── scripts/
    ├── graphics_settings_3d.gd              # Upgrade: add QualityPreset.EXTREME (3) + MSAA/render_scale/grass/scuff/lens/audio flags
    ├── pitch_scuff_manager_3d.gd            # New: 1024x512 dynamic turf-scuff canvas (slide tackles, cuts, GK dives, ball dents)
    ├── grass_shells_3d.gd                   # New: stacked 3D grass shell meshes + nearby player/ball flatten uniforms
    ├── broadcast_lens_fx_3d.gd              # New: CanvasLayer post-process projecting 4 floodlight towers to screen UVs
    ├── officials_3d.gd                      # New: visual-only Referee + 2 Assistant Referees + touchline flag animations + warm-up subs
    ├── intro_flyover_3d.gd                  # New: skippable 3.5s pre-match drone flyover intro sweeping into Broadcast
    ├── stadium_audio_3d.gd                  # New: procedural AudioStreamGenerator crowd roar, rain, kicks, woodwork clang, whistle, pyro
    ├── match_fx_manager_3d.gd               # Upgrade: dynamic pyro OmniLight3D flashes, rain ball rooster-tails, cold breath plumes
    ├── stadium_builder_3d.gd                # Upgrade: truss/roof shadow toggle (Golden Hour), corner flag impact bend, Spider-Cam rig
    ├── weather_lighting_controller.gd       # Upgrade: drifting cloud_cover + subtle irradiance modulation + lens preset colors
    ├── player_visual_3d.gd                  # Upgrade: kit pattern/boot/armband uniforms + slight height/build variation + cloth flutter speed
    ├── replay_director_3d.gd                # Upgrade: 2-angle goal replay package + broadcast GOAL lower-third card
    ├── camera_rig_3d.gd                     # Upgrade: flyover hook + dual replay angle support
    └── main.gd / main.tscn                  # Upgrade: Max dropdown option, BroadcastLensLayer, GOAL lower-third, Audio mute (M), Intro toggle
```

### Additional `project.godot` Shader Global
Add alongside existing `crowd_excitement`, `surface_wetness`, `goal_flash_team`, `goal_flash_strength`, and `match_progress`:

| Uniform | Type | Default | Purpose |
| :--- | :--- | :--- | :--- |
| `cloud_cover` | `float` | `0.0` | Scrolling cloud shadow strength (`0.0` night / clear → `0.55` overcast) |

---

## 3. Technical Specifications by Subsystem

### 3.1 MSAA, Anisotropic Filtering, Render Scale & RID Leak Fix (`graphics_settings_3d.gd`)
* **True GPU Baseline Benchmark:** Before adding heavy passes in 4.7A, capture uncapped frame times (`DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)`) across `Medium`, `High`, `Ultra` in `Daylight`, `Floodlit Night`, and `Night Rain`.
* **Shutdown Leak Audit:** Trace and eliminate the `7` leaked `Texture` RIDs reported in Stage 4.6C on renderer exit (audit `procedural_textures_3d.gd`, `player_visual_3d.gd` static atlas cache, `match_fx_manager_3d.gd`, and `stadium_builder_3d.gd` `SubViewport` texture references so shutdown prints **0** leaked RIDs).
* **Crisp Anti-Aliasing & Texture Filtering:**
  * Set `rendering/textures/default_filters/anisotropic_filtering_level = 4` (`16×`) in `project.godot`.
  * Drive `viewport.msaa_3d` and `viewport.scaling_3d_scale` dynamically from `GraphicsSettings3D` (guarded under headless Dummy renderer):
    * `Medium`: `MSAA_DISABLED`, `scale = 1.0`, FXAA/TAA off.
    * `High`: `MSAA_2X`, `scale = 1.0`.
    * `Ultra`: `MSAA_4X`, `scale = 1.0`.
    * `Extreme ("Max")`: `MSAA_4X` + `TAA` (or `MSAA_4X` + `scale = 1.25` supersampling if cleaner without grass blur — pick the sharper option after screenshot inspection!).
  * Enable `alpha_to_coverage` (`ALPHA_ANTIALIASING_ALPHA_TO_COVERAGE` or shader `ALPHA_ANTIALIASING_EDGE`) where helpful on grass shells / alpha-scissor hair so edges stay silky smooth.

### 3.2 Real 3D Grass Blades via Shell Texturing (`grass_shells_3d.gd`, `grass_shell.gdshader`)
Replace flat pitch pixels in close-ups (`Broadcast`, `Behind Goal`, `Goal Celebration`, `Slow-Mo Replay`) with genuine fuzzy 3D grass volume using stacked alpha-cutout shell planes — zero blade mesh bloat:

* **Stacked Shell Rig:**
  * Instantiate `N` horizontal `PlaneMesh` layers (`109 m × 72 m`, `y = 0.006 .. 0.052 m`, `cast_shadow = SHADOW_CASTING_SETTING_OFF`, `render_priority` ordered bottom-to-top) sharing one `ShaderMaterial` per layer (`layer_t ∈ (0..1]`).
  * Layer counts by preset: `Medium = 0` (off), `High = 4`, `Ultra = 6`, `Extreme = 9`.
* **Blade Shader (`grass_shell.gdshader`):**
  * Deterministic high-frequency world-XZ Voronoi/grid blade clumps (`~35–48` blades/m² apparent micro-density per cell) tapered strictly with height (`alpha = smoothstep(thickness * (1.0 - layer_t), ...)` so bases are dense and tips taper into crisp individual blades!).
  * Match alternating `5.25 m` mowed-stripe colors, stripe lean direction (`mow_sign`), macro blotches, goalmouth wear thinning (fewer blades in chewed soil patches!), and `scuff_map_tex` **flattening/shortening** right inside slide-tackle scars!
  * **Pitch Lines Baked Into Blades:** blend `line_color` onto blades overlapping the exact FIFA markings so white chalk sits *on* the blades rather than clipping through flat grass!
  * **Subtle Wind Sway + Dynamic Entity Flattening:**
    * Gentle travelling breeze wave scaled by `weather_wind`.
    * Pass an `Array` uniform of the `ball` + nearest `7` players around the active camera (`entity_pos[8]`) to bend blades radially outward/downward directly beneath boots and rolling ball!
  * **Distance & Grazing Fade:** fade shell alpha smoothly to `0.0` between `26 m` and `44 m` from `CAMERA_POSITION_WORLD` (far turf relies cleanly on the existing anisotropic `pitch_surface.gdshader` with **zero** overdraw cost across distant stands!).
  * **Wetness & Darkness Occlusion:** darken lower shells (`mix(0.48, 1.08, layer_t)`) for rich self-shadowed depth, and brighten specular sheen slightly with `surface_wetness`.

### 3.3 Dynamic Persistent Turf-Scuff Canvas (`pitch_scuff_manager_3d.gd`)
* **Canvas Spec:** `1024×512` `FORMAT_RGBA8` `Image` + `ImageTexture` (`~0.10 m/px` resolution across `105 m × 68 m`), mapped directly to pitch coordinates `[-52.5, +52.5] × [-34.0, +34.0]` inside both `pitch_surface.gdshader` and `grass_shell.gdshader`.
  * Channel encoding:
    * `R`: **Exposed soil / mud gouge** (`0..1`, deepens brown bare dirt & raises roughness when dry / lowers when muddy in rain)
    * `G`: **Flattened / bent grass scuff** (`0..1`, compresses 3D grass shells & subtly shifts sheen lighter/darker)
    * `B`: **Chalk smear / dampness track** (`0..1`, faint white smear near lines / shiny wet groove in `Night Rain`)
    * `A`: Reserved (`1.0`).
* **Real-Time Stamping Rules (Zero C++ Changes, Deterministic Visuals):**
  * **Slide Tackles (`EVT_TACKLE_WON`):** draw a `1.4–2.2 m` tapered gouge aligned along the tackler's velocity vector (`R = 0.75`, `G = 0.95`).
  * **Hard Cuts / Sprint Skid Marks:** whenever any outfield player accelerates/decelerates sharply (`|Δv| / dt > 7.5 m/s²` at speed `> 5.0 m/s`), stamp faint twin boot studs (`R = 0.14`, `G = 0.45`).
  * **GK Dive Landings (`EVT_SAVE`, `EVT_GOAL` dive):** stamp a broad shoulder/hip turf rut inside the 6-yard box (`R = 0.50`, `G = 0.85`).
  * **Hard Ball Bounces:** faint circular dent (`R = 0.18`, `G = 0.40`).
* **Performance & Reset Hygiene:**
  * Update the `ImageTexture` with **dirty tracking** at most once per rendered frame (`max_hz = 15 Hz` during `≤ 4×` playback, skipped at `> 4×`).
  * Clear cleanly to `(0, 0, 0, 1)` on match load, restart, rollback, and backward scrub (`p_discontinuous`). Also dispose cleanly in `_exit_tree()` to avoid RID leaks!

### 3.4 Drifting Cloud Shadows, Golden Hour Truss Shadows & Broadcast Lens Optics (`weather_lighting_controller.gd`, `broadcast_lens_fx_3d.gd`)
* **Drifting Cloud Shadows:**
  * Evaluate slow-moving multi-octave fBM cloud density (`cloud_pos = p * 0.018 + vec2(TIME * 0.016, TIME * 0.007)`) in `pitch_surface.gdshader` and `grass_shell.gdshader` scaled by `cloud_cover`:
    * `Crisp Daylight`: `cloud_cover = 0.24` (subtle scattered cumulus shadows gliding across the bright green turf!)
    * `Golden Hour`: `cloud_cover = 0.18`
    * `Overcast`: `cloud_cover = 0.42`
    * `Floodlit Night` / `Night Rain`: `0.0` (artificially floodlit!).
  * Gives the stadium unmistakable living scale and organic light variation over time.
* **Golden Hour Architectural Truss Shadows:**
  * Enable `SHADOW_CASTING_SETTING_ON` selectively on the `NorthStand`, `HomeEndStand`, and `AwayEndStand` roof truss beams and floodlight tower frames **only during `Golden Hour` (and `Crisp Daylight` on `Ultra`/`Extreme`)**, casting crisp diagonal steel-lattice shadows across the far touchline and penalty box! *(Verify no shadow-acne or FPS cliff; off in `Medium` and at night.)*
* **Fullscreen Broadcast Lens Post-Process (`broadcast_lens.gdshader`):**
  * Mounted on a dedicated `CanvasLayer` (`layer = 2`, strictly behind UI HUD controls so text stays razor-sharp, `mouse_filter = MOUSE_FILTER_IGNORE`, hidden in `CLASSIC_2D` and `Medium`!).
  * **Anamorphic Floodlight Lens Streaks:** each frame in `Floodlit Night` / `Night Rain` / `Golden Hour`, unproject the 4 floodlight tower lamp world positions via `camera.unproject_position()` (checking `not camera.is_position_behind()`). Pass `vec4 tower_uv[4]` (`xy` = screen UV, `z` = visibility/edge fade, `w` = intensity) to draw silky horizontal blue-white **cinematic anamorphic streak flares** + soft radial star halo when a tower enters the upper frame!
  * **Subtle TV Vignette & Edge Chromatic Aberration:** whisper-light (`ca_strength = 0.0012` at corners only on `Ultra`/`Extreme`, soft corner darkening `0.16` in Cinema Mode & Night!).
  * **Rain Droplets on Camera Lens (`Night Rain` only, `Ultra`/`Extreme`):** procedural grid of refracting water beads slowly sliding down `SCREEN_UV` with soft vertical wipe trails — stronger during `Behind Goal`, `Goal Celebration`, and `Slow-Mo Replay`, dialled way back in wide `Tactical 3D` so playability never suffers!

### 3.5 Procedural Kit Patterns, Player Diversity, Cloth Flutter & Pyro Dynamic Lights (`player_kit.gdshader`, `player_visual_3d.gd`, `match_fx_manager_3d.gd`)
* **Procedural Team Kit Designs (`player_kit.gdshader`):**
  * Add per-instance uniforms `kit_pattern` (`0=solid`, `1=vertical stripes`, `2=hoops`, `3=diagonal sash`, `4=chest band`), `trim_color`, `boot_color`, and `armband_enabled` (`1` for Home slot `1` / Away slot `12` or designated captains!).
    * **Default Visual Identity:**
      * Home Outfield (`1..10`): Royal Blue / Deep Navy **vertical stripes** (or subtle tonal stripes) + crisp white collar/cuff trim + shorts side stripe + turned-over sock cuff!
      * Away Outfield (`12..21`): Crimson Red with crisp gold/white **diagonal sash** (or classic chest band) + matching trim!
      * Home GK (`0`) & Away GK (`11`): Clean modern chevron/solid keeper template with black cuffs/collar.
  * **Procedural Chest Crest & Sponsor Bar:** tiny crisp shield silhouette on left chest (`v_local_pos` front mask!) and clean geometric sponsor bar across chest (zero real trademarks, zero bitmap textures!).
  * **Boot Color Variety:** deterministic per-slot palette across the squad (matte black, pearl white, volt yellow, crimson, electric cyan, bronze/gold).
  * **Subtle Height & Build Variation:** deterministic per-slot scale factor (`0.96× .. 1.05×` height, tiny `0.97× .. 1.04×` shoulder width) applied cleanly to `ModelPivot`, keeping `ContactShadow` grounded and `Spine2` back-number attachment aligned!
  * **Vertex Cloth Flutter:** tiny high-frequency sinusoidal ripple on loose shirt-hem and lower-shorts vertices inside `vertex()` driven by `run_speed` + `net_wind` (guarded carefully so hands/head/feet never wobble!).
* **Dynamic Pyro Lights, Rooster-Tails & Cold Breath Plumes (`match_fx_manager_3d.gd`):**
  * **Goal Pyro Dynamic `OmniLight3D` Flashes:** mount `2` shadowless `OmniLight3D` nodes behind each goal (`x = ±57.5, y = 4.2, z = ±10.0`, `omni_range = 36 m`). Pulse brightly in scoring team's kit color (`Home Blue` / `Away Red`, modulated flicker over `3.2 s`) during `EVT_GOAL` pyro so the white goal net, posts, keeper, and wet turf light up dramatically!
  * **Rain Water Rooster-Tails:** attach a pooled velocity-aligned `GPUParticles3D` mist emitter at ground level behind the ball whenever `surface_wetness > 0.45`, `ball_z < 0.25 m`, and ball speed `> 11.0 m/s` (visible trailing water spray kicking off wet turf on crisp passes and shots!).
  * **Cold Breath Plumes:** tiny soft white translucent puffs emitted occasionally near player heads (pooled `6` nearby players closest to camera, active in `Floodlit Night` / `Night Rain` when `speed < 3.5 m/s` or during goal celebrations!).
  * **Corner Flag Bend + Overhead Spider-Cam (`stadium_builder_3d.gd`):**
    * Add `4` slender dark catenary steel cables anchored high to the NW/NE/SW/SE roof corners (`y ≈ 28–31 m`) converging to a small gliding **Spider-Cam** pod (`~0.65 m` gimbal dome with subtle blinking red tally LED!) that drifts smoothly overhead tracking `(0.5 * ball.x, 18.5 + gentle_bob, 0.4 * ball.z)` — **zero** camera obstruction (stays high above `Broadcast`/`Behind Goal`, slightly offset clear of `Tactical 3D` lens!).
    * Allow corner flag poles to tilt briefly (`spring decay`) if the ball passes within `0.8 m` of a corner flag!

### 3.6 Visual Officials, Warm-Up Subs, Flyover Intro, Multi-Angle Replay & Procedural Audio (`officials_3d.gd`, `intro_flyover_3d.gd`, `replay_director_3d.gd`, `stadium_audio_3d.gd`)
* **Visual-Only Match Officials (`officials_3d.gd` — ZERO `core/` changes!):**
  * **Center Referee:** reuses local `res://assets/models/player.fbx` + `BlendSpace2D` in a crisp **black/charcoal or bright lime-volt official shirt** with black shorts/socks. Tracks the classic referee diagonal offset (`ball + (-8.0, 0, ±7.0)` pushed dynamically away from players so he never stands inside the ball carrier or overlaps a goal kick!).
  * **2 Assistant Referees (Linesmen):** patrol outside the far touchline (`z = -35.2 m`) and near touchline (`z = +35.2 m`), tracking the attacking team's forward-most/defensive-line `x` coordinate (`clampf`), carrying a bright yellow/orange flag attached to `RightHand` raised briefly on `ThrowIn`, `Corner`, and `Goal` events!
  * *Quality scaling:* `Medium` = Referee only (or hidden); `High`/`Ultra`/`Extreme` = Referee + 2 Linesmen.
* **Animated Warm-Up Substitutes:**
  * `3` Home + `3` Away bibbed substitutes (neon orange/lime pinnies over team shorts!) gently jogging/stretching back and forth along the `North` touchline apron (`z = -36.5`, safely outside `x ∈ [-32, -20]` and `[+20, +32]`, away from technical boxes and `PlayerTunnel`) during match minutes `30'–90'`.
* **Pre-Match Stadium Flyover Intro (`intro_flyover_3d.gd`):**
  * Optional `3.5 s` smooth Catmull-Rom/cubic drone sweep at fresh match start (starting high above the NW corner floodlight gantry, gliding past the live Jumbotron and roof trusses down across midfield into exact `Broadcast (TV)` framing, blending seamlessly with zero snap!).
  * Immediately skipped on **any** key press, mouse click, scrub, camera toggle, or rollback (`--headless` disables auto-flyover so smoke tests start instantaneously!). Controlled via compact toggle persisted in `user://graphics_prefs.cfg`.
* **Multi-Angle Goal Replay + Broadcast Lower-Third Card (`replay_director_3d.gd`):**
  * Upgrade single-angle replay into a crisp **2-angle TV package** (still `≤ 2×` speed, skipped on `> 2×` or `G` off, aborted instantly on any user input):
    1. **Angle 1 (`Tight Side/Follow`):** `[T - 55 .. T + 12]` at `0.55×` following the shot taker/ball closely with subtle bokeh DOF.
    2. Quick `0.18 s` dip-to-navy wipe.
    3. **Angle 2 (`Behind Goal` low net angle):** `[T - 30 .. T + 14]` at `0.45×` showing the ball hitting the billowing net and keeper diving!
  * Display an animated **TV Broadcast Goal Lower-Third Card** (sliding in cleanly from bottom-left during celebration + replay: team color stripe, **`GOAL!`**, scorer jersey `#` & team, match minute, and **`SHOT XX km/h`**!).
* **Procedural Spatial Stadium Audio (`stadium_audio_3d.gd`, ZERO external audio files!):**
  * Pure GDScript synthesis via `AudioStreamGenerator` (`22050 Hz` or `44100 Hz` mono/stereo ring buffer; disabled cleanly under `--headless` and muted via **`M`** hotkey + TopBar button, persisted in `user://graphics_prefs.cfg`):
    * **Rolling Crowd Bed:** warm band-pass-filtered brown/pink noise smoothly modulated in gain & filter cutoff by `crowd_excitement` (quiet murmur during slow build-up → thunderous roar on `ShotOnTarget`, `Save`, `WoodworkHit`, and `Goal`!).
    * **Rain Patter Bed (`Night Rain`):** soft filtered white-noise rain texture scaled slightly by camera height.
    * **Event One-Shots (synthesized PCM `AudioStreamWAV` cached at startup, freed cleanly in `_exit_tree()`):**
      * **Ball Kick Thump:** pitched decaying sine + short burst transient, volume/cutoff scaled by kick speed!
      * **Woodwork Clang:** unmistakable hollow metallic pipe/post resonance (inharmonic FM partial decay on `EVT_WOODWORK_HIT`!).
      * **Net Swish:** short soft high-frequency noise sweep when the ball hits the back of the net.
      * **Referee Pea Whistle:** dual-tone modulated `2.75 / 3.05 kHz` trill burst on `Kickoff`, `Goal`, `HalfTime`, `FullTime`.
      * **Goal Pyro Boom:** deep sub-bass thud + soft filtered crackle right as the pyro bursts!
  * *Hygiene:* suppress one-shots above `2×` playback speed and when scrubbing/paused.

---

## 4. Phased Implementation Plan (Stages 4.7A – 4.7C)

### Stage 4.7A: Uncapped Benchmark, RID Leak Fix, MSAA, 3D Grass Shells, Persistent Scars, Cloud Shadows & Lens Optics
**Scope:** Zero C++ changes, zero downloads. Immediate jaw-dropper upgrade to image sharpness, turf depth, matchwear persistence, dynamic sun/cloud life, and broadcast camera lens feel.

#### Tasks
1. Run an uncapped (`VSYNC_DISABLED`) baseline benchmark across `Medium` / `High` / `Ultra` and fix the **`7` pre-existing `Texture` RID shutdown leaks**.
2. Extend `GraphicsSettings3D` with `QualityPreset.EXTREME` (`3`, `"Max"`), `16×` anisotropic filtering, `MSAA` (`0`/`2×`/`4×`), and optional supersampling (`Extreme`), wired into `main.tscn`/`main.gd` dropdown.
3. Build `pitch_scuff_manager_3d.gd` (`1024×512` dynamic dirty-updated turf-scuff canvas) and wire into `pitch_surface.gdshader` + `match_fx_manager_3d.gd` / `animation_director.gd` (reset cleanly on restart/rollback/scrub).
4. Build `grass_shells_3d.gd` + `grass_shell.gdshader` (`0`/`4`/`6`/`9` shells, distance fade, wind sway, mowed stripes, wear thinning, scuff flattening, ball + nearest-7 player flattening).
5. Add `cloud_cover` drifting cloud shadows (`pitch_surface.gdshader` + `grass_shell.gdshader` + `weather_lighting_controller.gd`) and `Golden Hour` roof-truss shadow casting.
6. Build `broadcast_lens_fx_3d.gd` + `broadcast_lens.gdshader` (floodlight anamorphic streaks, edge CA, subtle vignette, `Night Rain` sliding lens droplets; hidden in `2D Classic` and `Medium`).

#### Definition of Done (DoD)
* Zero edits to `core/`, `gdextension/`, `cli_harness/`, or `tests/`.
* Headless smoke test (`--headless --path godot_client --quit-after 30`) exits `0` with zero script, shader, or **leaked Texture RID** messages.
* Uncapped GPU benchmark recorded for `Medium` / `High` / `Ultra` / `Extreme` (`1280×720`, Intel Arc 130V).
* Forward+ screenshots inspected for: sharp `MSAA` pitch lines, close-up **3D grass blades** around boots/ball, visible **persistent slide-tackle scars**, **drifting cloud shadows**, **Golden Hour truss shadows**, **anamorphic night floodlight flares**, and **rain-on-lens droplets**.

---

### Stage 4.7B: Kit Patterns, Player Diversity, Cloth Flutter, Pyro Dynamic Lights, Rooster-Tails, Cold Breath & Spider-Cam
**Scope:** Zero C++ changes, zero downloads. Elevate players, night atmosphere, and wet-weather physics juice to broadcast AA quality.

#### Tasks
1. Upgrade `player_kit.gdshader` + `player_visual_3d.gd` with procedural kit patterns (Home stripes, Away diagonal sash, GK template), collar/cuff trim, shorts stripe, sock turnover, chest crest & sponsor bar, captain's armband, boot color palette, slight height/build variation (`0.96–1.05×` preserving `Spine2` back numbers and `ContactShadow` grounding), and speed/wind-driven vertex cloth flutter.
2. Upgrade `match_fx_manager_3d.gd` with dynamic team-colored goal pyro `OmniLight3D` flashes, wet-turf ball **water rooster-tails** (`> 11 m/s`), and **cold breath plumes** in `Floodlit Night` / `Night Rain`.
3. Add the overhead **Spider-Cam** cable & gliding gimbal rig plus ball-impact **corner flag bending** in `stadium_builder_3d.gd`.

#### Definition of Done (DoD)
* Zero edits to `core/`, `gdextension/`, `cli_harness/`, or `tests/`.
* Headless smoke test exits `0` with zero warnings, errors, or leaked RIDs.
* Forward+ close-up & wide screenshots verified for striped/sashed kits, chest crest, armband, varied boots/heights, aligned back numbers, dynamic goal pyro lighting on net/turf, rain rooster-tails behind fast passes, cold breath puffs, Spider-Cam cable clarity, and unobstructed `Broadcast` / `Tactical 3D` / `Behind Goal` views.

---

### Stage 4.7C: Visual Officials, Warm-Up Subs, Flyover Intro, Multi-Angle Replay & Procedural Stadium Audio
**Scope:** Zero C++ changes, zero downloads. Complete the live-TV matchday illusion with sideline actors, cinematic pacing, and synthesized spatial sound.

#### Tasks
1. Implement `officials_3d.gd` (visual-only Referee + 2 Linesmen with touchline flags + `30'–90'` North-side warm-up substitutes in pinnies, scaled by quality tier).
2. Implement `intro_flyover_3d.gd` (`3.5 s` skippable pre-match stadium drone flyover into `Broadcast`, skipped automatically under `--headless`).
3. Upgrade `replay_director_3d.gd` to a **2-angle slow-mo replay package** (`Tight Follow` + `Behind Goal`) with animated broadcast **`GOAL!` lower-third card**.
4. Implement `stadium_audio_3d.gd` (procedural crowd roar bed, rain patter, kick thumps, hollow woodwork clang, net swish, referee pea whistle, pyro boom; `M` mute toggle persisted in `user://graphics_prefs.cfg`; silent/disabled under `--headless`).

#### Definition of Done (DoD)
* Zero edits to `core/`, `gdextension/`, `cli_harness/`, or `tests/`.
* Headless smoke test exits `0` with zero warnings, errors, audio-server errors, or leaked RIDs.
* Automated check verifies official positioning bounds (no overlap with players/goals), flyover skip on input, 2-angle replay lifecycle & abort hygiene, lower-third card text/timing, and audio mute/headless guards.
* Forward+ screenshots verified for officials/linesmen + raised flag, warm-up subs, flyover hero frame, Angle 1 & Angle 2 replay frames with lower-third card, and Cinema Mode.

---

## 5. Uncapped Performance Budget & Escalation Policy

Measure with **`VSYNC_DISABLED`** at `1280×720` on **Intel Arc 130V (8 GB)**:

| Preset | Target Uncapped FPS | Max Frame Time | Primary Features |
| :--- | :---: | :---: | :--- |
| **`Medium`** | `≥ 120 FPS` | `≤ 8.3 ms` | No grass shells, no lens FX, no MSAA, `1024` shadows |
| **`High`** | `≥ 75 FPS` | `≤ 13.3 ms` | `2× MSAA`, `4` grass shells, scuff map, cloud shadows, basic lens, officials |
| **`Ultra`** | `≥ 55 FPS` | `≤ 18.2 ms` | `4× MSAA`, `6` grass shells, SSIL, wet-SSR, vol fog, full lens/rain-on-lens, `4096` shadows |
| **`Extreme ("Max")`** | `≥ 40 FPS` | `≤ 25.0 ms` | `4× MSAA` + `1.25×` render scale (or TAA), `9` grass shells, truss shadows, max particles/crowd |

* **Tuning Rule:** Measure each new heavy pass individually (grass shells, MSAA `4×`, lens FX, truss shadows, supersampling) so regressions are obvious. If `Ultra` drops below `50 FPS`, trim grass shell count (`6 → 4`) or shadow atlas (`4096 → 2048`) before sacrificing visual character.
* **Required Screenshot Inspection Checklist (Every Sub-Stage):**
  * Zero moiré on striped kits, white lines, or grass shell edges.
  * Zero z-fighting between `ContactShadow`, `pitch_surface`, `scuff_map`, and lowest grass shell.
  * Zero blown-out anamorphic flares or unreadable UI behind rain-on-lens droplets.
  * Clean `BoneAttachment3D` back-of-shirt numbers across scaled player heights (`0.96–1.05×`).
  * Zero camera obstruction from Spider-Cam cables, officials, or roof trusses.

