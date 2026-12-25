# Football Manager Clone: Match Engine Realism, Rules & Performance Specification (`SPEC_MATCH_ENGINE.md`)

## 1. Purpose, Baseline & Strict Engineering Rules

This document specifies **Stages 5A through 5E**: upgrading the deterministic C++20 20 Hz match engine (`fm_core` `0.5.0` → `0.6.0`) to fix confirmed realism and telemetry defects, complete the core laws of association football deferred from `SPEC_REMEDIATION.md`, re-calibrate pacing against real-football secondary metrics, and optimize simulation throughput. It extends `SPEC.md` and `SPEC_REMEDIATION.md`.

### Current Baseline (Engine `0.5.0` / Stage 4.7C on Godot `4.8-stable`)
* **Backend (`core/`, `gdextension/`, `cli_harness/`, `tests/`):** Cross-OS deterministic C++20 20 Hz simulation, pure IEEE-754 transcendental math in `core/include/fm/math/det_math.hpp`, swept ball-line/woodwork/interception physics, 90-checkpoint rollback, Phase R4 recalibrated (`44/44` `ctest` passing), thin `MatchEngineBridge` GDExtension exposing the 93-float packed frame wire format and 6-float packed event buffer.
* **Live Headline Calibration (`fm_sim_cli` `0.5.0`, 200 matches, 8 threads, seed `3735928559`):**
  * **Equal (`12 vs 12`, `4-4-2`):** Goals `2.69` (`2.40–3.00`), Shots `25.80` (`20.00–28.00`), SoT `37.9%` (`30.0–42.0%`), Pass `83.2%` (`78.0–86.0%`), Home Poss `49.9%` (`48.0–52.0%`) — all 5 headline bands pass.
  * **Lead (`16 vs 12`, `4-4-2`):** Goals `3.77` (`3.20–4.10`), Home Win `92.5%` (`> 65.0%`), Shots `26.29` (`24.00–32.00`), SoT `42.1%` (`35.0–48.0%`), Pass `83.6%` (`82.0–89.0%`), Home Poss `59.6%` (`58.0–66.0%`) — all 6 headline bands pass.
  * **Wall Time:** `6.625 s` (`261.77 ms/match`) observed for Lead and `16.204 s` (`645.50 ms/match`) under transient host load for Equal (`PROGRESS.md` recorded `~6.2 s` unloaded for both).
* **Confirmed Secondary & Realism Defects Exposed by Audit (`12 vs 12`, `4-4-2`):**
  * **Passes / Match:** `1,615.8` (real football `~850–1,050`, roughly 1.6–1.8× too ping-pongy).
  * **Tackles Won / Match:** `411.1` (real football `~28–40`, roughly 10× too high due to per-tick proximity tackle rolls with no intent or facing gate).
  * **Interceptions / Match:** `277.0` (real football `~16–24`, roughly 12× too high because loose-ball recoveries, parries, and blocked rebounds also emit `PassIntercepted`).
  * **xG / Match:** `12.79` for `2.69` goals (`15.06` for `3.77` in `16 vs 12`, roughly `0.50` xG per shot — ignores shot angle, blockers, and goalkeeper position).
  * **Blocked Shots / Match:** `0.9` (target noted in `SPEC_REMEDIATION.md` is `2.0–6.0`, real football `~5–8`).
  * **Corners / Match:** `5.1` (target noted in `SPEC_REMEDIATION.md` is `6.0–14.0`, real football `~9–11`).
  * **Equal W / D / L Split:** `90 / 47 / 63` (`1.42–1.27` goals) — requires a `1,000`-match audit to distinguish sampling variance from structural asymmetry.
  * **Lead (`16 vs 12`) Margin:** `185 / 8 / 7` (`3.40–0.38` goals, `21.50–4.79` shots) — passes the floor check, but warrants verification that non-elite teams remain competitive after pacing and rule fixes.
  * **Missing Core Laws & Interactions:** No offside rule, no fouls/free kicks/penalties/cards, no player-to-player separation, no aerial duels/headers/crossing model, no stoppage/injury time, and no substitutions.
  * **Hygiene & Under-Wired Systems:** `passing_directness` only shifts ideal pass distance; `FrameMeta` omits `passing_directness` and `tempo`; defender shot blocks run after GK shot intercept; `tactical_anchors.cpp` relies on a transitive include for `det_math.hpp`; `utility_ai.cpp` recomputes constant dribble-ray trig and square roots inside nested loops.

### Strict Rules for the Coding LLM
1. **Strict Stage Gating (One Sub-Stage Per Session):** Execute **5A**, then **5B**, then **5C**, then **5D**, then **5E** in exact order. Do not mix stages in a single session.
2. **Preserve Strict Cross-OS Determinism:** Route all randomness strictly through `MatchState::rng`. Use `fm::math` transcendentals (zero standard-library transcendentals in `core/`), keep `/fp:precise` on MSVC and `-ffp-contract=off -fno-fast-math` on GCC/Clang, and never introduce clocks, unordered-container iteration, or thread-order dependencies.
3. **Preserve Existing Wire Indices & 2D/3D Compatibility:** Never renumber existing `EventType` (`0..21`) or `PlayState` (`0..7`) values; append new entries strictly at the end. Keep the 93-float `FrameSnapshot` layout backward-compatible unless an additive extension is strictly required and synchronized across `frame_snapshot`, `match_engine_bridge`, and `godot_client`.
4. **No Physical Cheating During Calibration:** Obey every bound in Section 5.2. Never restore inflated shot scatter, superhuman goalkeeper reach, magnetic claim radii, or binary tackle probabilities to force CSV targets.
5. **Minimal, Focused Client Changes:** Modify `godot_client/` only where required to consume newly appended events, play states, sent-off/substituted player visibility, assistant-referee offside flags, and dynamic stoppage-time match length. Do not regress any Stage 4.6–4.7 graphics, `F5` `2D Classic` parity, replay, or Cinema Mode behavior.
6. **Zero Compiler Warnings & Clean Godot Headless Smoke Test:** Every stage must compile cleanly under `/W4 /WX` (MSVC) and `-Wall -Wextra -Wpedantic -Werror` (GCC/Clang), pass `ctest` in both Release and Debug, and exit `0` on Godot headless smoke check (`--headless --path godot_client --quit-after 30`) with zero script, shader, or orphan-node errors.
7. **Update `PROGRESS.md` & Determinism Hash Explicitly:** When a stage intentionally changes simulation trajectories, update the FNV-1a determinism hash in `tests/test_determinism.cpp` only at the end of that verified stage and log the updated calibration numbers and hash in `PROGRESS.md`.

---

## 2. Target File & Contract Architecture

### File Scope & Responsibilities

| Area | File Path | Stage | Responsibility |
| :--- | :--- | :---: | :--- |
| **Diagnostics & Stats** | `core/include/fm/engine/match_stats.hpp`, `core/src/engine/match_stats.cpp` | 5A | Add secondary breakdowns: shot distance/zone buckets, turnover sources, goal types, phase occupancy, possession sequence length, fouls/cards/offsides/headers/subs, and per-role summaries |
| **CLI Harness** | `cli_harness/batch_runner.hpp`, `cli_harness/batch_runner.cpp`, `cli_harness/main.cpp` | 5A, 5E | Print extended diagnostic table, export new CSV columns, support optional secondary-band checks and profiling breakdown |
| **Simulation Loop** | `core/include/fm/engine/match_simulator.hpp`, `core/src/engine/match_simulator.cpp` | 5A–5E | Fix tackle spam and interception attribution, reorder shot blocks ahead of GK intercept, track offside/foul/aerial/sub/stoppage state, cache per-tick opponent distances |
| **Execution & xG** | `core/src/ai/execution.cpp`, `core/include/fm/ai/execution.hpp` | 5A–5D | Replace linear xG with calibrated physical xG model, verify Magnus curl sign, wire `passing_directness` loft and crossing/header delivery, handle free kicks and penalties |
| **Ball & Kinematics** | `core/src/engine/ball_physics.cpp`, `core/src/engine/player_kinematics.cpp`, `core/include/fm/engine/player_kinematics.hpp` | 5A–5D | Add soft player-to-player separation, elevation jump/aerial support, consistent `fm::math` usage, and explicit collision clamping |
| **Tactical AI & Shape** | `core/src/ai/utility_ai.cpp`, `core/src/ai/tactical_anchors.cpp`, `core/src/ai/team_phase.cpp` | 5A–5E | Add direct `det_math.hpp` include, rebalance pass/dribble/shoot pacing, fully wire `passing_directness`, enforce offside-aware runs and 10-man shape adaptation, symmetric tie-breaks, hoist constant trig, eliminate inner-loop square roots |
| **Goalkeeper AI** | `core/src/ai/goalkeeper_ai.cpp` | 5A–5D | Handle free-kick wall/angle positioning, penalty dive guess/reaction model, aerial cross claiming, and clean shot-block interaction |
| **Rules & Match Flow** | `core/include/fm/engine/rules.hpp`, `core/src/engine/rules.cpp`, `core/include/fm/engine/pitch.hpp` | 5C–5D | Implement offside law, fouls, direct/indirect free kicks, penalties, cards, stoppage-time accumulation, and substitutions; expose hard safety tick cap for stoppage time |
| **Data Models** | `core/include/fm/model/match_state.hpp`, `core/include/fm/model/match_event.hpp`, `core/include/fm/model/player.hpp`, `core/src/model/team.cpp`, `core/src/model/tactics.cpp` | 5A–5D | Append new `EventType` and `PlayState` values, add discipline/sent-off, substitution bench, offside snapshot, aerial duel, and stoppage-time state fields; ensure defaulted equality comparisons stay complete |
| **Recording & Version** | `core/include/fm/recording/match_recording.hpp`, `core/src/recording/match_recording.cpp`, `core/include/fm/engine/version.hpp` | 5A, 5D, 5E | Store `passing_directness` and `tempo` in `FrameMeta`, document dynamic stoppage-time frame count convention, bump engine version to `0.6.0` in Stage 5E |
| **Tests** | `tests/test_rules.cpp`, `tests/test_physics.cpp`, `tests/test_match_loop.cpp`, `tests/test_rollback.cpp`, `tests/test_determinism.cpp`, `tests/test_calibration.cpp` | 5A–5E | Add targeted tests for every fixed bug, new football law, dynamic stoppage time, substitutions, symmetry sanity, performance regression, and updated cross-OS FNV-1a hash |
| **GDExtension Bridge** | `gdextension/src/match_engine_bridge.cpp`, `gdextension/include/match_engine_bridge.hpp` | 5A, 5C–5D | Read `passing_directness`/`tempo` directly from `FrameMeta`, format new events and play states, allow dynamic stoppage-time simulation ceilings, expose substitute/sent-off metadata where needed |
| **Godot Client Sync** | `godot_client/scripts/animation_director.gd`, `match_hud.gd`, `officials_3d.gd`, `match_playback_controller.gd`, `match_fx_manager_3d.gd`, `main.gd` | 5C–5D | Handle new event/play-state IDs, trigger linesman flag raises on offsides and fouls, replace hardcoded `54000`/`108000` half/full-time assumptions with actual recorded `half`/`HalfTime`/frame-count bounds |

### Appended Enum Contracts (Preserve Existing Indices)

* **`EventType` additions (existing `0..21` unchanged):**
  * `22` — `Offside`: flagged attacking offside; primary is offending attacker, secondary is passer, location is offense spot.
  * `23` — `Foul`: foul committed; primary is fouler, secondary is fouled player, `xg_value` encodes severity (`0` standard, `1` penalty box).
  * `24` — `YellowCard`: caution issued (includes first and second yellow); primary is offender.
  * `25` — `RedCard`: dismissal (straight red or second yellow); primary is offender, `xg_value` distinguishes straight red from second yellow.
  * `26` — `PenaltyAwarded`: penalty kick awarded following box foul; primary is taker or fouled player, location is penalty spot.
  * `27` — `FreeKick`: free kick restart initiated/taken; primary is taker, location is restart spot.
  * `28` — `AerialDuel`: contested high-ball header duel; primary is winner, secondary is defeated opponent.
  * `29` — `Substitution`: player change completed; primary is outgoing slot, secondary is incoming bench ID/index encoded cleanly.
* **`PlayState` additions (existing `0..7` unchanged):**
  * `8` — `FreeKick`: set-piece stop with opponent 9.15 m wall/exclusion.
  * `9` — `Penalty`: penalty-spot shootout state (no open-play defenders inside box/arc).
  * `10` — `OffsideRestart`: indirect free kick from offside spot (may share execution path with `FreeKick` while remaining distinct for HUD/officials).

### Hardcoded Match-Length Touchpoints to Remove in Stage 5D
Current sites assuming fixed `54000` / `108000` tick boundaries that must switch to recorded metadata or dynamic frame counts once stoppage time is enabled:

| File | Current Assumption | Required Replacement |
| :--- | :--- | :--- |
| `core/include/fm/engine/pitch.hpp` | `TICKS_PER_HALF = 54000`, `TICKS_FULL_TIME = 108000` | Retain regulation constants and add an explicit safety cap (e.g., max regulation plus generous stoppage ceiling) used by simulator/bridge loops |
| `core/src/engine/rules.cpp` | Exact equality check at `54000` and `>= 108000` | Compare against computed `half_end_tick` / `full_time_end_tick` (regulation plus accumulated stoppage time, waiting briefly if a live shot or penalty is in progress) |
| `gdextension/src/match_engine_bridge.cpp` | Caps simulation and rollback target at `TICKS_FULL_TIME` | Use the safety cap for full-match simulation and the actual active match length or safety cap for rollback clamping |
| `godot_client/scripts/animation_director.gd` | Assumes first half ends at tick `54000` | Derive scoring half from recorded `HalfTime` event tick or `FrameMeta` half field |
| `godot_client/scripts/match_playback_controller.gd` | Initializes `total_frames` to `108000` | Read actual recorded frame count from the bridge after simulation and rollback |
| `godot_client/scripts/match_fx_manager_3d.gd` | Normalizes match progress by `108000.0` | Normalize by actual `total_frames` (falling back safely if empty) |
| `godot_client/scripts/main.gd` | `HT` quick-jump jumps to fixed tick `54000` | Jump to actual `HalfTime` event tick when available |
| `godot_client/scripts/officials_3d.gd` | Stops warm-up subs at fixed tick `108000` | Stop at actual `FullTime` / `total_frames` and hide during `HalfTime` |

---

## 3. Technical Specifications by Subsystem

### 3.1 Extended Telemetry, Diagnostics & Symmetry Audit (Stage 5A)
* **Why First:** Tuning AI weights without breaking down *how* passes, turnovers, shots, and goals happen leads directly to overfitting the 5 headline numbers while secondary realism collapses.
* **New `MatchStats` Breakdowns (Team + Match Aggregate):**
  * **Shot Quality & Zones:** shots inside the 6-yard box, inside the penalty area, and outside the box; average shot distance; sum of calibrated xG vs. actual goals; open-play vs. set-piece (corner, free kick, penalty) goals and own goals.
  * **Turnover Taxonomy:** true open-play pass interceptions (strictly when an active pass is cut out), loose-ball recoveries, tackles won, shot blocks, and out-of-play losses.
  * **Possession & Tempo Structure:** total possession sequences, average passes per possession sequence, time spent in each `TeamPhase` (`InPossession`, `OutOfPossession`, `AttackingTransition`, `DefensiveTransition`), and out-of-play stop ticks.
  * **Discipline, Laws & Aerials (populated starting 5C/5D):** fouls committed, yellow cards, red cards, offsides, penalties won/scored, free kicks, aerial duels won, headed shots/goals, substitutions used, and stoppage seconds added per half.
  * **Role-Level Summary Counters:** aggregate shots, goals, passes, tackles, and interceptions bucketed by `RoleId` so striker vs. winger vs. midfielder balance is visible instantly without dumping per-player CSV bloat.
* **Symmetry Check:** Add a `1,000`-match equal-rating (`12 vs 12`, `4-4-2`) audit run in Stage 5A to check whether the `90 / 47 / 63` W/D/L split is sampling noise or reflects a real asymmetry (half-2 kickoff direction, goal-order evaluation, or anchor mirroring). Keep team-symmetric checks across both halves.

### 3.2 Core Realism Bug Fixes (Stage 5A)
* **Fix Contested Tackle Spam (`match_simulator.cpp`):**
  * Restrict tackle attempts strictly to defenders who are actively closing/tackling (not passively brushing past a carrier), respect a **per-defender tackle cooldown** separate from full movement stun, and gate attempts by a facing/approach angle check (front/side challenges differ sharply from trailing chases from behind).
  * Stop freezing beaten defenders in full `Idle` for `11` ticks; instead apply a brief deceleration/turn-recovery window so defenders visibly get beaten and chase rather than standing frozen.
  * Prepare the tackle contest result for Stage 5C foul branching (`clean win`, `deflection`, `failed miss`, and later `foul`).
* **Fix `PassIntercepted` False Positives (`match_simulator.cpp`):**
  * Emit `EventType::PassIntercepted` **strictly** when `open_play_pass_active` is true and an opponent intercepts that pass in flight.
  * Track loose-ball recoveries (after shot blocks, goalkeeper parries, deflections, clearances, and tackle spillages) separately in `MatchStats` instead of corrupting interception counts.
* **Reorder Outfield Shot Blocks Before GK Intercept (`match_simulator.cpp`):**
  * Evaluate swept outfield defender shot blocks immediately after woodwork rebound checks and **before** `resolve_shot_intercept` so a defender directly in front of a striker inside the 6-yard box properly blocks the shot before the goalkeeper can register a phantom save on the same tick.
* **Replace Linear xG Model (`execution.cpp`):**
  * Replace the linear distance-only xG estimate with a physically grounded logistic-style expected-goals model calibrated against actual simulated shot conversion:
    * Incorporate true **distance** to goal center (non-linear drop-off from 6-yard box to 30+ m).
    * Incorporate **visible goal angle** subtended between the two goalposts from the shooter's exact coordinate (penalizing narrow-angle shots).
    * Incorporate **defender lane density / pressure** between shooter and goalposts.
    * Incorporate **goalkeeper position offset** (open-goal / off-line bonus vs. centralized keeper penalty) and shot type modifier (penalty fixed near `0.76`, header vs. footed shot).
    * Target match-level calibration where aggregate `xG` tracks actual `goals` within `±15%` across 200-match batches.
* **Verify Magnus Curl Direction & Include Hygiene:**
  * Audit the horizontal cross-product sign of spin versus shot aim in `ball_physics.cpp` and `execution.cpp` across both halves (`attack_dir` `+1` and `-1`) so finesse shots bend naturally relative to the target corner rather than inadvertently flaring wrong-way from wide angles. Confirm with a dedicated physics unit test.
  * Add direct `#include "fm/math/det_math.hpp"` in `core/src/ai/tactical_anchors.cpp` instead of relying on transitive inclusion.
* **Store Full Tactical Sliders in `FrameMeta` (`match_recording.hpp/.cpp`, `match_engine_bridge.cpp`):**
  * Add quantized `passing_directness` and `tempo` percentage bytes for both teams to `FrameMeta` so `get_team_tactics_at_tick()` reads directly in constant time without scanning `checkpoint_mgr_.tactical_history()`. Keep rollback replay exact.

### 3.3 Player Separation, Tactical Wiring & Match Pacing Overhaul (Stage 5B)
* **Soft Player-to-Player Separation (`player_kinematics.cpp`):**
  * Add a lightweight pairwise soft separation pass after intended movement integration (excluding downed/sent-off actors): enforce a comfortable body radius (~`0.42–0.50 m` per player, separation threshold `~0.85–1.00 m`) with gentle elastic push-out so players never ghost through one another in congested penalty boxes, walls, or kickoff clumps.
  * Ensure separation respects pitch apron bounds and does not cause teleport jitter or destabilize goalkeeper goal-line positioning.
* **Full `passing_directness` Wiring (`utility_ai.cpp`, `execution.cpp`, `tactical_anchors.cpp`):**
  * Low directness (`0.0`, short/possession play): favors safer short lateral/triangle options, lower-loft turf passes, restrained forward-run distance, and patient hold/recycle behavior in buildup.
  * High directness (`1.0`, direct/long-ball play): rewards vertical progressive passes over safe sideways recycling, raises lofted switch/through-ball likelihood over midfield traffic, boosts early forward runs behind the line, and permits slightly higher pass-distance risk.
  * Add a rollback test verifying that changing *only* `passing_directness` (`0.1` vs `0.9`) at minute 60 produces divergent post-minute-60 frames and measurably shifts average pass distance.
* **Fix Ping-Pong Passing & Pacing (`utility_ai.cpp`, `execution.cpp`, `match_simulator.cpp`):**
  * Why `1,615` passes/match happens today: short first-touch carries, very short post-claim decision dwell, near-zero reward for holding/carrying into space against passive defenders, and rapid back-and-forth recycling between defenders/midfielders.
  * Address via football-realistic pacing:
    * Slightly longer realistic carry/control touch phases when unpressed in open midfield or wide lanes, with clear dribble-into-space incentive when defenders drop off.
    * Modest anti-ping-pong penalty for immediately returning the ball to the last passer unless under genuine pressing pressure.
    * Natural control/preparation pause on trapping higher-speed passes (`> 15 m/s`) before releasing the next pass or shot (governed by `dribbling`/`decisions` and `tempo`), eliminating instant laser-volley chains.
    * Replace fragile magic multipliers (`0.367`, `1.23`, `0.952`, etc.) with cleanly named, documented tuning constants grouped at the top of each AI module.
* **Team-Symmetric Tie-Breaking:**
  * Replace raw `j < player_index` tie-breaking in `utility_ai.cpp` with symmetric relative-slot ordering (`j % 11`) or geometric tie-breaking so neither Home nor Away nor lower slot indices carry hidden ordering bias across halves.

### 3.4 Core Football Laws: Offside, Fouls, Cards, Free Kicks & Penalties (Stage 5C)
* **Offside Law (`rules.cpp`, `match_simulator.cpp`, `utility_ai.cpp`):**
  * Maintain a lightweight **offside snapshot** captured at the exact tick a team initiates a forward pass, shot, cross, or through ball (`open_play_pass_active` / shot kick): record the ball's X coordinate, the attacking team ID, and every attacking teammate's position relative to the **second-last opponent** (including the goalkeeper) in attacking coordinates.
  * **Law Exceptions (Strictly Modeled):**
    * No offside inside the attacker's **own half** at kick tick.
    * No offside directly from **Goal Kick**, **Corner**, or **Throw-In** restarts.
    * No offside if the attacker was behind or level with the ball at the moment of the kick.
    * Deliberate opponent resets clear pending offside state; unintentional slight deflections do not wipe it.
  * **Resolution:** Trigger `EventType::Offside` and `PlayState::OffsideRestart` (indirect free kick at the offending player's position) only when an offside-flagged player becomes **actively involved** (receives/claims the ball or contests a loose-ball/aerial duel within interference radius).
  * **AI Awareness:** Keep attackers smartly timing runs around the offside line (based on `decisions`/`positioning` — elite forwards hover near level and avoid excessive flags, weaker/lower-`decisions` forwards occasionally stray offside).
* **Fouls, Yellow/Red Cards & Discipline (`match_simulator.cpp`, `rules.cpp`, `player.hpp`):**
  * Add per-player match discipline fields (`yellow_cards`, `sent_off`) inside `PlayerAgent` (defaulted cleanly in `operator==`).
  * When a tackle attempt misses or comes late — especially **from behind**, at high closing speed, or when the defender has lower `tackling` / `stamina_pct` — roll a realistic foul probability instead of a harmless miss.
  * **Card Escalation:**
    * Standard reckless/late fouls emit `EventType::Foul`.
    * High-severity, repeated, tactical/counter-stopping, or DOGSO (last-man denial of clear goal-scoring opportunity) fouls escalate to `YellowCard` or straight `RedCard`.
    * Second `YellowCard` automatically triggers `RedCard`.
  * **Dismissed Player Handling:** Sent-off players leave active simulation (`sent_off = true`), are parked safely off-pitch behind the tunnel apron (invisible in play / ignored by ball claims, tackles, collisions, offside checks, and passing targets), and their team's tactical anchor logic adapts naturally for 10-man (or fewer) shapes (e.g., dropping a forward/winger to protect central lanes, keeping GK intact). Add a clear safety floor if a goalkeeper is sent off (optional outfield swap or prevent straight-red GK abandonment without replacement so the goal is never left empty unintentionally).
* **Direct Free Kicks & Penalties (`rules.cpp`, `execution.cpp`, `goalkeeper_ai.cpp`):**
  * **Outside Penalty Area → `PlayState::FreeKick`:**
    * Opponents respect a `9.15 m` exclusion arc; in shooting range (`~17–30 m` central), build a compact **defensive wall** of 2–5 outfield defenders between ball and goal posts while the kicker chooses between a curled direct shot on goal (weighted by `shooting`) or a lofted delivery/short pass.
  * **Inside Own Penalty Area → `PlayState::Penalty`:**
    * Place ball on penalty spot (`±41.5 m, 0.0 m`), goalkeeper on goal line, taker at short run-up, and all other 20 players strictly outside the penalty box and `9.15 m` penalty arc.
    * Resolve shot placement vs. goalkeeper reaction/dive direction guess (realistic conversion rate **`~74–80%`**) and allow live rebound play after non-caught saves/woodwork hits.
* **Client Sync (Thin, Non-Breaking):**
  * Map `EventType` `22..27` and `PlayState` `8..10` in `match_engine_bridge.cpp`, `match_hud.gd` (`MAJOR_EVENT_TYPES` + color coding for cards/fouls/offsides/penalties), and `animation_director.gd` (linesman raised flag trigger on `Offside` and `Foul`, trip/whistle reaction hooks, kicked-restart animations for `FreeKick`/`Penalty`).
  * Ensure sent-off players are hidden cleanly in both 3D and `F5` `2D Classic` views.

### 3.5 Aerial Duels, Headers, Crossing, Stoppage Time & Substitutions (Stage 5D)
* **Aerial Duels, Headers & Crossing (`match_simulator.cpp`, `execution.cpp`, `utility_ai.cpp`):**
  * **High-Ball Window:** Extend loose-ball/pass interaction above the current `1.80 m` cutoff with a dedicated aerial contest band (`1.65 m` to `2.65 m`, peak reach scaled modestly by role/size or positioning/decisions). Currently balls `>= 1.80 m` fly straight overhead uncontested.
  * **Contested Header Duels:** When 2+ players from opposing teams converge on an aerial ball inside reach, resolve a fair deterministic contest (positioning, approach momentum, defender vs. attacker role bonus, mild variance) and emit `EventType::AerialDuel`. Winner redirects the ball purposefully:
    * Defending CBs inside their own box prioritize safe headed clearances wide/forward.
    * Attacking forwards/wingers inside the opponent's penalty box attempt a **headed shot** (using realistic lower speed and header scatter, wired to existing `Shot`/`ShotOnTarget`/`xg_value` and `Soccer Header` animation!).
    * Midfielders knock down controlled aerial passes to nearby teammates.
  * **Wing Crossing:** When a winger or overlapping fullback holds possession in wide final-third zones with teammates arriving inside the box, score a dedicated **cross** pass option (lofted ball targeting front-post, penalty-spot, or back-post corridors with curl spin) instead of only ground-passing backwards or forcing impossible tight-angle shots.
* **Dynamic Stoppage / Injury Time (`rules.cpp`, `match_state.hpp`, `match_engine_bridge.cpp`):**
  * Accumulate stoppage ticks per half from actual match interruptions: goals/celebrations, fouls/free kicks, penalties, cards, substitutions, and lengthy set-piece delays (realistic output: roughly `1–4 min` added in 1H, `2–6 min` added in 2H, capped cleanly for safety).
  * Do not cut off a half mid-flight while a live shot or penalty is active (brief grace window up to ~`3–5 s` until ball clears/resolves, matching real refereeing).
  * Add an explicit hard safety ceiling in `pitch.hpp` (regulation plus maximum stoppage buffer) used by `MatchEngineBridge`, `MatchSimulator`, and `MatchRecording`.
  * Remove all hardcoded `54000` / `108000` assumptions across `godot_client/` listed in Section 2 (`HT` jump button, `animation_director.gd` half detection, `match_playback_controller.gd`, `match_fx_manager_3d.gd`, `officials_3d.gd`), and format stoppage clock cleanly in `MatchHUD` (e.g., `45+2'` / `90+4'` or `47:12 (+2)`).
* **Substitutions (`match_state.hpp`, `rules.cpp`, `match_simulator.cpp`, `match_engine_bridge.cpp`):**
  * Support up to **5 substitutions per team** across at most **3 non-halftime windows** (halftime changes do not consume a window), backed by a lightweight **7-player bench** per team initialized deterministically alongside the starting XI (matching team rating and covering GK, defenders, midfielders, wingers, and forwards).
  * Trigger substitutions deterministically during dead-ball stoppages (`ThrowIn`, `GoalKick`, `Corner`, `FreeKick`, `HalfTime`, or post-goal kickoff) when:
    * An outfield starter drops below a fatigue threshold (e.g., `stamina_pct < 0.62–0.68`) after minute `55'`,
    * A team needs tactical adaptation (e.g., chasing a deficit late or replacing a booked defender), or
    * A goalkeeper is sent off (emergency GK swap pulling an outfield player if bench GK is used).
  * Preserve `slot_index` `0..21` on the wire so `FrameSnapshot` stays exactly 93 floats with zero breaking changes to Godot rigs — swap `player_id`, `attrs`, `stamina_pct = 1.0`, `yellow_cards = 0`, and emit `EventType::Substitution` (resetting back-number / visual label only if player metadata exposes squad numbers, otherwise preserving stable slot identity cleanly).

### 3.6 Hot-Loop CPU Profiling & Optimization (Stage 5E)
* **Profile Before Optimizing:** Capture a real single-thread and 8-thread baseline profile/timing breakdown of `fm_sim_cli` after Stage 5D rules land (measure time spent in Layer 1 rules, Layer 2 anchors, Layer 3 `utility_ai`, Layer 4 kinematics/separation/ball physics, and `MatchRecording` snapshot packing).
* **High-Value Algorithmic Optimizations (Bit-Identical Output Required!):**
  * **Hoist Constant Dribble-Ray Unit Vectors (`utility_ai.cpp`):** The 8 radial dribble angles never change; replace repeated per-evaluation `fm::math::cos` / `fm::math::sin` calls with precomputed compile-time unit vectors.
  * **Eliminate Redundant Square Roots:** Audit `utility_ai.cpp`, `tactical_anchors.cpp`, `match_simulator.cpp`, `execution.cpp`, and `rules.cpp` inner loops; compare squared distances (`length_sq()`) wherever only thresholds or nearest-neighbor rankings are needed.
  * **Per-Tick Pairwise Distance Cache (`match_simulator.cpp` → `utility_ai.cpp`):** Compute the symmetric `22×22` squared-distance table and per-player nearest-opponent lookup **once per tick** (only during `OpenPlay`), eliminating redundant repeated `11×11` opponent scans across pass openness, receiver space, dribble corridor, pressing rank, pressure factor, and tackling checks.
  * **Precompute Pass-Lane Segment Constants & Early Rejects:** Reject teammates beyond `vision_max_dist` or inside minimum distance using squared comparisons before any segment projection; reject off-line defenders outside the pass bounding box before computing exact segment distance.
  * **Batch Allocation & Memory Hygiene:** Ensure zero per-tick heap allocations inside `step_tick()` (reuse `recent_events_` and fixed stack arrays for caches and offside snapshots), and confirm `MatchRecording` reserves capacity cleanly including stoppage buffer without repeated reallocations.
  * **Bit-Identity Rule:** Verify optimization commits produce **100% bit-identical** match recordings and FNV-1a hashes to the pre-optimization Stage 5D build (run optimizations strictly *after* Stage 5D locks logic, before the final Stage 5E calibration tune).

---

## 4. Phased Implementation Plan (Stages 5A – 5E)

### Stage 5A: Extended Telemetry, Realism Bug Fixes & Symmetry Audit
**Scope:** Diagnostics and unambiguous bug fixes only. Zero new football laws, zero player separation, zero CPU refactoring.

#### Tasks
1. Extend `MatchStats`, `batch_runner`, and `fm_sim_cli` with the secondary diagnostic breakdowns from Section 3.1 (shot zones, turnover taxonomy, goal types, phase occupancy, sequence lengths, role summaries).
2. Run a `1,000`-match equal-rating (`12 vs 12`, `4-4-2`) symmetry check and record the result in `PROGRESS.md` to confirm whether Home/Away W/D/L has any systematic bias.
3. Fix contested tackle spam (intent/facing gate + separate tackle cooldown + recovery behavior without full defender freeze).
4. Gate `EventType::PassIntercepted` strictly to `open_play_pass_active`, counting loose-ball recoveries separately.
5. Reorder swept outfield defender shot blocks strictly ahead of goalkeeper `resolve_shot_intercept`.
6. Replace linear xG with the physically grounded distance/angle/blocker/GK model.
7. Verify Magnus curl spin sign in both halves with a unit test, add direct `det_math.hpp` include in `tactical_anchors.cpp`, and add `passing_directness`/`tempo` to `FrameMeta` (updating `MatchEngineBridge::get_team_tactics_at_tick()`).

#### Definition of Done (DoD)
* `ctest` passes `100%` in Release and Debug with zero compiler warnings.
* New unit tests pass for: (a) loose-ball parry/block never emitting `PassIntercepted`, (b) defender shot block taking precedence over GK save on close-range blocked shot, (c) tackle from behind / passive contact reduced cleanly vs. front-on tackle, (d) narrow-angle/long-range shots yielding lower xG than central 6-yard shots, (e) Magnus curl sign matching expected curve across both halves, and (f) `FrameMeta` returning exact `passing_directness`/`tempo` after rollback.
* `fm_sim_cli` prints full secondary diagnostics cleanly, and `PROGRESS.md` logs before/after metrics plus the `1,000`-match symmetry finding.
* Godot headless smoke test exits `0` with zero errors.

---

### Stage 5B: Player Separation, Tactical Wiring & Pacing Overhaul
**Scope:** Movement realism, full tactical slider impact, symmetric tie-breaks, and eliminating ping-pong passing. Zero new laws (`Offside`/`Fouls`/`Headers`/`Stoppage`/`Subs`) yet.

#### Tasks
1. Implement soft player-to-player separation in `player_kinematics.cpp` (with safe pitch-bound clamping and zero GK goal-line jitter).
2. Wire `tactics.passing_directness` across pass loft, progression/risk tolerance, and forward-run depth; add a rollback divergence test proving `passing_directness` alone changes simulation trajectories and average pass distance.
3. Rebalance pass/dribble/shoot pacing (carry-into-space incentives, anti-ping-pong penalty for instant return passes, trap/control dwell on fast incoming passes) and replace fragile magic constants with named documented tuning parameters.
4. Make off-ball nearest-mate tie-breaking team-symmetric.

#### Definition of Done (DoD)
* `ctest` passes `100%` in Release and Debug with zero compiler warnings.
* New unit tests verify: (a) no persistent sub-threshold player stacking during congested play, (b) `passing_directness` (`0.1` vs `0.9`) divergence and measurable average pass-distance shift, and (c) reduced pass volume moving sharply toward real-football territory (`~850–1,150` range prior to Stage 5C/5D laws).
* Interactive or visual sanity check confirms no separation jitter or weird ball-trap pauses in 3D/`2D Classic`; Godot headless smoke test exits `0`.

---

### Stage 5C: Offside Law, Fouls, Cards, Free Kicks & Penalties
**Scope:** Core laws of the game + thin GDExtension/Godot event sync.

#### Tasks
1. Append `EventType` `22..27` and `PlayState` `8..10` preserving all prior indices.
2. Implement offside kick-time snapshot, law exceptions (own half, goal kick, corner, throw-in, behind ball), active-involvement detection, `OffsideRestart`, and `decisions`/`positioning`-aware attacker run timing.
3. Implement directional/late fouls, yellow/second-yellow/straight-red cards, sent-off removal, and 10-man anchor adaptation (including GK dismissal handling).
4. Implement direct free kicks (`9.15 m` wall of 2–5 defenders when in shooting range, direct shot vs. delivery) and penalties (spot, arc exclusion, GK dive/reaction, live rebounds, `~74–80%` conversion).
5. Update `match_engine_bridge.cpp`, `match_hud.gd`, `animation_director.gd`, and `officials_3d.gd` (linesman offside/foul flag raises, card/penalty event colors, sent-off hiding in 2D/3D).

#### Definition of Done (DoD)
* `ctest` passes `100%` in Release and Debug with zero warnings.
* Unit tests prove: (a) offside triggered on forward pass beyond second-last opponent and suppressed in own half / on goal kick / corner / throw-in / behind ball, (b) missed high-speed rear tackle can emit `Foul` + `YellowCard`/`RedCard`, (c) second yellow triggers `RedCard` and removes player from active play/claims/offside/passing, (d) box foul awards `PenaltyAwarded` with valid spot/arc exclusion and realistic conversion rate over a batch, and (e) shooting-range free kick forms an opponent wall and resolves cleanly without deadlock.
* Multi-match batch (`200` matches) completes with zero deadlocks, zero stuck balls, and realistic foul/card/offside rates.
* Godot headless smoke test exits `0` with zero script/shader errors.

---

### Stage 5D: Aerial Duels, Headers, Crossing, Stoppage Time & Substitutions
**Scope:** Verticality, wing play, dynamic match duration, squad rotation, and removing hardcoded `54000`/`108000` assumptions.

#### Tasks
1. Add aerial contest band (`1.65–2.65 m`), `EventType::AerialDuel`, defensive headed clearances, attacking headed shots, and midfielder knockdowns.
2. Add dedicated wing crossing corridors (front post, penalty spot, back post) with curl spin when wide attackers spot box runners.
3. Implement dynamic per-half stoppage time accumulation, live-play grace completion, safety tick ceiling in `pitch.hpp`, and remove every hardcoded `54000`/`108000` limit listed in Section 2.
4. Add 7-player bench per team and deterministic substitutions (max `5` subs / `3` non-halftime windows, stamina/card/tactical/emergency-GK triggers) while keeping the 93-float `FrameSnapshot` intact.
5. Update `match_engine_bridge.cpp` and `godot_client/` (`MatchHUD` stoppage clock format, `HT` button jump target, `total_frames` progress normalization, `officials_3d.gd` warm-up end tick, `Soccer Header` clip triggers on `AerialDuel` / headed shots).

#### Definition of Done (DoD)
* `ctest` passes `100%` in Release and Debug with zero warnings.
* Unit tests prove: (a) high ball (`1.9–2.4 m`) triggers `AerialDuel` instead of passing overhead uncontested, (b) headers can produce valid `Shot` and `Goal` outcomes, (c) halves extend smoothly beyond `54000`/`108000` with positive stoppage time and never truncate mid-shot/penalty, (d) substitutions respect the 5-sub / 3-window cap, reset stamina to `1.0`, and never corrupt rollback determinism, and (e) rollback across halftime and stoppage time remains byte-identical.
* Godot headless smoke test exits `0`, and `F5` `2D Classic` + `Broadcast` playback handle variable-length stoppage-time matches and `HT` jump cleanly.

---

### Stage 5E: Hot-Loop Performance Optimization, Full Re-Calibration & `0.6.0` Release Lock
**Scope:** Profile-guided CPU optimization (verified bit-identical first!), full realism calibration across headline and secondary bands, cross-OS determinism lock, and version bump to `0.6.0`.

#### Tasks
1. Profile `fm_sim_cli` on a single thread and 8 threads to pinpoint top hot functions after Stage 5D.
2. Apply bit-identical optimizations from Section 3.6 (hoist 8 dribble-ray unit vectors, replace inner-loop square roots with squared distances, add per-tick `22×22` distance/nearest-opponent cache, early-reject pass-lane checks, verify zero heap allocations inside `step_tick()`). Confirm exact FNV-1a match before proceeding to tuning!
3. Run 200-match calibration batches (Equal `12 vs 12`, Lead `16 vs 12`, Mixed Formations) plus a `1,000`-match Equal symmetry batch; tune only physically grounded levers until all headline and secondary bands in Section 5.1 pass simultaneously while obeying Section 5.2.
4. Bump `core/include/fm/engine/version.hpp` to `0.6.0`, lock the updated cross-OS FNV-1a hash in `tests/test_determinism.cpp`, update `tests/test_calibration.cpp` assertions, update `PROGRESS.md` and `README.md` metrics/feature summary, and run full Windows Release/Debug (plus Linux GCC if available via WSL/CI) verification.

#### Definition of Done (DoD)
* Pre-tuning optimization step verified **bit-identical** to Stage 5D FNV-1a hash while reducing single-match CPU time noticeably.
* `ctest` passes `100%` in Windows Release, Windows Debug, and Linux GCC (CI/WSL), matching the exact `0.6.0` FNV-1a hash bit-identically across platforms.
* All three 200-match `fm_sim_cli --validate` batches pass headline and secondary target bands within the Section 5.3 performance budget.
* `1,000`-match Equal (`12 vs 12`) batch shows balanced Home/Away outcomes (no statistically significant side bias).
* Godot headless smoke test exits `0` with zero errors, and a quick live viewer inspection confirms smooth animation/replay/official/HUD behavior with offsides, cards, free kicks, penalties, headers, substitutions, and stoppage time visible.

---

## 5. Calibration Targets, Physical Guardrails & Performance Budget

### 5.1 Calibration Targets (`fm_sim_cli` `0.6.0`, Release, 8 Threads)

#### Primary Headline Bands (200-Match Standard — Must Pass All Three Batches)

| Metric | Equal (`12 vs 12`) | Lead (`16 vs 12`) | Mixed Formations (`12 vs 12`) |
| :--- | :---: | :---: | :---: |
| **Goals / Match** | `2.40 – 3.00` | `3.20 – 4.10` | `2.40 – 3.00` |
| **Shots / Match** | `20.0 – 28.0` | `24.0 – 32.0` | `20.0 – 28.0` |
| **Shots on Target %** | `30.0% – 42.0%` | `35.0% – 48.0%` | `30.0% – 42.0%` |
| **Pass Completion %** | `78.0% – 86.0%` | `82.0% – 89.0%` | `78.0% – 86.0%` |
| **Possession Split** | `48.0% – 52.0%` Home | `58.0% – 66.0%` Fav | `48.0% – 52.0%` Home |
| **Favorite Win %** | N/A (`1,000`-match `47–53%` parity incl. draws balanced) | `> 65.0%` (aim `~70–85%`, avoid `95%+` shutouts) | N/A |

#### Secondary Real-Football Bands (Equal `12 vs 12`, 200-Match Standard)

| Metric | Current `0.5.0` Baseline | `0.6.0` Target Band |
| :--- | :---: | :---: |
| **Passes / Match (combined)** | `1,615.8` | `800 – 1,150` |
| **Tackles Won / Match (combined)** | `411.1` | `25 – 55` |
| **True Pass Interceptions / Match** | `277.0` *(inflated)* | `15 – 40` |
| **Blocked Shots / Match** | `0.9` | `3.0 – 8.0` |
| **Corners / Match** | `5.1` | `7.0 – 13.0` |
| **Goal Kicks / Match** | `13.9` | `10.0 – 20.0` |
| **Throw-Ins / Match** | `43.6` | `28.0 – 50.0` |
| **Woodwork Hits / Match** | `1.0` | `0.2 – 1.2` |
| **Saves / Match** | `6.6` | `4.0 – 8.5` |
| **xG / Goals Ratio** | `4.75×` (`12.79 / 2.69`) | `0.85× – 1.15×` |
| **Fouls / Match (combined)** | N/A | `18.0 – 28.0` |
| **Yellow Cards / Match (combined)** | N/A | `2.5 – 5.0` |
| **Red Cards / Match (combined)** | N/A | `0.05 – 0.30` |
| **Offsides / Match (combined)** | N/A | `2.5 – 6.5` |
| **Penalties / Match (combined)** | N/A | `0.15 – 0.45` (`~74–80%` scored) |
| **Aerial Duels / Match (combined)** | N/A | `18.0 – 40.0` |
| **Stoppage Time (1H / 2H avg)** | `0.0 min / 0.0 min` | `1.0–4.0 min / 2.0–6.0 min` |
| **Substitutions / Match (combined)** | `0.0` | `4.0 – 10.0` |

*(If any secondary band conflicts slightly with a legacy primary band—for instance realistic header/blocked-shot rates nudging SoT%—document the trade-off explicitly rather than violating Section 5.2 guardrails.)*

### 5.2 Physical Guardrails (Hard Constraints — Do NOT Violate)

| Parameter | Allowed Physical Range | Forbidden Shortcut |
| :--- | :--- | :--- |
| Shooting horizontal scatter base (`sigma_theta`) | `0.14 – 0.28 rad` (`8° – 16°`) | No `> 0.30 rad` random shanks |
| Shooting vertical scatter base (`sigma_vz`) | `1.2 – 3.5 m/s` | No `7.6 m/s` sky-rockets |
| GK standing arm span | `0.95 – 1.30 m` | No `1.80 m` wingspan |
| GK max dive speed | `4.5 – 8.5 m/s` | No `12.2 m/s` teleports |
| GK `t_flight` multiplier | `1.00` (exact) | No time inflation |
| Receiver vs. interceptor claim radius ratio | `<= 1.6×` | No magnetic pass vacuums |
| Tackle success attribute coefficients | `<= 0.55` | No deterministic binary steals |
| Player soft-separation radius | `0.38 – 0.55 m` (`0.76 – 1.10 m` spacing) | No force-field repulsion bubbles |
| Aerial contest height ceiling | `<= 2.75 m` | No basketball-scale vertical leaps |
| Penalty conversion rate (avg rating `12 vs 12`) | `70% – 82%` | No `50%` coin flips or `99%` auto-goals |

### 5.3 Simulation Performance & Memory Budget (Release, Reference Desktop CPU)

| Metric | `0.5.0` Observed | `0.6.0` Target |
| :--- | :---: | :---: |
| **200-Match Headless Batch (8 threads)** | `~6.2 – 6.6 s` unloaded *(spike `16.2 s`)* | **`<= 5.0 s`** *(and strictly `<= 10.0 s` hard gate)* |
| **Single-Match Headless Avg** | `~260 ms` unloaded | **`<= 180 ms`** |
| **Single-Match Recorded (`MatchRecording` + 90+ Checkpoints)** | `~40.2 MB` frames + checkpoints | `<= 46 MB` (including stoppage buffer) |
| **Per-Tick Heap Allocations in `step_tick()`** | Minimal/reused event vector | **`0` steady-state allocations** |
| **Godot Playback & `F5` 2D Parity** | `0` errors (`4.8-stable`) | `0` regressions / `0` errors / `0` leaked new RIDs |

---

## 6. Deferred Roadmap Note (Out of Scope Here — Target Stage 6)
Do **not** implement these during Stages 5A–5E:
* League calendar, season simulation, standings, fixtures, or save/load persistence.
* Transfers, contracts, scouting networks, youth academies, or club finances.
* Knockout extra time (`2 × 15 min`) and post-match penalty shootouts.
* VAR review delays, handball law, or throw-in foul throws.
* Weather/wet-turf physics coupling inside `core/` (rain/wind remain presentation-only in `godot_client/` until Stage 6).
* Expanding player attributes beyond the current 10-attribute model or adding player injuries spanning multiple matches.

