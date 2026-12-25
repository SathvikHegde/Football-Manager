extends Node3D
class_name StadiumBuilder3D

const CUSTOM_STADIUM_PATH: String = "res://assets/stadium/stadium.glb"
const CROWD_SHADER: Shader = preload("res://shaders/crowd_spectator.gdshader")
const LED_BOARD_SHADER: Shader = preload("res://shaders/led_board.gdshader")
const JUMBOTRON_SHADER: Shader = preload("res://shaders/jumbotron_screen.gdshader")
const CROWD_FLAG_SHADER: Shader = preload("res://shaders/crowd_flag.gdshader")
const CROWD_FLASH_SHADER: Shader = preload("res://shaders/crowd_flash.gdshader")
const ProcTexScript = preload("res://scripts/procedural_textures_3d.gd")
const GraphicsSettingsScript = preload("res://scripts/graphics_settings_3d.gd")

# Shared geometric constants guaranteeing flush joins between straight stands & curved corners
const NORTH_SOUTH_LEN: float = 114.0 # x in [-57, +57] at z = +-44.5
const EAST_WEST_LEN: float = 74.0    # z in [-37, +37] at x = +-64.5
const CORNER_R_INNER: float = 7.5
const CORNER_SEGMENTS: int = 5

const LOWER_BASE_Y: float = 0.90
const LOWER_ROWS: int = 10
const LOWER_DEPTH: float = 1.50
const LOWER_RISE: float = 0.72
const FRONT_WALL_T: float = 0.45
const LOWER_END_D: float = FRONT_WALL_T + float(LOWER_ROWS) * LOWER_DEPTH # 15.45

const SKYBOX_BASE_Y: float = LOWER_BASE_Y + float(LOWER_ROWS) * LOWER_RISE # 8.10
const RIBBON_H: float = 1.15
const SKYBOX_TOP_Y: float = SKYBOX_BASE_Y + RIBBON_H + 2.90 # 12.15

const UPPER_ROWS: int = 7
const UPPER_DEPTH: float = 1.35
const UPPER_RISE: float = 0.78
const UPPER_START_D: float = 15.45
const UPPER_END_D: float = UPPER_START_D + float(UPPER_ROWS) * UPPER_DEPTH # 24.90
const UPPER_TOP_Y: float = SKYBOX_TOP_Y + float(UPPER_ROWS) * UPPER_RISE # 17.61
const BACK_WALL_D: float = 26.20
const ROOF_FRONT_D: float = 4.50
const ROOF_BACK_Y: float = 21.85
const ROOF_FRONT_Y: float = 22.85

const TOWER_RADIUS_FROM_CORNER: float = 39.2
const TOWER_HEIGHT: float = 41.0

const HOME_COLORS: Array[Color] = [
	Color("#1565c0"),
	Color("#0d47a1"),
	Color("#1e88e5"),
	Color("#103b7a"),
	Color("#2962a8"),
	Color("#dce6f2"),
]

const AWAY_COLORS: Array[Color] = [
	Color("#c62828"),
	Color("#b71c1c"),
	Color("#e53935"),
	Color("#8e2420"),
	Color("#a32626"),
	Color("#e8dcd8"),
]

const NEUTRAL_COLORS: Array[Color] = [
	Color("#1f252e"),
	Color("#2c343e"),
	Color("#3b4252"),
	Color("#4c566a"),
	Color("#555d66"),
	Color("#3f473c"),
	Color("#6b5c4d"),
]

const HOME_SEAT_BASE: Color = Color("#134284")
const AWAY_SEAT_BASE: Color = Color("#8f2224")
const WHITE_SEAT_STRIPE: Color = Color("#dfe6f0")

var using_custom_stadium: bool = false
var spectator_count: int = 0
var seat_shell_count: int = 0
var ultras_flag_count: int = 0
var steward_count: int = 0
var flash_count: int = 0
var is_evening: bool = false
var is_headless: bool = false

var proc_tex: ProcTexScript = null
var tarmac_mat: StandardMaterial3D = null

var crowd_multimesh_inst: MultiMeshInstance3D = null
var seat_shells_inst: MultiMeshInstance3D = null
var ultras_flags_inst: MultiMeshInstance3D = null
var stewards_inst: MultiMeshInstance3D = null
var camera_flashes_inst: MultiMeshInstance3D = null

var floodlight_lamp_mats: Array[StandardMaterial3D] = []
var floodlight_spots: Array[SpotLight3D] = []
var floodlight_head_positions: Array[Vector3] = []
var truss_shadow_casters: Array[MeshInstance3D] = []
var truss_shadows_enabled: bool = false

var ad_board_mat: ShaderMaterial = null
var ribbon_led_mat: ShaderMaterial = null
var jumbotron_mat: ShaderMaterial = null
var corner_flag_mat: ShaderMaterial = null
var ultras_flag_mat: ShaderMaterial = null
var camera_flash_mat: ShaderMaterial = null
var skybox_glass_mat: StandardMaterial3D = null

var corner_flag_holders: Array[Node3D] = []
var corner_flag_tilt_xz: Array[Vector2] = []
var corner_flag_vel_xz: Array[Vector2] = []

var spider_cam_root: Node3D = null
var spider_cam_pod: Node3D = null
var spider_cam_gimbal: Node3D = null
var spider_cam_led_mat: StandardMaterial3D = null
var spider_cam_cables_inst: MeshInstance3D = null
var spider_cam_cables_mesh: ImmediateMesh = null
var spider_cam_anchors: Array[Vector3] = []
var spider_cam_pos: Vector3 = Vector3(0.0, 19.6, -2.5)
var spider_cam_clock: float = 0.0
var spider_cam_last_drawn: Vector3 = Vector3(999.0, 999.0, 999.0)
var prev_ball_for_flags: Vector3 = Vector3.ZERO
var has_prev_ball_for_flags: bool = false

var scoreboard_vp: SubViewport = null
var sb_score_label: Label = null
var sb_clock_label: Label = null
var sb_half_label: Label = null
var sb_goal_banner: ColorRect = null
var sb_goal_label: Label = null
var sb_last_key: String = ""
var sb_last_score_text: String = "HOME  0 - 0  AWAY"

var current_crowd_target: int = 6400
var current_flash_target: int = 200
var current_night_factor: float = 0.0
var current_wind: float = 0.05
var flash_surge_val: float = 0.0
var flash_surge_timer: float = 0.0
var current_fx_level: int = 1

var excitement_value: float = 0.0
var excitement_peak: float = 0.0
var excitement_hold_timer: float = 0.0
var excitement_decay_rate: float = 0.85

var _rng_global := RandomNumberGenerator.new()

func _ready() -> void:
	is_headless = GraphicsSettingsScript.is_headless()
	proc_tex = ProcTexScript.new()
	_build_stadium()
	_apply_global_excitement(0.0)
	set_evening_mode(false)

func _exit_tree() -> void:
	if proc_tex:
		proc_tex.clear_cache()
		proc_tex = null
	if jumbotron_mat:
		jumbotron_mat.set_shader_parameter("screen_tex", null)
	if spider_cam_cables_mesh:
		spider_cam_cables_mesh.clear_surfaces()
		spider_cam_cables_mesh = null
	truss_shadow_casters.clear()
	corner_flag_holders.clear()

func _process(delta: float) -> void:
	if excitement_hold_timer > 0.0:
		excitement_hold_timer = maxf(0.0, excitement_hold_timer - delta)
		if absf(excitement_value - excitement_peak) > 0.001:
			excitement_value = lerpf(excitement_value, excitement_peak, 1.0 - exp(-10.0 * delta))
			_apply_global_excitement(excitement_value)
	elif excitement_value > 0.001:
		excitement_value = maxf(0.0, excitement_value - excitement_decay_rate * delta)
		_apply_global_excitement(excitement_value)
	elif excitement_value != 0.0:
		excitement_value = 0.0
		_apply_global_excitement(0.0)

	if flash_surge_timer > 0.0:
		flash_surge_timer = maxf(0.0, flash_surge_timer - delta)
		flash_surge_val = clampf(flash_surge_timer / 1.2, 0.0, 1.0)
		if camera_flash_mat:
			camera_flash_mat.set_shader_parameter("flash_surge", flash_surge_val)
	elif flash_surge_val > 0.001:
		flash_surge_val = maxf(0.0, flash_surge_val - delta * 1.4)
		if camera_flash_mat:
			camera_flash_mat.set_shader_parameter("flash_surge", flash_surge_val)

func is_using_custom_stadium() -> bool:
	return using_custom_stadium

func get_spectator_count() -> int:
	return spectator_count

func get_visible_spectator_count() -> int:
	if crowd_multimesh_inst and crowd_multimesh_inst.multimesh:
		var vc := crowd_multimesh_inst.multimesh.visible_instance_count
		return vc if vc >= 0 else crowd_multimesh_inst.multimesh.instance_count
	return 0

func get_seat_shell_count() -> int:
	return seat_shell_count

func get_ultras_flag_count() -> int:
	return ultras_flag_count

func get_steward_count() -> int:
	return steward_count

func get_flash_count() -> int:
	if camera_flashes_inst and camera_flashes_inst.multimesh:
		var vc := camera_flashes_inst.multimesh.visible_instance_count
		return vc if vc >= 0 else camera_flashes_inst.multimesh.instance_count
	return 0

func get_floodlight_lamp_positions() -> Array[Vector3]:
	return floodlight_head_positions.duplicate()

func get_tarmac_material() -> StandardMaterial3D:
	return tarmac_mat

func get_jumbotron_text() -> String:
	return sb_last_score_text

func get_crowd_excitement() -> float:
	return excitement_value

func pulse_crowd_excitement(intensity: float, duration_sec: float) -> void:
	var clamped_i := clampf(intensity, 0.0, 1.0)
	if clamped_i >= excitement_value or excitement_hold_timer <= 0.0:
		excitement_peak = clamped_i
		excitement_value = maxf(excitement_value, clamped_i * 0.85)
		excitement_hold_timer = maxf(excitement_hold_timer, maxf(0.25, duration_sec))
		excitement_decay_rate = 0.72 if clamped_i >= 0.9 else 0.95
		_apply_global_excitement(excitement_value)
	if clamped_i >= 0.58:
		pulse_camera_flashes(clamped_i, maxf(1.2, duration_sec * 0.85))

func pulse_camera_flashes(intensity: float, duration_sec: float) -> void:
	flash_surge_val = maxf(flash_surge_val, clampf(intensity, 0.0, 1.0))
	flash_surge_timer = maxf(flash_surge_timer, clampf(duration_sec, 0.3, 4.0))
	if camera_flash_mat:
		camera_flash_mat.set_shader_parameter("flash_surge", flash_surge_val)

func set_crowd_excitement(level: float) -> void:
	excitement_value = clampf(level, 0.0, 1.0)
	excitement_peak = excitement_value
	excitement_hold_timer = 0.0
	_apply_global_excitement(excitement_value)

func reset_crowd_excitement() -> void:
	excitement_value = 0.0
	excitement_peak = 0.0
	excitement_hold_timer = 0.0
	flash_surge_val = 0.0
	flash_surge_timer = 0.0
	if camera_flash_mat:
		camera_flash_mat.set_shader_parameter("flash_surge", 0.0)
	_apply_global_excitement(0.0)

func set_weather_wind(wind_strength: float) -> void:
	current_wind = clampf(wind_strength, 0.0, 0.35)
	if corner_flag_mat:
		corner_flag_mat.set_shader_parameter("wind_strength", current_wind)
	if ultras_flag_mat:
		ultras_flag_mat.set_shader_parameter("wind_strength", current_wind)

func set_night_factor(night: float) -> void:
	current_night_factor = clampf(night, 0.0, 1.0)
	if camera_flash_mat:
		camera_flash_mat.set_shader_parameter("night_factor", current_night_factor)
	if jumbotron_mat:
		jumbotron_mat.set_shader_parameter("brightness", lerpf(1.05, 1.55, current_night_factor))

func apply_quality_config(cfg: Dictionary) -> void:
	current_fx_level = int(cfg.get("fx_level", 1))
	current_crowd_target = int(cfg.get("crowd_target", 6400))
	current_flash_target = int(cfg.get("flash_count", 200))

	if crowd_multimesh_inst and crowd_multimesh_inst.multimesh:
		crowd_multimesh_inst.multimesh.visible_instance_count = mini(current_crowd_target, spectator_count)

	if seat_shells_inst:
		seat_shells_inst.visible = (current_fx_level >= 1)
	if ultras_flags_inst:
		ultras_flags_inst.visible = (current_fx_level >= 1)
	if camera_flashes_inst and camera_flashes_inst.multimesh:
		var fv := mini(current_flash_target, flash_count)
		camera_flashes_inst.multimesh.visible_instance_count = fv
		camera_flashes_inst.visible = (fv > 0)
	if spider_cam_root:
		spider_cam_root.visible = (current_fx_level >= 1)

func set_evening_mode(evening: bool) -> void:
	set_floodlight_power(1.0 if evening else 0.0, evening)

func set_truss_shadows_enabled(enabled: bool) -> void:
	var target := enabled and (not is_headless)
	if truss_shadows_enabled == target:
		return
	truss_shadows_enabled = target
	var mode := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if target else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for mi in truss_shadow_casters:
		if mi and is_instance_valid(mi):
			mi.cast_shadow = mode

func is_truss_shadows_enabled() -> bool:
	return truss_shadows_enabled

func set_floodlight_power(power: float, evening_look: bool) -> void:
	var p := clampf(power, 0.0, 1.0)
	is_evening = evening_look
	set_night_factor(1.0 if evening_look else 0.0)

	for mat in floodlight_lamp_mats:
		if p > 0.05:
			mat.albedo_color = Color(0.95, 0.94, 0.88).lerp(Color(1.0, 0.98, 0.92), p)
			mat.emission_enabled = true
			mat.emission = Color(1.0, 0.92, 0.78).lerp(Color(1.0, 0.97, 0.90), p)
			mat.emission_energy_multiplier = lerpf(1.6, 4.6, p)
		else:
			mat.albedo_color = Color(0.84, 0.86, 0.90)
			mat.emission_enabled = false
			mat.emission_energy_multiplier = 0.0

	for spot in floodlight_spots:
		spot.visible = (p > 0.05)
		spot.spot_range = 215.0
		spot.spot_angle = 62.0
		spot.spot_attenuation = 0.62
		spot.light_energy = 8.4 * p
		spot.light_color = Color(1.0, 0.88, 0.72).lerp(Color(0.94, 0.97, 1.0), p)

	if ad_board_mat:
		ad_board_mat.set_shader_parameter("emission_strength", lerpf(0.14, 0.38, p if evening_look else p * 0.65))
	if ribbon_led_mat:
		ribbon_led_mat.set_shader_parameter("emission_strength", lerpf(0.16, 0.42, p if evening_look else p * 0.65))

	if skybox_glass_mat:
		skybox_glass_mat.emission_enabled = true
		if evening_look:
			skybox_glass_mat.emission_energy_multiplier = lerpf(0.85, 1.45, p)
		elif p > 0.1:
			skybox_glass_mat.emission_energy_multiplier = lerpf(0.22, 0.78, p)
		else:
			skybox_glass_mat.emission_energy_multiplier = 0.18

func update_scoreboard(score_home: int, score_away: int, tick: int, half_num: int, play_state_id: int, clock_override: String = "") -> void:
	if not scoreboard_vp:
		return
	var total_sec := int(float(maxi(0, tick)) * 0.05)
	var clock_str := clock_override if not clock_override.is_empty() else ("%02d:%02d" % [total_sec / 60, total_sec % 60])
	var half_tag := "1ST" if half_num == 1 else "2ND"
	if play_state_id == 6:
		half_tag = "HT"
	elif play_state_id == 7:
		half_tag = "FT"
	var goal_on := (play_state_id == 5)
	var key := "%d|%d|%s|%s|%d" % [score_home, score_away, clock_str, half_tag, 1 if goal_on else 0]
	if key == sb_last_key:
		return
	sb_last_key = key

	sb_last_score_text = "HOME  %d - %d  AWAY" % [score_home, score_away]
	if sb_score_label:
		sb_score_label.text = sb_last_score_text
	if sb_clock_label:
		sb_clock_label.text = clock_str
	if sb_half_label:
		sb_half_label.text = half_tag
	if sb_goal_banner:
		sb_goal_banner.visible = goal_on
	if sb_goal_label:
		sb_goal_label.visible = goal_on
	if not is_headless:
		scoreboard_vp.render_target_update_mode = SubViewport.UPDATE_ONCE

func _apply_global_excitement(val: float) -> void:
	RenderingServer.global_shader_parameter_set("crowd_excitement", clampf(val, 0.0, 1.0))

func _build_stadium() -> void:
	if ResourceLoader.exists(CUSTOM_STADIUM_PATH):
		var loaded := load(CUSTOM_STADIUM_PATH)
		if loaded is PackedScene:
			var custom_inst := (loaded as PackedScene).instantiate() as Node3D
			if custom_inst:
				custom_inst.name = "CustomStadium"
				custom_inst.position = Vector3.ZERO
				add_child(custom_inst)
				using_custom_stadium = true
				return
		push_warning("[StadiumBuilder3D] Custom stadium at %s failed to load; using procedural bowl." % CUSTOM_STADIUM_PATH)

	using_custom_stadium = false
	floodlight_lamp_mats.clear()
	floodlight_spots.clear()
	floodlight_head_positions.clear()
	truss_shadow_casters.clear()

	# Build cached procedural PBR materials (512x512 seamless triplets)
	var concrete_mat := _make_pbr_mat("concrete", Color(0.92, 0.93, 0.95), 0.92, 0.0, Vector3(0.14, 0.14, 0.14), true)
	var concrete_dark_mat := _make_pbr_mat("concrete_dark", Color(0.88, 0.90, 0.94), 0.90, 0.0, Vector3(0.14, 0.14, 0.14), true)
	var steel_mat := _make_pbr_mat("steel", Color(0.86, 0.90, 0.95), 0.44, 0.65, Vector3(0.22, 0.22, 0.22), true)
	var roof_deck_mat := _make_pbr_mat("steel", Color(1.35, 1.38, 1.42), 0.56, 0.42, Vector3(0.12, 0.12, 0.12), true)
	var glazing_mat := _make_pbr_mat("glazing", Color(0.80, 0.88, 0.96, 0.58), 0.24, 0.08, Vector3(0.25, 0.25, 0.25), true)
	glazing_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glazing_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	skybox_glass_mat = _make_pbr_mat("skybox_glass", Color(0.95, 0.96, 1.0), 0.18, 0.25, Vector3(4.0, 0.5, 1.0), false)
	var sky_set := proc_tex.get_set("skybox_glass")
	if sky_set.has("emission"):
		skybox_glass_mat.emission_enabled = true
		skybox_glass_mat.emission_texture = sky_set["emission"]
		skybox_glass_mat.emission_operator = BaseMaterial3D.EMISSION_OP_ADD
		skybox_glass_mat.emission_energy_multiplier = 0.22

	tarmac_mat = _make_pbr_mat("tarmac", Color(0.92, 0.94, 0.98), 0.90, 0.0, Vector3(18.0, 14.0, 1.0), false)

	var fascia_home_mat := _make_mat(Color(0.08, 0.27, 0.56), 0.62, 0.12)
	var fascia_away_mat := _make_mat(Color(0.56, 0.13, 0.14), 0.62, 0.12)
	var vomitory_mat := _make_mat(Color(0.03, 0.04, 0.06), 0.96, 0.0)
	var rail_mat := steel_mat

	# Reactive LED materials (perimeter boards + 360-deg upper ribbon)
	ad_board_mat = ShaderMaterial.new()
	ad_board_mat.shader = LED_BOARD_SHADER
	ad_board_mat.set_shader_parameter("emission_strength", 0.16)
	ad_board_mat.set_shader_parameter("is_ribbon", false)
	ad_board_mat.set_shader_parameter("scroll_speed", 1.8)
	ad_board_mat.set_shader_parameter("panel_length", 12.0)

	ribbon_led_mat = ShaderMaterial.new()
	ribbon_led_mat.shader = LED_BOARD_SHADER
	ribbon_led_mat.set_shader_parameter("emission_strength", 0.18)
	ribbon_led_mat.set_shader_parameter("is_ribbon", true)
	ribbon_led_mat.set_shader_parameter("scroll_speed", 2.1)
	ribbon_led_mat.set_shader_parameter("panel_length", 15.0)

	var stands_root := Node3D.new()
	stands_root.name = "Stands"
	add_child(stands_root)

	var spec_transforms: Array[Transform3D] = []
	var spec_colors: Array[Color] = []
	var shell_transforms: Array[Transform3D] = []
	var shell_colors: Array[Color] = []
	var flag_transforms: Array[Transform3D] = []
	var flag_colors: Array[Color] = []
	var flash_transforms: Array[Transform3D] = []

	var rng := RandomNumberGenerator.new()
	rng.seed = 46022026

	# North Stand (far sideline, z <= -44.5): two-tier + lit skyboxes + cantilevered truss roof + midfield tunnel
	_build_straight_stand(
		stands_root, "NorthStand",
		NORTH_SOUTH_LEN, Vector3(0.0, 0.0, -44.5), 0.0,
		true, true, true, true,
		concrete_mat, concrete_dark_mat, fascia_home_mat, steel_mat, roof_deck_mat, glazing_mat, vomitory_mat, rail_mat,
		spec_transforms, spec_colors, shell_transforms, shell_colors, flag_transforms, flag_colors, flash_transforms,
		rng, 0
	)

	# South Stand (Broadcast/Tactical side, z >= +44.5): strictly LOWER-TIER ONLY, NO roof overhang forward of z=+53.5!
	_build_straight_stand(
		stands_root, "SouthStand",
		NORTH_SOUTH_LEN, Vector3(0.0, 0.0, 44.5), PI,
		false, false, false, false,
		concrete_mat, concrete_dark_mat, fascia_home_mat, steel_mat, roof_deck_mat, glazing_mat, vomitory_mat, rail_mat,
		spec_transforms, spec_colors, shell_transforms, shell_colors, flag_transforms, flag_colors, flash_transforms,
		rng, 0
	)

	# Home End Stand (West, x <= -64.5): two-tier + truss roof, strictly behind Behind Goal camera (-60, 6.5)
	_build_straight_stand(
		stands_root, "HomeEndStand",
		EAST_WEST_LEN, Vector3(-64.5, 0.0, 0.0), PI * 0.5,
		true, false, true, false,
		concrete_mat, concrete_dark_mat, fascia_home_mat, steel_mat, roof_deck_mat, glazing_mat, vomitory_mat, rail_mat,
		spec_transforms, spec_colors, shell_transforms, shell_colors, flag_transforms, flag_colors, flash_transforms,
		rng, 1
	)

	# Away End Stand (East, x >= +64.5): two-tier + truss roof, strictly behind Behind Goal camera (+60, 6.5)
	_build_straight_stand(
		stands_root, "AwayEndStand",
		EAST_WEST_LEN, Vector3(64.5, 0.0, 0.0), -PI * 0.5,
		true, false, true, false,
		concrete_mat, concrete_dark_mat, fascia_away_mat, steel_mat, roof_deck_mat, glazing_mat, vomitory_mat, rail_mat,
		spec_transforms, spec_colors, shell_transforms, shell_colors, flag_transforms, flag_colors, flash_transforms,
		rng, 2
	)

	# Curved seated corner quadrants meeting straight stands seamlessly at tangents!
	var corners_root := Node3D.new()
	corners_root.name = "CornerBowls"
	add_child(corners_root)

	var corner_defs := [
		{"name": "CornerNW", "center": Vector3(-57.0, 0.0, -37.0), "a0": PI, "a1": PI * 1.5, "upper": true, "zone": 1, "fascia": fascia_home_mat},
		{"name": "CornerNE", "center": Vector3(57.0, 0.0, -37.0), "a0": PI * 1.5, "a1": PI * 2.0, "upper": true, "zone": 2, "fascia": fascia_away_mat},
		{"name": "CornerSE", "center": Vector3(57.0, 0.0, 37.0), "a0": 0.0, "a1": PI * 0.5, "upper": false, "zone": 2, "fascia": fascia_away_mat},
		{"name": "CornerSW", "center": Vector3(-57.0, 0.0, 37.0), "a0": PI * 0.5, "a1": PI, "upper": false, "zone": 1, "fascia": fascia_home_mat},
	]
	for cd in corner_defs:
		_build_curved_corner(
			corners_root, str(cd["name"]), cd["center"], float(cd["a0"]), float(cd["a1"]),
			bool(cd["upper"]), int(cd["zone"]),
			concrete_mat, concrete_dark_mat, cd["fascia"], steel_mat, roof_deck_mat, glazing_mat, rail_mat,
			spec_transforms, spec_colors, shell_transforms, shell_colors, flag_transforms, flag_colors, flash_transforms,
			rng
		)

	_build_perimeter_boards(steel_mat)
	_build_dugouts_and_tunnel(concrete_dark_mat, steel_mat, glazing_mat, fascia_home_mat, fascia_away_mat)
	_build_corner_flags()
	_build_floodlight_towers(steel_mat, concrete_dark_mat)
	_build_spider_cam(steel_mat)
	_build_jumbotrons(steel_mat)
	_build_stewards(rng)

	# Deterministically shuffle spectators & flashes so Medium/High/Ultra visible_instance_count stays evenly spread
	_rng_global.seed = 46029999
	_shuffle_pairs(spec_transforms, spec_colors, _rng_global)
	_shuffle_vec_transforms(flash_transforms, _rng_global)

	_build_seat_shells_multimesh(shell_transforms, shell_colors)
	_build_crowd_multimesh(spec_transforms, spec_colors)
	_build_ultras_flags_multimesh(flag_transforms, flag_colors)
	_build_camera_flashes_multimesh(flash_transforms)

func _build_straight_stand(
	parent: Node3D,
	stand_name: String,
	length_m: float,
	front_origin: Vector3,
	yaw_rad: float,
	has_upper: bool,
	has_skyboxes: bool,
	has_roof: bool,
	has_tunnel: bool,
	concrete_mat: Material,
	concrete_dark_mat: Material,
	fascia_mat: Material,
	steel_mat: Material,
	roof_deck_mat: Material,
	glazing_mat: Material,
	vomitory_mat: Material,
	rail_mat: Material,
	out_spec_tf: Array[Transform3D],
	out_spec_col: Array[Color],
	out_shell_tf: Array[Transform3D],
	out_shell_col: Array[Color],
	out_flag_tf: Array[Transform3D],
	out_flag_col: Array[Color],
	out_flash_tf: Array[Transform3D],
	rng: RandomNumberGenerator,
	zone_mode: int
) -> void:
	var stand := Node3D.new()
	stand.name = stand_name
	stand.position = front_origin
	stand.rotation.y = yaw_rad
	parent.add_child(stand)

	# Front fascia wall + tubular steel balustrade handrail
	if has_tunnel:
		# Split front fascia cleanly for midfield player tunnel opening (x in [-2.6, +2.6])
		var seg_len := (length_m - 5.2) * 0.5
		_add_box(stand, "FrontWall_L", Vector3(seg_len, LOWER_BASE_Y, FRONT_WALL_T), Vector3(-(2.6 + seg_len * 0.5), LOWER_BASE_Y * 0.5, -FRONT_WALL_T * 0.5), fascia_mat, false)
		_add_box(stand, "FrontWall_R", Vector3(seg_len, LOWER_BASE_Y, FRONT_WALL_T), Vector3((2.6 + seg_len * 0.5), LOWER_BASE_Y * 0.5, -FRONT_WALL_T * 0.5), fascia_mat, false)
		_add_box(stand, "FrontRailTop_L", Vector3(seg_len, 0.08, 0.08), Vector3(-(2.6 + seg_len * 0.5), LOWER_BASE_Y + 0.72, -0.14), rail_mat, false)
		_add_box(stand, "FrontRailTop_R", Vector3(seg_len, 0.08, 0.08), Vector3((2.6 + seg_len * 0.5), LOWER_BASE_Y + 0.72, -0.14), rail_mat, false)
	else:
		_add_box(stand, "FrontWall", Vector3(length_m, LOWER_BASE_Y, FRONT_WALL_T), Vector3(0.0, LOWER_BASE_Y * 0.5, -FRONT_WALL_T * 0.5), fascia_mat, false)
		_add_box(stand, "FrontRailTop", Vector3(length_m, 0.08, 0.08), Vector3(0.0, LOWER_BASE_Y + 0.72, -0.14), rail_mat, false)

	var rail_posts := int(floor(length_m / 6.0))
	for pi in range(rail_posts + 1):
		var px := lerpf(-length_m * 0.5 + 0.8, length_m * 0.5 - 0.8, float(pi) / float(rail_posts))
		if has_tunnel and absf(px) < 2.8:
			continue
		_add_box(stand, "RailPost_%d" % pi, Vector3(0.07, 0.72, 0.07), Vector3(px, LOWER_BASE_Y + 0.36, -0.14), rail_mat, false)

	# Lower Tier stepped concrete bowl (10 rows)
	for r in range(LOWER_ROWS):
		var step_top_y := LOWER_BASE_Y + float(r + 1) * LOWER_RISE
		var z_center := -(FRONT_WALL_T + (float(r) + 0.5) * LOWER_DEPTH)
		_add_box(
			stand, "LowerTier_%02d" % r,
			Vector3(length_m + 0.1, step_top_y, LOWER_DEPTH + 0.04),
			Vector3(0.0, step_top_y * 0.5, z_center),
			concrete_mat if (r % 2 == 0) else concrete_dark_mat,
			false
		)

		var spacing := 0.88
		var usable_len := length_m - 2.6
		var cols := int(floor(usable_len / spacing))
		var start_x := -usable_len * 0.5 + spacing * 0.5
		for c in range(cols):
			var lx := start_x + float(c) * spacing
			# Concrete stair aisles every ~26 seats
			if c > 0 and c < cols - 1 and (c % 26 == 0 or c % 26 == 1):
				continue
			# Recessed vomitory tunnel bays every ~28m (rows 5..8)
			if _is_in_vomitory(lx, r, has_tunnel, length_m):
				continue

			var world_pos := stand.transform * Vector3(lx, step_top_y, z_center + 0.08)
			var is_home_seat := _is_home_seat_zone(zone_mode, world_pos.x)
			var stripe_white := (r == 4 or r == 5) and (c % 26 >= 9 and c % 26 <= 16)
			var shell_col := WHITE_SEAT_STRIPE if stripe_white else (HOME_SEAT_BASE if is_home_seat else AWAY_SEAT_BASE)

			var shell_basis := Basis.from_euler(Vector3(0.0, yaw_rad, 0.0))
			out_shell_tf.append(Transform3D(shell_basis, world_pos + Vector3(0.0, 0.02, 0.0)))
			out_shell_col.append(shell_col)

			var occ_chance := 0.96 if zone_mode == 1 else (0.93 if zone_mode == 2 else 0.94)
			if rng.randf() <= occ_chance:
				var jx := rng.randf_range(-0.08, 0.08)
				var jz := rng.randf_range(-0.05, 0.05)
				var sy := rng.randf_range(0.92, 1.10)
				var sxz := rng.randf_range(0.92, 1.07)
				var dyaw := rng.randf_range(-0.16, 0.16)
				var s_pos := stand.transform * Vector3(lx + jx, step_top_y + 0.02, z_center + 0.16 + jz)
				var spec_basis := Basis.from_euler(Vector3(0.0, yaw_rad + dyaw, 0.0)).scaled(Vector3(sxz, sy, sxz))
				out_spec_tf.append(Transform3D(spec_basis, s_pos))
				out_spec_col.append(_pick_spectator_color(rng, zone_mode, world_pos.x))

				# Scatter night camera flashes sparsely
				if rng.randf() < 0.044:
					var f_pos := s_pos + Vector3(0.0, 1.05 * sy, 0.0)
					out_flash_tf.append(Transform3D(Basis.IDENTITY.scaled(Vector3(1.15, 1.15, 1.15)), f_pos))

				# Ultras flags concentrated in HomeEnd & AwayEnd lower stands
				if (zone_mode == 1 or zone_mode == 2) and r >= 2 and r <= 8 and rng.randf() < 0.050:
					var f_scale := rng.randf_range(0.85, 1.25)
					var fl_basis := Basis.from_euler(Vector3(0.0, yaw_rad + rng.randf_range(-0.35, 0.35), 0.0)).scaled(Vector3(f_scale, f_scale, f_scale))
					out_flag_tf.append(Transform3D(fl_basis, s_pos + Vector3(0.0, 1.05, 0.08)))
					out_flag_col.append(Color("#1565c0") if zone_mode == 1 else Color("#c62828"))

	# Vomitory dark recessed tunnel mouths (flush at upper lower-tier rows 5..8)
	var vom_xs := _get_vomitory_centers(length_m, has_tunnel)
	for vi in range(vom_xs.size()):
		var vx: float = vom_xs[vi]
		var vz := -(FRONT_WALL_T + 7.2 * LOWER_DEPTH)
		var vy := LOWER_BASE_Y + 5.0 * LOWER_RISE
		_add_box(stand, "Vomitory_%d" % vi, Vector3(3.4, 2.55, 3.6), Vector3(vx, vy + 1.25, vz - 0.6), vomitory_mat, false)
		_add_box(stand, "VomitoryLintel_%d" % vi, Vector3(3.9, 0.30, 0.9), Vector3(vx, vy + 2.65, vz + 0.95), concrete_dark_mat, false)

	# Lower rear concourse walkway slab
	_add_box(stand, "LowerWalkway", Vector3(length_m + 0.2, SKYBOX_BASE_Y, 1.9), Vector3(0.0, SKYBOX_BASE_Y * 0.5, -(LOWER_END_D + 0.95)), concrete_dark_mat, false)

	if not has_upper:
		# SouthStand: low rear concourse wall + inward-facing 360-deg LED ribbon parapet (zero roof overhang!)
		_add_box(stand, "SouthBackWall", Vector3(length_m + 0.2, SKYBOX_BASE_Y + 1.45, 0.65), Vector3(0.0, (SKYBOX_BASE_Y + 1.45) * 0.5, -(LOWER_END_D + 1.9)), concrete_dark_mat, false)
		_add_box(stand, "RibbonLED_South", Vector3(length_m, RIBBON_H, 0.24), Vector3(0.0, SKYBOX_BASE_Y + RIBBON_H * 0.5 + 0.10, -(LOWER_END_D + 1.42)), ribbon_led_mat, false)
		_add_box(stand, "SouthRearRail", Vector3(length_m, 0.12, 0.12), Vector3(0.0, SKYBOX_BASE_Y + 1.52, -(LOWER_END_D + 1.6)), rail_mat, false)
		return

	# Upper-tier transition: 360-deg LED ribbon fascia + Skybox ring (NorthStand) or concrete concourse wall
	_add_box(stand, "RibbonLED", Vector3(length_m + 0.2, RIBBON_H + 0.10, 0.28), Vector3(0.0, SKYBOX_BASE_Y + RIBBON_H * 0.5 + 0.18, -(LOWER_END_D - 0.12)), ribbon_led_mat, false)

	var mid_h := SKYBOX_TOP_Y - (SKYBOX_BASE_Y + RIBBON_H)
	var mid_cy := SKYBOX_BASE_Y + RIBBON_H + mid_h * 0.5
	if has_skyboxes:
		# Recessed illuminated glass executive suites along NorthStand transition
		_add_box(stand, "SkyboxBacking", Vector3(length_m, mid_h, 0.8), Vector3(0.0, mid_cy, -(LOWER_END_D + 1.85)), concrete_dark_mat, false)
		_add_box(stand, "SkyboxGlass", Vector3(length_m - 1.2, mid_h - 0.15, 0.25), Vector3(0.0, mid_cy, -(LOWER_END_D + 1.15)), skybox_glass_mat, false)
		# Projecting steel mullions & suite dividers
		var suite_cols := int(floor(length_m / 9.5))
		for si in range(suite_cols + 1):
			var sx := lerpf(-length_m * 0.5 + 0.6, length_m * 0.5 - 0.6, float(si) / float(suite_cols))
			_add_box(stand, "SkyboxPillar_%d" % si, Vector3(0.42, mid_h, 0.95), Vector3(sx, mid_cy, -(LOWER_END_D + 0.85)), steel_mat, false)
		# Crisp cantilevered soffit above suites
		_add_box(stand, "SkyboxSoffit", Vector3(length_m + 0.4, 0.34, 2.2), Vector3(0.0, SKYBOX_TOP_Y - 0.17, -(LOWER_END_D + 0.95)), steel_mat, false)
	else:
		_add_box(stand, "MidConcourseWall", Vector3(length_m + 0.2, mid_h, 0.9), Vector3(0.0, mid_cy, -(LOWER_END_D + 0.50)), concrete_dark_mat, false)

	# Upper Tier (7 rows, slightly cantilevered forward above skyboxes/mid concourse)
	for u in range(UPPER_ROWS):
		var step_top_y := SKYBOX_TOP_Y + float(u + 1) * UPPER_RISE
		var z_center := -(UPPER_START_D + (float(u) + 0.5) * UPPER_DEPTH)
		var slab_h := step_top_y - SKYBOX_TOP_Y + 0.55
		_add_box(
			stand, "UpperTier_%02d" % u,
			Vector3(length_m + 0.1, slab_h, UPPER_DEPTH + 0.05),
			Vector3(0.0, SKYBOX_TOP_Y - 0.55 + slab_h * 0.5, z_center),
			concrete_mat if (u % 2 == 0) else concrete_dark_mat,
			false
		)

		var u_spacing := 0.92
		var u_len := length_m - 2.6
		var u_cols := int(floor(u_len / u_spacing))
		var u_start_x := -u_len * 0.5 + u_spacing * 0.5
		for c in range(u_cols):
			var lx := u_start_x + float(c) * u_spacing
			if c > 0 and c < u_cols - 1 and (c % 24 == 0 or c % 24 == 1):
				continue
			var world_pos := stand.transform * Vector3(lx, step_top_y, z_center + 0.06)
			var is_home_seat := _is_home_seat_zone(zone_mode, world_pos.x)
			var shell_col := WHITE_SEAT_STRIPE if (u == 3) else (HOME_SEAT_BASE if is_home_seat else AWAY_SEAT_BASE)
			out_shell_tf.append(Transform3D(Basis.from_euler(Vector3(0.0, yaw_rad, 0.0)), world_pos + Vector3(0.0, 0.02, 0.0)))
			out_shell_col.append(shell_col)

			var occ_chance := 0.90 if zone_mode == 1 else 0.87
			if rng.randf() <= occ_chance:
				var jx := rng.randf_range(-0.10, 0.10)
				var sy := rng.randf_range(0.92, 1.09)
				var sxz := rng.randf_range(0.92, 1.06)
				var dyaw := rng.randf_range(-0.16, 0.16)
				var s_pos := stand.transform * Vector3(lx + jx, step_top_y + 0.02, z_center + 0.14)
				var spec_basis := Basis.from_euler(Vector3(0.0, yaw_rad + dyaw, 0.0)).scaled(Vector3(sxz, sy, sxz))
				out_spec_tf.append(Transform3D(spec_basis, s_pos))
				out_spec_col.append(_pick_spectator_color(rng, zone_mode, world_pos.x))

				if rng.randf() < 0.042:
					out_flash_tf.append(Transform3D(Basis.IDENTITY.scaled(Vector3(1.2, 1.2, 1.2)), s_pos + Vector3(0.0, 1.05 * sy, 0.0)))

				if (zone_mode == 1 or zone_mode == 2) and u >= 1 and u <= 5 and rng.randf() < 0.046:
					var f_scale := rng.randf_range(0.9, 1.35)
					var fl_basis := Basis.from_euler(Vector3(0.0, yaw_rad + rng.randf_range(-0.35, 0.35), 0.0)).scaled(Vector3(f_scale, f_scale, f_scale))
					out_flag_tf.append(Transform3D(fl_basis, s_pos + Vector3(0.0, 1.05, 0.08)))
					out_flag_col.append(Color("#1e88e5") if zone_mode == 1 else Color("#e53935"))

	# Upper tier back wall & under-bowl structural apron
	_add_box(stand, "BackWall", Vector3(length_m + 0.4, ROOF_BACK_Y, 0.85), Vector3(0.0, ROOF_BACK_Y * 0.5, -BACK_WALL_D), concrete_dark_mat, false)
	_add_box(stand, "UpperSoffit", Vector3(length_m + 0.2, 0.65, BACK_WALL_D - LOWER_END_D), Vector3(0.0, SKYBOX_TOP_Y - 0.32, -(LOWER_END_D + BACK_WALL_D) * 0.5), concrete_dark_mat, false)

	# Upper front rail
	_add_box(stand, "UpperFrontRail", Vector3(length_m, 0.09, 0.09), Vector3(0.0, SKYBOX_TOP_Y + 0.85, -UPPER_START_D - 0.08), rail_mat, false)

	# Exposed side gable wall only on the south edge of HomeEnd / AwayEnd upper tiers (where roofed stand meets open corner)
	if zone_mode == 1:
		_add_box(stand, "SouthGableWall", Vector3(0.65, ROOF_BACK_Y - SKYBOX_BASE_Y, BACK_WALL_D - LOWER_END_D), Vector3(-length_m * 0.5, (ROOF_BACK_Y + SKYBOX_BASE_Y) * 0.5, -(LOWER_END_D + BACK_WALL_D) * 0.5), concrete_dark_mat, false)
	elif zone_mode == 2:
		_add_box(stand, "SouthGableWall", Vector3(0.65, ROOF_BACK_Y - SKYBOX_BASE_Y, BACK_WALL_D - LOWER_END_D), Vector3(length_m * 0.5, (ROOF_BACK_Y + SKYBOX_BASE_Y) * 0.5, -(LOWER_END_D + BACK_WALL_D) * 0.5), concrete_dark_mat, false)

	if has_roof:
		_build_roof_with_trusses(stand, length_m, steel_mat, roof_deck_mat, glazing_mat, fascia_mat)

func _build_roof_with_trusses(
	stand: Node3D,
	length_m: float,
	steel_mat: Material,
	roof_deck_mat: Material,
	glazing_mat: Material,
	fascia_mat: Material
) -> void:
	var roof_total_d := BACK_WALL_D - ROOF_FRONT_D
	var roof_slope := atan2(ROOF_FRONT_Y - ROOF_BACK_Y, roof_total_d)
	var mid_y := (ROOF_FRONT_Y + ROOF_BACK_Y) * 0.5

	# Rear solid deck (70% of depth) + front translucent polycarbonate skylight lip (30%)
	var solid_d := roof_total_d * 0.70
	var glass_d := roof_total_d * 0.30
	var solid_cz := -(ROOF_FRONT_D + glass_d + solid_d * 0.5)
	var solid_cy := ROOF_BACK_Y + (solid_d * 0.5 / roof_total_d) * (ROOF_FRONT_Y - ROOF_BACK_Y) + 0.25
	var deck := _add_box(stand, "RoofDeck", Vector3(length_m + 1.0, 0.36, solid_d), Vector3(0.0, solid_cy, solid_cz), roof_deck_mat, false)
	deck.rotation.x = roof_slope

	var glass_cz := -(ROOF_FRONT_D + glass_d * 0.5)
	var glass_cy := ROOF_FRONT_Y - (glass_d * 0.5 / roof_total_d) * (ROOF_FRONT_Y - ROOF_BACK_Y) + 0.16
	var glass := _add_box(stand, "RoofSkylight", Vector3(length_m + 0.8, 0.14, glass_d), Vector3(0.0, glass_cy, glass_cz), glazing_mat, false)
	glass.rotation.x = roof_slope

	# Front roof fascia & longitudinal purlins
	truss_shadow_casters.append(_add_box(stand, "RoofFrontTrim", Vector3(length_m + 1.0, 0.78, 0.36), Vector3(0.0, ROOF_FRONT_Y - 0.15, -ROOF_FRONT_D), fascia_mat, false))
	truss_shadow_casters.append(_add_box(stand, "RoofMidPurlin", Vector3(length_m + 0.6, 0.45, 0.35), Vector3(0.0, ROOF_BACK_Y + 0.60, -(ROOF_FRONT_D + glass_d)), steel_mat, false))

	# Space-frame cantilevered steel truss ribs + rear columns
	var truss_count := maxi(5, int(round(length_m / 15.0)))
	for ti in range(truss_count + 1):
		var tx := lerpf(-length_m * 0.48, length_m * 0.48, float(ti) / float(truss_count))
		# Top & bottom chords
		var top_chord := _add_box(stand, "TrussTop_%d" % ti, Vector3(0.32, 0.32, roof_total_d + 0.2), Vector3(tx, mid_y + 0.05, -(ROOF_FRONT_D + roof_total_d * 0.5)), steel_mat, false)
		top_chord.rotation.x = roof_slope
		truss_shadow_casters.append(top_chord)
		var bot_chord := _add_box(stand, "TrussBot_%d" % ti, Vector3(0.28, 0.28, roof_total_d - 0.8), Vector3(tx, mid_y - 1.35, -(ROOF_FRONT_D + roof_total_d * 0.5 + 0.3)), steel_mat, false)
		bot_chord.rotation.x = roof_slope * 0.65
		truss_shadow_casters.append(bot_chord)

		# Vertical struts & diagonal X-webbing between chords (4 bays)
		var bays := 4
		for b in range(bays):
			var t0 := float(b) / float(bays)
			var t1 := float(b + 1) / float(bays)
			var z0 := -(ROOF_FRONT_D + 0.6 + t0 * (roof_total_d - 1.2))
			var z1 := -(ROOF_FRONT_D + 0.6 + t1 * (roof_total_d - 1.2))
			var yt0 := lerpf(ROOF_FRONT_Y, ROOF_BACK_Y, t0)
			var yb0 := lerpf(ROOF_FRONT_Y - 0.95, ROOF_BACK_Y - 1.65, t0)
			var yt1 := lerpf(ROOF_FRONT_Y, ROOF_BACK_Y, t1)
			truss_shadow_casters.append(_add_box(stand, "TrussPost_%d_%d" % [ti, b], Vector3(0.18, maxf(0.5, yt0 - yb0), 0.18), Vector3(tx, (yt0 + yb0) * 0.5, z0), steel_mat, false))
			var diag_mi := _add_strut(stand, "TrussDiag_%d_%d" % [ti, b], Vector3(tx, yb0, z0), Vector3(tx, yt1, z1), 0.14, steel_mat)
			if diag_mi:
				truss_shadow_casters.append(diag_mi)

		# Rear steel support column down to ground
		_add_box(stand, "RearCol_%d" % ti, Vector3(0.55, ROOF_BACK_Y, 0.55), Vector3(tx, ROOF_BACK_Y * 0.5, -BACK_WALL_D + 0.55), steel_mat, false)

func _build_curved_corner(
	parent: Node3D,
	corner_name: String,
	center: Vector3,
	a_start: float,
	a_end: float,
	has_upper: bool,
	zone_mode: int,
	concrete_mat: Material,
	concrete_dark_mat: Material,
	fascia_mat: Material,
	steel_mat: Material,
	roof_deck_mat: Material,
	glazing_mat: Material,
	rail_mat: Material,
	out_spec_tf: Array[Transform3D],
	out_spec_col: Array[Color],
	out_shell_tf: Array[Transform3D],
	out_shell_col: Array[Color],
	out_flag_tf: Array[Transform3D],
	out_flag_col: Array[Color],
	out_flash_tf: Array[Transform3D],
	rng: RandomNumberGenerator
) -> void:
	var c_root := Node3D.new()
	c_root.name = corner_name
	parent.add_child(c_root)

	var d_angle := (a_end - a_start) / float(CORNER_SEGMENTS)
	var half_da := d_angle * 0.5
	var sin_h := sin(half_da)

	for s in range(CORNER_SEGMENTS):
		var a_mid := a_start + (float(s) + 0.5) * d_angle
		var out_dir := Vector3(cos(a_mid), 0.0, sin(a_mid))
		var yaw := atan2(-out_dir.x, -out_dir.z)

		var seg := Node3D.new()
		seg.name = "Seg_%d" % s
		seg.position = center + out_dir * CORNER_R_INNER
		seg.rotation.y = yaw
		c_root.add_child(seg)

		# Front fascia + balustrade
		var f_w := 2.0 * CORNER_R_INNER * sin_h + 0.35
		_add_box(seg, "Fascia", Vector3(f_w, LOWER_BASE_Y, FRONT_WALL_T), Vector3(0.0, LOWER_BASE_Y * 0.5, -FRONT_WALL_T * 0.5), fascia_mat, false)
		_add_box(seg, "Rail", Vector3(f_w, 0.08, 0.08), Vector3(0.0, LOWER_BASE_Y + 0.72, -0.14), rail_mat, false)

		# Lower curved seating rows (10 rows)
		for r in range(LOWER_ROWS):
			var d_center := FRONT_WALL_T + (float(r) + 0.5) * LOWER_DEPTH
			var r_mid := CORNER_R_INNER + d_center
			var w := 2.0 * (CORNER_R_INNER + FRONT_WALL_T + float(r + 1) * LOWER_DEPTH) * sin_h + 0.42
			var step_top_y := LOWER_BASE_Y + float(r + 1) * LOWER_RISE
			_add_box(
				seg, "L_%02d" % r,
				Vector3(w, step_top_y, LOWER_DEPTH + 0.14),
				Vector3(0.0, step_top_y * 0.5, -d_center),
				concrete_mat if (r % 2 == 0) else concrete_dark_mat,
				false
			)

			var inner_w := maxf(1.2, 2.0 * r_mid * sin_h - 0.35)
			var cols := maxi(1, int(floor(inner_w / 0.94)))
			for ci in range(cols):
				var lx := lerpf(-inner_w * 0.45, inner_w * 0.45, (float(ci) + 0.5) / float(cols))
				var world_pos := seg.transform * Vector3(lx, step_top_y, -d_center + 0.08)
				var shell_col := WHITE_SEAT_STRIPE if (r == 4 or r == 5) else (HOME_SEAT_BASE if zone_mode == 1 else AWAY_SEAT_BASE)
				out_shell_tf.append(Transform3D(Basis.from_euler(Vector3(0.0, yaw, 0.0)), world_pos + Vector3(0.0, 0.02, 0.0)))
				out_shell_col.append(shell_col)

				if rng.randf() <= 0.90:
					var sy := rng.randf_range(0.92, 1.09)
					var sxz := rng.randf_range(0.92, 1.06)
					var s_pos := seg.transform * Vector3(lx + rng.randf_range(-0.08, 0.08), step_top_y + 0.02, -d_center + 0.16)
					out_spec_tf.append(Transform3D(Basis.from_euler(Vector3(0.0, yaw + rng.randf_range(-0.15, 0.15), 0.0)).scaled(Vector3(sxz, sy, sxz)), s_pos))
					out_spec_col.append(_pick_spectator_color(rng, zone_mode, world_pos.x))
					if rng.randf() < 0.032:
						out_flash_tf.append(Transform3D(Basis.IDENTITY.scaled(Vector3(1.15, 1.15, 1.15)), s_pos + Vector3(0.0, 1.05 * sy, 0.0)))

		# Walkway behind lower tier
		var walk_w := 2.0 * (CORNER_R_INNER + LOWER_END_D + 1.9) * sin_h + 0.55
		_add_box(seg, "LowerWalk", Vector3(walk_w, SKYBOX_BASE_Y, 2.0), Vector3(0.0, SKYBOX_BASE_Y * 0.5, -(LOWER_END_D + 0.95)), concrete_dark_mat, false)

		if not has_upper:
			var back_w := 2.0 * (CORNER_R_INNER + LOWER_END_D + 1.9) * sin_h + 0.65
			_add_box(seg, "LowBackWall", Vector3(back_w, SKYBOX_BASE_Y + 1.45, 0.7), Vector3(0.0, (SKYBOX_BASE_Y + 1.45) * 0.5, -(LOWER_END_D + 1.9)), concrete_dark_mat, false)
			_add_box(seg, "RibbonLED_Low", Vector3(back_w - 0.1, RIBBON_H, 0.25), Vector3(0.0, SKYBOX_BASE_Y + RIBBON_H * 0.5 + 0.10, -(LOWER_END_D + 1.42)), ribbon_led_mat, false)
			continue

		# NW & NE corners: 360-deg LED ribbon + concrete concourse + Upper Tier + curved truss roof!
		var rib_w := 2.0 * (CORNER_R_INNER + LOWER_END_D - 0.12) * sin_h + 0.55
		_add_box(seg, "RibbonLED", Vector3(rib_w, RIBBON_H + 0.10, 0.28), Vector3(0.0, SKYBOX_BASE_Y + RIBBON_H * 0.5 + 0.18, -(LOWER_END_D - 0.12)), ribbon_led_mat, false)
		var mid_h := SKYBOX_TOP_Y - (SKYBOX_BASE_Y + RIBBON_H)
		_add_box(seg, "MidBand", Vector3(rib_w + 0.4, mid_h, 0.9), Vector3(0.0, SKYBOX_BASE_Y + RIBBON_H + mid_h * 0.5, -(LOWER_END_D + 0.5)), concrete_dark_mat, false)

		for u in range(UPPER_ROWS):
			var d_center := UPPER_START_D + (float(u) + 0.5) * UPPER_DEPTH
			var r_mid := CORNER_R_INNER + d_center
			var w := 2.0 * (CORNER_R_INNER + UPPER_START_D + float(u + 1) * UPPER_DEPTH) * sin_h + 0.55
			var step_top_y := SKYBOX_TOP_Y + float(u + 1) * UPPER_RISE
			var slab_h := step_top_y - SKYBOX_TOP_Y + 0.55
			_add_box(
				seg, "U_%02d" % u,
				Vector3(w, slab_h, UPPER_DEPTH + 0.16),
				Vector3(0.0, SKYBOX_TOP_Y - 0.55 + slab_h * 0.5, -d_center),
				concrete_mat if (u % 2 == 0) else concrete_dark_mat,
				false
			)
			var u_inner_w := maxf(1.8, 2.0 * r_mid * sin_h - 0.45)
			var u_cols := maxi(1, int(floor(u_inner_w / 0.98)))
			for ci in range(u_cols):
				var lx := lerpf(-u_inner_w * 0.45, u_inner_w * 0.45, (float(ci) + 0.5) / float(u_cols))
				var world_pos := seg.transform * Vector3(lx, step_top_y, -d_center + 0.06)
				out_shell_tf.append(Transform3D(Basis.from_euler(Vector3(0.0, yaw, 0.0)), world_pos + Vector3(0.0, 0.02, 0.0)))
				out_shell_col.append(WHITE_SEAT_STRIPE if u == 3 else (HOME_SEAT_BASE if zone_mode == 1 else AWAY_SEAT_BASE))

				if rng.randf() <= 0.85:
					var sy := rng.randf_range(0.92, 1.08)
					var sxz := rng.randf_range(0.92, 1.05)
					var s_pos := seg.transform * Vector3(lx + rng.randf_range(-0.08, 0.08), step_top_y + 0.02, -d_center + 0.14)
					out_spec_tf.append(Transform3D(Basis.from_euler(Vector3(0.0, yaw + rng.randf_range(-0.15, 0.15), 0.0)).scaled(Vector3(sxz, sy, sxz)), s_pos))
					out_spec_col.append(_pick_spectator_color(rng, zone_mode, world_pos.x))
					if rng.randf() < 0.028:
						out_flash_tf.append(Transform3D(Basis.IDENTITY.scaled(Vector3(1.15, 1.15, 1.15)), s_pos + Vector3(0.0, 1.05 * sy, 0.0)))

		var outer_w := 2.0 * (CORNER_R_INNER + BACK_WALL_D) * sin_h + 0.85
		_add_box(seg, "BackWall", Vector3(outer_w, ROOF_BACK_Y, 0.9), Vector3(0.0, ROOF_BACK_Y * 0.5, -BACK_WALL_D), concrete_dark_mat, false)

		# Curved corner roof deck + translucent lip + radial steel rib
		var roof_total_d := BACK_WALL_D - ROOF_FRONT_D
		var roof_slope := atan2(ROOF_FRONT_Y - ROOF_BACK_Y, roof_total_d)
		var solid_d := roof_total_d * 0.70
		var glass_d := roof_total_d * 0.30
		var deck_w := 2.0 * (CORNER_R_INNER + BACK_WALL_D) * sin_h + 0.95
		var glass_w := 2.0 * (CORNER_R_INNER + ROOF_FRONT_D + glass_d) * sin_h + 0.95
		var deck := _add_box(seg, "RoofDeck", Vector3(deck_w, 0.36, solid_d), Vector3(0.0, ROOF_BACK_Y + 0.56, -(ROOF_FRONT_D + glass_d + solid_d * 0.5)), roof_deck_mat, false)
		deck.rotation.x = roof_slope
		var glass := _add_box(seg, "RoofGlass", Vector3(glass_w, 0.14, glass_d), Vector3(0.0, ROOF_FRONT_Y - 0.02, -(ROOF_FRONT_D + glass_d * 0.5)), glazing_mat, false)
		glass.rotation.x = roof_slope
		var front_w := 2.0 * (CORNER_R_INNER + ROOF_FRONT_D) * sin_h + 0.6
		_add_box(seg, "RoofTrim", Vector3(front_w, 0.78, 0.36), Vector3(0.0, ROOF_FRONT_Y - 0.15, -ROOF_FRONT_D), fascia_mat, false)

		var rib := _add_box(seg, "CornerRib", Vector3(0.30, 0.85, roof_total_d + 0.3), Vector3(0.0, (ROOF_BACK_Y + ROOF_FRONT_Y) * 0.5 - 0.45, -(ROOF_FRONT_D + roof_total_d * 0.5)), steel_mat, false)
		rib.rotation.x = roof_slope

func _build_perimeter_boards(frame_mat: Material) -> void:
	var boards_root := Node3D.new()
	boards_root.name = "PerimeterBoards"
	add_child(boards_root)

	# North LED board split cleanly around midfield tunnel opening (x in [-2.6, +2.6])
	var north_seg := 53.9
	_add_box(boards_root, "NorthBoard_W", Vector3(north_seg, 0.92, 0.25), Vector3(-2.6 - north_seg * 0.5, 0.46, -38.0), ad_board_mat, false)
	_add_box(boards_root, "NorthBoard_E", Vector3(north_seg, 0.92, 0.25), Vector3(2.6 + north_seg * 0.5, 0.46, -38.0), ad_board_mat, false)
	_add_box(boards_root, "NorthBack_W", Vector3(north_seg, 0.92, 0.16), Vector3(-2.6 - north_seg * 0.5, 0.46, -38.18), frame_mat, false)
	_add_box(boards_root, "NorthBack_E", Vector3(north_seg, 0.92, 0.16), Vector3(2.6 + north_seg * 0.5, 0.46, -38.18), frame_mat, false)

	_add_box(boards_root, "SouthBoard", Vector3(113.0, 0.92, 0.25), Vector3(0.0, 0.46, 38.0), ad_board_mat, false)
	_add_box(boards_root, "SouthBack", Vector3(113.0, 0.92, 0.16), Vector3(0.0, 0.46, 38.18), frame_mat, false)

	_add_box(boards_root, "WestBoard", Vector3(0.25, 0.92, 76.0), Vector3(-56.5, 0.46, 0.0), ad_board_mat, false)
	_add_box(boards_root, "WestBack", Vector3(0.16, 0.92, 76.0), Vector3(-56.68, 0.46, 0.0), frame_mat, false)

	_add_box(boards_root, "EastBoard", Vector3(0.25, 0.92, 76.0), Vector3(56.5, 0.46, 0.0), ad_board_mat, false)
	_add_box(boards_root, "EastBack", Vector3(0.16, 0.92, 76.0), Vector3(56.68, 0.46, 0.0), frame_mat, false)

func _build_dugouts_and_tunnel(
	concrete_dark_mat: Material,
	steel_mat: Material,
	glazing_mat: Material,
	home_mat: Material,
	away_mat: Material
) -> void:
	var props := Node3D.new()
	props.name = "PitchSideProps"
	add_child(props)

	# Midfield player tunnel canopy at (0, 0, -42.5) extending back into NorthStand front wall (-44.5)
	var tunnel := Node3D.new()
	tunnel.name = "PlayerTunnel"
	tunnel.position = Vector3(0.0, 0.0, -41.8)
	props.add_child(tunnel)

	var void_mat := _make_mat(Color(0.025, 0.03, 0.045), 0.96, 0.0)
	var carpet_mat := _make_mat(Color(0.08, 0.25, 0.48), 0.92, 0.0)
	_add_box(tunnel, "TunnelVoid", Vector3(4.8, 3.0, 3.2), Vector3(0.0, 1.5, -2.5), void_mat, false)
	_add_box(tunnel, "TunnelWall_W", Vector3(0.35, 2.75, 4.4), Vector3(-2.55, 1.375, -0.5), home_mat, false)
	_add_box(tunnel, "TunnelWall_E", Vector3(0.35, 2.75, 4.4), Vector3(2.55, 1.375, -0.5), away_mat, false)
	_add_box(tunnel, "TunnelRoof", Vector3(5.6, 0.28, 4.8), Vector3(0.0, 2.78, -0.5), glazing_mat, false)
	_add_box(tunnel, "TunnelTrim", Vector3(5.75, 0.24, 0.28), Vector3(0.0, 2.78, 1.9), steel_mat, false)
	_add_box(tunnel, "TunnelCarpet", Vector3(4.4, 0.03, 6.2), Vector3(0.0, 0.015, 0.8), carpet_mat, false)

	# Team dugouts aligned directly behind painted technical areas (x = +-12.0, z = -40.8)
	var dugout_defs := [
		{"name": "HomeDugout", "x": -12.0, "accent": home_mat, "kit": Color("#1565c0"), "coach": Color("#1c2430")},
		{"name": "AwayDugout", "x": 12.0, "accent": away_mat, "kit": Color("#c62828"), "coach": Color("#3b2f2f")},
	]
	var skin_mat := _make_mat(Color(0.84, 0.67, 0.54), 0.72, 0.0)
	var pants_mat := _make_mat(Color(0.14, 0.16, 0.20), 0.88, 0.0)

	for dd in dugout_defs:
		var dg := Node3D.new()
		dg.name = str(dd["name"])
		dg.position = Vector3(float(dd["x"]), 0.0, -40.8)
		props.add_child(dg)

		var accent_mat: Material = dd["accent"]
		var kit_mat := _make_mat(dd["kit"], 0.82, 0.0)
		var coach_mat := _make_mat(dd["coach"], 0.78, 0.0)

		# Shelter base plinth, back wall, curved-style pitched canopy, side glazing
		_add_box(dg, "Plinth", Vector3(9.4, 0.16, 2.7), Vector3(0.0, 0.08, 0.0), concrete_dark_mat, false)
		_add_box(dg, "BackGlass", Vector3(9.2, 2.15, 0.14), Vector3(0.0, 1.24, -1.2), glazing_mat, false)
		_add_box(dg, "SideL", Vector3(0.14, 2.15, 2.4), Vector3(-4.55, 1.24, 0.0), glazing_mat, false)
		_add_box(dg, "SideR", Vector3(0.14, 2.15, 2.4), Vector3(4.55, 1.24, 0.0), glazing_mat, false)
		var roof := _add_box(dg, "Roof", Vector3(9.4, 0.14, 2.65), Vector3(0.0, 2.34, 0.05), glazing_mat, false)
		roof.rotation.x = 0.08
		_add_box(dg, "FrontFrame", Vector3(9.4, 0.12, 0.12), Vector3(0.0, 2.24, 1.3), steel_mat, false)
		_add_box(dg, "AccentBar", Vector3(9.2, 0.34, 0.16), Vector3(0.0, 0.33, -1.16), accent_mat, false)
		for px in [-4.55, -1.5, 1.5, 4.55]:
			_add_box(dg, "Rib_%.1f" % px, Vector3(0.10, 2.20, 0.10), Vector3(px, 1.20, -1.20), steel_mat, false)

		# Bench seats + seated substitute silhouettes
		for si in range(7):
			var sx := lerpf(-3.7, 3.7, float(si) / 6.0)
			_add_box(dg, "Seat_%d" % si, Vector3(0.62, 0.48, 0.56), Vector3(sx, 0.40, -0.58), accent_mat, false)
			_add_box(dg, "SeatBack_%d" % si, Vector3(0.62, 0.68, 0.14), Vector3(sx, 0.88, -0.82), accent_mat, false)
			if si != 3: # leave 1 empty bucket seat for realism
				_add_box(dg, "SubTorso_%d" % si, Vector3(0.42, 0.58, 0.26), Vector3(sx, 0.92, -0.54), kit_mat, false)
				_add_box(dg, "SubHead_%d" % si, Vector3(0.22, 0.24, 0.22), Vector3(sx, 1.35, -0.52), skin_mat, false)
				_add_box(dg, "SubLegs_%d" % si, Vector3(0.36, 0.30, 0.34), Vector3(sx, 0.58, -0.28), pants_mat, false)

		# Standing coach inside technical area (behind NorthBoard sightline, clearly visible from Broadcast)
		var coach := Node3D.new()
		coach.name = "Coach"
		coach.position = Vector3(1.1 if float(dd["x"]) < 0.0 else -1.1, 0.0, 4.1) # z = -36.7 inside technical box!
		dg.add_child(coach)
		_add_box(coach, "Legs", Vector3(0.32, 0.88, 0.22), Vector3(0.0, 0.44, 0.0), pants_mat, true)
		_add_box(coach, "Coat", Vector3(0.44, 0.72, 0.26), Vector3(0.0, 1.22, 0.0), coach_mat, true)
		_add_box(coach, "Head", Vector3(0.23, 0.25, 0.23), Vector3(0.0, 1.72, 0.0), skin_mat, true)

func _build_corner_flags() -> void:
	var flags_root := Node3D.new()
	flags_root.name = "CornerFlags"
	add_child(flags_root)

	var pole_mat := _make_mat(Color(0.96, 0.96, 0.92), 0.38, 0.0)
	corner_flag_mat = ShaderMaterial.new()
	corner_flag_mat.shader = CROWD_FLAG_SHADER
	corner_flag_mat.set_shader_parameter("is_corner_flag", true)
	corner_flag_mat.set_shader_parameter("wind_strength", current_wind)
	corner_flag_mat.set_shader_parameter("flag_color", Color(1.0, 0.78, 0.12))

	var pole_mesh := CylinderMesh.new()
	pole_mesh.top_radius = 0.025
	pole_mesh.bottom_radius = 0.025
	pole_mesh.height = 1.52
	pole_mesh.radial_segments = 8
	pole_mesh.material = pole_mat

	# Subdivided quad anchored along left edge (UV.x = 0 -> x = 0)
	var flag_mesh := _build_flag_quad(0.46, 0.30, 8, 4)

	corner_flag_holders.clear()
	corner_flag_tilt_xz.clear()
	corner_flag_vel_xz.clear()
	var corners := [
		Vector3(-52.5, 0.0, -34.0),
		Vector3(-52.5, 0.0, 34.0),
		Vector3(52.5, 0.0, -34.0),
		Vector3(52.5, 0.0, 34.0),
	]
	for idx in range(corners.size()):
		var holder := Node3D.new()
		holder.name = "CornerFlag_%d" % idx
		holder.position = corners[idx]
		flags_root.add_child(holder)

		var pole := MeshInstance3D.new()
		pole.mesh = pole_mesh
		pole.position = Vector3(0.0, 0.76, 0.0)
		pole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(pole)

		var pennant := MeshInstance3D.new()
		pennant.mesh = flag_mesh
		pennant.material_override = corner_flag_mat
		pennant.position = Vector3(0.02, 1.36, 0.0)
		pennant.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(pennant)

		corner_flag_holders.append(holder)
		corner_flag_tilt_xz.append(Vector2.ZERO)
		corner_flag_vel_xz.append(Vector2.ZERO)

func _build_spider_cam(steel_mat: Material) -> void:
	spider_cam_root = Node3D.new()
	spider_cam_root.name = "SpiderCamRig"
	add_child(spider_cam_root)

	# Anchor cables directly to the 4 real steel floodlight lattice tower masts at y = 32.0m
	# (guarantees zero floating anchors, clears NW/NE roofs at y=22.85 by >5.4m, and stays above Broadcast lens)
	var off := TOWER_RADIUS_FROM_CORNER * 0.70710678
	spider_cam_anchors = [
		Vector3(-(57.0 + off), 32.0, -(37.0 + off)),
		Vector3((57.0 + off), 32.0, -(37.0 + off)),
		Vector3(-(57.0 + off), 32.0, (37.0 + off)),
		Vector3((57.0 + off), 32.0, (37.0 + off)),
	]

	spider_cam_cables_mesh = ImmediateMesh.new()
	var cable_mat := StandardMaterial3D.new()
	cable_mat.albedo_color = Color(0.32, 0.36, 0.42)
	cable_mat.metallic = 0.85
	cable_mat.roughness = 0.28
	spider_cam_cables_inst = MeshInstance3D.new()
	spider_cam_cables_inst.name = "SpiderCamCables"
	spider_cam_cables_inst.mesh = spider_cam_cables_mesh
	spider_cam_cables_inst.material_override = cable_mat
	spider_cam_cables_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spider_cam_root.add_child(spider_cam_cables_inst)

	# Compact suspended gimbal pod (~0.68m wide)
	spider_cam_pod = Node3D.new()
	spider_cam_pod.name = "SpiderCamPod"
	spider_cam_pod.position = spider_cam_pos
	spider_cam_root.add_child(spider_cam_pod)

	var body_mat := _make_mat(Color(0.14, 0.16, 0.20), 0.36, 0.55)
	var yoke := CylinderMesh.new()
	yoke.top_radius = 0.30
	yoke.bottom_radius = 0.22
	yoke.height = 0.16
	yoke.radial_segments = 12
	yoke.material = steel_mat
	var yoke_mi := MeshInstance3D.new()
	yoke_mi.mesh = yoke
	yoke_mi.position = Vector3(0.0, 0.14, 0.0)
	yoke_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spider_cam_pod.add_child(yoke_mi)

	# Cross stabilizer arms meeting the 4 catenary cables cleanly
	for ang_deg in [45.0, 135.0]:
		var arm := _add_box(spider_cam_pod, "CableArm_%d" % int(ang_deg), Vector3(0.76, 0.05, 0.07), Vector3(0.0, 0.18, 0.0), steel_mat, false)
		arm.rotation.y = deg_to_rad(ang_deg)

	spider_cam_gimbal = Node3D.new()
	spider_cam_gimbal.name = "GimbalHead"
	spider_cam_gimbal.position = Vector3(0.0, -0.14, 0.0)
	spider_cam_pod.add_child(spider_cam_gimbal)

	var dome_mesh := SphereMesh.new()
	dome_mesh.radius = 0.21
	dome_mesh.height = 0.38
	dome_mesh.radial_segments = 14
	dome_mesh.rings = 8
	dome_mesh.material = body_mat
	var dome_mi := MeshInstance3D.new()
	dome_mi.mesh = dome_mesh
	dome_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spider_cam_gimbal.add_child(dome_mi)

	var lens_mat := _make_mat(Color(0.05, 0.10, 0.18), 0.08, 0.90)
	var lens_mesh := CylinderMesh.new()
	lens_mesh.top_radius = 0.085
	lens_mesh.bottom_radius = 0.095
	lens_mesh.height = 0.18
	lens_mesh.radial_segments = 12
	lens_mesh.material = lens_mat
	var lens_mi := MeshInstance3D.new()
	lens_mi.mesh = lens_mesh
	lens_mi.rotation.x = PI * 0.5
	lens_mi.position = Vector3(0.0, -0.02, -0.18)
	lens_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spider_cam_gimbal.add_child(lens_mi)

	# Blinking red broadcast tally LED
	spider_cam_led_mat = StandardMaterial3D.new()
	spider_cam_led_mat.albedo_color = Color(1.0, 0.18, 0.14)
	spider_cam_led_mat.emission_enabled = true
	spider_cam_led_mat.emission = Color(1.0, 0.12, 0.10)
	spider_cam_led_mat.emission_energy_multiplier = 3.2
	spider_cam_led_mat.roughness = 0.25
	var led_mesh := SphereMesh.new()
	led_mesh.radius = 0.042
	led_mesh.height = 0.084
	led_mesh.radial_segments = 8
	led_mesh.rings = 4
	led_mesh.material = spider_cam_led_mat
	var led_mi := MeshInstance3D.new()
	led_mi.name = "TallyLED"
	led_mi.mesh = led_mesh
	led_mi.position = Vector3(0.0, 0.14, 0.24)
	led_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spider_cam_pod.add_child(led_mi)

	spider_cam_root.visible = (current_fx_level >= 1)
	_rebuild_spider_cam_cables(spider_cam_pos)

func _rebuild_spider_cam_cables(pod_pos: Vector3) -> void:
	if not spider_cam_cables_mesh:
		return
	spider_cam_cables_mesh.clear_surfaces()
	var hub := pod_pos + Vector3(0.0, 0.18, 0.0)
	var segs := 8
	var r := 0.015 # Whisper-slim catenary steel cable (crisp with MSAA, unobstructed sightlines)
	spider_cam_cables_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for anchor in spider_cam_anchors:
		var chord := anchor - hub
		var dist := chord.length()
		var sag_depth := clampf(dist * 0.014, 0.65, 1.35)
		var c_dir := chord.normalized()
		var ref_up := Vector3.UP if absf(c_dir.dot(Vector3.UP)) < 0.96 else Vector3.RIGHT
		var side_u := ref_up.cross(c_dir).normalized() * r
		var side_v := c_dir.cross(side_u.normalized()).normalized() * r
		var prev_p := hub
		for s in range(1, segs + 1):
			var t := float(s) / float(segs)
			var p := hub.lerp(anchor, t)
			p.y -= sag_depth * (4.0 * t * (1.0 - t))
			# 4-sided diamond prism tube for consistent thickness from every view angle
			var n0 := prev_p + side_u
			var n1 := prev_p + side_v
			var n2 := prev_p - side_u
			var n3 := prev_p - side_v
			var m0 := p + side_u
			var m1 := p + side_v
			var m2 := p - side_u
			var m3 := p - side_v
			var ring_a := [n0, n1, n2, n3]
			var ring_b := [m0, m1, m2, m3]
			for k in range(4):
				var kn := (k + 1) % 4
				var a0: Vector3 = ring_a[k]
				var a1: Vector3 = ring_a[kn]
				var b0: Vector3 = ring_b[k]
				var b1: Vector3 = ring_b[kn]
				spider_cam_cables_mesh.surface_add_vertex(a0)
				spider_cam_cables_mesh.surface_add_vertex(b0)
				spider_cam_cables_mesh.surface_add_vertex(b1)
				spider_cam_cables_mesh.surface_add_vertex(a0)
				spider_cam_cables_mesh.surface_add_vertex(b1)
				spider_cam_cables_mesh.surface_add_vertex(a1)
			prev_p = p
	spider_cam_cables_mesh.surface_end()
	spider_cam_last_drawn = pod_pos

func update_dynamic_props(dt: float, ball_3d: Vector3, discontinuous: bool) -> void:
	var c_dt := clampf(dt, 0.001, 0.08)
	spider_cam_clock += c_dt

	if discontinuous:
		reset_dynamic_props()

	# 1. Overhead Spider-Cam tracking & blinking tally LED
	if spider_cam_pod and spider_cam_root and spider_cam_root.visible:
		var bob := sin(spider_cam_clock * 0.9) * 0.30
		var target_pos := Vector3(
			clampf(ball_3d.x * 0.50, -26.0, 26.0),
			19.6 + bob,
			clampf(ball_3d.z * 0.40 - 2.5, -16.0, 10.0)
		)
		if discontinuous:
			spider_cam_pos = target_pos
		else:
			spider_cam_pos = spider_cam_pos.lerp(target_pos, 1.0 - exp(-2.2 * c_dt))
		spider_cam_pod.position = spider_cam_pos
		if spider_cam_gimbal and spider_cam_gimbal.global_position.distance_squared_to(ball_3d) > 0.04:
			spider_cam_gimbal.look_at(ball_3d, Vector3.UP)
		if spider_cam_led_mat:
			var blink := 0.5 + 0.5 * sin(spider_cam_clock * 9.4)
			spider_cam_led_mat.emission_energy_multiplier = 3.8 if blink > 0.35 else 0.15
		if spider_cam_pos.distance_squared_to(spider_cam_last_drawn) > 0.0025:
			_rebuild_spider_cam_cables(spider_cam_pos)

	# 2. Corner flag impact bending & damped spring return
	var ball_vel_xz := Vector2.ZERO
	if has_prev_ball_for_flags and not discontinuous:
		ball_vel_xz = Vector2(ball_3d.x - prev_ball_for_flags.x, ball_3d.z - prev_ball_for_flags.z)
	prev_ball_for_flags = ball_3d
	has_prev_ball_for_flags = true

	var omega_sq := 90.0 # ~9.5 rad/s natural spring frequency
	var damping := 6.2
	for i in range(corner_flag_holders.size()):
		var holder := corner_flag_holders[i]
		if not holder:
			continue
		var fp := holder.position
		var dx := fp.x - ball_3d.x
		var dz := fp.z - ball_3d.z
		var dist_sq := dx * dx + dz * dz
		if dist_sq < 0.7225 and ball_3d.y < 1.55: # within 0.85m horizontally
			var push_dir := Vector2(dx, dz)
			if ball_vel_xz.length_squared() > 0.0004:
				push_dir = ball_vel_xz.normalized()
			elif push_dir.length_squared() > 0.0001:
				push_dir = push_dir.normalized()
			else:
				push_dir = Vector2(1.0, 0.0)
			var strength := clampf(1.0 - sqrt(dist_sq) / 0.85, 0.35, 1.0)
			corner_flag_vel_xz[i] += push_dir * (7.2 * strength)

		# Spring-damper integration
		var tilt := corner_flag_tilt_xz[i]
		var vel := corner_flag_vel_xz[i]
		var acc := -omega_sq * tilt - damping * vel
		vel += acc * c_dt
		tilt += vel * c_dt
		var mag := tilt.length()
		if mag > 0.62:
			tilt = tilt * (0.62 / mag)
			vel *= 0.35
		elif mag < 0.001 and vel.length_squared() < 0.0001:
			tilt = Vector2.ZERO
			vel = Vector2.ZERO
		corner_flag_tilt_xz[i] = tilt
		corner_flag_vel_xz[i] = vel
		# Tilt pole toward (tilt.x, tilt.y) in XZ: rotation.z = -tilt.x, rotation.x = +tilt.y
		holder.rotation = Vector3(tilt.y, 0.0, -tilt.x)

func reset_dynamic_props() -> void:
	has_prev_ball_for_flags = false
	for i in range(corner_flag_holders.size()):
		corner_flag_tilt_xz[i] = Vector2.ZERO
		corner_flag_vel_xz[i] = Vector2.ZERO
		if corner_flag_holders[i]:
			corner_flag_holders[i].rotation = Vector3.ZERO
	spider_cam_pos = Vector3(0.0, 19.6, -2.5)
	if spider_cam_pod:
		spider_cam_pod.position = spider_cam_pos
	_rebuild_spider_cam_cables(spider_cam_pos)

func get_spider_cam_position() -> Vector3:
	return spider_cam_pos

func is_spider_cam_visible() -> bool:
	return spider_cam_root != null and spider_cam_root.visible

func get_corner_flag_tilt(idx: int) -> float:
	if idx < 0 or idx >= corner_flag_tilt_xz.size():
		return 0.0
	return corner_flag_tilt_xz[idx].length()

func _build_floodlight_towers(steel_mat: Material, concrete_dark_mat: Material) -> void:
	var towers_root := Node3D.new()
	towers_root.name = "Floodlights"
	add_child(towers_root)

	var off := TOWER_RADIUS_FROM_CORNER * 0.70710678 # 27.72m diagonal outside corner center
	var positions := [
		Vector3(-(57.0 + off), 0.0, -(37.0 + off)),
		Vector3((57.0 + off), 0.0, -(37.0 + off)),
		Vector3(-(57.0 + off), 0.0, (37.0 + off)),
		Vector3((57.0 + off), 0.0, (37.0 + off)),
	]

	for i in range(positions.size()):
		var t_pos: Vector3 = positions[i]
		var tower := Node3D.new()
		tower.name = "FloodlightTower_%d" % i
		tower.position = t_pos
		towers_root.add_child(tower)

		# Heavy concrete foundation plinth
		_add_box(tower, "Base", Vector3(5.4, 2.4, 5.4), Vector3(0.0, 1.2, 0.0), concrete_dark_mat, false)

		# Tapered 4-leg steel lattice truss mast (base 4.2m -> top 2.0m, 6 cross-braced bays)
		var bays := 6
		var y_bot := 2.4
		var y_top := TOWER_HEIGHT - 1.2
		for b in range(bays):
			var t0 := float(b) / float(bays)
			var t1 := float(b + 1) / float(bays)
			var y0 := lerpf(y_bot, y_top, t0)
			var y1 := lerpf(y_bot, y_top, t1)
			var hw0 := lerpf(2.1, 1.0, t0)
			var hw1 := lerpf(2.1, 1.0, t1)
			var c0 := [Vector3(-hw0, y0, -hw0), Vector3(hw0, y0, -hw0), Vector3(hw0, y0, hw0), Vector3(-hw0, y0, hw0)]
			var c1 := [Vector3(-hw1, y1, -hw1), Vector3(hw1, y1, -hw1), Vector3(hw1, y1, hw1), Vector3(-hw1, y1, hw1)]
			for k in range(4):
				var kn := (k + 1) % 4
				var m_leg := _add_strut(tower, "Leg_%d_%d" % [b, k], c0[k], c1[k], 0.36, steel_mat)
				var m_ring := _add_strut(tower, "Ring_%d_%d" % [b, k], c1[k], c1[kn], 0.24, steel_mat)
				var m_x1 := _add_strut(tower, "X1_%d_%d" % [b, k], c0[k], c1[kn], 0.22, steel_mat)
				var m_x2 := _add_strut(tower, "X2_%d_%d" % [b, k], c0[kn], c1[k], 0.22, steel_mat)
				for sm in [m_leg, m_ring, m_x1, m_x2]:
					if sm:
						truss_shadow_casters.append(sm)

		# Cantilevered floodlight head aimed toward pitch center
		var head_world := t_pos + Vector3(0.0, TOWER_HEIGHT, 0.0)
		floodlight_head_positions.append(head_world)

		var head := Node3D.new()
		head.name = "LampHead"
		head.position = Vector3(0.0, TOWER_HEIGHT, 0.0)
		tower.add_child(head)
		head.look_at_from_position(head_world, Vector3(0.0, 2.0, 0.0), Vector3.UP)

		_add_box(head, "Frame", Vector3(11.0, 5.2, 0.90), Vector3(0.0, 0.0, 0.45), steel_mat, false)
		_add_box(head, "Hood", Vector3(11.2, 0.28, 1.85), Vector3(0.0, 2.65, -0.35), steel_mat, false)

		var lamp_mat := StandardMaterial3D.new()
		lamp_mat.albedo_color = Color(0.84, 0.86, 0.90)
		lamp_mat.roughness = 0.22
		floodlight_lamp_mats.append(lamp_mat)

		# 6x3 grid of individual LED lamp modules
		var mod_mesh := BoxMesh.new()
		mod_mesh.size = Vector3(1.45, 1.25, 0.24)
		mod_mesh.material = lamp_mat
		for gy in range(3):
			for gx in range(6):
				var mi := MeshInstance3D.new()
				mi.name = "Lamp_%d_%d" % [gx, gy]
				mi.mesh = mod_mesh
				mi.position = Vector3(lerpf(-4.2, 4.2, float(gx) / 5.0), lerpf(-1.55, 1.55, float(gy) / 2.0), -0.06)
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				head.add_child(mi)

		var spot := SpotLight3D.new()
		spot.name = "FloodSpot"
		spot.light_color = Color(0.95, 0.97, 1.0)
		spot.light_energy = 3.2
		spot.spot_range = 215.0
		spot.spot_angle = 62.0
		spot.spot_attenuation = 0.62
		spot.shadow_enabled = false
		spot.visible = false
		spot.position = Vector3(0.0, 0.0, -0.6)
		head.add_child(spot)
		floodlight_spots.append(spot)

func _build_jumbotrons(steel_mat: Material) -> void:
	# Single shared 512x192 SubViewport (UPDATE_ONCE on dirty change!)
	scoreboard_vp = SubViewport.new()
	scoreboard_vp.name = "JumbotronViewport"
	scoreboard_vp.size = Vector2i(512, 192)
	scoreboard_vp.disable_3d = true
	scoreboard_vp.transparent_bg = false
	scoreboard_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED if is_headless else SubViewport.UPDATE_ONCE
	add_child(scoreboard_vp)

	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.05, 0.09, 1.0)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	scoreboard_vp.add_child(bg)

	# Team color accent bars on left (Home Blue) & right (Away Red)
	var home_bar := ColorRect.new()
	home_bar.color = Color(0.10, 0.44, 0.92, 1.0)
	home_bar.position = Vector2(0, 0)
	home_bar.size = Vector2(20, 192)
	scoreboard_vp.add_child(home_bar)

	var away_bar := ColorRect.new()
	away_bar.color = Color(0.86, 0.16, 0.18, 1.0)
	away_bar.position = Vector2(492, 0)
	away_bar.size = Vector2(20, 192)
	scoreboard_vp.add_child(away_bar)

	var top_rule := ColorRect.new()
	top_rule.color = Color(0.24, 0.34, 0.50, 0.85)
	top_rule.position = Vector2(28, 56)
	top_rule.size = Vector2(456, 3)
	scoreboard_vp.add_child(top_rule)

	var league_lbl := Label.new()
	league_lbl.text = "MATCHDAY  LIVE"
	league_lbl.position = Vector2(36, 14)
	league_lbl.size = Vector2(260, 34)
	league_lbl.add_theme_font_size_override("font_size", 24)
	league_lbl.add_theme_color_override("font_color", Color(0.76, 0.86, 1.0))
	scoreboard_vp.add_child(league_lbl)

	sb_half_label = Label.new()
	sb_half_label.text = "1ST"
	sb_half_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	sb_half_label.position = Vector2(310, 14)
	sb_half_label.size = Vector2(76, 34)
	sb_half_label.add_theme_font_size_override("font_size", 24)
	sb_half_label.add_theme_color_override("font_color", Color(1.0, 0.84, 0.24))
	scoreboard_vp.add_child(sb_half_label)

	sb_clock_label = Label.new()
	sb_clock_label.text = "00:00"
	sb_clock_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	sb_clock_label.position = Vector2(390, 14)
	sb_clock_label.size = Vector2(90, 34)
	sb_clock_label.add_theme_font_size_override("font_size", 24)
	sb_clock_label.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0))
	scoreboard_vp.add_child(sb_clock_label)

	sb_score_label = Label.new()
	sb_score_label.text = sb_last_score_text
	sb_score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sb_score_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sb_score_label.position = Vector2(24, 68)
	sb_score_label.size = Vector2(464, 108)
	sb_score_label.add_theme_font_size_override("font_size", 46)
	sb_score_label.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	scoreboard_vp.add_child(sb_score_label)

	sb_goal_banner = ColorRect.new()
	sb_goal_banner.color = Color(1.0, 0.78, 0.12, 0.96)
	sb_goal_banner.position = Vector2(20, 134)
	sb_goal_banner.size = Vector2(472, 48)
	sb_goal_banner.visible = false
	scoreboard_vp.add_child(sb_goal_banner)

	sb_goal_label = Label.new()
	sb_goal_label.text = "★   G O A L !   ★"
	sb_goal_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sb_goal_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sb_goal_label.position = Vector2(20, 134)
	sb_goal_label.size = Vector2(472, 48)
	sb_goal_label.add_theme_font_size_override("font_size", 34)
	sb_goal_label.add_theme_color_override("font_color", Color(0.06, 0.08, 0.12))
	sb_goal_label.visible = false
	scoreboard_vp.add_child(sb_goal_label)

	jumbotron_mat = ShaderMaterial.new()
	jumbotron_mat.shader = JUMBOTRON_SHADER
	jumbotron_mat.set_shader_parameter("brightness", 1.05)
	if not is_headless:
		jumbotron_mat.set_shader_parameter("screen_tex", scoreboard_vp.get_texture())

	var jb_root := Node3D.new()
	jb_root.name = "Jumbotrons"
	add_child(jb_root)

	# NW & NE corner jumbotrons suspended cleanly from the curved roof front steel truss ring (r = 12.8m from corner center)
	var jb_specs := [
		{"name": "Jumbotron_NW", "pos": Vector3(-66.05, 19.3, -46.05), "roof_anchor": Vector3(-71.2, 22.8, -51.2)},
		{"name": "Jumbotron_NE", "pos": Vector3(66.05, 19.3, -46.05), "roof_anchor": Vector3(71.2, 22.8, -51.2)},
	]
	for spec in jb_specs:
		var jb := Node3D.new()
		jb.name = str(spec["name"])
		jb.position = spec["pos"]
		jb_root.add_child(jb)
		jb.look_at_from_position(spec["pos"], Vector3(0.0, 4.0, 0.0), Vector3.UP)

		# Heavy steel housing frame + front LED screen quad (13.6m x 5.1m matches 512x192 aspect 8:3!)
		_add_box(jb, "Housing", Vector3(14.3, 5.75, 0.95), Vector3(0.0, 0.0, 0.52), steel_mat, false)
		var screen_mesh := QuadMesh.new()
		screen_mesh.size = Vector2(13.6, 5.1)
		var screen := MeshInstance3D.new()
		screen.name = "Screen"
		screen.mesh = screen_mesh
		screen.material_override = jumbotron_mat
		screen.position = Vector3(0.0, 0.0, -0.02)
		# QuadMesh faces +Z; jb looks toward -Z, so rotate Y by PI so face aims at pitch center!
		screen.rotation.y = PI
		screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		jb.add_child(screen)

		# Support struts anchored strictly to the REAR of the housing up into the corner roof steel truss
		var anchor_w: Vector3 = spec["roof_anchor"]
		for sx in [-4.5, 4.5]:
			var top_pt := jb.transform * Vector3(sx, 2.85, 0.92)
			_add_strut(jb_root, "%s_Strut_%.1f" % [str(spec["name"]), sx], top_pt, anchor_w, 0.30, steel_mat)

func _build_stewards(rng: RandomNumberGenerator) -> void:
	var transforms: Array[Transform3D] = []
	var colors: Array[Color] = []

	# Stewards (hi-vis yellow/orange) & photographers (dark grey) safely behind perimeter boards
	var placements := [
		# Along South edge (behind SouthBoard z = +38.0 -> +39.8)
		Vector3(-42.0, 0.0, 39.8), Vector3(-24.0, 0.0, 39.8), Vector3(-6.0, 0.0, 39.8),
		Vector3(6.0, 0.0, 39.8), Vector3(24.0, 0.0, 39.8), Vector3(42.0, 0.0, 39.8),
		# Along North edge (avoiding dugouts at +-12, z=-40.8 & tunnel at x=0)
		Vector3(-44.0, 0.0, -39.8), Vector3(-30.0, 0.0, -39.8),
		Vector3(30.0, 0.0, -39.8), Vector3(44.0, 0.0, -39.8),
		# Along West & East goal-line photographers/stewards (|x| = 58.2)
		Vector3(-58.2, 0.0, -30.5), Vector3(-58.2, 0.0, -22.0), Vector3(-58.2, 0.0, -14.0), Vector3(-58.2, 0.0, -8.5),
		Vector3(-58.2, 0.0, 8.5), Vector3(-58.2, 0.0, 14.0), Vector3(-58.2, 0.0, 22.0), Vector3(-58.2, 0.0, 30.5),
		Vector3(58.2, 0.0, -30.5), Vector3(58.2, 0.0, -22.0), Vector3(58.2, 0.0, -14.0), Vector3(58.2, 0.0, -8.5),
		Vector3(58.2, 0.0, 8.5), Vector3(58.2, 0.0, 14.0), Vector3(58.2, 0.0, 22.0), Vector3(58.2, 0.0, 30.5),
	]
	for p in placements:
		var look_dir := Vector3(-p.x, 0.0, -p.z)
		var yaw := atan2(look_dir.x, look_dir.z) + rng.randf_range(-0.2, 0.2)
		var is_photographer := absf(p.x) > 57.0 and absf(p.z) >= 8.0 and absf(p.z) <= 15.0
		var sy := 0.72 if is_photographer else 1.0 # kneeling photographers vs standing stewards
		transforms.append(Transform3D(Basis.from_euler(Vector3(0.0, yaw, 0.0)).scaled(Vector3(1.0, sy, 1.0)), p))
		if is_photographer:
			colors.append(Color("#262b33"))
		elif rng.randf() < 0.7:
			colors.append(Color("#e6c322")) # hi-vis steward yellow
		else:
			colors.append(Color("#eb6e1f")) # hi-vis safety orange

	steward_count = transforms.size()
	if steward_count == 0:
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _build_steward_mesh()
	mm.instance_count = steward_count
	for i in range(steward_count):
		mm.set_instance_transform(i, transforms[i])
		mm.set_instance_color(i, colors[i])

	var steward_shader := Shader.new()
	steward_shader.code = """shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
varying float v_part;
varying float v_ly;
void vertex() {
	v_part = UV.x;
	v_ly = VERTEX.y;
}
void fragment() {
	if (v_part > 0.75) {
		ALBEDO = (v_ly > 1.78) ? vec3(0.14, 0.11, 0.09) : vec3(0.84, 0.67, 0.53);
		ROUGHNESS = 0.72;
	} else if (v_part > 0.25) {
		// Hi-vis vest or dark photographer jacket from instance COLOR
		float stripe = step(0.14, abs(v_ly - 1.12)) * (1.0 - step(0.19, abs(v_ly - 1.12)));
		ALBEDO = mix(COLOR.rgb, vec3(0.86, 0.90, 0.92), stripe * step(0.25, COLOR.r) * 0.75);
		ROUGHNESS = 0.74;
	} else {
		// Dark trousers & boots
		ALBEDO = vec3(0.10, 0.12, 0.15);
		ROUGHNESS = 0.88;
	}
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = steward_shader
	stewards_inst = MultiMeshInstance3D.new()
	stewards_inst.name = "StewardsMultiMesh"
	stewards_inst.multimesh = mm
	stewards_inst.material_override = mat
	stewards_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(stewards_inst)

func _build_seat_shells_multimesh(transforms: Array[Transform3D], colors: Array[Color]) -> void:
	seat_shell_count = transforms.size()
	if seat_shell_count == 0:
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _build_seat_shell_mesh()
	mm.instance_count = seat_shell_count
	for i in range(seat_shell_count):
		mm.set_instance_transform(i, transforms[i])
		mm.set_instance_color(i, colors[i])

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.42
	mat.metallic_specular = 0.50

	seat_shells_inst = MultiMeshInstance3D.new()
	seat_shells_inst.name = "SeatShellsMultiMesh"
	seat_shells_inst.multimesh = mm
	seat_shells_inst.material_override = mat
	seat_shells_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(seat_shells_inst)

func _build_crowd_multimesh(transforms: Array[Transform3D], colors: Array[Color]) -> void:
	spectator_count = transforms.size()
	if spectator_count == 0:
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _build_articulated_spectator_mesh()
	mm.instance_count = spectator_count
	for i in range(spectator_count):
		mm.set_instance_transform(i, transforms[i])
		mm.set_instance_color(i, colors[i])
	mm.visible_instance_count = mini(current_crowd_target, spectator_count)

	var crowd_mat := ShaderMaterial.new()
	crowd_mat.shader = CROWD_SHADER

	crowd_multimesh_inst = MultiMeshInstance3D.new()
	crowd_multimesh_inst.name = "CrowdMultiMesh"
	crowd_multimesh_inst.multimesh = mm
	crowd_multimesh_inst.material_override = crowd_mat
	crowd_multimesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(crowd_multimesh_inst)

func _build_ultras_flags_multimesh(transforms: Array[Transform3D], colors: Array[Color]) -> void:
	ultras_flag_count = transforms.size()
	if ultras_flag_count == 0:
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _build_flag_quad(1.65, 1.05, 6, 3)
	mm.instance_count = ultras_flag_count
	for i in range(ultras_flag_count):
		mm.set_instance_transform(i, transforms[i])
		mm.set_instance_color(i, colors[i])

	ultras_flag_mat = ShaderMaterial.new()
	ultras_flag_mat.shader = CROWD_FLAG_SHADER
	ultras_flag_mat.set_shader_parameter("is_corner_flag", false)
	ultras_flag_mat.set_shader_parameter("wind_strength", current_wind)

	ultras_flags_inst = MultiMeshInstance3D.new()
	ultras_flags_inst.name = "UltrasFlagsMultiMesh"
	ultras_flags_inst.multimesh = mm
	ultras_flags_inst.material_override = ultras_flag_mat
	ultras_flags_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ultras_flags_inst)

func _build_camera_flashes_multimesh(transforms: Array[Transform3D]) -> void:
	flash_count = transforms.size()
	if flash_count == 0:
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var q := QuadMesh.new()
	q.size = Vector2(1.0, 1.0)
	mm.mesh = q
	mm.instance_count = flash_count
	for i in range(flash_count):
		mm.set_instance_transform(i, transforms[i])
	mm.visible_instance_count = mini(current_flash_target, flash_count)

	camera_flash_mat = ShaderMaterial.new()
	camera_flash_mat.shader = CROWD_FLASH_SHADER
	camera_flash_mat.set_shader_parameter("night_factor", current_night_factor)
	camera_flash_mat.set_shader_parameter("flash_surge", 0.0)

	camera_flashes_inst = MultiMeshInstance3D.new()
	camera_flashes_inst.name = "CameraFlashesMultiMesh"
	camera_flashes_inst.multimesh = mm
	camera_flashes_inst.material_override = camera_flash_mat
	camera_flashes_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(camera_flashes_inst)

# Articulated seated spectator (~88 tris, single draw call)
# UV.x part encoding: 0.10 = torso/legs, 0.30 = left arm, 0.70 = right arm, 0.90 = head
func _build_articulated_spectator_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Torso (tapered chest/shoulders)
	_st_add_box_uv(st, Vector3(0.0, 0.44, 0.0), Vector3(0.42, 0.50, 0.25), Vector2(0.10, 0.5))
	# Seated lap & legs
	_st_add_box_uv(st, Vector3(0.0, 0.16, 0.16), Vector3(0.38, 0.20, 0.32), Vector2(0.10, 0.1))

	# Rounded 6-sided head (crown + cheeks)
	_st_add_oct_prism_uv(st, Vector3(0.0, 0.86, 0.02), 0.125, 0.115, 0.27, 6, 0.90)

	# Left arm (pivot (-0.245, 0.61, 0.01), UV.x = 0.30, UV.y = 0 shoulder -> 1 hand)
	_st_add_limb_uv(st, Vector3(-0.245, 0.61, 0.01), Vector3(-0.285, 0.28, 0.10), 0.068, 0.052, 0.30)
	# Right arm (pivot (+0.245, 0.61, 0.01), UV.x = 0.70, UV.y = 0 shoulder -> 1 hand)
	_st_add_limb_uv(st, Vector3(0.245, 0.61, 0.01), Vector3(0.285, 0.28, 0.10), 0.068, 0.052, 0.70)

	st.generate_normals()
	return st.commit()

func _build_seat_shell_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Molded plastic seat pan + contoured backrest (24 tris)
	_st_add_box_uv(st, Vector3(0.0, 0.11, 0.04), Vector3(0.54, 0.07, 0.44), Vector2.ZERO)
	_st_add_box_uv(st, Vector3(0.0, 0.38, -0.17), Vector3(0.52, 0.52, 0.08), Vector2.ZERO)
	st.generate_normals()
	return st.commit()

func _build_steward_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_st_add_box_uv(st, Vector3(0.0, 0.46, 0.0), Vector3(0.32, 0.92, 0.20), Vector2(0.05, 0.0))
	_st_add_box_uv(st, Vector3(0.0, 1.24, 0.0), Vector3(0.46, 0.68, 0.26), Vector2(0.50, 0.0))
	_st_add_box_uv(st, Vector3(0.0, 1.72, 0.0), Vector3(0.23, 0.24, 0.23), Vector2(0.95, 0.0))
	st.generate_normals()
	return st.commit()

func _build_flag_quad(width: float, height: float, subdiv_x: int, subdiv_y: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for iy in range(subdiv_y):
		var v0 := float(iy) / float(subdiv_y)
		var v1 := float(iy + 1) / float(subdiv_y)
		var y0 := (v0 - 0.5) * height
		var y1 := (v1 - 0.5) * height
		for ix in range(subdiv_x):
			var u0 := float(ix) / float(subdiv_x)
			var u1 := float(ix + 1) / float(subdiv_x)
			var x0 := u0 * width
			var x1 := u1 * width
			st.set_uv(Vector2(u0, v0)); st.add_vertex(Vector3(x0, y0, 0.0))
			st.set_uv(Vector2(u1, v0)); st.add_vertex(Vector3(x1, y0, 0.0))
			st.set_uv(Vector2(u1, v1)); st.add_vertex(Vector3(x1, y1, 0.0))
			st.set_uv(Vector2(u0, v0)); st.add_vertex(Vector3(x0, y0, 0.0))
			st.set_uv(Vector2(u1, v1)); st.add_vertex(Vector3(x1, y1, 0.0))
			st.set_uv(Vector2(u0, v1)); st.add_vertex(Vector3(x0, y1, 0.0))
	st.generate_normals()
	return st.commit()

func _st_add_box_uv(st: SurfaceTool, center: Vector3, size: Vector3, uv: Vector2) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var p000 := center + Vector3(-hx, -hy, -hz)
	var p100 := center + Vector3( hx, -hy, -hz)
	var p110 := center + Vector3( hx,  hy, -hz)
	var p010 := center + Vector3(-hx,  hy, -hz)
	var p001 := center + Vector3(-hx, -hy,  hz)
	var p101 := center + Vector3( hx, -hy,  hz)
	var p111 := center + Vector3( hx,  hy,  hz)
	var p011 := center + Vector3(-hx,  hy,  hz)
	var faces := [
		[p001, p101, p111, p011],
		[p100, p000, p010, p110],
		[p101, p100, p110, p111],
		[p000, p001, p011, p010],
		[p011, p111, p110, p010],
		[p000, p100, p101, p001],
	]
	for f in faces:
		st.set_uv(uv); st.add_vertex(f[0])
		st.set_uv(uv); st.add_vertex(f[2])
		st.set_uv(uv); st.add_vertex(f[1])
		st.set_uv(uv); st.add_vertex(f[0])
		st.set_uv(uv); st.add_vertex(f[3])
		st.set_uv(uv); st.add_vertex(f[2])

func _st_add_oct_prism_uv(st: SurfaceTool, center: Vector3, r_bot: float, r_top: float, height: float, sides: int, part_u: float) -> void:
	var y0 := center.y - height * 0.5
	var y1 := center.y + height * 0.5
	for i in range(sides):
		var a0 := float(i) * TAU / float(sides)
		var a1 := float(i + 1) * TAU / float(sides)
		var b0 := Vector3(center.x + cos(a0) * r_bot, y0, center.z + sin(a0) * r_bot)
		var b1 := Vector3(center.x + cos(a1) * r_bot, y0, center.z + sin(a1) * r_bot)
		var t0 := Vector3(center.x + cos(a0) * r_top, y1, center.z + sin(a0) * r_top)
		var t1 := Vector3(center.x + cos(a1) * r_top, y1, center.z + sin(a1) * r_top)
		st.set_uv(Vector2(part_u, 0.05)); st.add_vertex(b0)
		st.set_uv(Vector2(part_u, 0.95)); st.add_vertex(t1)
		st.set_uv(Vector2(part_u, 0.05)); st.add_vertex(b1)
		st.set_uv(Vector2(part_u, 0.05)); st.add_vertex(b0)
		st.set_uv(Vector2(part_u, 0.95)); st.add_vertex(t0)
		st.set_uv(Vector2(part_u, 0.95)); st.add_vertex(t1)
		# Top crown cap
		st.set_uv(Vector2(part_u, 1.0)); st.add_vertex(Vector3(center.x, y1 + 0.025, center.z))
		st.set_uv(Vector2(part_u, 0.95)); st.add_vertex(t1)
		st.set_uv(Vector2(part_u, 0.95)); st.add_vertex(t0)

func _st_add_limb_uv(st: SurfaceTool, p0: Vector3, p1: Vector3, r0: float, r1: float, part_u: float) -> void:
	var sides := 4
	var offsets := [Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(1, 0, 1), Vector3(-1, 0, 1)]
	for i in range(sides):
		var o0: Vector3 = offsets[i]
		var o1: Vector3 = offsets[(i + 1) % sides]
		var a0 := p0 + Vector3(o0.x * r0, 0.0, o0.z * r0)
		var a1 := p0 + Vector3(o1.x * r0, 0.0, o1.z * r0)
		var b0 := p1 + Vector3(o0.x * r1, 0.0, o0.z * r1)
		var b1 := p1 + Vector3(o1.x * r1, 0.0, o1.z * r1)
		st.set_uv(Vector2(part_u, 0.0)); st.add_vertex(a0)
		st.set_uv(Vector2(part_u, 1.0)); st.add_vertex(b1)
		st.set_uv(Vector2(part_u, 0.0)); st.add_vertex(a1)
		st.set_uv(Vector2(part_u, 0.0)); st.add_vertex(a0)
		st.set_uv(Vector2(part_u, 1.0)); st.add_vertex(b0)
		st.set_uv(Vector2(part_u, 1.0)); st.add_vertex(b1)
	# Hand cap
	var c0 := p1 + Vector3(-r1, 0.0, -r1)
	var c1 := p1 + Vector3(r1, 0.0, -r1)
	var c2 := p1 + Vector3(r1, 0.0, r1)
	var c3 := p1 + Vector3(-r1, 0.0, r1)
	st.set_uv(Vector2(part_u, 1.0)); st.add_vertex(c0)
	st.set_uv(Vector2(part_u, 1.0)); st.add_vertex(c2)
	st.set_uv(Vector2(part_u, 1.0)); st.add_vertex(c1)
	st.set_uv(Vector2(part_u, 1.0)); st.add_vertex(c0)
	st.set_uv(Vector2(part_u, 1.0)); st.add_vertex(c3)
	st.set_uv(Vector2(part_u, 1.0)); st.add_vertex(c2)

func _get_vomitory_centers(length_m: float, has_tunnel: bool) -> Array[float]:
	var res: Array[float] = []
	if length_m >= 100.0:
		if has_tunnel:
			res = [-34.0, -18.0, 18.0, 34.0]
		else:
			res = [-28.0, 0.0, 28.0]
	else:
		res = [-18.0, 18.0]
	return res

func _is_in_vomitory(lx: float, row: int, has_tunnel: bool, length_m: float) -> bool:
	if row < 5 or row > 8:
		return false
	for vx in _get_vomitory_centers(length_m, has_tunnel):
		if absf(lx - vx) < 2.0:
			return true
	return false

func _is_home_seat_zone(zone_mode: int, world_x: float) -> bool:
	if zone_mode == 1:
		return true
	if zone_mode == 2:
		return false
	return world_x <= 32.0

func _pick_spectator_color(rng: RandomNumberGenerator, zone_mode: int, world_x: float) -> Color:
	var roll := rng.randf()
	if zone_mode == 1:
		return HOME_COLORS[rng.randi() % HOME_COLORS.size()] if roll < 0.64 else NEUTRAL_COLORS[rng.randi() % NEUTRAL_COLORS.size()]
	elif zone_mode == 2:
		return AWAY_COLORS[rng.randi() % AWAY_COLORS.size()] if roll < 0.64 else NEUTRAL_COLORS[rng.randi() % NEUTRAL_COLORS.size()]
	else:
		if world_x > 32.0:
			return AWAY_COLORS[rng.randi() % AWAY_COLORS.size()] if roll < 0.56 else NEUTRAL_COLORS[rng.randi() % NEUTRAL_COLORS.size()]
		return HOME_COLORS[rng.randi() % HOME_COLORS.size()] if roll < 0.54 else NEUTRAL_COLORS[rng.randi() % NEUTRAL_COLORS.size()]

func _shuffle_pairs(tfs: Array[Transform3D], cols: Array[Color], rng: RandomNumberGenerator) -> void:
	for i in range(tfs.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp_t := tfs[i]; tfs[i] = tfs[j]; tfs[j] = tmp_t
		var tmp_c := cols[i]; cols[i] = cols[j]; cols[j] = tmp_c

func _shuffle_vec_transforms(tfs: Array[Transform3D], rng: RandomNumberGenerator) -> void:
	for i in range(tfs.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp_t := tfs[i]; tfs[i] = tfs[j]; tfs[j] = tmp_t

func _add_box(
	parent: Node3D,
	node_name: String,
	size: Vector3,
	pos: Vector3,
	mat: Material,
	cast_shadows: bool
) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

func _add_strut(
	parent: Node3D,
	node_name: String,
	p0: Vector3,
	p1: Vector3,
	thickness: float,
	mat: Material
) -> MeshInstance3D:
	var diff := p1 - p0
	var length := diff.length()
	if length < 0.01:
		return null
	var mesh := BoxMesh.new()
	mesh.size = Vector3(thickness, thickness, length)
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mid := (p0 + p1) * 0.5
	var dir := diff / length
	var ref_up := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.96 else Vector3.RIGHT
	var x_axis := ref_up.cross(dir).normalized()
	var y_axis := dir.cross(x_axis).normalized()
	mi.transform = Transform3D(Basis(x_axis, y_axis, dir), mid)
	parent.add_child(mi)
	return mi

func _make_pbr_mat(kind: String, tint: Color, rough: float, metallic: float, uv_scale: Vector3, triplanar: bool) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.roughness = rough
	mat.metallic = metallic
	mat.uv1_scale = uv_scale
	mat.uv1_triplanar = triplanar
	if proc_tex:
		var tset := proc_tex.get_set(kind)
		if tset.has("albedo"):
			mat.albedo_texture = tset["albedo"]
		if tset.has("normal"):
			mat.normal_enabled = true
			mat.normal_texture = tset["normal"]
			mat.normal_scale = 0.85
		if tset.has("roughness"):
			mat.roughness_texture = tset["roughness"]
			mat.roughness = 1.0
	return mat

func _make_mat(albedo: Color, rough: float, metallic: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = albedo
	mat.roughness = rough
	mat.metallic = metallic
	return mat
