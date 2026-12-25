#pragma once
#include "fm/model/match_state.hpp"
#include "fm/model/match_event.hpp"
#include <vector>

namespace fm {

class MatchRules {
public:
    static void setup_kickoff(MatchState& state, uint8_t kicking_team);
    static void evaluate(MatchState& state, std::vector<MatchEvent>& events);
    static void execute_restart(MatchState& state, std::vector<MatchEvent>& events);

    // Stage 5C: Core laws helpers
    static float second_last_opponent_att_x(const MatchState& state, uint8_t attacking_team);
    static void capture_offside_snapshot(MatchState& state, uint8_t attacking_team, int8_t passer_slot);
    static void clear_offside_snapshot(MatchState& state);
    static void call_offside(MatchState& state, uint8_t offender_slot, std::vector<MatchEvent>& events);
    static Vec2 sent_off_park_position(uint8_t slot_index);
    static void dismiss_player(MatchState& state, uint8_t slot_index);
    static void award_foul(MatchState& state,
                           uint8_t fouler_slot,
                           uint8_t fouled_slot,
                           bool from_behind,
                           float rel_speed,
                           std::vector<MatchEvent>& events);

    // Stage 5D: Stoppage time & substitutions helpers
    static void add_stoppage_ticks(MatchState& state, uint32_t ticks) noexcept;
    static bool perform_substitution(MatchState& state,
                                     uint8_t team_id,
                                     uint8_t outgoing_slot,
                                     uint8_t bench_index,
                                     bool is_halftime,
                                     std::vector<MatchEvent>& events);
    static void evaluate_substitutions(MatchState& state,
                                       bool is_halftime,
                                       std::vector<MatchEvent>& events);
};

} // namespace fm
