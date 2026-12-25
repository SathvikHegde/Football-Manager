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
constexpr float XG_INTERCEPT = -3.32f;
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
constexpr float PASS_LONG_LOFT_BASE_MS = 2.15f;
constexpr float PASS_LONG_LOFT_SLOPE = 0.22f;
constexpr float PASS_LONG_LOFT_MAX_MS = 6.00f;
constexpr float PASS_DIRECT_SHORT_LOFT_DIST_M = 9.0f;
constexpr float PASS_LOFT_CLAMP_MIN_MS = 0.40f;
constexpr float PASS_LOFT_CLAMP_MAX_MS = 6.50f;
constexpr float PASS_SIGMA_THETA_BASE = 0.048f;
constexpr float PASS_POWER_SIGMA_BASE = 0.022f;
constexpr uint16_t PASS_COOLDOWN_TICKS = 10;

constexpr float SHOT_CORNER_BIAS_BASE_M = 0.65f;
constexpr float SHOT_CORNER_BIAS_SKILL_M = 0.78f;
constexpr float SHOT_GK_CENTER_TIE_EPS_M = 0.02f;
constexpr float SHOT_SIGMA_THETA_BASE = 0.248f;   // §5.2 guardrail: 0.14 - 0.28 rad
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
    float min_opp_dist = 1e9f;
    for (int8_t o = opp_start; o < opp_start + 11; ++o) {
        if (o == static_cast<int8_t>(opp_gk_slot)) continue;
        const auto& opp = state.players[static_cast<std::size_t>(o)];
        if (opp.sent_off) continue;
        const Vec2& opp_pos = opp.position;
        const Vec2 rel = opp_pos - shot_origin;
        const float d = rel.length();
        if (d < min_opp_dist) min_opp_dist = d;

        const float along = rel.dot(shot_vec) / shot_len_sq;
        if (along <= 0.02f || along >= 0.99f) continue;

        const float perp = fm::math::fabs(rel.x * shot_dir.y - rel.y * shot_dir.x);
        const float cone_half_w = Pitch::HALF_GOAL_WIDTH * along + 0.35f;
        if (perp <= cone_half_w) {
            blockers_in_cone++;
        }
    }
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
        float est_speed = ((raw_dist <= PASS_SHORT_DIST_THRESHOLD_M)
            ? std::clamp(raw_dist * 0.72f + 8.5f, 11.0f, 17.2f)
            : std::clamp(raw_dist * 0.48f + 11.2f, 16.8f, 22.8f)) * (0.84f + 0.30f * attr_norm);
        if (to_gk) {
            est_speed = std::min(est_speed, PASS_GK_MAX_SPEED_MS);
        }
        const float est_time = raw_dist / std::max(est_speed * 0.84f, 1.0f);

        const float lead_frac = 0.16f + 0.14f * directness;
        const float lead_cap_s = 0.22f + 0.14f * directness;
        Vec2 lead_target = to_gk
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
        }

        Vec2 ideal_dir = (lead_target - ball_2d).normalized();
        if (ideal_dir.length_sq() < 0.01f) {
            ideal_dir = Vec2{attack_dir, 0.0f};
        }

        const float sigma_theta = (to_gk ? 0.5f : 1.0f) * PASS_SIGMA_THETA_BASE * (1.0f - 0.97f * attr_norm) * (1.0f + 1.65f * pressure) * (1.40f - 0.40f * player.stamina_pct) * tempo_disp_mult;
        const float theta_err = state.rng.next_gaussian(0.0f, sigma_theta);
        const float power_err = std::clamp(state.rng.next_gaussian(1.0f, PASS_POWER_SIGMA_BASE * (1.0f - 0.5f * attr_norm)), 0.91f, 1.09f);

        const Vec2 exec_dir = rotate_vec2(ideal_dir, theta_err);
        const float pass_speed = est_speed * power_err * tempo_speed_mult;
        // Stage 5B: passing_directness governs turf-pass vs lofted switch / clipped ball over midfield traffic
        float vz = PASS_GK_LOFT_MS;
        if (!to_gk) {
            const float base_vz = (raw_dist <= PASS_LOFT_KNEE_DIST_M)
                ? std::clamp(PASS_SHORT_LOFT_BASE_MS + raw_dist * PASS_SHORT_LOFT_SLOPE, PASS_SHORT_LOFT_BASE_MS, PASS_SHORT_LOFT_MAX_MS)
                : std::clamp(PASS_LONG_LOFT_BASE_MS + (raw_dist - PASS_LOFT_KNEE_DIST_M) * PASS_LONG_LOFT_SLOPE, PASS_LONG_LOFT_BASE_MS, PASS_LONG_LOFT_MAX_MS);
            const float direct_loft_mult = (raw_dist <= PASS_DIRECT_SHORT_LOFT_DIST_M)
                ? (0.80f + 0.25f * directness)
                : (0.62f + 0.82f * directness);
            vz = std::clamp(base_vz * direct_loft_mult, PASS_LOFT_CLAMP_MIN_MS, PASS_LOFT_CLAMP_MAX_MS);
        }

        state.ball.velocity = Vec3{exec_dir.x * pass_speed, exec_dir.y * pass_speed, vz};
        state.ball.spin_rad_s = Vec3{0.0f, 0.0f, 0.0f};
        state.ball.owner_slot = -1;
        state.ball.last_touch_slot = static_cast<int8_t>(player_index);
        state.ball.last_touch_team = static_cast<int8_t>(player.team_id);
        state.ball.claim_lock_ticks = 2;
        state.shot_active = false;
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

} // namespace AI
} // namespace fm
