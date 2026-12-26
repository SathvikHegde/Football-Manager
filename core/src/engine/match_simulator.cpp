#include "fm/engine/match_simulator.hpp"
#include "fm/engine/ball_physics.hpp"
#include "fm/engine/player_kinematics.hpp"
#include "fm/engine/rules.hpp"
#include "fm/engine/pitch.hpp"
#include "fm/model/tactics.hpp"
#include "fm/model/team.hpp"
#include "fm/ai/team_phase.hpp"
#include "fm/ai/tactical_anchors.hpp"
#include "fm/ai/utility_ai.hpp"
#include "fm/ai/goalkeeper_ai.hpp"
#include "fm/ai/execution.hpp"
#include "fm/math/det_math.hpp"
#include <array>
#include <algorithm>

namespace fm {

namespace {

// Stage 5B: Documented pacing, trap-control & tackle cooldown constants
constexpr float CONTROL_HIGH_SPEED_THRESHOLD_MS = 15.0f;
constexpr float CONTROL_MID_SPEED_THRESHOLD_MS = 6.0f;
constexpr float CONTROL_HIGH_SPEED_SPAN_MS = 10.0f;
constexpr uint16_t CONTROL_MIN_HIGH_SPEED_TICKS = 5u;   // 0.25-0.55s trap dwell on driven >15 m/s passes
constexpr uint16_t CONTROL_MAX_HIGH_SPEED_TICKS = 11u;
constexpr uint16_t CONTROL_MIN_MID_SPEED_TICKS = 7u;    // 0.35-0.55s cushioning/scan dwell on normal passes
constexpr uint16_t CONTROL_MAX_MID_SPEED_TICKS = 11u;
constexpr float CARRY_INTERRUPT_OPP_DIST_SQ = 3.0f * 3.0f; // Release before defender closes into high-pressure error band
constexpr float CARRY_INTERRUPT_GOAL_DIST_SQ = 19.5f * 19.5f;
constexpr float CARRY_INTERRUPT_TARGET_DIST_SQ = 2.0f * 2.0f;
constexpr float CARRY_INTERRUPT_BOUND_MARGIN_M = 3.0f;
constexpr uint16_t TACKLE_WIN_COOLDOWN_TICKS = 52u;   // 2.6s per-defender cooldown after winning tackle
constexpr uint16_t TACKLE_MISS_COOLDOWN_TICKS = 76u;  // 3.8s per-defender cooldown after missing tackle
constexpr uint16_t TACKLE_MISS_RECOVERY_TICKS = 4u;   // 0.20s unbalanced lunge recovery (brief damp, not long freeze)

// Stage 5C: Free-kick wall & penalty exclusion constants
constexpr float FK_WALL_MIN_DIST_M = 16.5f;
constexpr float FK_WALL_MAX_DIST_M = 32.0f;
constexpr float FK_WALL_MAX_ABS_Y_M = 22.0f;
constexpr float FK_WALL_OFFSET_M = 9.55f;             // Strictly >= 9.15m Law 13 distance
constexpr float FK_WALL_SPACING_M = 0.78f;

Vec2 enforce_penalty_exclusion(const Vec2& target, const Vec2& penalty_spot, uint8_t def_team, uint8_t half) {
    const float own_goal_x = Pitch::own_goal_x(def_team, half);
    const float away_dir = Pitch::attack_direction(def_team, half);
    Vec2 out = target;
    const float dist_line = (out.x - own_goal_x) * away_dir;
    if (dist_line < Pitch::PENALTY_AREA_LENGTH + 0.70f &&
        fm::math::fabs(out.y) <= Pitch::HALF_PENALTY_AREA_WIDTH + 0.70f) {
        out.x = own_goal_x + away_dir * (Pitch::PENALTY_AREA_LENGTH + 0.85f);
    }
    constexpr float ARC_MIN_R = Pitch::CENTER_CIRCLE_RADIUS + 0.70f;
    const Vec2 rel = out - penalty_spot;
    if (rel.length_sq() < ARC_MIN_R * ARC_MIN_R) {
        const float dy_c = std::clamp(rel.y, -ARC_MIN_R, ARC_MIN_R);
        const float dx_min = std::sqrt(std::max(0.0f, ARC_MIN_R * ARC_MIN_R - dy_c * dy_c));
        out.x = penalty_spot.x + away_dir * std::max(dx_min + 0.20f, (Pitch::PENALTY_AREA_LENGTH - Pitch::PENALTY_SPOT_DIST) + 0.85f);
    }
    out.x = std::clamp(out.x, -Pitch::HALF_LENGTH + 1.5f, Pitch::HALF_LENGTH - 1.5f);
    out.y = std::clamp(out.y, -Pitch::HALF_WIDTH + 1.5f, Pitch::HALF_WIDTH - 1.5f);
    return out;
}

void ensure_players_initialized(MatchState& state) {
    // Check if MatchState was default-constructed without initialize_match()
    if (state.players[11].team_id == 1 && state.players[11].slot_index == 11) {
        return;
    }

    if (state.home_tactics.base_anchors_norm[0].x == 0.0f && state.home_tactics.base_anchors_norm[0].y == 0.0f) {
        state.home_tactics = get_default_tactics(state.home_tactics.formation);
    }
    if (state.away_tactics.base_anchors_norm[0].x == 0.0f && state.away_tactics.base_anchors_norm[0].y == 0.0f) {
        state.away_tactics = get_default_tactics(state.away_tactics.formation);
    }

    for (std::size_t i = 0; i < 22; ++i) {
        auto& p = state.players[i];
        p.slot_index = static_cast<uint8_t>(i);
        p.player_id = static_cast<uint32_t>(100 + i);
        p.team_id = (i < 11) ? 0 : 1;
        const auto& tactics = (p.team_id == 0) ? state.home_tactics : state.away_tactics;
        p.role = get_formation_role(tactics.formation, static_cast<uint8_t>(i % 11));
        p.stamina_pct = 1.0f;
    }
}

Vec2 enforce_exclusion_zone(const Vec2& target, const Vec2& spot, float min_radius) {
    Vec2 delta = target - spot;
    float d = delta.length();
    if (d < min_radius) {
        Vec2 push_dir = (d > 0.01f) ? delta.normalized() : Vec2{0.0f, 1.0f};
        if (spot.x > Pitch::HALF_LENGTH - 5.0f && push_dir.x > 0.0f) push_dir.x = -push_dir.x;
        if (spot.x < -Pitch::HALF_LENGTH + 5.0f && push_dir.x < 0.0f) push_dir.x = -push_dir.x;
        if (spot.y > Pitch::HALF_WIDTH - 5.0f && push_dir.y > 0.0f) push_dir.y = -push_dir.y;
        if (spot.y < -Pitch::HALF_WIDTH + 5.0f && push_dir.y < 0.0f) push_dir.y = -push_dir.y;
        push_dir = push_dir.normalized();
        Vec2 adjusted = spot + push_dir * min_radius;
        adjusted.x = std::clamp(adjusted.x, -Pitch::HALF_LENGTH + 1.5f, Pitch::HALF_LENGTH - 1.5f);
        adjusted.y = std::clamp(adjusted.y, -Pitch::HALF_WIDTH + 1.5f, Pitch::HALF_WIDTH - 1.5f);
        return adjusted;
    }
    return target;
}

void step_player_with_bounds(PlayerAgent& player, const Vec2& target_pos, float dt, bool is_ball_carrier) {
    PlayerKinematics::step(player, target_pos, dt);

    // Dribbling speed modulation for ball carrier
    if (is_ball_carrier) {
        const float carry_factor = 0.68f + 0.18f * player.attrs.norm(player.attrs.dribbling);
        const float max_carry_speed = PlayerKinematics::calculate_max_speed(player.attrs, player.stamina_pct) * carry_factor;
        const float speed = player.velocity.length();
        if (speed > max_carry_speed && speed > 0.01f) {
            player.velocity = player.velocity.normalized() * max_carry_speed;
        }
    }

    // Keep all agents safely within pitch apron bounds
    player.position.x = std::clamp(player.position.x, -Pitch::HALF_LENGTH - 1.5f, Pitch::HALF_LENGTH + 1.5f);
    player.position.y = std::clamp(player.position.y, -Pitch::HALF_WIDTH - 1.5f, Pitch::HALF_WIDTH + 1.5f);
}

void update_stamina(PlayerAgent& player, float dt, float tempo) {
    const float speed_ratio = std::clamp(player.velocity.length() / 9.2f, 0.0f, 1.0f);
    const float stamina_resilience = 1.25f - 0.55f * player.attrs.norm(player.attrs.stamina);
    const float tempo_mult = 0.88f + 0.24f * std::clamp(tempo, 0.0f, 1.0f);
    const float drain_rate = (0.000030f + 0.000060f * speed_ratio) * stamina_resilience * tempo_mult;
    player.stamina_pct = std::clamp(player.stamina_pct - drain_rate * dt, 0.15f, 1.0f);
}

void sync_ball_to_carrier(MatchState& state) {
    if (state.ball.owner_slot < 0 || state.ball.owner_slot >= 22) return;
    const auto& carrier = state.players[static_cast<std::size_t>(state.ball.owner_slot)];
    const Vec2 dir{fm::math::cos(carrier.facing_rad), fm::math::sin(carrier.facing_rad)};
    state.ball.position = Vec3{carrier.position.x + dir.x * 0.55f, carrier.position.y + dir.y * 0.55f, 0.0f};
    state.ball.velocity = Vec3{carrier.velocity.x, carrier.velocity.y, 0.0f};
}

struct SegmentClosestResult {
    float dist_sq{0.0f};
    float t{1.0f};
    float z_at_closest{0.0f};
    Vec2 closest_pt{0.0f, 0.0f};
};

SegmentClosestResult closest_point_on_ball_segment(const BallState& ball, const Vec2& p) {
    const Vec2 a{ball.prev_position.x, ball.prev_position.y};
    const Vec2 b{ball.position.x, ball.position.y};
    const Vec2 ab = b - a;
    const float len_sq = ab.length_sq();
    float t = 1.0f;
    Vec2 closest = b;
    if (len_sq > 1e-6f) {
        t = std::clamp((p - a).dot(ab) / len_sq, 0.0f, 1.0f);
        closest = a + ab * t;
    }
    const float z_closest = ball.prev_position.z + t * (ball.position.z - ball.prev_position.z);
    return SegmentClosestResult{(p - closest).length_sq(), t, z_closest, closest};
}

void resolve_woodwork_collision(MatchState& state, std::vector<MatchEvent>& events) {
    if (state.play_state != PlayState::OpenPlay || state.ball.owner_slot >= 0) {
        return;
    }
    const Vec3& prev = state.ball.prev_position;
    const Vec3& curr = state.ball.position;
    if (fm::math::fabs(curr.x) < Pitch::HALF_LENGTH) {
        return;
    }

    const float goal_x = (curr.x > 0.0f) ? Pitch::HALF_LENGTH : -Pitch::HALF_LENGTH;
    const float sign_x = (goal_x > 0.0f) ? 1.0f : -1.0f;
    if (prev.x * sign_x >= Pitch::HALF_LENGTH) {
        return;
    }

    const float dx = curr.x - prev.x;
    if (fm::math::fabs(dx) <= 1e-5f) {
        return;
    }

    const float t = std::clamp((goal_x - prev.x) / dx, 0.0f, 1.0f);
    const float y_cross = prev.y + t * (curr.y - prev.y);
    const float z_cross = prev.z + t * (curr.z - prev.z);

    constexpr float R_WOOD = 0.06f + 0.11f;
    const bool hit_post = (fm::math::fabs(fm::math::fabs(y_cross) - Pitch::HALF_GOAL_WIDTH) <= R_WOOD) &&
                          (z_cross >= 0.0f && z_cross <= Pitch::GOAL_HEIGHT + R_WOOD);
    const bool hit_crossbar = (fm::math::fabs(z_cross - Pitch::GOAL_HEIGHT) <= R_WOOD) &&
                              (fm::math::fabs(y_cross) <= Pitch::HALF_GOAL_WIDTH + R_WOOD);

    if (!hit_post && !hit_crossbar) {
        return;
    }

    state.ball.position.x = goal_x - sign_x * 0.20f;
    state.ball.position.y = y_cross;
    state.ball.position.z = std::max(0.0f, z_cross);
    state.ball.prev_position = Vec3{goal_x, y_cross, state.ball.position.z};
    state.ball.velocity.x = -state.ball.velocity.x * 0.62f;
    if (state.ball.velocity.x * (-sign_x) < 2.0f) {
        state.ball.velocity.x = -sign_x * 2.0f;
    }
    if (hit_post) {
        const float post_y = (y_cross >= 0.0f) ? Pitch::HALF_GOAL_WIDTH : -Pitch::HALF_GOAL_WIDTH;
        const float dy_off = y_cross - post_y;
        state.ball.velocity.y = state.ball.velocity.y * 0.62f + dy_off * 14.0f + (state.rng.next_float() - 0.5f) * 2.5f;
        state.ball.velocity.z *= 0.70f;
    } else {
        const float dz_off = z_cross - Pitch::GOAL_HEIGHT;
        state.ball.velocity.z = state.ball.velocity.z * 0.55f + dz_off * 10.0f + (state.rng.next_float() - 0.5f) * 1.5f;
        state.ball.velocity.y *= 0.80f;
    }
    state.ball.spin_rad_s = state.ball.spin_rad_s * 0.40f;

    MatchEvent wood_evt{};
    wood_evt.tick = state.tick;
    wood_evt.type = EventType::WoodworkHit;
    wood_evt.primary_slot = (state.shot_active && state.shot_shooter_slot >= 0)
        ? state.shot_shooter_slot
        : state.ball.last_touch_slot;
    wood_evt.location = Vec2{goal_x, y_cross};
    events.push_back(wood_evt);

    state.shot_active = false;
    state.shot_is_header = false;
    state.penalty_in_flight = false;
    state.open_play_pass_active = false;
}

MatchEvent make_tactical_event(const MatchState& state, uint8_t team_id, const TacticalConfig& tactics) {
    MatchEvent evt{};
    evt.tick = state.tick;
    evt.type = EventType::TacticalChange;
    evt.primary_slot = (team_id == 0) ? 0 : 11;
    evt.secondary_slot = static_cast<int8_t>(tactics.formation);
    evt.location = Vec2{tactics.defensive_line, tactics.pressing_intensity};
    evt.xg_value = tactics.tempo;
    return evt;
}

void apply_recorded_tactics_at_tick(MatchState& state,
                                    const CheckpointManager& checkpoints,
                                    uint32_t tick,
                                    std::vector<MatchEvent>* out_events) {
    for (const auto& entry : checkpoints.tactical_history()) {
        if (entry.tick == tick) {
            if (apply_tactical_change(state, entry.team_id, entry.tactics) && out_events) {
                out_events->push_back(make_tactical_event(state, entry.team_id, entry.tactics));
            }
        }
    }
}

} // namespace

MatchSimulator::MatchSimulator() {
    recent_events_.reserve(32);
}

void MatchSimulator::reset(uint64_t /*seed*/) {
    recent_events_.clear();
    tick_diag_ = TickDiagnostics{};
}

void MatchSimulator::initialize_match(MatchState& state,
                                      uint64_t seed,
                                      FormationId home_formation,
                                      FormationId away_formation) {
    initialize_match(state, seed, home_formation, away_formation, 12, 12);
}

void MatchSimulator::initialize_match(MatchState& state,
                                      uint64_t seed,
                                      FormationId home_formation,
                                      FormationId away_formation,
                                      uint8_t home_rating,
                                      uint8_t away_rating) {
    recent_events_.clear();
    state = MatchState{};
    state.rng = RngState(seed);
    state.half = 1;
    state.tick = 0;
    state.home_tactics = get_default_tactics(home_formation);
    state.away_tactics = get_default_tactics(away_formation);

    const uint8_t clamped_home = std::clamp<uint8_t>(home_rating, 1, 20);
    const uint8_t clamped_away = std::clamp<uint8_t>(away_rating, 1, 20);

    for (std::size_t i = 0; i < 22; ++i) {
        auto& p = state.players[i];
        p.slot_index = static_cast<uint8_t>(i);
        p.player_id = static_cast<uint32_t>(100 + i);
        p.team_id = (i < 11) ? 0 : 1;
        const auto& tactics = (p.team_id == 0) ? state.home_tactics : state.away_tactics;
        const uint8_t team_rating = (p.team_id == 0) ? clamped_home : clamped_away;
        p.role = get_formation_role(tactics.formation, static_cast<uint8_t>(i % 11));
        p.stamina_pct = 1.0f;
        p.attrs = make_role_attributes(p.role, team_rating);
    }

    // Stage 5D: Deterministic 7-player bench per team matching club rating
    static constexpr std::array<RoleId, 7> BENCH_ROLES = {
        RoleId::Goalkeeper, RoleId::CenterBack, RoleId::FullBack,
        RoleId::Midfielder, RoleId::Midfielder, RoleId::Winger, RoleId::Forward
    };
    for (uint8_t t = 0; t < 2; ++t) {
        const uint8_t team_rating = (t == 0) ? clamped_home : clamped_away;
        state.subs[t] = TeamSubState{};
        for (std::size_t b = 0; b < 7; ++b) {
            auto& bp = state.subs[t].bench[b];
            bp.player_id = static_cast<uint32_t>(200 + t * 7 + b);
            bp.role = BENCH_ROLES[b];
            bp.attrs = make_role_attributes(bp.role, team_rating);
            bp.used = false;
        }
    }
    state.half1_end_tick = Pitch::TICKS_PER_HALF;
    state.half2_end_tick = Pitch::TICKS_FULL_TIME;
    state.stoppage_accum_half1 = 400u; // 20s baseline natural time-wasting/stops in 1H
    state.stoppage_accum_half2 = 900u; // 45s baseline natural time-wasting/stops in 2H
    state.half1_stoppage_locked = false;
    state.half2_stoppage_locked = false;
    state.ht_subs_done = false;
    state.stoppage_added_min_half1 = 0u;
    state.stoppage_added_min_half2 = 0u;

    MatchRules::setup_kickoff(state, 0);
}

void MatchSimulator::step_tick(MatchState& state) {
    recent_events_.clear();
    tick_diag_ = TickDiagnostics{};

    if (state.play_state == PlayState::FullTime) {
        return;
    }

    ensure_players_initialized(state);

    // =========================================================================
    // LAYER 1: MATCH FLOW, CLOCK & RULES
    // =========================================================================
    state.tick++;
    MatchRules::evaluate(state, recent_events_);

    if (state.play_state == PlayState::FullTime) {
        return;
    }

    // Waiting states: GoalScored / HalfTime
    if (state.play_state == PlayState::GoalScored || state.play_state == PlayState::HalfTime) {
        BallPhysics::step(state.ball, Pitch::DT);
        if (state.play_state == PlayState::GoalScored) {
            // Goal net containment (net extends ~2.2m behind goal line)
            constexpr float NET_MAX_X = Pitch::HALF_LENGTH + 2.2f;
            constexpr float NET_MAX_Y = Pitch::HALF_GOAL_WIDTH - 0.15f;
            if (fm::math::fabs(state.ball.position.x) > NET_MAX_X) {
                state.ball.position.x = (state.ball.position.x > 0.0f) ? NET_MAX_X : -NET_MAX_X;
                state.ball.velocity.x *= -0.15f;
                state.ball.velocity.y *= 0.4f;
            }
            if (fm::math::fabs(state.ball.position.y) > NET_MAX_Y) {
                state.ball.position.y = (state.ball.position.y > 0.0f) ? NET_MAX_Y : -NET_MAX_Y;
                state.ball.velocity.y *= -0.15f;
            }
        }
        for (auto& p : state.players) {
            if (p.sent_off) continue;
            step_player_with_bounds(p, p.position, Pitch::DT, false);
        }
        return;
    }

    // Set-Piece waiting states: Kickoff, ThrowIn, GoalKick, Corner, FreeKick, Penalty, OffsideRestart
    if (state.play_state == PlayState::Kickoff ||
        state.play_state == PlayState::ThrowIn ||
        state.play_state == PlayState::GoalKick ||
        state.play_state == PlayState::Corner ||
        state.play_state == PlayState::FreeKick ||
        state.play_state == PlayState::Penalty ||
        state.play_state == PlayState::OffsideRestart) {

        const Vec2 ball_2d{state.ball.position.x, state.ball.position.y};
        const uint8_t rteam = (state.restart_team == 1) ? 1 : 0;
        const uint8_t def_team = static_cast<uint8_t>(1 - rteam);
        const float r_att_dir = Pitch::attack_direction(rteam, state.half);

        int8_t short_option_slot = -1;
        if (state.play_state == PlayState::ThrowIn || state.play_state == PlayState::Corner) {
            const int8_t start = (rteam == 0) ? 0 : 11;
            const uint8_t r_gk = state.gk_slot(rteam);
            float best_d2 = 1e9f;
            for (int8_t j = start; j < start + 11; ++j) {
                if (j == state.restart_taker_slot || j == static_cast<int8_t>(r_gk)) continue;
                const auto& mate = state.players[static_cast<std::size_t>(j)];
                if (mate.sent_off) continue;
                const float d2 = (mate.position - state.restart_spot).length_sq();
                if (d2 < best_d2) {
                    best_d2 = d2;
                    short_option_slot = j;
                }
            }
        }

        // Stage 5C: Build 2-5 defender wall for shooting-range direct free kicks
        std::array<int8_t, 5> wall_slots{{-1, -1, -1, -1, -1}};
        int wall_count = 0;
        Vec2 wall_center{0.0f, 0.0f};
        Vec2 wall_perp{0.0f, 1.0f};
        const bool fk_wall_active =
            (state.play_state == PlayState::FreeKick && state.free_kick_direct) &&
            [&]() {
                const Vec2 gpos{Pitch::target_goal_x(rteam, state.half), 0.0f};
                const float d = (gpos - state.restart_spot).length();
                return d >= FK_WALL_MIN_DIST_M && d <= FK_WALL_MAX_DIST_M &&
                       fm::math::fabs(state.restart_spot.y) <= FK_WALL_MAX_ABS_Y_M;
            }();
        if (fk_wall_active) {
            const Vec2 gpos{Pitch::target_goal_x(rteam, state.half), 0.0f};
            const Vec2 to_goal = (gpos - state.restart_spot).normalized();
            const float dist_fk = (gpos - state.restart_spot).length();
            wall_center = state.restart_spot + to_goal * FK_WALL_OFFSET_M;
            wall_perp = Vec2{-to_goal.y, to_goal.x};
            const int desired_wall = (dist_fk < 24.0f && fm::math::fabs(state.restart_spot.y) < 12.0f)
                ? 4
                : ((dist_fk < 28.0f) ? 3 : 2);

            // Pick closest active outfield defenders to the free-kick spot (deterministic tie-break)
            const int8_t d_start = (def_team == 0) ? 0 : 11;
            const uint8_t d_gk = state.gk_slot(def_team);
            std::array<bool, 11> chosen{};
            for (int w = 0; w < desired_wall; ++w) {
                int8_t best_d = -1;
                float best_d2 = 1e9f;
                for (int8_t j = d_start; j < d_start + 11; ++j) {
                    const int local = j % 11;
                    if (chosen[static_cast<std::size_t>(local)] || j == static_cast<int8_t>(d_gk)) continue;
                    const auto& def = state.players[static_cast<std::size_t>(j)];
                    if (def.sent_off) continue;
                    const float d2 = (def.position - state.restart_spot).length_sq();
                    if (d2 < best_d2) {
                        best_d2 = d2;
                        best_d = j;
                    }
                }
                if (best_d < 0) break;
                chosen[static_cast<std::size_t>(best_d % 11)] = true;
                wall_slots[static_cast<std::size_t>(wall_count++)] = best_d;
            }
        }

        if (state.play_state == PlayState::Penalty || fk_wall_active) {
            const uint8_t def_gk_slot = state.gk_slot(def_team);
            if (!state.players[def_gk_slot].sent_off) {
                AI::update_goalkeeper_position(state, def_gk_slot);
            }
        }

        for (std::size_t i = 0; i < 22; ++i) {
            auto& p = state.players[i];
            if (p.sent_off) continue;

            if (static_cast<int8_t>(i) == state.restart_taker_slot) {
                if (state.play_state == PlayState::Penalty && state.restart_timer_ticks > 8) {
                    const Vec2 runup_pos{state.restart_spot.x - r_att_dir * 2.2f, state.restart_spot.y};
                    p.move_target = runup_pos;
                    step_player_with_bounds(p, runup_pos, Pitch::DT, false);
                } else {
                    p.move_target = state.restart_spot;
                    step_player_with_bounds(p, state.restart_spot, Pitch::DT, false);
                }
                continue;
            }

            if (state.play_state == PlayState::Penalty) {
                if (i == state.gk_slot(def_team)) {
                    step_player_with_bounds(p, p.move_target, Pitch::DT, false);
                    p.facing_rad = (Pitch::attack_direction(def_team, state.half) > 0.0f) ? 0.0f : fm::math::PI;
                    continue;
                }
                const Vec2 target = enforce_penalty_exclusion(p.position, state.restart_spot, def_team, state.half);
                p.move_target = target;
                step_player_with_bounds(p, target, Pitch::DT, false);
                continue;
            }

            if (fk_wall_active) {
                if (i == state.gk_slot(def_team)) {
                    step_player_with_bounds(p, p.move_target, Pitch::DT, false);
                    continue;
                }
                int wall_idx = -1;
                for (int w = 0; w < wall_count; ++w) {
                    if (wall_slots[static_cast<std::size_t>(w)] == static_cast<int8_t>(i)) {
                        wall_idx = w;
                        break;
                    }
                }
                if (wall_idx >= 0) {
                    const float offset = (static_cast<float>(wall_idx) - 0.5f * static_cast<float>(wall_count - 1)) * FK_WALL_SPACING_M;
                    Vec2 wpos = wall_center + wall_perp * offset;
                    wpos.x = std::clamp(wpos.x, -Pitch::HALF_LENGTH + 1.5f, Pitch::HALF_LENGTH - 1.5f);
                    wpos.y = std::clamp(wpos.y, -Pitch::HALF_WIDTH + 1.5f, Pitch::HALF_WIDTH - 1.5f);
                    p.move_target = wpos;
                    step_player_with_bounds(p, wpos, Pitch::DT, false);
                    const Vec2 to_ball = state.restart_spot - p.position;
                    if (to_ball.length_sq() > 0.01f) {
                        p.facing_rad = fm::math::atan2(to_ball.y, to_ball.x);
                    }
                    continue;
                }
            }

            const auto& tactics = (p.team_id == 0) ? state.home_tactics : state.away_tactics;
            const float attack_dir = Pitch::attack_direction(p.team_id, state.half);
            const bool is_restart_team = (static_cast<int8_t>(p.team_id) == state.restart_team);
            Vec2 target = AI::compute_dynamic_anchor(
                tactics, p.slot_index, ball_2d, is_restart_team, attack_dir, p.role);
            target = AI::adjust_anchor_for_dismissals(target, state, p.team_id, p.role, is_restart_team, attack_dir);

            if (state.play_state == PlayState::Kickoff) {
                if (target.x * attack_dir > -2.5f) {
                    target.x = -2.5f * attack_dir;
                }
                if (!is_restart_team) {
                    target = enforce_exclusion_zone(target, state.restart_spot, Pitch::CENTER_CIRCLE_RADIUS + 0.5f);
                }
            } else if (state.play_state == PlayState::ThrowIn) {
                if (!is_restart_team) {
                    target = enforce_exclusion_zone(target, state.restart_spot, 2.5f);
                } else {
                    if (static_cast<int8_t>(i) == short_option_slot) {
                        const float y_in = (state.restart_spot.y >= 0.0f)
                            ? (Pitch::HALF_WIDTH - 3.8f)
                            : (-Pitch::HALF_WIDTH + 3.8f);
                        target = Vec2{
                            std::clamp(state.restart_spot.x, -Pitch::HALF_LENGTH + 3.0f, Pitch::HALF_LENGTH - 3.0f),
                            y_in
                        };
                    }
                    target = enforce_exclusion_zone(target, state.restart_spot, 2.0f);
                }
            } else if (state.play_state == PlayState::FreeKick || state.play_state == PlayState::OffsideRestart) {
                if (!is_restart_team) {
                    target = enforce_exclusion_zone(target, state.restart_spot, FK_WALL_OFFSET_M);
                } else {
                    target = enforce_exclusion_zone(target, state.restart_spot, 2.5f);
                }
            } else {
                // Corner or GoalKick
                if (!is_restart_team) {
                    target = enforce_exclusion_zone(target, state.restart_spot, Pitch::CENTER_CIRCLE_RADIUS + 0.5f);
                } else {
                    if (state.play_state == PlayState::Corner && static_cast<int8_t>(i) == short_option_slot) {
                        const float x_in = (state.restart_spot.x >= 0.0f)
                            ? (Pitch::HALF_LENGTH - 4.0f)
                            : (-Pitch::HALF_LENGTH + 4.0f);
                        const float y_in = (state.restart_spot.y >= 0.0f)
                            ? (Pitch::HALF_WIDTH - 4.0f)
                            : (-Pitch::HALF_WIDTH + 4.0f);
                        target = Vec2{x_in, y_in};
                    }
                    target = enforce_exclusion_zone(target, state.restart_spot, 3.5f);
                }
            }
            p.move_target = target;
            step_player_with_bounds(p, target, Pitch::DT, false);
        }
        PlayerKinematics::apply_soft_separation(state.players, state.restart_taker_slot);
        return;
    }

    // =========================================================================
    // LAYER 2: TEAM PHASE CLASSIFICATION
    // =========================================================================
    const AI::TeamPhase home_phase = AI::classify_phase(state, 0);
    const AI::TeamPhase away_phase = AI::classify_phase(state, 1);

    // =========================================================================
    // LAYER 3: AGENT UTILITY AI & GOALKEEPER AI
    // =========================================================================
    for (std::size_t i = 0; i < 22; ++i) {
        if (state.players[i].action_cooldown_ticks > 0) {
            state.players[i].action_cooldown_ticks--;
        }
        if (state.players[i].tackle_cooldown_ticks > 0) {
            state.players[i].tackle_cooldown_ticks--;
        }
        if (state.players[i].ball_control_ticks > 0) {
            state.players[i].ball_control_ticks--;
        } else if (state.players[i].carry_commit_ticks > 0) {
            // Only burn unpressed carry commitment after trap/control dwell finishes
            if (state.ball.owner_slot == static_cast<int8_t>(i)) {
                state.players[i].carry_commit_ticks--;
            } else {
                state.players[i].carry_commit_ticks = 0;
            }
        }
        if (state.ball.owner_slot != static_cast<int8_t>(i)) {
            state.players[i].carry_commit_ticks = 0;
            state.players[i].shield_hold_ticks = 0;
        } else if (state.players[i].current_action == ActionType::Shield) {
            state.players[i].shield_hold_ticks++;
        } else {
            state.players[i].shield_hold_ticks = 0;
        }
    }

    const uint8_t home_gk = state.home_gk_slot;
    const uint8_t away_gk = state.away_gk_slot;
    if (!state.players[home_gk].sent_off) {
        AI::update_goalkeeper_position(state, home_gk);
    }
    if (!state.players[away_gk].sent_off) {
        AI::update_goalkeeper_position(state, away_gk);
    }

    const Vec2 ball_2d{state.ball.position.x, state.ball.position.y};
    AI::TickSpatialCache spatial_cache;
    spatial_cache.valid = false;
    auto ensure_spatial_cache = [&]() noexcept {
        if (!spatial_cache.valid) {
            spatial_cache.build(state);
        }
    };

    // GK evaluates distribution immediately when holding the ball
    if ((state.ball.owner_slot == static_cast<int8_t>(home_gk) ||
         state.ball.owner_slot == static_cast<int8_t>(away_gk)) &&
        !state.players[static_cast<std::size_t>(state.ball.owner_slot)].sent_off &&
        state.players[static_cast<std::size_t>(state.ball.owner_slot)].action_cooldown_ticks == 0) {
        ensure_spatial_cache();
        const uint8_t gk_slot = static_cast<uint8_t>(state.ball.owner_slot);
        const AI::TeamPhase gk_phase = (state.players[gk_slot].team_id == 0) ? home_phase : away_phase;
        AI::evaluate_agent_utility(state, gk_slot, gk_phase, &spatial_cache);
    }

    for (uint8_t i = 0; i < 22; ++i) {
        if (i == home_gk || i == away_gk) continue; // GKs already updated above
        auto& p = state.players[i];
        if (p.sent_off) continue;

        if (p.action_cooldown_ticks > 0) {
            p.current_action = ActionType::Idle;
            p.move_target = p.position;
            continue;
        }

        const bool is_owner = (state.ball.owner_slot == static_cast<int8_t>(i));
        // Stage 5B: While trapping a fast pass or carrying unpressed in open space, avoid instant re-pass ping-pong
        if (is_owner) {
            if (p.ball_control_ticks > 0) {
                continue;
            }
            if (p.current_action == ActionType::Dribble && p.carry_commit_ticks > 0 &&
                state.possession_change_tick != state.tick) {
                ensure_spatial_cache();
                const float min_opp_sq = spatial_cache.nearest_opp_dist_sq[i];
                const Vec2 target_goal{Pitch::target_goal_x(p.team_id, state.half), 0.0f};
                const bool near_goal = (target_goal - p.position).length_sq() < CARRY_INTERRUPT_GOAL_DIST_SQ;
                const bool reached_target = (p.move_target - p.position).length_sq() < CARRY_INTERRUPT_TARGET_DIST_SQ;
                const bool near_boundary =
                    fm::math::fabs(p.position.x) > Pitch::HALF_LENGTH - CARRY_INTERRUPT_BOUND_MARGIN_M ||
                    fm::math::fabs(p.position.y) > Pitch::HALF_WIDTH - CARRY_INTERRUPT_BOUND_MARGIN_M;
                if (min_opp_sq > CARRY_INTERRUPT_OPP_DIST_SQ && !near_goal && !reached_target && !near_boundary) {
                    continue;
                }
                p.carry_commit_ticks = 0;
            }
        }

        const bool owner_needs_decision = is_owner &&
            (p.current_action != ActionType::Pass &&
             p.current_action != ActionType::Shoot &&
             p.current_action != ActionType::Dribble &&
             p.current_action != ActionType::Shield);
        const bool possession_interrupt = (state.possession_change_tick == state.tick);
        const bool loose_near_interrupt = (state.ball.owner_slot == -1) &&
            (((p.position - ball_2d).length_sq() < 100.0f && p.current_action != ActionType::Intercept) ||
             (state.pass_target_slot == static_cast<int8_t>(i)));
        // Team-symmetric cadence offset (local slot 0..10 rather than raw 0..21)
        const bool cadence_tick = ((state.tick + (i % 11)) % 4 == 0);

        if (cadence_tick || owner_needs_decision || possession_interrupt || loose_near_interrupt) {
            ensure_spatial_cache();
            const AI::TeamPhase phase = (p.team_id == 0) ? home_phase : away_phase;
            AI::evaluate_agent_utility(state, i, phase, &spatial_cache);
        }
    }

    // =========================================================================
    // LAYER 4: EXECUTION, BALL PHYSICS, KINEMATICS & CONTESTED POSSESSION
    // =========================================================================
    if (state.ball.owner_slot >= 0 && state.ball.owner_slot < 22) {
        const uint8_t owner = static_cast<uint8_t>(state.ball.owner_slot);
        if (state.players[owner].action_cooldown_ticks == 0 && state.players[owner].ball_control_ticks == 0) {
            AI::execute_action(state, owner, recent_events_);
        }
    }

    // Step 3D ball physics (only moves ball when owner_slot < 0)
    BallPhysics::step(state.ball, Pitch::DT);

    // Swept goalpost & crossbar rebound check
    resolve_woodwork_collision(state, recent_events_);

    // Swept outfield defender shot blocking (runs BEFORE GK intercept so close-range blocks take precedence)
    if (state.shot_active && !state.penalty_in_flight && state.ball.owner_slot == -1 &&
        state.shot_shooter_slot >= 0 && state.shot_shooter_slot < 22) {
        const uint8_t shooter_team = state.players[static_cast<std::size_t>(state.shot_shooter_slot)].team_id;
        const uint8_t opp_team = static_cast<uint8_t>(1 - shooter_team);
        const int8_t opp_start = (shooter_team == 0) ? 11 : 0;
        const uint8_t opp_gk = state.gk_slot(opp_team);
        int8_t best_blocker = -1;
        SegmentClosestResult best_seg{};
        best_seg.t = 2.0f;

        for (int8_t d = opp_start; d < opp_start + 11; ++d) {
            if (d == static_cast<int8_t>(opp_gk)) continue;
            const auto& def = state.players[static_cast<std::size_t>(d)];
            if (def.sent_off || def.action_cooldown_ticks > 0) continue;
            const auto seg = closest_point_on_ball_segment(state.ball, def.position);
            if (seg.z_at_closest < 0.0f || seg.z_at_closest >= 1.85f) continue;
            const float block_r = 0.82f + 0.22f * def.attrs.norm(def.attrs.tackling);
            if (seg.dist_sq <= block_r * block_r && seg.t < best_seg.t) {
                best_seg = seg;
                best_blocker = d;
            }
        }

        if (best_blocker >= 0) {
            auto& def = state.players[static_cast<std::size_t>(best_blocker)];
            const float block_dir_x = Pitch::attack_direction(def.team_id, state.half);
            // ~96% of lunging shot blocks glance strictly wide of the post or over the bar for a corner kick
            const bool deflect_behind = (state.rng.next_float() < 0.96f);
            const float bx = best_seg.closest_pt.x;
            const float by = best_seg.closest_pt.y;
            const float own_goal_x = Pitch::own_goal_x(def.team_id, state.half);
            const float dist_to_line = std::max(0.5f, fm::math::fabs(own_goal_x - bx));
            const float deflect_sign_y = (by >= 0.0f) ? 1.0f : -1.0f;
            float deflect_vx = block_dir_x * (4.0f + 3.0f * state.rng.next_float());
            float deflect_vy = (state.rng.next_float() - 0.5f) * 8.0f;
            float deflect_vz = 1.4f;
            if (deflect_behind) {
                if (dist_to_line < 2.8f && fm::math::fabs(by) < Pitch::HALF_GOAL_WIDTH + 0.8f) {
                    // Close inside 6-yd box: deflect cleanly UP over crossbar (zero phantom own goals)
                    const float speed_x = 5.0f + 2.5f * state.rng.next_float();
                    const float t_exact = std::max(0.06f, dist_to_line / speed_x);
                    deflect_vx = -block_dir_x * speed_x;
                    deflect_vy = deflect_sign_y * (4.5f + 4.5f * state.rng.next_float());
                    deflect_vz = std::clamp((Pitch::GOAL_HEIGHT + 1.8f - best_seg.z_at_closest) / t_exact + 0.5f * 9.81f * t_exact, 12.0f, 22.0f);
                } else {
                    const float speed_x = 7.5f + 4.5f * state.rng.next_float();
                    const float t_exact = std::max(0.10f, dist_to_line / speed_x);
                    const float safe_y = deflect_sign_y * (Pitch::HALF_GOAL_WIDTH + 2.2f + 3.5f * state.rng.next_float());
                    deflect_vx = -block_dir_x * speed_x;
                    deflect_vy = std::clamp((safe_y - by) / t_exact, -22.0f, 22.0f);
                    deflect_vz = (fm::math::fabs(by + deflect_vy * t_exact) < Pitch::HALF_GOAL_WIDTH + 1.2f)
                        ? std::clamp((Pitch::GOAL_HEIGHT + 1.8f - best_seg.z_at_closest) / t_exact + 0.5f * 9.81f * t_exact, 12.0f, 22.0f)
                        : 2.2f;
                }
            }
            state.ball.position = Vec3{bx, by, std::max(0.0f, best_seg.z_at_closest)};
            state.ball.prev_position = state.ball.position;
            state.ball.velocity = Vec3{deflect_vx, deflect_vy, deflect_vz};
            state.ball.spin_rad_s = Vec3{0.0f, 0.0f, 0.0f};
            state.ball.last_touch_slot = best_blocker;
            state.ball.last_touch_team = static_cast<int8_t>(def.team_id);
            state.ball.claim_lock_ticks = deflect_behind ? 8 : 2;
            state.shot_active = false;
            state.shot_is_header = false;
            state.open_play_pass_active = false;
            state.pass_target_slot = -1;
            state.possession_change_tick = state.tick;
            def.action_cooldown_ticks = 4;

            MatchEvent block_evt{};
            block_evt.tick = state.tick;
            block_evt.type = EventType::ShotBlocked;
            block_evt.primary_slot = best_blocker;
            block_evt.secondary_slot = state.shot_shooter_slot;
            block_evt.location = def.position;
            recent_events_.push_back(block_evt);
        }
    }

    // Goalkeeper shot reaction & dive intercept (runs after defender blocks, before next tick's goal-line evaluation)
    if (state.shot_active) {
        const bool home_saved = !state.players[home_gk].sent_off && AI::resolve_shot_intercept(state, home_gk, recent_events_);
        if (!home_saved && !state.players[away_gk].sent_off) {
            AI::resolve_shot_intercept(state, away_gk, recent_events_);
        }
        if (state.ball.velocity.length_sq() < 1.5f) {
            state.shot_active = false;
            state.shot_is_header = false;
            state.penalty_in_flight = false;
        }
    }

    // Step 2D kinematics and stamina for all active players
    for (std::size_t i = 0; i < 22; ++i) {
        auto& p = state.players[i];
        if (p.sent_off) continue;
        const bool is_carrier = (state.ball.owner_slot == static_cast<int8_t>(i));
        const ActionType prev_action = p.current_action;
        const float team_tempo = (p.team_id == 0) ? state.home_tactics.tempo : state.away_tactics.tempo;
        step_player_with_bounds(p, p.move_target, Pitch::DT, is_carrier);
        update_stamina(p, Pitch::DT, team_tempo);

        if (is_carrier && prev_action == ActionType::Dribble && (state.tick % 20 == 0)) {
            MatchEvent dribble_evt{};
            dribble_evt.tick = state.tick;
            dribble_evt.type = EventType::Dribble;
            dribble_evt.primary_slot = static_cast<int8_t>(i);
            dribble_evt.location = p.position;
            recent_events_.push_back(dribble_evt);
        }
    }

    // Stage 5B: Soft pairwise player-to-player separation (anchored GKs avoid goal-line jitter)
    PlayerKinematics::apply_soft_separation(state.players, -1);

    // Contested Tackling (intent, facing/approach angle gate, separate per-defender tackle cooldown, Stage 5C fouls)
    bool foul_called_this_tick = false;
    if (state.ball.owner_slot >= 0 && state.ball.owner_slot < 22) {
        enum class TackleOutcome : uint8_t { CleanWin, Deflection, Miss, Foul };

        auto& carrier = state.players[static_cast<std::size_t>(state.ball.owner_slot)];
        const Vec2 carrier_fwd{fm::math::cos(carrier.facing_rad), fm::math::sin(carrier.facing_rad)};
        const int8_t opp_start = (carrier.team_id == 0) ? 11 : 0;

        for (int8_t o = opp_start; o < opp_start + 11; ++o) {
            auto& def = state.players[static_cast<std::size_t>(o)];
            if (def.sent_off || def.action_cooldown_ticks > 0 || def.tackle_cooldown_ticks > 0) continue;

            // Intent gate: ignore defenders passively brushing past a carrier
            const bool gk_smother = (def.role == RoleId::Goalkeeper) &&
                                    Pitch::is_in_own_penalty_area(def.position, def.team_id, state.half);
            if (def.current_action != ActionType::Tackle && !gk_smother) continue;

            const Vec2 to_carrier = carrier.position - def.position;
            const float dist_sq = to_carrier.length_sq();
            if (dist_sq >= (1.05f * 1.05f)) continue;

            // Facing gate: defender must be oriented toward the ball carrier
            const Vec2 def_fwd{fm::math::cos(def.facing_rad), fm::math::sin(def.facing_rad)};
            Vec2 to_carrier_dir = (dist_sq > 1e-6f) ? to_carrier.normalized() : def_fwd;
            if (def_fwd.dot(to_carrier_dir) < 0.25f) continue;

            // Approach angle relative to carrier facing (front vs side vs trailing chase from behind)
            const float carrier_side_dot = carrier_fwd.dot(to_carrier_dir * -1.0f);
            const bool from_behind = (carrier_side_dot < -0.35f);
            float angle_mod = 0.0f;
            if (from_behind) {
                angle_mod = -0.22f; // Trailing chase from behind
            } else if (carrier_side_dot <= 0.35f) {
                angle_mod = -0.06f; // Side-on challenge
            }

            if (def.team_id == 0) tick_diag_.tackle_attempts_home++;
            else tick_diag_.tackle_attempts_away++;

            const float shield_mod = (carrier.current_action == ActionType::Shield) ? -0.18f : 0.0f;
            const float p_success = std::clamp(
                0.30f + 0.52f * def.attrs.norm(def.attrs.tackling)
                      - 0.52f * carrier.attrs.norm(carrier.attrs.dribbling)
                      + shield_mod + angle_mod,
                0.08f, 0.85f);

            TackleOutcome outcome = TackleOutcome::Miss;
            const float rel_speed = (def.velocity - carrier.velocity).length();
            if (state.rng.next_float() < p_success) {
                const bool clean_steal = (state.rng.next_float() < (0.24f + 0.54f * def.attrs.norm(def.attrs.tackling)));
                outcome = clean_steal ? TackleOutcome::CleanWin : TackleOutcome::Deflection;
            } else {
                // Stage 5C: Late/missed tackle foul probability (elevated from behind, fast close, tired, low skill)
                const float tackle_miss_skill = 1.0f - def.attrs.norm(def.attrs.tackling);
                const float fatigue = 1.0f - def.stamina_pct;
                const float speed_excess = std::clamp((rel_speed - 3.0f) / 6.0f, 0.0f, 1.0f);
                const bool in_def_box = Pitch::is_in_own_penalty_area(carrier.position, def.team_id, state.half);

                float foul_base = 0.018f;
                if (from_behind) {
                    foul_base = 0.060f;
                } else if (carrier_side_dot <= 0.35f) {
                    foul_base = 0.030f;
                }
                float p_foul = foul_base + 0.026f * tackle_miss_skill + 0.019f * fatigue + 0.040f * speed_excess;
                if (in_def_box) {
                    p_foul *= 0.060f; // High defender caution inside own box (yields ~0.15-0.45 pens/match)
                }
                p_foul = std::clamp(p_foul, 0.005f, 0.65f);
                if (state.rng.next_float() < p_foul) {
                    outcome = TackleOutcome::Foul;
                }
            }

            if (outcome == TackleOutcome::Foul) {
                def.tackle_cooldown_ticks = TACKLE_MISS_COOLDOWN_TICKS;
                MatchRules::award_foul(state, static_cast<uint8_t>(o), carrier.slot_index, from_behind, rel_speed, recent_events_);
                foul_called_this_tick = true;
                break;
            }

            if (outcome != TackleOutcome::Miss) {
                if (outcome == TackleOutcome::CleanWin) {
                    state.ball.owner_slot = o;
                    state.ball.velocity = Vec3{def.velocity.x, def.velocity.y, 0.0f};
                    state.last_possessing_team = static_cast<int8_t>(def.team_id);
                } else {
                    Vec2 deflect_dir = def_fwd;
                    if (deflect_dir.length_sq() < 0.01f) {
                        deflect_dir = Vec2{Pitch::attack_direction(def.team_id, state.half), 0.0f};
                    }
                    const float impulse = 2.5f + 2.5f * state.rng.next_float();
                    state.ball.owner_slot = -1;
                    state.ball.velocity = Vec3{deflect_dir.x * impulse, deflect_dir.y * impulse, 0.5f};
                    state.ball.claim_lock_ticks = 3;
                }
                state.ball.spin_rad_s = Vec3{0.0f, 0.0f, 0.0f};
                state.ball.prev_position = state.ball.position;
                state.ball.last_touch_slot = o;
                state.ball.last_touch_team = static_cast<int8_t>(def.team_id);
                state.shot_active = false;
                state.shot_is_header = false;
                state.penalty_in_flight = false;
                state.open_play_pass_active = false;
                state.pass_target_slot = -1;
                state.last_passer_slot = -1;
                state.last_pass_received_tick = 0;
                state.possession_change_tick = state.tick;
                MatchRules::clear_offside_snapshot(state);

                def.tackle_cooldown_ticks = TACKLE_WIN_COOLDOWN_TICKS;
                carrier.action_cooldown_ticks = 9;  // 0.45s stumble stun
                carrier.ball_control_ticks = 0;
                carrier.carry_commit_ticks = 0;
                carrier.current_action = ActionType::Idle;

                MatchEvent tackle_evt{};
                tackle_evt.tick = state.tick;
                tackle_evt.type = EventType::TackleWon;
                tackle_evt.primary_slot = o;
                tackle_evt.secondary_slot = static_cast<int8_t>(carrier.slot_index);
                tackle_evt.location = carrier.position;
                recent_events_.push_back(tackle_evt);
            } else {
                // Brief deceleration/turn recovery instead of freezing beaten defender in Idle for 11 ticks
                def.tackle_cooldown_ticks = TACKLE_MISS_COOLDOWN_TICKS;
                def.action_cooldown_ticks = TACKLE_MISS_RECOVERY_TICKS;
                def.velocity = def.velocity * 0.35f;
                def.current_action = ActionType::Move;
            }
            break; // One tackle contest resolved per tick
        }
    }

    if (foul_called_this_tick) {
        return;
    }

    // Stage 5C: Offside active-interference check when an offside-flagged attacker contests a loose ball near a defender
    if (state.offside_snapshot.active && !state.shot_active && state.ball.owner_slot == -1 &&
        std::min(state.ball.prev_position.z, state.ball.position.z) < 1.85f) {
        const Vec2 b2{state.ball.position.x, state.ball.position.y};
        const int8_t att_team = state.offside_snapshot.attacking_team;
        const int8_t att_start = (att_team == 0) ? 0 : 11;
        const int8_t opp_start = (att_team == 0) ? 11 : 0;
        for (int8_t a = att_start; a < att_start + 11; ++a) {
            if (!state.offside_snapshot.flagged[static_cast<std::size_t>(a)]) continue;
            const auto& att = state.players[static_cast<std::size_t>(a)];
            if (att.sent_off || att.action_cooldown_ticks > 0) continue;
            if ((att.position - b2).length_sq() > (1.20f * 1.20f)) continue;
            bool opp_near = false;
            for (int8_t o = opp_start; o < opp_start + 11; ++o) {
                const auto& opp = state.players[static_cast<std::size_t>(o)];
                if (opp.sent_off) continue;
                if ((opp.position - b2).length_sq() <= (2.0f * 2.0f)) {
                    opp_near = true;
                    break;
                }
            }
            if (opp_near) {
                MatchRules::call_offside(state, static_cast<uint8_t>(a), recent_events_);
                return;
            }
        }
    }

    // Stage 5D: Aerial Duel & Header Contest Band (1.65m - 2.65m, §5.2 ceiling <= 2.75m)
    if (state.ball.owner_slot == -1 && !state.shot_active && !state.penalty_in_flight &&
        state.ball.claim_lock_ticks == 0 &&
        std::max(state.ball.prev_position.z, state.ball.position.z) >= 1.65f &&
        std::min(state.ball.prev_position.z, state.ball.position.z) <= 2.65f) {
        constexpr float AERIAL_CONTACT_RADIUS_M = 1.62f;
        constexpr float AERIAL_GK_CONTACT_RADIUS_M = 1.72f;
        constexpr float AERIAL_CONTEST_RADIUS_M = 5.35f; // Players run/jump into landing zone of high balls

        const Vec2 b2{state.ball.position.x, state.ball.position.y};
        const float seg_min_x = std::min(state.ball.prev_position.x, state.ball.position.x) - AERIAL_GK_CONTACT_RADIUS_M;
        const float seg_max_x = std::max(state.ball.prev_position.x, state.ball.position.x) + AERIAL_GK_CONTACT_RADIUS_M;
        const float seg_min_y = std::min(state.ball.prev_position.y, state.ball.position.y) - AERIAL_GK_CONTACT_RADIUS_M;
        const float seg_max_y = std::max(state.ball.prev_position.y, state.ball.position.y) + AERIAL_GK_CONTACT_RADIUS_M;
        int8_t primary_slot = -1;
        float best_contact_d2 = 1e9f;
        Vec2 contact_pt = b2;
        const float z_lo = std::min(state.ball.prev_position.z, state.ball.position.z);
        const float z_hi = std::max(state.ball.prev_position.z, state.ball.position.z);

        for (std::size_t i = 0; i < 22; ++i) {
            const auto& p = state.players[i];
            if (p.sent_off || p.action_cooldown_ticks > 0) continue;
            if (p.position.x < seg_min_x || p.position.x > seg_max_x ||
                p.position.y < seg_min_y || p.position.y > seg_max_y) {
                continue;
            }

            const auto seg = closest_point_on_ball_segment(state.ball, p.position);
            const bool is_gk_box = (i == state.gk_slot(p.team_id)) &&
                                   Pitch::is_in_own_penalty_area(seg.closest_pt, p.team_id, state.half);
            const float pos_dec = 0.5f * (p.attrs.norm(p.attrs.positioning) + p.attrs.norm(p.attrs.decisions));
            const float max_reach_z = is_gk_box ? 2.65f : (2.30f + 0.35f * pos_dec);
            const bool z_hit = (seg.z_at_closest >= 1.65f && seg.z_at_closest <= max_reach_z) ||
                               (z_lo <= max_reach_z && z_hi >= 1.65f && seg.dist_sq <= (1.0f * 1.0f));
            if (!z_hit) continue;

            const float reach_r = is_gk_box ? AERIAL_GK_CONTACT_RADIUS_M : AERIAL_CONTACT_RADIUS_M;
            if (seg.dist_sq <= reach_r * reach_r && seg.dist_sq < best_contact_d2) {
                best_contact_d2 = seg.dist_sq;
                primary_slot = static_cast<int8_t>(i);
                contact_pt = seg.closest_pt;
            }
        }

        if (primary_slot >= 0) {
            const uint8_t primary_team = state.players[static_cast<std::size_t>(primary_slot)].team_id;
            const int8_t opp_start = (primary_team == 0) ? 11 : 0;
            int8_t challenger_slot = -1;
            float best_opp_d2 = AERIAL_CONTEST_RADIUS_M * AERIAL_CONTEST_RADIUS_M;

            for (int8_t o = opp_start; o < opp_start + 11; ++o) {
                const auto& opp = state.players[static_cast<std::size_t>(o)];
                if (opp.sent_off || opp.action_cooldown_ticks > 0) continue;
                const bool opp_gk_box = (static_cast<uint8_t>(o) == state.gk_slot(opp.team_id)) &&
                                        Pitch::is_in_own_penalty_area(contact_pt, opp.team_id, state.half);
                const float max_d2 = opp_gk_box
                    ? ((AERIAL_CONTEST_RADIUS_M + 0.25f) * (AERIAL_CONTEST_RADIUS_M + 0.25f))
                    : (AERIAL_CONTEST_RADIUS_M * AERIAL_CONTEST_RADIUS_M);
                const float d2 = (opp.position - contact_pt).length_sq();
                if (d2 <= max_d2 && d2 < best_opp_d2) {
                    best_opp_d2 = d2;
                    challenger_slot = o;
                }
            }

            auto score_aerial = [&](int8_t slot) -> float {
                const auto& p = state.players[static_cast<std::size_t>(slot)];
                const bool is_gk_box = (static_cast<uint8_t>(slot) == state.gk_slot(p.team_id)) &&
                                       Pitch::is_in_own_penalty_area(contact_pt, p.team_id, state.half);
                const float pos_dec = 0.5f * (p.attrs.norm(p.attrs.positioning) + p.attrs.norm(p.attrs.decisions));
                float role_bonus = 0.0f;
                if (is_gk_box) role_bonus = 0.34f;
                else if (p.role == RoleId::CenterBack) role_bonus = 0.18f;
                else if (p.role == RoleId::Forward) role_bonus = 0.14f;
                else if (p.role == RoleId::FullBack) role_bonus = 0.06f;
                else if (p.role == RoleId::Midfielder) role_bonus = 0.04f;
                const Vec2 to_ball = contact_pt - p.position;
                const float tb_len = to_ball.length();
                const float approach = (tb_len > 0.05f)
                    ? std::clamp(p.velocity.dot(to_ball * (1.0f / tb_len)), 0.0f, 4.0f)
                    : 0.0f;
                return 0.35f + 0.50f * pos_dec + role_bonus + approach * 0.055f
                     + state.rng.next_gaussian(0.0f, 0.22f);
            };

            const bool contested = (challenger_slot >= 0);
            int8_t winner = primary_slot;
            int8_t loser = -1;
            if (contested) {
                const float s_primary = score_aerial(primary_slot);
                const float s_opp = score_aerial(challenger_slot);
                if (s_opp > s_primary) {
                    winner = challenger_slot;
                    loser = primary_slot;
                } else {
                    winner = primary_slot;
                    loser = challenger_slot;
                }
            }

            const uint8_t winner_team = state.players[static_cast<std::size_t>(winner)].team_id;
            if (state.offside_snapshot.active &&
                static_cast<int8_t>(winner_team) == state.offside_snapshot.attacking_team &&
                state.offside_snapshot.flagged[static_cast<std::size_t>(winner)]) {
                MatchRules::call_offside(state, static_cast<uint8_t>(winner), recent_events_);
                return;
            }
            // Count clean teammate aerial reception of an active lofted pass toward PassComplete
            if (state.open_play_pass_active &&
                state.ball.last_touch_team == static_cast<int8_t>(winner_team) &&
                state.ball.last_touch_slot >= 0 &&
                state.ball.last_touch_slot != winner) {
                MatchEvent comp_evt{};
                comp_evt.tick = state.tick;
                comp_evt.type = EventType::PassComplete;
                comp_evt.primary_slot = state.ball.last_touch_slot;
                comp_evt.secondary_slot = winner;
                comp_evt.location = state.players[static_cast<std::size_t>(winner)].position;
                recent_events_.push_back(comp_evt);
            }
            if (contested && loser >= 0) {
                auto& lp = state.players[static_cast<std::size_t>(loser)];
                lp.action_cooldown_ticks = 6;
                lp.velocity = lp.velocity * 0.45f;
            }
            AI::execute_header(state, static_cast<uint8_t>(winner), contested, loser, recent_events_);
            sync_ball_to_carrier(state);
            return;
        }
    }

    // Swept Loose Ball Claim & Pass Completion / Interception / Offside Touch
    if (state.ball.owner_slot == -1 && std::min(state.ball.prev_position.z, state.ball.position.z) < 1.85f) {
        const float ball_speed = state.ball.velocity.length();
        const float seg_min_x = std::min(state.ball.prev_position.x, state.ball.position.x) - 1.40f;
        const float seg_max_x = std::max(state.ball.prev_position.x, state.ball.position.x) + 1.40f;
        const float seg_min_y = std::min(state.ball.prev_position.y, state.ball.position.y) - 1.40f;
        const float seg_max_y = std::max(state.ball.prev_position.y, state.ball.position.y) + 1.40f;
        int8_t claimer = -1;
        float best_t = 2.0f;
        float best_dist_sq = 1e9f;

        for (std::size_t i = 0; i < 22; ++i) {
            const auto& p = state.players[i];
            if (p.sent_off || p.action_cooldown_ticks > 0) continue;
            if (p.position.x < seg_min_x || p.position.x > seg_max_x ||
                p.position.y < seg_min_y || p.position.y > seg_max_y) {
                continue;
            }

            const bool is_intercept_attempt = (state.ball.last_touch_team >= 0 &&
                                               state.ball.last_touch_team != static_cast<int8_t>(p.team_id));
            if (state.shot_active && is_intercept_attempt && p.role == RoleId::Goalkeeper) {
                continue; // Live opponent shots are handled strictly by resolve_shot_intercept
            }
            if (state.ball.claim_lock_ticks > 0 && !(is_intercept_attempt && state.open_play_pass_active)) {
                continue;
            }

            const auto seg = closest_point_on_ball_segment(state.ball, p.position);
            const bool gk_in_box = (p.role == RoleId::Goalkeeper) &&
                                   Pitch::is_in_own_penalty_area(seg.closest_pt, p.team_id, state.half);
            if (!gk_in_box && seg.z_at_closest >= 1.80f) continue;
            if (gk_in_box && seg.z_at_closest >= 2.55f) continue;
            const bool is_intended_receiver = (!state.shot_active &&
                                               state.pass_target_slot == static_cast<int8_t>(i) &&
                                               state.ball.last_touch_team == static_cast<int8_t>(p.team_id));

            float control_radius = is_intended_receiver
                ? (0.94f + 0.08f * p.attrs.norm(p.attrs.dribbling))
                : (0.84f + 0.08f * p.attrs.norm(p.attrs.dribbling));
            if (gk_in_box) {
                control_radius = 1.38f;
            } else if (is_intercept_attempt) {
                if (seg.z_at_closest > 1.40f) continue;
                // Strictly preserves <= 1.6x receiver-vs-interceptor ratio across all ratings (§5.2)
                const float base_r = 0.64f + 0.10f * p.attrs.norm(p.attrs.tackling);
                const float speed_scale = 1.0f - std::clamp((ball_speed - 18.0f) / 240.0f, 0.0f, 0.01f);
                control_radius = base_r * speed_scale;
            }

            if (seg.dist_sq < control_radius * control_radius) {
                if (seg.t < best_t - 0.02f || (fm::math::fabs(seg.t - best_t) <= 0.02f && seg.dist_sq < best_dist_sq)) {
                    best_t = seg.t;
                    best_dist_sq = seg.dist_sq;
                    claimer = static_cast<int8_t>(i);
                }
            }
        }

        if (claimer >= 0) {
            auto& p = state.players[static_cast<std::size_t>(claimer)];
            // Stage 5C: Law 11 active involvement by an offside-flagged attacker cancels play
            if (state.offside_snapshot.active &&
                static_cast<int8_t>(p.team_id) == state.offside_snapshot.attacking_team &&
                state.offside_snapshot.flagged[static_cast<std::size_t>(claimer)]) {
                MatchRules::call_offside(state, static_cast<uint8_t>(claimer), recent_events_);
                return;
            }
            MatchRules::clear_offside_snapshot(state);
            state.penalty_in_flight = false;

            const bool is_pass_completion = state.open_play_pass_active &&
                                            state.ball.last_touch_team == static_cast<int8_t>(p.team_id) &&
                                            state.ball.last_touch_slot >= 0 &&
                                            state.ball.last_touch_slot != claimer;
            if (is_pass_completion) {
                state.last_passer_slot = state.ball.last_touch_slot;
                state.last_pass_received_tick = state.tick;
                MatchEvent comp_evt{};
                comp_evt.tick = state.tick;
                comp_evt.type = EventType::PassComplete;
                comp_evt.primary_slot = state.ball.last_touch_slot;
                comp_evt.secondary_slot = claimer;
                comp_evt.location = p.position;
                recent_events_.push_back(comp_evt);
            } else if (state.open_play_pass_active &&
                       state.ball.last_touch_team >= 0 &&
                       state.ball.last_touch_team != static_cast<int8_t>(p.team_id)) {
                state.last_passer_slot = -1;
                state.last_pass_received_tick = 0;
                MatchEvent int_evt{};
                int_evt.tick = state.tick;
                int_evt.type = EventType::PassIntercepted;
                int_evt.primary_slot = claimer;
                int_evt.secondary_slot = state.ball.last_touch_slot;
                int_evt.location = p.position;
                recent_events_.push_back(int_evt);
                state.possession_change_tick = state.tick;
            } else if (state.ball.last_touch_team >= 0 &&
                       state.ball.last_touch_team != static_cast<int8_t>(p.team_id)) {
                state.last_passer_slot = -1;
                state.last_pass_received_tick = 0;
                if (p.team_id == 0) tick_diag_.loose_recoveries_home++;
                else tick_diag_.loose_recoveries_away++;
                state.possession_change_tick = state.tick;
            } else {
                state.last_passer_slot = -1;
                state.last_pass_received_tick = 0;
            }

            state.ball.owner_slot = claimer;
            state.ball.last_touch_slot = claimer;
            state.ball.last_touch_team = static_cast<int8_t>(p.team_id);
            state.ball.velocity = Vec3{0.0f, 0.0f, 0.0f};
            state.ball.spin_rad_s = Vec3{0.0f, 0.0f, 0.0f};
            state.ball.position.z = 0.0f;
            state.ball.prev_position = state.ball.position;
            state.shot_active = false;
            state.shot_is_header = false;
            state.open_play_pass_active = false;
            state.pass_target_slot = -1;
            state.stuck_ball_ticks = 0;

            // Natural first touch & trap/control dwell (Stage 5B)
            if (p.role != RoleId::Goalkeeper) {
                const float adir = Pitch::attack_direction(p.team_id, state.half);
                const int8_t opp_start = (p.team_id == 0) ? 11 : 0;
                float min_opp_sq = 1e9f;
                int8_t nearest_opp_slot = opp_start;
                for (int8_t o = opp_start; o < opp_start + 11; ++o) {
                    const auto& opp = state.players[static_cast<std::size_t>(o)];
                    if (opp.sent_off) continue;
                    const float od2 = (opp.position - p.position).length_sq();
                    if (od2 < min_opp_sq) {
                        min_opp_sq = od2;
                        nearest_opp_slot = o;
                    }
                }
                const auto& claimer_tactics = (p.team_id == 0) ? state.home_tactics : state.away_tactics;
                const float control_skill = 0.5f * (p.attrs.norm(p.attrs.dribbling) + p.attrs.norm(p.attrs.decisions));
                const float tempo_dwell_mult = 1.16f - 0.32f * claimer_tactics.tempo;

                if (ball_speed > CONTROL_HIGH_SPEED_THRESHOLD_MS) {
                    const float excess = std::clamp((ball_speed - CONTROL_HIGH_SPEED_THRESHOLD_MS) / CONTROL_HIGH_SPEED_SPAN_MS, 0.0f, 1.0f);
                    const float raw_ticks = (5.8f + 5.2f * excess) * (1.25f - 0.55f * control_skill) * tempo_dwell_mult;
                    p.ball_control_ticks = static_cast<uint16_t>(std::clamp(
                        raw_ticks,
                        static_cast<float>(CONTROL_MIN_HIGH_SPEED_TICKS),
                        static_cast<float>(CONTROL_MAX_HIGH_SPEED_TICKS)));
                } else if (ball_speed > CONTROL_MID_SPEED_THRESHOLD_MS) {
                    const float raw_ticks = (4.2f + 2.4f * (1.0f - control_skill)) * tempo_dwell_mult;
                    p.ball_control_ticks = static_cast<uint16_t>(std::clamp(
                        raw_ticks,
                        static_cast<float>(CONTROL_MIN_MID_SPEED_TICKS),
                        static_cast<float>(CONTROL_MAX_MID_SPEED_TICKS)));
                } else {
                    p.ball_control_ticks = 0;
                }

                const float auto_carry_clear_sq = 6.25f + 4.0f * claimer_tactics.tempo;
                if (min_opp_sq > auto_carry_clear_sq && p.position.x * adir < 30.0f) {
                    const float carry_dist = std::max(4.5f, 12.5f - 4.5f * claimer_tactics.tempo - 2.0f * claimer_tactics.passing_directness);
                    // Bias initial carry gently away from nearest opponent rather than running blindly into them
                    Vec2 carry_dir{adir, 0.0f};
                    if (min_opp_sq < 100.0f) {
                        const Vec2& nearest_opp_pos = state.players[static_cast<std::size_t>(nearest_opp_slot)].position;
                        const Vec2 away = (p.position - nearest_opp_pos).normalized();
                        carry_dir = (Vec2{adir, 0.0f} * 0.72f + away * 0.28f).normalized();
                    }
                    p.current_action = ActionType::Dribble;
                    p.move_target = Vec2{
                        std::clamp(p.position.x + carry_dir.x * carry_dist, -Pitch::HALF_LENGTH + 2.5f, Pitch::HALF_LENGTH - 2.5f),
                        std::clamp(p.position.y + carry_dir.y * carry_dist, -Pitch::HALF_WIDTH + 2.5f, Pitch::HALF_WIDTH - 2.5f)
                    };
                    const float carry_scale = (1.18f - 0.50f * claimer_tactics.tempo) * (1.10f - 0.30f * claimer_tactics.passing_directness);
                    p.carry_commit_ticks = static_cast<uint16_t>(std::clamp(86.0f * carry_scale, 30.0f, 120.0f));
                } else {
                    p.carry_commit_ticks = 0;
                    if (p.ball_control_ticks > 0) {
                        p.current_action = ActionType::Dribble;
                        p.move_target = p.position;
                    }
                }
            } else {
                p.ball_control_ticks = 0;
                p.carry_commit_ticks = 0;
            }
            if (state.last_possessing_team != static_cast<int8_t>(p.team_id)) {
                state.last_possessing_team = static_cast<int8_t>(p.team_id);
                state.possession_change_tick = state.tick;
            }
        }
    }

    // Deadlock guard: prevent a stationary loose ball from ever stalling play indefinitely
    if (state.ball.owner_slot == -1) {
        const Vec2 b2{state.ball.position.x, state.ball.position.y};
        if ((b2 - state.last_ball_check_pos).length_sq() < 0.01f && state.ball.velocity.length_sq() < 0.1f) {
            state.stuck_ball_ticks++;
            if (state.stuck_ball_ticks > 120) {
                // Assign closest non-stunned player to kick/move ball forward
                int8_t nearest = 0;
                float best_d2 = 1e9f;
                for (int8_t i = 0; i < 22; ++i) {
                    if (state.players[static_cast<std::size_t>(i)].sent_off) continue;
                    const float d2 = (state.players[static_cast<std::size_t>(i)].position - b2).length_sq();
                    if (d2 < best_d2) {
                        best_d2 = d2;
                        nearest = i;
                    }
                }
                state.players[static_cast<std::size_t>(nearest)].move_target = b2;
                state.players[static_cast<std::size_t>(nearest)].action_cooldown_ticks = 0;
                if (best_d2 < 2.25f) {
                    state.ball.owner_slot = nearest;
                    state.ball.last_touch_slot = nearest;
                    state.ball.last_touch_team = static_cast<int8_t>(state.players[static_cast<std::size_t>(nearest)].team_id);
                    state.open_play_pass_active = false;
                    state.ball.spin_rad_s = Vec3{0.0f, 0.0f, 0.0f};
                    state.stuck_ball_ticks = 0;
                }
            }
        } else {
            state.stuck_ball_ticks = 0;
            state.last_ball_check_pos = b2;
        }
    } else {
        state.stuck_ball_ticks = 0;
    }

    sync_ball_to_carrier(state);
}

void MatchSimulator::simulate_match(MatchState& state, MatchRecording& recording, uint32_t max_ticks) {
    recording.clear();
    recording.reserve(max_ticks);

    while (state.tick < max_ticks && state.play_state != PlayState::FullTime) {
        step_tick(state);
        recording.add_frame(FrameSnapshot::from_state(state), state);
        if (!recent_events_.empty()) {
            recording.add_events(recent_events_);
        }
    }
}

void MatchSimulator::simulate_match(MatchState& state,
                                    MatchRecording& recording,
                                    CheckpointManager& checkpoints,
                                    uint32_t max_ticks) {
    recording.clear();
    checkpoints.clear();
    resume_simulation(state, recording, checkpoints, max_ticks);
}

void MatchSimulator::simulate_headless(MatchState& state,
                                       MatchStats& stats,
                                       uint32_t max_ticks) {
    stats.reset(state, stats.seed, stats.home_rating, stats.away_rating);

    while (state.tick < max_ticks && state.play_state != PlayState::FullTime) {
        step_tick(state);
        stats.accumulate_tick(state);
        stats.accumulate_tick_diagnostics(
            tick_diag_.tackle_attempts_home,
            tick_diag_.tackle_attempts_away,
            tick_diag_.loose_recoveries_home,
            tick_diag_.loose_recoveries_away);
        if (!recent_events_.empty()) {
            stats.accumulate_events(recent_events_, state);
        }
    }
    stats.finalize(state);
}

void MatchSimulator::resume_simulation(MatchState& state,
                                       MatchRecording& recording,
                                       CheckpointManager& checkpoints,
                                       uint32_t max_ticks) {
    recording.reserve(max_ticks);

    while (state.tick < max_ticks && state.play_state != PlayState::FullTime) {
        if ((state.tick % CheckpointManager::CHECKPOINT_INTERVAL == 0) &&
            !checkpoints.has_checkpoint_at(state.tick)) {
            checkpoints.save_checkpoint(state);
        }
        step_tick(state);
        recording.add_frame(FrameSnapshot::from_state(state), state);
        if (!recent_events_.empty()) {
            recording.add_events(recent_events_);
        }
    }
}

bool MatchSimulator::rollback_to_tick(MatchState& state,
                                      MatchRecording& recording,
                                      CheckpointManager& checkpoints,
                                      uint32_t target_tick) {
    const uint32_t clamped_tick = std::min(target_tick, Pitch::TICKS_SAFETY_CAP);
    const MatchState* cp = checkpoints.get_nearest_checkpoint(clamped_tick);
    if (!cp) {
        return false;
    }

    const uint32_t cp_tick = cp->tick;
    state = *cp;
    checkpoints.truncate_after(clamped_tick);

    while (state.tick < clamped_tick && state.play_state != PlayState::FullTime) {
        apply_recorded_tactics_at_tick(state, checkpoints, state.tick, nullptr);
        if (state.tick > cp_tick &&
            (state.tick % CheckpointManager::CHECKPOINT_INTERVAL == 0) &&
            !checkpoints.has_checkpoint_at(state.tick)) {
            checkpoints.save_checkpoint(state);
        }
        step_tick(state);
    }

    recent_events_.clear();
    recording.truncate(static_cast<std::size_t>(clamped_tick));
    return true;
}

bool MatchSimulator::rollback_and_resimulate(MatchState& state,
                                             MatchRecording& recording,
                                             CheckpointManager& checkpoints,
                                             uint32_t target_tick,
                                             uint32_t max_ticks) {
    return rollback_and_resimulate(state, recording, checkpoints, target_tick, nullptr, nullptr, max_ticks);
}

bool MatchSimulator::rollback_and_resimulate(MatchState& state,
                                             MatchRecording& recording,
                                             CheckpointManager& checkpoints,
                                             uint32_t target_tick,
                                             uint8_t team_id,
                                             FormationId formation,
                                             float defensive_line,
                                             float pressing_intensity,
                                             uint32_t max_ticks) {
    const uint32_t clamped_tick = std::min(target_tick, max_ticks);
    const uint8_t safe_team = (team_id == 0) ? 0 : 1;

    // Remove any previous tactical override on this team at clamped_tick before rewinding
    // so we compare against the baseline tactics active before clamped_tick.
    checkpoints.remove_tactical_change_at(clamped_tick, safe_team);

    if (!rollback_to_tick(state, recording, checkpoints, clamped_tick)) {
        return false;
    }

    std::vector<MatchEvent> tactical_events;
    apply_recorded_tactics_at_tick(state, checkpoints, state.tick, &tactical_events);

    if (apply_tactical_change(state, safe_team, formation, defensive_line, pressing_intensity)) {
        const TacticalConfig& applied = (safe_team == 0) ? state.home_tactics : state.away_tactics;
        checkpoints.record_tactical_change(state.tick, safe_team, applied);
        tactical_events.push_back(make_tactical_event(state, safe_team, applied));
    }

    if (!tactical_events.empty()) {
        recording.add_events(tactical_events);
    }

    resume_simulation(state, recording, checkpoints, max_ticks);
    return true;
}

bool MatchSimulator::rollback_and_resimulate(MatchState& state,
                                             MatchRecording& recording,
                                             CheckpointManager& checkpoints,
                                             uint32_t target_tick,
                                             const TacticalConfig* new_home_tactics,
                                             const TacticalConfig* new_away_tactics,
                                             uint32_t max_ticks) {
    const uint32_t clamped_tick = std::min(target_tick, max_ticks);

    if (new_home_tactics) {
        checkpoints.remove_tactical_change_at(clamped_tick, 0);
    }
    if (new_away_tactics) {
        checkpoints.remove_tactical_change_at(clamped_tick, 1);
    }

    if (!rollback_to_tick(state, recording, checkpoints, clamped_tick)) {
        return false;
    }

    std::vector<MatchEvent> tactical_events;
    apply_recorded_tactics_at_tick(state, checkpoints, state.tick, &tactical_events);

    if (new_home_tactics && apply_tactical_change(state, 0, *new_home_tactics)) {
        checkpoints.record_tactical_change(state.tick, 0, state.home_tactics);
        tactical_events.push_back(make_tactical_event(state, 0, state.home_tactics));
    }
    if (new_away_tactics && apply_tactical_change(state, 1, *new_away_tactics)) {
        checkpoints.record_tactical_change(state.tick, 1, state.away_tactics);
        tactical_events.push_back(make_tactical_event(state, 1, state.away_tactics));
    }

    if (!tactical_events.empty()) {
        recording.add_events(tactical_events);
    }

    resume_simulation(state, recording, checkpoints, max_ticks);
    return true;
}

void MatchSimulator::run_sandbox_demo(MatchState& state, MatchRecording& recording, uint32_t ticks) {
    recording.clear();
    recording.reserve(ticks);

    state = MatchState{};
    state.tick = 0;
    state.play_state = PlayState::OpenPlay;
    state.score_home = 0;
    state.score_away = 0;

    state.ball.position = Vec3{0.0f, 0.0f, 0.0f};
    state.ball.velocity = Vec3{10.0f, 5.0f, 8.5f};
    state.ball.owner_slot = -1;
    state.ball.last_touch_slot = 9;
    state.ball.last_touch_team = 0;

    struct OrbitConfig {
        Vec2 center;
        float radius;
        float speed;
        float phase;
        RoleId role;
    };

    constexpr float PI = 3.14159265358979323846f;
    std::array<OrbitConfig, 22> orbits = {{
        { {-48.0f,   0.0f},  3.0f, 0.40f, 0.0f * PI, RoleId::Goalkeeper },
        { {-30.0f, -22.0f},  8.0f, 0.50f, 0.2f * PI, RoleId::FullBack },
        { {-32.0f,  -8.0f},  7.0f, 0.60f, 0.4f * PI, RoleId::CenterBack },
        { {-32.0f,   8.0f},  7.0f, 0.60f, 0.6f * PI, RoleId::CenterBack },
        { {-30.0f,  22.0f},  8.0f, 0.50f, 0.8f * PI, RoleId::FullBack },
        { {-12.0f, -20.0f},  9.0f, 0.70f, 1.0f * PI, RoleId::Winger },
        { {-14.0f,  -6.0f}, 10.0f, 0.65f, 1.2f * PI, RoleId::Midfielder },
        { {-14.0f,   6.0f}, 10.0f, 0.65f, 1.4f * PI, RoleId::Midfielder },
        { {-12.0f,  20.0f},  9.0f, 0.70f, 1.6f * PI, RoleId::Winger },
        { {  2.0f,  -8.0f}, 11.0f, 0.80f, 1.8f * PI, RoleId::Forward },
        { {  2.0f,   8.0f}, 11.0f, 0.80f, 0.1f * PI, RoleId::Forward },

        { { 48.0f,   0.0f},  3.0f, 0.40f, 1.0f * PI, RoleId::Goalkeeper },
        { { 30.0f, -22.0f},  8.0f, 0.50f, 1.2f * PI, RoleId::FullBack },
        { { 32.0f,  -8.0f},  7.0f, 0.60f, 1.4f * PI, RoleId::CenterBack },
        { { 32.0f,   8.0f},  7.0f, 0.60f, 1.6f * PI, RoleId::CenterBack },
        { { 30.0f,  22.0f},  8.0f, 0.50f, 1.8f * PI, RoleId::FullBack },
        { { 12.0f, -20.0f},  9.0f, 0.70f, 0.0f * PI, RoleId::Winger },
        { { 14.0f,  -6.0f}, 10.0f, 0.65f, 0.2f * PI, RoleId::Midfielder },
        { { 14.0f,   6.0f}, 10.0f, 0.65f, 0.4f * PI, RoleId::Midfielder },
        { { 12.0f,  20.0f},  9.0f, 0.70f, 0.6f * PI, RoleId::Winger },
        { { -2.0f,  -8.0f}, 11.0f, 0.80f, 0.8f * PI, RoleId::Forward },
        { { -2.0f,   8.0f}, 11.0f, 0.80f, 1.0f * PI, RoleId::Forward }
    }};

    for (std::size_t i = 0; i < 22; ++i) {
        auto& p = state.players[i];
        p.slot_index = static_cast<uint8_t>(i);
        p.player_id = static_cast<uint32_t>(100 + i);
        p.team_id = (i < 11) ? 0 : 1;
        p.role = orbits[i].role;
        p.stamina_pct = 1.0f;
        p.attrs.pace = static_cast<uint8_t>(12 + (i % 6));
        p.attrs.acceleration = static_cast<uint8_t>(12 + ((i + 2) % 6));
        p.attrs.stamina = 15;
        p.attrs.decisions = 12;

        const auto& orb = orbits[i];
        p.position = orb.center + Vec2{orb.radius * fm::math::cos(orb.phase), orb.radius * fm::math::sin(orb.phase)};
        p.velocity = Vec2{0.0f, 0.0f};
        p.facing_rad = orb.phase + 0.5f * PI;
        while (p.facing_rad > PI) p.facing_rad -= 2.0f * PI;
        while (p.facing_rad < -PI) p.facing_rad += 2.0f * PI;
        p.move_target = p.position;
    }

    for (uint32_t t = 0; t < ticks; ++t) {
        float time_sec = static_cast<float>(t) * Pitch::DT;

        if (t == 180) {
            state.ball.position.z = 0.0f;
            state.ball.velocity = Vec3{-15.0f, -6.0f, 6.0f};
        } else if (t == 380) {
            state.ball.position.z = 0.0f;
            state.ball.velocity = Vec3{12.0f, -12.0f, 7.0f};
        } else if (t == 580) {
            state.ball.position.z = 0.0f;
            state.ball.velocity = Vec3{-14.0f, 12.0f, 6.5f};
        } else if (t == 780) {
            state.ball.position.z = 0.0f;
            state.ball.velocity = Vec3{12.0f, -6.0f, 6.5f};
        }

        BallPhysics::step(state.ball, Pitch::DT);

        for (std::size_t i = 0; i < 22; ++i) {
            auto& p = state.players[i];
            const auto& orb = orbits[i];
            float angle = orb.phase + orb.speed * time_sec;
            p.move_target = orb.center + Vec2{orb.radius * fm::math::cos(angle), orb.radius * fm::math::sin(angle)};
            PlayerKinematics::step(p, p.move_target, Pitch::DT);
            p.stamina_pct = std::max(0.70f, 1.0f - (0.15f * (static_cast<float>(t) / static_cast<float>(ticks))));
        }

        state.tick++;
        recording.add_frame(FrameSnapshot::from_state(state), state);
    }
}

} // namespace fm
