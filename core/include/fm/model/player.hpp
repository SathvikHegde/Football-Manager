#pragma once
#include <cstdint>
#include "fm/math/vec2.hpp"
#include "fm/model/attributes.hpp"

namespace fm {

enum class ActionType : uint8_t {
    Idle, Move, Pass, Dribble, Shoot, Tackle, Intercept, Shield, Save
};

enum class RoleId : uint8_t {
    Goalkeeper, CenterBack, FullBack, Midfielder, Winger, Forward
};

struct PlayerAgent {
    uint8_t slot_index{0};           // 0..21 (0..10 Home, 11..21 Away; 0 and 11 are GKs)
    uint32_t player_id{0};
    uint8_t team_id{0};              // 0 = Home, 1 = Away
    RoleId role{RoleId::Midfielder};
    Vec2 position{0.0f, 0.0f};
    Vec2 velocity{0.0f, 0.0f};
    float facing_rad{0.0f};
    float stamina_pct{1.0f};         // 1.0 (fully rested) -> 0.0 (exhausted)
    ActionType current_action{ActionType::Idle};
    uint16_t action_cooldown_ticks{0};
    uint16_t tackle_cooldown_ticks{0};
    uint16_t ball_control_ticks{0};  // Trap/control dwell before releasing pass or shot on fast incoming balls
    uint16_t carry_commit_ticks{0};  // Remaining commitment to an active unpressed carry/dribble phase
    uint16_t shield_hold_ticks{0};   // Continuous ticks spent shielding (prevents multi-second corner stalls)
    Vec2 move_target{0.0f, 0.0f};
    PlayerAttributes attrs{};

    // Stage 2: Utility AI execution intent targets
    int8_t action_target_slot{-1};
    Vec2 action_target_pos{0.0f, 0.0f};

    // Stage 5C: Match discipline & dismissal state
    uint8_t yellow_cards{0};
    bool sent_off{false};

    [[nodiscard]] constexpr bool operator==(const PlayerAgent& o) const = default;
};

} // namespace fm
