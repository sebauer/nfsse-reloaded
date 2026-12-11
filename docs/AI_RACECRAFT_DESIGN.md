# AI racecraft: design for the rebuild

Status: concept for the owner's decision (2026-12-09); stages 1 + 2 built since (section 11, `ai_tactics.gd`), and the
old racecraft deleted on 2026-12-10. It replaces `ai_racecraft.gd`
(2944 lines, 160 constants, 116 functions) and the racecraft-specific branches in `ai_driver.gd`. The audit of the
existing rules, of the owner's wish list and of this design's own rules is in [AI_RULES_AUDIT.md](AI_RULES_AUDIT.md).

## 1. In one paragraph

Ten times a second the AI lists the few ways through the cars around it (its own path, and one path through each
free gap beside them), drives each of them ahead for 5 s in a simple model in which the other cars move as predicted,
and takes the one that gets it furthest along the road. It changes its mind only for a clear gain. Passing,
following, tucking in, going round a standing car and closing the door are not separate rules: they are which path
wins. Two things stay outside the comparison because they must hold on every tick: the follow speed (never run into
the car ahead) and the right of way between two cars side by side. The decision uses the same two functions in its
model, so the plan and the safety layer cannot ask for opposite things.

## 2. Principles (the short set, see the audit for how the owner's list maps onto it)

- **P1 Progress.** Take what gets furthest in the next seconds, compared with the alternatives that exist now (not
  with the empty road). Contact, gravel and standing still are prices in the same unit (metres), not prohibitions.
- **P2 Right of way by position.** A car whose front is behind the other's centre has no claim: the car ahead may use
  the road. From there on the two are side by side and each keeps its side. Who has no right of way yields: with the
  path first, with a lift second, with the brake last.
- **P3 Avoid hits when possible, never by giving way first** (owner, 2026-12-09; replaces "never cause a hit"). This
  is racing, not road traffic. The AI does not give up a gap, a place or speed because contact is possible. It
  yields only to a car that clearly has the place (rule 1: the AI's front behind that car's centre) and only where a
  real hit would follow, as late and as little as possible. Side by side it holds. It takes a gap that needs the
  other car to leave it normal racing room. Not meant: ramming as a goal, or running into the back of a car it
  could have avoided (the follow speed stays absolute). Section 4.6 says where this sits in the design and what a
  player can still exploit.
- **P4 Calm.** One decision is kept until another is clearly better; where the lateral place costs no time it is left
  alone.
- **P5 Rival.** One move may take the room of a car that would otherwise get past, if P2 and P3 allow it and it costs
  less than it saves.

## 3. Architectures compared

| | A: cleaned-up rules (state machine with utilities) | B: lateral danger / interest map (context steering) | C: sampled paths + rollout (recommended) |
|---|---|---|---|
| Idea | follow / pass / defend / recover states, each with trigger and exit; brake filter and side offset as in the TORCS robots | slots across the road; cars write danger, the line writes interest; take the best free slot | a few candidate paths in road coordinates, each simulated ahead with predicted cars, one score |
| Known from | Game AI Pro ch. 38, TORCS tutorial robot | F1 2011 (Fray): 4000 lines less than their rule system | Frenet planners (Werling), Predictive Spliner, the TUM graph planner; in miniature the old `_gains` |
| Sees time ("will I gain?", "is the gap still there when I arrive?", oncoming cars) | only through extra rules: this is what grew into 160 constants | no: a purely spatial planner passes too early (reported for Spliner and the Frenet planner in the Predictive Spliner paper) | yes, it is the method |
| Simplicity | simple to start, every new observation adds a rule | very simple | one mechanism; prediction is the part that needs care |
| CPU, 8 cars | negligible | negligible | measured 0.05 ms per candidate (below) |
| Testing / tuning | thresholds per state, they interact | few weights, but no number says why | every decision is a table of candidates with their metres; about 20 constants |
| Carries traffic, oncoming, police | new states per kind | lanes fit well, oncoming does not | oncoming cars are just predicted cars with negative speed |

Not considered further: game-theoretic planners (Liniger / Lygeros: blocking only appears when the pay-off rewards
staying ahead; solving the game per tick is far too heavy for GDScript) and learned drivers (GT Sophy: needs
training infrastructure; its lesson is used in P3: a blanket collision penalty makes the driver timid, who is at
fault must be part of the rule). From B the idea of gaps across the road is kept (C's candidates are the gaps), from
A the hysteresis on a score and the one-move rule for defending, from the traffic model MOBIL the pair "incentive
above a threshold" and "do not force the car behind to brake harder than a limit".

**Recommendation: C.** The failures in the logs are all failures to answer a question about the near future with
thresholds on the present. C answers it directly, and the answer can be printed.

**Cost, measured** (throwaway benchmark, typed GDScript, Godot 4.7.2 headless on this Mac, synthetic data, the
arithmetic of section 4: path of 80 nodes, 25 steps): 0.11 ms per decision with 4 candidates and 1 other car, 0.27 ms
with 6 candidates and 6 other cars, 0.44 ms with 10 candidates. **Estimated** for the real code (real limit lookups,
debug records): up to three times that. Seven AI cars deciding every third tick, staggered: about 2 ms per tick worst
case of the 33 ms. The old racecraft's cost was not measured.

## 4. The design

New file `ai_tactics.gd` (class `AiTactics`, one per driver), with the driver-facing interface the old class has:
`others`, `update(ai)`, `active`, `shift_at(ai, f)`, `cap`, `cap_dec`, the horn. All places are road coordinates:
s along the road (`TrackRoad.along_f`), d metres right of the node line.

### 4.1 Per decision (every `DECIDE_TICKS`, and at once when the running plan becomes impossible)

1. **Perceive** (kept from the old code): per car within the horizon's reach ahead and `LOOK_BEHIND` behind: s, d,
   speed along and across the road, acceleration (both filtered by `PRED_FILTER`), half length and width.
2. **Predict** every such car over the horizon: its speed now plus its acceleration, never above what the road ahead
   allows (the AI's own profile there, scaled by the pace that car shows now), never below 0 unless it is oncoming;
   across the road it keeps its place, its lateral speed fading out within `PRED_LAT_T`. Another AI publishes its
   chosen path and speed plan; those are used instead (last tick's).
3. **Candidates.** The encounter set: cars ahead that the AI would reach within the horizon driving freely, and cars
   alongside. Sorted across the road they leave gaps (left of all, between, right of all). Candidates: the base
   (no car ahead moves the path), one per gap, and the running one. With a rival behind (4.4) one more: the cover.
4. **Path of a candidate** (an array of d per road node over the horizon's reach): the base path (what the driver
   would do alone: racing line, or the lazy line's held side) pushed beside each car on the candidate's side of it,
   `CLEAR_SIDE` between the sides, only over the stretch in which the two overlap along the road (from both
   predictions), and kept on the tarmac. Then made drivable from where the reference is now: slope and bend limited
   by `MOVE_GRIP` of the lateral grip the road's curve leaves, backwards first (start the move early enough), then
   forwards. "Only as far as needed" is the construction, not a tuning.
5. **Roll out** in steps of `STEP_T`: the AI as a point on that path, at full throttle from its speed now, under
   the speed limit of that path (the profile, the curve limit of the path's own curvature, a backward braking pass;
   the rubber band's limits included), under the follow speed (4.2) behind any car in its way. Progress counts along the road, so the outside of a corner is longer.
6. **Score** in metres: road progress at the end of the horizon, less the prices: `COST_OFFLINE` (a tie-break: equal
   progress goes to the smaller move), the tie of a path that lies in a car beside the AI (the AI's speed drawn to
   that car's, fully from `TIE_OVERLAP` on; 4.6), `COST_GRAVEL` per second on a
   shoulder, and `RIVAL` x the progress the car behind makes (4.4).
7. **Choose**: the best; the running candidate is kept unless another is better by `SWITCH_GAIN`. The build discards
   no candidate: where two cars' bounds conflict the path takes the middle of the gap and the rollout prices what
   it then lies in (the notes "room" and "hard" of the concept do not exist).

The chosen path becomes the driver's reference through `shift_at`. A new path always starts at the old path's place
and slope at the car, so there is no jump and nothing to hand to the rejoin.

### 4.2 Every tick: the follow speed

One function, used by the rollout and on every tick with the real places: a car in the way (ahead of the AI's centre,
closer across than both half widths + `CLEAR_SIDE` to the path where the two meet) caps the speed at its speed plus
the closing speed that can still be braked away within the bumper gap less `FOLLOW_GAP`, after `FOLLOW_REACT`, with
`FOLLOW_BRAKE` of the braking. Tight following and braking only when a collision threatens are this formula (kept
from the old code). A cut-in is seen on the tick it happens; the next decision is forced at once.

### 4.3 Every tick: right of way (one predicate)

`owns(a, b)`: b's front is behind a's centre. It decides three things and nothing else does:
- **Walls.** A car whose bumpers overlap the AI's is a wall for the path on its side, for as long as the two overlap.
  Side by side the wall is "not closer than now, touching at most": the path never moves into the car and never
  moves away because of it (leaning on the AI moves it by physics only). A car that owns the AI gets room
  (`CLEAR_SIDE`). A car the AI owns is expected to drop back at `YIELD_DV`: it is a wall only until it can have
  done so, then the AI takes its line (as built; the first version treated it as no wall and turned in across a car
  still overlapping its rear).
- **Yield.** The other owns the AI, the bumpers overlap, and the sides touch or will before the AI could have dropped
  back (overlap length, `FOLLOW_BRAKE` of the braking, `FOLLOW_REACT`): the cap is `YIELD_DV` below the other's
  speed. No yield before that moment, none once the AI is slower than that anyway.
- **Hold.** Side by side, or the AI owns the other: no cap. Contact is accepted.

### 4.6 State after the owner's decisions of 2026-12-09 (evening): hold, end speed, drivable paths

This section overrides 4.2 ... 4.3 where they differ.
- **No yield.** The yield rule and `YIELD_DV` are deleted. Beside a car (bumpers overlapping) nothing slows the AI
  and nothing moves its path away, whoever is half a length ahead. Every car beside it is a wall "not closer than
  now, touching at most" for as long as the two are predicted to overlap. What slows the AI: the follow speed
  behind a car whose rear is ahead of its front and whose sides overlap the path's place where they meet; a real
  corner; nothing else.
  What deletion costs (measured, old scenarios oa / ob): a car sitting over the AI's rear quarter keeps it off its
  line (0.35 m in a corner, 1.47 m for 168 ticks after the CY1 start), because the AI no longer assumes that car
  drops back. That expectation (the other at 1 m/s below the AI) is the only thing `YIELD_DV` could come back for.
- **Prediction across the road:** a car keeps its place beside the racing line (not its road lateral), its lateral
  speed against the line fading within `PRED_LAT_T`. With "keeps its road lateral" the paths beside a car on AL2 lay
  0.34 m inside it on average.
- **End speed.** score = progress - `COST_OFFLINE` x across - late (a path in a car beside the AI loses progress
  through the tie, see Contact), with
  late = POS_SCALE x dv^2 / (2 a): dv the speed missing at the horizon's end against the AI's own speed there without
  cars, a its acceleration at that speed (at least dv / `HORIZON_T`). No weight, no new constant.
- **Paths (state 2026-12-10).** A path is built beside the racing line (u = lateral less the line's): the line is
  the smooth shape of the road at speed; a held road lateral repeats every kink of the node line (CY1's banked
  corners: road curvature 0.0025 against the line's 0.0010) and its curve limit braked. The target is "hold u",
  pushed by the bounds (tarmac, the line where it is needed, cars). The bend a path may add at a node is MOVE_GRIP of
  the curvature the line leaves there at the speed of the free run (v_for_curv's limit less the line's curvature,
  the least over the nodes the curvature is averaged over); half of it is for the shape of the bounds (`_envelope`:
  every bound made reachable from the far end backwards), half for moving to them. No clamp anywhere: a push or a
  moving wall makes the path longer, not sharper. Where a corner takes the grip the bend is at least the driver's
  merge (REJOIN_ACCEL), and only the tarmac's edge may ask for more: up to what the car can bend when it brakes for
  it (`g_hard`). Those bends cost speed through the path's curve limit and so in the score.
  The invariant, counted per decision in the verify runs (`AiTactics.stats`): the path's own bend never puts its
  speed limit below the free run's where the line leaves grip. Owner's log 22:14, ticks 1400 ... 1947: 0 of 671
  decisions (before: 45 ... 113 ticks of path-cap braking beside the player); the suite: 2 of 2053, at most
  0.7 m/s (the limit's 0.5 m/s steps). Open: taken paths still leave the tarmac by up to 0.65 m on 63 of 2053
  decisions (corners, low budget), and beside a slower car in a corner the path cannot always keep clear of it
  (old cases i / k: side gap -0.9 m, 30 contacts; AL2 passes 15 / 65 contacts).
- **Acceleration.** The rollout's full-throttle acceleration is the calibration's measured table (`cal.acc`, per
  CAL_SPEEDS, from the acceleration run) x the power factor. The two-point model before was up to 45 % too high at
  40 ... 60 m/s (F512TR 3.73 against 2.58 m/s^2 at 40) and 10 ... 20 % at 80.
- **Contact (2026-12-10).** There is no contact price (`COST_CONTACT` was deleted). A path inside a car beside the AI costs what the contact does:
  its friction ties the AI to that car's speed, fully from `TIE_OVERLAP` (3.5 m) on. Measured with two real cars
  (`verify/ai_tactics.gd --case=tie`) at `CarCollision.FRICTION` 0.1 (since 2026-12-10, was 0.4): touching costs
  nothing, a reference 0.3 m inside the other car 8 % of the speed surplus, 1.0 m 28 % (at 0.4: half and all of
  it, `TIE_OVERLAP` was 0.6 m). Without any tie the 105 real runs took 8 % longer with more reversals, so it stays.
- **A car is not driven through (2026-12-10).** In the model run a candidate that comes up behind a car while its
  path lies in that car stays behind it, at its speed; its nose gets past the car's rear only where the path is
  clear of it. A car the AI is beside already is handled as before (hold, tie). Before, the step that put the nose
  a hand's width past the rear made the car "beside" and the path through it merely tied: with the bumpers
  0.2 ... 0.5 m apart the same path was free at one decision and following at the next, 5 ... 9 m of score apart,
  the choice alternated L / R and the follow speed cut the throttle in between (owner's log, CY1 1443 ... 1461).
  105 real runs: runs without contact 51 -> 59, contact ticks 1353 -> 1312, time 1956 -> 2042 s (AL2 `pass40`
  median 16.7 -> 21.6 s: behind a car at its own corner speed it now waits for room instead of planning through
  its rear corner). Tried and not adopted: the live follow cap on the taken candidate's own clearance (more
  contacts and lifts), and a closing time from the real accelerations in the live cap (contacts 1312 -> 1038 but
  lift ticks 3763 -> 4771).
  A candidate "clear" (take CLEAR_SIDE from a car beside that keeps its place) was measured and not adopted: beside
  a real slower car the AI runs past without contact already (`--case=glue`: side gap 0.14 ... 0.27 m, with "clear"
  0.32 ... 0.42 m), and it added side changes and contacts elsewhere (that last part was measured with scripted
  cars and no longer counts; not repeated with real ones).
- **Real cars in the contact tests (2026-12-10, owner).** Scripted cars cannot be pushed, so nothing with contact
  is judged on them any more. `verify/ai_tactics.gd --case=real`: i (a car braking to a stop on the line into
  AL1's esses), k (a slower car that turns into the AI's side when the AI comes; 1.0 / 0.6 / 0.3 s), s (a slower
  car on the inside line of a corner), the AL2 passes at 92 % pace; the other car is a CarModel with its own plain
  driver on the racing line, pace-capped, collisions as in the game. Five starts each (gap, speed, lateral), median
  and worst; `--real-many` 15 starts (single runs swing: a change is judged on the 105 runs), `--real-why` how each
  contact came about, `--real-trace`. The old checks are unchanged.
  Result, 105 runs (contacts / runs without contact / runs with an impulse above 1.5 / not past / time of the rest):
  d7433eb 2073 / 47 / 15 / 3 / 2211 s; 984f9df = 6211488 (tie instead of the contact price) 1511 / 52 / 13 / 0 /
  2082 s: the tie is better; with the two changes below 901 / 58 / 8 / 0 / 2159 s.
- **Reaching a car from behind (2026-12-10).** Two model errors, both every tick and in the model: (1) the follow
  speed was on or off on the predicted clearance where the AI reaches the car (>= 0: free). In `real i` that
  clearance hovered around 0, the AI alternated between full throttle and full braking and hit the car from behind.
  Now the cap goes from the follow speed (touching) to none (`CLEAR_SIDE` clear). (2) The clearance compared the two
  cars' middles, each at its own place along the road; where both sweep across with the line the car's rear is not
  where its middle is (0.45 m in AL1's esses). Now the corners that meet: the AI's front on its path and the car's
  rear beside the line, both at the car's rear.
- **Contacts left with real cars** (49 episodes in 105 runs, `--real-why`): 22 side by side where the other car
  moved over more than the AI (its plain driver follows the line and does not see the AI; the AI holds its place:
  impulse median 0.6, mostly AL2); 11 side by side with the reference itself touching the car (median 0.5); 6 hits
  from behind while the AI was already braking for the car (median 2.1, max 3.6: the heavy ones, mostly i: a car
  that brakes below its pace is predicted to keep its pace, so the pass past its side is given up too late); 5 the
  car's nose at the AI's rear, 3 the AI's nose at its rear corner, 2 the AI off a clear reference.
  While the bumpers overlap the reference keeps 0.5 m in the median, but the AI is off it towards the car by up to
  0.8 ... 2.6 m (highest tenth; under braking in a sweep the car runs wide of the path).
  `glue` (0.14 ... 0.27 m beside a car with room): the reference is at `CLEAR_SIDE` from the car's predicted
  extreme until the bumpers are predicted clear, then closes at once; it was 0.24 ... 0.36 m from the car when the
  gap was smallest and the car lags it by another 0.1 m. Ending the wall `FOLLOW_GAP` later was measured (1751
  contacts against 901) and not adopted. Predicting a braking car's speed below its pace (by its measured
  acceleration; by its braking beyond the profile's) was measured in i and changed nothing there: the profile falls
  at the same place, so the braking cannot be told from braking for the corner.
- **A new path starts where the running one is (fixed 2026-12-10).** The claim was not true: the path's first point
  belongs to the frame's first node (behind the car) but got the running path's lateral and slope at the car, so
  every decision shifted the path along the road by a part of a node; where the reference sweeps across it jumped
  by up to 0.45 m every 3 ticks. Now taken at that node. real, 105 runs: reference jumps (second difference above
  0.05 m per tick) 11224 -> 4150, reversals of the reference beside the line (swings of 0.5 m) 798 -> 424, side
  changes 751 -> 607, time 2159 -> 2017 s, hard hits 8 -> 5; contact ticks 901 -> 1851 (a few long side-by-side
  runs in k; medians 0), runs without contact 58 -> 50.
- **Dithering, "no side before the path has to leave its track".** Measured and not adopted: a side whose path is
  still the path without sides until the next decision was not taken yet. Side changes 607 -> 345, but they were
  labels only: the path construction already leaves its track as late as its bend budget allows, so reversals
  (424 -> 454), time and contacts did not change. Of the side changes two thirds happen within 15 m behind the car
  (the AI held up behind a car of nearly its pace looks left and right as the line sweeps), not far away.
- **Look-ahead (C) and the outcome check (B).** `verify/ai_tactics.gd --case=outcome`: a slower real car on the
  inside line into three AL1 corners (2 and 5 m/s below the profile), the AI's own choice against the forced
  outside, inside and wait, five starts each, measured after the following two corners (or the end of the next
  long straight). The outside is the best forced choice in most rows (22 of 30 starts), so the old check s (no
  outside pass) is out of the old check list. Own choice against the best forced: median +0.07 s, upper quartile
  +0.20 s, highest tenth +0.63 s, worst +1.07 s with the 5 s horizon; 8 s: +0.03 / +0.17 / +0.50 / +0.63 s at 43 %
  more CPU; 12 s: +0.03 / +0.27 / +0.63 / +1.83 s at 56 % more. The longer horizon is not clearly better: 5 s plus
  the end speed stays. The loss that remains (s left, car 5 m/s slower: +0.57 s in the median at every horizon)
  comes from the first choice (inside, then outside): the candidates' scores swing by 40 m within 0.3 s as the
  model's follow / tie comes and goes with the predicted clearance. Proposed limit, from the spread of one forced
  choice between the starts (0.37 s): a case's median loss within it, a single run within three times it; today
  one case of six is over. Reported by the case, not counted into PASS / FAIL until the owner sets it.
- **Rear quarter (A), measured** (`--case=pit`: a plain driver moves across towards a real car beside its rear).
  On a straight at 30, 50 and 75 m/s: with the other car's nose 0.2 m ahead of the rear bumper nothing touches;
  with 1.2 or 2.2 m overlap a move that ends up to 1.5 m inside the other car (1.1 ... 1.9 m/s across) leans on it
  for seconds and does nothing (heading off by 0.02 rad at most); a move that keeps going 3 m into it spins the car
  at 30 and 50 m/s and twitches or spins it at 75. It is the insisting, not the touch. In corners at the limit the
  touch alone gives a twitch (0.04 ... 0.2 rad) and with 1.2 m overlap or more several spins; those rows are rough
  (the cars' places in the corner are not controlled well). The path beside a car is held at touching at most
  already (the wall), so on a straight the AI cannot turn itself round; nothing was changed. Open: the wall stands
  as long as the nose is there, so a nose parked at the rear quarter keeps the AI off its line.
- **Score jumps.** Compared and not adopted: counting what depends on the other car's predicted place less the
  later it happens (spread 1.5 m/s from the logs). The player's lateral is off by 1.0 ... 1.6 m after 1 s, 2.0 ...
  2.9 m after 2 s, 3.2 ... 4.8 m after 5 s in the owner's logs, with any of three predictors. Side changes stay
  open.
- **Precedence:** 1 follow speed (per tick), 2 walls and impossible candidates, 3 score, 4 hysteresis.
- **Exploits** (`verify/ai_tactics.gd`): see the report of this step; the lean is measured with a real second car
  (`lean2`).
- **Outside pass:** not a rule. Forced-choice runs (`--case=corner`) show outside, inside and waiting within 0.3 s
  of each other in most cases; what costs the AI time is changing sides on the approach. Proposal, not built: a
  gain counts less the later in the horizon it arrives and the more it depends on the other car's predicted place
  (one discount on every candidate's gain over the running one).

## 5. Several cars, traffic, police

- Up to 8 cars: each AI looks only at the cars in reach (typically 1 to 3 in the encounter set, so 3 to 5
  candidates). AIs decide on different ticks and read each other's published plans, so two AIs do not both assume
  the other holds still. Two AIs side by side need no agreement: `owns` is the same from both sides.
- Traffic: a kind per car. A racer is soft (contact has a price), traffic and oncoming cars are hard (a path that
  meets them is impossible). An oncoming car is a prediction with negative speed: a gap that is closed when the AI
  arrives is not a gap. `keep_lane` becomes a bound of the tarmac the path may use.
- Police: later; for this layer a car with a kind. Its own behaviour is another design.

## 6. Strength and personality

`strength` and the rubber band stay as they are (the rollout uses the driver's effective limits, so a held-back AI
also plans as a held-back AI). A persona is at most four factors on existing constants: `CLEAR_SIDE` (how close),
`SWITCH_GAIN` (how quickly it goes for a gap), `RIVAL` (how much it defends, 0 = never; this is the "defend" option)
and `FOLLOW_BRAKE` (how late it trusts its brakes). No persona-only rules.

## 7. Constants: hard budget 24, used 21 in the concept, 23 named values in the build (2026-12-10)

Count of 2026-12-10 in `ai_tactics.gd`: 11 own tuning values (`HORIZON_T`, `STEP_T`, `DECIDE_TICKS`, `SWITCH_GAIN`,
`COST_OFFLINE`, `CLEAR_SIDE`, `TIE_OVERLAP`, `PRED_LAT_T`, `PRED_FILTER`, `MAX_SIDES`, `PATH_BRAKE` (0.8, the braking
share of a path's curve limit, a number before)), 3 derived sizes (`STEPS`, `PATH_MIN`, `PATH_MAX`) and 9 inherited
ones in use (`FOLLOW_GAP`, `FOLLOW_REACT`, `FOLLOW_BRAKE`, `FOLLOW_IN`, `MOVE_GRIP`, `LOOK_BEHIND`, `LAT_JUMP`,
`HELD_DV`, `MOVE_ACCEL`): 20 without the derived sizes, 23 with them. `SIGHT_MEMORY` (1.5 s) was removed the same day:
the sight memory ends by what the AI sees, not by a timer. One value left in the budget.

The first build (`ai_tactics.gd`) uses 15: `HORIZON_T`, `STEP_T`, `DECIDE_TICKS`, `SWITCH_GAIN`, `COST_OFFLINE` (0.1 m per m),
`CLEAR_SIDE`, `TIE_OVERLAP` (replaces `COST_CONTACT`), `PRED_LAT_T`, `PRED_FILTER`, `MAX_SIDES` (3, CPU only), and inherited from the old file
`MOVE_GRIP`, `FOLLOW_GAP`, `FOLLOW_REACT`, `FOLLOW_BRAKE`, `FOLLOW_IN`; plus `LOOK_BEHIND` (80 m) and `LAT_JUMP` for
the perception. `YIELD_DV` is deleted. All at the start values. Not built yet:
`TIGHT_V`, `PUSH_V`, `COST_GRAVEL`, `BACK_GAP` (blocked road: deferred by the owner, 2026-12-10), `RIVAL`,
`SAFE_DECEL` (defending).

Rule: a new constant needs the owner's yes and a line in this table saying what fails without it. No constant may
belong to a situation (no `PASS_`, `DEF_`, `TUCK_`, `BLOCK_` families).

| Constant | Start value | Without it |
|---|---|---|
| `HORIZON_T` | 5 s | no look ahead; shorter than a pass plus the next corner and an outside pass looks good |
| `STEP_T` | 0.2 s | numerical only |
| `DECIDE_TICKS` | 3 | CPU only; 1 works |
| `SWITCH_GAIN` | 2 m | two nearly equal candidates alternate (weaving) |
| `COST_OFFLINE` | small | left / right of a car on a straight is a coin toss per decision |
| `CLEAR_SIDE` | 0.5 m | paths touch the cars; also the clearance from which reaching a car past its side is free |
| `MOVE_GRIP` | 0.9 | paths the car cannot steer (floor: the driver's `REJOIN_ACCEL`) |
| `FOLLOW_GAP` | 1 m | touches the car ahead when both stand |
| `FOLLOW_REACT` | 0.2 s | touches it when it brakes suddenly |
| `FOLLOW_BRAKE` | 0.6 | brakes too early (not tight) or too late |
| `YIELD_DV` | 1 m/s | two cars at equal speed never get out of an overlap |
| `TIE_OVERLAP` | 3.5 m | (replaces `COST_CONTACT`, measured with two real cars) a path in a car beside the AI costs nothing, or any touch counts as stuck |
| `TIGHT_V` | 8 m/s | passes a car with no clearance at full speed |
| `PUSH_V` | 2.5 m/s | a push is a crash |
| `COST_GRAVEL` | 15 m per s | takes the shoulder casually, or never when the road is blocked |
| `BACK_GAP` | 7 m | stands nose to tail forever |
| `RIVAL` | 0.5 | no defence (0 is a valid setting) |
| `SAFE_DECEL` | 3 m/s² | closes the door so late that the car behind cannot avoid it |
| `PRED_LAT_T` | 1 s | a car changing lane is predicted to drive off the road, or its move is not seen |
| `PRED_FILTER` | 0.1 per tick | measured accelerations jump, decisions with them |
| `LOOK_BEHIND` | 60 m | no rival is seen (ahead: the horizon's reach) |

The horn's constants (a port of the game's) are not counted; it moves unchanged into its own small file.

## 8. Deleted, kept, moved

| What | Today | After |
|---|---|---|
| `ai_racecraft.gd` | 2944 lines, 160 constants | deleted once the new one wins; `ai_tactics.gd` about 700 lines, 21 constants |
| kept from it | | perception with `along_f`, the follow formula, `owns`, `k_lat`, the horn (about 300 lines, moved) |
| `ai_driver.gd` racecraft branches: `rc_jump`, `rc_merge`, bounded merges (`rj_rc`, `rj_x0`, `merge_held`, `_merge_bounds`), the squeeze and tuck pedal blocks (`cap_brake`, `cap_add`), `STUCK_BLOCKED` | about 150 lines | deleted: one cap with its deceleration; the path is continuous by construction |
| line, profile, calibration, steering, pedals, launch, understeer, slide catch, spin, rejoin, gravel exit, rubber band | | untouched |
| lazy line | in the driver | stays there; the planner reads it as its base path (`solo_lat(f)`) and hands the lateral back with `lazy_resume` when it lets go. It is the same idea as P4 and could later become the planner's base rule; not now, it is verified alone |
| back-up from a blocked road | racecraft + driver | driver, beside the turn-around |
| `verify/ai_racecraft.gd` | 2966 lines | about 1200 (section 11) |
| `docs/AI_DRIVER.md` "Racecraft" | 1054 lines | this document plus a short reference of the constants |

## 9. Seeing why

- **Log.** A line per decision: `#cand <tick> o0 run=<id> best=<id> margin=<m>` and per candidate
  `id sides=<L/R per car> progress price_contact price_gravel rival score`. Per tick
  the columns `choice`, `score_margin`, `in_way` (the car of the follow speed); the column `yield` is gone since
  2026-12-10 (it was always 0). A plan change is always
  explained by two numbers in the same line.
- **Screen** (AI lines): all candidate paths, coloured by score, the chosen one thick; ghost boxes of the predicted
  cars at 1 s steps; a small table of the candidates in the HUD. A key freezes the picture.
- **Replay** (`verify/replay_log.gd`): `--explain=<tick>` prints the table for a tick of a recorded race.

## 10. The failures, one by one

| Failure | Why it cannot happen the same way | Honest limit |
|---|---|---|
| CY1 20:49: 26 s at 1 m behind, never passes. Cause in the code: the "just passed me" lock (`_pass_mode`, `ai_racecraft.gd` 1619) asks for 2 m/s closing, which the follow cap makes impossible, and its release (`_reserve`) asks for 5.0 m/s of reserve where the log has 90.5 - 85.7 = 4.8 | no lock, no trigger, no cooldown exists. At that tick: following makes the player's 428 m in 5 s; the path beside him at full throttle (the AI did 0.7 m/s² at 80 m/s) about 5 m more. 5 > `SWITCH_GAIN` 2: it pulls out, on every decision anew | the gain is small at top speed; a player who weaves makes the prediction wrong and the pass stalls alongside (costs nothing on a straight) |
| same log, tick 177: DEFEND 0.7 s after the launch (trigger "beside the rear" has no test whether the car attacks) | the cover only scores when the rival would get past otherwise; the player was at 3.6 m/s against 7.2 | none known |
| CY1 20:46: lift at the start, throttle 255 / 0 alternating for 25 ticks, reason "tuck-in: lift" | a cap exists only for a car in the way or for a yield; a car 5 m to the side is neither | none known |
| pass around the outside of a corner against a car on the inside | the outside path is longer and slower in the rollout and the inside car is predicted at its speed: no 2 m gained, so it follows | depends on the predicted speed of the other car through the corner |
| "defensive line" merely because someone follows | a follower in the AI's track is held behind by every candidate: no gain, no move | none known |
| far outside line with a car alongside | the path is the base pushed by `CLEAR_SIDE` beside that car over the overlap only | where the line itself crosses the other car's place the path follows that car's side for as long as it is alongside |
| stops behind slow / standing / braking cars | no progress is the worst score; every gap is a candidate on every decision | nose to tail needs the back-up manoeuvre |
| weaving, flip-flop | one hysteresis on one score; the cover once per rival | noise in the prediction of the player can still move scores by more than 2 m |

## 11. Build plan and tests

**State 2026-12-09: stages 1 + 2 built** (`ai_tactics.gd`, `AiTactics extends AiRacecraft` as scaffolding for the
driver's interface, the horn and the helpers; none of the old rules run). `--rc=new|old` (default new), Configure
Race "New AI tactics". Log: `#cand` lines, columns `choice`, `score_margin`, `in_way`. Screen: F3 text with
the candidates and their metres. Checks: `verify/ai_tactics.gd` (closed loop, exploits, CPU), `verify/tactics_log.gd`
(a drive log, open loop or free). Differences from the concept as written: the score has no terminal value, so a
pass from directly behind a car that still accelerates almost as fast is worth only 1 ... 2 m in 5 s (see the
report); a blocked road is not handled (the AI stops `FOLLOW_GAP` behind and the driver's stuck recovery takes it
past); no defending.

**State 2026-12-10: two path bugs, a cleanup, no magic sight.**

- *A car's bound started late.* The bound a car puts on a path began at the model step (0.2 s, up to 11 m at 45
  m/s) at which the AI's nose was past that car's rear, so the path could still be inside a much slower car when the
  real nose arrived. It now starts where the nose reaches the rear less `FOLLOW_GAP`, found between the two steps.
  Only where the AI closes by more than `FOLLOW_GAP` per step (4 m/s at `STEP_T` 0.2 s): below that the nose is
  still behind the rear at the step itself. Measured with real, pushable cars (`verify/ai_tactics.gd --case=slow`:
  one car at 20 m/s, at 3 m/s and standing on the line of an AI at 45 m/s, two side by side with room beside): 6 of
  30 starts with heavy hits before (impulse 10 ... 16), none after; the side gap at the rear about -0.2 ... +0.1 m
  before, 0.0 ... 0.4 m after (planned 0.5 m). What is left: every new decision relaxes the path a little, so the
  car still arrives closer than planned and brakes 3 ... 8 ticks just before it passes.
- *The last car won.* Where the bounds of two cars crossed, the later one overwrote the other and the path ran
  through one car (1.1 m inside one, 0.5 m clear of the other). The bounds of all cars are collected first; where
  they cross, the path takes the middle of the gap (0.28 / 0.30 m inside each). A car's bound still wins over the
  line's, the tarmac edge at most. A road closed across its width: the AI may stop, as before.
- *Cleanup* (no change of behaviour: the 105 real runs and the replays of the owner's logs are identical before and
  after): `yielding` and the log column `yield`, the unused `_early` of `_push`, a dead assignment in the rollout,
  the yield wording; the clearance-to-speed rule is one function (`reach_speed`, used live and in the rollout);
  `PATH_BRAKE` names the 0.8. Kept from the old file: the horn (the game's), `held_back` (part of the stuck
  recovery). `_path_cap` and `_merge_cap` were kept here and are gone since (next entry).
- *No magic sight.* A car exists for the tactics only while the AI can see it: a straight line from the AI's eye
  (its car's eye height, PBS `0x36c`) to the top of that car's body, at its middle or either side, must be clear
  (`TrackRoad.sight_clear`). The line is tested once per road node between the two cars (6 m apart): below the road
  surface there (crests, dips; the bank included) it is blocked, and beyond the road's edge it is blocked by a hard
  wall (rock, tunnel side, concrete: node wall type 0); fences and guard rails are seen through, scenery beside
  the road is not modelled. The same test in every direction, so mirrors and side windows are taken as given: a
  car beside or right behind has nothing between. A car that goes out of sight stays known where its last seen
  state would have taken it by the prediction's own rules (a standing car stays where it stood). It is forgotten
  only (owner, 2026-12-10, no timer) when the AI sees that place and the car is not there: the same sight test,
  aimed at the top of a car's body at the remembered place, is clear while the real car is not in sight. A
  remembered place that never comes into sight (a car predicted round a corner far ahead, or left behind out of
  sight) is forgotten when it leaves the planning's reach (ahead beyond the reach of a decision, `HORIZON_T` at the
  AI's top speed plus 30 m; behind beyond `LOOK_BEHIND`): nothing beyond that reach affects a decision, so no
  ghost lasts and no car long gone is braked for. A car seen again anywhere replaces its memory at once. Measured
  2026-12-10: the replays of the owner's 27 logged races (81692 ticks, open loop) have the player out of sight on
  2126 ticks; memory covers 1807 (1540 with the 1.5 s timer); a remembered place came into sight with the car
  elsewhere 12 times (forgotten there; with the timer such a ghost was kept for 6 ticks); the remembered car was
  held more than 10 m from the real one on 380 ticks, all at 60 ... 150 m (a hidden car slowing down while its
  memory drives on, or one far behind); the running candidate never differs from the timer's, the throttle on 12
  ticks and a binding follow speed on 13 (a lift for a hidden car really 110 m ahead). The 105 real runs: the same
  outcomes. Everything after the perception (candidates, rollout, follow speed, right of way) works
  on that list only; the turn-around's wait for a car from behind uses the same sight (without memory). Not
  touched: the rubber band and the placing after a reset (game mechanics, no decisions). Cost: 4 ... 9 us per car
  and tick, against about 800 us per decision. `verify/ai_tactics.gd --case=crest` (reported, `--tac-seeall` for
  the comparison): a standing car on the line behind AL1's crest at node 357 is seen at 31 ... 44 m at 56 m/s and
  hit at 24 ... 29 m/s; with every car seen it is passed. The same car on an open rise is seen from 300 m as before.
  At node 1588 the standing car is in sight from 111 ... 126 m on without a break (it is never lost behind the crest,
  so the memory plays no part there): at 56 m/s that is less than the braking distance. No path past it ran and it
  was hit head on; why, and what is left, in the entry "the line's bound" below. (The speeds in the check's
  "impulse max (AI speed then)" column are the AI's speed in the tick after the hit, 20 ... 30 m/s; it arrives at
  47 ... 52 m/s.)
- *Blocked road: deferred* (owner, 2026-12-10). No ramming floor, no minimum speed through standing cars, no
  blocked-road checks for the new tactics; stage 3 below and the prices `COST_GRAVEL`, `TIGHT_V`, `PUSH_V`,
  `BACK_GAP` are not planned for now. The old "v blocked" checks ran on `--rc=old` until the old racecraft was
  deleted (2026-12-10).

**State 2026-12-10, later: the old path speed cap is gone; a car's bound wins over the line's all the way.**

- *The old path speed cap no longer runs.* Through the inheritance the tactics still called the old racecraft's
  `_path_cap` every tick. What it did there: it capped the real car at the curve limits of the running path up to
  300 m ahead, with a braking run-up at 0.8 of the braking. The path was the new one (`_adopt` wrote a copy of its
  curvature for it at every decision), not stale data; its tuck-in, defence and gravel branches never ran. It is the
  same limit, by the same formula, as the one the candidates are priced with in the model (`_cand`, `PATH_BRAKE`).
  The two are not the same thing though: the model's limit only makes a candidate get less far in its score; it
  never reaches the pedals. So with the call removed **nothing caps the real car for the path's own curve.** What
  holds the car on a path off the line: the path is built to be driven at the free run's speed (the bend budget),
  the line's own speed profile, and the driver's understeer response (lift, light brake) when it does run wide.
  Measured before the removal, 315 real runs (`--case=real --real-many` at `--settle=28|30|32`), with -> without:
  time to pass 6063 -> 5657 s (-7 %; almost all of it in the cut-in cases k through AL1's corners, -10 %), contacts
  3850 -> 3958, clean runs 151 -> 144, hard hits (impulse above 1.5) 18 -> 18, shoulder ticks 314 -> 359, ticks with
  the understeer response 1482 -> 1523, ticks more than 1 m off the reference 5.2 -> 5.6 % of the ticks on a path,
  spins 0 -> 0. The three settles differ among themselves by more than that in contacts and shoulder ticks (contacts
  1122 ... 1396, shoulder 69 ... 123 with the cap), so none of these is a change. The cap was binding on 1 % of the
  ticks, mostly as a brake stab (half pedal) right behind or beside the car being passed. `--case=corner` (inside,
  outside and own choice in three corners): times within 0.03 s, no shoulder tick more, no understeer tick in
  either. The open-loop replays of the owner's logs (49 files, 151853 ticks): the cap at or below the speed on 2493
  -> 1051 ticks, the throttle below full on 63789 -> 63598. The lone runs are identical (no path, no cap). The
  merge-back limit inside it (`_merge_cap`: the curve of the lateral a bounded merge back holds) was binding on
  about 30 of 60000 ticks with no effect on any number: gone with it. The copy of the path's curvature for the old
  function (`_pp.dk`) is no longer written; the log column `path_cap` stays empty.
- *The line's bound.* Where the path must be the racing line (the lazy line's need node on: both bounds are the
  line), a car's bound was put on the nodes of the car only. On the way to it and back, the car's bound made
  reachable (`_envelope`) crossed the line's, and for crossing bounds the middle is taken: the path came to the car
  half as far across as it had to and lay in it. A car's bound wins over the line's (it always should have): the
  bound that a car moved wins over the one that is only the line's, on the whole way in and out; two cars' bounds in
  conflict still meet in the middle. This was the cause at AL1 node 1588 (`--case=crest`): the line is needed over
  that crest (the flight), the standing car's bound is three nodes long, the candidates L and R lay 1.1 m inside it
  and were followers like the line itself (scores -84.1 / -84.1 / -84.2 m at the first decision, 113 m away), so no
  path past it ever ran. At node 405 the lazy line was holding a side: no pin, the path past the car ran from 290 m.
  After the fix R scores 375 m against -85 m at that decision and runs from first sight on. Measured, 315 real runs,
  before -> after: contacts 3958 -> 1935, clean runs 144 -> 195, hard hits 18 -> 16, time to pass 5657 -> 5383 s,
  spins 0 -> 0, shoulder ticks 359 -> 386. By case the shoulder ticks moved: AL1 k 297 -> 97, AL2 pass300 37 -> 259
  (23 of the 315 runs have any, the worst 38 ticks): there the AI now goes alongside on the outside where the line
  sweeps out to a corner's entry, the other car follows the line across and both run wide (the limit "far outside
  line with a car alongside" of section 10; before, the half-way path made it a follower there). `--check` PASS
  (AL2 pass 40 / 300: 19 / 21 contacts -> 0 / 0), `--case=slow` unchanged, the replays: a pass candidate running on
  9656 -> 9934 ticks.
- *Node 1588, what is left (not built: the owner decides).* With the path past the car running from 111 ... 126 m
  the AI still hits it: the sides overlap by 0.6 ... 0.9 m at the car (before 1.9 m, head on), at about 52 m/s. The
  cause is when the move is made. `_envelope` asks for a bound as late as the bend budget allows: the 2.4 m across
  are planned over the last 75 m before the car. The AI is in the air from about 77 to 45 m before the car (0.4 s,
  no decision, no steering), so the move's first half is not driven and 45 m (0.6 s) are left for 2 m. The 35 m
  (0.45 s) on the ground between first sight and the take-off are not used. It is not the road's width (the path's
  place beside the car is 5 m inside the right edge), not the bend budget (15 ... 20 m/s^2 across, the crest takes a fifth of the grip), not the
  follow cap (it only brakes once the path no longer clears the car), not the score. A clean pass is possible from
  there: with the car's bound starting 60 m earlier (an experiment, not in the code) all five starts pass it without
  contact, 0.8 ... 1.1 m beside it, at full speed. Two ways, both a design decision: (a) *move at once*: a car's
  bound holds from the AI's place on. Tried with the same experiment on the 315 runs: time 5383 -> 5491 s, contacts
  1935 -> 2274, clean 195 -> 189, shoulder 386 -> 373; with a 60 m lead 5584 s, 2981, 181, 740. No gain in normal
  racing. (b) *no bend where the car flies*: the bend budget is zero on the nodes the car will be in the air (the
  driver's line already knows its flights), so `_envelope` puts the move before the take-off by itself. Not
  tried. At node 357 (seen from 31 ... 44 m, 0.5 s) nothing can be done either way.

**State 2026-12-10, evening: the old racecraft deleted** (owner). `ai_racecraft.gd` and `verify/ai_racecraft.gd` are
gone, with `--rc=new|old`, `AiDriver.rc_new` / `set_rc` and Configure Race "New AI tactics". `AiTactics` extends
`RefCounted` and holds what it used of the old class under the same names: the driver's interface (`others`,
`players`, `kinds`, `defend` (stored, not used yet), `plan` (enum `Plan` NONE / PASS / SIDE, same values), `plan_t`,
`plan_car`, `cap`, `cap_dec`, `follow_cap`, `why`, `active`, `held_back()`, `placed()`, `after_tick()`, `k_lat`,
`_line_slope`), the horn (`HORN_*`, `rng`), the statistics (`moves`, `passes`, `honks`), the follow constants and the
geometry helpers (`_dist`, `_f_ahead`, `_half`, `_line_at`, `_k3`). Gone from the driver: the back-up (`BACK_PEDAL`),
the squeeze and tuck-in pedal blocks (`cap_brake`, `cap_add`), `rc_merge`, `merge_held`, the gravel path's wall edges
(`off_road`) and the dead push (`push_dead`): none of them could act with the tactics. The drive log lost the columns
`def_why`, `block`, `path_cap`, the `defend` events and `rc=` in the settings (always empty or constant with the
tactics). Kept: `rj_rc` and the bounded merge back (the tactics' `_let_go` ends a path through `rc_jump`), and
`STUCK_BLOCKED` (`held_back()`). Behaviour unchanged: `run_all.sh`, `verify/ai_tactics.gd --check` and `--case=real
--real-many`, `crest`, `slow`, `corner`, `pass`, and the open-loop replays (`verify/tactics_log.gd`, step 3) of ten of
the owner's logs on AL1, AL2, CY1, CL1, CL2 gave the same output line for line before and after, CPU timings aside.
The "survive" cases below that are not in `verify/ai_tactics.gd` went with the old file.

Switch from the first stage on: `--rc=new|old` and a race setup entry; both classes exist until the owner says the
new one wins, then the old file, its tests and its doc section are deleted in one commit. (Done 2026-12-10, above.)

1. **Frame and follow.** `AiTactics` with perception, `owns`, walls, follow speed, yield; base path only; the log
   lines and the screen display. Drivable: the AI follows tight, holds beside the player, never passes.
2. **Passing.** Prediction, gap candidates, path, rollout, score, hysteresis. Drivable: the CY1 and AL races of the
   logs. This is the stage that decides whether the concept holds.
3. **Blocked road.** The prices for contact and gravel, push, back-up. *Deferred (owner, 2026-12-10).*
4. **Defending.** Rival and cover.
5. **Eight cars.** Published plans, staggered decisions, the CPU budget measured in a real race. Then the deletion.
6. **Traffic and oncoming cars** (hard kind, `keep_lane`). Police after that.

**Tests.** Checks assert outcomes only (passed within x s, contacts, shoulder ticks, time lost against the same run
alone, number of plan changes), never internal state or a constant.
- Survive from `verify/ai_racecraft.gd` (cases by letter): a, b straight and corner pass; c follow two abreast;
  g, h, i braking and standing car; j, k, m, n cut-ins; l squeeze; d alongside; o pulls away (no pass); r gap opens;
  s inside (no outside pass); v blocked road (tight, gravel, wall, creep, gap, stop); z oncoming; t, u follower
  (nothing happens, lap time as alone); oa, ob own line; ts no lift at the start; mb merge back without gravel;
  f, p defence reduced to four outcomes (door closed once against a real attack, nothing for a follower, nothing at
  the start, no contact); w wiring; cf `along_f`; e horn; rb one smoke run.
- Go (they test the old mechanism or its thresholds): x hop bookkeeping, y squeeze pedal, m1 just passed, m2 as far
  as it tests the pass end, p1 reserve, p2 chase limits, tk tuck-in thresholds (replaced by one outcome: before the
  corner it is behind or ahead, not beside on the outside), s2, and the sub-cases of p that test `DEF_*` reach, nose
  and late limits.
- **The owner's logs.** A recorded player does not react, so a closed-loop replay is only valid until the new AI does
  something the player would have answered. Two uses: (1) **open loop**: feed both cars' logged states into the
  decision tick by tick without driving and assert the choice at marked ticks (20:49 log: tick 177 no cover, ticks
  1441 ... 2200 the pass wins within 1 s; 20:46 log: no lift and no binding cap in ticks 156 ... 300). Cheap, exact, immune to the problem.
  (2) **short closed loop**: start at a logged tick, replay the player for a few seconds, then let him continue at his
  last lateral and speed; assert outcomes that do not need his reaction (the AI's front gets ahead, no contact caused
  by the AI's move). The log files stay outside the repo; the checks skip when they are missing.

## 12. Risks

- The prediction of the human is the weak part. Everything else is arithmetic; this is a guess, and every wrong
  decision will trace back to it. It must stay one small function with its inputs in the log.
- The rollout is a point on a path. The real car tracks with an error at the grip limit (S-bends); the old margin
  rule for it is dropped. Light contacts there are likely to remain.
- Defending is the least emergent part (rival term, one-move rule, safety limit) and its quality depends on the
  prediction most.
- The order clean gap, tight gap, gravel, push rests on the sizes of two prices; they need the blocked-road
  scenarios to be set once.
- Taking the line back as soon as the AI owns the passed car (the owner's rule 1) means its rear may touch a car that
  does not lift. That is the rule's intent; it is listed as a decision.

## 13. Sources

Read in full or as the page: Tomlinson and Melder, "An Architecture Overview for AI in Racing Games", Game AI Pro
ch. 38 (layers, utility with hysteresis, overtake / defend states, one-move rule, persona, "ask the other AI")
<https://www.gameaipro.com/GameAIPro/GameAIPro_Chapter38_An_Architecture_Overview_for_AI_in_Racing_Games.pdf>;
Fray, "Context behaviours know how to share" (danger and interest maps across the track, F1)
<https://andrewfray.wordpress.com/2013/03/26/context-behaviours-know-how-to-share/>; a TORCS robot tutorial, part 6
(per-opponent data, brake distance, side offset; ideas only, GPL code not used)
<https://godidier.github.io/drafts/torcs-ai-tuto-06.html>; Baumann et al., "Predictive Spliner" (overlap stretch from
both predictions; spatial planners pass too early) <https://arxiv.org/html/2410.04868v2>; Sony AI, "Don't Cross That
Line" (GT Sophy's collision penalties, timid and aggressive failure modes)
<https://ai.sony/blog/dont-cross-that-line-how-our-ai-agent-learned-sportsmanship>; Jimenez, "The Pure Advantage"
(skills and race script) <https://www.gamedeveloper.com/design/the-pure-advantage-advanced-racing-game-ai>.
Abstract or search summary only: Stahl et al., multilayer graph planner <https://arxiv.org/abs/2005.08664>; Liniger
and Lygeros, "A Non-Cooperative Game Approach to Autonomous Racing" <https://arxiv.org/abs/1712.03913>; Kesting,
Treiber, Helbing, MOBIL (summaries; the formula as quoted there); Werling et al., Frenet-frame trajectory sets
(summaries). From memory, not re-read: Biasillo's three chapters in AI Game Programming Wisdom, the IDM car-following
model, Wang / Spica / Schwager on game-theoretic racing.
