extends Node3D
class_name WeatherLightingController

signal weather_changed(preset: int, preset_name: String, wetness: float)

enum WeatherPreset {
	CRISP_DAYLIGHT = 0,
	GOLDEN_HOUR = 1,
	OVERCAST = 2,
	FLOODLIT_NIGHT = 3,
	NIGHT_RAIN = 4,
}

const PRESET_NAMES: Array[String] = [
	"Crisp Daylight",
	"Golden Hour",
	"Overcast",
	"Floodlit Night",
	"Night Rain",
]

const PRESET_SHORT_LABELS: Array[String] = [
	"N Day",
	"N Gold",
	"N Over",
	"N Night",
	"N Rain",
]

const CONE_SHADER: Shader = preload("res://shaders/floodlight_cone.gdshader")
const GraphicsSettingsScript = preload("res://scripts/graphics_settings_3d.gd")

const TOWER_POSITIONS: Array[Vector3] = [
	Vector3(-84.7, 41.0, -64.7),
	Vector3(84.7, 41.0, -64.7),
	Vector3(-84.7, 41.0, 64.7),
	Vector3(84.7, 41.0, 64.7),
]

const PRESET_PARAMS: Dictionary = {
	WeatherPreset.CRISP_DAYLIGHT: {
		"sun_pitch_deg": -48.0,
		"sun_yaw_deg": 32.0,
		"sun_color": Color(1.0, 0.97, 0.92),
		"sun_energy": 1.45,
		"shadow_opacity": 0.78,
		"shadow_blur": 1.4,
		"sky_top": Color(0.16, 0.44, 0.80),
		"sky_horizon": Color(0.68, 0.80, 0.92),
		"ground_bottom": Color(0.09, 0.12, 0.15),
		"ground_horizon": Color(0.32, 0.39, 0.44),
		"sky_curve": 0.15,
		"sun_angle_max": 12.0,
		"ambient_color": Color(0.88, 0.94, 1.0),
		"ambient_energy": 0.48,
		"exposure": 0.96,
		"tonemap_white": 1.20,
		"glow_enabled": true,
		"glow_intensity": 0.22,
		"glow_bloom": 0.04,
		"glow_threshold": 1.35,
		"fog_enabled": true,
		"fog_color": Color(0.66, 0.78, 0.90),
		"fog_density": 0.0011,
		"fog_aerial": 0.35,
		"vol_fog_allowed": false,
		"vol_fog_density": 0.0,
		"vol_fog_color": Color(0.8, 0.86, 0.95),
		"floodlight_power": 0.0,
		"evening_look": false,
		"cone_intensity": 0.0,
		"cone_color": Color(1.0, 0.96, 0.88),
		"wetness": 0.0,
		"net_wind": 0.045,
		"net_sheen": 0.22,
		"rain_active": false,
		"is_night": false,
		"cloud_cover": 0.24,
		"golden_factor": 0.0,
		"flare_tint": Color(1.0, 0.96, 0.88),
	},
	WeatherPreset.GOLDEN_HOUR: {
		"sun_pitch_deg": -24.0,
		"sun_yaw_deg": 148.0,
		"sun_color": Color(1.0, 0.80, 0.54),
		"sun_energy": 1.72,
		"shadow_opacity": 0.80,
		"shadow_blur": 1.5,
		"sky_top": Color(0.18, 0.28, 0.56),
		"sky_horizon": Color(0.96, 0.65, 0.38),
		"ground_bottom": Color(0.08, 0.08, 0.12),
		"ground_horizon": Color(0.46, 0.33, 0.26),
		"sky_curve": 0.18,
		"sun_angle_max": 28.0,
		"ambient_color": Color(0.54, 0.62, 0.88),
		"ambient_energy": 0.48,
		"exposure": 1.02,
		"tonemap_white": 1.22,
		"glow_enabled": true,
		"glow_intensity": 0.32,
		"glow_bloom": 0.06,
		"glow_threshold": 1.18,
		"fog_enabled": true,
		"fog_color": Color(0.84, 0.64, 0.46),
		"fog_density": 0.0012,
		"fog_aerial": 0.35,
		"vol_fog_allowed": true,
		"vol_fog_density": 0.0016,
		"vol_fog_color": Color(0.96, 0.72, 0.48),
		"floodlight_power": 0.35,
		"evening_look": false,
		"cone_intensity": 0.08,
		"cone_color": Color(1.0, 0.84, 0.60),
		"wetness": 0.0,
		"net_wind": 0.06,
		"net_sheen": 0.34,
		"rain_active": false,
		"is_night": false,
		"cloud_cover": 0.18,
		"golden_factor": 1.0,
		"flare_tint": Color(1.0, 0.78, 0.44),
	},
	WeatherPreset.OVERCAST: {
		"sun_pitch_deg": -60.0,
		"sun_yaw_deg": 24.0,
		"sun_color": Color(0.90, 0.93, 0.97),
		"sun_energy": 0.85,
		"shadow_opacity": 0.40,
		"shadow_blur": 2.5,
		"sky_top": Color(0.38, 0.43, 0.49),
		"sky_horizon": Color(0.60, 0.64, 0.69),
		"ground_bottom": Color(0.10, 0.12, 0.14),
		"ground_horizon": Color(0.28, 0.31, 0.35),
		"sky_curve": 0.24,
		"sun_angle_max": 45.0,
		"ambient_color": Color(0.78, 0.83, 0.88),
		"ambient_energy": 0.64,
		"exposure": 1.02,
		"tonemap_white": 1.15,
		"glow_enabled": false,
		"glow_intensity": 0.0,
		"glow_bloom": 0.0,
		"glow_threshold": 1.5,
		"fog_enabled": true,
		"fog_color": Color(0.56, 0.61, 0.66),
		"fog_density": 0.0018,
		"fog_aerial": 0.35,
		"vol_fog_allowed": false,
		"vol_fog_density": 0.0,
		"vol_fog_color": Color(0.65, 0.70, 0.76),
		"floodlight_power": 0.0,
		"evening_look": false,
		"cone_intensity": 0.0,
		"cone_color": Color(0.90, 0.94, 1.0),
		"wetness": 0.15,
		"net_wind": 0.11,
		"net_sheen": 0.28,
		"rain_active": false,
		"is_night": false,
		"cloud_cover": 0.42,
		"golden_factor": 0.0,
		"flare_tint": Color(0.88, 0.92, 0.98),
	},
	WeatherPreset.FLOODLIT_NIGHT: {
		"sun_pitch_deg": -52.0,
		"sun_yaw_deg": 40.0,
		"sun_color": Color(0.76, 0.85, 1.0),
		"sun_energy": 0.56,
		"shadow_opacity": 0.52,
		"shadow_blur": 1.8,
		"sky_top": Color(0.018, 0.035, 0.105),
		"sky_horizon": Color(0.08, 0.13, 0.25),
		"ground_bottom": Color(0.018, 0.025, 0.045),
		"ground_horizon": Color(0.045, 0.075, 0.135),
		"sky_curve": 0.16,
		"sun_angle_max": 10.0,
		"ambient_color": Color(0.42, 0.54, 0.78),
		"ambient_energy": 0.34,
		"exposure": 1.24,
		"tonemap_white": 1.45,
		"glow_enabled": true,
		"glow_intensity": 0.48,
		"glow_bloom": 0.14,
		"glow_threshold": 1.18,
		"fog_enabled": true,
		"fog_color": Color(0.06, 0.10, 0.19),
		"fog_density": 0.0012,
		"fog_aerial": 0.16,
		"vol_fog_allowed": true,
		"vol_fog_density": 0.0016,
		"vol_fog_color": Color(0.45, 0.56, 0.78),
		"floodlight_power": 1.0,
		"evening_look": true,
		"cone_intensity": 0.15,
		"cone_color": Color(0.86, 0.92, 1.0),
		"wetness": 0.0,
		"net_wind": 0.05,
		"net_sheen": 0.64,
		"rain_active": false,
		"is_night": true,
		"cloud_cover": 0.0,
		"golden_factor": 0.0,
		"flare_tint": Color(0.72, 0.86, 1.0),
	},
	WeatherPreset.NIGHT_RAIN: {
		"sun_pitch_deg": -52.0,
		"sun_yaw_deg": 40.0,
		"sun_color": Color(0.72, 0.82, 0.98),
		"sun_energy": 0.48,
		"shadow_opacity": 0.40,
		"shadow_blur": 2.2,
		"sky_top": Color(0.015, 0.028, 0.08),
		"sky_horizon": Color(0.07, 0.10, 0.18),
		"ground_bottom": Color(0.015, 0.02, 0.035),
		"ground_horizon": Color(0.04, 0.06, 0.11),
		"sky_curve": 0.20,
		"sun_angle_max": 12.0,
		"ambient_color": Color(0.38, 0.48, 0.68),
		"ambient_energy": 0.36,
		"exposure": 1.28,
		"tonemap_white": 1.45,
		"glow_enabled": true,
		"glow_intensity": 0.52,
		"glow_bloom": 0.15,
		"glow_threshold": 1.14,
		"fog_enabled": true,
		"fog_color": Color(0.07, 0.10, 0.17),
		"fog_density": 0.0020,
		"fog_aerial": 0.22,
		"vol_fog_allowed": true,
		"vol_fog_density": 0.0022,
		"vol_fog_color": Color(0.42, 0.52, 0.72),
		"floodlight_power": 1.0,
		"evening_look": true,
		"cone_intensity": 0.18,
		"cone_color": Color(0.78, 0.88, 1.0),
		"wetness": 0.85,
		"net_wind": 0.18,
		"net_sheen": 0.68,
		"rain_active": true,
		"is_night": true,
		"cloud_cover": 0.0,
		"golden_factor": 0.0,
		"flare_tint": Color(0.68, 0.84, 1.0),
	},
}

var world_env: WorldEnvironment = null
var sun_light: DirectionalLight3D = null
var stadium: Node = null
var camera_rig: Node = null
var reflection_probe: ReflectionProbe = null
var cones_root: Node3D = null
var cone_meshes: Array[MeshInstance3D] = []
var cone_mats: Array[ShaderMaterial] = []

var current_preset: WeatherPreset = WeatherPreset.CRISP_DAYLIGHT
var current_quality_cfg: Dictionary = {}
var current_wetness: float = 0.0
var wide_shadow_mode: bool = false

func _process(_delta: float) -> void:
	_sync_shadow_distance_from_camera()

func set_camera_rig(p_camera_rig: Node) -> void:
	camera_rig = p_camera_rig
	_sync_shadow_distance_from_camera()

func set_wide_shadow_mode(wide: bool) -> void:
	if wide_shadow_mode == wide:
		return
	wide_shadow_mode = wide
	_apply_shadow_distance()

func _sync_shadow_distance_from_camera() -> void:
	if not camera_rig or not is_instance_valid(camera_rig):
		return
	var expand_allowed := bool(current_quality_cfg.get("shadow_expand_wide", true))
	var replay_on := bool(camera_rig.get("replay_cam_active"))
	var flyover_on := bool(camera_rig.get("flyover_override_active"))
	var cam_mode := int(camera_rig.get("current_mode"))
	# Expand shadow frustum only for wide angles (Tactical 3D=1, Free Orbit=3, IntroFlyover)
	var want_wide := expand_allowed and (not replay_on) and (flyover_on or cam_mode == 1 or cam_mode == 3)
	if want_wide != wide_shadow_mode:
		wide_shadow_mode = want_wide
		_apply_shadow_distance()

func _apply_shadow_distance() -> void:
	if not sun_light:
		return
	var tight_d := float(current_quality_cfg.get("shadow_max_dist", 105.0))
	var wide_d := float(current_quality_cfg.get("shadow_max_dist_wide", 155.0))
	sun_light.directional_shadow_max_distance = wide_d if wide_shadow_mode else tight_d

func _exit_tree() -> void:
	if reflection_probe and is_instance_valid(reflection_probe):
		reflection_probe.visible = false
		if reflection_probe.get_parent() == self:
			remove_child(reflection_probe)
		reflection_probe.free()
		reflection_probe = null

func setup(p_world_env: WorldEnvironment, p_sun_light: DirectionalLight3D, p_stadium: Node) -> void:
	world_env = p_world_env
	sun_light = p_sun_light
	stadium = p_stadium
	_build_reflection_probe()
	_build_floodlight_cones()

func _build_reflection_probe() -> void:
	if reflection_probe:
		return
	reflection_probe = ReflectionProbe.new()
	reflection_probe.name = "StadiumReflectionProbe"
	reflection_probe.position = Vector3(0.0, 12.0, 0.0)
	reflection_probe.size = Vector3(180.0, 70.0, 140.0)
	reflection_probe.box_projection = true
	reflection_probe.interior = false
	reflection_probe.ambient_mode = ReflectionProbe.AMBIENT_ENVIRONMENT
	reflection_probe.update_mode = ReflectionProbe.UPDATE_ONCE
	reflection_probe.visible = false
	add_child(reflection_probe)

func _build_floodlight_cones() -> void:
	if cones_root:
		return
	cones_root = Node3D.new()
	cones_root.name = "FloodlightCones"
	add_child(cones_root)

	cone_meshes.clear()
	cone_mats.clear()

	var cone_height := 92.0
	var mesh := CylinderMesh.new()
	mesh.top_radius = 3.2
	mesh.bottom_radius = 29.0
	mesh.height = cone_height
	mesh.radial_segments = 24
	mesh.rings = 1
	mesh.cap_top = false
	mesh.cap_bottom = false

	var lamp_positions: Array[Vector3] = TOWER_POSITIONS
	if stadium and stadium.has_method("get_floodlight_lamp_positions"):
		var queried: Array = stadium.get_floodlight_lamp_positions()
		if queried.size() >= 4:
			lamp_positions = []
			for qp in queried:
				lamp_positions.append(qp as Vector3)

	for i in range(lamp_positions.size()):
		var origin := lamp_positions[i]
		# Aim slightly toward the opposite midfield zone for crisp overlapping stadium shafts
		var target := Vector3(-signf(origin.x) * 6.0, 0.0, -signf(origin.z) * 4.0)
		var dir := (target - origin).normalized()
		var center := origin + dir * (cone_height * 0.5)

		var mat := ShaderMaterial.new()
		mat.shader = CONE_SHADER
		mat.set_shader_parameter("beam_intensity", 0.0)
		cone_mats.append(mat)

		var mi := MeshInstance3D.new()
		mi.name = "LightCone_%d" % i
		mi.mesh = mesh
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Align cylinder local -Y axis along beam direction `dir`
		var y_axis := -dir
		var ref_up := Vector3.UP if absf(y_axis.dot(Vector3.UP)) < 0.96 else Vector3.RIGHT
		var x_axis := ref_up.cross(y_axis).normalized()
		var z_axis := x_axis.cross(y_axis).normalized()
		mi.transform = Transform3D(Basis(x_axis, y_axis, z_axis), center)
		mi.visible = false
		cones_root.add_child(mi)
		cone_meshes.append(mi)

func apply_quality_config(cfg: Dictionary) -> void:
	current_quality_cfg = cfg.duplicate()
	_apply_current_state(false)

func set_preset(preset: int) -> void:
	var clamped := clampi(preset, WeatherPreset.CRISP_DAYLIGHT, WeatherPreset.NIGHT_RAIN) as WeatherPreset
	current_preset = clamped
	_apply_current_state(true)

func cycle_preset(step: int = 1) -> WeatherPreset:
	var count := PRESET_NAMES.size()
	var next_idx := (int(current_preset) + step) % count
	if next_idx < 0:
		next_idx += count
	set_preset(next_idx)
	return current_preset

func get_preset() -> WeatherPreset:
	return current_preset

func get_preset_name(preset: int = current_preset) -> String:
	return PRESET_NAMES[clampi(preset, 0, PRESET_NAMES.size() - 1)]

func get_short_label(preset: int = current_preset) -> String:
	return PRESET_SHORT_LABELS[clampi(preset, 0, PRESET_SHORT_LABELS.size() - 1)]

func get_surface_wetness() -> float:
	return current_wetness

func is_night_preset() -> bool:
	return bool((PRESET_PARAMS[current_preset] as Dictionary)["is_night"])

func is_rain_active() -> bool:
	return bool((PRESET_PARAMS[current_preset] as Dictionary)["rain_active"])

func get_net_wind() -> float:
	return float((PRESET_PARAMS[current_preset] as Dictionary)["net_wind"])

func get_net_sheen() -> float:
	return float((PRESET_PARAMS[current_preset] as Dictionary)["net_sheen"])

func get_cloud_cover() -> float:
	return float((PRESET_PARAMS[current_preset] as Dictionary).get("cloud_cover", 0.0))

func get_golden_factor() -> float:
	return float((PRESET_PARAMS[current_preset] as Dictionary).get("golden_factor", 0.0))

func get_flare_tint() -> Color:
	return (PRESET_PARAMS[current_preset] as Dictionary).get("flare_tint", Color(0.76, 0.88, 1.0)) as Color

func get_night_factor() -> float:
	return 1.0 if is_night_preset() else 0.0

func get_rain_factor() -> float:
	return 1.0 if is_rain_active() else 0.0

func _apply_current_state(rebake_probe: bool) -> void:
	var p: Dictionary = PRESET_PARAMS[current_preset]
	var cfg := current_quality_cfg
	var headless := GraphicsSettingsScript.is_headless()

	current_wetness = float(p["wetness"])
	RenderingServer.global_shader_parameter_set("surface_wetness", current_wetness)
	RenderingServer.global_shader_parameter_set("cloud_cover", float(p.get("cloud_cover", 0.0)))

	if world_env and world_env.environment:
		var env := world_env.environment
		# Environment.TONE_MAPPER_AGX == 4 in Godot 4.3+
		env.tonemap_mode = Environment.TONE_MAPPER_AGX
		env.tonemap_exposure = float(p["exposure"])
		env.tonemap_white = float(p["tonemap_white"])

		if env.sky and env.sky.sky_material is ProceduralSkyMaterial:
			var sky_mat := env.sky.sky_material as ProceduralSkyMaterial
			sky_mat.sky_top_color = p["sky_top"]
			sky_mat.sky_horizon_color = p["sky_horizon"]
			sky_mat.ground_bottom_color = p["ground_bottom"]
			sky_mat.ground_horizon_color = p["ground_horizon"]
			sky_mat.sky_curve = float(p["sky_curve"])
			sky_mat.sun_angle_max = float(p["sun_angle_max"])

		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = p["ambient_color"]
		env.ambient_light_energy = float(p["ambient_energy"])
		env.ambient_light_sky_contribution = 0.35

		env.glow_enabled = bool(p["glow_enabled"]) and not headless
		env.glow_intensity = float(p["glow_intensity"])
		env.glow_bloom = float(p["glow_bloom"])
		env.glow_hdr_threshold = float(p["glow_threshold"])

		var ssao_on := bool(cfg.get("ssao_enabled", true)) and not headless
		env.ssao_enabled = ssao_on
		env.ssao_radius = 1.2
		env.ssao_intensity = 1.3

		var ssil_on := bool(cfg.get("ssil_enabled", false)) and not headless
		env.ssil_enabled = ssil_on
		env.ssil_radius = 3.5
		env.ssil_intensity = 0.85

		var ssr_on := bool(cfg.get("ssr_enabled", false)) and (current_wetness > 0.25) and not headless
		env.ssr_enabled = ssr_on
		env.ssr_max_steps = 48
		env.ssr_fade_in = 0.15
		env.ssr_fade_out = 2.0
		env.ssr_depth_tolerance = 0.25

		env.fog_enabled = bool(p["fog_enabled"]) and not headless
		env.fog_light_color = p["fog_color"]
		env.fog_density = float(p["fog_density"])
		env.fog_aerial_perspective = float(p["fog_aerial"])
		env.fog_sky_affect = 0.30

		var vol_on := bool(cfg.get("volumetric_fog_enabled", false)) and bool(p["vol_fog_allowed"]) and not headless
		env.volumetric_fog_enabled = vol_on
		env.volumetric_fog_density = float(p["vol_fog_density"])
		env.volumetric_fog_albedo = p["vol_fog_color"]
		env.volumetric_fog_anisotropy = 0.55
		env.volumetric_fog_length = 175.0
		env.volumetric_fog_detail_spread = 2.0
		env.volumetric_fog_ambient_inject = 0.28

	if sun_light:
		var pitch_rad := deg_to_rad(float(p["sun_pitch_deg"]))
		var yaw_rad := deg_to_rad(float(p["sun_yaw_deg"]))
		sun_light.rotation = Vector3(pitch_rad, yaw_rad, 0.0)
		sun_light.light_color = p["sun_color"]
		sun_light.light_energy = float(p["sun_energy"])
		sun_light.shadow_opacity = float(p["shadow_opacity"])
		sun_light.shadow_blur = float(p["shadow_blur"])
		sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		sun_light.directional_shadow_blend_splits = true
		sun_light.directional_shadow_split_1 = 0.08
		sun_light.directional_shadow_split_2 = 0.22
		sun_light.directional_shadow_split_3 = 0.48
		sun_light.shadow_bias = 0.025
		sun_light.shadow_normal_bias = 1.15
		_apply_shadow_distance()
		if not headless:
			var soft_q := int(cfg.get("shadow_soft_quality", RenderingServer.SHADOW_QUALITY_SOFT_HIGH)) as RenderingServer.ShadowQuality
			RenderingServer.directional_soft_shadow_filter_set_quality(soft_q)

	if stadium:
		var fl_power := float(p["floodlight_power"])
		var evening_look := bool(p["evening_look"])
		if stadium.has_method("set_floodlight_power"):
			stadium.set_floodlight_power(fl_power, evening_look)
		elif stadium.has_method("set_evening_mode"):
			stadium.set_evening_mode(evening_look)
		if stadium.has_method("set_weather_wind"):
			stadium.set_weather_wind(float(p["net_wind"]))
		if stadium.has_method("set_night_factor"):
			stadium.set_night_factor(1.0 if bool(p["is_night"]) else 0.0)
		if stadium.has_method("set_truss_shadows_enabled"):
			var truss_lvl := int(cfg.get("truss_shadows_level", 0))
			var allow_truss := false
			if truss_lvl >= 2:
				allow_truss = (current_preset == WeatherPreset.GOLDEN_HOUR or current_preset == WeatherPreset.CRISP_DAYLIGHT)
			elif truss_lvl == 1:
				allow_truss = (current_preset == WeatherPreset.GOLDEN_HOUR)
			stadium.set_truss_shadows_enabled(allow_truss)

	var cone_int := float(p["cone_intensity"])
	var cone_col: Color = p["cone_color"]
	var show_cones := (cone_int > 0.01) and not headless
	for i in range(cone_meshes.size()):
		cone_meshes[i].visible = show_cones
		if i < cone_mats.size():
			cone_mats[i].set_shader_parameter("beam_intensity", cone_int)
			cone_mats[i].set_shader_parameter("cone_color", cone_col)

	if reflection_probe:
		var probe_on := bool(cfg.get("reflection_probe_enabled", true)) and not headless
		if probe_on and rebake_probe and reflection_probe.visible:
			reflection_probe.visible = false
		reflection_probe.visible = probe_on
		if probe_on and rebake_probe:
			reflection_probe.update_mode = ReflectionProbe.UPDATE_ONCE

	emit_signal("weather_changed", int(current_preset), get_preset_name(), current_wetness)
