#pragma once
#include "fm/ai/team_phase.hpp"
#include "fm/math/vec2.hpp"
#include "fm/model/match_state.hpp"

namespace fm {

namespace AI {

Vec2 compute_dynamic_anchor(const TacticalConfig& tactics,
                            uint8_t player_slot,
                            const Vec2& ball_pos,
                            bool in_possession,
                            float attack_dir = 1.0f,
                            RoleId role = RoleId::Midfielder);

Vec2 compute_dynamic_anchor(const TacticalConfig& tactics,
                            uint8_t player_slot,
                            const Vec2& ball_pos,
                            bool in_possession,
                            float attack_dir,
                            RoleId role,
                            TeamPhase phase);

Vec2 adjust_anchor_for_dismissals(const Vec2& anchor,
                                  const MatchState& state,
                                  uint8_t team_id,
                                  RoleId role,
                                  bool in_possession,
                                  float attack_dir);

} // namespace AI
} // namespace fm
