extends Node
class_name PitchScuffManager3D

const GraphicsSettingsScript = preload("res://scripts/graphics_settings_3d.gd")

const TEX_W: int = 1024
const TEX_H: int = 512
const PITCH_HALF_W: float = 52.5
const PITCH_HALF_H: float = 34.0
const PITCH_W: float = 105.0
const PITCH_H: float = 68.0
const MIN_UPLOAD_INTERVAL: float = 1.0 / 15.0

var scuff_img: Image = null
var scuff_tex: ImageTexture = null
var is_headless: bool = false
var enabled: bool = true
var dirty: bool = false
var upload_cooldown: float = 0.0
var stamp_count: int = 0

var pitch_mat: ShaderMaterial = null
var grass_shells_node: Node = null

var prev_vels_xz: Array[Vector2] = []
var has_prev_vel: Array[bool] = []
var skid_cooldowns: Array[float] = []

func _init() -> void:
	prev_vels_xz.resize(22)
	has_prev_vel.resize(22)
	skid_cooldowns.resize(22)
	for i in range(22):
		prev_vels_xz[i] = Vector2.ZERO
		has_prev_vel[i] = false
		skid_cooldowns[i] = 0.0

func _exit_tree() -> void:
	_unbind_textures()
	scuff_tex = null
	scuff_img = null
	pitch_mat = null
	grass_shells_node = null

func setup(p_pitch_mat: ShaderMaterial, p_grass_shells: Node) -> void:
	is_headless = GraphicsSettingsScript.is_headless()
	pitch_mat = p_pitch_mat
	grass_shells_node = p_grass_shells

	scuff_img = Image.create(TEX_W, TEX_H, false, Image.FORMAT_RGBA8)
	scuff_img.fill(Color(0.0, 0.0, 0.0, 1.0))

	if not is_headless:
		scuff_tex = ImageTexture.create_from_image(scuff_img)
	_bind_textures()

func _bind_textures() -> void:
	var active := enabled and (scuff_tex != null) and (not is_headless)
	if pitch_mat:
		pitch_mat.set_shader_parameter("has_scuff_tex", active)
		pitch_mat.set_shader_parameter("scuff_map_tex", scuff_tex if active else null)
	if grass_shells_node and grass_shells_node.has_method("set_scuff_texture"):
		grass_shells_node.set_scuff_texture(scuff_tex if active else null, active)

func _unbind_textures() -> void:
	if pitch_mat:
		pitch_mat.set_shader_parameter("has_scuff_tex", false)
		pitch_mat.set_shader_parameter("scuff_map_tex", null)
	if grass_shells_node and grass_shells_node.has_method("set_scuff_texture"):
		grass_shells_node.set_scuff_texture(null, false)

func set_enabled(p_enabled: bool) -> void:
	if enabled == p_enabled:
		return
	enabled = p_enabled
	_bind_textures()

func is_enabled() -> bool:
	return enabled

func get_stamp_count() -> int:
	return stamp_count

func clear_all() -> void:
	stamp_count = 0
	dirty = false
	upload_cooldown = 0.0
	for i in range(22):
		prev_vels_xz[i] = Vector2.ZERO
		has_prev_vel[i] = false
		skid_cooldowns[i] = 0.0
	if scuff_img:
		scuff_img.fill(Color(0.0, 0.0, 0.0, 1.0))
		if scuff_tex and not is_headless:
			scuff_tex.update(scuff_img)

func sample_world_scuff(world_x: float, world_z: float) -> Color:
	if not scuff_img:
		return Color(0.0, 0.0, 0.0, 1.0)
	if absf(world_x) > PITCH_HALF_W or absf(world_z) > PITCH_HALF_H:
		return Color(0.0, 0.0, 0.0, 1.0)
	var px := clampi(int(((world_x + PITCH_HALF_W) / PITCH_W) * float(TEX_W - 1)), 0, TEX_W - 1)
	var py := clampi(int(((world_z + PITCH_HALF_H) / PITCH_H) * float(TEX_H - 1)), 0, TEX_H - 1)
	return scuff_img.get_pixel(px, py)

func force_upload() -> void:
	if dirty and scuff_tex and scuff_img and enabled and not is_headless:
		scuff_tex.update(scuff_img)
		dirty = false
		upload_cooldown = MIN_UPLOAD_INTERVAL

func tick_upload(delta: float, playback_speed: float) -> void:
	if upload_cooldown > 0.0:
		upload_cooldown = maxf(0.0, upload_cooldown - delta)
	if not dirty or not enabled or is_headless or not scuff_tex or not scuff_img:
		return
	if playback_speed > 4.0:
		return
	if upload_cooldown <= 0.0:
		scuff_tex.update(scuff_img)
		dirty = false
		upload_cooldown = MIN_UPLOAD_INTERVAL

func stamp_slide_tackle(world_pos: Vector3, dir_xz: Vector2, length_m: float = 1.85) -> void:
	if not enabled or not scuff_img:
		return
	var dir_n := dir_xz.normalized() if dir_xz.length_squared() > 0.0001 else Vector2(1.0, 0.0)
	var seg_len := clampf(length_m, 1.4, 2.2)
	var p0 := Vector2(world_pos.x, world_pos.z) - dir_n * (seg_len * 0.45)
	var p1 := Vector2(world_pos.x, world_pos.z) + dir_n * (seg_len * 0.55)
	var chalk := 0.46 if _is_near_line(world_pos.x, world_pos.z, 0.9) else 0.08
	# Twin tapered gouge tracks for realistic slide-tackle turf scar
	_stamp_tapered_streak(p0, p1, 0.24, 0.78, 0.96, chalk)
	var perp := Vector2(-dir_n.y, dir_n.x) * 0.16
	_stamp_tapered_streak(p0 + perp, p1 + perp * 0.8, 0.12, 0.45, 0.72, chalk * 0.7)
	stamp_count += 1

func stamp_gk_dive(world_pos: Vector3, dir_xz: Vector2) -> void:
	if not enabled or not scuff_img:
		return
	var dir_n := dir_xz.normalized() if dir_xz.length_squared() > 0.0001 else Vector2(0.0, 1.0)
	var p0 := Vector2(world_pos.x, world_pos.z) - dir_n * 0.55
	var p1 := Vector2(world_pos.x, world_pos.z) + dir_n * 0.75
	var chalk := 0.38 if _is_near_line(world_pos.x, world_pos.z, 0.9) else 0.06
	_stamp_tapered_streak(p0, p1, 0.42, 0.52, 0.88, chalk)
	stamp_count += 1

func stamp_ball_bounce(world_pos: Vector3, intensity: float = 1.0) -> void:
	if not enabled or not scuff_img:
		return
	var s := clampf(intensity, 0.35, 1.25)
	var chalk := (0.34 if _is_near_line(world_pos.x, world_pos.z, 0.65) else 0.0) * s
	_stamp_disc(Vector2(world_pos.x, world_pos.z), 0.24, 0.18 * s, 0.40 * s, chalk)
	stamp_count += 1

func update_player_skids(
	delta: float,
	positions_3d: Array[Vector3],
	velocities_3d: Array[Vector3],
	playback_speed: float,
	is_playing: bool,
	is_discontinuous: bool
) -> void:
	if not enabled or not scuff_img:
		return
	if is_discontinuous:
		for i in range(22):
			has_prev_vel[i] = false
			skid_cooldowns[i] = 0.0
		return
	if not is_playing or playback_speed > 4.0:
		return
	var dt := clampf(delta, 0.001, 0.1)
	var sim_dt := maxf(dt * playback_speed, 0.015)
	var count := mini(22, mini(positions_3d.size(), velocities_3d.size()))
	for i in range(count):
		if skid_cooldowns[i] > 0.0:
			skid_cooldowns[i] = maxf(0.0, skid_cooldowns[i] - dt)
		var v_xz := Vector2(velocities_3d[i].x, velocities_3d[i].z)
		if i == 0 or i == 11:
			prev_vels_xz[i] = v_xz
			has_prev_vel[i] = true
			continue
		if has_prev_vel[i]:
			var speed := v_xz.length()
			var accel := (v_xz - prev_vels_xz[i]).length() / sim_dt
			if speed > 5.0 and accel > 7.5 and skid_cooldowns[i] <= 0.0:
				var p := Vector2(positions_3d[i].x, positions_3d[i].z)
				var dir_n := v_xz / speed
				var perp := Vector2(-dir_n.y, dir_n.x) * 0.12
				var chalk := 0.24 if _is_near_line(p.x, p.y, 0.7) else 0.03
				_stamp_tapered_streak(p - perp - dir_n * 0.18, p - perp + dir_n * 0.20, 0.09, 0.14, 0.45, chalk)
				_stamp_tapered_streak(p + perp - dir_n * 0.18, p + perp + dir_n * 0.20, 0.09, 0.14, 0.45, chalk)
				skid_cooldowns[i] = 0.22
				stamp_count += 1
		prev_vels_xz[i] = v_xz
		has_prev_vel[i] = true

func _stamp_tapered_streak(p0: Vector2, p1: Vector2, radius_m: float, r_val: float, g_val: float, b_val: float) -> void:
	var min_x := minf(p0.x, p1.x) - radius_m - 0.1
	var max_x := maxf(p0.x, p1.x) + radius_m + 0.1
	var min_z := minf(p0.y, p1.y) - radius_m - 0.1
	var max_z := maxf(p0.y, p1.y) + radius_m + 0.1
	if max_x < -PITCH_HALF_W or min_x > PITCH_HALF_W or max_z < -PITCH_HALF_H or min_z > PITCH_HALF_H:
		return

	var ix0 := clampi(int(floor(((min_x + PITCH_HALF_W) / PITCH_W) * float(TEX_W - 1))), 0, TEX_W - 1)
	var ix1 := clampi(int(ceil(((max_x + PITCH_HALF_W) / PITCH_W) * float(TEX_W - 1))), 0, TEX_W - 1)
	var iy0 := clampi(int(floor(((min_z + PITCH_HALF_H) / PITCH_H) * float(TEX_H - 1))), 0, TEX_H - 1)
	var iy1 := clampi(int(ceil(((max_z + PITCH_HALF_H) / PITCH_H) * float(TEX_H - 1))), 0, TEX_H - 1)

	var ba := p1 - p0
	var ba_len_sq := maxf(ba.dot(ba), 0.0001)
	var inv_w := PITCH_W / float(TEX_W - 1)
	var inv_h := PITCH_H / float(TEX_H - 1)

	for iy in range(iy0, iy1 + 1):
		var wz := -PITCH_HALF_H + float(iy) * inv_h
		for ix in range(ix0, ix1 + 1):
			var wx := -PITCH_HALF_W + float(ix) * inv_w
			var pt := Vector2(wx, wz)
			var t := clampf((pt - p0).dot(ba) / ba_len_sq, 0.0, 1.0)
			var closest := p0 + ba * t
			var dist := pt.distance_to(closest)
			var local_r := radius_m * lerpf(0.75, 1.15, sin(t * PI))
			if dist >= local_r:
				continue
			var falloff := 1.0 - (dist / local_r)
			falloff = falloff * falloff * (3.0 - 2.0 * falloff)
			# Slight longitudinal taper at start and end of gouge
			var end_env := clampf(minf(t * 5.0, (1.0 - t) * 4.5), 0.25, 1.0)
			var w := falloff * end_env
			var prev := scuff_img.get_pixel(ix, iy)
			var nr := maxf(prev.r, clampf(r_val * w, 0.0, 1.0))
			var ng := maxf(prev.g, clampf(g_val * w, 0.0, 1.0))
			var nb := maxf(prev.b, clampf(b_val * w, 0.0, 1.0))
			if nr > prev.r + 0.002 or ng > prev.g + 0.002 or nb > prev.b + 0.002:
				scuff_img.set_pixel(ix, iy, Color(nr, ng, nb, 1.0))
				dirty = true

func _stamp_disc(center: Vector2, radius_m: float, r_val: float, g_val: float, b_val: float) -> void:
	if absf(center.x) > PITCH_HALF_W + radius_m or absf(center.y) > PITCH_HALF_H + radius_m:
		return
	var ix0 := clampi(int(floor(((center.x - radius_m + PITCH_HALF_W) / PITCH_W) * float(TEX_W - 1))), 0, TEX_W - 1)
	var ix1 := clampi(int(ceil(((center.x + radius_m + PITCH_HALF_W) / PITCH_W) * float(TEX_W - 1))), 0, TEX_W - 1)
	var iy0 := clampi(int(floor(((center.y - radius_m + PITCH_HALF_H) / PITCH_H) * float(TEX_H - 1))), 0, TEX_H - 1)
	var iy1 := clampi(int(ceil(((center.y + radius_m + PITCH_HALF_H) / PITCH_H) * float(TEX_H - 1))), 0, TEX_H - 1)

	var inv_w := PITCH_W / float(TEX_W - 1)
	var inv_h := PITCH_H / float(TEX_H - 1)
	for iy in range(iy0, iy1 + 1):
		var wz := -PITCH_HALF_H + float(iy) * inv_h
		for ix in range(ix0, ix1 + 1):
			var wx := -PITCH_HALF_W + float(ix) * inv_w
			var dist := center.distance_to(Vector2(wx, wz))
			if dist >= radius_m:
				continue
			var w := 1.0 - (dist / radius_m)
			w = w * w
			var prev := scuff_img.get_pixel(ix, iy)
			var nr := maxf(prev.r, clampf(r_val * w, 0.0, 1.0))
			var ng := maxf(prev.g, clampf(g_val * w, 0.0, 1.0))
			var nb := maxf(prev.b, clampf(b_val * w, 0.0, 1.0))
			if nr > prev.r + 0.002 or ng > prev.g + 0.002 or nb > prev.b + 0.002:
				scuff_img.set_pixel(ix, iy, Color(nr, ng, nb, 1.0))
				dirty = true

static func _is_near_line(x: float, z: float, tol: float) -> bool:
	var ax := absf(x)
	var az := absf(z)
	if absf(az - 34.0) <= tol and ax <= 52.5 + tol:
		return true
	if absf(ax - 52.5) <= tol and az <= 34.0 + tol:
		return true
	if ax <= tol and az <= 34.0 + tol:
		return true
	if absf(ax - 36.0) <= tol and az <= 20.16 + tol:
		return true
	if absf(az - 20.16) <= tol and ax >= 36.0 - tol and ax <= 52.5 + tol:
		return true
	if absf(ax - 47.0) <= tol and az <= 9.16 + tol:
		return true
	if absf(az - 9.16) <= tol and ax >= 47.0 - tol and ax <= 52.5 + tol:
		return true
	if absf(sqrt(x * x + z * z) - 9.15) <= tol:
		return true
	return false

