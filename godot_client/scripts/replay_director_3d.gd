extends Node
class_name ReplayDirector3D

enum ReplayState {
	IDLE = 0,
	WAIT_CELEBRATION = 1,
	WIPE_IN = 2,
	REPLAYING = 3,
	WIPE_OUT = 4,
}

const WAIT_CELEBRATION_SEC: float = 2.0
const WIPE_DURATION_SEC: float = 0.22
const PRE_GOAL_FRAMES: int = 55
const POST_GOAL_FRAMES: int = 12
const REPLAY_SPEED: float = 0.50
const RETURN_AFTER_GOAL_FRAMES: int = 60

signal state_changed(state: int, shot_speed_kmh: float)
signal replay_frame_requested(frame_float: float, discontinuous: bool, replay_speed: float)
signal replay_finished(return_tick: int, saved_mode: int, saved_speed: float, saved_playing: bool)

var replay_enabled: bool = true
var state: ReplayState = ReplayState.IDLE
var state_timer: float = 0.0

var goal_frame: int = 0
var replay_start_frame: int = 0
var replay_end_frame: int = 0
var replay_frame_float: float = 0.0
var return_tick: int = 0
var shot_speed_kmh: float = 0.0

var saved_view_mode: int = 0
var saved_playback_speed: float = 1.0
var saved_is_playing: bool = true
var replay_is_away_goal: bool = true
var replay_use_behind_goal: bool = true
var last_triggered_goal_frame: int = -10000

var wipe_rect: ColorRect = null
var wipe_fade_in_timer: float = 0.0
var wipe_out_swapped: bool = false
var badge_panel: Control = null
var badge_label: Label = null
var badge_dot: ColorRect = null
var camera_rig: Node = null
var dot_phase: float = 0.0

func setup(p_camera_rig: Node, p_wipe_rect: ColorRect, p_badge_panel: Control, p_badge_label: Label, p_badge_dot: ColorRect = null) -> void:
	camera_rig = p_camera_rig
	wipe_rect = p_wipe_rect
	badge_panel = p_badge_panel
	badge_label = p_badge_label
	badge_dot = p_badge_dot
	_hide_overlays()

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
	return state == ReplayState.WIPE_IN or state == ReplayState.REPLAYING or state == ReplayState.WIPE_OUT

func is_replaying() -> bool:
	return state == ReplayState.REPLAYING

func get_state() -> ReplayState:
	return state

func get_shot_speed_kmh() -> float:
	return shot_speed_kmh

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
	behind_goal_mode_id: int = 2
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
	replay_start_frame = maxi(0, goal_frame - PRE_GOAL_FRAMES)
	replay_end_frame = mini(p_total_frames - 1, goal_frame + POST_GOAL_FRAMES)
	return_tick = mini(p_total_frames - 1, goal_frame + RETURN_AFTER_GOAL_FRAMES)
	replay_is_away_goal = p_is_away_goal
	replay_use_behind_goal = (p_current_view_mode != behind_goal_mode_id)
	saved_view_mode = p_current_view_mode
	saved_playback_speed = p_playback_speed
	saved_is_playing = p_is_playing
	shot_speed_kmh = _compute_shot_speed_kmh(bridge, goal_frame)
	state = ReplayState.WAIT_CELEBRATION
	state_timer = WAIT_CELEBRATION_SEC
	emit_signal("state_changed", int(state), shot_speed_kmh)
	return true

func abort_replay(restore_camera: bool = true) -> void:
	var was_blocking := (state == ReplayState.WIPE_IN or state == ReplayState.REPLAYING or state == ReplayState.WIPE_OUT)
	state = ReplayState.IDLE
	state_timer = 0.0
	_hide_overlays()
	if camera_rig and camera_rig.has_method("set_replay_camera"):
		camera_rig.set_replay_camera(false)
	if was_blocking and restore_camera:
		emit_signal("state_changed", int(state), shot_speed_kmh)

func step(delta: float) -> void:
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
				wipe_rect.color.a = t_in * 0.92
			if state_timer <= 0.0:
				state = ReplayState.REPLAYING
				replay_frame_float = float(replay_start_frame)
				wipe_fade_in_timer = 0.18
				if camera_rig and camera_rig.has_method("set_replay_camera"):
					camera_rig.set_replay_camera(true, replay_is_away_goal, replay_use_behind_goal)
				_show_badge()
				if wipe_rect:
					wipe_rect.visible = true
					wipe_rect.color.a = 0.92
				emit_signal("replay_frame_requested", replay_frame_float, true, REPLAY_SPEED)
				emit_signal("state_changed", int(state), shot_speed_kmh)

		ReplayState.REPLAYING:
			if wipe_fade_in_timer > 0.0:
				wipe_fade_in_timer = maxf(0.0, wipe_fade_in_timer - delta)
				if wipe_rect:
					wipe_rect.color.a = (wipe_fade_in_timer / 0.18) * 0.92
					if wipe_fade_in_timer <= 0.0:
						wipe_rect.visible = false
			dot_phase += delta * 6.0
			if badge_dot:
				badge_dot.modulate.a = 0.45 + 0.55 * (sin(dot_phase) * 0.5 + 0.5)
			replay_frame_float += delta * 20.0 * REPLAY_SPEED
			if replay_frame_float >= float(replay_end_frame):
				replay_frame_float = float(replay_end_frame)
				emit_signal("replay_frame_requested", replay_frame_float, false, REPLAY_SPEED)
				state = ReplayState.WIPE_OUT
				state_timer = WIPE_DURATION_SEC
				wipe_out_swapped = false
				if wipe_rect:
					wipe_rect.visible = true
					wipe_rect.color.a = 0.0
				emit_signal("state_changed", int(state), shot_speed_kmh)
			else:
				emit_signal("replay_frame_requested", replay_frame_float, false, REPLAY_SPEED)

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
				wipe_rect.color.a = (1.0 - absf(t_out * 2.0 - 1.0)) * 0.92
			if state_timer <= 0.0:
				state = ReplayState.IDLE
				state_timer = 0.0
				_hide_overlays()
				emit_signal("state_changed", int(state), shot_speed_kmh)

func _show_badge() -> void:
	if badge_panel:
		badge_panel.visible = true
	if badge_label:
		badge_label.text = "REPLAY  •  SHOT %d km/h" % int(round(shot_speed_kmh))
	dot_phase = 0.0

func _hide_overlays() -> void:
	if wipe_rect:
		wipe_rect.visible = false
		wipe_rect.color.a = 0.0
	if badge_panel:
		badge_panel.visible = false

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
