extends Node3D
class_name StadiumBuilder3D

const CUSTOM_STADIUM_PATH: String = "res://assets/stadium/stadium.glb"
const CROWD_SHADER: Shader = preload("res://shaders/crowd_spectator.gdshader")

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

var using_custom_stadium: bool = false
var spectator_count: int = 0
var is_evening: bool = false

var crowd_multimesh_inst: MultiMeshInstance3D = null
var floodlight_lamp_mats: Array[StandardMaterial3D] = []
var floodlight_spots: Array[SpotLight3D] = []
var ad_board_mat: ShaderMaterial = null

var excitement_value: float = 0.0
var excitement_peak: float = 0.0
var excitement_hold_timer: float = 0.0
var excitement_decay_rate: float = 0.85

func _ready() -> void:
	_build_stadium()
	_apply_global_excitement(0.0)
	set_evening_mode(false)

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

func is_using_custom_stadium() -> bool:
	return using_custom_stadium

func get_spectator_count() -> int:
	return spectator_count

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

func set_crowd_excitement(level: float) -> void:
	excitement_value = clampf(level, 0.0, 1.0)
	excitement_peak = excitement_value
	excitement_hold_timer = 0.0
	_apply_global_excitement(excitement_value)

func reset_crowd_excitement() -> void:
	excitement_value = 0.0
	excitement_peak = 0.0
	excitement_hold_timer = 0.0
	_apply_global_excitement(0.0)

func set_evening_mode(evening: bool) -> void:
	set_floodlight_power(1.0 if evening else 0.0, evening)

func set_floodlight_power(power: float, evening_look: bool) -> void:
	var p := clampf(power, 0.0, 1.0)
	is_evening = evening_look
	for mat in floodlight_lamp_mats:
		if p > 0.05:
			mat.albedo_color = Color(0.95, 0.94, 0.88).lerp(Color(1.0, 0.98, 0.92), p)
			mat.emission_enabled = true
			mat.emission = Color(1.0, 0.92, 0.78).lerp(Color(1.0, 0.97, 0.90), p)
			mat.emission_energy_multiplier = lerpf(1.4, 4.2, p)
		else:
			mat.albedo_color = Color(0.84, 0.86, 0.90)
			mat.emission_enabled = false
			mat.emission_energy_multiplier = 0.0

	for spot in floodlight_spots:
		spot.visible = (p > 0.05)
		spot.spot_range = 195.0
		spot.spot_angle = 60.0
		spot.spot_attenuation = 0.65
		spot.light_energy = 7.5 * p
		spot.light_color = Color(1.0, 0.88, 0.72).lerp(Color(0.94, 0.97, 1.0), p)

	if ad_board_mat:
		ad_board_mat.set_shader_parameter("emission_strength", lerpf(0.08, 0.44, p if evening_look else p * 0.5))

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

	var concrete_mat := _make_mat(Color(0.56, 0.58, 0.61), 0.92, 0.0)
	var concrete_dark_mat := _make_mat(Color(0.28, 0.31, 0.35), 0.90, 0.0)
	var fascia_home_mat := _make_mat(Color(0.11, 0.30, 0.58), 0.70, 0.1)
	var fascia_away_mat := _make_mat(Color(0.56, 0.16, 0.16), 0.70, 0.1)
	var steel_mat := _make_mat(Color(0.22, 0.25, 0.29), 0.55, 0.45)
	var roof_mat := _make_mat(Color(0.76, 0.79, 0.83), 0.65, 0.15)
	var seat_home_mat := _make_mat(Color(0.14, 0.36, 0.66), 0.80, 0.0)
	var seat_away_mat := _make_mat(Color(0.62, 0.18, 0.18), 0.80, 0.0)

	var stands_root := Node3D.new()
	stands_root.name = "Stands"
	add_child(stands_root)

	var seat_transforms: Array[Transform3D] = []
	var seat_colors: Array[Color] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 45032026

	# Stands strictly outside the 125m x 84m apron (|x| >= 64.5, |z| >= 44.5)
	# North Stand (far sideline, z < -44.5): full cantilevered roof
	_build_stand(
		stands_root, "NorthStand",
		128.0, 10, 1.55, 0.95, 0.85,
		Vector3(0.0, 0.0, -44.5), 0.0,
		true, true, 16.5, 4.2,
		concrete_mat, concrete_dark_mat, fascia_home_mat, seat_home_mat, steel_mat, roof_mat,
		seat_transforms, seat_colors, rng, 0
	)

	# South Stand (Broadcast/Tactical camera side, z > 44.5): no low front roof overhang so TV & Tactical cameras stay 100% clear
	_build_stand(
		stands_root, "SouthStand",
		128.0, 10, 1.55, 0.95, 0.85,
		Vector3(0.0, 0.0, 44.5), PI,
		true, false, 10.5, 0.0,
		concrete_mat, concrete_dark_mat, fascia_home_mat, seat_home_mat, steel_mat, roof_mat,
		seat_transforms, seat_colors, rng, 0
	)

	# Home End Stand (West, x < -64.5): behind HomeGoal & Behind Goal camera (x=-60, y=6.5)
	_build_stand(
		stands_root, "HomeEndStand",
		88.0, 9, 1.55, 0.95, 0.85,
		Vector3(-64.5, 0.0, 0.0), PI * 0.5,
		true, true, 15.0, 3.8,
		concrete_mat, concrete_dark_mat, fascia_home_mat, seat_home_mat, steel_mat, roof_mat,
		seat_transforms, seat_colors, rng, 1
	)

	# Away End Stand (East, x > 64.5): behind AwayGoal & Behind Goal camera (x=+60, y=6.5)
	_build_stand(
		stands_root, "AwayEndStand",
		88.0, 9, 1.55, 0.95, 0.85,
		Vector3(64.5, 0.0, 0.0), -PI * 0.5,
		true, true, 15.0, 3.8,
		concrete_mat, concrete_dark_mat, fascia_away_mat, seat_away_mat, steel_mat, roof_mat,
		seat_transforms, seat_colors, rng, 2
	)

	# Corner concourse walls closing gaps between stands
	var corners_root := Node3D.new()
	corners_root.name = "CornerWalls"
	add_child(corners_root)
	var corner_specs := [
		{"pos": Vector3(-69.5, 5.2, -50.5), "rot": PI * 0.25},
		{"pos": Vector3(69.5, 5.2, -50.5), "rot": -PI * 0.25},
		{"pos": Vector3(-69.5, 5.2, 50.5), "rot": -PI * 0.25},
		{"pos": Vector3(69.5, 5.2, 50.5), "rot": PI * 0.25},
	]
	for ci in range(corner_specs.size()):
		var cs: Dictionary = corner_specs[ci]
		var cw := _add_box(corners_root, "CornerWall_%d" % ci, Vector3(19.0, 10.4, 0.8), cs["pos"], concrete_dark_mat, false)
		cw.rotation.y = float(cs["rot"])

	_build_perimeter_boards(concrete_dark_mat)
	_build_corner_flags()
	_build_floodlight_towers(steel_mat)
	_build_crowd_multimesh(seat_transforms, seat_colors)

func _build_stand(
	parent: Node3D,
	stand_name: String,
	length_m: float,
	tier_count: int,
	tier_depth: float,
	tier_rise: float,
	base_height: float,
	front_origin: Vector3,
	yaw_rad: float,
	has_back_wall: bool,
	has_roof: bool,
	roof_front_overhang: float,
	_roof_clearance_unused: float,
	concrete_mat: StandardMaterial3D,
	concrete_dark_mat: StandardMaterial3D,
	fascia_mat: StandardMaterial3D,
	seat_base_mat: StandardMaterial3D,
	steel_mat: StandardMaterial3D,
	roof_mat: StandardMaterial3D,
	out_transforms: Array[Transform3D],
	out_colors: Array[Color],
	rng: RandomNumberGenerator,
	zone_mode: int # 0 = sideline (home west / away east corner), 1 = home end, 2 = away end
) -> void:
	# Local frame: +X along stand length, -Z back away from pitch, +Z facing pitch
	var stand := Node3D.new()
	stand.name = stand_name
	stand.position = front_origin
	stand.rotation.y = yaw_rad
	parent.add_child(stand)

	var total_depth := float(tier_count) * tier_depth + 1.8
	var top_y := base_height + float(tier_count) * tier_rise

	# Front advertising fascia wall
	_add_box(stand, "FrontWall", Vector3(length_m, base_height, 0.45), Vector3(0.0, base_height * 0.5, -0.225), fascia_mat, false)

	# Concrete stepped tiers + seat strips
	for r in range(tier_count):
		var step_y := base_height + float(r) * tier_rise
		var z_center := -0.45 - (float(r) + 0.5) * tier_depth
		var block_h := step_y + tier_rise * 0.55
		_add_box(
			stand, "Tier_%02d" % r,
			Vector3(length_m, block_h, tier_depth + 0.04),
			Vector3(0.0, block_h * 0.5, z_center),
			concrete_mat if (r % 2 == 0) else concrete_dark_mat,
			false
		)
		# Seat row strip for base empty-seat realism
		_add_box(
			stand, "SeatStrip_%02d" % r,
			Vector3(length_m - 1.2, 0.14, 0.46),
			Vector3(0.0, step_y + tier_rise * 0.55 + 0.07, z_center + 0.15),
			seat_base_mat,
			false
		)

		# Populate seated spectators along tier
		var seat_spacing := 1.06
		var usable_len := length_m - 4.0
		var cols := int(floor(usable_len / seat_spacing))
		var start_x := -usable_len * 0.5 + seat_spacing * 0.5
		var seat_y := step_y + tier_rise * 0.55 + 0.04

		for c in range(cols):
			var local_x := start_x + float(c) * seat_spacing
			# Leave narrow concrete stair aisles every ~24 seats
			if c > 0 and c < cols - 1 and (c % 24 == 0 or c % 24 == 1):
				continue

			var occ_chance := 0.89
			if zone_mode == 1:
				occ_chance = 0.92
			elif zone_mode == 2:
				occ_chance = 0.86
			if rng.randf() > occ_chance:
				continue

			var jitter_x := rng.randf_range(-0.14, 0.14)
			var jitter_z := rng.randf_range(-0.08, 0.08)
			var local_pos := Vector3(local_x + jitter_x, seat_y, z_center + 0.14 + jitter_z)
			var world_pos := stand.transform * local_pos
			var scale_y := rng.randf_range(0.92, 1.10)
			var scale_xz := rng.randf_range(0.92, 1.08)
			var yaw_jitter := rng.randf_range(-0.18, 0.18)
			var spec_basis := Basis.from_euler(Vector3(0.0, yaw_rad + yaw_jitter, 0.0)).scaled(Vector3(scale_xz, scale_y, scale_xz))
			out_transforms.append(Transform3D(spec_basis, world_pos))
			out_colors.append(_pick_spectator_color(rng, zone_mode, world_pos.x))

	# Side cheek walls
	var side_h := top_y + (3.2 if has_roof else 0.8)
	_add_box(stand, "SideWallL", Vector3(0.6, side_h, total_depth), Vector3(-length_m * 0.5, side_h * 0.5, -total_depth * 0.5), concrete_dark_mat, false)
	_add_box(stand, "SideWallR", Vector3(0.6, side_h, total_depth), Vector3(length_m * 0.5, side_h * 0.5, -total_depth * 0.5), concrete_dark_mat, false)

	if has_back_wall:
		var back_h := top_y + (4.0 if has_roof else 1.2)
		_add_box(stand, "BackWall", Vector3(length_m + 0.6, back_h, 0.7), Vector3(0.0, back_h * 0.5, -total_depth), concrete_dark_mat, false)

	if has_roof:
		var roof_y := top_y + 3.9
		var roof_depth := minf(total_depth + 1.2, roof_front_overhang + 1.8)
		var roof_center_z := -total_depth + roof_depth * 0.5
		var roof := _add_box(stand, "Roof", Vector3(length_m + 1.6, 0.55, roof_depth), Vector3(0.0, roof_y, roof_center_z), roof_mat, false)
		roof.rotation.x = 0.06
		_add_box(stand, "RoofTrim", Vector3(length_m + 1.6, 0.9, 0.35), Vector3(0.0, roof_y - 0.1, roof_center_z + roof_depth * 0.5), fascia_mat, false)

		# Support columns along rear wall
		var col_count := maxi(4, int(length_m / 24.0))
		for ci in range(col_count + 1):
			var cx := lerpf(-length_m * 0.46, length_m * 0.46, float(ci) / float(col_count))
			_add_box(stand, "Column_%d" % ci, Vector3(0.55, roof_y, 0.55), Vector3(cx, roof_y * 0.5, -total_depth + 0.6), steel_mat, false)
	else:
		# Rear low press-box / upper concourse rail behind Tactical 3D camera (z >= 59.5m in world)
		_add_box(stand, "RearRail", Vector3(length_m, 1.1, 0.35), Vector3(0.0, top_y + 1.65, -total_depth + 0.4), steel_mat, false)

func _pick_spectator_color(rng: RandomNumberGenerator, zone_mode: int, world_x: float) -> Color:
	var roll := rng.randf()
	if zone_mode == 1:
		# Home End
		if roll < 0.78:
			return HOME_COLORS[rng.randi() % HOME_COLORS.size()]
		return NEUTRAL_COLORS[rng.randi() % NEUTRAL_COLORS.size()]
	elif zone_mode == 2:
		# Away End
		if roll < 0.78:
			return AWAY_COLORS[rng.randi() % AWAY_COLORS.size()]
		return NEUTRAL_COLORS[rng.randi() % NEUTRAL_COLORS.size()]
	else:
		# Sidelines: Home majority, small Away section toward eastern end (x > 34)
		var is_away_block := (world_x > 34.0)
		if is_away_block:
			if roll < 0.72:
				return AWAY_COLORS[rng.randi() % AWAY_COLORS.size()]
			return NEUTRAL_COLORS[rng.randi() % NEUTRAL_COLORS.size()]
		if roll < 0.70:
			return HOME_COLORS[rng.randi() % HOME_COLORS.size()]
		return NEUTRAL_COLORS[rng.randi() % NEUTRAL_COLORS.size()]

func _build_perimeter_boards(frame_mat: StandardMaterial3D) -> void:
	var boards_root := Node3D.new()
	boards_root.name = "PerimeterBoards"
	add_child(boards_root)

	var board_shader := Shader.new()
	board_shader.code = """shader_type spatial;
render_mode cull_back, diffuse_burley;

uniform float emission_strength = 0.08;
varying vec3 v_world_pos;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float along = abs(v_world_pos.x) > 54.0 ? v_world_pos.z : v_world_pos.x;
	float panel_idx = floor((along + 64.0) / 8.0);
	float m = mod(panel_idx, 4.0);
	vec3 col = vec3(0.08, 0.24, 0.56);
	if (m < 0.5) {
		col = vec3(0.08, 0.28, 0.62);
	} else if (m < 1.5) {
		col = vec3(0.11, 0.14, 0.20);
	} else if (m < 2.5) {
		col = vec3(0.84, 0.88, 0.94);
	} else {
		col = vec3(0.85, 0.64, 0.14);
	}
	float stripe = step(0.18, UV.y) * (1.0 - step(0.82, UV.y));
	vec3 final_col = mix(vec3(0.08, 0.10, 0.14), col, stripe);
	ALBEDO = final_col;
	EMISSION = final_col * emission_strength;
	ROUGHNESS = 0.55;
}
"""
	ad_board_mat = ShaderMaterial.new()
	ad_board_mat.shader = board_shader
	ad_board_mat.set_shader_parameter("emission_strength", 0.08)

	# Pitch-side advertising boards: 0.9m tall, 4.0m outside touchlines (|z|=38.0) and goal lines (|x|=56.5)
	_add_box(boards_root, "NorthBoard", Vector3(111.0, 0.9, 0.25), Vector3(0.0, 0.45, -38.0), ad_board_mat, false)
	_add_box(boards_root, "SouthBoard", Vector3(111.0, 0.9, 0.25), Vector3(0.0, 0.45, 38.0), ad_board_mat, false)
	_add_box(boards_root, "WestBoard", Vector3(0.25, 0.9, 73.0), Vector3(-56.5, 0.45, 0.0), ad_board_mat, false)
	_add_box(boards_root, "EastBoard", Vector3(0.25, 0.9, 73.0), Vector3(56.5, 0.45, 0.0), ad_board_mat, false)

	# Backing dark strips
	_add_box(boards_root, "NorthBack", Vector3(111.0, 0.9, 0.15), Vector3(0.0, 0.45, -38.18), frame_mat, false)
	_add_box(boards_root, "SouthBack", Vector3(111.0, 0.9, 0.15), Vector3(0.0, 0.45, 38.18), frame_mat, false)
	_add_box(boards_root, "WestBack", Vector3(0.15, 0.9, 73.0), Vector3(-56.68, 0.45, 0.0), frame_mat, false)
	_add_box(boards_root, "EastBack", Vector3(0.15, 0.9, 73.0), Vector3(56.68, 0.45, 0.0), frame_mat, false)

func _build_corner_flags() -> void:
	var flags_root := Node3D.new()
	flags_root.name = "CornerFlags"
	add_child(flags_root)

	var pole_mat := _make_mat(Color(0.95, 0.95, 0.90), 0.4, 0.0)
	var flag_mat := _make_mat(Color(1.0, 0.78, 0.12), 0.65, 0.0)
	flag_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var pole_mesh := CylinderMesh.new()
	pole_mesh.top_radius = 0.025
	pole_mesh.bottom_radius = 0.025
	pole_mesh.height = 1.5
	pole_mesh.radial_segments = 8
	pole_mesh.material = pole_mat

	var pennant_mesh := QuadMesh.new()
	pennant_mesh.size = Vector2(0.42, 0.28)
	pennant_mesh.material = flag_mat

	var corners := [
		Vector3(-52.5, 0.0, -34.0),
		Vector3(-52.5, 0.0, 34.0),
		Vector3(52.5, 0.0, -34.0),
		Vector3(52.5, 0.0, 34.0),
	]
	for idx in range(corners.size()):
		var c: Vector3 = corners[idx]
		var holder := Node3D.new()
		holder.name = "CornerFlag_%d" % idx
		holder.position = c
		flags_root.add_child(holder)

		var pole := MeshInstance3D.new()
		pole.mesh = pole_mesh
		pole.position = Vector3(0.0, 0.75, 0.0)
		pole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(pole)

		var pennant := MeshInstance3D.new()
		pennant.mesh = pennant_mesh
		pennant.position = Vector3(0.21, 1.34, 0.0)
		pennant.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(pennant)

func _build_floodlight_towers(steel_mat: StandardMaterial3D) -> void:
	var towers_root := Node3D.new()
	towers_root.name = "Floodlights"
	add_child(towers_root)

	var positions := [
		Vector3(-68.0, 0.0, -49.0),
		Vector3(68.0, 0.0, -49.0),
		Vector3(-68.0, 0.0, 49.0),
		Vector3(68.0, 0.0, 49.0),
	]

	for i in range(positions.size()):
		var t_pos: Vector3 = positions[i]
		var tower := Node3D.new()
		tower.name = "FloodlightTower_%d" % i
		tower.position = t_pos
		towers_root.add_child(tower)

		# Tapered concrete/steel base + mast
		_add_box(tower, "Base", Vector3(2.8, 3.0, 2.8), Vector3(0.0, 1.5, 0.0), steel_mat, false)
		var mast_mesh := CylinderMesh.new()
		mast_mesh.top_radius = 0.42
		mast_mesh.bottom_radius = 0.78
		mast_mesh.height = 31.0
		mast_mesh.radial_segments = 10
		mast_mesh.material = steel_mat
		var mast := MeshInstance3D.new()
		mast.name = "Mast"
		mast.mesh = mast_mesh
		mast.position = Vector3(0.0, 18.5, 0.0)
		mast.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		tower.add_child(mast)

		# Lamp head aimed at center pitch
		var head := Node3D.new()
		head.name = "LampHead"
		head.position = Vector3(0.0, 34.0, 0.0)
		tower.add_child(head)
		head.look_at_from_position(t_pos + Vector3(0.0, 34.0, 0.0), Vector3(0.0, 0.0, 0.0), Vector3.UP)

		_add_box(head, "Frame", Vector3(8.6, 4.2, 0.75), Vector3(0.0, 0.0, 0.35), steel_mat, false)

		var lamp_mat := StandardMaterial3D.new()
		lamp_mat.albedo_color = Color(0.84, 0.86, 0.90)
		lamp_mat.roughness = 0.25
		floodlight_lamp_mats.append(lamp_mat)

		_add_box(head, "LampPanel", Vector3(8.0, 3.6, 0.2), Vector3(0.0, 0.0, -0.05), lamp_mat, false)

		var spot := SpotLight3D.new()
		spot.name = "FloodSpot"
		spot.light_color = Color(0.95, 0.97, 1.0)
		spot.light_energy = 3.2
		spot.spot_range = 165.0
		spot.spot_angle = 52.0
		spot.spot_attenuation = 1.25
		spot.shadow_enabled = false
		spot.visible = false
		spot.position = Vector3(0.0, 0.0, -0.5)
		head.add_child(spot)
		floodlight_spots.append(spot)

func _build_crowd_multimesh(transforms: Array[Transform3D], colors: Array[Color]) -> void:
	spectator_count = transforms.size()
	if spectator_count == 0:
		return

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _build_spectator_mesh()
	mm.instance_count = spectator_count

	for i in range(spectator_count):
		mm.set_instance_transform(i, transforms[i])
		mm.set_instance_color(i, colors[i])

	var crowd_mat := ShaderMaterial.new()
	crowd_mat.shader = CROWD_SHADER

	crowd_multimesh_inst = MultiMeshInstance3D.new()
	crowd_multimesh_inst.name = "CrowdMultiMesh"
	crowd_multimesh_inst.multimesh = mm
	crowd_multimesh_inst.material_override = crowd_mat
	crowd_multimesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(crowd_multimesh_inst)

func _build_spectator_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Low-poly seated torso + shoulders (local y in [0.0, 0.70])
	_st_add_box(st, Vector3(0.0, 0.36, 0.0), Vector3(0.46, 0.68, 0.28))
	# Head (local y in [0.72, 1.04], shader tints skin/hair above y=0.72)
	_st_add_box(st, Vector3(0.0, 0.87, 0.02), Vector3(0.26, 0.29, 0.26))
	# Seated lap / knees (local y in [0.08, 0.26], facing +Z)
	_st_add_box(st, Vector3(0.0, 0.16, 0.20), Vector3(0.40, 0.18, 0.24))

	st.generate_normals()
	return st.commit()

func _st_add_box(st: SurfaceTool, center: Vector3, size: Vector3) -> void:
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
		[p001, p101, p111, p011], # +Z front
		[p100, p000, p010, p110], # -Z back
		[p101, p100, p110, p111], # +X right
		[p000, p001, p011, p010], # -X left
		[p011, p111, p110, p010], # +Y top
		[p000, p100, p101, p001], # -Y bottom
	]
	for f in faces:
		st.add_vertex(f[0])
		st.add_vertex(f[2])
		st.add_vertex(f[1])
		st.add_vertex(f[0])
		st.add_vertex(f[3])
		st.add_vertex(f[2])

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

func _make_mat(albedo: Color, rough: float, metallic: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = albedo
	mat.roughness = rough
	mat.metallic = metallic
	return mat
