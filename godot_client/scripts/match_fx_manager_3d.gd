extends Node3D
class_name MatchFXManager3D

signal ball_bounced_hard(pos_3d: Vector3, intensity: float)

const BALL_TRAIL_SHADER: Shader = preload("res://shaders/ball_trail.gdshader")
const GraphicsSettingsScript = preload("res://scripts/graphics_settings_3d.gd")

const TRAIL_MAX_POINTS: int = 12
const TRAIL_SPEED_MIN: float = 19.0
const TRAIL_SPEED_FULL: float = 30.0
const HARD_BOUNCE_VZ: float = -4.0
const ROOSTER_TAIL_SPEED_MIN: float = 11.0
const ROOSTER_TAIL_WETNESS_MIN: float = 0.45
const ROOSTER_TAIL_MAX_Z: float = 0.25
const BREATH_POOL_SIZE: int = 6

var home_net_mat: ShaderMaterial = null
var away_net_mat: ShaderMaterial = null

var home_impact_age: float = 10.0
var home_impact_strength: float = 0.0
var away_impact_age: float = 10.0
var away_impact_strength: float = 0.0

var goal_flash_team: int = -1
var goal_flash_timer: float = 0.0
var goal_flash_duration: float = 3.2
var last_match_progress: float = -1.0

var trail_mesh_inst: MeshInstance3D = null
var trail_mesh: ImmediateMesh = null
var trail_mat: ShaderMaterial = null
var trail_points: Array[Vector3] = []
var trail_opacity: float = 0.0

var prev_ball_pos: Vector3 = Vector3.ZERO
var prev_ball_vz: float = 0.0
var has_prev_ball_fx: bool = false
var last_playback_speed: float = 1.0
var rain_requested: bool = false
var current_wetness: float = 0.0
var is_night_cold: bool = false
var current_fx_level: int = 1
var current_rain_count: int = 2600
var current_splash_count: int = 460
var current_net_wind: float = 0.045
var current_net_sheen: float = 0.22
var bounce_cooldown: float = 0.0

var turf_pool: Array[GPUParticles3D] = []
var turf_cursor: int = 0
var chalk_pool: Array[GPUParticles3D] = []
var chalk_cursor: int = 0
var woodwork_fx: GPUParticles3D = null

var pyro_confetti_west: Array[GPUParticles3D] = []
var pyro_smoke_west: Array[GPUParticles3D] = []
var pyro_confetti_east: Array[GPUParticles3D] = []
var pyro_smoke_east: Array[GPUParticles3D] = []
var pyro_lights_west: Array[OmniLight3D] = []
var pyro_lights_east: Array[OmniLight3D] = []
var pyro_light_active_east: bool = false
var pyro_light_color: Color = Color(0.14, 0.56, 0.96)
var pyro_light_peak: float = 11.0

var rooster_tail_fx: GPUParticles3D = null
var rooster_tail_active: bool = false
var breath_pool: Array[GPUParticles3D] = []
var breath_slot_timers: Array[float] = []
var breath_active_count: int = 0

var rain_particles: GPUParticles3D = null
var splash_particles: GPUParticles3D = null

var soft_puff_tex: ImageTexture = null
var splash_ring_tex: ImageTexture = null
var rain_streak_tex: ImageTexture = null
var is_headless: bool = false

func _exit_tree() -> void:
	soft_puff_tex = null
	splash_ring_tex = null
	rain_streak_tex = null

func setup(home_goal: Node3D, away_goal: Node3D) -> void:
	is_headless = GraphicsSettingsScript.is_headless()
	soft_puff_tex = _create_radial_texture(64, false)
	splash_ring_tex = _create_radial_texture(64, true)
	rain_streak_tex = _create_streak_texture(8, 64)
	_setup_goal_net_materials(home_goal, away_goal)
	_setup_ball_trail()
	_setup_turf_and_chalk_pools()
	_setup_woodwork_fx()
	_setup_pyro_emitters()
	_setup_rain_rig()
	_setup_rooster_tail_fx()
	_setup_breath_plumes()
	reset_all(0)

func _setup_goal_net_materials(home_goal: Node3D, away_goal: Node3D) -> void:
	var net_names := ["BackNet", "TopNet", "SideNetL", "SideNetR"]
	if home_goal:
		home_net_mat = _duplicate_goal_net_material(home_goal, net_names)
	if away_goal:
		away_net_mat = _duplicate_goal_net_material(away_goal, net_names)
	_apply_net_atmosphere()

func _duplicate_goal_net_material(goal_node: Node3D, net_names: Array) -> ShaderMaterial:
	var mat: ShaderMaterial = null
	for nm in net_names:
		var mi := goal_node.get_node_or_null(str(nm)) as MeshInstance3D
		if not mi:
			continue
		if mat == null:
			var src := mi.get_active_material(0)
			if src is ShaderMaterial:
				mat = (src as ShaderMaterial).duplicate() as ShaderMaterial
		if mat:
			mi.material_override = mat
	return mat

func _setup_ball_trail() -> void:
	trail_mesh = ImmediateMesh.new()
	trail_mat = ShaderMaterial.new()
	trail_mat.shader = BALL_TRAIL_SHADER
	trail_mat.set_shader_parameter("trail_opacity", 0.55)

	trail_mesh_inst = MeshInstance3D.new()
	trail_mesh_inst.name = "BallTrailMesh"
	trail_mesh_inst.mesh = trail_mesh
	trail_mesh_inst.material_override = trail_mat
	trail_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	trail_mesh_inst.top_level = true
	add_child(trail_mesh_inst)

func _setup_turf_and_chalk_pools() -> void:
	# Pool of 4 turf/soil burst emitters
	var turf_mesh := BoxMesh.new()
	turf_mesh.size = Vector3(0.045, 0.13, 0.025)
	var turf_mat := StandardMaterial3D.new()
	turf_mat.vertex_color_use_as_albedo = true
	turf_mat.roughness = 0.88
	turf_mesh.material = turf_mat

	var turf_grad := Gradient.new()
	turf_grad.set_color(0, Color(0.14, 0.36, 0.10, 1.0))
	turf_grad.add_point(0.45, Color(0.24, 0.19, 0.10, 1.0))
	turf_grad.set_color(1, Color(0.18, 0.28, 0.10, 0.0))
	var turf_ramp := GradientTexture1D.new()
	turf_ramp.gradient = turf_grad

	for i in range(4):
		var gp := GPUParticles3D.new()
		gp.name = "TurfBurst_%d" % i
		gp.amount = 18
		gp.lifetime = 0.72
		gp.one_shot = true
		gp.explosiveness = 0.92
		gp.emitting = false
		gp.local_coords = false
		gp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		gp.draw_pass_1 = turf_mesh

		var pm := ParticleProcessMaterial.new()
		pm.direction = Vector3(0.0, 1.0, 0.0)
		pm.spread = 48.0
		pm.initial_velocity_min = 2.4
		pm.initial_velocity_max = 5.8
		pm.gravity = Vector3(0.0, -11.5, 0.0)
		pm.scale_min = 0.65
		pm.scale_max = 1.45
		pm.color_initial_ramp = turf_ramp
		pm.angular_velocity_min = -260.0
		pm.angular_velocity_max = 260.0
		gp.process_material = pm
		add_child(gp)
		turf_pool.append(gp)

	# Pool of 2 chalk dust puff emitters
	var chalk_mesh := QuadMesh.new()
	chalk_mesh.size = Vector2(0.55, 0.55)
	var chalk_mat := StandardMaterial3D.new()
	chalk_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	chalk_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	chalk_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	chalk_mat.vertex_color_use_as_albedo = true
	chalk_mat.albedo_texture = soft_puff_tex
	chalk_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	chalk_mesh.material = chalk_mat

	var chalk_grad := Gradient.new()
	chalk_grad.set_color(0, Color(0.96, 0.97, 0.98, 0.62))
	chalk_grad.set_color(1, Color(0.94, 0.96, 0.98, 0.0))
	var chalk_ramp := GradientTexture1D.new()
	chalk_ramp.gradient = chalk_grad

	for i in range(2):
		var cp := GPUParticles3D.new()
		cp.name = "ChalkPuff_%d" % i
		cp.amount = 10
		cp.lifetime = 0.58
		cp.one_shot = true
		cp.explosiveness = 0.88
		cp.emitting = false
		cp.local_coords = false
		cp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cp.draw_pass_1 = chalk_mesh

		var pm := ParticleProcessMaterial.new()
		pm.direction = Vector3(0.0, 1.0, 0.0)
		pm.spread = 65.0
		pm.initial_velocity_min = 0.7
		pm.initial_velocity_max = 2.0
		pm.gravity = Vector3(0.0, -0.8, 0.0)
		pm.damping_min = 1.6
		pm.damping_max = 2.8
		pm.scale_min = 0.6
		pm.scale_max = 1.65
		pm.color_ramp = chalk_ramp
		cp.process_material = pm
		add_child(cp)
		chalk_pool.append(cp)

func _setup_woodwork_fx() -> void:
	var spark_mesh := BoxMesh.new()
	spark_mesh.size = Vector3(0.045, 0.14, 0.045)
	var spark_mat := StandardMaterial3D.new()
	spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spark_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	spark_mat.vertex_color_use_as_albedo = true
	spark_mesh.material = spark_mat

	var grad := Gradient.new()
	grad.set_color(0, Color(1.0, 0.96, 0.78, 1.0))
	grad.set_color(1, Color(1.0, 0.68, 0.25, 0.0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = grad

	woodwork_fx = GPUParticles3D.new()
	woodwork_fx.name = "WoodworkSparks"
	woodwork_fx.amount = 22
	woodwork_fx.lifetime = 0.36
	woodwork_fx.one_shot = true
	woodwork_fx.explosiveness = 0.98
	woodwork_fx.emitting = false
	woodwork_fx.local_coords = false
	woodwork_fx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	woodwork_fx.draw_pass_1 = spark_mesh

	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0.0, 0.4, 0.0)
	pm.spread = 180.0
	pm.initial_velocity_min = 3.5
	pm.initial_velocity_max = 9.5
	pm.gravity = Vector3(0.0, -7.5, 0.0)
	pm.particle_flag_align_y = true
	pm.color_ramp = ramp
	woodwork_fx.process_material = pm
	add_child(woodwork_fx)

func _setup_pyro_emitters() -> void:
	var z_offsets := [-18.0, -6.0, 6.0, 18.0]

	var confetti_mesh := QuadMesh.new()
	confetti_mesh.size = Vector2(0.18, 0.08)
	var confetti_mat := StandardMaterial3D.new()
	confetti_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	confetti_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	confetti_mat.vertex_color_use_as_albedo = true
	confetti_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	confetti_mesh.material = confetti_mat

	var smoke_mesh := QuadMesh.new()
	smoke_mesh.size = Vector2(3.6, 3.6)
	var smoke_mat := StandardMaterial3D.new()
	smoke_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smoke_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smoke_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	smoke_mat.albedo_texture = soft_puff_tex
	smoke_mat.vertex_color_use_as_albedo = true
	smoke_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	smoke_mesh.material = smoke_mat

	for side_idx in range(2):
		var is_east := (side_idx == 1)
		var x_pos := 57.5 if is_east else -57.5
		var c_list := pyro_confetti_east if is_east else pyro_confetti_west
		var s_list := pyro_smoke_east if is_east else pyro_smoke_west
		var tag := "East" if is_east else "West"

		for i in range(z_offsets.size()):
			var z_pos: float = z_offsets[i]
			var conf := GPUParticles3D.new()
			conf.name = "PyroConfetti_%s_%d" % [tag, i]
			conf.position = Vector3(x_pos, 0.3, z_pos)
			conf.amount = 36
			conf.lifetime = 2.9
			conf.one_shot = true
			conf.explosiveness = 0.58
			conf.emitting = false
			conf.local_coords = false
			conf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			conf.draw_pass_1 = confetti_mesh

			var cpm := ParticleProcessMaterial.new()
			cpm.direction = Vector3(0.0, 1.0, 0.0)
			cpm.spread = 26.0
			cpm.initial_velocity_min = 9.5
			cpm.initial_velocity_max = 17.5
			cpm.gravity = Vector3(0.0, -5.8, 0.0)
			cpm.damping_min = 0.8
			cpm.damping_max = 1.6
			cpm.angular_velocity_min = -320.0
			cpm.angular_velocity_max = 320.0
			cpm.scale_min = 0.85
			cpm.scale_max = 1.45
			conf.process_material = cpm
			add_child(conf)
			c_list.append(conf)

			var smk := GPUParticles3D.new()
			smk.name = "PyroSmoke_%s_%d" % [tag, i]
			smk.position = Vector3(x_pos, 0.4, z_pos)
			smk.amount = 20
			smk.lifetime = 3.2
			smk.one_shot = true
			smk.explosiveness = 0.32
			smk.emitting = false
			smk.local_coords = false
			smk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			smk.draw_pass_1 = smoke_mesh

			var spm := ParticleProcessMaterial.new()
			spm.direction = Vector3(0.0, 1.0, 0.0)
			spm.spread = 22.0
			spm.initial_velocity_min = 4.2
			spm.initial_velocity_max = 7.8
			spm.gravity = Vector3(0.0, 0.45, 0.0)
			spm.damping_min = 1.1
			spm.damping_max = 1.9
			spm.scale_min = 0.75
			spm.scale_max = 1.85
			smk.process_material = spm
			add_child(smk)
			s_list.append(smk)

		# 2 shadowless dynamic OmniLight3D flashes behind each goal illuminating net, posts, keeper & wet turf
		var l_list := pyro_lights_east if is_east else pyro_lights_west
		var light_x := 55.2 if is_east else -55.2
		for lz in [-6.2, 6.2]:
			var omni := OmniLight3D.new()
			omni.name = "PyroLight_%s_%s" % [tag, "N" if lz < 0.0 else "S"]
			omni.position = Vector3(light_x, 2.8, lz)
			omni.omni_range = 44.0
			omni.omni_attenuation = 1.15
			omni.light_energy = 0.0
			omni.shadow_enabled = false
			omni.visible = false
			add_child(omni)
			l_list.append(omni)

func _setup_rooster_tail_fx() -> void:
	var spray_mesh := QuadMesh.new()
	spray_mesh.size = Vector2(0.28, 0.28)
	var spray_mat := StandardMaterial3D.new()
	spray_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spray_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	spray_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	spray_mat.albedo_texture = soft_puff_tex
	spray_mat.vertex_color_use_as_albedo = true
	spray_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	spray_mesh.material = spray_mat

	var s_grad := Gradient.new()
	s_grad.set_color(0, Color(0.86, 0.93, 1.0, 0.42))
	s_grad.add_point(0.4, Color(0.80, 0.89, 1.0, 0.22))
	s_grad.set_color(1, Color(0.76, 0.86, 0.98, 0.0))
	var s_ramp := GradientTexture1D.new()
	s_ramp.gradient = s_grad

	rooster_tail_fx = GPUParticles3D.new()
	rooster_tail_fx.name = "BallRoosterTail"
	rooster_tail_fx.amount = 56
	rooster_tail_fx.lifetime = 0.44
	rooster_tail_fx.emitting = false
	rooster_tail_fx.local_coords = false
	rooster_tail_fx.visibility_aabb = AABB(Vector3(-8.0, -2.0, -8.0), Vector3(16.0, 8.0, 16.0))
	rooster_tail_fx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rooster_tail_fx.draw_pass_1 = spray_mesh

	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.08
	pm.direction = Vector3(-1.0, 0.48, 0.0)
	pm.spread = 28.0
	pm.initial_velocity_min = 2.6
	pm.initial_velocity_max = 6.2
	pm.gravity = Vector3(0.0, -10.5, 0.0)
	pm.scale_min = 0.45
	pm.scale_max = 1.35
	pm.color_ramp = s_ramp
	rooster_tail_fx.process_material = pm
	add_child(rooster_tail_fx)

func _setup_breath_plumes() -> void:
	breath_pool.clear()
	breath_slot_timers.clear()
	breath_slot_timers.resize(22)
	for s in range(22):
		breath_slot_timers[s] = fposmod(float(s) * 0.73, 2.2)

	var puff_mesh := QuadMesh.new()
	puff_mesh.size = Vector2(0.30, 0.30)
	var puff_mat := StandardMaterial3D.new()
	puff_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	puff_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	puff_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	puff_mat.albedo_texture = soft_puff_tex
	puff_mat.vertex_color_use_as_albedo = true
	puff_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	puff_mesh.material = puff_mat

	var b_grad := Gradient.new()
	b_grad.set_color(0, Color(0.92, 0.96, 1.0, 0.24))
	b_grad.add_point(0.5, Color(0.90, 0.94, 1.0, 0.14))
	b_grad.set_color(1, Color(0.90, 0.94, 1.0, 0.0))
	var b_ramp := GradientTexture1D.new()
	b_ramp.gradient = b_grad

	for i in range(BREATH_POOL_SIZE):
		var bp := GPUParticles3D.new()
		bp.name = "BreathPlume_%d" % i
		bp.amount = 6
		bp.lifetime = 0.95
		bp.one_shot = true
		bp.explosiveness = 0.28
		bp.emitting = false
		bp.local_coords = false
		bp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bp.draw_pass_1 = puff_mesh

		var pm := ParticleProcessMaterial.new()
		pm.direction = Vector3(0.0, 0.35, 1.0)
		pm.spread = 22.0
		pm.initial_velocity_min = 0.45
		pm.initial_velocity_max = 0.95
		pm.gravity = Vector3(0.0, 0.55, 0.0)
		pm.damping_min = 0.65
		pm.damping_max = 1.15
		pm.scale_min = 0.55
		pm.scale_max = 1.35
		pm.color_ramp = b_ramp
		bp.process_material = pm
		add_child(bp)
		breath_pool.append(bp)

func _setup_rain_rig() -> void:
	# Crossed dual-quad mesh guarantees rain streaks remain crisp from every camera angle
	var rain_mesh := _build_crossed_rain_quad(0.014, 1.55)
	var rain_mat := StandardMaterial3D.new()
	rain_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rain_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rain_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	rain_mat.albedo_texture = rain_streak_tex
	rain_mat.albedo_color = Color(0.76, 0.86, 1.0, 0.20)
	rain_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	rain_mesh.surface_set_material(0, rain_mat)

	rain_particles = GPUParticles3D.new()
	rain_particles.name = "RainStreaks"
	rain_particles.amount = current_rain_count
	rain_particles.lifetime = 1.15
	rain_particles.preprocess = 0.5
	rain_particles.emitting = false
	rain_particles.local_coords = false
	rain_particles.visibility_aabb = AABB(Vector3(-40.0, -24.0, -40.0), Vector3(80.0, 48.0, 80.0))
	rain_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rain_particles.rotation = Vector3(0.04, 0.0, 0.11)
	rain_particles.draw_pass_1 = rain_mesh

	var rpm := ParticleProcessMaterial.new()
	rpm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	rpm.emission_box_extents = Vector3(27.5, 13.0, 27.5)
	rpm.direction = Vector3(0.0, -1.0, 0.0)
	rpm.spread = 2.0
	rpm.initial_velocity_min = 21.0
	rpm.initial_velocity_max = 26.0
	rpm.gravity = Vector3(0.0, -4.0, 0.0)
	rain_particles.process_material = rpm
	add_child(rain_particles)

	# Turf rain splash ripples near ground level (y = 0.04)
	var splash_mesh := QuadMesh.new()
	splash_mesh.size = Vector2(0.18, 0.18)
	splash_mesh.orientation = QuadMesh.FACE_Y
	var splash_mat := StandardMaterial3D.new()
	splash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	splash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	splash_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	splash_mat.albedo_texture = splash_ring_tex
	splash_mat.vertex_color_use_as_albedo = true
	splash_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	splash_mesh.material = splash_mat

	var s_grad := Gradient.new()
	s_grad.set_color(0, Color(0.78, 0.88, 0.98, 0.18))
	s_grad.set_color(1, Color(0.78, 0.88, 0.98, 0.0))
	var s_ramp := GradientTexture1D.new()
	s_ramp.gradient = s_grad

	splash_particles = GPUParticles3D.new()
	splash_particles.name = "RainSplashes"
	splash_particles.amount = current_splash_count
	splash_particles.lifetime = 0.32
	splash_particles.emitting = false
	splash_particles.local_coords = false
	splash_particles.visibility_aabb = AABB(Vector3(-32.0, -2.0, -32.0), Vector3(64.0, 4.0, 64.0))
	splash_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	splash_particles.draw_pass_1 = splash_mesh

	var spm := ParticleProcessMaterial.new()
	spm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	spm.emission_box_extents = Vector3(24.0, 0.02, 24.0)
	spm.direction = Vector3(0.0, 1.0, 0.0)
	spm.initial_velocity_min = 0.05
	spm.initial_velocity_max = 0.12
	spm.gravity = Vector3.ZERO
	spm.scale_min = 0.65
	spm.scale_max = 1.45
	spm.color_ramp = s_ramp
	splash_particles.process_material = spm
	add_child(splash_particles)

func _build_crossed_rain_quad(w: float, h: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw := w * 0.5
	var hh := h * 0.5
	# Quad along X
	st.set_uv(Vector2(0, 1)); st.add_vertex(Vector3(-hw, -hh, 0.0))
	st.set_uv(Vector2(1, 1)); st.add_vertex(Vector3(hw, -hh, 0.0))
	st.set_uv(Vector2(1, 0)); st.add_vertex(Vector3(hw, hh, 0.0))
	st.set_uv(Vector2(0, 1)); st.add_vertex(Vector3(-hw, -hh, 0.0))
	st.set_uv(Vector2(1, 0)); st.add_vertex(Vector3(hw, hh, 0.0))
	st.set_uv(Vector2(0, 0)); st.add_vertex(Vector3(-hw, hh, 0.0))
	# Quad along Z
	st.set_uv(Vector2(0, 1)); st.add_vertex(Vector3(0.0, -hh, -hw))
	st.set_uv(Vector2(1, 1)); st.add_vertex(Vector3(0.0, -hh, hw))
	st.set_uv(Vector2(1, 0)); st.add_vertex(Vector3(0.0, hh, hw))
	st.set_uv(Vector2(0, 1)); st.add_vertex(Vector3(0.0, -hh, -hw))
	st.set_uv(Vector2(1, 0)); st.add_vertex(Vector3(0.0, hh, hw))
	st.set_uv(Vector2(0, 0)); st.add_vertex(Vector3(0.0, hh, -hw))
	st.generate_normals()
	return st.commit()

func _create_streak_texture(w: int, h: int) -> ImageTexture:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in range(h):
		var v := float(y) / float(h - 1)
		var vert := sin(v * PI)
		vert = vert * vert
		for x in range(w):
			var u := (float(x) / float(w - 1)) * 2.0 - 1.0
			var horiz := clampf(1.0 - absf(u), 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, vert * horiz))
	return ImageTexture.create_from_image(img)

func _create_radial_texture(size: int, is_ring: bool) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var inv := 1.0 / float(size - 1)
	for y in range(size):
		for x in range(size):
			var u := (float(x) * inv) * 2.0 - 1.0
			var v := (float(y) * inv) * 2.0 - 1.0
			var r := sqrt(u * u + v * v)
			var a := 0.0
			if is_ring:
				a = exp(-absf(r - 0.55) * 6.0) * (1.0 - smoothstep(0.75, 1.0, r)) * 0.65
			else:
				a = (1.0 - smoothstep(0.08, 1.0, r))
				a *= a
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, clampf(a, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)

func apply_quality_config(cfg: Dictionary) -> void:
	current_fx_level = int(cfg.get("fx_level", 1))
	var new_rain := int(cfg.get("rain_count", 2600))
	var new_splash := int(cfg.get("splash_count", 460))

	if new_rain != current_rain_count and rain_particles:
		current_rain_count = new_rain
		rain_particles.amount = current_rain_count
	if new_splash != current_splash_count and splash_particles:
		current_splash_count = new_splash
		splash_particles.amount = current_splash_count

	var turf_amt := 18 if current_fx_level >= 1 else 10
	for gp in turf_pool:
		if gp.amount != turf_amt:
			gp.amount = turf_amt
	var conf_amt := 36 if current_fx_level >= 1 else 18
	var smk_amt := 20 if current_fx_level >= 1 else 10
	for c in pyro_confetti_west:
		if c.amount != conf_amt:
			c.amount = conf_amt
	for c in pyro_confetti_east:
		if c.amount != conf_amt:
			c.amount = conf_amt
	for s in pyro_smoke_west:
		if s.amount != smk_amt:
			s.amount = smk_amt
	for s in pyro_smoke_east:
		if s.amount != smk_amt:
			s.amount = smk_amt
	if rooster_tail_fx:
		var r_amt := 24 if current_fx_level == 0 else (56 if current_rain_count <= 2600 else 72)
		if rooster_tail_fx.amount != r_amt:
			rooster_tail_fx.amount = r_amt

func set_weather_atmosphere(
	rain_active: bool,
	net_wind: float,
	net_sheen: float,
	wetness: float = -1.0,
	night_cold: bool = false
) -> void:
	rain_requested = rain_active
	current_net_wind = net_wind
	current_net_sheen = net_sheen
	if wetness >= 0.0:
		current_wetness = clampf(wetness, 0.0, 1.0)
	else:
		current_wetness = 0.85 if rain_active else 0.0
	is_night_cold = night_cold or rain_active
	_apply_net_atmosphere()
	_sync_rain_emitting()

func _apply_net_atmosphere() -> void:
	for mat in [home_net_mat, away_net_mat]:
		if mat:
			mat.set_shader_parameter("net_wind", current_net_wind)
			mat.set_shader_parameter("ambient_sheen", current_net_sheen)

func _sync_rain_emitting() -> void:
	var allow := rain_requested and (last_playback_speed <= 4.0) and (not is_headless)
	if rain_particles:
		rain_particles.emitting = allow
	if splash_particles:
		splash_particles.emitting = allow

func _process(delta: float) -> void:
	if bounce_cooldown > 0.0:
		bounce_cooldown = maxf(0.0, bounce_cooldown - delta)

	if home_impact_strength > 0.001:
		home_impact_age += delta
		if home_impact_age > 3.8:
			home_impact_strength = 0.0
		if home_net_mat:
			home_net_mat.set_shader_parameter("impact_age", home_impact_age)
			home_net_mat.set_shader_parameter("impact_strength", home_impact_strength)

	if away_impact_strength > 0.001:
		away_impact_age += delta
		if away_impact_age > 3.8:
			away_impact_strength = 0.0
		if away_net_mat:
			away_net_mat.set_shader_parameter("impact_age", away_impact_age)
			away_net_mat.set_shader_parameter("impact_strength", away_impact_strength)

	if goal_flash_timer > 0.0:
		goal_flash_timer = maxf(0.0, goal_flash_timer - delta)
		var elapsed := goal_flash_duration - goal_flash_timer
		var env := clampf(goal_flash_timer / 0.90, 0.0, 1.0)
		var pulse := 0.55 + 0.45 * sin(elapsed * 14.0)
		RenderingServer.global_shader_parameter_set("goal_flash_strength", env * pulse)
		var light_flicker := 0.62 + 0.38 * (0.65 * sin(elapsed * 17.0) + 0.35 * sin(elapsed * 31.0))
		var target_lights := pyro_lights_east if pyro_light_active_east else pyro_lights_west
		for omni in target_lights:
			if omni:
				omni.visible = not is_headless
				omni.light_color = pyro_light_color
				omni.light_energy = pyro_light_peak * env * clampf(light_flicker, 0.25, 1.15)
		if goal_flash_timer <= 0.0:
			goal_flash_team = -1
			RenderingServer.global_shader_parameter_set("goal_flash_team", -1)
			RenderingServer.global_shader_parameter_set("goal_flash_strength", 0.0)
			_turn_off_pyro_lights()

func reset_all(target_tick: int = 0) -> void:
	home_impact_age = 10.0
	home_impact_strength = 0.0
	away_impact_age = 10.0
	away_impact_strength = 0.0
	if home_net_mat:
		home_net_mat.set_shader_parameter("impact_age", 10.0)
		home_net_mat.set_shader_parameter("impact_strength", 0.0)
	if away_net_mat:
		away_net_mat.set_shader_parameter("impact_age", 10.0)
		away_net_mat.set_shader_parameter("impact_strength", 0.0)

	goal_flash_team = -1
	goal_flash_timer = 0.0
	RenderingServer.global_shader_parameter_set("goal_flash_team", -1)
	RenderingServer.global_shader_parameter_set("goal_flash_strength", 0.0)
	update_match_progress(target_tick)

	trail_points.clear()
	trail_opacity = 0.0
	if trail_mesh:
		trail_mesh.clear_surfaces()
	has_prev_ball_fx = false
	prev_ball_vz = 0.0

	for gp in turf_pool:
		gp.emitting = false
	for cp in chalk_pool:
		cp.emitting = false
	if woodwork_fx:
		woodwork_fx.emitting = false
	for c in pyro_confetti_west:
		c.emitting = false
	for c in pyro_confetti_east:
		c.emitting = false
	for s in pyro_smoke_west:
		s.emitting = false
	for s in pyro_smoke_east:
		s.emitting = false
	_turn_off_pyro_lights()
	rooster_tail_active = false
	if rooster_tail_fx:
		rooster_tail_fx.emitting = false
	breath_active_count = 0
	for bp in breath_pool:
		bp.emitting = false

func _turn_off_pyro_lights() -> void:
	for omni in pyro_lights_west:
		if omni:
			omni.light_energy = 0.0
			omni.visible = false
	for omni in pyro_lights_east:
		if omni:
			omni.light_energy = 0.0
			omni.visible = false

func is_pyro_light_active(is_away_goal: bool) -> bool:
	var target_lights := pyro_lights_east if is_away_goal else pyro_lights_west
	return (not target_lights.is_empty()) and goal_flash_timer > 0.0 and (pyro_light_active_east == is_away_goal)

func get_pyro_light_energy(is_away_goal: bool) -> float:
	var target_lights := pyro_lights_east if is_away_goal else pyro_lights_west
	if target_lights.is_empty() or target_lights[0] == null:
		return 0.0
	return target_lights[0].light_energy

func is_rooster_tail_active() -> bool:
	return rooster_tail_active

func get_breath_active_count() -> int:
	return breath_active_count

func update_match_progress(tick: int, p_total_frames: int = 0) -> void:
	var prog := clampf(float(tick) / float(p_total_frames), 0.0, 1.0) if p_total_frames > 0 else 0.0
	if absf(prog - last_match_progress) >= 0.002 or last_match_progress < 0.0:
		last_match_progress = prog
		RenderingServer.global_shader_parameter_set("match_progress", prog)

func get_trail_point_count() -> int:
	return trail_points.size()

func get_trail_opacity() -> float:
	return trail_opacity

func get_net_impact_strength(is_away_goal: bool) -> float:
	return away_impact_strength if is_away_goal else home_impact_strength

func update_ball_and_rain(
	p_tick: int,
	p_ball_3d: Vector3,
	p_ball_sim: Vector3,
	p_ball_speed: float,
	p_playback_speed: float,
	p_is_playing: bool,
	p_discontinuous: bool,
	p_ball_teleported: bool,
	p_camera: Camera3D,
	p_cam_look: Vector3,
	p_total_frames: int = 0
) -> void:
	update_match_progress(p_tick, p_total_frames)
	last_playback_speed = p_playback_speed
	_sync_rain_emitting()

	# Position rain volume around active camera look target
	if rain_particles and rain_particles.emitting and p_camera:
		var focus_xz := Vector3(
			clampf(p_cam_look.x, -55.0, 55.0),
			0.0,
			clampf(p_cam_look.z, -35.0, 35.0)
		)
		rain_particles.global_position = focus_xz + Vector3(0.0, 13.0, 0.0)
		if splash_particles:
			splash_particles.global_position = focus_xz + Vector3(0.0, 0.04, 0.0)

	if p_discontinuous or p_ball_teleported:
		trail_points.clear()
		trail_opacity = 0.0
		if trail_mesh:
			trail_mesh.clear_surfaces()
		has_prev_ball_fx = false
		prev_ball_vz = 0.0
		rooster_tail_active = false
		if rooster_tail_fx:
			rooster_tail_fx.emitting = false
		return

	# Wet-turf ball water rooster-tail spray (> 11 m/s on wet grass)
	var prev_xz_delta := Vector3(p_ball_sim.x - prev_ball_pos.x, 0.0, -(p_ball_sim.y - prev_ball_pos.y))
	var want_rooster := (
		current_wetness > ROOSTER_TAIL_WETNESS_MIN
		and p_ball_sim.z < ROOSTER_TAIL_MAX_Z
		and p_ball_speed > ROOSTER_TAIL_SPEED_MIN
		and p_is_playing
		and p_playback_speed <= 4.0
	)
	rooster_tail_active = want_rooster
	if rooster_tail_fx:
		if want_rooster and not is_headless:
			var vel_dir := prev_xz_delta.normalized() if (has_prev_ball_fx and prev_xz_delta.length_squared() > 0.0001) else Vector3.RIGHT
			rooster_tail_fx.global_position = Vector3(p_ball_3d.x, 0.05, p_ball_3d.z) - vel_dir * 0.08
			var pm := rooster_tail_fx.process_material as ParticleProcessMaterial
			if pm:
				var back_dir := (-vel_dir + Vector3(0.0, 0.45, 0.0)).normalized()
				pm.direction = back_dir
				pm.initial_velocity_min = clampf(p_ball_speed * 0.18, 2.0, 5.2)
				pm.initial_velocity_max = clampf(p_ball_speed * 0.34, 3.8, 9.0)
			rooster_tail_fx.emitting = true
		else:
			rooster_tail_fx.emitting = false

	# Hard bounce detection (turf & chalk dust puff)
	var dt := clampf(get_process_delta_time(), 0.001, 0.1)
	if has_prev_ball_fx and p_is_playing and p_playback_speed <= 4.0:
		var sim_dt := maxf(dt * p_playback_speed, 0.005)
		var est_vz := (p_ball_sim.z - prev_ball_pos.z) / sim_dt
		if prev_ball_vz <= HARD_BOUNCE_VZ and p_ball_sim.z <= 0.14 and bounce_cooldown <= 0.0:
			trigger_turf_burst(Vector3(p_ball_3d.x, 0.04, p_ball_3d.z), 0.75)
			emit_signal("ball_bounced_hard", Vector3(p_ball_3d.x, 0.0, p_ball_3d.z), clampf(absf(prev_ball_vz) / 10.0, 0.5, 1.2))
			if _is_near_pitch_line(p_ball_3d.x, p_ball_3d.z, 0.8):
				trigger_chalk_puff(Vector3(p_ball_3d.x, 0.05, p_ball_3d.z))
			bounce_cooldown = 0.14
		elif p_ball_speed > 8.5 and prev_ball_pos.z > 0.20 and p_ball_sim.z <= 0.08 and bounce_cooldown <= 0.0:
			if _is_near_pitch_line(p_ball_3d.x, p_ball_3d.z, 0.8):
				trigger_chalk_puff(Vector3(p_ball_3d.x, 0.05, p_ball_3d.z))
				bounce_cooldown = 0.14
		prev_ball_vz = lerpf(prev_ball_vz, est_vz, 0.65)
	elif not has_prev_ball_fx:
		prev_ball_vz = 0.0

	prev_ball_pos = p_ball_sim
	has_prev_ball_fx = true

	# Velocity ribbon trail: strictly gated on > 19.0 m/s and playback_speed <= 4.0
	if p_playback_speed > 4.0:
		trail_points.clear()
		trail_opacity = 0.0
		if trail_mesh:
			trail_mesh.clear_surfaces()
		return

	if p_is_playing:
		if trail_points.is_empty() or trail_points[0].distance_squared_to(p_ball_3d) > 0.0025:
			trail_points.push_front(p_ball_3d)
			if trail_points.size() > TRAIL_MAX_POINTS:
				trail_points.resize(TRAIL_MAX_POINTS)

	var target_alpha := clampf((p_ball_speed - TRAIL_SPEED_MIN) / (TRAIL_SPEED_FULL - TRAIL_SPEED_MIN), 0.0, 1.0) * 0.58
	if target_alpha > trail_opacity:
		trail_opacity = lerpf(trail_opacity, target_alpha, 1.0 - exp(-22.0 * dt))
	else:
		trail_opacity = lerpf(trail_opacity, target_alpha, 1.0 - exp(-10.0 * dt))
	if trail_opacity < 0.015 and target_alpha <= 0.001:
		trail_opacity = 0.0

	_rebuild_trail_mesh(p_camera)

func _rebuild_trail_mesh(camera: Camera3D) -> void:
	if not trail_mesh:
		return
	trail_mesh.clear_surfaces()
	if trail_opacity <= 0.01 or trail_points.size() < 2:
		return

	if trail_mat:
		trail_mat.set_shader_parameter("trail_opacity", trail_opacity)

	var cam_pos := camera.global_position if camera else Vector3(0.0, 22.0, 38.0)
	var count := trail_points.size()
	trail_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in range(count):
		var pt := trail_points[i]
		var t_head := 1.0 - float(i) / float(count - 1)
		var tangent := Vector3.RIGHT
		if i == 0:
			tangent = trail_points[0] - trail_points[1]
		elif i == count - 1:
			tangent = trail_points[count - 2] - trail_points[count - 1]
		else:
			tangent = trail_points[i - 1] - trail_points[i + 1]
		if tangent.length_squared() < 0.0001:
			tangent = Vector3.RIGHT
		else:
			tangent = tangent.normalized()

		var to_cam := cam_pos - pt
		if to_cam.length_squared() < 0.0001:
			to_cam = Vector3.UP
		var side := tangent.cross(to_cam.normalized())
		if side.length_squared() < 0.0001:
			side = Vector3.UP
		else:
			side = side.normalized()

		var half_w := lerpf(0.018, 0.145, t_head)
		trail_mesh.surface_set_uv(Vector2(t_head, 0.0))
		trail_mesh.surface_add_vertex(pt - side * half_w)
		trail_mesh.surface_set_uv(Vector2(t_head, 1.0))
		trail_mesh.surface_add_vertex(pt + side * half_w)
	trail_mesh.surface_end()

func trigger_net_impact(is_away_goal: bool, world_pos: Vector3, world_dir: Vector3, strength: float) -> void:
	var dir_n := world_dir.normalized() if world_dir.length_squared() > 0.0001 else Vector3(1.0 if is_away_goal else -1.0, 0.0, 0.0)
	var clamped_s := clampf(strength, 0.0, 1.2)
	if is_away_goal:
		away_impact_age = 0.0
		away_impact_strength = clamped_s
		if away_net_mat:
			away_net_mat.set_shader_parameter("impact_pos_world", world_pos)
			away_net_mat.set_shader_parameter("impact_dir_world", dir_n)
			away_net_mat.set_shader_parameter("impact_age", 0.0)
			away_net_mat.set_shader_parameter("impact_strength", clamped_s)
	else:
		home_impact_age = 0.0
		home_impact_strength = clamped_s
		if home_net_mat:
			home_net_mat.set_shader_parameter("impact_pos_world", world_pos)
			home_net_mat.set_shader_parameter("impact_dir_world", dir_n)
			home_net_mat.set_shader_parameter("impact_age", 0.0)
			home_net_mat.set_shader_parameter("impact_strength", clamped_s)

func trigger_turf_burst(world_pos: Vector3, _intensity: float = 1.0) -> void:
	if is_headless or turf_pool.is_empty():
		return
	var gp := turf_pool[turf_cursor % turf_pool.size()]
	turf_cursor += 1
	gp.global_position = Vector3(world_pos.x, maxf(0.03, world_pos.y), world_pos.z)
	gp.restart()
	gp.emitting = true

func trigger_chalk_puff(world_pos: Vector3) -> void:
	if is_headless or chalk_pool.is_empty():
		return
	var cp := chalk_pool[chalk_cursor % chalk_pool.size()]
	chalk_cursor += 1
	cp.global_position = Vector3(world_pos.x, 0.05, world_pos.z)
	cp.restart()
	cp.emitting = true

func trigger_woodwork_hit(world_pos: Vector3) -> void:
	if is_headless or not woodwork_fx:
		return
	woodwork_fx.global_position = world_pos
	woodwork_fx.restart()
	woodwork_fx.emitting = true

func update_cold_breath(
	dt: float,
	player_nodes: Array,
	active_cam: Camera3D,
	p_play_state: int,
	p_playback_speed: float,
	p_is_playing: bool,
	p_discontinuous: bool
) -> void:
	if p_discontinuous or not is_night_cold or not p_is_playing or p_playback_speed > 2.0 or current_fx_level < 1:
		breath_active_count = 0
		for bp in breath_pool:
			bp.emitting = false
		return

	var cam_pos := active_cam.global_position if active_cam else Vector3(0.0, 22.0, 38.0)
	var is_celeb_state := (p_play_state == 5)

	# Collect eligible players (slow/catching breath or celebrating) sorted by distance to camera
	var candidates: Array[Dictionary] = []
	for i in range(player_nodes.size()):
		var pn: Node3D = player_nodes[i]
		if pn == null:
			continue
		var spd := float(pn.get("smoothed_speed")) if "smoothed_speed" in pn else 0.0
		var act: StringName = pn.get("active_action") if "active_action" in pn else &""
		if spd < 3.5 or is_celeb_state or act == &"Celebrate":
			candidates.append({
				"slot": i,
				"node": pn,
				"dist_sq": pn.global_position.distance_squared_to(cam_pos),
			})
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["dist_sq"]) < float(b["dist_sq"])
	)

	var take := mini(BREATH_POOL_SIZE, candidates.size())
	breath_active_count = take
	for k in range(take):
		var c := candidates[k]
		var slot: int = int(c["slot"])
		var pn: Node3D = c["node"]
		breath_slot_timers[slot] = breath_slot_timers[slot] - dt * p_playback_speed
		if breath_slot_timers[slot] <= 0.0:
			breath_slot_timers[slot] = 1.85 + fposmod(float(slot) * 0.37, 0.85)
			if not is_headless and k < breath_pool.size():
				var h_scale := float(pn.get("height_scale")) if "height_scale" in pn else 1.0
				var fwd := -pn.global_transform.basis.z
				var bp := breath_pool[k]
				bp.global_position = pn.global_position + Vector3(0.0, 1.56 * h_scale, 0.0) + fwd * 0.14
				var pm := bp.process_material as ParticleProcessMaterial
				if pm:
					pm.direction = (fwd * 0.72 + Vector3(0.0, 0.42, 0.0)).normalized()
				bp.restart()
				bp.emitting = true

func trigger_goal_pyro(is_away_goal: bool, is_home_scoring_team: bool) -> void:
	goal_flash_team = 0 if is_home_scoring_team else 1
	goal_flash_timer = goal_flash_duration
	pyro_light_active_east = is_away_goal
	pyro_light_color = Color(0.14, 0.56, 0.96) if is_home_scoring_team else Color(0.92, 0.22, 0.22)
	pyro_light_peak = 20.0 if is_night_cold else 7.5
	RenderingServer.global_shader_parameter_set("goal_flash_team", goal_flash_team)
	RenderingServer.global_shader_parameter_set("goal_flash_strength", 1.0)

	# Immediately prime the two goal-end pyro lights
	_turn_off_pyro_lights()
	var target_lights := pyro_lights_east if is_away_goal else pyro_lights_west
	for omni in target_lights:
		if omni:
			omni.light_color = pyro_light_color
			omni.light_energy = pyro_light_peak
			omni.visible = not is_headless

	if is_headless:
		return

	var c_list := pyro_confetti_east if is_away_goal else pyro_confetti_west
	var s_list := pyro_smoke_east if is_away_goal else pyro_smoke_west

	var primary := Color(0.14, 0.56, 0.96, 1.0) if is_home_scoring_team else Color(0.92, 0.22, 0.22, 1.0)
	var accent := Color(0.95, 0.97, 1.0, 1.0) if is_home_scoring_team else Color(1.0, 0.82, 0.24, 1.0)

	var c_grad := Gradient.new()
	c_grad.set_color(0, primary)
	c_grad.add_point(0.5, accent)
	c_grad.set_color(1, primary)
	var c_ramp := GradientTexture1D.new()
	c_ramp.gradient = c_grad

	var s_grad := Gradient.new()
	s_grad.set_color(0, Color(primary.r, primary.g, primary.b, 0.34))
	s_grad.add_point(0.45, Color(lerpf(primary.r, 0.9, 0.45), lerpf(primary.g, 0.9, 0.45), lerpf(primary.b, 0.9, 0.45), 0.22))
	s_grad.set_color(1, Color(0.85, 0.88, 0.92, 0.0))
	var s_ramp := GradientTexture1D.new()
	s_ramp.gradient = s_grad

	for conf in c_list:
		var pm := conf.process_material as ParticleProcessMaterial
		if pm:
			pm.color_initial_ramp = c_ramp
		conf.restart()
		conf.emitting = true

	for smk in s_list:
		var spm := smk.process_material as ParticleProcessMaterial
		if spm:
			spm.color_ramp = s_ramp
		smk.restart()
		smk.emitting = true

static func _is_near_pitch_line(x: float, z: float, tol: float) -> bool:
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
	var center_r := sqrt(x * x + z * z)
	if absf(center_r - 9.15) <= tol:
		return true
	return false
