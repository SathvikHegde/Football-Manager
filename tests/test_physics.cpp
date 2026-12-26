#include "test_framework.hpp"
#include "fm/math/vec2.hpp"
#include "fm/math/vec3.hpp"
#include "fm/engine/pitch.hpp"
#include "fm/engine/ball_physics.hpp"
#include "fm/engine/player_kinematics.hpp"
#include "fm/engine/match_simulator.hpp"
#include "fm/ai/execution.hpp"
#include "fm/recording/match_recording.hpp"
#include <cmath>

TEST_CASE("Vec2 Math & Geometry", "[physics]") {
    fm::Vec2 a{3.0f, 4.0f};
    REQUIRE(a.length_sq() == 25.0f);
    REQUIRE(a.length() == 5.0f);

    fm::Vec2 n = a.normalized();
    REQUIRE(std::abs(n.x - 0.6f) < 0.0001f);
    REQUIRE(std::abs(n.y - 0.8f) < 0.0001f);
    REQUIRE(std::abs(n.length() - 1.0f) < 0.0001f);

    fm::Vec2 b{1.0f, 2.0f};
    fm::Vec2 c = a + b;
    REQUIRE(c.x == 4.0f);
    REQUIRE(c.y == 6.0f);

    fm::Vec2 d = a - b;
    REQUIRE(d.x == 2.0f);
    REQUIRE(d.y == 2.0f);

    REQUIRE(a.dot(b) == 11.0f);
}

TEST_CASE("Vec3 Math & Geometry", "[physics]") {
    fm::Vec3 v{1.0f, 2.0f, 2.0f};
    REQUIRE(v.length_sq() == 9.0f);
    REQUIRE(v.length() == 3.0f);

    fm::Vec3 n = v.normalized();
    REQUIRE(std::abs(n.length() - 1.0f) < 0.0001f);
}

TEST_CASE("Pitch Dimensions & Boundaries", "[physics]") {
    REQUIRE(fm::Pitch::LENGTH == 105.0f);
    REQUIRE(fm::Pitch::WIDTH == 68.0f);
    REQUIRE(fm::Pitch::HALF_LENGTH == 52.5f);
    REQUIRE(fm::Pitch::HALF_WIDTH == 34.0f);
    REQUIRE(fm::Pitch::GOAL_WIDTH == 7.32f);
    REQUIRE(fm::Pitch::GOAL_HEIGHT == 2.44f);

    REQUIRE(fm::Pitch::is_in_bounds(fm::Vec2{0.0f, 0.0f}));
    REQUIRE(fm::Pitch::is_in_bounds(fm::Vec2{52.5f, 34.0f}));
    REQUIRE_FALSE(fm::Pitch::is_in_bounds(fm::Vec2{52.6f, 0.0f}));
    REQUIRE_FALSE(fm::Pitch::is_in_bounds(fm::Vec2{0.0f, 34.1f}));
}

TEST_CASE("Ball Physics - Ground Bounce & Turf Restitution", "[physics]") {
    fm::BallState ball{};
    ball.position = fm::Vec3{0.0f, 0.0f, 0.0f};
    ball.velocity = fm::Vec3{10.0f, 0.0f, -5.0f};

    fm::BallPhysics::step(ball, 0.05f);

    REQUIRE(ball.position.z >= 0.0f);
    // Vertical velocity should bounce upward with restitution 0.55
    REQUIRE(ball.velocity.z > 0.0f);
    REQUIRE(std::abs(ball.velocity.z - (5.0f * 0.55f)) < 0.35f);
    // Horizontal velocity should dampen with turf friction 0.94
    REQUIRE(ball.velocity.x < 10.0f);
}

TEST_CASE("Ball Physics - Parabolic Trajectory and Drag Decay", "[physics]") {
    fm::BallState ball{};
    ball.position = fm::Vec3{0.0f, 0.0f, 0.0f};
    ball.velocity = fm::Vec3{15.0f, 0.0f, 10.0f};

    float prev_x = ball.position.x;
    float max_z = 0.0f;
    for (int i = 0; i < 40; ++i) {
        fm::BallPhysics::step(ball, 0.05f);
        if (ball.position.z > max_z) max_z = ball.position.z;
        REQUIRE(ball.position.x > prev_x);
        prev_x = ball.position.x;
    }

    // Ball should reach an apex of around 4 to 5 meters
    REQUIRE(max_z > 3.5f);
    REQUIRE(max_z < 6.0f);
    // Drag should have reduced horizontal speed from initial 15 m/s
    REQUIRE(ball.velocity.x < 15.0f);
}

TEST_CASE("Ball Physics - Multi-Bounce Geometric Decay and Settlement", "[physics]") {
    fm::BallState ball{};
    ball.position = fm::Vec3{0.0f, 0.0f, 4.0f};
    ball.velocity = fm::Vec3{0.0f, 0.0f, 0.0f};

    int bounces = 0;
    float prev_vz = 0.0f;

    for (int i = 0; i < 150; ++i) {
        fm::BallPhysics::step(ball, 0.05f);
        if (prev_vz < 0.0f && ball.velocity.z > 0.0f) {
            bounces++;
        }
        prev_vz = ball.velocity.z;
    }

    // Multiple bounces before coming to rest
    REQUIRE(bounces >= 2);
    // Ball must settle cleanly on the ground
    REQUIRE(ball.position.z == 0.0f);
    REQUIRE(ball.velocity.z == 0.0f);

    // Further steps must keep ball stationary without micro-bounce jitter
    for (int i = 0; i < 20; ++i) {
        fm::BallPhysics::step(ball, 0.05f);
        REQUIRE(ball.position.z == 0.0f);
        REQUIRE(ball.velocity.z == 0.0f);
    }
}

TEST_CASE("Ball Physics - Turf Friction Rolling Decay", "[physics]") {
    fm::BallState ball{};
    ball.position = fm::Vec3{0.0f, 0.0f, 0.0f};
    ball.velocity = fm::Vec3{10.0f, 0.0f, 0.0f};

    for (int i = 0; i < 100; ++i) {
        fm::BallPhysics::step(ball, 0.05f);
        REQUIRE(ball.position.z == 0.0f);
        REQUIRE(ball.velocity.z == 0.0f);
    }

    // Rolling friction should bring ball to complete rest
    REQUIRE(ball.velocity.x == 0.0f);
    REQUIRE(ball.velocity.y == 0.0f);
}

TEST_CASE("Player Kinematics - Max Speed and Stamina Scaling", "[physics]") {
    fm::PlayerAttributes attrs_low{};
    attrs_low.pace = 1;
    // Pace 1 -> norm 0.0 -> (6.0 + 3.2 * 0) * (0.7 + 0.3 * 1.0) = 6.0 m/s
    REQUIRE(std::abs(fm::PlayerKinematics::calculate_max_speed(attrs_low, 1.0f) - 6.0f) < 0.01f);

    fm::PlayerAttributes attrs_high{};
    attrs_high.pace = 20;
    // Pace 20 -> norm 1.0 -> (6.0 + 3.2 * 1) * (0.7 + 0.3 * 1.0) = 9.2 m/s
    REQUIRE(std::abs(fm::PlayerKinematics::calculate_max_speed(attrs_high, 1.0f) - 9.2f) < 0.01f);

    // Exhausted player (stamina 0.0) -> 9.2 * 0.7 = 6.44 m/s
    REQUIRE(std::abs(fm::PlayerKinematics::calculate_max_speed(attrs_high, 0.0f) - 6.44f) < 0.01f);
}

TEST_CASE("Player Kinematics - Max Acceleration Clamping", "[physics]") {
    fm::PlayerAttributes attrs{};
    attrs.acceleration = 20; // norm 1.0 -> 2.5 + 2.5 * 1.0 = 5.0 m/s^2
    REQUIRE(std::abs(fm::PlayerKinematics::calculate_max_accel(attrs) - 5.0f) < 0.01f);

    fm::PlayerAgent player{};
    player.attrs = attrs;
    player.position = fm::Vec2{0.0f, 0.0f};
    player.velocity = fm::Vec2{0.0f, 0.0f};

    // Target far away (100m)
    fm::PlayerKinematics::step(player, fm::Vec2{100.0f, 0.0f}, 0.05f);

    // In 1 tick (0.05s) at max accel 5.0 m/s^2, velocity should be exactly 5.0 * 0.05 = 0.25 m/s
    REQUIRE(std::abs(player.velocity.x - 0.25f) < 0.001f);
    REQUIRE(player.velocity.y == 0.0f);
}

TEST_CASE("Player Kinematics - Angular Turn Rate Clamping", "[physics]") {
    fm::PlayerAgent player{};
    player.position = fm::Vec2{0.0f, 0.0f};
    player.velocity = fm::Vec2{5.0f, 0.0f};
    player.facing_rad = 0.0f; // Facing +X

    // Target directly backwards (-X)
    fm::PlayerKinematics::step(player, fm::Vec2{-50.0f, 0.0f}, 0.05f);

    // Max turn rate is 8.0 rad/s -> in 0.05s, turn is clamped to 0.40 rad
    REQUIRE(std::abs(std::abs(player.facing_rad) - 0.40f) < 0.02f);
}

TEST_CASE("Sandbox Demo Simulation - 1000 Ticks Complete Data Contract", "[physics]") {
    fm::MatchSimulator sim;
    fm::MatchState state{};
    fm::MatchRecording recording;

    sim.run_sandbox_demo(state, recording, 1000);

    REQUIRE(recording.frame_count() == 1000);

    float max_ball_z = 0.0f;
    bool had_bounce_z0 = false;

    for (std::size_t t = 0; t < 1000; ++t) {
        auto span = recording.get_frame_span(t);
        REQUIRE(span.size() == fm::FLOATS_PER_FRAME);
        REQUIRE(span[0] == static_cast<float>(t + 1));

        float bx = span[1];
        float by = span[2];
        float bz = span[3];

        if (bz > max_ball_z) max_ball_z = bz;
        if (bz == 0.0f) had_bounce_z0 = true;

        REQUIRE(bz >= 0.0f);
        REQUIRE(bx >= -55.0f);
        REQUIRE(bx <= 55.0f);
        REQUIRE(by >= -36.0f);
        REQUIRE(by <= 36.0f);

        // Verify 22 players
        for (std::size_t p = 0; p < 22; ++p) {
            std::size_t base = 5 + p * 4;
            float px = span[base + 0];
            float py = span[base + 1];
            float facing = span[base + 2];
            float stamina = span[base + 3];

            REQUIRE(px >= -55.0f);
            REQUIRE(px <= 55.0f);
            REQUIRE(py >= -36.0f);
            REQUIRE(py <= 36.0f);
            REQUIRE(facing >= -3.15f);
            REQUIRE(facing <= 3.15f);
            REQUIRE(stamina >= 0.69f);
            REQUIRE(stamina <= 1.0f);
        }
    }

    // Demonstrates elevated 3D ball motion and realistic ground touches
    REQUIRE(max_ball_z > 3.0f);
    REQUIRE(had_bounce_z0);
}

TEST_CASE("Phase R3 - Swept Woodwork Rebounds Post & Crossbar Shots", "[physics]") {
    // 1. Goalpost hit (y = 3.66m, z = 1.2m)
    {
        fm::MatchSimulator sim;
        fm::MatchState state{};
        sim.initialize_match(state, 123ULL);
        state.play_state = fm::PlayState::OpenPlay;
        for (auto& p : state.players) {
            p.position = fm::Vec2{0.0f, -25.0f};
            p.move_target = p.position;
        }
        state.ball.owner_slot = -1;
        state.ball.position = fm::Vec3{51.8f, 3.66f, 1.2f};
        state.ball.prev_position = state.ball.position;
        state.ball.velocity = fm::Vec3{26.0f, 0.0f, 0.0f};
        state.shot_active = true;
        state.shot_shooter_slot = 9;

        sim.step_tick(state);

        REQUIRE(state.score_home == 0);
        REQUIRE(state.play_state == fm::PlayState::OpenPlay);
        REQUIRE_FALSE(state.shot_active);
        REQUIRE(state.ball.position.x < 52.5f);
        REQUIRE(state.ball.velocity.x < 0.0f);

        bool found_woodwork = false;
        for (const auto& evt : sim.recent_events()) {
            if (evt.type == fm::EventType::WoodworkHit) {
                found_woodwork = true;
            }
        }
        REQUIRE(found_woodwork);
    }

    // 2. Crossbar hit (z = 2.44m, y = 0.0m)
    {
        fm::MatchSimulator sim;
        fm::MatchState state{};
        sim.initialize_match(state, 456ULL);
        state.play_state = fm::PlayState::OpenPlay;
        for (auto& p : state.players) {
            p.position = fm::Vec2{0.0f, -25.0f};
            p.move_target = p.position;
        }
        state.ball.owner_slot = -1;
        state.ball.position = fm::Vec3{51.8f, 0.0f, 2.44f};
        state.ball.prev_position = state.ball.position;
        state.ball.velocity = fm::Vec3{26.0f, 0.0f, 0.49f};
        state.shot_active = true;
        state.shot_shooter_slot = 9;

        sim.step_tick(state);

        REQUIRE(state.score_home == 0);
        REQUIRE_FALSE(state.shot_active);
        REQUIRE(state.ball.position.x < 52.5f);
        REQUIRE(state.ball.velocity.x < 0.0f);

        bool found_woodwork = false;
        for (const auto& evt : sim.recent_events()) {
            if (evt.type == fm::EventType::WoodworkHit) {
                found_woodwork = true;
            }
        }
        REQUIRE(found_woodwork);
    }
}

TEST_CASE("Phase R3 - Anti-Tunneling Swept Interception on 25 m/s Pass", "[physics]") {
    fm::MatchSimulator sim;
    fm::MatchState state{};
    sim.initialize_match(state, 777ULL);
    state.play_state = fm::PlayState::OpenPlay;

    // Move all players well away from origin except defender slot 13
    for (std::size_t i = 0; i < 22; ++i) {
        state.players[i].position = fm::Vec2{(i < 11) ? -40.0f : 40.0f, 28.0f};
        state.players[i].move_target = state.players[i].position;
        state.players[i].action_cooldown_ticks = 0;
    }

    // Place Away defender directly on the pass path at (0, 0)
    state.players[13].position = fm::Vec2{0.0f, 0.0f};
    state.players[13].move_target = fm::Vec2{0.0f, 0.0f};
    state.players[13].attrs.tackling = 14;

    // 25 m/s pass from x = -0.60m -> crosses through x = 0.0m to +0.65m in a single 0.05s tick
    state.ball.owner_slot = -1;
    state.ball.last_touch_slot = 9;
    state.ball.last_touch_team = 0;
    state.ball.claim_lock_ticks = 0;
    state.open_play_pass_active = true;
    state.shot_active = false;
    state.pass_target_slot = 10;
    state.ball.position = fm::Vec3{-0.60f, 0.0f, 0.30f};
    state.ball.prev_position = state.ball.position;
    state.ball.velocity = fm::Vec3{25.0f, 0.0f, 0.0f};

    sim.step_tick(state);

    REQUIRE(state.ball.owner_slot == 13);
    bool found_intercept = false;
    for (const auto& evt : sim.recent_events()) {
        if (evt.type == fm::EventType::PassIntercepted && evt.primary_slot == 13) {
            found_intercept = true;
        }
    }
    REQUIRE(found_intercept);
}

TEST_CASE("Phase R3 - Magnus Spin Physics Curves Airborne Ball", "[physics]") {
    fm::BallState straight{};
    straight.position = fm::Vec3{0.0f, 0.0f, 0.5f};
    straight.velocity = fm::Vec3{22.0f, 0.0f, 6.0f};

    fm::BallState curved = straight;
    curved.spin_rad_s = fm::Vec3{0.0f, 0.0f, 25.0f};

    for (int i = 0; i < 20; ++i) {
        fm::BallPhysics::step(straight, 0.05f);
        fm::BallPhysics::step(curved, 0.05f);
    }

    REQUIRE(std::abs(straight.position.y) < 1e-5f);
    REQUIRE(curved.position.y > 0.15f);
    REQUIRE(curved.spin_rad_s.z < 25.0f);
}

TEST_CASE("Stage 5A - Loose-Ball Block or Parry Never Emits PassIntercepted", "[physics]") {
    fm::MatchSimulator sim;
    fm::MatchState state{};
    sim.initialize_match(state, 515ULL);
    state.play_state = fm::PlayState::OpenPlay;

    for (std::size_t i = 0; i < 22; ++i) {
        state.players[i].position = fm::Vec2{(i < 11) ? -40.0f : 40.0f, 28.0f};
        state.players[i].move_target = state.players[i].position;
        state.players[i].action_cooldown_ticks = 0;
    }

    // Away midfielder claims a loose ball last touched by Home (open_play_pass_active == false)
    state.players[17].position = fm::Vec2{0.0f, 0.0f};
    state.players[17].move_target = fm::Vec2{0.0f, 0.0f};
    state.ball.owner_slot = -1;
    state.ball.last_touch_slot = 9;
    state.ball.last_touch_team = 0;
    state.ball.claim_lock_ticks = 0;
    state.open_play_pass_active = false;
    state.shot_active = false;
    state.ball.position = fm::Vec3{-0.2f, 0.0f, 0.1f};
    state.ball.prev_position = state.ball.position;
    state.ball.velocity = fm::Vec3{4.0f, 0.0f, 0.0f};

    sim.step_tick(state);

    REQUIRE(state.ball.owner_slot == 17);
    REQUIRE(sim.tick_diagnostics().loose_recoveries_away == 1);
    for (const auto& evt : sim.recent_events()) {
        REQUIRE(evt.type != fm::EventType::PassIntercepted);
    }
}

TEST_CASE("Stage 5A - Defender Shot Block Takes Precedence Over GK Save", "[physics]") {
    fm::MatchSimulator sim;
    fm::MatchState state{};
    sim.initialize_match(state, 516ULL);
    state.half = 1;
    state.play_state = fm::PlayState::OpenPlay;

    for (std::size_t i = 0; i < 22; ++i) {
        state.players[i].position = fm::Vec2{0.0f, -26.0f};
        state.players[i].move_target = state.players[i].position;
        state.players[i].action_cooldown_ticks = 0;
    }

    // Away GK centered on goal line and Away CB directly in front of shot line inside 6-yard box
    state.players[11].position = fm::Vec2{51.2f, 0.0f};
    state.players[11].move_target = state.players[11].position;
    state.players[13].position = fm::Vec2{50.0f, 0.0f};
    state.players[13].move_target = state.players[13].position;
    state.players[13].attrs.tackling = 16;

    state.ball.owner_slot = -1;
    state.ball.last_touch_slot = 9;
    state.ball.last_touch_team = 0;
    state.ball.position = fm::Vec3{49.4f, 0.0f, 0.8f};
    state.ball.prev_position = state.ball.position;
    state.ball.velocity = fm::Vec3{25.0f, 0.0f, 0.0f};
    state.shot_active = true;
    state.shot_shooter_slot = 9;
    state.shot_fired_tick = state.tick;
    state.shot_origin = fm::Vec2{46.0f, 0.0f};
    state.shot_gk_start_pos = state.players[11].position;
    state.shot_target_pos = fm::Vec3{52.5f, 0.0f, 0.8f};
    state.shot_initial_speed = 25.0f;

    sim.step_tick(state);

    bool found_block = false;
    bool found_save = false;
    for (const auto& evt : sim.recent_events()) {
        if (evt.type == fm::EventType::ShotBlocked && evt.primary_slot == 13) found_block = true;
        if (evt.type == fm::EventType::Save) found_save = true;
    }
    REQUIRE(found_block);
    REQUIRE_FALSE(found_save);
    REQUIRE_FALSE(state.shot_active);
}

TEST_CASE("Stage 5A - Tackle Intent Gate, Cooldown & Approach Angle Realism", "[physics]") {
    auto setup_duel = [](fm::MatchState& state, uint64_t seed, fm::ActionType def_action,
                         float def_x, float def_facing, float carrier_facing) {
        fm::MatchSimulator sim;
        sim.initialize_match(state, seed);
        state.play_state = fm::PlayState::OpenPlay;
        // Delay cadence tick so step_tick uses our explicit defender action intent
        state.tick = 1;
        for (std::size_t i = 0; i < 22; ++i) {
            state.players[i].position = fm::Vec2{(i < 11) ? -35.0f : 35.0f, 25.0f};
            state.players[i].move_target = state.players[i].position;
            state.players[i].action_cooldown_ticks = 0;
            state.players[i].tackle_cooldown_ticks = 0;
            state.players[i].velocity = fm::Vec2{0.0f, 0.0f};
        }
        state.players[9].position = fm::Vec2{0.0f, 0.0f};
        state.players[9].move_target = state.players[9].position;
        state.players[9].facing_rad = carrier_facing;
        state.players[9].current_action = fm::ActionType::Dribble;
        state.players[9].action_target_pos = fm::Vec2{0.0f, 0.0f};
        state.players[9].ball_control_ticks = 2; // Keep carrier dribbling so cadence doesn't swap to Shield
        state.players[9].attrs.dribbling = 12;

        state.players[13].position = fm::Vec2{def_x, 0.0f};
        state.players[13].move_target = state.players[13].position;
        state.players[13].facing_rad = def_facing;
        state.players[13].current_action = def_action;
        state.players[13].attrs.tackling = 12;

        state.ball.owner_slot = 9;
        state.ball.last_touch_slot = 9;
        state.ball.last_touch_team = 0;
        state.ball.position = fm::Vec3{0.55f, 0.0f, 0.0f};
    };

    // 1. Passive contact (defender in Move, not Tackle) never triggers a tackle roll
    {
        fm::MatchSimulator sim;
        fm::MatchState state{};
        setup_duel(state, 1001ULL, fm::ActionType::Move, 0.8f, 3.14159265f, 0.0f);
        // Symmetric cadence offset is (tick + (13 % 11)) % 4: tick 2 -> 3, (3 + 2) % 4 == 1 (off cadence)
        state.tick = 2;
        sim.step_tick(state);
        REQUIRE(sim.tick_diagnostics().tackle_attempts_away == 0);
        REQUIRE(state.ball.owner_slot == 9);
    }

    // 2. Compare front-on vs trailing tackle from behind across 400 deterministic seeds
    int front_wins = 0;
    int behind_wins = 0;
    bool saw_miss_recovery = false;

    for (uint64_t s = 1; s <= 400; ++s) {
        {
            fm::MatchSimulator sim;
            fm::MatchState state{};
            setup_duel(state, 2000ULL + s, fm::ActionType::Tackle, 0.8f, 3.14159265f, 0.0f);
            state.tick = 2;
            sim.step_tick(state);
            REQUIRE(sim.tick_diagnostics().tackle_attempts_away == 1);
            REQUIRE(state.players[13].tackle_cooldown_ticks > 0);
            bool won = false;
            for (const auto& evt : sim.recent_events()) {
                if (evt.type == fm::EventType::TackleWon) won = true;
            }
            if (won) {
                front_wins++;
            } else {
                REQUIRE(state.players[13].action_cooldown_ticks <= 6);
                REQUIRE(state.players[13].current_action != fm::ActionType::Idle);
                saw_miss_recovery = true;
            }
        }
        {
            fm::MatchSimulator sim;
            fm::MatchState state{};
            setup_duel(state, 2000ULL + s, fm::ActionType::Tackle, -0.8f, 0.0f, 0.0f);
            state.tick = 2;
            sim.step_tick(state);
            REQUIRE(sim.tick_diagnostics().tackle_attempts_away == 1);
            for (const auto& evt : sim.recent_events()) {
                if (evt.type == fm::EventType::TackleWon) behind_wins++;
            }
        }
    }

    REQUIRE(saw_miss_recovery);
    REQUIRE(front_wins > behind_wins + 40);
}

TEST_CASE("Stage 5A - Magnus Curl Sign Symmetry Across Both Halves", "[physics]") {
    for (uint8_t half : {uint8_t{1}, uint8_t{2}}) {
        const float attack_dir = fm::Pitch::attack_direction(0, half);
        const float goal_x = fm::Pitch::target_goal_x(0, half);
        const float shot_x = goal_x - attack_dir * 20.0f;

        for (float gk_y : {0.5f, -0.5f}) {
            // gk_y > 0 aims toward -corner (-Y); gk_y < 0 aims toward +corner (+Y)
            const float expected_sign = (gk_y >= 0.0f) ? -1.0f : 1.0f;

            fm::MatchState state{};
            state.half = half;
            state.play_state = fm::PlayState::OpenPlay;
            state.rng = fm::RngState(9001ULL + half);
            state.players[9].slot_index = 9;
            state.players[9].team_id = 0;
            state.players[9].role = fm::RoleId::Forward;
            state.players[9].current_action = fm::ActionType::Shoot;
            state.players[9].position = fm::Vec2{shot_x, 0.0f};
            state.players[9].attrs.shooting = 16;
            state.players[11].slot_index = 11;
            state.players[11].team_id = 1;
            state.players[11].role = fm::RoleId::Goalkeeper;
            state.players[11].position = fm::Vec2{goal_x - attack_dir * 1.5f, gk_y};
            state.ball.owner_slot = 9;
            state.ball.position = fm::Vec3{shot_x, 0.0f, 0.2f};

            std::vector<fm::MatchEvent> events;
            fm::AI::execute_action(state, 9, events);

            REQUIRE(state.ball.owner_slot == -1);
            REQUIRE(state.ball.spin_rad_s.z * attack_dir * expected_sign > 0.0f);

            // Compare airborne curved flight vs identical zero-spin control shot
            fm::BallState curved = state.ball;
            curved.position.z = 0.8f;
            fm::BallState straight = curved;
            straight.spin_rad_s = fm::Vec3{0.0f, 0.0f, 0.0f};
            for (int step = 0; step < 12; ++step) {
                fm::BallPhysics::step(curved, fm::Pitch::DT);
                fm::BallPhysics::step(straight, fm::Pitch::DT);
            }
            const float lateral_curl = curved.position.y - straight.position.y;
            REQUIRE(lateral_curl * expected_sign > 0.03f);
        }
    }
}

TEST_CASE("Stage 5B - Soft Player Separation Eliminates Congested Stacking & Anchors GKs", "[physics]") {
    std::array<fm::PlayerAgent, 22> players{};
    for (std::size_t i = 0; i < 22; ++i) {
        players[i].slot_index = static_cast<uint8_t>(i);
        players[i].team_id = (i < 11) ? 0 : 1;
        players[i].role = (i == 0 || i == 11) ? fm::RoleId::Goalkeeper : fm::RoleId::Midfielder;
        players[i].position = fm::Vec2{-40.0f + static_cast<float>(i) * 3.0f, -20.0f};
    }

    // Stack 6 outfield players in a dense congested clump (including an exact-overlap pair at origin)
    players[1].position = fm::Vec2{0.0f, 0.0f};
    players[2].position = fm::Vec2{0.0f, 0.0f};
    players[3].position = fm::Vec2{0.08f, 0.04f};
    players[4].position = fm::Vec2{-0.07f, 0.05f};
    players[5].position = fm::Vec2{0.05f, -0.09f};
    players[6].position = fm::Vec2{-0.06f, -0.06f};
    // Place an opposing striker right on top of Home GK on the goal line
    players[0].position = fm::Vec2{-51.5f, 0.0f};
    players[18].position = fm::Vec2{-51.5f, 0.2f};

    for (int step = 0; step < 30; ++step) {
        fm::PlayerKinematics::apply_soft_separation(players, -1);
    }

    // GK remains strictly anchored (zero goal-line jitter) while striker is pushed out cleanly
    REQUIRE(players[0].position.x == -51.5f);
    REQUIRE(players[0].position.y == 0.0f);
    REQUIRE((players[18].position - players[0].position).length() >= 0.90f);

    // All 6 previously stacked outfield players separate comfortably without leaving pitch bounds
    for (std::size_t i = 1; i <= 6; ++i) {
        REQUIRE(std::abs(players[i].position.x) <= fm::Pitch::HALF_LENGTH + 1.5f);
        REQUIRE(std::abs(players[i].position.y) <= fm::Pitch::HALF_WIDTH + 1.5f);
        for (std::size_t j = i + 1; j <= 6; ++j) {
            REQUIRE((players[i].position - players[j].position).length() >= 0.85f);
        }
    }

    // Congested open-play match check: no persistent (< 0.50 m for > 6 consecutive ticks) stacking
    fm::MatchSimulator sim;
    fm::MatchState state{};
    sim.initialize_match(state, 0x5B5B5BULL, fm::FormationId::F_442, fm::FormationId::F_433);

    int persist[22][22]{};
    int max_persist = 0;
    for (int tick = 0; tick < 12000; ++tick) {
        sim.step_tick(state);
        for (std::size_t i = 0; i < 22; ++i) {
            for (std::size_t j = i + 1; j < 22; ++j) {
                const float d2 = (state.players[i].position - state.players[j].position).length_sq();
                if (d2 < (0.50f * 0.50f)) {
                    persist[i][j]++;
                    if (persist[i][j] > max_persist) max_persist = persist[i][j];
                } else {
                    persist[i][j] = 0;
                }
            }
        }
    }
    REQUIRE(max_persist <= 6);
}

TEST_CASE("Stage 5B - Fast Incoming Pass Triggers Trap Control Dwell & Tracks Last Passer", "[physics]") {
    auto test_receive = [](float speed_ms) -> fm::MatchState {
        fm::MatchSimulator sim;
        fm::MatchState state{};
        sim.initialize_match(state, 520ULL);
        state.play_state = fm::PlayState::OpenPlay;
        state.tick = 1;
        for (std::size_t i = 0; i < 22; ++i) {
            state.players[i].position = fm::Vec2{(i < 11) ? -40.0f : 40.0f, 28.0f};
            state.players[i].move_target = state.players[i].position;
            state.players[i].action_cooldown_ticks = 0;
            state.players[i].ball_control_ticks = 0;
        }
        state.players[6].position = fm::Vec2{0.0f, 0.0f};
        state.players[6].move_target = fm::Vec2{0.0f, 0.0f};
        state.players[6].attrs.dribbling = 12;
        state.players[6].attrs.decisions = 12;

        state.ball.owner_slot = -1;
        state.ball.last_touch_slot = 5;
        state.ball.last_touch_team = 0;
        state.ball.claim_lock_ticks = 0;
        state.open_play_pass_active = true;
        state.shot_active = false;
        state.pass_target_slot = 6;
        state.ball.position = fm::Vec3{-0.4f, 0.0f, 0.1f};
        state.ball.prev_position = state.ball.position;
        state.ball.velocity = fm::Vec3{speed_ms, 0.0f, 0.0f};

        sim.step_tick(state);
        return state;
    };

    const fm::MatchState fast_recv = test_receive(22.0f);
    REQUIRE(fast_recv.ball.owner_slot == 6);
    REQUIRE(fast_recv.last_passer_slot == 5);
    REQUIRE(fast_recv.players[6].ball_control_ticks >= 4);

    const fm::MatchState slow_recv = test_receive(4.0f);
    REQUIRE(slow_recv.ball.owner_slot == 6);
    REQUIRE(slow_recv.last_passer_slot == 5);
    REQUIRE(slow_recv.players[6].ball_control_ticks == 0);
}

