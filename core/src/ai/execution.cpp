#include "fm/ai/execution.hpp"
#include "fm/engine/ball_physics.hpp"
#include "fm/engine/pitch.hpp"
#include "fm/engine/player_kinematics.hpp"
#include "fm/engine/rules.hpp"
#include "fm/math/det_math.hpp"
#include <algorithm>

namespace fm {
namespace AI {

namespace {

// Documented execution & xG tuning constants (SPEC_MATCH_ENGINE §5.2 physical guardrails)
constexpr float PRESSURE_CLOSE_DIST_M = 2.5f;
constexpr float PRESSURE_CLEAR_DIST_M = 6.0f;
constexpr float PRESSURE_SPAN_M = PRESSURE_CLEAR_DIST_M - PRESSURE_CLOSE_DIST_M;

constexpr float XG_PENALTY_VALUE = 0.76f;
constexpr float XG_INTERCEPT = -3.14f;
constexpr float XG_GOAL_ANGLE_WEIGHT = 2.65f;
constexpr float XG_DISTANCE_WEIGHT = -0.075f;
constexpr float XG_BLOCKER_WEIGHT = -0.45f;
constexpr float XG_PRESSURE_WEIGHT = -0.32f;
constexpr float XG_GK_OPEN_WEIGHT = 1.65f;
constexpr float XG_HEADER_MOD = -0.55f;
constexpr int XG_MAX_BLOCKERS = 4;

constexpr float PASS_SHORT_DIST_THRESHOLD_M = 12.0f;
constexpr float PASS_LOFT_KNEE_DIST_M = 16.0f;
constexpr float PASS_GK_MAX_SPEED_MS = 13.5f;
constexpr float PASS_GK_LOFT_MS = 0.40f;
constexpr float PASS_SHORT_LOFT_BASE_MS = 0.65f;
constexpr float PASS_SHORT_LOFT_SLOPE = 0.08f;
constexpr float PASS_SHORT_LOFT_MAX_MS = 1.95f;
constexpr float PASS_LONG_LOFT_BASE_MS = 2.25f;
constexpr float PASS_LONG_LOFT_SLOPE = 0.22f;
constexpr float PASS_LONG_LOFT_MAX_MS = 6.20f;
constexpr float PASS_DIRECT_SHORT_LOFT_DIST_M = 9.0f;
constexpr float PASS_LOFT_CLAMP_MIN_MS = 0.40f;
constexpr float PASS_LOFT_CLAMP_MAX_MS = 6.80f;
constexpr float PASS_SIGMA_THETA_BASE = 0.022f;
constexpr float PASS_POWER_SIGMA_BASE = 0.022f;
constexpr uint16_t PASS_COOLDOWN_TICKS = 10;

constexpr float SHOT_CORNER_BIAS_BASE_M = 0.62f;
constexpr float SHOT_CORNER_BIAS_SKILL_M = 0.68f;
constexpr float SHOT_GK_CENTER_TIE_EPS_M = 0.02f;
constexpr float SHOT_SIGMA_THETA_BASE = 0.238f;   // §5.2 guardrail: 0.14 - 0.28 rad
constexpr float SHOT_SIGMA_VZ_BASE = 3.5f;        // §5.2 guardrail: 1.2 - 3.5 m/s
constexpr float SHOT_SPEED_BASE_MS = 19.0f;
constexpr float SHOT_SPEED_SKILL_MS = 7.0f;
constexpr float SHOT_SPIN_BASE_RAD_S = 10.0f;
constexpr float SHOT_SPIN_SKILL_RAD_S = 18.0f;
constexpr uint16_t SHOT_COOLDOWN_TICKS = 6;

// Stage 5C: Set-piece shot constants (penalties & direct free kicks)
constexpr float PENALTY_CORNER_BIAS_BASE_M = 2.25f;
constexpr float PENALTY_CORNER_BIAS_SKILL_M = 0.85f;
constexpr float PENALTY_SIGMA_THETA_BASE = 0.038f;
constexpr float PENALTY_SIGMA_THETA_SKILL_SPAN = 0.028f;
constexpr float PENALTY_SPEED_BASE_MS = 26.0f;
constexpr float PENALTY_SPEED_SKILL_MS = 5.0f;
constexpr float PENALTY_AIM_Z_MIN_M = 0.35f;
constexpr float PENALTY_AIM_Z_SPAN_M = 1.55f;
constexpr float PENALTY_SIGMA_VZ_BASE = 0.36f;
constexpr float PENALTY_SIGMA_VZ_SKILL_SPAN = 0.26f;
constexpr float FK_CORNER_BIAS_BASE_M = 1.45f;
constexpr float FK_CORNER_BIAS_SKILL_M = 1.15f;
constexpr float FK_SIGMA_THETA_MIN = 0.142f;       // §5.2 guardrail: 0.14 - 0.28 rad
constexpr float FK_SIGMA_THETA_SPAN = 0.048f;
constexpr float FK_SPEED_BASE_MS = 21.5f;
constexpr float FK_SPEED_SKILL_MS = 6.0f;
constexpr float FK_WALL_CLEAR_VZ_BONUS_MS = 1.15f;
constexpr float FK_SPIN_BASE_RAD_S = 14.0f;
constexpr float FK_SPIN_SKILL_RAD_S = 16.0f;

// Stage 5D: Wing crossing & aerial header constants (§5.2 guardrails)
constexpr float CROSS_ZONE_ATT_X_M = 33.0f;
constexpr float CROSS_ZONE_MIN_ABS_Y_M = 16.5f;
constexpr float CROSS_BOX_TARGET_ATT_X_M = 36.0f;
constexpr float CROSS_BOX_TARGET_MAX_ABS_Y_M = 11.5f;
constexpr float CROSS_SPEED_BASE_MS = 16.0f;
constexpr float CROSS_SPEED_SLOPE = 0.22f;
constexpr float CROSS_SPEED_MIN_MS = 16.0f;
constexpr float CROSS_SPEED_MAX_MS = 22.5f;
constexpr float CROSS_TARGET_HEIGHT_M = 2.20f;
constexpr float CROSS_LOFT_MIN_MS = 3.8f;
constexpr float CROSS_LOFT_MAX_MS = 9.5f;
constexpr float CROSS_SPIN_BASE_RAD_S = 12.0f;
constexpr float CROSS_SPIN_SKILL_RAD_S = 8.0f;
constexpr float HEADER_SHOT_MAX_DIST_M = 10.5f;
constexpr float HEADER_SHOT_MAX_ABS_Y_M = 8.0f;
constexpr float HEADER_SHOT_SPEED_BASE_MS = 10.5f;
constexpr float HEADER_SHOT_SPEED_SKILL_MS = 4.5f;
constexpr float HEADER_SIGMA_THETA_MIN = 0.25f;      // §5.2 guardrail: 0.14 - 0.28 rad
constexpr float HEADER_SIGMA_THETA_MAX = 0.28f;
constexpr float HEADER_SIGMA_VZ_BASE = 2.85f;        // §5.2 guardrail: 1.2 - 3.5 m/s
constexpr float HEADER_SIGMA_VZ_CONTESTED = 0.65f;

float compute_pressure_factor(const MatchState& state, const PlayerAgent& carrier) {
    const int8_t opp_start = (carrier.team_id == 0) ? 11 : 0;
    float min_dist = 1e9f;
    for (int8_t o = opp_start; o < opp_start + 11; ++o) {
        const auto& opp = state.players[static_cast<std::size_t>(o)];
        if (opp.sent_off) continue;
        const float d = (opp.position - carrier.position).length();
        if (d < min_dist) min_dist = d;
    }
    if (min_dist <= PRESSURE_CLOSE_DIST_M) return 1.0f;
    if (min_dist >= PRESSURE_CLEAR_DIST_M) return 0.0f;
    return (PRESSURE_CLEAR_DIST_M - min_dist) / PRESSURE_SPAN_M;
}

Vec2 rotate_vec2(const Vec2& v, float rad) {
    const float c = fm::math::cos(rad);
    const float s = fm::math::sin(rad);
    return Vec2{v.x * c - v.y * s, v.x * s + v.y * c};
}

struct GoalArrivalPreview {
    Vec3 pos{0.0f, 0.0f, 0.0f};
    float flight_time_s{0.5f};
};

GoalArrivalPreview predict_goal_plane_arrival(const BallState& initial_ball, float goal_x, float attack_dir) {
    BallState preview = initial_ball;
    preview.owner_slot = -1;
    Vec3 prev_pos = preview.position;

    for (int step = 0; step < 80; ++step) {
        BallPhysics::step(preview, Pitch::DT);
        if ((preview.position.x - goal_x) * attack_dir >= 0.0f) {
            const float dx = preview.position.x - prev_pos.x;
            const float frac = (fm::math::fabs(dx) > 1e-4f)
                ? std::clamp((goal_x - prev_pos.x) / dx, 0.0f, 1.0f)
                : 1.0f;
            const float t_exact = (static_cast<float>(step) + frac) * Pitch::DT;
            return GoalArrivalPreview{
                Vec3{
                    goal_x,
                    prev_pos.y + (preview.position.y - prev_pos.y) * frac,
                    std::max(0.0f, prev_pos.z + (preview.position.z - prev_pos.z) * frac)
                },
                std::max(t_exact, 0.05f)
            };
        }
        if (fm::math::fabs(preview.position.y) > Pitch::HALF_WIDTH + 2.0f ||
            preview.velocity.length_sq() < 1.0f) {
            return GoalArrivalPreview{
                Vec3{goal_x, preview.position.y, std::max(0.0f, preview.position.z)},
                std::max(static_cast<float>(step + 1) * Pitch::DT, 0.05f)
            };
        }
        prev_pos = preview.position;
    }

    return GoalArrivalPreview{
        Vec3{goal_x, preview.position.y, std::max(0.0f, preview.position.z)},
        4.0f
    };
}

} // namespace

float compute_shot_xg(const MatchState& state,
                      uint8_t shooter_slot,
                      const Vec2& shot_origin,
                      bool is_header,
                      bool is_penalty) {
    if (is_penalty) {
        return XG_PENALTY_VALUE;
    }
    if (shooter_slot >= state.players.size()) {
        return 0.01f;
    }

    const auto& shooter = state.players[shooter_slot];
    const uint8_t team_id = shooter.team_id;
    const float goal_x = Pitch::target_goal_x(team_id, state.half);
    const Vec2 goal_center{goal_x, 0.0f};
    const float dist_to_goal = (goal_center - shot_origin).length();

    // Visible goal angle subtended between the two goalposts via atan2(|v1 x v2|, v1 . v2)
    const Vec2 v1 = Vec2{goal_x, -Pitch::HALF_GOAL_WIDTH} - shot_origin;
    const Vec2 v2 = Vec2{goal_x, Pitch::HALF_GOAL_WIDTH} - shot_origin;
    const float cross_mag = fm::math::fabs(v1.x * v2.y - v1.y * v2.x);
    const float dot_val = v1.x * v2.x + v1.y * v2.y;
    const float goal_angle = fm::math::atan2(cross_mag, dot_val);

    // Outfield defender lane density inside shooting cone and immediate shooting pressure
    const int8_t opp_start = (team_id == 0) ? 11 : 0;
    const uint8_t opp_gk_slot = state.gk_slot(static_cast<uint8_t>(1 - team_id));
    const Vec2 shot_vec = goal_center - shot_origin;
    const float shot_len_sq = std::max(shot_vec.length_sq(), 1e-4f);
    const float shot_len = std::max(dist_to_goal, 0.01f);
    const Vec2 shot_dir = shot_vec * (1.0f / shot_len);

    int blockers_in_cone = 0;
    float min_opp_dist_sq = 1e18f;
    for (int8_t o = opp_start; o < opp_start + 11; ++o) {
        if (o == static_cast<int8_t>(opp_gk_slot)) continue;
        const auto& opp = state.players[static_cast<std::size_t>(o)];
        if (opp.sent_off) continue;
        const Vec2& opp_pos = opp.position;
        const Vec2 rel = opp_pos - shot_origin;
        const float d2 = rel.length_sq();
        if (d2 < min_opp_dist_sq) min_opp_dist_sq = d2;

        const float along = rel.dot(shot_vec) / shot_len_sq;
        if (along <= 0.02f || along >= 0.99f) continue;

        const float perp = fm::math::fabs(rel.x * shot_dir.y - rel.y * shot_dir.x);
        const float cone_half_w = Pitch::HALF_GOAL_WIDTH * along + 0.35f;
        if (perp <= cone_half_w) {
            blockers_in_cone++;
        }
    }
    const float min_opp_dist = std::sqrt(min_opp_dist_sq);
    blockers_in_cone = std::min(blockers_in_cone, XG_MAX_BLOCKERS);

    float pressure = 0.0f;
    if (min_opp_dist <= PRESSURE_CLOSE_DIST_M) {
        pressure = 1.0f;
    } else if (min_opp_dist < PRESSURE_CLEAR_DIST_M) {
        pressure = (PRESSURE_CLEAR_DIST_M - min_opp_dist) / PRESSURE_SPAN_M;
    }

    // Goalkeeper position offset: open-goal bonus when GK is off the shot ray or far from the goal line
    const Vec2& gk_pos = state.players[opp_gk_slot].position;
    const Vec2 gk_rel = gk_pos - shot_origin;
    const float gk_along = gk_rel.dot(shot_vec) / shot_len_sq;
    const float gk_perp = fm::math::fabs(gk_rel.x * shot_dir.y - gk_rel.y * shot_dir.x);
    const float gk_goal_dist = (gk_pos - goal_center).length();

    float gk_open_factor = 0.0f;
    if (gk_along <= 0.0f || gk_along > 1.08f) {
        gk_open_factor = 1.0f;
    } else {
        const float ray_offset = std::clamp((gk_perp - 0.65f) / 2.20f, 0.0f, 1.0f);
        const float line_offset = std::clamp((gk_goal_dist - 6.0f) / 5.50f, 0.0f, 1.0f);
        gk_open_factor = std::max(ray_offset, line_offset);
    }

    const float logit = XG_INTERCEPT
                      + XG_GOAL_ANGLE_WEIGHT * goal_angle
                      + XG_DISTANCE_WEIGHT * dist_to_goal
                      + XG_BLOCKER_WEIGHT * static_cast<float>(blockers_in_cone)
                      + XG_PRESSURE_WEIGHT * pressure
                      + XG_GK_OPEN_WEIGHT * gk_open_factor
                      + (is_header ? XG_HEADER_MOD : 0.0f);

    const float xg = 1.0f / (1.0f + fm::math::exp(-logit));
    return std::clamp(xg, 0.01f, 0.95f);
}

void execute_action(MatchState& state, uint8_t player_index) {
    std::vector<MatchEvent> unused;
    execute_action(state, player_index, unused);
}

void execute_action(MatchState& state, uint8_t player_index, std::vector<MatchEvent>& events) {
    if (player_index >= state.players.size()) return;
    if (state.ball.owner_slot != static_cast<int8_t>(player_index)) return;

    auto& player = state.players[player_index];
    const float attack_dir = Pitch::attack_direction(player.team_id, state.half);
    const float pressure = compute_pressure_factor(state, player);
    const Vec2 ball_2d{state.ball.position.x, state.ball.position.y};

    if (player.current_action == ActionType::Pass) {
        if (player.action_target_slot < 0 || player.action_target_slot >= 22) {
            return;
        }

        const auto& receiver = state.players[static_cast<std::size_t>(player.action_target_slot)];
        const float raw_dist = (receiver.position - ball_2d).length();

        // Crisp ground/skimming pass velocity compensating for turf friction without overshooting touchlines
        const auto& team_tactics = (player.team_id == 0) ? state.home_tactics : state.away_tactics;
        const float attr_norm = player.attrs.norm(player.attrs.passing);
        const float tempo = team_tactics.tempo;
        const float directness = team_tactics.passing_directness;
        const float tempo_speed_mult = (0.92f + 0.16f * tempo) * (0.96f + 0.08f * directness);
        const float tempo_disp_mult = 0.92f + 0.16f * tempo;

        const bool to_gk = (receiver.role == RoleId::Goalkeeper);
        const bool is_cross = !to_gk &&
                              (ball_2d.x * attack_dir >= CROSS_ZONE_ATT_X_M) &&
                              (fm::math::fabs(ball_2d.y) >= CROSS_ZONE_MIN_ABS_Y_M) &&
                              (receiver.position.x * attack_dir >= CROSS_BOX_TARGET_ATT_X_M) &&
                              (fm::math::fabs(receiver.position.y) <= CROSS_BOX_TARGET_MAX_ABS_Y_M);

        Vec2 lead_target = receiver.position;
        float est_speed = 15.0f;
        float pass_speed = 15.0f;
        float vz = PASS_GK_LOFT_MS;
        Vec3 pass_spin{0.0f, 0.0f, 0.0f};
        Vec2 exec_dir{attack_dir, 0.0f};

        if (is_cross) {
            // Deliver into front-post, penalty-spot, or back-post corridor blended with runner position
            const float goal_x = Pitch::target_goal_x(player.team_id, state.half);
            const float cross_side = (ball_2d.y >= 0.0f) ? 1.0f : -1.0f;
            const Vec2 front_post{goal_x - attack_dir * 6.5f, cross_side * 3.8f};
            const Vec2 pen_spot{goal_x - attack_dir * 11.0f, 0.0f};
            const Vec2 back_post{goal_x - attack_dir * 7.5f, -cross_side * 4.5f};

            Vec2 corridor = pen_spot;
            const float d_front = (receiver.position - front_post).length_sq();
            const float d_pen = (receiver.position - pen_spot).length_sq();
            const float d_back = (receiver.position - back_post).length_sq();
            if (d_front <= d_pen && d_front <= d_back) corridor = front_post;
            else if (d_back <= d_pen) corridor = back_post;

            lead_target = corridor * 0.45f + (receiver.position + receiver.velocity * 0.25f) * 0.55f;
            // Keep cross delivery outside the goal line (parallel arc into box, never sailing directly into goal mouth)
            const float min_cross_depth = 5.5f;
            const float max_x_in = Pitch::HALF_LENGTH - min_cross_depth;
            lead_target.x = std::clamp(lead_target.x, -max_x_in, max_x_in);
            lead_target.y = std::clamp(lead_target.y, -Pitch::HALF_WIDTH + 3.0f, Pitch::HALF_WIDTH - 3.0f);

            Vec2 ideal_dir = (lead_target - ball_2d).normalized();
            if (ideal_dir.length_sq() < 0.01f) ideal_dir = Vec2{attack_dir, 0.0f};
            const float cross_dist = (lead_target - ball_2d).length();
            est_speed = std::clamp(CROSS_SPEED_BASE_MS + cross_dist * CROSS_SPEED_SLOPE, CROSS_SPEED_MIN_MS, CROSS_SPEED_MAX_MS);
            const float sigma_cross = 0.068f * (1.15f - 0.65f * attr_norm) * (1.0f + 0.45f * pressure);
            const float theta_err = state.rng.next_gaussian(0.0f, sigma_cross);
            const float power_err = std::clamp(state.rng.next_gaussian(1.0f, 0.045f * (1.0f - 0.45f * attr_norm)), 0.90f, 1.10f);
            exec_dir = rotate_vec2(ideal_dir, theta_err);
            pass_speed = est_speed * power_err;
            // Arc cross squarely through 1.65-2.65m aerial duel band at target corridor
            const float est_t = std::clamp(cross_dist / std::max(pass_speed * 0.85f, 1.0f), 0.65f, 1.95f);
            vz = std::clamp((CROSS_TARGET_HEIGHT_M - state.ball.position.z + 0.5f * 9.81f * est_t * est_t) / est_t,
                            CROSS_LOFT_MIN_MS, CROSS_LOFT_MAX_MS);
            const float curl_sign = cross_side * attack_dir;
            pass_spin = Vec3{0.0f, 0.0f, curl_sign * (CROSS_SPIN_BASE_RAD_S + CROSS_SPIN_SKILL_RAD_S * attr_norm)};
        } else {
            est_speed = ((raw_dist <= PASS_SHORT_DIST_THRESHOLD_M)
                ? std::clamp(raw_dist * 0.72f + 8.5f, 11.0f, 17.2f)
                : std::clamp(raw_dist * 0.48f + 11.2f, 16.8f, 22.8f)) * (0.84f + 0.30f * attr_norm);
            if (to_gk) {
                est_speed = std::min(est_speed, PASS_GK_MAX_SPEED_MS);
            }
            const float est_time = raw_dist / std::max(est_speed * 0.84f, 1.0f);

            const float lead_frac = 0.16f + 0.14f * directness;
            const float lead_cap_s = 0.22f + 0.14f * directness;
            lead_target = to_gk
                ? receiver.position
                : (receiver.position + receiver.velocity * std::min(est_time * lead_frac, lead_cap_s));
            lead_target.x = std::clamp(lead_target.x, -Pitch::HALF_LENGTH + 4.8f, Pitch::HALF_LENGTH - 4.8f);
            lead_target.y = std::clamp(lead_target.y, -Pitch::HALF_WIDTH + 4.8f, Pitch::HALF_WIDTH - 4.8f);
            if (to_gk) {
                // Aim slightly outside goalposts if GK is near center of goal so mis-hit backpasses never enter goal
                const float safe_y_sign = (receiver.position.y >= 0.0f) ? 1.0f : -1.0f;
                if (fm::math::fabs(receiver.position.y) < Pitch::HALF_GOAL_WIDTH + 0.8f) {
                    lead_target.y = safe_y_sign * (Pitch::HALF_GOAL_WIDTH + 1.2f);
                }
                lead_target.x = std::clamp(receiver.position.x, -Pitch::HALF_LENGTH + 2.5f, Pitch::HALF_LENGTH - 2.5f);
            } else if ((lead_target.x - ball_2d.x) * attack_dir < 0.0f &&
                       lead_target.x * attack_dir < -25.0f &&
                       fm::math::fabs(lead_target.y) < Pitch::HALF_GOAL_WIDTH + 2.8f) {
                // Never aim a backward outfield pass directly toward the own goal mouth
                const float safe_y_sign = (lead_target.y >= 0.0f) ? 1.0f : -1.0f;
                lead_target.y = safe_y_sign * (Pitch::HALF_GOAL_WIDTH + 3.0f);
            }

            Vec2 ideal_dir = (lead_target - ball_2d).normalized();
            if (ideal_dir.length_sq() < 0.01f) {
                ideal_dir = Vec2{attack_dir, 0.0f};
            }

            const float sigma_theta = (to_gk ? 0.5f : 1.0f) * PASS_SIGMA_THETA_BASE * (1.0f - 0.94f * attr_norm) * (1.0f + 1.50f * pressure) * (1.40f - 0.40f * player.stamina_pct) * tempo_disp_mult;
            const float theta_err = state.rng.next_gaussian(0.0f, sigma_theta);
            const float power_err = std::clamp(state.rng.next_gaussian(1.0f, PASS_POWER_SIGMA_BASE * (1.0f - 0.5f * attr_norm)), 0.91f, 1.09f);

            exec_dir = rotate_vec2(ideal_dir, theta_err);
            pass_speed = est_speed * power_err * tempo_speed_mult;
            // Stage 5B: passing_directness governs turf-pass vs lofted switch / clipped ball over midfield traffic
            if (!to_gk) {
                const bool is_gk = (player.role == RoleId::Goalkeeper);
                const bool is_forward_pass = (lead_target.x - ball_2d.x) * attack_dir > 8.0f;
                const bool is_def_long = is_forward_pass && (ball_2d.x * attack_dir < -14.0f && raw_dist > 15.5f);
                if (is_forward_pass && ((raw_dist > 18.5f && (directness >= 0.45f || is_gk)) || is_def_long)) {
                    const float est_t = std::clamp(raw_dist / std::max(pass_speed * 0.84f, 1.0f), 0.72f, 2.00f);
                    const float target_h = (is_gk || raw_dist > 23.0f) ? 2.22f : 2.04f;
                    const float arc_vz = (target_h - state.ball.position.z + 0.5f * 9.81f * est_t * est_t) / est_t;
                    const float loft_blend = (is_gk || is_def_long) ? 0.92f : std::clamp(0.36f + 0.64f * directness, 0.0f, 1.0f);
                    const float ground_vz = std::clamp(PASS_LONG_LOFT_BASE_MS + (raw_dist - PASS_LOFT_KNEE_DIST_M) * PASS_LONG_LOFT_SLOPE, PASS_LONG_LOFT_BASE_MS, PASS_LONG_LOFT_MAX_MS);
                    vz = std::clamp(ground_vz * (1.0f - loft_blend) + arc_vz * loft_blend, PASS_LOFT_CLAMP_MIN_MS, 9.2f);
                } else {
                    const float base_vz = (raw_dist <= PASS_LOFT_KNEE_DIST_M)
                        ? std::clamp(PASS_SHORT_LOFT_BASE_MS + raw_dist * PASS_SHORT_LOFT_SLOPE, PASS_SHORT_LOFT_BASE_MS, PASS_SHORT_LOFT_MAX_MS)
                        : std::clamp(PASS_LONG_LOFT_BASE_MS + (raw_dist - PASS_LOFT_KNEE_DIST_M) * PASS_LONG_LOFT_SLOPE, PASS_LONG_LOFT_BASE_MS, PASS_LONG_LOFT_MAX_MS);
                    const float direct_loft_mult = (raw_dist <= PASS_DIRECT_SHORT_LOFT_DIST_M)
                        ? (0.80f + 0.25f * directness)
                        : (0.62f + 0.82f * directness);
                    vz = std::clamp(base_vz * direct_loft_mult, PASS_LOFT_CLAMP_MIN_MS, PASS_LOFT_CLAMP_MAX_MS);
                }
            }
        }

        state.ball.velocity = Vec3{exec_dir.x * pass_speed, exec_dir.y * pass_speed, vz};
        state.ball.spin_rad_s = pass_spin;
        state.ball.owner_slot = -1;
        state.ball.last_touch_slot = static_cast<int8_t>(player_index);
        state.ball.last_touch_team = static_cast<int8_t>(player.team_id);
        state.ball.claim_lock_ticks = 2;
        state.shot_active = false;
        state.shot_is_header = false;
        state.penalty_in_flight = false;
        state.open_play_pass_active = true;
        state.pass_target_slot = player.action_target_slot;
        state.last_passer_slot = -1;
        if (state.last_possessing_team != static_cast<int8_t>(player.team_id)) {
            state.last_possessing_team = static_cast<int8_t>(player.team_id);
            state.possession_change_tick = state.tick;
        }
        MatchRules::capture_offside_snapshot(state, player.team_id, static_cast<int8_t>(player_index));

        player.facing_rad = fm::math::atan2(exec_dir.y, exec_dir.x);
        player.action_cooldown_ticks = PASS_COOLDOWN_TICKS;
        player.carry_commit_ticks = 0;

        MatchEvent pass_evt{};
        pass_evt.tick = state.tick;
        pass_evt.type = EventType::Pass;
        pass_evt.primary_slot = static_cast<int8_t>(player_index);
        pass_evt.secondary_slot = player.action_target_slot;
        pass_evt.location = ball_2d;
        events.push_back(pass_evt);
        return;
    }

    if (player.current_action == ActionType::Shoot) {
        const float goal_x = Pitch::target_goal_x(player.team_id, state.half);
        const uint8_t opp_gk_slot = state.gk_slot(static_cast<uint8_t>(1 - player.team_id));
        const auto& opp_gk = state.players[opp_gk_slot];
        const float attr_norm = player.attrs.norm(player.attrs.shooting);

        // Aim toward open side of goal (symmetric coin flip when GK is dead center); higher shooting places closer to corner
        const float corner_bias = SHOT_CORNER_BIAS_BASE_M + SHOT_CORNER_BIAS_SKILL_M * attr_norm;
        const float aim_y = (fm::math::fabs(opp_gk.position.y) < SHOT_GK_CENTER_TIE_EPS_M)
            ? ((state.rng.next_float() < 0.5f) ? -corner_bias : corner_bias)
            : ((opp_gk.position.y > 0.0f) ? -corner_bias : corner_bias);
        const float aim_z = 1.02f + 1.35f * state.rng.next_float();
        const Vec2 aim_2d{goal_x, aim_y};

        Vec2 ideal_dir = (aim_2d - ball_2d).normalized();
        if (ideal_dir.length_sq() < 0.01f) {
            ideal_dir = Vec2{attack_dir, 0.0f};
        }

        const float sigma_theta = SHOT_SIGMA_THETA_BASE * (1.0f - 0.16f * attr_norm) * (1.0f + 0.55f * pressure) * (1.65f - 0.65f * player.stamina_pct);
        const float theta_err = state.rng.next_gaussian(0.0f, sigma_theta);
        const float power_err = std::clamp(state.rng.next_gaussian(1.0f, 0.09f * (1.0f - 0.5f * attr_norm)), 0.80f, 1.22f);

        const Vec2 exec_dir = rotate_vec2(ideal_dir, theta_err);
        const float shot_speed = (SHOT_SPEED_BASE_MS + SHOT_SPEED_SKILL_MS * attr_norm) * power_err;

        const float dist_to_goal = std::max(fm::math::fabs(goal_x - ball_2d.x), 1.0f);
        const float vx = exec_dir.x * shot_speed;
        const float vy = exec_dir.y * shot_speed;
        const float t_est = (fm::math::fabs(vx) > 1.0f) ? (dist_to_goal / fm::math::fabs(vx)) : (dist_to_goal / shot_speed);
        const float ideal_vz = (aim_z - state.ball.position.z) / std::max(t_est, 0.1f) + 0.5f * 9.81f * t_est;
        const float sigma_vz = (SHOT_SIGMA_VZ_BASE + 0.08f * dist_to_goal) * (1.0f - 0.18f * attr_norm) * (1.0f + 0.45f * pressure);
        const float vz = std::clamp(ideal_vz + state.rng.next_gaussian(0.0f, sigma_vz), -0.8f, 18.0f);

        const float curl_sign = ((aim_y >= 0.0f) ? 1.0f : -1.0f) * attack_dir;
        const float spin_mag = (SHOT_SPIN_BASE_RAD_S + SHOT_SPIN_SKILL_RAD_S * attr_norm) * (0.4f + 0.6f * state.rng.next_float());
        state.ball.spin_rad_s = Vec3{0.0f, 0.0f, curl_sign * spin_mag};
        state.ball.velocity = Vec3{vx, vy, vz};
        state.ball.owner_slot = -1;
        state.ball.last_touch_slot = static_cast<int8_t>(player_index);
        state.ball.last_touch_team = static_cast<int8_t>(player.team_id);
        state.ball.claim_lock_ticks = 2;
        state.pass_target_slot = -1;
        state.open_play_pass_active = false;
        state.last_passer_slot = -1;
        if (state.last_possessing_team != static_cast<int8_t>(player.team_id)) {
            state.last_possessing_team = static_cast<int8_t>(player.team_id);
            state.possession_change_tick = state.tick;
        }

        // Exact drag-aware & spin-aware arrival point and flight time at the goal plane
        const GoalArrivalPreview arrival = predict_goal_plane_arrival(state.ball, goal_x, attack_dir);
        const Vec3 arrival_pos = arrival.pos;
        const float arrival_dist_2d = std::max((Vec2{arrival_pos.x, arrival_pos.y} - ball_2d).length(), 1.0f);
        const float effective_flight_speed = std::clamp(arrival_dist_2d / arrival.flight_time_s, 6.0f, 38.0f);

        state.shot_active = true;
        state.shot_is_header = false;
        state.penalty_in_flight = false;
        state.shot_shooter_slot = static_cast<int8_t>(player_index);
        state.shot_fired_tick = state.tick;
        state.shot_gk_start_pos = opp_gk.position;
        state.shot_origin = ball_2d;
        state.shot_target_pos = arrival_pos;
        state.shot_initial_speed = effective_flight_speed;
        MatchRules::capture_offside_snapshot(state, player.team_id, static_cast<int8_t>(player_index));

        player.facing_rad = fm::math::atan2(exec_dir.y, exec_dir.x);
        player.action_cooldown_ticks = SHOT_COOLDOWN_TICKS;
        player.carry_commit_ticks = 0;

        const float xg_est = compute_shot_xg(state, player_index, ball_2d, false, false);

        MatchEvent shot_evt{};
        shot_evt.tick = state.tick;
        shot_evt.type = EventType::Shot;
        shot_evt.primary_slot = static_cast<int8_t>(player_index);
        shot_evt.location = ball_2d;
        shot_evt.xg_value = xg_est;
        events.push_back(shot_evt);

        if (fm::math::fabs(arrival_pos.y) < Pitch::HALF_GOAL_WIDTH && arrival_pos.z < Pitch::GOAL_HEIGHT) {
            MatchEvent sot_evt{};
            sot_evt.tick = state.tick;
            sot_evt.type = EventType::ShotOnTarget;
            sot_evt.primary_slot = static_cast<int8_t>(player_index);
            sot_evt.location = ball_2d;
            sot_evt.xg_value = xg_est;
            events.push_back(sot_evt);
        }
        return;
    }

    if (player.current_action == ActionType::Dribble) {
        player.move_target = player.action_target_pos;
    } else if (player.current_action == ActionType::Shield) {
        player.move_target = player.position;
        const int8_t opp_start = (player.team_id == 0) ? 11 : 0;
        float min_d2 = 1e9f;
        Vec2 nearest_opp = player.position;
        for (int8_t o = opp_start; o < opp_start + 11; ++o) {
            const auto& opp = state.players[static_cast<std::size_t>(o)];
            if (opp.sent_off) continue;
            const Vec2& op = opp.position;
            const float d2 = (op - player.position).length_sq();
            if (d2 < min_d2) {
                min_d2 = d2;
                nearest_opp = op;
            }
        }
        if (min_d2 < 100.0f) {
            const Vec2 away = (player.position - nearest_opp).normalized();
            if (away.length_sq() > 0.01f) {
                const float target_angle = fm::math::atan2(away.y, away.x);
                float diff = target_angle - player.facing_rad;
                while (diff > fm::math::PI) diff -= fm::math::TWO_PI;
                while (diff < -fm::math::PI) diff += fm::math::TWO_PI;
                const float max_turn = 12.0f * Pitch::DT;
                player.facing_rad += std::clamp(diff, -max_turn, max_turn);
                while (player.facing_rad > fm::math::PI) player.facing_rad -= fm::math::TWO_PI;
                while (player.facing_rad < -fm::math::PI) player.facing_rad += fm::math::TWO_PI;
            }
        }
    }
}

void execute_set_piece_shot(MatchState& state,
                            uint8_t taker_slot,
                            bool is_penalty,
                            std::vector<MatchEvent>& events) {
    if (taker_slot >= state.players.size()) return;

    auto& taker = state.players[taker_slot];
    const uint8_t team_id = taker.team_id;
    const float attack_dir = Pitch::attack_direction(team_id, state.half);
    const float goal_x = Pitch::target_goal_x(team_id, state.half);
    const uint8_t opp_gk_slot = state.gk_slot(static_cast<uint8_t>(1 - team_id));
    const auto& opp_gk = state.players[opp_gk_slot];
    const float attr_norm = taker.attrs.norm(taker.attrs.shooting);
    const Vec2 ball_2d{state.ball.position.x, state.ball.position.y};

    float aim_y = 0.0f;
    float aim_z = 1.0f;
    float shot_speed = 25.0f;
    float sigma_theta = 0.15f;
    float sigma_vz = 1.2f;
    Vec3 spin{0.0f, 0.0f, 0.0f};
    float vz_bonus = 0.0f;

    if (is_penalty) {
        const float side_sign = (state.rng.next_float() < 0.5f) ? -1.0f : 1.0f;
        const float corner_bias = PENALTY_CORNER_BIAS_BASE_M + PENALTY_CORNER_BIAS_SKILL_M * attr_norm;
        aim_y = side_sign * corner_bias;
        aim_z = PENALTY_AIM_Z_MIN_M + PENALTY_AIM_Z_SPAN_M * state.rng.next_float();
        sigma_theta = PENALTY_SIGMA_THETA_BASE + PENALTY_SIGMA_THETA_SKILL_SPAN * (1.0f - attr_norm);
        const float power_err = std::clamp(state.rng.next_gaussian(1.0f, 0.04f), 0.90f, 1.10f);
        shot_speed = (PENALTY_SPEED_BASE_MS + PENALTY_SPEED_SKILL_MS * attr_norm) * power_err;
        sigma_vz = PENALTY_SIGMA_VZ_BASE + PENALTY_SIGMA_VZ_SKILL_SPAN * (1.0f - attr_norm);
        spin = Vec3{0.0f, 0.0f, side_sign * attack_dir * (3.0f + 4.0f * state.rng.next_float())};
    } else {
        const float corner_bias = FK_CORNER_BIAS_BASE_M + FK_CORNER_BIAS_SKILL_M * attr_norm;
        aim_y = (fm::math::fabs(opp_gk.position.y) < SHOT_GK_CENTER_TIE_EPS_M)
            ? ((state.rng.next_float() < 0.5f) ? -corner_bias : corner_bias)
            : ((opp_gk.position.y > 0.0f) ? -corner_bias : corner_bias);
        aim_z = 1.35f + 0.95f * state.rng.next_float();
        sigma_theta = FK_SIGMA_THETA_MIN + FK_SIGMA_THETA_SPAN * (1.0f - attr_norm);
        const float power_err = std::clamp(state.rng.next_gaussian(1.0f, 0.06f), 0.86f, 1.14f);
        shot_speed = (FK_SPEED_BASE_MS + FK_SPEED_SKILL_MS * attr_norm) * power_err;
        sigma_vz = 1.25f + 0.55f * (1.0f - attr_norm); // §5.2 guardrail: 1.2 - 3.5 m/s
        const float curl_sign = ((aim_y >= 0.0f) ? 1.0f : -1.0f) * attack_dir;
        spin = Vec3{0.0f, 0.0f, curl_sign * (FK_SPIN_BASE_RAD_S + FK_SPIN_SKILL_RAD_S * attr_norm)};
        vz_bonus = FK_WALL_CLEAR_VZ_BONUS_MS;
    }

    const Vec2 aim_2d{goal_x, aim_y};
    Vec2 ideal_dir = (aim_2d - ball_2d).normalized();
    if (ideal_dir.length_sq() < 0.01f) {
        ideal_dir = Vec2{attack_dir, 0.0f};
    }
    const float theta_err = state.rng.next_gaussian(0.0f, sigma_theta);
    const Vec2 exec_dir = rotate_vec2(ideal_dir, theta_err);

    const float dist_to_goal = std::max(fm::math::fabs(goal_x - ball_2d.x), 1.0f);
    const float vx = exec_dir.x * shot_speed;
    const float vy = exec_dir.y * shot_speed;
    const float t_est = (fm::math::fabs(vx) > 1.0f) ? (dist_to_goal / fm::math::fabs(vx)) : (dist_to_goal / shot_speed);
    const float ideal_vz = (aim_z - state.ball.position.z) / std::max(t_est, 0.1f) + 0.5f * 9.81f * t_est + vz_bonus;
    const float vz = std::clamp(ideal_vz + state.rng.next_gaussian(0.0f, sigma_vz), is_penalty ? 0.1f : 0.8f, 15.0f);

    state.ball.position.x = std::clamp(state.ball.position.x, -Pitch::HALF_LENGTH + 0.25f, Pitch::HALF_LENGTH - 0.25f);
    state.ball.position.y = std::clamp(state.ball.position.y, -Pitch::HALF_WIDTH + 0.25f, Pitch::HALF_WIDTH - 0.25f);
    state.ball.position.z = 0.0f;
    state.ball.prev_position = state.ball.position;
    state.ball.velocity = Vec3{vx, vy, vz};
    state.ball.spin_rad_s = spin;
    state.ball.owner_slot = -1;
    state.ball.last_touch_slot = static_cast<int8_t>(taker_slot);
    state.ball.last_touch_team = static_cast<int8_t>(team_id);
    state.ball.claim_lock_ticks = is_penalty ? 3 : 2;
    state.pass_target_slot = -1;
    state.open_play_pass_active = false;
    state.last_passer_slot = -1;
    state.last_pass_received_tick = 0;
    state.last_possessing_team = static_cast<int8_t>(team_id);
    state.possession_change_tick = 0;
    state.stuck_ball_ticks = 0;

    // Independent GK guess on penalty (zero peeking at kicker's aim)
    if (is_penalty) {
        const float gr = state.rng.next_float();
        state.penalty_gk_guess = (gr < 0.44f) ? int8_t{-1} : ((gr < 0.88f) ? int8_t{1} : int8_t{0});
        state.penalty_in_flight = true;
        state.penalty_taker_slot = static_cast<int8_t>(taker_slot);
    } else {
        state.penalty_in_flight = false;
        state.penalty_taker_slot = -1;
        state.penalty_gk_guess = 0;
    }

    const GoalArrivalPreview arrival = predict_goal_plane_arrival(state.ball, goal_x, attack_dir);
    const Vec3 arrival_pos = arrival.pos;
    const float arrival_dist_2d = std::max((Vec2{arrival_pos.x, arrival_pos.y} - ball_2d).length(), 1.0f);
    const float effective_flight_speed = std::clamp(arrival_dist_2d / arrival.flight_time_s, 6.0f, 38.0f);

    state.shot_active = true;
    state.shot_is_header = false;
    state.shot_shooter_slot = static_cast<int8_t>(taker_slot);
    state.shot_fired_tick = state.tick;
    state.shot_gk_start_pos = opp_gk.position;
    state.shot_origin = ball_2d;
    state.shot_target_pos = arrival_pos;
    state.shot_initial_speed = effective_flight_speed;

    // Offside remains valid for GK parry/woodwork rebounds on both FKs and penalties
    MatchRules::capture_offside_snapshot(state, team_id, static_cast<int8_t>(taker_slot));

    taker.facing_rad = fm::math::atan2(exec_dir.y, exec_dir.x);
    taker.current_action = ActionType::Shoot;
    taker.action_cooldown_ticks = SHOT_COOLDOWN_TICKS;
    taker.carry_commit_ticks = 0;

    const float xg_est = compute_shot_xg(state, taker_slot, ball_2d, false, is_penalty);

    MatchEvent shot_evt{};
    shot_evt.tick = state.tick;
    shot_evt.type = EventType::Shot;
    shot_evt.primary_slot = static_cast<int8_t>(taker_slot);
    shot_evt.location = ball_2d;
    shot_evt.xg_value = xg_est;
    events.push_back(shot_evt);

    if (fm::math::fabs(arrival_pos.y) < Pitch::HALF_GOAL_WIDTH && arrival_pos.z < Pitch::GOAL_HEIGHT) {
        MatchEvent sot_evt{};
        sot_evt.tick = state.tick;
        sot_evt.type = EventType::ShotOnTarget;
        sot_evt.primary_slot = static_cast<int8_t>(taker_slot);
        sot_evt.location = ball_2d;
        sot_evt.xg_value = xg_est;
        events.push_back(sot_evt);
    }
}

float execute_header(MatchState& state,
                     uint8_t winner_slot,
                     bool contested,
                     int8_t loser_slot,
                     std::vector<MatchEvent>& events) {
    if (winner_slot >= state.players.size()) return 0.0f;

    auto& winner = state.players[winner_slot];
    const uint8_t team_id = winner.team_id;
    const float attack_dir = Pitch::attack_direction(team_id, state.half);
    const float goal_x = Pitch::target_goal_x(team_id, state.half);
    const Vec2 ball_2d{state.ball.position.x, state.ball.position.y};
    const bool is_gk = (winner_slot == state.gk_slot(team_id));
    const int8_t opp_start = (team_id == 0) ? 11 : 0;

    float redirect_kind = 0.0f; // 0=knockdown, 1=headed shot, 2=clearance

    auto emit_duel_if_contested = [&](float kind) {
        if (contested) {
            MatchEvent duel_evt{};
            duel_evt.tick = state.tick;
            duel_evt.type = EventType::AerialDuel;
            duel_evt.primary_slot = static_cast<int8_t>(winner_slot);
            duel_evt.secondary_slot = loser_slot;
            duel_evt.location = ball_2d;
            duel_evt.xg_value = kind;
            events.push_back(duel_evt);
        }
    };

    state.penalty_in_flight = false;
    state.last_passer_slot = -1;
    state.last_pass_received_tick = 0;
    state.stuck_ball_ticks = 0;
    winner.ball_control_ticks = 0;
    winner.carry_commit_ticks = 0;
    winner.shield_hold_ticks = 0;

    // 1. Goalkeeper inside own penalty box: catch cleanly if light pressure, else punch clear
    if (is_gk && Pitch::is_in_own_penalty_area(ball_2d, team_id, state.half)) {
        int close_opps = 0;
        for (int8_t o = opp_start; o < opp_start + 11; ++o) {
            const auto& opp = state.players[static_cast<std::size_t>(o)];
            if (opp.sent_off) continue;
            if ((opp.position - ball_2d).length_sq() <= (3.5f * 3.5f)) {
                close_opps++;
            }
        }
        MatchRules::clear_offside_snapshot(state);
        state.shot_active = false;
        state.shot_is_header = false;
        state.open_play_pass_active = false;
        state.pass_target_slot = -1;
        state.ball.spin_rad_s = Vec3{0.0f, 0.0f, 0.0f};
        state.ball.last_touch_slot = static_cast<int8_t>(winner_slot);
        state.ball.last_touch_team = static_cast<int8_t>(team_id);

        if (close_opps <= 1) {
            state.ball.owner_slot = static_cast<int8_t>(winner_slot);
            state.ball.position.z = 0.0f;
            state.ball.prev_position = state.ball.position;
            state.ball.velocity = Vec3{0.0f, 0.0f, 0.0f};
            state.ball.claim_lock_ticks = 0;
            winner.action_cooldown_ticks = 4;
            winner.current_action = ActionType::Save;
            redirect_kind = 2.0f;
        } else {
            const float y_sign = (ball_2d.y >= 0.0f) ? 1.0f : -1.0f;
            state.ball.owner_slot = -1;
            state.ball.prev_position = state.ball.position;
            state.ball.velocity = Vec3{
                attack_dir * (11.0f + 4.0f * state.rng.next_float()),
                y_sign * (4.0f + 4.0f * state.rng.next_float()),
                2.8f + 1.4f * state.rng.next_float()
            };
            state.ball.claim_lock_ticks = 3;
            winner.action_cooldown_ticks = 5;
        }
        if (state.last_possessing_team != static_cast<int8_t>(team_id)) {
            state.last_possessing_team = static_cast<int8_t>(team_id);
            state.possession_change_tick = state.tick;
        }
        emit_duel_if_contested(redirect_kind);
        return redirect_kind;
    }

    const Vec2 target_goal{goal_x, 0.0f};
    const float dist_to_goal = (target_goal - ball_2d).length();
    const bool in_own_box = Pitch::is_in_own_penalty_area(ball_2d, team_id, state.half);
    const bool in_def_danger = in_own_box || ((ball_2d.x * attack_dir < -29.0f) && (fm::math::fabs(ball_2d.y) < 18.0f));
    const bool can_headed_shot = !is_gk &&
                                 dist_to_goal <= HEADER_SHOT_MAX_DIST_M &&
                                 fm::math::fabs(ball_2d.y) <= HEADER_SHOT_MAX_ABS_Y_M &&
                                 ((goal_x - ball_2d.x) * attack_dir >= 2.0f) &&
                                 (!contested || state.rng.next_float() < 0.50f);

    // 2. Defensive headed clearance inside own box / deep danger zone (lofted forward toward midfield)
    if (in_def_danger && (in_own_box || winner.role == RoleId::CenterBack || winner.role == RoleId::FullBack || contested)) {
        const float y_sign = (ball_2d.y >= 0.0f) ? 1.0f : -1.0f;
        const float vx = attack_dir * (14.5f + 5.5f * state.rng.next_float());
        const float vy = y_sign * (3.5f + 5.5f * state.rng.next_float());
        const float vz = 4.6f + 2.8f * state.rng.next_float();

        state.ball.owner_slot = -1;
        state.ball.prev_position = state.ball.position;
        state.ball.velocity = Vec3{vx, vy, vz};
        state.ball.spin_rad_s = Vec3{0.0f, 0.0f, 0.0f};
        state.ball.last_touch_slot = static_cast<int8_t>(winner_slot);
        state.ball.last_touch_team = static_cast<int8_t>(team_id);
        state.ball.claim_lock_ticks = 3;
        state.shot_active = false;
        state.shot_is_header = false;
        state.open_play_pass_active = false;
        state.pass_target_slot = -1;
        MatchRules::clear_offside_snapshot(state);
        if (state.last_possessing_team != static_cast<int8_t>(team_id)) {
            state.last_possessing_team = static_cast<int8_t>(team_id);
            state.possession_change_tick = state.tick;
        }
        winner.facing_rad = fm::math::atan2(vy, vx);
        winner.action_cooldown_ticks = 5;
        redirect_kind = 2.0f;
        emit_duel_if_contested(redirect_kind);
        return redirect_kind;
    }

    // 3. Attacking headed shot inside central penalty box (<= 12.5m; beyond that, knock down / control)
    if (can_headed_shot) {
        const uint8_t opp_gk_slot = state.gk_slot(static_cast<uint8_t>(1 - team_id));
        const auto& opp_gk = state.players[opp_gk_slot];
        const float attr_norm = winner.attrs.norm(winner.attrs.shooting);
        const float corner_bias = 1.95f + 0.75f * attr_norm;
        const float aim_y = (fm::math::fabs(opp_gk.position.y) < SHOT_GK_CENTER_TIE_EPS_M)
            ? ((state.rng.next_float() < 0.5f) ? -corner_bias : corner_bias)
            : ((opp_gk.position.y > 0.0f) ? -corner_bias : corner_bias);
        const float aim_z = 1.05f + 1.55f * state.rng.next_float();
        Vec2 ideal_dir = (Vec2{goal_x, aim_y} - ball_2d).normalized();
        if (ideal_dir.length_sq() < 0.01f) ideal_dir = Vec2{attack_dir, 0.0f};

        const float raw_sigma_theta = 0.278f * (1.0f - 0.08f * attr_norm) * (contested ? 1.05f : 0.96f);
        const float sigma_theta = std::clamp(raw_sigma_theta, HEADER_SIGMA_THETA_MIN, HEADER_SIGMA_THETA_MAX);
        const Vec2 exec_dir = rotate_vec2(ideal_dir, state.rng.next_gaussian(0.0f, sigma_theta));
        const float power_err = std::clamp(state.rng.next_gaussian(1.0f, 0.07f), 0.85f, 1.15f);
        const float shot_speed = (HEADER_SHOT_SPEED_BASE_MS + HEADER_SHOT_SPEED_SKILL_MS * attr_norm) * power_err;

        const float dist_x = std::max(fm::math::fabs(goal_x - ball_2d.x), 1.0f);
        const float vx = exec_dir.x * shot_speed;
        const float vy = exec_dir.y * shot_speed;
        const float t_est = (fm::math::fabs(vx) > 1.0f) ? (dist_x / fm::math::fabs(vx)) : (dist_x / shot_speed);
        const float ideal_vz = (aim_z - state.ball.position.z) / std::max(t_est, 0.12f) + 0.5f * 9.81f * t_est;
        const float sigma_vz = HEADER_SIGMA_VZ_BASE + (contested ? HEADER_SIGMA_VZ_CONTESTED : 0.0f);
        const float vz = std::clamp(ideal_vz + state.rng.next_gaussian(0.0f, sigma_vz), -2.5f, 9.5f);

        state.ball.owner_slot = -1;
        state.ball.prev_position = state.ball.position;
        state.ball.velocity = Vec3{vx, vy, vz};
        state.ball.spin_rad_s = Vec3{0.0f, 0.0f, 0.0f};
        state.ball.last_touch_slot = static_cast<int8_t>(winner_slot);
        state.ball.last_touch_team = static_cast<int8_t>(team_id);
        state.ball.claim_lock_ticks = 2;
        state.open_play_pass_active = false;
        state.pass_target_slot = -1;
        if (state.last_possessing_team != static_cast<int8_t>(team_id)) {
            state.last_possessing_team = static_cast<int8_t>(team_id);
            state.possession_change_tick = state.tick;
        }

        const GoalArrivalPreview arrival = predict_goal_plane_arrival(state.ball, goal_x, attack_dir);
        const float arrival_dist_2d = std::max((Vec2{arrival.pos.x, arrival.pos.y} - ball_2d).length(), 1.0f);
        const float eff_speed = std::clamp(arrival_dist_2d / arrival.flight_time_s, 6.0f, 32.0f);

        state.shot_active = true;
        state.shot_is_header = true;
        state.shot_shooter_slot = static_cast<int8_t>(winner_slot);
        state.shot_fired_tick = state.tick;
        state.shot_gk_start_pos = opp_gk.position;
        state.shot_origin = ball_2d;
        state.shot_target_pos = arrival.pos;
        state.shot_initial_speed = eff_speed;
        MatchRules::capture_offside_snapshot(state, team_id, static_cast<int8_t>(winner_slot));

        winner.facing_rad = fm::math::atan2(exec_dir.y, exec_dir.x);
        winner.action_cooldown_ticks = SHOT_COOLDOWN_TICKS;
        redirect_kind = 1.0f;
        emit_duel_if_contested(redirect_kind);

        const float xg_est = compute_shot_xg(state, winner_slot, ball_2d, true, false);
        MatchEvent shot_evt{};
        shot_evt.tick = state.tick;
        shot_evt.type = EventType::Shot;
        shot_evt.primary_slot = static_cast<int8_t>(winner_slot);
        shot_evt.secondary_slot = -2; // Explicit header marker
        shot_evt.location = ball_2d;
        shot_evt.xg_value = xg_est;
        events.push_back(shot_evt);

        if (fm::math::fabs(arrival.pos.y) < Pitch::HALF_GOAL_WIDTH && arrival.pos.z < Pitch::GOAL_HEIGHT) {
            MatchEvent sot_evt{};
            sot_evt.tick = state.tick;
            sot_evt.type = EventType::ShotOnTarget;
            sot_evt.primary_slot = static_cast<int8_t>(winner_slot);
            sot_evt.secondary_slot = -2;
            sot_evt.location = ball_2d;
            sot_evt.xg_value = xg_est;
            events.push_back(sot_evt);
        }
        return redirect_kind;
    }

    // 4. Midfield / open-play controlled knockdown pass to nearby open teammate
    const int8_t mate_start = (team_id == 0) ? 0 : 11;
    const uint8_t my_gk = state.gk_slot(team_id);
    int8_t best_mate = -1;
    float best_score = -1e9f;
    for (int8_t m = mate_start; m < mate_start + 11; ++m) {
        if (m == static_cast<int8_t>(winner_slot) || m == static_cast<int8_t>(my_gk)) continue;
        const auto& mate = state.players[static_cast<std::size_t>(m)];
        if (mate.sent_off) continue;
        const float d = (mate.position - ball_2d).length();
        if (d < 3.0f || d > 16.0f) continue;
        float score = (mate.position.x - ball_2d.x) * attack_dir * 0.35f - std::abs(d - 8.5f) * 0.25f;
        if (score > best_score) {
            best_score = score;
            best_mate = m;
        }
    }

    state.shot_active = false;
    state.shot_is_header = false;
    state.ball.owner_slot = -1;
    state.ball.prev_position = state.ball.position;
    state.ball.spin_rad_s = Vec3{0.0f, 0.0f, 0.0f};
    state.ball.last_touch_slot = static_cast<int8_t>(winner_slot);
    state.ball.last_touch_team = static_cast<int8_t>(team_id);
    state.ball.claim_lock_ticks = 3;
    if (state.last_possessing_team != static_cast<int8_t>(team_id)) {
        state.last_possessing_team = static_cast<int8_t>(team_id);
        state.possession_change_tick = state.tick;
    }

    if (best_mate >= 0) {
        const Vec2& mp = state.players[static_cast<std::size_t>(best_mate)].position;
        Vec2 dir = (mp - ball_2d).normalized();
        if (dir.length_sq() < 0.01f) dir = Vec2{attack_dir, 0.0f};
        const float d = (mp - ball_2d).length();
        const float spd = std::clamp(7.5f + d * 0.35f, 7.5f, 12.5f);
        const float vz = 0.8f + 1.2f * state.rng.next_float();
        state.ball.velocity = Vec3{dir.x * spd, dir.y * spd, vz};
        state.open_play_pass_active = true;
        state.pass_target_slot = best_mate;
        MatchRules::capture_offside_snapshot(state, team_id, static_cast<int8_t>(winner_slot));
        winner.facing_rad = fm::math::atan2(dir.y, dir.x);
        emit_duel_if_contested(0.0f);

        MatchEvent pass_evt{};
        pass_evt.tick = state.tick;
        pass_evt.type = EventType::Pass;
        pass_evt.primary_slot = static_cast<int8_t>(winner_slot);
        pass_evt.secondary_slot = best_mate;
        pass_evt.location = ball_2d;
        events.push_back(pass_evt);
    } else {
        const float vx = attack_dir * (8.0f + 3.0f * state.rng.next_float());
        const float vy = (state.rng.next_float() - 0.5f) * 6.0f;
        state.ball.velocity = Vec3{vx, vy, 1.0f + 1.0f * state.rng.next_float()};
        state.open_play_pass_active = false;
        state.pass_target_slot = -1;
        MatchRules::clear_offside_snapshot(state);
        winner.facing_rad = fm::math::atan2(vy, vx);
        emit_duel_if_contested(0.0f);
    }
    winner.action_cooldown_ticks = 5;
    return 0.0f;
}

} // namespace AI
} // namespace fm
