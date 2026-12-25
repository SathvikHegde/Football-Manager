#pragma once
#include <array>
#include <cstdint>
#include "fm/math/rng.hpp"
#include "fm/math/vec2.hpp"
#include "fm/math/vec3.hpp"
#include "fm/model/player.hpp"

namespace fm {

struct BallState {
    Vec3 position{0.0f, 0.0f, 0.0f};
    Vec3 prev_position{0.0f, 0.0f, 0.0f};
    Vec3 velocity{0.0f, 0.0f, 0.0f};
    Vec3 spin_rad_s{0.0f, 0.0f, 0.0f};
    int8_t owner_slot{-1};           // -1 if loose in flight/ground
    int8_t last_touch_slot{-1};
    int8_t last_touch_team{-1};
    uint16_t claim_lock_ticks{0};    // Prevents instant re-claim by passer

    [[nodiscard]] constexpr bool operator==(const BallState& o) const = default;
};

enum class FormationId : uint8_t {
    F_442, F_433, F_4231, F_352, F_532
};

struct TacticalConfig {
    FormationId formation{FormationId::F_442};
    std::array<Vec2, 11> base_anchors_norm{}; // Normalized [0,1] pitch positions
    float defensive_line{0.5f};     // 0.0 (Deep Drop) to 1.0 (High Line)
    float pressing_intensity{0.5f}; // 0.0 (Stand Off) to 1.0 (Gegenpress)
    float passing_directness{0.5f}; // 0.0 (Short/Tiki-Taka) to 1.0 (Direct/Long Ball)
    float tempo{0.5f};              // 0.0 (Patient) to 1.0 (Fast Pace)

    [[nodiscard]] constexpr bool operator==(const TacticalConfig& o) const = default;
};

enum class PlayState : uint8_t {
    Kickoff = 0, OpenPlay = 1, ThrowIn = 2, GoalKick = 3, Corner = 4, GoalScored = 5, HalfTime = 6, FullTime = 7,
    FreeKick = 8, Penalty = 9, OffsideRestart = 10
};

struct OffsideSnapshot {
    bool active{false};
    int8_t attacking_team{-1};
    int8_t passer_slot{-1};
    float ball_x_at_kick{0.0f};
    std::array<bool, 22> flagged{};

    [[nodiscard]] constexpr bool operator==(const OffsideSnapshot& o) const = default;
};

struct BenchPlayer {
    uint32_t player_id{0};
    RoleId role{RoleId::Midfielder};
    PlayerAttributes attrs{};
    bool used{false};

    [[nodiscard]] constexpr bool operator==(const BenchPlayer& o) const = default;
};

struct TeamSubState {
    uint8_t subs_used{0};
    uint8_t windows_used{0};
    bool in_stoppage_window{false};
    std::array<BenchPlayer, 7> bench{};

    [[nodiscard]] constexpr bool operator==(const TeamSubState& o) const = default;
};

struct MatchState {
    uint32_t tick{0};
    uint8_t half{1};
    uint8_t score_home{0};
    uint8_t score_away{0};
    PlayState play_state{PlayState::Kickoff};
    uint16_t restart_timer_ticks{0};
    int8_t restart_team{-1};
    Vec2 restart_spot{0.0f, 0.0f};
    BallState ball{};
    std::array<PlayerAgent, 22> players{};
    TacticalConfig home_tactics{};
    TacticalConfig away_tactics{};
    RngState rng{};

    // Stage 2: Match flow, transition tracking, and shot-flight state
    uint8_t kickoff_team{0};
    int8_t restart_taker_slot{-1};
    int8_t last_possessing_team{-1};
    uint32_t possession_change_tick{0};
    bool shot_active{false};
    bool open_play_pass_active{false};
    int8_t shot_shooter_slot{-1};
    int8_t pass_target_slot{-1};
    int8_t last_passer_slot{-1};           // Slot that passed the ball to the current carrier (anti-ping-pong)
    uint32_t last_pass_received_tick{0};   // Tick when the current carrier received that pass
    uint32_t shot_fired_tick{0};
    Vec2 shot_gk_start_pos{0.0f, 0.0f};
    Vec2 shot_origin{0.0f, 0.0f};
    Vec3 shot_target_pos{0.0f, 0.0f, 0.0f};
    float shot_initial_speed{0.0f};
    uint16_t stuck_ball_ticks{0};
    Vec2 last_ball_check_pos{0.0f, 0.0f};

    // Stage 5C: Core laws (offside snapshot, free kicks, penalties, active GK slot)
    OffsideSnapshot offside_snapshot{};
    uint8_t home_gk_slot{0};
    uint8_t away_gk_slot{11};
    bool free_kick_direct{true};
    bool penalty_in_flight{false};
    int8_t penalty_taker_slot{-1};
    int8_t penalty_gk_guess{0}; // -1 = -Y dive, 0 = hold center, +1 = +Y dive

    // Stage 5D: Aerial headers, dynamic stoppage time & 7-player bench substitutions
    bool shot_is_header{false};
    bool half1_stoppage_locked{false};
    bool half2_stoppage_locked{false};
    bool ht_subs_done{false};
    uint8_t stoppage_added_min_half1{0};
    uint8_t stoppage_added_min_half2{0};
    uint32_t stoppage_accum_half1{0};
    uint32_t stoppage_accum_half2{0};
    uint32_t half1_end_tick{54000};
    uint32_t half2_end_tick{108000};
    std::array<TeamSubState, 2> subs{};

    [[nodiscard]] constexpr uint8_t gk_slot(uint8_t team_id) const noexcept {
        return (team_id == 0) ? home_gk_slot : away_gk_slot;
    }

    [[nodiscard]] constexpr uint8_t current_stoppage_added_min() const noexcept {
        return (half == 1)
            ? (half1_stoppage_locked ? stoppage_added_min_half1 : 0u)
            : (half2_stoppage_locked ? stoppage_added_min_half2 : 0u);
    }

    [[nodiscard]] constexpr bool operator==(const MatchState& o) const = default;
};

} // namespace fm
