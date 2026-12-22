extends Node3D
class_name PitchRenderer3D

const PLAYER_SCENE: PackedScene = preload("res://scenes/player_3d.tscn")
const PlayerVisScript = preload("res://scripts/player_visual_3d.gd")
const CamRigScript = preload("res://scripts/camera_rig_3d.gd")
const AnimDirectorScript = preload("res://scripts/animation_director.gd")
const StadiumBuilderScript = preload("res://scripts/stadium_builder_3d.gd")
const BALL_RADIUS: float = 0.11

@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var sun_light: DirectionalLight3D = $DirectionalLight3D
@onready var ball_root: Node3D = $BallRoot
@onready var ball_mesh: MeshInstance3D = $BallRoot/BallMesh
@onready var ball_shadow: MeshInstance3D = $BallRoot/BallShadow
@onready var players_container: Node3D = $PlayersContainer
@onready var ball_carrier_ring: MeshInstance3D = $BallCarrierRing
@onready var ball_carrier_label: Label3D = $BallCarrierRing/BallCarrierLabel
@onready var camera_rig: CamRigScript = $CameraRig3D
@onready var animation_director: AnimDirectorScript = $AnimationDirector
@onready var stadium: StadiumBuilderScript = $StadiumRoot

var player_nodes: Array[PlayerVisScript] = []
var ball_shadow_mat: ShaderMaterial = null
var prev_ball_xz: Vector3 = Vector3.ZERO
var has_prev_ball: bool = false
var labels_visible: bool = true
var is_evening_mode: bool = false
var last_ball_owner: int = -2

func _ready() -> void:
	_setup_players()
	if ball_shadow and ball_shadow.get_active_material(0) is ShaderMaterial:
		ball_shadow_mat = ball_shadow.get_active_material(0) as ShaderMaterial
	if animation_director:
		if not animation_director.crowd_excitement_pulsed.is_connected(_on_crowd_excitement_pulsed):
			animation_director.crowd_excitement_pulsed.connect(_on_crowd_excitement_pulsed)
		if not animation_director.goal_celebration_triggered.is_connected(_on_goal_celebration_triggered):
			animation_director.goal_celebration_triggered.connect(_on_goal_celebration_triggered)
	set_labels_visible(labels_visible)
	set_lighting_mode(is_evening_mode)

func _on_crowd_excitement_pulsed(intensity: float, duration_sec: float) -> void:
	if stadium:
		stadium.pulse_crowd_excitement(intensity, duration_sec)

func _on_goal_celebration_triggered(scorer_slot: int, duration_sec: float) -> void:
	if camera_rig:
		camera_rig.trigger_goal_celebration(scorer_slot, duration_sec)

func set_labels_visible(p_visible: bool) -> void:
	labels_visible = p_visible
	for p_node in player_nodes:
		if p_node:
			p_node.set_label_visible(p_visible)
	if ball_carrier_label:
		ball_carrier_label.visible = p_visible

func toggle_labels_visible() -> bool:
	set_labels_visible(not labels_visible)
	return labels_visible

func set_lighting_mode(evening: bool) -> void:
	is_evening_mode = evening
	if world_env and world_env.environment:
		var env := world_env.environment
		env.tonemap_mode = Environment.TONE_MAPPER_ACES
		if env.sky and env.sky.sky_material is ProceduralSkyMaterial:
			var sky_mat := env.sky.sky_material as ProceduralSkyMaterial
			if evening:
				sky_mat.sky_top_color = Color(0.03, 0.06, 0.14)
				sky_mat.sky_horizon_color = Color(0.11, 0.16, 0.28)
				sky_mat.ground_bottom_color = Color(0.03, 0.04, 0.07)
				sky_mat.ground_horizon_color = Color(0.07, 0.10, 0.16)
			else:
				sky_mat.sky_top_color = Color(0.22, 0.48, 0.78)
				sky_mat.sky_horizon_color = Color(0.65, 0.77, 0.88)
				sky_mat.ground_bottom_color = Color(0.11, 0.14, 0.16)
				sky_mat.ground_horizon_color = Color(0.32, 0.38, 0.42)
		if evening:
			env.ambient_light_color = Color(0.40, 0.52, 0.76)
			env.ambient_light_energy = 0.16
			env.glow_enabled = true
			env.glow_intensity = 0.62
			env.glow_bloom = 0.20
			env.glow_hdr_threshold = 1.1
		else:
			env.ambient_light_color = Color(0.92, 0.96, 1.0)
			env.ambient_light_energy = 0.55
			env.glow_enabled = false

	if sun_light:
		if evening:
			sun_light.light_color = Color(0.72, 0.82, 1.0)
			sun_light.light_energy = 0.30
			sun_light.shadow_opacity = 0.48
		else:
			sun_light.light_color = Color(1.0, 0.98, 0.94)
			sun_light.light_energy = 1.25
			sun_light.shadow_opacity = 0.78

	if stadium:
		stadium.set_evening_mode(evening)

func toggle_lighting_mode() -> bool:
	set_lighting_mode(not is_evening_mode)
	return is_evening_mode

func _setup_players() -> void:
	if not players_container:
		return

	player_nodes.clear()
	for i in range(22):
		var p_node := PLAYER_SCENE.instantiate() as PlayerVisScript
		p_node.name = "Player_%02d" % i
		players_container.add_child(p_node)
		p_node.setup_player(i)
		p_node.set_label_visible(labels_visible)
		player_nodes.append(p_node)

func refresh_events(bridge: Node) -> void:
	if not animation_director or not bridge:
		return
	if bridge.has_method("get_events_packed"):
		var packed: PackedFloat32Array = bridge.get_events_packed()
		animation_director.load_events_packed(packed, bridge)

func reset_motion_state(target_tick: int = 0) -> void:
	has_prev_ball = false
	last_ball_owner = -2
	if ball_mesh:
		ball_mesh.basis = Basis.IDENTITY
	for p_node in player_nodes:
		if p_node:
			p_node.reset_motion()
	if animation_director:
		animation_director.reset_cursor(target_tick)
	if stadium:
		stadium.reset_crowd_excitement()
	if camera_rig:
		camera_rig.cancel_celebration()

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
	p_ball_teleported: bool = false,
	p_play_state: int = 1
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
			if ball_carrier_label and p_ball_owner != last_ball_owner:
				var is_home := p_ball_owner < 11
				var team_tag := "HOME" if is_home else "AWAY"
				if p_ball_owner == 0 or p_ball_owner == 11:
					ball_carrier_label.text = "%s GK" % team_tag
				else:
					var jersey := (p_ball_owner + 1) if is_home else (p_ball_owner - 10)
					ball_carrier_label.text = "%s #%d" % [team_tag, jersey]
				last_ball_owner = p_ball_owner
		else:
			ball_carrier_ring.visible = false
			last_ball_owner = -1

	if p_discontinuous:
		if stadium:
			stadium.reset_crowd_excitement()
		if camera_rig:
			camera_rig.cancel_celebration()

	if camera_rig:
		camera_rig.set_tracking_targets(ball_3d, centroid)
		var celeb_slot := camera_rig.get_celebration_slot()
		var has_celeb_pos := (celeb_slot >= 0 and celeb_slot < player_nodes.size())
		var celeb_pos := player_nodes[celeb_slot].position if has_celeb_pos else ball_3d
		camera_rig.update_celebration_context(p_play_state, celeb_pos, has_celeb_pos, p_is_playing, p_playback_speed)

	if animation_director:
		animation_director.process_tick(
			p_tick,
			p_playback_speed,
			p_is_playing,
			p_discontinuous,
			player_nodes
		)

	if camera_rig and p_discontinuous:
		camera_rig.snap_to_target()
