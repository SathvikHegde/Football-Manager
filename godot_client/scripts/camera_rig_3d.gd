extends Node3D
class_name CameraRig3D

enum CameraMode {
	BROADCAST = 0,
	TACTICAL_3D = 1,
	BEHIND_GOAL = 2,
	FREE_ORBIT = 3,
	CLASSIC_2D = 4,
}

const GraphicsSettingsScript = preload("res://scripts/graphics_settings_3d.gd")

@onready var camera: Camera3D = $Camera3D

var current_mode: CameraMode = CameraMode.BROADCAST
var target_ball_pos: Vector3 = Vector3.ZERO
var target_action_centroid: Vector3 = Vector3.ZERO
var behind_goal_side: int = 1

var current_cam_pos: Vector3 = Vector3(0.0, 22.0, 38.0)
var current_look_target: Vector3 = Vector3.ZERO
var current_fov: float = 38.0

# Bokeh Depth-of-Field state (enabled strictly during goal celebration / tight replay on High/Ultra)
var cam_attrs: CameraAttributesPractical = null
var dof_allowed_by_quality: bool = true

# Slow-mo goal replay camera override (2-angle TV package)
var replay_cam_active: bool = false
var replay_use_behind_goal: bool = true
var replay_goal_side: int = 1
var replay_angle_index: int = 0 # 0 = Tight Side/Follow, 1 = Behind Goal low net angle

# Pre-match stadium flyover override
var flyover_override_active: bool = false
var flyover_pos: Vector3 = Vector3.ZERO
var flyover_look: Vector3 = Vector3.ZERO
var flyover_fov: float = 42.0

# Goal celebration focus state
const PLAY_STATE_GOAL_SCORED: int = 5
var current_play_state: int = 1
var celebration_active: bool = false
var celebration_slot: int = -1
var celebration_timer: float = 0.0
var celebration_scorer_pos: Vector3 = Vector3.ZERO
var is_playback_playing: bool = true
var current_playback_speed: float = 1.0

# Free Orbit state
var orbit_target: Vector3 = Vector3.ZERO
var orbit_yaw: float = 0.0
var orbit_pitch: float = 0.56
var orbit_distance: float = 42.0
var is_orbit_dragging: bool = false

# Damped micro camera shake state (woodwork / goal impacts)
var shake_timer: float = 0.0
var shake_duration: float = 0.20
var shake_amplitude: float = 0.0
var shake_phase: float = 0.0

# Lockstep driving state (MatchPlaybackController drives step_camera immediately after frame update)
var externally_driven: bool = false
var _last_stepped_frame: int = -1

func _ready() -> void:
	if camera:
		cam_attrs = CameraAttributesPractical.new()
		cam_attrs.dof_blur_near_enabled = false
		cam_attrs.dof_blur_far_enabled = false
		cam_attrs.dof_blur_far_distance = 32.0
		cam_attrs.dof_blur_far_transition = 8.0
		cam_attrs.dof_blur_amount = 0.095
		camera.attributes = cam_attrs
	set_mode(CameraMode.BROADCAST, true)

func set_dof_enabled(enabled: bool) -> void:
	dof_allowed_by_quality = enabled
	_update_dof_attributes()

func set_replay_camera(active: bool, is_away_goal: bool = true, use_behind_goal: bool = true, angle_index: int = 0) -> void:
	replay_cam_active = active
	replay_goal_side = 1 if is_away_goal else -1
	replay_use_behind_goal = use_behind_goal
	replay_angle_index = clampi(angle_index, 0, 1)
	if active:
		flyover_override_active = false
		cancel_celebration()
		cancel_shake()
		snap_to_target()
	else:
		_update_dof_attributes()

func get_replay_angle_index() -> int:
	return replay_angle_index

func set_flyover_override(pos: Vector3, look: Vector3, fov: float) -> void:
	flyover_override_active = true
	flyover_pos = pos
	flyover_look = look
	flyover_fov = fov
	current_cam_pos = pos
	current_look_target = look
	current_fov = fov
	if camera and current_mode != CameraMode.CLASSIC_2D:
		_apply_camera_transform()

func clear_flyover_override(should_snap: bool = true) -> void:
	if not flyover_override_active:
		return
	flyover_override_active = false
	if should_snap:
		snap_to_target()

func is_flyover_override_active() -> bool:
	return flyover_override_active

func get_broadcast_framing() -> Dictionary:
	var focus: Vector3 = target_ball_pos * 0.75 + target_action_centroid * 0.25
	var pos := Vector3(clampf(focus.x * 0.85, -32.0, 32.0), 22.0, 38.0)
	var look := Vector3(clampf(focus.x, -46.0, 46.0), 0.5, clampf(focus.z * 0.8, -24.0, 24.0))
	var box_t: float = clampf((absf(target_ball_pos.x) - 18.0) / 18.0, 0.0, 1.0)
	var fov: float = lerpf(38.0, 30.0, box_t)
	return {"pos": pos, "look": look, "fov": fov}

func is_replay_camera_active() -> bool:
	return replay_cam_active

func is_dof_currently_active() -> bool:
	return cam_attrs != null and cam_attrs.dof_blur_far_enabled

func is_3d_mode() -> bool:
	return current_mode != CameraMode.CLASSIC_2D

func get_mode_name(mode: CameraMode = current_mode) -> String:
	match mode:
		CameraMode.BROADCAST: return "Broadcast (TV)"
		CameraMode.TACTICAL_3D: return "Tactical 3D"
		CameraMode.BEHIND_GOAL: return "Behind Goal"
		CameraMode.FREE_ORBIT: return "Free Orbit"
		CameraMode.CLASSIC_2D: return "2D Classic"
	return "Broadcast (TV)"

func set_tracking_targets(ball_pos_3d: Vector3, action_centroid_3d: Vector3) -> void:
	target_ball_pos = ball_pos_3d
	target_action_centroid = action_centroid_3d

	if target_ball_pos.x > 12.0:
		behind_goal_side = 1
	elif target_ball_pos.x < -12.0:
		behind_goal_side = -1

func update_celebration_context(
	play_state: int,
	scorer_pos_3d: Vector3,
	has_scorer_pos: bool,
	is_playing: bool,
	playback_speed: float
) -> void:
	current_play_state = play_state
	is_playback_playing = is_playing
	current_playback_speed = playback_speed
	if has_scorer_pos:
		celebration_scorer_pos = scorer_pos_3d
	if celebration_active and (play_state != PLAY_STATE_GOAL_SCORED or playback_speed > 4.0):
		cancel_celebration()

func trigger_goal_celebration(scorer_slot: int, duration_sec: float = 2.0) -> void:
	if current_play_state != PLAY_STATE_GOAL_SCORED:
		return
	if current_playback_speed > 4.0:
		return
	if current_mode != CameraMode.BROADCAST and current_mode != CameraMode.BEHIND_GOAL:
		return
	celebration_active = true
	celebration_slot = scorer_slot
	celebration_timer = maxf(0.1, duration_sec)
	celebration_scorer_pos = target_ball_pos

func cancel_celebration() -> void:
	celebration_active = false
	celebration_slot = -1
	celebration_timer = 0.0

func trigger_shake(amplitude: float = 0.14, duration_sec: float = 0.20) -> void:
	if current_mode != CameraMode.BROADCAST and current_mode != CameraMode.BEHIND_GOAL:
		return
	shake_amplitude = maxf(shake_amplitude, clampf(amplitude, 0.0, 0.18))
	shake_duration = maxf(0.08, duration_sec)
	shake_timer = shake_duration
	shake_phase = 0.0

func cancel_shake() -> void:
	shake_timer = 0.0
	shake_amplitude = 0.0

func is_celebrating() -> bool:
	return celebration_active

func get_celebration_slot() -> int:
	return celebration_slot

func set_mode(mode: CameraMode, should_snap: bool = true) -> void:
	var prev_mode := current_mode
	current_mode = mode
	is_orbit_dragging = false
	replay_cam_active = false
	flyover_override_active = false
	cancel_celebration()
	cancel_shake()

	if not camera:
		return

	if mode == CameraMode.CLASSIC_2D:
		camera.current = false
		return

	camera.current = true

	if mode == CameraMode.FREE_ORBIT and prev_mode != CameraMode.FREE_ORBIT:
		if prev_mode == CameraMode.CLASSIC_2D:
			orbit_target = Vector3(target_ball_pos.x, 0.0, target_ball_pos.z)
			orbit_yaw = 0.0
			orbit_pitch = 0.56
			orbit_distance = 42.0
		else:
			orbit_target = Vector3(
				clampf(current_look_target.x, -65.0, 65.0),
				0.0,
				clampf(current_look_target.z, -45.0, 45.0)
			)
			var rel: Vector3 = current_cam_pos - orbit_target
			orbit_distance = clampf(rel.length(), 8.0, 120.0)
			if orbit_distance > 0.05:
				orbit_pitch = clampf(asin(clampf(rel.y / orbit_distance, -0.99, 0.99)), 0.18, 1.48)
				orbit_yaw = atan2(rel.x, rel.z)
		snap_to_target()
	elif should_snap:
		snap_to_target()

func set_externally_driven(driven: bool) -> void:
	externally_driven = driven

func is_externally_driven() -> bool:
	return externally_driven

func was_stepped_this_frame() -> bool:
	return _last_stepped_frame == Engine.get_process_frames()

func get_last_stepped_frame() -> int:
	return _last_stepped_frame

func snap_to_target() -> void:
	cancel_celebration()
	cancel_shake()
	if not camera or current_mode == CameraMode.CLASSIC_2D:
		return
	var desired := _compute_desired_camera()
	current_cam_pos = desired["pos"]
	current_look_target = desired["look"]
	current_fov = desired["fov"]
	_apply_camera_transform()
	_last_stepped_frame = Engine.get_process_frames()

func _process(delta: float) -> void:
	if externally_driven:
		return
	step_camera(delta)

func step_camera(delta: float) -> void:
	if not camera or current_mode == CameraMode.CLASSIC_2D:
		return

	if flyover_override_active:
		return

	var dt := clampf(delta, 0.0, 0.1)
	_last_stepped_frame = Engine.get_process_frames()
	if dt <= 0.0:
		_apply_camera_transform()
		return

	if celebration_active:
		if current_play_state != PLAY_STATE_GOAL_SCORED or current_playback_speed > 4.0:
			cancel_celebration()
		elif is_playback_playing:
			celebration_timer = maxf(0.0, celebration_timer - dt)
			if celebration_timer <= 0.0:
				cancel_celebration()

	if shake_timer > 0.0:
		shake_timer = maxf(0.0, shake_timer - dt)
		shake_phase += dt * 58.0
		if shake_timer <= 0.0:
			shake_amplitude = 0.0

	if current_mode == CameraMode.FREE_ORBIT and not replay_cam_active:
		_process_orbit_pan(dt)
		var desired_orbit := _compute_desired_camera()
		var orbit_alpha := 1.0 - exp(-16.0 * dt)
		current_cam_pos = current_cam_pos.lerp(desired_orbit["pos"], orbit_alpha)
		current_look_target = current_look_target.lerp(desired_orbit["look"], orbit_alpha)
		current_fov = lerpf(current_fov, desired_orbit["fov"], orbit_alpha)
		_apply_camera_transform()
		return

	var desired := _compute_desired_camera()
	var pos_alpha := 1.0 - exp(-4.5 * dt)
	var look_alpha := 1.0 - exp((-9.0 if replay_cam_active else -6.0) * dt)
	var fov_alpha := 1.0 - exp(-4.0 * dt)

	current_cam_pos = current_cam_pos.lerp(desired["pos"], pos_alpha)
	current_look_target = current_look_target.lerp(desired["look"], look_alpha)
	current_fov = lerpf(current_fov, desired["fov"], fov_alpha)
	_apply_camera_transform()

func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or current_mode != CameraMode.FREE_ORBIT:
		is_orbit_dragging = false
		return

	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			is_orbit_dragging = event.pressed
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			orbit_distance = clampf(orbit_distance * 0.9, 8.0, 120.0)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			orbit_distance = clampf(orbit_distance * 1.1, 8.0, 120.0)
	elif event is InputEventMouseMotion and is_orbit_dragging:
		orbit_yaw -= event.relative.x * 0.006
		orbit_pitch = clampf(orbit_pitch + event.relative.y * 0.006, 0.18, 1.48)

func _process_orbit_pan(delta: float) -> void:
	var move_input := Vector2.ZERO
	if Input.is_key_pressed(KEY_W):
		move_input.y += 1.0
	if Input.is_key_pressed(KEY_S):
		move_input.y -= 1.0
	if Input.is_key_pressed(KEY_D):
		move_input.x += 1.0
	if Input.is_key_pressed(KEY_A):
		move_input.x -= 1.0

	if move_input.length_squared() < 0.001:
		return

	move_input = move_input.normalized()
	var forward := Vector3(-sin(orbit_yaw), 0.0, -cos(orbit_yaw))
	var right := Vector3(cos(orbit_yaw), 0.0, -sin(orbit_yaw))
	var pan_speed := clampf(orbit_distance * 0.75, 16.0, 52.0)
	orbit_target += (forward * move_input.y + right * move_input.x) * pan_speed * delta
	orbit_target.x = clampf(orbit_target.x, -75.0, 75.0)
	orbit_target.z = clampf(orbit_target.z, -55.0, 55.0)
	orbit_target.y = 0.0

func _compute_desired_camera() -> Dictionary:
	if replay_cam_active:
		var side_r := float(replay_goal_side)
		var focus_r := Vector3(
			clampf(target_ball_pos.x, -53.8, 53.8),
			clampf(target_ball_pos.y, 0.70, 2.45),
			clampf(target_ball_pos.z, -24.0, 24.0)
		)
		if replay_angle_index == 0:
			# Angle 1: Tight low side/follow angle tracking shooter & ball closely
			var low_pos := Vector3(
				clampf(focus_r.x * 0.90 - side_r * 5.2, -45.5, 45.5),
				5.6,
				clampf(focus_r.z + 18.2, 13.0, 32.5)
			)
			return {"pos": low_pos, "look": focus_r, "fov": 27.5}
		# Angle 2: Low Behind Goal net angle (opposite corner if user was already in Behind Goal)
		var net_z := 7.4 if replay_use_behind_goal else -7.8
		var net_y := 4.4 if replay_use_behind_goal else 4.8
		var pos_r := Vector3(side_r * 57.2, net_y, net_z)
		var dist_box := absf(target_ball_pos.x - side_r * 52.5)
		var fov_r := lerpf(35.0, 44.0, clampf(dist_box / 26.0, 0.0, 1.0))
		return {"pos": pos_r, "look": focus_r, "fov": fov_r}

	match current_mode:
		CameraMode.BROADCAST:
			if celebration_active:
				var c_focus := Vector3(
					clampf(celebration_scorer_pos.x, -51.5, 51.5),
					1.35,
					clampf(celebration_scorer_pos.z, -33.0, 33.0)
				)
				var c_pos := Vector3(
					clampf(celebration_scorer_pos.x * 0.90, -44.0, 44.0),
					8.5,
					clampf(celebration_scorer_pos.z + 20.0, 14.0, 36.5)
				)
				return {"pos": c_pos, "look": c_focus, "fov": 28.0}
			var focus: Vector3 = target_ball_pos * 0.75 + target_action_centroid * 0.25
			var pos := Vector3(clampf(focus.x * 0.85, -32.0, 32.0), 22.0, 38.0)
			var look := Vector3(clampf(focus.x, -46.0, 46.0), 0.5, clampf(focus.z * 0.8, -24.0, 24.0))
			var box_t: float = clampf((absf(target_ball_pos.x) - 18.0) / 18.0, 0.0, 1.0)
			var fov: float = lerpf(38.0, 30.0, box_t)
			return {"pos": pos, "look": look, "fov": fov}

		CameraMode.TACTICAL_3D:
			var pos := Vector3(clampf(target_ball_pos.x * 0.45, -18.0, 18.0), 38.0, 48.0)
			var look := Vector3(
				clampf(target_ball_pos.x * 0.35, -20.0, 20.0),
				0.0,
				clampf(target_ball_pos.z * 0.35, -10.0, 10.0)
			)
			return {"pos": pos, "look": look, "fov": 42.0}

		CameraMode.BEHIND_GOAL:
			var side_f := float(behind_goal_side)
			var pos := Vector3(side_f * 60.0, 6.5, 0.0)
			if celebration_active:
				var c_look := Vector3(
					clampf(celebration_scorer_pos.x, -51.5, 51.5),
					1.3,
					clampf(celebration_scorer_pos.z, -33.0, 33.0)
				)
				return {"pos": pos, "look": c_look, "fov": 30.0}
			var look_x := minf(target_ball_pos.x, 49.0) if behind_goal_side > 0 else maxf(target_ball_pos.x, -49.0)
			var look := Vector3(
				look_x,
				clampf(target_ball_pos.y * 0.4, 0.5, 2.5),
				clampf(target_ball_pos.z * 0.75, -26.0, 26.0)
			)
			return {"pos": pos, "look": look, "fov": 44.0}

		CameraMode.FREE_ORBIT:
			var cos_p := cos(orbit_pitch)
			var offset := Vector3(
				sin(orbit_yaw) * cos_p,
				sin(orbit_pitch),
				cos(orbit_yaw) * cos_p
			) * orbit_distance
			return {"pos": orbit_target + offset, "look": orbit_target, "fov": 42.0}

	return {"pos": Vector3(0.0, 22.0, 38.0), "look": Vector3.ZERO, "fov": 38.0}

func _apply_camera_transform() -> void:
	var final_pos := current_cam_pos
	var final_look := current_look_target
	if shake_timer > 0.0 and (current_mode == CameraMode.BROADCAST or current_mode == CameraMode.BEHIND_GOAL):
		var env := clampf(shake_timer / maxf(shake_duration, 0.01), 0.0, 1.0)
		var amp := shake_amplitude * env * env
		var sx := sin(shake_phase * 1.13) * amp
		var sy := cos(shake_phase * 1.71) * amp * 0.72
		var sz := sin(shake_phase * 0.87 + 1.3) * amp * 0.45
		final_pos += Vector3(sx, sy, sz)
		final_look += Vector3(sx * 0.35, sy * 0.35, 0.0)
	camera.global_position = final_pos
	camera.fov = current_fov
	if final_pos.distance_squared_to(final_look) > 0.001:
		camera.look_at(final_look, Vector3.UP)
	_update_dof_attributes()

func _update_dof_attributes() -> void:
	if not cam_attrs:
		return
	var headless := GraphicsSettingsScript.is_headless()
	var want_dof := dof_allowed_by_quality and (not headless) and (celebration_active or replay_cam_active) and (current_mode != CameraMode.CLASSIC_2D)
	if not want_dof:
		cam_attrs.dof_blur_far_enabled = false
		return
	var focus_pt := celebration_scorer_pos if celebration_active else target_ball_pos
	var dist_to_focus := current_cam_pos.distance_to(focus_pt)
	cam_attrs.dof_blur_far_enabled = true
	cam_attrs.dof_blur_far_distance = maxf(6.0, dist_to_focus + 6.0)
	cam_attrs.dof_blur_far_transition = 8.0
	cam_attrs.dof_blur_amount = 0.095 if celebration_active else 0.085
