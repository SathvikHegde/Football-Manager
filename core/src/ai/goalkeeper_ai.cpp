#include "fm/ai/goalkeeper_ai.hpp"
#include "fm/engine/pitch.hpp"
#include "fm/math/det_math.hpp"
#include <algorithm>
#include <cmath>

namespace fm {
namespace AI {

namespace {

// Physical GK reach & dive model (SPEC_MATCH_ENGINE §5.2: arm span 0.95-1.30m, dive speed 4.5-8.5 m/s)
constexpr float GK_CHEST_HEIGHT_M = 1.25f;
constexpr float GK_REACT_TIME_BASE_S = 0.258f;
constexpr float GK_REACT_TIME_POS_SCALE_S = 0.12f;
constexpr float GK_STANDING_ARM_SPAN_BASE_M = 1.04f;
constexpr float GK_STANDING_ARM_SPAN_POS_SCALE_M = 0.13f;
constexpr float GK_DIVE_SPEED_BASE_MS = 5.20f;
constexpr float GK_DIVE_SPEED_ACCEL_SCALE_MS = 1.85f;

constexpr float GK_SWEEP_MAX_DIST_SQ = 256.0f;
constexpr float GK_SWEEP_MATE_MARGIN_SQ = 1.0f;
constexpr float GK_DEPTH_NEAR_DIST_M = 16.5f;
constexpr float GK_DEPTH_FAR_DIST_M = 52.5f;
constexpr float GK_DEPTH_MIN_M = 1.4f;
constexpr float GK_DEPTH_MAX_M = 5.8f;
constexpr float GK_LINE_MIN_OFFSET_M = 0.8f;
constexpr float GK_LINE_MAX_OFFSET_M = 9.0f;
constexpr float GK_LAT_EXTRA_M = 1.5f;
constexpr float GK_SHOT_LINE_X_OFFSET_M = 1.5f;

constexpr float GK_CATCH_MARGIN_MIN_M = 0.90f;
constexpr float GK_CATCH_MAX_Z_M = 2.15f;
constexpr float GK_PARRY_VX_BASE = 8.5f;
constexpr float GK_PARRY_VX_SPAN = 4.5f;
constexpr float GK_PARRY_VY_BASE = 9.5f;
constexpr float GK_PARRY_VY_SPAN = 5.5f;
constexpr float GK_PARRY_VZ = 2.2f;

float compute_save_margin(const MatchState& state, uint8_t gk_slot, const Vec3& shot_target, float shot_speed) {
    if (gk_slot >= state.players.size()) return -1.0f;
    if (shot_speed <= 0.1f) return -1.0f;
    if (fm::math::fabs(shot_target.y) > Pitch::HALF_GOAL_WIDTH || shot_target.z > Pitch::GOAL_HEIGHT || shot_target.z < 0.0f) {
        return -1.0f;
    }

    const auto& gk = state.players[gk_slot];
    const Vec2 arrival_pos{shot_target.x, shot_target.y};
    const Vec2 origin = (state.shot_active)
        ? state.shot_origin
        : Vec2{state.ball.position.x, state.ball.position.y};
    const Vec2 gk_start_pos = (state.shot_active)
        ? state.shot_gk_start_pos
        : gk.position;

    const float dy = arrival_pos.y - gk_start_pos.y;
    const float dz = std::max(0.0f, shot_target.z - GK_CHEST_HEIGHT_M);
    const float d_dive = std::sqrt(dy * dy + dz * dz);
    const float d_shot = std::max((arrival_pos - origin).length(), 1.0f);
    const float t_flight = d_shot / shot_speed; // Exact 1.00x t_flight
    const float standing_arm_span = GK_STANDING_ARM_SPAN_BASE_M + GK_STANDING_ARM_SPAN_POS_SCALE_M * gk.attrs.norm(gk.attrs.positioning);
    const float dive_speed = GK_DIVE_SPEED_BASE_MS + GK_DIVE_SPEED_ACCEL_SCALE_MS * gk.attrs.norm(gk.attrs.acceleration);

    // Stage 5C: Penalty dive-direction guess model
    if (state.penalty_in_flight) {
        const int8_t ball_side = (shot_target.y > 0.35f) ? int8_t{1} : ((shot_target.y < -0.35f) ? int8_t{-1} : int8_t{0});
        if (state.penalty_gk_guess == 0) {
            return (standing_arm_span + 0.08f) - d_dive; // Held center (no dive)
        }
        if (ball_side != 0 && state.penalty_gk_guess != ball_side) {
            return -1.0f; // Committed to wrong side
        }
        if (ball_side == 0) {
            return 0.85f - d_dive; // Trailing leg/body chance on central penalty
        }
        // Guessed correct side: anticipated dive off the line at exact 1.00x flight time (calibrated ~75-78% conv)
        const float pen_arm_span = 1.04f + 0.12f * gk.attrs.norm(gk.attrs.positioning);
        const float t_react_pen = 0.238f - 0.08f * gk.attrs.norm(gk.attrs.positioning);
        const float pen_dive_speed = 4.85f + 1.85f * gk.attrs.norm(gk.attrs.acceleration);
        const float pen_reach = pen_arm_span + std::max(0.0f, t_flight - t_react_pen) * pen_dive_speed;
        return pen_reach - d_dive;
    }

    const float t_react = GK_REACT_TIME_BASE_S - GK_REACT_TIME_POS_SCALE_S * gk.attrs.norm(gk.attrs.positioning);
    const float reach = standing_arm_span + std::max(0.0f, t_flight - t_react) * dive_speed;

    return reach - d_dive;
}

} // namespace

void update_goalkeeper_position(MatchState& state, uint8_t gk_slot) {
    if (gk_slot >= state.players.size()) return;
    auto& gk = state.players[gk_slot];
    const uint8_t team_id = gk.team_id;
    const float attack_dir = Pitch::attack_direction(team_id, state.half);
    const float own_goal_x = Pitch::own_goal_x(team_id, state.half);

    // If GK currently owns the ball, hold position for distribution
    if (state.ball.owner_slot == static_cast<int8_t>(gk_slot)) {
        gk.move_target = gk.position;
        return;
    }

    const Vec2 ball_2d{state.ball.position.x, state.ball.position.y};

    // Stage 5C: Penalty & Free-Kick defensive positioning
    if (state.play_state == PlayState::Penalty && state.restart_team != static_cast<int8_t>(team_id)) {
        gk.move_target = Vec2{own_goal_x + attack_dir * 0.25f, 0.0f};
        gk.facing_rad = (attack_dir > 0.0f) ? 0.0f : fm::math::PI;
        gk.current_action = ActionType::Idle;
        return;
    }
    if (state.play_state == PlayState::FreeKick && state.free_kick_direct &&
        state.restart_team != static_cast<int8_t>(team_id)) {
        const float dist_fk = (state.restart_spot - Vec2{own_goal_x, 0.0f}).length();
        if (dist_fk >= 16.5f && dist_fk <= 32.0f && fm::math::fabs(state.restart_spot.y) <= 22.0f) {
            const float wall_side = (state.restart_spot.y >= 0.0f) ? 1.0f : -1.0f;
            gk.move_target = Vec2{own_goal_x + attack_dir * 1.1f, -wall_side * 1.25f};
            gk.current_action = ActionType::Move;
            return;
        }
    }

    // Intercept intentional backpasses cleanly so they don't roll into own goal
    if (!state.shot_active && state.ball.owner_slot == -1 &&
        state.pass_target_slot == static_cast<int8_t>(gk_slot)) {
        const Vec2 ball_vel_2d{state.ball.velocity.x, state.ball.velocity.y};
        Vec2 recv_pt = ball_2d + ball_vel_2d * 0.20f;
        if (ball_vel_2d.length_sq() > 0.5f) {
            const Vec2 b_dir = ball_vel_2d.normalized();
            const float proj = std::clamp((gk.position - ball_2d).dot(b_dir), 0.0f, 30.0f);
            recv_pt = ball_2d + b_dir * proj;
        }
        recv_pt.x = std::clamp(recv_pt.x, -Pitch::HALF_LENGTH + 0.6f, Pitch::HALF_LENGTH - 0.6f);
        recv_pt.y = std::clamp(recv_pt.y, -Pitch::HALF_WIDTH + 1.0f, Pitch::HALF_WIDTH - 1.0f);
        gk.move_target = recv_pt;
        gk.current_action = ActionType::Intercept;
        return;
    }

    // React to an incoming shot headed toward own goal after reaction delay (or immediate dive guess on penalty)
    if (state.shot_active && state.shot_shooter_slot >= 0) {
        const uint8_t shooter_team = state.players[static_cast<std::size_t>(state.shot_shooter_slot)].team_id;
        if (shooter_team != team_id) {
            const float toward_goal_vel = state.ball.velocity.x * (-attack_dir);
            if (toward_goal_vel > 2.0f) {
                if (state.penalty_in_flight) {
                    const float target_y = static_cast<float>(state.penalty_gk_guess) * 2.5f;
                    gk.move_target = Vec2{own_goal_x + attack_dir * 0.55f, target_y};
                    gk.current_action = (state.penalty_gk_guess == 0) ? ActionType::Idle : ActionType::Save;
                    return;
                }
                const float elapsed_s = (state.tick >= state.shot_fired_tick)
                    ? static_cast<float>(state.tick - state.shot_fired_tick) * Pitch::DT
                    : 0.0f;
                const float t_react = GK_REACT_TIME_BASE_S - GK_REACT_TIME_POS_SCALE_S * gk.attrs.norm(gk.attrs.positioning);
                if (elapsed_s < t_react) {
                    gk.move_target = gk.position;
                    gk.current_action = ActionType::Idle;
                    return;
                }
                const float target_y = std::clamp(state.shot_target_pos.y, -Pitch::HALF_GOAL_WIDTH, Pitch::HALF_GOAL_WIDTH);
                gk.move_target = Vec2{own_goal_x + attack_dir * GK_SHOT_LINE_X_OFFSET_M, target_y};
                gk.current_action = ActionType::Save;
                return;
            }
        }
    }

    // Loose or high cross ball inside own penalty box: GK sweeps/claims if closest teammate or high cross
    if (state.ball.owner_slot == -1 && !state.shot_active &&
        Pitch::is_in_own_penalty_area(ball_2d, team_id, state.half)) {
        const float gk_dist_sq = (ball_2d - gk.position).length_sq();
        const bool is_high_cross = (state.ball.position.z >= 1.50f && state.ball.position.z <= 2.65f);
        if (is_high_cross && gk_dist_sq <= (10.5f * 10.5f)) {
            const Vec2 ball_vel_2d{state.ball.velocity.x, state.ball.velocity.y};
            gk.move_target = ball_2d + ball_vel_2d * 0.15f;
            gk.current_action = ActionType::Intercept;
            return;
        }
        bool teammate_closer = false;
        const int8_t start = (team_id == 0) ? 0 : 11;
        for (int8_t i = start; i < start + 11; ++i) {
            if (i == static_cast<int8_t>(gk_slot)) continue;
            const auto& mate = state.players[static_cast<std::size_t>(i)];
            if (mate.sent_off) continue;
            const float d2 = (ball_2d - mate.position).length_sq();
            if (d2 + GK_SWEEP_MATE_MARGIN_SQ < gk_dist_sq) {
                teammate_closer = true;
                break;
            }
        }
        if (!teammate_closer && gk_dist_sq < GK_SWEEP_MAX_DIST_SQ) {
            gk.move_target = ball_2d;
            gk.current_action = ActionType::Intercept;
            return;
        }
    }

    // Angle bisector positioning between ball and two goalposts
    const Vec2 post1{own_goal_x, -Pitch::HALF_GOAL_WIDTH};
    const Vec2 post2{own_goal_x, Pitch::HALF_GOAL_WIDTH};
    const float d1 = (ball_2d - post1).length();
    const float d2 = (ball_2d - post2).length();
    const float y_bisect = (-Pitch::HALF_GOAL_WIDTH * d2 + Pitch::HALF_GOAL_WIDTH * d1) / std::max(d1 + d2, 0.01f);
    const Vec2 bisect_origin{own_goal_x, y_bisect};

    Vec2 dir_to_ball = (ball_2d - bisect_origin).normalized();
    if (dir_to_ball.length_sq() < 0.01f) {
        dir_to_ball = Vec2{attack_dir, 0.0f};
    }

    const float dist_ball_to_goal = (ball_2d - Vec2{own_goal_x, 0.0f}).length();
    const float t = std::clamp((dist_ball_to_goal - GK_DEPTH_NEAR_DIST_M) / (GK_DEPTH_FAR_DIST_M - GK_DEPTH_NEAR_DIST_M), 0.0f, 1.0f);
    const float depth = GK_DEPTH_MIN_M + t * (GK_DEPTH_MAX_M - GK_DEPTH_MIN_M);

    Vec2 target = bisect_origin + dir_to_ball * depth;
    target.x = (own_goal_x < 0.0f)
        ? std::clamp(target.x, own_goal_x + GK_LINE_MIN_OFFSET_M, own_goal_x + GK_LINE_MAX_OFFSET_M)
        : std::clamp(target.x, own_goal_x - GK_LINE_MAX_OFFSET_M, own_goal_x - GK_LINE_MIN_OFFSET_M);
    target.y = std::clamp(target.y, -Pitch::HALF_GOAL_WIDTH - GK_LAT_EXTRA_M, Pitch::HALF_GOAL_WIDTH + GK_LAT_EXTRA_M);

    gk.move_target = target;
    gk.current_action = ActionType::Move;
}

bool evaluate_shot_save(const MatchState& state, uint8_t gk_slot, const Vec3& shot_target, float shot_speed) {
    return compute_save_margin(state, gk_slot, shot_target, shot_speed) >= 0.0f;
}

bool resolve_shot_intercept(MatchState& state, uint8_t gk_slot, std::vector<MatchEvent>& events) {
    if (!state.shot_active || state.ball.owner_slot >= 0) {
        return false;
    }
    if (gk_slot >= state.players.size()) return false;

    auto& gk = state.players[gk_slot];
    if (gk.action_cooldown_ticks > 0) return false;

    if (state.shot_shooter_slot >= 0 &&
        state.players[static_cast<std::size_t>(state.shot_shooter_slot)].team_id == gk.team_id) {
        return false;
    }

    const float attack_dir = Pitch::attack_direction(gk.team_id, state.half);
    const float own_goal_x = Pitch::own_goal_x(gk.team_id, state.half);

    // Ball must be moving toward own goal and near or just crossing the goal-mouth intercept zone
    const float dist_from_goal_line = (state.ball.position.x - own_goal_x) * attack_dir;
    const float speed_toward_goal = state.ball.velocity.x * (-attack_dir);

    if (dist_from_goal_line < -0.15f || dist_from_goal_line > 4.2f || speed_toward_goal <= 1.0f) {
        return false;
    }

    if (state.ball.position.z > Pitch::GOAL_HEIGHT + 0.25f ||
        fm::math::fabs(state.ball.position.y) > Pitch::HALF_GOAL_WIDTH + 0.4f) {
        return false;
    }

    const float margin = compute_save_margin(state, gk_slot, state.shot_target_pos, state.shot_initial_speed);
    if (margin < 0.0f) {
        return false;
    }

    MatchEvent save_evt{};
    save_evt.tick = state.tick;
    save_evt.type = EventType::Save;
    save_evt.primary_slot = static_cast<int8_t>(gk_slot);
    save_evt.secondary_slot = state.shot_shooter_slot;
    save_evt.location = gk.position;
    events.push_back(save_evt);

    state.shot_active = false;
    state.shot_is_header = false;
    state.penalty_in_flight = false;
    state.open_play_pass_active = false;
    state.ball.spin_rad_s = Vec3{0.0f, 0.0f, 0.0f};
    gk.current_action = ActionType::Save;

    if (margin > GK_CATCH_MARGIN_MIN_M && state.ball.position.z < GK_CATCH_MAX_Z_M) {
        // Comfortable catch (deliberate possession resets pending offside)
        state.offside_snapshot = OffsideSnapshot{};
        state.ball.owner_slot = static_cast<int8_t>(gk_slot);
        state.ball.last_touch_slot = static_cast<int8_t>(gk_slot);
        state.ball.last_touch_team = static_cast<int8_t>(gk.team_id);
        state.ball.velocity = Vec3{0.0f, 0.0f, 0.0f};
        state.ball.position.x = std::clamp(gk.position.x + attack_dir * 0.5f,
                                           -Pitch::HALF_LENGTH + 0.6f, Pitch::HALF_LENGTH - 0.6f);
        state.ball.position.y = gk.position.y;
        state.ball.position.z = 0.0f;
        state.ball.prev_position = state.ball.position;
        gk.action_cooldown_ticks = 4;
        if (state.last_possessing_team != static_cast<int8_t>(gk.team_id)) {
            state.last_possessing_team = static_cast<int8_t>(gk.team_id);
            state.possession_change_tick = state.tick;
        }
    } else {
        // Parried deflection: ~96% tipped strictly past the post / over crossbar (real corner, never own goal)
        const float parry_sign_y = (state.shot_target_pos.y >= gk.position.y) ? 1.0f : -1.0f;
        const bool tip_behind = (state.rng.next_float() < 0.96f);
        float vx = attack_dir * (GK_PARRY_VX_BASE + GK_PARRY_VX_SPAN * state.rng.next_float());
        float vy = parry_sign_y * (GK_PARRY_VY_BASE + GK_PARRY_VY_SPAN * state.rng.next_float());
        float vz = GK_PARRY_VZ;
        const float px = std::clamp(state.ball.position.x, -Pitch::HALF_LENGTH + 0.4f, Pitch::HALF_LENGTH - 0.4f);
        const float py = state.ball.position.y;
        const float dist_to_line = std::max(0.3f, fm::math::fabs(own_goal_x - px));
        if (tip_behind) {
            if (dist_to_line < 2.2f && fm::math::fabs(py) < Pitch::HALF_GOAL_WIDTH + 0.6f) {
                // Close to goal mouth: fingertip tip strictly UP and over the crossbar (real corner, never own goal)
                const float back_speed = 4.5f + 2.5f * state.rng.next_float();
                const float t_exact = std::max(0.06f, dist_to_line / back_speed);
                vx = -attack_dir * back_speed;
                vy = parry_sign_y * (4.0f + 4.0f * state.rng.next_float());
                vz = std::clamp((Pitch::GOAL_HEIGHT + 1.8f - state.ball.position.z) / t_exact + 0.5f * 9.81f * t_exact, 12.0f, 22.0f);
            } else {
                const float back_speed = 6.5f + 4.0f * state.rng.next_float();
                const float t_exact = std::max(0.08f, dist_to_line / back_speed);
                const float safe_y = parry_sign_y * (Pitch::HALF_GOAL_WIDTH + 2.2f + 2.8f * state.rng.next_float());
                vx = -attack_dir * back_speed;
                vy = std::clamp((safe_y - py) / t_exact, -22.0f, 22.0f);
                vz = 2.4f;
            }
            state.ball.position.x = px;
        } else {
            state.ball.position.x = std::clamp(state.ball.position.x,
                                               -Pitch::HALF_LENGTH + 0.8f, Pitch::HALF_LENGTH - 0.8f);
        }
        state.ball.prev_position = state.ball.position;
        state.ball.velocity = Vec3{vx, vy, vz};
        state.ball.owner_slot = -1;
        state.ball.last_touch_slot = static_cast<int8_t>(gk_slot);
        state.ball.last_touch_team = static_cast<int8_t>(gk.team_id);
        state.ball.claim_lock_ticks = tip_behind ? 8 : 4;
        gk.action_cooldown_ticks = 2;
        state.possession_change_tick = state.tick;
    }

    return true;
}

} // namespace AI
} // namespace fm
