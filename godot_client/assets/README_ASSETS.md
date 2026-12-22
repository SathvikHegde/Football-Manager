# 3D Character, Animation & Stadium Asset Checklist (Stage 4.5B / 4.5C)

This project supports drop-in Mixamo/glTF/FBX humanoid character rigs, animations, and an optional custom stadium mesh with zero code edits, while falling back cleanly to procedural rigs/stands when assets are absent.

## 1. Supported Character Mesh Paths (Priority Order)
1. `res://assets/characters/footballer.glb` (optional single-file glTF bundle with embedded clips)
2. `res://assets/models/player.fbx` (currently active Mixamo `mixamorig5_*` rig with separate `Ch38_Shirt`, `Ch38_Shorts`, `Ch38_Socks`, `Ch38_Body`, `Ch38_Shoes`, `Ch38_Hair`, `Ch38_Eyelashes` meshes)

## 2. Orientation & Scale Contract
- **Units:** `1.0 unit = 1.0 meter` (`~1.78 m` standing height).
- **Forward Axis:** External Mixamo/FBX/glTF rigs face `+Z` by default. `PlayerVisual3D` exposes `@export var model_yaw_offset_rad: float = PI` on `ModelPivot` to rotate `+Z` assets onto Godot's `-Z` canonical forward axis (`0.0` for `-Z`-facing exports).
- **Per-Instance Kits (`player_kit.gdshader`):** Keep shirt, shorts, and socks meshes neutral light grey/white in textures so `kit_primary`, `kit_secondary`, `shorts_color`, and `skin_tone` instance uniforms tint all 22 players via a single shared `ShaderMaterial`.

## 3. Mixamo Export & Godot 4 Bone Map Checklist
- **Export Settings (Mixamo):**
  - Format: `FBX Binary (.fbx)` (60 or 30 FPS), Skin: `Without Skin` for animation-only files (or `With Skin` for `player.fbx`).
  - **Prefer "In Place"** checked for locomotion (`Jog`, `Sprint`, `Walk`, `Goalkeeper Sidestep`). (`PlayerVisual3D` automatically strips horizontal XZ root drift on `mixamorig5_Hips` if exported with root motion.)
- **Godot 4 Skeleton Compatibility:**
  - All animation `.fbx` files must share the same bone naming as the base character (`mixamorig5_*` or Godot `SkeletonProfileHumanoid` retargeted in the `.fbx`/`.glb` Advanced Import dialog).

## 4. Standardized Animation Clip Contract
| Standardized Clip | Loaded From (`res://assets/animations/` or embedded in `.glb`) | Loop | Trigger / Usage |
| :--- | :--- | :--- | :--- |
| `Idle` | `Offensive Idle.fbx` / `Idle.fbx` | Loop | Standing outfielder (`v ≈ 0 m/s`) |
| `Walk` | `Walk.fbx` / `Walking.fbx` *(falls back to `Jog` if absent)* | Loop | `BlendSpace1D` (`1.8 m/s`) |
| `Jog` | `Jog Forward.fbx` / `Jog.fbx` | Loop | `BlendSpace1D` (`4.2 m/s`) |
| `Sprint` | `Sprint.fbx` / `Fast Run.fbx` / `Run with ball.fbx` | Loop | `BlendSpace1D` (`7.5 m/s`) |
| `Pass` | `Soccer Pass.fbx` / `Pass.fbx` | One-Shot | `EventType::Pass` at `T - 4` ticks |
| `Shoot` | `Shoot.fbx` / `Soccer Shot.fbx` *(falls back to `Chip.fbx`)* | One-Shot | `EventType::Shot` at `T - 5` ticks |
| `Tackle` | `Soccer Tackle.fbx` / `Tackle.fbx` | One-Shot | `EventType::TackleWon` at `T - 4` ticks |
| `GK_Idle` | `Goalkeeper Idle.fbx` / `GK_Idle.fbx` | Loop | Goalkeeper ready stance (`v ≈ 0 m/s`) |
| `GK_Dive_Right` | `Goalkeeper Diving Save.fbx` / `GK_Dive_Right.fbx` | One-Shot | `EventType::Save` (right side) at `T - 5` ticks |
| `GK_Dive_Left` | `GK_Dive_Left.fbx` *(auto-mirrored from `GK_Dive_Right` if absent)* | One-Shot | `EventType::Save` (left side) at `T - 5` ticks |
| `Celebrate` | `Celebrate.fbx` / `Victory.fbx` *(procedural raise fallback if absent)* | One-Shot | `EventType::Goal` at `T + 2` ticks |

## 5. Optional Custom Stadium Override (Stage 4.5C)
- **Drop-In Path:** `res://assets/stadium/stadium.glb`
- **Fallback:** When absent, `StadiumBuilder3D` (`godot_client/scripts/stadium_builder_3d.gd`) procedurally generates 4 tiered stands, corner concourse walls, advertising boards, corner flags, 4 floodlight towers, and a `3,069`-spectator `MultiMeshInstance3D` crowd.
- **Scale & Alignment:** `1.0 unit = 1.0 meter`, centered at `(0, 0, 0)` with pitch turf at `Y = 0.0`.
- **Required Clearances:**
  - Playing pitch: `X ∈ [-52.5, +52.5] m`, `Z ∈ [-34.0, +34.0] m` (apron `125 m × 84 m` covers `X ∈ [-62.5, +62.5] m`, `Z ∈ [-42.0, +42.0] m`).
  - Keep camera sightlines open for `Broadcast (TV)` (`z = +38, y = 22`), `Tactical 3D` (`z = +48, y = 38`), and `Behind Goal` (`x = ±60, y = 6.5`).

