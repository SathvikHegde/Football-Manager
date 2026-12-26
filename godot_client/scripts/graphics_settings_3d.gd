extends RefCounted
class_name GraphicsSettings3D

enum QualityPreset {
	MEDIUM = 0,
	HIGH = 1,
	ULTRA = 2,
	EXTREME = 3,
}

const PREFS_PATH: String = "user://graphics_prefs.cfg"
const SECTION_NAME: String = "graphics"
const KEY_PRESET: String = "preset"
const KEY_AA_MODE: String = "aa_mode"
const SECTION_PRESENTATION: String = "presentation"
const KEY_INTRO_FLYOVER: String = "intro_flyover"

const AA_MODES: Array[String] = ["auto", "taa", "smaa", "fxaa", "off"]

const PRESET_NAMES: Array[String] = ["Medium", "High", "Ultra", "Extreme"]
const PRESET_SHORT_NAMES: Array[String] = ["Med", "High", "Ultra", "Max"]

const PRESET_CONFIGS: Dictionary = {
	QualityPreset.MEDIUM: {
		"shadow_atlas_size": 1024,
		"shadow_max_dist": 110.0,
		"shadow_max_dist_wide": 150.0,
		"shadow_soft_quality": RenderingServer.SHADOW_QUALITY_SOFT_LOW,
		"msaa_3d": Viewport.MSAA_DISABLED,
		"use_taa": false,
		"screen_space_aa": Viewport.SCREEN_SPACE_AA_FXAA,
		"scaling_3d_mode": Viewport.SCALING_3D_MODE_BILINEAR,
		"scaling_3d_scale": 1.0,
		"ssao_enabled": false,
		"ssil_enabled": false,
		"ssr_enabled": false,
		"volumetric_fog_enabled": false,
		"reflection_probe_enabled": false,
		"turf_detail_level": 0,
		"grass_shell_count": 0,
		"scuff_enabled": false,
		"truss_shadows_level": 0,
		"lens_fx_level": 0,
		"contact_shadow_scale": 0.78,
		"fx_level": 0,
		"rain_count": 600,
		"splash_count": 120,
		"crowd_target": 3000,
		"dof_enabled": false,
		"flash_count": 0,
		"officials_level": 1,
		"warmup_subs_enabled": false,
	},
	QualityPreset.HIGH: {
		"shadow_atlas_size": 2048,
		"shadow_max_dist": 110.0,
		"shadow_max_dist_wide": 150.0,
		"shadow_soft_quality": RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM,
		"msaa_3d": Viewport.MSAA_DISABLED,
		"use_taa": true,
		"screen_space_aa": Viewport.SCREEN_SPACE_AA_DISABLED,
		"scaling_3d_mode": Viewport.SCALING_3D_MODE_BILINEAR,
		"scaling_3d_scale": 1.0,
		"ssao_enabled": true,
		"ssil_enabled": false,
		"ssr_enabled": false,
		"volumetric_fog_enabled": false,
		"reflection_probe_enabled": true,
		"turf_detail_level": 1,
		"grass_shell_count": 4,
		"scuff_enabled": true,
		"truss_shadows_level": 1,
		"lens_fx_level": 1,
		"contact_shadow_scale": 1.0,
		"fx_level": 1,
		"rain_count": 1600,
		"splash_count": 280,
		"crowd_target": 5200,
		"dof_enabled": true,
		"flash_count": 100,
		"officials_level": 2,
		"warmup_subs_enabled": true,
	},
	QualityPreset.ULTRA: {
		"shadow_atlas_size": 4096,
		"shadow_max_dist": 105.0,
		"shadow_max_dist_wide": 155.0,
		"shadow_soft_quality": RenderingServer.SHADOW_QUALITY_SOFT_HIGH,
		"msaa_3d": Viewport.MSAA_DISABLED,
		"use_taa": true,
		"screen_space_aa": Viewport.SCREEN_SPACE_AA_DISABLED,
		"scaling_3d_mode": Viewport.SCALING_3D_MODE_BILINEAR,
		"scaling_3d_scale": 1.0,
		"ssao_enabled": true,
		"ssil_enabled": true,
		"ssr_enabled": true,
		"volumetric_fog_enabled": true,
		"reflection_probe_enabled": true,
		"turf_detail_level": 1,
		"grass_shell_count": 6,
		"scuff_enabled": true,
		"truss_shadows_level": 2,
		"lens_fx_level": 2,
		"contact_shadow_scale": 1.0,
		"fx_level": 1,
		"rain_count": 2600,
		"splash_count": 460,
		"crowd_target": 6400,
		"dof_enabled": true,
		"flash_count": 200,
		"officials_level": 2,
		"warmup_subs_enabled": true,
	},
	QualityPreset.EXTREME: {
		"shadow_atlas_size": 4096,
		"shadow_max_dist": 100.0,
		"shadow_max_dist_wide": 160.0,
		"shadow_soft_quality": RenderingServer.SHADOW_QUALITY_SOFT_HIGH,
		"msaa_3d": Viewport.MSAA_DISABLED,
		"use_taa": true,
		"screen_space_aa": Viewport.SCREEN_SPACE_AA_DISABLED,
		# Godot 4.8 warns & falls back to bilinear when FSR2/FSR is used with scaling_3d_scale > 1.0.
		"scaling_3d_mode": Viewport.SCALING_3D_MODE_BILINEAR,
		"scaling_3d_scale": 1.25,
		"ssao_enabled": true,
		"ssil_enabled": true,
		"ssr_enabled": true,
		"volumetric_fog_enabled": true,
		"reflection_probe_enabled": true,
		"turf_detail_level": 1,
		"grass_shell_count": 9,
		"scuff_enabled": true,
		"truss_shadows_level": 2,
		"lens_fx_level": 2,
		"contact_shadow_scale": 1.0,
		"fx_level": 1,
		"rain_count": 3400,
		"splash_count": 600,
		"crowd_target": 6800,
		"dof_enabled": true,
		"flash_count": 240,
		"officials_level": 2,
		"warmup_subs_enabled": true,
	},
}

var current_preset: QualityPreset = QualityPreset.ULTRA
var current_aa_mode: String = "auto"
var intro_flyover_enabled: bool = true

static func is_headless() -> bool:
	var disp := DisplayServer.get_name().to_lower()
	return disp == "headless" or OS.has_feature("headless")

static func _sanitize_aa_mode(raw: String) -> String:
	var lower := raw.strip_edges().to_lower()
	return lower if lower in AA_MODES else "auto"

func load_prefs() -> QualityPreset:
	var default_preset := _detect_default_preset()
	var cfg := ConfigFile.new()
	var err := cfg.load(PREFS_PATH)
	if err == OK:
		var saved := int(cfg.get_value(SECTION_NAME, KEY_PRESET, default_preset))
		current_preset = clampi(saved, QualityPreset.MEDIUM, QualityPreset.EXTREME) as QualityPreset
		current_aa_mode = _sanitize_aa_mode(str(cfg.get_value(SECTION_NAME, KEY_AA_MODE, "auto")))
		intro_flyover_enabled = bool(cfg.get_value(SECTION_PRESENTATION, KEY_INTRO_FLYOVER, true))
	else:
		current_preset = default_preset
		current_aa_mode = "auto"
		intro_flyover_enabled = true
	return current_preset

func save_prefs() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value(SECTION_NAME, KEY_PRESET, int(current_preset))
	cfg.set_value(SECTION_NAME, KEY_AA_MODE, current_aa_mode)
	cfg.set_value(SECTION_PRESENTATION, KEY_INTRO_FLYOVER, intro_flyover_enabled)
	var err := cfg.save(PREFS_PATH)
	if err != OK:
		push_warning("[GraphicsSettings3D] Failed to save prefs to %s (err=%d)" % [PREFS_PATH, err])

func get_aa_mode() -> String:
	return current_aa_mode

func set_aa_mode(mode: String, persist: bool = true) -> String:
	current_aa_mode = _sanitize_aa_mode(mode)
	if persist:
		save_prefs()
	return current_aa_mode

func is_intro_flyover_enabled() -> bool:
	return intro_flyover_enabled

func set_intro_flyover_enabled(enabled: bool, persist: bool = true) -> void:
	intro_flyover_enabled = enabled
	if persist:
		save_prefs()

func set_preset(preset: int, persist: bool = true) -> QualityPreset:
	current_preset = clampi(preset, QualityPreset.MEDIUM, QualityPreset.EXTREME) as QualityPreset
	apply_renderer_globals()
	if persist:
		save_prefs()
	return current_preset

func get_preset() -> QualityPreset:
	return current_preset

func get_preset_name(preset: int = current_preset) -> String:
	var idx := clampi(preset, 0, PRESET_NAMES.size() - 1)
	return PRESET_NAMES[idx]

func get_preset_short_name(preset: int = current_preset) -> String:
	var idx := clampi(preset, 0, PRESET_SHORT_NAMES.size() - 1)
	return PRESET_SHORT_NAMES[idx]

func get_config(preset: int = current_preset) -> Dictionary:
	var idx := clampi(preset, QualityPreset.MEDIUM, QualityPreset.EXTREME)
	return (PRESET_CONFIGS[idx] as Dictionary).duplicate()

func apply_renderer_globals() -> void:
	if is_headless():
		return
	var cfg := get_config()
	var atlas_size := int(cfg["shadow_atlas_size"])
	RenderingServer.directional_shadow_atlas_set_size(atlas_size, true)
	var soft_q := int(cfg.get("shadow_soft_quality", RenderingServer.SHADOW_QUALITY_SOFT_HIGH)) as RenderingServer.ShadowQuality
	RenderingServer.directional_soft_shadow_filter_set_quality(soft_q)

func _resolve_aa_settings(cfg: Dictionary) -> Dictionary:
	var msaa := int(cfg.get("msaa_3d", Viewport.MSAA_DISABLED))
	var use_taa := bool(cfg.get("use_taa", false))
	var ssaa := int(cfg.get("screen_space_aa", Viewport.SCREEN_SPACE_AA_DISABLED))
	match current_aa_mode:
		"taa":
			msaa = Viewport.MSAA_DISABLED
			use_taa = true
			ssaa = Viewport.SCREEN_SPACE_AA_DISABLED
		"smaa":
			msaa = Viewport.MSAA_4X if current_preset >= QualityPreset.ULTRA else (Viewport.MSAA_2X if current_preset == QualityPreset.HIGH else Viewport.MSAA_DISABLED)
			use_taa = false
			ssaa = Viewport.SCREEN_SPACE_AA_SMAA
		"fxaa":
			msaa = Viewport.MSAA_4X if current_preset >= QualityPreset.ULTRA else (Viewport.MSAA_2X if current_preset == QualityPreset.HIGH else Viewport.MSAA_DISABLED)
			use_taa = false
			ssaa = Viewport.SCREEN_SPACE_AA_FXAA
		"off":
			msaa = Viewport.MSAA_DISABLED
			use_taa = false
			ssaa = Viewport.SCREEN_SPACE_AA_DISABLED
	return {"msaa_3d": msaa, "use_taa": use_taa, "screen_space_aa": ssaa}

func apply_viewport_settings(vp: Viewport) -> void:
	if is_headless() or vp == null:
		return
	var cfg := get_config()
	var aa := _resolve_aa_settings(cfg)
	vp.msaa_3d = int(aa["msaa_3d"]) as Viewport.MSAA
	vp.use_taa = bool(aa["use_taa"])
	vp.screen_space_aa = int(aa["screen_space_aa"]) as Viewport.ScreenSpaceAA
	vp.scaling_3d_mode = int(cfg.get("scaling_3d_mode", Viewport.SCALING_3D_MODE_BILINEAR)) as Viewport.Scaling3DMode
	vp.scaling_3d_scale = float(cfg.get("scaling_3d_scale", 1.0))

static func _detect_default_preset() -> QualityPreset:
	var method := str(ProjectSettings.get_setting("rendering/renderer/rendering_method", "forward_plus")).to_lower()
	if method == "forward_plus":
		return QualityPreset.ULTRA
	return QualityPreset.HIGH
