extends Node
class_name ReplayDirector3D

enum ReplayState {
	IDLE = 0,
	WAIT_CELEBRATION = 1,
	WIPE_IN = 2,
	REPLAYING_ANGLE_1 = 3,
	WIPE_MID = 4,
	REPLAYING_ANGLE_2 = 5,
	WIPE_OUT = 6,
}

const WAIT_CELEBRATION_SEC: float = 2.0
const WIPE_DURATION_SEC: float = 0.22
const WIPE_MID_DURATION_SEC: float = 0.18
const ANGLE1_PRE_FRAMES: int = 55
const ANGLE1_POST_FRAMES: int = 12
const ANGLE1_SPEED: float = 0.55
const ANGLE2_PRE_FRAMES: int = 30
const ANGLE2_POST_FRAMES: int = 14
const ANGLE2_SPEED: float = 0.45
const RETURN_AFTER_GOAL_FRAMES: int = 60

const LOWER_THIRD_SHOW_X: float = 24.0
const LOWER_THIRD_HIDE_X: float = -410.0
const LOWER_THIRD_IN_SEC: float = 0.34
const LOWER_THIRD_OUT_SEC: float = 0.26

signal state_changed(state: int, shot_speed_kmh: float)
signal replay_frame_requested(frame_float: float, discontinuous: bool, replay_speed: float)
signal replay_finished(return_tick: int, saved_mode: int, saved_speed: float, saved_playing: bool)

var replay_enabled: bool = true
var state: ReplayState = ReplayState.IDLE
var state_timer: float = 0.0

var goal_frame: int = 0
var angle1_start_frame: int = 0
var angle1_end_frame: int = 0
var angle2_start_frame: int = 0
var angle2_end_frame: int = 0
var replay_frame_float: float = 0.0
var return_tick: int = 0
var shot_speed_kmh: float = 0.0

var saved_view_mode: int = 0
var saved_playback_speed: float = 1.0
var saved_is_playing: bool = true
var replay_is_away_goal: bool = true
var replay_use_behind_goal: bool = true
var last_triggered_goal_frame: int = -10000

var scorer_slot_num: int = -1
var scorer_home_team: bool = true
var scorer_is_own_goal: bool = false
var scorer_minute: int = 0

var wipe_rect: ColorRect = null
var wipe_fade_in_timer: float = 0.0
var wipe_mid_swapped: bool = false
var wipe_out_swapped: bool = false
var badge_panel: Control = null
var badge_label: Label = null
var badge_dot: ColorRect = null
var camera_rig: Node = null
var dot_phase: float = 0.0

var lower_third_panel: Control = null
var lt_stripe: ColorRect = null
var lt_title_label: Label = null
var lt_scorer_label: Label = null
var lt_meta_label: Label = null
var lt_anim_t: float = 0.0
var lt_target_visible: bool = false

func setup(p_camera_rig: Node, p_wipe_rect: ColorRect, p_badge_panel: Control, p_badge_label: Label, p_badge_dot: ColorRect = null) -> void:
	camera_rig = p_camera_rig
	wipe_rect = p_wipe_rect
	badge_panel = p_badge_panel
	badge_label = p_badge_label
	badge_dot = p_badge_dot
	_hide_overlays()

func setup_lower_third(
	p_panel: Control,
	p_stripe: ColorRect,
	p_title: Label,
	p_scorer: Label,
	p_meta: Label
) -> void:
	lower_third_panel = p_panel
	lt_stripe = p_stripe
	lt_title_label = p_title
	lt_scorer_label = p_scorer
	lt_meta_label = p_meta
	_hide_lower_third_immediate()

func is_enabled() -> bool:
	return replay_enabled

func set_enabled(enabled: bool) -> void:
	replay_enabled = enabled
	if not replay_enabled and state != ReplayState.IDLE:
		abort_replay(true)

func toggle_enabled() -> bool:
	set_enabled(not replay_enabled)
	return replay_enabled

func is_active() -> bool:
	return (
		state == ReplayState.WIPE_IN
		or state == ReplayState.REPLAYING_ANGLE_1
		or state == ReplayState.WIPE_MID
		or state == ReplayState.REPLAYING_ANGLE_2
		or state == ReplayState.WIPE_OUT
	)

func is_replaying() -> bool:
	return state == ReplayState.REPLAYING_ANGLE_1 or state == ReplayState.REPLAYING_ANGLE_2

func get_current_angle() -> int:
	if state == ReplayState.REPLAYING_ANGLE_1:
		return 1
	if state == ReplayState.REPLAYING_ANGLE_2:
		return 2
	return 0

func get_state() -> ReplayState:
	return state

func get_shot_speed_kmh() -> float:
	return shot_speed_kmh

func is_lower_third_visible() -> bool:
	return lower_third_panel != null and lower_third_panel.visible and lt_target_visible

func get_lower_third_text() -> String:
	var t := lt_title_label.text if lt_title_label else ""
	var s := lt_scorer_label.text if lt_scorer_label else ""
	var m := lt_meta_label.text if lt_meta_label else ""
	return "%s | %s | %s" % [t, s, m]

func reset_match() -> void:
	last_triggered_goal_frame = -10000
	abort_replay(false)

func notify_goal_scored(
	p_goal_frame: int,
	p_is_away_goal: bool,
	p_total_frames: int,
	p_current_view_mode: int,
	p_playback_speed: float,
	p_is_playing: bool,
	bridge: Node,
	classic_2d_mode_id: int = 4,
	behind_goal_mode_id: int = 2,
	p_scorer_slot: int = -1,
	p_home_scored: bool = false,
	p_is_own_goal: bool = false
) -> bool:
	if not replay_enabled:
		return false
	if state != ReplayState.IDLE:
		return false
	if p_playback_speed > 2.0:
		return false
	if p_current_view_mode == classic_2d_mode_id:
		return false
	if abs(p_goal_frame - last_triggered_goal_frame) < 80:
		return false
	if p_total_frames <= 0:
		return false

	last_triggered_goal_frame = p_goal_frame
	goal_frame = clampi(p_goal_frame, 0, p_total_frames - 1)
	angle1_start_frame = maxi(0, goal_frame - ANGLE1_PRE_FRAMES)
	angle1_end_frame = mini(p_total_frames - 1, goal_frame + ANGLE1_POST_FRAMES)
	angle2_start_frame = maxi(0, goal_frame - ANGLE2_PRE_FRAMES)
	angle2_end_frame = mini(p_total_frames - 1, goal_frame + ANGLE2_POST_FRAMES)
	return_tick = mini(p_total_frames - 1, goal_frame + RETURN_AFTER_GOAL_FRAMES)
	replay_is_away_goal = p_is_away_goal
	replay_use_behind_goal = (p_current_view_mode != behind_goal_mode_id)
	saved_view_mode = p_current_view_mode
	saved_playback_speed = p_playback_speed
	saved_is_playing = p_is_playing
	shot_speed_kmh = _compute_shot_speed_kmh(bridge, goal_frame)

	scorer_slot_num = p_scorer_slot
	scorer_home_team = p_home_scored
	scorer_is_own_goal = p_is_own_goal
	scorer_minute = int(floor(float(goal_frame) * 0.05 / 60.0)) + 1
	_populate_and_show_lower_third()

	state = ReplayState.WAIT_CELEBRATION
	state_timer = WAIT_CELEBRATION_SEC
	emit_signal("state_changed", int(state), shot_speed_kmh)
	return true

func abort_replay(restore_camera: bool = true) -> void:
	var was_blocking := is_active()
	state = ReplayState.IDLE
	state_timer = 0.0
	_hide_overlays()
	_hide_lower_third_immediate()
	if camera_rig and camera_rig.has_method("set_replay_camera"):
		camera_rig.set_replay_camera(false)
	if was_blocking and restore_camera:
		emit_signal("state_changed", int(state), shot_speed_kmh)

func step(delta: float) -> void:
	_step_lower_third(delta)
	if state == ReplayState.IDLE:
		return

	match state:
		ReplayState.WAIT_CELEBRATION:
			state_timer -= delta
			if state_timer <= 0.0:
				state = ReplayState.WIPE_IN
				state_timer = WIPE_DURATION_SEC
				if wipe_rect:
					wipe_rect.visible = true
					wipe_rect.color.a = 0.0
				emit_signal("state_changed", int(state), shot_speed_kmh)

		ReplayState.WIPE_IN:
			state_timer -= delta
			var t_in := clampf(1.0 - (state_timer / WIPE_DURATION_SEC), 0.0, 1.0)
			if wipe_rect:
				wipe_rect.color.a = t_in * 0.94
			if state_timer <= 0.0:
				state = ReplayState.REPLAYING_ANGLE_1
				replay_frame_float = float(angle1_start_frame)
				wipe_fade_in_timer = 0.16
				if camera_rig and camera_rig.has_method("set_replay_camera"):
					camera_rig.set_replay_camera(true, replay_is_away_goal, replay_use_behind_goal, 0)
				_show_badge(1)
				if wipe_rect:
					wipe_rect.visible = true
					wipe_rect.color.a = 0.94
				emit_signal("replay_frame_requested", replay_frame_float, true, ANGLE1_SPEED)
				emit_signal("state_changed", int(state), shot_speed_kmh)

		ReplayState.REPLAYING_ANGLE_1:
			_fade_in_wipe(delta, 0.16)
			_pulse_badge_dot(delta)
			replay_frame_float += delta * 20.0 * ANGLE1_SPEED
			if replay_frame_float >= float(angle1_end_frame):
				replay_frame_float = float(angle1_end_frame)
				emit_signal("replay_frame_requested", replay_frame_float, false, ANGLE1_SPEED)
				state = ReplayState.WIPE_MID
				state_timer = WIPE_MID_DURATION_SEC
				wipe_mid_swapped = false
				if wipe_rect:
					wipe_rect.visible = true
					wipe_rect.color.a = 0.0
				emit_signal("state_changed", int(state), shot_speed_kmh)
			else:
				emit_signal("replay_frame_requested", replay_frame_float, false, ANGLE1_SPEED)

		ReplayState.WIPE_MID:
			state_timer -= delta
			var t_mid := clampf(1.0 - (state_timer / WIPE_MID_DURATION_SEC), 0.0, 1.0)
			if not wipe_mid_swapped and t_mid >= 0.5:
				wipe_mid_swapped = true
				replay_frame_float = float(angle2_start_frame)
				if camera_rig and camera_rig.has_method("set_replay_camera"):
					camera_rig.set_replay_camera(true, replay_is_away_goal, replay_use_behind_goal, 1)
				_show_badge(2)
				emit_signal("replay_frame_requested", replay_frame_float, true, ANGLE2_SPEED)
			if wipe_rect:
				wipe_rect.color.a = (1.0 - absf(t_mid * 2.0 - 1.0)) * 0.94
			if state_timer <= 0.0:
				state = ReplayState.REPLAYING_ANGLE_2
				if wipe_rect:
					wipe_rect.visible = false
					wipe_rect.color.a = 0.0
				emit_signal("state_changed", int(state), shot_speed_kmh)

		ReplayState.REPLAYING_ANGLE_2:
			_pulse_badge_dot(delta)
			replay_frame_float += delta * 20.0 * ANGLE2_SPEED
			if replay_frame_float >= float(angle2_end_frame):
				replay_frame_float = float(angle2_end_frame)
				emit_signal("replay_frame_requested", replay_frame_float, false, ANGLE2_SPEED)
				state = ReplayState.WIPE_OUT
				state_timer = WIPE_DURATION_SEC
				wipe_out_swapped = false
				lt_target_visible = false
				if wipe_rect:
					wipe_rect.visible = true
					wipe_rect.color.a = 0.0
				emit_signal("state_changed", int(state), shot_speed_kmh)
			else:
				emit_signal("replay_frame_requested", replay_frame_float, false, ANGLE2_SPEED)

		ReplayState.WIPE_OUT:
			state_timer -= delta
			var t_out := clampf(1.0 - (state_timer / WIPE_DURATION_SEC), 0.0, 1.0)
			if not wipe_out_swapped and t_out >= 0.5:
				wipe_out_swapped = true
				if badge_panel:
					badge_panel.visible = false
				if camera_rig and camera_rig.has_method("set_replay_camera"):
					camera_rig.set_replay_camera(false)
				emit_signal("replay_finished", return_tick, saved_view_mode, saved_playback_speed, saved_is_playing)
			if wipe_rect:
				wipe_rect.color.a = (1.0 - absf(t_out * 2.0 - 1.0)) * 0.94
			if state_timer <= 0.0:
				state = ReplayState.IDLE
				state_timer = 0.0
				_hide_overlays()
				emit_signal("state_changed", int(state), shot_speed_kmh)

func _fade_in_wipe(delta: float, dur: float) -> void:
	if wipe_fade_in_timer > 0.0:
		wipe_fade_in_timer = maxf(0.0, wipe_fade_in_timer - delta)
		if wipe_rect:
			wipe_rect.color.a = (wipe_fade_in_timer / dur) * 0.94
			if wipe_fade_in_timer <= 0.0:
				wipe_rect.visible = false

func _pulse_badge_dot(delta: float) -> void:
	dot_phase += delta * 6.0
	if badge_dot:
		badge_dot.modulate.a = 0.45 + 0.55 * (sin(dot_phase) * 0.5 + 0.5)

func _show_badge(angle_num: int) -> void:
	if badge_panel:
		badge_panel.visible = true
	if badge_label:
		if angle_num == 1:
			badge_label.text = "REPLAY 1/2  •  SHOT %d km/h" % int(round(shot_speed_kmh))
		else:
			badge_label.text = "REPLAY 2/2  •  NET CAM"
	dot_phase = 0.0

func _hide_overlays() -> void:
	if wipe_rect:
		wipe_rect.visible = false
		wipe_rect.color.a = 0.0
	if badge_panel:
		badge_panel.visible = false

func _populate_and_show_lower_third() -> void:
	if not lower_third_panel:
		return
	var team_name := "HOME" if scorer_home_team else "AWAY"
	var stripe_col := Color("#1e88e5") if scorer_home_team else Color("#e53935")
	if lt_stripe:
		lt_stripe.color = stripe_col
	if lt_title_label:
		lt_title_label.text = "OWN GOAL!" if scorer_is_own_goal else "GOAL!"
	if lt_scorer_label:
		var jersey_str := team_name
		if scorer_slot_num >= 0 and scorer_slot_num < 22:
			var is_home_s := (scorer_slot_num < 11)
			var t_tag := "HOME" if is_home_s else "AWAY"
			if scorer_slot_num == 0 or scorer_slot_num == 11:
				jersey_str = "%s GK" % t_tag
			else:
				var jn := (scorer_slot_num + 1) if is_home_s else (scorer_slot_num - 10)
				jersey_str = "%s #%d" % [t_tag, jn]
		lt_scorer_label.text = jersey_str
	if lt_meta_label:
		lt_meta_label.text = "%d'  •  SHOT %d km/h" % [scorer_minute, int(round(shot_speed_kmh))]
	lt_target_visible = true
	lt_anim_t = 0.0
	lower_third_panel.visible = true
	lower_third_panel.offset_left = LOWER_THIRD_HIDE_X
	lower_third_panel.offset_right = LOWER_THIRD_HIDE_X + 356.0

func _step_lower_third(delta: float) -> void:
	if not lower_third_panel:
		return
	if lt_target_visible:
		lt_anim_t = minf(1.0, lt_anim_t + delta / LOWER_THIRD_IN_SEC)
		var eased := 1.0 - pow(1.0 - lt_anim_t, 3.0)
		var x := lerpf(LOWER_THIRD_HIDE_X, LOWER_THIRD_SHOW_X, eased)
		lower_third_panel.offset_left = x
		lower_third_panel.offset_right = x + 356.0
		lower_third_panel.visible = true
	elif lower_third_panel.visible:
		lt_anim_t = maxf(0.0, lt_anim_t - delta / LOWER_THIRD_OUT_SEC)
		var eased_out := lt_anim_t * lt_anim_t
		var x := lerpf(LOWER_THIRD_HIDE_X, LOWER_THIRD_SHOW_X, eased_out)
		lower_third_panel.offset_left = x
		lower_third_panel.offset_right = x + 356.0
		if lt_anim_t <= 0.001:
			lower_third_panel.visible = false

func _hide_lower_third_immediate() -> void:
	lt_target_visible = false
	lt_anim_t = 0.0
	if lower_third_panel:
		lower_third_panel.visible = false
		lower_third_panel.offset_left = LOWER_THIRD_HIDE_X
		lower_third_panel.offset_right = LOWER_THIRD_HIDE_X + 356.0

static func _compute_shot_speed_kmh(bridge: Node, p_goal_frame: int) -> float:
	if not bridge or not bridge.has_method("get_frame_data"):
		return 82.0
	var search_start := maxi(0, p_goal_frame - 80)
	var shot_frame := -1
	if bridge.has_method("get_events_packed"):
		var packed: PackedFloat32Array = bridge.get_events_packed()
		var cnt: int = packed.size() / 6
		for i in range(cnt - 1, -1, -1):
			var base := i * 6
			var etick := int(round(packed[base + 0]))
			var etype := int(round(packed[base + 1]))
			var eframe := maxi(0, etick - 1)
			if eframe > p_goal_frame:
				continue
			if eframe < search_start:
				break
			if etype == 6: # EVT_SHOT
				shot_frame = eframe
				break

	var win_lo := shot_frame if shot_frame >= 0 else maxi(0, p_goal_frame - 45)
	var win_hi := mini(p_goal_frame, shot_frame + 5) if shot_frame >= 0 else p_goal_frame
	var peak_mps := 0.0
	for f in range(win_lo, win_hi):
		var fa: PackedFloat32Array = bridge.get_frame_data(f)
		var fb: PackedFloat32Array = bridge.get_frame_data(f + 1)
		if fa.size() < 93 or fb.size() < 93:
			continue
		var pa := Vector3(fa[1], fa[2], fa[3])
		var pb := Vector3(fb[1], fb[2], fb[3])
		var dist := pa.distance_to(pb)
		if dist <= 6.0:
			peak_mps = maxf(peak_mps, dist / 0.05)

	if peak_mps <= 1.0:
		return 76.0
	return clampf(peak_mps * 3.6, 20.0, 145.0)
