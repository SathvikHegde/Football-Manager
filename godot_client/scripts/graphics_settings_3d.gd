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
const SECTION_CUSTOM: String = "graphics_custom"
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
		"shadow_expand_wide": true,
		"shadow_soft_quality": RenderingServer.SHADOW_QUALITY_SOFT_LOW,
		"msaa_3d": Viewport.MSAA_DISABLED,
		"use_taa": false,
		"screen_space_aa": Viewport.SCREEN_SPACE_AA_FXAA,
		"scaling_3d_mode": Viewport.SCALING_3D_MODE_BILINEAR,
		"scaling_3d_scale": 1.0,
		"vsync_mode": DisplayServer.VSYNC_ENABLED,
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
		"ca_strength": 0.00045,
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
		"shadow_expand_wide": true,
		"shadow_soft_quality": RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM,
		"msaa_3d": Viewport.MSAA_DISABLED,
		"use_taa": true,
		"screen_space_aa": Viewport.SCREEN_SPACE_AA_DISABLED,
		"scaling_3d_mode": Viewport.SCALING_3D_MODE_BILINEAR,
		"scaling_3d_scale": 1.0,
		"vsync_mode": DisplayServer.VSYNC_ENABLED,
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
		"ca_strength": 0.00045,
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
		"shadow_expand_wide": true,
		"shadow_soft_quality": RenderingServer.SHADOW_QUALITY_SOFT_HIGH,
		"msaa_3d": Viewport.MSAA_4X,
		"use_taa": false,
		"screen_space_aa": Viewport.SCREEN_SPACE_AA_SMAA,
		"scaling_3d_mode": Viewport.SCALING_3D_MODE_BILINEAR,
		"scaling_3d_scale": 1.0,
		"vsync_mode": DisplayServer.VSYNC_ENABLED,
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
		"ca_strength": 0.00045,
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
		"shadow_expand_wide": true,
		"shadow_soft_quality": RenderingServer.SHADOW_QUALITY_SOFT_HIGH,
		"msaa_3d": Viewport.MSAA_DISABLED,
		"use_taa": true,
		"screen_space_aa": Viewport.SCREEN_SPACE_AA_DISABLED,
		# Godot 4.8 warns & falls back to bilinear when FSR2/FSR is used with scaling_3d_scale > 1.0.
		"scaling_3d_mode": Viewport.SCALING_3D_MODE_BILINEAR,
		"scaling_3d_scale": 1.25,
		"vsync_mode": DisplayServer.VSYNC_ENABLED,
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
		"ca_strength": 0.00045,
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

const GLOBAL_KEYS: Array[String] = ["shadow_atlas_size", "shadow_soft_quality", "vsync_mode"]

var current_preset: QualityPreset = QualityPreset.ULTRA
var current_aa_mode: String = "auto"
var custom_overrides: Dictionary = {}
var is_custom: bool = false
var intro_flyover_enabled: bool = true

static func is_headless() -> bool:
	var disp := DisplayServer.get_name().to_lower()
	return disp == "headless" or OS.has_feature("headless")

static func _sanitize_aa_mode(raw: String) -> String:
	var lower := raw.strip_edges().to_lower()
	return lower if lower in AA_MODES else "auto"

static func _sanitize_setting(key: String, value: Variant) -> Variant:
	match key:
		"shadow_atlas_size":
			var sz := int(value)
			if sz <= 1024: return 1024
			if sz <= 2048: return 2048
			return 4096
		"shadow_max_dist":
			return clampf(float(value), 80.0, 160.0)
		"shadow_max_dist_wide":
			return clampf(float(value), 100.0, 180.0)
		"shadow_expand_wide":
			return bool(value)
		"shadow_soft_quality":
			return clampi(int(value), RenderingServer.SHADOW_QUALITY_HARD, RenderingServer.SHADOW_QUALITY_SOFT_ULTRA)
		"msaa_3d":
			return clampi(int(value), Viewport.MSAA_DISABLED, Viewport.MSAA_8X)
		"use_taa":
			return bool(value)
		"screen_space_aa":
			return clampi(int(value), Viewport.SCREEN_SPACE_AA_DISABLED, Viewport.SCREEN_SPACE_AA_SMAA)
		"scaling_3d_mode":
			var m := int(value)
			if m == Viewport.SCALING_3D_MODE_FSR or m == Viewport.SCALING_3D_MODE_FSR2:
				return m
			return Viewport.SCALING_3D_MODE_BILINEAR
		"scaling_3d_scale":
			return clampf(float(value), 0.75, 1.50)
		"vsync_mode":
			return clampi(int(value), DisplayServer.VSYNC_DISABLED, DisplayServer.VSYNC_ADAPTIVE)
		"ssao_enabled", "ssil_enabled", "ssr_enabled", "volumetric_fog_enabled", "reflection_probe_enabled", "scuff_enabled", "dof_enabled", "warmup_subs_enabled":
			return bool(value)
		"turf_detail_level", "fx_level":
			return clampi(int(value), 0, 1)
		"truss_shadows_level", "lens_fx_level", "officials_level":
			return clampi(int(value), 0, 2)
		"grass_shell_count":
			return clampi(int(value), 0, 9)
		"ca_strength":
			return clampf(float(value), 0.0, 0.0015)
		"contact_shadow_scale":
			return clampf(float(value), 0.50, 1.25)
		"rain_count":
			return clampi(int(value), 0, 3400)
		"splash_count":
			return clampi(int(value), 0, 600)
		"crowd_target":
			return clampi(int(value), 1000, 6800)
		"flash_count":
			return clampi(int(value), 0, 240)
	return value

func _recompute_custom_flag() -> void:
	var base := (PRESET_CONFIGS[current_preset] as Dictionary)
	is_custom = false
	for key in custom_overrides.keys():
		if not base.has(key):
			continue
		var bv: Variant = base[key]
		var cv: Variant = custom_overrides[key]
		if typeof(bv) == TYPE_FLOAT or typeof(cv) == TYPE_FLOAT:
			if absf(float(bv) - float(cv)) > 0.00001:
				is_custom = true
				return
		elif bv != cv:
			is_custom = true
			return
	if current_aa_mode != "auto":
		var resolved := _resolve_aa_settings(base)
		if int(resolved["msaa_3d"]) != int(base["msaa_3d"]) or bool(resolved["use_taa"]) != bool(base["use_taa"]) or int(resolved["screen_space_aa"]) != int(base["screen_space_aa"]):
			is_custom = true

func load_prefs() -> QualityPreset:
	var default_preset := _detect_default_preset()
	custom_overrides.clear()
	var cfg := ConfigFile.new()
	var err := cfg.load(PREFS_PATH)
	if err == OK:
		var saved := int(cfg.get_value(SECTION_NAME, KEY_PRESET, default_preset))
		current_preset = clampi(saved, QualityPreset.MEDIUM, QualityPreset.EXTREME) as QualityPreset
		current_aa_mode = _sanitize_aa_mode(str(cfg.get_value(SECTION_NAME, KEY_AA_MODE, "auto")))
		intro_flyover_enabled = bool(cfg.get_value(SECTION_PRESENTATION, KEY_INTRO_FLYOVER, true))
		if cfg.has_section(SECTION_CUSTOM):
			var base := (PRESET_CONFIGS[current_preset] as Dictionary)
			for k in cfg.get_section_keys(SECTION_CUSTOM):
				if base.has(k):
					custom_overrides[k] = _sanitize_setting(k, cfg.get_value(SECTION_CUSTOM, k, base[k]))
	else:
		current_preset = default_preset
		current_aa_mode = "auto"
		intro_flyover_enabled = true
	_recompute_custom_flag()
	return current_preset

func save_prefs() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value(SECTION_NAME, KEY_PRESET, int(current_preset))
	cfg.set_value(SECTION_NAME, KEY_AA_MODE, current_aa_mode)
	cfg.set_value(SECTION_PRESENTATION, KEY_INTRO_FLYOVER, intro_flyover_enabled)
	for k in custom_overrides.keys():
		cfg.set_value(SECTION_CUSTOM, k, custom_overrides[k])
	var err := cfg.save(PREFS_PATH)
	if err != OK:
		push_warning("[GraphicsSettings3D] Failed to save prefs to %s (err=%d)" % [PREFS_PATH, err])

func get_aa_mode() -> String:
	return current_aa_mode

func set_aa_mode(mode: String, persist: bool = true) -> String:
	current_aa_mode = _sanitize_aa_mode(mode)
	custom_overrides.erase("msaa_3d")
	custom_overrides.erase("use_taa")
	custom_overrides.erase("screen_space_aa")
	_recompute_custom_flag()
	if persist:
		save_prefs()
	return current_aa_mode

func is_custom_active() -> bool:
	return is_custom

func set_setting(key: String, value: Variant, persist: bool = true) -> void:
	var base := (PRESET_CONFIGS[current_preset] as Dictionary)
	if not base.has(key):
		return
	var clean: Variant = _sanitize_setting(key, value)
	if key in ["msaa_3d", "use_taa", "screen_space_aa"] and current_aa_mode != "auto":
		var resolved_prev := _resolve_aa_settings(base)
		current_aa_mode = "auto"
		if not custom_overrides.has("msaa_3d"):
			custom_overrides["msaa_3d"] = resolved_prev["msaa_3d"]
		if not custom_overrides.has("use_taa"):
			custom_overrides["use_taa"] = resolved_prev["use_taa"]
		if not custom_overrides.has("screen_space_aa"):
			custom_overrides["screen_space_aa"] = resolved_prev["screen_space_aa"]
	custom_overrides[key] = clean
	# Prune key if it matches base preset value exactly
	var bv: Variant = base[key]
	if (typeof(bv) == TYPE_FLOAT or typeof(clean) == TYPE_FLOAT):
		if absf(float(bv) - float(clean)) <= 0.00001:
			custom_overrides.erase(key)
	elif bv == clean:
		custom_overrides.erase(key)
	_recompute_custom_flag()
	if key in GLOBAL_KEYS:
		apply_renderer_globals()
	if persist:
		save_prefs()

func reset_to_preset(persist: bool = true) -> void:
	custom_overrides.clear()
	current_aa_mode = "auto"
	is_custom = false
	apply_renderer_globals()
	if persist:
		save_prefs()

func is_intro_flyover_enabled() -> bool:
	return intro_flyover_enabled

func set_intro_flyover_enabled(enabled: bool, persist: bool = true) -> void:
	intro_flyover_enabled = enabled
	if persist:
		save_prefs()

func set_preset(preset: int, persist: bool = true) -> QualityPreset:
	current_preset = clampi(preset, QualityPreset.MEDIUM, QualityPreset.EXTREME) as QualityPreset
	custom_overrides.clear()
	current_aa_mode = "auto"
	is_custom = false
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

func get_config(preset: int = -1) -> Dictionary:
	var use_effective := (preset < 0)
	var idx := clampi(current_preset if use_effective else preset, QualityPreset.MEDIUM, QualityPreset.EXTREME)
	var out: Dictionary = (PRESET_CONFIGS[idx] as Dictionary).duplicate()
	if use_effective:
		if current_aa_mode != "auto":
			var aa := _resolve_aa_settings(out)
			out["msaa_3d"] = aa["msaa_3d"]
			out["use_taa"] = aa["use_taa"]
			out["screen_space_aa"] = aa["screen_space_aa"]
		for k in custom_overrides.keys():
			out[k] = custom_overrides[k]
	return out

func get_estimated_gpu_load() -> Dictionary:
	var cfg := get_config()
	var scale := float(cfg.get("scaling_3d_scale", 1.0))
	var px_mult := scale * scale
	var score := 16.0 * px_mult
	match int(cfg.get("msaa_3d", 0)):
		Viewport.MSAA_2X: score += 5.5 * px_mult
		Viewport.MSAA_4X: score += 11.5 * px_mult
		Viewport.MSAA_8X: score += 22.0 * px_mult
	if bool(cfg.get("use_taa", false)):
		score += 4.5 * px_mult
	if int(cfg.get("screen_space_aa", 0)) == Viewport.SCREEN_SPACE_AA_SMAA:
		score += 2.2
	elif int(cfg.get("screen_space_aa", 0)) == Viewport.SCREEN_SPACE_AA_FXAA:
		score += 0.9
	match int(cfg.get("shadow_atlas_size", 2048)):
		2048: score += 4.5
		4096: score += 9.0
	score += float(int(cfg.get("shadow_soft_quality", 3))) * 1.4
	score += float(int(cfg.get("truss_shadows_level", 0))) * 2.5
	if bool(cfg.get("ssao_enabled", false)): score += 5.0 * px_mult
	if bool(cfg.get("ssil_enabled", false)): score += 7.0 * px_mult
	if bool(cfg.get("ssr_enabled", false)): score += 4.5 * px_mult
	if bool(cfg.get("volumetric_fog_enabled", false)): score += 4.5
	if bool(cfg.get("reflection_probe_enabled", false)): score += 1.5
	if bool(cfg.get("dof_enabled", false)): score += 1.5
	score += float(int(cfg.get("grass_shell_count", 0))) * 2.1 * px_mult
	score += float(int(cfg.get("crowd_target", 3000))) / 6800.0 * 6.0
	score += float(int(cfg.get("rain_count", 0))) / 3400.0 * 4.5
	score += float(int(cfg.get("lens_fx_level", 0))) * 1.2
	var pct := clampi(roundi(score * 0.80), 10, 120)
	var label := "Light"
	if pct >= 95:
		label = "Extreme"
	elif pct >= 72:
		label = "Heavy"
	elif pct >= 48:
		label = "Balanced"
	return {"percent": pct, "label": label}

func apply_renderer_globals() -> void:
	if is_headless():
		return
	var cfg := get_config()
	var atlas_size := int(cfg["shadow_atlas_size"])
	RenderingServer.directional_shadow_atlas_set_size(atlas_size, true)
	var soft_q := int(cfg.get("shadow_soft_quality", RenderingServer.SHADOW_QUALITY_SOFT_HIGH)) as RenderingServer.ShadowQuality
	RenderingServer.directional_soft_shadow_filter_set_quality(soft_q)
	var vsync := int(cfg.get("vsync_mode", DisplayServer.VSYNC_ENABLED)) as DisplayServer.VSyncMode
	DisplayServer.window_set_vsync_mode(vsync)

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
	var scale := float(cfg.get("scaling_3d_scale", 1.0))
	var requested_mode := int(cfg.get("scaling_3d_mode", Viewport.SCALING_3D_MODE_BILINEAR))
	# Guard Godot 4.8: FSR/FSR2 are strictly for upscaling (scale <= 1.0).
	if scale > 1.001 and (requested_mode == Viewport.SCALING_3D_MODE_FSR or requested_mode == Viewport.SCALING_3D_MODE_FSR2):
		requested_mode = Viewport.SCALING_3D_MODE_BILINEAR
	vp.msaa_3d = int(cfg.get("msaa_3d", Viewport.MSAA_DISABLED)) as Viewport.MSAA
	vp.use_taa = bool(cfg.get("use_taa", false))
	vp.screen_space_aa = int(cfg.get("screen_space_aa", Viewport.SCREEN_SPACE_AA_DISABLED)) as Viewport.ScreenSpaceAA
	vp.scaling_3d_mode = requested_mode as Viewport.Scaling3DMode
	vp.scaling_3d_scale = scale

static func _detect_default_preset() -> QualityPreset:
	var method := str(ProjectSettings.get_setting("rendering/renderer/rendering_method", "forward_plus")).to_lower()
	if method == "forward_plus":
		return QualityPreset.ULTRA
	return QualityPreset.HIGH
