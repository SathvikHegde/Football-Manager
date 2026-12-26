#include "test_framework.hpp"
#include "fm/math/det_math.hpp"
#include "fm/math/rng.hpp"
#include "fm/model/match_state.hpp"
#include "fm/engine/match_simulator.hpp"
#include "fm/engine/pitch.hpp"
#include "fm/recording/checkpoint_manager.hpp"
#include "fm/recording/match_recording.hpp"
#include <cmath>
#include <cstring>
#include <iomanip>
#include <iostream>

TEST_CASE("PRNG Determinism - Identical Seeds Produce Identical Sequences", "[determinism]") {
    const uint64_t seed = 0xDEADBEEFULL;

    fm::RngState rng1(seed);
    fm::RngState rng2(seed);

    for (int i = 0; i < 1000; ++i) {
        uint32_t val1 = rng1.next_u32();
        uint32_t val2 = rng2.next_u32();
        REQUIRE(val1 == val2);

        float f1 = rng1.next_float();
        float f2 = rng2.next_float();
        REQUIRE(f1 == f2);
        REQUIRE(f1 >= 0.0f);
        REQUIRE(f1 < 1.0f);

        float g1 = rng1.next_gaussian(0.0f, 1.0f);
        float g2 = rng2.next_gaussian(0.0f, 1.0f);
        REQUIRE(g1 == g2);
    }
}

TEST_CASE("Simulation Tick Determinism Across Runs", "[determinism]") {
    fm::MatchSimulator sim1;
    fm::MatchSimulator sim2;

    fm::MatchState state1{};
    fm::MatchState state2{};

    sim1.initialize_match(state1, 42ULL);
    sim2.initialize_match(state2, 42ULL);

    for (int tick = 0; tick < 500; ++tick) {
        sim1.step_tick(state1);
        sim2.step_tick(state2);

        REQUIRE(state1.tick == state2.tick);
        REQUIRE(state1.score_home == state2.score_home);
        REQUIRE(state1.score_away == state2.score_away);
        REQUIRE(state1.ball.position == state2.ball.position);
        REQUIRE(state1.rng.state == state2.rng.state);
    }
}

TEST_CASE("Stage 3 DoD - Full Match Bit-Identical Determinism Across 108000 Frames (0xDEADBEEF)", "[determinism]") {
    fm::MatchSimulator sim1;
    fm::MatchSimulator sim2;
    fm::MatchState state1{};
    fm::MatchState state2{};
    fm::MatchRecording rec1;
    fm::MatchRecording rec2;
    fm::CheckpointManager cp1;
    fm::CheckpointManager cp2;

    sim1.initialize_match(state1, 0xDEADBEEFULL, fm::FormationId::F_442, fm::FormationId::F_433);
    sim2.initialize_match(state2, 0xDEADBEEFULL, fm::FormationId::F_442, fm::FormationId::F_433);

    sim1.simulate_match(state1, rec1, cp1, fm::Pitch::TICKS_SAFETY_CAP);
    sim2.simulate_match(state2, rec2, cp2, fm::Pitch::TICKS_SAFETY_CAP);

    REQUIRE(rec1.frame_count() >= fm::Pitch::TICKS_FULL_TIME);
    REQUIRE(rec1.frame_count() <= fm::Pitch::TICKS_SAFETY_CAP);
    REQUIRE(rec1.frame_count() == rec2.frame_count());
    REQUIRE(state1.play_state == fm::PlayState::FullTime);
    REQUIRE(cp1.count() >= 90);
    REQUIRE(cp1.count() == cp2.count());
    REQUIRE(state1 == state2);
    REQUIRE(rec1.events().size() == rec2.events().size());

    for (std::size_t e = 0; e < rec1.events().size(); ++e) {
        REQUIRE(rec1.events()[e] == rec2.events()[e]);
    }

    for (std::size_t t = 0; t < rec1.frame_count(); ++t) {
        const auto s1 = rec1.get_frame_span(t);
        const auto s2 = rec2.get_frame_span(t);
        REQUIRE(s1.size() == fm::FLOATS_PER_FRAME);
        REQUIRE(s2.size() == fm::FLOATS_PER_FRAME);
        REQUIRE(std::memcmp(s1.data(), s2.data(), fm::FLOATS_PER_FRAME * sizeof(float)) == 0);
        for (std::size_t k = 0; k < fm::FLOATS_PER_FRAME; ++k) {
            REQUIRE(s1[k] == s2[k]);
        }
        REQUIRE(rec1.get_frame_meta(t) == rec2.get_frame_meta(t));
    }
}

TEST_CASE("Distinct Seeds Produce Divergent Match Simulations", "[determinism]") {
    fm::MatchSimulator sim1;
    fm::MatchSimulator sim2;
    fm::MatchState state1{};
    fm::MatchState state2{};
    fm::MatchRecording rec1;
    fm::MatchRecording rec2;

    sim1.initialize_match(state1, 0xDEADBEEFULL);
    sim2.initialize_match(state2, 0xCAFEBABEULL);

    sim1.simulate_match(state1, rec1, 2400);
    sim2.simulate_match(state2, rec2, 2400);

    REQUIRE(rec1.frame_count() == 2400);
    REQUIRE(rec2.frame_count() == 2400);

    int diff_frames = 0;
    for (std::size_t t = 0; t < 2400; ++t) {
        if (std::memcmp(rec1.get_frame(t).data.data(),
                        rec2.get_frame(t).data.data(),
                        fm::FLOATS_PER_FRAME * sizeof(float)) != 0) {
            diff_frames++;
        }
    }
    REQUIRE(diff_frames > 1000);
}

TEST_CASE("Phase R3 - Deterministic Math Accuracy Across Full Domain", "[determinism]") {
    // sin / cos across [-100, 100] and extended range
    for (int i = -2000; i <= 2000; ++i) {
        const float x = static_cast<float>(i) * 0.05f;
        REQUIRE(std::abs(fm::math::sin(x) - std::sin(x)) < 1e-5f);
        REQUIRE(std::abs(fm::math::cos(x) - std::cos(x)) < 1e-5f);
    }
    for (float x : {-6500.0f, -1234.5f, 1234.5f, 6500.0f, 12345.67f}) {
        REQUIRE(std::abs(fm::math::sin(x) - std::sin(x)) < 1e-5f);
        REQUIRE(std::abs(fm::math::cos(x) - std::cos(x)) < 1e-5f);
    }

    // atan2 across all octants and origin/axes
    REQUIRE(fm::math::atan2(0.0f, 0.0f) == 0.0f);
    for (int iy = -20; iy <= 20; ++iy) {
        for (int ix = -20; ix <= 20; ++ix) {
            if (ix == 0 && iy == 0) continue;
            const float x = static_cast<float>(ix) * 0.37f;
            const float y = static_cast<float>(iy) * 0.41f;
            REQUIRE(std::abs(fm::math::atan2(y, x) - std::atan2(y, x)) < 1e-5f);
        }
    }

    // log across subnormals, [1e-7, 1e6], and exact powers of 2
    for (float v : {1e-40f, 1e-38f, 1e-7f, 1e-4f, 0.25f, 0.5f, 0.70710678f, 1.0f, 1.41421356f, 2.0f, 10.0f, 1e3f, 1e6f}) {
        REQUIRE(std::abs(fm::math::log(v) - std::log(v)) < 1e-5f);
    }
    for (int i = 1; i <= 500; ++i) {
        const float v = static_cast<float>(i) * 0.031f;
        REQUIRE(std::abs(fm::math::log(v) - std::log(v)) < 1e-5f);
    }

    // exp across negative, zero, positive, and overflow/underflow boundaries
    REQUIRE(fm::math::exp(0.0f) == 1.0f);
    REQUIRE(fm::math::exp(-120.0f) == 0.0f);
    for (int i = -100; i <= 100; ++i) {
        const float x = static_cast<float>(i) * 0.1f;
        const float ref = std::exp(x);
        const float got = fm::math::exp(x);
        const float tol = std::max(1e-5f, ref * 1e-5f);
        REQUIRE(std::abs(got - ref) < tol);
    }
    for (float x : {-88.0f, -50.0f, -10.0f, -0.3465f, 0.3465f, 10.0f, 50.0f, 88.0f}) {
        const float ref = std::exp(x);
        const float got = fm::math::exp(x);
        const float tol = std::max(1e-5f, ref * 1e-5f);
        REQUIRE(std::abs(got - ref) < tol);
    }
}

TEST_CASE("Phase R3 - Cross-OS FNV-1a Match Recording Hash (2400 Ticks, 0xDEADBEEF)", "[determinism]") {
    fm::MatchSimulator sim;
    fm::MatchState state{};
    fm::MatchRecording rec;

    sim.initialize_match(state, 0xDEADBEEFULL, fm::FormationId::F_442, fm::FormationId::F_433);
    sim.simulate_match(state, rec, 2400);
    REQUIRE(rec.frame_count() == 2400);

    uint64_t hash = 14695981039346656037ULL;
    for (std::size_t t = 0; t < rec.frame_count(); ++t) {
        const auto span = rec.get_frame_span(t);
        const auto* bytes = reinterpret_cast<const uint8_t*>(span.data());
        const std::size_t byte_len = span.size() * sizeof(float);
        for (std::size_t b = 0; b < byte_len; ++b) {
            hash ^= static_cast<uint64_t>(bytes[b]);
            hash *= 1099511628211ULL;
        }
    }

    std::cout << "  [Cross-OS FNV-1a Hash] 2400 ticks (0xDEADBEEF): 0x"
              << std::hex << std::setw(16) << std::setfill('0') << hash << std::dec << "\n";
    REQUIRE(hash == 0xc39a06ab8c98b2cbULL);
}
