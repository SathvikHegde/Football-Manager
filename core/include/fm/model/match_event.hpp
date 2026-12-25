#pragma once
#include <cstdint>
#include "fm/math/vec2.hpp"

namespace fm {

enum class EventType : uint8_t {
    Kickoff = 0, Pass = 1, PassComplete = 2, PassIntercepted = 3, Dribble = 4, TackleWon = 5,
    Shot = 6, ShotOnTarget = 7, Save = 8, Goal = 9, OutTouchline = 10, OutGoalLine = 11,
    Corner = 12, GoalKick = 13, ThrowIn = 14, HalfTime = 15, FullTime = 16, TacticalChange = 17,
    OwnGoal = 18, ShotBlocked = 19, RestartRelease = 20, WoodworkHit = 21,
    Offside = 22, Foul = 23, YellowCard = 24, RedCard = 25,
    PenaltyAwarded = 26, FreeKick = 27,
    AerialDuel = 28, Substitution = 29
};

struct MatchEvent {
    uint32_t tick{0};
    EventType type{EventType::Kickoff};
    int8_t primary_slot{-1};
    int8_t secondary_slot{-1};
    Vec2 location{0.0f, 0.0f};
    float xg_value{0.0f};

    [[nodiscard]] constexpr bool operator==(const MatchEvent& o) const = default;
};

} // namespace fm

