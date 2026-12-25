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
