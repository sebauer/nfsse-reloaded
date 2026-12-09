## AI racecraft (Reloaded's own; docs/AI_DRIVER.md "Racecraft"): makes an AiDriver aware of the other cars on its road.
## Generic over a list of cars (`others`: the player, other opponents, later traffic and police); the horn reacts to
## `players` only (as the game's, toolkit docs/EXE.md "Opponent AI": horn 0x79d0a). Nothing here runs while `others` is
## empty, so an AI driving alone is untouched.
##
## Per tick, before the driver's inputs (AiDriver.tick -> update()):
## - Perception: every other car within LOOK_BEHIND ... LOOK_AHEAD along the AI's line (circuits wrap): distance along
##   the line (centre to centre, + = ahead), lateral place (m right of the node line), speed along the road, half
##   width across and half length along the road (the crash box turned by its heading), bumper gap, and for a car ahead
##   its lateral place where the AI will reach it (`lp`: its lateral speed (from the change of its lateral place since the
##   last tick; the velocity across the node line spiked at node crossings) for the time to the meeting, at most
##   PREDICT_T and PREDICT_MAX m; a car on the racing line swings across the road) and the stretch it can be in then
##   (lo ... hi: from where it stops if it ends its move now, as hard as LAT_STOP, to lp). Gaps are beside that stretch.
## - A plan is a lateral target `plan_t` in road coordinates (m right of the node line, constant over the plan; not
##   DEFEND, see Defending): while it runs the driver's reference is that lateral instead of the racing line
##   (shift_at(): the shift from the line to it, with its slope and the curvature difference for the pursuit and the
##   feed-forward). Every change of the plan
##   (start, new target, end) hands the jump at the car to the driver's rejoin, which merges smoothly within the lateral
##   budget MOVE_ACCEL (AiDriver.rc_jump, the same quintic merge as a change of `offset`; a pass as hard as it must be
##   to be done before the car is reached, up to MOVE_GRIP of the grip the line's curve leaves). A target relative to the road
##   instead of the scalar `offset` relative to the racing line, because the racing line swings across the whole road
##   on the straights (AL1: 7 m within 500 m): a constant offset from it would not hold a place beside a car.
##   Kinds: PASS (the racing line pushed beside the car ahead only as far as PASS_MARGIN needs, faded in by the meeting
##   place and out after RETURN_GAP + RETURN_T x v past it: not a constant lateral, see _pass_new), SIDE (keep clear of
##   a car alongside; a car being passed gets a pass path instead, _pass_beside), DEFEND (the racing line shifted
##   towards the inside of the next corner: not a constant lateral, see Defending). PASS and DEFEND give shift_at the
##   shift, its slope and the curvature difference from the shifted points (_shift_dk); _path_cap uses that curvature.
## - Alongside (any car beside us whose bumpers overlap ours within SIDE_LONG; a car in the same lane is followed or
##   passed, not alongside): the reference ahead must keep SIDE_MARGIN to it on
##   the side we are on; if the plan (or the line) would come closer, the target is set to the nearest lateral that
##   keeps it (only ever away from that car). With no room left (squeezed against the verge) the owner's rules
##   (2026-12-08): hold the edge of the tarmac, never the gravel. The AI ahead (its front bumper ahead of the other
##   car's centre): on the throttle, no cap, the contact is accepted. Behind: lift (SQUEEZE_LIFT_DV, no brake); a
##   minimal brake impulse (SQUEEZE_BRAKE, SQUEEZE_BRAKE_TICKS) only for a strong squeeze (LIGHT_VLAT, LIGHT_DV,
##   CONTACT_LIGHT_J) or when the lift has not cleared it (SQUEEZE_LIFT_TICKS); one squeeze costs at most SQUEEZE_LOSS.
## - In the way (_blocker): the nearest car ahead that the planned path runs into: the path (the running merge
##   included) where the AI will be when it reaches that car at the speeds now (bumper gap x v / closing speed, closing
##   at least CLOSE_MIN; from HIT_GAP bumper gap on, the AI speeding up by MEET_ACCEL while below its profile) and while
##   alongside it (at most OVERLAP_MAX m), against `lp`, closer than both half widths + CORRIDOR_MARGIN. A pass merge
##   that is done by then is a way out, not an obstacle. A car close ahead (SIDE_LONG) that the AI is not closing on and
##   that does not move across towards it faster than BESIDE_VLAT: its place now, PASS_TOL between the sides (beside it
##   the alongside rule keeps the margin; the AI may speed up beside it).
## - Passing: the car in the way, slower by PASS_DV than the AI's own profile there AND than the AI itself (it is really
##   closing; or the AI is held back behind it by the follow cap: then its profile counts), within reach (PASS_TRIGGER_T /
##   _GAP). Held up behind it (owner 2026-12-08: the follow cap holds or brakes the AI below its own target, the car
##   within reach; _held_up): no PASS_DV at all, and a gap is looked for every tick (no REPLAN_TICKS wait) and taken at
##   once. Candidates left and right of every car in the pass window (PASS_MARGIN beside each), within the usable range
##   (AiDriver lat_lo / lat_hi: the verges less half a car width + 0.3 m) and clear of the other cars as deep as the car
##   kind needs (`kinds`): against a RACER (every car today) until the AI's front is level with the car's front +
##   PASS_DEPTH_T of travel, against TRAFFIC (later) over the whole window (up to PASS_WINDOW_MAX); within the
##   alongside limits of cars up to SIDE_LONG + SIDE_PASS (a car ahead by BEHIND_GAP that the AI is not closing on and
##   that is not cutting in is not alongside: the AI may cross behind it), clear of faster cars coming from behind on
##   that side. Each needs a lateral budget to be done before the car is reached (_accel_for); allowed
##   up to MOVE_GRIP x (strength x the calibrated lateral limit - the line's curve over that stretch), at least
##   MOVE_ACCEL. Score: the lateral move (m), SIDE_PREF less for the side that fits the next corner (the inside unless
##   it is longer than LONG_CORNER, then the outside; only SIDE_TIE past a car slower than SLOW_SHARE of the profile; a
##   tie-break among the candidates that gain, below),
##   and for a gap the gentle merge cannot make in time the speed it costs: an evasion (_evade) up to EVADE_GRIP of the
##   grip with the least braking that still clears the car (friction circle), EVADE_COST + LOSS_COST per m/s lost; a gap
##   not reachable without dropping back to the car's speed only after all others (following). Gain check (owner
##   2026-12-08, _gains): a candidate is only taken when the AI gains on its path: the AI and the car simulated along the
##   line (the AI at its profile and the path's curve limit with the braking run-up, at full throttle from its speed now;
##   the car at its lateral place, its deficit to the AI's profile kept, speeding up as measured; each at line progress =
##   speed / the path length factor 1 + curvature x shift) must get the AI past (RETURN_GAP) within GAIN_LOOK m, and
##   along the stretch the path is pushed off the line until then the speed the AI can carry there must not be below the
##   car's by more than GAIN_TOL (the outside of a corner the car takes on the inside: rejected, the AI follows and looks
##   again, e.g. on the exit). A slow or standing car (SLOW_SHARE) is always gained on. A running pass's re-target on its
##   own side gets GAIN_HYST more (no flip-flop); a running pass ends as before (_maintain). No candidate: follow,
##   retry after REPLAN_TICKS (held up: every tick). While it runs (_repass, every tick, no wait): a new target in the same tick (SWITCH_COST
##   for the other side) when the car moved into the planned path or another car is in the way; it does not change to a
##   gap on the other side it cannot reach (it would cross the car's path; on its own side it moves on further out),
##   and with no gap at all it holds where it is instead of
##   steering on into the car. _hurry: a merge that would not be done before the car is reached is made harder (up to
##   MOVE_GRIP), beyond that it is an evasion (merge from the car's own place, braking only as much as it needs instead
##   of the follow cap; another car in the way is still followed). _repass only for a near encounter (the car within the pass trigger's reach: no side changes for
##   a car 100 m ahead). The plan ends RETURN_GAP + RETURN_T x v past the car (back to the line), or when the car is no
##   longer slower (by 0.5 PASS_DV; a pass started held up: HELD_DV), pulls away (faster than the AI by PULL_DV, not
##   alongside) or the room ahead runs out before alongside (then REPLAN_TICKS before the next pass: no start / end
##   flip-flop).
## - Margin rule (owner 2026-12-08): PASS_MARGIN / CORRIDOR_MARGIN are the nominal clearance; the AI's expected tracking
##   error is added (_xtra: ERR_GRIP x the line's grip share over the stretch alongside the car, 0 on the straights) to
##   the pass target, the gap check against every car, the corridor (_hits, _repass: its PASS_TOL hysteresis stays on
##   top), the running pass's alongside bound and _pass_beside; a new pass's usable range shrinks by it too (towards the
##   verge). A running pass squeezing a gap at the edge keeps the nominal CORRIDOR_MARGIN and range.
## - Following (as tight as possible, owner 2026-12-08: no fixed distance or time gap): the car in the way caps the
##   target speed at its speed + the closing speed that can still be stopped within the bumper gap less FOLLOW_GAP,
##   after FOLLOW_REACT s of reaction, with FOLLOW_BRAKE of the calibrated braking deceleration x strength. The AI
##   brakes only above that (a collision threatens); a car pulling away (faster) is never a reason to slow down, the
##   cap is never below its speed (no full stops behind a moving car). Inside the margin with overlapping bumpers it
##   drops below (FOLLOW_IN); for a car cutting in (beside, faster across than CUT_VLAT, or squeezing) at about the AI's
##   speed that is only a lift.
## - Speed on a plan's path: a target lateral off the racing line takes the corners on another radius: the target speed
##   is capped by the curve limit of that path (AiDriver.v_for_curv) with a braking run-up (not for a defence: below);
##   else the speed profile stays the racing line's (no lifting on the straights).
## - Defending (`defend`, DEFEND_DEFAULT; main.gd --nodefend, race setup checkbox): a faster car (DEF_DV) or one within
##   DEF_GAP_T (a close follower counts), up to DEF_RANGE behind and not beside, before a corner: the AI may close the
##   door on the inside of that corner, committed in the last DEF_EARLY m before its braking point (never in the braking
##   zone, never for the rest of a corner it is in). The defence path is the racing line (+ offset) shifted towards the
##   corner's inside by d x w(x) (owner 2026-12-08: a gentle lane change that keeps the line's outside-inside sweep; a
##   constant lateral took the corner on the road's radius and cost 5 ... 11 m/s at most AL1 corners): w fades in from
##   the car (quintic, the MOVE_ACCEL merge's length for d), holds 1, and fades out (DEF_OUT x that length) as late as
##   the room allows, at the latest from the apex on: (d + DEF_INSET) x w never past the usable range's inside edge (the
##   line itself reaches it at the apex, so in most corners the fade-out ends before it). shift_at() returns s d w, its
##   slope s d w' and the curvature difference from the shifted points (computed like the line's: _dp.dk); plan_t
##   follows the path at the car (AiDriver._ref_base reads it). Speed always has priority (owner 2026-12-08): a defence
##   costs speed only through harder steering (scrub), never by the pedals: no speed cap from it (_path_cap skips
##   DEFEND), the pedals stay the line's profile, so the path must be driveable at the speed the car will have there
##   (the profile, at most what it reaches at full throttle) within a grip budget (_def_use: lateral, and where the
##   profile brakes the deceleration within the friction circle, as the profile's own rules): the normal one
##   (strength_eff) for an attacker about as fast, rising with its closing speed to DEF_GRIP_MAX of the calibrated
##   limits; the largest d within that (from what the room allows down in DEF_STEP steps to DEF_MIN; for each d the
##   fade-out lengths DEF_OUT in turn, each as late as the room allows, then DEF_BACK earlier while over the budget),
##   none: no defence (checked again after REPLAN_TICKS). The understeer response (AiDriver._understeer) stays the
##   general safety net. At most one move per corner, no reaction to the attacker after the commitment (a car alongside:
##   the alongside rule takes over with a constant lateral, SIDE), never when the attacker already has its nose on the
##   inside or the fade-in would cross its nose before it is done.
## - Horn (as the game's 0x79d0a, checked every HORN_CHECK ticks with the planner): behind a player's car by whole
##   nodes g >= 1, in the same lane (the cars' widths overlap across the road), and |speed| > HORN_V_PER_NODE x g
##   m/s (gap below 0.3 s at 6 m per node). One honk at a time, HORN_LEN + random(HORN_RAND) ticks (0x80a60); the next
##   one only after it ended (while blocked: a series of short honks with gaps of 0 ... 3 ticks, as in the game).
##   Reloaded limit (the owner's, 2026-12-08; the game honks without end behind a slow player): a series lasts at most
##   HORN_BURST s (the running honk is cut there) and ends HORN_END s after its last honk started; then HORN_COOLDOWN s
##   without a honk, whatever happens.
##   `honking` per tick; the sound is main.gd's (CarSound.ai_horn: the opponent bank's slot 65, 0x80974).
class_name AiRacecraft
extends RefCounted

# --- perception
const LOOK_AHEAD := 200.0          # m along the line ahead (centre to centre) in which other cars count
const LOOK_BEHIND := 80.0          # m behind (defending, blind spot, alongside)
# --- lateral clearances: m between the cars' sides across the road (beyond both half widths)
const CORRIDOR_MARGIN := 0.5       # a car ahead closer than this to the planned path is in the way (follow / pass)
const PASS_MARGIN := 0.5           # kept to every car in the pass window (the car being passed: also by the alongside rule);
                                   # + the expected tracking error (ERR_GRIP)
const SIDE_MARGIN := 0.6           # at least this to a car alongside (alongside rule)
const SIDE_EXTRA := 0.3            # m added when the alongside rule moves the target (no new move for every centimetre)
const SIDE_LONG := 3.0             # m bumper gap below which a car counts as alongside
const SIDE_PASS := 2.0             # m: a pass target keeps the alongside limits of cars within SIDE_LONG + this (no flip-flop)
const SIDE_SOON := 1.0             # s: a car in a lane beside that will be alongside within this counts already
# --- moves
const MOVE_ACCEL := 3.0            # m/s^2: lateral acceleration budget of the merges racecraft starts (rejoin: 2) ...
const MOVE_GRIP := 0.9             # ... a pass up to this share of the grip left (strength x lateral limit - the line's curve)
const SIDE_ACCEL := 6.0            # m/s^2: the same for moves of the alongside rule (away from a car)
# --- passing
const PASS_DV := 1.5               # m/s: the car ahead must be this much slower than the AI's profile at its place and
                                   # than the AI itself (closing; held back by the follow cap: its profile instead)
const PULL_DV := 0.75              # m/s: a running pass ends when the car is this much faster than the AI (pulling away)
                                   # and not alongside (0.5 PASS_DV; between the two the pass keeps going: hysteresis)
const HELD_DV := 0.3               # m/s: the follow cap within this of the AI's speed holds it back behind that car
const PASS_TRIGGER_T := 3.0        # s: plan a pass when the bumper gap closes within this (at the current closing speed)
const PASS_TRIGGER_GAP := 29.0     # m: ... or when the bumper gap is below this ...
const PASS_TRIGGER_GT := 0.5       # ... + this many seconds of the AI's speed
const PASS_WINDOW_MAX := 400.0     # m: the room and the other cars are checked this far at most (a TRAFFIC car) ...
const PASS_DEPTH_T := 1.0          # s: ... against a RACER only until the AI's front is level with the car's front + this
                                   # much travel (owner 2026-12-08: short-term gaps; the long window is for traffic later)
const BESIDE_VLAT := 1.0           # m/s: a car ahead within SIDE_LONG moving across towards the AI slower than this: the
                                   # follow cap takes its place now (PASS_TOL between the sides), not its predicted stretch
const BEHIND_GAP := 0.5            # m: a car ahead by this bumper gap, the AI not closing on it, not cutting in (LIGHT_VLAT):
                                   # not alongside (the AI may cross behind it)
const RETURN_GAP := 4.0            # m bumper gap ahead of the passed car before going back to the line ...
const RETURN_T := 0.3              # ... + this many seconds of the AI's speed
const REPLAN_TICKS := 15           # ticks between pass attempts while following (0.5 s)
const CORNER_K := 0.004            # 1/m: line curvature from which a node belongs to a corner (radius 250 m)
const CORNER_LOOK := 250.0         # m: the next corner is looked for this far ahead of the car to pass (defend: DEF_LOOK)
const LONG_CORNER := 120.0         # m: a longer corner prefers a pass around the outside, a shorter one the inside (a tie-break
                                   # among candidates that gain: _gains)
const SIDE_PREF := 1.5             # m of lateral move a pass on the corner's preferred side may cost more ...
const SIDE_TIE := 0.3              # ... only this (a tie-break) past a car slower than SLOW_SHARE of the AI's profile
const SLOW_SHARE := 0.5
const SWITCH_COST := 1.0           # m: a new pass target on the other side of the car than the running one costs this more
const GAIN_TOL := 0.5              # m/s: on its pass path (pushed off the line) the AI may make this much less progress
                                   # along the line than the car before it is past, else the candidate does not gain (_gains)
const GAIN_HYST := 0.5             # m/s: ... a running pass's re-target on its own side this much more (no flip-flop)
const GAIN_LOOK := 400.0           # m of the AI's travel within which the gain estimate must get it past (RETURN_GAP)
const GAIN_DT := 0.1               # s: time step of the gain estimate
const GAIN_AF := 0.1               # per tick: filter of a car's acceleration measured from its speed's change
const GAIN_FAC := 0.15             # the path length factors (1 + curvature x shift) kept within 1 +- this
const CLOSE_MIN := 1.0             # m/s: closing speed at least this when the meeting place is estimated
const HIT_GAP := 1.0               # m: the path is checked from where the bumper gap is down to this (crossing close behind
                                   # a car at an angle, the front corner touches its rear before the bumpers meet)
const MEET_ACCEL := 2.0            # m/s^2: the AI below its profile speeds up this much on the way to a car ahead (_meet)
const OVERLAP_MAX := 60.0          # m of the AI's travel alongside a car over which the planned path is checked
const PREDICT_T := 1.5             # s: a car ahead's lateral place where the AI reaches it: its lateral speed for at most this ...
const PREDICT_MAX := 3.0           # ... and at most this many m across (a car moving over goes about one lane, it stops there)
const LAT_STOP := 15.0             # m/s^2: a car ahead moving across can end its move this hard at most (where it can be)
const LAT_JUMP := 1.0              # m: a car's lateral place changing more than this in one tick (a reset, a recovery) is no
                                   # move: its lateral speed then from its velocity
const HURRY := 0.9                 # a running pass merge is made harder when that shortens it below this share
const PASS_SOFT := 0.5             # m: the pass path blends from the line onto the held lateral over +- this (a smooth max)
const PASS_TOL := 0.2              # m: a running pass re-plans for its car (in the way, alongside) only when it comes this much
                                   # closer than PASS_MARGIN / CORRIDOR_MARGIN (a new path keeps PASS_MARGIN again)
const ERR_GRIP := 0.3              # m added to PASS_MARGIN / CORRIDOR_MARGIN where the line uses the whole grip (x its share,
                                   # at most 1) over the stretch alongside the car (the driver's expected tracking error) ...
const ERR_LOOK := 1.5              # ... for a car beside: over the next this many s of travel
const PASS_REPLAN := 2.0           # m: the pass path's window follows the estimate when it moved more than this
# --- evading (a pass that the MOVE_GRIP merge cannot make in time, e.g. the car moved into the pass lane late)
const EVADE_GRIP := 1.0            # the move may use this share of the grip the line's curve leaves ...
const EVADE_BRAKE := 0.8           # ... braking at most this share of strength x the calibrated braking, sharing the
                                   # tyres with the move (friction circle: (lateral / grip)^2 + (braking / brake)^2 <= 1)
const EVADE_EFF := 0.6             # share of that lateral acceleration the evasion's estimate counts on (steering lag)
const EVADE_MARGIN := 0.3          # m between the sides when the AI reaches the car (the move need not be finished)
const EVADE_COST := 0.5            # m: a move above MOVE_GRIP scores this much worse than a gentle one ...
const LOSS_COST := 1.0             # ... and every m/s of speed it must lose by braking this many m
const EVADE_STEPS := 20            # braking levels tried (0 ... EVADE_BRAKE)
# --- following
const FOLLOW_GAP := 1.0            # m: bumper margin the closing must be stopped short of (following: no other gap kept)
const FOLLOW_REACT := 0.2          # s: reaction time before the planned braking acts (closing x this on top)
const FOLLOW_BRAKE := 0.6          # share of the calibrated braking deceleration x strength the closing is planned with
const FOLLOW_VF := 0.2             # per tick: filter of the leader's speed measured from the gap's change
const FOLLOW_IN := 2.0             # 1/s: closer than FOLLOW_GAP the cap drops below the leader's speed by this x the metres inside
const CUT_VLAT := 0.5              # m/s across towards the AI: a car ahead moving over this fast is cutting in (FOLLOW_IN: a lift)
# --- squeezed towards the verge with no room left (docs/AI_DRIVER.md "Racecraft", owner's rules 2026-12-08): the AI
# holds the edge of the tarmac (never the gravel). AHEAD (its front bumper ahead of the other car's centre): it stays on
# the throttle, no cap at all; a contact is accepted. BEHIND: it lifts (throttle off, no brake); a minimal brake impulse
# (SQUEEZE_BRAKE pedal, at most SQUEEZE_BRAKE_TICKS per squeeze) only for a strong squeeze or when the lift has not
# cleared it within SQUEEZE_LIFT_TICKS. One squeeze costs at most SQUEEZE_LOSS m/s (below that: hold). A contact is light
# when the other car moves across towards the AI slower than LIGHT_VLAT, its speed along the road is within LIGHT_DV of
# the AI's and the predicted normal impulse (a centred side hit: (1 + restitution) x that speed / (1/m + 1/m)) stays below
# AiDriver.CONTACT_LIGHT_J (CarCollision.CRASH_IMPULSE 20 is the crash); else strong (a fast cut-in, not level).
const LIGHT_VLAT := 2.0            # m/s across the road: a slower squeeze is light
const LIGHT_DV := 4.0              # m/s along the road: the cars about level (a side contact, not a hit from behind)
const SQUEEZE_T := 0.5             # s: the other car's place across this far ahead (its lateral speed now): no contact coming
const SQUEEZE_LIFT_DV := 1.0       # m/s: behind: lift = the cap this far below the AI's speed, throttle off, never the brake
const SQUEEZE_LIFT_TICKS := 15     # behind, light: the impulse only when the lift has not cleared it within this many ticks
const SQUEEZE_BRAKE := 0.2         # brake pedal (0..1, BRAKE_MAX 0.78) of the impulse (Viper: about 2 m/s^2) ...
const SQUEEZE_BRAKE_TICKS := 6     # ... for at most this many ticks (0.2 s) per squeeze
const SQUEEZE_LOSS := 3.0          # m/s: one squeeze (lift + impulse) costs at most this below the AI's speed at its start
const SQUEEZE_RESET := 30          # ticks without a squeeze before the next one counts as new (its own loss and impulse)
# --- defending
const DEFEND_DEFAULT := true       # defending on by default (main.gd --nodefend, race setup checkbox "Opponent defends")
const DEF_RANGE := 30.0            # m bumper gap behind within which an attacker counts
const DEF_DV := 0.5                # m/s: an attacker at least this much faster ...
const DEF_GAP_T := 0.6             # ... or closer than this many seconds of the AI's speed and not DEF_DV slower
const DEF_NEAR := 2.0              # m: an attacker closer than this (bumper gap) is too close to move in front of
const DEF_NOSE := 6.0              # m: an attacker closer than this and more than half a car inside: it has the inside
const DEF_LOOK := 300.0            # m: the corner to defend lies within this
const DEF_EARLY := 80.0            # m: commit in the last this many metres before the braking point (not inside it)
const DEF_INSET := 0.3             # m: the shifted line keeps this (x the fade) inside the usable range's inside edge
const DEF_MIN := 0.25              # m: a smaller offset is not worth it (the line already on the inside)
const DEF_OUT := [1.0, 1.5, 2.0, 3.0]   # fade-out lengths tried, x the fade-in's (the MOVE_ACCEL merge for the offset)
const DEF_SIDE := 0.5              # m: an attacker this far towards the inside of the AI is in the way of its move (timed)
# what the defence may cost (owner's rule 2026-12-08, sharpened the same day: speed always has priority; a defence may
# cost speed only through harder steering, the tyres working harder (scrub), never through the AI lifting or braking
# for it). No speed cap from a defence path (_path_cap skips DEFEND): the pedals stay what the racing line's profile
# asks for, so the shifted path must be driveable at the speed the car will have there (the line's profile, at most
# what it reaches from its speed now at full throttle: _def_ref) within a grip budget, a share of the calibrated limits
# (_def_use): laterally |k| v^2 <= share x (lat(v) + c v) (v_for_curv's rule), and where the profile brakes, its
# deceleration within share x brake(v) x sqrt(1 - u^2) (the backward pass's rule, u from the path's curvature). Only
# where the path is tighter than the line. The share by threat: an attacker about as fast (closing by less than
# DEF_FREE_DV, e.g. just following) gets past only if the AI is slower: the normal driving budget (strength_eff(), as
# the profile uses); one closing fast arrives anyway: up to DEF_GRIP_MAX, reached at DEF_FREE_DV + DEF_GRIP_DV of
# closing (linear in between). The largest offset within the budget is taken (DEF_STEP steps from the largest offset
# towards the line), none: no defence.
const DEF_FREE_DV := 1.0           # m/s: closing slower than this: the normal budget (strength)
const DEF_GRIP_DV := 4.0           # m/s of closing above DEF_FREE_DV over which the budget rises to ...
const DEF_GRIP_MAX := 0.98         # ... this share of the calibrated limits (the highest strength with 0 wall ticks in all 128 runs)
const DEF_GRIP_TOL := 0.005        # share: an excess below this counts as nothing (the estimate's noise)
const DEF_BACK := 10.0             # m: a fade-out over the budget is tried again this much earlier (until it meets the fade-in)
const DEF_STEP := 0.25             # m: offsets tried in these steps from the largest one down to DEF_MIN
# --- horn (0x79d0a, 0x80a60)
const HORN_CHECK := 4              # ticks between checks (the planner 0x7a040 runs every 4 ticks)
const HORN_V_PER_NODE := 20.0      # m/s per node of gap (|speed| > 20 x gap: < 0.3 s at 6 m per node)
const HORN_LEN := 5                # ticks of a honk ...
const HORN_RAND := 15              # ... + random(15) ([0xdf48], [0xdf4c])
const HORN_BURST := 2.5            # s: Reloaded: a series of honks lasts at most this (from its first honk) ...
const HORN_END := 1.0              # s: ... and ends this long after its last honk started (no longer close) ...
const HORN_COOLDOWN := 6.0         # s: ... then no honk for this long

enum Plan { NONE, PASS, SIDE, DEFEND }
## What another car is, for how deep a pass checks its gap against it: RACER (the player, the opponents: until the AI
## is alongside + PASS_DEPTH_T), TRAFFIC (later: traffic, oncoming lanes; the whole pass window up to PASS_WINDOW_MAX).
enum Kind { RACER, TRAFFIC }
const PLAN_NAMES := ["line", "pass", "side", "defend"]

var others: Array = []             # CarModel: every other car on the road (the AI's own car is skipped)
var players: Array = []            # CarModel: the cars the horn reacts to (humans)
var kinds := {}                    # CarModel -> Kind; a car not in it is a RACER (every car today)
var defend := DEFEND_DEFAULT

var plan := Plan.NONE
var plan_t := 0.0                  # target lateral of the plan (m right of the node line)
var plan_car: CarModel = null      # the car passed / defended against / kept clear of
var plan_end := 0.0                # DEFEND: where the plan ends (fractional node, as AiDriver.car_f): its fade-out's end
var cap := INF                     # target speed cap this tick (m/s; INF = none), AiDriver.inputs
var cap_dec := 0.0                 # deceleration that goes with it (m/s^2, feed-forward of the brake pedal)
var cap_brake := INF               # brake pedal limit of the cap (0..1; INF: none, 0: a lift, the throttle off only)
var honk_ticks := 0                # ticks left of the running honk (0x17778)
var honking := false               # the horn sounds this tick (after_tick)
var _burst0 := -1                  # tick the running series of honks started (-1: none)
var _burst_last := 0               # tick its last honk started
var _horn_cool := 0                # no honk before this tick (HORN_COOLDOWN after a series)
# statistics since restart
var moves := 0                     # plan changes (lateral moves: start, new target, end)
var passes := 0
var defends := 0
var honks := 0
var nogain := 0                    # pass candidates rejected because the AI would not gain on their path (_gains)
var squeezed := 0                  # ticks squeezed alongside without room
var sq_holds := 0                  # ... of them held at the edge (ahead, or no contact coming)
var sq_lifts := 0                  # ... lifting (behind)
var sq_brakes := 0                 # ... with the brake impulse (behind: strong, or the lift did not clear it)
var _sq_lift := 0                  # ticks lifting in a row
var _sq_brk := 0                   # impulse ticks of this squeeze
var _sq_v0 := 0.0                  # the AI's speed when this squeeze started (SQUEEZE_LOSS)
var _sq_free := SQUEEZE_RESET      # ticks since the last squeezed tick
var _sq_cars: Array = []           # CarModel: the cars squeezing the AI against the verge this tick (_follow)
var why := ""                      # what the cap / plan is for (debug text)

var obs: Array = []                # this tick's perception: {car, f, d, lat, v, hw, hl, gap}
var rng := RandomNumberGenerator.new()
var _ticks := 0
var _replan := 0                   # ticks to wait before the next pass attempt after a pass ended
var _nogap := 0                    # ... after no gap was found (skipped while held up: a gap is looked for every tick)
var _held_pass := false            # the running pass was started held up behind its car (no PASS_DV needed)
var _move_accel := 0.0             # lateral budget of the running pass merge (m/s^2)
var _ev := Vector3(-1.0, 0.0, 0.0) # this tick's evasion of the passed car: [lateral budget, braking, speed loss]; x < 0: none
var _def_end := NAN                # fractional node where the last corner decided on ends (NAN: none): one decision per
                                   # corner, none for the rest of a corner the car is already in
var _def_retry := 0                # no new defence check before this tick (a defence too costly or unsafe now: retried)
var def_cost := 0.0                # the last defence's grip use (share of the calibrated limits, _def_use), the budget
var def_allow := 0.0               # it had and its offset (m) (debug, checks)
var def_d := 0.0
var def_corners := {}              # debug: apex node -> the last defence decision there (its offset in m, or why not)
# the defence path (_try_defend, shift_at): the line + offset shifted by s d w(x) towards the inside (s = +1: right),
# x = line metres from f0, w: quintic fade-in over [0, x1], 1 to x2, quintic fade-out over [x2, x3];
# dk: node -> its curvature - the line's (1/m, + = left; the nodes near the path, 0 elsewhere)
var _dp := {}
# the pass path (_pass_new, _pass_build, shift_at; {} while a PASS holds a constant lateral, the alongside rule's): the
# line + offset pushed towards side s (+1: right) just as far as the held lateral t (plan_t) needs, weighted by the
# window w: the fade-in over lin m before fa (the meeting), 1 to fb (past the car), the fade-out over lout m;
# dk: node -> its curvature - the line's
var _pp := {}
var _hw := 0.96                    # own half width across / half length along the road (this tick)
var _hl := 2.26
var _my_lat := 0.0                 # own lateral (m right of the node line)
var _my_vlat := 0.0                # own speed across the road (+ = right; positions advance 1.25 x this)
var _f := 0.0                      # own fractional node
var _fl_car: CarModel = null       # following: the car followed last tick, its bumper gap then, the tick, its speed
var _fl_gap := 0.0                 # as the gap sees it (filtered)
var _fl_tick := -10
var _fl_vo := 0.0
var _fl_v := 0.0                   # its own speed along the road last tick
var _fl_dl := 0.0                  # its braking (filtered)
var _held_car: CarModel = null     # the car whose follow cap held the AI back (cap < v + HELD_DV), and the tick
var _held_tick := -10
var _hu_car: CarModel = null       # the car whose follow cap held the AI below its own target (held up), and the tick
var _hu_tick := -10
var _lat_seen := {}                # CarModel -> Vector2(tick, its lateral place then): its lateral speed from the change
var _acc_seen := {}                # CarModel -> Vector3(tick, its speed then, its acceleration filtered (GAIN_AF))

func _init() -> void:
	rng.seed = 0x79d0a

func reset() -> void:
	plan = Plan.NONE; plan_car = null; cap = INF; cap_dec = 0.0; honk_ticks = 0; honking = false
	_burst0 = -1; _burst_last = 0; _horn_cool = 0
	moves = 0; passes = 0; defends = 0; honks = 0; squeezed = 0; nogain = 0; why = ""; obs.clear(); cap_brake = INF
	sq_holds = 0; sq_lifts = 0; sq_brakes = 0; _sq_lift = 0; _sq_brk = 0; _sq_free = SQUEEZE_RESET
	_ticks = 0; _replan = 0; _def_end = NAN; _def_retry = 0; def_cost = 0.0; def_allow = 0.0; def_d = 0.0; _fl_car = null; _fl_tick = -10; _held_car = null; _held_tick = -10
	_nogap = 0; _held_pass = false; _hu_car = null; _hu_tick = -10
	def_corners.clear(); _dp = {}; _pp = {}; _lat_seen.clear(); _acc_seen.clear()

var active: bool:
	get: return plan != Plan.NONE

## The reference shift from the racing line (+ AiDriver.offset) to the plan's lateral at fractional node f:
## [r (m, + = right), dr / d line length, d2r/ds2 as the curvature difference line - plan path (1/m)]; zero without a plan.
## DEFEND: the line's shifted copy s d w(x) (_dp), its slope s d w'(x), the curvature difference from _dp.dk.
func shift_at(ai: AiDriver, f: float) -> Vector3:
	if plan == Plan.NONE: return Vector3.ZERO
	if plan == Plan.DEFEND: return _def_shift(ai, _dp, f)
	if plan == Plan.PASS and not _pp.is_empty(): return _pass_shift(ai, _pp, f)
	var i := int(floorf(f)); var u := f - floorf(f)
	var line := lerpf(ai.line_off[ai.road.node(i)], ai.line_off[ai.road.node(i + 1)], u)
	var d1 := lerpf(_line_slope(ai, i), _line_slope(ai, i + 1), u)
	var kt := lerpf(k_lat(ai, i, plan_t), k_lat(ai, i + 1, plan_t), u)
	return Vector3(plan_t - line - ai.offset, -d1, ai._curv_at(f) - kt)

## d line_off / d line length at node i (central difference).
func _line_slope(ai: AiDriver, i: int) -> float:
	var r := ai.road
	if not r.closed and (i <= 0 or i >= r.count - 1): return 0.0
	var a := r.node(i - 1); var b := r.node(i + 1)
	return (ai.line_off[b] - ai.line_off[a]) / maxf(ai.slen[a] + ai.slen[r.node(i)], 0.1)

## Curvature (1/m, + = left) at node i of the path at a constant lateral `t` (m right of the node line), computed like
## AiDriver._set_line does for the racing line (three points, averaged over +- CURV_SMOOTH nodes).
func k_lat(ai: AiDriver, i: int, t: float) -> float:
	var r := ai.road
	var s := 0.0; var w := 0.0
	for k in range(-AiDriver.CURV_SMOOTH, AiDriver.CURV_SMOOTH + 1):
		var j := i + k
		if not r.closed and (j < 1 or j >= r.count - 1): continue
		var a := _lat_pt(r, j - 1, t); var p := _lat_pt(r, j, t); var b := _lat_pt(r, j + 1, t)
		var da := wrapf(atan2(b.x - p.x, b.y - p.y) - atan2(p.x - a.x, p.y - a.y), -PI, PI)
		s += da / maxf(((p - a).length() + (b - p).length()) * 0.5, 0.1); w += 1.0
	return s / w if w > 0.0 else 0.0

static func _lat_pt(r: TrackRoad, j: int, t: float) -> Vector2:
	var n := r.node(j); var h := r.heading[n]
	return Vector2(r.pos[n].x, r.pos[n].z) + Vector2(-cos(h), sin(h)) * t

# --- per tick ---

## Before the driver's inputs: perception, plan, speed cap, horn check.
func update(ai: AiDriver) -> void:
	cap = INF; cap_dec = 0.0; why = ""; cap_brake = INF
	var car := ai.car
	_ticks += 1
	_sq_free += 1
	_sq_cars.clear()
	if ai.hold or car.crashed or not car.on_ground or ai.launching:
		# no moves at the start, in the air, crashed: the rejoin takes the car back on its own
		plan = Plan.NONE; plan_car = null
		return
	_f = ai.car_f()
	# a defence's lateral is not constant: plan_t (AiDriver._ref_base reads it) follows its path at the car
	if plan == Plan.DEFEND: plan_t = _line_at(ai, _f) + ai.offset + _def_shift(ai, _dp, _f).x
	_perceive(ai)
	var v := car.v_long
	var bounds := _side_bounds(ai, SIDE_LONG, plan_car if plan == Plan.PASS else null)
	_keep_clear(ai, bounds)
	_maintain(ai, bounds)
	if plan == Plan.PASS: _repass(ai, bounds)
	if plan == Plan.NONE: _try_pass(ai, bounds)
	_ev = Vector3(-1.0, 0.0, 0.0)
	if plan == Plan.PASS: _pass_refresh(ai)
	if plan == Plan.PASS: _hurry(ai)
	if plan == Plan.NONE and not ai.crossed: _try_defend(ai, bounds)   # past the finish line: nothing to defend
	_follow(ai, v)
	_path_cap(ai, v)
	_horn(v)

## After the car's tick: the honk timer (0x80974: plays while it runs, counted down per tick).
func after_tick() -> void:
	honking = honk_ticks > 0
	if honking: honk_ticks -= 1

func _perceive(ai: AiDriver) -> void:
	obs.clear()
	var car := ai.car; var road := ai.road
	var me := _half(car, road)
	_hw = me.x; _hl = me.y
	_my_lat = road.lateral(car.segment, car.pos)
	var hm := road.heading[road.node(car.segment)]
	_my_vlat = CarCollision._vel(car).dot(Vector2(-cos(hm), sin(hm)))
	for c: CarModel in others:
		if c == null or c == car or c.track != road: continue
		var p := CarCollision._pos(c)
		var fo := ai.node_f(c)
		var d := _dist(ai, _f, fo)
		if d > LOOK_AHEAD or d < -LOOK_BEHIND: continue
		var h := road.heading[road.node(c.segment)]
		var vel := CarCollision._vel(c)
		var vo := vel.dot(Vector2(sin(h), cos(h)))
		var ho := _half(c, road)
		var lat := road.lateral(c.segment, p)
		var gap := absf(d) - _hl - ho.y
		# m/s across the road (+ = right): from the change of its lateral place since the last tick (each place in its own
		# segment's frame), else from its velocity against the node's heading. The node headings are piecewise constant, so
		# against them a car following the road through a corner shows a lateral speed where it crosses a node (AL2: about
		# 0.9 m/s for one tick at 40 m/s); predicted for up to PREDICT_T it moved `lp` 1.7 m and flipped a running pass to
		# the other side (2026-12-08, AL2, a car in the middle of the road)
		var vlat := vel.dot(Vector2(-cos(h), sin(h)))
		var seen: Vector2 = _lat_seen.get(c, Vector2(-10.0, 0.0))
		if int(seen.x) == _ticks - 1 and absf(lat - seen.y) < LAT_JUMP: vlat = (lat - seen.y) * CarModel.TICK / CarModel.POS_SCALE
		_lat_seen[c] = Vector2(_ticks, lat)
		# its acceleration along the road (m/s^2, filtered by GAIN_AF per tick; the gain check's prediction)
		var sa: Vector3 = _acc_seen.get(c, Vector3(-10.0, vo, 0.0))
		var acc := sa.z
		if int(sa.x) == _ticks - 1: acc = lerpf(sa.z, (vo - sa.y) * CarModel.TICK, GAIN_AF)
		_acc_seen[c] = Vector3(_ticks, vo, acc)
		# where it will be across the road when the AI reaches it (a car ahead): its lateral speed (positions advance
		# 1.25 x v) for the time to the meeting, at most PREDICT_T, kept on the road
		var lp := lat
		if d > 0.0 and gap > 0.0:
			var t := minf(gap / (1.25 * maxf(car.v_long - vo, CLOSE_MIN)), PREDICT_T)
			var n := road.node(c.segment)
			var dl := clampf(1.25 * vlat * t, -PREDICT_MAX, PREDICT_MAX)
			lp = clampf(lat + dl, -road.verge_l[n] + ho.x, road.verge_r[n] - ho.x)
		# lo / hi: where it can be across the road then: from where it stops when it ends its move now (as hard as
		# LAT_STOP) to `lp`; a gap must be clear of all of it
		var dstop := 0.0
		if d > 0.0 and gap > 0.0:
			var vl := 1.25 * vlat
			dstop = signf(lp - lat) * minf(vl * vl / (2.0 * LAT_STOP), absf(lp - lat))
		obs.append({car = c, f = fo, d = d, lat = lat, lp = lp, lo = minf(lat + dstop, lp), hi = maxf(lat + dstop, lp),
			v = vo, hw = ho.x, hl = ho.y, gap = gap, vlat = vlat, acc = acc, kind = kinds.get(c, Kind.RACER)})

## Half width across and half length along the road of a car's crash box, turned by its heading against the road.
static func _half(c: CarModel, road: TrackRoad) -> Vector2:
	var a := wrapf(c.heading - road.heading[road.node(c.segment)], -PI, PI)
	var hx := c.crash.half.x; var hz := c.crash.half.z
	return Vector2(absf(hx * cos(a)) + absf(hz * sin(a)), absf(hz * cos(a)) + absf(hx * sin(a)))

## Line length from fractional node a to b (m, + = b ahead; circuits wrapped to +- half a lap).
static func _dist(ai: AiDriver, a: float, b: float) -> float:
	var d := ai._line_dist(b) - ai._line_dist(a)
	if ai.road.closed:
		var total := ai.cum[ai.road.count - 1] + ai.slen[ai.road.count - 1]
		d = wrapf(d, -total * 0.5, total * 0.5)
	return d

## The planned reference's lateral at fractional node f (m right of the node line), the running merge included
## (`merge` false: where the reference merges to, the plan's target or the line).
func _plan_lat(ai: AiDriver, f: float, merge := true) -> float:
	var base := ai._ref_base(f)                 # the plan's target, the lazy line's side (its window included) or the line
	if plan == Plan.DEFEND: base = _line_at(ai, f) + ai.offset + _def_shift(ai, _dp, f).x    # the shifted line at f
	return base + ai._rejoin_at(f).x if merge else base

static func _line_at(ai: AiDriver, f: float) -> float:
	var i := int(floorf(f))
	return lerpf(ai.line_off[ai.road.node(i)], ai.line_off[ai.road.node(i + 1)], f - floorf(f))

## Usable range for the car's centre over the line from `f` for `len` metres: [max lat_lo, min lat_hi].
static func _room(ai: AiDriver, f: float, len: float) -> Vector2:
	var lo := -INF; var hi := INF
	var i := int(floorf(f)); var s := 0.0
	while s <= len:
		var n := ai.road.node(i)
		lo = maxf(lo, ai.lat_lo[n]); hi = minf(hi, ai.lat_hi[n])
		if not ai.road.closed and i >= ai.road.count - 1: break
		s += ai.slen[n]; i += 1
	return Vector2(lo, hi)

## Lateral limits [lo, hi] for the AI's centre from the cars alongside (bumpers within SIDE_LONG, or in a lane beside
## and alongside within SIDE_SOON): SIDE_MARGIN on the side the AI is on now; to `pass_car` (the running pass's car: its
## path keeps PASS_MARGIN) PASS_MARGIN - PASS_TOL. Also the car closest to squeezing it.
func _side_bounds(ai: AiDriver, long := SIDE_LONG, pass_car: CarModel = null) -> Dictionary:
	var lo := -INF; var hi := INF; var lo_car = null; var hi_car = null
	var v := ai.car.v_long
	for o: Dictionary in obs:
		var sd := 1.0 if _my_lat >= o.lat else -1.0
		var clear: float = _hw + o.hw + (PASS_MARGIN - PASS_TOL + _xtra(ai, o, sd) if o.car == pass_car else SIDE_MARGIN)
		var beside: bool = absf(_my_lat - o.lat) >= _hw + o.hw
		var closing: float = maxf((v - o.v) if o.d > 0.0 else (o.v - v), 0.0)
		var soon: float = o.gap - 1.25 * closing * SIDE_SOON if beside else o.gap
		if soon > long: continue
		if not beside and o.gap > 0.0: continue      # in the same lane ahead or behind: following / passing, not alongside
		# ahead with no overlap along the road (rear BEHIND_GAP ahead of the AI's front), the AI not closing on it and it not
		# moving across towards the AI faster than LIGHT_VLAT (a cut-in): followed (the follow cap keeps the bumper gap),
		# not alongside; the AI may cross behind it (2026-12-08: held up behind two cars abreast, the AI could not take a
		# gap that opened on the far side of the other car, case r)
		if o.d > 0.0 and o.gap > BEHIND_GAP and closing < CLOSE_MIN \
				and -(1.0 if o.lat > _my_lat else -1.0) * o.vlat <= LIGHT_VLAT: continue
		# a car ahead the AI is catching (closing by CLOSE_MIN), alongside only within SIDE_SOON by its closing (its bumper gap
		# still above `long`): following / passing too. The path from the meeting on is kept clear of it by _blocker (follow
		# cap, pass); the static limit over the next 1.5 s forbade the line to cross its lane behind it (AL2, 2026-12-08: held
		# on the outside at the path cap, then following)
		if o.d > 0.0 and o.gap > long and closing >= CLOSE_MIN: continue
		if _my_lat >= o.lat:
			if o.lat + clear > lo: lo = o.lat + clear; lo_car = o
		elif o.lat - clear < hi: hi = o.lat - clear; hi_car = o
	return {lo = lo, hi = hi, lo_car = lo_car, hi_car = hi_car}

## Does the planned reference over the next stretch leave the alongside limits? The place it merges to counts (the
## plan's target or the line): a merge runs from the car's place to it without overshoot.
func _violates(ai: AiDriver, b: Dictionary) -> bool:
	if b.lo == -INF and b.hi == INF: return false
	var len := clampf(1.25 * absf(ai.car.v_long) * 1.5, 20.0, 60.0)
	var k := 0.0
	while k <= len:
		var p := _plan_lat(ai, _f + k / 6.0, false)
		if p < b.lo - 0.05 or p > b.hi + 0.05: return true
		k += 6.0
	return false

## Alongside rule: the planned reference never comes closer than SIDE_MARGIN to a car beside; if it would (the line
## or a plan heading there, the other car moving over), the target becomes the nearest lateral that keeps the margin
## (away from that car only). Squeezed without that room (against the verge), the owner's rules: the target holds the
## edge of the tarmac (AiDriver._edges: EDGE_MARGIN from the verge, a little more than the usable range), never the
## gravel. Ahead of every car squeezing it (its front bumper ahead of their centres): full speed, the contact is
## accepted. Behind one: lift; a minimal brake impulse only if needed (_squeeze); SQUEEZE_LOSS at most per squeeze.
func _keep_clear(ai: AiDriver, b: Dictionary) -> void:
	if not _violates(ai, b): _sq_lift = 0; return
	var room := _room(ai, _f, 60.0)
	var want: float = clampf(_plan_lat(ai, _f, false), b.lo + SIDE_EXTRA, b.hi - SIDE_EXTRA)
	if b.lo + SIDE_EXTRA > b.hi - SIDE_EXTRA: want = (b.lo + b.hi) * 0.5
	var squeeze: bool = want < room.x or want > room.y or b.lo > b.hi
	if squeeze: room = _edge_room(ai, _f, 60.0)
	want = clampf(want, room.x, room.y)
	var kind := plan if plan == Plan.PASS else Plan.SIDE
	var other: Dictionary = b.lo_car if b.lo_car != null and (b.hi_car == null or _my_lat - b.lo_car.lat < b.hi_car.lat - _my_lat) else b.hi_car
	# a car being passed (the AI closing on it by CLOSE_MIN) on one side only: a pass path beside it (the line pushed away
	# from it just as far as PASS_MARGIN needs, from the car on until past it) instead of a constant lateral: the line's
	# sweep where it does not come closer (AL2, 2026-12-08: alongside a car in the middle at 3 m/s more, the constant
	# lateral held the inside through the corner's exit, the AI understeered 2.4 m off it and dropped below the car's speed)
	if not squeeze and (b.lo == -INF or b.hi == INF) and other.v < ai.car.v_long - CLOSE_MIN and _pass_beside(ai, other, b, room):
		_sq_lift = 0; return
	# a defence (its path no constant lateral: fine at the car, it may run into the car further on) always becomes the
	# alongside plan: a constant lateral, the nearest place that keeps the margin
	if plan == Plan.DEFEND or absf(want - (plan_t if plan != Plan.NONE else INF)) > 0.05:
		_set_plan(ai, kind, want, plan_car if kind == Plan.PASS else other.car, SIDE_ACCEL)
	if not squeeze: _sq_lift = 0; return
	var v := ai.car.v_long
	if _sq_free > SQUEEZE_RESET: _sq_v0 = v; _sq_brk = 0          # a new squeeze: its own loss bound and impulse
	_sq_free = 0
	squeezed += 1
	var act := 0                                   # 0 hold, 1 lift, 2 impulse (the strongest over the cars beside)
	for o in [b.lo_car, b.hi_car]:
		if o == null: continue
		_sq_cars.append(o.car)
		# the AI ahead (its front bumper ahead of the other car's centre: the centre distance, after the AI's own move of
		# this tick (the cars are seen before it), below its own half length along the road): it claims the place, no
		# lift, no brake
		if o.d - CarModel.POS_SCALE * maxf(v, 0.0) / CarModel.TICK < _hl: continue
		act = maxi(act, _squeeze(ai, o, want))
	if act == 1:
		_sq_lift += 1
		if _sq_lift > SQUEEZE_LIFT_TICKS: act = 2
	else:
		_sq_lift = 0
	if act == 2 and _sq_brk >= SQUEEZE_BRAKE_TICKS: act = 1        # the impulse is used up: lift only
	if act > 0 and v <= _sq_v0 - SQUEEZE_LOSS: act = 0              # the squeeze has cost its bound: hold
	match act:
		0: sq_holds += 1; why = "squeezed: hold the edge"
		1:
			sq_lifts += 1
			_set_cap(v - SQUEEZE_LIFT_DV, 0.0, "squeezed: lift"); cap_brake = 0.0      # the first cap of the tick
		2:
			sq_brakes += 1; _sq_brk += 1
			_set_cap(v - SQUEEZE_LIFT_DV, 0.0, "squeezed: brake impulse"); cap_brake = SQUEEZE_BRAKE

## The alongside rule's pass path beside car o (being passed, the only side limit b): hold lateral PASS_MARGIN beside its
## stretch on the AI's side, the path held from the car on (the AI is at the car), if that lies within the room and the
## path keeps b over the next stretch. Set as a PASS (SIDE_ACCEL for the move at the car); false: not possible.
func _pass_beside(ai: AiDriver, o: Dictionary, b: Dictionary, room: Vector2) -> bool:
	var s := 1.0 if _my_lat >= o.lat else -1.0
	var t: float = (o.hi if s > 0.0 else o.lo) + s * (_hw + o.hw + PASS_MARGIN + _xtra(ai, o, s))
	if t < room.x or t > room.y: return false
	if plan == Plan.PASS and plan_car == o.car and not _pp.is_empty() and absf(t - plan_t) < 0.05: return false
	var v := ai.car.v_long
	b = _side_bounds(ai, SIDE_LONG, o.car)        # with the pass's own clearance to that car
	var pp := _pass_new(ai, t, s, Vector2(0.0, _pass_xs(ai, o).y), v, _plan_lat(ai, _f))
	pp = _pass_build(ai, pp, v)
	var len := clampf(1.25 * absf(v) * 1.5, 20.0, 60.0)
	var x := 0.0
	while x <= len:
		var f := _f_ahead(ai, _f, x)
		var p := _line_at(ai, f) + ai.offset + _pass_shift(ai, pp, f).x
		if p < b.lo - 0.05 or p > b.hi + 0.05: return false
		x += 6.0
	var fresh: bool = plan != Plan.PASS or plan_car != o.car
	_set_plan(ai, Plan.PASS, t, o.car, SIDE_ACCEL, pp)
	if fresh: passes += 1
	return true

## Whether a car beside (`o`, alongside, the AI behind it) squeezing the AI against the verge needs it to give way, with
## the AI's target at `want` (its edge): 0 = no (it leaves the AI's place there, also SQUEEZE_T later at its lateral
## speed), 1 = lift (a light contact coming), 2 = the brake impulse (a strong one: fast across, or not level along the
## road, or a predicted impulse of CONTACT_LIGHT_J or more).
func _squeeze(ai: AiDriver, o: Dictionary, want: float) -> int:
	var s := 1.0 if o.lat > _my_lat else -1.0          # the side it is on (+1 = right of the AI)
	# m/s the other car moves across towards the AI (its own move: the AI's, a push or its steering back to the edge
	# included, is the AI's to choose and not the other car's threat)
	var close: float = maxf(-s * o.vlat, 0.0)
	# how much of the AI's place at `want` it takes, now and SQUEEZE_T later at that speed
	var inner: float = o.lat - s * o.hw
	var over: float = s * (want + s * _hw - inner)
	if over + close * 1.25 * SQUEEZE_T <= 0.0: return 0
	var c: CarModel = o.car
	var j := (1.0 + CarCollision.RESTITUTION) * close / maxf(ai.car.crash.inv_m + c.crash.inv_m, 0.1)
	var light: bool = close < LIGHT_VLAT and absf(o.v - ai.car.v_long) < LIGHT_DV and j < AiDriver.CONTACT_LIGHT_J
	return 1 if light else 2

## The tarmac for the AI's centre over the line from `f` for `len` metres (AiDriver._edges: EDGE_MARGIN inside the
## verges), the narrowest place: what a car squeezed against the verge may use.
static func _edge_room(ai: AiDriver, f: float, len: float) -> Vector2:
	var lo := -INF; var hi := INF
	var i := int(floorf(f)); var s := 0.0
	while s <= len:
		var e := ai._edges(float(i))
		lo = maxf(lo, e.x); hi = minf(hi, e.y)
		if not ai.road.closed and i >= ai.road.count - 1: break
		s += ai.slen[ai.road.node(i)]; i += 1
	return Vector2(lo, hi)

## Ends plans that are done: a pass past the car (or no longer worth it, or out of room before alongside), the
## alongside plan when nothing is beside any more, defending at the apex. The line must not lead into a car beside.
func _maintain(ai: AiDriver, b: Dictionary) -> void:
	if plan == Plan.NONE: return
	var v := ai.car.v_long
	var end := false
	var o := _obs_of(plan_car)
	match plan:
		Plan.PASS:
			if o.is_empty():
				end = true
			else:
				var past: bool = o.d < 0.0 and o.gap > RETURN_GAP + RETURN_T * absf(v)
				# (a pass started held up: the car only has to be slower than the profile by HELD_DV)
				var slower: bool = o.v < ai.profile_at(o.f) - (HELD_DV if _held_pass else 0.5 * PASS_DV)
				# pulling away (faster than the AI) and not alongside: nothing to pass, back to the line (2026-12-08: an
				# accelerating car on a full-throttle stretch looked slower than the profile, vtop, and a 45 s pass ran)
				var away: bool = o.v > v + PULL_DV
				var room := _room(ai, _f, minf(maxf(o.d, 0.0) + 50.0, PASS_WINDOW_MAX))
				var fits := plan_t >= room.x - 0.05 and plan_t <= room.y + 0.05
				end = past or (o.gap > SIDE_LONG and o.d > 0.0 and (not slower or away or not fits))
		Plan.SIDE:
			end = b.lo == -INF and b.hi == INF
		Plan.DEFEND:
			end = _dist(ai, _f, plan_end) <= 0.0
	if end and not _violates_line(ai, b):
		_set_plan(ai, Plan.NONE, 0.0, null, MOVE_ACCEL)
		if plan == Plan.NONE: _replan = REPLAN_TICKS

func _violates_line(ai: AiDriver, b: Dictionary) -> bool:
	var p := plan; plan = Plan.NONE
	var r := _violates(ai, b)
	plan = p
	return r

func _obs_of(c: CarModel) -> Dictionary:
	if c == null: return {}
	for o: Dictionary in obs:
		if o.car == c: return o
	return {}

## The nearest car ahead that the planned path (the running merge included) runs into, or {}: the path where the AI
## will be when it reaches that car (_meet) and while it is alongside, against the car's lateral place (it keeps it),
## closer than both half widths + CORRIDOR_MARGIN. A running pass merge that is done by then is a way out, not a block.
## `skip`: a car left out (the one being evaded).
func _blocker(ai: AiDriver, skip: CarModel = null) -> Dictionary:
	var best := {}
	for o: Dictionary in obs:
		if o.d <= 0.0 or o.gap < -0.5 or o.car == skip: continue
		if not _hits(ai, o): continue
		if best.is_empty() or o.d < best.d: best = o
	return best

## Does the planned path come within the corridor of car o from the place the AI reaches it on, alongside it?
func _hits(ai: AiDriver, o: Dictionary) -> bool:
	var lo: float = o.lo; var hi: float = o.hi
	var lim := {-1.0: _hw + o.hw + _corridor(ai, o, -1.0), 1.0: _hw + o.hw + _corridor(ai, o, 1.0)}
	var close := false
	var v := maxf(ai.car.v_long, 0.0)
	# close ahead (bumper gap within SIDE_LONG), the AI not closing on it (following at its speed: no meeting ahead to
	# predict for) and it not moving across towards the AI faster than BESIDE_VLAT: its place now, PASS_TOL between the
	# sides (a rear-end threat only where the path runs into it; beside it the alongside rule keeps the lateral margin,
	# _keep_clear). 2026-12-08: a pass from tight following, its target beside the car's predicted place, was held at the
	# car's speed by the car's slow drift towards it and never got alongside (case n)
	if o.gap <= SIDE_LONG and v - o.v < CLOSE_MIN:
		var sd := 1.0 if o.lat > _my_lat else -1.0
		if -sd * o.vlat <= BESIDE_VLAT: lo = o.lat; hi = o.lat; close = true
	var m := minf(_meet(ai, o), PASS_WINDOW_MAX)
	var span: float = minf(2.0 * (_hl + o.hl) * v / maxf(v - o.v, CLOSE_MIN), OVERLAP_MAX)
	var k := 0.0
	while true:
		var x := _plan_lat(ai, _f_ahead(ai, _f, m + k))
		var l: float = _hw + o.hw + PASS_TOL if close else lim[-1.0 if x < (lo + hi) * 0.5 else 1.0]
		if maxf(maxf(lo - x, x - hi), 0.0) < l: return true
		if k >= span: return false
		k = minf(k + 6.0, span)
	return false

## The corridor margin against car o for a path on `side` of it (+1: right): CORRIDOR_MARGIN + the AI's tracking error
## towards it (_xtra), less PASS_TOL for the car a running pass is passing (its path keeps PASS_MARGIN + that error, as
## much as the corridor: without the tolerance every drift of the car's predicted place re-planned the pass and the
## follow cap braked for a path exactly at the margin).
func _corridor(ai: AiDriver, o: Dictionary, side: float) -> float:
	var m := CORRIDOR_MARGIN + _xtra(ai, o, side)
	return m - PASS_TOL if plan == Plan.PASS and o.car == plan_car else m

## Margin added to PASS_MARGIN / CORRIDOR_MARGIN for a path beside car o (owner 2026-12-08: the margins are the nominal
## clearance; the AI's own tracking inaccuracy comes on top): the error expected from the line's grip use over the stretch
## the AI is alongside it (_err_exp; cached per tick in the perception entry). Straights: about 0, corners at the grip:
## ERR_GRIP. Not the measured error (AiDriver.dbg.err, tried 2026-12-08 as a 1 s peak per side): it lags (on AL2 386 ...
## 390 it grows from 0 to 0.9 m within 0.3 s, as the AI comes alongside), and the jumps of the reference at plan changes
## (a pass ending: 1 m for 0.5 s on a straight) made the straights wide (case n: no pass, case r: 6 moves). `side`: the
## side of the car the path is on (+1: right; the expected error has no side).
func _xtra(ai: AiDriver, o: Dictionary, side: float) -> float:
	if not o.has("ex"):
		var x0 := 0.0; var x1 := clampf(1.25 * absf(ai.car.v_long) * ERR_LOOK, 20.0, 60.0)
		if o.d > 0.0 and o.gap > 0.0:
			var xs := _pass_xs(ai, o)
			x0 = xs.x; x1 = maxf(xs.y, x0 + 6.0)
		o.ex = _err_exp(ai, x0, x1)
	return o.ex

## The tracking error expected over line metres x0 ... x1 ahead: ERR_GRIP x the largest share of the grip the line uses
## there at the profile's speed (|curvature| v^2 / (strength x the calibrated lateral limit), at most 1). Driving alone
## (CZR1 AL2, Viper AL1) the error's 99th percentile is 0.35 ... 0.65 m on the straights and 0.75 ... 1.1 m in corners at
## the grip.
func _err_exp(ai: AiDriver, x0: float, x1: float) -> float:
	var r := ai.road
	var f := _f_ahead(ai, _f, x0)
	var i := int(floorf(f)); var x := x0; var u := 0.0
	while x <= x1:
		var n := r.node(i)
		var vp := ai.profile_at(float(i))
		u = maxf(u, absf(ai.curv[n]) * vp * vp / maxf(ai.strength * ai.lat_limit(vp), 1.0))
		if not r.closed and i >= r.count - 1: break
		x += ai.slen[n]; i += 1
	return ERR_GRIP * minf(u, 1.0)

## Lateral distance (m) of x from the stretch car o sweeps until the AI reaches it ([lo, hi]; 0 inside).
static func _off(o: Dictionary, x: float) -> float:
	return maxf(maxf(o.lo - x, x - o.hi), 0.0)

## The side of car o's stretch that lateral x is on (-1 left, +1 right; the middle of it decides inside).
static func _side(o: Dictionary, x: float) -> float:
	return -1.0 if x < (o.lo + o.hi) * 0.5 else 1.0

## Line length (m) the AI travels until its front is HIT_GAP short of car o's rear (o ahead; closing at least
## CLOSE_MIN): the bumper gap x v / closing speed (positions of both advance 1.25 x v); while the AI is below its
## profile there it speeds up (MEET_ACCEL) and gets there sooner. Without both a follower held at the leader's speed
## (closing about 0) saw the meeting 100 m and more ahead, started a pass merge across close behind the car, sped up
## once the follow cap let go and hit its rear corner while still crossing (2026-12-08, verify scenario n).
func _meet(ai: AiDriver, o: Dictionary, extra := 0.0) -> float:
	var v := maxf(ai.car.v_long, 0.0)
	# up to where the bumper gap is down to HIT_GAP after the AI's own move of this tick (the gap is seen before it);
	# `extra`: m of relative travel further (the pass window's end: past the car)
	var gap := maxf(o.gap + extra - HIT_GAP - CarModel.POS_SCALE * v / CarModel.TICK, 0.0)
	var c := maxf(v - o.v, CLOSE_MIN)
	var a := MEET_ACCEL if ai.profile_at(o.f) > v + 1.0 else 0.0
	if a <= 0.0 or gap <= 0.0: return gap * v / c
	var t := (-c + sqrt(c * c + 2.0 * a * gap / CarModel.POS_SCALE)) / a     # 1.25 (c t + a t^2 / 2) = gap
	return CarModel.POS_SCALE * (v * t + 0.5 * a * t * t)

## The fractional node `m` metres of line ahead of fractional node f.
static func _f_ahead(ai: AiDriver, f: float, m: float) -> float:
	var r := ai.road
	var i := int(floorf(f)); var u := f - floorf(f)
	var s: float = maxf(ai.slen[r.node(i)], 0.1)
	if m <= (1.0 - u) * s: return f + m / s
	m -= (1.0 - u) * s; i += 1
	while true:
		if not r.closed and i >= r.count - 1: return float(i)
		s = maxf(ai.slen[r.node(i)], 0.1)
		if m <= s: return float(i) + m / s
		m -= s; i += 1
	return f

## Lateral acceleration a pass merge may use at speed v over the next `len` m: MOVE_GRIP of what the calibrated lateral
## limit x strength leaves beside the line's curve there, at least MOVE_ACCEL.
func _grip_accel(ai: AiDriver, v: float, len: float, share := MOVE_GRIP) -> float:
	var r := ai.road
	var km := 0.0; var i := int(floorf(_f)); var s := 0.0
	while s <= len:
		var n := r.node(i)
		km = maxf(km, absf(ai.curv[n]))
		if not r.closed and i >= r.count - 1: break
		s += ai.slen[n]; i += 1
	return maxf(share * (ai.strength * ai.lat_limit(absf(v)) - km * v * v), MOVE_ACCEL)

## Lateral budget a merge by `amp` m needs to be done within `len` m at speed v (the rejoin's length formula solved
## for the budget): REJOIN_K x |amp| x max(v, REJOIN_V_MIN)^2 / len^2.
static func _accel_for(amp: float, v: float, len: float) -> float:
	var vv := maxf(absf(v), AiDriver.REJOIN_V_MIN)
	return AiDriver.REJOIN_K * absf(amp) * vv * vv / maxf(len, 1.0) ** 2

## While a pass runs: a new target in the same tick when the car moved into the planned path or another car is in the
## way (no wait: the hysteresis against flip-flopping is SWITCH_COST).
func _repass(ai: AiDriver, b: Dictionary) -> void:
	var o := _obs_of(plan_car)
	if o.is_empty() or o.d <= 0.0 or o.gap <= 0.0: return
	var bl := _blocker(ai)
	if bl.is_empty() or not _near(ai, bl): return
	if bl.car != plan_car or _off(bl, plan_t) < _hw + bl.hw + _corridor(ai, bl, _side(bl, plan_t)):
		_try_pass(ai, b, true)

## Held up behind car o (owner 2026-12-08: then a gap is looked for every tick and taken regardless of PASS_DV): its
## follow cap (_follow, within the last 2 ticks) holds or brakes the AI (below its speed + HELD_DV) and is below the
## AI's own target by HELD_DV (it cannot run its own profile), the car within the pass trigger's reach.
func _held_up(ai: AiDriver, o: Dictionary) -> bool:
	return _hu_car == o.car and _ticks - _hu_tick <= 2 and _near(ai, o)

## The AI's own target speed (as AiDriver.inputs: the lowest profile speed over the pedal lead ahead).
func _own(ai: AiDriver, v: float) -> float:
	var lead := 1.25 * maxf(v, 0.0) * AiDriver.PEDAL_LEAD + 2.0
	var vt := INF; var k := 0.0
	while true:
		vt = minf(vt, ai.profile_at(_f + minf(k, lead) / 6.0))
		if k >= lead: break
		k += 3.0
	return vt

## Car o ahead within the pass trigger's reach: its bumper gap below PASS_TRIGGER_GAP + PASS_TRIGGER_GT x v, or closing
## within PASS_TRIGGER_T. A running pass re-plans only for such a near encounter (before 2026-12-08 out to 400 m: the AI
## switched sides behind a car 115 m ahead).
func _near(ai: AiDriver, o: Dictionary) -> bool:
	var v := ai.car.v_long
	if o.gap <= PASS_TRIGGER_GAP + PASS_TRIGGER_GT * v: return true
	var closing: float = v - o.v
	return closing > 0.0 and o.gap / (1.25 * closing) <= PASS_TRIGGER_T

## After the plan is chosen: a pass merge that would not be done before the car is reached is made harder (up to
## MOVE_GRIP of the grip; HURRY); one that even that cannot make in time is an evasion (_evade): the move up to
## EVADE_GRIP of the grip, with as much braking as it needs to be clear of the car when it reaches it (_ev; _follow
## brakes for that instead of following).
func _hurry(ai: AiDriver) -> void:
	var o := _obs_of(plan_car)
	if o.is_empty() or o.d <= 0.0 or o.gap <= 0.0: return
	var v := ai.car.v_long
	var rest: float = ai.rj_len - ai._rj_dist(_f) if ai.rj_len > 0.0 else 0.0
	var m := _meet(ai, o)
	if rest <= m: return
	var amp: float = ai._rejoin_at(_f).x
	var amax := _grip_accel(ai, v, m)
	var acc := _accel_for(amp, v, m)
	if acc > amax:
		var ev := _evade(ai, o, plan_t, v, m)
		if ev.x > 0.0: _ev = ev
		acc = ev.x if ev.x > 0.0 else _grip_accel(ai, v, m, EVADE_GRIP)
		if acc > _move_accel + 1.0: _evade_capture(ai, acc)
		return
	var vv := maxf(absf(v), AiDriver.REJOIN_V_MIN)
	var len := vv * sqrt(AiDriver.REJOIN_K * absf(amp) / acc)
	if acc > _move_accel and len < HURRY * rest:
		ai.rc_jump(_f, 0.0, 0.0, acc)
		_move_accel = acc

## Evading car o (ahead, closing) by a move to lateral `t` that the MOVE_GRIP merge cannot make in time: the least
## braking (EVADE_STEPS levels up to EVADE_BRAKE x strength x the braking deceleration) with which the AI, from where
## it is and with its lateral speed now, moving at EVADE_EFF of the grip the braking leaves (friction circle;
## EVADE_GRIP of what the line's curve leaves), is EVADE_MARGIN clear of the stretch the car sweeps when its front
## reaches the car's rear. [lateral budget, braking (m/s^2), speed lost (m/s)]; x < 0: not without dropping back to
## its speed (following). `m`: line metres to the meeting at the speeds now.
func _evade(ai: AiDriver, o: Dictionary, t: float, v: float, m: float) -> Vector3:
	var vc: float = v - o.v
	var side := _side(o, t)
	var c: float = (o.hi if side > 0.0 else o.lo) + side * (_hw + o.hw + EVADE_MARGIN)
	var dist := side * (c - _my_lat)
	if dist <= 0.0: return Vector3(MOVE_ACCEL, 0.0, 0.0)              # clear already
	# hardly closing (following it at about its speed): no evasion; the follow cap holds the AI behind the car while it
	# moves across (before 2026-12-08 this counted as clear, and with no follow cap the AI sped up into its rear corner)
	if vc <= CLOSE_MIN: return Vector3(-1.0, 0.0, 0.0)
	var u := 1.25 * side * _my_vlat                                      # m/s across towards the gap (+) now
	var g := _grip_accel(ai, v, m, EVADE_GRIP)
	var bfull := ai.strength * ai.brake_decel(maxf(v, 1.0))
	var gap: float = maxf(o.gap, 0.0)
	for k in EVADE_STEPS + 1:
		var ab := EVADE_BRAKE * bfull * float(k) / float(EVADE_STEPS)
		var al := g * sqrt(maxf(1.0 - (ab / bfull) ** 2, 0.0))
		if al < MOVE_ACCEL: break
		# seconds until clear: across at EVADE_EFF x al (x 1.25^2: positions advance 1.25 x v) from the speed across now;
		# the closing in that time with this braking (positions 1.25 x v)
		var aa := 1.5625 * EVADE_EFF * al
		var tc := (-u + sqrt(u * u + 2.0 * aa * dist)) / aa
		if ab * tc >= vc: break                                          # matched its speed first: that is following
		if 1.25 * (vc * tc - 0.5 * ab * tc * tc) <= gap: return Vector3(al, ab, ab * tc)
	return Vector3(-1.0, 0.0, 0.0)

## An evasion's merge starts from where the car is and how it moves across (not from the reference, which a car at
## the grip lags behind): the rejoin captured from the car's place and lateral slope, budget `acc`, to the target.
func _evade_capture(ai: AiDriver, acc: float) -> void:
	var v := maxf(absf(ai.car.v_long), 1.0)
	var sh := shift_at(ai, _f)
	ai._capture(_f, _my_lat - (_line_at(ai, _f) + ai.offset) - sh.x, _my_vlat / v, ai.car.v_long, false, acc)
	_move_accel = acc

## Plans a pass of the car ahead in the way (see the class description).
## `again`: a running pass gets a new target (_repass): no trigger distance, a change of side costs SWITCH_COST.
func _try_pass(ai: AiDriver, b: Dictionary, again := false) -> void:
	if not again and _replan > 0: _replan -= 1; return                # a pass just ended: no start / end flip-flop
	var wait := false
	if not again and _nogap > 0: _nogap -= 1; wait = true              # no gap a moment ago ...
	var bl := _blocker(ai)
	if bl.is_empty(): return
	var v := ai.car.v_long
	var prof: float = ai.profile_at(bl.f)
	# held up behind it (owner 2026-12-08: always look for a gap then, and react at once): no PASS_DV, every tick
	var up := _held_up(ai, bl)
	if wait and not up: return                                          # ... look again after REPLAN_TICKS
	if not up and not (again and _held_pass and bl.car == plan_car):
		if bl.v >= prof - PASS_DV: return                               # not slower than the AI wants to be: follow
		# a new pass only when the AI is really closing on it (2026-12-08: on a full-throttle stretch the profile is the
		# top speed, so a car accelerating away looked slower and the AI started a pass behind a car pulling away); held
		# back behind it by the follow cap (following tight at its speed) the profile alone counts
		var held: bool = _held_car == bl.car and _ticks - _held_tick <= 2
		if not again and not held and bl.v >= v - PASS_DV: return
	var closing := maxf(v - bl.v, 0.1)
	if not again and bl.gap > PASS_TRIGGER_GAP + PASS_TRIGGER_GT * v and bl.gap / (1.25 * closing) > PASS_TRIGGER_T: return
	var plan_close := maxf(maxf(v, prof) - bl.v, PASS_DV)
	var t_clear: float = (maxf(bl.gap, 0.0) + 2.0 * (_hl + bl.hl) + RETURN_GAP) / (1.25 * plan_close)
	var s_end: float = minf(bl.d + 1.25 * bl.v * t_clear + bl.hl + RETURN_GAP, PASS_WINDOW_MAX)
	# how deep the gap must be clear (owner 2026-12-08): against a racer until the AI's front is level with the car's
	# front (at the planned closing) + PASS_DEPTH_T of travel; a traffic car (later): the whole window to s_end
	var vp: float = bl.v + plan_close
	var t_chk: float = (maxf(bl.gap, 0.0) + 2.0 * bl.hl) / (1.25 * plan_close) + PASS_DEPTH_T
	var s_chk: float = s_end if bl.kind == Kind.TRAFFIC else minf(1.25 * vp * t_chk, s_end)
	var room := _room(ai, _f, s_chk)
	# the expected tracking error (_xtra) applies towards the verge too: the usable range less it
	var xe := _xtra(ai, bl, 1.0)
	var room_t := room                      # (a running pass's squeeze at the edge: the nominal range and margin)
	if not again and room.y - room.x > 2.0 * xe: room_t = Vector2(room.x + xe, room.y - xe)
	# the side the next corner after the car prefers: its inside (left turn: left = smaller lateral), the outside if long
	var pref := 0.0
	var cn := _next_corner(ai, bl.f, CORNER_LOOK)
	if not cn.is_empty():
		var inside := -signf(cn.dir)
		pref = inside if cn.len <= LONG_CORNER else -inside
	# a slow or standing car: around it wherever there is room, the corner's side only a tie-break
	var slow: bool = bl.v < SLOW_SHARE * prof
	var bonus := SIDE_TIE if slow else SIDE_PREF
	var rejected := false
	# the merge must be done before the AI reaches the car: as gentle as MOVE_ACCEL when there is the distance, up to
	# the grip when not; a candidate that even the grip cannot make in time only after every one that can
	var meet := _meet(ai, bl)
	var amax := _grip_accel(ai, v, meet)
	var now := _plan_lat(ai, _f)
	var xs := _pass_xs(ai, bl)
	var best := INF; var best_t := 0.0; var best_a := MOVE_ACCEL; var best_p := {}
	b = _side_bounds(ai, SIDE_LONG + SIDE_PASS, bl.car)
	for o: Dictionary in obs:
		if o.d < -(_hl + o.hl) - 2.0 or o.d > s_end: continue
		for side in [-1.0, 1.0]:
			# PASS_MARGIN + the AI's tracking error towards that car (_xtra)
			var t: float = (o.hi if side > 0.0 else o.lo) + side * (_hw + o.hw + PASS_MARGIN + _xtra(ai, o, side))
			# a running pass may squeeze a gap to CORRIDOR_MARGIN at the edge of the room (a car moving over late)
			var margin := PASS_MARGIN
			if again: t = clampf(t, room.x, room.y); margin = CORRIDOR_MARGIN
			if t < room_t.x or t > room_t.y or t < b.lo or t > b.hi: continue
			if not _clear_of_all(ai, t, v, s_end, margin, vp, t_chk, not again): continue
			# the pass path: the line, pushed towards that side just as far as t needs while near / alongside the car,
			# faded in before the meeting (gently when there is the distance, else from the car on, harder)
			var pp := _pass_new(ai, t, _side(bl, t), xs, v, now)
			var need: float = pp.need
			var acc := clampf(need, MOVE_ACCEL, amax)
			var pb := bonus if pref != 0.0 and _side(bl, t) == pref else 0.0
			# the lateral move: how far the path leaves the line over the hold (on average) + the jump at the car
			var score: float = pp.move + absf(pp.jump) - pb
			if need > amax:
				# too late for a gentle merge: evade (harder move, braking as needed) at the cost of the speed lost;
				# a gap that cannot be reached without dropping back to the car's speed only after every other. The
				# path then holds from the car on; the merge to it starts from the car's place (_evade_capture)
				pp.lin = 0.0
				score = pp.move + absf(t - _my_lat) - pb
				var ev := _evade(ai, bl, t, v, meet)
				if ev.x > 0.0: score += EVADE_COST + LOSS_COST * ev.z; acc = ev.x
				else: score += 100.0 + need; acc = _grip_accel(ai, v, meet, EVADE_GRIP)
			var own_side := again and _side(bl, t) == _side(bl, plan_t)
			if again and not own_side: score += SWITCH_COST
			if score >= best: continue
			# the AI must gain on that path (owner 2026-12-08: no pass around the outside of a corner it loses on); a slow or
			# standing car is always gained on (an evasion)
			if not slow and is_inf(_gains(ai, bl, pp, v, GAIN_TOL + (GAIN_HYST if own_side else 0.0))):
				nogain += 1; rejected = true
				continue
			best = score; best_t = t; best_a = acc; best_p = pp
	if best == INF:
		# no gap: follow; without a plan look again after REPLAN_TICKS (a gap that opens and closes every other tick
		# started and ended passes in turn: scenario e); a running pass looks again next tick, and when the car moves
		# into its target it holds where the AI is (it does not steer into the car's way)
		if not again: _nogap = REPLAN_TICKS
		elif _off(bl, plan_t) < _hw + bl.hw + CORRIDOR_MARGIN + _xtra(ai, bl, _side(bl, plan_t)):
			var hold := clampf(_my_lat, room.x, room.y)
			if absf(hold - plan_t) > 0.3: _set_plan(ai, Plan.PASS, hold, bl.car, SIDE_ACCEL)
		why = "no gain on any pass path" if rejected else "no room to pass"
		return
	if again and absf(best_t - plan_t) < 0.05: return
	# a running pass does not change to a gap on the other side it cannot reach without dropping back (it would cross the
	# car's path): it keeps its target while that is on the road, and the follow cap brakes. On its own side it moves on
	# further out (2026-12-08: following tight, every new target needs that; held behind a car drifting into the target,
	# the pass kept it and followed, case n)
	if again and best >= 100.0 and _side(bl, best_t) != _side(bl, plan_t) and plan_t >= room.x and plan_t <= room.y: return
	_set_plan(ai, Plan.PASS, best_t, bl.car, best_a, _pass_build(ai, best_p, v))
	_move_accel = best_a
	if best_a > amax: _evade_capture(ai, best_a)
	if not again: passes += 1; _held_pass = up

## The gain check of a pass candidate (owner 2026-12-08: a pass is only taken where the AI can really gain on its path):
## the AI and car o simulated along the line in GAIN_DT steps from now. The AI on the candidate's path `pp` (_pass_new;
## its push held from the meeting on until it is past, as _pass_refresh moves the window's end with the car): at most its
## profile and the path's curve limit (v_for_curv of the line's curvature + the path's own, as _path_cap) with the braking
## run-up (0.8 x strength x the braking deceleration), speeding up from its speed now at full throttle (the calibrated
## acceleration, as _def_ref). The car: at its lateral place `lp` (as the pass path assumes), at most the AI's profile +
## its deficit to it now (a car slower than the line keeps that), speeding up from its speed now as the AI could (the
## same car assumed). Line progress = 1.25 x speed / the path length factor (1 + curvature x the shift from the line:
## the outside of a corner is longer, the inside shorter). Returns the AI's line metres until it is past (its rear
## RETURN_GAP ahead of the car's front) or INF: not within GAIN_LOOK m, or while pushed off the line the AI makes less
## progress than the car by more than `tol` m/s (the path loses: e.g. around the outside of a corner the car takes on the
## inside).
func _gains(ai: AiDriver, o: Dictionary, pp: Dictionary, v: float, tol: float) -> float:
	var r := ai.road
	var cs := AiDriver.CURV_SMOOTH
	var i0 := int(floorf(_f))
	var look: float = GAIN_LOOK + maxf(o.d, 0.0) + 60.0
	# nodes ahead: line metres from the car, the shift of the path (w x n, w held at 1 from the meeting on)
	var ii := PackedInt32Array(); var dd := PackedFloat32Array(); var sh := PackedFloat32Array()
	var i := i0; var d := -(_f - floorf(_f)) * ai.slen[r.node(i0)]
	while d <= look:
		if not r.closed and i >= r.count - 1: break
		var w := 1.0
		var lin: float = pp.lin
		var xa := _dist(ai, pp.fa, float(i))
		if xa < 0.0 and lin > 0.0: w = 0.0 if xa <= -lin else _q5((xa + lin) / lin).x
		ii.append(i); dd.append(d); sh.append(w * _pn(ai, pp, float(i)).x)
		d += ai.slen[r.node(i)]; i += 1
	var nn := ii.size()
	if nn < 2: return INF
	var shift := func(j: int) -> float: return sh[clampi(j - i0, 0, nn - 1)]
	var dk := _shift_dk(ai, i0 - cs - 1, ii[nn - 1] + cs + 2, shift)
	# the AI's limit per node (profile, the path's curve limit) with the braking run-up; the car's (profile + deficit)
	var ab := maxf(0.8 * ai.strength * ai.brake_decel(maxf(v, 1.0)), 2.0)
	var va := PackedFloat32Array(); va.resize(nn)
	var vo := PackedFloat32Array(); vo.resize(nn)
	var fa := PackedFloat32Array(); fa.resize(nn)
	var fo := PackedFloat32Array(); fo.resize(nn)
	var dv0: float = o.v - ai.profile_at(o.f)
	for m in nn:
		var n := r.node(ii[m])
		var p := ai.profile_at(float(ii[m]))
		var kt: float = ai.curv[n] + float(dk.get(n, 0.0))
		va[m] = minf(p, ai.v_for_curv(kt, n)) if absf(kt) > absf(ai.curv[n]) + 2e-4 else p
		vo[m] = maxf(p + dv0, 0.0)
		var line := ai.line_off[n] + ai.offset
		fa[m] = clampf(1.0 + ai.curv[n] * sh[m], 1.0 - GAIN_FAC, 1.0 + GAIN_FAC)
		fo[m] = clampf(1.0 + ai.curv[n] * (o.lp - line), 1.0 - GAIN_FAC, 1.0 + GAIN_FAC)
	for m in range(nn - 2, -1, -1):
		va[m] = minf(va[m], sqrt(va[m + 1] * va[m + 1] + 2.0 * ab * (dd[m + 1] - dd[m]) / CarModel.POS_SCALE))
	# full-throttle acceleration (as _def_ref): a0 (1 - v^2 / vtop^2)
	var vt := float(ai.cal.vtop)
	var x := minf(AiDriver.PERF_V / vt, 0.99)
	var a0 := vt * 0.5 * log((1.0 + x) / (1.0 - x)) / maxf(float(ai.cal.get("t_acc", 10.0)), 1.0) * ai.car.power_scale
	# in time: where the AI is past (its rear RETURN_GAP ahead of the car's front), within GAIN_LOOK m
	var past: float = _hl + o.hl + RETURN_GAP
	var sa := 0.0; var so: float = o.d
	var ua := maxf(v, 0.0); var uo: float = maxf(o.v, 0.0)
	var ma := 0; var mo := 0
	var done := INF
	while sa <= GAIN_LOOK:
		while ma + 1 < nn and dd[ma + 1] <= sa: ma += 1
		while mo + 1 < nn and dd[mo + 1] <= so: mo += 1
		if mo + 1 >= nn: return INF
		if sa - so >= past: done = sa; break
		ua = minf(ua + a0 * maxf(1.0 - ua * ua / (vt * vt), 0.0) * GAIN_DT, va[ma])
		uo = minf(uo + clampf(o.acc, 0.0, a0 * maxf(1.0 - uo * uo / (vt * vt), 0.0)) * GAIN_DT, vo[mo])
		sa += CarModel.POS_SCALE * ua / fa[ma] * GAIN_DT; so += CarModel.POS_SCALE * uo / fo[mo] * GAIN_DT
	if is_inf(done): return INF
	# along the stretch the path is pushed off the line until then: the speed the AI can carry there (its limit, as line
	# progress) at least the car's - tol (the AI now below that, speeding up, is the time estimate's matter)
	for m in nn:
		if dd[m] > done: break
		if absf(sh[m]) > 0.05 and va[m] / fa[m] < vo[m] / fo[m] - tol: return INF
	return done

## Lateral t keeps PASS_MARGIN (+ the AI's tracking error towards each car, _xtra) to every car in the pass window and
## no faster car comes from behind there. The window: a TRAFFIC car up to s_end (line m); a RACER only when the AI (at
## vp) is alongside it within t_chk s (the depth of the gap against racers: until the AI is level with the car it passes
## + PASS_DEPTH_T), or it is beside / close already.
func _clear_of_all(ai: AiDriver, t: float, v: float, s_end: float, margin := PASS_MARGIN, vp := 0.0, t_chk := INF,
		err := true) -> bool:
	for o: Dictionary in obs:
		var near: bool = _off(o, t) < _hw + o.hw + margin + (_xtra(ai, o, _side(o, t)) if err else 0.0) - 0.01
		if not near: continue
		if o.d >= -(_hl + o.hl) - 2.0 and o.d <= s_end:
			if o.kind == Kind.TRAFFIC or o.d <= 0.0 or o.gap <= 1.25 * maxf(vp - o.v, 0.0) * t_chk + SIDE_LONG: return false
		# behind: closing on that side within 2 s
		if o.d < 0.0 and o.v > v and o.gap < 1.25 * (o.v - v) * 2.0 + SIDE_LONG: return false
	return true

## The pass window for car o ahead, line m from the car at the speeds now (_meet): [the meeting (the AI's front HIT_GAP
## short of its rear), the AI RETURN_GAP + RETURN_T x v past it (its rear that far ahead of the car's front)], at most
## PASS_WINDOW_MAX. A car alongside: the meeting is now.
func _pass_xs(ai: AiDriver, o: Dictionary) -> Vector2:
	var v := maxf(ai.car.v_long, 0.0)
	var xa := minf(_meet(ai, o), PASS_WINDOW_MAX)
	var past: float = o.d + _hl + o.hl + RETURN_GAP + RETURN_T * v + HIT_GAP - o.gap     # _meet's relative travel on
	var xb := minf(_meet(ai, o, past), PASS_WINDOW_MAX)
	return Vector2(xa, maxf(xb, xa))

## A pass path to hold lateral t on side s (+1: right) of the car, window xs (_pass_xs) at speed v, the reference at the
## car `now`: {s, t, fa / fb (fractional nodes: the hold from the meeting to past the car), lin (the fade-in's length
## before fa; 0: the path holds from the car on), need (the lateral budget its moves need to be done by the meeting),
## move (how far it leaves the line over the hold, on average, m), jump (its reference at the car - now, m)}; lout and
## dk come with _pass_build.
## The fade-in: the MOVE_ACCEL merge's length for the shift the meeting needs, ending there; shorter (from the car on)
## when the meeting is nearer. With the reference at the car already off the line towards that side (a pass re-planned,
## a lazy side) the path holds from the car on (no move back to the line and out again).
func _pass_new(ai: AiDriver, t: float, s: float, xs: Vector2, v: float, now: float) -> Dictionary:
	var pp := {s = s, t = t, fa = _f_ahead(ai, _f, xs.x), fb = _f_ahead(ai, _f, xs.y), lin = 0.0, lout = 0.0, dk = {}}
	var amp := absf(_pn(ai, pp, pp.fa).x)
	var line := _line_at(ai, _f) + ai.offset
	if xs.x >= PASS_REPLAN and s * (now - line) <= AiDriver.REJOIN_MIN: pp.lin = minf(_def_len(amp, v), xs.x)
	pp.jump = line + _pass_shift(ai, pp, _f).x - now
	var need := _accel_for(pp.jump, v, xs.x)
	if pp.lin > 0.0: need = maxf(need, _accel_for(amp, v, pp.lin))
	pp.need = need
	var sum := 0.0; var n := 0; var x := xs.x
	while true:
		sum += absf(_pn(ai, pp, _f_ahead(ai, _f, x)).x); n += 1
		if x >= xs.y: break
		x = minf(x + 6.0, xs.y)
	pp.move = sum / n
	return pp

## The pass path's fade-out (the MOVE_ACCEL merge's length for its shift at fb) and its curvature against the line per
## node (dk, as the defence path's: _shift_dk).
func _pass_build(ai: AiDriver, pp: Dictionary, v: float) -> Dictionary:
	if pp.is_empty(): return pp
	pp.lout = _def_len(absf(_pn(ai, pp, pp.fb).x), v)
	var cs := AiDriver.CURV_SMOOTH
	var i0 := int(floorf(_f)) - cs - 1
	var i1 := int(floorf(_f_ahead(ai, pp.fb, pp.lout))) + cs + 2
	pp.dk = _shift_dk(ai, i0, i1, func(j: int) -> float: return _pw(ai, pp, float(j)).x * _pn(ai, pp, float(j)).x)
	return pp

## The pass path's shift from the line + offset at fractional node f (see shift_at): w(f) x n(f), its slope, and the
## curvature difference from dk.
func _pass_shift(ai: AiDriver, pp: Dictionary, f: float) -> Vector3:
	var w := _pw(ai, pp, f)
	var n := _pn(ai, pp, f)
	var i := int(floorf(f)); var u := f - floorf(f)
	var dk: Dictionary = pp.dk
	var k := lerpf(float(dk.get(ai.road.node(i), 0.0)), float(dk.get(ai.road.node(i + 1), 0.0)), u)
	return Vector3(w.x * n.x, w.y * n.x + w.x * n.y, -k)

## How far the pass path is pushed off the line + offset at fractional node f before its window (w): [n (m, + = right),
## dn / d line length]: towards side s just as far as the held lateral t needs, u = s (t - line) when positive (a smooth
## max over PASS_SOFT where the line meets t: the path follows the line where that is far enough to the side already).
func _pn(ai: AiDriver, pp: Dictionary, f: float) -> Vector2:
	var u: float = pp.s * (pp.t - _line_at(ai, f) - ai.offset)
	var h := PASS_SOFT
	if u <= -h: return Vector2.ZERO
	var i := int(floorf(f)); var a := f - floorf(f)
	var d1 := lerpf(_line_slope(ai, i), _line_slope(ai, i + 1), a)
	var g := u; var g1 := 1.0
	if u < h: g = (u + h) * (u + h) / (4.0 * h); g1 = (u + h) / (2.0 * h)
	return Vector2(pp.s * g, -g1 * d1)

## The pass path's window at fractional node f: [w, dw/dx, d2w/dx2] (x line metres): the quintic fade-in over the lin m
## before fa (lin 0: 1 from the car on), 1 to fb, the quintic fade-out over lout m after it.
func _pw(ai: AiDriver, pp: Dictionary, f: float) -> Vector3:
	var xa := _dist(ai, pp.fa, f)
	var lin: float = pp.lin
	if xa < 0.0 and lin > 0.0:
		if xa <= -lin: return Vector3.ZERO
		var q := _q5((xa + lin) / lin)
		return Vector3(q.x, q.y / lin, q.z / (lin * lin))
	var xb := _dist(ai, pp.fb, f)
	if xb <= 0.0: return Vector3(1.0, 0.0, 0.0)
	var lout: float = pp.lout
	if xb >= lout: return Vector3.ZERO
	var p := _q5(xb / lout)
	return Vector3(1.0 - p.x, -p.y / lout, -p.z / (lout * lout))

## Per tick while a pass path runs: its window follows the estimate (_pass_xs) where that leaves the reference at the
## car unchanged: the meeting (the fade-in) while the car has not reached the fade-in, the hold's end while the car has
## not reached it. In the fade-in with the meeting nearer than planned (the AI faster, the car slower): the rest of the
## move becomes a merge to the path held from the car on (rc_jump with the budget that makes it by the meeting; _hurry
## and the evasion take it from there).
func _pass_refresh(ai: AiDriver) -> void:
	if _pp.is_empty(): return
	var o := _obs_of(plan_car)
	if o.is_empty(): return
	var v := ai.car.v_long
	var xs := _pass_xs(ai, o)
	var pp := _pp.duplicate()
	var moved := false; var conv := false
	var to_a := _dist(ai, _f, pp.fa)
	if pp.lin > 0.0 and to_a > 0.0:
		if to_a >= pp.lin and xs.x >= PASS_REPLAN:
			if absf(to_a - xs.x) > PASS_REPLAN:
				pp.fa = _f_ahead(ai, _f, xs.x)
				pp.lin = minf(_def_len(absf(_pn(ai, pp, pp.fa).x), v), xs.x)
				moved = true
		elif to_a > xs.x + PASS_REPLAN:
			pp.lin = 0.0; pp.fa = _f_ahead(ai, _f, xs.x); conv = true
	if _dist(ai, _f, pp.fb) > 0.0:
		var xb := maxf(xs.y, _dist(ai, _f, pp.fa))
		if xb > 0.0 and absf(_dist(ai, _f, pp.fb) - xb) > PASS_REPLAN:
			pp.fb = _f_ahead(ai, _f, xb); moved = true
	if not moved and not conv: return
	var old := shift_at(ai, _f)
	_pp = _pass_build(ai, pp, v)
	if not conv: return
	var nw := shift_at(ai, _f)
	var acc := clampf(_accel_for(old.x - nw.x, v, xs.x), MOVE_ACCEL, _grip_accel(ai, v, xs.x))
	ai.rc_jump(_f, old.x - nw.x, old.y - nw.y, acc)
	_move_accel = acc

## The next corner from fractional node f within `look` m: {start (node, unwrapped), start_d (m from f), dir (+1 =
## left turn), len (m), apex (node, unwrapped), vmin (profile minimum)}; {} if none.
func _next_corner(ai: AiDriver, f: float, look: float) -> Dictionary:
	var r := ai.road
	var i := int(floorf(f)) + 1
	var s := ai._line_dist(float(i)) - ai._line_dist(f)
	if r.closed: s = fposmod(s, ai.cum[r.count - 1] + ai.slen[r.count - 1])
	while s <= look:
		if not r.closed and i >= r.count - 2: return {}
		var n := r.node(i)
		if absf(ai.curv[n]) >= CORNER_K:
			var dir := signf(ai.curv[n])
			var apex := i; var km := 0.0; var vmin := INF; var len := 0.0; var j := i
			while true:
				var m := r.node(j)
				if signf(ai.curv[m]) != dir or absf(ai.curv[m]) < CORNER_K * 0.5: break
				if absf(ai.curv[m]) > km: km = absf(ai.curv[m]); apex = j
				vmin = minf(vmin, ai.vmax[m]); len += ai.slen[m]; j += 1
				if (not r.closed and j >= r.count - 1) or j - i > r.count: break
			return {start = i, start_d = s, dir = dir, len = len, apex = apex, vmin = vmin, end = j}
		s += ai.slen[n]; i += 1
	return {}

## Defending (see the class description).
func _try_defend(ai: AiDriver, b: Dictionary) -> void:
	if not defend or _ticks < _def_retry: return
	var v := ai.car.v_long
	var att := {}
	for o: Dictionary in obs:
		if o.d >= 0.0 or o.gap > DEF_RANGE or o.gap < DEF_NEAR: continue
		if o.v - v < DEF_DV and (o.gap > DEF_GAP_T * v or o.v < v - DEF_DV): continue   # faster, or close and as fast
		if att.is_empty() or o.gap < att.gap: att = o
	if att.is_empty(): return
	var cn := _next_corner(ai, _f, DEF_LOOK)
	if cn.is_empty(): return
	# one decision per corner: a corner that starts before the end of the last one decided on is its rest (_next_corner
	# from inside a corner returns the part ahead with a new start: until 2026-12-08 the AI re-committed there every tick)
	if not is_nan(_def_end) and _dist(ai, float(cn.start), _def_end) > 0.0: return
	var n0 := ai.road.node(int(floorf(_f)))
	if int(cn.start) == int(floorf(_f)) + 1 and signf(ai.curv[n0]) == cn.dir and absf(ai.curv[n0]) >= CORNER_K * 0.5:
		_def_end = float(cn.end); return                                 # the car is in it already: too late
	var a := maxf(ai.strength * ai.brake_decel(v) * 0.9, 2.0)
	var d_brake: float = 1.25 * maxf(v * v - cn.vmin * cn.vmin, 0.0) / (2.0 * a)
	var before: float = cn.start_d - d_brake
	if before < 0.0 or before > DEF_EARLY: return                      # in the braking zone already, or still early
	var inside := -signf(cn.dir)                                         # left turn: the inside is the left (-)
	var key := int(cn.apex)
	var ctx := _def_ctx(ai, cn, inside, v)
	# the line on the inside already all the way (no room for DEF_MIN beside it): nothing to close
	if ctx.top < DEF_MIN:
		_def_end = float(cn.end); def_corners[key] = "inside"; return
	_def_retry = _ticks + REPLAN_TICKS                                   # declined below (cost, safety): retried later
	# never in front of an attacker that already has its nose on the inside (close and more than half a car inside)
	if att.gap < DEF_NOSE and inside * (att.lat - _my_lat) > _hw: def_corners[key] = "nose"; return
	# the grip budget: the normal one for an attacker about as fast, up to DEF_GRIP_MAX for one closing fast
	var dv: float = att.v - v
	var s0 := ai.strength_eff()
	var allow := lerpf(s0, maxf(DEF_GRIP_MAX, s0), clampf((dv - DEF_FREE_DV) / DEF_GRIP_DV, 0.0, 1.0))
	var ref := _def_ref(ai, v, ctx.xmax + 6.0)
	# the largest offset that stays within it: from the largest the room allows down in DEF_STEP steps; for each the
	# fade-out as late as the room allows, the shortest first (the door closed longest), longer ones gentler
	var best := {}
	var d: float = ctx.top
	while d >= DEF_MIN - 1e-4 and best.is_empty():
		for mult: float in DEF_OUT:
			var x3max := INF
			while best.is_empty():
				var pd := _def_fit(ai, ctx, d, mult, x3max)
				if pd.is_empty() or not _def_in_bounds(ai, pd, b): break
				var cost := _def_use(ai, pd.dk, ref)
				if cost <= allow + DEF_GRIP_TOL:
					best = pd; best.cost = cost
				x3max = pd.x3 - DEF_BACK
			if not best.is_empty(): break
		d = ceilf(d / DEF_STEP - 1.0 - 1e-4) * DEF_STEP                  # the next lower step
	if best.is_empty(): def_corners[key] = "cost"; return
	# never across the nose of the attacker: when it is towards the inside (by DEF_SIDE or more) and reaches into the
	# strip the offset moves the AI into, the fade-in must be done before it closes to DEF_NEAR. A car straight behind
	# in the AI's lane only follows it.
	var e0 := _my_lat + inside * _hw; var e1: float = e0 + inside * best.d
	if inside * (att.lat - _my_lat) > DEF_SIDE and att.lat + att.hw > minf(e0, e1) and att.lat - att.hw < maxf(e0, e1):
		var tm: float = best.x1 / maxf(absf(v), AiDriver.REJOIN_V_MIN)
		if att.gap - DEF_NEAR < CarModel.POS_SCALE * maxf(dv, 0.0) * tm: def_corners[key] = "nose"; return
	# the door the path really closes: how far it takes the AI inside of where it would drive without it (the line, or
	# a lazy side or a merge still running towards the inside). Under DEF_MIN (2026-12-08: "0.00 m" defences reported)
	# it closes nothing: no move, not counted, checked again after REPLAN_TICKS
	var door := -INF
	var xd := 0.0
	while xd <= best.x3:
		var fx := _f_ahead(ai, _f, xd)
		door = maxf(door, inside * (_line_at(ai, fx) + ai.offset + _def_shift(ai, best, fx).x - _plan_lat(ai, fx)))
		xd += 3.0
	if door < DEF_MIN - 0.01: def_corners[key] = "closed"; return
	_dp = best
	var pe := _f_ahead(ai, _f, best.x3)
	_def_end = float(cn.end) if _dist(ai, pe, float(cn.end)) >= 0.0 else pe   # at most one move per corner
	def_cost = best.cost; def_allow = allow; def_d = best.d; def_corners[key] = "%.2f m" % best.d
	# the path starts on the line at the car (w = 0, no slope): no jump; a lazy side is merged back by the rejoin
	_set_plan(ai, Plan.DEFEND, _line_at(ai, _f) + ai.offset, att.car, MOVE_ACCEL)
	plan_end = pe
	defends += 1

## The defence's fade length (m) for offset d at speed v: the merge's at MOVE_ACCEL (AiDriver._capture's formula).
static func _def_len(d: float, v: float) -> float:
	var vv := maxf(absf(v), AiDriver.REJOIN_V_MIN)
	return clampf(vv * sqrt(AiDriver.REJOIN_K * d / MOVE_ACCEL), AiDriver.REJOIN_LEN_MIN, AiDriver.REJOIN_LEN_MAX)

## The room for a defence of corner cn (inside s): per node from the car on (to the apex + the longest fade-out of
## the largest offset) its line metres x and how far the line (+ offset) may move to the inside there (r: to the usable
## range's inside edge); top: the largest offset the room up to the apex allows (DEF_INSET kept).
func _def_ctx(ai: AiDriver, cn: Dictionary, s: float, v: float) -> Dictionary:
	var r := ai.road
	var xa := maxf(_dist(ai, _f, float(cn.apex)), 0.0)
	var xs := PackedFloat32Array(); var rs := PackedFloat32Array()
	var top := -INF; var xmax := xa; var ext := false
	var i := int(floorf(_f)) + 1
	var x := _dist(ai, _f, float(i))
	while x <= xmax:
		if not r.closed and i >= r.count - 1: break
		var n := r.node(i)
		var edge := ai.lat_hi[n] if s > 0.0 else ai.lat_lo[n]
		xs.append(x); rs.append(s * (edge - ai.line_off[n] - ai.offset))
		if x <= xa: top = maxf(top, rs[rs.size() - 1] - DEF_INSET)
		x += ai.slen[n]; i += 1
		if not ext and x > xa:
			ext = true; xmax = xa + float(DEF_OUT.back()) * _def_len(maxf(top, DEF_MIN), v)
	return {s = s, v = v, xa = xa, xmax = xmax, top = top, xs = xs, rs = rs}

## A defence path with offset d: fade-in over the MOVE_ACCEL length from the car, the fade-out `mult` x as long, as
## late as the room allows (ending at x3max at the latest; starting at the apex at the latest): (d + DEF_INSET) x w(x)
## never past the room. {} if none.
func _def_fit(ai: AiDriver, ctx: Dictionary, d: float, mult: float, x3max := INF) -> Dictionary:
	var xs: PackedFloat32Array = ctx.xs; var rs: PackedFloat32Array = ctx.rs
	var x1 := _def_len(d, ctx.v); var lo := x1 * mult
	var need := d + DEF_INSET
	# the fade-in (the same for every place of the fade-out)
	for k in xs.size():
		if xs[k] >= x1: break
		if need * _dw(xs[k], x1, INF, INF).x > maxf(rs[k], 0.0) + 1e-3: return {}
	var x3: float = minf(ctx.xa + lo, x3max)
	while x3 - lo >= x1 - 1e-3:
		var x2 := x3 - lo
		var bad := -1.0
		# from the fade-out's end back (it meets the line's approach to the inside there) to the fade-in's end
		for k in range(xs.size() - 1, -1, -1):
			if xs[k] >= x3: continue
			if xs[k] < x1: break
			if need * _dw(xs[k], x1, x2, x3).x > maxf(rs[k], 0.0) + 1e-3: bad = xs[k]; break
		if bad < 0.0: return _def_build(ai, ctx, d, x1, x2, x3)
		# held at the full offset there: the fade-out must start before that place
		x3 = minf(x3 - 3.0, bad + lo - 0.01) if bad <= x2 else x3 - 3.0
	return {}

## The defence path's data (_dp): the fade and its curvature against the line per node (dk), computed like the line's
## (AiDriver._set_line: three points, averaged over +- CURV_SMOOTH nodes), the shifted points against the line's own.
func _def_build(ai: AiDriver, ctx: Dictionary, d: float, x1: float, x2: float, x3: float) -> Dictionary:
	var cs := AiDriver.CURV_SMOOTH
	var sd: float = ctx.s * d
	var i0 := int(floorf(_f)) - cs - 1
	var i1 := int(floorf(_f_ahead(ai, _f, x3))) + cs + 2
	var f0 := _f
	var dk := _shift_dk(ai, i0, i1, func(j: int) -> float: return sd * _dw(_dist(ai, f0, float(j)), x1, x2, x3).x)
	return {f0 = _f, s = ctx.s, d = d, x1 = x1, x2 = x2, x3 = x3, dk = dk}

## The curvature (1/m, + = left) of the line + offset shifted by shift(j) m (a Callable of the node, unwrapped) against the
## line's own, per node from i0 to i1 (the ends CURV_SMOOTH + 1 nodes short), computed like the line's (AiDriver._set_line:
## three points, averaged over +- CURV_SMOOTH nodes): node -> difference, only where it is not 0.
func _shift_dk(ai: AiDriver, i0: int, i1: int, shift: Callable) -> Dictionary:
	var r := ai.road
	var cs := AiDriver.CURV_SMOOTH
	var p0 := PackedVector2Array(); var p1 := PackedVector2Array()
	for j in range(i0, i1 + 1):
		var n := r.node(j); var h := r.heading[n]
		var c := Vector2(r.pos[n].x, r.pos[n].z); var nv := Vector2(-cos(h), sin(h))
		var l0 := ai.line_off[n] + ai.offset
		p0.append(c + nv * l0)
		p1.append(c + nv * (l0 + float(shift.call(j))))
	var raw := PackedFloat32Array(); raw.resize(p0.size())
	for k in range(1, p0.size() - 1):
		var j := i0 + k
		if not r.closed and (j < 1 or j >= r.count - 1): continue
		raw[k] = _k3(p1[k - 1], p1[k], p1[k + 1]) - _k3(p0[k - 1], p0[k], p0[k + 1])
	var dk := {}
	for k in range(1 + cs, p0.size() - 1 - cs):
		var sm := 0.0; var w := 0.0
		for m in range(k - cs, k + cs + 1):
			var j := i0 + m
			if not r.closed and (j < 0 or j >= r.count): continue
			sm += raw[m]; w += 1.0
		if w > 0.0 and absf(sm) > 0.0: dk[r.node(i0 + k)] = sm / w
	return dk

## Curvature (1/m, + = left) through three points (as AiDriver._set_line's raw curvature).
static func _k3(a: Vector2, p: Vector2, b: Vector2) -> float:
	var da := wrapf(atan2(b.x - p.x, b.y - p.y) - atan2(p.x - a.x, p.y - a.y), -PI, PI)
	return da / maxf(((p - a).length() + (b - p).length()) * 0.5, 0.1)

## The defence's fade at line metres x from its start: [w, dw/dx, d2w/dx2] (0 before the start and after x3).
static func _dw(x: float, x1: float, x2: float, x3: float) -> Vector3:
	if x <= 0.0 or x >= x3: return Vector3.ZERO
	if x < x1:
		var q := _q5(x / x1)
		return Vector3(q.x, q.y / x1, q.z / (x1 * x1))
	if x <= x2: return Vector3(1.0, 0.0, 0.0)
	var l := x3 - x2
	var p := _q5((x - x2) / l)
	return Vector3(1.0 - p.x, -p.y / l, -p.z / (l * l))

## 10 t^3 - 15 t^4 + 6 t^5 and its first two derivatives (the rejoin's quintic).
static func _q5(t: float) -> Vector3:
	t = clampf(t, 0.0, 1.0)
	var t2 := t * t
	return Vector3(t2 * t * (10.0 - 15.0 * t + 6.0 * t2), 30.0 * t2 * (1.0 - t) * (1.0 - t), 60.0 * t * (1.0 - t) * (1.0 - 2.0 * t))

## The defence path's shift from the line + offset at fractional node f (see shift_at).
func _def_shift(ai: AiDriver, dp: Dictionary, f: float) -> Vector3:
	if dp.is_empty(): return Vector3.ZERO
	var w := _dw(_dist(ai, dp.f0, f), dp.x1, dp.x2, dp.x3)
	var i := int(floorf(f)); var u := f - floorf(f)
	var dk: Dictionary = dp.dk
	var k := lerpf(float(dk.get(ai.road.node(i), 0.0)), float(dk.get(ai.road.node(i + 1), 0.0)), u)
	var a: float = dp.s * dp.d
	return Vector3(a * w.x, a * w.y, -k)

## The defence path keeps the alongside limits (b) over the next 60 m.
func _def_in_bounds(ai: AiDriver, dp: Dictionary, b: Dictionary) -> bool:
	if b.lo == -INF and b.hi == INF: return true
	var x := 0.0
	while x <= 60.0:
		var f := _f_ahead(ai, _f, x)
		var t := _line_at(ai, f) + ai.offset + _def_shift(ai, dp, f).x
		if t < b.lo or t > b.hi: return false
		x += 6.0
	return true

## The stretch a defence is checked over (the car's place, then the nodes up to `end` m ahead): {i: nodes (unwrapped),
## d: m along the line from the car, vr: the speed the racing line gives the AI there:
## its profile, at most what it reaches from v at full throttle (as AiDriver._lazy_need: a(v) = a0 (1 - v^2 / vtop^2),
## a0 from the calibrated time to PERF_V)}.
func _def_ref(ai: AiDriver, v: float, end: float) -> Dictionary:
	var vt := float(ai.cal.vtop)
	if ai.rubber and ai.rb_k > 0.0 and ai.vtop_hi > 0.0: vt = lerpf(vt, ai.vtop_hi, ai.rb_k)
	var x := minf(AiDriver.PERF_V / float(ai.cal.vtop), 0.99)
	var a0 := float(ai.cal.vtop) * 0.5 * log((1.0 + x) / (1.0 - x)) / maxf(float(ai.cal.get("t_acc", 10.0)), 1.0) \
		* ai.car.power_scale
	var ii := PackedInt32Array([-1]); var dd := PackedFloat32Array([0.0])
	var vr := PackedFloat32Array([minf(maxf(v, 0.0), ai.profile_at(_f))])
	var vp2 := maxf(v, 0.0) * maxf(v, 0.0)
	var i := int(floorf(_f)) + 1
	var d := ai._line_dist(float(i)) - ai._line_dist(_f)
	if ai.road.closed: d = fposmod(d, ai.cum[ai.road.count - 1] + ai.slen[ai.road.count - 1])
	var dl := 0.0
	while d <= end:
		if not ai.road.closed and i >= ai.road.count - 1: break
		vp2 += 2.0 * a0 * maxf(1.0 - vp2 / (vt * vt), 0.0) * (d - dl) / CarModel.POS_SCALE
		var p := ai.profile_at(float(i))
		vp2 = minf(vp2, p * p)
		ii.append(i); dd.append(d); vr.append(sqrt(vp2))
		dl = d; d += ai.slen[ai.road.node(i)]; i += 1
	return {i = ii, d = dd, vr = vr}

## The grip share a defence path needs (the largest over the stretch, _def_ref), at the speed the line gives the car
## there (no lifting, no braking for the path): where the path (the line's curvature + dk) is tighter than the line,
## laterally |k| v^2 / (lat(v) + c v) (as v_for_curv), and where the line's profile brakes (the deceleration between two
## nodes, plus a downhill's g sin), that deceleration / (brake(v) x sqrt(1 - u^2)), u = |k| v^2 / lat(v) (as the
## backward pass). The rubber band's grip (grip_eff) scales both limits. Compared with a share of the calibrated limits
## (strength for the normal budget).
func _def_use(ai: AiDriver, dk: Dictionary, ref: Dictionary) -> float:
	var ii: PackedInt32Array = ref.i; var dd: PackedFloat32Array = ref.d; var vr: PackedFloat32Array = ref.vr
	var g := ai.grip_eff()
	var use := 0.0
	for m in range(1, ii.size()):
		var n := ai.road.node(ii[m])
		var kt: float = ai.curv[n] + float(dk.get(n, 0.0))
		if absf(kt) <= absf(ai.curv[n]) + 2e-4: continue
		var vn := vr[m]
		var lat := ai.lat_limit(vn) * g
		var q := absf(kt) * vn * vn
		use = maxf(use, q / maxf(lat + ai.grip_c(ii[m]) * vn, 1.0))
		# braking towards the next node (the profile's deceleration there; none in the air), as the backward pass: the
		# next node's speed, this node's curvature
		if m + 1 < ii.size() and vr[m + 1] < vn and not (ai.air.size() == ai.road.count and ai.air[n] != 0):
			var v1 := vr[m + 1]
			var a := (vn * vn - v1 * v1) * CarModel.POS_SCALE / (2.0 * maxf(dd[m + 1] - dd[m], 0.1))
			var sl := ai.road.slope[n]
			if sl < 0.0: a += CarModel.G * sin(-sl)
			var u := absf(kt) * v1 * v1 / maxf(ai.lat_limit(v1) * g, 1.0)
			use = maxf(use, a / maxf(ai.brake_decel(v1) * g * sqrt(maxf(1.0 - u * u, 0.1)), 1.0))
	return use

## Following: the nearest car ahead in the planned corridor caps the speed (see the class description).
func _follow(ai: AiDriver, v: float) -> void:
	var bl := _blocker(ai)
	if bl.is_empty(): return
	if plan == Plan.PASS and bl.car == plan_car and _ev.x > 0.0:
		# evading it (_hurry): only the braking the move needs, not following; another car in the way is still followed
		# (2026-12-08: crossing behind the player's neighbour while evading the player, the AI hit it; case e as it was)
		if _ev.y > 0.0: _set_cap(v - _ev.z, _ev.y, "evade")
		bl = _blocker(ai, plan_car)
		if bl.is_empty(): return
	# the leader's speed as the gap sees it: v less the closing measured from the gap's change since the last tick
	# (filtered, FOLLOW_VF); along the road it differs from its own speed in a corner (another radius) and by the
	# heading, and a creep of 0.1 m/s closed a 1 m margin in 10 s
	# and its braking (m/s^2, >= 0) from its own speed's change, filtered the same
	var vo: float = bl.v
	if _fl_car == bl.car and _fl_tick == _ticks - 1:
		var vg: float = v - (_fl_gap - bl.gap) * CarModel.TICK / CarModel.POS_SCALE
		_fl_vo = lerpf(_fl_vo, vg, FOLLOW_VF)
		_fl_dl = lerpf(_fl_dl, maxf((_fl_v - bl.v) * CarModel.TICK, 0.0), FOLLOW_VF)
		vo = _fl_vo
	else:
		_fl_vo = vo; _fl_dl = 0.0
	_fl_car = bl.car; _fl_gap = bl.gap; _fl_tick = _ticks; _fl_v = bl.v
	vo = maxf(vo, 0.0)
	var a := maxf(FOLLOW_BRAKE * ai.strength * ai.brake_decel(maxf(v, 1.0)), 1.0)
	var dl := minf(_fl_dl, a - 1.0)                                    # the leader's braking the AI's planned one must beat
	# the gap was seen before the AI's own move of this tick (1.25 x v / TICK; the cars ahead have already moved)
	var gap: float = bl.gap - CarModel.POS_SCALE * maxf(v, 0.0) / CarModel.TICK
	var room: float = maxf(gap - FOLLOW_GAP, 0.0)
	# the largest closing speed w that is stopped within the room (positions advance 1.25 x v) while the leader keeps
	# braking at dl: FOLLOW_REACT s at w (growing by dl), then the planned braking a against it (a - dl);
	# at or below the leader's speed + w no collision threatens: no braking, whatever the gap
	var ar := a - dl; var tr := FOLLOW_REACT
	var w := sqrt(ar * (tr * tr * (dl + ar) + 2.0 * room / CarModel.POS_SCALE)) - tr * (dl + ar)
	var c := vo + w - FOLLOW_IN * maxf(FOLLOW_GAP - gap, 0.0)
	# a car pulling away (faster than the AI) is no threat even inside the margin: hold the speed, never slow down;
	# only with the bumpers overlapping (a car cutting across the AI's nose) the AI drops back
	if vo >= v and gap > 0.0: c = maxf(c, v)
	if c < v + HELD_DV:
		_held_car = bl.car; _held_tick = _ticks
		if c < _own(ai, v) - HELD_DV: _hu_car = bl.car; _hu_tick = _ticks     # held up below its own target (_held_up)
	var dec := 0.0
	if v > vo and v >= c - 0.5:
		dec = minf(CarModel.POS_SCALE * (v - vo) * (v - vo) / (2.0 * maxf(room, 0.5)), 12.0)
	var sq_brk := cap_brake if cap_brake < INF else 0.0               # the squeeze's lift / impulse set before
	_set_cap(c, dec, "follow %.1f m" % gap)
	# a car cutting in (beside the AI, moving across towards it faster than CUT_VLAT, or squeezing it against the verge)
	# with no closing to stop (by less than CLOSE_MIN; the cap below its speed only by FOLLOW_IN): opening the margin
	# again is a lift, not the brake (owner 2026-12-08: behind a car alongside lift, no hard braking; scenario m was
	# braked with the full pedal, 2 m/s lost). A car in the AI's lane that it crept into keeps the brake (scenario c).
	var s := 1.0 if bl.lat > _my_lat else -1.0
	var cutting: bool = absf(_my_lat - bl.lat) >= _hw + bl.hw or -s * bl.vlat > CUT_VLAT or _sq_cars.has(bl.car)
	if why.begins_with("follow") and cutting and v - vo < CLOSE_MIN: cap_brake = sq_brk

## A plan's path off the racing line: its curve limits with a braking run-up (see the class description).
func _path_cap(ai: AiDriver, v: float) -> void:
	# a defence never costs speed by the pedals (owner 2026-12-08): its path is chosen to be driveable at the line's speed
	if plan == Plan.NONE or plan == Plan.DEFEND: return
	var a := maxf(0.8 * ai.strength * ai.brake_decel(maxf(v, 1.0)), 2.0)
	var horizon := minf(CarModel.POS_SCALE * v * v / (2.0 * a) + 20.0, 300.0)
	var i := int(floorf(_f)) + 1
	var d := ai._line_dist(float(i)) - ai._line_dist(_f)
	if ai.road.closed: d = fposmod(d, ai.cum[ai.road.count - 1] + ai.slen[ai.road.count - 1])
	var best := INF; var bdec := 0.0
	while d <= horizon:
		if not ai.road.closed and i >= ai.road.count - 1: break
		var n := ai.road.node(i)
		# a pass path: the line's curvature + the path's own against it (none where it follows the line); else the constant
		# lateral's
		var kt: float = ai.curv[n] + float(_pp.dk.get(n, 0.0)) if plan == Plan.PASS and not _pp.is_empty() else k_lat(ai, i, plan_t)
		if absf(kt) > absf(ai.curv[n]) + 2e-4:
			var vc := ai.v_for_curv(kt, n)
			var allow := sqrt(vc * vc + 2.0 * a * d / CarModel.POS_SCALE)
			if allow < best:
				best = allow
				bdec = CarModel.POS_SCALE * maxf(v * v - vc * vc, 0.0) / (2.0 * maxf(d, 1.0)) if v >= allow - 0.5 else 0.0
		d += ai.slen[n]; i += 1
	if best < INF: _set_cap(best, bdec, "path")

func _set_cap(c: float, dec: float, what: String) -> void:
	if c < cap:
		cap = c; cap_dec = dec; why = what; cap_brake = INF

## Horn check (0x79d0a), every HORN_CHECK ticks: see the class description.
func _horn(v: float) -> void:
	if _burst0 >= 0 and (_ticks - _burst0 >= roundi(HORN_BURST * CarModel.TICK) \
			or _ticks - _burst_last >= roundi(HORN_END * CarModel.TICK)):
		honk_ticks = 0; _burst0 = -1                     # the series is over: cut the honk, cool down
		_horn_cool = _ticks + roundi(HORN_COOLDOWN * CarModel.TICK)
	if _ticks < _horn_cool or _ticks % HORN_CHECK != 0 or honk_ticks > 0: return
	for o: Dictionary in obs:
		if not players.has(o.car): continue
		var g := int(floorf(o.f)) - int(floorf(_f))
		var tr: TrackRoad = o.car.track
		@warning_ignore("integer_division")
		if tr.closed and absi(g) > tr.count / 2: g -= signi(g) * tr.count
		if g < 1 or absf(o.lat - _my_lat) >= _hw + o.hw: continue
		if absf(v) > HORN_V_PER_NODE * g:
			honk_ticks = HORN_LEN + rng.randi_range(0, HORN_RAND - 1)
			honks += 1
			if _burst0 < 0: _burst0 = _ticks
			_burst_last = _ticks
			return

## Starts, changes or ends (kind NONE) the plan; the jump of the reference at the car goes to the driver's rejoin.
## `path`: a PASS's path (_pass_build); {} = a constant lateral (the alongside rule's or a hold).
func _set_plan(ai: AiDriver, kind: Plan, t: float, c: CarModel, accel: float, path := {}) -> void:
	var old := ai.base_shift(_f)
	var was := ai._ref_base(_f) if plan != Plan.NONE else NAN      # the plan's lateral at the car
	plan = kind; plan_t = t; plan_car = c
	_pp = path if kind == Plan.PASS else {}
	# the lazy line (AiDriver "Lazy line") gives way to a plan; a plan that ends keeps its side where the stretch allows
	if kind != Plan.NONE: ai.lz_on = false
	elif not is_nan(was): ai.lazy_resume(_f, was)
	var nw := ai.base_shift(_f)
	ai.rc_jump(_f, old.x - nw.x, old.y - nw.y, accel)
	moves += 1

## One line for main.gd's debug text (F3).
func text() -> String:
	return "Opponent racecraft: %s%s   cap %s%s   defend %s   passes %d  defends %d  moves %d  honks %d%s" % [
		PLAN_NAMES[plan], ((" %+.1f m" % plan_t) + ((" (offset %.2f m)" % def_d) if plan == Plan.DEFEND else "")) \
			if plan != Plan.NONE else "",
		("%.0f m/s" % cap) if cap < INF else "-", (" (%s)" % why) if why != "" else "",
		"on" if defend else "off", passes, defends, moves, honks, "   HONK" if honking else ""]
