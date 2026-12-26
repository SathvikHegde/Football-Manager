extends Node

const PlaybackScript = preload("res://scripts/match_playback_controller.gd")
const Pitch2DScript = preload("res://scripts/pitch_renderer.gd")
const Pitch3DScript = preload("res://scripts/pitch_renderer_3d.gd")
const MatchHUDScript = preload("res://scripts/match_hud.gd")
const CamRigScript = preload("res://scripts/camera_rig_3d.gd")
const ReplayDirectorScript = preload("res://scripts/replay_director_3d.gd")
const BroadcastLensScript = preload("res://scripts/broadcast_lens_fx_3d.gd")
const GraphicsMenuScript = preload("res://scripts/graphics_menu_3d.gd")

@onready var playback: PlaybackScript = $MatchPlaybackController
@onready var replay_director: ReplayDirectorScript = $ReplayDirector3D
@onready var broadcast_lens: BroadcastLensScript = $BroadcastLensLayer
@onready var view_container_2d: Node2D = $ViewContainer2D
@onready var pitch_view: Pitch2DScript = $ViewContainer2D/PitchView
@onready var view_container_3d: Node3D = $ViewContainer3D
@onready var pitch_3d: Pitch3DScript = $ViewContainer3D/Pitch3D
@onready var match_hud: MatchHUDScript = $UI/MatchHUD
@onready var top_bar_bg: Control = $UI/TopBarBg
@onready var top_bar: Control = $UI/TopBar
@onready var bottom_bar: Control = $UI/BottomBar
@onready var tactical_panel: Control = $UI/TacticalPanel
@onready var cinema_scorebug: Control = $UI/CinemaScorebug
@onready var cinema_score_text: Label = $UI/CinemaScorebug/HBox/ScoreText
@onready var cinema_clock_text: Label = $UI/CinemaScorebug/HBox/ClockText
@onready var cinema_half_text: Label = $UI/CinemaScorebug/HBox/HalfText
@onready var replay_badge: Control = $UI/ReplayBadge
@onready var replay_badge_label: Label = $UI/ReplayBadge/HBox/Label
@onready var replay_badge_dot: ColorRect = $UI/ReplayBadge/HBox/LiveDot
@onready var replay_wipe: ColorRect = $UI/ReplayWipe
@onready var goal_lower_third: Control = $UI/GoalLowerThird
@onready var lt_team_stripe: ColorRect = $UI/GoalLowerThird/HBox/TeamStripe
@onready var lt_title_label: Label = $UI/GoalLowerThird/HBox/VBox/TopRow/TitleLabel
@onready var lt_scorer_label: Label = $UI/GoalLowerThird/HBox/VBox/TopRow/ScorerLabel
@onready var lt_meta_label: Label = $UI/GoalLowerThird/HBox/VBox/MetaLabel
@onready var intro_skip_hint: Control = $UI/IntroSkipHint

@onready var play_pause_btn: Button = $UI/BottomBar/PlayPauseButton
@onready var step_back_btn: Button = $UI/BottomBar/StepBackButton
@onready var step_forward_btn: Button = $UI/BottomBar/StepForwardButton
@onready var scrub_slider: HSlider = $UI/BottomBar/ScrubSlider
@onready var speed_options: OptionButton = $UI/BottomBar/SpeedOptionButton
@onready var restart_btn: Button = $UI/BottomBar/RestartButton
@onready var new_seed_btn: Button = $UI/BottomBar/NewSeedButton
@onready var jump_0_btn: Button = $UI/BottomBar/Jump0Button
@onready var jump_ht_btn: Button = $UI/BottomBar/JumpHTButton
@onready var jump_60_btn: Button = $UI/BottomBar/Jump60Button
@onready var jump_75_btn: Button = $UI/BottomBar/Jump75Button

@onready var cam_broadcast_btn: Button = $UI/TopBar/ViewButtons/CamBroadcastBtn
@onready var cam_tactical_btn: Button = $UI/TopBar/ViewButtons/CamTacticalBtn
@onready var cam_goal_btn: Button = $UI/TopBar/ViewButtons/CamGoalBtn
@onready var cam_orbit_btn: Button = $UI/TopBar/ViewButtons/CamOrbitBtn
@onready var cam_2d_btn: Button = $UI/TopBar/ViewButtons/Cam2DBtn
@onready var labels_btn: Button = $UI/TopBar/ViewButtons/LabelsBtn
@onready var lighting_btn: Button = $UI/TopBar/ViewButtons/LightingBtn
@onready var quality_option: OptionButton = $UI/TopBar/ViewButtons/QualityOption
@onready var gfx_btn: Button = $UI/TopBar/ViewButtons/GfxBtn
@onready var replay_btn: Button = $UI/TopBar/ViewButtons/ReplayBtn
@onready var cinema_btn: Button = $UI/TopBar/ViewButtons/CinemaBtn
@onready var intro_btn: Button = $UI/TopBar/ViewButtons/IntroBtn
@onready var orbit_hint_label: Label = $UI/OrbitHintLabel

@onready var team_option: OptionButton = $UI/TacticalPanel/Margin/VBox/TeamRow/TeamOption
@onready var formation_option: OptionButton = $UI/TacticalPanel/Margin/VBox/FormationRow/FormationOption
@onready var line_slider: HSlider = $UI/TacticalPanel/Margin/VBox/LineRow/LineSlider
@onready var line_value: Label = $UI/TacticalPanel/Margin/VBox/LineRow/LineValue
@onready var press_slider: HSlider = $UI/TacticalPanel/Margin/VBox/PressRow/PressSlider
@onready var press_value: Label = $UI/TacticalPanel/Margin/VBox/PressRow/PressValue
@onready var apply_rollback_btn: Button = $UI/TacticalPanel/Margin/VBox/ApplyRollbackButton
@onready var rollback_status_label: Label = $UI/TacticalPanel/Margin/VBox/RollbackStatusLabel

@onready var tick_label: Label = $UI/TopBar/TickLabel
@onready var fps_label: Label = $UI/TopBar/FpsLabel
@onready var status_label: Label = $UI/TopBar/StatusLabel

var view_buttons: Array[Button] = []
var graphics_menu: GraphicsMenuScript = null
var cinema_mode_active: bool = false
var saved_labels_before_cinema: bool = true

func _ready() -> void:
	print("==================================================")
	print("Football Manager 3D & 2D Match Viewer (Stage 4.7C)")
	print("==================================================")

	view_buttons = [
		cam_broadcast_btn,
		cam_tactical_btn,
		cam_goal_btn,
		cam_orbit_btn,
		cam_2d_btn,
	]

	_setup_tactical_controls()
	_connect_playback_signals()
	_connect_ui_controls()

	playback.setup(view_container_2d, pitch_view, view_container_3d, pitch_3d, match_hud)
	playback.setup_intro_flyover(intro_skip_hint)
	if broadcast_lens and pitch_3d and pitch_3d.has_method("set_broadcast_lens"):
		pitch_3d.set_broadcast_lens(broadcast_lens)
	if replay_director:
		replay_director.setup(playback.camera_rig_3d, replay_wipe, replay_badge, replay_badge_label, replay_badge_dot)
		replay_director.setup_lower_third(goal_lower_third, lt_team_stripe, lt_title_label, lt_scorer_label, lt_meta_label)
		playback.setup_replay_director(replay_director)
	_setup_graphics_controls()
	var ok := playback.initialize_engine(12345)
	if not ok and status_label:
		status_label.text = "Warning: Bridge missing"

func _process(_delta: float) -> void:
	_update_ui_text()

func _input(event: InputEvent) -> void:
	if playback and playback.is_flyover_active():
		var skip_key := (event is InputEventKey and event.is_pressed() and not event.is_echo())
		var skip_click := (event is InputEventMouseButton and event.is_pressed())
		if skip_key or skip_click:
			playback.skip_flyover_if_active()
			get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.is_pressed() and not event.is_echo():
		match event.keycode:
			KEY_SPACE:
				playback.toggle_play_pause()
			KEY_LEFT:
				_on_step_back_pressed()
			KEY_RIGHT:
				_on_step_forward_pressed()
			KEY_R:
				playback.restart()
			KEY_1:
				_set_speed_index(0)
			KEY_2:
				_set_speed_index(1)
			KEY_3:
				_set_speed_index(2)
			KEY_4:
				_set_speed_index(3)
			KEY_5:
				_set_speed_index(4)
			KEY_F1:
				playback.set_view_mode(CamRigScript.CameraMode.BROADCAST)
			KEY_F2:
				playback.set_view_mode(CamRigScript.CameraMode.TACTICAL_3D)
			KEY_F3:
				playback.set_view_mode(CamRigScript.CameraMode.BEHIND_GOAL)
			KEY_F4:
				playback.set_view_mode(CamRigScript.CameraMode.FREE_ORBIT)
			KEY_F5:
				playback.set_view_mode(CamRigScript.CameraMode.CLASSIC_2D)
			KEY_V:
				playback.cycle_view_mode()
			KEY_L:
				_on_labels_toggled()
			KEY_N:
				_on_weather_cycled(-1 if event.shift_pressed else 1)
			KEY_G:
				_on_replay_toggled()
			KEY_F10:
				toggle_graphics_menu()
			KEY_H:
				toggle_cinema_mode()
			KEY_ESCAPE:
				if graphics_menu and graphics_menu.visible:
					set_graphics_menu_visible(false)
				elif cinema_mode_active:
					set_cinema_mode(false)
				elif replay_director and replay_director.is_active():
					replay_director.abort_replay(true)

func _connect_playback_signals() -> void:
	playback.match_loaded.connect(_on_match_loaded)
	playback.frame_updated.connect(_on_frame_updated)
	playback.playback_state_changed.connect(_on_playback_state_changed)
	playback.rollback_completed.connect(_on_rollback_completed)
	playback.view_mode_changed.connect(_on_view_mode_changed)

func _connect_ui_controls() -> void:
	if scrub_slider:
		scrub_slider.value_changed.connect(func(v: float): playback.scrub_to_frame(v))
		scrub_slider.drag_started.connect(func(): playback.set_scrubbing(true))
		scrub_slider.drag_ended.connect(func(_val): playback.set_scrubbing(false))

	if play_pause_btn:
		play_pause_btn.pressed.connect(func(): playback.toggle_play_pause())
		_update_play_pause_text(playback.is_playing)

	if step_back_btn:
		step_back_btn.pressed.connect(_on_step_back_pressed)
	if step_forward_btn:
		step_forward_btn.pressed.connect(_on_step_forward_pressed)
	if restart_btn:
		restart_btn.pressed.connect(func(): playback.restart())
	if new_seed_btn:
		new_seed_btn.pressed.connect(func(): playback.start_next_seed())

	if jump_0_btn:
		jump_0_btn.pressed.connect(func(): jump_to_tick(0))
	if jump_ht_btn:
		jump_ht_btn.pressed.connect(func(): jump_to_tick(playback.get_half_time_tick()))
	if jump_60_btn:
		jump_60_btn.pressed.connect(func(): jump_to_tick(72000))
	if jump_75_btn:
		jump_75_btn.pressed.connect(func(): jump_to_tick(90000))

	if speed_options:
		speed_options.clear()
		speed_options.add_item("1x Speed", 0)
		speed_options.add_item("2x Speed", 1)
		speed_options.add_item("4x Speed", 2)
		speed_options.add_item("8x Speed", 3)
		speed_options.add_item("16x Speed", 4)
		speed_options.item_selected.connect(func(idx: int): playback.set_speed_index(idx))

	for mode_idx in range(view_buttons.size()):
		var btn := view_buttons[mode_idx]
		if btn:
			btn.pressed.connect(func(): playback.set_view_mode(mode_idx))

	if labels_btn:
		labels_btn.pressed.connect(_on_labels_toggled)
	if lighting_btn:
		lighting_btn.pressed.connect(func(): _on_weather_cycled(1))
	if replay_btn:
		replay_btn.pressed.connect(_on_replay_toggled)
	if cinema_btn:
		cinema_btn.pressed.connect(toggle_cinema_mode)
	if intro_btn:
		intro_btn.pressed.connect(_on_intro_flyover_toggled)

func _on_match_loaded(_seed: int, total_ticks: int, meta: Dictionary) -> void:
	if scrub_slider:
		scrub_slider.min_value = 0
		scrub_slider.max_value = max(0, total_ticks - 1)
		scrub_slider.set_value_no_signal(0)
	_sync_tactical_controls_to_tick(0)
	_update_status_banner()
	if rollback_status_label:
		rollback_status_label.text = "Pre-simulated %d ticks (%d checkpoints)" % [
			total_ticks, int(meta.get("checkpoint_count", 0))
		]

func _on_frame_updated(tick: int, frame_float: float, hud_state: Dictionary) -> void:
	if scrub_slider and not playback.is_scrubbing:
		scrub_slider.set_value_no_signal(floor(frame_float))
	_update_cinema_scorebug(tick, hud_state)

func _update_cinema_scorebug(tick: int, hud_state: Dictionary) -> void:
	if cinema_score_text:
		cinema_score_text.text = "HOME  %d - %d  AWAY" % [
			int(hud_state.get("score_home", 0)),
			int(hud_state.get("score_away", 0))
		]
	if cinema_clock_text:
		cinema_clock_text.text = str(hud_state.get("clock_text", _format_clock(tick)))
	if cinema_half_text:
		var ps := int(hud_state.get("play_state", 1))
		if ps == 7:
			cinema_half_text.text = "FT"
		elif ps == 6:
			cinema_half_text.text = "HT"
		else:
			cinema_half_text.text = "1H" if int(hud_state.get("half", 1)) == 1 else "2H"

func _on_replay_toggled() -> void:
	if not replay_director:
		return
	var enabled_now := replay_director.toggle_enabled()
	if replay_btn:
		replay_btn.set_pressed_no_signal(enabled_now)

func toggle_cinema_mode() -> bool:
	set_cinema_mode(not cinema_mode_active)
	return cinema_mode_active

func set_cinema_mode(active: bool) -> void:
	if cinema_mode_active == active:
		return
	cinema_mode_active = active
	if active:
		set_graphics_menu_visible(false)
		saved_labels_before_cinema = playback.get_3d_labels_visible()
		playback.set_3d_labels_visible(false)
	else:
		playback.set_3d_labels_visible(saved_labels_before_cinema)
		if labels_btn:
			labels_btn.set_pressed_no_signal(saved_labels_before_cinema)

	var show_chrome := not active
	if top_bar_bg:
		top_bar_bg.visible = show_chrome
	if top_bar:
		top_bar.visible = show_chrome
	if bottom_bar:
		bottom_bar.visible = show_chrome
	if tactical_panel:
		tactical_panel.visible = show_chrome
	if match_hud:
		match_hud.visible = show_chrome
	if orbit_hint_label:
		orbit_hint_label.visible = show_chrome and (playback.current_view_mode == CamRigScript.CameraMode.FREE_ORBIT)
	if cinema_scorebug:
		cinema_scorebug.visible = active
	if broadcast_lens:
		broadcast_lens.set_cinema_factor(1.0 if active else 0.0)
	if replay_badge:
		replay_badge.position = Vector2(22.0, 68.0 if active else 94.0)

func is_cinema_mode() -> bool:
	return cinema_mode_active

func _on_playback_state_changed(playing: bool, _speed: float) -> void:
	_update_play_pause_text(playing)

func _on_rollback_completed(target_tick: int, sim_ms: float) -> void:
	if scrub_slider:
		scrub_slider.max_value = max(0, playback.total_frames - 1)
		scrub_slider.set_value_no_signal(float(target_tick))
	_update_status_banner()
	if rollback_status_label:
		rollback_status_label.text = "Rolled back @ %s (tick %d) in %.1f ms" % [
			_format_clock(target_tick), target_tick, sim_ms
		]

func _on_view_mode_changed(mode: int) -> void:
	for i in range(view_buttons.size()):
		var btn := view_buttons[i]
		if btn:
			btn.set_pressed_no_signal(i == mode)
	if orbit_hint_label:
		orbit_hint_label.visible = (not cinema_mode_active) and (mode == CamRigScript.CameraMode.FREE_ORBIT)
	if broadcast_lens:
		broadcast_lens.set_classic_2d(mode == CamRigScript.CameraMode.CLASSIC_2D)
	_update_status_banner()

func _on_labels_toggled() -> void:
	var visible_now := playback.toggle_3d_labels()
	if cinema_mode_active:
		saved_labels_before_cinema = visible_now
	if labels_btn:
		labels_btn.set_pressed_no_signal(visible_now)
	if graphics_menu and graphics_menu.visible:
		graphics_menu.refresh_from_state()

func _on_lighting_toggled() -> void:
	_on_weather_cycled(1)

func _on_weather_cycled(step: int) -> void:
	playback.cycle_weather_preset(step)
	if lighting_btn:
		lighting_btn.text = playback.get_weather_short_label()

func toggle_graphics_menu() -> bool:
	if not graphics_menu:
		return false
	var next := not graphics_menu.visible
	set_graphics_menu_visible(next)
	return next

func set_graphics_menu_visible(show_it: bool) -> void:
	if not graphics_menu:
		return
	graphics_menu.set_menu_visible(show_it)
	if gfx_btn:
		gfx_btn.set_pressed_no_signal(show_it)
	# Also ensure TopBar labels/intro toggles stay synced when closing menu
	if not show_it:
		if labels_btn and playback:
			labels_btn.set_pressed_no_signal(playback.get_3d_labels_visible())
		if intro_btn and playback:
			intro_btn.set_pressed_no_signal(playback.is_intro_flyover_enabled())

func _sync_quality_option_ui() -> void:
	if not quality_option:
		return
	var is_cust := (pitch_3d != null and pitch_3d.has_method("is_graphics_custom") and pitch_3d.is_graphics_custom())
	if is_cust:
		quality_option.selected = 4
	else:
		quality_option.selected = clampi(playback.get_quality_preset(), 0, 3)

func _setup_graphics_controls() -> void:
	if quality_option:
		quality_option.clear()
		quality_option.add_item("Med", 0)
		quality_option.add_item("High", 1)
		quality_option.add_item("Ultra", 2)
		quality_option.add_item("Max", 3)
		quality_option.add_item("Custom", 4)
		quality_option.set_item_disabled(4, true)
		_sync_quality_option_ui()
		quality_option.item_selected.connect(func(idx: int):
			if idx >= 0 and idx <= 3:
				playback.set_quality_preset(idx, true)
		)
	if gfx_btn:
		gfx_btn.pressed.connect(toggle_graphics_menu)
	if pitch_3d and pitch_3d.has_signal("quality_preset_changed") and not pitch_3d.quality_preset_changed.is_connected(_on_quality_preset_changed):
		pitch_3d.quality_preset_changed.connect(_on_quality_preset_changed)
	if pitch_3d and pitch_3d.has_signal("graphics_settings_changed") and not pitch_3d.graphics_settings_changed.is_connected(_on_graphics_settings_changed):
		pitch_3d.graphics_settings_changed.connect(_on_graphics_settings_changed)
	if pitch_3d and pitch_3d.weather_controller and not pitch_3d.weather_controller.weather_changed.is_connected(_on_weather_state_changed):
		pitch_3d.weather_controller.weather_changed.connect(_on_weather_state_changed)
	if lighting_btn:
		lighting_btn.text = playback.get_weather_short_label()
	if intro_btn:
		intro_btn.set_pressed_no_signal(playback.is_intro_flyover_enabled())
	var ui_layer := get_node_or_null("UI")
	if ui_layer and not graphics_menu:
		graphics_menu = GraphicsMenuScript.new()
		ui_layer.add_child(graphics_menu)
		graphics_menu.menu_closed.connect(func():
			if gfx_btn:
				gfx_btn.set_pressed_no_signal(false)
			if labels_btn and playback:
				labels_btn.set_pressed_no_signal(playback.get_3d_labels_visible())
			if intro_btn and playback:
				intro_btn.set_pressed_no_signal(playback.is_intro_flyover_enabled())
		)
		graphics_menu.setup(pitch_3d, playback)

func _on_intro_flyover_toggled() -> void:
	var on := playback.toggle_intro_flyover()
	if intro_btn:
		intro_btn.set_pressed_no_signal(on)
	if graphics_menu and graphics_menu.visible:
		graphics_menu.refresh_from_state()

func _on_quality_preset_changed(_preset: int) -> void:
	_sync_quality_option_ui()

func _on_graphics_settings_changed() -> void:
	_sync_quality_option_ui()

func _on_weather_state_changed(_preset: int, _preset_name: String, _wetness: float) -> void:
	if lighting_btn:
		lighting_btn.text = playback.get_weather_short_label()

func _on_step_back_pressed() -> void:
	playback.step_back()
	if scrub_slider:
		scrub_slider.set_value_no_signal(playback.current_frame_float)

func _on_step_forward_pressed() -> void:
	playback.step_forward()
	if scrub_slider:
		scrub_slider.set_value_no_signal(playback.current_frame_float)

func _set_speed_index(idx: int) -> void:
	if speed_options:
		speed_options.selected = idx
	playback.set_speed_index(idx)

func jump_to_tick(target_tick: int) -> void:
	playback.jump_to_tick(target_tick)
	var tick := playback.get_current_tick()
	if scrub_slider:
		scrub_slider.set_value_no_signal(float(tick))
	_sync_tactical_controls_to_tick(tick)

func _update_ui_text() -> void:
	var tick_int := playback.get_current_tick()
	if tick_label:
		tick_label.text = "Tick: %d / %d" % [tick_int, playback.total_frames]
	if fps_label:
		fps_label.text = "%d FPS" % Engine.get_frames_per_second()
	if apply_rollback_btn:
		apply_rollback_btn.text = "Apply & Resim @ %s" % _format_clock(tick_int)

func _update_play_pause_text(playing: bool) -> void:
	if play_pause_btn:
		play_pause_btn.text = "⏸ Pause" if playing else "▶ Play"

func _format_clock(tick: int) -> String:
	var total_seconds: int = int(float(tick) * 0.05)
	return "%02d:%02d" % [total_seconds / 60, total_seconds % 60]

func _setup_tactical_controls() -> void:
	if team_option:
		team_option.clear()
		team_option.add_item("Home (Blue)", 0)
		team_option.add_item("Away (Red)", 1)
		team_option.item_selected.connect(func(_idx): _sync_tactical_controls_to_tick(playback.get_current_tick()))

	if formation_option:
		formation_option.clear()
		formation_option.add_item("4-4-2", 0)
		formation_option.add_item("4-3-3", 1)
		formation_option.add_item("4-2-3-1", 2)
		formation_option.add_item("3-5-2", 3)
		formation_option.add_item("5-3-2", 4)

	if line_slider:
		line_slider.value_changed.connect(func(v):
			if line_value:
				line_value.text = "%.2f" % v
		)

	if press_slider:
		press_slider.value_changed.connect(func(v):
			if press_value:
				press_value.text = "%.2f" % v
		)

	if apply_rollback_btn:
		apply_rollback_btn.pressed.connect(_on_apply_rollback_pressed)

func _sync_tactical_controls_to_tick(tick: int) -> void:
	if not team_option:
		return
	var hud_state: Dictionary = playback.get_tick_hud_state(tick)
	if hud_state.is_empty():
		return
	var team_id: int = team_option.selected
	var form_key := "home_formation" if team_id == 0 else "away_formation"
	var line_key := "home_def_line" if team_id == 0 else "away_def_line"
	var press_key := "home_pressing" if team_id == 0 else "away_pressing"

	if formation_option:
		formation_option.selected = clampi(int(hud_state.get(form_key, 0)), 0, 4)
	if line_slider:
		var line_v := float(hud_state.get(line_key, 0.5))
		line_slider.set_value_no_signal(line_v)
		if line_value:
			line_value.text = "%.2f" % line_v
	if press_slider:
		var press_v := float(hud_state.get(press_key, 0.5))
		press_slider.set_value_no_signal(press_v)
		if press_value:
			press_value.text = "%.2f" % press_v

func _update_status_banner() -> void:
	if not status_label:
		return
	var summary: Dictionary = playback.get_status_summary()
	if summary.is_empty():
		return
	var mode_str := ""
	if playback.camera_rig_3d:
		mode_str = " | " + playback.camera_rig_3d.get_mode_name(playback.current_view_mode)
	status_label.text = "%s | %d CPs | %.1f ms%s" % [
		str(summary.get("version", "")),
		int(summary.get("checkpoints", 0)),
		float(summary.get("last_sim_ms", 0.0)),
		mode_str
	]

func _on_apply_rollback_pressed() -> void:
	var team_id := team_option.selected if team_option else 0
	var formation_id := formation_option.selected if formation_option else 0
	var def_line := float(line_slider.value) if line_slider else 0.5
	var pressing := float(press_slider.value) if press_slider else 0.5
	playback.apply_rollback(team_id, formation_id, def_line, pressing)
