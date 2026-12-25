#include "test_framework.hpp"
#include "fm/model/attributes.hpp"
#include "fm/model/tactics.hpp"
#include "fm/engine/match_simulator.hpp"
#include "fm/engine/rules.hpp"
#include "fm/engine/pitch.hpp"
#include "fm/ai/tactical_anchors.hpp"
#include "fm/ai/goalkeeper_ai.hpp"
#include "fm/ai/execution.hpp"
#include <cmath>

TEST_CASE("Player Attributes Normalization Range", "[rules]") {
    fm::PlayerAttributes attrs{};

    // Attribute 1 maps to 0.0
    REQUIRE(attrs.norm(1) == 0.0f);

    // Attribute 20 maps to 1.0
    REQUIRE(attrs.norm(20) == 1.0f);

    // Attribute 10 maps to 9/19
    float norm10 = attrs.norm(10);
    REQUIRE(std::abs(norm10 - (9.0f / 19.0f)) < 0.0001f);

    // Out-of-bounds values are clamped
    REQUIRE(attrs.norm(0) == 0.0f);
    REQUIRE(attrs.norm(25) == 1.0f);
}

TEST_CASE("Match Rules - Goal Detection", "[rules]") {
    fm::MatchState state{};
    state.tick = 100;
    state.play_state = fm::PlayState::OpenPlay;
    state.ball.position = fm::Vec3{52.6f, 1.0f, 1.5f}; // Inside away goal
    state.ball.last_touch_slot = 9; // Home striker

    std::vector<fm::MatchEvent> events;
    fm::MatchRules::evaluate(state, events);

    REQUIRE(state.score_home == 1);
    REQUIRE(state.score_away == 0);
    REQUIRE(state.play_state == fm::PlayState::GoalScored);
    REQUIRE(events.size() == 1);
    REQUIRE(events[0].type == fm::EventType::Goal);
}

TEST_CASE("Match Rules - Second Half Attack Polarity Goal Detection", "[rules]") {
    fm::MatchState state{};
    state.half = 2;
    state.tick = 60000;
    state.play_state = fm::PlayState::OpenPlay;
    // In half 2, Home attacks -X goal
    state.ball.position = fm::Vec3{-52.7f, 0.5f, 1.0f};
    state.ball.last_touch_slot = 9;

    std::vector<fm::MatchEvent> events;
    fm::MatchRules::evaluate(state, events);

    REQUIRE(state.score_home == 1);
    REQUIRE(state.score_away == 0);
    REQUIRE(state.play_state == fm::PlayState::GoalScored);
}

TEST_CASE("Match Rules - Touchline Out of Bounds", "[rules]") {
    fm::MatchState state{};
    state.tick = 200;
    state.play_state = fm::PlayState::OpenPlay;
    state.ball.position = fm::Vec3{10.0f, 34.5f, 0.0f}; // Crosses touchline
    state.ball.last_touch_team = 0; // Touched by home team

    std::vector<fm::MatchEvent> events;
    fm::MatchRules::evaluate(state, events);

    REQUIRE(state.play_state == fm::PlayState::ThrowIn);
    REQUIRE(state.restart_team == 1); // Awarded to away team
    REQUIRE(events.size() == 2);
    REQUIRE(events[0].type == fm::EventType::OutTouchline);
    REQUIRE(events[1].type == fm::EventType::ThrowIn);
}

TEST_CASE("Match Rules - Endline Corner vs GoalKick", "[rules]") {
    // Ball crosses +52.5 outside goal mouth, last touched by defending Away (team 1) -> Corner for Home (team 0)
    {
        fm::MatchState state{};
        state.half = 1;
        state.tick = 300;
        state.play_state = fm::PlayState::OpenPlay;
        state.ball.position = fm::Vec3{52.8f, 10.0f, 0.2f};
        state.ball.last_touch_team = 1;

        std::vector<fm::MatchEvent> events;
        fm::MatchRules::evaluate(state, events);

        REQUIRE(state.play_state == fm::PlayState::Corner);
        REQUIRE(state.restart_team == 0);
        REQUIRE(events.size() == 2);
        REQUIRE(events[0].type == fm::EventType::OutGoalLine);
        REQUIRE(events[1].type == fm::EventType::Corner);
    }

    // Ball crosses +52.5 outside goal mouth, last touched by attacking Home (team 0) -> GoalKick for Away (team 1)
    {
        fm::MatchState state{};
        state.half = 1;
        state.tick = 350;
        state.play_state = fm::PlayState::OpenPlay;
        state.ball.position = fm::Vec3{52.8f, -12.0f, 0.5f};
        state.ball.last_touch_team = 0;

        std::vector<fm::MatchEvent> events;
        fm::MatchRules::evaluate(state, events);

        REQUIRE(state.play_state == fm::PlayState::GoalKick);
        REQUIRE(state.restart_team == 1);
        REQUIRE(events.size() == 2);
        REQUIRE(events[0].type == fm::EventType::OutGoalLine);
        REQUIRE(events[1].type == fm::EventType::GoalKick);
    }
}

TEST_CASE("Match Rules - HalfTime and FullTime Transitions", "[rules]") {
    fm::MatchState state{};
    state.half = 1;
    state.play_state = fm::PlayState::OpenPlay;
    state.tick = fm::Pitch::TICKS_PER_HALF;

    std::vector<fm::MatchEvent> events;
    fm::MatchRules::evaluate(state, events);
    REQUIRE(state.play_state == fm::PlayState::HalfTime);
    REQUIRE(state.half == 2);
    REQUIRE(events.size() == 1);
    REQUIRE(events[0].type == fm::EventType::HalfTime);

    events.clear();
    state.tick = fm::Pitch::TICKS_FULL_TIME;
    fm::MatchRules::evaluate(state, events);
    REQUIRE(state.play_state == fm::PlayState::FullTime);
    REQUIRE(events.size() == 1);
    REQUIRE(events[0].type == fm::EventType::FullTime);
}

TEST_CASE("Tactical Anchors - Width Compression and Wing Extension", "[rules]") {
    const auto tactics = fm::get_default_tactics(fm::FormationId::F_442);
    // Slot 5 is LM (norm.y = 0.15 -> -23.8m)
    const fm::Vec2 ball{0.0f, 0.0f};

    const fm::Vec2 in_pos = fm::AI::compute_dynamic_anchor(tactics, 5, ball, true, 1.0f, fm::RoleId::Winger);
    const fm::Vec2 out_pos = fm::AI::compute_dynamic_anchor(tactics, 5, ball, false, 1.0f, fm::RoleId::Winger);

    // In-possession winger extends near touchline (~28-30m), out-of-possession compresses 15% (~20m)
    REQUIRE(std::abs(in_pos.y) >= 27.5f);
    REQUIRE(std::abs(out_pos.y) < std::abs(in_pos.y));
    REQUIRE(std::abs(std::abs(out_pos.y) - (23.8f * 0.85f)) < 0.2f);
}

TEST_CASE("Goalkeeper AI - Angle Bisector & Shot Save Evaluation", "[rules]") {
    fm::MatchState state{};
    state.half = 1;
    state.players[0].slot_index = 0;
    state.players[0].team_id = 0;
    state.players[0].role = fm::RoleId::Goalkeeper;
    state.players[0].attrs.positioning = 15;
    state.players[0].attrs.acceleration = 15;

    // Ball on wing inside half -> GK shifts onto bisector toward ball side
    state.ball.position = fm::Vec3{-30.0f, 15.0f, 0.0f};
    fm::AI::update_goalkeeper_position(state, 0);
    REQUIRE(state.players[0].move_target.x > -52.5f);
    REQUIRE(state.players[0].move_target.x < -44.0f);
    REQUIRE(state.players[0].move_target.y > 0.0f);

    // Place GK near goal center; test saveable central shot vs unreachable top-corner rocket
    state.players[0].position = fm::Vec2{-51.0f, 0.0f};
    state.ball.position = fm::Vec3{-35.0f, 0.0f, 0.0f};
    REQUIRE(fm::AI::evaluate_shot_save(state, 0, fm::Vec3{-52.5f, 0.2f, 1.0f}, 22.0f));

    // Close-range rocket from 8m into extreme corner at 35 m/s should be unsaveable
    state.ball.position = fm::Vec3{-44.5f, 0.0f, 0.0f};
    REQUIRE_FALSE(fm::AI::evaluate_shot_save(state, 0, fm::Vec3{-52.5f, 3.60f, 2.30f}, 35.0f));
}

TEST_CASE("Phase R3 - Own-Goal Attribution & Kickoff Loophole Removed", "[rules]") {
    // 1. Own-Goal Attribution: Away defender (slot 13, team 1) puts ball into Away net (+X in Half 1)
    {
        fm::MatchState state{};
        state.half = 1;
        state.tick = 420;
        state.play_state = fm::PlayState::OpenPlay;
        state.ball.prev_position = fm::Vec3{51.8f, 0.4f, 0.8f};
        state.ball.position = fm::Vec3{52.7f, 0.5f, 0.9f};
        state.ball.last_touch_slot = 13;
        state.ball.last_touch_team = 1;

        std::vector<fm::MatchEvent> events;
        fm::MatchRules::evaluate(state, events);

        REQUIRE(state.score_home == 1);
        REQUIRE(state.score_away == 0);
        REQUIRE(state.play_state == fm::PlayState::GoalScored);
        REQUIRE(events.size() == 1);
        REQUIRE(events[0].type == fm::EventType::OwnGoal);
        REQUIRE(events[0].primary_slot == 13);
    }

    // 2. Kickoff Loophole Removed: Ball past goal line during PlayState::Kickoff does NOT score
    {
        fm::MatchState state{};
        state.half = 1;
        state.tick = 15;
        state.play_state = fm::PlayState::Kickoff;
        state.restart_team = 0;
        state.restart_timer_ticks = 5;
        state.ball.position = fm::Vec3{52.8f, 0.0f, 1.0f};
        state.ball.last_touch_slot = 9;
        state.ball.last_touch_team = 0;

        std::vector<fm::MatchEvent> events;
        fm::MatchRules::evaluate(state, events);

        REQUIRE(state.score_home == 0);
        REQUIRE(state.score_away == 0);
        REQUIRE(state.play_state == fm::PlayState::Kickoff);
        REQUIRE(events.empty());
    }
}

TEST_CASE("Phase R3 - Swept Goal-Line Rejects Over-Crossbar Dipping Shot", "[rules]") {
    fm::MatchState state{};
    state.half = 1;
    state.tick = 500;
    state.play_state = fm::PlayState::OpenPlay;
    // Crosses x = 52.5 at z = 2.65m (> 2.44m crossbar), even though end pos z = 2.30m (< 2.44m)
    state.ball.prev_position = fm::Vec3{52.49f, 0.0f, 2.65f};
    state.ball.position = fm::Vec3{53.50f, 0.0f, 2.30f};
    state.ball.last_touch_slot = 9;
    state.ball.last_touch_team = 0;

    std::vector<fm::MatchEvent> events;
    fm::MatchRules::evaluate(state, events);

    REQUIRE(state.score_home == 0);
    REQUIRE(state.score_away == 0);
    REQUIRE(state.play_state == fm::PlayState::GoalKick);
    REQUIRE(events.size() == 2);
    REQUIRE(events[0].type == fm::EventType::OutGoalLine);
    REQUIRE(events[1].type == fm::EventType::GoalKick);
}

TEST_CASE("Phase R3 - Goalkeeper Reaction Delay & No Double-Counting", "[rules]") {
    fm::MatchState state{};
    state.half = 1;
    state.play_state = fm::PlayState::OpenPlay;
    state.players[0].slot_index = 0;
    state.players[0].team_id = 0;
    state.players[0].role = fm::RoleId::Goalkeeper;
    state.players[0].attrs.positioning = 12;
    state.players[0].attrs.acceleration = 12;
    state.players[0].position = fm::Vec2{-51.0f, 0.0f};
    state.players[0].move_target = fm::Vec2{-51.0f, 0.0f};

    state.players[20].slot_index = 20;
    state.players[20].team_id = 1;

    // Shot struck at tick 100 toward corner y = 3.2m
    state.shot_active = true;
    state.shot_shooter_slot = 20;
    state.shot_fired_tick = 100;
    state.shot_gk_start_pos = fm::Vec2{-51.0f, 0.0f};
    state.shot_origin = fm::Vec2{-43.5f, 0.0f};
    state.shot_target_pos = fm::Vec3{-52.5f, 3.2f, 2.1f};
    state.shot_initial_speed = 32.0f;
    state.ball.position = fm::Vec3{-45.0f, 0.5f, 1.0f};
    state.ball.velocity = fm::Vec3{-30.0f, 4.0f, 1.0f};

    // Before t_react (~0.18s -> tick 101 elapsed 0.05s): GK must hold position
    state.tick = 101;
    fm::AI::update_goalkeeper_position(state, 0);
    REQUIRE(std::abs(state.players[0].move_target.y - 0.0f) < 0.01f);

    // After t_react (tick 106 -> elapsed 0.30s): GK dives toward shot_target_pos.y
    state.tick = 106;
    fm::AI::update_goalkeeper_position(state, 0);
    REQUIRE(state.players[0].move_target.y > 2.8f);
    REQUIRE(state.players[0].current_action == fm::ActionType::Save);

    // Even if GK's live position shifted mid-flight, compute_save_margin measures from shot_gk_start_pos
    state.players[0].position = fm::Vec2{-51.0f, 3.1f};
    REQUIRE_FALSE(fm::AI::evaluate_shot_save(state, 0, state.shot_target_pos, state.shot_initial_speed));
}

TEST_CASE("Phase R3 - Kickoff Taker Role & Set-Piece Teammate Proximity", "[rules]") {
    fm::MatchSimulator sim;
    fm::MatchState state{};
    sim.initialize_match(state, 99ULL, fm::FormationId::F_4231, fm::FormationId::F_442);

    // In 4-2-3-1, slot 10 is Forward while slot 9 is Winger (RAM)
    REQUIRE(state.players[9].role == fm::RoleId::Winger);
    REQUIRE(state.players[10].role == fm::RoleId::Forward);
    REQUIRE(state.restart_taker_slot == 10);

    // Test ThrowIn teammate proximity (< 9.15m) vs opponent exclusion (>= 2.5m)
    state.play_state = fm::PlayState::ThrowIn;
    state.restart_team = 0;
    state.restart_taker_slot = 5;
    state.restart_spot = fm::Vec2{0.0f, 34.0f};
    state.ball.position = fm::Vec3{0.0f, 33.8f, 0.0f};
    state.restart_timer_ticks = 20;
    state.players[8].position = fm::Vec2{1.0f, 29.0f};   // Nearest teammate (~5.1m)
    state.players[18].position = fm::Vec2{0.0f, 32.5f};  // Opponent inside 2.5m

    sim.step_tick(state);
    const float mate_dist_throw = (state.players[8].move_target - state.restart_spot).length();
    const float opp_dist_throw = (state.players[18].move_target - state.restart_spot).length();
    REQUIRE(mate_dist_throw < 9.15f);
    REQUIRE(opp_dist_throw >= 2.45f);

    // Test Corner teammate proximity (< 9.15m) vs opponent exclusion (>= 9.15m)
    state.play_state = fm::PlayState::Corner;
    state.restart_team = 0;
    state.restart_taker_slot = 8;
    state.restart_spot = fm::Vec2{52.2f, 33.7f};
    state.ball.position = fm::Vec3{52.2f, 33.7f, 0.0f};
    state.restart_timer_ticks = 20;
    state.players[9].position = fm::Vec2{48.0f, 29.5f};  // Nearest teammate (~5.9m)
    state.players[12].position = fm::Vec2{50.0f, 31.0f}; // Opponent inside 9.15m

    sim.step_tick(state);
    const float mate_dist_corner = (state.players[9].move_target - state.restart_spot).length();
    const float opp_dist_corner = (state.players[12].move_target - state.restart_spot).length();
    REQUIRE(mate_dist_corner < 9.15f);
    REQUIRE(opp_dist_corner >= 9.15f);
}

TEST_CASE("Stage 5A - Physical xG Model Geometry, Blockers, GK & Penalty", "[rules]") {
    fm::MatchSimulator sim;
    fm::MatchState state{};
    sim.initialize_match(state, 520ULL);
    state.half = 1;
    state.play_state = fm::PlayState::OpenPlay;

    // Park defenders/attackers out of the shot triangle initially
    for (std::size_t i = 0; i < 22; ++i) {
        state.players[i].position = fm::Vec2{-25.0f, -25.0f};
    }
    // Centered Away GK near goal line (+52.5, 0)
    state.players[11].position = fm::Vec2{51.0f, 0.0f};

    const float xg_6yd = fm::AI::compute_shot_xg(state, 9, fm::Vec2{47.5f, 0.0f});
    const float xg_pen_spot = fm::AI::compute_shot_xg(state, 9, fm::Vec2{41.5f, 0.0f});
    const float xg_box_edge = fm::AI::compute_shot_xg(state, 9, fm::Vec2{34.5f, 0.0f});
    const float xg_long = fm::AI::compute_shot_xg(state, 9, fm::Vec2{24.5f, 0.0f});
    const float xg_narrow = fm::AI::compute_shot_xg(state, 9, fm::Vec2{49.5f, 12.0f});
    const float xg_header = fm::AI::compute_shot_xg(state, 9, fm::Vec2{47.5f, 0.0f}, true, false);
    const float xg_penalty = fm::AI::compute_shot_xg(state, 9, fm::Vec2{41.5f, 0.0f}, false, true);

    REQUIRE(xg_6yd > xg_pen_spot);
    REQUIRE(xg_pen_spot > xg_box_edge);
    REQUIRE(xg_box_edge > xg_long);
    REQUIRE(xg_narrow < xg_pen_spot);
    REQUIRE(xg_header < xg_6yd);
    REQUIRE(std::abs(xg_penalty - 0.76f) < 0.001f);

    // Blockers inside shooting cone reduce xG
    state.players[12].position = fm::Vec2{46.0f, 0.4f};
    state.players[13].position = fm::Vec2{48.0f, -0.5f};
    const float xg_blocked = fm::AI::compute_shot_xg(state, 9, fm::Vec2{41.5f, 0.0f});
    REQUIRE(xg_blocked < xg_pen_spot);

    // Open goal (GK far off the ray) increases xG sharply
    state.players[12].position = fm::Vec2{-25.0f, -25.0f};
    state.players[13].position = fm::Vec2{-25.0f, -25.0f};
    state.players[11].position = fm::Vec2{51.0f, 8.0f};
    const float xg_open_goal = fm::AI::compute_shot_xg(state, 9, fm::Vec2{41.5f, 0.0f});
    REQUIRE(xg_open_goal > xg_pen_spot + 0.15f);

    // Mirror symmetry across Half 1 and Half 2
    state.players[11].position = fm::Vec2{51.0f, 0.0f};
    const float xg_h1 = fm::AI::compute_shot_xg(state, 9, fm::Vec2{40.0f, 4.0f});
    state.half = 2;
    state.players[11].position = fm::Vec2{-51.0f, 0.0f};
    const float xg_h2 = fm::AI::compute_shot_xg(state, 9, fm::Vec2{-40.0f, -4.0f});
    REQUIRE(std::abs(xg_h1 - xg_h2) < 1e-5f);
}

TEST_CASE("Stage 5C - Enum Wire Indices Preserved & Appended Strictly", "[rules]") {
    REQUIRE(static_cast<uint8_t>(fm::EventType::WoodworkHit) == 21);
    REQUIRE(static_cast<uint8_t>(fm::EventType::Offside) == 22);
    REQUIRE(static_cast<uint8_t>(fm::EventType::Foul) == 23);
    REQUIRE(static_cast<uint8_t>(fm::EventType::YellowCard) == 24);
    REQUIRE(static_cast<uint8_t>(fm::EventType::RedCard) == 25);
    REQUIRE(static_cast<uint8_t>(fm::EventType::PenaltyAwarded) == 26);
    REQUIRE(static_cast<uint8_t>(fm::EventType::FreeKick) == 27);

    REQUIRE(static_cast<uint8_t>(fm::PlayState::FullTime) == 7);
    REQUIRE(static_cast<uint8_t>(fm::PlayState::FreeKick) == 8);
    REQUIRE(static_cast<uint8_t>(fm::PlayState::Penalty) == 9);
    REQUIRE(static_cast<uint8_t>(fm::PlayState::OffsideRestart) == 10);
}

TEST_CASE("Stage 5C - Offside Law Snapshot, Active Involvement & Law 11 Exceptions", "[rules]") {
    fm::MatchSimulator sim;
    fm::MatchState state{};
    sim.initialize_match(state, 707ULL);
    state.half = 1;
    state.play_state = fm::PlayState::OpenPlay;

    for (std::size_t i = 0; i < 22; ++i) {
        state.players[i].position = fm::Vec2{(i < 11) ? -25.0f : 15.0f, static_cast<float>(i % 5) * 4.0f - 8.0f};
        state.players[i].velocity = fm::Vec2{0.0f, 0.0f};
        state.players[i].action_cooldown_ticks = 0;
        state.players[i].tackle_cooldown_ticks = 0;
        state.players[i].ball_control_ticks = 0;
        state.players[i].carry_commit_ticks = 0;
    }
    // Away GK at +50.0, Away last outfield CB at +30.0 -> second-last opp = +30.0
    state.players[11].position = fm::Vec2{50.0f, 0.0f};
    state.players[12].position = fm::Vec2{30.0f, 0.0f};

    // 1. Forward pass to attacker beyond second-last opponent (+34.0 > +30.0) triggers Offside on receipt
    state.players[8].position = fm::Vec2{15.0f, 0.0f};  // Home passer
    state.players[9].position = fm::Vec2{34.0f, 0.0f};  // Home offside striker
    state.ball.position = fm::Vec3{15.0f, 0.0f, 0.0f};
    state.ball.prev_position = state.ball.position;
    state.ball.owner_slot = 8;
    fm::MatchRules::capture_offside_snapshot(state, 0, 8);
    REQUIRE(state.offside_snapshot.active);
    REQUIRE(state.offside_snapshot.flagged[9]);

    state.ball.owner_slot = -1;
    state.ball.last_touch_slot = 8;
    state.ball.last_touch_team = 0;
    state.ball.claim_lock_ticks = 0;
    state.open_play_pass_active = true;
    state.pass_target_slot = 9;
    state.ball.position = fm::Vec3{33.8f, 0.0f, 0.0f};
    state.ball.prev_position = fm::Vec3{33.4f, 0.0f, 0.0f};
    state.ball.velocity = fm::Vec3{12.0f, 0.0f, 0.0f};

    sim.step_tick(state);
    bool found_offside = false;
    for (const auto& evt : sim.recent_events()) {
        if (evt.type == fm::EventType::Offside && evt.primary_slot == 9 && evt.secondary_slot == 8) {
            found_offside = true;
        }
    }
    REQUIRE(found_offside);
    REQUIRE(state.play_state == fm::PlayState::OffsideRestart);
    REQUIRE(state.restart_team == 1);
    REQUIRE_FALSE(state.free_kick_direct);

    // 2. Own-half exception: attacker at -5.0 is NOT offside even if opponents pushed high
    sim.initialize_match(state, 708ULL);
    state.half = 1;
    state.play_state = fm::PlayState::OpenPlay;
    for (std::size_t i = 11; i < 22; ++i) {
        state.players[i].position = fm::Vec2{-15.0f, static_cast<float>(i % 5) * 4.0f - 8.0f};
    }
    state.players[8].position = fm::Vec2{-25.0f, 0.0f};
    state.players[9].position = fm::Vec2{-5.0f, 0.0f};
    state.ball.position = fm::Vec3{-25.0f, 0.0f, 0.0f};
    fm::MatchRules::capture_offside_snapshot(state, 0, 8);
    REQUIRE_FALSE(state.offside_snapshot.flagged[9]);

    // 3. Behind-the-ball exception: ball at +35.0, striker at +33.0 behind ball (> +30.0 defender) -> NOT offside
    state.players[11].position = fm::Vec2{50.0f, 0.0f};
    state.players[12].position = fm::Vec2{30.0f, 0.0f};
    state.players[8].position = fm::Vec2{35.0f, 5.0f};
    state.players[9].position = fm::Vec2{33.0f, -2.0f};
    state.ball.position = fm::Vec3{35.0f, 5.0f, 0.0f};
    fm::MatchRules::capture_offside_snapshot(state, 0, 8);
    REQUIRE_FALSE(state.offside_snapshot.flagged[9]);

    // 4. Law 11 restart exceptions: GoalKick, Corner, ThrowIn clear offside snapshot
    for (fm::PlayState ps : {fm::PlayState::GoalKick, fm::PlayState::Corner, fm::PlayState::ThrowIn}) {
        state.play_state = ps;
        state.restart_team = 0;
        state.restart_spot = fm::Vec2{0.0f, 34.0f};
        state.ball.position = fm::Vec3{0.0f, 33.8f, 0.0f};
        state.restart_taker_slot = 8;
        state.offside_snapshot.active = true;
        state.offside_snapshot.flagged[9] = true;
        state.players[9].position = fm::Vec2{42.0f, 0.0f}; // Deep past all defenders
        std::vector<fm::MatchEvent> evts;
        fm::MatchRules::execute_restart(state, evts);
        REQUIRE_FALSE(state.offside_snapshot.active);
    }
}

TEST_CASE("Stage 5C - Rear High-Speed Missed Tackle Triggers Foul, Yellow & Red Cards", "[rules]") {
    fm::MatchSimulator sim;
    bool saw_foul = false;
    bool saw_yellow = false;
    bool saw_red = false;

    for (uint64_t seed = 1ULL; seed <= 1200ULL && !(saw_foul && saw_yellow && saw_red); ++seed) {
        fm::MatchState state{};
        sim.initialize_match(state, seed);
        state.half = 1;
        state.play_state = fm::PlayState::OpenPlay;

        for (std::size_t i = 0; i < 22; ++i) {
            state.players[i].position = fm::Vec2{-40.0f, (i < 11) ? -25.0f : 25.0f};
            state.players[i].velocity = fm::Vec2{0.0f, 0.0f};
            state.players[i].action_cooldown_ticks = 0;
            state.players[i].tackle_cooldown_ticks = 0;
        }
        // Home carrier moving +X near halfway line; tired low-tackling Away defender chasing fast from behind
        auto& carrier = state.players[9];
        auto& def = state.players[13];
        carrier.position = fm::Vec2{10.0f, 0.0f};
        carrier.facing_rad = 0.0f;
        carrier.velocity = fm::Vec2{0.5f, 0.0f};
        carrier.attrs.dribbling = 20;
        carrier.current_action = fm::ActionType::Shield;
        carrier.ball_control_ticks = 5;

        def.position = fm::Vec2{9.2f, 0.0f};
        def.facing_rad = 0.0f;
        def.velocity = fm::Vec2{8.2f, 0.0f}; // Fast closing lunge from behind
        def.stamina_pct = 0.25f;
        def.attrs.tackling = 2;
        def.current_action = fm::ActionType::Tackle;
        def.yellow_cards = (seed % 2 == 0) ? 1 : 0; // Half already booked so 2nd yellow triggers RedCard

        state.ball.owner_slot = 9;
        state.ball.position = fm::Vec3{10.5f, 0.0f, 0.0f};
        state.ball.last_touch_slot = 9;
        state.ball.last_touch_team = 0;

        sim.step_tick(state);
        for (const auto& evt : sim.recent_events()) {
            if (evt.type == fm::EventType::Foul) saw_foul = true;
            if (evt.type == fm::EventType::YellowCard) saw_yellow = true;
            if (evt.type == fm::EventType::RedCard) saw_red = true;
        }
    }

    REQUIRE(saw_foul);
    REQUIRE(saw_yellow);
    REQUIRE(saw_red);
}

TEST_CASE("Stage 5C - Second Yellow Dismisses Player, GK Swap & 10-Man Anchor Adaptation", "[rules]") {
    fm::MatchSimulator sim;
    fm::MatchState state{};
    sim.initialize_match(state, 999ULL);
    state.half = 1;
    state.play_state = fm::PlayState::OpenPlay;

    // 1. Trigger second yellow dismissal on Away defender (slot 13) via DOGSO/box-free yellow
    auto& def = state.players[13];
    def.yellow_cards = 1;
    def.position = fm::Vec2{20.0f, 0.0f};
    auto& carrier = state.players[9];
    carrier.position = fm::Vec2{20.5f, 0.0f};
    carrier.facing_rad = 0.0f;

    // Force DOGSO check -> outside box straight red vs yellow: keep a covering CB behind so it's yellow
    state.players[12].position = fm::Vec2{30.0f, 0.0f};
    bool dismissed = false;
    for (int trial = 0; trial < 200 && !dismissed; ++trial) {
        std::vector<fm::MatchEvent> evts;
        state.players[13].yellow_cards = 1;
        state.players[13].sent_off = false;
        state.players[13].position = fm::Vec2{20.0f, 0.0f};
        fm::MatchRules::award_foul(state, 13, 9, true, 7.0f, evts);
        bool saw_yc = false;
        bool saw_rc = false;
        for (const auto& e : evts) {
            if (e.type == fm::EventType::YellowCard && e.primary_slot == 13) saw_yc = true;
            if (e.type == fm::EventType::RedCard && e.primary_slot == 13 && e.xg_value == 0.0f) saw_rc = true;
        }
        if (saw_yc && saw_rc) {
            dismissed = true;
            REQUIRE(state.players[13].sent_off);
            REQUIRE(state.players[13].position.y > 35.6f); // Safely parked behind tunnel apron
        }
    }
    REQUIRE(dismissed);

    // 2. Dismissed player is excluded from loose-ball claims and 10-man anchors pull forwards deeper
    state.play_state = fm::PlayState::OpenPlay;
    state.ball.owner_slot = -1;
    state.ball.position = fm::Vec3{state.players[13].position.x, state.players[13].position.y, 0.0f};
    state.ball.prev_position = state.ball.position;
    state.ball.velocity = fm::Vec3{0.0f, 0.0f, 0.0f};
    state.ball.claim_lock_ticks = 0;
    sim.step_tick(state);
    REQUIRE(state.ball.owner_slot != 13);

    const fm::Vec2 full_anchor = fm::AI::compute_dynamic_anchor(
        state.away_tactics, 20, fm::Vec2{0.0f, 0.0f}, false, -1.0f, fm::RoleId::Forward);
    const fm::Vec2 ten_man_anchor = fm::AI::adjust_anchor_for_dismissals(
        full_anchor, state, 1, fm::RoleId::Forward, false, -1.0f);
    // Away attacks -X in half 1, so dropping deeper moves X more positive
    REQUIRE(ten_man_anchor.x > full_anchor.x + 5.0f);

    // 3. GK dismissal promotes an active outfield teammate so goal is never left empty
    const uint8_t orig_home_gk = state.home_gk_slot;
    REQUIRE(orig_home_gk == 0);
    fm::MatchRules::dismiss_player(state, orig_home_gk);
    REQUIRE(state.players[orig_home_gk].sent_off);
    REQUIRE(state.home_gk_slot != orig_home_gk);
    REQUIRE_FALSE(state.players[state.home_gk_slot].sent_off);
    REQUIRE(state.players[state.home_gk_slot].role == fm::RoleId::Goalkeeper);
}

TEST_CASE("Stage 5C - Box Foul Penalty Exclusion & Realistic Batch Conversion (70-82%)", "[rules]") {
    fm::MatchSimulator sim;
    fm::MatchState state{};
    sim.initialize_match(state, 555ULL);
    state.half = 1;
    state.play_state = fm::PlayState::OpenPlay;

    // Place several players inside Away penalty box (+36..+52.5, |y| <= 20.16)
    state.players[9].position = fm::Vec2{46.0f, 2.0f};
    state.players[10].position = fm::Vec2{44.0f, -4.0f};
    state.players[12].position = fm::Vec2{46.5f, 2.2f};
    state.players[13].position = fm::Vec2{42.0f, 6.0f};
    state.players[11].position = fm::Vec2{50.0f, 0.0f};

    std::vector<fm::MatchEvent> evts;
    fm::MatchRules::award_foul(state, 12, 9, false, 3.0f, evts);
    REQUIRE(state.play_state == fm::PlayState::Penalty);
    REQUIRE(state.restart_spot.x > 41.4f && state.restart_spot.x < 41.6f);
    REQUIRE(std::abs(state.restart_spot.y) < 0.01f);

    bool found_pen = false;
    for (const auto& e : evts) {
        if (e.type == fm::EventType::PenaltyAwarded) found_pen = true;
    }
    REQUIRE(found_pen);

    // Every other player except taker & defending GK must be strictly outside box & 9.15m arc
    const uint8_t def_gk = state.gk_slot(1);
    for (std::size_t i = 0; i < 22; ++i) {
        if (static_cast<int8_t>(i) == state.restart_taker_slot || i == def_gk) continue;
        const auto& pos = state.players[i].position;
        REQUIRE_FALSE(fm::Pitch::is_in_own_penalty_area(pos, 1, 1));
        REQUIRE((pos - state.restart_spot).length() >= 9.15f);
    }

    // Batch conversion rate over 400 penalties (12 vs 12) must sit within SPEC §5.2 70-82% guardrail
    int scored = 0;
    constexpr int TRIALS = 400;
    for (int t = 0; t < TRIALS; ++t) {
        fm::MatchState ps{};
        sim.initialize_match(ps, 10000ULL + static_cast<uint64_t>(t));
        ps.half = 1;
        ps.play_state = fm::PlayState::OpenPlay;
        ps.players[9].position = fm::Vec2{46.0f, 0.0f};
        ps.players[12].position = fm::Vec2{46.5f, 0.0f};
        std::vector<fm::MatchEvent> pe;
        fm::MatchRules::award_foul(ps, 12, 9, false, 2.0f, pe);
        ps.restart_timer_ticks = 1;
        const uint8_t init_home = ps.score_home;
        for (int step = 0; step < 50; ++step) {
            sim.step_tick(ps);
            if (ps.score_home > init_home) {
                scored++;
                break;
            }
            if (!ps.penalty_in_flight && ps.play_state == fm::PlayState::OpenPlay && step > 2) {
                break; // Saved/parried/rebounded/woodwork
            }
            if (ps.play_state == fm::PlayState::GoalKick || ps.play_state == fm::PlayState::Corner) {
                break;
            }
        }
    }
    const double rate = static_cast<double>(scored) / static_cast<double>(TRIALS);
    REQUIRE(rate >= 0.70);
    REQUIRE(rate <= 0.82);
}

TEST_CASE("Stage 5C - Shooting-Range Free Kick Forms Wall & Resolves Cleanly", "[rules]") {
    fm::MatchSimulator sim;
    fm::MatchState state{};
    sim.initialize_match(state, 31415ULL);
    state.half = 1;
    state.play_state = fm::PlayState::OpenPlay;

    // Foul 22m straight out from Away goal (+52.5, 0) -> spot at (+30.5, 2.0)
    state.players[9].position = fm::Vec2{30.5f, 2.0f};
    state.players[12].position = fm::Vec2{31.0f, 2.0f};
    state.players[13].position = fm::Vec2{34.0f, 0.0f};
    state.players[14].position = fm::Vec2{34.5f, -3.0f};
    state.players[15].position = fm::Vec2{33.0f, 4.0f};
    state.players[16].position = fm::Vec2{35.0f, 6.0f};

    std::vector<fm::MatchEvent> evts;
    fm::MatchRules::award_foul(state, 12, 9, false, 2.5f, evts);
    REQUIRE(state.play_state == fm::PlayState::FreeKick);

    // Step through wall setup and ensure 2-5 defenders align in the wall cone >= 9.15m from spot
    for (int s = 0; s < 25; ++s) {
        sim.step_tick(state);
    }
    const fm::Vec2 fk_goal{fm::Pitch::target_goal_x(0, 1), 0.0f};
    const fm::Vec2 to_goal = (fk_goal - state.restart_spot).normalized();
    int wall_defenders = 0;
    for (std::size_t i = 12; i < 22; ++i) {
        const fm::Vec2 rel = state.players[i].move_target - state.restart_spot;
        const float d = rel.length();
        if (d >= 9.15f && d <= 10.8f && rel.normalized().dot(to_goal) > 0.80f) {
            wall_defenders++;
        }
    }
    REQUIRE(wall_defenders >= 2);
    REQUIRE(wall_defenders <= 5);

    // Continue stepping: free kick must resolve cleanly into OpenPlay/GoalScored/Corner/GoalKick (no deadlock)
    for (int s = 0; s < 40; ++s) {
        sim.step_tick(state);
    }
    REQUIRE(state.play_state != fm::PlayState::FreeKick);
    REQUIRE(std::isfinite(state.ball.position.x));
    REQUIRE(std::isfinite(state.ball.position.y));
}

TEST_CASE("Stage 5D - Enum Wire Indices Preserved & Appended Strictly (28..29)", "[rules]") {
    REQUIRE(static_cast<uint8_t>(fm::EventType::FreeKick) == 27);
    REQUIRE(static_cast<uint8_t>(fm::EventType::AerialDuel) == 28);
    REQUIRE(static_cast<uint8_t>(fm::EventType::Substitution) == 29);
    REQUIRE(fm::Pitch::TICKS_SAFETY_CAP > fm::Pitch::TICKS_FULL_TIME);
}

TEST_CASE("Stage 5D - High Ball Triggers AerialDuel & Headers Can Score Goals", "[rules]") {
    fm::MatchSimulator sim;
    fm::MatchState state{};
    sim.initialize_match(state, 54001ULL);
    state.half = 1;
    state.play_state = fm::PlayState::OpenPlay;

    // 1. Contested aerial ball at z = 2.15m in midfield -> triggers AerialDuel
    for (std::size_t i = 0; i < 22; ++i) {
        state.players[i].position = fm::Vec2{(i < 11) ? -35.0f : 35.0f, 26.0f};
        state.players[i].velocity = fm::Vec2{0.0f, 0.0f};
        state.players[i].action_cooldown_ticks = 0;
        state.players[i].move_target = state.players[i].position;
    }
    state.players[6].position = fm::Vec2{0.0f, -0.35f};
    state.players[17].position = fm::Vec2{0.0f, 0.35f};
    state.ball.owner_slot = -1;
    state.ball.last_touch_slot = 5;
    state.ball.last_touch_team = 0;
    state.ball.claim_lock_ticks = 0;
    state.ball.position = fm::Vec3{0.0f, 0.0f, 2.15f};
    state.ball.prev_position = fm::Vec3{-0.4f, 0.0f, 2.20f};
    state.ball.velocity = fm::Vec3{8.0f, 0.0f, -0.6f};

    sim.step_tick(state);
    bool found_duel = false;
    for (const auto& evt : sim.recent_events()) {
        if (evt.type == fm::EventType::AerialDuel) {
            found_duel = true;
            REQUIRE((evt.primary_slot == 6 || evt.primary_slot == 17));
            REQUIRE((evt.secondary_slot == 6 || evt.secondary_slot == 17));
            REQUIRE(evt.primary_slot != evt.secondary_slot);
        }
    }
    REQUIRE(found_duel);

    // 2. Attacking headers inside 6-yard box produce valid Shot and Goal outcomes
    bool saw_header_shot = false;
    bool saw_header_goal = false;
    for (uint64_t seed = 1ULL; seed <= 80ULL && !(saw_header_shot && saw_header_goal); ++seed) {
        fm::MatchState hs{};
        sim.initialize_match(hs, 8000ULL + seed);
        hs.half = 1;
        hs.play_state = fm::PlayState::OpenPlay;
        for (std::size_t i = 0; i < 22; ++i) {
            hs.players[i].position = fm::Vec2{-25.0f, -20.0f};
            hs.players[i].velocity = fm::Vec2{0.0f, 0.0f};
            hs.players[i].action_cooldown_ticks = 0;
        }
        hs.players[9].position = fm::Vec2{46.5f, 0.0f};
        hs.players[9].attrs.shooting = 18;
        hs.players[11].position = fm::Vec2{51.0f, 2.8f}; // Slightly off-center so headers can beat GK
        hs.ball.owner_slot = -1;
        hs.ball.last_touch_slot = 8;
        hs.ball.last_touch_team = 0;
        hs.ball.claim_lock_ticks = 0;
        hs.ball.position = fm::Vec3{46.6f, 0.0f, 2.10f};
        hs.ball.prev_position = fm::Vec3{46.2f, 0.4f, 2.18f};
        hs.ball.velocity = fm::Vec3{6.0f, -4.0f, -0.5f};

        sim.step_tick(hs);
        for (const auto& evt : sim.recent_events()) {
            if (evt.type == fm::EventType::Shot && evt.secondary_slot == -2) {
                saw_header_shot = true;
            }
        }
        for (int step = 0; step < 30; ++step) {
            sim.step_tick(hs);
            for (const auto& evt : sim.recent_events()) {
                if (evt.type == fm::EventType::Goal && evt.xg_value >= 0.5f) {
                    saw_header_goal = true;
                }
            }
            if (saw_header_goal || hs.play_state == fm::PlayState::GoalScored) break;
        }
    }
    REQUIRE(saw_header_shot);
    REQUIRE(saw_header_goal);
}

TEST_CASE("Stage 5D - Stoppage Time Extends Halves & Live-Play Grace Protects Active Shot", "[rules]") {
    fm::MatchSimulator sim;
    fm::MatchState state{};
    sim.initialize_match(state, 54002ULL);

    // Accumulate stoppage time in 1H (> 1200 ticks -> >= 2 min added)
    fm::MatchRules::add_stoppage_ticks(state, 2000u);
    state.tick = fm::Pitch::TICKS_PER_HALF;
    std::vector<fm::MatchEvent> evts;
    fm::MatchRules::evaluate(state, evts);
    REQUIRE(state.half1_stoppage_locked);
    REQUIRE(state.half1_end_tick > fm::Pitch::TICKS_PER_HALF);
    REQUIRE(state.play_state != fm::PlayState::HalfTime);

    // At half1_end_tick while a live shot is active, HalfTime MUST wait (grace window)
    state.tick = state.half1_end_tick;
    state.shot_active = true;
    fm::MatchRules::evaluate(state, evts);
    REQUIRE(state.play_state != fm::PlayState::HalfTime);

    // Once the shot clears (or grace expires), HalfTime blows cleanly
    state.shot_active = false;
    state.tick = state.half1_end_tick + 5u;
    fm::MatchRules::evaluate(state, evts);
    REQUIRE(state.play_state == fm::PlayState::HalfTime);
    REQUIRE(state.half == 2);
}

TEST_CASE("Stage 5D - Substitutions Enforce 5-Sub / 3-Window Cap & Reset Stamina", "[rules]") {
    fm::MatchSimulator sim;
    fm::MatchState state{};
    sim.initialize_match(state, 54003ULL);
    state.half = 2;
    state.play_state = fm::PlayState::ThrowIn;

    std::vector<fm::MatchEvent> evts;
    // Window 1: 2 subs share 1 window
    state.players[5].stamina_pct = 0.55f;
    state.players[6].stamina_pct = 0.55f;
    REQUIRE(fm::MatchRules::perform_substitution(state, 0, 5, 5, false, evts));
    REQUIRE(fm::MatchRules::perform_substitution(state, 0, 6, 3, false, evts));
    REQUIRE(state.players[5].stamina_pct == 1.0f);
    REQUIRE(state.players[6].stamina_pct == 1.0f);
    REQUIRE(state.subs[0].subs_used == 2);
    REQUIRE(state.subs[0].windows_used == 1);

    // End stoppage -> new window
    state.subs[0].in_stoppage_window = false;
    REQUIRE(fm::MatchRules::perform_substitution(state, 0, 7, 4, false, evts));
    REQUIRE(state.subs[0].windows_used == 2);

    // Window 3: 2 more subs hit the 5-sub cap
    state.subs[0].in_stoppage_window = false;
    REQUIRE(fm::MatchRules::perform_substitution(state, 0, 2, 1, false, evts));
    REQUIRE(fm::MatchRules::perform_substitution(state, 0, 1, 2, false, evts));
    REQUIRE(state.subs[0].subs_used == 5);
    REQUIRE(state.subs[0].windows_used == 3);

    // 6th substitution MUST be rejected even during halftime
    state.subs[0].in_stoppage_window = false;
    REQUIRE_FALSE(fm::MatchRules::perform_substitution(state, 0, 9, 6, true, evts));

    // Separate team verifies 3-window cap prevents a 4th non-HT window even with subs left
    REQUIRE(fm::MatchRules::perform_substitution(state, 1, 16, 5, false, evts));
    state.subs[1].in_stoppage_window = false;
    REQUIRE(fm::MatchRules::perform_substitution(state, 1, 17, 3, false, evts));
    state.subs[1].in_stoppage_window = false;
    REQUIRE(fm::MatchRules::perform_substitution(state, 1, 18, 4, false, evts));
    state.subs[1].in_stoppage_window = false;
    REQUIRE(state.subs[1].windows_used == 3);
    REQUIRE_FALSE(fm::MatchRules::perform_substitution(state, 1, 13, 1, false, evts));
    // Halftime does NOT consume a window, so a 4th sub IS allowed during HT
    REQUIRE(fm::MatchRules::perform_substitution(state, 1, 13, 1, true, evts));
    REQUIRE(state.subs[1].subs_used == 4);
    REQUIRE(state.subs[1].windows_used == 3);
}
