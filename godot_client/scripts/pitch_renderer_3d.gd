extends Node3D
class_name PitchRenderer3D

const PLAYER_SCENE: PackedScene = preload("res://scenes/player_3d.tscn")
const PlayerVisScript = preload("res://scripts/player_visual_3d.gd")
const CamRigScript = preload("res://scripts/camera_rig_3d.gd")
const AnimDirectorScript = preload("res://scripts/animation_director.gd")
const BALL_RADIUS: float = 0.11

@onready var ball_root: Node3D = $BallRoot
@onready var ball_mesh: MeshInstance3D = $BallRoot/BallMesh
@onready var ball_shadow: MeshInstance3D = $BallRoot/BallShadow
@onready var players_container: Node3D = $PlayersContainer
@onready var ball_carrier_ring: MeshInstance3D = $BallCarrierRing
@onready var camera_rig: CamRigScript = $CameraRig3D
@onready var animation_director: AnimDirectorScript = $AnimationDirector

var player_nodes: Array[PlayerVisScript] = []
var ball_shadow_mat: ShaderMaterial = null
var prev_ball_xz: Vector3 = Vector3.ZERO
var has_prev_ball: bool = false

func _ready() -> void:
	_setup_players()
	if ball_shadow and ball_shadow.get_active_material(0) is ShaderMaterial:
		ball_shadow_mat = ball_shadow.get_active_material(0) as ShaderMaterial

func _setup_players() -> void:
	if not players_container:
		return

	player_nodes.clear()
	for i in range(22):
		var p_node := PLAYER_SCENE.instantiate() as PlayerVisScript
		p_node.name = "Player_%02d" % i
		players_container.add_child(p_node)
		p_node.setup_player(i)
		player_nodes.append(p_node)

func refresh_events(bridge: Node) -> void:
	if not animation_director or not bridge:
		return
	if bridge.has_method("get_events_packed"):
		var packed: PackedFloat32Array = bridge.get_events_packed()
		animation_director.load_events_packed(packed, bridge)

func reset_motion_state(target_tick: int = 0) -> void:
	has_prev_ball = false
	if ball_mesh:
		ball_mesh.basis = Basis.IDENTITY
	for p_node in player_nodes:
		if p_node:
			p_node.reset_motion()
	if animation_director:
		animation_director.reset_cursor(target_tick)

func update_frame_data(
	p_tick: int,
	p_ball_pos: Vector3,
	p_ball_owner: int,
	p_positions: Array[Vector2],
	p_facings: Array[float],
	_p_staminas: Array[float],
	p_discontinuous: bool = false,
	p_speeds: Array[float] = [],
	p_playback_speed: float = 1.0,
	p_is_playing: bool = true,
	p_ball_teleported: bool = false
) -> void:
	var dt: float = clampf(get_process_delta_time(), 0.001, 0.1)
	var ball_3d := Vector3(p_ball_pos.x, maxf(0.0, p_ball_pos.z) + BALL_RADIUS, -p_ball_pos.y)
	var ball_xz := Vector3(p_ball_pos.x, 0.0, -p_ball_pos.y)

	if ball_root:
		ball_root.position = ball_xz
	if ball_mesh:
		ball_mesh.position = Vector3(0.0, maxf(0.0, p_ball_pos.z) + BALL_RADIUS, 0.0)
		if has_prev_ball and not p_discontinuous and not p_ball_teleported:
			var delta_p := ball_xz - prev_ball_xz
			delta_p.y = 0.0
			var dist := delta_p.length()
			if dist > 0.0005 and dist <= 6.0:
				var roll_axis := Vector3.UP.cross(delta_p / dist)
				if roll_axis.length_squared() > 0.0001:
					var roll_factor := 1.0
					if p_ball_pos.z > 0.25:
						roll_factor = lerpf(1.0, 0.30, clampf((p_ball_pos.z - 0.25) / 0.75, 0.0, 1.0))
					var roll_angle := (dist / BALL_RADIUS) * roll_factor
					ball_mesh.basis = (Basis(roll_axis.normalized(), roll_angle) * ball_mesh.basis).orthonormalized()

	prev_ball_xz = ball_xz
	has_prev_ball = true

	if ball_shadow:
		ball_shadow.position = Vector3(0.0, 0.015, 0.0)
		var h_norm := clampf(maxf(0.0, p_ball_pos.z) / 12.0, 0.0, 1.0)
		var shadow_scale := lerpf(0.38, 1.10, h_norm)
		var shadow_alpha := lerpf(0.65, 0.14, h_norm)
		ball_shadow.scale = Vector3(shadow_scale, 1.0, shadow_scale)
		if ball_shadow_mat:
			ball_shadow_mat.set_shader_parameter("shadow_alpha", shadow_alpha)

	var centroid := Vector3.ZERO
	var outfield_count: int = 0
	var has_speeds := (p_speeds.size() >= 22)
	for i in range(min(22, player_nodes.size())):
		var p_3d := Vector3(p_positions[i].x, 0.0, -p_positions[i].y)
		var p_node := player_nodes[i]
		var inst_speed := p_speeds[i] if has_speeds else -1.0
		p_node.update_motion(
			dt,
			p_3d,
			p_facings[i],
			inst_speed,
			p_playback_speed,
			p_is_playing,
			p_discontinuous
		)
		if i != 0 and i != 11:
			centroid += p_3d
			outfield_count += 1

	if outfield_count > 0:
		centroid /= float(outfield_count)

	if ball_carrier_ring:
		if p_ball_owner >= 0 and p_ball_owner < 22:
			ball_carrier_ring.visible = true
			ball_carrier_ring.position = Vector3(p_positions[p_ball_owner].x, 0.02, -p_positions[p_ball_owner].y)
		else:
			ball_carrier_ring.visible = false

	if animation_director:
		animation_director.process_tick(
			p_tick,
			p_playback_speed,
			p_is_playing,
			p_discontinuous,
			player_nodes
		)

	if camera_rig:
		camera_rig.set_tracking_targets(ball_3d, centroid)
		if p_discontinuous:
			camera_rig.snap_to_target()
