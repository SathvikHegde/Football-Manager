#include "fm/ai/tactical_anchors.hpp"
#include "fm/engine/pitch.hpp"
#include "fm/math/det_math.hpp"
#include <algorithm>
#include <cmath>

namespace fm {
namespace AI {

Vec2 compute_dynamic_anchor(const TacticalConfig& tactics,
                            uint8_t player_slot,
                            const Vec2& ball_pos,
                            bool in_possession,
                            float attack_dir,
                            RoleId role) {
    const TeamPhase default_phase = in_possession ? TeamPhase::InPossession : TeamPhase::OutOfPossession;
    return compute_dynamic_anchor(tactics, player_slot, ball_pos, in_possession, attack_dir, role, default_phase);
}

Vec2 compute_dynamic_anchor(const TacticalConfig& tactics,
                            uint8_t player_slot,
                            const Vec2& ball_pos,
                            bool in_possession,
                            float attack_dir,
                            RoleId role,
                            TeamPhase phase) {
    uint8_t norm_idx = player_slot % 11;
    const auto& norm = tactics.base_anchors_norm[norm_idx];

    // Base pitch anchor (mirrored by attack_dir so norm.x=0 is always own goal side)
    float anchor_x = (norm.x - 0.5f) * Pitch::LENGTH * attack_dir;
    float anchor_y = (norm.y - 0.5f) * Pitch::WIDTH * attack_dir;

    // Outfield defensive line shift
    float line_offset = (norm_idx == 0) ? 0.0f : ((tactics.defensive_line - 0.5f) * 14.0f * attack_dir);

    const bool def_transition = (phase == TeamPhase::DefensiveTransition);
    const bool att_transition = (phase == TeamPhase::AttackingTransition);

    // Shift relative to ball position (defending teams compress vertically toward ball zone)
    const bool is_defender = (role == RoleId::CenterBack || role == RoleId::FullBack);
    float x_gain = in_possession
        ? (0.28f + 0.24f * tactics.defensive_line)
        : ((is_defender ? 0.22f : 0.34f) + 0.16f * tactics.defensive_line + (def_transition ? 0.06f : 0.0f));
    float shift_x = ball_pos.x * x_gain;
    float shift_y = ball_pos.y * (def_transition ? 0.34f : 0.25f);

    float final_x = anchor_x + shift_x + line_offset;
    float final_y = anchor_y + shift_y;

    if (!in_possession) {
        // Compress team width out of possession (tighter during defensive transition)
        final_y *= def_transition ? 0.76f : 0.85f;
        const float ball_own_depth = -ball_pos.x * attack_dir; // positive when ball is in own half
        if (norm_idx != 0 && ball_own_depth > 2.0f) {
            const float deep_ratio = std::clamp((ball_own_depth - 2.0f) / 50.5f, 0.0f, 1.0f);
            // Midfielders/wingers screen in front of the box; forwards stay higher as outlets; defenders hold box edge
            const float role_drop = (role == RoleId::Forward) ? 15.0f : (def_transition ? 19.5f : 17.5f);
            const float drop_dist = is_defender ? 1.0f : role_drop;
            final_x -= attack_dir * deep_ratio * drop_dist;
        }
        if (is_defender) {
            // Track dynamically goal-side of the ball: hold ~14m when ball is far, drop goal-side as ball enters box
            const float ball_dist_to_goal = std::max(0.0f, Pitch::HALF_LENGTH - ball_own_depth);
            const float min_dist_from_goal = std::clamp(ball_dist_to_goal * 0.65f, 4.5f, 14.0f);
            const float deepest_allowed = -Pitch::HALF_LENGTH + min_dist_from_goal;
            if (final_x * attack_dir < deepest_allowed) {
                final_x = deepest_allowed * attack_dir;
            }
        }
    } else {
        if (att_transition && norm_idx != 0) {
            const float push = (role == RoleId::Forward || role == RoleId::Winger) ? 3.5f : 2.0f;
            final_x += attack_dir * push;
        }
        const float ball_att = ball_pos.x * attack_dir;
        if (role == RoleId::FullBack && ball_att > -6.0f) {
            // Fullbacks/wingbacks step forward to offer width and support when team advances
            const float overlap = std::clamp((ball_att + 6.0f) / 38.0f, 0.0f, 1.0f) * 14.5f;
            final_x += attack_dir * overlap;
            const float sign_y = (final_y >= 0.0f) ? 1.0f : -1.0f;
            final_y = sign_y * std::clamp(fm::math::fabs(final_y) * (1.0f - 0.18f * (overlap / 14.5f)), 14.0f, 27.5f);
        } else if (role == RoleId::Midfielder && ball_att > 0.0f) {
            // Deep midfielders push up behind the attack so double-pivots/3-CM shapes reach shot range
            const float mid_push = std::clamp(ball_att / 34.0f, 0.0f, 1.0f) * 8.5f;
            final_x += attack_dir * mid_push;
        }
        if (role == RoleId::Winger) {
            // Wide midfielders (LM/RM/LWB, norm.x < 0.60) stretch touchlines in buildup;
            // attacking wingers (4-3-3 LW/RW, 4-2-3-1 LAM/RAM, norm.x >= 0.60) attack half-spaces
            const float sign_y = (final_y >= 0.0f) ? 1.0f : -1.0f;
            if (norm.x < 0.60f) {
                const float wide_y = std::clamp(std::max(std::abs(final_y) * 1.15f, 27.7f), 26.0f, 28.0f);
                const float att_depth = std::clamp((ball_pos.x * attack_dir - 15.0f) / 22.0f, 0.0f, 1.0f);
                final_y = sign_y * (wide_y - att_depth * 14.0f);
            } else {
                const float att_depth = std::clamp((ball_pos.x * attack_dir) / 30.0f, 0.0f, 1.0f);
                final_y = sign_y * std::clamp(std::abs(final_y) * (1.0f - 0.52f * att_depth), 7.5f, 16.0f);
            }
        }
    }

    final_x = std::clamp(final_x, -Pitch::HALF_LENGTH + 1.5f, Pitch::HALF_LENGTH - 1.5f);
    final_y = std::clamp(final_y, -Pitch::HALF_WIDTH + 1.5f, Pitch::HALF_WIDTH - 1.5f);

    return Vec2{final_x, final_y};
}

} // namespace AI
} // namespace fm
