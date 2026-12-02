#pragma once
#include "fm/ai/team_phase.hpp"
#include "fm/model/match_state.hpp"

namespace fm {

namespace AI {

void evaluate_agent_utility(MatchState& state, uint8_t player_index);
void evaluate_agent_utility(MatchState& state, uint8_t player_index, TeamPhase phase);

} // namespace AI
} // namespace fm
