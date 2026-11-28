extends Node
class_name AnimationDirector

const FLOATS_PER_EVENT: int = 6

# Exact enum mapping matching core/include/fm/model/match_event.hpp
const EVT_KICKOFF: int = 0
const EVT_PASS: int = 1
const EVT_PASS_COMPLETE: int = 2
const EVT_PASS_INTERCEPTED: int = 3
const EVT_DRIBBLE: int = 4
const EVT_TACKLE_WON: int = 5
const EVT_SHOT: int = 6
const EVT_SHOT_ON_TARGET: int = 7
const EVT_SAVE: int = 8
const EVT_GOAL: int = 9
const EVT_OUT_TOUCHLINE: int = 10
const EVT_OUT_GOAL_LINE: int = 11
const EVT_CORNER: int = 12
const EVT_GOAL_KICK: int = 13
const EVT_THROW_IN: int = 14
const EVT_HALF_TIME: int = 15
const EVT_FULL_TIME: int = 16
const EVT_TACTICAL_CHANGE: int = 17

const PASS_LEAD_TICKS: int = 4
const SHOT_LEAD_TICKS: int = 5
const TACKLE_LEAD_TICKS: int = 4
const SAVE_LEAD_TICKS: int = 5
const GOAL_CELEBRATE_DELAY_TICKS: int = 2
const CELEBRATION_RADIUS_M: float = 15.0

var triggers: Array[Dictionary] = []
var next_event_index: int = 0
var last_processed_tick: int = -1

func clear() -> void:
	triggers.clear()
	next_event_index = 0
	last_processed_tick = -1

func reset_cursor(target_tick: int = 0) -> void:
	last_processed_tick = target_tick
	next_event_index = _binary_search_trigger_index(target_tick)

func get_trigger_count() -> int:
	return triggers.size()

func load_events_packed(packed: PackedFloat32Array, bridge: Node) -> void:
	triggers.clear()
	var event_count: int = packed.size() / FLOATS_PER_EVENT
	for i in range(event_count):
		var base := i * FLOATS_PER_EVENT
		var evt_tick := int(round(packed[base + 0]))
		var evt_type := int(round(packed[base + 1]))
		var primary_slot := int(round(packed[base + 2]))
		var secondary_slot := int(round(packed[base + 3]))

		if primary_slot < 0 or primary_slot >= 22:
			continue

		match evt_type:
			EVT_PASS:
				triggers.append({
					"trigger_tick": maxi(0, evt_tick - PASS_LEAD_TICKS),
					"event_tick": evt_tick,
					"event_type": evt_type,
					"slot": primary_slot,
					"secondary_slot": secondary_slot,
					"action": &"Pass",
					"essential": false,
				})
			EVT_SHOT:
				triggers.append({
					"trigger_tick": maxi(0, evt_tick - SHOT_LEAD_TICKS),
					"event_tick": evt_tick,
					"event_type": evt_type,
					"slot": primary_slot,
					"secondary_slot": secondary_slot,
					"action": &"Shoot",
					"essential": true,
				})
			EVT_TACKLE_WON:
				triggers.append({
					"trigger_tick": maxi(0, evt_tick - TACKLE_LEAD_TICKS),
					"event_tick": evt_tick,
					"event_type": evt_type,
					"slot": primary_slot,
					"secondary_slot": secondary_slot,
					"action": &"Tackle",
					"essential": false,
				})
			EVT_SAVE:
				var dive_action := _resolve_gk_dive_side(bridge, evt_tick, primary_slot)
				triggers.append({
					"trigger_tick": maxi(0, evt_tick - SAVE_LEAD_TICKS),
					"event_tick": evt_tick,
					"event_type": evt_type,
					"slot": primary_slot,
					"secondary_slot": secondary_slot,
					"action": dive_action,
					"essential": true,
				})
			EVT_GOAL:
				triggers.append({
					"trigger_tick": evt_tick + GOAL_CELEBRATE_DELAY_TICKS,
					"event_tick": evt_tick,
					"event_type": evt_type,
					"slot": primary_slot,
					"secondary_slot": secondary_slot,
					"action": &"Celebrate",
					"essential": true,
				})

	triggers.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["trigger_tick"]) != int(b["trigger_tick"]):
			return int(a["trigger_tick"]) < int(b["trigger_tick"])
		return int(a["event_tick"]) < int(b["event_tick"])
	)
	reset_cursor(0)

func _resolve_gk_dive_side(bridge: Node, evt_tick: int, gk_slot: int) -> StringName:
	if not bridge or not bridge.has_method("get_frame_data"):
		return &"GK_Dive_Right"
	var frame: PackedFloat32Array = bridge.get_frame_data(evt_tick)
	if frame.size() < 93:
		return &"GK_Dive_Right"

	var ball_3d := Vector3(frame[1], frame[3], -frame[2])
	var gk_base := 5 + gk_slot * 4
	var gk_pos_3d := Vector3(frame[gk_base + 0], 0.0, -frame[gk_base + 1])
	var theta := frame[gk_base + 2]

	# Forward in 3D = (cos(theta), 0, -sin(theta)); Right = Forward x Up = (sin(theta), 0, cos(theta))
	var gk_right := Vector3(sin(theta), 0.0, cos(theta))
	var dot_val := (ball_3d - gk_pos_3d).dot(gk_right)
	return &"GK_Dive_Right" if dot_val >= 0.0 else &"GK_Dive_Left"

func process_tick(
	current_tick: int,
	playback_speed: float,
	is_playing: bool,
	force_discontinuous: bool,
	player_nodes: Array
) -> void:
	if force_discontinuous or last_processed_tick < 0 or abs(current_tick - last_processed_tick) > 10 or current_tick < last_processed_tick:
		for p in player_nodes:
			if p and p.has_method("clear_one_shots"):
				p.clear_one_shots()
		next_event_index = _binary_search_trigger_index(current_tick)
		last_processed_tick = current_tick
		return

	if not is_playing and current_tick == last_processed_tick:
		return

	while next_event_index < triggers.size():
		var trig: Dictionary = triggers[next_event_index]
		var trig_tick: int = int(trig["trigger_tick"])
		if trig_tick > current_tick:
			break
		next_event_index += 1

		var essential: bool = bool(trig["essential"])
		if playback_speed > 4.0 and not essential:
			continue

		var slot: int = int(trig["slot"])
		var action: StringName = trig["action"]
		if slot >= 0 and slot < player_nodes.size():
			var p_node: Node = player_nodes[slot]
			if p_node and p_node.has_method("trigger_action"):
				p_node.trigger_action(action)
			if action == &"Celebrate" and p_node is Node3D:
				_trigger_nearby_teammate_celebrations(slot, (p_node as Node3D).position, player_nodes)

	last_processed_tick = current_tick

func _trigger_nearby_teammate_celebrations(scorer_slot: int, scorer_pos: Vector3, player_nodes: Array) -> void:
	var team_start := 0 if scorer_slot < 11 else 11
	var team_end := mini(team_start + 11, player_nodes.size())
	for i in range(team_start, team_end):
		if i == scorer_slot:
			continue
		var mate := player_nodes[i] as Node3D
		if mate and mate.position.distance_to(scorer_pos) <= CELEBRATION_RADIUS_M:
			if mate.has_method("trigger_action"):
				mate.trigger_action(&"Celebrate")

func _binary_search_trigger_index(target_tick: int) -> int:
	var lo: int = 0
	var hi: int = triggers.size()
	while lo < hi:
		var mid := (lo + hi) >> 1
		if int(triggers[mid]["trigger_tick"]) < target_tick:
			lo = mid + 1
		else:
			hi = mid
	return lo

