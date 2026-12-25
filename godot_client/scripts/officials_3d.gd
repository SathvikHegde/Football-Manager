extends Node3D
class_name Officials3D

const PLAYER_SCENE: PackedScene = preload("res://scenes/player_3d.tscn")
const PlayerVisScript = preload("res://scripts/player_visual_3d.gd")

const REF_MAX_SPEED: float = 6.8
const AR_MAX_SPEED: float = 6.2
const REF_MIN_BALL_DIST: float = 4.8
const REF_MIN_PLAYER_DIST: float = 3.2
const WARMUP_START_TICK: int = 36000 # 30'
const NORTH_AR_Z: float = -35.05
const SOUTH_AR_Z: float = 35.05
const WARMUP_Z: float = -36.50

var referee: PlayerVisScript = null
var linesmen: Array[PlayerVisScript] = []
var warmup_subs: Array[PlayerVisScript] = []

var officials_level: int = 2 # 0=hidden, 1=referee only, 2=referee + 2 linesmen
var warmup_subs_enabled: bool = true

var ref_pos: Vector3 = Vector3(-9.0, 0.0, 7.5)
var ref_vel: Vector3 = Vector3.ZERO
var ref_facing: float = 0.0
var ref_side_z: float = 1.0

var ar_pos: Array[Vector3] = [Vector3(-18.0, 0.0, NORTH_AR_Z), Vector3(18.0, 0.0, SOUTH_AR_Z)]
var ar_vel: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var ar_facing: Array[float] = [-PI * 0.5, PI * 0.5]
var ar_flag_timer: Array[float] = [0.0, 0.0]

var sub_pos: Array[Vector3] = []
var sub_vel: Array[Vector3] = []
var sub_facing: Array[float] = []
var sub_active: bool = false
var sub_clock: float = 0.0
var last_warmup_tick: int = -1

func _ready() -> void:
	_build_actors()
	_apply_visibility()

func _build_actors() -> void:
	if referee != null:
		return

	# Center Referee: crisp lime-volt shirt, black collar/cuffs/shorts/socks (distinct from Home GK gold)
	referee = PLAYER_SCENE.instantiate() as PlayerVisScript
	referee.name = "CenterReferee"
	add_child(referee)
	referee.setup_custom_role(
		90,
		Color("#a8e624"),
		Color("#16191f"),
		Color("#14171d"),
		Color("#16191f"),
		"",
		Color("#d6ff5a")
	)
	referee.set_contact_shadow_opacity(0.46)

	# 2 Assistant Referees (Linesmen) with checkered flags attached to RightHand
	var ar_names := ["Linesman_NW", "Linesman_SE"]
	linesmen.clear()
	for i in range(2):
		var ar := PLAYER_SCENE.instantiate() as PlayerVisScript
		ar.name = ar_names[i]
		add_child(ar)
		ar.setup_custom_role(
			91 + i,
			Color("#a8e624"),
			Color("#16191f"),
			Color("#14171d"),
			Color("#16191f"),
			"",
			Color("#d6ff5a")
		)
		ar.set_contact_shadow_opacity(0.44)
		ar.attach_linesman_flag()
		linesmen.append(ar)

	# 3 Home + 3 Away warm-up substitutes in bright bibbed pinnies along North touchline apron (z = -36.5)
	warmup_subs.clear()
	sub_pos.clear()
	sub_vel.clear()
	sub_facing.clear()
	for i in range(6):
		var is_home_sub := (i < 3)
		var local_i := i % 3
		var sub := PLAYER_SCENE.instantiate() as PlayerVisScript
		sub.name = "WarmupSub_%s%d" % ["H" if is_home_sub else "A", local_i]
		add_child(sub)
		var bib_col := Color("#ff6d00") if is_home_sub else Color("#22d3ee")
		var trim_col := Color("#162336") if is_home_sub else Color("#28141a")
		var shorts_col := Color("#122645") if is_home_sub else Color("#331317")
		sub.setup_custom_role(
			100 + i,
			bib_col,
			trim_col,
			shorts_col,
			trim_col,
			"",
			Color(1.0, 1.0, 1.0, 0.85)
		)
		sub.set_contact_shadow_opacity(0.40)
		warmup_subs.append(sub)
		var base_x := (-29.0 + float(local_i) * 3.2) if is_home_sub else (23.0 + float(local_i) * 3.2)
		var lane_z := WARMUP_Z + (float(local_i) - 1.0) * 0.22
		sub_pos.append(Vector3(base_x, 0.0, lane_z))
		sub_vel.append(Vector3.ZERO)
		sub_facing.append(0.0 if is_home_sub else PI)

func apply_quality_config(cfg: Dictionary) -> void:
	officials_level = clampi(int(cfg.get("officials_level", 2)), 0, 2)
	warmup_subs_enabled = bool(cfg.get("warmup_subs_enabled", true))
	_apply_visibility()

func _apply_visibility() -> void:
	if referee:
		referee.visible = (officials_level >= 1)
	for ar in linesmen:
		if ar:
			ar.visible = (officials_level >= 2)
	for sub in warmup_subs:
		if sub:
			sub.visible = warmup_subs_enabled and sub_active

func reset_state() -> void:
	ref_pos = Vector3(-9.0, 0.0, 7.5)
	ref_vel = Vector3.ZERO
	ref_facing = 0.0
	ref_side_z = 1.0
	ar_pos = [Vector3(-18.0, 0.0, NORTH_AR_Z), Vector3(18.0, 0.0, SOUTH_AR_Z)]
	ar_vel = [Vector3.ZERO, Vector3.ZERO]
	ar_facing = [-PI * 0.5, PI * 0.5]
	ar_flag_timer = [0.0, 0.0]
	sub_active = false
	sub_clock = 0.0
	last_warmup_tick = -1
	if referee:
		referee.reset_motion()
	for ar in linesmen:
		if ar:
			ar.set_linesman_flag_raised(false)
			ar.reset_motion()
	for sub in warmup_subs:
		if sub:
			sub.reset_motion()
	_apply_visibility()

func trigger_linesman_flag(pos_3d: Vector3, duration_sec: float = 2.4) -> void:
	if officials_level < 2 or linesmen.size() < 2:
		return
	var ar_idx := 0 if pos_3d.x <= 0.0 else 1
	ar_flag_timer[ar_idx] = maxf(ar_flag_timer[ar_idx], duration_sec)
	var ar := linesmen[ar_idx]
	if ar:
		ar.set_linesman_flag_raised(true)

func update_officials(
	delta: float,
	tick: int,
	ball_3d: Vector3,
	player_positions_3d: Array[Vector3],
	play_state: int,
	playback_speed: float,
	is_playing: bool,
	discontinuous: bool,
	total_frames: int = 0
) -> void:
	var dt := clampf(delta, 0.001, 0.08)
	var eff_dt := dt * clampf(playback_speed, 0.25, 4.0) if is_playing else 0.0

	if discontinuous:
		ar_flag_timer = [0.0, 0.0]
		for ar in linesmen:
			if ar:
				ar.set_linesman_flag_raised(false)

	# 1. Center Referee: classic FIFA diagonal offset + dynamic player/ball repulsion + box avoidance
	if referee and referee.visible:
		if ball_3d.z < -4.0:
			ref_side_z = 1.0
		elif ball_3d.z > 4.0:
			ref_side_z = -1.0

		var target_ref := Vector3(ball_3d.x - 8.2, 0.0, ball_3d.z + ref_side_z * 7.4)
		target_ref.x = clampf(target_ref.x, -44.5, 44.5)
		target_ref.z = clampf(target_ref.z, -30.5, 30.5)

		# Avoid blocking goalmouth / 6-yard corridors
		if absf(target_ref.x) > 41.0 and absf(target_ref.z) < 12.0:
			target_ref.z = (12.0 if target_ref.z >= 0.0 else -12.0)

		# Push smoothly away from nearby players & the ball
		target_ref = _apply_referee_repulsion(target_ref, ball_3d, player_positions_3d)

		if discontinuous:
			ref_pos = target_ref
			ref_vel = Vector3.ZERO
		elif eff_dt > 0.0:
			var to_t := target_ref - ref_pos
			to_t.y = 0.0
			var dist := to_t.length()
			var desired_vel := Vector3.ZERO
			if dist > 0.35:
				var spd := clampf(dist * 2.1, 0.8, REF_MAX_SPEED)
				desired_vel = (to_t / dist) * spd
			ref_vel = ref_vel.lerp(desired_vel, 1.0 - exp(-7.5 * eff_dt))
			ref_pos += ref_vel * eff_dt
			ref_pos = _clamp_referee_bounds(ref_pos)
			# Instant post-step clearance check so referee never sits inside a sprinting player/ball
			var pushed := _apply_referee_repulsion(ref_pos, ball_3d, player_positions_3d)
			ref_pos = ref_pos.lerp(pushed, 0.45)
			ref_pos = _clamp_referee_bounds(ref_pos)

		var look_ref := ball_3d - ref_pos
		look_ref.y = 0.0
		if look_ref.length_squared() > 0.04:
			var desired_f := atan2(-look_ref.z, look_ref.x)
			ref_facing = desired_f if discontinuous else lerp_angle(ref_facing, desired_f, 1.0 - exp(-8.0 * maxf(dt, 0.016)))

		referee.update_motion(
			dt,
			ref_pos,
			ref_facing,
			ref_vel.length(),
			playback_speed,
			is_playing,
			discontinuous,
			ref_vel
		)

	# 2. Assistant Referees (Linesmen) patrolling opposite halves along touchlines
	if officials_level >= 2 and linesmen.size() >= 2:
		var sorted_x: Array[float] = []
		for p in player_positions_3d:
			if absf(p.z) <= 35.6:
				sorted_x.append(p.x)
		sorted_x.sort()

		var west_line_x := sorted_x[1] if sorted_x.size() >= 2 else -18.0
		var east_line_x := sorted_x[sorted_x.size() - 2] if sorted_x.size() >= 2 else 18.0
		var targets_x := [
			clampf(lerpf(west_line_x, ball_3d.x, 0.14), -52.2, 0.0),
			clampf(lerpf(east_line_x, ball_3d.x, 0.14), 0.0, 52.2),
		]
		var line_zs := [NORTH_AR_Z, SOUTH_AR_Z]

		for i in range(2):
			var ar := linesmen[i]
			if not ar:
				continue
			var target_ar := Vector3(targets_x[i], 0.0, line_zs[i])
			if discontinuous:
				ar_pos[i] = target_ar
				ar_vel[i] = Vector3.ZERO
			elif eff_dt > 0.0:
				var dx := target_ar.x - ar_pos[i].x
				var desired_vx := 0.0
				if absf(dx) > 0.18:
					desired_vx = signf(dx) * clampf(absf(dx) * 3.0, 0.6, AR_MAX_SPEED)
				ar_vel[i] = Vector3(lerpf(ar_vel[i].x, desired_vx, 1.0 - exp(-8.5 * eff_dt)), 0.0, 0.0)
				ar_pos[i].x += ar_vel[i].x * eff_dt
				ar_pos[i].x = clampf(ar_pos[i].x, -52.2 if i == 0 else 0.0, 0.0 if i == 0 else 52.2)
				ar_pos[i].z = line_zs[i]

			if is_playing and ar_flag_timer[i] > 0.0:
				ar_flag_timer[i] = maxf(0.0, ar_flag_timer[i] - dt)
				if ar_flag_timer[i] <= 0.0:
					ar.set_linesman_flag_raised(false)

			# Look across touchline toward the pitch/ball
			var look_ar := Vector3((ball_3d.x - ar_pos[i].x) * 0.25, 0.0, 12.0 if i == 0 else -12.0)
			var df_ar := atan2(-look_ar.z, look_ar.x)
			ar_facing[i] = df_ar if discontinuous else lerp_angle(ar_facing[i], df_ar, 1.0 - exp(-7.0 * maxf(dt, 0.016)))
			ar.update_motion(
				dt,
				ar_pos[i],
				ar_facing[i],
				ar_vel[i].length(),
				playback_speed,
				is_playing,
				discontinuous,
				ar_vel[i]
			)

	# 3. Warm-Up Substitutes (minutes 30'-FT, hidden during HalfTime & FullTime)
	var before_ft := (tick < total_frames) if total_frames > 0 else true
	var want_subs := warmup_subs_enabled and (tick >= WARMUP_START_TICK and before_ft) and (play_state != 6 and play_state != 7)
	if want_subs != sub_active:
		sub_active = want_subs
		_apply_visibility()

	if sub_active:
		if discontinuous or last_warmup_tick < 0:
			sub_clock = float(tick) * 0.05
		elif is_playing:
			sub_clock += dt * clampf(playback_speed, 0.25, 4.0)
		last_warmup_tick = tick

		for i in range(warmup_subs.size()):
			var sub := warmup_subs[i]
			if not sub:
				continue
			var is_home_sub := (i < 3)
			var local_i := i % 3
			# Dedicated non-overlapping horizontal shuttle lanes (>= 1.0m gap guaranteed between all subs)
			var base_lo := (-31.6 + float(local_i) * 4.1) if is_home_sub else (20.4 + float(local_i) * 4.1)
			var lo_x := base_lo
			var hi_x := base_lo + 3.0
			var center_x := (lo_x + hi_x) * 0.5
			var amp_x := 1.42
			var freq := 0.85 + float(local_i) * 0.14
			var phase := sub_clock * freq + float(i) * 1.47
			var target_x := center_x + sin(phase) * amp_x
			var vel_x := cos(phase) * amp_x * freq
			var lane_z := WARMUP_Z + (float(local_i) - 1.0) * 0.28
			var new_p := Vector3(clampf(target_x, lo_x, hi_x), 0.0, lane_z)
			sub_pos[i] = new_p
			sub_vel[i] = Vector3(vel_x, 0.0, 0.0)
			sub_facing[i] = 0.0 if vel_x >= 0.0 else PI
			sub.update_motion(
				dt,
				sub_pos[i],
				sub_facing[i],
				absf(vel_x),
				playback_speed,
				is_playing,
				discontinuous,
				sub_vel[i]
			)

func _apply_referee_repulsion(pos: Vector3, ball_3d: Vector3, players: Array[Vector3]) -> Vector3:
	var out := pos
	var db := Vector3(out.x - ball_3d.x, 0.0, out.z - ball_3d.z)
	var db_len := db.length()
	if db_len < REF_MIN_BALL_DIST:
		var push_b := (db / db_len) if db_len > 0.01 else Vector3(-0.707, 0.0, 0.707)
		out += push_b * (REF_MIN_BALL_DIST - db_len)
	for p in players:
		var dp := Vector3(out.x - p.x, 0.0, out.z - p.z)
		var d_len := dp.length()
		if d_len < REF_MIN_PLAYER_DIST:
			var push_p := (dp / d_len) if d_len > 0.01 else Vector3(0.0, 0.0, 1.0)
			out += push_p * (REF_MIN_PLAYER_DIST - d_len)
	return out

func _clamp_referee_bounds(pos: Vector3) -> Vector3:
	var x := clampf(pos.x, -45.5, 45.5)
	var z := clampf(pos.z, -31.5, 31.5)
	if absf(x) > 42.5 and absf(z) < 11.0:
		z = 11.0 if z >= 0.0 else -11.0
	return Vector3(x, 0.0, z)

func get_referee_position() -> Vector3:
	return ref_pos

func get_linesman_position(idx: int) -> Vector3:
	if idx < 0 or idx >= ar_pos.size():
		return Vector3.ZERO
	return ar_pos[idx]

func is_linesman_flag_raised(idx: int) -> bool:
	if idx < 0 or idx >= linesmen.size() or not linesmen[idx]:
		return false
	return linesmen[idx].is_linesman_flag_raised()

func get_active_warmup_sub_count() -> int:
	return warmup_subs.size() if (warmup_subs_enabled and sub_active) else 0

func get_warmup_sub_positions() -> Array[Vector3]:
	return sub_pos.duplicate()

func get_officials_level() -> int:
	return officials_level
