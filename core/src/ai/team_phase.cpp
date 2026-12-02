#include "fm/ai/team_phase.hpp"

namespace fm {
namespace AI {

TeamPhase classify_phase(const MatchState& state, uint8_t team_id) {
    const int8_t tid = static_cast<int8_t>(team_id);
    const bool recent_turnover = (state.possession_change_tick > 0u) &&
                                 (state.tick >= state.possession_change_tick) &&
                                 ((state.tick - state.possession_change_tick) <= 60u) &&
                                 (state.last_possessing_team >= 0);

    if (state.ball.owner_slot >= 0) {
        const int8_t owner_team = (state.ball.owner_slot < 11) ? 0 : 1;
        if (recent_turnover) {
            return (owner_team == tid) ? TeamPhase::AttackingTransition : TeamPhase::DefensiveTransition;
        }
        return (owner_team == tid) ? TeamPhase::InPossession : TeamPhase::OutOfPossession;
    }

    // Ball is loose / in flight
    if (recent_turnover) {
        if (state.ball.last_touch_team == tid) {
            return TeamPhase::AttackingTransition;
        }
        if (state.ball.last_touch_team >= 0) {
            return TeamPhase::DefensiveTransition;
        }
    }

    if (state.ball.last_touch_team == tid) {
        return TeamPhase::InPossession;
    }
    return TeamPhase::OutOfPossession;
}

} // namespace AI
} // namespace fm
