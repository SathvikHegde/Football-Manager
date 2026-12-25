#pragma once
#include <vector>
#include "fm/math/vec2.hpp"
#include "fm/model/match_event.hpp"
#include "fm/model/match_state.hpp"

namespace fm {

namespace AI {

[[nodiscard]] float compute_shot_xg(const MatchState& state,
                                    uint8_t shooter_slot,
                                    const Vec2& shot_origin,
                                    bool is_header = false,
                                    bool is_penalty = false);

void execute_action(MatchState& state, uint8_t player_index);
void execute_action(MatchState& state, uint8_t player_index, std::vector<MatchEvent>& events);
void execute_set_piece_shot(MatchState& state,
                            uint8_t taker_slot,
                            bool is_penalty,
                            std::vector<MatchEvent>& events);
// Stage 5D: Aerial header execution (returns 0.0=knockdown, 1.0=headed shot, 2.0=clearance)
float execute_header(MatchState& state,
                     uint8_t winner_slot,
                     bool contested,
                     int8_t loser_slot,
                     std::vector<MatchEvent>& events);

} // namespace AI
} // namespace fm
