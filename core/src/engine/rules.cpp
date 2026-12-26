#include "fm/engine/rules.hpp"
#include "fm/engine/pitch.hpp"
#include "fm/ai/execution.hpp"
#include "fm/ai/tactical_anchors.hpp"
#include "fm/math/det_math.hpp"
#include <algorithm>
#include <array>

namespace fm {

namespace {

constexpr float OFFSIDE_EPSILON_M = 0.05f;
constexpr float FK_SHOOT_MIN_DIST_M = 16.5f;
constexpr float FK_SHOOT_MAX_DIST_M = 31.0f;
constexpr float FK_SHOOT_MAX_ABS_Y_M = 20.0f;

int8_t select_nearest_outfield_taker(const MatchState& state, uint8_t team_id, const Vec2& spot) {
    const int8_t start = (team_id == 0) ? 0 : 11;
    const uint8_t team_gk = state.gk_slot(team_id);
    int8_t best_slot = -1;
    float best_dist_sq = 1e9f;

    for (int8_t i = start; i < start + 11; ++i) {
        const auto& p = state.players[static_cast<std::size_t>(i)];
        if (p.sent_off || i == static_cast<int8_t>(team_gk)) continue;
        const float d2 = (p.position - spot).length_sq();
        if (d2 < best_dist_sq) {
            best_dist_sq = d2;
            best_slot = i;
        }
    }
    if (best_slot >= 0) {
        return best_slot;
    }
    return static_cast<int8_t>(team_gk);
}

int8_t select_penalty_taker(const MatchState& state, uint8_t team_id) {
    const int8_t start = (team_id == 0) ? 0 : 11;
    const uint8_t team_gk = state.gk_slot(team_id);
    int8_t best_slot = -1;
    uint8_t best_shoot = 0;

    for (int8_t i = start; i < start + 11; ++i) {
        const auto& p = state.players[static_cast<std::size_t>(i)];
        if (p.sent_off || i == static_cast<int8_t>(team_gk)) continue;
        if (best_slot < 0 || p.attrs.shooting > best_shoot) {
            best_shoot = p.attrs.shooting;
            best_slot = i;
        }
    }
    return (best_slot >= 0) ? best_slot : static_cast<int8_t>(team_gk);
}

int8_t select_free_kick_taker(const MatchState& state, uint8_t team_id, const Vec2& spot) {
    const Vec2 goal_pos{Pitch::target_goal_x(team_id, state.half), 0.0f};
    const float dist_to_goal = (goal_pos - spot).length();
    if (dist_to_goal >= FK_SHOOT_MIN_DIST_M && dist_to_goal <= FK_SHOOT_MAX_DIST_M &&
        fm::math::fabs(spot.y) <= FK_SHOOT_MAX_ABS_Y_M) {
        const int8_t start = (team_id == 0) ? 0 : 11;
        const uint8_t team_gk = state.gk_slot(team_id);
        int8_t best_slot = -1;
        float best_score = -1e9f;
        for (int8_t i = start; i < start + 11; ++i) {
            const auto& p = state.players[static_cast<std::size_t>(i)];
            if (p.sent_off || i == static_cast<int8_t>(team_gk)) continue;
            const float d = (p.position - spot).length();
            if (d > 22.0f) continue;
            const float score = static_cast<float>(p.attrs.shooting) * 1.5f - d * 0.25f;
            if (score > best_score) {
                best_score = score;
                best_slot = i;
            }
        }
        if (best_slot >= 0) {
            return best_slot;
        }
    }
    return select_nearest_outfield_taker(state, team_id, spot);
}

int8_t select_emergency_gk(const MatchState& state, uint8_t team_id, uint8_t dismissed_slot) {
    static constexpr std::array<RoleId, 5> ROLE_ORDER = {
        RoleId::Forward, RoleId::Winger, RoleId::Midfielder, RoleId::FullBack, RoleId::CenterBack
    };
    const int8_t start = (team_id == 0) ? 0 : 11;
    for (RoleId wanted : ROLE_ORDER) {
        for (int8_t i = start; i < start + 11; ++i) {
            if (static_cast<uint8_t>(i) == dismissed_slot) continue;
            const auto& p = state.players[static_cast<std::size_t>(i)];
            if (!p.sent_off && p.role == wanted) {
                return i;
            }
        }
    }
    for (int8_t i = start; i < start + 11; ++i) {
        if (static_cast<uint8_t>(i) == dismissed_slot) continue;
        if (!state.players[static_cast<std::size_t>(i)].sent_off) {
            return i;
        }
    }
    return static_cast<int8_t>(dismissed_slot);
}

} // namespace

float MatchRules::second_last_opponent_att_x(const MatchState& state, uint8_t attacking_team) {
    const float attack_dir = Pitch::attack_direction(attacking_team, state.half);
    const int8_t opp_start = (attacking_team == 0) ? 11 : 0;
    float top1 = -Pitch::HALF_LENGTH - 5.0f;
    float top2 = -Pitch::HALF_LENGTH - 5.0f;

    for (int8_t o = opp_start; o < opp_start + 11; ++o) {
        const auto& opp = state.players[static_cast<std::size_t>(o)];
        if (opp.sent_off) continue;
        const float ox = opp.position.x * attack_dir;
        if (ox >= top1) {
            top2 = top1;
            top1 = ox;
        } else if (ox > top2) {
            top2 = ox;
        }
    }
    return top2;
}

void MatchRules::clear_offside_snapshot(MatchState& state) {
    state.offside_snapshot = OffsideSnapshot{};
}

void MatchRules::capture_offside_snapshot(MatchState& state, uint8_t attacking_team, int8_t passer_slot) {
    OffsideSnapshot snap{};
    snap.active = true;
    snap.attacking_team = static_cast<int8_t>(attacking_team);
    snap.passer_slot = passer_slot;
    snap.ball_x_at_kick = state.ball.position.x;

    const float attack_dir = Pitch::attack_direction(attacking_team, state.half);
    const float ball_att = state.ball.position.x * attack_dir;
    const float second_last_opp = second_last_opponent_att_x(state, attacking_team);
    const float offside_line_att = std::max(0.0f, std::max(ball_att, second_last_opp));

    const int8_t mate_start = (attacking_team == 0) ? 0 : 11;
    bool any_flagged = false;
    for (int8_t m = mate_start; m < mate_start + 11; ++m) {
        if (m == passer_slot) continue;
        const auto& mate = state.players[static_cast<std::size_t>(m)];
        if (mate.sent_off) continue;
        const float mate_att = mate.position.x * attack_dir;
        if (mate_att > offside_line_att + OFFSIDE_EPSILON_M) {
            snap.flagged[static_cast<std::size_t>(m)] = true;
            any_flagged = true;
        }
    }

    if (any_flagged) {
        state.offside_snapshot = snap;
    } else {
        state.offside_snapshot = OffsideSnapshot{};
    }
}

void MatchRules::call_offside(MatchState& state, uint8_t offender_slot, std::vector<MatchEvent>& events) {
    if (offender_slot >= state.players.size()) return;
    const auto& offender = state.players[offender_slot];
    const uint8_t defending_team = static_cast<uint8_t>(1 - offender.team_id);

    const Vec2 spot{
        std::clamp(offender.position.x, -Pitch::HALF_LENGTH + 1.5f, Pitch::HALF_LENGTH - 1.5f),
        std::clamp(offender.position.y, -Pitch::HALF_WIDTH + 1.5f, Pitch::HALF_WIDTH - 1.5f)
    };

    MatchEvent off_evt{};
    off_evt.tick = state.tick;
    off_evt.type = EventType::Offside;
    off_evt.primary_slot = static_cast<int8_t>(offender_slot);
    off_evt.secondary_slot = state.offside_snapshot.passer_slot;
    off_evt.location = spot;
    events.push_back(off_evt);
    add_stoppage_ticks(state, 40u);

    state.play_state = PlayState::OffsideRestart;
    state.restart_team = static_cast<int8_t>(defending_team);
    state.restart_spot = spot;
    state.restart_timer_ticks = 24;
    state.restart_taker_slot = select_nearest_outfield_taker(state, defending_team, spot);
    state.free_kick_direct = false;
    state.penalty_in_flight = false;
    state.penalty_taker_slot = -1;
    state.penalty_gk_guess = 0;

    state.ball.owner_slot = -1;
    state.ball.velocity = Vec3{0.0f, 0.0f, 0.0f};
    state.ball.spin_rad_s = Vec3{0.0f, 0.0f, 0.0f};
    state.ball.position = Vec3{spot.x, spot.y, 0.0f};
    state.ball.prev_position = state.ball.position;
    state.shot_active = false;
    state.shot_is_header = false;
    state.open_play_pass_active = false;
    state.pass_target_slot = -1;
    state.last_passer_slot = -1;
    state.last_pass_received_tick = 0;
    state.stuck_ball_ticks = 0;
    clear_offside_snapshot(state);
    evaluate_substitutions(state, false, events);
}

Vec2 MatchRules::sent_off_park_position(uint8_t slot_index) {
    const uint8_t team_id = (slot_index < 11) ? 0u : 1u;
    const float local_f = static_cast<float>(slot_index % 11);
    const float offset_x = (local_f - 5.0f) * 0.6f + ((team_id == 0u) ? -4.5f : 4.5f);
    return Vec2{offset_x, 36.2f}; // Safely behind North tunnel apron (within test_match_loop 36.5m bound)
}

void MatchRules::dismiss_player(MatchState& state, uint8_t slot_index) {
    if (slot_index >= state.players.size()) return;
    auto& p = state.players[slot_index];
    if (p.sent_off) return;

    const uint8_t team_id = p.team_id;
    p.sent_off = true;
    p.position = sent_off_park_position(slot_index);
    p.move_target = p.position;
    p.velocity = Vec2{0.0f, 0.0f};
    p.current_action = ActionType::Idle;
    p.action_cooldown_ticks = 0;
    p.tackle_cooldown_ticks = 0;
    p.ball_control_ticks = 0;
    p.carry_commit_ticks = 0;
    p.shield_hold_ticks = 0;
    p.action_target_slot = -1;

    if (state.ball.owner_slot == static_cast<int8_t>(slot_index)) {
        state.ball.owner_slot = -1;
    }
    if (state.pass_target_slot == static_cast<int8_t>(slot_index)) {
        state.pass_target_slot = -1;
    }
    if (state.last_passer_slot == static_cast<int8_t>(slot_index)) {
        state.last_passer_slot = -1;
        state.last_pass_received_tick = 0;
    }

    // Ensure a team never plays with an unintentionally empty goal when GK is dismissed
    if (slot_index == state.gk_slot(team_id)) {
        const int8_t replacement = select_emergency_gk(state, team_id, slot_index);
        if (replacement >= 0 && static_cast<uint8_t>(replacement) != slot_index) {
            if (team_id == 0) {
                state.home_gk_slot = static_cast<uint8_t>(replacement);
            } else {
                state.away_gk_slot = static_cast<uint8_t>(replacement);
            }
            state.players[static_cast<std::size_t>(replacement)].role = RoleId::Goalkeeper;
        }
    }
}

void MatchRules::award_foul(MatchState& state,
                            uint8_t fouler_slot,
                            uint8_t fouled_slot,
                            bool from_behind,
                            float rel_speed,
                            std::vector<MatchEvent>& events) {
    if (fouler_slot >= state.players.size() || fouled_slot >= state.players.size()) return;
    auto& fouler = state.players[fouler_slot];
    auto& fouled = state.players[fouled_slot];

    const Vec2 foul_spot{
        std::clamp(fouled.position.x, -Pitch::HALF_LENGTH + 1.5f, Pitch::HALF_LENGTH - 1.5f),
        std::clamp(fouled.position.y, -Pitch::HALF_WIDTH + 1.5f, Pitch::HALF_WIDTH - 1.5f)
    };
    const bool in_def_box = Pitch::is_in_own_penalty_area(fouled.position, fouler.team_id, state.half);

    MatchEvent foul_evt{};
    foul_evt.tick = state.tick;
    foul_evt.type = EventType::Foul;
    foul_evt.primary_slot = static_cast<int8_t>(fouler_slot);
    foul_evt.secondary_slot = static_cast<int8_t>(fouled_slot);
    foul_evt.location = foul_spot;
    foul_evt.xg_value = in_def_box ? 1.0f : 0.0f;
    events.push_back(foul_evt);
    add_stoppage_ticks(state, 60u);

    // Evaluate DOGSO (last-man denial of clear goal-scoring opportunity inside central ~22m channel)
    const float def_att_dir = Pitch::attack_direction(fouler.team_id, state.half);
    const float fouled_def_depth = -fouled.position.x * def_att_dir; // > 0 inside fouler's own half
    const Vec2 fouled_fwd{fm::math::cos(fouled.facing_rad), fm::math::sin(fouled.facing_rad)};
    bool is_dogso = false;
    if (fouled_def_depth > 30.0f && fm::math::fabs(fouled.position.y) < 9.5f &&
        (fouled_fwd.x * (-def_att_dir) > 0.65f)) {
        const int8_t def_start = (fouler.team_id == 0) ? 0 : 11;
        const uint8_t def_gk = state.gk_slot(fouler.team_id);
        int covering_defenders = 0;
        for (int8_t d = def_start; d < def_start + 11; ++d) {
            if (d == static_cast<int8_t>(fouler_slot) || d == static_cast<int8_t>(def_gk)) continue;
            const auto& mate = state.players[static_cast<std::size_t>(d)];
            if (mate.sent_off) continue;
            if ((-mate.position.x * def_att_dir) > fouled_def_depth - 3.5f) {
                covering_defenders++;
            }
        }
        is_dogso = (covering_defenders == 0);
    }

    // Card escalation: straight red (clear outside-box DOGSO or rare reckless rear lunge) vs yellow / 2nd yellow
    const bool high_speed = (rel_speed > 5.5f);
    const bool straight_red = (!in_def_box && is_dogso) ||
                              (from_behind && rel_speed > 6.8f && state.rng.next_float() < 0.008f);

    if (straight_red) {
        MatchEvent red_evt{};
        red_evt.tick = state.tick;
        red_evt.type = EventType::RedCard;
        red_evt.primary_slot = static_cast<int8_t>(fouler_slot);
        red_evt.secondary_slot = static_cast<int8_t>(fouled_slot);
        red_evt.location = foul_spot;
        red_evt.xg_value = 1.0f; // 1.0 = straight red
        events.push_back(red_evt);
        add_stoppage_ticks(state, 500u);
        dismiss_player(state, fouler_slot);
    } else {
        float yellow_prob = 0.042f
                          + (from_behind ? 0.082f : 0.0f)
                          + (high_speed ? 0.045f : 0.0f)
                          + 0.032f * (1.0f - fouler.attrs.norm(fouler.attrs.tackling));
        if (in_def_box && is_dogso) {
            yellow_prob = 1.0f; // Double-jeopardy rule inside penalty box -> yellow + penalty
        } else if (in_def_box && from_behind) {
            yellow_prob = std::max(yellow_prob, 0.22f);
        } else if (fouler.yellow_cards >= 1) {
            // Booked defenders play slightly more cautiously to avoid a second yellow dismissal
            yellow_prob *= from_behind ? 0.42f : 0.22f;
        }
        if (state.rng.next_float() < yellow_prob) {
            fouler.yellow_cards = static_cast<uint8_t>(fouler.yellow_cards + 1);
            MatchEvent yc_evt{};
            yc_evt.tick = state.tick;
            yc_evt.type = EventType::YellowCard;
            yc_evt.primary_slot = static_cast<int8_t>(fouler_slot);
            yc_evt.secondary_slot = static_cast<int8_t>(fouled_slot);
            yc_evt.location = foul_spot;
            yc_evt.xg_value = static_cast<float>(fouler.yellow_cards);
            events.push_back(yc_evt);
            add_stoppage_ticks(state, 180u);

            if (fouler.yellow_cards >= 2) {
                MatchEvent red_evt{};
                red_evt.tick = state.tick;
                red_evt.type = EventType::RedCard;
                red_evt.primary_slot = static_cast<int8_t>(fouler_slot);
                red_evt.secondary_slot = static_cast<int8_t>(fouled_slot);
                red_evt.location = foul_spot;
                red_evt.xg_value = 0.0f; // 0.0 = second yellow dismissal
                events.push_back(red_evt);
                add_stoppage_ticks(state, 500u);
                dismiss_player(state, fouler_slot);
            }
        }
    }

    // Transition to Penalty or Direct Free Kick
    const uint8_t att_team = fouled.team_id;
    state.restart_team = static_cast<int8_t>(att_team);
    state.ball.owner_slot = -1;
    state.ball.velocity = Vec3{0.0f, 0.0f, 0.0f};
    state.ball.spin_rad_s = Vec3{0.0f, 0.0f, 0.0f};
    state.shot_active = false;
    state.shot_is_header = false;
    state.open_play_pass_active = false;
    state.penalty_in_flight = false;
    state.penalty_gk_guess = 0;
    state.pass_target_slot = -1;
    state.last_passer_slot = -1;
    state.last_pass_received_tick = 0;
    state.stuck_ball_ticks = 0;
    clear_offside_snapshot(state);

    fouled.ball_control_ticks = 0;
    fouled.carry_commit_ticks = 0;
    fouled.shield_hold_ticks = 0;
    fouled.action_cooldown_ticks = 6;
    fouled.current_action = ActionType::Idle;

    if (in_def_box) {
        const float att_dir = Pitch::attack_direction(att_team, state.half);
        const uint8_t def_team = fouler.team_id;
        const float own_goal_x = Pitch::own_goal_x(def_team, state.half);
        const float away_dir = Pitch::attack_direction(def_team, state.half);
        const Vec2 spot{Pitch::target_goal_x(att_team, state.half) - att_dir * Pitch::PENALTY_SPOT_DIST, 0.0f};
        state.play_state = PlayState::Penalty;
        state.restart_spot = spot;
        state.restart_timer_ticks = 40;
        state.restart_taker_slot = select_penalty_taker(state, att_team);
        state.penalty_taker_slot = state.restart_taker_slot;
        state.free_kick_direct = true;
        state.ball.position = Vec3{spot.x, spot.y, 0.0f};
        state.ball.prev_position = state.ball.position;

        // Position GK on goal line, taker at short run-up, and all other 20 players outside box & 9.15m arc
        const uint8_t def_gk = state.gk_slot(def_team);
        for (std::size_t i = 0; i < 22; ++i) {
            auto& p = state.players[i];
            if (p.sent_off) continue;
            p.velocity = Vec2{0.0f, 0.0f};
            if (static_cast<int8_t>(i) == state.restart_taker_slot) {
                p.position = Vec2{spot.x - att_dir * 2.2f, 0.0f};
                p.move_target = p.position;
                p.facing_rad = (att_dir > 0.0f) ? 0.0f : fm::math::PI;
                p.current_action = ActionType::Idle;
                continue;
            }
            if (i == def_gk) {
                p.position = Vec2{own_goal_x + away_dir * 0.25f, 0.0f};
                p.move_target = p.position;
                p.facing_rad = (away_dir > 0.0f) ? 0.0f : fm::math::PI;
                p.current_action = ActionType::Idle;
                continue;
            }
            Vec2 out = p.position;
            const float dist_line = (out.x - own_goal_x) * away_dir;
            if (dist_line < Pitch::PENALTY_AREA_LENGTH + 0.70f &&
                fm::math::fabs(out.y) <= Pitch::HALF_PENALTY_AREA_WIDTH + 0.70f) {
                out.x = own_goal_x + away_dir * (Pitch::PENALTY_AREA_LENGTH + 0.85f);
            }
            constexpr float ARC_MIN_R = Pitch::CENTER_CIRCLE_RADIUS + 0.70f;
            const Vec2 rel = out - spot;
            if (rel.length_sq() < ARC_MIN_R * ARC_MIN_R) {
                const float dy_c = std::clamp(rel.y, -ARC_MIN_R, ARC_MIN_R);
                const float dx_min = std::sqrt(std::max(0.0f, ARC_MIN_R * ARC_MIN_R - dy_c * dy_c));
                out.x = spot.x + away_dir * std::max(dx_min + 0.20f, (Pitch::PENALTY_AREA_LENGTH - Pitch::PENALTY_SPOT_DIST) + 0.85f);
            }
            out.x = std::clamp(out.x, -Pitch::HALF_LENGTH + 1.5f, Pitch::HALF_LENGTH - 1.5f);
            out.y = std::clamp(out.y, -Pitch::HALF_WIDTH + 1.5f, Pitch::HALF_WIDTH - 1.5f);
            p.position = out;
            p.move_target = out;
            p.facing_rad = fm::math::atan2(spot.y - out.y, spot.x - out.x);
            p.current_action = ActionType::Idle;
        }

        MatchEvent pen_evt{};
        pen_evt.tick = state.tick;
        pen_evt.type = EventType::PenaltyAwarded;
        pen_evt.primary_slot = state.restart_taker_slot;
        pen_evt.secondary_slot = static_cast<int8_t>(fouled_slot);
        pen_evt.location = spot;
        pen_evt.xg_value = 0.76f;
        events.push_back(pen_evt);
        add_stoppage_ticks(state, 500u);
    } else {
        state.play_state = PlayState::FreeKick;
        state.restart_spot = foul_spot;
        state.restart_timer_ticks = 30;
        state.restart_taker_slot = select_free_kick_taker(state, att_team, foul_spot);
        state.penalty_taker_slot = -1;
        state.free_kick_direct = true;
        state.ball.position = Vec3{foul_spot.x, foul_spot.y, 0.0f};
        state.ball.prev_position = state.ball.position;

        MatchEvent fk_evt{};
        fk_evt.tick = state.tick;
        fk_evt.type = EventType::FreeKick;
        fk_evt.primary_slot = state.restart_taker_slot;
        fk_evt.secondary_slot = static_cast<int8_t>(fouled_slot);
        fk_evt.location = foul_spot;
        events.push_back(fk_evt);
        evaluate_substitutions(state, false, events);
    }
}

void MatchRules::add_stoppage_ticks(MatchState& state, uint32_t ticks) noexcept {
    if (ticks == 0u) return;
    if (state.half == 1) {
        state.stoppage_accum_half1 = std::min(Pitch::MAX_STOPPAGE_TICKS_HALF1, state.stoppage_accum_half1 + ticks);
    } else {
        state.stoppage_accum_half2 = std::min(Pitch::MAX_STOPPAGE_TICKS_HALF2, state.stoppage_accum_half2 + ticks);
    }
}

bool MatchRules::perform_substitution(MatchState& state,
                                      uint8_t team_id,
                                      uint8_t outgoing_slot,
                                      uint8_t bench_index,
                                      bool is_halftime,
                                      std::vector<MatchEvent>& events) {
    if (team_id > 1 || outgoing_slot >= state.players.size() || bench_index >= 7) {
        return false;
    }
    auto& team_subs = state.subs[team_id];
    auto& out = state.players[outgoing_slot];
    auto& bench_p = team_subs.bench[bench_index];

    if (out.team_id != team_id || out.sent_off || bench_p.used || bench_p.player_id == 0u) {
        return false;
    }
    if (out.player_id >= 200u && out.player_id < 214u) {
        return false;
    }
    if (team_subs.subs_used >= 5u) {
        return false;
    }
    if (!is_halftime && !team_subs.in_stoppage_window && team_subs.windows_used >= 3u) {
        return false;
    }

    const bool is_active_gk = (outgoing_slot == state.gk_slot(team_id));
    if (is_active_gk && bench_p.role != RoleId::Goalkeeper) {
        return false;
    }

    // Preserve slot_index 0..21 so FrameSnapshot remains exactly 93 floats
    out.player_id = bench_p.player_id;
    out.attrs = bench_p.attrs;
    out.stamina_pct = 1.0f;
    out.yellow_cards = 0;
    out.ball_control_ticks = 0;
    out.carry_commit_ticks = 0;
    out.shield_hold_ticks = 0;
    out.action_cooldown_ticks = 0;
    out.tackle_cooldown_ticks = 0;
    bench_p.used = true;

    team_subs.subs_used = static_cast<uint8_t>(team_subs.subs_used + 1u);
    if (!is_halftime) {
        if (!team_subs.in_stoppage_window) {
            team_subs.windows_used = static_cast<uint8_t>(team_subs.windows_used + 1u);
            team_subs.in_stoppage_window = true;
        }
        add_stoppage_ticks(state, 400u); // 20s stoppage per substitution
    }

    MatchEvent sub_evt{};
    sub_evt.tick = state.tick;
    sub_evt.type = EventType::Substitution;
    sub_evt.primary_slot = static_cast<int8_t>(outgoing_slot);
    sub_evt.secondary_slot = static_cast<int8_t>(bench_index);
    sub_evt.location = out.position;
    sub_evt.xg_value = is_active_gk ? 1.0f : 0.0f;
    events.push_back(sub_evt);
    return true;
}

void MatchRules::evaluate_substitutions(MatchState& state,
                                        bool is_halftime,
                                        std::vector<MatchEvent>& events) {
    const float match_min = (state.half == 1)
        ? (static_cast<float>(state.tick) / 1200.0f)
        : (45.0f + static_cast<float>(state.tick > state.half1_end_tick ? (state.tick - state.half1_end_tick) : 0u) / 1200.0f);

    auto find_bench_for_role = [&](uint8_t team_id, RoleId wanted, bool strict) -> int {
        const auto& bench = state.subs[team_id].bench;
        for (int b = 0; b < 7; ++b) {
            if (!bench[static_cast<std::size_t>(b)].used &&
                bench[static_cast<std::size_t>(b)].player_id != 0u &&
                bench[static_cast<std::size_t>(b)].role == wanted) {
                return b;
            }
        }
        if (strict || wanted == RoleId::Goalkeeper) {
            return -1;
        }
        for (int b = 1; b < 7; ++b) {
            const auto& bp = bench[static_cast<std::size_t>(b)];
            if (!bp.used && bp.player_id != 0u && bp.role != RoleId::Goalkeeper) {
                return b;
            }
        }
        return -1;
    };

    for (uint8_t team_id = 0; team_id < 2; ++team_id) {
        auto& team_subs = state.subs[team_id];
        if (team_subs.bench[0].player_id == 0u) continue;
        if (team_subs.subs_used >= 5u) continue;
        if (!is_halftime && !team_subs.in_stoppage_window && team_subs.windows_used >= 3u) continue;

        const uint8_t start = (team_id == 0) ? 0u : 11u;
        const uint8_t active_gk = state.gk_slot(team_id);
        const uint8_t orig_gk = (team_id == 0) ? 0u : 11u;

        // 1. Emergency GK swap when original GK was dismissed and an outfielder is covering goal
        if (active_gk != orig_gk && !state.players[active_gk].sent_off &&
            !team_subs.bench[0].used && team_subs.bench[0].role == RoleId::Goalkeeper &&
            state.players[active_gk].player_id < 200u) {
            perform_substitution(state, team_id, active_gk, 0, is_halftime, events);
            if (team_subs.subs_used >= 5u) continue;
        }

        const int my_score = (team_id == 0) ? state.score_home : state.score_away;
        const int opp_score = (team_id == 0) ? state.score_away : state.score_home;
        const bool chasing = (my_score < opp_score);

        // 2. Halftime caution/tactical change (does NOT consume a non-halftime window)
        if (is_halftime) {
            bool did_ht = false;
            for (uint8_t i = start; i < static_cast<uint8_t>(start + 11u) && !did_ht; ++i) {
                const auto& p = state.players[i];
                if (p.sent_off || i == active_gk || (p.player_id >= 200u && p.player_id < 214u)) continue;
                if (p.yellow_cards >= 1 && (p.role == RoleId::CenterBack || p.role == RoleId::FullBack)) {
                    const int b = find_bench_for_role(team_id, p.role, true);
                    if (b >= 0) {
                        did_ht = perform_substitution(state, team_id, i, static_cast<uint8_t>(b), true, events);
                    }
                }
            }
            if (!did_ht && (opp_score - my_score >= 2)) {
                int tired_att = -1;
                float min_stam = 1.1f;
                for (uint8_t i = start; i < static_cast<uint8_t>(start + 11u); ++i) {
                    const auto& p = state.players[i];
                    if (p.sent_off || i == active_gk || (p.player_id >= 200u && p.player_id < 214u)) continue;
                    if (p.role == RoleId::Forward || p.role == RoleId::Winger) {
                        if (p.stamina_pct < min_stam) {
                            min_stam = p.stamina_pct;
                            tired_att = i;
                        }
                    }
                }
                if (tired_att >= 0) {
                    const int b = find_bench_for_role(team_id, state.players[static_cast<std::size_t>(tired_att)].role, false);
                    if (b >= 0) {
                        perform_substitution(state, team_id, static_cast<uint8_t>(tired_att), static_cast<uint8_t>(b), true, events);
                    }
                }
            }
            continue;
        }

        // 3. Second-half staged fatigue / caution / chasing windows (max 5 subs, max 3 non-HT windows)
        if (state.half != 2 || match_min < 55.0f) continue;

        uint8_t target_subs = 0u;
        if (match_min >= 82.0f) {
            target_subs = 5u;
        } else if (match_min >= 74.0f) {
            target_subs = 4u;
        } else if (match_min >= 66.0f) {
            target_subs = chasing ? 3u : 2u;
        } else if (match_min >= 56.0f) {
            target_subs = 1u;
        }
        if (team_subs.subs_used >= target_subs) continue;

        int max_this_stop = (match_min >= 69.0f || team_subs.windows_used >= 2u) ? 2 : 1;
        for (int s = 0; s < max_this_stop && team_subs.subs_used < std::min<uint8_t>(target_subs, 5u); ++s) {
            int chosen_out = -1;
            int chosen_bench = -1;

            for (uint8_t i = start; i < static_cast<uint8_t>(start + 11u); ++i) {
                if (static_cast<int8_t>(i) == state.restart_taker_slot) continue;
                const auto& p = state.players[i];
                if (p.sent_off || i == active_gk || (p.player_id >= 200u && p.player_id < 214u)) continue;
                if (p.yellow_cards >= 1 && (p.role == RoleId::CenterBack || p.role == RoleId::FullBack)) {
                    const int b = find_bench_for_role(team_id, p.role, true);
                    if (b >= 0) {
                        chosen_out = i;
                        chosen_bench = b;
                        break;
                    }
                }
            }

            if (chosen_out < 0 && chasing) {
                float min_stam = 0.96f;
                for (uint8_t i = start; i < static_cast<uint8_t>(start + 11u); ++i) {
                    if (static_cast<int8_t>(i) == state.restart_taker_slot) continue;
                    const auto& p = state.players[i];
                    if (p.sent_off || i == active_gk || (p.player_id >= 200u && p.player_id < 214u)) continue;
                    if ((p.role == RoleId::Forward || p.role == RoleId::Winger || p.role == RoleId::Midfielder) &&
                        p.stamina_pct < min_stam) {
                        const int b = find_bench_for_role(team_id, p.role, false);
                        if (b >= 0) {
                            min_stam = p.stamina_pct;
                            chosen_out = i;
                            chosen_bench = b;
                        }
                    }
                }
            }

            if (chosen_out < 0) {
                const float fatigue_thresh = (match_min >= 74.0f) ? 0.94f : 0.90f;
                float min_stam = fatigue_thresh;
                for (uint8_t i = start; i < static_cast<uint8_t>(start + 11u); ++i) {
                    if (static_cast<int8_t>(i) == state.restart_taker_slot) continue;
                    const auto& p = state.players[i];
                    if (p.sent_off || i == active_gk || (p.player_id >= 200u && p.player_id < 214u)) continue;
                    if (p.stamina_pct < min_stam) {
                        const int b = find_bench_for_role(team_id, p.role, false);
                        if (b >= 0) {
                            min_stam = p.stamina_pct;
                            chosen_out = i;
                            chosen_bench = b;
                        }
                    }
                }
            }

            if (chosen_out < 0 || chosen_bench < 0) break;
            if (!perform_substitution(state, team_id, static_cast<uint8_t>(chosen_out), static_cast<uint8_t>(chosen_bench), false, events)) {
                break;
            }
        }
    }
}

void MatchRules::setup_kickoff(MatchState& state, uint8_t kicking_team) {
    state.play_state = PlayState::Kickoff;
    state.kickoff_team = kicking_team;
    state.restart_team = static_cast<int8_t>(kicking_team);
    state.restart_spot = Vec2{0.0f, 0.0f};
    state.restart_timer_ticks = 12; // 0.6s setup pause

    state.ball.position = Vec3{0.0f, 0.0f, 0.0f};
    state.ball.prev_position = state.ball.position;
    state.ball.velocity = Vec3{0.0f, 0.0f, 0.0f};
    state.ball.spin_rad_s = Vec3{0.0f, 0.0f, 0.0f};
    state.ball.owner_slot = -1;
    state.ball.claim_lock_ticks = 0;
    state.shot_active = false;
    state.shot_is_header = false;
    state.open_play_pass_active = false;
    state.penalty_in_flight = false;
    state.penalty_taker_slot = -1;
    state.penalty_gk_guess = 0;
    state.free_kick_direct = true;
    state.shot_fired_tick = 0;
    state.shot_gk_start_pos = Vec2{0.0f, 0.0f};
    state.pass_target_slot = -1;
    state.last_passer_slot = -1;
    state.last_pass_received_tick = 0;
    state.last_possessing_team = -1;
    state.possession_change_tick = 0;
    state.stuck_ball_ticks = 0;
    clear_offside_snapshot(state);

    const int8_t team_start = (kicking_team == 0) ? 0 : 11;
    const uint8_t team_gk = state.gk_slot(kicking_team);
    int8_t taker_slot = -1;
    for (int8_t i = team_start; i < team_start + 11; ++i) {
        if (i == static_cast<int8_t>(team_gk)) continue;
        const auto& p = state.players[static_cast<std::size_t>(i)];
        if (!p.sent_off && p.role == RoleId::Forward) {
            taker_slot = i;
            break;
        }
    }
    if (taker_slot < 0) {
        taker_slot = select_nearest_outfield_taker(state, kicking_team, Vec2{0.0f, 0.0f});
    }
    state.restart_taker_slot = taker_slot;

    for (std::size_t i = 0; i < 22; ++i) {
        auto& p = state.players[i];
        if (p.sent_off) {
            p.position = sent_off_park_position(static_cast<uint8_t>(i));
            p.move_target = p.position;
            p.velocity = Vec2{0.0f, 0.0f};
            p.current_action = ActionType::Idle;
            continue;
        }

        const auto& tactics = (p.team_id == 0) ? state.home_tactics : state.away_tactics;
        float attack_dir = Pitch::attack_direction(p.team_id, state.half);

        Vec2 anchor = AI::compute_dynamic_anchor(
            tactics, p.slot_index, Vec2{0.0f, 0.0f}, p.team_id == kicking_team, attack_dir, p.role);
        anchor = AI::adjust_anchor_for_dismissals(anchor, state, p.team_id, p.role, p.team_id == kicking_team, attack_dir);

        // Keep every player in their own half
        if (anchor.x * attack_dir > -2.5f) {
            anchor.x = -2.5f * attack_dir;
        }
        // Keep players outside the 9.15m center circle
        if (anchor.length() < Pitch::CENTER_CIRCLE_RADIUS + 0.6f) {
            anchor.x = -10.2f * attack_dir;
        }

        p.position = anchor;
        p.velocity = Vec2{0.0f, 0.0f};
        p.move_target = anchor;
        p.facing_rad = (attack_dir > 0.0f) ? 0.0f : 3.14159265f;
        p.current_action = ActionType::Idle;
        p.action_cooldown_ticks = 0;
        p.ball_control_ticks = 0;
        p.carry_commit_ticks = 0;
        p.shield_hold_ticks = 0;
        p.action_target_slot = -1;
    }

    // Place kickoff taker beside center spot on own side
    auto& taker = state.players[static_cast<std::size_t>(taker_slot)];
    float taker_dir = Pitch::attack_direction(taker.team_id, state.half);
    taker.position = Vec2{-taker_dir * 0.45f, 0.0f};
    taker.move_target = taker.position;
    taker.facing_rad = (taker_dir > 0.0f) ? 3.14159265f : 0.0f; // Faces own midfield for safe kickoff pass
}

void MatchRules::execute_restart(MatchState& state, std::vector<MatchEvent>& events) {
    const PlayState prev_state = state.play_state;
    const uint8_t restart_team = (state.restart_team == 1) ? 1 : 0;
    const float attack_dir = Pitch::attack_direction(restart_team, state.half);

    int8_t taker_slot = state.restart_taker_slot;
    const int8_t min_slot = (restart_team == 0) ? 0 : 11;
    const int8_t max_slot = (restart_team == 0) ? 10 : 21;
    if (taker_slot < min_slot || taker_slot > max_slot ||
        state.players[static_cast<std::size_t>(taker_slot)].sent_off) {
        taker_slot = (prev_state == PlayState::Penalty)
            ? select_penalty_taker(state, restart_team)
            : select_nearest_outfield_taker(state, restart_team, state.restart_spot);
    }

    auto& taker = state.players[static_cast<std::size_t>(taker_slot)];
    const Vec2 ball_2d{state.ball.position.x, state.ball.position.y};

    // Snap taker into kicking range if still arriving
    if ((taker.position - ball_2d).length() > 1.2f) {
        Vec2 offset = (Vec2{0.0f, 0.0f} - ball_2d).normalized() * 0.45f;
        taker.position = ball_2d - offset;
        taker.velocity = Vec2{0.0f, 0.0f};
    }

    // Stage 5C: Penalty kick execution
    if (prev_state == PlayState::Penalty) {
        AI::execute_set_piece_shot(state, static_cast<uint8_t>(taker_slot), true, events);
        MatchEvent rel_evt{};
        rel_evt.tick = state.tick;
        rel_evt.type = EventType::RestartRelease;
        rel_evt.primary_slot = taker_slot;
        rel_evt.secondary_slot = -1;
        rel_evt.location = ball_2d;
        rel_evt.xg_value = 2.0f; // Shot restart marker (avoids redundant pass animation)
        events.push_back(rel_evt);
        state.play_state = PlayState::OpenPlay;
        state.restart_taker_slot = -1;
        return;
    }

    // Stage 5C: Direct free kick in shooting range -> curled shot weighted by shooter quality
    if (prev_state == PlayState::FreeKick && state.free_kick_direct) {
        const Vec2 target_goal{Pitch::target_goal_x(restart_team, state.half), 0.0f};
        const float dist_to_goal = (target_goal - ball_2d).length();
        if (dist_to_goal >= FK_SHOOT_MIN_DIST_M && dist_to_goal <= FK_SHOOT_MAX_DIST_M &&
            fm::math::fabs(ball_2d.y) <= FK_SHOOT_MAX_ABS_Y_M) {
            const float shoot_norm = taker.attrs.norm(taker.attrs.shooting);
            const float p_direct = (dist_to_goal < 25.0f && fm::math::fabs(ball_2d.y) < 14.0f)
                ? (0.50f + 0.25f * shoot_norm)
                : (0.20f + 0.25f * shoot_norm);
            if (state.rng.next_float() < p_direct) {
                AI::execute_set_piece_shot(state, static_cast<uint8_t>(taker_slot), false, events);
                MatchEvent rel_evt{};
                rel_evt.tick = state.tick;
                rel_evt.type = EventType::RestartRelease;
                rel_evt.primary_slot = taker_slot;
                rel_evt.secondary_slot = -1;
                rel_evt.location = ball_2d;
                rel_evt.xg_value = 2.0f;
                events.push_back(rel_evt);
                state.play_state = PlayState::OpenPlay;
                state.restart_taker_slot = -1;
                return;
            }
        }
    }

    // Select best open teammate inside safe pitch interior
    int8_t best_target = -1;
    float best_score = -1e9f;
    const bool long_goal_kick = (prev_state == PlayState::GoalKick) && (state.rng.next_float() < 0.94f);

    for (int8_t i = min_slot; i <= max_slot; ++i) {
        if (i == taker_slot) continue;
        const auto& mate = state.players[static_cast<std::size_t>(i)];
        if (mate.sent_off) continue;

        // Avoid passing back to GK on throw-in / corner / goal kick / attacking free kick
        if (prev_state != PlayState::Kickoff && prev_state != PlayState::OffsideRestart &&
            mate.role == RoleId::Goalkeeper) continue;

        const float min_target_dist = (prev_state == PlayState::ThrowIn)
            ? 2.5f
            : ((prev_state == PlayState::Corner) ? 3.5f : 4.0f);
        float d = (mate.position - ball_2d).length();
        if (d < min_target_dist || d > 45.0f) continue;

        // Check nearest opponent to candidate receiver AND passing lane clearance
        float min_opp = 1e9f;
        float min_lane = 1e9f;
        int8_t opp_start = (restart_team == 0) ? 11 : 0;
        const Vec2 seg = mate.position - ball_2d;
        const float seg_len_sq = std::max(seg.length_sq(), 1e-4f);
        for (int8_t o = opp_start; o < opp_start + 11; ++o) {
            const auto& opp = state.players[static_cast<std::size_t>(o)];
            if (opp.sent_off) continue;
            const Vec2& op = opp.position;
            float od = (op - mate.position).length();
            if (od < min_opp) min_opp = od;
            float proj = std::clamp((op - ball_2d).dot(seg) / seg_len_sq, 0.0f, 1.0f);
            float ld = (op - (ball_2d + seg * proj)).length();
            if (ld < min_lane) min_lane = ld;
        }

        float score = min_opp * 2.0f + std::min(min_lane, 6.0f) * 2.5f - std::abs(d - 15.0f) * 0.35f;
        if (prev_state == PlayState::Kickoff) {
            if (mate.position.x * attack_dir < 0.0f) score += 20.0f;
            if (mate.role == RoleId::Midfielder) score += 8.0f;
        } else if (prev_state == PlayState::Corner) {
            if (mate.position.x * attack_dir > 30.0f && std::abs(mate.position.y) < 16.0f) {
                score += 18.0f;
            }
        } else if (prev_state == PlayState::GoalKick && long_goal_kick) {
            if (d < 26.0f) continue;
            // Contested long goal kick toward midfielders/forwards
            score = (mate.position.x - ball_2d.x) * attack_dir * 0.65f - std::abs(d - 42.0f) * 0.30f;
            if (mate.role == RoleId::Forward || mate.role == RoleId::Midfielder) score += 10.0f;
        } else {
            score += (mate.position.x - ball_2d.x) * attack_dir * 0.25f;
        }

        if (score > best_score) {
            best_score = score;
            best_target = i;
        }
    }

    Vec2 target_pos{};
    if (best_target >= 0) {
        target_pos = state.players[static_cast<std::size_t>(best_target)].position;
    } else {
        target_pos = Vec2{ball_2d.x + attack_dir * 18.0f, -ball_2d.y * 0.5f};
    }

    // Clamp target strictly inside pitch boundaries so restart never loops immediately out
    target_pos.x = std::clamp(target_pos.x, -Pitch::HALF_LENGTH + 3.0f, Pitch::HALF_LENGTH - 3.0f);
    target_pos.y = std::clamp(target_pos.y, -Pitch::HALF_WIDTH + 3.0f, Pitch::HALF_WIDTH - 3.0f);

    Vec2 dir = (target_pos - ball_2d).normalized();
    if (dir.length_sq() < 0.01f) {
        dir = Vec2{attack_dir, 0.0f};
    }

    // Modest Gaussian angular variance
    float err_rad = state.rng.next_gaussian(0.0f, 0.04f);
    float c = fm::math::cos(err_rad);
    float s = fm::math::sin(err_rad);
    Vec2 noisy_dir{dir.x * c - dir.y * s, dir.x * s + dir.y * c};

    float dist = (target_pos - ball_2d).length();
    float speed = std::clamp(11.0f + dist * 0.42f, 11.0f, 24.0f);
    float vz = 0.0f;
    Vec3 restart_spin{0.0f, 0.0f, 0.0f};
    if (prev_state == PlayState::ThrowIn) {
        vz = 1.6f;
    } else if (prev_state == PlayState::GoalKick) {
        speed = std::clamp(16.0f + dist * 0.35f, 16.0f, 26.0f);
        if (dist > 18.0f) {
            const float est_t = std::clamp(dist / std::max(speed * 0.85f, 1.0f), 0.9f, 2.3f);
            vz = std::clamp((2.20f + 0.5f * 9.81f * est_t * est_t) / est_t, 5.4f, 10.6f);
        } else {
            vz = 3.2f;
        }
    } else if (prev_state == PlayState::Corner) {
        speed = std::clamp(15.0f + dist * 0.24f, 15.0f, 23.0f);
        // Loft corner cleanly into the 1.65-2.65m aerial duel band near target box runner
        const float est_t = std::clamp(dist / std::max(speed * 0.85f, 1.0f), 0.75f, 2.2f);
        vz = std::clamp((2.15f + 0.5f * 9.81f * est_t * est_t) / est_t, 4.4f, 9.8f);
        restart_spin.z = ((ball_2d.y >= 0.0f) ? 1.0f : -1.0f) * attack_dir * 16.0f;
    } else if (prev_state == PlayState::FreeKick && dist > 18.0f) {
        vz = std::clamp(1.8f + (dist - 18.0f) * 0.16f, 1.8f, 4.2f);
    }

    // Ensure ball starts just inside the field lines on restart
    state.ball.position.x = std::clamp(state.ball.position.x, -Pitch::HALF_LENGTH + 0.25f, Pitch::HALF_LENGTH - 0.25f);
    state.ball.position.y = std::clamp(state.ball.position.y, -Pitch::HALF_WIDTH + 0.25f, Pitch::HALF_WIDTH - 0.25f);
    state.ball.position.z = (prev_state == PlayState::ThrowIn) ? 1.4f : 0.0f;
    state.ball.prev_position = state.ball.position;
    state.ball.velocity = Vec3{noisy_dir.x * speed, noisy_dir.y * speed, vz};
    state.ball.spin_rad_s = restart_spin;
    state.ball.owner_slot = -1;
    state.ball.last_touch_slot = taker_slot;
    state.ball.last_touch_team = static_cast<int8_t>(restart_team);
    state.ball.claim_lock_ticks = 4;

    taker.facing_rad = fm::math::atan2(noisy_dir.y, noisy_dir.x);
    taker.current_action = ActionType::Pass;
    taker.action_cooldown_ticks = 4;

    state.last_possessing_team = static_cast<int8_t>(restart_team);
    state.possession_change_tick = 0;
    state.shot_active = false;
    state.penalty_in_flight = false;
    state.open_play_pass_active = false;
    state.pass_target_slot = best_target;
    state.last_passer_slot = -1;
    state.last_pass_received_tick = 0;
    state.stuck_ball_ticks = 0;

    // Law 11: Offside applies on FreeKick / OffsideRestart, NOT on Kickoff / GoalKick / Corner / ThrowIn
    if (prev_state == PlayState::FreeKick || prev_state == PlayState::OffsideRestart) {
        capture_offside_snapshot(state, restart_team, taker_slot);
    } else {
        clear_offside_snapshot(state);
    }

    if (prev_state == PlayState::Kickoff) {
        MatchEvent ko_evt{};
        ko_evt.tick = state.tick;
        ko_evt.type = EventType::Kickoff;
        ko_evt.primary_slot = taker_slot;
        ko_evt.location = ball_2d;
        events.push_back(ko_evt);
    }

    MatchEvent rel_evt{};
    rel_evt.tick = state.tick;
    rel_evt.type = EventType::RestartRelease;
    rel_evt.primary_slot = taker_slot;
    rel_evt.secondary_slot = best_target;
    rel_evt.location = ball_2d;
    rel_evt.xg_value = (prev_state == PlayState::ThrowIn) ? 1.0f : 0.0f;
    events.push_back(rel_evt);

    state.play_state = PlayState::OpenPlay;
    state.restart_taker_slot = -1;
    state.subs[0].in_stoppage_window = false;
    state.subs[1].in_stoppage_window = false;
}

void MatchRules::evaluate(MatchState& state, std::vector<MatchEvent>& events) {
    // 1. Dynamic Half-time and Full-time clock boundaries with stoppage time & live-play grace
    if (state.half == 1) {
        if (!state.half1_stoppage_locked && state.tick >= Pitch::TICKS_PER_HALF) {
            const uint32_t added = (state.stoppage_accum_half1 > 0u)
                ? std::clamp(((state.stoppage_accum_half1 + 600u) / 1200u) * 1200u,
                             1200u, Pitch::MAX_STOPPAGE_TICKS_HALF1)
                : 0u;
            state.half1_end_tick = Pitch::TICKS_PER_HALF + added;
            state.stoppage_added_min_half1 = static_cast<uint8_t>(added / 1200u);
            state.half1_stoppage_locked = true;
        }
        if (state.half1_stoppage_locked && state.tick >= state.half1_end_tick) {
            const bool live_critical = state.shot_active ||
                                       state.penalty_in_flight ||
                                       state.play_state == PlayState::Penalty;
            if (!live_critical || state.tick >= state.half1_end_tick + Pitch::LIVE_PLAY_GRACE_TICKS) {
                state.half1_end_tick = state.tick;
                state.half2_end_tick = state.half1_end_tick + Pitch::TICKS_PER_HALF;
                state.play_state = PlayState::HalfTime;
                state.half = 2;
                state.ht_subs_done = false;
                state.kickoff_team = 1; // Away team kicks off 2nd half
                state.restart_timer_ticks = 40;
                state.subs[0].in_stoppage_window = false;
                state.subs[1].in_stoppage_window = false;
                state.ball.owner_slot = -1;
                state.ball.velocity = Vec3{0.0f, 0.0f, 0.0f};
                state.ball.spin_rad_s = Vec3{0.0f, 0.0f, 0.0f};
                state.ball.prev_position = state.ball.position;
                state.shot_active = false;
                state.shot_is_header = false;
                state.penalty_in_flight = false;
                state.open_play_pass_active = false;
                clear_offside_snapshot(state);

                MatchEvent evt{};
                evt.tick = state.tick;
                evt.type = EventType::HalfTime;
                events.push_back(evt);
                return;
            }
        }
    } else if (state.play_state != PlayState::FullTime) {
        const uint32_t half2_reg_end = state.half1_end_tick + Pitch::TICKS_PER_HALF;
        if (!state.half2_stoppage_locked && state.tick >= half2_reg_end) {
            const uint32_t added = (state.stoppage_accum_half2 > 0u)
                ? std::clamp(((state.stoppage_accum_half2 + 600u) / 1200u) * 1200u,
                             1200u, Pitch::MAX_STOPPAGE_TICKS_HALF2)
                : 0u;
            state.half2_end_tick = half2_reg_end + added;
            state.stoppage_added_min_half2 = static_cast<uint8_t>(added / 1200u);
            state.half2_stoppage_locked = true;
        }
        if (state.half2_stoppage_locked && state.tick >= state.half2_end_tick) {
            const bool live_critical = state.shot_active ||
                                       state.penalty_in_flight ||
                                       state.play_state == PlayState::Penalty;
            if (!live_critical || state.tick >= state.half2_end_tick + Pitch::LIVE_PLAY_GRACE_TICKS) {
                state.half2_end_tick = state.tick;
                state.play_state = PlayState::FullTime;
                state.ball.owner_slot = -1;
                state.shot_active = false;
                state.shot_is_header = false;
                state.penalty_in_flight = false;
                clear_offside_snapshot(state);

                MatchEvent evt{};
                evt.tick = state.tick;
                evt.type = EventType::FullTime;
                events.push_back(evt);
                return;
            }
        }
    } else {
        return;
    }

    // 2. Non-open-play waiting states (GoalScored, HalfTime)
    if (state.play_state == PlayState::GoalScored) {
        if (state.restart_timer_ticks > 0) {
            state.restart_timer_ticks--;
        }
        if (state.restart_timer_ticks == 0) {
            evaluate_substitutions(state, false, events);
            setup_kickoff(state, state.kickoff_team);
        }
        return;
    }

    if (state.play_state == PlayState::HalfTime) {
        if (!state.ht_subs_done) {
            state.ht_subs_done = true;
            evaluate_substitutions(state, true, events);
        }
        if (state.restart_timer_ticks > 0) {
            state.restart_timer_ticks--;
        }
        if (state.restart_timer_ticks == 0) {
            for (auto& p : state.players) {
                if (p.sent_off) continue;
                p.stamina_pct = std::min(1.0f, p.stamina_pct + 0.10f);
            }
            setup_kickoff(state, state.kickoff_team);
        }
        return;
    }

    const auto& ball = state.ball;

    // 3. Goal detection (strictly OpenPlay, evaluated at exact swept goal-line crossing)
    if (state.play_state == PlayState::OpenPlay && fm::math::fabs(ball.position.x) > Pitch::HALF_LENGTH) {
        const float goal_x = (ball.position.x > 0.0f) ? Pitch::HALF_LENGTH : -Pitch::HALF_LENGTH;
        float y_cross = ball.position.y;
        float z_cross = ball.position.z;
        const float dx = ball.position.x - ball.prev_position.x;
        if (fm::math::fabs(ball.prev_position.x) <= Pitch::HALF_LENGTH + 1e-4f && fm::math::fabs(dx) > 1e-5f) {
            const float t = std::clamp((goal_x - ball.prev_position.x) / dx, 0.0f, 1.0f);
            y_cross = ball.prev_position.y + t * (ball.position.y - ball.prev_position.y);
            z_cross = ball.prev_position.z + t * (ball.position.z - ball.prev_position.z);
        }

        if (fm::math::fabs(y_cross) < Pitch::HALF_GOAL_WIDTH && z_cross >= 0.0f && z_cross < Pitch::GOAL_HEIGHT) {
            const bool hit_pos_x_goal = (goal_x > 0.0f);
            const bool home_scored = (state.half == 1) ? hit_pos_x_goal : !hit_pos_x_goal;
            const int8_t scoring_team = home_scored ? 0 : 1;
            const bool is_own_goal = (ball.last_touch_team >= 0 && ball.last_touch_team != scoring_team);

            MatchEvent goal_evt{};
            goal_evt.tick = state.tick;
            goal_evt.type = is_own_goal ? EventType::OwnGoal : EventType::Goal;
            goal_evt.primary_slot = ball.last_touch_slot;
            goal_evt.secondary_slot = is_own_goal
                ? (state.shot_active ? state.shot_shooter_slot : int8_t{-1})
                : int8_t{-1};
            goal_evt.location = Vec2{goal_x, y_cross};
            goal_evt.xg_value = (!is_own_goal && state.shot_is_header) ? 1.0f : 0.0f;

            if (home_scored) {
                state.score_home++;
                state.kickoff_team = 1; // Conceding away team kicks off
            } else {
                state.score_away++;
                state.kickoff_team = 0; // Conceding home team kicks off
            }

            events.push_back(goal_evt);
            add_stoppage_ticks(state, 500u);
            state.play_state = PlayState::GoalScored;
            state.restart_timer_ticks = 60; // 3 seconds celebration delay
            state.ball.owner_slot = -1;
            state.shot_active = false;
            state.shot_is_header = false;
            state.penalty_in_flight = false;
            state.open_play_pass_active = false;
            clear_offside_snapshot(state);
            state.ball.spin_rad_s = Vec3{0.0f, 0.0f, 0.0f};
            state.ball.position.x = std::clamp(state.ball.position.x, -Pitch::HALF_LENGTH - 1.8f, Pitch::HALF_LENGTH + 1.8f);
            state.ball.position.y = std::clamp(state.ball.position.y, -Pitch::HALF_GOAL_WIDTH + 0.3f, Pitch::HALF_GOAL_WIDTH - 0.3f);
            state.ball.prev_position = state.ball.position;
            state.ball.velocity = state.ball.velocity * 0.25f;
            return;
        }
    }

    // 4. Out-of-bounds detection in OpenPlay
    if (state.play_state == PlayState::OpenPlay) {
        // Endline crossing (outside goal mouth or over crossbar) -> Corner or GoalKick
        if (fm::math::fabs(ball.position.x) > Pitch::HALF_LENGTH) {
            const uint8_t defending_team = ((ball.position.x > 0.0f) == (state.half == 1)) ? 1 : 0;

            MatchEvent out_evt{};
            out_evt.tick = state.tick;
            out_evt.type = EventType::OutGoalLine;
            out_evt.primary_slot = ball.last_touch_slot;
            out_evt.location = Vec2{ball.position.x, ball.position.y};
            events.push_back(out_evt);

            state.ball.owner_slot = -1;
            state.shot_active = false;
            state.shot_is_header = false;
            state.penalty_in_flight = false;
            state.open_play_pass_active = false;
            clear_offside_snapshot(state);
            state.ball.spin_rad_s = Vec3{0.0f, 0.0f, 0.0f};
            state.ball.velocity = Vec3{0.0f, 0.0f, 0.0f};

            if (ball.last_touch_team == static_cast<int8_t>(defending_team)) {
                // Corner Kick
                const uint8_t attacking_team = static_cast<uint8_t>(1 - defending_team);
                const float corner_x = (ball.position.x > 0.0f)
                    ? (Pitch::HALF_LENGTH - 0.3f)
                    : (-Pitch::HALF_LENGTH + 0.3f);
                const float corner_y = (ball.position.y >= 0.0f)
                    ? (Pitch::HALF_WIDTH - 0.3f)
                    : (-Pitch::HALF_WIDTH + 0.3f);

                state.play_state = PlayState::Corner;
                state.restart_team = static_cast<int8_t>(attacking_team);
                state.restart_spot = Vec2{corner_x, corner_y};
                state.ball.position = Vec3{corner_x, corner_y, 0.0f};
                state.ball.prev_position = state.ball.position;
                state.restart_timer_ticks = 28;
                state.restart_taker_slot = select_nearest_outfield_taker(state, attacking_team, state.restart_spot);

                MatchEvent evt{};
                evt.tick = state.tick;
                evt.type = EventType::Corner;
                evt.primary_slot = state.restart_taker_slot;
                evt.location = state.restart_spot;
                events.push_back(evt);
                add_stoppage_ticks(state, 40u);
                evaluate_substitutions(state, false, events);
            } else {
                // Goal Kick
                const float gk_x = (ball.position.x > 0.0f)
                    ? (Pitch::HALF_LENGTH - 5.5f)
                    : (-Pitch::HALF_LENGTH + 5.5f);
                const float gk_y = (ball.position.y >= 0.0f) ? 4.5f : -4.5f;

                state.play_state = PlayState::GoalKick;
                state.restart_team = static_cast<int8_t>(defending_team);
                state.restart_spot = Vec2{gk_x, gk_y};
                state.ball.position = Vec3{gk_x, gk_y, 0.0f};
                state.ball.prev_position = state.ball.position;
                state.restart_timer_ticks = 28;
                state.restart_taker_slot = static_cast<int8_t>(state.gk_slot(defending_team));

                MatchEvent evt{};
                evt.tick = state.tick;
                evt.type = EventType::GoalKick;
                evt.primary_slot = state.restart_taker_slot;
                evt.location = state.restart_spot;
                events.push_back(evt);
                evaluate_substitutions(state, false, events);
            }
            return;
        }

        // Touchline crossing -> ThrowIn
        if (fm::math::fabs(ball.position.y) > Pitch::HALF_WIDTH) {
            const uint8_t restart_team = (ball.last_touch_team == 0) ? 1 : 0;
            const float throw_x = std::clamp(ball.position.x, -Pitch::HALF_LENGTH + 1.0f, Pitch::HALF_LENGTH - 1.0f);
            const float throw_y = (ball.position.y > 0.0f) ? Pitch::HALF_WIDTH : -Pitch::HALF_WIDTH;

            MatchEvent out_evt{};
            out_evt.tick = state.tick;
            out_evt.type = EventType::OutTouchline;
            out_evt.primary_slot = ball.last_touch_slot;
            out_evt.location = Vec2{ball.position.x, ball.position.y};
            events.push_back(out_evt);

            state.play_state = PlayState::ThrowIn;
            state.restart_team = static_cast<int8_t>(restart_team);
            state.restart_spot = Vec2{throw_x, throw_y};
            state.ball.owner_slot = -1;
            state.shot_active = false;
            state.shot_is_header = false;
            state.penalty_in_flight = false;
            state.open_play_pass_active = false;
            clear_offside_snapshot(state);
            state.ball.spin_rad_s = Vec3{0.0f, 0.0f, 0.0f};
            state.ball.velocity = Vec3{0.0f, 0.0f, 0.0f};
            state.ball.position = Vec3{
                throw_x,
                (throw_y > 0.0f) ? (Pitch::HALF_WIDTH - 0.20f) : (-Pitch::HALF_WIDTH + 0.20f),
                0.0f
            };
            state.ball.prev_position = state.ball.position;
            state.restart_timer_ticks = 24;
            state.restart_taker_slot = select_nearest_outfield_taker(state, restart_team, state.restart_spot);

            MatchEvent evt{};
            evt.tick = state.tick;
            evt.type = EventType::ThrowIn;
            evt.primary_slot = state.restart_taker_slot;
            evt.location = state.restart_spot;
            events.push_back(evt);
            evaluate_substitutions(state, false, events);
            return;
        }
    }

    // 5. Set-piece countdown & restart execution (Kickoff, ThrowIn, GoalKick, Corner, FreeKick, Penalty, OffsideRestart)
    if (state.play_state == PlayState::Kickoff ||
        state.play_state == PlayState::ThrowIn ||
        state.play_state == PlayState::GoalKick ||
        state.play_state == PlayState::Corner ||
        state.play_state == PlayState::FreeKick ||
        state.play_state == PlayState::Penalty ||
        state.play_state == PlayState::OffsideRestart) {
        if (state.restart_timer_ticks > 0) {
            state.restart_timer_ticks--;
            // Pin ball cleanly to restart spot while players align
            state.ball.owner_slot = -1;
            state.ball.velocity = Vec3{0.0f, 0.0f, 0.0f};
        }
        if (state.restart_timer_ticks == 0) {
            execute_restart(state, events);
        }
    }
}

} // namespace fm
