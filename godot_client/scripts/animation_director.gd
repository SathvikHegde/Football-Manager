extends Node
class_name AnimationDirector

signal crowd_excitement_pulsed(intensity: float, duration_sec: float)
signal goal_celebration_triggered(scorer_slot: int, duration_sec: float)
signal goal_replay_requested(goal_frame: int, scorer_slot: int, is_away_goal: bool, home_scored: bool, is_own_goal: bool)
signal net_impact_triggered(is_away_goal: bool, pos_3d: Vector3, dir_3d: Vector3, strength: float)
signal turf_burst_triggered(pos_3d: Vector3, intensity: float)
signal woodwork_hit_triggered(pos_3d: Vector3)
signal goal_pyro_triggered(is_away_goal: bool, is_home_scoring_team: bool)
signal scuff_tackle_triggered(slot: int, pos_3d: Vector3)
signal scuff_gk_dive_triggered(slot: int, pos_3d: Vector3, is_right: bool)
signal linesman_flag_triggered(pos_3d: Vector3, duration_sec: float)

const PlayerVisScript = preload("res://scripts/player_visual_3d.gd")

const FLOATS_PER_EVENT: int = 6

# Exact enum mapping matching core/include/fm/model/match_event.hpp
const EVT_KICKOFF: int = 0
const EVT_PASS: int = 1
const EVT_PASS_COMPLETE: int = 2
const EVT_PASS_INTERCEPTED: int = 3
const EVT_DRIBBLE: int = 4
const EVT_TACKLE_WON: int = 5
const EVT_SHOT: int = 6
const EVT_SHOT_ON_TARGET: int = 7
const EVT_SAVE: int = 8
const EVT_GOAL: int = 9
const EVT_OUT_TOUCHLINE: int = 10
const EVT_OUT_GOAL_LINE: int = 11
const EVT_CORNER: int = 12
const EVT_GOAL_KICK: int = 13
const EVT_THROW_IN: int = 14
const EVT_HALF_TIME: int = 15
const EVT_FULL_TIME: int = 16
const EVT_TACTICAL_CHANGE: int = 17
const EVT_OWN_GOAL: int = 18
const EVT_SHOT_BLOCKED: int = 19
const EVT_RESTART_RELEASE: int = 20
const EVT_WOODWORK_HIT: int = 21
const EVT_OFFSIDE: int = 22
const EVT_FOUL: int = 23
const EVT_YELLOW_CARD: int = 24
const EVT_RED_CARD: int = 25
const EVT_PENALTY_AWARDED: int = 26
const EVT_FREE_KICK: int = 27
const EVT_AERIAL_DUEL: int = 28
const EVT_SUBSTITUTION: int = 29

const GOAL_CELEBRATE_DELAY_TICKS: int = 2
const HEADER_HEIGHT_M: float = 1.25
const GK_DROPKICK_SPEED_MPS: float = 16.0
const CELEBRATION_RADIUS_M: float = 15.0
const GOAL_CROWD_DURATION_SEC: float = 3.2
const GOAL_CAM_DURATION_SEC: float = 2.0

var triggers: Array[Dictionary] = []
var atmosphere_triggers: Array[Dictionary] = []
var next_event_index: int = 0
var next_atmosphere_index: int = 0
var last_processed_tick: int = -1

func clear() -> void:
	triggers.clear()
	atmosphere_triggers.clear()
	next_event_index = 0
	next_atmosphere_index = 0
	last_processed_tick = -1

func reset_cursor(target_tick: int = 0) -> void:
	last_processed_tick = target_tick
	next_event_index = _binary_search_trigger_index(triggers, target_tick)
	next_atmosphere_index = _binary_search_trigger_index(atmosphere_triggers, target_tick)

func get_trigger_count() -> int:
	return triggers.size()

func get_atmosphere_trigger_count() -> int:
	return atmosphere_triggers.size()

static func _event_tick_to_frame_index(evt_tick: int) -> int:
	return maxi(0, evt_tick - 1)

func load_events_packed(packed: PackedFloat32Array, bridge: Node) -> void:
	triggers.clear()
	atmosphere_triggers.clear()
	var event_count: int = packed.size() / FLOATS_PER_EVENT
	var half_time_tick: int = -1
	for j in range(event_count):
		var jb := j * FLOATS_PER_EVENT
		if int(round(packed[jb + 1])) == EVT_HALF_TIME:
			half_time_tick = int(round(packed[jb + 0]))
			break
	for i in range(event_count):
		var base := i * FLOATS_PER_EVENT
		var evt_tick := int(round(packed[base + 0]))
		var evt_type := int(round(packed[base + 1]))
		var primary_slot := int(round(packed[base + 2]))
		var secondary_slot := int(round(packed[base + 3]))
		var loc_x := float(packed[base + 4])
		var loc_y := float(packed[base + 5])
		var evt_frame := _event_tick_to_frame_index(evt_tick)

		if evt_type == EVT_GOAL or evt_type == EVT_OWN_GOAL:
			var is_first_half := (evt_tick <= half_time_tick) if half_time_tick > 0 else true
			var is_away_goal := (loc_x > 0.0)
			var home_scored := (is_away_goal == is_first_half)
			var is_own_goal := (evt_type == EVT_OWN_GOAL) or (primary_slot < 0 or primary_slot >= 22 or ((primary_slot < 11) != home_scored))
			var celebrate_slot := primary_slot
			if is_own_goal:
				if secondary_slot >= 0 and secondary_slot < 22 and ((secondary_slot < 11) == home_scored):
					celebrate_slot = secondary_slot
				else:
					celebrate_slot = _resolve_own_goal_celebration_slot(bridge, evt_frame, home_scored, Vector2(loc_x, loc_y))
			if celebrate_slot >= 0 and celebrate_slot < 22:
				triggers.append({
					"trigger_tick": evt_frame + GOAL_CELEBRATE_DELAY_TICKS,
					"event_tick": evt_tick,
					"event_type": evt_type,
					"slot": celebrate_slot,
					"secondary_slot": secondary_slot,
					"action": &"Celebrate",
					"essential": true,
				})
			var net_hit := _resolve_goal_impact(bridge, evt_frame, is_away_goal, Vector2(loc_x, loc_y))
			# Trigger Goalkeeper Miss frustration reaction on the conceding GK when ball entered inside the frame
			var conceding_gk := 11 if is_away_goal else 0
			var goal_ball_h := _sample_ball_height(bridge, evt_frame)
			if absf(loc_y) <= 3.75 and goal_ball_h <= 2.55:
				triggers.append({
					"trigger_tick": evt_frame + 1,
					"event_tick": evt_tick,
					"event_type": evt_type,
					"slot": conceding_gk,
					"secondary_slot": -1,
					"action": &"GK_Miss",
					"essential": false,
				})
			atmosphere_triggers.append({
				"trigger_tick": evt_frame,
				"event_tick": evt_tick,
				"event_type": evt_type,
				"slot": celebrate_slot,
				"crowd_intensity": 1.0,
				"crowd_duration": GOAL_CROWD_DURATION_SEC,
				"celebrate_cam": true,
				"is_away_goal": is_away_goal,
				"home_scored": home_scored,
				"is_own_goal": is_own_goal,
				"net_pos": net_hit["pos"],
				"net_dir": net_hit["dir"],
				"net_strength": 0.85,
				"fx_kind": &"goal",
			})
			continue

		if evt_type == EVT_KICKOFF:
			atmosphere_triggers.append({
				"trigger_tick": evt_frame,
				"event_tick": evt_tick,
				"event_type": evt_type,
				"slot": primary_slot,
				"crowd_intensity": 0.25,
				"crowd_duration": 1.0,
				"celebrate_cam": false,
			})
			continue
		elif evt_type == EVT_HALF_TIME or evt_type == EVT_FULL_TIME:
			atmosphere_triggers.append({
				"trigger_tick": evt_frame,
				"event_tick": evt_tick,
				"event_type": evt_type,
				"slot": primary_slot,
				"crowd_intensity": 0.55 if evt_type == EVT_FULL_TIME else 0.30,
				"crowd_duration": 2.0,
				"celebrate_cam": false,
			})
			continue
		elif evt_type == EVT_THROW_IN or evt_type == EVT_CORNER:
			atmosphere_triggers.append({
				"trigger_tick": evt_frame,
				"event_tick": evt_tick,
				"event_type": evt_type,
				"slot": primary_slot,
				"crowd_intensity": 0.0,
				"crowd_duration": 0.0,
				"celebrate_cam": false,
				"fx_kind": &"flag",
				"fx_pos": Vector3(loc_x, 0.0, -loc_y),
			})
			continue
		elif evt_type == EVT_OFFSIDE:
			atmosphere_triggers.append({
				"trigger_tick": evt_frame,
				"event_tick": evt_tick,
				"event_type": evt_type,
				"slot": primary_slot,
				"crowd_intensity": 0.28,
				"crowd_duration": 1.2,
				"celebrate_cam": false,
				"fx_kind": &"flag",
				"fx_pos": Vector3(loc_x, 0.0, -loc_y),
			})
			continue
		elif evt_type == EVT_FOUL:
			if secondary_slot >= 0 and secondary_slot < 22:
				triggers.append({
					"trigger_tick": evt_frame + 1,
					"event_tick": evt_tick,
					"event_type": evt_type,
					"slot": secondary_slot,
					"secondary_slot": primary_slot,
					"action": &"Trip",
					"essential": false,
				})
			atmosphere_triggers.append({
				"trigger_tick": evt_frame,
				"event_tick": evt_tick,
				"event_type": evt_type,
				"slot": primary_slot,
				"crowd_intensity": 0.35,
				"crowd_duration": 1.2,
				"celebrate_cam": false,
				"fx_kind": &"flag",
				"fx_pos": Vector3(loc_x, 0.0, -loc_y),
			})
			continue
		elif evt_type == EVT_YELLOW_CARD or evt_type == EVT_RED_CARD:
			atmosphere_triggers.append({
				"trigger_tick": evt_frame,
				"event_tick": evt_tick,
				"event_type": evt_type,
				"slot": primary_slot,
				"crowd_intensity": 0.78 if evt_type == EVT_RED_CARD else 0.50,
				"crowd_duration": 2.2 if evt_type == EVT_RED_CARD else 1.4,
				"celebrate_cam": false,
			})
			continue
		elif evt_type == EVT_PENALTY_AWARDED:
			atmosphere_triggers.append({
				"trigger_tick": evt_frame,
				"event_tick": evt_tick,
				"event_type": evt_type,
				"slot": primary_slot,
				"crowd_intensity": 0.82,
				"crowd_duration": 2.4,
				"celebrate_cam": false,
			})
			continue
		elif evt_type == EVT_FREE_KICK:
			if absf(loc_x) >= 20.0:
				atmosphere_triggers.append({
					"trigger_tick": evt_frame,
					"event_tick": evt_tick,
					"event_type": evt_type,
					"slot": primary_slot,
					"crowd_intensity": 0.35,
					"crowd_duration": 1.2,
					"celebrate_cam": false,
				})
			continue
		elif evt_type == EVT_SUBSTITUTION:
			atmosphere_triggers.append({
				"trigger_tick": evt_frame,
				"event_tick": evt_tick,
				"event_type": evt_type,
				"slot": primary_slot,
				"crowd_intensity": 0.28,
				"crowd_duration": 1.2,
				"celebrate_cam": false,
			})
			continue

		if evt_type == EVT_SHOT_ON_TARGET:
			atmosphere_triggers.append({
				"trigger_tick": evt_frame,
				"event_tick": evt_tick,
				"event_type": evt_type,
				"slot": primary_slot,
				"crowd_intensity": 0.62,
				"crowd_duration": 1.4,
				"celebrate_cam": false,
			})
			continue
		elif evt_type == EVT_WOODWORK_HIT:
			var ww_away := (loc_x > 0.0)
			var ww_hit := _resolve_woodwork_impact(bridge, evt_frame, ww_away, Vector2(loc_x, loc_y))
			atmosphere_triggers.append({
				"trigger_tick": evt_frame,
				"event_tick": evt_tick,
				"event_type": evt_type,
				"slot": primary_slot,
				"crowd_intensity": 0.80,
				"crowd_duration": 1.8,
				"celebrate_cam": false,
				"is_away_goal": ww_away,
				"net_pos": ww_hit["pos"],
				"net_dir": ww_hit["dir"],
				"net_strength": 0.30,
				"fx_kind": &"woodwork",
			})
			continue

		if primary_slot < 0 or primary_slot >= 22:
			continue

		match evt_type:
			EVT_PASS:
				var pass_ball_h := _sample_peak_ball_height(bridge, evt_frame, 4)
				if absf(loc_y) >= 33.0 and _sample_ball_height(bridge, evt_frame) > 1.1:
					continue
				var pass_action: StringName = &"Pass"
				if pass_ball_h >= HEADER_HEIGHT_M:
					pass_action = &"Header"
				elif primary_slot == 0 or primary_slot == 11:
					pass_action = &"GK_Pass"
				triggers.append({
					"trigger_tick": maxi(0, evt_frame - PlayerVisScript.get_action_lead_ticks(pass_action)),
					"event_tick": evt_tick,
					"event_type": evt_type,
					"slot": primary_slot,
					"secondary_slot": secondary_slot,
					"action": pass_action,
					"essential": false,
				})
			EVT_PASS_COMPLETE:
				var recv_slot := secondary_slot if (secondary_slot >= 0 and secondary_slot < 22) else primary_slot
				if recv_slot >= 0 and recv_slot < 22:
					# Sample pre-contact frames because core clamps ball.z on the receive tick
					var recv_h := _sample_peak_ball_height(bridge, evt_frame, 4)
					var recv_action: StringName = &"Header" if recv_h >= HEADER_HEIGHT_M else &"Receive"
					triggers.append({
						"trigger_tick": maxi(0, evt_frame - PlayerVisScript.get_action_lead_ticks(recv_action)),
						"event_tick": evt_tick,
						"event_type": evt_type,
						"slot": recv_slot,
						"secondary_slot": primary_slot,
						"action": recv_action,
						"essential": false,
					})
			EVT_RESTART_RELEASE:
				var rel_h := _sample_ball_height(bridge, evt_frame)
				var is_throw_release := (absf(loc_y) >= 33.0 and rel_h > 0.8)
				var rel_action: StringName = &"Pass"
				if is_throw_release:
					rel_action = &"GK_Throw"
				elif primary_slot == 0 or primary_slot == 11:
					var rel_speed := _sample_ball_launch_speed(bridge, evt_frame)
					rel_action = &"GK_DropKick" if rel_speed > GK_DROPKICK_SPEED_MPS else &"GK_Pass"
				triggers.append({
					"trigger_tick": maxi(0, evt_frame - PlayerVisScript.get_action_lead_ticks(rel_action)),
					"event_tick": evt_tick,
					"event_type": evt_type,
					"slot": primary_slot,
					"secondary_slot": secondary_slot,
					"action": rel_action,
					"essential": false,
				})
			EVT_SHOT:
				var shot_h := _sample_peak_ball_height(bridge, evt_frame, 4)
				var is_header_shot := (secondary_slot == -2) or (shot_h >= HEADER_HEIGHT_M)
				var shot_action: StringName = &"Header" if is_header_shot else &"Shoot"
				triggers.append({
					"trigger_tick": maxi(0, evt_frame - PlayerVisScript.get_action_lead_ticks(shot_action)),
					"event_tick": evt_tick,
					"event_type": evt_type,
					"slot": primary_slot,
					"secondary_slot": secondary_slot,
					"action": shot_action,
					"essential": true,
				})
				atmosphere_triggers.append({
					"trigger_tick": evt_frame,
					"event_tick": evt_tick,
					"event_type": evt_type,
					"slot": primary_slot,
					"crowd_intensity": 0.38,
					"crowd_duration": 0.9,
					"celebrate_cam": false,
					"fx_kind": &"turf",
					"fx_pos": Vector3(loc_x, 0.04, -loc_y),
					"fx_strength": 1.0,
				})
			EVT_AERIAL_DUEL:
				var aerial_lead := PlayerVisScript.get_action_lead_ticks(&"Header")
				triggers.append({
					"trigger_tick": maxi(0, evt_frame - aerial_lead),
					"event_tick": evt_tick,
					"event_type": evt_type,
					"slot": primary_slot,
					"secondary_slot": secondary_slot,
					"action": &"Header",
					"essential": false,
				})
				if secondary_slot >= 0 and secondary_slot < 22 and secondary_slot != primary_slot:
					triggers.append({
						"trigger_tick": maxi(0, evt_frame - aerial_lead),
						"event_tick": evt_tick,
						"event_type": evt_type,
						"slot": secondary_slot,
						"secondary_slot": primary_slot,
						"action": &"Header",
						"essential": false,
					})
			EVT_TACKLE_WON:
				triggers.append({
					"trigger_tick": maxi(0, evt_frame - PlayerVisScript.get_action_lead_ticks(&"Tackle")),
					"event_tick": evt_tick,
					"event_type": evt_type,
					"slot": primary_slot,
					"secondary_slot": secondary_slot,
					"action": &"Tackle",
					"essential": false,
				})
				# Trigger Trip -> StandingUp on dispossessed ball carrier (non-essential, skipped > 4x)
				if secondary_slot >= 0 and secondary_slot < 22 and secondary_slot != primary_slot:
					triggers.append({
						"trigger_tick": evt_frame + 1,
						"event_tick": evt_tick,
						"event_type": evt_type,
						"slot": secondary_slot,
						"secondary_slot": primary_slot,
						"action": &"Trip",
						"essential": false,
					})
				atmosphere_triggers.append({
					"trigger_tick": evt_frame,
					"event_tick": evt_tick,
					"event_type": evt_type,
					"slot": primary_slot,
					"crowd_intensity": 0.0,
					"crowd_duration": 0.0,
					"celebrate_cam": false,
					"fx_kind": &"turf_tackle",
					"fx_pos": Vector3(loc_x, 0.04, -loc_y),
					"fx_strength": 0.85,
				})
			EVT_SAVE:
				var caught_owner := _sample_ball_owner(bridge, evt_frame + 2)
				var save_action: StringName = &"GK_Catch" if (caught_owner == primary_slot) else _resolve_gk_dive_side(bridge, evt_tick, primary_slot)
				triggers.append({
					"trigger_tick": maxi(0, evt_frame - PlayerVisScript.get_action_lead_ticks(save_action)),
					"event_tick": evt_tick,
					"event_type": evt_type,
					"slot": primary_slot,
					"secondary_slot": secondary_slot,
					"action": save_action,
					"essential": true,
				})
				var save_fx_kind: StringName = &"gk_dive" if (save_action == &"GK_Dive_Left" or save_action == &"GK_Dive_Right") else &""
				atmosphere_triggers.append({
					"trigger_tick": evt_frame,
					"event_tick": evt_tick,
					"event_type": evt_type,
					"slot": primary_slot,
					"crowd_intensity": 0.78,
					"crowd_duration": 1.8,
					"celebrate_cam": false,
					"fx_kind": save_fx_kind,
					"fx_pos": Vector3(loc_x, 0.04, -loc_y),
					"is_right": (save_action == &"GK_Dive_Right"),
				})

	var sort_fn := func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["trigger_tick"]) != int(b["trigger_tick"]):
			return int(a["trigger_tick"]) < int(b["trigger_tick"])
		return int(a["event_tick"]) < int(b["event_tick"])
	triggers.sort_custom(sort_fn)
	atmosphere_triggers.sort_custom(sort_fn)
	reset_cursor(0)

func _sample_ball_height(bridge: Node, frame_idx: int) -> float:
	if not bridge or not bridge.has_method("get_frame_data"):
		return 0.0
	var f: PackedFloat32Array = bridge.get_frame_data(maxi(0, frame_idx))
	return float(f[3]) if f.size() >= 93 else 0.0

func _sample_peak_ball_height(bridge: Node, frame_idx: int, lookback_frames: int = 4) -> float:
	if not bridge or not bridge.has_method("get_frame_data"):
		return 0.0
	var peak := 0.0
	var start_idx := maxi(0, frame_idx - lookback_frames)
	for i in range(start_idx, frame_idx + 1):
		var f: PackedFloat32Array = bridge.get_frame_data(i)
		if f.size() >= 93:
			peak = maxf(peak, float(f[3]))
	return peak

func _sample_ball_owner(bridge: Node, frame_idx: int) -> int:
	if not bridge or not bridge.has_method("get_frame_data"):
		return -1
	var f: PackedFloat32Array = bridge.get_frame_data(maxi(0, frame_idx))
	return int(round(f[4])) if f.size() >= 93 else -1

func _sample_ball_launch_speed(bridge: Node, evt_frame: int) -> float:
	if not bridge or not bridge.has_method("get_frame_data"):
		return 0.0
	var peak := 0.0
	for off in range(0, 4):
		var fa: PackedFloat32Array = bridge.get_frame_data(maxi(0, evt_frame + off))
		var fb: PackedFloat32Array = bridge.get_frame_data(maxi(0, evt_frame + off + 1))
		if fa.size() < 93 or fb.size() < 93:
			continue
		var pa := Vector3(fa[1], fa[2], fa[3])
		var pb := Vector3(fb[1], fb[2], fb[3])
		var dist := pa.distance_to(pb)
		if dist <= 6.0:
			peak = maxf(peak, dist / 0.05)
	return peak

func _resolve_goal_impact(bridge: Node, evt_frame: int, is_away_goal: bool, loc_sim: Vector2) -> Dictionary:
	var sign_x := 1.0 if is_away_goal else -1.0
	var default_pos := Vector3(sign_x * 54.4, 1.15, clampf(-loc_sim.y, -3.4, 3.4))
	var default_dir := Vector3(sign_x, 0.0, 0.0)
	if not bridge or not bridge.has_method("get_frame_data"):
		return {"pos": default_pos, "dir": default_dir}
	var cur: PackedFloat32Array = bridge.get_frame_data(evt_frame)
	var prev: PackedFloat32Array = bridge.get_frame_data(maxi(0, evt_frame - 1))
	if cur.size() < 93 or prev.size() < 93:
		return {"pos": default_pos, "dir": default_dir}
	var p0 := Vector3(prev[1], maxf(0.15, prev[3]), -prev[2])
	var p1 := Vector3(cur[1], maxf(0.15, cur[3]), -cur[2])
	var vel := p1 - p0
	var dir := vel.normalized() if vel.length_squared() > 0.0001 else default_dir
	dir.x = sign_x * maxf(0.45, absf(dir.x))
	dir = dir.normalized()
	var hit_pos := Vector3(
		sign_x * 54.35,
		clampf(p1.y, 0.25, 2.30),
		clampf(p1.z, -3.45, 3.45)
	)
	return {"pos": hit_pos, "dir": dir}

func _resolve_woodwork_impact(bridge: Node, evt_frame: int, is_away_goal: bool, loc_sim: Vector2) -> Dictionary:
	var sign_x := 1.0 if is_away_goal else -1.0
	var hit_z := clampf(-loc_sim.y, -3.66, 3.66)
	var hit_y := 1.5
	if bridge and bridge.has_method("get_frame_data"):
		var cur: PackedFloat32Array = bridge.get_frame_data(evt_frame)
		if cur.size() >= 93:
			hit_y = clampf(cur[3], 0.25, 2.44)
			hit_z = clampf(-cur[2], -3.66, 3.66)
	return {
		"pos": Vector3(sign_x * 52.5, hit_y, hit_z),
		"dir": Vector3(sign_x, 0.0, 0.0),
	}

func _resolve_own_goal_celebration_slot(bridge: Node, evt_frame: int, home_scored: bool, goal_loc: Vector2) -> int:
	if not bridge or not bridge.has_method("get_frame_data"):
		return -1
	var frame: PackedFloat32Array = bridge.get_frame_data(evt_frame)
	if frame.size() < 93:
		return -1
	var team_start := 0 if home_scored else 11
	var best_slot := -1
	var best_dist_sq := INF
	for s in range(team_start + 1, team_start + 11):
		var b := 5 + s * 4
		var p := Vector2(frame[b + 0], frame[b + 1])
		var d_sq := p.distance_squared_to(goal_loc)
		if d_sq < best_dist_sq:
			best_dist_sq = d_sq
			best_slot = s
	return best_slot

func _resolve_gk_dive_side(bridge: Node, evt_tick: int, gk_slot: int) -> StringName:
	if not bridge or not bridge.has_method("get_frame_data"):
		return &"GK_Dive_Right"
	var sample_idx: int = maxi(0, evt_tick - 3)
	var frame: PackedFloat32Array = bridge.get_frame_data(sample_idx)
	if frame.size() >= 93 and int(round(frame[4])) != -1:
		var fallback_idx: int = maxi(0, evt_tick - 2)
		if fallback_idx != sample_idx:
			var fallback_frame: PackedFloat32Array = bridge.get_frame_data(fallback_idx)
			if fallback_frame.size() >= 93:
				frame = fallback_frame
	if frame.size() < 93:
		return &"GK_Dive_Right"

	var ball_3d := Vector3(frame[1], frame[3], -frame[2])
	var gk_base := 5 + gk_slot * 4
	var gk_pos_3d := Vector3(frame[gk_base + 0], 0.0, -frame[gk_base + 1])
	var theta := frame[gk_base + 2]

	# Forward in 3D = (cos(theta), 0, -sin(theta)); Right = Forward x Up = (sin(theta), 0, cos(theta))
	var gk_right := Vector3(sin(theta), 0.0, cos(theta))
	var dot_val := (ball_3d - gk_pos_3d).dot(gk_right)
	return &"GK_Dive_Right" if dot_val >= 0.0 else &"GK_Dive_Left"

func process_tick(
	current_tick: int,
	playback_speed: float,
	is_playing: bool,
	force_discontinuous: bool,
	player_nodes: Array
) -> void:
	if force_discontinuous or last_processed_tick < 0 or current_tick < last_processed_tick:
		for p in player_nodes:
			if p and p.has_method("clear_one_shots"):
				p.clear_one_shots()
		next_event_index = _binary_search_trigger_index(triggers, current_tick)
		next_atmosphere_index = _binary_search_trigger_index(atmosphere_triggers, current_tick)
		last_processed_tick = current_tick
		return

	if not is_playing and current_tick == last_processed_tick:
		return

	while next_event_index < triggers.size():
		var trig: Dictionary = triggers[next_event_index]
		var trig_tick: int = int(trig["trigger_tick"])
		if trig_tick > current_tick:
			break
		next_event_index += 1

		var essential: bool = bool(trig["essential"])
		if playback_speed > 4.0 and not essential:
			continue

		var slot: int = int(trig["slot"])
		var action: StringName = trig["action"]
		if slot >= 0 and slot < player_nodes.size():
			var p_node: Node = player_nodes[slot]
			if p_node and p_node.has_method("trigger_action"):
				p_node.trigger_action(action)
			if action == &"Celebrate" and p_node is Node3D:
				_trigger_nearby_teammate_celebrations(slot, (p_node as Node3D).position, player_nodes)

	while next_atmosphere_index < atmosphere_triggers.size():
		var atrig: Dictionary = atmosphere_triggers[next_atmosphere_index]
		var atrig_tick: int = int(atrig["trigger_tick"])
		if atrig_tick > current_tick:
			break
		next_atmosphere_index += 1

		if playback_speed > 4.0:
			continue

		var intensity: float = float(atrig["crowd_intensity"])
		var duration: float = float(atrig["crowd_duration"])
		if intensity > 0.001:
			emit_signal("crowd_excitement_pulsed", intensity, duration)
		if bool(atrig["celebrate_cam"]):
			emit_signal("goal_celebration_triggered", int(atrig["slot"]), GOAL_CAM_DURATION_SEC)

		var fx_kind: StringName = atrig.get("fx_kind", &"")
		if fx_kind == &"goal":
			var is_away := bool(atrig["is_away_goal"])
			var home_sc := bool(atrig["home_scored"])
			var is_og := bool(atrig.get("is_own_goal", false))
			emit_signal("net_impact_triggered", is_away, atrig["net_pos"], atrig["net_dir"], float(atrig["net_strength"]))
			emit_signal("goal_pyro_triggered", is_away, home_sc)
			emit_signal("linesman_flag_triggered", atrig["net_pos"], 2.8)
			emit_signal("goal_replay_requested", atrig_tick, int(atrig["slot"]), is_away, home_sc, is_og)
		elif fx_kind == &"woodwork":
			var ww_away := bool(atrig["is_away_goal"])
			emit_signal("net_impact_triggered", ww_away, atrig["net_pos"], atrig["net_dir"], float(atrig["net_strength"]))
			emit_signal("woodwork_hit_triggered", atrig["net_pos"])
		elif fx_kind == &"turf":
			emit_signal("turf_burst_triggered", atrig["fx_pos"], float(atrig["fx_strength"]))
		elif fx_kind == &"flag":
			emit_signal("linesman_flag_triggered", atrig["fx_pos"], 2.2)
		elif fx_kind == &"turf_tackle":
			emit_signal("turf_burst_triggered", atrig["fx_pos"], float(atrig["fx_strength"]))
			emit_signal("scuff_tackle_triggered", int(atrig["slot"]), atrig["fx_pos"])
		elif fx_kind == &"gk_dive":
			emit_signal("scuff_gk_dive_triggered", int(atrig["slot"]), atrig["fx_pos"], bool(atrig.get("is_right", true)))

	last_processed_tick = current_tick

func _trigger_nearby_teammate_celebrations(scorer_slot: int, scorer_pos: Vector3, player_nodes: Array) -> void:
	var team_start := 0 if scorer_slot < 11 else 11
	var team_end := mini(team_start + 11, player_nodes.size())
	for i in range(team_start, team_end):
		if i == scorer_slot:
			continue
		var mate := player_nodes[i] as Node3D
		if mate and mate.position.distance_to(scorer_pos) <= CELEBRATION_RADIUS_M:
			if mate.has_method("trigger_action"):
				mate.trigger_action(&"Celebrate")

func _binary_search_trigger_index(list: Array[Dictionary], target_tick: int) -> int:
	var lo: int = 0
	var hi: int = list.size()
	while lo < hi:
		var mid := (lo + hi) >> 1
		if int(list[mid]["trigger_tick"]) < target_tick:
			lo = mid + 1
		else:
			hi = mid
	return lo

