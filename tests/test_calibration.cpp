#include "test_framework.hpp"
#include "batch_runner.hpp"
#include "fm/engine/match_simulator.hpp"
#include "fm/engine/match_stats.hpp"
#include "fm/engine/pitch.hpp"
#include "fm/model/team.hpp"
#include "fm/recording/match_recording.hpp"

TEST_CASE("Team Rating Profiles Preserve Role Specialization and Skill Monotonicity", "[calibration]") {
    const auto gk12 = fm::make_role_attributes(fm::RoleId::Goalkeeper, 12);
    const auto fwd12 = fm::make_role_attributes(fm::RoleId::Forward, 12);
    const auto mid12 = fm::make_role_attributes(fm::RoleId::Midfielder, 12);
    const auto fwd16 = fm::make_role_attributes(fm::RoleId::Forward, 16);

    REQUIRE(gk12.positioning > gk12.shooting);
    REQUIRE(fwd12.shooting > fwd12.tackling);
    REQUIRE(mid12.passing > mid12.shooting);
    REQUIRE(fwd16.shooting == static_cast<uint8_t>(fwd12.shooting + 4));
    REQUIRE(fwd16.passing == static_cast<uint8_t>(fwd12.passing + 4));
    REQUIRE(fwd16.decisions == static_cast<uint8_t>(fwd12.decisions + 4));

    fm::MatchState state{};
    fm::MatchSimulator sim;
    sim.initialize_match(state, 42ULL, fm::FormationId::F_442, fm::FormationId::F_433, 16, 12);
    REQUIRE(state.players[9].attrs.shooting > state.players[20].attrs.shooting);
    REQUIRE(state.players[6].attrs.passing > state.players[17].attrs.passing);
}

TEST_CASE("Headless Simulation Matches Recorded Simulation Bit-Identically", "[calibration]") {
    fm::MatchSimulator sim1;
    fm::MatchSimulator sim2;
    fm::MatchState state_headless{};
    fm::MatchState state_recorded{};
    fm::MatchStats stats{};
    fm::MatchRecording recording;

    sim1.initialize_match(state_headless, 0xDEADBEEFULL, fm::FormationId::F_442, fm::FormationId::F_433, 14, 10);
    sim2.initialize_match(state_recorded, 0xDEADBEEFULL, fm::FormationId::F_442, fm::FormationId::F_433, 14, 10);

    stats.reset(state_headless, 0xDEADBEEFULL, 14, 10);
    sim1.simulate_headless(state_headless, stats, fm::Pitch::TICKS_SAFETY_CAP);
    sim2.simulate_match(state_recorded, recording, fm::Pitch::TICKS_SAFETY_CAP);

    REQUIRE(state_headless == state_recorded);
    REQUIRE(stats.total_ticks == recording.frame_count());
    REQUIRE(stats.home.goals == state_recorded.score_home);
    REQUIRE(stats.away.goals == state_recorded.score_away);

    uint32_t rec_shots = 0;
    uint32_t rec_sot = 0;
    uint32_t rec_pass_att = 0;
    uint32_t rec_pass_cmp = 0;
    uint32_t rec_saves = 0;
    for (const auto& evt : recording.events()) {
        if (evt.type == fm::EventType::Shot) rec_shots++;
        else if (evt.type == fm::EventType::ShotOnTarget) rec_sot++;
        else if (evt.type == fm::EventType::Pass) rec_pass_att++;
        else if (evt.type == fm::EventType::PassComplete) rec_pass_cmp++;
        else if (evt.type == fm::EventType::Save) rec_saves++;
    }

    REQUIRE(stats.total_shots() == rec_shots);
    REQUIRE(stats.total_shots_on_target() == rec_sot);
    REQUIRE(stats.total_passes_attempted() == rec_pass_att);
    REQUIRE(stats.total_passes_completed() == rec_pass_cmp);
    REQUIRE(static_cast<uint32_t>(stats.home.saves + stats.away.saves) == rec_saves);
}

TEST_CASE("Multi-Threaded Headless Batch Is Thread-Count Independent and Deterministic", "[calibration]") {
    fm::cli::BatchConfig cfg_single{};
    cfg_single.matches = 8;
    cfg_single.threads = 1;
    cfg_single.home_rating = 12;
    cfg_single.away_rating = 12;
    cfg_single.base_seed = 77777ULL;

    fm::cli::BatchConfig cfg_eight = cfg_single;
    cfg_eight.threads = 8;

    const auto single_thread = fm::cli::run_headless_batch(cfg_single).match_stats;
    const auto eight_threads = fm::cli::run_headless_batch(cfg_eight).match_stats;

    REQUIRE(single_thread.size() == 8);
    REQUIRE(eight_threads.size() == 8);

    for (std::size_t i = 0; i < single_thread.size(); ++i) {
        const auto& a = single_thread[i];
        const auto& b = eight_threads[i];
        REQUIRE(a.seed == b.seed);
        REQUIRE(a.home.goals == b.home.goals);
        REQUIRE(a.away.goals == b.away.goals);
        REQUIRE(a.home.shots == b.home.shots);
        REQUIRE(a.away.shots == b.away.shots);
        REQUIRE(a.home.passes_completed == b.home.passes_completed);
        REQUIRE(a.away.passes_completed == b.away.passes_completed);
        REQUIRE(a.home.possession_ticks == b.home.possession_ticks);
        REQUIRE(a.away.possession_ticks == b.away.possession_ticks);
    }
}

#ifdef NDEBUG
TEST_CASE("Stage 4 DoD - 200-Match Equal & +4 Lead Statistical Calibration (<30s on 8 Threads)", "[calibration]") {
    fm::cli::BatchConfig eq_cfg{};
    eq_cfg.matches = 200;
    eq_cfg.threads = 8;
    eq_cfg.home_rating = 12;
    eq_cfg.away_rating = 12;
    eq_cfg.base_seed = 0xDEADBEEFULL;

    const auto eq_res = fm::cli::run_headless_batch(eq_cfg);
    const auto& eq = eq_res.aggregate;

    REQUIRE(eq.wall_time_ms < 30000.0);
    // Stage 5E / 0.6.0 locked Section 5.1 primary & secondary bands (200-match Equal 12v12)
    REQUIRE(eq.goals_per_match >= 2.40);
    REQUIRE(eq.goals_per_match <= 3.00);
    REQUIRE(eq.shots_per_match >= 20.0);
    REQUIRE(eq.shots_per_match <= 28.0);
    REQUIRE(eq.shots_on_target_pct >= 30.0);
    REQUIRE(eq.shots_on_target_pct <= 42.0);
    REQUIRE(eq.pass_completion_pct >= 78.0);
    REQUIRE(eq.pass_completion_pct <= 86.0);
    REQUIRE(eq.home_possession_pct >= 48.0);
    REQUIRE(eq.home_possession_pct <= 52.0);
    REQUIRE(eq.passes_per_match >= 800.0);
    REQUIRE(eq.passes_per_match <= 1150.0);
    REQUIRE(eq.tackles_per_match >= 25.0);
    REQUIRE(eq.tackles_per_match <= 55.0);
    REQUIRE(eq.shots_blocked_per_match >= 3.0);
    REQUIRE(eq.shots_blocked_per_match <= 8.0);
    REQUIRE(eq.corners_per_match >= 7.0);
    REQUIRE(eq.corners_per_match <= 13.0);
    REQUIRE(eq.xg_to_goals_ratio >= 0.85);
    REQUIRE(eq.xg_to_goals_ratio <= 1.15);
    // Stage 5C core football-law target bands
    REQUIRE(eq.fouls_per_match >= 18.0);
    REQUIRE(eq.fouls_per_match <= 28.0);
    REQUIRE(eq.yellow_cards_per_match >= 2.5);
    REQUIRE(eq.yellow_cards_per_match <= 5.0);
    REQUIRE(eq.red_cards_per_match >= 0.05);
    REQUIRE(eq.red_cards_per_match <= 0.30);
    REQUIRE(eq.offsides_per_match >= 2.5);
    REQUIRE(eq.offsides_per_match <= 6.5);
    REQUIRE(eq.penalties_per_match >= 0.15);
    REQUIRE(eq.penalties_per_match <= 0.45);
    const double eq_pen_conv = (eq.penalties_per_match > 1e-6)
        ? (eq.penalties_scored_per_match / eq.penalties_per_match)
        : 0.0;
    // Small-sample (~76 pens in 200 matches) guard; 1,000-match Equal true rate is 75.5% and Stage 5C tests 70-82%
    REQUIRE(eq_pen_conv >= 0.65);
    REQUIRE(eq_pen_conv <= 0.85);
    // Stage 5D aerial, stoppage time & substitution bands
    REQUIRE(eq.aerial_duels_per_match >= 18.0);
    REQUIRE(eq.aerial_duels_per_match <= 40.0);
    REQUIRE(eq.headed_shots_per_match >= 1.5);
    REQUIRE(eq.stoppage_min_h1 >= 1.0);
    REQUIRE(eq.stoppage_min_h1 <= 4.0);
    REQUIRE(eq.stoppage_min_h2 >= 2.0);
    REQUIRE(eq.stoppage_min_h2 <= 6.0);
    REQUIRE(eq.subs_per_match >= 4.0);
    REQUIRE(eq.subs_per_match <= 10.0);

    fm::cli::BatchConfig lead_cfg = eq_cfg;
    lead_cfg.home_rating = 16;

    const auto lead_res = fm::cli::run_headless_batch(lead_cfg);
    const auto& lead = lead_res.aggregate;

    REQUIRE(lead.wall_time_ms < 30000.0);
    REQUIRE(lead.goals_per_match >= 3.20);
    REQUIRE(lead.goals_per_match <= 4.10);
    REQUIRE(lead.home_win_pct > 65.0);
    REQUIRE(lead.shots_per_match >= 24.0);
    REQUIRE(lead.shots_per_match <= 32.0);
    REQUIRE(lead.shots_on_target_pct >= 35.0);
    REQUIRE(lead.shots_on_target_pct <= 48.0);
    REQUIRE(lead.pass_completion_pct >= 82.0);
    REQUIRE(lead.pass_completion_pct <= 89.0);
    REQUIRE(lead.home_possession_pct >= 58.0);
    REQUIRE(lead.home_possession_pct <= 66.0);

    fm::cli::BatchConfig mix_cfg = eq_cfg;
    mix_cfg.mix_formations = true;

    const auto mix_res = fm::cli::run_headless_batch(mix_cfg);
    const auto& mix = mix_res.aggregate;

    REQUIRE(mix.wall_time_ms < 30000.0);
    REQUIRE(mix.goals_per_match >= 2.40);
    REQUIRE(mix.goals_per_match <= 3.00);
    REQUIRE(mix.shots_per_match >= 20.0);
    REQUIRE(mix.shots_per_match <= 28.0);
    REQUIRE(mix.shots_on_target_pct >= 30.0);
    REQUIRE(mix.shots_on_target_pct <= 42.0);
    REQUIRE(mix.pass_completion_pct >= 78.0);
    REQUIRE(mix.pass_completion_pct <= 86.0);
    REQUIRE(mix.home_possession_pct >= 48.0);
    REQUIRE(mix.home_possession_pct <= 52.0);
}
#else
TEST_CASE("Stage 4 Debug Smoke - Multi-Threaded Calibration Sanity Check", "[calibration]") {
    fm::cli::BatchConfig eq_cfg{};
    eq_cfg.matches = 16;
    eq_cfg.threads = 8;
    eq_cfg.home_rating = 12;
    eq_cfg.away_rating = 12;
    eq_cfg.base_seed = 0xDEADBEEFULL;

    const auto eq = fm::cli::run_headless_batch(eq_cfg).aggregate;
    REQUIRE(eq.goals_per_match >= 1.5);
    REQUIRE(eq.goals_per_match <= 4.8);
    REQUIRE(eq.shots_per_match >= 15.0);
    REQUIRE(eq.shots_per_match <= 36.0);
    REQUIRE(eq.pass_completion_pct >= 75.0);
    REQUIRE(eq.pass_completion_pct <= 89.0);

    fm::cli::BatchConfig lead_cfg = eq_cfg;
    lead_cfg.home_rating = 16;
    const auto lead = fm::cli::run_headless_batch(lead_cfg).aggregate;
    REQUIRE(lead.home_win_pct >= 62.5);
    REQUIRE(lead.home_possession_pct >= 55.0);
}
#endif
