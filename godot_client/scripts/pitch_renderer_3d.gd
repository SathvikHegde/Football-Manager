extends Node3D
class_name PitchRenderer3D

signal goal_replay_requested(goal_frame: int, scorer_slot: int, is_away_goal: bool, home_scored: bool, is_own_goal: bool)
signal quality_preset_changed(preset: int)
signal graphics_settings_changed()

const PLAYER_SCENE: PackedScene = preload("res://scenes/player_3d.tscn")
const PlayerVisScript = preload("res://scripts/player_visual_3d.gd")
const CamRigScript = preload("res://scripts/camera_rig_3d.gd")
const AnimDirectorScript = preload("res://scripts/animation_director.gd")
const StadiumBuilderScript = preload("res://scripts/stadium_builder_3d.gd")
const GraphicsSettingsScript = preload("res://scripts/graphics_settings_3d.gd")
const WeatherControllerScript = preload("res://scripts/weather_lighting_controller.gd")
const MatchFXScript = preload("res://scripts/match_fx_manager_3d.gd")
const GrassShellsScript = preload("res://scripts/grass_shells_3d.gd")
const PitchScuffScript = preload("res://scripts/pitch_scuff_manager_3d.gd")
const BroadcastLensScript = preload("res://scripts/broadcast_lens_fx_3d.gd")
const OfficialsScript = preload("res://scripts/officials_3d.gd")
const IntroFlyoverScript = preload("res://scripts/intro_flyover_3d.gd")
const BALL_RADIUS: float = 0.11
const PLAY_STATE_OPEN_PLAY: int = 1
const DRIBBLE_MAX_OFFSET_M: float = 0.35
const DRIBBLE_RELEASE_FADE_SEC: float = 0.10 # 2 simulation ticks at 20 Hz

@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var sun_light: DirectionalLight3D = $DirectionalLight3D
@onready var surround_ground: MeshInstance3D = $SurroundGround
@onready var pitch_surface: MeshInstance3D = $PitchSurface
@onready var home_goal: Node3D = $Goals/HomeGoal
@onready var away_goal: Node3D = $Goals/AwayGoal
@onready var ball_root: Node3D = $BallRoot
@onready var ball_mesh: MeshInstance3D = $BallRoot/BallMesh
@onready var ball_shadow: MeshInstance3D = $BallRoot/BallShadow
@onready var players_container: Node3D = $PlayersContainer
@onready var ball_carrier_ring: MeshInstance3D = $BallCarrierRing
@onready var ball_carrier_label: Label3D = $BallCarrierRing/BallCarrierLabel
@onready var camera_rig: CamRigScript = $CameraRig3D
@onready var animation_director: AnimDirectorScript = $AnimationDirector
@onready var stadium: StadiumBuilderScript = $StadiumRoot
@onready var weather_controller: WeatherControllerScript = $WeatherLightingController
@onready var fx_manager: MatchFXScript = $MatchFXManager3D
@onready var grass_shells: GrassShellsScript = $GrassShells3D
@onready var scuff_manager: PitchScuffScript = $PitchScuffManager3D
@onready var officials: OfficialsScript = $Officials3D
@onready var intro_flyover: IntroFlyoverScript = $IntroFlyover3D

var broadcast_lens: BroadcastLensScript = null
var graphics_settings: GraphicsSettingsScript = null
var pitch_surface_mat: ShaderMaterial = null
var player_nodes: Array[PlayerVisScript] = []
var ball_shadow_mat: ShaderMaterial = null
var prev_ball_xz: Vector3 = Vector3.ZERO
var has_prev_ball: bool = false
var visual_dribble_rel: Vector3 = Vector3.ZERO
var visual_dribble_active: bool = false
var dribble_owner_slot: int = -1
var dribble_release_fade: float = 0.0
var last_dribble_offset: Vector3 = Vector3.ZERO
var labels_visible: bool = true
var is_evening_mode: bool = false
var last_ball_owner: int = -2
var last_playback_speed: float = 1.0
var last_is_playing: bool = true
var last_is_replay_pass: bool = false

func _ready() -> void:
	graphics_settings = GraphicsSettingsScript.new()
	graphics_settings.load_prefs()
	graphics_settings.apply_renderer_globals()

	if pitch_surface and pitch_surface.get_active_material(0) is ShaderMaterial:
		pitch_surface_mat = pitch_surface.get_active_material(0) as ShaderMaterial

	_setup_players()
	if ball_shadow and ball_shadow.get_active_material(0) is ShaderMaterial:
		ball_shadow_mat = ball_shadow.get_active_material(0) as ShaderMaterial

	if surround_ground and stadium and stadium.has_method("get_tarmac_material"):
		var t_mat: Material = stadium.get_tarmac_material()
		if t_mat:
			surround_ground.material_override = t_mat

	if fx_manager:
		fx_manager.setup(home_goal, away_goal)
		if not fx_manager.ball_bounced_hard.is_connected(_on_ball_bounced_hard):
			fx_manager.ball_bounced_hard.connect(_on_ball_bounced_hard)

	if grass_shells:
		grass_shells.setup()

	if scuff_manager:
		scuff_manager.setup(pitch_surface_mat, grass_shells)

	if weather_controller:
		weather_controller.setup(world_env, sun_light, stadium)
		if camera_rig and weather_controller.has_method("set_camera_rig"):
			weather_controller.set_camera_rig(camera_rig)
		if not weather_controller.weather_changed.is_connected(_on_weather_changed):
			weather_controller.weather_changed.connect(_on_weather_changed)

	if animation_director:
		if not animation_director.crowd_excitement_pulsed.is_connected(_on_crowd_excitement_pulsed):
			animation_director.crowd_excitement_pulsed.connect(_on_crowd_excitement_pulsed)
		if not animation_director.goal_celebration_triggered.is_connected(_on_goal_celebration_triggered):
			animation_director.goal_celebration_triggered.connect(_on_goal_celebration_triggered)
		if not animation_director.goal_replay_requested.is_connected(_on_goal_replay_requested):
			animation_director.goal_replay_requested.connect(_on_goal_replay_requested)
		if not animation_director.net_impact_triggered.is_connected(_on_net_impact_triggered):
			animation_director.net_impact_triggered.connect(_on_net_impact_triggered)
		if not animation_director.turf_burst_triggered.is_connected(_on_turf_burst_triggered):
			animation_director.turf_burst_triggered.connect(_on_turf_burst_triggered)
		if not animation_director.woodwork_hit_triggered.is_connected(_on_woodwork_hit_triggered):
			animation_director.woodwork_hit_triggered.connect(_on_woodwork_hit_triggered)
		if not animation_director.goal_pyro_triggered.is_connected(_on_goal_pyro_triggered):
			animation_director.goal_pyro_triggered.connect(_on_goal_pyro_triggered)
		if not animation_director.scuff_tackle_triggered.is_connected(_on_scuff_tackle_triggered):
			animation_director.scuff_tackle_triggered.connect(_on_scuff_tackle_triggered)
		if not animation_director.scuff_gk_dive_triggered.is_connected(_on_scuff_gk_dive_triggered):
			animation_director.scuff_gk_dive_triggered.connect(_on_scuff_gk_dive_triggered)
		if not animation_director.linesman_flag_triggered.is_connected(_on_linesman_flag_triggered):
			animation_director.linesman_flag_triggered.connect(_on_linesman_flag_triggered)

	if intro_flyover and graphics_settings:
		intro_flyover.set_enabled(graphics_settings.is_intro_flyover_enabled())

	set_labels_visible(labels_visible)
	_apply_quality_to_subsystems()
	set_weather_preset(WeatherControllerScript.WeatherPreset.CRISP_DAYLIGHT)

func set_broadcast_lens(lens: BroadcastLensScript) -> void:
	broadcast_lens = lens
	if not broadcast_lens:
		return
	var cam := camera_rig.camera if camera_rig else null
	var towers: Array[Vector3] = []
	if stadium and stadium.has_method("get_floodlight_lamp_positions"):
		towers = stadium.get_floodlight_lamp_positions()
	broadcast_lens.setup(cam, towers)
	_sync_lens_state()

func _sync_lens_state() -> void:
	if not broadcast_lens:
		return
	var cfg := graphics_settings.get_config() if graphics_settings else {"lens_fx_level": 2, "ca_strength": 0.00045}
	broadcast_lens.set_quality_level(int(cfg.get("lens_fx_level", 2)))
	if broadcast_lens.has_method("set_ca_strength"):
		broadcast_lens.set_ca_strength(float(cfg.get("ca_strength", 0.00045)))
	if weather_controller:
		broadcast_lens.set_weather_state(
			weather_controller.get_night_factor(),
			weather_controller.get_golden_factor(),
			weather_controller.get_rain_factor(),
			weather_controller.get_flare_tint()
		)
	if camera_rig:
		broadcast_lens.set_classic_2d(camera_rig.current_mode == CamRigScript.CameraMode.CLASSIC_2D)
		broadcast_lens.set_camera_context(
			int(camera_rig.current_mode),
			camera_rig.is_celebrating() or camera_rig.is_replay_camera_active()
		)

func _on_crowd_excitement_pulsed(intensity: float, duration_sec: float) -> void:
	if stadium:
		stadium.pulse_crowd_excitement(intensity, duration_sec)

func _on_goal_celebration_triggered(scorer_slot: int, duration_sec: float) -> void:
	if camera_rig:
		camera_rig.trigger_goal_celebration(scorer_slot, duration_sec)

func _on_goal_replay_requested(goal_frame: int, scorer_slot: int, is_away_goal: bool, home_scored: bool, is_own_goal: bool) -> void:
	if last_is_replay_pass:
		return
	emit_signal("goal_replay_requested", goal_frame, scorer_slot, is_away_goal, home_scored, is_own_goal)

func _on_net_impact_triggered(is_away_goal: bool, pos_3d: Vector3, dir_3d: Vector3, strength: float) -> void:
	if fx_manager:
		fx_manager.trigger_net_impact(is_away_goal, pos_3d, dir_3d, strength)

func _on_turf_burst_triggered(pos_3d: Vector3, intensity: float) -> void:
	if fx_manager:
		fx_manager.trigger_turf_burst(pos_3d, intensity)

func _on_woodwork_hit_triggered(pos_3d: Vector3) -> void:
	if fx_manager:
		fx_manager.trigger_woodwork_hit(pos_3d)
	if camera_rig:
		camera_rig.trigger_shake(0.14, 0.20)

func _on_goal_pyro_triggered(is_away_goal: bool, is_home_scoring_team: bool) -> void:
	if last_is_replay_pass:
		return
	if fx_manager:
		fx_manager.trigger_goal_pyro(is_away_goal, is_home_scoring_team)
	if camera_rig:
		camera_rig.trigger_shake(0.10, 0.22)

func _on_linesman_flag_triggered(pos_3d: Vector3, duration_sec: float) -> void:
	if officials:
		officials.trigger_linesman_flag(pos_3d, duration_sec)

func _on_scuff_tackle_triggered(slot: int, pos_3d: Vector3) -> void:
	if not scuff_manager:
		return
	var dir_xz := Vector2(1.0, 0.0)
	if slot >= 0 and slot < player_nodes.size() and player_nodes[slot]:
		var fwd := -player_nodes[slot].basis.z
		dir_xz = Vector2(fwd.x, fwd.z)
	scuff_manager.stamp_slide_tackle(pos_3d, dir_xz, 1.85)

func _on_scuff_gk_dive_triggered(slot: int, pos_3d: Vector3, is_right: bool) -> void:
	if not scuff_manager:
		return
	var dir_xz := Vector2(0.0, 1.0 if is_right else -1.0)
	if slot >= 0 and slot < player_nodes.size() and player_nodes[slot]:
		var right_v := player_nodes[slot].basis.x * (1.0 if is_right else -1.0)
		dir_xz = Vector2(right_v.x, right_v.z)
	scuff_manager.stamp_gk_dive(pos_3d, dir_xz)

func _on_ball_bounced_hard(pos_3d: Vector3, intensity: float) -> void:
	if scuff_manager:
		scuff_manager.stamp_ball_bounce(pos_3d, intensity)

func _on_weather_changed(_preset: int, _preset_name: String, wetness: float) -> void:
	if weather_controller:
		is_evening_mode = weather_controller.is_night_preset()
		if fx_manager:
			fx_manager.set_weather_atmosphere(
				weather_controller.is_rain_active(),
				weather_controller.get_net_wind(),
				weather_controller.get_net_sheen(),
				wetness,
				weather_controller.is_night_preset()
			)
		if grass_shells:
			grass_shells.set_weather_wind(weather_controller.get_net_wind())
		PlayerVisScript.set_weather_wind(weather_controller.get_net_wind())
	_sync_lens_state()
	_update_contact_shadows(wetness)

func _update_contact_shadows(wetness: float = 0.0) -> void:
	var cfg := graphics_settings.get_config() if graphics_settings else {"contact_shadow_scale": 1.0}
	var scale_q := float(cfg.get("contact_shadow_scale", 1.0))
	var lighting_boost := 0.50
	if weather_controller:
		match weather_controller.get_preset():
			WeatherControllerScript.WeatherPreset.OVERCAST:
				lighting_boost = 0.64
			WeatherControllerScript.WeatherPreset.FLOODLIT_NIGHT:
				lighting_boost = 0.58
			WeatherControllerScript.WeatherPreset.NIGHT_RAIN:
				lighting_boost = 0.54
			WeatherControllerScript.WeatherPreset.GOLDEN_HOUR:
				lighting_boost = 0.50
	var opacity := clampf((lighting_boost + wetness * 0.06) * scale_q, 0.22, 0.72)
	for p_node in player_nodes:
		if p_node:
			p_node.set_contact_shadow_opacity(opacity)

func _apply_quality_to_subsystems() -> void:
	if not graphics_settings:
		return
	var cfg := graphics_settings.get_config()
	graphics_settings.apply_viewport_settings(get_viewport())
	if pitch_surface_mat:
		pitch_surface_mat.set_shader_parameter("detail_level", int(cfg.get("turf_detail_level", 1)))
	if grass_shells:
		grass_shells.set_shell_count(int(cfg.get("grass_shell_count", 6)))
	if scuff_manager:
		scuff_manager.set_enabled(bool(cfg.get("scuff_enabled", true)))
	if fx_manager:
		fx_manager.apply_quality_config(cfg)
	if weather_controller:
		weather_controller.apply_quality_config(cfg)
	if camera_rig and camera_rig.has_method("set_dof_enabled"):
		camera_rig.set_dof_enabled(bool(cfg.get("dof_enabled", true)))
	if stadium and stadium.has_method("apply_quality_config"):
		stadium.apply_quality_config(cfg)
	if officials:
		officials.apply_quality_config(cfg)
	_sync_lens_state()
	_update_contact_shadows(weather_controller.get_surface_wetness() if weather_controller else 0.0)

func set_intro_flyover_enabled(enabled: bool, persist: bool = true) -> void:
	if intro_flyover:
		intro_flyover.set_enabled(enabled)
	if graphics_settings:
		graphics_settings.set_intro_flyover_enabled(enabled, persist)

func is_intro_flyover_enabled() -> bool:
	return intro_flyover.is_enabled() if intro_flyover else (graphics_settings.is_intro_flyover_enabled() if graphics_settings else true)

func toggle_intro_flyover_enabled() -> bool:
	var next := not is_intro_flyover_enabled()
	set_intro_flyover_enabled(next, true)
	return next

func update_scoreboard(score_home: int, score_away: int, tick: int, half_num: int, play_state_id: int, clock_override: String = "") -> void:
	if stadium and stadium.has_method("update_scoreboard"):
		stadium.update_scoreboard(score_home, score_away, tick, half_num, play_state_id, clock_override)

func set_quality_preset(preset: int, persist: bool = true) -> int:
	if not graphics_settings:
		return GraphicsSettingsScript.QualityPreset.ULTRA
	var applied := int(graphics_settings.set_preset(preset, persist))
	_apply_quality_to_subsystems()
	emit_signal("quality_preset_changed", applied)
	emit_signal("graphics_settings_changed")
	return applied

func set_graphics_setting(key: String, value: Variant, persist: bool = true) -> void:
	if not graphics_settings:
		return
	graphics_settings.set_setting(key, value, persist)
	_apply_quality_to_subsystems()
	emit_signal("graphics_settings_changed")

func reset_graphics_to_preset(persist: bool = true) -> void:
	if not graphics_settings:
		return
	graphics_settings.reset_to_preset(persist)
	_apply_quality_to_subsystems()
	emit_signal("quality_preset_changed", int(graphics_settings.get_preset()))
	emit_signal("graphics_settings_changed")

func get_effective_graphics_config() -> Dictionary:
	return graphics_settings.get_config() if graphics_settings else {}

func is_graphics_custom() -> bool:
	return graphics_settings.is_custom_active() if graphics_settings else false

func get_graphics_load_info() -> Dictionary:
	return graphics_settings.get_estimated_gpu_load() if graphics_settings else {"percent": 50, "label": "Balanced"}

func get_quality_preset() -> int:
	return int(graphics_settings.get_preset()) if graphics_settings else GraphicsSettingsScript.QualityPreset.ULTRA

func set_weather_preset(preset: int) -> void:
	if weather_controller:
		weather_controller.set_preset(preset)

func cycle_weather_preset(step: int = 1) -> int:
	if weather_controller:
		return int(weather_controller.cycle_preset(step))
	return 0

func get_weather_preset() -> int:
	return int(weather_controller.get_preset()) if weather_controller else 0

func get_weather_short_label() -> String:
	return weather_controller.get_short_label() if weather_controller else "N Day"

func set_labels_visible(p_visible: bool) -> void:
	labels_visible = p_visible
	for p_node in player_nodes:
		if p_node:
			p_node.set_label_visible(p_visible)
	if ball_carrier_label:
		ball_carrier_label.visible = p_visible

func get_labels_visible() -> bool:
	return labels_visible

func toggle_labels_visible() -> bool:
	set_labels_visible(not labels_visible)
	return labels_visible

func set_lighting_mode(evening: bool) -> void:
	is_evening_mode = evening
	set_weather_preset(
		WeatherControllerScript.WeatherPreset.FLOODLIT_NIGHT if evening
		else WeatherControllerScript.WeatherPreset.CRISP_DAYLIGHT
	)

func toggle_lighting_mode() -> bool:
	cycle_weather_preset(1)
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
	visual_dribble_rel = Vector3.ZERO
	visual_dribble_active = false
	dribble_owner_slot = -1
	dribble_release_fade = 0.0
	last_dribble_offset = Vector3.ZERO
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
		if stadium.has_method("reset_dynamic_props"):
			stadium.reset_dynamic_props()
	if camera_rig:
		camera_rig.cancel_celebration()
	if fx_manager:
		fx_manager.reset_all(target_tick)
	if scuff_manager:
		scuff_manager.clear_all()
	if officials:
		officials.reset_state()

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
	p_play_state: int = 1,
	p_ball_speed: float = 0.0,
	p_velocities: Array[Vector3] = [],
	p_is_replay_pass: bool = false,
	p_sent_off: Array[bool] = [],
	p_total_frames: int = 0
) -> void:
	last_playback_speed = p_playback_speed
	last_is_playing = p_is_playing
	last_is_replay_pass = p_is_replay_pass
	var dt: float = clampf(get_process_delta_time(), 0.001, 0.1)
	var ball_3d := Vector3(p_ball_pos.x, maxf(0.0, p_ball_pos.z) + BALL_RADIUS, -p_ball_pos.y)
	var raw_ball_xz := Vector3(p_ball_pos.x, 0.0, -p_ball_pos.y)

	# Update players first so carrier visual_yaw, smoothed_speed, and stride_phase are current for dribble feel
	var centroid := Vector3.ZERO
	var outfield_count: int = 0
	var has_speeds := (p_speeds.size() >= 22)
	var has_vels := (p_velocities.size() >= 22)
	var pos_3d_list: Array[Vector3] = []
	pos_3d_list.resize(22)
	var has_sent_off := (p_sent_off.size() >= 22)
	for i in range(min(22, player_nodes.size())):
		var p_3d := Vector3(p_positions[i].x, 0.0, -p_positions[i].y)
		pos_3d_list[i] = p_3d
		var p_node := player_nodes[i]
		var is_off := has_sent_off and p_sent_off[i]
		p_node.visible = not is_off
		if is_off:
			continue
		var inst_speed := p_speeds[i] if has_speeds else -1.0
		var vel_3d := p_velocities[i] if has_vels else Vector3.INF
		if p_node.has_method("set_has_ball"):
			p_node.set_has_ball(p_ball_owner == i and p_play_state == PLAY_STATE_OPEN_PLAY)
		p_node.update_motion(
			dt,
			p_3d,
			p_facings[i],
			inst_speed,
			p_playback_speed,
			p_is_playing,
			p_discontinuous,
			vel_3d
		)
		if i != 0 and i != 11:
			centroid += p_3d
			outfield_count += 1

	if outfield_count > 0:
		centroid /= float(outfield_count)

	# Stride-synced visual dribble lag/lead offset strictly during OpenPlay ground possession
	var render_ball_xz := raw_ball_xz
	var open_ground_dribble := (
		not p_discontinuous
		and not p_ball_teleported
		and p_play_state == PLAY_STATE_OPEN_PLAY
		and p_ball_owner >= 0
		and p_ball_owner < player_nodes.size()
		and p_ball_pos.z <= 0.20
		and p_playback_speed <= 4.0
		and player_nodes[p_ball_owner] != null
		and player_nodes[p_ball_owner].visible
	)
	if p_discontinuous or p_ball_teleported or p_play_state != PLAY_STATE_OPEN_PLAY or p_playback_speed > 4.0:
		visual_dribble_rel = Vector3.ZERO
		visual_dribble_active = false
		dribble_owner_slot = -1
		dribble_release_fade = 0.0
		last_dribble_offset = Vector3.ZERO
	elif open_ground_dribble:
		var carrier := player_nodes[p_ball_owner]
		var carrier_xz := pos_3d_list[p_ball_owner]
		var rel_from_carrier := raw_ball_xz - carrier_xz
		rel_from_carrier.y = 0.0

		var carrier_vel := Vector3.ZERO
		if has_vels and p_velocities[p_ball_owner].is_finite():
			carrier_vel = Vector3(p_velocities[p_ball_owner].x, 0.0, p_velocities[p_ball_owner].z)
		else:
			carrier_vel = -carrier.basis.z * carrier.smoothed_speed
		var speed_c := carrier_vel.length()
		var tap_offset := Vector3.ZERO
		if speed_c > 2.0:
			var dir_c := carrier_vel / speed_c
			var speed_t := clampf((speed_c - 2.0) / 5.0, 0.0, 1.0)
			var tap_amp := lerpf(0.08, 0.18, speed_t)
			var tap_wave := sin(carrier.get_stride_phase()) * 0.5 + 0.5
			tap_offset = dir_c * (tap_wave * tap_amp)

		# Smooth carrier-relative ball offset so straight sprints have zero lag while sharp pivots ease naturally
		var desired_rel := rel_from_carrier + tap_offset
		if not visual_dribble_active or dribble_owner_slot != p_ball_owner:
			visual_dribble_rel = rel_from_carrier
			visual_dribble_active = true
			dribble_owner_slot = p_ball_owner
		dribble_release_fade = 1.0
		if p_is_playing:
			var d_alpha := 1.0 - exp(-12.0 * dt)
			visual_dribble_rel = visual_dribble_rel.lerp(desired_rel, d_alpha)
		var raw_off := visual_dribble_rel - rel_from_carrier
		raw_off.y = 0.0
		if raw_off.length() > DRIBBLE_MAX_OFFSET_M:
			raw_off = raw_off.normalized() * DRIBBLE_MAX_OFFSET_M
			visual_dribble_rel = rel_from_carrier + raw_off
		last_dribble_offset = raw_off
		render_ball_xz = raw_ball_xz + last_dribble_offset
	else:
		# Strictly fade offset back to zero within 2 simulation ticks of release/pass/shot
		if dribble_release_fade > 0.0:
			if p_is_playing:
				var sim_dt := dt * maxf(p_playback_speed, 0.25)
				dribble_release_fade = maxf(0.0, dribble_release_fade - sim_dt / DRIBBLE_RELEASE_FADE_SEC)
			render_ball_xz = raw_ball_xz + last_dribble_offset * dribble_release_fade
			if dribble_release_fade <= 0.001:
				dribble_release_fade = 0.0
				last_dribble_offset = Vector3.ZERO
				visual_dribble_active = false
				dribble_owner_slot = -1
		else:
			visual_dribble_active = false
			dribble_owner_slot = -1

	if ball_root:
		ball_root.position = render_ball_xz
	if ball_mesh:
		ball_mesh.position = Vector3(0.0, maxf(0.0, p_ball_pos.z) + BALL_RADIUS, 0.0)
		if has_prev_ball and not p_discontinuous and not p_ball_teleported:
			var delta_p := render_ball_xz - prev_ball_xz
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

	prev_ball_xz = render_ball_xz
	has_prev_ball = true

	if ball_shadow:
		ball_shadow.position = Vector3(0.0, 0.015, 0.0)
		var h_norm := clampf(maxf(0.0, p_ball_pos.z) / 12.0, 0.0, 1.0)
		var shadow_scale := lerpf(0.38, 1.10, h_norm)
		var shadow_alpha := lerpf(0.65, 0.14, h_norm)
		ball_shadow.scale = Vector3(shadow_scale, 1.0, shadow_scale)
		if ball_shadow_mat:
			ball_shadow_mat.set_shader_parameter("shadow_alpha", shadow_alpha)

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
		if fx_manager:
			fx_manager.reset_all(p_tick)
		if scuff_manager:
			scuff_manager.clear_all()

	if scuff_manager and has_vels:
		scuff_manager.update_player_skids(dt, pos_3d_list, p_velocities, p_playback_speed, p_is_playing, p_discontinuous)
		scuff_manager.tick_upload(dt, p_playback_speed)

	if camera_rig:
		camera_rig.set_tracking_targets(ball_3d, centroid)
		var celeb_slot := camera_rig.get_celebration_slot()
		var has_celeb_pos := (celeb_slot >= 0 and celeb_slot < player_nodes.size())
		var celeb_pos := player_nodes[celeb_slot].position if has_celeb_pos else ball_3d
		camera_rig.update_celebration_context(p_play_state, celeb_pos, has_celeb_pos, p_is_playing, p_playback_speed)

	var active_cam := camera_rig.camera if camera_rig else null
	if grass_shells:
		grass_shells.update_entities(render_ball_xz, maxf(0.0, p_ball_pos.z), player_nodes, active_cam)
	if broadcast_lens and camera_rig:
		broadcast_lens.set_camera_context(
			int(camera_rig.current_mode),
			camera_rig.is_celebrating() or camera_rig.is_replay_camera_active()
		)

	if fx_manager:
		var cam_look := camera_rig.current_look_target if camera_rig else ball_3d
		fx_manager.update_ball_and_rain(
			p_tick,
			ball_3d,
			p_ball_pos,
			p_ball_speed,
			p_playback_speed,
			p_is_playing,
			p_discontinuous,
			p_ball_teleported,
			active_cam,
			cam_look,
			p_total_frames
		)
		fx_manager.update_cold_breath(
			dt,
			player_nodes,
			active_cam,
			p_play_state,
			p_playback_speed,
			p_is_playing,
			p_discontinuous
		)

	if stadium and stadium.has_method("update_dynamic_props"):
		stadium.update_dynamic_props(dt, ball_3d, p_discontinuous)

	if officials:
		officials.update_officials(dt, p_tick, ball_3d, pos_3d_list, p_play_state, p_playback_speed, p_is_playing, p_discontinuous, p_total_frames)

	if animation_director:
		animation_director.process_tick(
			p_tick,
			p_playback_speed,
			p_is_playing,
			p_discontinuous,
			player_nodes
		)

	if camera_rig and p_discontinuous and not (intro_flyover and intro_flyover.is_active()):
		camera_rig.snap_to_target()
