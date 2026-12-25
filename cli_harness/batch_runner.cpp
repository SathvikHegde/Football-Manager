#include "batch_runner.hpp"
#include "fm/engine/match_simulator.hpp"
#include "fm/engine/pitch.hpp"
#include "fm/engine/version.hpp"
#include "fm/model/tactics.hpp"
#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <sstream>
#include <thread>

namespace fm::cli {

namespace {

constexpr std::array<FormationId, 5> ALL_FORMATIONS = {
    FormationId::F_442,
    FormationId::F_433,
    FormationId::F_4231,
    FormationId::F_352,
    FormationId::F_532
};

BatchAggregate compute_aggregate(const std::vector<MatchStats>& stats, double wall_ms) {
    BatchAggregate agg{};
    agg.matches = static_cast<uint32_t>(stats.size());
    agg.wall_time_ms = wall_ms;
    if (stats.empty()) {
        return agg;
    }

    uint64_t sum_home_goals = 0;
    uint64_t sum_away_goals = 0;
    uint64_t sum_home_shots = 0;
    uint64_t sum_away_shots = 0;
    uint64_t sum_home_sot = 0;
    uint64_t sum_away_sot = 0;
    uint64_t sum_home_pass_att = 0;
    uint64_t sum_away_pass_att = 0;
    uint64_t sum_home_pass_cmp = 0;
    uint64_t sum_away_pass_cmp = 0;
    uint64_t sum_saves = 0;
    uint64_t sum_blocked = 0;
    uint64_t sum_woodwork = 0;
    uint64_t sum_interceptions = 0;
    uint64_t sum_tackles = 0;
    uint64_t sum_corners = 0;
    uint64_t sum_throw_ins = 0;
    uint64_t sum_goal_kicks = 0;
    uint64_t sum_home_poss = 0;
    uint64_t sum_away_poss = 0;
    double sum_xg = 0.0;
    double sum_match_ms = 0.0;

    uint64_t sum_six_yard = 0;
    uint64_t sum_pen_area = 0;
    uint64_t sum_outside_box = 0;
    double sum_shot_dist = 0.0;

    uint64_t sum_goals_open = 0;
    uint64_t sum_goals_corner = 0;
    uint64_t sum_goals_fk = 0;
    uint64_t sum_goals_pen = 0;
    uint64_t sum_own_goals = 0;

    uint64_t sum_loose_rec = 0;
    uint64_t sum_tackle_att = 0;
    uint64_t sum_oop_loss = 0;

    uint64_t sum_poss_seq = 0;
    uint64_t sum_seq_passes = 0;
    uint64_t sum_stop_ticks = 0;
    std::array<uint64_t, 4> sum_phase_ticks{};

    uint64_t sum_fouls = 0;
    uint64_t sum_yellows = 0;
    uint64_t sum_reds = 0;
    uint64_t sum_offsides = 0;
    uint64_t sum_pens = 0;
    uint64_t sum_pens_scored = 0;
    uint64_t sum_fks = 0;
    uint64_t sum_aerials = 0;
    uint64_t sum_headed_shots = 0;
    uint64_t sum_headed_goals = 0;
    uint64_t sum_subs = 0;
    uint64_t sum_stop_h1 = 0;
    uint64_t sum_stop_h2 = 0;

    std::array<uint64_t, 6> sum_role_shots{};
    std::array<uint64_t, 6> sum_role_goals{};
    std::array<uint64_t, 6> sum_role_pass_att{};
    std::array<uint64_t, 6> sum_role_pass_cmp{};
    std::array<uint64_t, 6> sum_role_tackles{};
    std::array<uint64_t, 6> sum_role_ints{};

    for (const auto& m : stats) {
        if (m.home.goals > m.away.goals) agg.home_wins++;
        else if (m.away.goals > m.home.goals) agg.away_wins++;
        else agg.draws++;

        sum_home_goals += m.home.goals;
        sum_away_goals += m.away.goals;
        sum_home_shots += m.home.shots;
        sum_away_shots += m.away.shots;
        sum_home_sot += m.home.shots_on_target;
        sum_away_sot += m.away.shots_on_target;
        sum_home_pass_att += m.home.passes_attempted;
        sum_away_pass_att += m.away.passes_attempted;
        sum_home_pass_cmp += m.home.passes_completed;
        sum_away_pass_cmp += m.away.passes_completed;
        sum_saves += static_cast<uint64_t>(m.home.saves) + m.away.saves;
        sum_blocked += static_cast<uint64_t>(m.home.shots_blocked) + m.away.shots_blocked;
        sum_woodwork += static_cast<uint64_t>(m.home.woodwork_hits) + m.away.woodwork_hits;
        sum_interceptions += static_cast<uint64_t>(m.home.interceptions) + m.away.interceptions;
        sum_tackles += static_cast<uint64_t>(m.home.tackles_won) + m.away.tackles_won;
        sum_corners += static_cast<uint64_t>(m.home.corners) + m.away.corners;
        sum_throw_ins += static_cast<uint64_t>(m.home.throw_ins) + m.away.throw_ins;
        sum_goal_kicks += static_cast<uint64_t>(m.home.goal_kicks) + m.away.goal_kicks;
        sum_home_poss += m.home.possession_ticks;
        sum_away_poss += m.away.possession_ticks;
        sum_xg += static_cast<double>(m.home.xg_total) + static_cast<double>(m.away.xg_total);
        sum_match_ms += m.elapsed_ms;

        sum_six_yard += static_cast<uint64_t>(m.home.shots_six_yard) + m.away.shots_six_yard;
        sum_pen_area += static_cast<uint64_t>(m.home.shots_pen_area) + m.away.shots_pen_area;
        sum_outside_box += static_cast<uint64_t>(m.home.shots_outside_box) + m.away.shots_outside_box;
        sum_shot_dist += static_cast<double>(m.home.shot_distance_sum) + static_cast<double>(m.away.shot_distance_sum);

        sum_goals_open += static_cast<uint64_t>(m.home.goals_open_play) + m.away.goals_open_play;
        sum_goals_corner += static_cast<uint64_t>(m.home.goals_corner) + m.away.goals_corner;
        sum_goals_fk += static_cast<uint64_t>(m.home.goals_free_kick) + m.away.goals_free_kick;
        sum_goals_pen += static_cast<uint64_t>(m.home.goals_penalty) + m.away.goals_penalty;
        sum_own_goals += static_cast<uint64_t>(m.home.own_goals_conceded) + m.away.own_goals_conceded;

        sum_loose_rec += static_cast<uint64_t>(m.home.loose_ball_recoveries) + m.away.loose_ball_recoveries;
        sum_tackle_att += static_cast<uint64_t>(m.home.tackle_attempts) + m.away.tackle_attempts;
        sum_oop_loss += static_cast<uint64_t>(m.home.out_of_play_losses) + m.away.out_of_play_losses;

        sum_poss_seq += static_cast<uint64_t>(m.home.possession_sequences) + m.away.possession_sequences;
        sum_seq_passes += static_cast<uint64_t>(m.home.sequence_passes_completed) + m.away.sequence_passes_completed;
        sum_stop_ticks += m.stop_ticks;
        for (std::size_t p = 0; p < 4u; ++p) {
            sum_phase_ticks[p] += static_cast<uint64_t>(m.home.phase_ticks[p]) + m.away.phase_ticks[p];
        }

        sum_fouls += static_cast<uint64_t>(m.home.fouls_committed) + m.away.fouls_committed;
        sum_yellows += static_cast<uint64_t>(m.home.yellow_cards) + m.away.yellow_cards;
        sum_reds += static_cast<uint64_t>(m.home.red_cards) + m.away.red_cards;
        sum_offsides += static_cast<uint64_t>(m.home.offsides) + m.away.offsides;
        sum_pens += static_cast<uint64_t>(m.home.penalties_won) + m.away.penalties_won;
        sum_pens_scored += static_cast<uint64_t>(m.home.penalties_scored) + m.away.penalties_scored;
        sum_fks += static_cast<uint64_t>(m.home.free_kicks) + m.away.free_kicks;
        sum_aerials += static_cast<uint64_t>(m.home.aerial_duels_won) + m.away.aerial_duels_won;
        sum_headed_shots += static_cast<uint64_t>(m.home.headed_shots) + m.away.headed_shots;
        sum_headed_goals += static_cast<uint64_t>(m.home.headed_goals) + m.away.headed_goals;
        sum_subs += static_cast<uint64_t>(m.home.substitutions_used) + m.away.substitutions_used;
        sum_stop_h1 += m.stoppage_ticks_half1;
        sum_stop_h2 += m.stoppage_ticks_half2;

        for (std::size_t r = 0; r < 6u; ++r) {
            sum_role_shots[r] += static_cast<uint64_t>(m.home.role_stats[r].shots) + m.away.role_stats[r].shots;
            sum_role_goals[r] += static_cast<uint64_t>(m.home.role_stats[r].goals) + m.away.role_stats[r].goals;
            sum_role_pass_att[r] += static_cast<uint64_t>(m.home.role_stats[r].passes_attempted) + m.away.role_stats[r].passes_attempted;
            sum_role_pass_cmp[r] += static_cast<uint64_t>(m.home.role_stats[r].passes_completed) + m.away.role_stats[r].passes_completed;
            sum_role_tackles[r] += static_cast<uint64_t>(m.home.role_stats[r].tackles_won) + m.away.role_stats[r].tackles_won;
            sum_role_ints[r] += static_cast<uint64_t>(m.home.role_stats[r].interceptions) + m.away.role_stats[r].interceptions;
        }
    }

    const double n = static_cast<double>(stats.size());
    agg.avg_match_ms = sum_match_ms / n;
    agg.home_win_pct = 100.0 * static_cast<double>(agg.home_wins) / n;
    agg.draw_pct = 100.0 * static_cast<double>(agg.draws) / n;
    agg.away_win_pct = 100.0 * static_cast<double>(agg.away_wins) / n;

    agg.home_goals_per_match = static_cast<double>(sum_home_goals) / n;
    agg.away_goals_per_match = static_cast<double>(sum_away_goals) / n;
    agg.goals_per_match = agg.home_goals_per_match + agg.away_goals_per_match;

    agg.home_shots_per_match = static_cast<double>(sum_home_shots) / n;
    agg.away_shots_per_match = static_cast<double>(sum_away_shots) / n;
    agg.shots_per_match = agg.home_shots_per_match + agg.away_shots_per_match;

    const uint64_t total_shots = sum_home_shots + sum_away_shots;
    const uint64_t total_sot = sum_home_sot + sum_away_sot;
    agg.shots_on_target_pct = (total_shots > 0) ? (100.0 * static_cast<double>(total_sot) / static_cast<double>(total_shots)) : 0.0;
    agg.home_sot_pct = (sum_home_shots > 0) ? (100.0 * static_cast<double>(sum_home_sot) / static_cast<double>(sum_home_shots)) : 0.0;
    agg.away_sot_pct = (sum_away_shots > 0) ? (100.0 * static_cast<double>(sum_away_sot) / static_cast<double>(sum_away_shots)) : 0.0;

    const uint64_t total_pass_att = sum_home_pass_att + sum_away_pass_att;
    const uint64_t total_pass_cmp = sum_home_pass_cmp + sum_away_pass_cmp;
    agg.passes_per_match = static_cast<double>(total_pass_att) / n;
    agg.pass_completion_pct = (total_pass_att > 0) ? (100.0 * static_cast<double>(total_pass_cmp) / static_cast<double>(total_pass_att)) : 0.0;
    agg.home_pass_pct = (sum_home_pass_att > 0) ? (100.0 * static_cast<double>(sum_home_pass_cmp) / static_cast<double>(sum_home_pass_att)) : 0.0;
    agg.away_pass_pct = (sum_away_pass_att > 0) ? (100.0 * static_cast<double>(sum_away_pass_cmp) / static_cast<double>(sum_away_pass_att)) : 0.0;

    const uint64_t total_poss = sum_home_poss + sum_away_poss;
    agg.home_possession_pct = (total_poss > 0) ? (100.0 * static_cast<double>(sum_home_poss) / static_cast<double>(total_poss)) : 50.0;
    agg.away_possession_pct = (total_poss > 0) ? (100.0 * static_cast<double>(sum_away_poss) / static_cast<double>(total_poss)) : 50.0;

    agg.saves_per_match = static_cast<double>(sum_saves) / n;
    agg.shots_blocked_per_match = static_cast<double>(sum_blocked) / n;
    agg.woodwork_hits_per_match = static_cast<double>(sum_woodwork) / n;
    agg.interceptions_per_match = static_cast<double>(sum_interceptions) / n;
    agg.tackles_per_match = static_cast<double>(sum_tackles) / n;
    agg.corners_per_match = static_cast<double>(sum_corners) / n;
    agg.throw_ins_per_match = static_cast<double>(sum_throw_ins) / n;
    agg.goal_kicks_per_match = static_cast<double>(sum_goal_kicks) / n;
    agg.xg_per_match = sum_xg / n;

    agg.xg_to_goals_ratio = (agg.goals_per_match > 1e-6) ? (agg.xg_per_match / agg.goals_per_match) : 0.0;
    agg.shots_six_yard_per_match = static_cast<double>(sum_six_yard) / n;
    agg.shots_pen_area_per_match = static_cast<double>(sum_pen_area) / n;
    agg.shots_outside_box_per_match = static_cast<double>(sum_outside_box) / n;
    agg.avg_shot_distance_m = (total_shots > 0) ? (sum_shot_dist / static_cast<double>(total_shots)) : 0.0;

    agg.goals_open_play_per_match = static_cast<double>(sum_goals_open) / n;
    agg.goals_corner_per_match = static_cast<double>(sum_goals_corner) / n;
    agg.goals_free_kick_per_match = static_cast<double>(sum_goals_fk) / n;
    agg.goals_penalty_per_match = static_cast<double>(sum_goals_pen) / n;
    agg.own_goals_per_match = static_cast<double>(sum_own_goals) / n;

    agg.loose_recoveries_per_match = static_cast<double>(sum_loose_rec) / n;
    agg.tackle_attempts_per_match = static_cast<double>(sum_tackle_att) / n;
    agg.out_of_play_losses_per_match = static_cast<double>(sum_oop_loss) / n;

    agg.poss_sequences_per_match = static_cast<double>(sum_poss_seq) / n;
    agg.passes_per_sequence = (sum_poss_seq > 0) ? (static_cast<double>(sum_seq_passes) / static_cast<double>(sum_poss_seq)) : 0.0;
    agg.stop_ticks_per_match = static_cast<double>(sum_stop_ticks) / n;

    const uint64_t total_phase_ticks = sum_phase_ticks[0] + sum_phase_ticks[1] + sum_phase_ticks[2] + sum_phase_ticks[3];
    for (std::size_t p = 0; p < 4u; ++p) {
        agg.phase_pct[p] = (total_phase_ticks > 0)
            ? (100.0 * static_cast<double>(sum_phase_ticks[p]) / static_cast<double>(total_phase_ticks))
            : 0.0;
    }

    agg.fouls_per_match = static_cast<double>(sum_fouls) / n;
    agg.yellow_cards_per_match = static_cast<double>(sum_yellows) / n;
    agg.red_cards_per_match = static_cast<double>(sum_reds) / n;
    agg.offsides_per_match = static_cast<double>(sum_offsides) / n;
    agg.penalties_per_match = static_cast<double>(sum_pens) / n;
    agg.penalties_scored_per_match = static_cast<double>(sum_pens_scored) / n;
    agg.free_kicks_per_match = static_cast<double>(sum_fks) / n;
    agg.aerial_duels_per_match = static_cast<double>(sum_aerials) / n;
    agg.headed_shots_per_match = static_cast<double>(sum_headed_shots) / n;
    agg.headed_goals_per_match = static_cast<double>(sum_headed_goals) / n;
    agg.subs_per_match = static_cast<double>(sum_subs) / n;
    agg.stoppage_min_h1 = (static_cast<double>(sum_stop_h1) / n) / 1200.0;
    agg.stoppage_min_h2 = (static_cast<double>(sum_stop_h2) / n) / 1200.0;

    for (std::size_t r = 0; r < 6u; ++r) {
        agg.role_shots_per_match[r] = static_cast<double>(sum_role_shots[r]) / n;
        agg.role_goals_per_match[r] = static_cast<double>(sum_role_goals[r]) / n;
        agg.role_passes_per_match[r] = static_cast<double>(sum_role_pass_att[r]) / n;
        agg.role_pass_pct[r] = (sum_role_pass_att[r] > 0)
            ? (100.0 * static_cast<double>(sum_role_pass_cmp[r]) / static_cast<double>(sum_role_pass_att[r]))
            : 0.0;
        agg.role_tackles_per_match[r] = static_cast<double>(sum_role_tackles[r]) / n;
        agg.role_interceptions_per_match[r] = static_cast<double>(sum_role_ints[r]) / n;
    }

    return agg;
}

const char* pass_tag(bool ok) {
    return ok ? "PASS" : "FAIL";
}

std::string fmt_pct(double val) {
    std::ostringstream oss;
    oss << std::fixed << std::setprecision(1) << val << '%';
    return oss.str();
}

} // namespace

uint64_t derive_match_seed(uint64_t base_seed, uint32_t match_index) noexcept {
    // SplitMix64 mixing so sequential match indices yield independent PRNG streams
    uint64_t z = base_seed + (static_cast<uint64_t>(match_index) + 1ULL) * 0x9e3779b97f4a7c15ULL;
    z = (z ^ (z >> 30u)) * 0xbf58476d1ce4e5b9ULL;
    z = (z ^ (z >> 27u)) * 0x94d049bb133111ebULL;
    z = z ^ (z >> 31u);
    return (z == 0ULL) ? 0x853c49e6748fea9bULL : z;
}

BatchResult run_headless_batch(const BatchConfig& config) {
    BatchResult result;
    const uint32_t count = std::max<uint32_t>(1u, config.matches);
    const uint32_t worker_count = std::clamp<uint32_t>(config.threads, 1u, count);

    result.match_stats.resize(count);
    std::atomic<uint32_t> next_index{0u};

    const auto batch_start = std::chrono::steady_clock::now();

    auto worker_fn = [&]() {
        MatchSimulator sim;
        MatchState state{};

        while (true) {
            const uint32_t idx = next_index.fetch_add(1u, std::memory_order_relaxed);
            if (idx >= count) {
                break;
            }

            const uint64_t seed = derive_match_seed(config.base_seed, idx);
            const FormationId home_form = config.mix_formations
                ? ALL_FORMATIONS[idx % ALL_FORMATIONS.size()]
                : config.home_formation;
            const FormationId away_form = config.mix_formations
                ? ALL_FORMATIONS[(idx / ALL_FORMATIONS.size() + 1u) % ALL_FORMATIONS.size()]
                : config.away_formation;

            MatchStats& out_stats = result.match_stats[idx];
            const auto t0 = std::chrono::steady_clock::now();
            sim.initialize_match(state, seed, home_form, away_form, config.home_rating, config.away_rating);
            out_stats.reset(state, seed, config.home_rating, config.away_rating);
            sim.simulate_headless(state, out_stats, Pitch::TICKS_SAFETY_CAP);
            const auto t1 = std::chrono::steady_clock::now();

            out_stats.seed = seed;
            out_stats.home_rating = config.home_rating;
            out_stats.away_rating = config.away_rating;
            out_stats.elapsed_ms = std::chrono::duration<double, std::milli>(t1 - t0).count();
        }
    };

    std::vector<std::thread> workers;
    workers.reserve(worker_count);
    for (uint32_t w = 0; w < worker_count; ++w) {
        workers.emplace_back(worker_fn);
    }
    for (auto& th : workers) {
        th.join();
    }

    const auto batch_end = std::chrono::steady_clock::now();
    const double wall_ms = std::chrono::duration<double, std::milli>(batch_end - batch_start).count();
    result.aggregate = compute_aggregate(result.match_stats, wall_ms);
    return result;
}

bool write_batch_csv(const std::string& path, const BatchResult& result) {
    std::ofstream out(path, std::ios::out | std::ios::trunc);
    if (!out.is_open()) {
        return false;
    }

    out << "match_index,seed,home_rating,away_rating,home_formation,away_formation,"
        << "home_goals,away_goals,total_goals,"
        << "home_shots,away_shots,total_shots,"
        << "home_sot,away_sot,total_sot,sot_pct,"
        << "home_saves,away_saves,"
        << "home_passes_att,home_passes_cmp,away_passes_att,away_passes_cmp,"
        << "pass_completion_pct,home_pass_pct,away_pass_pct,"
        << "home_interceptions,away_interceptions,home_tackles,away_tackles,"
        << "home_corners,away_corners,home_throw_ins,away_throw_ins,home_goal_kicks,away_goal_kicks,"
        << "home_possession_pct,away_possession_pct,home_xg,away_xg,sim_ms,"
        << "shots_six_yard,shots_pen_area,shots_outside_box,avg_shot_dist_m,"
        << "goals_open_play,goals_corner,goals_free_kick,goals_penalty,own_goals,"
        << "loose_recoveries,tackle_attempts,out_of_play_losses,"
        << "poss_sequences,seq_passes_cmp,stop_ticks,"
        << "phase_in_poss_pct,phase_out_poss_pct,phase_att_trans_pct,phase_def_trans_pct,"
        << "fouls,yellow_cards,red_cards,offsides,penalties,penalties_scored,free_kicks,"
        << "aerial_duels,headed_shots,headed_goals,substitutions,stoppage_ticks_h1,stoppage_ticks_h2\n";

    out << std::fixed << std::setprecision(2);
    for (std::size_t i = 0; i < result.match_stats.size(); ++i) {
        const auto& m = result.match_stats[i];
        const uint32_t m_shots = m.total_shots();
        const double m_avg_dist = (m_shots > 0)
            ? ((static_cast<double>(m.home.shot_distance_sum) + static_cast<double>(m.away.shot_distance_sum)) / static_cast<double>(m_shots))
            : 0.0;
        const uint64_t m_p0 = static_cast<uint64_t>(m.home.phase_ticks[0]) + m.away.phase_ticks[0];
        const uint64_t m_p1 = static_cast<uint64_t>(m.home.phase_ticks[1]) + m.away.phase_ticks[1];
        const uint64_t m_p2 = static_cast<uint64_t>(m.home.phase_ticks[2]) + m.away.phase_ticks[2];
        const uint64_t m_p3 = static_cast<uint64_t>(m.home.phase_ticks[3]) + m.away.phase_ticks[3];
        const uint64_t m_ptot = m_p0 + m_p1 + m_p2 + m_p3;
        const auto mpct = [m_ptot](uint64_t v) -> double {
            return (m_ptot > 0) ? (100.0 * static_cast<double>(v) / static_cast<double>(m_ptot)) : 0.0;
        };

        out << i << ','
            << m.seed << ','
            << static_cast<int>(m.home_rating) << ','
            << static_cast<int>(m.away_rating) << ','
            << formation_name(m.home_formation) << ','
            << formation_name(m.away_formation) << ','
            << m.home.goals << ','
            << m.away.goals << ','
            << m.total_goals() << ','
            << m.home.shots << ','
            << m.away.shots << ','
            << m.total_shots() << ','
            << m.home.shots_on_target << ','
            << m.away.shots_on_target << ','
            << m.total_shots_on_target() << ','
            << m.shots_on_target_pct() << ','
            << m.home.saves << ','
            << m.away.saves << ','
            << m.home.passes_attempted << ','
            << m.home.passes_completed << ','
            << m.away.passes_attempted << ','
            << m.away.passes_completed << ','
            << m.pass_completion_pct() << ','
            << m.home.pass_completion_pct() << ','
            << m.away.pass_completion_pct() << ','
            << m.home.interceptions << ','
            << m.away.interceptions << ','
            << m.home.tackles_won << ','
            << m.away.tackles_won << ','
            << m.home.corners << ','
            << m.away.corners << ','
            << m.home.throw_ins << ','
            << m.away.throw_ins << ','
            << m.home.goal_kicks << ','
            << m.away.goal_kicks << ','
            << m.home_possession_pct() << ','
            << m.away_possession_pct() << ','
            << m.home.xg_total << ','
            << m.away.xg_total << ','
            << m.elapsed_ms << ','
            << (m.home.shots_six_yard + m.away.shots_six_yard) << ','
            << (m.home.shots_pen_area + m.away.shots_pen_area) << ','
            << (m.home.shots_outside_box + m.away.shots_outside_box) << ','
            << m_avg_dist << ','
            << (m.home.goals_open_play + m.away.goals_open_play) << ','
            << (m.home.goals_corner + m.away.goals_corner) << ','
            << (m.home.goals_free_kick + m.away.goals_free_kick) << ','
            << (m.home.goals_penalty + m.away.goals_penalty) << ','
            << (m.home.own_goals_conceded + m.away.own_goals_conceded) << ','
            << (m.home.loose_ball_recoveries + m.away.loose_ball_recoveries) << ','
            << (m.home.tackle_attempts + m.away.tackle_attempts) << ','
            << (m.home.out_of_play_losses + m.away.out_of_play_losses) << ','
            << (m.home.possession_sequences + m.away.possession_sequences) << ','
            << (m.home.sequence_passes_completed + m.away.sequence_passes_completed) << ','
            << m.stop_ticks << ','
            << mpct(m_p0) << ','
            << mpct(m_p1) << ','
            << mpct(m_p2) << ','
            << mpct(m_p3) << ','
            << (m.home.fouls_committed + m.away.fouls_committed) << ','
            << (m.home.yellow_cards + m.away.yellow_cards) << ','
            << (m.home.red_cards + m.away.red_cards) << ','
            << (m.home.offsides + m.away.offsides) << ','
            << (m.home.penalties_won + m.away.penalties_won) << ','
            << (m.home.penalties_scored + m.away.penalties_scored) << ','
            << (m.home.free_kicks + m.away.free_kicks) << ','
            << (m.home.aerial_duels_won + m.away.aerial_duels_won) << ','
            << (m.home.headed_shots + m.away.headed_shots) << ','
            << (m.home.headed_goals + m.away.headed_goals) << ','
            << (m.home.substitutions_used + m.away.substitutions_used) << ','
            << m.stoppage_ticks_half1 << ','
            << m.stoppage_ticks_half2 << '\n';
    }

    return out.good();
}

bool check_calibration_targets(const BatchConfig& config, const BatchAggregate& agg) {
    const int diff = static_cast<int>(config.home_rating) - static_cast<int>(config.away_rating);
    if (diff == 0) {
        const bool ok_goals = (agg.goals_per_match >= 2.4 && agg.goals_per_match <= 3.0);
        const bool ok_shots = (agg.shots_per_match >= 20.0 && agg.shots_per_match <= 28.0);
        const bool ok_sot   = (agg.shots_on_target_pct >= 30.0 && agg.shots_on_target_pct <= 42.0);
        const bool ok_pass  = (agg.pass_completion_pct >= 78.0 && agg.pass_completion_pct <= 86.0);
        const bool ok_poss  = (agg.home_possession_pct >= 48.0 && agg.home_possession_pct <= 52.0);
        return ok_goals && ok_shots && ok_sot && ok_pass && ok_poss;
    }

    if (std::abs(diff) == 4) {
        const double fav_win_pct  = (diff > 0) ? agg.home_win_pct : agg.away_win_pct;
        const double fav_poss_pct = (diff > 0) ? agg.home_possession_pct : agg.away_possession_pct;
        const bool ok_goals = (agg.goals_per_match >= 3.2 && agg.goals_per_match <= 4.1);
        const bool ok_win   = (fav_win_pct > 65.0);
        const bool ok_shots = (agg.shots_per_match >= 24.0 && agg.shots_per_match <= 32.0);
        const bool ok_sot   = (agg.shots_on_target_pct >= 35.0 && agg.shots_on_target_pct <= 48.0);
        const bool ok_pass  = (agg.pass_completion_pct >= 82.0 && agg.pass_completion_pct <= 89.0);
        const bool ok_poss  = (fav_poss_pct >= 58.0 && fav_poss_pct <= 66.0);
        return ok_goals && ok_win && ok_shots && ok_sot && ok_pass && ok_poss;
    }

    return true;
}

void print_batch_summary(const BatchConfig& config, const BatchResult& result) {
    const auto& agg = result.aggregate;
    const double wall_sec = agg.wall_time_ms / 1000.0;
    const double throughput = (wall_sec > 1e-6) ? (static_cast<double>(agg.matches) / wall_sec) : 0.0;
    const int diff = static_cast<int>(config.home_rating) - static_cast<int>(config.away_rating);
    const bool is_equal = (diff == 0);
    const bool is_lead4 = (std::abs(diff) == 4);

    std::cout << "\n========================================================================\n";
    std::cout << " Football Manager Headless Calibration Batch (" << fm::engine_version() << ")\n";
    std::cout << "========================================================================\n";
    std::cout << " Matches:        " << agg.matches
              << "  | Threads: " << std::clamp<uint32_t>(config.threads, 1u, std::max<uint32_t>(1u, config.matches))
              << "  | Base Seed: " << config.base_seed << "\n";
    std::cout << " Home Team:      Rating " << static_cast<int>(config.home_rating)
              << " (" << (config.mix_formations ? "Mixed" : formation_name(config.home_formation)) << ")\n";
    std::cout << " Away Team:      Rating " << static_cast<int>(config.away_rating)
              << " (" << (config.mix_formations ? "Mixed" : formation_name(config.away_formation)) << ")\n";
    std::cout << std::fixed << std::setprecision(3);
    std::cout << " Wall Time:      " << wall_sec << " s (" << std::setprecision(1) << throughput
              << " matches/sec, avg " << std::setprecision(2) << agg.avg_match_ms << " ms/match)\n";
    std::cout << " Outcomes (W/D/L): " << agg.home_wins << " / " << agg.draws << " / " << agg.away_wins
              << "  (" << std::setprecision(1) << agg.home_win_pct << "% / "
              << agg.draw_pct << "% / " << agg.away_win_pct << "%)\n";
    std::cout << "------------------------------------------------------------------------\n";
    std::cout << std::left
              << std::setw(24) << " Metric"
              << std::setw(14) << "Observed"
              << std::setw(24) << "Target Band"
              << "Status\n";
    std::cout << "------------------------------------------------------------------------\n";

    if (is_equal) {
        std::cout << std::setw(24) << " Goals / Match"
                  << std::setw(14) << std::setprecision(2) << agg.goals_per_match
                  << std::setw(24) << "2.40 - 3.00"
                  << pass_tag(agg.goals_per_match >= 2.4 && agg.goals_per_match <= 3.0) << "\n";
        std::cout << std::setw(24) << " Shots / Match"
                  << std::setw(14) << std::setprecision(2) << agg.shots_per_match
                  << std::setw(24) << "20.00 - 28.00"
                  << pass_tag(agg.shots_per_match >= 20.0 && agg.shots_per_match <= 28.0) << "\n";
        std::cout << std::setw(24) << " Shots on Target %"
                  << std::setw(14) << fmt_pct(agg.shots_on_target_pct)
                  << std::setw(24) << "30.0% - 42.0%"
                  << pass_tag(agg.shots_on_target_pct >= 30.0 && agg.shots_on_target_pct <= 42.0) << "\n";
        std::cout << std::setw(24) << " Pass Completion %"
                  << std::setw(14) << fmt_pct(agg.pass_completion_pct)
                  << std::setw(24) << "78.0% - 86.0%"
                  << pass_tag(agg.pass_completion_pct >= 78.0 && agg.pass_completion_pct <= 86.0) << "\n";
        std::cout << std::setw(24) << " Home Possession %"
                  << std::setw(14) << fmt_pct(agg.home_possession_pct)
                  << std::setw(24) << "48.0% - 52.0%"
                  << pass_tag(agg.home_possession_pct >= 48.0 && agg.home_possession_pct <= 52.0) << "\n";
    } else if (is_lead4) {
        const double fav_win  = (diff > 0) ? agg.home_win_pct : agg.away_win_pct;
        const double fav_poss = (diff > 0) ? agg.home_possession_pct : agg.away_possession_pct;
        std::cout << std::setw(24) << " Goals / Match"
                  << std::setw(14) << std::setprecision(2) << agg.goals_per_match
                  << std::setw(24) << "3.20 - 4.10"
                  << pass_tag(agg.goals_per_match >= 3.2 && agg.goals_per_match <= 4.1) << "\n";
        std::cout << std::setw(24) << " Favorite Win %"
                  << std::setw(14) << fmt_pct(fav_win)
                  << std::setw(24) << "> 65.0%"
                  << pass_tag(fav_win > 65.0) << "\n";
        std::cout << std::setw(24) << " Shots / Match"
                  << std::setw(14) << std::setprecision(2) << agg.shots_per_match
                  << std::setw(24) << "24.00 - 32.00"
                  << pass_tag(agg.shots_per_match >= 24.0 && agg.shots_per_match <= 32.0) << "\n";
        std::cout << std::setw(24) << " Shots on Target %"
                  << std::setw(14) << fmt_pct(agg.shots_on_target_pct)
                  << std::setw(24) << "35.0% - 48.0%"
                  << pass_tag(agg.shots_on_target_pct >= 35.0 && agg.shots_on_target_pct <= 48.0) << "\n";
        std::cout << std::setw(24) << " Pass Completion %"
                  << std::setw(14) << fmt_pct(agg.pass_completion_pct)
                  << std::setw(24) << "82.0% - 89.0%"
                  << pass_tag(agg.pass_completion_pct >= 82.0 && agg.pass_completion_pct <= 89.0) << "\n";
        std::cout << std::setw(24) << " Favorite Poss %"
                  << std::setw(14) << fmt_pct(fav_poss)
                  << std::setw(24) << "58.0% - 66.0%"
                  << pass_tag(fav_poss >= 58.0 && fav_poss <= 66.0) << "\n";
    } else {
        std::cout << std::setw(24) << " Goals / Match"
                  << std::setw(14) << std::setprecision(2) << agg.goals_per_match << "N/A\n";
        std::cout << std::setw(24) << " Shots / Match"
                  << std::setw(14) << std::setprecision(2) << agg.shots_per_match << "N/A\n";
        std::cout << std::setw(24) << " Shots on Target %"
                  << std::setw(14) << std::setprecision(1) << agg.shots_on_target_pct << "N/A\n";
        std::cout << std::setw(24) << " Pass Completion %"
                  << std::setw(14) << std::setprecision(1) << agg.pass_completion_pct << "N/A\n";
        std::cout << std::setw(24) << " Home Possession %"
                  << std::setw(14) << std::setprecision(1) << agg.home_possession_pct << "N/A\n";
    }

    std::cout << "------------------------------------------------------------------------\n";
    std::cout << std::setprecision(2);
    std::cout << " Home/Away Goals:   " << agg.home_goals_per_match << " - " << agg.away_goals_per_match
              << "  | Home/Away Shots: " << agg.home_shots_per_match << " - " << agg.away_shots_per_match << "\n";
    std::cout << std::setprecision(1);
    std::cout << " Home/Away SoT %:   " << agg.home_sot_pct << "% / " << agg.away_sot_pct
              << "% | Home/Away Pass %: " << agg.home_pass_pct << "% / " << agg.away_pass_pct << "%\n";
    std::cout << " Passes/Match:      " << agg.passes_per_match
              << " | Saves/Match: " << agg.saves_per_match
              << " | Blocks: " << agg.shots_blocked_per_match
              << " | Woodwork: " << agg.woodwork_hits_per_match
              << " | xG/Match: " << std::setprecision(2) << agg.xg_per_match << "\n";
    std::cout << std::setprecision(1);
    std::cout << " Interceptions:     " << agg.interceptions_per_match
              << " | Tackles: " << agg.tackles_per_match
              << " | Corners: " << agg.corners_per_match
              << " | Throws: " << agg.throw_ins_per_match
              << " | GK: " << agg.goal_kicks_per_match << "\n";
    std::cout << "------------------------------------------------------------------------\n";
    std::cout << " [Secondary Diagnostics]\n";
    std::cout << std::setprecision(2);
    std::cout << " xG / Goals Ratio:  " << agg.xg_to_goals_ratio << "x"
              << " | Avg Shot Dist: " << agg.avg_shot_distance_m << " m\n";
    std::cout << std::setprecision(1);
    std::cout << " Shot Zones (/m):   6-yd=" << agg.shots_six_yard_per_match
              << " | PenArea=" << agg.shots_pen_area_per_match
              << " | Outside=" << agg.shots_outside_box_per_match << "\n";
    std::cout << std::setprecision(2);
    std::cout << " Goal Types (/m):   Open=" << agg.goals_open_play_per_match
              << " | Corner=" << agg.goals_corner_per_match
              << " | FK=" << agg.goals_free_kick_per_match
              << " | Pen=" << agg.goals_penalty_per_match
              << " | OG=" << agg.own_goals_per_match << "\n";
    std::cout << std::setprecision(1);
    std::cout << " Turnovers (/m):    TrueInt=" << agg.interceptions_per_match
              << " | LooseRec=" << agg.loose_recoveries_per_match
              << " | TackAtt=" << agg.tackle_attempts_per_match
              << " | TackWon=" << agg.tackles_per_match
              << " | OutLoss=" << agg.out_of_play_losses_per_match << "\n";
    std::cout << " Tempo & Phase:     Seqs=" << agg.poss_sequences_per_match
              << " | Pass/Seq=" << std::setprecision(2) << agg.passes_per_sequence
              << " | StopTicks=" << std::setprecision(0) << agg.stop_ticks_per_match
              << " (" << std::setprecision(1)
              << "In=" << agg.phase_pct[0] << "% "
              << "Out=" << agg.phase_pct[1] << "% "
              << "AT=" << agg.phase_pct[2] << "% "
              << "DT=" << agg.phase_pct[3] << "%)\n";
    if (agg.fouls_per_match > 0.0 || agg.offsides_per_match > 0.0 ||
        agg.aerial_duels_per_match > 0.0 || agg.subs_per_match > 0.0) {
        const double pen_pct = (agg.penalties_per_match > 1e-6)
            ? (100.0 * agg.penalties_scored_per_match / agg.penalties_per_match)
            : 0.0;
        std::cout << std::setprecision(2);
        std::cout << " Laws & Subs (/m):  Fouls=" << agg.fouls_per_match
                  << " | YC=" << agg.yellow_cards_per_match
                  << " | RC=" << agg.red_cards_per_match
                  << " | Off=" << agg.offsides_per_match
                  << " | FK=" << agg.free_kicks_per_match
                  << " | Pen=" << agg.penalties_per_match
                  << " (" << std::setprecision(1) << pen_pct << "%)"
                  << std::setprecision(2)
                  << " | Aerial=" << agg.aerial_duels_per_match
                  << " (HdS=" << agg.headed_shots_per_match
                  << " HdG=" << agg.headed_goals_per_match << ")"
                  << " | Subs=" << agg.subs_per_match
                  << " | Stop=" << std::setprecision(2) << agg.stoppage_min_h1
                  << "/" << agg.stoppage_min_h2 << "m\n";
    }
    static constexpr std::array<const char*, 6> ROLE_NAMES = {
        "GK", "CB", "FB", "MID", "WNG", "FWD"
    };
    std::cout << " Role Summary (/m, combined both teams):\n";
    for (std::size_t r = 0; r < 6u; ++r) {
        std::cout << "   " << std::left << std::setw(4) << ROLE_NAMES[r]
                  << std::right << std::setprecision(2)
                  << " Shots=" << std::setw(5) << agg.role_shots_per_match[r]
                  << " Goals=" << std::setw(4) << agg.role_goals_per_match[r]
                  << std::setprecision(1)
                  << " Pass=" << std::setw(5) << agg.role_passes_per_match[r]
                  << " (" << std::setw(4) << agg.role_pass_pct[r] << "%)"
                  << " Tack=" << std::setw(4) << agg.role_tackles_per_match[r]
                  << " Int=" << std::setw(4) << agg.role_interceptions_per_match[r] << "\n";
    }
    std::cout << std::left;
    std::cout << "========================================================================\n";
}

} // namespace fm::cli

