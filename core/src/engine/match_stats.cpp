#include "fm/engine/match_stats.hpp"
#include "fm/ai/team_phase.hpp"
#include "fm/engine/pitch.hpp"
#include "fm/math/det_math.hpp"
#include <algorithm>

namespace fm {

namespace {

int8_t team_from_slot(int8_t slot) noexcept {
    if (slot < 0 || slot >= 22) return -1;
    return (slot < 11) ? 0 : 1;
}

std::size_t role_index(RoleId role) noexcept {
    return std::min<std::size_t>(static_cast<std::size_t>(role), 5u);
}

constexpr uint32_t CORNER_GOAL_WINDOW_TICKS = 140u; // 7.0 seconds after corner restart
constexpr uint32_t FK_GOAL_WINDOW_TICKS = 100u;     // 5.0 seconds after direct free kick
constexpr uint32_t PEN_GOAL_WINDOW_TICKS = 120u;    // 6.0 seconds after penalty award

} // namespace

void MatchStats::reset(const MatchState& state, uint64_t match_seed, uint8_t r_home, uint8_t r_away) noexcept {
    seed = match_seed;
    home_rating = r_home;
    away_rating = r_away;
    home_formation = state.home_tactics.formation;
    away_formation = state.away_tactics.formation;
    total_ticks = 0;
    open_play_ticks = 0;
    stop_ticks = 0;
    stoppage_ticks_half1 = 0;
    stoppage_ticks_half2 = 0;
    elapsed_ms = 0.0;
    home = TeamMatchStats{};
    away = TeamMatchStats{};
    last_seq_team_ = -1;
    corner_team_ = -1;
    corner_tick_ = 0;
    fk_team_ = -1;
    fk_tick_ = 0;
    pen_team_ = -1;
    pen_tick_ = 0;
    for (std::size_t i = 0; i < 22; ++i) {
        slot_roles_[i] = state.players[i].role;
    }
}

void MatchStats::accumulate_tick(const MatchState& state) noexcept {
    total_ticks++;
    if (state.play_state != PlayState::OpenPlay) {
        if (state.play_state != PlayState::FullTime) {
            stop_ticks++;
        }
        if (state.play_state == PlayState::GoalScored ||
            state.play_state == PlayState::HalfTime ||
            state.play_state == PlayState::Kickoff) {
            last_seq_team_ = -1;
        }
        return;
    }

    open_play_ticks++;

    const auto home_phase = static_cast<std::size_t>(AI::classify_phase(state, 0));
    const auto away_phase = static_cast<std::size_t>(AI::classify_phase(state, 1));
    if (home_phase < 4u) home.phase_ticks[home_phase]++;
    if (away_phase < 4u) away.phase_ticks[away_phase]++;

    int8_t poss_team = team_from_slot(state.ball.owner_slot);
    if (poss_team < 0 && (state.ball.last_touch_team == 0 || state.ball.last_touch_team == 1)) {
        poss_team = state.ball.last_touch_team;
    }
    if (poss_team == 0) {
        home.possession_ticks++;
        if (last_seq_team_ != 0) {
            home.possession_sequences++;
            last_seq_team_ = 0;
        }
    } else if (poss_team == 1) {
        away.possession_ticks++;
        if (last_seq_team_ != 1) {
            away.possession_sequences++;
            last_seq_team_ = 1;
        }
    }

    if (corner_team_ >= 0 && state.tick > corner_tick_ + CORNER_GOAL_WINDOW_TICKS) {
        corner_team_ = -1;
    }
    if (fk_team_ >= 0 && state.tick > fk_tick_ + FK_GOAL_WINDOW_TICKS) {
        fk_team_ = -1;
    }
    if (pen_team_ >= 0 && state.tick > pen_tick_ + PEN_GOAL_WINDOW_TICKS) {
        pen_team_ = -1;
    }
}

void MatchStats::accumulate_tick_diagnostics(uint8_t tackle_attempts_home,
                                             uint8_t tackle_attempts_away,
                                             uint8_t loose_recoveries_home,
                                             uint8_t loose_recoveries_away) noexcept {
    home.tackle_attempts = static_cast<uint16_t>(home.tackle_attempts + tackle_attempts_home);
    away.tackle_attempts = static_cast<uint16_t>(away.tackle_attempts + tackle_attempts_away);
    home.loose_ball_recoveries = static_cast<uint16_t>(home.loose_ball_recoveries + loose_recoveries_home);
    away.loose_ball_recoveries = static_cast<uint16_t>(away.loose_ball_recoveries + loose_recoveries_away);
}

void MatchStats::accumulate_events(const std::vector<MatchEvent>& events) noexcept {
    accumulate_events_impl(events, nullptr);
}

void MatchStats::accumulate_events(const std::vector<MatchEvent>& events, const MatchState& state) noexcept {
    accumulate_events_impl(events, &state);
}

void MatchStats::accumulate_events_impl(const std::vector<MatchEvent>& events, const MatchState* state) noexcept {
    for (const auto& evt : events) {
        const int8_t tid = team_from_slot(evt.primary_slot);
        if (tid < 0) continue;
        TeamMatchStats& team = (tid == 0) ? home : away;
        const RoleId role = state
            ? state->players[static_cast<std::size_t>(evt.primary_slot)].role
            : slot_roles_[static_cast<std::size_t>(evt.primary_slot)];
        RoleSummary& rstat = team.role_stats[role_index(role)];

        switch (evt.type) {
            case EventType::Pass:
                team.passes_attempted++;
                rstat.passes_attempted++;
                break;
            case EventType::PassComplete:
                team.passes_completed++;
                team.sequence_passes_completed++;
                rstat.passes_completed++;
                fk_team_ = -1;
                break;
            case EventType::PassIntercepted:
                team.interceptions++;
                rstat.interceptions++;
                if (corner_team_ >= 0 && corner_team_ != tid) {
                    corner_team_ = -1;
                }
                if (fk_team_ >= 0 && fk_team_ != tid) {
                    fk_team_ = -1;
                }
                pen_team_ = -1;
                break;
            case EventType::TackleWon:
                team.tackles_won++;
                rstat.tackles_won++;
                if (corner_team_ >= 0 && corner_team_ != tid) {
                    corner_team_ = -1;
                }
                if (fk_team_ >= 0 && fk_team_ != tid) {
                    fk_team_ = -1;
                }
                pen_team_ = -1;
                break;
            case EventType::ShotBlocked:
                team.shots_blocked++;
                fk_team_ = -1;
                pen_team_ = -1;
                break;
            case EventType::WoodworkHit:
                team.woodwork_hits++;
                fk_team_ = -1;
                pen_team_ = -1;
                break;
            case EventType::Dribble:
                team.dribbles++;
                break;
            case EventType::Shot: {
                team.shots++;
                team.xg_total += evt.xg_value;
                rstat.shots++;
                if (evt.secondary_slot == -2) {
                    team.headed_shots++;
                }

                const float goal_x = state
                    ? Pitch::target_goal_x(static_cast<uint8_t>(tid), state->half)
                    : ((evt.location.x >= 0.0f) ? Pitch::HALF_LENGTH : -Pitch::HALF_LENGTH);
                const float dist_line = fm::math::fabs(goal_x - evt.location.x);
                const float abs_y = fm::math::fabs(evt.location.y);
                const float dist_goal = (Vec2{goal_x, 0.0f} - evt.location).length();
                team.shot_distance_sum += dist_goal;

                if (dist_line <= 5.5f && abs_y <= 9.16f) {
                    team.shots_six_yard++;
                } else if (dist_line <= Pitch::PENALTY_AREA_LENGTH && abs_y <= Pitch::HALF_PENALTY_AREA_WIDTH) {
                    team.shots_pen_area++;
                } else {
                    team.shots_outside_box++;
                }
                break;
            }
            case EventType::ShotOnTarget:
                team.shots_on_target++;
                break;
            case EventType::Save:
                team.saves++;
                fk_team_ = -1;
                pen_team_ = -1;
                break;
            case EventType::Goal:
                rstat.goals++;
                if (evt.xg_value >= 0.5f) {
                    team.headed_goals++;
                }
                if (pen_team_ == tid && evt.tick >= pen_tick_ &&
                    evt.tick <= pen_tick_ + PEN_GOAL_WINDOW_TICKS) {
                    team.goals_penalty++;
                    team.penalties_scored++;
                } else if (fk_team_ == tid && evt.tick >= fk_tick_ &&
                           evt.tick <= fk_tick_ + FK_GOAL_WINDOW_TICKS) {
                    team.goals_free_kick++;
                } else if (corner_team_ == tid && evt.tick >= corner_tick_ &&
                           evt.tick <= corner_tick_ + CORNER_GOAL_WINDOW_TICKS) {
                    team.goals_corner++;
                } else {
                    team.goals_open_play++;
                }
                corner_team_ = -1;
                fk_team_ = -1;
                pen_team_ = -1;
                break;
            case EventType::OwnGoal:
                team.own_goals_conceded++;
                corner_team_ = -1;
                fk_team_ = -1;
                pen_team_ = -1;
                break;
            case EventType::OutTouchline:
            case EventType::OutGoalLine:
                team.out_of_play_losses++;
                break;
            case EventType::Corner:
                team.corners++;
                corner_team_ = tid;
                corner_tick_ = evt.tick;
                fk_team_ = -1;
                pen_team_ = -1;
                break;
            case EventType::ThrowIn:
                team.throw_ins++;
                corner_team_ = -1;
                fk_team_ = -1;
                pen_team_ = -1;
                break;
            case EventType::GoalKick:
                team.goal_kicks++;
                corner_team_ = -1;
                fk_team_ = -1;
                pen_team_ = -1;
                break;
            case EventType::Offside:
                team.offsides++;
                corner_team_ = -1;
                fk_team_ = -1;
                pen_team_ = -1;
                break;
            case EventType::Foul:
                team.fouls_committed++;
                corner_team_ = -1;
                fk_team_ = -1;
                pen_team_ = -1;
                break;
            case EventType::YellowCard:
                team.yellow_cards++;
                break;
            case EventType::RedCard:
                team.red_cards++;
                break;
            case EventType::PenaltyAwarded:
                team.penalties_won++;
                pen_team_ = tid;
                pen_tick_ = evt.tick;
                corner_team_ = -1;
                fk_team_ = -1;
                break;
            case EventType::FreeKick:
                team.free_kicks++;
                fk_team_ = tid;
                fk_tick_ = evt.tick;
                corner_team_ = -1;
                pen_team_ = -1;
                break;
            case EventType::AerialDuel:
                team.aerial_duels_won++;
                break;
            case EventType::Substitution:
                team.substitutions_used++;
                break;
            default:
                break;
        }
    }
}

void MatchStats::finalize(const MatchState& state) noexcept {
    home.goals = state.score_home;
    away.goals = state.score_away;
    stoppage_ticks_half1 = (state.half1_end_tick > Pitch::TICKS_PER_HALF)
        ? (state.half1_end_tick - Pitch::TICKS_PER_HALF)
        : 0u;
    const uint32_t half2_reg_end = state.half1_end_tick + Pitch::TICKS_PER_HALF;
    stoppage_ticks_half2 = (state.half2_end_tick > half2_reg_end)
        ? (state.half2_end_tick - half2_reg_end)
        : 0u;
}

} // namespace fm

