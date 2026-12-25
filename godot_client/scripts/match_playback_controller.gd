extends Node
class_name MatchPlaybackController

signal match_loaded(seed: int, total_ticks: int, meta: Dictionary)
signal frame_updated(tick: int, frame_float: float, hud_state: Dictionary)
signal playback_state_changed(is_playing: bool, playback_speed: float)
signal rollback_completed(target_tick: int, sim_time_ms: float)
signal view_mode_changed(mode: int)

const CamRigScript = preload("res://scripts/camera_rig_3d.gd")
const Pitch2DScript = preload("res://scripts/pitch_renderer.gd")
const Pitch3DScript = preload("res://scripts/pitch_renderer_3d.gd")
const MatchHUDScript = preload("res://scripts/match_hud.gd")
const ReplayDirectorScript = preload("res://scripts/replay_director_3d.gd")
const IntroFlyoverScript = preload("res://scripts/intro_flyover_3d.gd")

const SPEED_MULTIPLIERS: Array[float] = [1.0, 2.0, 4.0, 8.0, 16.0]

var bridge: Node = null
var view_container_2d: Node2D = null
var pitch_2d: Pitch2DScript = null
var view_container_3d: Node3D = null
var pitch_3d: Pitch3DScript = null
var camera_rig_3d: CamRigScript = null
var match_hud: MatchHUDScript = null
var replay_director: ReplayDirectorScript = null
var intro_flyover: IntroFlyoverScript = null

var current_seed: int = 12345
var total_frames: int = 0
var half1_end_tick: int = 54000
var current_frame_float: float = 0.0
var is_playing: bool = true
var playback_speed: float = 1.0
var is_scrubbing: bool = false
var current_view_mode: int = CamRigScript.CameraMode.BROADCAST
var last_dispatched_tick: int = -1

var pos_arr: Array[Vector2] = []
var facing_arr: Array[float] = []
var stamina_arr: Array[float] = []
var speed_arr: Array[float] = []
var vel_arr: Array[Vector3] = []
var sent_off_arr: Array[bool] = []
var red_card_events: Array[Vector2i] = []

func _init() -> void:
	pos_arr.resize(22)
	facing_arr.resize(22)
	stamina_arr.resize(22)
	speed_arr.resize(22)
	vel_arr.resize(22)
	sent_off_arr.resize(22)
	for i in range(22):
		pos_arr[i] = Vector2.ZERO
		facing_arr[i] = 0.0
		stamina_arr[i] = 1.0
		speed_arr[i] = 0.0
		vel_arr[i] = Vector3.ZERO
		sent_off_arr[i] = false

func setup(
	p_view_2d: Node2D,
	p_pitch_2d: Pitch2DScript,
	p_view_3d: Node3D,
	p_pitch_3d: Pitch3DScript,
	p_hud: MatchHUDScript
) -> void:
	view_container_2d = p_view_2d
	pitch_2d = p_pitch_2d
	view_container_3d = p_view_3d
	pitch_3d = p_pitch_3d
	match_hud = p_hud
	if pitch_3d:
		camera_rig_3d = pitch_3d.get_node_or_null("CameraRig3D") as CamRigScript
		intro_flyover = pitch_3d.get_node_or_null("IntroFlyover3D") as IntroFlyoverScript
		if not pitch_3d.goal_replay_requested.is_connected(_on_goal_replay_requested):
			pitch_3d.goal_replay_requested.connect(_on_goal_replay_requested)

func setup_intro_flyover(skip_hint: Control = null) -> void:
	if not intro_flyover:
		return
	intro_flyover.setup(camera_rig_3d, skip_hint)
	if not intro_flyover.flyover_finished.is_connected(_on_flyover_finished):
		intro_flyover.flyover_finished.connect(_on_flyover_finished)

func _on_flyover_finished(_was_skipped: bool) -> void:
	if not is_scrubbing:
		is_playing = true
		emit_signal("playback_state_changed", is_playing, playback_speed)

func skip_flyover_if_active() -> bool:
	if intro_flyover and intro_flyover.is_active():
		intro_flyover.skip()
		return true
	return false

func is_flyover_active() -> bool:
	return intro_flyover != null and intro_flyover.is_active()

func setup_replay_director(p_replay_dir: ReplayDirectorScript) -> void:
	replay_director = p_replay_dir
	if not replay_director:
		return
	if not replay_director.replay_frame_requested.is_connected(_on_replay_frame_requested):
		replay_director.replay_frame_requested.connect(_on_replay_frame_requested)
	if not replay_director.replay_finished.is_connected(_on_replay_finished):
		replay_director.replay_finished.connect(_on_replay_finished)

func _on_goal_replay_requested(goal_frame: int, scorer_slot: int, is_away_goal: bool, home_scored: bool, is_own_goal: bool) -> void:
	if not replay_director or is_scrubbing:
		return
	replay_director.notify_goal_scored(
		goal_frame,
		is_away_goal,
		total_frames,
		current_view_mode,
		playback_speed,
		is_playing,
		bridge,
		CamRigScript.CameraMode.CLASSIC_2D,
		CamRigScript.CameraMode.BEHIND_GOAL,
		scorer_slot,
		home_scored,
		is_own_goal
	)

func _on_replay_frame_requested(frame_float: float, discontinuous: bool, r_speed: float) -> void:
	_update_views_for_frame(frame_float, discontinuous, r_speed, true)

func _on_replay_finished(return_tick: int, saved_mode: int, saved_speed: float, saved_playing: bool) -> void:
	current_view_mode = saved_mode
	playback_speed = saved_speed
	is_playing = saved_playing
	current_frame_float = float(clampi(return_tick, 0, maxi(0, total_frames - 1)))
	last_dispatched_tick = -1
	if pitch_3d:
		pitch_3d.reset_motion_state(int(current_frame_float))
	if camera_rig_3d:
		camera_rig_3d.set_mode(saved_mode, true)
	emit_signal("playback_state_changed", is_playing, playback_speed)
	_update_views_for_frame(current_frame_float, true)

func abort_replay_if_active() -> void:
	if replay_director and replay_director.get_state() != ReplayDirectorScript.ReplayState.IDLE:
		replay_director.abort_replay(true)

func initialize_engine(initial_seed: int = 12345) -> bool:
	current_seed = initial_seed
	if ClassDB.class_exists("MatchEngineBridge"):
		if not bridge:
			bridge = ClassDB.instantiate("MatchEngineBridge")
			add_child(bridge)
		run_new_match(current_seed)
		set_view_mode(CamRigScript.CameraMode.BROADCAST)
		if intro_flyover and intro_flyover.start_if_allowed(false):
			is_playing = false
			emit_signal("playback_state_changed", is_playing, playback_speed)
		return true

	printerr("[GDExtension Warning] MatchEngineBridge not available in ClassDB.")
	set_view_mode(CamRigScript.CameraMode.BROADCAST)
	return false

func _process(delta: float) -> void:
	if intro_flyover and intro_flyover.is_active():
		intro_flyover.step(delta)
		return
	if replay_director and replay_director.is_active():
		replay_director.step(delta)
		return
	if replay_director and replay_director.get_state() == ReplayDirectorScript.ReplayState.WAIT_CELEBRATION:
		if is_playing and not is_scrubbing:
			replay_director.step(delta)
			if replay_director.is_active():
				return
	if replay_director and replay_director.is_lower_third_visible():
		replay_director.step(delta)
	if is_playing and not is_scrubbing and total_frames > 0:
		current_frame_float += delta * 20.0 * playback_speed
		if current_frame_float >= float(total_frames - 1):
			current_frame_float = float(total_frames - 1)
			is_playing = false
			emit_signal("playback_state_changed", is_playing, playback_speed)
		_update_views_for_frame(current_frame_float, false)

func run_new_match(seed: int) -> void:
	if not bridge:
		return
	current_seed = seed
	bridge.initialize_match(seed)
	bridge.simulate_full_match()
	total_frames = bridge.get_total_ticks()
	current_frame_float = 0.0
	last_dispatched_tick = -1
	if replay_director:
		replay_director.reset_match()
	if pitch_3d:
		pitch_3d.refresh_events(bridge)
		pitch_3d.reset_motion_state(0)
	_refresh_red_card_events()

	var meta: Dictionary = bridge.get_match_metadata()
	half1_end_tick = int(meta.get("half1_end_tick", 54000))
	print("[GDExtension] Simulated match (seed=%d, ticks=%d, ht=%d, checkpoints=%d, final=%d-%d, time=%.1f ms)" % [
		seed, total_frames, half1_end_tick, int(meta.get("checkpoint_count", 0)),
		int(meta.get("score_home", 0)), int(meta.get("score_away", 0)),
		float(meta.get("last_sim_ms", 0.0))
	])
	if match_hud:
		match_hud.setup_events(bridge.get_match_events())
	emit_signal("match_loaded", seed, total_frames, meta)
	_update_views_for_frame(0.0, true)

func get_half_time_tick() -> int:
	return clampi(half1_end_tick, 0, maxi(0, total_frames - 1)) if total_frames > 0 else half1_end_tick

func get_current_tick() -> int:
	return clampi(int(floor(current_frame_float)), 0, max(0, total_frames - 1))

func get_tick_hud_state(tick: int) -> Dictionary:
	if not bridge or total_frames <= 0:
		return {}
	return bridge.get_tick_hud_state(clampi(tick, 0, total_frames - 1))

func get_status_summary() -> Dictionary:
	if not bridge:
		return {}
	return {
		"version": bridge.get_engine_version(),
		"checkpoints": bridge.get_checkpoint_count(),
		"last_sim_ms": bridge.get_last_sim_time_ms(),
	}

func toggle_play_pause() -> void:
	if skip_flyover_if_active():
		return
	abort_replay_if_active()
	is_playing = not is_playing
	emit_signal("playback_state_changed", is_playing, playback_speed)

func set_playing(playing: bool) -> void:
	skip_flyover_if_active()
	abort_replay_if_active()
	is_playing = playing
	emit_signal("playback_state_changed", is_playing, playback_speed)

func step_back() -> void:
	skip_flyover_if_active()
	abort_replay_if_active()
	is_playing = false
	current_frame_float = maxf(0.0, floor(current_frame_float) - 1.0)
	emit_signal("playback_state_changed", is_playing, playback_speed)
	_update_views_for_frame(current_frame_float, true)

func step_forward() -> void:
	skip_flyover_if_active()
	abort_replay_if_active()
	is_playing = false
	current_frame_float = minf(float(max(0, total_frames - 1)), floor(current_frame_float) + 1.0)
	emit_signal("playback_state_changed", is_playing, playback_speed)
	_update_views_for_frame(current_frame_float, false)

func restart() -> void:
	skip_flyover_if_active()
	if replay_director:
		replay_director.reset_match()
	current_frame_float = 0.0
	last_dispatched_tick = -1
	is_playing = true
	if pitch_3d:
		pitch_3d.reset_motion_state(0)
	emit_signal("playback_state_changed", is_playing, playback_speed)
	_update_views_for_frame(0.0, true)

func start_next_seed() -> void:
	skip_flyover_if_active()
	if replay_director:
		replay_director.reset_match()
	run_new_match(current_seed + 1)
	is_playing = true
	emit_signal("playback_state_changed", is_playing, playback_speed)

func set_speed_index(idx: int) -> void:
	skip_flyover_if_active()
	abort_replay_if_active()
	var clamped_idx := clampi(idx, 0, SPEED_MULTIPLIERS.size() - 1)
	playback_speed = SPEED_MULTIPLIERS[clamped_idx]
	emit_signal("playback_state_changed", is_playing, playback_speed)

func set_scrubbing(scrubbing: bool) -> void:
	if scrubbing:
		skip_flyover_if_active()
		abort_replay_if_active()
	is_scrubbing = scrubbing

func scrub_to_frame(value: float) -> void:
	skip_flyover_if_active()
	abort_replay_if_active()
	current_frame_float = clampf(value, 0.0, float(max(0, total_frames - 1)))
	_update_views_for_frame(current_frame_float, true)

func jump_to_tick(target_tick: int) -> void:
	if total_frames <= 0:
		return
	skip_flyover_if_active()
	abort_replay_if_active()
	var clamped := clampi(target_tick, 0, total_frames - 1)
	current_frame_float = float(clamped)
	_update_views_for_frame(current_frame_float, true)

func apply_rollback(team_id: int, formation_id: int, def_line: float, pressing: float) -> Dictionary:
	if not bridge or total_frames <= 0:
		return {}
	skip_flyover_if_active()
	if replay_director:
		replay_director.reset_match()
	var target_tick := get_current_tick()
	bridge.apply_tactical_change(team_id, formation_id, def_line, pressing)
	bridge.rollback_and_resimulate(target_tick)

	total_frames = bridge.get_total_ticks()
	var rb_meta: Dictionary = bridge.get_match_metadata()
	half1_end_tick = int(rb_meta.get("half1_end_tick", 54000))
	if pitch_3d:
		pitch_3d.refresh_events(bridge)
		pitch_3d.reset_motion_state(target_tick)
	_refresh_red_card_events()
	if match_hud:
		match_hud.setup_events(bridge.get_match_events())

	current_frame_float = float(target_tick)
	last_dispatched_tick = -1
	is_playing = true
	emit_signal("playback_state_changed", is_playing, playback_speed)
	_update_views_for_frame(current_frame_float, true)

	var sim_ms := float(bridge.get_last_sim_time_ms())
	emit_signal("rollback_completed", target_tick, sim_ms)
	return {
		"target_tick": target_tick,
		"total_frames": total_frames,
		"sim_ms": sim_ms,
	}

func set_view_mode(mode: int) -> void:
	skip_flyover_if_active()
	abort_replay_if_active()
	current_view_mode = clampi(mode, CamRigScript.CameraMode.BROADCAST, CamRigScript.CameraMode.CLASSIC_2D)
	var is_2d := (current_view_mode == CamRigScript.CameraMode.CLASSIC_2D)
	if view_container_2d:
		view_container_2d.visible = is_2d
	if view_container_3d:
		view_container_3d.visible = not is_2d
	if camera_rig_3d:
		camera_rig_3d.set_mode(current_view_mode, true)
	_update_views_for_frame(current_frame_float, true)
	emit_signal("view_mode_changed", current_view_mode)

func cycle_view_mode() -> void:
	var next_mode := (current_view_mode + 1) % 5
	set_view_mode(next_mode)

func set_3d_labels_visible(visible_now: bool) -> void:
	if pitch_3d:
		pitch_3d.set_labels_visible(visible_now)

func get_3d_labels_visible() -> bool:
	return pitch_3d.get_labels_visible() if pitch_3d else true

func toggle_3d_labels() -> bool:
	if pitch_3d:
		return pitch_3d.toggle_labels_visible()
	return false

func toggle_lighting_mode() -> bool:
	if pitch_3d:
		return pitch_3d.toggle_lighting_mode()
	return false

func cycle_weather_preset(step: int = 1) -> int:
	if pitch_3d:
		return pitch_3d.cycle_weather_preset(step)
	return 0

func get_weather_short_label() -> String:
	if pitch_3d:
		return pitch_3d.get_weather_short_label()
	return "N Day"

func set_quality_preset(preset: int, persist: bool = true) -> int:
	if pitch_3d:
		return pitch_3d.set_quality_preset(preset, persist)
	return 2

func get_quality_preset() -> int:
	if pitch_3d:
		return pitch_3d.get_quality_preset()
	return 2

func toggle_intro_flyover() -> bool:
	return pitch_3d.toggle_intro_flyover_enabled() if pitch_3d else true

func is_intro_flyover_enabled() -> bool:
	return pitch_3d.is_intro_flyover_enabled() if pitch_3d else true

func _refresh_red_card_events() -> void:
	red_card_events.clear()
	if not bridge or not bridge.has_method("get_events_packed"):
		return
	var packed: PackedFloat32Array = bridge.get_events_packed()
	var count: int = packed.size() / 6
	for i in range(count):
		var base := i * 6
		var etype := int(round(packed[base + 1]))
		if etype == 25: # EVT_RED_CARD
			var etick := maxi(0, int(round(packed[base + 0])) - 1)
			var slot := int(round(packed[base + 2]))
			if slot >= 0 and slot < 22:
				red_card_events.append(Vector2i(etick, slot))

func _update_views_for_frame(frame_val: float, force_discontinuous: bool, speed_override: float = -1.0, is_replay_pass: bool = false) -> void:
	if total_frames <= 0 or not bridge:
		return

	var eff_speed := speed_override if speed_override > 0.0 else playback_speed
	var eff_playing := true if is_replay_pass else is_playing
	var clamped_frame := clampf(frame_val, 0.0, float(total_frames - 1))
	var t_floor := int(floor(clamped_frame))
	var t_ceil := mini(t_floor + 1, total_frames - 1)
	var frac := clamped_frame - float(t_floor)

	var data_a: PackedFloat32Array = bridge.get_frame_data(t_floor)
	if data_a.size() < 93:
		return

	var ball_result: Vector3
	var ball_owner := int(data_a[4])
	var ball_teleported := false
	var ball_speed := 0.0

	if t_floor == t_ceil:
		ball_result = Vector3(data_a[1], data_a[2], data_a[3])
		for i in range(22):
			var base := 5 + i * 4
			pos_arr[i] = Vector2(data_a[base + 0], data_a[base + 1])
			facing_arr[i] = data_a[base + 2]
			stamina_arr[i] = data_a[base + 3]
			speed_arr[i] = 0.0
			vel_arr[i] = Vector3.ZERO
	else:
		var data_b: PackedFloat32Array = bridge.get_frame_data(t_ceil)
		if data_b.size() < 93:
			return
		var ball_a := Vector3(data_a[1], data_a[2], data_a[3])
		var ball_b := Vector3(data_b[1], data_b[2], data_b[3])
		var ball_disp := ball_a.distance_to(ball_b)

		# Teleport Guard: snap ball to frame_b if displacement > 6.0m in a single tick
		if ball_disp > 6.0:
			ball_result = ball_b
			ball_owner = int(data_b[4])
			ball_teleported = true
			ball_speed = 0.0
		else:
			ball_result = ball_a.lerp(ball_b, frac)
			ball_speed = ball_disp / 0.05

		for i in range(22):
			var base := 5 + i * 4
			var p_a := Vector2(data_a[base + 0], data_a[base + 1])
			var p_b := Vector2(data_b[base + 0], data_b[base + 1])
			var disp := p_a.distance_to(p_b)
			if disp > 6.0:
				pos_arr[i] = p_b
				facing_arr[i] = data_b[base + 2]
				stamina_arr[i] = data_b[base + 3]
				speed_arr[i] = 0.0
				vel_arr[i] = Vector3.ZERO
			else:
				pos_arr[i] = p_a.lerp(p_b, frac)
				facing_arr[i] = lerp_angle(data_a[base + 2], data_b[base + 2], frac)
				stamina_arr[i] = lerpf(data_a[base + 3], data_b[base + 3], frac)
				speed_arr[i] = disp / 0.05
				vel_arr[i] = Vector3((p_b.x - p_a.x) / 0.05, 0.0, -(p_b.y - p_a.y) / 0.05)

	var is_discontinuous := force_discontinuous or (last_dispatched_tick >= 0 and t_floor < last_dispatched_tick)
	last_dispatched_tick = t_floor

	var hud_state: Dictionary = bridge.get_tick_hud_state(t_floor)
	var play_state_id: int = int(hud_state.get("play_state", 1))

	for i in range(22):
		sent_off_arr[i] = false
	for rc in red_card_events:
		if rc.x <= t_floor and rc.y >= 0 and rc.y < 22:
			sent_off_arr[rc.y] = true

	if pitch_2d and not is_replay_pass:
		pitch_2d.update_frame_data(t_floor, ball_result, ball_owner, pos_arr, facing_arr, stamina_arr, sent_off_arr)

	if pitch_3d:
		pitch_3d.update_frame_data(
			t_floor,
			ball_result,
			ball_owner,
			pos_arr,
			facing_arr,
			stamina_arr,
			is_discontinuous,
			speed_arr,
			eff_speed,
			eff_playing,
			ball_teleported,
			play_state_id,
			ball_speed,
			vel_arr,
			is_replay_pass,
			sent_off_arr,
			total_frames
		)
		if pitch_3d.has_method("update_scoreboard"):
			pitch_3d.update_scoreboard(
				int(hud_state.get("score_home", 0)),
				int(hud_state.get("score_away", 0)),
				t_floor,
				int(hud_state.get("half", 1)),
				play_state_id,
				str(hud_state.get("clock_text", ""))
			)

	if match_hud and not is_replay_pass:
		match_hud.update_hud(t_floor, hud_state)

	if not is_replay_pass:
		emit_signal("frame_updated", t_floor, clamped_frame, hud_state)
