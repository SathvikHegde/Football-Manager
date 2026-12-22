extends RefCounted
class_name GraphicsSettings3D

enum QualityPreset {
	MEDIUM = 0,
	HIGH = 1,
	ULTRA = 2,
}

const PREFS_PATH: String = "user://graphics_prefs.cfg"
const SECTION_NAME: String = "graphics"
const KEY_PRESET: String = "preset"

const PRESET_NAMES: Array[String] = ["Medium", "High", "Ultra"]
const PRESET_SHORT_NAMES: Array[String] = ["Med", "High", "Ultra"]

const PRESET_CONFIGS: Dictionary = {
	QualityPreset.MEDIUM: {
		"shadow_atlas_size": 1024,
		"ssao_enabled": false,
		"ssil_enabled": false,
		"ssr_enabled": false,
		"volumetric_fog_enabled": false,
		"reflection_probe_enabled": false,
		"turf_detail_level": 0,
		"contact_shadow_scale": 0.78,
		"fx_level": 0,
		"rain_count": 600,
		"splash_count": 120,
		"crowd_target": 3000,
		"dof_enabled": false,
		"flash_count": 0,
	},
	QualityPreset.HIGH: {
		"shadow_atlas_size": 2048,
		"ssao_enabled": true,
		"ssil_enabled": false,
		"ssr_enabled": false,
		"volumetric_fog_enabled": false,
		"reflection_probe_enabled": true,
		"turf_detail_level": 1,
		"contact_shadow_scale": 1.0,
		"fx_level": 1,
		"rain_count": 1600,
		"splash_count": 280,
		"crowd_target": 5200,
		"dof_enabled": true,
		"flash_count": 100,
	},
	QualityPreset.ULTRA: {
		"shadow_atlas_size": 4096,
		"ssao_enabled": true,
		"ssil_enabled": true,
		"ssr_enabled": true,
		"volumetric_fog_enabled": true,
		"reflection_probe_enabled": true,
		"turf_detail_level": 1,
		"contact_shadow_scale": 1.0,
		"fx_level": 1,
		"rain_count": 2600,
		"splash_count": 460,
		"crowd_target": 6400,
		"dof_enabled": true,
		"flash_count": 200,
	},
}

var current_preset: QualityPreset = QualityPreset.ULTRA

static func is_headless() -> bool:
	var disp := DisplayServer.get_name().to_lower()
	return disp == "headless" or OS.has_feature("headless")

func load_prefs() -> QualityPreset:
	var default_preset := _detect_default_preset()
	var cfg := ConfigFile.new()
	var err := cfg.load(PREFS_PATH)
	if err == OK:
		var saved := int(cfg.get_value(SECTION_NAME, KEY_PRESET, default_preset))
		current_preset = clampi(saved, QualityPreset.MEDIUM, QualityPreset.ULTRA) as QualityPreset
	else:
		current_preset = default_preset
	return current_preset

func save_prefs() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value(SECTION_NAME, KEY_PRESET, int(current_preset))
	var err := cfg.save(PREFS_PATH)
	if err != OK:
		push_warning("[GraphicsSettings3D] Failed to save prefs to %s (err=%d)" % [PREFS_PATH, err])

func set_preset(preset: int, persist: bool = true) -> QualityPreset:
	current_preset = clampi(preset, QualityPreset.MEDIUM, QualityPreset.ULTRA) as QualityPreset
	apply_renderer_globals()
	if persist:
		save_prefs()
	return current_preset

func get_preset() -> QualityPreset:
	return current_preset

func get_preset_name(preset: int = current_preset) -> String:
	var idx := clampi(preset, 0, PRESET_NAMES.size() - 1)
	return PRESET_NAMES[idx]

func get_config(preset: int = current_preset) -> Dictionary:
	var idx := clampi(preset, QualityPreset.MEDIUM, QualityPreset.ULTRA)
	return (PRESET_CONFIGS[idx] as Dictionary).duplicate()

func apply_renderer_globals() -> void:
	if is_headless():
		return
	var cfg := get_config()
	var atlas_size := int(cfg["shadow_atlas_size"])
	RenderingServer.directional_shadow_atlas_set_size(atlas_size, true)

static func _detect_default_preset() -> QualityPreset:
	var method := str(ProjectSettings.get_setting("rendering/renderer/rendering_method", "forward_plus")).to_lower()
	if method == "forward_plus":
		return QualityPreset.ULTRA
	return QualityPreset.HIGH

