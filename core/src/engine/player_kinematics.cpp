#include "fm/engine/player_kinematics.hpp"
#include "fm/engine/pitch.hpp"
#include "fm/math/det_math.hpp"
#include <algorithm>
#include <array>
#include <cmath>

namespace fm {

namespace PlayerKinematics {

namespace {
constexpr float PITCH_APRON_MARGIN = 1.5f;
constexpr float SEPARATION_EPS_SQ = 1e-6f;
constexpr float GK_SEPARATION_WEIGHT = 0.0f; // Keep GKs anchored on goal-line / angle bisector
} // namespace

float calculate_max_speed(const PlayerAttributes& attrs, float stamina_pct) {
    float pace_norm = attrs.norm(attrs.pace);
    return (6.0f + 3.2f * pace_norm) * (0.7f + 0.3f * stamina_pct);
}

float calculate_max_accel(const PlayerAttributes& attrs) {
    float accel_norm = attrs.norm(attrs.acceleration);
    return 2.5f + 2.5f * accel_norm; // m/s^2
}

void step(PlayerAgent& player, const Vec2& target_pos, float dt) {
    Vec2 to_target = target_pos - player.position;
    float dist = to_target.length();

    if (dist < 0.05f) {
        player.position = target_pos;
        player.velocity = Vec2{0.0f, 0.0f};
        return;
    }

    float max_speed = calculate_max_speed(player.attrs, player.stamina_pct);
    float max_accel = calculate_max_accel(player.attrs);

    Vec2 target_dir{to_target.x / dist, to_target.y / dist};
    Vec2 target_vel = target_dir * std::min(dist / dt, max_speed);

    Vec2 vel_diff = target_vel - player.velocity;
    float vel_diff_len = vel_diff.length();
    float req_accel = vel_diff_len / dt;

    Vec2 applied_accel = (req_accel > max_accel && req_accel > 0.0001f)
        ? Vec2{vel_diff.x / vel_diff_len, vel_diff.y / vel_diff_len} * max_accel
        : vel_diff * (1.0f / dt);

    player.velocity = player.velocity + applied_accel * dt;
    player.position = player.position + player.velocity * dt;

    Vec2 facing_target_vec = (target_dir.length_sq() > 0.01f) ? target_dir : player.velocity;
    if (facing_target_vec.length_sq() > 0.01f) {
        float target_angle = fm::math::atan2(facing_target_vec.y, facing_target_vec.x);
        float angle_diff = target_angle - player.facing_rad;
        constexpr float PI = 3.14159265358979323846f;
        constexpr float TWO_PI = 2.0f * PI;
        while (angle_diff > PI) angle_diff -= TWO_PI;
        while (angle_diff < -PI) angle_diff += TWO_PI;

        float max_turn = MAX_TURN_RATE * dt;
        player.facing_rad += std::clamp(angle_diff, -max_turn, max_turn);

        while (player.facing_rad > PI) player.facing_rad -= TWO_PI;
        while (player.facing_rad < -PI) player.facing_rad += TWO_PI;
    }
}

void apply_soft_separation(std::array<PlayerAgent, 22>& players, int8_t pinned_slot) {
    constexpr float min_dist = SEPARATION_MIN_SPACING;
    constexpr float min_dist_sq = min_dist * min_dist;
    constexpr float max_step_sq = SEPARATION_MAX_STEP * SEPARATION_MAX_STEP;

    std::array<Vec2, 22> deltas{};
    std::array<uint8_t, 22> active{};
    std::size_t active_count = 0;
    for (std::size_t i = 0; i < players.size(); ++i) {
        if (!players[i].sent_off) {
            active[active_count++] = static_cast<uint8_t>(i);
        }
    }

    for (std::size_t ai = 0; ai < active_count; ++ai) {
        const std::size_t i = active[ai];
        const auto& a = players[i];
        const bool a_fixed = (a.role == RoleId::Goalkeeper || static_cast<int8_t>(i) == pinned_slot);
        for (std::size_t bi = ai + 1; bi < active_count; ++bi) {
            const std::size_t j = active[bi];
            const auto& b = players[j];
            const float dx = b.position.x - a.position.x;
            if (dx >= min_dist || dx <= -min_dist) continue;
            const float dy = b.position.y - a.position.y;
            if (dy >= min_dist || dy <= -min_dist) continue;

            const float dist_sq = dx * dx + dy * dy;
            if (dist_sq >= min_dist_sq) {
                continue;
            }

            float wi = a_fixed ? GK_SEPARATION_WEIGHT : 1.0f;
            float wj = (b.role == RoleId::Goalkeeper || static_cast<int8_t>(j) == pinned_slot)
                ? GK_SEPARATION_WEIGHT : 1.0f;
            const float w_sum = wi + wj;
            if (w_sum <= 1e-6f) {
                continue;
            }
            wi /= w_sum;
            wj /= w_sum;

            // Neutral lateral tie-break avoids any Home/Away goalward bias when players overlap exactly
            Vec2 normal{0.0f, 1.0f};
            float dist = 0.0f;
            if (dist_sq > SEPARATION_EPS_SQ) {
                dist = std::sqrt(dist_sq);
                normal = Vec2{dx, dy} * (1.0f / dist);
            }
            const float overlap = min_dist - dist;
            const float push = overlap * SEPARATION_STIFFNESS;

            deltas[i] = deltas[i] - normal * (push * wi);
            deltas[j] = deltas[j] + normal * (push * wj);
        }
    }

    for (std::size_t ai = 0; ai < active_count; ++ai) {
        const std::size_t i = active[ai];
        const float d2 = deltas[i].length_sq();
        if (d2 <= 1e-8f) {
            continue;
        }
        Vec2 step_delta = deltas[i];
        if (d2 > max_step_sq) {
            step_delta = step_delta * (SEPARATION_MAX_STEP / std::sqrt(d2));
        }
        auto& p = players[i];
        p.position.x = std::clamp(
            p.position.x + step_delta.x,
            -Pitch::HALF_LENGTH - PITCH_APRON_MARGIN,
            Pitch::HALF_LENGTH + PITCH_APRON_MARGIN);
        p.position.y = std::clamp(
            p.position.y + step_delta.y,
            -Pitch::HALF_WIDTH - PITCH_APRON_MARGIN,
            Pitch::HALF_WIDTH + PITCH_APRON_MARGIN);
    }
}

} // namespace PlayerKinematics
} // namespace fm

