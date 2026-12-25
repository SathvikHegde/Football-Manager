#include "test_framework.hpp"
#include "fm/ai/utility_ai.hpp"
#include "fm/engine/match_simulator.hpp"
#include "fm/engine/pitch.hpp"
#include "fm/model/tactics.hpp"
#include "fm/recording/checkpoint_manager.hpp"
#include "fm/recording/frame_snapshot.hpp"
#include "fm/recording/match_recording.hpp"
#include <cmath>
#include <cstring>

namespace {

bool frames_byte_identical(const fm::MatchRecording& a,
                           const fm::MatchRecording& b,
                           std::size_t begin_idx,
                           std::size_t end_idx) {
    for (std::size_t t = begin_idx; t < end_idx; ++t) {
        const auto sa = a.get_frame_span(t);
        const auto sb = b.get_frame_span(t);
        if (std::memcmp(sa.data(), sb.data(), fm::FLOATS_PER_FRAME * sizeof(float)) != 0) {
            return false;
        }
    }
    return true;
}

std::size_t count_divergent_frames(const fm::MatchRecording& a,
                                   const fm::MatchRecording& b,
                                   std::size_t begin_idx,
                                   std::size_t end_idx) {
    std::size_t count = 0;
    for (std::size_t t = begin_idx; t < end_idx; ++t) {
        const auto sa = a.get_frame_span(t);
        const auto sb = b.get_frame_span(t);
        if (std::memcmp(sa.data(), sb.data(), fm::FLOATS_PER_FRAME * sizeof(float)) != 0) {
            count++;
        }
    }
    return count;
}

} // namespace

TEST_CASE("Checkpoint Manager Rollback State Retrieval", "[rollback]") {
    fm::CheckpointManager mgr;

    fm::MatchState s0{};
    s0.tick = 0;
    mgr.save_checkpoint(s0);

    fm::MatchState s1200{};
    s1200.tick = 1200;
    mgr.save_checkpoint(s1200);

    fm::MatchState s2400{};
    s2400.tick = 2400;
    mgr.save_checkpoint(s2400);

    REQUIRE(mgr.count() == 3);
    REQUIRE(mgr.has_checkpoint_at(0));
    REQUIRE(mgr.has_checkpoint_at(1200));
    REQUIRE_FALSE(mgr.has_checkpoint_at(1500));

    // Rollback at tick 1500 should find checkpoint at tick 1200
    const auto* nearest = mgr.get_nearest_checkpoint(1500);
    REQUIRE(nearest != nullptr);
    REQUIRE(nearest->tick == 1200);

    // Rollback at tick 500 should find checkpoint at tick 0
    nearest = mgr.get_nearest_checkpoint(500);
    REQUIRE(nearest != nullptr);
    REQUIRE(nearest->tick == 0);

    // Truncate after tick 1200
    mgr.truncate_after(1200);
    REQUIRE(mgr.count() == 2);
    REQUIRE(mgr.get_nearest_checkpoint(3000)->tick == 1200);
}

TEST_CASE("Flat Frame Snapshot Serialization 93 Floats Wire Format", "[rollback]") {
    fm::MatchState state{};
    state.tick = 42;
    state.ball.position = fm::Vec3{1.0f, 2.0f, 3.0f};
    state.ball.owner_slot = 7;

    state.players[0].position = fm::Vec2{-50.0f, 0.0f};
    state.players[0].facing_rad = 1.57f;
    state.players[0].stamina_pct = 0.95f;

    fm::FrameSnapshot snap = fm::FrameSnapshot::from_state(state);

    REQUIRE(snap.data[0] == 42.0f);
    REQUIRE(snap.data[1] == 1.0f);
    REQUIRE(snap.data[2] == 2.0f);
    REQUIRE(snap.data[3] == 3.0f);
    REQUIRE(snap.data[4] == 7.0f);

    // Player 0 at index 5..8
    REQUIRE(snap.data[5] == -50.0f);
    REQUIRE(snap.data[6] == 0.0f);
    REQUIRE(snap.data[7] == 1.57f);
    REQUIRE(snap.data[8] == 0.95f);
}

TEST_CASE("Stage 3 DoD - Checkpoint Interval & Identical Minute-60 Rollback Byte-Identical", "[rollback]") {
    constexpr uint32_t MINUTE_60_TICK = 60u * 60u * 20u; // 72,000 ticks

    fm::MatchSimulator sim;
    fm::MatchState state{};
    fm::MatchRecording recording;
    fm::CheckpointManager checkpoints;

    sim.initialize_match(state, 0xDEADBEEFULL, fm::FormationId::F_442, fm::FormationId::F_433);
    sim.simulate_match(state, recording, checkpoints, fm::Pitch::TICKS_SAFETY_CAP);

    const std::size_t total_frames = recording.frame_count();
    const std::size_t expected_cps = checkpoints.count();
    // Verify >= 90 checkpoints captured (every 1,200 ticks: 0, 1200, ...) within budget
    REQUIRE(total_frames >= fm::Pitch::TICKS_FULL_TIME);
    REQUIRE(total_frames <= fm::Pitch::TICKS_SAFETY_CAP);
    REQUIRE(expected_cps >= 90);
    REQUIRE(checkpoints.has_checkpoint_at(0));
    REQUIRE(checkpoints.has_checkpoint_at(MINUTE_60_TICK));
    REQUIRE(checkpoints.has_checkpoint_at(106800));
    REQUIRE(checkpoints.memory_bytes() < 512u * 1024u);
    REQUIRE(checkpoints.get_nearest_checkpoint(MINUTE_60_TICK)->tick == MINUTE_60_TICK);
    REQUIRE(checkpoints.get_nearest_checkpoint(MINUTE_60_TICK + 500u)->tick == MINUTE_60_TICK);

    const fm::MatchRecording baseline_rec = recording;
    const fm::MatchState baseline_state = state;

    // Pause at minute 60, apply IDENTICAL tactical config (Home: 4-4-2, line 0.5, press 0.5), and resimulate
    const bool ok = sim.rollback_and_resimulate(
        state, recording, checkpoints, MINUTE_60_TICK,
        0, fm::FormationId::F_442, 0.5f, 0.5f, fm::Pitch::TICKS_SAFETY_CAP);

    REQUIRE(ok);
    REQUIRE(recording.frame_count() == total_frames);
    REQUIRE(checkpoints.count() == expected_cps);
    REQUIRE(state == baseline_state);
    REQUIRE(recording.events().size() == baseline_rec.events().size());

    for (std::size_t e = 0; e < baseline_rec.events().size(); ++e) {
        REQUIRE(recording.events()[e] == baseline_rec.events()[e]);
    }

    REQUIRE(frames_byte_identical(recording, baseline_rec, 0, total_frames));
    for (std::size_t t = 0; t < total_frames; ++t) {
        REQUIRE(recording.get_frame_meta(t) == baseline_rec.get_frame_meta(t));
    }
}

TEST_CASE("Stage 3 DoD - Mutated Minute-60 Tactics (Low Block -> High Press) Diverges From Minute 60", "[rollback]") {
    constexpr uint32_t MINUTE_60_TICK = 60u * 60u * 20u; // 72,000 ticks

    fm::MatchSimulator sim;
    fm::MatchState state{};
    fm::MatchRecording recording;
    fm::CheckpointManager checkpoints;

    // Start Home in a deep low block (5-3-2, defensive_line=0.15, pressing=0.15)
    sim.initialize_match(state, 0xDEADBEEFULL, fm::FormationId::F_532, fm::FormationId::F_433);
    fm::apply_tactical_change(state, 0, fm::FormationId::F_532, 0.15f, 0.15f);
    sim.simulate_match(state, recording, checkpoints, fm::Pitch::TICKS_SAFETY_CAP);

    REQUIRE(recording.frame_count() >= fm::Pitch::TICKS_FULL_TIME);
    const fm::MatchRecording low_block_rec = recording;

    // Pause at minute 60, switch Home to high press 4-3-3 (defensive_line=0.90, pressing=0.95), resimulate
    const bool ok = sim.rollback_and_resimulate(
        state, recording, checkpoints, MINUTE_60_TICK,
        0, fm::FormationId::F_433, 0.90f, 0.95f, fm::Pitch::TICKS_SAFETY_CAP);

    REQUIRE(ok);
    REQUIRE(recording.frame_count() >= fm::Pitch::TICKS_FULL_TIME);
    REQUIRE(checkpoints.count() >= 90);

    // Pre-minute-60 frames [0 .. 71999] must remain 100% byte-identical
    REQUIRE(frames_byte_identical(recording, low_block_rec, 0, MINUTE_60_TICK));

    // Post-minute-60 frames must diverge meaningfully
    const std::size_t cmp_end = std::min(recording.frame_count(), low_block_rec.frame_count());
    const std::size_t divergent = count_divergent_frames(
        recording, low_block_rec, MINUTE_60_TICK, cmp_end);
    REQUIRE(divergent > 30000);

    // Verify tactical metadata & TacticalChange event at minute 60
    const auto& post_meta = recording.get_frame_meta(MINUTE_60_TICK);
    REQUIRE(post_meta.home_formation == fm::FormationId::F_433);
    REQUIRE(post_meta.home_def_line_pct == 90);
    REQUIRE(post_meta.home_press_pct == 95);

    bool found_tactical_evt = false;
    for (const auto& evt : recording.events()) {
        if (evt.type == fm::EventType::TacticalChange && evt.tick == MINUTE_60_TICK) {
            found_tactical_evt = true;
            REQUIRE(evt.primary_slot == 0);
            REQUIRE(evt.secondary_slot == static_cast<int8_t>(fm::FormationId::F_433));
        }
    }
    REQUIRE(found_tactical_evt);
}

TEST_CASE("Mid-Checkpoint Rollback & Multi-Edit History Consistency", "[rollback]") {
    constexpr uint32_t TEST_LIMIT = 40000u; // > 33 minutes, crosses multiple 1,200-tick checkpoints
    constexpr uint32_t TICK_EDIT_A = 36500u; // Between checkpoints 36000 and 37200
    constexpr uint32_t TICK_EDIT_B = 36800u; // Also between checkpoints 36000 and 37200
    constexpr uint32_t TICK_EARLY  = 24000u; // Prior to both edits

    fm::MatchSimulator sim;
    fm::MatchState state{};
    fm::MatchRecording recording;
    fm::CheckpointManager checkpoints;

    sim.initialize_match(state, 0xDEADBEEFULL, fm::FormationId::F_442, fm::FormationId::F_433);
    sim.simulate_match(state, recording, checkpoints, TEST_LIMIT);
    REQUIRE(recording.frame_count() == TEST_LIMIT);

    const fm::MatchRecording baseline_rec = recording;

    // 1. Mid-checkpoint rollback at 36500 with identical tactics -> 100% byte-identical
    REQUIRE(sim.rollback_and_resimulate(
        state, recording, checkpoints, TICK_EDIT_A,
        0, fm::FormationId::F_442, 0.5f, 0.5f, TEST_LIMIT));
    REQUIRE(frames_byte_identical(recording, baseline_rec, 0, TEST_LIMIT));

    // 2. Edit A at 36500 (Home -> 4-3-3 high press)
    REQUIRE(sim.rollback_and_resimulate(
        state, recording, checkpoints, TICK_EDIT_A,
        0, fm::FormationId::F_433, 0.85f, 0.90f, TEST_LIMIT));
    const fm::MatchRecording edit_a_rec = recording;
    REQUIRE(frames_byte_identical(edit_a_rec, baseline_rec, 0, TICK_EDIT_A));
    REQUIRE(count_divergent_frames(edit_a_rec, baseline_rec, TICK_EDIT_A, TEST_LIMIT) > 3000);

    // 3. Edit B at 36800 (Away -> 5-3-2 low block): fast-forwards 36000 -> 36800 replaying Edit A at 36500!
    REQUIRE(sim.rollback_and_resimulate(
        state, recording, checkpoints, TICK_EDIT_B,
        1, fm::FormationId::F_532, 0.20f, 0.20f, TEST_LIMIT));
    REQUIRE(frames_byte_identical(recording, baseline_rec, 0, TICK_EDIT_A));
    REQUIRE(frames_byte_identical(recording, edit_a_rec, 0, TICK_EDIT_B));
    REQUIRE(count_divergent_frames(recording, edit_a_rec, TICK_EDIT_B, TEST_LIMIT) > 2500);

    // 4. Roll back earlier to 24000 -> discards abandoned future edits (36500 & 36800) cleanly
    REQUIRE(sim.rollback_and_resimulate(state, recording, checkpoints, TICK_EARLY, TEST_LIMIT));
    REQUIRE(frames_byte_identical(recording, baseline_rec, 0, TEST_LIMIT));
}

TEST_CASE("Phase R3 - Tactical Tempo Wiring Diverges Post-Minute-60 Simulation", "[rollback]") {
    constexpr uint32_t MINUTE_60_TICK = 60u * 60u * 20u; // 72,000 ticks

    fm::MatchSimulator sim;
    fm::MatchState state_slow{};
    fm::MatchRecording rec_slow;
    fm::CheckpointManager cp_slow;

    sim.initialize_match(state_slow, 0xDEADBEEFULL, fm::FormationId::F_442, fm::FormationId::F_433);
    sim.simulate_match(state_slow, rec_slow, cp_slow, fm::Pitch::TICKS_FULL_TIME);

    fm::MatchState state_fast = state_slow;
    fm::MatchRecording rec_fast = rec_slow;
    fm::CheckpointManager cp_fast = cp_slow;

    fm::TacticalConfig slow_cfg = fm::get_default_tactics(fm::FormationId::F_442);
    slow_cfg.tempo = 0.10f;
    fm::TacticalConfig fast_cfg = fm::get_default_tactics(fm::FormationId::F_442);
    fast_cfg.tempo = 0.90f;

    REQUIRE(sim.rollback_and_resimulate(
        state_slow, rec_slow, cp_slow, MINUTE_60_TICK, &slow_cfg, nullptr, fm::Pitch::TICKS_FULL_TIME));
    REQUIRE(sim.rollback_and_resimulate(
        state_fast, rec_fast, cp_fast, MINUTE_60_TICK, &fast_cfg, nullptr, fm::Pitch::TICKS_FULL_TIME));

    REQUIRE(frames_byte_identical(rec_slow, rec_fast, 0, MINUTE_60_TICK));
    const std::size_t divergent = count_divergent_frames(rec_slow, rec_fast, MINUTE_60_TICK, fm::Pitch::TICKS_FULL_TIME);
    REQUIRE(divergent > 5000);
}

TEST_CASE("Stage 5A - FrameMeta Stores Exact Passing Directness & Tempo Across Rollback", "[rollback]") {
    constexpr uint32_t MINUTE_60_TICK = 60u * 60u * 20u; // 72,000 ticks

    fm::MatchSimulator sim;
    fm::MatchState state{};
    fm::MatchRecording rec;
    fm::CheckpointManager cp;

    sim.initialize_match(state, 0xDEADBEEFULL, fm::FormationId::F_442, fm::FormationId::F_433);
    sim.simulate_match(state, rec, cp, fm::Pitch::TICKS_FULL_TIME);

    REQUIRE(rec.get_frame_meta(100).home_direct_pct == 50);
    REQUIRE(rec.get_frame_meta(100).home_tempo_pct == 50);
    REQUIRE(rec.get_frame_meta(100).away_direct_pct == 50);
    REQUIRE(rec.get_frame_meta(100).away_tempo_pct == 50);

    fm::TacticalConfig home_cfg = fm::get_default_tactics(fm::FormationId::F_442);
    home_cfg.passing_directness = 0.17f;
    home_cfg.tempo = 0.83f;
    fm::TacticalConfig away_cfg = fm::get_default_tactics(fm::FormationId::F_433);
    away_cfg.passing_directness = 0.91f;
    away_cfg.tempo = 0.24f;

    REQUIRE(sim.rollback_and_resimulate(
        state, rec, cp, MINUTE_60_TICK, &home_cfg, &away_cfg, fm::Pitch::TICKS_FULL_TIME));

    const auto& pre_meta = rec.get_frame_meta(MINUTE_60_TICK - 1);
    REQUIRE(pre_meta.home_direct_pct == 50);
    REQUIRE(pre_meta.home_tempo_pct == 50);
    REQUIRE(pre_meta.away_direct_pct == 50);
    REQUIRE(pre_meta.away_tempo_pct == 50);

    const auto& post_meta = rec.get_frame_meta(MINUTE_60_TICK);
    REQUIRE(post_meta.home_direct_pct == 17);
    REQUIRE(post_meta.home_tempo_pct == 83);
    REQUIRE(post_meta.away_direct_pct == 91);
    REQUIRE(post_meta.away_tempo_pct == 24);

    const auto& end_meta = rec.get_frame_meta(fm::Pitch::TICKS_FULL_TIME - 1);
    REQUIRE(end_meta.home_direct_pct == 17);
    REQUIRE(end_meta.home_tempo_pct == 83);
    REQUIRE(end_meta.away_direct_pct == 91);
    REQUIRE(end_meta.away_tempo_pct == 24);
}

TEST_CASE("Stage 5B - Passing Directness Alone Diverges Post-Minute-60 & Shifts Pass Distance", "[rollback]") {
    constexpr uint32_t MINUTE_60_TICK = 60u * 60u * 20u; // 72,000 ticks

    auto mean_home_pass_dist = [](const fm::MatchRecording& rec, uint32_t from_tick) -> double {
        double sum = 0.0;
        int count = 0;
        for (const auto& evt : rec.events()) {
            if (evt.tick < from_tick || evt.type != fm::EventType::Pass) continue;
            if (evt.primary_slot < 0 || evt.primary_slot >= 11) continue;
            if (evt.secondary_slot < 0 || evt.secondary_slot >= 11) continue;
            if (evt.tick == 0 || static_cast<std::size_t>(evt.tick - 1) >= rec.frame_count()) continue;
            const auto span = rec.get_frame_span(static_cast<std::size_t>(evt.tick - 1));
            const std::size_t rbase = 5u + static_cast<std::size_t>(evt.secondary_slot) * 4u;
            const float dx = span[rbase + 0] - evt.location.x;
            const float dy = span[rbase + 1] - evt.location.y;
            sum += std::sqrt(static_cast<double>(dx * dx + dy * dy));
            count++;
        }
        return (count > 0) ? (sum / static_cast<double>(count)) : 0.0;
    };

    fm::MatchSimulator sim;
    fm::MatchState state_short{};
    fm::MatchRecording rec_short;
    fm::CheckpointManager cp_short;

    sim.initialize_match(state_short, 0xDEADBEEFULL, fm::FormationId::F_442, fm::FormationId::F_433);
    sim.simulate_match(state_short, rec_short, cp_short, fm::Pitch::TICKS_FULL_TIME);

    fm::MatchState state_direct = state_short;
    fm::MatchRecording rec_direct = rec_short;
    fm::CheckpointManager cp_direct = cp_short;

    fm::TacticalConfig short_cfg = fm::get_default_tactics(fm::FormationId::F_442);
    short_cfg.passing_directness = 0.10f;
    fm::TacticalConfig direct_cfg = fm::get_default_tactics(fm::FormationId::F_442);
    direct_cfg.passing_directness = 0.90f;

    REQUIRE(sim.rollback_and_resimulate(
        state_short, rec_short, cp_short, MINUTE_60_TICK, &short_cfg, nullptr, fm::Pitch::TICKS_FULL_TIME));
    REQUIRE(sim.rollback_and_resimulate(
        state_direct, rec_direct, cp_direct, MINUTE_60_TICK, &direct_cfg, nullptr, fm::Pitch::TICKS_FULL_TIME));

    REQUIRE(frames_byte_identical(rec_short, rec_direct, 0, MINUTE_60_TICK));
    const std::size_t divergent = count_divergent_frames(rec_short, rec_direct, MINUTE_60_TICK, fm::Pitch::TICKS_FULL_TIME);
    REQUIRE(divergent > 5000);
    REQUIRE(rec_short.get_frame_meta(MINUTE_60_TICK).home_direct_pct == 10);
    REQUIRE(rec_direct.get_frame_meta(MINUTE_60_TICK).home_direct_pct == 90);

    const double avg_short = mean_home_pass_dist(rec_short, MINUTE_60_TICK);
    const double avg_direct = mean_home_pass_dist(rec_direct, MINUTE_60_TICK);
    REQUIRE(avg_direct > avg_short + 1.5);
}

TEST_CASE("Stage 5B - Team-Symmetric Off-Ball Loose-Ball Tie-Breaking", "[rollback]") {
    fm::MatchState state_home{};
    fm::MatchState state_away{};
    fm::MatchSimulator sim;
    sim.initialize_match(state_home, 100ULL, fm::FormationId::F_442, fm::FormationId::F_442);
    sim.initialize_match(state_away, 100ULL, fm::FormationId::F_442, fm::FormationId::F_442);

    // Park everyone far away except two equidistant outfield mates on each side
    for (auto* st : {&state_home, &state_away}) {
        st->play_state = fm::PlayState::OpenPlay;
        st->ball.owner_slot = -1;
        st->ball.last_touch_team = -1;
        st->ball.position = fm::Vec3{0.0f, 0.0f, 0.0f};
        st->ball.velocity = fm::Vec3{0.0f, 0.0f, 0.0f};
        for (std::size_t i = 0; i < 22; ++i) {
            st->players[i].position = fm::Vec2{(i < 11) ? -45.0f : 45.0f, 30.0f};
            st->players[i].action_cooldown_ticks = 0;
        }
    }

    // Both teams possess the loose ball so only the single closest mate (local slot 6) intercepts
    state_home.ball.last_touch_team = 0;
    state_away.ball.last_touch_team = 1;

    // Home local slots 6 & 7 equidistant from ball at (0, 0)
    state_home.players[6].position = fm::Vec2{-4.0f, -3.0f};
    state_home.players[7].position = fm::Vec2{-4.0f, 3.0f};
    // Away local slots 6 & 7 (global 17 & 18) mirrored identically
    state_away.players[17].position = fm::Vec2{4.0f, 3.0f};
    state_away.players[18].position = fm::Vec2{4.0f, -3.0f};

    fm::AI::evaluate_agent_utility(state_home, 6);
    fm::AI::evaluate_agent_utility(state_home, 7);
    fm::AI::evaluate_agent_utility(state_away, 17);
    fm::AI::evaluate_agent_utility(state_away, 18);

    // Both teams break exact ties identically by local slot (6 wins Intercept, 7 yields)
    REQUIRE(state_home.players[6].current_action == fm::ActionType::Intercept);
    REQUIRE(state_away.players[17].current_action == fm::ActionType::Intercept);
    REQUIRE(state_home.players[7].current_action != fm::ActionType::Intercept);
    REQUIRE(state_away.players[18].current_action != fm::ActionType::Intercept);
}

TEST_CASE("Stage 5D - Rollback Across Halftime & Stoppage Time Is Byte-Identical", "[rollback]") {
    fm::MatchSimulator sim;
    fm::MatchState state{};
    fm::MatchRecording rec;
    fm::CheckpointManager cp;

    sim.initialize_match(state, 0x5D5D5DULL, fm::FormationId::F_442, fm::FormationId::F_433);
    sim.simulate_match(state, rec, cp, fm::Pitch::TICKS_SAFETY_CAP);

    const std::size_t total_frames = rec.frame_count();
    REQUIRE(total_frames > fm::Pitch::TICKS_FULL_TIME);
    REQUIRE(state.half1_end_tick > fm::Pitch::TICKS_PER_HALF);
    REQUIRE(state.play_state == fm::PlayState::FullTime);

    const fm::MatchRecording baseline_rec = rec;
    const fm::MatchState baseline_state = state;

    // 1. Roll back right before HalfTime (inside 1H stoppage) and resimulate across HT + 2H + 2H stoppage
    const uint32_t pre_ht_tick = state.half1_end_tick - 200u;
    REQUIRE(sim.rollback_and_resimulate(
        state, rec, cp, pre_ht_tick, nullptr, nullptr, fm::Pitch::TICKS_SAFETY_CAP));
    REQUIRE(rec.frame_count() == total_frames);
    REQUIRE(state == baseline_state);
    REQUIRE(frames_byte_identical(rec, baseline_rec, 0, total_frames));

    // 2. Roll back inside 2H stoppage time (> 108000) and resimulate to FullTime
    const uint32_t in_h2_stoppage = fm::Pitch::TICKS_FULL_TIME + 1200u;
    if (in_h2_stoppage < static_cast<uint32_t>(total_frames)) {
        REQUIRE(sim.rollback_and_resimulate(
            state, rec, cp, in_h2_stoppage, nullptr, nullptr, fm::Pitch::TICKS_SAFETY_CAP));
        REQUIRE(rec.frame_count() == total_frames);
        REQUIRE(state == baseline_state);
        REQUIRE(frames_byte_identical(rec, baseline_rec, 0, total_frames));
    }
}

