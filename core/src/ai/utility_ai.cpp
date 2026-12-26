#include "fm/ai/utility_ai.hpp"
#include "fm/ai/tactical_anchors.hpp"
#include "fm/engine/pitch.hpp"
#include "fm/engine/rules.hpp"
#include "fm/math/det_math.hpp"
#include <algorithm>
#include <array>
#include <cmath>

namespace fm {
namespace AI {

namespace {

// =========================================================================
// Documented Utility AI Tuning Constants (Stage 5B)
// =========================================================================
constexpr float DECISION_NOISE_SIGMA_MAX = 0.17f;

// Shooting utility
constexpr float SHOOT_MAX_CONTESTED_DIST_M = 32.0f;
constexpr float SHOOT_GK_HOME_DIST_M = 12.0f;
constexpr float SHOOT_DIST_PLATEAU_M = 11.2f;      // Peak finishing desire inside box; taper long-range potshots
constexpr float SHOOT_DIST_FALLOFF_SPAN_M = 13.8f;
constexpr float SHOOT_DIST_LINEAR_BLEND = 0.72f;
constexpr float SHOOT_DIST_QUAD_BLEND = 0.28f;
constexpr float SHOOT_SKILL_BASE = 0.50f;
constexpr float SHOOT_SKILL_SLOPE = 0.58f;
constexpr float SHOOT_ROLE_FWD = 0.68f;
constexpr float SHOOT_ROLE_WINGER = 1.50f;
constexpr float SHOOT_ROLE_MID = 0.90f;
constexpr float SHOOT_ROLE_FB = 0.65f;
constexpr float SHOOT_ROLE_CB = 0.50f;
constexpr float SHOOT_LANE_BLOCKED_DIST_M = 0.25f;
constexpr float SHOOT_LANE_BLOCKED_MULT = 0.18f;
constexpr float SHOOT_LANE_MIN_MULT = 0.62f;
constexpr float SHOOT_NARROW_ANGLE_COS = 0.58f;
constexpr float SHOOT_NARROW_ANGLE_DIST_M = 10.5f;
constexpr float SHOOT_NARROW_ANGLE_MULT = 0.25f;
constexpr float SHOOT_OVERALL_SCALE = 0.550f;      // Balanced finishing intent across 4-4-2 and 1-striker shapes
constexpr float SHOOT_TEMPO_BONUS = 0.08f;

// Passing utility & Stage 5B passing_directness / anti-ping-pong pacing
constexpr float PASS_GK_VISION_MAX_M = 50.0f;
constexpr float PASS_VISION_BASE_M = 16.0f;
constexpr float PASS_VISION_SKILL_SPAN_M = 30.0f;
constexpr float PASS_MIN_DIST_M = 3.5f;
constexpr float PASS_IDEAL_DIST_BASE_M = 6.0f;        // Low directness (0.0) favors 6m triangles
constexpr float PASS_IDEAL_DIST_DIRECT_SPAN_M = 18.0f; // High directness (1.0) favors 24m vertical switches
constexpr float PASS_LANE_WEIGHT = 0.62f;
constexpr float PASS_RECV_WEIGHT = 0.38f;
constexpr float PASS_OPENNESS_BASE = 0.50f;
constexpr float PASS_OPENNESS_SKILL = 0.24f;
constexpr float PASS_PROG_BASE = 0.12f;
constexpr float PASS_PROG_TRANS_BONUS = 0.14f;
constexpr float PASS_PROG_DIRECT_SPAN = 0.22f;
constexpr float PASS_DIST_WEIGHT = 0.22f;
constexpr float PASS_BUILDUP_ATT_X_M = 28.0f;
constexpr float PASS_BUILDUP_SKILL_PIVOT = 0.58f;
constexpr float PASS_BUILDUP_SKILL_BIAS = 0.09f;
constexpr float PASS_NEEDED_LANE_BASE_M = 3.40f;
constexpr float PASS_NEEDED_LANE_DIST_SLOPE = 0.128f;
constexpr float PASS_NEEDED_RECV_BASE_M = 3.22f;
constexpr float PASS_NEEDED_RECV_DIST_SLOPE = 0.152f;
constexpr float PASS_RISKY_LANE_MULT_SHORT = 0.025f;
constexpr float PASS_RISKY_LANE_MULT_DIRECT_BONUS = 0.045f;
constexpr float PASS_CROWDED_RECV_MULT = 0.12f;
constexpr float PASS_UNPRESSED_BUILDUP_OPP_DIST_M = 3.8f;
constexpr float PASS_UNPRESSED_BUILDUP_DAMP = 0.64f;   // Prefer carrying into open grass over idle pass recycling
constexpr float PASS_BACKWARD_SHORT_MULT = 0.96f;
constexpr float PASS_BACKWARD_DIRECT_MULT = 0.66f;
constexpr float PASS_SIDELINE_MARGIN_Y_M = 4.2f;
constexpr float PASS_ENDLINE_MARGIN_X_M = 4.5f;
constexpr float PASS_BOUNDARY_MULT = 0.52f;
constexpr float PASS_GK_UNSAFE_MULT = 0.05f;
constexpr float PASS_GK_UNPRESSED_MULT = 0.20f;
constexpr float PASS_GK_PRESSED_MULT = 0.42f;
constexpr uint32_t ANTI_PING_PONG_WINDOW_TICKS = 160u; // 8.0s window discouraging instant A->B->A walls
constexpr float ANTI_PING_PONG_UNPRESSED_MULT = 0.34f;
constexpr float ANTI_PING_PONG_LIGHT_PRESS_MULT = 0.70f;
constexpr float ANTI_PING_PONG_CLEAR_DIST_M = 3.5f;
constexpr float ANTI_PING_PONG_TIGHT_DIST_M = 2.0f;
constexpr float PASS_DIRECT_SCORE_BONUS = 0.10f;       // Centered around directness = 0.5
constexpr float PASS_TEMPO_BONUS = 0.08f;

// Dribble / carry-into-space utility & commitment pacing (Stage 5B)
constexpr float DRIBBLE_RAY_LENGTH_M = 10.0f;
constexpr float DRIBBLE_TARGET_DIST_M = 12.0f;
constexpr float DRIBBLE_BOUNDARY_MARGIN_M = 3.0f;
constexpr float DRIBBLE_BOUNDARY_MULT = 0.15f;
constexpr float DRIBBLE_SPACE_WEIGHT = 0.48f;
constexpr float DRIBBLE_GOAL_WEIGHT = 0.32f;
constexpr float DRIBBLE_SKILL_WEIGHT = 0.20f;
constexpr float DRIBBLE_OPEN_SPACE_OPP_DIST_M = 2.8f;
constexpr float DRIBBLE_OPEN_SPACE_BONUS = 0.56f;
constexpr float DRIBBLE_OPEN_SPACE_CAP = 1.00f;
constexpr float DRIBBLE_BOX_DEEP_X_M = 31.0f;
constexpr float DRIBBLE_BOX_DEEP_MULT = 0.70f;
constexpr float DRIBBLE_BOX_EDGE_X_M = 26.0f;
constexpr float DRIBBLE_BOX_EDGE_MULT = 0.80f;
constexpr float DRIBBLE_DIRECT_PENALTY = 0.08f;
constexpr uint16_t CARRY_COMMIT_BASE_TICKS = 118u;     // ~5.9s max unpressed midfield carry
constexpr uint16_t CARRY_COMMIT_MIN_TICKS = 40u;
constexpr uint16_t CARRY_COMMIT_MAX_TICKS = 148u;

// Hold / Shield utility
constexpr float SHIELD_GK_BASE = 0.05f;
constexpr float SHIELD_BASE = 0.38f;
constexpr float SHIELD_PRESS_OPENNESS_CUTOFF = 0.38f;
constexpr float SHIELD_PRESS_DIST_M = 3.6f;
constexpr float SHIELD_PRESS_BONUS = 0.52f;
constexpr float SHIELD_TEMPO_PENALTY = 0.12f;
constexpr float SHIELD_DIRECT_PENALTY = 0.06f;
constexpr uint16_t SHIELD_DECAY_START_TICKS = 40u;     // After 2.0s shielding, decay hold bias so player turns/escapes
constexpr uint16_t SHIELD_DECAY_SPAN_TICKS = 20u;      // Fully decays to 0.02 by 3.0s (prevents corner statues without bad passes)

// Off-ball pressing, cover, support & forward runs
constexpr float COVER_BASE = 0.44f;
constexpr float COVER_DIST_SCALE = 0.40f;
constexpr float COVER_DIST_SPAN_M = 12.0f;
constexpr float PRESS_TACKLE_COMMIT_DIST_M = 1.08f;    // Selective commit inside realistic tackle range
constexpr float PRESS_HIGH_ZONE_ATT_X_M = 5.0f;
constexpr float PRESS_HIGH_ZONE_DIST_M = 14.0f;
constexpr float PRESS_DANGER_ZONE_ATT_X_M = -22.0f;
constexpr float PRESS_GOAL_SIDE_DIST_M = 14.0f;
constexpr float PRESS_DIST_SPAN_M = 28.0f;
constexpr float PRESS_RANK0_BONUS = 0.34f;
constexpr float PRESS_RANK1_BONUS = -0.02f;
constexpr float PRESS_RANK2_BONUS = -0.10f;
constexpr float PRESS_SKILL_WEIGHT = 0.30f;
constexpr float PRESS_INTENSITY_WEIGHT = 0.32f;
constexpr float PRESS_TRANS_BONUS = 0.10f;
constexpr float PRESS_BASE = 0.02f;
constexpr float SUPPORT_DIST_BASE_M = 9.5f;            // Tight triangles at low directness
constexpr float SUPPORT_DIST_DIRECT_SPAN_M = 5.0f;     // Stretched vertical support at high directness
constexpr float FORWARD_RUN_BASE = 0.28f;
constexpr float FORWARD_RUN_ROLE_ATT = 0.28f;
constexpr float FORWARD_RUN_ROLE_MID = 0.20f;
constexpr float FORWARD_RUN_TRANS_BONUS = 0.14f;
constexpr float FORWARD_RUN_DIRECT_AFFINITY_SPAN = 0.14f;
constexpr float FORWARD_RUN_DEPTH_BASE_M = 7.5f;
constexpr float FORWARD_RUN_DEPTH_DIRECT_SPAN_M = 7.5f;

// Stage 5D: Wing crossing & box-runner evaluation constants
constexpr float CROSS_ZONE_ATT_X_M = 33.0f;         // Flank final-third crossing zone
constexpr float CROSS_ZONE_MIN_ABS_Y_M = 16.5f;     // Wide channels outside central lane
constexpr float CROSS_ZONE_MAX_ATT_X_M = 51.0f;
constexpr float CROSS_RUNNER_MIN_ATT_X_M = 36.0f;   // Attacking runners entering penalty box
constexpr float CROSS_RUNNER_MAX_ABS_Y_M = 11.5f;
constexpr float CROSS_SCORE_BONUS = 0.04f;
constexpr float CROSS_WIDE_DRIBBLE_DAMP = 0.94f;

constexpr float TWO_PI = 6.28318530718f;

const std::array<Vec2, 8>& get_dribble_ray_dirs() noexcept {
    static const std::array<Vec2, 8> dirs = []() {
        std::array<Vec2, 8> out{};
        for (int k = 0; k < 8; ++k) {
            const float angle = static_cast<float>(k) * (TWO_PI / 8.0f);
            out[static_cast<std::size_t>(k)] = Vec2{fm::math::cos(angle), fm::math::sin(angle)};
        }
        return out;
    }();
    return dirs;
}

float point_to_segment_distance_sq(const Vec2& p, const Vec2& a, const Vec2& ab, float len_sq) noexcept {
    if (len_sq < 1e-6f) {
        return (p - a).length_sq();
    }
    const float t = std::clamp((p - a).dot(ab) / len_sq, 0.0f, 1.0f);
    const Vec2 proj = a + ab * t;
    return (p - proj).length_sq();
}

float nearest_opponent_distance(const MatchState& state,
                                uint8_t team_id,
                                const Vec2& pt,
                                uint8_t slot_hint,
                                const TickSpatialCache* cache,
                                uint8_t* out_opp_slot = nullptr) noexcept {
    if (cache && cache->valid && slot_hint < 22u) {
        if (out_opp_slot) {
            *out_opp_slot = cache->nearest_opp_slot[slot_hint];
        }
        return std::sqrt(cache->nearest_opp_dist_sq[slot_hint]);
    }
    const int8_t opp_start = (team_id == 0) ? 11 : 0;
    float min_dist_sq = 1e18f;
    uint8_t best_slot = static_cast<uint8_t>(opp_start);

    for (int8_t i = opp_start; i < opp_start + 11; ++i) {
        const auto& opp = state.players[static_cast<std::size_t>(i)];
        if (opp.sent_off) continue;
        const float d2 = (opp.position - pt).length_sq();
        if (d2 < min_dist_sq) {
            min_dist_sq = d2;
            best_slot = static_cast<uint8_t>(i);
        }
    }
    if (out_opp_slot) {
        *out_opp_slot = best_slot;
    }
    return std::sqrt(min_dist_sq);
}

} // namespace

void TickSpatialCache::build(const MatchState& state) noexcept {
    dismissed_count[0] = 0u;
    dismissed_count[1] = 0u;
    for (std::size_t i = 0; i < 11u; ++i) {
        nearest_opp_dist_sq[i] = 1e18f;
        nearest_opp_slot[i] = 11u;
        if (state.players[i].sent_off) dismissed_count[0]++;
    }
    for (std::size_t i = 11u; i < 22u; ++i) {
        nearest_opp_dist_sq[i] = 1e18f;
        nearest_opp_slot[i] = 0u;
        if (state.players[i].sent_off) dismissed_count[1]++;
    }

    for (std::size_t h = 0; h < 11u; ++h) {
        const auto& hp = state.players[h];
        const bool h_active = !hp.sent_off;
        for (std::size_t a = 0; a < 11u; ++a) {
            const auto& ap = state.players[11u + a];
            const float dx = ap.position.x - hp.position.x;
            const float dy = ap.position.y - hp.position.y;
            const float d2 = dx * dx + dy * dy;
            cross_dist_sq[h][a] = d2;
            if (!ap.sent_off && d2 < nearest_opp_dist_sq[h]) {
                nearest_opp_dist_sq[h] = d2;
                nearest_opp_slot[h] = static_cast<uint8_t>(11u + a);
            }
            if (h_active && d2 < nearest_opp_dist_sq[11u + a]) {
                nearest_opp_dist_sq[11u + a] = d2;
                nearest_opp_slot[11u + a] = static_cast<uint8_t>(h);
            }
        }
    }

    second_last_opp_att_x[0] = MatchRules::second_last_opponent_att_x(state, 0u);
    second_last_opp_att_x[1] = MatchRules::second_last_opponent_att_x(state, 1u);
    valid = true;
}

void evaluate_agent_utility(MatchState& state, uint8_t player_index) {
    if (player_index >= state.players.size()) return;
    const TeamPhase phase = classify_phase(state, state.players[player_index].team_id);
    evaluate_agent_utility(state, player_index, phase, nullptr);
}

void evaluate_agent_utility(MatchState& state, uint8_t player_index, TeamPhase phase) {
    evaluate_agent_utility(state, player_index, phase, nullptr);
}

void evaluate_agent_utility(MatchState& state, uint8_t player_index, TeamPhase phase, const TickSpatialCache* cache) {
    if (player_index >= state.players.size()) return;
    auto& player = state.players[player_index];

    if (player.action_cooldown_ticks > 0) {
        player.current_action = ActionType::Idle;
        player.move_target = player.position;
        return;
    }

    const uint8_t team_id = player.team_id;
    const uint8_t local_slot = static_cast<uint8_t>(player_index % 11);
    const TacticalConfig& tactics = (team_id == 0) ? state.home_tactics : state.away_tactics;
    const float attack_dir = Pitch::attack_direction(team_id, state.half);
    const float sigma_decisions = DECISION_NOISE_SIGMA_MAX * (1.0f - player.attrs.norm(player.attrs.decisions));
    const float tempo_delta = tactics.tempo - 0.5f;
    const float directness = tactics.passing_directness;
    const float direct_delta = directness - 0.5f;

    // =========================================================================
    // ON-BALL UTILITY EVALUATION
    // =========================================================================
    if (state.ball.owner_slot == static_cast<int8_t>(player_index)) {
        const bool is_gk = (player.role == RoleId::Goalkeeper);

        // 1. Shoot Utility
        float u_shoot = 0.0f;
        const Vec2 target_goal{Pitch::target_goal_x(team_id, state.half), 0.0f};
        const float dist_to_goal = (target_goal - player.position).length();
        const uint8_t opp_gk_slot = state.gk_slot(static_cast<uint8_t>(1 - team_id));
        const bool opp_gk_in_pos = (state.players[opp_gk_slot].position - target_goal).length_sq() < (SHOOT_GK_HOME_DIST_M * SHOOT_GK_HOME_DIST_M);
        const int8_t opp_start = (team_id == 0) ? 11 : 0;

        if (!is_gk && !(dist_to_goal > SHOOT_MAX_CONTESTED_DIST_M && opp_gk_in_pos)) {
            const float cos_theta = std::max(0.0f, (target_goal.x - player.position.x) * attack_dir / std::max(dist_to_goal, 0.01f));
            const float eff_dist = std::max(dist_to_goal, SHOOT_DIST_PLATEAU_M);
            const float raw_dist_term = std::max(0.0f, 1.0f - (eff_dist - SHOOT_DIST_PLATEAU_M) / SHOOT_DIST_FALLOFF_SPAN_M);
            const float dist_term = SHOOT_DIST_LINEAR_BLEND * raw_dist_term + SHOOT_DIST_QUAD_BLEND * raw_dist_term * raw_dist_term;
            const float skill_term = SHOOT_SKILL_BASE + SHOOT_SKILL_SLOPE * player.attrs.norm(player.attrs.shooting);
            const float role_shoot_mult = (player.role == RoleId::Forward) ? SHOOT_ROLE_FWD
                : ((player.role == RoleId::Winger) ? SHOOT_ROLE_WINGER
                : ((player.role == RoleId::Midfielder) ? SHOOT_ROLE_MID
                : ((player.role == RoleId::FullBack) ? SHOOT_ROLE_FB : SHOOT_ROLE_CB)));

            float shot_lane_min_sq = 1e18f;
            const Vec2 shot_vec = target_goal - player.position;
            const float raw_shot_len_sq = shot_vec.length_sq();
            const float shot_len_sq = std::max(raw_shot_len_sq, 1e-4f);
            for (int8_t o = opp_start; o < opp_start + 11; ++o) {
                if (o == static_cast<int8_t>(opp_gk_slot)) continue;
                const auto& opp = state.players[static_cast<std::size_t>(o)];
                if (opp.sent_off) continue;
                const float along = (opp.position - player.position).dot(shot_vec) / shot_len_sq;
                if (along <= 0.0f || along >= 1.02f) continue;
                const float d_seg_sq = point_to_segment_distance_sq(opp.position, player.position, shot_vec, raw_shot_len_sq);
                if (d_seg_sq < shot_lane_min_sq) shot_lane_min_sq = d_seg_sq;
            }
            const float shot_lane_min = std::sqrt(shot_lane_min_sq);
            const float lane_open = (shot_lane_min < SHOOT_LANE_BLOCKED_DIST_M)
                ? SHOOT_LANE_BLOCKED_MULT
                : std::clamp((shot_lane_min - 0.05f) / 0.90f, SHOOT_LANE_MIN_MULT, 1.0f);
            const float angle_gate = (cos_theta < SHOOT_NARROW_ANGLE_COS && dist_to_goal > SHOOT_NARROW_ANGLE_DIST_M)
                ? SHOOT_NARROW_ANGLE_MULT
                : 1.0f;

            u_shoot = std::clamp(skill_term * role_shoot_mult * cos_theta * dist_term * lane_open * angle_gate * SHOOT_OVERALL_SCALE, 0.0f, 1.0f);
        }

        // 2. Pass Utility (evaluate all teammates)
        const float vision_max_dist = is_gk
            ? PASS_GK_VISION_MAX_M
            : (PASS_VISION_BASE_M + PASS_VISION_SKILL_SPAN_M * player.attrs.norm(player.attrs.vision));
        const float ideal_pass_dist = PASS_IDEAL_DIST_BASE_M + PASS_IDEAL_DIST_DIRECT_SPAN_M * directness;
        const int8_t mate_start = (team_id == 0) ? 0 : 11;

        int8_t best_pass_slot = -1;
        float best_pass_score = -1.0f;
        float best_pass_openness = 0.0f;

        uint8_t nearest_opp_slot = static_cast<uint8_t>(opp_start);
        const float nearest_opp_dist = nearest_opponent_distance(state, team_id, player.position, player_index, cache, &nearest_opp_slot);
        // Neutral risk tolerance (1.0) at directness=0.5; stricter short-play, bolder direct play
        const float risk_tol_scale = 1.0f - 0.18f * direct_delta;
        const float risky_lane_mult = PASS_RISKY_LANE_MULT_SHORT + PASS_RISKY_LANE_MULT_DIRECT_BONUS * directness;
        const float second_last_opp_att_x = (cache && cache->valid)
            ? cache->second_last_opp_att_x[team_id]
            : MatchRules::second_last_opponent_att_x(state, team_id);
        const float offside_line_att = std::max(0.0f, std::max(player.position.x * attack_dir, second_last_opp_att_x));
        const float passer_offside_awareness = 0.5f * (player.attrs.norm(player.attrs.vision) + player.attrs.norm(player.attrs.decisions));
        const bool in_cross_zone = !is_gk &&
                                   (player.position.x * attack_dir >= CROSS_ZONE_ATT_X_M) &&
                                   (player.position.x * attack_dir <= CROSS_ZONE_MAX_ATT_X_M) &&
                                   (fm::math::fabs(player.position.y) >= CROSS_ZONE_MIN_ABS_Y_M);
        bool found_box_cross = false;

        for (int8_t j = mate_start; j < mate_start + 11; ++j) {
            if (j == static_cast<int8_t>(player_index)) continue;
            const auto& mate = state.players[static_cast<std::size_t>(j)];
            if (mate.sent_off) continue;
            const Vec2 pass_vec = mate.position - player.position;
            const float raw_pass_len_sq = pass_vec.length_sq();
            if (raw_pass_len_sq < (PASS_MIN_DIST_M - 0.01f) * (PASS_MIN_DIST_M - 0.01f) ||
                raw_pass_len_sq > (vision_max_dist + 0.01f) * (vision_max_dist + 0.01f)) continue;
            const float dist = std::sqrt(raw_pass_len_sq);
            if (dist < PASS_MIN_DIST_M || dist > vision_max_dist) continue;

            const bool is_cross_option = in_cross_zone &&
                                         mate.role != RoleId::Goalkeeper &&
                                         (mate.position.x * attack_dir >= CROSS_RUNNER_MIN_ATT_X_M) &&
                                         (fm::math::fabs(mate.position.y) <= CROSS_RUNNER_MAX_ABS_Y_M);

            float min_lane_raw_sq = 1e18f;
            const float pass_len_sq = std::max(raw_pass_len_sq, 1e-4f);
            const float seg_min_x = std::min(player.position.x, mate.position.x);
            const float seg_max_x = std::max(player.position.x, mate.position.x);
            const float seg_min_y = std::min(player.position.y, mate.position.y);
            const float seg_max_y = std::max(player.position.y, mate.position.y);
            float min_lane_raw = 1e9f;
            for (int8_t o = opp_start; o < opp_start + 11; ++o) {
                const auto& opp = state.players[static_cast<std::size_t>(o)];
                if (opp.sent_off) continue;
                if (opp.position.x < seg_min_x - min_lane_raw || opp.position.x > seg_max_x + min_lane_raw ||
                    opp.position.y < seg_min_y - min_lane_raw || opp.position.y > seg_max_y + min_lane_raw) {
                    continue;
                }
                const float along = (opp.position - player.position).dot(pass_vec) / pass_len_sq;
                if (along <= -0.05f || along >= 1.08f) continue;

                const float d_seg_sq = point_to_segment_distance_sq(opp.position, player.position, pass_vec, raw_pass_len_sq);
                if (d_seg_sq < min_lane_raw_sq) {
                    min_lane_raw_sq = d_seg_sq;
                    min_lane_raw = std::sqrt(d_seg_sq);
                }
            }
            const float min_lane_dist = (min_lane_raw_sq < 1e17f)
                ? (min_lane_raw - std::clamp(dist * 0.03f, 0.0f, 0.9f))
                : 1e9f;

            const float recv_space_dist = nearest_opponent_distance(state, team_id, mate.position, static_cast<uint8_t>(j), cache);
            const float needed_lane = PASS_NEEDED_LANE_BASE_M + dist * PASS_NEEDED_LANE_DIST_SLOPE * risk_tol_scale;
            const float needed_recv = PASS_NEEDED_RECV_BASE_M + dist * PASS_NEEDED_RECV_DIST_SLOPE * risk_tol_scale;
            const float lane_clear = is_cross_option
                ? std::clamp(0.42f + (min_lane_dist - 1.5f) / 6.0f, 0.25f, 0.82f)
                : std::clamp((min_lane_dist - needed_lane) / 4.0f, 0.0f, 1.0f);
            const float recv_space = is_cross_option
                ? std::clamp((recv_space_dist - 0.8f) / 6.0f, 0.18f, 0.90f)
                : std::clamp((recv_space_dist - needed_recv) / 4.8f, 0.0f, 1.0f);
            const float s_openness = PASS_LANE_WEIGHT * lane_clear + PASS_RECV_WEIGHT * recv_space;

            const float dx = (mate.position.x - player.position.x) * attack_dir;
            const float s_progression = std::clamp((dx + 10.0f) / 34.0f, 0.0f, 1.0f);
            const float s_distance = is_cross_option
                ? std::clamp(1.0f - fm::math::fabs(dist - ideal_pass_dist) / 24.0f, 0.25f, 1.0f)
                : std::clamp(1.0f - fm::math::fabs(dist - ideal_pass_dist) / 20.0f, 0.0f, 1.0f);

            const float pass_skill = 0.5f * (player.attrs.norm(player.attrs.passing) + player.attrs.norm(player.attrs.vision));
            const float prog_weight = PASS_PROG_BASE
                + ((phase == TeamPhase::AttackingTransition) ? PASS_PROG_TRANS_BONUS : 0.0f)
                + PASS_PROG_DIRECT_SPAN * directness;
            const float buildup_pass_bias = (player.position.x * attack_dir < PASS_BUILDUP_ATT_X_M)
                ? ((pass_skill - PASS_BUILDUP_SKILL_PIVOT) * PASS_BUILDUP_SKILL_BIAS)
                : 0.0f;
            float pass_score = s_openness * (PASS_OPENNESS_BASE + PASS_OPENNESS_SKILL * pass_skill)
                             + s_progression * prog_weight
                             + s_distance * PASS_DIST_WEIGHT
                             + buildup_pass_bias;
            if (is_cross_option) {
                found_box_cross = true;
                const float cross_role_bonus = (player.role == RoleId::Winger || player.role == RoleId::FullBack) ? 0.02f : 0.0f;
                pass_score += CROSS_SCORE_BONUS + cross_role_bonus;
            } else {
                if (min_lane_dist < needed_lane + 0.40f) {
                    pass_score *= risky_lane_mult;
                }
                if (recv_space_dist < needed_recv + 0.35f) {
                    pass_score *= PASS_CROWDED_RECV_MULT;
                }
            }
            // Keep GK distributing longer/safer out of pressure rather than short risky balls
            if (is_gk && dist > 20.0f && recv_space_dist > 3.0f) {
                pass_score *= 1.18f;
            }
            // Low directness favors patient sideways/back recycling; high directness pushes vertical balls
            if (!is_cross_option && nearest_opp_dist > 4.0f && dx < 2.0f && player.position.x * attack_dir < PASS_BUILDUP_ATT_X_M) {
                const float recycle_mult = PASS_BACKWARD_SHORT_MULT + (PASS_BACKWARD_DIRECT_MULT - PASS_BACKWARD_SHORT_MULT) * directness;
                pass_score *= recycle_mult;
            }
            // Encourage carrying forward in unpressed buildup instead of idle ping-pong circulation
            if (nearest_opp_dist > PASS_UNPRESSED_BUILDUP_OPP_DIST_M && player.position.x * attack_dir < PASS_BUILDUP_ATT_X_M) {
                pass_score *= PASS_UNPRESSED_BUILDUP_DAMP;
            }
            // Slight penalty for passing right next to touchlines/endlines (skip for box-bound crosses)
            if (!is_cross_option &&
                (fm::math::fabs(mate.position.y) > Pitch::HALF_WIDTH - PASS_SIDELINE_MARGIN_Y_M ||
                 fm::math::fabs(mate.position.x) > Pitch::HALF_LENGTH - PASS_ENDLINE_MARGIN_X_M)) {
                pass_score *= PASS_BOUNDARY_MULT;
            }

            if (mate.role == RoleId::Goalkeeper) {
                if (recv_space_dist < 6.5f || min_lane_dist < 3.5f) {
                    pass_score *= PASS_GK_UNSAFE_MULT;
                } else if (!(nearest_opp_dist < 3.5f && player.position.x * attack_dir < -14.0f)) {
                    pass_score *= PASS_GK_UNPRESSED_MULT;
                } else {
                    pass_score *= PASS_GK_PRESSED_MULT;
                }
            }
            // Stage 5B: Real anti-ping-pong penalty against instant return pass to the last passer
            const bool recent_pass_return = (j == state.last_passer_slot) &&
                                            (state.tick >= state.last_pass_received_tick) &&
                                            ((state.tick - state.last_pass_received_tick) <= ANTI_PING_PONG_WINDOW_TICKS);
            if (recent_pass_return) {
                if (nearest_opp_dist > ANTI_PING_PONG_CLEAR_DIST_M) {
                    pass_score *= ANTI_PING_PONG_UNPRESSED_MULT;
                } else if (nearest_opp_dist > ANTI_PING_PONG_TIGHT_DIST_M) {
                    pass_score *= ANTI_PING_PONG_LIGHT_PRESS_MULT;
                }
            }

            // Stage 5C: Discourage passing to offside teammates scaled by vision/decisions
            if (mate.position.x * attack_dir > offside_line_att + 0.05f) {
                const float offside_mult = 0.20f + 0.48f * (1.0f - passer_offside_awareness);
                pass_score *= offside_mult;
            }

            if (pass_score > best_pass_score) {
                best_pass_score = pass_score;
                best_pass_slot = j;
                best_pass_openness = s_openness;
            }
        }

        if (best_pass_slot < 0) {
            float fallback_best_sq = 1e18f;
            for (int8_t j = mate_start; j < mate_start + 11; ++j) {
                if (j == static_cast<int8_t>(player_index)) continue;
                const auto& mate = state.players[static_cast<std::size_t>(j)];
                if (mate.sent_off) continue;
                const float d2 = (mate.position - player.position).length_sq();
                if (d2 < fallback_best_sq) {
                    fallback_best_sq = d2;
                    best_pass_slot = j;
                }
            }
            best_pass_score = 0.25f;
            best_pass_openness = 0.20f;
        }

        // 3. Dribble Utility (8 hoisted radial direction unit vectors)
        float best_dribble_score = 0.0f;
        Vec2 best_dribble_dir{attack_dir, 0.0f};

        if (!is_gk) {
            const auto& nearest_def = state.players[nearest_opp_slot];
            const float skill_edge = std::clamp(
                0.50f + 0.30f * (player.attrs.norm(player.attrs.dribbling) + player.attrs.norm(player.attrs.pace))
                - 0.26f * nearest_def.attrs.norm(nearest_def.attrs.tackling),
                0.10f, 1.0f);
            const auto& ray_dirs = get_dribble_ray_dirs();
            for (int k = 0; k < 8; ++k) {
                const Vec2& dir = ray_dirs[static_cast<std::size_t>(k)];
                const Vec2 ray_end = player.position + dir * DRIBBLE_RAY_LENGTH_M;
                const Vec2 ab = ray_end - player.position;
                const float ab_len_sq = ab.length_sq();

                float boundary_factor = 1.0f;
                if (fm::math::fabs(ray_end.x) > Pitch::HALF_LENGTH - DRIBBLE_BOUNDARY_MARGIN_M ||
                    fm::math::fabs(ray_end.y) > Pitch::HALF_WIDTH - DRIBBLE_BOUNDARY_MARGIN_M) {
                    boundary_factor = DRIBBLE_BOUNDARY_MULT;
                }

                float min_corridor_sq = 1e18f;
                for (int8_t o = opp_start; o < opp_start + 11; ++o) {
                    const auto& opp = state.players[static_cast<std::size_t>(o)];
                    if (opp.sent_off) continue;
                    const float d_seg_sq = point_to_segment_distance_sq(opp.position, player.position, ab, ab_len_sq);
                    if (d_seg_sq < min_corridor_sq) min_corridor_sq = d_seg_sq;
                }

                const float min_corridor = std::sqrt(min_corridor_sq);
                const float open_space = std::clamp((min_corridor - 1.2f) / 5.5f, 0.0f, 1.0f);
                const float goal_align = 0.50f * (dir.x * attack_dir + 1.0f);
                const float ray_score = (DRIBBLE_SPACE_WEIGHT * open_space + DRIBBLE_GOAL_WEIGHT * goal_align + DRIBBLE_SKILL_WEIGHT * skill_edge) * boundary_factor;

                if (ray_score > best_dribble_score) {
                    best_dribble_score = ray_score;
                    best_dribble_dir = dir;
                }
            }

            if (nearest_opp_dist > DRIBBLE_OPEN_SPACE_OPP_DIST_M && player.position.x * attack_dir < PASS_BUILDUP_ATT_X_M) {
                const float space_scale = 1.0f - 0.25f * tactics.tempo;
                best_dribble_score = std::min(DRIBBLE_OPEN_SPACE_CAP, best_dribble_score + DRIBBLE_OPEN_SPACE_BONUS * space_scale);
            } else if (player.position.x * attack_dir >= DRIBBLE_BOX_DEEP_X_M) {
                best_dribble_score *= DRIBBLE_BOX_DEEP_MULT;
            } else if (player.position.x * attack_dir >= DRIBBLE_BOX_EDGE_X_M) {
                best_dribble_score *= DRIBBLE_BOX_EDGE_MULT;
            }
            if (found_box_cross) {
                best_dribble_score *= CROSS_WIDE_DRIBBLE_DAMP;
            }
            best_dribble_score = std::max(0.05f, best_dribble_score - DRIBBLE_DIRECT_PENALTY * direct_delta);
        } else {
            best_dribble_score = 0.05f;
        }

        // 4. Hold / Shield Utility
        float u_shield = is_gk ? SHIELD_GK_BASE : SHIELD_BASE;
        if (!is_gk && best_pass_openness < SHIELD_PRESS_OPENNESS_CUTOFF && nearest_opp_dist < SHIELD_PRESS_DIST_M) {
            u_shield += SHIELD_PRESS_BONUS
                      * (1.0f - best_pass_openness / SHIELD_PRESS_OPENNESS_CUTOFF)
                      * std::clamp(1.0f - nearest_opp_dist / SHIELD_PRESS_DIST_M, 0.0f, 1.0f);
        }
        if (!is_gk) {
            u_shield = std::max(0.02f, u_shield - SHIELD_TEMPO_PENALTY * tempo_delta - SHIELD_DIRECT_PENALTY * direct_delta);
            // Decay prolonged shielding so trapped carriers turn, dribble out, or release instead of stalling
            if (player.shield_hold_ticks > SHIELD_DECAY_START_TICKS) {
                const float decay_frac = std::clamp(
                    static_cast<float>(player.shield_hold_ticks - SHIELD_DECAY_START_TICKS)
                    / static_cast<float>(SHIELD_DECAY_SPAN_TICKS),
                    0.0f, 1.0f);
                u_shield = u_shield * (1.0f - decay_frac) + 0.02f * decay_frac;
            }
        }
        if (u_shoot > 0.0f) {
            u_shoot = std::clamp(u_shoot + SHOOT_TEMPO_BONUS * tempo_delta, 0.0f, 1.0f);
        }
        if (best_pass_slot >= 0) {
            best_pass_score = std::clamp(best_pass_score + PASS_TEMPO_BONUS * tempo_delta + PASS_DIRECT_SCORE_BONUS * direct_delta, 0.0f, 1.25f);
        }

        const float score_shoot   = (u_shoot > 0.0f) ? (u_shoot + state.rng.next_gaussian(0.0f, sigma_decisions)) : -10.0f;
        const float score_pass    = (best_pass_slot >= 0) ? (best_pass_score + state.rng.next_gaussian(0.0f, sigma_decisions)) : -10.0f;
        const float score_dribble = best_dribble_score + state.rng.next_gaussian(0.0f, sigma_decisions);
        const float score_shield  = u_shield + state.rng.next_gaussian(0.0f, sigma_decisions);

        if (score_shoot >= score_pass && score_shoot >= score_dribble && score_shoot >= score_shield) {
            player.current_action = ActionType::Shoot;
            player.action_target_slot = -1;
            player.action_target_pos = target_goal;
            player.move_target = player.position;
            player.carry_commit_ticks = 0;
        } else if (score_pass >= score_dribble && score_pass >= score_shield) {
            player.current_action = ActionType::Pass;
            player.action_target_slot = best_pass_slot;
            player.action_target_pos = state.players[static_cast<std::size_t>(best_pass_slot)].position;
            player.move_target = player.position;
            player.carry_commit_ticks = 0;
        } else if (score_dribble >= score_shield) {
            player.current_action = ActionType::Dribble;
            player.action_target_slot = -1;
            Vec2 dribble_target = player.position + best_dribble_dir * DRIBBLE_TARGET_DIST_M;
            dribble_target.x = std::clamp(dribble_target.x, -Pitch::HALF_LENGTH + 2.5f, Pitch::HALF_LENGTH - 2.5f);
            dribble_target.y = std::clamp(dribble_target.y, -Pitch::HALF_WIDTH + 2.5f, Pitch::HALF_WIDTH - 2.5f);
            player.action_target_pos = dribble_target;
            player.move_target = dribble_target;
            if (!is_gk && nearest_opp_dist > DRIBBLE_OPEN_SPACE_OPP_DIST_M) {
                const float carry_scale = (1.15f - 0.50f * tactics.tempo) * (1.10f - 0.30f * directness);
                const float skill_scale = 0.85f + 0.30f * player.attrs.norm(player.attrs.dribbling);
                const float raw_ticks = static_cast<float>(CARRY_COMMIT_BASE_TICKS) * carry_scale * skill_scale;
                player.carry_commit_ticks = static_cast<uint16_t>(std::clamp(
                    raw_ticks,
                    static_cast<float>(CARRY_COMMIT_MIN_TICKS),
                    static_cast<float>(CARRY_COMMIT_MAX_TICKS)));
            } else {
                player.carry_commit_ticks = 0;
            }
        } else {
            player.current_action = ActionType::Shield;
            player.action_target_slot = -1;
            player.move_target = player.position;
            player.carry_commit_ticks = 0;
        }
        return;
    }

    // =========================================================================
    // OFF-BALL UTILITY EVALUATION (Outfield players; GK handled by GoalkeeperAI)
    // =========================================================================
    if (player.role == RoleId::Goalkeeper) {
        return;
    }

    const Vec2 ball_2d{state.ball.position.x, state.ball.position.y};
    const Vec2 ball_vel_2d{state.ball.velocity.x, state.ball.velocity.y};
    const bool team_in_possession =
        (state.ball.owner_slot >= 0 && ((state.ball.owner_slot < 11) ? 0 : 1) == team_id) ||
        (state.ball.owner_slot == -1 && state.ball.last_touch_team == static_cast<int8_t>(team_id));

    const Vec2 raw_anchor = compute_dynamic_anchor(
        tactics, player.slot_index, ball_2d, team_in_possession, attack_dir, player.role, phase);
    const Vec2 anchor = (!cache || !cache->valid || cache->dismissed_count[team_id] > 0u)
        ? adjust_anchor_for_dismissals(raw_anchor, state, team_id, player.role, team_in_possession, attack_dir)
        : raw_anchor;

    // Intended pass receiver tracks incoming pass cleanly toward ball trajectory
    if (state.ball.owner_slot == -1 && !state.shot_active) {
        if (team_in_possession && state.pass_target_slot == static_cast<int8_t>(player_index)) {
            Vec2 recv_pt = ball_2d + ball_vel_2d * 0.20f;
            if (ball_vel_2d.length_sq() > 1.0f) {
                const Vec2 b_dir = ball_vel_2d.normalized();
                const float proj = std::clamp((player.position - ball_2d).dot(b_dir), 0.0f, 28.0f);
                recv_pt = ball_2d + b_dir * proj;
            }
            recv_pt.x = std::clamp(recv_pt.x, -Pitch::HALF_LENGTH + 1.5f, Pitch::HALF_LENGTH - 1.5f);
            recv_pt.y = std::clamp(recv_pt.y, -Pitch::HALF_WIDTH + 1.5f, Pitch::HALF_WIDTH - 1.5f);
            player.current_action = ActionType::Intercept;
            player.move_target = recv_pt;
            return;
        }

        Vec2 intercept_pt = ball_2d + ball_vel_2d * (team_in_possession ? 0.20f : 0.35f);
        intercept_pt.x = std::clamp(intercept_pt.x, -Pitch::HALF_LENGTH + 1.0f, Pitch::HALF_LENGTH - 1.0f);
        intercept_pt.y = std::clamp(intercept_pt.y, -Pitch::HALF_WIDTH + 1.0f, Pitch::HALF_WIDTH - 1.0f);

        const float my_dist_sq = (player.position - intercept_pt).length_sq();
        int closer_mates = 0;
        const uint8_t my_gk = state.gk_slot(team_id);
        const int8_t mate_start = (team_id == 0) ? 0 : 11;
        for (int8_t j = mate_start; j < mate_start + 11; ++j) {
            if (j == static_cast<int8_t>(player_index) || j == static_cast<int8_t>(my_gk)) continue;
            const auto& mate = state.players[static_cast<std::size_t>(j)];
            if (mate.sent_off || mate.action_cooldown_ticks > 0) continue;
            const float mate_dist_sq = (mate.position - intercept_pt).length_sq();
            const uint8_t mate_local = static_cast<uint8_t>(j % 11);
            if (mate_dist_sq < my_dist_sq || (fm::math::fabs(mate_dist_sq - my_dist_sq) < 0.01f && mate_local < local_slot)) {
                closer_mates++;
            }
        }

        if (closer_mates == 0 || (closer_mates == 1 && my_dist_sq < 64.0f && !team_in_possession)) {
            player.current_action = ActionType::Intercept;
            player.move_target = intercept_pt;
            return;
        }
    }

    // Cover Anchor utility
    Vec2 cover_target = anchor;
    if (!team_in_possession) {
        const float pull_back = (player.role == RoleId::CenterBack || player.role == RoleId::FullBack) ? 1.5f : 2.5f;
        cover_target.x = std::clamp(anchor.x - attack_dir * pull_back, -Pitch::HALF_LENGTH + 3.5f, Pitch::HALF_LENGTH - 3.5f);
    }
    const float dist_from_anchor = (player.position - cover_target).length();
    const float u_cover = COVER_BASE
                        + COVER_DIST_SCALE * std::clamp(dist_from_anchor / COVER_DIST_SPAN_M, 0.0f, 1.0f)
                        * (0.60f + 0.40f * player.attrs.norm(player.attrs.positioning));

    if (!team_in_possession && state.ball.owner_slot >= 0) {
        const auto& carrier = state.players[static_cast<std::size_t>(state.ball.owner_slot)];
        const uint8_t carrier_slot = static_cast<uint8_t>(state.ball.owner_slot);
        const bool use_cache = (cache && cache->valid && carrier.team_id != team_id);
        const auto cross_d2 = [&](uint8_t my_slot) noexcept -> float {
            return (team_id == 0)
                ? cache->cross_dist_sq[my_slot][carrier_slot - 11u]
                : cache->cross_dist_sq[carrier_slot][my_slot - 11u];
        };
        const float my_dist_sq = use_cache ? cross_d2(player_index) : (player.position - carrier.position).length_sq();
        const float my_dist = std::sqrt(my_dist_sq);
        const float tie_margin_sq = 0.01f * (2.0f * my_dist + 0.01f);
        const bool i_am_goal_side = (player.position.x - carrier.position.x) * attack_dir <= 0.5f;
        const bool carrier_in_danger_zone = (carrier.position.x * attack_dir < PRESS_DANGER_ZONE_ATT_X_M);

        int closer_defenders = 0;
        int closer_goal_side = 0;
        const uint8_t my_gk = state.gk_slot(team_id);
        const int8_t mate_start = (team_id == 0) ? 0 : 11;
        for (int8_t j = mate_start; j < mate_start + 11; ++j) {
            if (j == static_cast<int8_t>(player_index) || j == static_cast<int8_t>(my_gk)) continue;
            const auto& mate = state.players[static_cast<std::size_t>(j)];
            if (mate.sent_off) continue;
            const float d2 = use_cache ? cross_d2(static_cast<uint8_t>(j)) : (mate.position - carrier.position).length_sq();
            const uint8_t mate_local = static_cast<uint8_t>(j % 11);
            bool is_closer = false;
            if (d2 < my_dist_sq) {
                is_closer = true;
            } else if (mate_local < local_slot && (d2 - my_dist_sq) <= tie_margin_sq) {
                const float d = std::sqrt(d2);
                is_closer = (fm::math::fabs(d - my_dist) < 0.01f);
            }
            if (is_closer) {
                closer_defenders++;
                if ((mate.position.x - carrier.position.x) * attack_dir <= 0.5f) {
                    closer_goal_side++;
                }
            }
        }

        float u_press = -10.0f;
        const bool high_zone_press = (carrier.position.x * attack_dir > PRESS_HIGH_ZONE_ATT_X_M && my_dist < PRESS_HIGH_ZONE_DIST_M);
        const int max_pressers = (high_zone_press && tactics.pressing_intensity >= 0.55f)
            ? 2
            : ((tactics.pressing_intensity >= 0.72f) ? 2 : 1);
        const bool goal_side_stop = (i_am_goal_side && closer_goal_side == 0 && my_dist < PRESS_GOAL_SIDE_DIST_M && carrier_in_danger_zone);
        if (closer_defenders < max_pressers || goal_side_stop) {
            const float dist_factor = std::clamp(1.0f - my_dist / PRESS_DIST_SPAN_M, 0.0f, 1.0f);
            const float rank_bonus = (closer_defenders == 0 || goal_side_stop)
                ? PRESS_RANK0_BONUS
                : ((closer_defenders == 1) ? PRESS_RANK1_BONUS : PRESS_RANK2_BONUS);
            const float skill_press_bonus = PRESS_SKILL_WEIGHT * (player.attrs.norm(player.attrs.positioning) + player.attrs.norm(player.attrs.pace));
            const float transition_press_bonus = (phase == TeamPhase::DefensiveTransition)
                ? (PRESS_TRANS_BONUS * tactics.pressing_intensity)
                : 0.0f;
            u_press = PRESS_BASE + rank_bonus + skill_press_bonus + PRESS_INTENSITY_WEIGHT * tactics.pressing_intensity * dist_factor + transition_press_bonus;
        }

        const float score_cover = u_cover + state.rng.next_gaussian(0.0f, sigma_decisions);
        const float score_press = (u_press > 0.0f) ? (u_press + state.rng.next_gaussian(0.0f, sigma_decisions)) : -10.0f;

        if (score_press > score_cover) {
            // Engage goal-side in front of the carrier to block shot lanes and step into tackles selectively
            Vec2 press_target = carrier.position + carrier.velocity * 0.20f - Vec2{attack_dir * 0.9f, 0.0f};
            press_target.x = std::clamp(press_target.x, -Pitch::HALF_LENGTH + 1.0f, Pitch::HALF_LENGTH - 1.0f);
            press_target.y = std::clamp(press_target.y, -Pitch::HALF_WIDTH + 1.0f, Pitch::HALF_WIDTH - 1.0f);
            player.current_action = (my_dist < PRESS_TACKLE_COMMIT_DIST_M && player.tackle_cooldown_ticks == 0)
                ? ActionType::Tackle
                : ActionType::Move;
            player.move_target = press_target;
        } else {
            player.current_action = ActionType::Move;
            player.move_target = cover_target;
        }
        return;
    }

    // In possession -> Support Carrier / Make Forward Run / Cover Anchor
    float u_support = -10.0f;
    Vec2 support_target = anchor;
    float u_forward_run = -10.0f;
    Vec2 run_target = anchor;

    if (state.ball.owner_slot >= 0) {
        const auto& carrier = state.players[static_cast<std::size_t>(state.ball.owner_slot)];
        const float dist_anchor_carrier = (anchor - carrier.position).length();
        const float dist_player_carrier = (player.position - carrier.position).length();
        const float support_dist = SUPPORT_DIST_BASE_M + SUPPORT_DIST_DIRECT_SPAN_M * directness;

        if (dist_anchor_carrier < 42.0f) {
            Vec2 dir_to_anchor = (anchor - carrier.position).normalized();
            if (dir_to_anchor.length_sq() < 0.01f) {
                const float side = (((local_slot % 2) == 0) ? 0.7f : -0.7f) * attack_dir;
                dir_to_anchor = Vec2{attack_dir, side}.normalized();
            }
            support_target = carrier.position + dir_to_anchor * support_dist + Vec2{attack_dir * (1.5f + 2.0f * directness), 0.0f};
            support_target.x = std::clamp(support_target.x, -Pitch::HALF_LENGTH + 3.0f, Pitch::HALF_LENGTH - 3.0f);
            support_target.y = std::clamp(support_target.y, -Pitch::HALF_WIDTH + 3.0f, Pitch::HALF_WIDTH - 3.0f);
            u_support = 0.45f + 0.30f * std::clamp(1.0f - fm::math::fabs(dist_player_carrier - support_dist) / 14.0f, 0.0f, 1.0f)
                      - 0.06f * direct_delta;
        }

        const float carrier_forward = fm::math::cos(carrier.facing_rad) * attack_dir;
        const float second_last_opp_att_x = (cache && cache->valid)
            ? cache->second_last_opp_att_x[team_id]
            : MatchRules::second_last_opponent_att_x(state, team_id);
        const float offside_line_att = std::max(0.0f, std::max(carrier.position.x * attack_dir, second_last_opp_att_x));
        const float run_awareness = 0.5f * (player.attrs.norm(player.attrs.decisions) + player.attrs.norm(player.attrs.positioning));
        // Elite attackers hold cleanly behind the line; lower decisions/positioning drift past slightly
        const float offside_hover_offset = 0.88f - 1.75f * run_awareness; // +0.88m (low) .. -0.87m (elite)

        if (carrier_forward > 0.15f &&
            (player.role == RoleId::Forward || player.role == RoleId::Winger || player.role == RoleId::Midfielder) &&
            player.position.x * attack_dir < 38.0f) {
            const float run_depth = FORWARD_RUN_DEPTH_BASE_M + FORWARD_RUN_DEPTH_DIRECT_SPAN_M * directness;
            const float run_cap_att = std::min(Pitch::HALF_LENGTH - 10.5f, offside_line_att + offside_hover_offset);
            const float desired_att_x = std::min(
                std::max(anchor.x * attack_dir, carrier.position.x * attack_dir + run_depth),
                std::max(run_cap_att, carrier.position.x * attack_dir + 1.5f));
            run_target = Vec2{
                std::clamp(desired_att_x * attack_dir,
                           -Pitch::HALF_LENGTH + 3.5f, Pitch::HALF_LENGTH - 10.0f),
                std::clamp(anchor.y, -Pitch::HALF_WIDTH + 3.5f, Pitch::HALF_WIDTH - 3.5f)
            };
            const float role_affinity = (player.role == RoleId::Forward || player.role == RoleId::Winger)
                ? FORWARD_RUN_ROLE_ATT
                : FORWARD_RUN_ROLE_MID;
            const float transition_run_bonus = (phase == TeamPhase::AttackingTransition) ? FORWARD_RUN_TRANS_BONUS : 0.0f;
            u_forward_run = FORWARD_RUN_BASE + role_affinity + transition_run_bonus + FORWARD_RUN_DIRECT_AFFINITY_SPAN * direct_delta;
        }

        // Pull lingering attackers back onside when holding possession
        if (player.position.x * attack_dir > offside_line_att + 0.1f && run_awareness >= 0.35f) {
            const float safe_att = offside_line_att - 0.65f;
            if (cover_target.x * attack_dir > safe_att) {
                cover_target.x = safe_att * attack_dir;
            }
            if (support_target.x * attack_dir > safe_att) {
                support_target.x = safe_att * attack_dir;
            }
        }
    }

    const float score_cover   = u_cover + state.rng.next_gaussian(0.0f, sigma_decisions);
    const float score_support = (u_support > 0.0f) ? (u_support + state.rng.next_gaussian(0.0f, sigma_decisions)) : -10.0f;
    const float score_run     = (u_forward_run > 0.0f) ? (u_forward_run + state.rng.next_gaussian(0.0f, sigma_decisions)) : -10.0f;

    player.current_action = ActionType::Move;
    if (score_run >= score_support && score_run >= score_cover) {
        player.move_target = run_target;
    } else if (score_support >= score_cover) {
        player.move_target = support_target;
    } else {
        player.move_target = cover_target;
    }
}

} // namespace AI
} // namespace fm
