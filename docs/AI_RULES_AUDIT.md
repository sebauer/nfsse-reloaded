# AI rules audit (2026-12-09)

The old rule-based racecraft audited here (`ai_racecraft.gd`) was deleted on 2026-12-10; this audit stays as history.

Companion to [AI_RACECRAFT_DESIGN.md](AI_RACECRAFT_DESIGN.md). Four parts: the existing rules, the owner's wish list,
the new design's own rules, and a guard against regrowth.

How it was made: by reading `ai_racecraft.gd` (commit fa3c778) and the rule-like parts of `ai_driver.gd`, and three
of the owner's drive logs. "Shown" means seen in a log or stated as observed in a code comment or an existing check;
"inferred" means concluded from reading only, not reproduced. The driver's control rules (group D) were read at the
level of their descriptions and constants, not re-tested.

Verdicts: **needed** (solves a real problem and stays as a rule), **emerges** (the problem is real, the new objective
answers it without a rule), **redundant** (another rule already covers it), **contradicts** (works against another
rule in a concrete situation), **too fine** (real problem, split into more cases and thresholds than it has),
**unnecessary** (no problem left to solve).

## 1. Existing rules

### 1.1 Racecraft (`ai_racecraft.gd`), grouped by purpose

| # | Rule group (constants) | Real problem | Verdict | What happens |
|---|---|---|---|---|
| R1 | Perception: places along and across, speeds, sizes (`LOOK_*`, `LAT_JUMP`, `along_f`) | know where the others are | needed | keep, trimmed |
| R2 | Where a car ahead will be across the road (`PREDICT_T`, `PREDICT_MAX`, `LAT_STOP`, `CLOSE_MIN`, lo / hi stretch) | a car moving over | too fine | merge into one prediction (`PRED_LAT_T`) |
| R3 | "In the way" test (`_blocker`, `_hits`, `_corridor`, `_meet`: `CORRIDOR_MARGIN`, `HIT_GAP`, `MEET_ACCEL`, `OVERLAP_MAX`, `BESIDE_VLAT`, `LEVEL_TIE`) | which car limits me | redundant with the rollout | emerges |
| R4 | Follow speed (`FOLLOW_GAP`, `FOLLOW_REACT`, `FOLLOW_BRAKE`) | do not run into the car ahead, yet follow tight | needed | keep, as the one function for plan and tick |
| R5 | Follow extras (`FOLLOW_IN`, `FOLLOW_VF`, `CUT_VLAT`: lift for a cut-in) | a car cutting in close | too fine | merge into the yield rule |
| R6 | Pass gates (`PASS_DV`, `PASS_CLOSE_DV`, `PASS_TRIGGER_T` / `_GAP` / `_GT`, `REPLAN_TICKS`, `_nogap`) | do not start pointless passes | contradicts R4 (C1); redundant with R8 | drop |
| R7 | Held up (`HELD_DV`, `_held_up`, `_held_car`) | repair of R6 behind a car at equal speed | redundant (a patch on R6) | drop |
| R8 | Gain check (`_gains`: `GAIN_TOL`, `GAIN_LOOK`, `GAIN_DT`, `GAIN_AF`, `GAIN_FAC`) | pass only when it gains | needed, too narrow ("past within 400 m") | becomes the objective |
| R9 | Just passed / aborted / reserve / cooldown (`_strict`, `PASS_COOL_T`, `PASS_RESERVE_T` / `_DV` / `_A`, `PASS_BACK_T`) | no pass-back ping-pong | contradicts R4 and R7 (C1) | drop; one hysteresis |
| R10 | Pass abort (`PASS_GAIN_T`, `PULL_DV`, room) | stop a pass that no longer gains | redundant with deciding anew each time | emerges |
| R11 | Side choice (`SIDE_PREF`, `LONG_CORNER`, `SIDE_TIE`, `SLOW_SHARE`, `SWITCH_COST`, `CORNER_K`, `CORNER_LOOK`) | the side that pays | contradicts R8 (C6) | drop; the rollout decides |
| R12 | Pass path (`PASS_MARGIN`, `PASS_SOFT`, `RETURN_GAP`, `RETURN_T`, `PASS_DEPTH_T`, `PASS_WINDOW_MAX`, `PASS_REPLAN`, `PASS_TOL`) | room beside the car, only where needed | needed, too fine | merge: `CLEAR_SIDE` over the overlap stretch |
| R13 | Limits on re-targeting (`PASS_CHASE_STEP`, `PASS_CHASE_N`, `PASS_SWITCH_MAX`, `GAIN_HYST`) | flip-flop of a running pass | too fine (see C7) | one hysteresis |
| R14 | Hurry and evasion (`HURRY`, `EVADE_GRIP` / `_BRAKE` / `_EFF` / `_MARGIN` / `_COST` / `_STEPS`, `LOSS_COST`) | a late swerve with as little braking as possible | too fine | emerges: a path not clear in time is slowed by the follow speed |
| R15 | Margin for the tracking error (`ERR_GRIP`, `ERR_LOOK`) | the car does not follow a path exactly at the limit | needed in principle, effect small (contacts in the AL2 S-bend remain with it, AI_DRIVER.md "Known limits") | drop; named as a risk; comes back only with a log |
| R16 | Alongside rule (`SIDE_MARGIN`, `SIDE_EXTRA`, `SIDE_LONG`, `SIDE_PASS`, `SIDE_SOON`, `SIDE_ACCEL`, `SIDE_SOFT`, `SIDE_REARM_T`) | do not steer into a car beside | needed, too fine; margins contradict R12 (C4) | a wall in the path construction |
| R17 | Owner's rule 1: the car ahead owns its line (`_owns`, `OWN_HYST`, `BEHIND_GAP`) | who must give way | needed | keep as the one predicate |
| R18 | Squeeze (`LIGHT_VLAT`, `LIGHT_DV`, `SQUEEZE_T` / `_LIFT_DV` / `_LIFT_TICKS` / `_BRAKE` / `_BRAKE_TICKS` / `_LOSS` / `_RESET`) | behind yields, ahead holds | needed, too fine | the yield rule (`YIELD_DV`) |
| R19 | Tuck-in (14 `TUCK_*`) | do not go round the outside beside a car | contradicts the wish "never lift beside a car on a straight" (C3) | emerges |
| R20 | Speed on a plan's path (`_path_cap`, `_merge_cap`) | another radius needs another speed | needed | the path's own speed limit, same function in rollout and tick |
| R21 | Defence triggers (`DEF_RANGE`, `DEF_CLOSE`, `DEF_EARLY`, `DEF_PULL`, `DEF_PULL_MIN`, `DEF_VLAT`, `DEF_FAST_DV`, `DEF_FAST_LEN`, `DEF_LOOK`) | recognise a real attack | too fine; fires without an attack (C2) | the rival term |
| R22 | Defence move and timing (`DEF_SLACK`, `DEF_LATE`, `DEF_AHEAD`, `DEF_SHUT`, `DEF_MIN`, `DEF_STEP`, `DEF_LOSS`) | close the door, not more, not too dear | too fine | the cover candidate, priced by the objective |
| R23 | Defence safety (`DEF_NOSE`, `DEF_SIDE`, `DEF_ROOM`, `DEF_BACK`, `DEF_BACK_TOL`) | never into the attacker | needed; a third margin for R16's problem | wall + `SAFE_DECEL` |
| R24 | Defence end and re-arm (`DEF_DROP`, `DEF_OFF_SIDE`, `DEF_LINE_OFF`, `DEF_REARM_T`, `DEF_ONLINE`, `_def_lock`) | one move per attack | needed, too fine | one flag per rival |
| R25 | Blocked-road mode (`BLOCK_V`, `BLOCK_V_OFF`, `BLOCK_TIME`, `BLOCK_CLEAR`) | notice that waiting is pointless | unnecessary as a mode | emerges: standing scores nothing |
| R26 | Blocked stages 1 and 2 (`BLOCK_MARGINS`, `BLOCK_OVERLAP`, `BLOCK_PASS_V`, `BLOCK_GRAVEL_V`, `BLOCK_WALL`, `BLOCK_STEER_K`, `BLOCK_MERGE_MIN`) | a tight gap, then the gravel | needed as an order, too fine | two prices and `TIGHT_V` |
| R27 | Push (`BLOCK_PUSH_V`, `BLOCK_PUSH_DEAD`, `BLOCK_PUSH_MOVE`, `BLOCK_RETARGET`) | wall to wall | needed | `PUSH_V`; the dead timer joins the stuck timer (D7) |
| R28 | Back-up (6 `BLOCK_BACK_*`) | nose to tail nothing can be steered | needed | keep in the driver, `BACK_GAP` |
| R29 | Horn (7 `HORN_*`) | the game's horn | needed | unchanged, own file |
| R30 | Plans in the air, crashed, spun (hop rule) | no jump of the reference | needed | simpler: the path array just stays |
| R31 | Lateral budgets (`MOVE_ACCEL` 3, `SIDE_ACCEL` 6, `MOVE_GRIP` 0.9, `EVADE_GRIP` 1.0; driver: `REJOIN_ACCEL` 2, `EXIT_GRIP`) | how hard a lateral move may be | redundant: six numbers for one quantity | one: `MOVE_GRIP`, floor `REJOIN_ACCEL` |
| R32 | Car kinds (RACER / TRAFFIC) | traffic must never be touched | needed (later) | keep as soft / hard |

### 1.2 Driver (`ai_driver.gd`), rule-like parts

| # | Rule group | Real problem | Verdict | What happens |
|---|---|---|---|---|
| D1 | Lazy line (9 `LAZY_*`) | no sweeping across a straight for a line that gains nothing there | needed; the same idea as "merge back after a pass" in racecraft, done twice (`lazy_resume`, bounded merge back) | keep in the driver; the planner reads it as base |
| D2 | Rejoin (9 `REJOIN_*`) | back to the reference after a real disturbance | needed | keep; its racecraft branches (`rc_jump`, `rc_merge`, `back`, `rj_x0`) go |
| D3 | Gravel exit (`EXIT_*`, `EDGE_MARGIN`) | off the shoulder quickly, then softly to the line | needed; contradicted racecraft's "never the gravel" (C8) | keep for the driver's own captures only |
| D4 | Racecraft caps in the pedals (`cap`, `cap_dec`, `cap_brake`, `cap_add`: three blocks in `inputs()`) | lift without braking, minimal brake | contradicts the profile's own braking (C5) | one cap with its deceleration |
| D5 | Understeer response, throttle and brake friction circle, steering cap (13 `US_*`, `THR_U*`, `EFF_CAP_*`) | the car at its limit | needed; `US_*` looks too fine (two triggers, 13 numbers) but is solo driving and verified by `ai_drive` | keep; out of scope |
| D6 | Slide catch, spin, turn-around (`CATCH_*`, `SPIN_*`, `TURN_*`) | a spun car gets going again | needed; `_turn_yield` scans the cars itself (redundant with perception, minor) | keep |
| D7 | Stuck timers (`STUCK_TIME` 4 s, `STUCK_BLOCKED` 10 s, `TURN_STUCK` 20 s with `SLIP_HOLD`, racecraft's `BLOCK_PUSH_DEAD` 3 s) | never stand forever | needed, too fine: four timers for one purpose | two: nothing moves / a manoeuvre runs |
| D8 | Rubber band (17 `RB_*`) | a race for every player | needed (owner-tuned game setting) | keep; see W-6 for its clash with defending |
| D9 | Launch (`LAUNCH_*`) | a good start | needed | keep |
| D10 | `offset`, `keep_lane` | hooks for later stages | `offset` unnecessary (no caller sets it; plans are road laterals); `keep_lane` needed later | drop `offset` with the old racecraft; `keep_lane` becomes a bound for traffic |

### 1.3 Counts

42 rule groups (32 racecraft, 10 driver), one main verdict each:

| Verdict | Count | Groups |
|---|---|---|
| needed, kept as a rule | 16 | R1, R4, R17, R20, R27 ... R30, R32, D1, D2, D3, D5, D6, D8, D9 |
| real problem but too fine: merged into fewer | 10 | R2, R5, R12, R13, R16, R18, R23, R24, R26, D7 |
| emerges from the objective (no rule left) | 8 | R3, R8, R10, R14, R19, R21, R22, R25 |
| dropped (redundant, unnecessary or contradicting) | 8 | R6, R7, R9, R11, R15, R31, D4, D10 |

Contradictions found: 10 (section 1.4); 5 shown in a log or by the code's own record, 1 partly shown, 4 inferred from
reading. Constants: 160 in racecraft, of which about 135 belong to groups that are merged, emerge or drop.

### 1.4 Contradictions

| # | Rules | Situation | Where | Evidence |
|---|---|---|---|---|
| C1 | R4 follow tight + R9 strict + R6 closing gate + R7 held up | Behind a car that passed the AI. Following tight makes the closing speed 0. "Passed" sets `mode` 1, which switches the held-up exception off (`up = false`) and leaves the gate `bl.v >= v - PASS_CLOSE_DV` (2 m/s): never true at equal speed. The release needs a reserve of `PASS_RESERVE_DV` 5.0 m/s | `_pass_mode` 1619, `_reserve` 1633, `_try_pass` 1750 ... 1764 | shown: log CY1 20:49:35, ticks 1441 ... 2224: gap 1.0 m, AI target 90.5, player 85.7 (reserve 4.8 < 5.0), throttle 215 ... 230, no plan event after tick 1561 |
| C2 | R21 trigger "beside the rear" + the missing rule "nothing at the start" | 0.7 s after the launch the player, slower (3.6 against 7.2 m/s), still overlaps the AI's rear 5 m to the side: counted as "pulled out" without any test that it is closing | `_try_defend` 2168 ... 2200; `update` 722 only excludes `hold` / `launching` | shown: same log, `#ev 177 plan ... to=defend ... def_why=beside_the_rear_partial` |
| C3 | R19 tuck-in + the wish "never lift for a car alongside on a straight" | on the grid the cars are alongside and the line crosses the other's place far ahead: the tuck-in lifts; the cap then releases, so the throttle alternates 255 / 0 | `_tuck_check` 1239, `_tuck_step` 1308 | shown: log CY1 20:46:11, ticks 163 ... 188, `why=tuck-in: lift`, cap 0.25 ... 1.5 m/s; patched in fa3c778 by a narrower condition |
| C4 | R12 `PASS_MARGIN` 0.5 + R16 `SIDE_MARGIN` 0.6 + `SIDE_EXTRA` 0.3 + R23 `DEF_ROOM` 0.25 + R14 `EVADE_MARGIN` 0.3 + R3 `CORRIDOR_MARGIN` 0.5 | one geometric question (how close beside a car) has five answers; a pass placed at 0.5 m becomes an alongside case that wants 0.6 + 0.3. The code already carries an exception for it (`PASS_MARGIN - PASS_TOL` for the pass car, else `SIDE_MARGIN`) | `_side_bounds` 923, `_keep_clear` 1046 | inferred (the exception in line 923 shows the clash was met) |
| C5 | D4 squeeze "lift only, never the brake" + the profile's braking for a corner | squeezed in a braking zone the lift replaced the braking the corner needs: about 1 m/s over the profile, brake on and off | `ai_driver.gd` `inputs()` 982 ... 1000 (comment) | shown by the code's own record and check `y` (2026-12-09); patched by a second pedal computation |
| C6 | R11 side preference + R8 gain check | before a corner longer than `LONG_CORNER` the score prefers the outside; the gain check rejects the outside against a car on the inside. The best-scored candidate is the one that is then thrown away | `_try_pass` 1782 ... 1785 and 1836 | inferred |
| C7 | eleven separate anti-flip-flop devices: `REPLAN_TICKS`, `PASS_COOL_T`, `SIDE_REARM_T`, `DEF_REARM_T`, `PASS_SWITCH_MAX`, `PASS_CHASE_N`, `GAIN_HYST`, `SWITCH_COST`, `PASS_TOL`, `OWN_HYST`, `BLOCK_V_OFF` | each guards one pair of states; between pairs nothing guards, and a timer of one can block the exit of another (C1 is such a case) | throughout | partly shown: C1 is one instance; the log 20:49:35 also has three state changes merge back / line within 27 ticks (`#ev 436 ... 463`), effect on the path not checked |
| C8 | D3 gravel exit + racecraft "never the gravel" | a merge back whose path left the road further on was turned into a gravel exit, whose first stage is not clamped: 2.5 m onto the gravel at AL2 389 | `ai_driver.gd` `_capture` 1318 ... 1326 (comment) | shown by the code's own record (owner's log), patched by a racecraft branch in the driver |
| C9 | D8 rubber band holding the AI back + R21 ... R24 defending | the AI is slowed on purpose so that the player catches up, then closes the door on him | `rb_cap`, `_try_defend` | inferred; a decision for the owner (W-6) |
| C10 | R17 "ahead keeps its line, contact is the other's business" + R23 "never into a car, `DEF_ROOM`" + R16 "leave room alongside" | the same car at the AI's rear is treated three ways depending on which plan is running | `_owns` 953, `_def_back` 2406, `_side_bounds` 903 | inferred |

## 2. The owner's wish list

| # | Wish (as briefed) | Finding |
|---|---|---|
| W-1 | wants to go fast, speed has priority; close to its line; beside a car pushed only as far as needed | "close to its line" overlaps with the owner's own lazy line (2026-12-08): on a straight the line is not held. One principle covers both: the lateral place matters only where it costs time (P4) |
| W-2 | passes when it really gains, on the side that pays; reacts at once to a gap; goes round slow / standing / braking cars; no pass path that loses time; no weaving | "no path that loses time" against "goes round a standing car" (that path loses against the empty road): both hold when the comparison is with the alternative, not with the empty road (P1). "At once" against "no weaving": both hold with one threshold: at once when the gain is clear (P4) |
| W-3 | never lifts for a car alongside on a straight; follows tight, brakes only when a collision threatens | conflicts with W-5 "behind yields" (a yield is a lift) and with the tuck-in decision of 2026-12-09 on a straight that leads into a corner. Shorter: slows only for a car in its way that has the right of way (P2), or when slowing gets it further (P1) |
| W-4 | defends only by closing the door against a real, immediate attack; one lane change; not so late that it crashes; never a different line across corners; nothing for a follower; nothing at the start | "could dive inside at corner entry" against "never a different line across corners": holding the inside to the braking point changes the entry of that one corner. Needs a decision (below). The rest is P5 with P2 / P3 |
| W-5 | alongside = bumpers overlap; light contact acceptable; squeezed: ahead holds, behind yields; gravel last; blocked road: find a way | "light contact acceptable" against "brakes only when a collision threatens" and "not so late that it causes a crash": needs the distinction of P3 (a brush side to side at equal speed is accepted; a hit with closing speed never). "Gravel last" and "find a way" are an order of prices (P1) |
| W-6 | believable and beatable; strength and rubber band stay | clashes with W-4 when the rubber band holds the AI back (C9). Needs a decision |
| W-7 | later: 8 cars, traffic with oncoming cars, police | no conflict; asks that no rule names "the player" |

Proposed short set: P1 ... P5 as in the design, section 2, plus the game settings (strength, rubber band, persona).
Every wish is covered: W-1 by P1 + P4; W-2 by P1 + P4; W-3 by P2 + P1; W-4 by P5 under P2 / P3; W-5 by P2 + P3 +
the prices of P1; W-6 by the settings. Nothing is dropped silently; what changes meaning is listed here:

Decisions for the owner:
1. **W-3 stands** (owner, 2026-12-09): never lifts for a car alongside on a straight. Directly before a corner it may
   drop in behind when that gets it further. In the build a lift beside a car comes from the yield only (the other
   owns the road and the sides are about to touch); a tuck-in before a corner is not built as a move of its own.
2. **Defending into a corner.** Either the door is held up to the braking point and that corner is entered tighter
   (its cost counted; recommended, it is what "dive inside at corner entry" needs), or defending happens on
   straights only.
3. **Defending under the rubber band.** Recommended: `RIVAL` fades to 0 as far as the rubber band holds the AI back.
4. **Taking the line back after a pass.** Rule 1 says: as soon as the other's front is behind the AI's centre, even
   if it still overlaps the rear. Recommended: keep exactly that (no second margin); accept the brush it can cause.

## 3. The new design's own rules

Constants: the table in the design, section 7, gives for each what fails without it. Two were removed by this test
while writing: a credit for the speed at the horizon's end (the progress difference alone already decides the 20:49
case) and a separate length by which the AI must be ahead before crossing in front (rule 1 answers it).

Rules and special cases that remain:

| Rule | Fails without it |
|---|---|
| progress objective with prices | nothing decides |
| follow speed on every tick | a cut-in between two decisions is hit |
| `owns` (walls, yield, hold) | two cars side by side both move over, or both lift |
| one hysteresis | weaving between near-equal paths |
| cover candidate + rival term | no defending at all (acceptable: `RIVAL` 0) |
| one cover per rival | the rival changes side, the AI follows: weaving, which the owner excludes |
| `SAFE_DECEL` test of the cover | a door closed into a crash |
| hard kind for traffic | an oncoming car is "a contact with a price" |
| no decision while held, in the air, crashed, spun | plans for a car that cannot steer |
| back-up manoeuvre | nose to tail no path can be steered: stands forever |
| the speed limits `TIGHT_V` / `PUSH_V` near a car closer than `CLEAR_SIDE` | a tight gap is taken at racing speed |
| horn | (game feature, not a driving rule) |

Checked pairwise; where two can apply at once, the order is:

1. **Follow speed and yield** (every tick) limit the speed whatever was decided.
2. **Impossible** (wall, no room, hard obstacle) removes candidates before scoring; `owns` therefore beats the rival
   term: no cover into a car alongside.
3. **Score** with its prices orders what is left.
4. **Hysteresis** applies last and never keeps an impossible plan.

Pairs that looked like conflicts:
- yield against "no lift beside a car": yield needs paths that overlap across *and* the other owning the AI; beside
  a car with room it never applies.
- follow speed against a tight-gap or push candidate: for the cars such a candidate squeezes past, the follow speed
  is replaced by `TIGHT_V` / `PUSH_V`; for every other car it stays. The candidate says which cars those are.
- hysteresis against "at once": the threshold is on the gain, not on time; a gap worth more than `SWITCH_GAIN` is
  taken on the next decision (at most 0.1 s).
- one cover per rival against the hysteresis: the flag only forbids a *second* cover; ending a cover is ordinary.
- lazy line (driver) against the planner's base: the planner reads the lazy path and never writes it while a plan
  runs; it hands a lateral back once (`lazy_resume`). One owner of the base at any time.

Not removable but not liked: the cover is a candidate built for one purpose. It is the only one.

## 4. Guard against regrowth

When the owner reports "it did X, it should have done Y":

1. Get the decision table of that tick (log `#cand`, or `replay_log --explain`). The question is always the same:
   why did X score higher than Y?
2. Fix in this order, and stop at the first that explains it:
   a. **Model**: the rollout drove X or Y wrongly (speed on a path, braking, the car's size).
   b. **Prediction**: the other car did not do what was predicted.
   c. **Candidates**: Y was never offered.
   d. **Objective**: Y was offered and predicted right but priced wrongly: change an existing price.
3. A new rule or constant only if a ... d cannot express it, and then it must show: the log tick it fixes; one line
   "fails without it" in the table; that no existing check changes its result; its place in the order of precedence;
   and that it is not named after a situation. The budget of 24 constants holds: beyond it, one goes for each that comes.
4. Never: a timer that forbids a decision for some time, a flag that remembers what another car did, an exception
   for one track or one speed. These three shapes are what C1, C2 and C7 were made of.
5. Every fix adds or changes one outcome check; a fix that needs a check of an internal value is a rule in disguise.

## 5. Principle 3 changed (owner, 2026-12-09): aggression, and the exploit test

P3 is now "avoid hits when possible, never by giving way first" (design document, section 2 and 4.6). Every rule of
the build that can make the AI slow down, move away or drop a candidate, with what a player can do against it:

| Rule | Backs off when | Player's lever | Verdict |
|---|---|---|---|
| follow speed | a car ahead overlaps the path's place where they meet | brake in front, weave in front | needed (never runs into a rear); costs 1.3 s / 2.3 s in the checks, the AI gets by |
| yield | the other owns the road, bumpers overlap, sides touching or about to | stay half a car ahead and swerve at it | by rule 1; repeatable; the owner may want a limit ("only once per car") but that would be a flag of the kind the guard forbids |
| wall, side by side | never moves away; never moves closer than now | lean on it | holds; moved by physics only |
| wall, the other owns | makes `CLEAR_SIDE` room | half a car ahead, squeeze | by rule 1 |
| contact price | a path with real overlap loses 40 m per m | sit where its path wants to go | prices, never forbids; with one car beside there is often only one candidate |
| impossible candidate | the driver's own way runs into a wall | none | not a retreat: the base candidate replaces it |
| hysteresis | another candidate must win by 2 m | weave slowly so the sides stay equal | the AI follows meanwhile; costs time, not a place |

Not exploitable by design: clearance below `CLEAR_SIDE` (free), the prediction (expected, not worst case), a car
behind the AI's centre (it is expected to yield, the AI takes its line once that car can have dropped back).

## 6. Owner's decisions of 2026-12-09, evening

- **Yield deleted** (rule and `YIELD_DV`). The table in section 5 changes: the rows "yield" and "wall, the other
  owns" are gone; beside a car there is one rule, the wall "not closer than now, touching at most". Remaining
  back-off rules: the follow speed (a car really ahead) and the contact price (a path into a car loses).
  Consequence to decide: a car over the AI's rear quarter keeps it off its line (old scenarios oa / ob).
- **No braking from a push.** Not an exception for contact: the path construction no longer makes kinks, so a moving
  wall or a displaced car cannot create a curve limit.
- **End speed in the score**, derived from the car's own acceleration (design 4.6). No constant.
- **Outside pass:** no rule; numbers in the report; one general discount proposed, not built.

## 7. State 2026-12-10

- Path construction replaced (design 4.6): beside the racing line, bend budget from the grip the line leaves,
  reachable bounds, no clamp. The per-decision invariant is counted in the verify runs.
- The rollout's acceleration comes from the calibration (`cal.acc`).
- Still open, in this order: contacts when passing in corners (i, k, AL2); side changes on the approach (no model
  clearly better yet); a car leaning on the AI carries it across the road (collision physics, owner's decision);
  the car at the AI's rear quarter (oa / ob) and the look-ahead over the following corners (owner's decisions of
  2026-12-09, not started).
- Constants used: 15, unchanged.

