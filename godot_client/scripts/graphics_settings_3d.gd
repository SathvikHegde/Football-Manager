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
const SECTION_AUDIO: String = "audio"
const KEY_AUDIO_MUTED: String = "muted"
const SECTION_PRESENTATION: String = "presentation"
const KEY_INTRO_FLYOVER: String = "intro_flyover"

const PRESET_NAMES: Array[String] = ["Medium", "High", "Ultra", "Extreme"]
const PRESET_SHORT_NAMES: Array[String] = ["Med", "High", "Ultra", "Max"]

const PRESET_CONFIGS: Dictionary = {
	QualityPreset.MEDIUM: {
		"shadow_atlas_size": 1024,
		"msaa_3d": Viewport.MSAA_DISABLED,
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
		"msaa_3d": Viewport.MSAA_2X,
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
		"msaa_3d": Viewport.MSAA_4X,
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
		"msaa_3d": Viewport.MSAA_4X,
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
var audio_muted: bool = false
var intro_flyover_enabled: bool = true

static func is_headless() -> bool:
	var disp := DisplayServer.get_name().to_lower()
	return disp == "headless" or OS.has_feature("headless")

func load_prefs() -> QualityPreset:
	var default_preset := _detect_default_preset()
	var cfg := ConfigFile.new()
	var err := cfg.load(PREFS_PATH)
	if err == OK:
		var saved := int(cfg.get_value(SECTION_NAME, KEY_PRESET, default_preset))
		current_preset = clampi(saved, QualityPreset.MEDIUM, QualityPreset.EXTREME) as QualityPreset
		audio_muted = bool(cfg.get_value(SECTION_AUDIO, KEY_AUDIO_MUTED, false))
		intro_flyover_enabled = bool(cfg.get_value(SECTION_PRESENTATION, KEY_INTRO_FLYOVER, true))
	else:
		current_preset = default_preset
		audio_muted = false
		intro_flyover_enabled = true
	return current_preset

func save_prefs() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value(SECTION_NAME, KEY_PRESET, int(current_preset))
	cfg.set_value(SECTION_AUDIO, KEY_AUDIO_MUTED, audio_muted)
	cfg.set_value(SECTION_PRESENTATION, KEY_INTRO_FLYOVER, intro_flyover_enabled)
	var err := cfg.save(PREFS_PATH)
	if err != OK:
		push_warning("[GraphicsSettings3D] Failed to save prefs to %s (err=%d)" % [PREFS_PATH, err])

func is_audio_muted() -> bool:
	return audio_muted

func set_audio_muted(muted: bool, persist: bool = true) -> void:
	audio_muted = muted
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

func apply_viewport_settings(vp: Viewport) -> void:
	if is_headless() or vp == null:
		return
	var cfg := get_config()
	vp.msaa_3d = int(cfg.get("msaa_3d", Viewport.MSAA_DISABLED)) as Viewport.MSAA
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = float(cfg.get("scaling_3d_scale", 1.0))
	vp.use_taa = false

static func _detect_default_preset() -> QualityPreset:
	var method := str(ProjectSettings.get_setting("rendering/renderer/rendering_method", "forward_plus")).to_lower()
	if method == "forward_plus":
		return QualityPreset.ULTRA
	return QualityPreset.HIGH
