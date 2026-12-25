extends Control
class_name MatchHUD

@onready var score_label: Label = $ScoreboardBar/ScoreboardHBox/ScoreLabel
@onready var clock_label: Label = $ScoreboardBar/ScoreboardHBox/ClockLabel
@onready var half_label: Label = $ScoreboardBar/ScoreboardHBox/HalfLabel
@onready var play_state_label: Label = $ScoreboardBar/ScoreboardHBox/PlayStateLabel
@onready var stats_label: Label = $EventPanel/Margin/VBox/StatsLabel
@onready var event_log: RichTextLabel = $EventPanel/Margin/VBox/EventLog

const MAX_LOG_LINES: int = 45

var all_events: Array = []
var last_rendered_tick: int = -1
var next_event_idx: int = 0
var shots_h: int = 0
var shots_a: int = 0
var passes_h: int = 0
var passes_a: int = 0
var saves_h: int = 0
var saves_a: int = 0
var visible_major_lines: PackedStringArray = []

const MAJOR_EVENT_TYPES := {
	0: true,  # Kickoff
	3: true,  # PassIntercepted
	5: true,  # TackleWon
	6: true,  # Shot
	7: true,  # ShotOnTarget
	8: true,  # Save
	9: true,  # Goal
	12: true, # Corner
	13: true, # GoalKick
	14: true, # ThrowIn
	15: true, # HalfTime
	16: true, # FullTime
	17: true, # TacticalChange
	18: true, # OwnGoal
	19: true, # ShotBlocked
	21: true, # WoodworkHit
	22: true, # Offside
	23: true, # Foul
	24: true, # YellowCard
	25: true, # RedCard
	26: true, # PenaltyAwarded
	27: true, # FreeKick
	28: true, # AerialDuel
	29: true  # Substitution
}

func _ready() -> void:
	if event_log:
		event_log.bbcode_enabled = true
		event_log.scroll_following = true

func _reset_event_tracking() -> void:
	next_event_idx = 0
	shots_h = 0
	shots_a = 0
	passes_h = 0
	passes_a = 0
	saves_h = 0
	saves_a = 0
	visible_major_lines.clear()

func setup_events(events: Array) -> void:
	all_events = events
	_reset_event_tracking()
	last_rendered_tick = -1
	if stats_label:
		stats_label.text = "Shots: 0 - 0  |  Saves: 0 - 0  |  Passes: 0 - 0"
	if event_log:
		event_log.text = ""

func _format_clock(tick: int) -> String:
	var total_seconds: int = int(float(tick) * 0.05)
	var mins: int = total_seconds / 60
	var secs: int = total_seconds % 60
	return "%02d:%02d" % [mins, secs]

func update_hud(tick: int, hud_state: Dictionary) -> void:
	var score_home: int = int(hud_state.get("score_home", 0))
	var score_away: int = int(hud_state.get("score_away", 0))
	var play_state_name: String = str(hud_state.get("play_state_name", "Open Play"))
	var play_state_id: int = int(hud_state.get("play_state", 1))
	var half_num: int = int(hud_state.get("half", 1))

	var home_form: String = str(hud_state.get("home_formation_name", "4-4-2"))
	var away_form: String = str(hud_state.get("away_formation_name", "4-4-2"))

	if score_label:
		score_label.text = "HOME (%s)  %d - %d  (%s) AWAY" % [home_form, score_home, score_away, away_form]

	if clock_label:
		clock_label.text = str(hud_state.get("clock_text", _format_clock(tick)))

	if half_label:
		if play_state_id == 7:
			half_label.text = "FT"
		elif play_state_id == 6:
			half_label.text = "HT"
		else:
			half_label.text = "1ST HALF" if half_num == 1 else "2ND HALF"

	if play_state_label:
		play_state_label.text = play_state_name.to_upper()
		match play_state_id:
			5: # GoalScored
				play_state_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.2, 1.0))
			1: # OpenPlay
				play_state_label.add_theme_color_override("font_color", Color(0.35, 1.0, 0.55, 1.0))
			6, 7: # HalfTime / FullTime
				play_state_label.add_theme_color_override("font_color", Color(0.85, 0.85, 0.95, 1.0))
			9: # Penalty
				play_state_label.add_theme_color_override("font_color", Color(1.0, 0.57, 0.0, 1.0))
			8, 10: # FreeKick / OffsideRestart
				play_state_label.add_theme_color_override("font_color", Color(0.95, 0.72, 0.35, 1.0))
			_: # Set pieces
				play_state_label.add_theme_color_override("font_color", Color(0.45, 0.85, 1.0, 1.0))

	if tick == last_rendered_tick and last_rendered_tick >= 0:
		return

	var reset_occurred: bool = (last_rendered_tick < 0) or (tick < last_rendered_tick)
	if tick < last_rendered_tick:
		_reset_event_tracking()
	last_rendered_tick = tick

	var stats_dirty: bool = false
	var log_dirty: bool = false

	while next_event_idx < all_events.size():
		var evt: Dictionary = all_events[next_event_idx]
		var evt_tick: int = int(evt.get("tick", 0))
		if evt_tick > tick:
			break
		next_event_idx += 1

		var etype: int = int(evt.get("type", -1))
		var team_id: int = int(evt.get("team_id", -1))

		if etype == 6: # Shot
			if team_id == 0:
				shots_h += 1
				stats_dirty = true
			elif team_id == 1:
				shots_a += 1
				stats_dirty = true
		elif etype == 2: # PassComplete
			if team_id == 0:
				passes_h += 1
				stats_dirty = true
			elif team_id == 1:
				passes_a += 1
				stats_dirty = true
		elif etype == 8: # Save
			if team_id == 0:
				saves_h += 1
				stats_dirty = true
			elif team_id == 1:
				saves_a += 1
				stats_dirty = true

		if MAJOR_EVENT_TYPES.has(etype):
			var ts := _format_clock(evt_tick)
			var msg := str(evt.get("message", ""))
			var color_hex := "#d8dee9"
			if etype == 9 or etype == 18: # Goal / OwnGoal
				color_hex = "#ffd54f"
			elif etype == 6 or etype == 7 or etype == 21: # Shot / SoT / WoodworkHit
				color_hex = "#88c0d0"
			elif etype == 8: # Save
				color_hex = "#a3be8c"
			elif etype == 15 or etype == 16: # HT / FT
				color_hex = "#ebcb8b"
			elif etype == 17: # TacticalChange
				color_hex = "#d08770"
			elif etype == 22: # Offside
				color_hex = "#b48ead"
			elif etype == 23: # Foul
				color_hex = "#e08b5a"
			elif etype == 24: # YellowCard
				color_hex = "#ffea00"
			elif etype == 25: # RedCard
				color_hex = "#ff5252"
			elif etype == 26: # PenaltyAwarded
				color_hex = "#ff9100"
			elif etype == 27: # FreeKick
				color_hex = "#81a1c1"
			elif etype == 28: # AerialDuel
				color_hex = "#9be0ff"
			elif etype == 29: # Substitution
				color_hex = "#5ef2b6"
			visible_major_lines.append("[color=%s][%s] %s[/color]" % [color_hex, ts, msg])
			log_dirty = true

	if (stats_dirty or reset_occurred) and stats_label:
		stats_label.text = "Shots: %d - %d  |  Saves: %d - %d  |  Passes: %d - %d" % [
			shots_h, shots_a, saves_h, saves_a, passes_h, passes_a
		]

	if (log_dirty or reset_occurred) and event_log:
		if visible_major_lines.size() > MAX_LOG_LINES:
			visible_major_lines = visible_major_lines.slice(
				visible_major_lines.size() - MAX_LOG_LINES,
				visible_major_lines.size()
			)
		event_log.text = "\n".join(visible_major_lines)
