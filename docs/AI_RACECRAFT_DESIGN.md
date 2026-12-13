# AI racecraft: design for the rebuild

Status: concept for the owner's decision (2026-12-09); stages 1 + 2 built since (section 11, `ai_tactics.gd`). It
replaced an earlier rule-based design (one rule, threshold and constant per situation) that had grown too large to
tune. **Traffic: the first form (stage 6, 2026-12-13) does not hold; section 14 is the measured revision, proposed
for the owner's decision, not built.**

## 1. In one paragraph

Ten times a second the AI lists the few ways through the cars around it (its own path, and one path through each
free gap beside them), drives each of them ahead for 5 s in a simple model in which the other cars move as predicted,
and takes the one that gets it furthest along the road. It changes its mind only for a clear gain. Passing,
following, tucking in, going round a standing car and closing the door are not separate rules: they are which path
wins. Two things stay outside the comparison because they must hold on every tick: the follow speed (never run into
the car ahead) and the right of way between two cars side by side. The decision uses the same two functions in its
model, so the plan and the safety layer cannot ask for opposite things.

## 2. Principles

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
| Known from | Game AI Pro ch. 38, TORCS tutorial robot | F1 2011 (Fray): 4000 lines less than their rule system | Frenet planners (Werling), Predictive Spliner, the TUM graph planner |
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
case of the 33 ms.

## 4. The design

New file `ai_tactics.gd` (class `AiTactics`, one per driver), with this driver-facing interface:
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
  long straight). The outside is the best forced choice in most rows (22 of 30 starts), so "no outside pass" is
  not a test goal. Own choice against the best forced: median +0.07 s, upper quartile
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
  *Revised 2026-12-13 (section 14, proposal):* built as written here, this failed (the full field with 4 cars per km:
  21 wrecks and 54 % more race time on AL1). What changes: "impossible" becomes a price like every other (P1), the
  negative speed stays for the prediction but an oncoming car is never followed, every question about another car is
  asked where and when the two meet (P6), a side without room is a bound and not a candidate, and `keep_lane` is not
  a rule but one unseen oncoming car at the end of the sight (14.4).
- Police: later; for this layer a car with a kind. Its own behaviour is another design.

## 6. Strength and personality

`strength` and the rubber band stay as they are (the rollout uses the driver's effective limits, so a held-back AI
also plans as a held-back AI). A persona is at most four factors on existing constants: `CLEAR_SIDE` (how close),
`SWITCH_GAIN` (how quickly it goes for a gap), `RIVAL` (how much it defends, 0 = never; this is the "defend" option)
and `FOLLOW_BRAKE` (how late it trusts its brakes). No persona-only rules.

## 7. Constants: hard budget 24, used 21 in the concept, 23 named values in the build (2026-12-10)

Count of 2026-12-10 in `ai_tactics.gd`: 11 own tuning values (`HORIZON_T`, `STEP_T`, `DECIDE_TICKS`, `SWITCH_GAIN`,
`COST_OFFLINE`, `CLEAR_SIDE`, `TIE_OVERLAP`, `PRED_LAT_T`, `PRED_FILTER`, `MAX_SIDES`, `PATH_BRAKE` (0.8, the braking
share of a path's curve limit, a number before)), 3 derived sizes (`STEPS`, `PATH_MIN`, `PATH_MAX`) and 9 carried-over
ones in use (`FOLLOW_GAP`, `FOLLOW_REACT`, `FOLLOW_BRAKE`, `FOLLOW_IN`, `MOVE_GRIP`, `LOOK_BEHIND`, `LAT_JUMP`,
`HELD_DV`, `MOVE_ACCEL`): 20 without the derived sizes, 23 with them. `SIGHT_MEMORY` (1.5 s) was removed the same day:
the sight memory ends by what the AI sees, not by a timer. One value left in the budget.

The first build (`ai_tactics.gd`) uses 15: `HORIZON_T`, `STEP_T`, `DECIDE_TICKS`, `SWITCH_GAIN`, `COST_OFFLINE` (0.1 m per m),
`CLEAR_SIDE`, `TIE_OVERLAP` (replaces `COST_CONTACT`), `PRED_LAT_T`, `PRED_FILTER`, `MAX_SIDES` (3, CPU only), and carried over
`MOVE_GRIP`, `FOLLOW_GAP`, `FOLLOW_REACT`, `FOLLOW_BRAKE`, `FOLLOW_IN`; plus `LOOK_BEHIND` (80 m) and `LAT_JUMP` for
the perception. `YIELD_DV` is deleted. All at the start values. Not built yet:
`TIGHT_V`, `PUSH_V`, `COST_GRAVEL`, `BACK_GAP` (blocked road: deferred by the owner, 2026-12-10), `RIVAL`,
`SAFE_DECEL` (defending).

Rule: a new constant needs the owner's yes and a line in this table saying what fails without it. No constant may
belong to a situation (no `PASS_`, `DEF_`, `TUCK_`, `BLOCK_` families).

Traffic revision (section 14, proposal): **no new constant**, the count stays at 20 (23 with the derived sizes), one
left. It reads three values that exist elsewhere and are not counted here: the driver's `LOOK_TIME` and its merge
(`REJOIN_ACCEL`, `REJOIN_K`), and the traffic's speed limit of the road (`Traffic.limit`, data). `MAX_SIDES` keeps its
value and counts fewer cars (only those with a real choice of side). `TIGHT_V` is not needed for a tight gap between
hard cars (the clearance prices it, 14.4 R3) and stays unbuilt with the blocked road. Outside the tactics' budget, in
the driver: `FINISH_SIDE_IN` changes its meaning with traffic on the road (the parking place is outside the tarmac,
14.5), and one cap comes back for paths bound by hard cars only (the taken candidate's speed plan, 14.4 R7; the cap
removed on 2026-12-10 stays removed between racers).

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

## 8. Driver and tactics

| What | Where |
|---|---|
| line, profile, calibration, steering, pedals, launch, understeer, slide catch, spin, rejoin, gravel exit, rubber band | the driver (`ai_driver.gd`, docs/AI_DRIVER.md), untouched by the tactics |
| lazy line | in the driver; the planner reads it as its base path (`solo_lat(f)`) and hands the lateral back with `lazy_resume` when it lets go. It is the same idea as P4 and could later become the planner's base rule; not now, it is verified alone |
| path changes | the driver's `rc_jump` with the bounded merge back (`rj_rc`, `rj_x0`, `_merge_bounds`) |
| held behind a car | `held_back()`: the driver's stuck limit `STUCK_BLOCKED` |
| perception with `along_f`, the follow formula, `owns`, `k_lat`, the horn | `ai_tactics.gd` |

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
| CY1 20:49: 26 s at 1 m behind, never passes. Cause in the old rules: a "just passed me" lock asked for 2 m/s closing, which the follow cap made impossible, and its release asked for 5.0 m/s of reserve where the log has 90.5 - 85.7 = 4.8 | no lock, no trigger, no cooldown exists. At that tick: following makes the player's 428 m in 5 s; the path beside him at full throttle (the AI did 0.7 m/s² at 80 m/s) about 5 m more. 5 > `SWITCH_GAIN` 2: it pulls out, on every decision anew | the gain is small at top speed; a player who weaves makes the prediction wrong and the pass stalls alongside (costs nothing on a straight) |
| same log, tick 177: DEFEND 0.7 s after the launch (trigger "beside the rear" has no test whether the car attacks) | the cover only scores when the rival would get past otherwise; the player was at 3.6 m/s against 7.2 | none known |
| CY1 20:46: lift at the start, throttle 255 / 0 alternating for 25 ticks, reason "tuck-in: lift" | a cap exists only for a car in the way or for a yield; a car 5 m to the side is neither | none known |
| pass around the outside of a corner against a car on the inside | the outside path is longer and slower in the rollout and the inside car is predicted at its speed: no 2 m gained, so it follows | depends on the predicted speed of the other car through the corner |
| "defensive line" merely because someone follows | a follower in the AI's track is held behind by every candidate: no gain, no move | none known |
| far outside line with a car alongside | the path is the base pushed by `CLEAR_SIDE` beside that car over the overlap only | where the line itself crosses the other car's place the path follows that car's side for as long as it is alongside |
| stops behind slow / standing / braking cars | no progress is the worst score; every gap is a candidate on every decision | nose to tail needs the back-up manoeuvre |
| weaving, flip-flop | one hysteresis on one score; the cover once per rival | noise in the prediction of the player can still move scores by more than 2 m |

## 11. Build plan and tests

**State 2026-12-09: stages 1 + 2 built** (`ai_tactics.gd`). Log: `#cand` lines, columns `choice`, `score_margin`, `in_way`. Screen: F3 text with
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
  `BACK_GAP` are not planned for now.

**State 2026-12-10, later: the old path speed cap is gone; a car's bound wins over the line's all the way.**

- *The old path speed cap no longer runs.* The tactics still called an inherited `_path_cap` every tick. What it
  did there: it capped the real car at the curve limits of the running path up to 300 m ahead, with a braking run-up
  at 0.8 of the braking. The path was the new one (`_adopt` wrote a copy of its curvature for it at every decision),
  not stale data. It is the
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

**State 2026-12-10, evening: standalone.** `AiTactics` extends `RefCounted` and holds the driver's interface
(`others`, `players`, `kinds`, `defend` (stored, not used yet), `plan` (enum `Plan` NONE / PASS / SIDE), `plan_t`,
`plan_car`, `cap`, `cap_dec`, `follow_cap`, `why`, `active`, `held_back()`, `placed()`, `after_tick()`, `k_lat`,
`_line_slope`), the horn (`HORN_*`, `rng`), the statistics (`moves`, `passes`, `honks`), the follow constants and the
geometry helpers (`_dist`, `_f_ahead`, `_half`, `_line_at`, `_k3`). The driver keeps `rj_rc` and the bounded merge
back (the tactics' `_let_go` ends a path through `rc_jump`) and `STUCK_BLOCKED` (`held_back()`).

1. **Frame and follow.** `AiTactics` with perception, `owns`, walls, follow speed, yield; base path only; the log
   lines and the screen display. Drivable: the AI follows tight, holds beside the player, never passes.
2. **Passing.** Prediction, gap candidates, path, rollout, score, hysteresis. Drivable: the CY1 and AL races of the
   logs. This is the stage that decides whether the concept holds.
3. **Blocked road.** The prices for contact and gravel, push, back-up. *Deferred (owner, 2026-12-10).*
4. **Defending.** Rival and cover.
5. **Eight cars.** Published plans, staggered decisions, the CPU budget measured in a real race. *Built 2026-12-11*
   (the full field, docs/AI_DRIVER.md "Full field"): `phase` (k mod `DECIDE_TICKS` per opponent), `peers` and the
   published plan (`pub_f` / `pub_d` / `pub_v`: the taken candidate's model steps; `_from_plan` predicts a seen AI by
   it, shifted to where it is seen, up to `PUB_MAX_AGE` 15 ticks old). Measured (`verify/full_field.gd`, 8 cars, every
   car an AI): AL1 to the finish all 8 finish within 7.3 s of each other, 0 ... 1 wall ticks, 5 contact ticks, no
   crash, no recovery; TR1 one lap within 3.2 s, 39 resting contact ticks (impulse <= 0.4) between two cars; the
   decisions 1.4 ms each (more cars in reach than with one), 2.5 per tick, 3.5 ms per tick for all, 6.2 ... 6.5 ms per
   tick with physics and collisions. Not judged yet: whether the plans make a difference in the outcomes (no A/B run
   against the prediction alone), and the CPU budget (13 ms per drawn frame at 60 FPS is too much; see TODO.md).
6. **Traffic and oncoming cars** (hard kind, `keep_lane`). Police after that. *First form built 2026-12-13*
   (docs/TRAFFIC.md "Racecraft"): `Kind.TRAFFIC` predicted at its road lateral and speed (oncoming: negative speed), a
   path in it beside it or meeting it between two model steps is impossible, the follow speed when the nose touches it;
   no new constant. `keep_lane` (the AI keeping to its own lane) is not built; open: the AIs still hit traffic now and
   then (late side switches at high closing speed), see TODO.md. *Measured 2026-12-13 (section 14): the guess in
   brackets is not the cause. On AL1 the cars are seen 6 s before a hard hit in the median and the AI brakes for
   them instead of moving over; section 14 proposes the rework as stage B2 (B2a, B2b).*

**Tests.** Checks assert outcomes only (passed within x s, contacts, shoulder ticks, time lost against the same run
alone, number of plan changes), never internal state or a constant.
- Scenarios worth an outcome check (those not yet in `verify/ai_tactics.gd` are open): straight and corner pass;
  follow two abreast; a braking and a standing car; cut-ins; alongside; a car pulling away (no pass); a gap opening;
  oncoming cars; a follower (nothing happens, lap time as alone); no lift at the start; defence reduced to four
  outcomes (door closed once against a real attack, nothing for a follower, nothing at the start, no contact); the
  horn.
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
- The rollout is a point on a path. The real car tracks with an error at the grip limit (S-bends); there is no margin
  rule for it. Light contacts there are likely to remain.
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

## 14. Traffic: revision 2026-12-13 (proposal for the owner's decision; nothing of it is built)

Measured on branch `traffic-ai` (the first form of stage 6, commit 854f325, with the traffic's fix 21359cb picked:
traffic sees the racers from the race start on, densities per direction) with `verify/ai_traffic.gd` (new, not in
`run_all.sh`, FAILS today on purpose: it is the baseline and the proposed acceptance check) and
`verify/full_field.gd --traffic=4`. All runs headless, deterministic (the same numbers on every run).

### 14.1 In one paragraph

The owner's observation is right, and the cause is not what was guessed ("late side changes at high closing speed
when the tracking lags"). The AI sees traffic early (on AL1 6.4 s before a hard hit in the median; CL1 2.2 s, with blind bends and
pile-ups) and its prediction of traffic is good (0.16 / 0.01 m across after 1 s). It then answers with the wrong channel: it brakes, for seconds, for cars
it could pass with a move of 2 m, and it makes that move in the last 0.2 ... 0.4 s. Three things in the model produce
this, all from applying to traffic what was built for a racer driving the same way at nearly the same speed: (1) the
questions "is this car in my way" and "where must my path be beside it" are asked at the car's place *now* or on the
AI's *free* schedule, not where and when the two meet; (2) an oncoming car goes through the follow speed, a formula
that brakes until the closing speed is zero, which no brake can do against a car coming at you; (3) a path that meets
a hard car is "impossible" instead of costly, so a quarter of all candidates near traffic vanish, the scores jump, and
when all vanish the AI drives its own racing line into the car. The revision keeps the architecture (candidates,
model run, one score in metres) and removes those three foreign parts from it: one geometry of the meeting for
planner, model and safety layer; hard cars are steered around and priced, never followed unless the AI catches them
and has no way past; the certain cars (lane keepers) are passed early, the guessed ones (racers) late as today. No
new constant. Without traffic nothing changes (bit for bit).

### 14.2 Measured

**The race** (`verify/full_field.gd --check --track=AL1`, 8 AIs, with and without `--traffic=4`; the probes of
`verify/ai_traffic.gd --field=AL1|CL1 --traffic=4` on the same race):

| | AL1 without | AL1 4 / km | CL1 4 / km |
|---|---|---|---|
| finish times | 156.2 ... 163.6 s (mean 159.8) | 226.9 ... 251.1 s (mean 246.3, **+54 %**) | 194.4 ... 250.5 s |
| wrecks made / crashes (impulse > 20) / recoveries | - / 0 / 0 | **21 / 3 / 5** | 26 / 1 / 14 |
| racer / traffic contact events, of them past the finish line | - | 1189, 1013 | 1009, 587 |
| contact episodes (hard: impulse >= 2) | - | 33 (22) | 44 (28) |
| ... oncoming / from behind / a wreck / past the line / beside | - | 10 / 6 / 7 / 8 / 2 | 12 / 9 / 17 / 1 / 5 |
| decisions near traffic, candidates, impossible | - | 15531, 65565, 18619 (28 %) | 15837, 63458, 15169 (24 %) |
| decisions with every candidate impossible (the racing line is driven then) | - | 381 (2.5 %) | 489 (3.1 %) |
| ticks held by the follow speed behind traffic, of them for an oncoming car | - | 8950 (298 s), **4318** | 9315, **3768** |
| a path between two traffic cars: offered / possible / taken | - | 9492 / 6584 / 2920 | 7809 / 6000 / 2885 |
| off the reference within 60 m of traffic: median / 90 % | - | 0.14 / 0.83 m | 0.18 / 0.98 m |
| side changes within 60 m of traffic | - | 1328 | 1308 |
| tactics per decision, physics + AI + collisions per tick | 1.4 ms, 6.6 ms | 2.7 ms, 11.9 ms | |

(Before 21359cb was picked the same race gave 18 wrecks and +41 % on AL1, 15 wrecks on CL1: the fix changed the
traffic, not the picture. Every cause below was found in both states.)

The hard hits (AL1 22, CL1 28), what the probes say about each:
- *Mostly the car was seen.* AL1: in sight for 6.4 s before the hit in the median, less than 1.5 s in 2 of 22, less
  than 2.5 s in 5. CL1: 2.2 s in the median, less than 1.5 s in 13 of 28: there a part of the hits are blind bends
  and pile-ups (a wreck made by one racer, hit by the next ones that see it at 40 ... 75 m: nodes 1085, 1692 ... 1699).
- *The AI was braking, not steering.* Its speed a second before: median 33.2 / 40.1 m/s where it races at 60 ... 75;
  in 10 / 20 of them it was on its own racing line (`solo` / `base`), in 8 / 18 every candidate had just been called
  impossible; the side it was on was 7 / 11 ticks old in the median (a plan change in the last second in 16 of 22
  / 22 of 28).
- *The prediction of traffic is not the problem.* The traffic car against "keeps its lane and its speed", a second
  ahead: across median 0.16 / 0.01 m (max 1.71 / 2.54: a lane change or a move to the edge), along 1.2 / 0.6 m (the
  large values are traffic braking hard for the racer in its lane).
- *Not a matter of the horizon either.* 5 s of horizon, first sight at 210 ... 460 m on the straights of the scenes
  (3 ... 4.5 s before the meeting), a lateral move of 2.5 m needs about 1.4 s at 70 m/s within the bend budget.

**The scenes** (`verify/ai_traffic.gd`: one AI, DVIPER, strength 0.92, on AL1 against scripted traffic, five starts
each with the traffic moved by 9 m, against the same run alone; the AI drives 90 nodes alone first, so it is settled
on its reference; the numbers are the same before and after 21359cb):

| scene | today |
|---|---|
| `slow`: a car at 30 m/s in the AI's lane, 1 + 1 lanes | passed on the left, 0.00 s lost, no brake |
| `oncoming`: **one** oncoming car in its own lane, seen at 350 ... 435 m, the AI's line is in that lane | no contact, but **72 ... 89 ticks on the brake**, speed down to 57 ... 68 %, 2.3 ... 3.3 s lost; clear of the car's lane for good only 11 ... 28 m (0.15 ... 0.39 s) before they meet |
| `slow+onc`: the slow car and an oncoming one at the same place | between them in 5 of 5, 0.0 ... 0.3 s lost (this works) |
| `wreck`: a wreck standing in the lane of the AI's line, seen at 295 ... 334 m | no contact, 89 ... 91 brake ticks, speed down to 57 %, **3.3 s lost**; clear of it for good 2 ... 14 m before it |
| `wreck+onc`: a wreck in the AI's lane, an oncoming car at the same place | between them in 5 of 5 but at 36 ... 42 m/s instead of 60 in 4 of them, 2.5 s lost (median) |
| `blind`: an oncoming car at the apex of the left-hander of node 1166 (the line is 3.7 m left of the middle) | 2 of 5 head-on (impulse 29, seen at 88 m); 3 of 5 seen at 478 m across the bend and braked down to 6 m/s, 6.5 s lost |
| `pair`: two cars side by side in both lanes of the AI's direction (1 + 2 lanes), oncoming lane free | passed on the left, no loss; the gap between them is possible in 163 of 172 decisions and scores 83 m behind |
| `pair+onc`: the same with the oncoming lane taken | through the gap, but after 22 ... 49 brake ticks at 81 ... 93 % of the speed, 0.9 s lost |
| `stagger+onc`: the two cars 30 m apart, oncoming lane taken | no contact, 7 ... 51 brake ticks, 0.2 ... 1.2 s lost |
| `finish`: the AI parks past the line, traffic of both directions arrives | parks with its side 2.4 m *inside* the tarmac (in the lane); every traffic car of that lane stops behind it |

(The gap: lanes are 5 m, traffic cars 1.4 ... 2.0 m wide, so two cars in neighbouring lanes leave 3.0 ... 3.6 m; a
racer is 1.8 ... 2.0 m wide. With `CLEAR_SIDE` on both sides the AI needs 2.8 ... 3.0 m: it fits, with 0 ... 0.4 m
to spare.)

**The road.** The racing line has a part of the car in the oncoming half on 51 % of AL1's nodes (CL1 55 %, CY1 64 %
with the assumed lanes). From the line the oncoming lane is seen 225 m far in the median (lowest tenth 75 m); on
24 % of AL1's nodes (CL1 23 %, CY1 4 %) the line is in the oncoming half *and* the sight is shorter than the way
the two cars cover in 1.5 s.

### 14.3 The causes

Why the candidates were impossible (the model run of each repeated by the probe; AL1, CL1 alike):

| cause | AL1 (of 18619) | CL1 (of 15169) | what it is |
|---|---|---|---|
| schedule | 9957 (53 %) | 7656 (50 %) | the car has a side and the path is beside it, but over the wrong stretch: the stretch is laid out where the AI's *free* run meets the car, the candidate's own model run (slowed by a follow speed or a tie) meets it elsewhere. Closing at 100 m/s, a tenth of the speed moves the meeting by 10 m per second of horizon |
| edge | 3867 (21 %) | 3101 (20 %) | the side asked for does not exist (left of an oncoming car in the outer lane): a candidate that should not be made |
| own line | 2751 (15 %) | 2707 (18 %) | the driver's own line or the base goes through the car |
| no side | 780 (4 %) | 779 (5 %) | a car beyond `MAX_SIDES` or outside the encounter set |
| reach | 1178 (6 %) | 880 (6 %) | the bound is right, the path cannot get there (bend budget, two cars' bounds in conflict): the only real ones |

- **C1 The meeting is asked for at the wrong place.** `_live` and the model run test the clearance to a car ahead
  "where the car's rear is now" (`_roll`: `d[kq]`; `_live`: `maxf(o.v, 0)`). Right for a standing car and nearly
  right for one driving the AI's way a little slower; for an oncoming car the two meet after 60 ... 70 % of that
  distance, for a car at half the AI's speed after twice it. There the path has not moved aside yet (or has moved
  back already), so a path that clears the car counts as "in its way". Measured: `oncoming`, first tick: "follow
  409.6 m", cap 26 m/s at 58 m/s; the candidate R (right of the car, the obvious one) is impossible at the first
  decisions; a possible path between two cars scores 147 m behind the taken one in the median because it is
  rolled as a follower.
- **C2 An oncoming car is followed.** The follow speed is "the closing speed that can still be braked away within
  the gap, on top of the leader's speed". With a leader at -27 m/s it asks for full braking 400 m away and for
  reversing in the end. Braking does not open that gap; only the path does. Almost half of all follow-capped ticks behind traffic are for oncoming cars (4318 of 8950, 3768 of 9315).
- **C3 Hard is a veto, not a price.** P1 says contact, gravel and standing still are prices in the same unit. The
  traffic kind was built as `bad = true`. Then: scores do not exist for a quarter of the candidates, the hysteresis
  has nothing to hold on to (side changes within a second of a hit), and with all of them gone `list[0]` is driven:
  the racing line, in the oncoming lane, under a follow speed that is negative (seen in the race before the fix was
  picked, CZR1 at AL1 node 522: all five candidates impossible from 16 ticks before the hit, cap 0.3 ... -16.8 m/s,
  reference unchanged at -2.5 ... -2.9 m, head-on at 20.6 + 14.7 m/s).
- **C4 The move is planned as late as the bend allows, and the brake fills the wait.** `_envelope` asks for a bound
  as late as possible: right between racers (P4; where a racer is in 2 s is a guess) and wrong for a car whose
  place is certain. While the path is still in the car's lane, C1 says "in its way" and the follow speed brakes; a
  slower car has more bend budget, so the move comes later still. `wreck`: seen at 300 m, 89 ticks of braking,
  clear of it 2 ... 14 m before it. This is the "thinks big instead of quickly taking the gap" of the owner: the
  speed channel for seconds, the lateral channel in the last tenths.
- **C5 Three statements of where the AI's car will be.** The planner: on the path. The driver: it steers to the
  reference `LOOK_TIME` (0.5 s, 41 m at 72 m/s) ahead, so across a sweeping reference the car leads it: 1.0 m off
  "the reference at the car" on the straight after node 1470 *alone*, 0.01 m where the reference holds a lateral.
  `_live`: as far off the reference as now, for good (`mine = lateral + the reference's change`). The path keeps
  `CLEAR_SIDE` 0.5 m; near traffic the car is 0.83 m off it at the 90th percentile and 0.52 m in the median in
  the second before a hard hit. Between racers that is a touch, against traffic a wreck (`HIT_J` 0.4).
- **C6 The road the AI plans on is not the road with traffic.** Its line uses the oncoming half on half of the track
  and a quarter of the track is blind there (14.2). No planner makes that safe except by not being there:
  `blind`, 2 of 5 head-on with 88 m of sight. `keep_lane` was never built. Share of the hard hits: AL1 2 of 22 with the car in sight for less than 1.5 s, CL1 13 of 28 (there also standing wrecks behind a bend, which R8 does not cover: 14.9).
- **C7 Past the finish line** there are no plans (only the follow speed), half the field crosses the oncoming lane to
  park on the left, and the parking place (`FINISH_SIDE_IN` inside the edge margin) is the middle of a lane:
  1013 of 1189 / 587 of 1009 contact events of the two races happen there.

Not causes: the traffic's prediction, the horizon, the decision rate, the gap candidates as such (they exist: a path
between two traffic cars is among the candidates in 61 % of the decisions near traffic), the driver's tracking
where the plan is steady.

### 14.4 The revision

Two principles join section 2:

- **P6 The meeting.** Every question about another car (is it in my way, where must my path be beside it, how close
  do we pass) is asked where and when the two cars meet, on the schedule of the one who asks: the candidate's own
  model run in a decision, the real speeds on a tick. One function, used by the path, the model run and `_live`.
- **P7 Steer for what is certain, brake for what you catch.** A car whose place is certain (it keeps its lane) is
  passed with the path, early. The speed is the answer only to a car the AI catches and has no way past, and to a
  hit that no path avoids. A car coming at the AI is never followed.

**Stays:** the architecture of section 4 (candidates across the gaps, paths beside the line with the bend budget, the
model run, one score in metres, `SWITCH_GAIN`), perception, sight and memory, the prediction of traffic (lane and
speed held, oncoming as negative speed), the published plans, everything between racers (hold, tie over
`TIE_OVERLAP`, right of way, late moves, no cap for the path's curve), the driver's steering and pedals.

**Replaced** (R1 ... R7 are stage B2a, R8 is B2b; each names what it replaces):

- **R1 `meet(car, schedule)`** gives the stretch of road and the time in which the AI overlaps a car along the road.
  It replaces: the stretch of a car's bound from the free run (`_decide`: `ka`, `kb`, `xa`, `xb` from `_xf`), the
  clearance "at the car's rear now" in `_roll`, and the same in `_live`. For a hard car the bound is laid where the
  candidate's *own* run meets it: the run on the free schedule first, as today; if it met the car more than a node
  from the stretch, the bound is laid there and the run repeated, once. Removes the "schedule" half of the
  impossible candidates. Racers keep today's stretch in B2 (bit-exact without traffic); giving them the same
  function is a later, separately measured step (it may also calm the 40 m score swings of the outcome check,
  section 4.6; not claimed).
- **R2 No follow speed against a car that comes at the AI.** In `_live` and `_roll` the follow speed applies to a
  car whose speed along the road is the AI's way (or that stands) and whose lane the taken path does not leave. An
  oncoming car in the path's way is a hit in the model (R3) and a forced decision on the tick it is found.
- **R3 A hit has a price** (P1 restored; `bad`, "impossible" and the `list[0]` fallback are deleted). Where a
  candidate's path is closer to a hard car than `CLEAR_SIDE` at their meeting, the model ties the AI to that car's
  speed along the road, by the share of `CLEAR_SIDE` that is missing: nothing from `CLEAR_SIDE` on, completely when
  the sides touch (a racer: over `TIE_OVERLAP` 3.5 m of overlap; a hard car has no slide). It is the rule
  `reach_speed` already has ("no on / off on a clearance that is a prediction"). Tied to a car ahead, the AI stays
  behind it (as "a car is not driven through"); tied to an oncoming one its run ends there, and the end-speed term
  adds what getting back to speed costs. So: a clear path costs nothing; a gap that leaves less than `CLEAR_SIDE`
  per side is taken slower by what is missing (the `TIGHT_V` of the concept without its constant); a hit costs some
  hundred metres, more than any wait, and among candidates that all hit, the one that hits least and slowest wins.
  The scores are continuous again, so the hysteresis holds a side.
- **R4 A side without room is a bound, not a candidate.** A hard car with room on one side only (between it and the
  tarmac's edge less than the AI's width and `CLEAR_SIDE`) puts its bound on every candidate, the base and the
  driver's own line included, exactly as a racer alongside puts its wall on them today; it takes none of the
  `MAX_SIDES`. Sides are chosen only where both exist. Removes "edge" and "own line" (over a third of the impossible
  candidates) and the decisions spent on them; the base is always a drivable path again. Where a hard car's bound
  and a racer's wall leave too little, the hard one wins (as a car's bound wins over the line's): the path goes
  into the racer's side by what is missing and pays the tie for it.
- **R5 Certain cars early, guessed cars late.** The bound of a car predicted by its lane holds from the AI's place
  on (from the end of the last car on the path's other side, when there is one), not from as late as the bend
  allows; and it ends one `AiDriver.LOOK_TIME` of travel after the car (the driver turns back that much before the
  path does, C5). Racers: as today. This is experiment (a) of node 1588 (section 11), which gained nothing between
  racers and is right for a wreck; it also puts the move before a flight.
- **R6 One statement of where the AI's car will be.** For hard cars the model run and `_live` take the car at its
  real lateral now, brought onto the path over the length the driver's merge needs for that offset (`REJOIN_ACCEL`,
  `REJOIN_K`: the driver's own formula). Not "on the path" (model) and not "off it as now, for good" (`_live`).
- **R7 The plan's speed reaches the pedals where the plan is bound by hard cars.** The cap of a tick is the taken
  candidate's own speed in its model run at the car's place (its limit `_vc`: profile, the path's own curve, the
  braking run-up; a follow speed behind a hard car it cannot pass; the braking before a hit no path avoids), when
  that candidate has a hard bound. `_live` stays the every-tick check on the real places with the same `meet`, and
  forces a decision when it finds what the plan does not know. This deliberately brings back, for hard bounds only,
  what was removed on 2026-12-10 as `_path_cap`: between racers it protected nothing; a path held in the AI's own
  lane through a left-hander by an oncoming car is tighter than the line and must be driven slower.
- **R8 (B2b) The oncoming half is a gap, not the road.** With traffic on the road every decision has one more hard
  car: the one nobody sees yet, at the first place of the oncoming lane the AI's eye does not reach (the sight test
  of 2026-12-10 along that lane, in the 25 m steps traffic.gd uses for its own passes), coming at the road's limit.
  Every candidate, the base included, that is in the oncoming half when it would arrive pays as for a hard car. So
  the racing line is driven wherever the oncoming lane is seen free for long enough and the AI's own half where it
  is not; `keep_lane` is not a rule and has no constant. It costs time in blind left-handers (a quarter of AL1 is
  affected; how much time is not known before it is built) and it needs R7.

What it should do in the scenes: `oncoming` and `wreck`: the path moves over at first sight, no brake. `pair+onc`,
`wreck+onc`, `stagger+onc`: the gap's path is rolled at its real meeting and scores as what it is; through it at
speed, slower only by what the gap lacks. `blind`: with R1 ... R7 the car seen at 478 m is passed in the AI's own
lane; the one seen at 88 m needs R8.

### 14.5 Racers after the finish

- *The planner stays on.* Past its line the AI's base path is its parking side instead of the line; everything else
  is the same decision (today: no plans, only the follow speed). It then passes traffic in its lane and gets out of
  an oncoming car's way as before the line.
- *The parking place is outside the lanes.* With traffic on the road: on the shoulder, the car's inner side
  0.3 m outside the tarmac's edge where the wall leaves that much (AL1 3 m of shoulder, CL1 3 ... 6 m, CY1 3 m; the
  other roads are printed by the check), as far out as the wall allows where not. All cars on the right (nobody
  crosses the oncoming lane to park), so the row is twice as long: the first place moves out by the four cars that
  used to park left (255 + 4 x 10 m), the last stays at 225 m, beyond the 215 m a car needs to stop.
- Without traffic (density 0) the finish is as today, bit for bit.

### 14.6 The owner's rule (aggressive, insists, not exploitable)

P3 is about racers and is untouched: beside a racer the AI holds, a contact with a racer is a tie, not a hit. New is
only the order between the kinds, and it is the one the rule asks for: traffic is a wall that moves, so where a
truck and a racer leave too little room the AI takes the room from the racer (R4), it does not lift for him. A
player cannot use traffic to make the AI brake: the AI brakes for traffic only when every path hits (R3) or it
catches a car with both sides closed (R2). What a player can still do: sit beside the AI so that its only way past
a slow car is through him; then it leans on him ("touching at most", as today) and follows the slow car while that
lasts. Checked in B2 by one exploit case (`verify/ai_tactics.gd`: a real car beside the AI, a traffic car ahead in
its lane): no lift before the follow speed binds, no hit of the traffic car.

### 14.7 Constants

No new one (section 7). Read from elsewhere: `AiDriver.LOOK_TIME`, the driver's merge (`REJOIN_ACCEL`, `REJOIN_K`),
`Traffic.limit` (the unseen car's speed). Changed in the driver, with traffic only: where `FINISH_SIDE_IN` puts the
car, the first parking place. If R8's price in lap time is too high for the owner, the one free value of the budget
is the place to set how bold the AI is about what it cannot see (a factor on the unseen car's speed; it would also
be a natural persona factor): to be decided on B2b's numbers, not now.

### 14.8 Acceptance of B2

**Scenes**, `verify/ai_traffic.gd --check` (13 s; goes into `run_all.sh` when it passes). In every scene and start:
no contact with traffic, no crash, no recovery. Further:

| scene | time lost, median / worst | further |
|---|---|---|
| `slow`, `oncoming`, `wreck`, `pair` | 0.2 / 0.5 s | no braking (at most 3 brake ticks more than alone) |
| `slow+onc`, `wreck+onc`, `pair+onc` | 0.5 / 1.0 s | the gap taken in 4 of 5 starts: past both cars within 1 s, between them, at 85 % of the speed alone or more |
| `stagger+onc` | 0.5 / 1.0 s | |
| `blind` (counts from B2b on; B2a: the three starts with early sight pass) | 1.0 / 1.5 s | |
| `finish` | 0.2 / 0.5 s to the line | no contact past the line, no traffic car stopped by the parked car, its side 0.3 m outside the tarmac |

**The race**, `verify/full_field.gd --check --traffic=4` on AL1 and CL1 (and CY1, reported), new PASS criteria on
top of today's:

| | today (AL1 / CL1) | B2a | B2b |
|---|---|---|---|
| crashes with traffic (impulse > 20) | 3 / 1 | 0 | 0 |
| wrecks made by the eight racers | 21 / 26 | AL1 4 at most; CL1 set after the first numbers (blind bends, pile-ups) | 2 at most |
| hard hits (impulse >= 2) on a car in sight for 2.5 s or more | 17 / 12 | 0 | 0 |
| contact events past the finish line, traffic cars stopped by parked racers | 1013 / 587, many | 0, 0 | 0, 0 |
| mean race time against the same race without traffic | +54 % / not measured | +10 % at most | set after B2b's first numbers |
| ticks on the brake for an oncoming car the taken path clears | 4318 / 3768 follow-capped | 0 | 0 |
| every candidate impossible | 381 / 489 decisions | does not exist | |
| recoveries per car | up to 2 / more | 2 at most (as today's check) | |
| tactics per decision with traffic | 2.7 ms | 2.7 ms at most | 2.7 ms at most |

The numbers of the B2a and B2b columns are targets from what the scenes show to be possible, not measurements. If the
build misses one, the rule of 2026-12-12 applies: talk first, no tuning towards the number.

**Nothing changes without traffic:** a duel drive log replays EXACT (`verify/replay_log.gd`), `verify/ai_tactics.gd
--check` and the 105 real runs give the same outcomes, `verify/full_field.gd` without traffic the same finish times
(156.2 ... 163.6 s on AL1).

**Test plan.** Per build stage: `verify/ai_traffic.gd` (the scenes, and `--field=AL1|CL1` for the probes),
`verify/full_field.gd --traffic=4` on AL1 and CL1, the three no-traffic identities above, `verify/traffic.gd`;
`verify/run_all.sh` once at the end (shared code). New cheap checks: the exploit case of 14.6, the parking place per
open road. No screenshots (nothing visual). For the owner in the game, three things only he can judge: (1) a race in
traffic from behind the field: do the opponents flow through it as a good player would; (2) the same from ahead of
them: do they still press and pass him with traffic around; (3) the finish: the row on the shoulder.

### 14.9 Order, risks, what could regress

1. **B2a**: R1 ... R7 and the finish (14.5). One stage, because the parts depend on each other: R3 without R1 prices
   artefacts, R5 without R4 moves the base into cars, R2 without R3 leaves nothing that stops the AI before a hit.
2. **B2b**: R8, after the owner has driven B2a and seen its numbers.

Risks:
- *The second model run* (R1) costs CPU where the first met a car off its stretch (mostly oncoming cars); R4 makes
  fewer candidates. Net effect unknown until built; the limit is in 14.8. The tactics are already the largest part
  of a tick with traffic (TODO.md).
- *Early moves and the lazy line.* R5 moves the path at first sight (up to 500 m). With several cars in a row the
  bounds may hold the AI off its line for long stretches; the score decides, but the calm of P4 has to be watched
  (side changes near traffic should fall, not rise).
- *R7 is a cap, and caps have a history here* (brake stabs beside the car being passed, 2026-12-10). It is limited to
  hard bounds and comes from the same model run as the choice; if it stabs, the cause is a model error to be found,
  not a reason for a second filter.
- *Hard wins over soft* (R4): the AI will lean on a racer rather than hit a truck. With real cars that is a push on
  the player in a tight spot. Intended (14.6); the owner should know it before he meets it.
- *R8 changes the AI's lap time in traffic* in a way nothing here predicts. It is also the only part that changes
  where the AI drives when no car is in sight.
- *Traffic that changes lanes or passes* is predicted as keeping its lane (its lateral speed fading within
  `PRED_LAT_T`). Not in B2. If it shows up afterwards: the prediction may read the indicator a traffic car shows
  before it moves (visible to any driver), one line in `_see`.
- *Traffic reacts to the racers too* (it brakes and moves right for a car coming at it in its lane). The AI does not
  count on it; where both give way the margins add up, they do not cancel.
- *What cannot be seen in the AI's own lane.* R8 covers the oncoming lane. A wreck standing behind a blind bend or
  crest in the AI's own lane (seen at 40 ... 75 m at 60 m/s: CL1's pile-ups, AL1 node 357) stays a hit: racers do not
  slow down for what they cannot see, and this design does not make them. Fewer first wrecks mean fewer of these;
  whether that is enough is a number of B2a (CL1's wreck limit is left open for it).
- *The scenes are AL1 with one car.* CL and CY (assumed lanes) are covered by the race only.
- *What stays out:* the blocked road (both lanes closed by standing cars: the AI stops behind, as deferred on
  2026-12-10; the shoulder as a way past needs `COST_GRAVEL`), police.
