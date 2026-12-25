#include "fm/ai/tactical_anchors.hpp"
#include "fm/engine/pitch.hpp"
#include "fm/math/det_math.hpp"
#include <algorithm>

namespace fm {
namespace AI {

namespace {

// Documented tactical-anchor tuning constants
constexpr float DEF_LINE_SHIFT_SPAN_M = 14.0f;
constexpr float IN_POSS_X_GAIN_BASE = 0.28f;
constexpr float IN_POSS_X_GAIN_LINE = 0.24f;
constexpr float OUT_POSS_DEF_X_GAIN_BASE = 0.22f;
constexpr float OUT_POSS_ATT_X_GAIN_BASE = 0.34f;
constexpr float OUT_POSS_X_GAIN_LINE = 0.16f;
constexpr float DEF_TRANS_X_GAIN_BONUS = 0.06f;
constexpr float DEF_TRANS_Y_GAIN = 0.34f;
constexpr float DEFAULT_Y_GAIN = 0.25f;

constexpr float OUT_POSS_WIDTH_COMPRESS_DEF_TRANS = 0.76f;
constexpr float OUT_POSS_WIDTH_COMPRESS = 0.85f;
constexpr float DEEP_BLOCK_START_DEPTH_M = 2.0f;
constexpr float DEEP_BLOCK_FULL_DEPTH_M = 50.5f;
constexpr float DEEP_BLOCK_FWD_DROP_M = 15.0f;
constexpr float DEEP_BLOCK_MID_DROP_DEF_TRANS_M = 19.5f;
constexpr float DEEP_BLOCK_MID_DROP_M = 17.5f;
constexpr float DEEP_BLOCK_DEF_DROP_M = 1.0f;
constexpr float DEF_GOAL_SIDE_DIST_SCALE = 0.65f;
constexpr float DEF_GOAL_SIDE_MIN_M = 4.5f;
constexpr float DEF_GOAL_SIDE_MAX_M = 14.0f;

constexpr float ATT_TRANS_FWD_PUSH_M = 3.5f;
constexpr float ATT_TRANS_MID_PUSH_M = 2.0f;
constexpr float FB_OVERLAP_START_ATT_X = -6.0f;
constexpr float FB_OVERLAP_SPAN_M = 38.0f;
constexpr float FB_OVERLAP_MAX_PUSH_M = 14.5f;
constexpr float FB_OVERLAP_TUCK_RATIO = 0.18f;
constexpr float FB_MIN_WIDTH_M = 14.0f;
constexpr float FB_MAX_WIDTH_M = 27.5f;
constexpr float MID_SUPPORT_SPAN_M = 34.0f;
constexpr float MID_SUPPORT_MAX_PUSH_M = 8.5f;

constexpr float WIDE_MID_NORM_X_SPLIT = 0.60f;
constexpr float WIDE_MID_MIN_WIDTH_M = 27.7f;
constexpr float WIDE_MID_CLAMP_MIN_M = 26.0f;
constexpr float WIDE_MID_CLAMP_MAX_M = 28.0f;
constexpr float WIDE_MID_TUCK_START_X = 15.0f;
constexpr float WIDE_MID_TUCK_SPAN_M = 22.0f;
constexpr float WIDE_MID_TUCK_MAX_M = 14.0f;
constexpr float ATT_WINGER_TUCK_SPAN_M = 30.0f;
constexpr float ATT_WINGER_TUCK_RATIO = 0.52f;
constexpr float ATT_WINGER_MIN_WIDTH_M = 7.5f;
constexpr float ATT_WINGER_MAX_WIDTH_M = 16.0f;

// Stage 5B: Passing-directness vertical stretch / compression around neutral 0.5
constexpr float DIRECT_FWD_DEPTH_SPAN_M = 8.0f;
constexpr float DIRECT_WINGER_DEPTH_SPAN_M = 6.0f;
constexpr float DIRECT_MID_DEPTH_SPAN_M = 4.0f;
constexpr float DIRECT_WIDTH_SCALE_SPAN = 0.08f;

constexpr float PITCH_BOUND_MARGIN_M = 1.5f;

} // namespace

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
    const uint8_t norm_idx = (role == RoleId::Goalkeeper) ? 0u : static_cast<uint8_t>(player_slot % 11);
    const auto& norm = tactics.base_anchors_norm[norm_idx];

    // Base pitch anchor (mirrored by attack_dir so norm.x=0 is always own goal side)
    const float anchor_x = (norm.x - 0.5f) * Pitch::LENGTH * attack_dir;
    const float anchor_y = (norm.y - 0.5f) * Pitch::WIDTH * attack_dir;

    // Outfield defensive line shift
    const float line_offset = (norm_idx == 0) ? 0.0f : ((tactics.defensive_line - 0.5f) * DEF_LINE_SHIFT_SPAN_M * attack_dir);

    const bool def_transition = (phase == TeamPhase::DefensiveTransition);
    const bool att_transition = (phase == TeamPhase::AttackingTransition);

    // Shift relative to ball position (defending teams compress vertically toward ball zone)
    const bool is_defender = (role == RoleId::CenterBack || role == RoleId::FullBack);
    const float x_gain = in_possession
        ? (IN_POSS_X_GAIN_BASE + IN_POSS_X_GAIN_LINE * tactics.defensive_line)
        : ((is_defender ? OUT_POSS_DEF_X_GAIN_BASE : OUT_POSS_ATT_X_GAIN_BASE)
           + OUT_POSS_X_GAIN_LINE * tactics.defensive_line
           + (def_transition ? DEF_TRANS_X_GAIN_BONUS : 0.0f));
    const float shift_x = ball_pos.x * x_gain;
    const float shift_y = ball_pos.y * (def_transition ? DEF_TRANS_Y_GAIN : DEFAULT_Y_GAIN);

    float final_x = anchor_x + shift_x + line_offset;
    float final_y = anchor_y + shift_y;

    if (!in_possession) {
        // Compress team width out of possession (tighter during defensive transition)
        final_y *= def_transition ? OUT_POSS_WIDTH_COMPRESS_DEF_TRANS : OUT_POSS_WIDTH_COMPRESS;
        const float ball_own_depth = -ball_pos.x * attack_dir; // positive when ball is in own half
        if (norm_idx != 0 && ball_own_depth > DEEP_BLOCK_START_DEPTH_M) {
            const float deep_ratio = std::clamp((ball_own_depth - DEEP_BLOCK_START_DEPTH_M) / DEEP_BLOCK_FULL_DEPTH_M, 0.0f, 1.0f);
            // Midfielders/wingers screen in front of the box; forwards stay higher as outlets; defenders hold box edge
            const float role_drop = (role == RoleId::Forward)
                ? DEEP_BLOCK_FWD_DROP_M
                : (def_transition ? DEEP_BLOCK_MID_DROP_DEF_TRANS_M : DEEP_BLOCK_MID_DROP_M);
            const float drop_dist = is_defender ? DEEP_BLOCK_DEF_DROP_M : role_drop;
            final_x -= attack_dir * deep_ratio * drop_dist;
        }
        if (is_defender) {
            // Track dynamically goal-side of the ball: hold ~14m when ball is far, drop goal-side as ball enters box
            const float ball_dist_to_goal = std::max(0.0f, Pitch::HALF_LENGTH - ball_own_depth);
            const float min_dist_from_goal = std::clamp(ball_dist_to_goal * DEF_GOAL_SIDE_DIST_SCALE, DEF_GOAL_SIDE_MIN_M, DEF_GOAL_SIDE_MAX_M);
            const float deepest_allowed = -Pitch::HALF_LENGTH + min_dist_from_goal;
            if (final_x * attack_dir < deepest_allowed) {
                final_x = deepest_allowed * attack_dir;
            }
        }
    } else {
        const float direct_delta = tactics.passing_directness - 0.5f;
        if (att_transition && norm_idx != 0) {
            const float push = (role == RoleId::Forward || role == RoleId::Winger) ? ATT_TRANS_FWD_PUSH_M : ATT_TRANS_MID_PUSH_M;
            final_x += attack_dir * push;
        }
        if (norm_idx != 0) {
            if (role == RoleId::Forward) {
                final_x += attack_dir * direct_delta * DIRECT_FWD_DEPTH_SPAN_M;
            } else if (role == RoleId::Winger) {
                final_x += attack_dir * direct_delta * DIRECT_WINGER_DEPTH_SPAN_M;
            } else if (role == RoleId::Midfielder) {
                final_x += attack_dir * direct_delta * DIRECT_MID_DEPTH_SPAN_M;
            }
            final_y *= (1.0f + direct_delta * DIRECT_WIDTH_SCALE_SPAN);
        }

        const float ball_att = ball_pos.x * attack_dir;
        if (role == RoleId::FullBack && ball_att > FB_OVERLAP_START_ATT_X) {
            // Fullbacks/wingbacks step forward to offer width and support when team advances
            const float overlap = std::clamp((ball_att - FB_OVERLAP_START_ATT_X) / FB_OVERLAP_SPAN_M, 0.0f, 1.0f) * FB_OVERLAP_MAX_PUSH_M;
            final_x += attack_dir * overlap;
            const float sign_y = (final_y >= 0.0f) ? 1.0f : -1.0f;
            final_y = sign_y * std::clamp(fm::math::fabs(final_y) * (1.0f - FB_OVERLAP_TUCK_RATIO * (overlap / FB_OVERLAP_MAX_PUSH_M)), FB_MIN_WIDTH_M, FB_MAX_WIDTH_M);
        } else if (role == RoleId::Midfielder && ball_att > 0.0f) {
            // Deep midfielders push up behind the attack so double-pivots/3-CM shapes reach shot range
            const float mid_push = std::clamp(ball_att / MID_SUPPORT_SPAN_M, 0.0f, 1.0f) * MID_SUPPORT_MAX_PUSH_M;
            final_x += attack_dir * mid_push;
        }
        if (role == RoleId::Winger) {
            // Wide midfielders (LM/RM/LWB, norm.x < 0.60) stretch touchlines in buildup;
            // attacking wingers (4-3-3 LW/RW, 4-2-3-1 LAM/RAM, norm.x >= 0.60) attack half-spaces
            const float sign_y = (final_y >= 0.0f) ? 1.0f : -1.0f;
            if (norm.x < WIDE_MID_NORM_X_SPLIT) {
                const float wide_y = std::clamp(std::max(fm::math::fabs(final_y) * 1.15f, WIDE_MID_MIN_WIDTH_M), WIDE_MID_CLAMP_MIN_M, WIDE_MID_CLAMP_MAX_M);
                const float att_depth = std::clamp((ball_pos.x * attack_dir - WIDE_MID_TUCK_START_X) / WIDE_MID_TUCK_SPAN_M, 0.0f, 1.0f);
                final_y = sign_y * (wide_y - att_depth * WIDE_MID_TUCK_MAX_M);
            } else {
                const float att_depth = std::clamp((ball_pos.x * attack_dir) / ATT_WINGER_TUCK_SPAN_M, 0.0f, 1.0f);
                final_y = sign_y * std::clamp(fm::math::fabs(final_y) * (1.0f - ATT_WINGER_TUCK_RATIO * att_depth), ATT_WINGER_MIN_WIDTH_M, ATT_WINGER_MAX_WIDTH_M);
            }
        }
    }

    final_x = std::clamp(final_x, -Pitch::HALF_LENGTH + PITCH_BOUND_MARGIN_M, Pitch::HALF_LENGTH - PITCH_BOUND_MARGIN_M);
    final_y = std::clamp(final_y, -Pitch::HALF_WIDTH + PITCH_BOUND_MARGIN_M, Pitch::HALF_WIDTH - PITCH_BOUND_MARGIN_M);

    return Vec2{final_x, final_y};
}

Vec2 adjust_anchor_for_dismissals(const Vec2& anchor,
                                  const MatchState& state,
                                  uint8_t team_id,
                                  RoleId role,
                                  bool in_possession,
                                  float attack_dir) {
    if (role == RoleId::Goalkeeper) {
        return anchor;
    }
    const std::size_t start = (team_id == 0) ? 0u : 11u;
    int dismissed_count = 0;
    for (std::size_t i = start; i < start + 11u; ++i) {
        if (state.players[i].sent_off) {
            dismissed_count++;
        }
    }
    if (dismissed_count == 0) {
        return anchor;
    }

    const float scale = static_cast<float>(std::min(dismissed_count, 3));
    Vec2 adjusted = anchor;
    // Compact central lanes when down a player (10-man block)
    adjusted.y *= in_possession ? (1.0f - 0.06f * scale) : (1.0f - 0.12f * scale);
    if (role == RoleId::Forward || role == RoleId::Winger) {
        adjusted.x -= attack_dir * (in_possession ? (3.0f * scale) : (6.5f * scale));
    } else if (role == RoleId::Midfielder && !in_possession) {
        adjusted.x -= attack_dir * (2.5f * scale);
    }

    adjusted.x = std::clamp(adjusted.x, -Pitch::HALF_LENGTH + PITCH_BOUND_MARGIN_M, Pitch::HALF_LENGTH - PITCH_BOUND_MARGIN_M);
    adjusted.y = std::clamp(adjusted.y, -Pitch::HALF_WIDTH + PITCH_BOUND_MARGIN_M, Pitch::HALF_WIDTH - PITCH_BOUND_MARGIN_M);
    return adjusted;
}

} // namespace AI
} // namespace fm
