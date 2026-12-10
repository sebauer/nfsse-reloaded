# AI racecraft: design for the rebuild

Status: concept for the owner's decision (2026-12-09). Nothing of it is built. It replaces `ai_racecraft.gd`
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
   the rubber band's limits included), under the follow speed (4.2) behind any car in its way, and under the yield
   rule (4.3). Progress counts along the road, so the outside of a corner is longer.
6. **Score** in metres: road progress at the end of the horizon, less the prices: `COST_OFFLINE` (a tie-break: equal
   progress goes to the smaller move), `COST_CONTACT` per metre of missing clearance, `COST_GRAVEL` per second on a
   shoulder, and `RIVAL` x the progress the car behind makes (4.4).
7. **Choose**: the best; the running candidate is kept unless another is better by `SWITCH_GAIN`. A candidate is
   discarded only when it is impossible: no room between walls, into a car that has the right of way, into a hard
   obstacle (an oncoming car).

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

### 4.6 Aggression (P3) in the design, and the exploit test

Where timidity could enter, and what the build does there:
- **`CLEAR_SIDE`** is a wish, not a condition: a path keeps 0.5 m where the road has it and is clamped to the tarmac
  where it has not. A gap is a candidate whenever one exists in the order of the cars; clearance between 0 and
  `CLEAR_SIDE` costs nothing.
- **Contact price** (`COST_CONTACT`): only for real predicted overlap of the sides while alongside, by its depth. It
  never forbids, it prices.
- **Yield**: see 4.3; relative to the other's speed, at the last moment.
- **Walls**: side by side "not closer than now" in both directions, so the AI is not herded.
- **Prediction** is the expected move (speed + measured acceleration under the road's limits, lateral speed fading
  within `PRED_LAT_T`), not the worst case. A car the AI owns is predicted to yield.
- **Follow speed**: absolute, but only for a car whose sides overlap the place the AI's path has where the two meet.

What a player can do on purpose (measured in `verify/ai_tactics.gd`, AL1, scripted kinematic cars, so the leaning
numbers are an upper bound: a real car is pushed back):
| Move | What the AI does | Cost for the AI | Exploitable? |
|---|---|---|---|
| brake in front of it (8 m/s^2 for 1 s, 8 m ahead) | follow speed, then goes round | +1.3 s, 1 contact (impulse 3.0), passes | once per pass; yes while there is no room beside |
| weave in front to wherever it goes (2 m/s across) | follows, changes side twice, passes | +2.3 s, 0 contacts | a faster weave than 2 m/s is not tested |
| sit beside it into a corner, outside | holds, both through | +1.2 s, 16 light contacts, stays level | no place lost |
| sit beside it into a corner, inside | holds its side, hit at the apex | +2.2 s, 19 contacts (one of impulse 15), 23 shoulder ticks, stays level | yes: weak spot, see the report |
| lean on it (0.3 m into its side for 5 s) | holds, is pushed across the road | +4.5 s, pushed 8.5 m, 161 shoulder ticks (immovable scripted car) | physically only; needs a real second car to judge |
| half a car ahead, swerve towards it | yields `YIELD_DV` below the player's speed until its nose is clear | about 1 s per swerve (20:49 log, tick 1400) | yes, by rule 1; repeatable while the player stays half a car ahead |

### 4.4 Defending

The nearest car behind is the rival. The base rollout also moves it: if it has room beside the AI and is faster, it
gets past or alongside; if the AI's path covers its place, it is held behind by the follow speed. The cover candidate
is the base pushed towards the rival's side just far enough that the rest of the road is narrower than the rival plus
`CLEAR_SIDE`, held until the next node that needs the line (the lazy line's "need" node: the braking point), where it
returns to the base. Its score gains `RIVAL` x the metres the rival loses. It is impossible when the rival is a wall
or when, at the moment the move is done, the rival would have to brake harder than `SAFE_DECEL`. One cover per rival
until it has dropped back or is past. Nothing more is special about defending: a car that merely follows is held
behind by both candidates, so the cover gains nothing; at the start nobody gains on anybody.

### 4.5 Situations

- **Start.** Nothing while the countdown holds the car. From the launch on the normal decision: cars beside the AI
  on the grid are not in its way, so there is no cap, and they are not gaining, so there is no cover.
- **Side by side.** Each a wall for the other. Before a corner the rollout compares staying outside (longer, slower)
  with dropping in behind (follow speed) and with holding (if the AI owns): the tuck-in is a result.
- **Squeeze.** The wall leaves no room on the tarmac: the path stays at the edge. If the other owns the AI: yield.
  Otherwise hold. Gravel only if its price wins, which at racing speed it does not.
- **Blocked road.** Behind standing cars the base makes no progress. Any path that moves wins: a clean gap first,
  then a gap with less than `CLEAR_SIDE` (priced, and past such a car not faster than `TIGHT_V`), then the
  shoulder (priced, limited by its grip), then into the car at `PUSH_V` (a push). Nose to tail no path can be steered:
  the driver backs up `BACK_GAP` (kept, beside the turn-around). Last resort as today: the stuck timer's reset.
- **In the air, crashed, spun.** No decision; the path stays as it is; afterwards it continues from the reference.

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

## 7. Constants: hard budget 24, used 21 in the concept, 16 by the build of stages 1 + 2

The build (`ai_tactics.gd`) uses: `HORIZON_T`, `STEP_T`, `DECIDE_TICKS`, `SWITCH_GAIN`, `COST_OFFLINE` (0.1 m per m),
`CLEAR_SIDE`, `COST_CONTACT`, `YIELD_DV`, `PRED_LAT_T`, `PRED_FILTER`, `MAX_SIDES` (3, CPU only, new), and inherited
from the old file `MOVE_GRIP`, `FOLLOW_GAP`, `FOLLOW_REACT`, `FOLLOW_BRAKE`, `FOLLOW_IN` (2 /s: closer than
`FOLLOW_GAP` the cap goes below the leader's speed; without it the car creeps into a standing one, measured), plus
`LOOK_BEHIND` (old value 80 m) and `LAT_JUMP` for the perception. All at the start values. Not built yet:
`TIGHT_V`, `PUSH_V`, `COST_GRAVEL`, `BACK_GAP` (blocked road), `RIVAL`, `SAFE_DECEL` (defending).

Rule: a new constant needs the owner's yes and a line in this table saying what fails without it. No constant may
belong to a situation (no `PASS_`, `DEF_`, `TUCK_`, `BLOCK_` families).

| Constant | Start value | Without it |
|---|---|---|
| `HORIZON_T` | 5 s | no look ahead; shorter than a pass plus the next corner and an outside pass looks good |
| `STEP_T` | 0.2 s | numerical only |
| `DECIDE_TICKS` | 3 | CPU only; 1 works |
| `SWITCH_GAIN` | 2 m | two nearly equal candidates alternate (weaving) |
| `COST_OFFLINE` | small | left / right of a car on a straight is a coin toss per decision |
| `CLEAR_SIDE` | 0.5 m | paths touch the cars |
| `MOVE_GRIP` | 0.9 | paths the car cannot steer (floor: the driver's `REJOIN_ACCEL`) |
| `FOLLOW_GAP` | 1 m | touches the car ahead when both stand |
| `FOLLOW_REACT` | 0.2 s | touches it when it brakes suddenly |
| `FOLLOW_BRAKE` | 0.6 | brakes too early (not tight) or too late |
| `YIELD_DV` | 1 m/s | two cars at equal speed never get out of an overlap |
| `COST_CONTACT` | 40 m per m | either never squeezes through a blocked road or squeezes at racing speed |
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
  `id sides=<L/R per car> progress price_contact price_gravel rival score` or `impossible=<wall|room|hard>`. Per tick
  the columns `choice`, `score_margin`, `in_way` (the car of the follow speed), `yield`. A plan change is always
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
Race "New AI tactics". Log: `#cand` lines, columns `choice`, `score_margin`, `in_way`, `yield`. Screen: F3 text with
the candidates and their metres. Checks: `verify/ai_tactics.gd` (closed loop, exploits, CPU), `verify/tactics_log.gd`
(a drive log, open loop or free). Differences from the concept as written: the score has no terminal value, so a
pass from directly behind a car that still accelerates almost as fast is worth only 1 ... 2 m in 5 s (see the
report); a blocked road is not handled (the AI stops `FOLLOW_GAP` behind and the driver's stuck recovery takes it
past); no defending.

Switch from the first stage on: `--rc=new|old` and a race setup entry; both classes exist until the owner says the
new one wins, then the old file, its tests and its doc section are deleted in one commit.

1. **Frame and follow.** `AiTactics` with perception, `owns`, walls, follow speed, yield; base path only; the log
   lines and the screen display. Drivable: the AI follows tight, holds beside the player, never passes.
2. **Passing.** Prediction, gap candidates, path, rollout, score, hysteresis. Drivable: the CY1 and AL races of the
   logs. This is the stage that decides whether the concept holds.
3. **Blocked road.** The prices for contact and gravel, push, back-up.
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
