#pragma once
#include <array>
#include "fm/model/player.hpp"

namespace fm {

namespace PlayerKinematics {
    constexpr float MAX_TURN_RATE = 8.0f; // rad/s

    // Stage 5B: Soft player-to-player body separation (within SPEC_MATCH_ENGINE §5.2 bounds: 0.38-0.55m radius)
    constexpr float SEPARATION_RADIUS = 0.46f;
    constexpr float SEPARATION_MIN_SPACING = 2.0f * SEPARATION_RADIUS; // 0.92 m comfortable center-to-center spacing
    constexpr float SEPARATION_STIFFNESS = 0.55f;                      // Elastic push-out fraction per tick
    constexpr float SEPARATION_MAX_STEP = 0.22f;                       // Max displacement per player per tick (prevents jitter)

    float calculate_max_speed(const PlayerAttributes& attrs, float stamina_pct);
    float calculate_max_accel(const PlayerAttributes& attrs);
    void step(PlayerAgent& player, const Vec2& target_pos, float dt = 0.05f);
    void apply_soft_separation(std::array<PlayerAgent, 22>& players, int8_t pinned_slot = -1);
}

} // namespace fm

