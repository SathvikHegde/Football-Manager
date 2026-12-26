extends CanvasLayer
class_name BroadcastLensFX3D

const LENS_SHADER: Shader = preload("res://shaders/broadcast_lens.gdshader")
const GraphicsSettingsScript = preload("res://scripts/graphics_settings_3d.gd")

var rect: ColorRect = null
var mat: ShaderMaterial = null
var is_headless: bool = false

var quality_level: int = 2
var is_classic_2d: bool = false
var night_factor: float = 0.0
var golden_factor: float = 0.0
var rain_base_factor: float = 0.0
var cinema_factor: float = 0.0
var current_cam_mode: int = 0
var is_celebration_or_replay: bool = false
var tower_positions: Array[Vector3] = []
var tower_uv_buf: Array[Vector4] = []
var camera_ref: Camera3D = null

func _init() -> void:
	layer = 2
	tower_uv_buf.resize(4)
	for i in range(4):
		tower_uv_buf[i] = Vector4(0.5, 0.5, 0.0, 0.0)

func _ready() -> void:
	is_headless = GraphicsSettingsScript.is_headless()
	mat = ShaderMaterial.new()
	mat.shader = LENS_SHADER
	mat.set_shader_parameter("tower_uv", tower_uv_buf)

	rect = ColorRect.new()
	rect.name = "BroadcastLensOverlay"
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.material = mat
	rect.color = Color(1.0, 1.0, 1.0, 1.0)
	add_child(rect)
	_sync_visibility()

func _exit_tree() -> void:
	if rect:
		rect.material = null
	mat = null
	camera_ref = null

func setup(p_camera: Camera3D, p_tower_positions: Array[Vector3]) -> void:
	camera_ref = p_camera
	tower_positions = p_tower_positions.duplicate()

func set_quality_level(lvl: int) -> void:
	quality_level = clampi(lvl, 0, 2)
	if mat:
		mat.set_shader_parameter("quality_level", quality_level)
	_sync_visibility()

func set_ca_strength(val: float) -> void:
	if mat:
		mat.set_shader_parameter("ca_strength", clampf(val, 0.0, 0.0018))

func set_classic_2d(p_is_2d: bool) -> void:
	is_classic_2d = p_is_2d
	_sync_visibility()

func set_cinema_factor(val: float) -> void:
	cinema_factor = clampf(val, 0.0, 1.0)
	if mat:
		mat.set_shader_parameter("cinema_factor", cinema_factor)

func set_camera_context(cam_mode: int, tight_moment: bool) -> void:
	current_cam_mode = cam_mode
	is_celebration_or_replay = tight_moment

func set_weather_state(p_night: float, p_golden: float, p_rain: float, p_flare_tint: Color) -> void:
	night_factor = clampf(p_night, 0.0, 1.0)
	golden_factor = clampf(p_golden, 0.0, 1.0)
	rain_base_factor = clampf(p_rain, 0.0, 1.0)
	if mat:
		mat.set_shader_parameter("night_factor", night_factor)
		mat.set_shader_parameter("golden_factor", golden_factor)
		mat.set_shader_parameter("flare_tint", p_flare_tint)
		mat.set_shader_parameter("vignette_strength", 0.16 if (night_factor > 0.5) else 0.10)

func _sync_visibility() -> void:
	var show := (quality_level >= 1) and (not is_classic_2d) and (not is_headless)
	visible = show
	if rect:
		rect.visible = show

func _process(_delta: float) -> void:
	if not visible or not mat:
		return

	# Scale rain-on-lens droplets down heavily in wide Tactical 3D and boost gently in tight dramatic views
	var rain_scale := 0.55
	if is_celebration_or_replay:
		rain_scale = 0.95
	elif current_cam_mode == 1: # TACTICAL_3D
		rain_scale = 0.16
	elif current_cam_mode == 2: # BEHIND_GOAL
		rain_scale = 0.85
	mat.set_shader_parameter("rain_factor", rain_base_factor * rain_scale)

	# Unproject the 4 floodlight tower lamp world positions into screen UV space
	var vp := get_viewport()
	var vp_size := vp.get_visible_rect().size if vp else Vector2(1280.0, 720.0)
	var flare_power := maxf(night_factor, golden_factor * 0.58)
	for i in range(4):
		if camera_ref and i < tower_positions.size() and flare_power > 0.01:
			var wp := tower_positions[i]
			if camera_ref.is_position_behind(wp):
				tower_uv_buf[i] = Vector4(0.5, 0.5, 0.0, 0.0)
			else:
				var sp := camera_ref.unproject_position(wp)
				var u := sp.x / maxf(vp_size.x, 1.0)
				var v := sp.y / maxf(vp_size.y, 1.0)
				# Fade gracefully as tower leaves upper frame margin [-0.18 .. 1.18]
				var fx := 1.0 - smoothstep(0.45, 0.68, absf(u - 0.5))
				var fy := 1.0 - smoothstep(0.45, 0.68, absf(v - 0.5))
				var edge_fade := clampf(fx * fy, 0.0, 1.0)
				tower_uv_buf[i] = Vector4(u, v, edge_fade, flare_power)
		else:
			tower_uv_buf[i] = Vector4(0.5, 0.5, 0.0, 0.0)

	mat.set_shader_parameter("tower_uv", tower_uv_buf)

