#pragma once
#include <array>
#include <cstdint>
#include <vector>
#include "fm/model/match_event.hpp"
#include "fm/model/match_state.hpp"

namespace fm {

struct RoleSummary {
    uint16_t shots{0};
    uint16_t goals{0};
    uint16_t passes_attempted{0};
    uint16_t passes_completed{0};
    uint16_t tackles_won{0};
    uint16_t interceptions{0};
};

struct TeamMatchStats {
    uint16_t goals{0};
    uint16_t shots{0};
    uint16_t shots_on_target{0};
    uint16_t saves{0};
    uint16_t passes_attempted{0};
    uint16_t passes_completed{0};
    uint16_t interceptions{0};
    uint16_t tackles_won{0};
    uint16_t shots_blocked{0};
    uint16_t woodwork_hits{0};
    uint16_t dribbles{0};
    uint16_t corners{0};
    uint16_t throw_ins{0};
    uint16_t goal_kicks{0};
    uint32_t possession_ticks{0};
    float xg_total{0.0f};

    // Stage 5A secondary diagnostics: shot zones, goal types, turnovers, tempo, roles
    uint16_t shots_six_yard{0};
    uint16_t shots_pen_area{0};
    uint16_t shots_outside_box{0};
    float shot_distance_sum{0.0f};

    uint16_t goals_open_play{0};
    uint16_t goals_corner{0};
    uint16_t goals_free_kick{0};
    uint16_t goals_penalty{0};
    uint16_t own_goals_conceded{0};
    uint16_t headed_shots{0};
    uint16_t headed_goals{0};

    uint16_t loose_ball_recoveries{0};
    uint16_t tackle_attempts{0};
    uint16_t out_of_play_losses{0};

    uint32_t possession_sequences{0};
    uint32_t sequence_passes_completed{0};
    std::array<uint32_t, 4> phase_ticks{}; // InPoss, OutOfPoss, AttTrans, DefTrans

    // Discipline, laws & aerials (populated starting Stages 5C/5D)
    uint16_t fouls_committed{0};
    uint16_t yellow_cards{0};
    uint16_t red_cards{0};
    uint16_t offsides{0};
    uint16_t penalties_won{0};
    uint16_t penalties_scored{0};
    uint16_t free_kicks{0};
    uint16_t aerial_duels_won{0};
    uint16_t substitutions_used{0};

    std::array<RoleSummary, 6> role_stats{};

    [[nodiscard]] double shot_accuracy_pct() const noexcept {
        return (shots > 0) ? (100.0 * static_cast<double>(shots_on_target) / static_cast<double>(shots)) : 0.0;
    }

    [[nodiscard]] double pass_completion_pct() const noexcept {
        return (passes_attempted > 0)
            ? (100.0 * static_cast<double>(passes_completed) / static_cast<double>(passes_attempted))
            : 0.0;
    }

    [[nodiscard]] double avg_passes_per_sequence() const noexcept {
        return (possession_sequences > 0)
            ? (static_cast<double>(sequence_passes_completed) / static_cast<double>(possession_sequences))
            : 0.0;
    }
};

struct MatchStats {
    uint64_t seed{0};
    uint8_t home_rating{12};
    uint8_t away_rating{12};
    FormationId home_formation{FormationId::F_442};
    FormationId away_formation{FormationId::F_442};
    uint32_t total_ticks{0};
    uint32_t open_play_ticks{0};
    uint32_t stop_ticks{0};
    uint32_t stoppage_ticks_half1{0};
    uint32_t stoppage_ticks_half2{0};
    double elapsed_ms{0.0};
    TeamMatchStats home{};
    TeamMatchStats away{};

    void reset(const MatchState& state, uint64_t match_seed, uint8_t r_home, uint8_t r_away) noexcept;
    void accumulate_tick(const MatchState& state) noexcept;
    void accumulate_tick_diagnostics(uint8_t tackle_attempts_home,
                                     uint8_t tackle_attempts_away,
                                     uint8_t loose_recoveries_home,
                                     uint8_t loose_recoveries_away) noexcept;
    void accumulate_events(const std::vector<MatchEvent>& events) noexcept;
    void accumulate_events(const std::vector<MatchEvent>& events, const MatchState& state) noexcept;
    void finalize(const MatchState& state) noexcept;

    [[nodiscard]] uint32_t total_goals() const noexcept {
        return static_cast<uint32_t>(home.goals) + static_cast<uint32_t>(away.goals);
    }

    [[nodiscard]] uint32_t total_shots() const noexcept {
        return static_cast<uint32_t>(home.shots) + static_cast<uint32_t>(away.shots);
    }

    [[nodiscard]] uint32_t total_shots_on_target() const noexcept {
        return static_cast<uint32_t>(home.shots_on_target) + static_cast<uint32_t>(away.shots_on_target);
    }

    [[nodiscard]] uint32_t total_passes_attempted() const noexcept {
        return static_cast<uint32_t>(home.passes_attempted) + static_cast<uint32_t>(away.passes_attempted);
    }

    [[nodiscard]] uint32_t total_passes_completed() const noexcept {
        return static_cast<uint32_t>(home.passes_completed) + static_cast<uint32_t>(away.passes_completed);
    }

    [[nodiscard]] double shots_on_target_pct() const noexcept {
        const uint32_t shots = total_shots();
        return (shots > 0) ? (100.0 * static_cast<double>(total_shots_on_target()) / static_cast<double>(shots)) : 0.0;
    }

    [[nodiscard]] double pass_completion_pct() const noexcept {
        const uint32_t att = total_passes_attempted();
        return (att > 0) ? (100.0 * static_cast<double>(total_passes_completed()) / static_cast<double>(att)) : 0.0;
    }

    [[nodiscard]] double home_possession_pct() const noexcept {
        const uint32_t total_poss = home.possession_ticks + away.possession_ticks;
        return (total_poss > 0) ? (100.0 * static_cast<double>(home.possession_ticks) / static_cast<double>(total_poss)) : 50.0;
    }

    [[nodiscard]] double away_possession_pct() const noexcept {
        const uint32_t total_poss = home.possession_ticks + away.possession_ticks;
        return (total_poss > 0) ? (100.0 * static_cast<double>(away.possession_ticks) / static_cast<double>(total_poss)) : 50.0;
    }

private:
    int8_t last_seq_team_{-1};
    int8_t corner_team_{-1};
    uint32_t corner_tick_{0};
    int8_t fk_team_{-1};
    uint32_t fk_tick_{0};
    int8_t pen_team_{-1};
    uint32_t pen_tick_{0};
    std::array<RoleId, 22> slot_roles_{};

    void accumulate_events_impl(const std::vector<MatchEvent>& events, const MatchState* state) noexcept;
};

} // namespace fm

