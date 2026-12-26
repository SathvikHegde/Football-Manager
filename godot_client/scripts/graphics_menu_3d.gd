extends PanelContainer
class_name GraphicsMenu3D

signal menu_closed()

const Pitch3DScript = preload("res://scripts/pitch_renderer_3d.gd")

const PANEL_WIDTH: float = 516.0
const SCALE_OPTIONS: Array[float] = [0.75, 0.85, 1.0, 1.25, 1.50]
const SHADOW_SIZES: Array[int] = [1024, 2048, 4096]
const SHADOW_SOFT_NAMES: Array[String] = ["Hard", "Very Low", "Low", "Medium", "High", "Ultra"]
const MSAA_NAMES: Array[String] = ["Off", "2x", "4x", "8x"]
const SSAA_NAMES: Array[String] = ["Off", "FXAA", "SMAA"]
const SCALE_MODE_VALUES: Array[int] = [
	Viewport.SCALING_3D_MODE_BILINEAR,
	Viewport.SCALING_3D_MODE_FSR,
	Viewport.SCALING_3D_MODE_FSR2,
]
const SCALE_MODE_NAMES: Array[String] = ["Bilinear", "FSR 1", "FSR 2"]
const VSYNC_NAMES: Array[String] = ["Off", "On", "Adaptive"]
const TRUSS_NAMES: Array[String] = ["Off", "Golden Hour", "Day + Golden"]
const LENS_NAMES: Array[String] = ["Off", "Basic", "Full"]
const TURF_NAMES: Array[String] = ["Basic", "Full"]
const FX_NAMES: Array[String] = ["Low", "High"]
const OFFICIALS_NAMES: Array[String] = ["Off", "Ref Only", "Ref + Linesmen"]
const WEATHER_NAMES: Array[String] = [
	"Crisp Daylight",
	"Golden Hour",
	"Overcast",
	"Floodlit Night",
	"Night Rain",
]

var pitch_3d: Pitch3DScript = null
var playback: Node = null
var syncing_ui: bool = false
var row_index: int = 0

var perf_label: Label = null
var load_label: Label = null
var load_bar: ProgressBar = null
var load_fill_style: StyleBoxFlat = null
var vram_label: Label = null
var vram_bar: ProgressBar = null
var vram_fill_style: StyleBoxFlat = null
var vram_detail_label: Label = null
var detected_vram_total_mb: float = 0.0
var adapter_name_str: String = ""
var preset_buttons: Array[Button] = []
var custom_badge_btn: Button = null
var reset_btn: Button = null
var scale_mode_note: Label = null

var quick_aa_buttons: Array[Dictionary] = []
var controls: Dictionary = {}
var slider_val_labels: Dictionary = {}

var active_preset_style: StyleBoxFlat = null
var inactive_preset_style: StyleBoxFlat = null
var active_aa_style: StyleBoxFlat = null
var inactive_aa_style: StyleBoxFlat = null

var perf_accum: float = 0.0
var perf_frames: int = 0

func _ready() -> void:
	name = "GraphicsMenu"
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP

	# Right-docked drawer so the entire 3D pitch stays visible live on the left!
	anchor_left = 1.0
	anchor_right = 1.0
	anchor_top = 0.0
	anchor_bottom = 1.0
	offset_left = -(PANEL_WIDTH + 12.0)
	offset_right = -12.0
	offset_top = 48.0
	offset_bottom = -50.0
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	grow_vertical = Control.GROW_DIRECTION_BOTH

	_init_adapter_info()
	_init_styles()
	_build_ui()

func _init_adapter_info() -> void:
	if DisplayServer.get_name().to_lower() == "headless" or OS.has_feature("headless"):
		adapter_name_str = "Headless"
		detected_vram_total_mb = 0.0
		return
	adapter_name_str = RenderingServer.get_video_adapter_name()
	detected_vram_total_mb = _parse_adapter_vram_mb(adapter_name_str)

static func _parse_adapter_vram_mb(name_str: String) -> float:
	var rx := RegEx.new()
	if rx.compile("(?i)\\((\\d+(?:\\.\\d+)?)\\s*(GB|MB)\\)") != OK:
		return 0.0
	var m := rx.search(name_str)
	if m == null:
		return 0.0
	var val := m.get_string(1).to_float()
	var unit := m.get_string(2).to_upper()
	return val * 1024.0 if unit == "GB" else val

func _update_vram_readout() -> void:
	if not vram_label or not vram_bar:
		return
	if DisplayServer.get_name().to_lower() == "headless" or OS.has_feature("headless"):
		vram_label.text = "VRAM: N/A (headless)"
		vram_bar.value = 0.0
		if vram_detail_label:
			vram_detail_label.text = "Renderer: Dummy"
		return
	var total_b := float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED))
	var tex_b := float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED))
	var buf_b := float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED))
	var total_mb := total_b / 1048576.0
	var tex_mb := tex_b / 1048576.0
	var buf_mb := buf_b / 1048576.0
	var other_mb := maxf(0.0, total_mb - tex_mb - buf_mb)

	if detected_vram_total_mb > 0.0:
		vram_label.text = "VRAM: %d / %d MB" % [roundi(total_mb), roundi(detected_vram_total_mb)]
		vram_bar.max_value = detected_vram_total_mb
	else:
		vram_label.text = "VRAM USED: %d MB" % roundi(total_mb)
		vram_bar.max_value = maxf(2048.0, ceilf(total_mb * 1.25 / 512.0) * 512.0)
	vram_bar.value = clampf(total_mb, 0.0, vram_bar.max_value)

	if vram_fill_style:
		var ratio := total_mb / maxf(vram_bar.max_value, 1.0)
		if ratio >= 0.82:
			vram_fill_style.bg_color = Color(0.92, 0.30, 0.26)
		elif ratio >= 0.60:
			vram_fill_style.bg_color = Color(0.96, 0.72, 0.18)
		else:
			vram_fill_style.bg_color = Color(0.28, 0.68, 0.96)

	if vram_detail_label:
		vram_detail_label.text = "Tex: %d MB  |  Buf: %d MB  |  Other: %d MB  |  %s" % [
			roundi(tex_mb), roundi(buf_mb), roundi(other_mb), adapter_name_str
		]

func _process(delta: float) -> void:
	if not visible:
		return
	perf_accum += delta
	perf_frames += 1
	if perf_accum >= 0.25 and perf_frames > 0:
		var avg_ms := (perf_accum / float(perf_frames)) * 1000.0
		var fps := 1000.0 / maxf(avg_ms, 0.001)
		if perf_label:
			perf_label.text = "%.1f ms  |  %d FPS" % [avg_ms, roundi(fps)]
		_update_vram_readout()
		perf_accum = 0.0
		perf_frames = 0

func setup(p_pitch_3d: Pitch3DScript, p_playback: Node) -> void:
	pitch_3d = p_pitch_3d
	playback = p_playback
	if pitch_3d:
		if pitch_3d.has_signal("graphics_settings_changed") and not pitch_3d.graphics_settings_changed.is_connected(refresh_from_state):
			pitch_3d.graphics_settings_changed.connect(refresh_from_state)
		if pitch_3d.weather_controller and not pitch_3d.weather_controller.weather_changed.is_connected(_on_weather_changed):
			pitch_3d.weather_controller.weather_changed.connect(_on_weather_changed)
	refresh_from_state()

func toggle_menu() -> bool:
	set_menu_visible(not visible)
	return visible

func set_menu_visible(show_it: bool) -> void:
	if visible == show_it:
		return
	visible = show_it
	if show_it:
		perf_accum = 0.0
		perf_frames = 0
		refresh_from_state()

func _on_weather_changed(_p: int, _n: String, _w: float) -> void:
	if visible:
		refresh_from_state()

func _init_styles() -> void:
	var panel_bg := StyleBoxFlat.new()
	panel_bg.bg_color = Color(0.045, 0.062, 0.098, 0.985)
	panel_bg.border_width_left = 2
	panel_bg.border_width_top = 1
	panel_bg.border_width_right = 1
	panel_bg.border_width_bottom = 1
	panel_bg.border_color = Color(0.95, 0.78, 0.22, 0.62)
	panel_bg.corner_radius_top_left = 8
	panel_bg.corner_radius_top_right = 8
	panel_bg.corner_radius_bottom_right = 8
	panel_bg.corner_radius_bottom_left = 8
	panel_bg.content_margin_left = 14.0
	panel_bg.content_margin_top = 12.0
	panel_bg.content_margin_right = 14.0
	panel_bg.content_margin_bottom = 12.0
	add_theme_stylebox_override("panel", panel_bg)

	active_preset_style = StyleBoxFlat.new()
	active_preset_style.bg_color = Color(0.86, 0.66, 0.14, 0.95)
	active_preset_style.border_width_left = 1
	active_preset_style.border_width_top = 1
	active_preset_style.border_width_right = 1
	active_preset_style.border_width_bottom = 1
	active_preset_style.border_color = Color(1.0, 0.90, 0.45, 1.0)
	active_preset_style.corner_radius_top_left = 4
	active_preset_style.corner_radius_top_right = 4
	active_preset_style.corner_radius_bottom_right = 4
	active_preset_style.corner_radius_bottom_left = 4
	active_preset_style.content_margin_left = 8.0
	active_preset_style.content_margin_right = 8.0
	active_preset_style.content_margin_top = 4.0
	active_preset_style.content_margin_bottom = 4.0

	inactive_preset_style = StyleBoxFlat.new()
	inactive_preset_style.bg_color = Color(0.11, 0.14, 0.20, 0.92)
	inactive_preset_style.border_width_left = 1
	inactive_preset_style.border_width_top = 1
	inactive_preset_style.border_width_right = 1
	inactive_preset_style.border_width_bottom = 1
	inactive_preset_style.border_color = Color(0.28, 0.36, 0.48, 0.65)
	inactive_preset_style.corner_radius_top_left = 4
	inactive_preset_style.corner_radius_top_right = 4
	inactive_preset_style.corner_radius_bottom_right = 4
	inactive_preset_style.corner_radius_bottom_left = 4
	inactive_preset_style.content_margin_left = 8.0
	inactive_preset_style.content_margin_right = 8.0
	inactive_preset_style.content_margin_top = 4.0
	inactive_preset_style.content_margin_bottom = 4.0

	active_aa_style = active_preset_style.duplicate()
	active_aa_style.bg_color = Color(0.18, 0.50, 0.88, 0.95)
	active_aa_style.border_color = Color(0.55, 0.80, 1.0, 1.0)
	inactive_aa_style = inactive_preset_style.duplicate()

	load_fill_style = StyleBoxFlat.new()
	load_fill_style.bg_color = Color(0.28, 0.82, 0.44, 1.0)
	load_fill_style.corner_radius_top_left = 3
	load_fill_style.corner_radius_top_right = 3
	load_fill_style.corner_radius_bottom_right = 3
	load_fill_style.corner_radius_bottom_left = 3

	vram_fill_style = StyleBoxFlat.new()
	vram_fill_style.bg_color = Color(0.28, 0.68, 0.96, 1.0)
	vram_fill_style.corner_radius_top_left = 3
	vram_fill_style.corner_radius_top_right = 3
	vram_fill_style.corner_radius_bottom_right = 3
	vram_fill_style.corner_radius_bottom_left = 3

func _build_ui() -> void:
	var root_vbox := VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 8)
	add_child(root_vbox)

	# --- HEADER ---
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	root_vbox.add_child(header)

	var title := Label.new()
	title.text = "GRAPHICS SETTINGS"
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Color(1.0, 0.84, 0.22))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)

	perf_label = Label.new()
	perf_label.text = "-- ms  |  -- FPS"
	perf_label.add_theme_font_size_override("font_size", 12)
	perf_label.add_theme_color_override("font_color", Color(0.62, 0.84, 1.0))
	header.add_child(perf_label)

	var close_btn := Button.new()
	close_btn.text = "X"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.custom_minimum_size = Vector2(28, 24)
	close_btn.pressed.connect(func():
		set_menu_visible(false)
		emit_signal("menu_closed")
	)
	header.add_child(close_btn)

	# --- ESTIMATED GPU LOAD BAR ---
	var load_row := HBoxContainer.new()
	load_row.add_theme_constant_override("separation", 10)
	root_vbox.add_child(load_row)

	load_label = Label.new()
	load_label.text = "EST. GPU LOAD: 50% (Balanced)"
	load_label.add_theme_font_size_override("font_size", 11)
	load_label.add_theme_color_override("font_color", Color(0.78, 0.83, 0.90))
	load_label.custom_minimum_size = Vector2(188, 0)
	load_row.add_child(load_label)

	load_bar = ProgressBar.new()
	load_bar.min_value = 0.0
	load_bar.max_value = 120.0
	load_bar.value = 50.0
	load_bar.show_percentage = false
	load_bar.custom_minimum_size = Vector2(0, 12)
	load_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	load_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = Color(0.08, 0.11, 0.16, 1.0)
	bar_bg.corner_radius_top_left = 3
	bar_bg.corner_radius_top_right = 3
	bar_bg.corner_radius_bottom_right = 3
	bar_bg.corner_radius_bottom_left = 3
	load_bar.add_theme_stylebox_override("background", bar_bg)
	load_bar.add_theme_stylebox_override("fill", load_fill_style)
	load_row.add_child(load_bar)

	# --- LIVE VRAM USAGE BAR ---
	var vram_row := HBoxContainer.new()
	vram_row.add_theme_constant_override("separation", 10)
	root_vbox.add_child(vram_row)

	vram_label = Label.new()
	vram_label.text = "VRAM: -- MB"
	vram_label.add_theme_font_size_override("font_size", 11)
	vram_label.add_theme_color_override("font_color", Color(0.74, 0.86, 0.98))
	vram_label.custom_minimum_size = Vector2(188, 0)
	vram_row.add_child(vram_label)

	vram_bar = ProgressBar.new()
	vram_bar.min_value = 0.0
	vram_bar.max_value = 8192.0
	vram_bar.value = 0.0
	vram_bar.show_percentage = false
	vram_bar.custom_minimum_size = Vector2(0, 12)
	vram_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vram_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	vram_bar.add_theme_stylebox_override("background", bar_bg.duplicate())
	vram_bar.add_theme_stylebox_override("fill", vram_fill_style)
	vram_row.add_child(vram_bar)

	vram_detail_label = Label.new()
	vram_detail_label.text = ""
	vram_detail_label.add_theme_font_size_override("font_size", 10)
	vram_detail_label.add_theme_color_override("font_color", Color(0.56, 0.64, 0.74))
	vram_detail_label.clip_text = true
	root_vbox.add_child(vram_detail_label)

	# --- PRESET STRIP ---
	var preset_row := HBoxContainer.new()
	preset_row.add_theme_constant_override("separation", 5)
	root_vbox.add_child(preset_row)

	var p_names := ["Medium", "High", "Ultra", "Extreme"]
	preset_buttons.clear()
	for i in range(p_names.size()):
		var btn := Button.new()
		btn.text = p_names[i]
		btn.focus_mode = Control.FOCUS_NONE
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.add_theme_font_size_override("font_size", 12)
		var preset_idx := i
		btn.pressed.connect(func():
			if pitch_3d:
				pitch_3d.set_quality_preset(preset_idx, true)
		)
		preset_row.add_child(btn)
		preset_buttons.append(btn)

	custom_badge_btn = Button.new()
	custom_badge_btn.text = "Custom"
	custom_badge_btn.focus_mode = Control.FOCUS_NONE
	custom_badge_btn.disabled = true
	custom_badge_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	custom_badge_btn.add_theme_font_size_override("font_size", 12)
	preset_row.add_child(custom_badge_btn)

	var sep_top := HSeparator.new()
	root_vbox.add_child(sep_top)

	# --- SCROLLABLE OPTIONS ---
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root_vbox.add_child(scroll)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 2)
	scroll.add_child(list)

	# CATEGORY 1: DISPLAY & ANTI-ALIASING
	_add_section_header(list, "DISPLAY & ANTI-ALIASING")
	_add_quick_aa_row(list)
	_add_option_row(list, "msaa_3d", "MSAA 3D", MSAA_NAMES, "Hardware multisampling on polygon edges")
	_add_toggle_row(list, "use_taa", "Temporal AA (TAA)", "Smooths shader shimmer; slightly softer motion/labels")
	_add_option_row(list, "screen_space_aa", "Post-Process AA", SSAA_NAMES, "FXAA (fast) or SMAA (crisper edge filter)")
	_add_scale_option_row(list)
	_add_scaling_mode_row(list)
	_add_option_row(list, "vsync_mode", "VSync", VSYNC_NAMES, "Disable for uncapped FPS benchmarking")

	# CATEGORY 2: SHADOWS & LIGHTING
	_add_section_header(list, "SHADOWS & LIGHTING")
	_add_shadow_size_row(list)
	_add_option_row(list, "shadow_soft_quality", "Shadow Softness", SHADOW_SOFT_NAMES, "Directional soft-shadow filter quality")
	_add_slider_row(list, "shadow_max_dist", "Shadow Distance", 80.0, 160.0, 5.0, func(v: float) -> String: return "%d m" % roundi(v))
	_add_toggle_row(list, "shadow_expand_wide", "Auto-Expand (Wide Cams)", "Widen shadow range in Tactical 3D / Free Orbit / Intro")
	_add_option_row(list, "truss_shadows_level", "Roof Truss Shadows", TRUSS_NAMES, "Sunlight cast through stadium roof trusses")
	_add_slider_row(list, "contact_shadow_scale", "Contact Shadows", 0.50, 1.25, 0.05, func(v: float) -> String: return "%.2fx" % v)
	_add_toggle_row(list, "reflection_probe_enabled", "Reflection Probe", "Stadium environment reflections for wet turf/kits")

	# CATEGORY 3: POST-PROCESSING & LENS FX
	_add_section_header(list, "POST-PROCESSING & LENS FX")
	_add_toggle_row(list, "ssao_enabled", "SSAO (Ambient Occlusion)", "Contact darkening in bowls & around boots")
	_add_toggle_row(list, "ssil_enabled", "SSIL (Indirect Light)", "Subtle bounce lighting across stands & pitch")
	_add_toggle_row(list, "ssr_enabled", "Wet Surface SSR", "Screen-space reflections during rain")
	_add_toggle_row(list, "volumetric_fog_enabled", "Volumetric Fog", "Floodlight & golden-hour atmospheric haze")
	_add_toggle_row(list, "dof_enabled", "Depth of Field", "Bokeh blur during goal celebrations & replays")
	_add_option_row(list, "lens_fx_level", "Broadcast Lens FX", LENS_NAMES, "Anamorphic flares, vignette & rain-on-lens drops")
	_add_slider_row(list, "ca_strength", "Chromatic Aberration", 0.0, 0.0015, 0.00005, func(v: float) -> String: return "%.5f" % v)

	# CATEGORY 4: PITCH, CROWD & ATMOSPHERE
	_add_section_header(list, "PITCH, CROWD & ATMOSPHERE")
	_add_option_row(list, "turf_detail_level", "Turf Micro-Detail", TURF_NAMES, "Anisotropic mowing sheen & rain ripples")
	_add_slider_row(list, "grass_shell_count", "3D Grass Shells", 0.0, 9.0, 1.0, func(v: float) -> String: return "Off" if roundi(v) == 0 else "%d layers" % roundi(v))
	_add_toggle_row(list, "scuff_enabled", "Dynamic Turf Scuffs", "Slide tackles, skids, GK dives & chalk smears")
	_add_slider_row(list, "crowd_target", "Crowd Density", 1000.0, 6800.0, 200.0, func(v: float) -> String: return "%d" % roundi(v))
	_add_slider_row(list, "flash_count", "Camera Flashes", 0.0, 240.0, 20.0, func(v: float) -> String: return "%d" % roundi(v))
	_add_slider_row(list, "rain_count", "Rain Density", 0.0, 3400.0, 200.0, func(v: float) -> String: return "%d" % roundi(v))
	_add_slider_row(list, "splash_count", "Rain Splash Density", 0.0, 600.0, 40.0, func(v: float) -> String: return "%d" % roundi(v))
	_add_option_row(list, "fx_level", "FX Particle Detail", FX_NAMES, "Turf spray, pyro confetti & rooster-tail density")
	_add_option_row(list, "officials_level", "Match Officials", OFFICIALS_NAMES, "Center referee & touchline assistant referees")
	_add_toggle_row(list, "warmup_subs_enabled", "Warm-Up Substitutes", "Bibbed subs jogging on touchline apron")

	# CATEGORY 5: PRESENTATION
	_add_section_header(list, "PRESENTATION")
	_add_weather_row(list)
	_add_intro_toggle_row(list)
	_add_labels_toggle_row(list)

	# --- FOOTER ---
	var sep_bot := HSeparator.new()
	root_vbox.add_child(sep_bot)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 8)
	root_vbox.add_child(footer)

	var hint := Label.new()
	hint.text = "Live apply & auto-saved"
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Color(0.60, 0.66, 0.74))
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(hint)

	reset_btn = Button.new()
	reset_btn.text = "Reset to Preset"
	reset_btn.focus_mode = Control.FOCUS_NONE
	reset_btn.add_theme_font_size_override("font_size", 12)
	reset_btn.pressed.connect(func():
		if pitch_3d:
			pitch_3d.reset_graphics_to_preset(true)
	)
	footer.add_child(reset_btn)

	var done_btn := Button.new()
	done_btn.text = "Done (F10)"
	done_btn.focus_mode = Control.FOCUS_NONE
	done_btn.add_theme_font_size_override("font_size", 12)
	done_btn.pressed.connect(func():
		set_menu_visible(false)
		emit_signal("menu_closed")
	)
	footer.add_child(done_btn)

func _add_section_header(parent: VBoxContainer, text: String) -> void:
	row_index = 0
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_top", 8)
	pad.add_theme_constant_override("margin_bottom", 2)
	parent.add_child(pad)
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", Color(0.95, 0.78, 0.28))
	pad.add_child(lbl)

func _make_row(parent: VBoxContainer, title_text: String, tip: String = "") -> HBoxContainer:
	var bg := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1.0, 1.0, 1.0, 0.045 if (row_index % 2 == 0) else 0.015)
	sb.corner_radius_top_left = 3
	sb.corner_radius_top_right = 3
	sb.corner_radius_bottom_right = 3
	sb.corner_radius_bottom_left = 3
	sb.content_margin_left = 8.0
	sb.content_margin_right = 8.0
	sb.content_margin_top = 4.0
	sb.content_margin_bottom = 4.0
	bg.add_theme_stylebox_override("panel", sb)
	if tip != "":
		bg.tooltip_text = tip
	row_index += 1
	parent.add_child(bg)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 8)
	bg.add_child(hbox)

	var lbl := Label.new()
	lbl.text = title_text
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", Color(0.90, 0.93, 0.97))
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(lbl)
	return hbox

func _add_quick_aa_row(parent: VBoxContainer) -> void:
	var bg := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.12, 0.19, 0.65)
	sb.corner_radius_top_left = 4
	sb.corner_radius_top_right = 4
	sb.corner_radius_bottom_right = 4
	sb.corner_radius_bottom_left = 4
	sb.content_margin_left = 6.0
	sb.content_margin_right = 6.0
	sb.content_margin_top = 5.0
	sb.content_margin_bottom = 5.0
	bg.add_theme_stylebox_override("panel", sb)
	row_index += 1
	parent.add_child(bg)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	bg.add_child(vbox)

	var cap := Label.new()
	cap.text = "Quick AA Compare"
	cap.add_theme_font_size_override("font_size", 11)
	cap.add_theme_color_override("font_color", Color(0.68, 0.80, 0.96))
	vbox.add_child(cap)

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 4)
	vbox.add_child(hb)

	var presets: Array[Dictionary] = [
		{"label": "Off", "msaa": Viewport.MSAA_DISABLED, "taa": false, "ssaa": Viewport.SCREEN_SPACE_AA_DISABLED},
		{"label": "FXAA", "msaa": Viewport.MSAA_DISABLED, "taa": false, "ssaa": Viewport.SCREEN_SPACE_AA_FXAA},
		{"label": "SMAA", "msaa": Viewport.MSAA_DISABLED, "taa": false, "ssaa": Viewport.SCREEN_SPACE_AA_SMAA},
		{"label": "TAA", "msaa": Viewport.MSAA_DISABLED, "taa": true, "ssaa": Viewport.SCREEN_SPACE_AA_DISABLED},
		{"label": "MSAA 4x", "msaa": Viewport.MSAA_4X, "taa": false, "ssaa": Viewport.SCREEN_SPACE_AA_DISABLED},
		{"label": "4x+SMAA", "msaa": Viewport.MSAA_4X, "taa": false, "ssaa": Viewport.SCREEN_SPACE_AA_SMAA},
	]
	quick_aa_buttons.clear()
	for p in presets:
		var b := Button.new()
		b.text = str(p["label"])
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 11)
		var msaa_v: int = p["msaa"]
		var taa_v: bool = p["taa"]
		var ssaa_v: int = p["ssaa"]
		b.pressed.connect(func():
			if not pitch_3d:
				return
			pitch_3d.set_graphics_setting("msaa_3d", msaa_v, false)
			pitch_3d.set_graphics_setting("use_taa", taa_v, false)
			pitch_3d.set_graphics_setting("screen_space_aa", ssaa_v, true)
		)
		hb.add_child(b)
		quick_aa_buttons.append({"btn": b, "msaa": msaa_v, "taa": taa_v, "ssaa": ssaa_v})

func _add_option_row(parent: VBoxContainer, key: String, title_text: String, items: Array[String], tip: String = "") -> void:
	var hbox := _make_row(parent, title_text, tip)
	var opt := OptionButton.new()
	opt.focus_mode = Control.FOCUS_NONE
	opt.custom_minimum_size = Vector2(158, 0)
	opt.add_theme_font_size_override("font_size", 12)
	for i in range(items.size()):
		opt.add_item(items[i], i)
	opt.item_selected.connect(func(idx: int):
		if syncing_ui or not pitch_3d:
			return
		pitch_3d.set_graphics_setting(key, idx, true)
	)
	hbox.add_child(opt)
	controls[key] = opt

func _add_scale_option_row(parent: VBoxContainer) -> void:
	var hbox := _make_row(parent, "Resolution Scale", "Internal 3D render scale (>1.0x supersamples cleanly)")
	var opt := OptionButton.new()
	opt.focus_mode = Control.FOCUS_NONE
	opt.custom_minimum_size = Vector2(158, 0)
	opt.add_theme_font_size_override("font_size", 12)
	for i in range(SCALE_OPTIONS.size()):
		opt.add_item("%.2fx" % SCALE_OPTIONS[i], i)
	opt.item_selected.connect(func(idx: int):
		if syncing_ui or not pitch_3d:
			return
		var sc := SCALE_OPTIONS[clampi(idx, 0, SCALE_OPTIONS.size() - 1)]
		pitch_3d.set_graphics_setting("scaling_3d_scale", sc, true)
	)
	hbox.add_child(opt)
	controls["scaling_3d_scale"] = opt

func _add_scaling_mode_row(parent: VBoxContainer) -> void:
	var hbox := _make_row(parent, "Scaling Mode", "FSR 1 / FSR 2 apply when Resolution Scale <= 1.00x")
	scale_mode_note = Label.new()
	scale_mode_note.text = ""
	scale_mode_note.add_theme_font_size_override("font_size", 10)
	scale_mode_note.add_theme_color_override("font_color", Color(0.95, 0.72, 0.30))
	hbox.add_child(scale_mode_note)
	var opt := OptionButton.new()
	opt.focus_mode = Control.FOCUS_NONE
	opt.custom_minimum_size = Vector2(158, 0)
	opt.add_theme_font_size_override("font_size", 12)
	for i in range(SCALE_MODE_NAMES.size()):
		opt.add_item(SCALE_MODE_NAMES[i], i)
	opt.item_selected.connect(func(idx: int):
		if syncing_ui or not pitch_3d:
			return
		pitch_3d.set_graphics_setting("scaling_3d_mode", SCALE_MODE_VALUES[clampi(idx, 0, SCALE_MODE_VALUES.size() - 1)], true)
	)
	hbox.add_child(opt)
	controls["scaling_3d_mode"] = opt

func _add_shadow_size_row(parent: VBoxContainer) -> void:
	var hbox := _make_row(parent, "Shadow Resolution", "Directional sun shadow atlas resolution")
	var opt := OptionButton.new()
	opt.focus_mode = Control.FOCUS_NONE
	opt.custom_minimum_size = Vector2(158, 0)
	opt.add_theme_font_size_override("font_size", 12)
	for i in range(SHADOW_SIZES.size()):
		opt.add_item("%d" % SHADOW_SIZES[i], i)
	opt.item_selected.connect(func(idx: int):
		if syncing_ui or not pitch_3d:
			return
		pitch_3d.set_graphics_setting("shadow_atlas_size", SHADOW_SIZES[clampi(idx, 0, SHADOW_SIZES.size() - 1)], true)
	)
	hbox.add_child(opt)
	controls["shadow_atlas_size"] = opt

func _add_toggle_row(parent: VBoxContainer, key: String, title_text: String, tip: String = "") -> void:
	var hbox := _make_row(parent, title_text, tip)
	var chk := CheckButton.new()
	chk.focus_mode = Control.FOCUS_NONE
	chk.toggled.connect(func(on: bool):
		if syncing_ui or not pitch_3d:
			return
		pitch_3d.set_graphics_setting(key, on, true)
	)
	hbox.add_child(chk)
	controls[key] = chk

func _add_slider_row(parent: VBoxContainer, key: String, title_text: String, min_v: float, max_v: float, step_v: float, fmt: Callable) -> void:
	var hbox := _make_row(parent, title_text)
	var slider := HSlider.new()
	slider.min_value = min_v
	slider.max_value = max_v
	slider.step = step_v
	slider.focus_mode = Control.FOCUS_NONE
	slider.custom_minimum_size = Vector2(138, 0)
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	var val_lbl := Label.new()
	val_lbl.custom_minimum_size = Vector2(68, 0)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val_lbl.add_theme_font_size_override("font_size", 11)
	val_lbl.add_theme_color_override("font_color", Color(0.84, 0.90, 0.98))

	slider.value_changed.connect(func(v: float):
		val_lbl.text = str(fmt.call(v))
		if syncing_ui or not pitch_3d:
			return
		if step_v >= 1.0:
			pitch_3d.set_graphics_setting(key, roundi(v), true)
		else:
			pitch_3d.set_graphics_setting(key, v, true)
	)
	hbox.add_child(slider)
	hbox.add_child(val_lbl)
	controls[key] = slider
	slider_val_labels[key] = {"lbl": val_lbl, "fmt": fmt}

func _add_weather_row(parent: VBoxContainer) -> void:
	var hbox := _make_row(parent, "Weather / Lighting", "Preview lighting & weather live (N cycles)")
	var opt := OptionButton.new()
	opt.focus_mode = Control.FOCUS_NONE
	opt.custom_minimum_size = Vector2(158, 0)
	opt.add_theme_font_size_override("font_size", 12)
	for i in range(WEATHER_NAMES.size()):
		opt.add_item(WEATHER_NAMES[i], i)
	opt.item_selected.connect(func(idx: int):
		if syncing_ui or not pitch_3d:
			return
		pitch_3d.set_weather_preset(idx)
	)
	hbox.add_child(opt)
	controls["__weather"] = opt

func _add_intro_toggle_row(parent: VBoxContainer) -> void:
	var hbox := _make_row(parent, "Pre-Match Flyover", "Play stadium intro flyover on match launch")
	var chk := CheckButton.new()
	chk.focus_mode = Control.FOCUS_NONE
	chk.toggled.connect(func(on: bool):
		if syncing_ui or not pitch_3d:
			return
		pitch_3d.set_intro_flyover_enabled(on, true)
	)
	hbox.add_child(chk)
	controls["__intro"] = chk

func _add_labels_toggle_row(parent: VBoxContainer) -> void:
	var hbox := _make_row(parent, "Player ID Labels", "Floating 3D jersey numbers & carrier tag (L)")
	var chk := CheckButton.new()
	chk.focus_mode = Control.FOCUS_NONE
	chk.toggled.connect(func(on: bool):
		if syncing_ui or not playback:
			return
		if playback.has_method("set_3d_labels_visible"):
			playback.set_3d_labels_visible(on)
	)
	hbox.add_child(chk)
	controls["__labels"] = chk

func refresh_from_state() -> void:
	if not pitch_3d:
		return
	syncing_ui = true
	var cfg: Dictionary = pitch_3d.get_effective_graphics_config()
	var preset_idx: int = int(pitch_3d.get_quality_preset())
	var is_custom: bool = bool(pitch_3d.is_graphics_custom())

	for i in range(preset_buttons.size()):
		var active := (not is_custom) and (i == preset_idx)
		preset_buttons[i].add_theme_stylebox_override("normal", active_preset_style if active else inactive_preset_style)
		preset_buttons[i].add_theme_color_override("font_color", Color(0.08, 0.08, 0.08) if active else Color(0.90, 0.93, 0.97))

	if custom_badge_btn:
		custom_badge_btn.add_theme_stylebox_override("disabled", active_preset_style if is_custom else inactive_preset_style)
		custom_badge_btn.add_theme_color_override("font_disabled_color", Color(0.08, 0.08, 0.08) if is_custom else Color(0.45, 0.50, 0.58))
		custom_badge_btn.text = "Custom*" if is_custom else "Custom"
	if reset_btn:
		reset_btn.disabled = not is_custom

	var load_info: Dictionary = pitch_3d.get_graphics_load_info()
	var pct := int(load_info.get("percent", 50))
	var lbl_str := str(load_info.get("label", "Balanced"))
	if load_label:
		load_label.text = "EST. GPU LOAD: %d%% (%s)" % [pct, lbl_str]
	if load_bar:
		load_bar.value = float(clampi(pct, 0, 120))
	if load_fill_style:
		if pct >= 95:
			load_fill_style.bg_color = Color(0.92, 0.30, 0.26)
		elif pct >= 72:
			load_fill_style.bg_color = Color(0.96, 0.72, 0.18)
		elif pct >= 48:
			load_fill_style.bg_color = Color(0.46, 0.84, 0.36)
		else:
			load_fill_style.bg_color = Color(0.24, 0.78, 0.62)

	# Sync quick AA highlight buttons
	var cur_msaa := int(cfg.get("msaa_3d", 0))
	var cur_taa := bool(cfg.get("use_taa", false))
	var cur_ssaa := int(cfg.get("screen_space_aa", 0))
	for entry in quick_aa_buttons:
		var match_it := (cur_msaa == int(entry["msaa"]) and cur_taa == bool(entry["taa"]) and cur_ssaa == int(entry["ssaa"]))
		var btn: Button = entry["btn"]
		if btn:
			btn.add_theme_stylebox_override("normal", active_aa_style if match_it else inactive_aa_style)

	# Sync regular controls
	for key in controls.keys():
		if key.begins_with("__"):
			continue
		var ctrl: Node = controls[key]
		if not cfg.has(key):
			continue
		var val: Variant = cfg[key]
		if ctrl is CheckButton:
			(ctrl as CheckButton).set_pressed_no_signal(bool(val))
		elif ctrl is HSlider:
			(ctrl as HSlider).set_value_no_signal(float(val))
			if slider_val_labels.has(key):
				var meta: Dictionary = slider_val_labels[key]
				(meta["lbl"] as Label).text = str((meta["fmt"] as Callable).call(float(val)))
		elif ctrl is OptionButton:
			var opt := ctrl as OptionButton
			if key == "scaling_3d_scale":
				var best_i := 2
				var best_d := 999.0
				for i in range(SCALE_OPTIONS.size()):
					var d := absf(SCALE_OPTIONS[i] - float(val))
					if d < best_d:
						best_d = d
						best_i = i
				opt.selected = best_i
			elif key == "scaling_3d_mode":
				var m_idx := SCALE_MODE_VALUES.find(int(val))
				opt.selected = maxi(0, m_idx)
			elif key == "shadow_atlas_size":
				var s_idx := SHADOW_SIZES.find(int(val))
				opt.selected = maxi(0, s_idx)
			else:
				opt.selected = clampi(int(val), 0, opt.item_count - 1)

	# Disable FSR hint when scale > 1.0
	var cur_scale := float(cfg.get("scaling_3d_scale", 1.0))
	var scale_mode_opt := controls.get("scaling_3d_mode") as OptionButton
	if scale_mode_opt:
		var is_supersample := cur_scale > 1.001
		scale_mode_opt.disabled = is_supersample
		if scale_mode_note:
			scale_mode_note.text = "(Bilinear >1x)" if is_supersample else ""

	if controls.has("__weather"):
		(controls["__weather"] as OptionButton).selected = clampi(pitch_3d.get_weather_preset(), 0, WEATHER_NAMES.size() - 1)
	if controls.has("__intro"):
		(controls["__intro"] as CheckButton).set_pressed_no_signal(pitch_3d.is_intro_flyover_enabled())
	if controls.has("__labels") and playback and playback.has_method("get_3d_labels_visible"):
		(controls["__labels"] as CheckButton).set_pressed_no_signal(bool(playback.get_3d_labels_visible()))

	_update_vram_readout()
	syncing_ui = false

