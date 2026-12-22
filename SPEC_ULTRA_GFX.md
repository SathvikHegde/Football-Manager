# Football Manager Clone: Ultra Graphics Specification (`SPEC_ULTRA_GFX.md`)

## 1. Purpose, Baseline & Strict Engineering Rules

This document specifies **Stages 4.6A through 4.6C**: pushing the Godot 4.7 Forward+ 3D match viewer to maximum visual fidelity using **100% self-contained procedural geometry, shaders, textures, and existing local assets**. It extends `SPEC.md` and `SPEC_3D.md`.

### Current Baseline (Stage 4.5C / Engine `0.5.0`)
* **Backend (`core/`, `gdextension/`, `cli_harness/`, `tests/`):** Cross-OS deterministic C++20 20 Hz engine (`0.5.0`), 90-checkpoint rollback, Phase R4 recalibrated (`44/44` `ctest` passing), read-only `get_frame_data(tick)` (93 floats) and `get_events_packed()` (6 floats/event).
* **Frontend (`godot_client/`):** Godot 4.7.2 Forward+ (Vulkan 1.4), running at **~120.4 FPS** (`8.3 ms`/frame) at `1280×720` on the reference **Intel Arc 130V (8 GB)** GPU with:
  * Procedural `125 m × 84 m` pitch shader & translucent goal nets (`1×1` quad meshes).
  * Procedural 4-stand single-tier boxy stadium bowl, 4 corner floodlights, `3,069`-spectator `MultiMeshInstance3D` crowd with `crowd_excitement` cheer shader.
  * 22 skinned Mixamo players (`res://assets/models/player.fbx`) with `player_kit.gdshader` and `23` local `.fbx` animation clips in `godot_client/assets/animations/` (only `9` currently wired).
  * `Broadcast`, `Tactical 3D`, `Behind Goal`, `Free Orbit`, and `2D Classic` cameras, Daylight ↔ Floodlit Evening toggle (`N`), 3D label toggle (`L`), and `2.0 s` goal celebration zoom.

### Strict Rules for the Coding LLM
1. **100% Self-Contained — Zero External Downloads:** Do **not** ask the user to download a stadium `.glb`, external PBR texture packs, HDRIs, or new animation files. Generate all architectural geometry, surface PBR maps (`albedo`/`normal`/`roughness`), jumbotron/jersey-number textures, volumetric beams, and particles procedurally inside `godot_client/`. *(Keep the existing dormant `res://assets/stadium/stadium.glb` check intact for backward compatibility, never requiring it.)*
2. **Zero C++ / Engine Changes:** Do **not** modify `core/`, `gdextension/`, `cli_harness/`, or `tests/`. All extra signals (ball speed, impact point, player local strafe velocity, match clock progress, live replay frames) must be derived purely in GDScript from `get_frame_data()`, `get_tick_hud_state()`, and `get_events_packed()`.
3. **Keep 2D Classic & Headless Smoke Test Intact:** `F5` (`2D Classic`) must remain functional and pixel-parity-aligned. `godot --headless --path godot_client --quit-after 30` must exit `0` with zero script or shader errors (guard GPU-only `RenderingServer` calls and `SubViewport` readbacks appropriately under the headless Dummy renderer).
4. **Tiered Graphics Quality (`Medium` / `High` / `Ultra`):** Never lock users into unscalable GPU cost. Expose a clean quality preset controller targeting **≥ 60 FPS** in `High` and **≥ 45–60 FPS** in `Ultra` at `1280×720` on Intel Arc 130V.
5. **No Blind Camera Occlusion:** Every architectural addition to `SouthStand` must preserve 100% unobstructed sightlines for `Broadcast (TV)` (`x ∈ [-32, 32], y = 22, z = 38`) and `Tactical 3D` (`x ∈ [-18, 18], y = 38, z = 48`). End stands remain behind `|x| ≥ 64.5 m` (clear of `Behind Goal` at `x = ±60, y = 6.5`).
6. **Stage-Gated Visual Verification:** Implement strictly one sub-stage per session (`4.6A`, then `4.6B`, then `4.6C`). Every sub-stage must capture real **Forward+ GPU screenshots** across required camera/weather angles and inspect them visually before declaring completion.

---

## 2. Target File & Resource Architecture

Additions and upgrades inside `godot_client/` (no files outside `godot_client/` except `PROGRESS.md`):

```text
godot_client/
├── project.godot                            # Register shader_globals: surface_wetness, goal_flash_team, goal_flash_strength, match_progress
├── shaders/
│   ├── pitch_surface.gdshader               # Upgrade: anisotropic grass blades, wear map, wetness/puddles, technical area boxes
│   ├── goal_net.gdshader                    # Upgrade: vertex-shader billowing spring wave + floodlit twine sheen
│   ├── player_kit.gdshader                  # Upgrade: fabric micro-weave, Fresnel rim light, sweat/rain sheen, late-match grass stain
│   ├── crowd_spectator.gdshader             # Upgrade: sculpted arm-raising cheer animation + rim/lighting polish
│   ├── contact_shadow.gdshader              # New: soft elliptical ground AO shadow under each player's feet
│   ├── floodlight_cone.gdshader             # New: additive Fresnel/distance-faded volumetric light shafts
│   ├── led_board.gdshader                   # New: animated perimeter & ribbon LED graphics + team-color goal flash wipe
│   ├── jumbotron_screen.gdshader            # New: subtle LED pixel-grid overlay on live SubViewport scoreboard screen
│   ├── crowd_flag.gdshader                  # New: vertex cloth wave for ultras flags/scarves + corner flag cloth
│   ├── crowd_flash.gdshader                 # New: additive billboard camera-flash twinkle sprites at night
│   ├── ball_trail.gdshader                  # New: smooth alpha-faded velocity streak for high-speed shots/punts
│   └── ball_pbr.gdshader                    # New (extracted from inline pitch_3d.tscn): stitched leather panels + wetness
└── scripts/
    ├── graphics_settings_3d.gd              # New: Medium/High/Ultra preset manager + user://graphics_prefs.cfg persistence
    ├── weather_lighting_controller.gd       # New: 5 weather/time-of-day presets + AgX/SSAO/SSIL/SSR/ReflectionProbe + rain rig
    ├── procedural_textures_3d.gd            # New: cached procedural PBR ImageTexture generator (concrete, steel, glass, tarmac, numbers)
    ├── match_fx_manager_3d.gd               # New: billowing net hits, ball trail ribbon, turf/chalk/pyro/woodwork GPU particles, camera shake
    ├── replay_director_3d.gd                # New: automatic slow-mo goal replay director (0.40x) + wipe overlay + skip controls
    ├── stadium_builder_3d.gd                # Upgrade: two-tier curved-corner bowl, trusses, skyboxes, tunnel, dugouts, jumbotrons, props
    ├── camera_rig_3d.gd                     # Upgrade: micro shake impulse, celebration bokeh DOF target, replay camera mode
    ├── player_visual_3d.gd                  # Upgrade: 2D directional BlendSpace2D + 14 unused clips + BoneAttachment back jersey number
    ├── animation_director.gd                # Upgrade: emit receive/header/gk_catch/gk_miss/gk_dropkick/trip/net_impact/woodwork/pyro triggers
    ├── pitch_renderer_3d.gd                 # Upgrade: wire FX, weather, quality, contact shadows, dynamic sky/probe updates
    └── main.gd / main.tscn                  # Upgrade: Cinema Mode (H), Weather cycle (N/Shift+N), Replay toggle (G), Quality dropdown
```

### Additional `project.godot` Shader Globals
Keep global uniforms minimal and strictly presentation-only (existing `crowd_excitement` remains unchanged):

| Uniform | Type | Default | Purpose |
| :--- | :--- | :--- | :--- |
| `crowd_excitement` | `float` | `0.0` | Existing cheering wave/arm-raise intensity (`0..1`) |
| `surface_wetness` | `float` | `0.0` | Turf/kit/ball/concrete wetness & rain sheen (`0..1`) |
| `goal_flash_team` | `int` | `-1` | `-1` = idle, `0` = Home Blue flash, `1` = Away Red flash |
| `goal_flash_strength` | `float` | `0.0` | Animated LED goal celebration pulse (`0..1`) |
| `match_progress` | `float` | `0.0` | Match elapsed fraction (`0..1`) for subtle late-game turf wear & kit stains |

---

## 3. Technical Specifications by Subsystem

### 3.1 Lighting, AgX Tonemapping, Fast GI & 5 Weather Presets (`weather_lighting_controller.gd`)
Upgrade from bare ACES + flat sky to a rich Forward+ lighting pipeline without heavy GPU stalls:

* **Tonemapping:** Switch to **`Environment.TONE_MAPPER_AGX`** (`4`) with gentle `tonemap_exposure` / `tonemap_white` tuned per preset so bright floodlights, white lines, and yellow GK kits never clip harshly.
* **Screen-Space Lighting Stack (scaled by `GraphicsSettings3D`):**
  * **SSAO:** subtle contact occlusion in `High` and `Ultra` (radius `1.2 m`, intensity `1.3`).
  * **SSIL:** enabled in `Ultra` (gives subtle natural green turf bounce light onto lower legs, socks, and goalposts!).
  * **SSR:** enabled in `Ultra` **only when `surface_wetness > 0.25`** (wet night rain reflections on pitch puddles and concourse glass).
  * **Single Stadium `ReflectionProbe`:** placed at `(0, 12, 0)`, box extents `(180, 70, 140)`, `UPDATE_ONCE` re-triggered whenever weather/time-of-day switches (cheap reflections on glass skyboxes, wet pitch, and steel trusses without SDFGI overhead!).
  * **Fog / Volumetric Haze:** gentle exponential depth fog in daylight/overcast for stadium scale; **Volumetric Fog** enabled in `Ultra` (`Golden Hour`, `Floodlit Night`, `Night Rain`) with low density (`0.0025–0.0045`) and subtle anisotropy (`0.55`). Pair with 4 low-cost additive Fresnel-faded **volumetric floodlight shaft cones** (`floodlight_cone.gdshader`) anchored at each tower head aimed across the pitch — works even on `High` without volumetric fog!
* **5 Weather / Time-of-Day Presets (hotkey `N` forward / `Shift+N` backward + TopBar dropdown):**

| Preset | Sun Angle & Color | Sky / Atmosphere | Special Effects |
| :--- | :--- | :--- | :--- |
| **`Crisp Daylight`** *(default)* | High `48°`, warm white `(1.0, 0.97, 0.92)`, energy `1.45` | Bright blue Rayleigh sky, soft white horizon haze | `surface_wetness = 0.0`, subtle dust motes optional |
| **`Golden Hour`** | Low `16°`, rich amber `(1.0, 0.68, 0.38)`, energy `1.65` | Warm sunset gradient, cool violet shadow fill | Long dramatic player/goal shadows, faint rim glow, floodlights warmed on at `35%` |
| **`Overcast`** | High `60°`, diffuse cool grey `(0.88, 0.91, 0.96)`, energy `0.75` | Heavy slate cloud tint, lifted ambient (`0.68`) | Soft wide shadows (`shadow_blur = 2.5`), `surface_wetness = 0.15` |
| **`Floodlit Night`** | Moonlight `52°`, cool blue `(0.68, 0.78, 1.0)`, energy `0.22` | Deep indigo twilight sky | Full 4-tower `SpotLight3D` array + emissive panels + volumetric light cones + glow bloom + night camera flashes |
| **`Night Rain`** | Moonlight `52°`, cold slate `(0.62, 0.72, 0.94)`, energy `0.18` | Dark stormy sky + increased haze | Full floodlights + volumetric cones + **`surface_wetness = 0.85`** + camera-attached GPU rain streaks + ground splash ripples + wet-kit/ball sheen |

* **Shadows:** PSSM 4-split (`directional_shadow_mode = 2`), `directional_shadow_blend_splits = true`, `directional_shadow_max_distance = 160.0`; shadow atlas `4096` (`Ultra`), `2048` (`High`), `1024` (`Medium`).

### 3.2 Ultra PBR Turf & Ground Contact Shadows (`pitch_surface.gdshader`, `contact_shadow.gdshader`)
* **Anisotropic Mowed Grass Blades:**
  * Generate alternating directional grass grain across the 20 `5.25 m` stripes using stretched high-frequency procedural noise (`p * vec2(18.0, 5.5)` vs transposed) feeding both slight albedo sheen and tangent-space **`NORMAL`** micro-perturbation (`NORMAL_MAP_DEPTH`-equivalent via `TANGENT`/`BINORMAL` perturb or analytical `NORMAL` offset in view space), so opposing stripes catch light differently from Broadcast vs Behind Goal just like real stadium mowing!
* **Pitch Wear Maps (Procedural, Exact Coordinates):**
  * Goalmouth wear patches centered at `(±50.0, 0.0)` and penalty spots `(±41.5, 0.0)`: subtle brown/olive bare-soil mixing (`0.08–0.22`, slightly amplified by `match_progress`), higher roughness when dry.
  * Subtle center-circle & flank traffic darkening plus slight touchline strip wear outside `|z| = 34.0`.
  * Subtle organic blotches (`value_noise(p * 0.14)`) breaking up uniform solid color across the `105 m × 68 m` pitch.
* **Wetness & Puddles (`surface_wetness`):**
  * When `surface_wetness > 0.0`: darken grass albedo (`× mix(1.0, 0.70, wetness)`), lower base roughness (`0.84 → 0.24`), raise `SPECULAR` (`0.15 → 0.55`).
  * Add sparse standing-water puddle patches (`smoothstep(0.66, 0.76, value_noise(p * 0.22 + 3.7))`) with ultra-low roughness (`0.05`) and faint animated circular rain-drop ripple normal distortion when `surface_wetness > 0.5`.
* **Technical Area Markings:**
  * Paint crisp dashed/solid white technical area boxes (`10 m × 2.5 m`) `1.5 m` outside the far touchline (`z = -35.5 .. -38.0`, centered at `x = -12.0` and `x = +12.0`) directly in `pitch_surface.gdshader`, aligned with the North Stand team dugouts!
* **22 Ground Contact Shadows (`contact_shadow.gdshader`):**
  * Attach a soft dark radial-elliptical AO quad (`1.05 m × 0.90 m`, `y = 0.017 m`, `unshaded`, `blend_mix`, `depth_draw_never`) beneath each of the 22 players, fading opacity slightly when a player's rig is elevated (jump celebration / diving GK) and gently reinforcing grounding under `Overcast` and `Floodlit Night` lighting.

### 3.3 Billowing Goal Nets, Ball PBR/Trail & GPU Match Particles (`goal_net.gdshader`, `match_fx_manager_3d.gd`)
* **Subdivided Goal Net Meshes (`pitch_3d.tscn`):**
  * Subdivide `QuadMesh_net_back` (`24×10`), `QuadMesh_net_top` (`8×24`), and `QuadMesh_net_side` (`8×10`) so vertex-shader waves bend smoothly instead of shearing rigid corners.
* **Billowing Net Physics (`goal_net.gdshader`):**
  * Add uniforms `impact_pos_world` (`vec3`), `impact_dir_world` (`vec3`), `impact_age` (`float`, seconds since impact), `impact_strength` (`float`), and `net_wind` (`float`).
  * Displace interior net vertices (pin `y <= 0.05` and front posts `|x| <= 52.56` smoothly to zero via edge mask!) along `impact_dir_world` with a Gaussian falloff around `impact_pos_world` × damped travelling ripple `sin(r * 5.0 - t * 22.0) * exp(-t * 2.2) * exp(-r * 0.45)`.
  * Upgrade twine shading from `unshaded` to subtle lit fabric/sheen so floodlights catch the white net mesh against dark night crowds!
  * Trigger strong bulge (`impact_strength = 0.85`) on `EVT_GOAL` / `EVT_OWN_GOAL` at the exact swept goal entry coordinate, and subtle shudder (`0.30`) on `EVT_WOODWORK_HIT`.
* **Stitched Leather Ball PBR & High-Speed Shot Trail:**
  * Extract the inline Telstar shader into `ball_pbr.gdshader`, adding recessed seam normal perturbation along panel borders, panel micro-grain, roughness variation, and `surface_wetness` specular gloss.
  * Build a camera-facing lightweight ribbon trail (`ImmediateMesh` / ring buffer of last `12` ball 3D positions, `ball_trail.gdshader`) appearing smoothly whenever instant ball speed exceeds `19.0 m/s` (shots, thunderbolts, long clearances) and suppressed at playback speed `> 4×` or on discontinuous scrub/teleport.
* **GPU Particle Effects (`match_fx_manager_3d.gd`):**
  * **Turf & Soil Burst (`GPUParticles3D` pool of 4):** 14–22 tiny dark-green grass blades + soil flecks kicked up on `EVT_TACKLE_WON`, `EVT_SHOT`, and hard bounces (`v_z_impact > 4.0 m/s`).
  * **Chalk Dust Puff:** small soft white puff when a fast ball impacts within `0.8 m` of a painted white pitch line (penalty/touch/goal lines).
  * **Woodwork Flash & Micro Shake:** crisp white spark puff at the post/crossbar hit location + `0.18 s` subtle damped camera impulse on `EVT_WOODWORK_HIT` (`BROADCAST` / `BEHIND_GOAL`).
  * **Goal Celebration Pyro & Confetti:** behind the conceded end-line (`x = ±57.5 m`, 4 emitters along `z = -18, -6, +6, +18`), shooting team-colored confetti ribbons and drifting translucent stadium smoke plumes for `~3.0 s` on `EVT_GOAL` / `EVT_OWN_GOAL`.
  * **Rain Rig (`Night Rain` only):** camera-centered `GPUParticles3D` box (`55 m × 26 m × 55 m`) with `1,600` (`High`) / `2,600` (`Ultra`) angled falling streaks stretched along velocity + turf splash ring bursts near ground level (`y = 0.04 m`).
  * *Safety:* Disable/skip particle emission at `playback_speed > 4.0` and clear all bursts on scrub/restart/rollback (`p_discontinuous`).

### 3.4 Procedural Stadium Bowl 2.0 & Live In-World Scoreboards (`procedural_textures_3d.gd`, `stadium_builder_3d.gd`)
Zero external `.glb` or image files — `procedural_textures_3d.gd` synthesizes and caches seamless `512×512` `ImageTexture` PBR triplets (`albedo`, `normal`, `roughness`) once at startup via `FastNoiseLite` + deterministic canvas drawing:
* **Architectural Concrete:** board-formed seam lines, subtle aggregate grain, faint vertical rain weathering streaks.
* **Brushed Dark Steel:** directional micro-scratches, matte metallic `0.65`, roughness `0.42`.
* **Polycarbonate Roof Glazing:** translucent ribbed skylight banding.
* **Skybox Glass Facade:** vertical mullion grid + warm interior office/lounge emissive mask activated at `Golden Hour` / `Floodlit Night` / `Night Rain`.
* **Concourse Paving / Tarmac:** interlocking stone/asphalt grain for apron surround.

**Architectural Bowl Upgrades:**
* **Two-Tier Bowl Geometry:**
  * Lower tier (10 rows) + concrete vomitory entry tunnels (dark recessed openings every ~28 m!) + tubular steel front balustrade railings + **360° animated LED ribbon fascia** (`led_board.gdshader`) between lower and upper tiers.
  * Upper tier (7 rows) on `NorthStand`, `HomeEndStand`, and `AwayEndStand`.
  * **North Stand Skybox / Executive Suite Ring:** recessed glass-fronted boxes with glowing warm interiors at night along the top of the lower/upper tier transition.
  * **Curved / Chamfered Corner Seating Quadrants:** replace the flat blank `CornerWall` slabs from 4.5C with multi-segment curved concrete bowls (`5` radial arc segments per corner) holding real tiered seating & fans so the stadium reads as a continuous arena in `Free Orbit`, `Broadcast`, and `Behind Goal`!
  * **Steel Space-Frame Roof Trusses:** angled steel truss beams + cross-bracing ribs + translucent polycarbonate front skylight lip along `NorthStand`, `HomeEndStand`, and `AwayEndStand`.
  * **`SouthStand` Sightline Rule:** keep `SouthStand` lower-tier + low rear concourse rail only (no overhanging roof forward of `z = +53.5 m`) so `Broadcast` and `Tactical 3D` remain 100% unobstructed.
* **Two Giant Corner Jumbotrons (Live In-World Scoreboards):**
  * Steel-framed LED video screens mounted above the NW (`-62, 19.5, -45`) and NE (`+62, 19.5, -45`) corner roof edges angled toward the pitch center (visible in `Broadcast`, `Free Orbit`, and `Behind Goal`!).
  * Both share one lightweight **`SubViewport` (`512×192`, `UPDATE_ONCE` on dirty change!)** displaying live `HOME  0 - 0  AWAY`, clock `MM:SS`, half badge, and an animated team-color **`GOAL!`** flash banner. Overlay subtle LED diode scanlines via `jumbotron_screen.gdshader`.
* **Pitch-Side Matchday Architecture & Props:**
  * **Team Dugouts:** two curved polycarbonate-and-steel shelters at `z = -40.5 m`, `x = ±12.0 m` (facing pitch), populated with seated substitute silhouettes + standing coach!
  * **Midfield Player Tunnel:** recessed arched/framed canopy at `(0.0, 0.0, -42.5)` with team-stripe side walls and tunnel floor mat.
  * **Reactive LED Perimeter Boards (`led_board.gdshader`):** crisp scrolling sponsor-style geometric graphic blocks + dynamic **`goal_flash_team` / `goal_flash_strength`** sweeping celebration flash in Home Blue / Away Red on goals!
  * **Corner Flags (`crowd_flag.gdshader`):** vertex-animated rippling cloth pennants reacting to wind preset (`Night Rain` / `Overcast` windier than `Crisp Daylight`).
  * **Sideline Stewards / Photographers:** ~24 low-poly seated/standing figures (`MultiMeshInstance3D`) spaced safely behind the perimeter boards (`|x| = 58.0`, `|z| = 39.8`).
  * **Lattice Floodlight Towers:** replace solid cylindrical masts with tapered 4-leg truss steel frames + cross-bracing struts + grid of individual emissive LED light modules + optional Fresnel volumetric light cones (`floodlight_cone.gdshader`).

### 3.5 Living Crowd 2.0 (`crowd_spectator.gdshader`, `crowd_flag.gdshader`, `crowd_flash.gdshader`)
* **Sculpted Articulated Spectator Mesh (still 1 draw call!):**
  * Build a ~84-tri seated spectator mesh containing torso, shoulders, lap/knees, rounded head, AND **two arms** encoded via vertex UV/height/custom flag (`CUSTOM0.x` or `UV.x` arm-tag!) so:
    * At `crowd_excitement ≈ 0.0`: arms rest naturally at sides/lap with tiny ambient sway.
    * As `crowd_excitement → 1.0`: fans stand/jump slightly AND **raise both arms waving above their heads** in a rolling wave across the stadium!
* **Attendance Target:** **~5,200–6,400** spectators across lower tiers, upper tiers, and 4 corner quadrants (`cast_shadow = OFF`, single `MultiMeshInstance3D`).
* **Colored Plastic Empty-Seat Shells:** render molded stadium seat shells (`MultiMeshInstance3D`, team-colored mosaic pattern with subtle white stripe/crest motif) under unoccupied seats so gaps look like real stadium seating rather than bare grey steps.
* **Waving Ultras Flags (`crowd_flag.gdshader`):** `~70` large colorful cloth flags in the `HomeEndStand` (Blue/White) and `AwayEndStand` (Red/White) animated with vertex sine waves whose speed/amplitude rises with `crowd_excitement`.
* **Nighttime Camera Flashes (`crowd_flash.gdshader`):** single `MultiMeshInstance3D` of `~180` billboarded additive flash quads distributed across the bowl, dormant in daylight and twinkling sparsely at night (`Floodlit Night` / `Night Rain`), spiking sharply on `ShotOnTarget`, `Save`, `WoodworkHit`, and `Goal`.

### 3.6 Player Visuals, Back-of-Shirt Numbers & Unused Local Animations (`player_kit.gdshader`, `player_visual_3d.gd`, `animation_director.gd`)
* **Kit & Skin Shader Upgrades (`player_kit.gdshader`):**
  * Subtle procedural knit-fabric micro-weave (`UV * 48.0`) + **Fresnel rim light** (`pow(1.0 - max(dot(N, V), 0.0), 3.0)`) tinted by ambient sky/floodlight color so silhouettes pop cleanly off dark turf.
  * `surface_wetness` lowers skin/fabric roughness and adds slight specular sheen in `Night Rain`.
  * Subtle late-match grass/dirt staining (`match_progress`) near lower shorts/socks.
* **Real Back-of-Shirt Jersey Numbers (Zero External Assets):**
  * At startup, procedurally bake a crisp `11`-cell horizontal numeral atlas (`"1"`..`"11"`, bold athletic sans font rendered via a single `SubViewport` once at load!).
  * Attach a tiny curved quad mesh (`0.28 m × 0.30 m`) to each player's **`Spine2`** bone via `BoneAttachment3D` (facing backward on the jersey surface with tiny `0.015 m` normal offset; fallback offset on capsule torso if skeleton absent).
  * Tint numeral ink automatically for contrast (white on Blue/Red/Teal kits, dark charcoal on Yellow Home GK kit).
  * When `Cinema Mode (H)` hides floating `Label3D`s, every player remains immediately identifiable by their physical back number!
* **Wire the 14 Unused Animations Already Present in `godot_client/assets/animations/` (No Downloads!):**
  * **2D Directional Locomotion (`AnimationNodeBlendSpace2D`):**
    * Derive local velocity components `(fwd_speed, right_speed)` from `p_pos_3d` delta projected onto the player's facing basis!
    * Blend existing clips:
      * `(0, 0)` → `Offensive Idle.fbx` (or `Goalkeeper Idle.fbx` / `Goalkeeper Sidestep.fbx` for GKs moving laterally!)
      * `(0, +4.2)` → `Jog Forward.fbx`
      * `(0, -3.5)` → `Jog Backward.fbx`
      * `(±3.2, +3.0)` → `Jog Forward Diagonal.fbx` (mirrored for opposite side if single-sided)
      * `(±3.2, -2.5)` → `Jog Backward Diagonal.fbx` (mirrored if needed)
      * `(-4.0, 0)` → `Jog Strafe Left.fbx`
      * `(+4.0, 0)` → `Jog Strafe Right.fbx`
      * `(0, +7.2)` → `Run with ball.fbx` *(dampen subtle arm swing / upright speed when off-ball)*
  * **Goalkeeper Context Clips:**
    * `Goalkeeper Sidestep.fbx`: lateral shuffling when GK moves sideways along goal line.
    * `Goalkeeper Catch.fbx`: triggered on `EVT_SAVE` when frame `t_floor + 2` shows `owner_slot == gk_slot` (caught vs parried!).
    * `Goalkeeper Miss.fbx`: triggered on conceding GK on `EVT_GOAL` / `EVT_OWN_GOAL` when ball entered inside the goal frame.
    * `Goalkeeper Drop Kick.fbx`: triggered on `EVT_RESTART_RELEASE` for `GoalKick` (`primary_slot` is GK and ball speed `> 16 m/s`).
    * `Goalkeeper Pass.fbx`: triggered on short GK distribution passes.
  * **Outfield Context Clips:**
    * `Receive Soccerball.fbx`: triggered on `EVT_PASS_COMPLETE` (when ball control transitions smoothly to `secondary_slot` at `z < 1.25 m`).
    * `Soccer Header.fbx`: triggered when `EVT_PASS` / `EVT_SHOT` / `EVT_PASS_COMPLETE` occurs with ball elevation `frame[3] >= 1.25 m`!
    * `Soccer Trip.fbx` (chained gently into `Standing Up.fbx`): triggered on the dispossessed ball carrier (`secondary_slot`) on `EVT_TACKLE_WON` when not running `> 4×` speed!
  * *(Keep existing missing-clip warning tidy: treat `Chip.fbx`, `Jog`, and procedural `Celebrate` cleanly with optional quiet info log if desired rather than alarming warnings.)*

### 3.7 Auto Slow-Mo Goal Replay, Bokeh DOF, Cinema Mode & Quality Presets (`replay_director_3d.gd`, `graphics_settings_3d.gd`)
* **Automatic Slow-Mo Goal Replay (`replay_director_3d.gd`):**
  * Zero C++ changes: uses the already-buffered `MatchRecording` via `MatchPlaybackController`!
  * Flow at `1×` or `2×` speed (skipped at `> 2×`, toggled with **`G`** or HUD button):
    1. Goal scored at frame `T`: live `2.0 s` celebration zoom runs as in Stage 4.5C.
    2. Quick `0.22 s` broadcast fade/wipe transition (`ColorRect` alpha flash in `UI`).
    3. Replays `[maxi(0, T - 100) .. mini(N - 1, T + 18)]` (~`5.9 s` of match action) at **`0.40×` slow motion** (~`14.7 s`? Keep tighter: **`[T - 65 .. T + 14]`** = `3.95 s` of match action at **`0.45×` ≈ `8.8 s`**, or **`[T - 55 .. T + 12]` at `0.50×` ≈ `6.7 s`** so pacing stays snappy!) from an automatic alternate angle (`Behind Goal` attacking-end view or tight `Broadcast` low track).
    4. Shows a sleek **`REPLAY  •  SHOT XX km/h`** broadcast badge (speed computed from frame delta right after `EVT_SHOT`!) during the replay.
    5. Quick `0.22 s` wipe returns seamlessly to kickoff `T + 60` (`PlayState::Kickoff`).
  * Any manual input (`Space`, `F1`–`F5`, `V`, scrub drag, restart, rollback, `G`) **immediately aborts** the replay and restores user control cleanly.
* **Camera Depth-of-Field (Bokeh) & Micro-Shake (`camera_rig_3d.gd`):**
  * Attach a `CameraAttributesPractical` to `Camera3D` (`dof_blur_far_enabled` / `dof_blur_near_enabled` **off** during normal wide gameplay so all 22 players stay sharp, smoothly enabled during the `2.0 s` goal celebration close-up & tight replay tracking `dof_blur_far_distance = dist_to_scorer + 6.0` on `High`/`Ultra`!).
  * Damped micro camera shake (`±0.14 m` max decaying over `0.20 s`) on `EVT_WOODWORK_HIT` and `EVT_GOAL` (disabled in `TACTICAL_3D`, `FREE_ORBIT`, and `CLASSIC_2D`).
* **Cinema Broadcast Mode (`H` hotkey):**
  * Hides `TacticalPanel`, `EventPanel`, `BottomBar`, `TopBarBg`/`TopBar`, and floating `Label3D`s — showing only a sleek compact top-left TV scorebug (`HOME 0 - 0 AWAY  •  MM:SS`) so the full 3D stadium fills 100% of the screen! Press `H` again (or `Esc`) to bring controls right back.
* **Graphics Quality Presets (`graphics_settings_3d.gd`):**
  * Compact selector in `TopBar` (`Med` / `High` / `Ultra`, persisted in `user://graphics_prefs.cfg`).
  * Defaults to **`Ultra`** on Forward+ desktop Vulkan GPUs (`High` fallback option for laptops):

| Feature | `Medium` | `High` | `Ultra` |
| :--- | :---: | :---: | :---: |
| Tonemapper | AgX | AgX | AgX |
| Shadow Atlas (PSSM 4-split) | `1024` | `2048` | `4096` |
| SSAO | Off | On | On |
| SSIL (turf bounce GI) | Off | Off | On |
| SSR (wet rain pitch) | Off | Off | On *(wetness > 0.25)* |
| Volumetric Fog | Off | Off *(cones only)* | On + cones |
| `ReflectionProbe` (baked on switch) | Off | On | On |
| Turf Anisotropy + Wear + Contact Shadows | Basic | Full | Full |
| Billowing Nets + Ball Trail + Pyro/Turf FX | Reduced | Full | Full |
| Rain Streaks (`Night Rain`) | `600` | `1,600` | `2,600` |
| Crowd Spectators (1 draw call) | `~3,000` | `~5,200` | `~6,400` |
| Bokeh DOF (celebration/replay) | Off | On | On |
| Camera Flashes (night) | Off | `100` | `200` |

---

## 4. Phased Implementation Plan (Stages 4.6A – 4.6C)

### Stage 4.6A: Lighting, AgX, Weather Presets, Ultra PBR Turf, Contact Shadows, Billowing Nets & Match Particles
**Scope:** Zero C++ changes, zero external files. Turn the pitch, lighting, atmosphere, nets, and ball physics into broadcast eye candy.

#### Tasks
1. Create `graphics_settings_3d.gd` (`Medium`/`High`/`Ultra` + persistence) and register new `[shader_globals]` in `project.godot`.
2. Create `weather_lighting_controller.gd` with all 5 presets (`Crisp Daylight`, `Golden Hour`, `Overcast`, `Floodlit Night`, `Night Rain`), `AgX`, SSAO/SSIL/wet-SSR, single baked `ReflectionProbe`, volumetric fog (`Ultra`), and additive `floodlight_cone.gdshader` beams.
3. Upgrade `pitch_surface.gdshader` with anisotropic grass blade mowing sheen, goalmouth/penalty/traffic wear maps, wetness/puddle ripples, and painted technical area boxes.
4. Add `contact_shadow.gdshader` ground AO quads beneath all 22 players.
5. Subdivide goal net quads in `pitch_3d.tscn`, upgrade `goal_net.gdshader` with billowing vertex-shader impact waves & floodlit sheen, extract `ball_pbr.gdshader` with stitched seams/wetness, and create `match_fx_manager_3d.gd` (ball speed trail, turf/soil bursts, chalk puffs, woodwork flash + micro shake, goal pyro/confetti/smoke, camera-attached rain rig).
6. Wire `N`/`Shift+N` weather cycling and compact Quality selector into `main.tscn`/`main.gd`.

#### Definition of Done (DoD)
* Zero edits to `core/`, `gdextension/`, `cli_harness/`, or `tests/`.
* `godot --headless --path godot_client --quit-after 30` exits `0` with zero script/shader errors.
* Automated verification script confirms all 5 weather presets, all 3 quality presets, billowing net triggers on goal/woodwork, ball trail gating (`> 19 m/s`, off at `> 4×`), and clean reset on scrub/rollback.
* Forward+ GPU screenshots inspected for `Crisp Daylight`, `Golden Hour`, `Floodlit Night`, `Night Rain`, and billowing goal net + pyro; **`High` ≥ 60 FPS** and **`Ultra` ≥ 45–60 FPS** on Intel Arc 130V (`1280×720`).

---

### Stage 4.6B: Procedural Stadium Bowl 2.0, Procedural PBR Maps, Live Jumbotrons, Reactive LEDs & Living Crowd 2.0
**Scope:** Zero C++ changes, zero external stadium `.glb` or PNG textures. Replace boxy stands with an authentic multi-tier European football arena full of life.

#### Tasks
1. Create `procedural_textures_3d.gd` generating cached seamless `512×512` PBR triplets (`concrete`, `steel`, `glazing`, `skybox_glass`, `tarmac`).
2. Upgrade `stadium_builder_3d.gd` with:
   * Two-tier bowl, vomitory tunnels, steel balustrades, **360° LED ribbon fascia**, North Stand **lit glass skyboxes**, chamfered/curved **seated corner quadrants**, steel **space-frame roof trusses** + polycarbonate eaves (keeping `SouthStand` open for `Broadcast`/`Tactical 3D`), and lattice floodlight gantry towers.
   * Two corner **Jumbotrons** backed by a single dirty-updated `SubViewport` (`512×192`) + `jumbotron_screen.gdshader`.
   * North-side **team dugouts** (with bench silhouettes/coaches), **midfield player tunnel**, sideline **stewards/photographers** (`MultiMeshInstance3D`), cloth-wave **corner flags** (`crowd_flag.gdshader`), and **reactive LED perimeter boards** (`led_board.gdshader`).
3. Upgrade `crowd_spectator.gdshader` + spectator `ArrayMesh` (articulated arm-raising cheer silhouettes, `~5,200–6,400` instances in 1 draw call), add team-mosaic **empty-seat plastic shells**, ultras **waving flags** (`crowd_flag.gdshader`), and night **camera flash sprites** (`crowd_flash.gdshader`).

#### Definition of Done (DoD)
* Zero edits to `core/`, `gdextension/`, `cli_harness/`, or `tests/`.
* Headless smoke test exits `0` with zero script/shader errors.
* Camera sightline verification confirms 100% unobstructed `Broadcast`, `Tactical 3D`, and `Behind Goal` views.
* Forward+ screenshots inspected from `Broadcast`, `Tactical 3D`, `Behind Goal`, and high `Free Orbit` bowl overview in both `Crisp Daylight` and `Floodlit Night` (verifying jumbotron live score/clock, lit skyboxes, curved corners, reactive LED goal flash, arm-raising crowd, ultras flags, and camera flashes); **`High` ≥ 60 FPS** and **`Ultra` ≥ 45–60 FPS**.

---

### Stage 4.6C: Kit Fabric PBR, Back Numbers, 14 Unused Animations, Auto Slow-Mo Replay, Bokeh DOF & Cinema Mode
**Scope:** Zero C++ changes, zero new downloads. Bring close-up player fidelity, motion fluidity, and TV broadcast polish up to match the stadium.

#### Tasks
1. Upgrade `player_kit.gdshader` (fabric micro-weave, Fresnel rim light, `surface_wetness` sheen, `match_progress` lower-kit grass stain) and add procedurally baked **back-of-shirt jersey numbers** (`1..11` atlas on `BoneAttachment3D` `Spine2`, with fallback offset on capsule rig).
2. Upgrade `player_visual_3d.gd` + `animation_director.gd` to wire the **14 existing unused `.fbx` clips** (`AnimationNodeBlendSpace2D` directional strafe/backpedal/diagonal locomotion, `Receive Soccerball`, `Soccer Header`, `Goalkeeper Sidestep`, `Goalkeeper Catch`, `Goalkeeper Drop Kick`, `Goalkeeper Pass`, `Goalkeeper Miss`, `Soccer Trip` → `Standing Up`).
3. Implement `replay_director_3d.gd` (`0.50×` auto slow-mo goal replay from alternate angle with broadcast wipe, `"REPLAY • SHOT XX km/h"` pill, instant skip on any user input, `G` toggle) and `CameraAttributesPractical` bokeh DOF during celebration/replay.
4. Implement **Cinema Mode (`H` hotkey)** collapsing all control panels and floating `Label3D`s into a sleek minimal broadcast TV scorebug.

#### Definition of Done (DoD)
* Zero edits to `core/`, `gdextension/`, `cli_harness/`, or `tests/`.
* Headless smoke test exits `0` with zero script/shader errors.
* Automated check confirms all 14 newly wired local `.fbx` clips load cleanly, `BlendSpace2D` transitions forward/strafe/backward accurately, back-of-shirt decals attach to all 22 players, slow-mo replay enters/exits cleanly (and aborts cleanly on scrub/camera switch/restart/rollback), and `H` toggles Cinema Mode cleanly.
* Forward+ screenshots inspected for close-up player fabric/rim/back-number detail, goalkeeper dive/catch, slow-mo replay with bokeh DOF & speed badge, and Cinema Mode; **`High` ≥ 60 FPS** and **`Ultra` ≥ 45–60 FPS**.

---

## 5. Performance Budget & Visual QA Gate

| Target (`1280×720`, Intel Arc 130V) | `Medium` | `High` *(Balanced)* | `Ultra` *(Max)* |
| :--- | :---: | :---: | :---: |
| **Average FPS** | `≥ 90 FPS` | `≥ 60 FPS` | `≥ 45–60 FPS` |
| **Frame Time Budget** | `≤ 11.1 ms` | `≤ 16.6 ms` | `≤ 22.2 ms` |
| **Crowd Draw Calls** | `1` | `1` (+ seat shells `1`) | `1` (+ seat shells `1` + flags `1` + flashes `1`) |

* **Graceful Tuning Rule:** If `Ultra` measures below `45 FPS` during a sub-stage benchmark, trim volumetric fog resolution / shadow atlas (`4096 → 2048`) / SSIL quality first rather than removing visual effects.
* **Required Screenshot Verification Matrix (Per Sub-Stage):**
  * Capture live Forward+ `1280×720` PNGs to scratch space and inspect **every image directly** before closing a sub-stage.
  * Check specifically for: clipped highlights under floodlights, aliasing/moiré on grass stripes or net grids, z-fighting on contact shadows/decals/ad boards, floating geometry at stadium corners/dugouts, blocked camera sightlines, unreadable HUD text, and inverted/mirrored jersey back numbers or limb twists.

