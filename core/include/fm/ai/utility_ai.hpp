#pragma once
#include <cstdint>
#include "fm/ai/team_phase.hpp"
#include "fm/model/match_state.hpp"

namespace fm {

namespace AI {

// Per-tick stack-allocated spatial cache shared across Layer 3 evaluations (zero heap allocations).
struct TickSpatialCache {
    float cross_dist_sq[11][11];       // Home slot (0..10) x Away local slot (0..10)
    float nearest_opp_dist_sq[22];     // Nearest active opponent squared distance per slot
    uint8_t nearest_opp_slot[22];      // Nearest active opponent slot index per slot
    float second_last_opp_att_x[2];    // Second-last opponent attacking X for Home [0] and Away [1]
    uint8_t dismissed_count[2];        // Number of sent_off players for Home [0] and Away [1]
    bool valid{false};

    void build(const MatchState& state) noexcept;
};

void evaluate_agent_utility(MatchState& state, uint8_t player_index);
void evaluate_agent_utility(MatchState& state, uint8_t player_index, TeamPhase phase);
void evaluate_agent_utility(MatchState& state, uint8_t player_index, TeamPhase phase, const TickSpatialCache* cache);

} // namespace AI
} // namespace fm
