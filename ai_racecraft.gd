## AI racecraft (Reloaded's own; docs/AI_DRIVER.md "Racecraft"): makes an AiDriver aware of the other cars on its road.
## Generic over a list of cars (`others`: the player, other opponents, later traffic and police); the horn reacts to
## `players` only (as the game's, toolkit docs/EXE.md "Opponent AI": horn 0x79d0a). Nothing here runs while `others` is
## empty, so an AI driving alone is untouched.
##
## Per tick, before the driver's inputs (AiDriver.tick -> update()):
## - Perception: every other car within LOOK_BEHIND ... LOOK_AHEAD along the AI's line (circuits wrap): distance along
##   the line (centre to centre, + = ahead; both places from TrackRoad.along_f, continuous across the node crossings of
##   a car beside the centre line, unlike node_f), lateral place (m right of the node line), speed along the road, half
##   width across and half length along the road (the crash box turned by its heading), bumper gap, and for a car ahead
##   its lateral place where the AI will reach it (`lp`: its lateral speed (from the change of its lateral place since the
##   last tick; the velocity across the node line spiked at node crossings) for the time to the meeting, at most
##   PREDICT_T and PREDICT_MAX m; a car on the racing line swings across the road) and the stretch it can be in then
##   (lo ... hi: from where it stops if it ends its move now, as hard as LAT_STOP, to lp). Gaps are beside that stretch.
## - Not at the start (hold, launching), crashed or in the air: no perception, no moves, no cap. A plan running then ends
##   (_set_plan), except over a hop of fewer than AiDriver.REJOIN_AIR_TICKS ticks: it stays, frozen (update()).
## - A plan is a lateral target `plan_t` in road coordinates (m right of the node line, constant over the plan; a
##   pass: see Passing): while it runs the driver's reference is that lateral instead of the racing line
##   (shift_at(): the shift from the line to it, with its slope and the curvature difference for the pursuit and the
##   feed-forward). Every change of the plan
##   (start, new target, end) hands the jump at the car to the driver's rejoin, which merges smoothly within the lateral
##   budget MOVE_ACCEL (AiDriver.rc_jump, the same quintic merge as a change of `offset`; a pass as hard as it must be
##   to be done before the car is reached, up to MOVE_GRIP of the grip the line's curve leaves). A target relative to the road
##   instead of the scalar `offset` relative to the racing line, because the racing line swings across the whole road
##   on the straights (AL1: 7 m within 500 m): a constant offset from it would not hold a place beside a car.
##   Kinds: PASS (the racing line pushed beside the car ahead only as far as PASS_MARGIN needs, faded in by the meeting
##   place and out after RETURN_GAP + RETURN_T x v past it: not a constant lateral, see _pass_new), SIDE (keep clear of
##   a car alongside; a car being passed gets a pass path instead, _pass_beside), DEFEND (the racing line, but never
##   further from the defended side than plan_t: see Defending), PUSH (a blocked road's stage 3: see Blocked road). PASS gives shift_at the shift, its slope and the
##   curvature difference from the shifted points (_shift_dk); _path_cap uses that curvature.
## - Alongside (any car beside us whose bumpers overlap ours within SIDE_LONG; a car in the same lane is followed or
##   passed, not alongside; a car behind only once its front reaches our CENTRE: owner's rule 1, 2026-12-09, the car
##   ahead owns its line, _owns; before that car the AI keeps its line, no limit, no prediction of its move, a contact
##   is the other car's business): the reference ahead must keep SIDE_MARGIN to it on
##   the side we are on; if the plan (or the line) would come closer, the target is set to the nearest lateral that
##   keeps it (only ever away from that car). With no room left (squeezed against the verge) the owner's rules
##   (2026-12-08): hold the edge of the tarmac, never the gravel. The AI ahead (its front bumper ahead of the other
##   car's centre): on the throttle, no cap, the contact is accepted. Behind: lift (SQUEEZE_LIFT_DV, no brake); a
##   minimal brake impulse (SQUEEZE_BRAKE, SQUEEZE_BRAKE_TICKS) only for a strong squeeze (LIGHT_VLAT, LIGHT_DV,
##   CONTACT_LIGHT_J) or when the lift has not cleared it (SQUEEZE_LIFT_TICKS); one squeeze costs at most SQUEEZE_LOSS.
##   An alongside plan that ended with its car ahead (no overlap) and pulling away: that car is not alongside again for
##   SIDE_REARM_T while it stays ahead and faster (its lateral speed towards the AI crossing LIGHT_VLAT back and forth
##   flipped the plan every few ticks, owner's log 2026-12-09); a car whose bumpers overlap again is alongside (rule 3).
## - Tuck-in (owner 2026-12-09, speed has priority; _tuck_check / _tuck_step): really alongside one car (rule 3) whose
##   place the AI's line needs in a corner ahead, where the side path would go more than TUCK_OFF off the line and cost
##   more than TUCK_DV of the speed the AI would really do there, and the AI does not win the place by rule 1 before that:
##   flat out beside it until the last moment, then a minimal brake (TUCK_BRAKE) to drop in TUCK_GAP behind it, and follow
##   on the line; not when that no longer fits (the side path then). Never for a car alongside on a straight.
## - In the way (_blocker): the nearest car ahead that the planned path runs into: the path (the running merge
##   included) where the AI will be when it reaches that car at the speeds now (bumper gap x v / closing speed, closing
##   at least CLOSE_MIN; from HIT_GAP bumper gap on, the AI speeding up by MEET_ACCEL while below its profile) and while
##   alongside it (at most OVERLAP_MAX m), against `lp`, closer than both half widths + CORRIDOR_MARGIN. A pass merge
##   that is done by then is a way out, not an obstacle. A car close ahead (SIDE_LONG) that the AI is not closing on and
##   that does not move across towards it faster than BESIDE_VLAT: its place now, PASS_TOL between the sides (beside it
##   the alongside rule keeps the margin; the AI may speed up beside it).
## - Passing: the car in the way, slower by PASS_DV than the AI's own profile there AND slower than the AI itself by
##   PASS_CLOSE_DV (it is really closing; or the AI is held back behind it by the follow cap: then its profile counts),
##   within reach (PASS_TRIGGER_T /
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
##   a car 100 m ahead). The plan ends as soon as the AI is ahead of the car by owner's rule 1 (its front OWN_HYST behind
##   the AI's centre; until 2026-12-09 only RETURN_GAP + RETURN_T x v past it) and the AI takes its line back at once
##   (while the car still overlaps its rear: the line, DEF_ROOM to the car's place, _pass_out; no defence against it at
##   once, _def_lock). It is aborted (2026-12-09, speed first: no manoeuvre that costs speed without gaining a place)
##   when the car is no longer slower (by 0.5 PASS_DV; a pass started held up: HELD_DV), pulls away (faster than the AI
##   by PULL_DV, not alongside), the room ahead runs out before alongside, or the AI, out to its side, gained less than
##   HELD_DV over PASS_GAIN_T and is not faster by HELD_DV now; then REPLAN_TICKS before the next pass, PASS_COOL_T
##   before the next pass of that car, and after that only a really closing one while it stays near (_strict, also for a
##   car that has just passed the AI; _pass_mode); not once the AI has a reserve against it (_reserve: kept below its own
##   target by the follow cap behind it PASS_RESERVE_T, its own target PASS_RESERVE_DV above the car's speed, the car not speeding up by PASS_RESERVE_A; a
##   car that passed the AI only from PASS_BACK_T after it got past, its speeding up measured from PASS_RESERVE_T before
##   then). A running pass changes sides at most PASS_SWITCH_MAX times and never across the car
##   while out beside it; re-targeted outwards on its own side it goes PASS_CHASE_STEP beyond the need, and after
##   PASS_CHASE_N such moves (each >= PASS_TOL) the next gives it up as a chase (2026-12-09, logs A / B). A new pass that is not forced (not held up, not a slow car, not a
##   blocked road) is not started on a path that needs an evasion to be merged to in time. At the car the pass becomes
##   a path beside it (_beside_build: the margin beside where it will be, rebuilt every tick without a new plan).
## - Margin rule (owner 2026-12-08): PASS_MARGIN / CORRIDOR_MARGIN are the nominal clearance; the AI's expected tracking
##   error is added (_xtra: ERR_GRIP x the line's grip share over the stretch alongside the car, 0 on the straights) to
##   the pass target, the gap check against every car, the corridor (_hits, _repass: its PASS_TOL hysteresis stays on
##   top), the running pass's alongside bound and _pass_beside; a new pass's usable range shrinks by it too (towards the
##   verge). A running pass squeezing a gap at the edge keeps the nominal CORRIDOR_MARGIN and range.
## - Following (as tight as possible, owner 2026-12-08: no fixed distance or time gap): the car in the way caps the
##   target speed at its speed + the closing speed that can still be stopped within the bumper gap less FOLLOW_GAP,
##   after FOLLOW_REACT s of reaction, with FOLLOW_BRAKE of the calibrated braking deceleration x strength. The AI
##   brakes only above that (a collision threatens); a car pulling away (faster, and moving) is never a reason to slow down, the
##   cap is never below its speed (no full stops behind a moving car; a car coming the other way or reversing: its
##   negative speed counts, the AI stops in time). Inside the margin with overlapping bumpers it
##   drops below (FOLLOW_IN); for a car cutting in (beside, faster across than CUT_VLAT, or squeezing) at about the AI's
##   speed that is only a lift.
## - Blocked road (owner's decision 2026-12-09: when the road is blocked, speed has priority again; a complete
##   standstill is never an option; the reset only when a long, absolute standstill threatens). An escalation that
##   applies only there; every other rule (the margins, the tarmac's edge, following a car that is merely slower) stays.
##   Blocked (_block_update): the follow cap has held the AI for BLOCK_TIME behind a car slower than BLOCK_V (standing,
##   crawling) within the pass trigger's reach, i.e. the normal pass found no way by; counted while it brakes for it
##   too, so a standing obstacle seen in time is taken at speed. Not at the start (hold, launching: the grid), not past
##   the finish line, not crashed or in the air. Free again (BLOCK_CLEAR without such a car ahead in reach and without a
##   blocked-road plan; a car counts until it is BLOCK_V_OFF fast): the normal rules. Stages, each only when the one
##   before finds nothing (_block_plan, every tick while no stage 1 / 2 path runs):
##   1. a tight gap on the tarmac: the pass search with the margins BLOCK_MARGINS in turn (down to BLOCK_OVERLAP of
##      overlap: contact accepted; one budget for the gap, not per car: between two cars the target in the gap's
##      middle, _block_gap) instead of PASS_MARGIN + the tracking error, the tarmac to its edge as the room; past the
##      cars at BLOCK_PASS_V at most;
##   2. the gravel: the same with the shoulders up to the walls as the room (BLOCK_WALL inside their limits; the
##      driver's reference may leave the tarmac only for this path, AiDriver._edges), the curve limits with the
##      shoulder's grip where the path is off the tarmac (_path_cap), BLOCK_GRAVEL_V past the cars; never into a wall;
##   3. push: wall to wall no path: Plan.PUSH, a constant lateral at the widest gap (_push_target), driven into at
##      BLOCK_PUSH_V and held against the car with the throttle (a push, not a crash); stages 1 and 2 are tried again
##      every tick (a car shoved aside opens a gap);
##   4. recovery: a push that moves nothing for BLOCK_PUSH_DEAD (push_dead(), _push_watch), else no 2 m of progress
##      for AiDriver.STUCK_BLOCKED (instead of STUCK_TIME; held_back()): the driver's recover(), onto the first free
##      place beyond the cars.
##   The standing cars of a blocked road never get the follow cap (it would stop the AI) and no alongside limit: the
##   caps of _block_caps instead (BLOCK_PUSH_V where the AI's lane or path runs into a car, else the stage's pass speed,
##   each with a braking run-up). A blocked-road plan's merge is as short as the steering allows at walking pace
##   (_block_merge: BLOCK_STEER_K, BLOCK_MERGE_MIN). Standing nose to tail behind the car (it stopped in front of the
##   AI) no path can be steered onto: the AI backs up first (`backing`: AiDriver.tick puts it in R, straight, to
##   BLOCK_BACK_GAP from the car), then plans from there. The crash and wrong-way timers of the driver run as always.
## - Speed on a plan's path: a target lateral off the racing line takes the corners on another radius: the target speed
##   is capped by the curve limit of that path (AiDriver.v_curv_eff) with a braking run-up (not for a defence: below);
##   else the speed profile stays the racing line's (no lifting on the straights).
## - Defending (`defend`, DEFEND_DEFAULT; main.gd --nodefend, race setup checkbox; owner's decision 2026-12-08: a
##   short door-closing move against a real attack, replacing the racing line shifted over the whole approach). Checked
##   every tick while no plan runs, against the nearest car behind within DEF_RANGE (bumper gap), also one overlapping
##   the AI's rear while its front is behind the AI's centre (owner's rule 2, 2026-12-09, "beside the rear"; a car whose
##   front is at the centre or ahead is alongside: rule 3, the alongside rule leaves it room). Its place is
##   measured against the AI's own track (where the AI drove there: track_at, _track; `rel`, and its rate `relv`).
##   Triggers: (1) a follower within reach that pulled out of the AI's track to a side (DEF_PULL) or heads there
##   (DEF_PULL_MIN and DEF_VLAT); the reach (_def_reach, owner 2026-12-09) grows with its closing speed: DEF_CLOSE (about
##   a car length) for one not closing, else DEF_NOSE + 1.25 x closing x (the move's time + DEF_EARLY), at most DEF_RANGE:
##   far enough back that the move to its side is done with its nose still DEF_NOSE behind; (2) before a corner, a car closing by DEF_FAST_DV or
##   more that would be alongside (its nose at the AI's rear) at the turn-in at its closing speed now. Merely following
##   in the AI's track triggers nothing. The move: one lane change at MOVE_ACCEL (the rejoin's merge) towards that side,
##   only as far as closes the door: the attacker finds no room for its width + PASS_MARGIN - DEF_SHUT beside the AI
##   within the usable range (_def_target); a smaller door than DEF_MIN: no move. Its reference: the racing line, never
##   further from that side than plan_t (shift_at); on the door side already (a lazy side): held where it is from where
##   its path would leave that side. Before a corner (the next one within DEF_LOOK; the door on its inside, at its
##   braking point) the move is timed to be done at the braking point: it starts at most DEF_SLACK before it must, not
##   at all if it would end more than DEF_LATE into the braking zone; held to the braking point, then the racing line
##   with the usual merge back. On the straight (trigger 1, not in the braking zone): to the side it pulled out to,
##   held until the attack is over (the car DEF_DROP back and not closing, past or gone) or the next corner needs the
##   line (its braking point; to its outside the merge back done by then, and only with time for that). Owner's rule 2
##   (2026-12-09): in a corner (|curvature| >= CORNER_K / 2 at the car) a move only towards its inside ("in corner",
##   held to its end), and one too late for the braking point is started anyway and held through the corner ("late");
##   never towards a corner's outside. Never into a car: an attacker on that side whose nose would be closer than
##   DEF_NOSE when the move is done (DEF_SIDE or more to that side, or heading there), and every car overlapping the AI's
##   rear on that side, get DEF_ROOM between the sides at their place now: the move goes only that far (a partial move,
##   "partial"; until 2026-12-09 no move, "nose"); on a straight it is then held at its target also where the line goes
##   further towards them (_def_cap) while that car stays within DEF_NOSE. Trigger 2's fast one still DEF_FAST_LEN car
##   lengths behind then, never outside the alongside limits. One move per attack: no re-target, and no new defence
##   against that car (_def_lock) until it dropped back, got past, or the AI is past the corner. Speed has priority
##   (owner 2026-12-08): no pedal for a defence; on a straight no speed cap (_path_cap); in / into a corner its tighter
##   line is chosen to cost at most DEF_LOSS of the target speed (_def_grip) and _path_cap holds it to its curve limits.
##   A running defence (owner 2026-12-09, AL2's S-bends; _def_end, checked every tick) ends with the usual merge back
##   once its attacker is DEF_OFF_SIDE on the other side ("side"), can no longer reach the AI before the corner's end
##   ("reach"), the AI's own line past the corner's apex moves DEF_LINE_OFF away from the held lateral towards the other
##   side ("line"), or holding it costs more than DEF_LOSS: its path cap that far below the AI's speed, or that much
##   speed lost to the driver's understeer response ("cost"). After it, no new defence against that car before the AI
##   has been DEF_REARM_T back on its line (DEF_ONLINE): no defend -> defend to the other side. Every tick it keeps
##   DEF_ROOM to a car overlapping its rear where it holds the AI towards that car: it backs off to DEF_ROOM + DEF_BACK
##   (_def_back, "room"; only ever away from the car).
## - Rubber band (2026-12-09): racecraft plans with what the driver really uses at this moment. "The AI's profile" (its
##   own speed: pass trigger, held up, a pass ending, the meeting place, the gain check) is AiDriver.target_at: the
##   profile under the rubber band's ahead cap (rb_cap, as inputs() caps its target). "Strength x the calibrated lateral
##   limit / braking deceleration" (pass and evasion budgets, the expected tracking error, following, the braking run-ups
##   of _path_cap / _gains / _brake_dist) is AiDriver.lat_eff / brake_eff, and a path's curve limit AiDriver.v_curv_eff:
##   the limits blended by |rb_k| as profile_at blends the profiles (ahead strength_lo = strength_eff(), behind the
##   grip_hi limits). The corner minimum of _next_corner (the defence's braking point) is target_at's, the gain check's
##   full-throttle top speed AiDriver.vtop_eff (behind: towards the boosted one). Before, these used the base profile and strength: a capped AI ahead planned passes it could not
##   finish, a boosted AI behind was capped to the unboosted curve limit on a pass path and braked. Rubber band off: the
##   same values as before.
## - Horn (as the game's 0x79d0a, checked every HORN_CHECK ticks with the planner): behind a player's car by whole
##   nodes g >= 1, in the same lane (the cars' widths overlap across the road), and |speed| > HORN_V_PER_NODE x g
##   m/s (gap below 0.3 s at 6 m per node). One honk at a time, HORN_LEN + random(HORN_RAND) ticks (0x80a60); the next
##   one only after it ended (while blocked: a series of short honks with gaps of 0 ... 3 ticks, as in the game).
##   Reloaded limit (the owner's, 2026-12-08; the game honks without end behind a slow player): a series lasts at most
##   HORN_BURST s (the running honk is cut there) and ends HORN_END s after its last honk started; then HORN_COOLDOWN s
##   without a honk, whatever happens.
##   `honking` per tick; the sound is the opponent's CarSound (Opponent.sound_tick: the opponent bank's slot 65, 0x80974).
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
const SIDE_SOON := 1.0             # s: a car ahead in a lane beside that will be alongside within this counts already
const OWN_HYST := 0.5              # m: owner's rule 1 (the car ahead owns its line, _owns): a car the alongside rule keeps
                                   # clear of stays alongside until its front is this far behind the AI's centre
const SIDE_REARM_T := 1.0          # s: an alongside plan that ended with its car ahead (no overlap) and faster than the AI:
                                   # that car is not alongside as a cut-in again for this long while it stays so (no flip
                                   # back from the merge back; overlapping bumpers again: alongside, rule 3)
# --- moves
const MOVE_ACCEL := 3.0            # m/s^2: lateral acceleration budget of the merges racecraft starts (rejoin: 2) ...
const MOVE_GRIP := 0.9             # ... a pass up to this share of the grip left (strength x lateral limit - the line's curve)
const SIDE_ACCEL := 6.0            # m/s^2: the same for moves of the alongside rule (away from a car)
# --- passing
const PASS_DV := 1.5               # m/s: the car ahead must be this much slower than the AI's profile at its place ...
const PASS_CLOSE_DV := 2.0         # ... and than the AI itself (really closing; held back by the follow cap: the profile
                                   # alone). 2026-12-09: was PASS_DV; the owner's log started a pass at 1.51 / 1.54 m/s
                                   # that never got by (existing cases start at 3.8 m/s and more, or held up; i: 1.50
                                   # at first against a braking car, a few ticks later 2)
const PASS_GAIN_T := 1.0           # s: a running pass is aborted when over this the AI gained less than HELD_DV on the car
                                   # (the change of the centre distance, not the speeds: a path off the line is longer)
const PASS_COOL_T := 3.0           # s: after an aborted pass (no gain, the car no longer slower or pulling away, out of
                                   # room) no new pass of that car, held up or not (the log: pass, end, pass again 15 ticks
                                   # later, held up)
const PASS_RESERVE_T := 1.0        # s: a car the stricter trigger holds back (_strict) is passed by the normal rules again
const PASS_RESERVE_DV := 5.0       # when the AI has a reserve: kept below its own target by the follow cap (not only a
                                   # binding cap, see _follow) this long without a break, its own
const PASS_RESERVE_A := 0.5        # target this much above the car's speed, and the car speeding up by less than this (m/s^2,
                                   # its mean over the hold: a car accelerating as the AI could is no reserve, case m1); the
                                   # gain check still decides (owner 2026-12-09: a faster AI held behind a slower car on a
                                   # long straight never tried again)
const PASS_BACK_T := 5.0           # s: a car that passed the AI (_strict "passed") is passed by the reserve rule too, at the
                                   # earliest this long after it got past, its speeding up (PASS_RESERVE_A) measured from
                                   # PASS_RESERVE_T before then (it hardly accelerates any more; owner 2026-12-09: a stronger
                                   # AI followed a weaker car that had passed it for ever; right after the pass its top-speed
                                   # target is no reserve: case m1)
const PASS_CHASE_STEP := 0.5       # m: a running pass re-targeted outwards on its own side (the car moved into its target)
                                   # goes this much further than the car needs now: it plans against where the car will be,
                                   # not a new target every 2 ticks ...
const PASS_CHASE_N := 8            # ... and is given up at the next one after this many (each at least PASS_TOL further out):
                                   # a chase of a car weaving or drifting in front of it (the owner's log A: 35 new targets,
                                   # 7.8 m off the line)
const PASS_SWITCH_MAX := 1         # a running pass changes sides at most this often (log B: 3 times, a light brake each), and
                                   # never across the car while the AI is out beside it on the other side (it would cross
                                   # its path)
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
const REL_VF := 0.3                # per tick: filter of a car's lateral speed against the AI's track (defending)
const LEVEL_TIE := 0.01           # m: cars ahead this close along the road are level (_blocker: the running plan's car first)
const LAT_JUMP := 1.0              # m: a car's lateral place changing more than this in one tick (a reset, a recovery) is no
                                   # move: its lateral speed then from its velocity
const HURRY := 0.9                 # a running pass merge is made harder when that shortens it below this share
const PASS_SOFT := 0.5             # m: the pass path blends from the line onto the held lateral over +- this (a smooth max)
const SIDE_SOFT := 1.5             # m: the same for the alongside rule's side path (_side_path): where the line sweeps
                                   # across onto the held lateral (AL1 632: 0.12 m per m) +- 0.5 m was a kink the driver
                                   # could not follow (2.2 m off its reference); costs up to this / 4 more distance there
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
# tuck-in (owner's decision 2026-12-09, speed has priority; _tuck_check / _tuck_step): really alongside a car whose place
# the AI's line needs in a corner ahead, the room-keeping path costing speed there: drop in behind it just before
const TUCK_OFF := 2.5              # m: the room-keeping path beside the car this far off the AI's line (+ offset) ...
const TUCK_DV := 3.0               # ... at a node of a corner (CORNER_K) where its curve limit is this many m/s below the speed
                                   # the AI would do there on its line (from its speed now at full throttle) ...
const TUCK_LOOK_T := 4.0           # ... within this many s of travel ahead (at most TUCK_LOOK_MAX m; the path the side
const TUCK_LOOK_MAX := 400.0       # path would be if the car stayed alongside that long)
const TUCK_GAP := 1.0              # m: dropped back until the car's rear is this far ahead of the AI's front (bumper gap)
const TUCK_BRAKE := SQUEEZE_BRAKE  # brake pedal of the drop-back (at least the profile's own)
const TUCK_LEAVE := 0.5            # m: the path leaves the line where it goes this far off it: behind the car by then
const TUCK_LATE := 0.7             # started only when the drop-back needs this share of what TUCK_BRAKE gives (flat out until then)
const TUCK_FREE := 1.5             # back on the throttle once the car gets clear by itself by this x the way left (again
                                   # on the brake only at TUCK_LATE: no flicker)
const TUCK_LIFT_A := 1.0           # m/s^2 off the throttle alone (coasting; AiDriver.inputs: about 1 m/s^2)
const TUCK_PROG_T := 0.5           # s: every this long of a tuck-in the car's lead must have grown by ...
const TUCK_PROG := 0.25            # ... this many m, or it must be pulling away by TUCK_PROG_DV m/s, else the tuck-in ends
const TUCK_PROG_DV := 0.5          # (the car slows with the AI: it stays alongside, the lift would only cost speed)
const TUCK_MAX_T := 4.0            # s: a tuck-in that has not got behind the car by then ends (the alongside rule as before)
# --- defending
const DEFEND_DEFAULT := true       # defending on by default (main.gd --nodefend, race setup checkbox "Opponent defends")
# the defence is a short door-closing move (owner's decision 2026-12-08, replacing the racing line shifted over the
# whole approach): one lane change towards the side of a real attack, only as far as closes it, then held (see Defending)
const DEF_RANGE := 60.0            # m bumper gap behind within which an attacker counts
const DEF_SIDE := 0.5              # m: an attacker this far to the side of the AI is in the way of a move to that side ...
const DEF_NOSE := 3.0              # ... which must be done while its nose is still this far behind (bumper gap)
const DEF_CLOSE := 5.0             # m bumper gap: a follower this close (about a car length) is right behind; trigger 1's
                                   # reach for one not closing (closing: _def_reach, up to DEF_RANGE)
const DEF_EARLY := 0.2             # s of the attacker's closing added to trigger 1's reach (margin: the nose rule holds
                                   # when the trigger fires)
const DEF_PULL := 0.8              # m: a close follower this far to a side of the AI's track has pulled out to it ...
const DEF_PULL_MIN := 0.3          # ... or this far and moving to that side at DEF_VLAT (m/s) or more: heading there
const DEF_VLAT := 1.0
const DEF_FAST_DV := 2.0           # m/s: an attacker closing this fast counts when it would be alongside at the turn-in ...
const DEF_FAST_LEN := 3.0          # ... and only while still this many of the AI's car lengths behind when the move is done
                                   # (that trigger only; a close follower that pulled out: DEF_NOSE alone)
const DEF_LOOK := 500.0            # m: the next corner is looked for this far ahead
const DEF_SLACK := 10.0            # m: before a corner the move starts at most this much before it must (done at the
const DEF_LATE := 10.0             # braking point), and at most this much later (done that far into the braking zone)
const DEF_AHEAD := 50.0            # m: on the straight the door is closed over this stretch ahead
const DEF_SHUT := 0.5              # m: the door leaves the attacker its width + PASS_MARGIN - this (closed, not just barely)
const DEF_MIN := 0.25              # m: a smaller door is not worth a move (the line already there)
const DEF_DROP := 10.0             # m bumper gap: an attacker this far back and not closing: the attack is over
const DEF_ROOM := 0.25             # m between the sides a defence leaves to a car overlapping the AI's rear or whose nose would
                                   # be there before the move is done (owner's rule 2, 2026-12-09: take the room, never steer
                                   # into the car; a partial move as far as that allows)
const DEF_LOSS := 1.0              # m/s: in or into a corner the defence's tighter line may cost at most this of the speed the
                                   # AI targets there (its curve limit, _def_grip; _path_cap holds it to that) ...
const DEF_STEP := 0.25             # ... its target moved back towards the line in steps of this (m); the limit holds for
                                   # the whole defence: a running one that costs more is given up (_def_end, 2026-12-09)
# a running defence (owner 2026-12-09, AL2's S-bends: held on the inside of one corner while its line and the attacker had
# gone to the other side, then straight into a defence to that side; _def_end, _def_back)
const DEF_OFF_SIDE := 0.5          # m: it ends once its attacker is this far on the other side of where the AI was when it
                                   # started and of the AI's track (the door is no longer what it goes for) ...
const DEF_LINE_OFF := 0.5          # ... or once, past the corner's apex, the AI's own line moves away from the held lateral by
                                   # this (m) from where it came closest to it since the apex (the corner is over for this)
const DEF_REARM_T := 0.5           # s: after a defence no new one against the same car before the AI has been back on its
const DEF_ONLINE := 0.5            # line (within this many m of it) this long (one move per attack: no defend -> defend)
const DEF_BACK_TOL := 0.05         # m: a car overlapping the AI's rear (rule 2) that the running defence's reference comes
                                   # closer to than DEF_ROOM by more than this ...
const DEF_BACK := 0.1              # ... makes it back off to DEF_ROOM + this between the sides (re-checked every tick, only
                                   # ever away from it: no re-target for every centimetre)
# --- blocked road (owner's decision 2026-12-09; see the class description "Blocked road"): only behind a standing or
# crawling car that holds the AI and that no normal pass gets by. Speed has priority again: a tight gap, the gravel, a
# push; a complete standstill is never an option. Everything else (margins, the tarmac's edge) stays as it is.
const BLOCK_V := 5.0               # m/s: a car slower than this (|speed| along the road) that holds the AI can block it ...
const BLOCK_V_OFF := 7.0           # ... and counts as blocking until it is this fast again (hysteresis: back to the normal rules)
const BLOCK_TIME := 1.5            # s the follow cap must have held the AI behind such a car (within the pass trigger's
                                   # reach, so the normal pass had its chance) before the escalation starts
const BLOCK_CLEAR := 0.5           # s without such a car ahead in reach (and no blocked-road plan running) before the
                                   # count / the escalation is dropped
const BLOCK_OVERLAP := 0.3         # m: stage 1 / 2 take a gap down to this much narrower than the AI (contact accepted; in
                                   # total, not per car: _block_gap)
const BLOCK_MARGINS := [PASS_MARGIN, 0.25, 0.0, -BLOCK_OVERLAP]   # m between the sides tried in turn (the first: the
                                   # normal pass's, here without the tracking error and in the stage's wider room)
const BLOCK_PASS_V := 8.0          # m/s: the AI's speed past the obstacle on a stage 1 path (from the bumpers meeting on) ...
const BLOCK_GRAVEL_V := 6.0        # ... on a stage 2 path over the shoulder
const BLOCK_WALL := 0.5            # m between the car's side and the wall's limit (TrackRoad.barrier_l / _r) on a stage 2 path
const BLOCK_PUSH_V := 2.5          # m/s: stage 3 (and any path that runs into the obstacle): the speed it arrives at the
                                   # car with and pushes at (the throttle against it); a push, not a crash (impulse about
                                   # 1.4 of CarCollision.CRASH_IMPULSE 20 against an equal car)
const BLOCK_PUSH_DEAD := 3.0       # s: a push that moves nothing this long (while pushing, the AI's progress along the road
                                   # and every pushed car's movement below BLOCK_PUSH_MOVE since the window began): the
                                   # driver recovers now instead of after AiDriver.STUCK_BLOCKED (owner 2026-12-09) ...
const BLOCK_PUSH_MOVE := 0.5       # ... m: more than this (the AI forward, or a pushed car anywhere) starts the window anew
const BLOCK_STEER_K := 0.12        # 1/m: path curvature a blocked-road move may ask for at walking pace (its merge's
const BLOCK_MERGE_MIN := 5.0       # length from it, at least this many m; the rejoin's own minimum is 30 m)
const BLOCK_RETARGET := 0.5        # m: the push's target follows the widest gap when that moved more than this
const BLOCK_BACK_GAP := 7.0        # m: standing nose to tail behind the obstacle with a stage 1 / 2 path beside it that it
                                   # cannot steer onto from there, the AI backs up (R) until its bumper is this far from it ...
const BLOCK_BACK_NEAR := 3.5       # ... when it stands (below BLOCK_BACK_STAND) closer than this to the car its path runs into
const BLOCK_BACK_STAND := 0.5      # m/s
const BLOCK_BACK_V := 3.0          # m/s: backing speed (AiDriver.BACK_PEDAL until it is reached)
const BLOCK_BACK_T := 4.0          # s: a back-up lasts at most this long ...
const BLOCK_BACK_REAR := 3.0       # ... and ends when a car behind in its lane is closer than this (bumper gap, m)
# --- horn (0x79d0a, 0x80a60)
const HORN_CHECK := 4              # ticks between checks (the planner 0x7a040 runs every 4 ticks)
const HORN_V_PER_NODE := 20.0      # m/s per node of gap (|speed| > 20 x gap: < 0.3 s at 6 m per node)
const HORN_LEN := 5                # ticks of a honk ...
const HORN_RAND := 15              # ... + random(15) ([0xdf48], [0xdf4c])
const HORN_BURST := 2.5            # s: Reloaded: a series of honks lasts at most this (from its first honk) ...
const HORN_END := 1.0              # s: ... and ends this long after its last honk started (no longer close) ...
const HORN_COOLDOWN := 6.0         # s: ... then no honk for this long

enum Plan { NONE, PASS, SIDE, DEFEND, PUSH }
## What another car is, for how deep a pass checks its gap against it: RACER (the player, the opponents: until the AI
## is alongside + PASS_DEPTH_T), TRAFFIC (later: traffic, oncoming lanes; the whole pass window up to PASS_WINDOW_MAX).
enum Kind { RACER, TRAFFIC }
const PLAN_NAMES := ["line", "pass", "side", "defend", "push"]
const BLOCK_NAMES := ["", "tight gap", "gravel", "push"]

var others: Array = []             # CarModel: every other car on the road (the AI's own car is skipped)
var players: Array = []            # CarModel: the cars the horn reacts to (humans)
var kinds := {}                    # CarModel -> Kind; a car not in it is a RACER (every car today)
var defend := DEFEND_DEFAULT

var plan := Plan.NONE
var plan_t := 0.0                  # target lateral of the plan (m right of the node line)
var plan_car: CarModel = null      # the car passed / defended against / kept clear of
var plan_end := 0.0                # DEFEND: where the plan ends (fractional node, as AiDriver.car_f): before a corner its
                                   # braking point (or the move's end), on a straight _def_hold_end; NAN = not known yet
var cap := INF                     # target speed cap this tick (m/s; INF = none), AiDriver.inputs
var cap_dec := 0.0                 # deceleration that goes with it (m/s^2, feed-forward of the brake pedal)
var cap_brake := INF               # brake pedal limit of the cap (0..1; INF: none, 0: a lift, the throttle off only)
var cap_add := 0.0                 # brake pedal added to the profile's own (the tuck-in's minimal braking; 0: none)
var tucks := 0                     # statistics: tuck-ins started / completed (behind the car by TUCK_GAP)
var tucked := 0
var tk_why := ""                   # debug: the last tuck-in decision (checks)
var _tk_car: CarModel = null       # the running tuck-in: its car, the fractional node by which it should be behind, the
var _tk_f := 0.0                   # tick it started
var _tk_t0 := 0
var _tk_on := false                # ... and whether it is off the throttle now (TUCK_FREE / TUCK_LATE)
var _tk_d0 := 0.0                  # the car's lead (centre to centre, m) at the last progress check, and that tick
var _tk_tc := 0
var _tk_last: CarModel = null      # one decision per alongside episode: a tuck-in that ended without getting behind this
                                   # car (it stayed alongside, the AI ahead after all, TUCK_MAX_T): none again until it is
                                   # no longer alongside (rule 3)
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
var follow_cap := INF              # debug (main.gd drive log): this tick's follow cap (_follow) and path cap (_path_cap)
var path_cap := INF                # before the minimum of all caps went to `cap`; INF = none
# blocked road (see the class description): the escalation's stage, 0 = the normal rules
var block := 0                     # 1: a tight gap on the tarmac, 2: a path over the gravel, 3: pushing
var pushing := false               # this tick the AI drives into a standing car at BLOCK_PUSH_V (any stage)
var backing := false               # the AI backs up from the obstacle (AiDriver.tick: R, straight, BACK_PEDAL)
var backs := 0                     # statistics: back-ups
var _back_ticks := 0
var blocks := 0                    # statistics: escalations started, plans per stage, ticks pushing
var blk_tight := 0
var blk_gravel := 0
var blk_push := 0
var push_ticks := 0
var push_dead_t := 0.0             # s pushing without anything moving (BLOCK_PUSH_DEAD; push_dead())
var _pd_free := 0                  # ticks since the last pushing tick (BLOCK_CLEAR: the window dropped)
var _pd_prog := NAN                # AiDriver.progress (nodes) at the window's start ...
var _pd_pos := {}                  # ... and the pushed cars' places (CarModel -> pos)
var _push_cars: Array = []         # CarModel: the cars pushed this tick (_block_caps)
var _blk_ticks := 0                # ticks the follow cap held the AI behind a standing / crawling car (BLOCK_TIME)
var _blk_free := 0                 # ticks since the last such tick / without such a car ahead (BLOCK_CLEAR)
var _blk_pass := false             # the running PASS is a blocked-road one (stage `block`, margin _blk_m)
var _blk_m := PASS_MARGIN          # ... its margin to the standing cars (m between the sides, < 0: overlap)
var _bk := 0                       # _try_pass searches for stage 1 / 2 with margin _bk_m (0: the normal pass)
var _bk_m := PASS_MARGIN

var obs: Array = []                # this tick's perception: {car, f, d, lat, v, hw, hl, gap}
var rng := RandomNumberGenerator.new()
var _ticks := 0
var _air := 0                      # ticks in the air in a row (update: a hop keeps the plan)
var _replan := 0                   # ticks to wait before the next pass attempt after a pass ended
var _nogap := 0                    # ... after no gap was found (skipped while held up: a gap is looked for every tick)
var _held_pass := false            # the running pass was started held up behind its car (no PASS_DV needed)
var _pass_out := false             # the running PASS is over (ahead by owner's rule 1), only DEF_ROOM to the car still at
                                   # the AI's rear is kept (_out_build)
var _pa_d := PackedFloat32Array()  # the running pass: its car's centre distance per tick (PASS_GAIN_T: the abort)
var _cool_car: CarModel = null     # PASS_COOL_T: the car of the last aborted pass and the tick until it may be passed again
var _cool_until := -1
var _gone_car: CarModel = null     # SIDE_REARM_T: the car of the last alongside plan that ended with it pulling away ahead,
var _gone_until := -1              # and the tick until which it is not a cut-in again (_side_bounds)
var _d_seen := {}                  # CarModel -> Vector2(tick last seen, 1: behind the AI since): when it got ahead (_strict)
var _passed_at := {}               # CarModel -> the tick it got past the AI (_strict "passed"; PASS_BACK_T)
var _strict := {}                  # CarModel -> "passed": it passed the AI (got ahead from behind, its rear past the AI's
                                   # front), "abort": its pass was aborted; while it stays within the pass trigger's reach
                                   # (_near) and ahead: only a really closing pass of it (PASS_CLOSE_DV), not a held-up one
                                   # ("abort": unless the AI has a reserve, _reserve)
var replans := 0                   # statistics: new targets of running passes (_repass), side changes of them, and passes
var switches := 0                  # given up as a chase (PASS_CHASE_N)
var chases := 0
var _pass_sw := 0                  # the running pass: its side changes (PASS_SWITCH_MAX)
var _pass_s := 0.0                 # the running pass's side of its car (-1 left, +1 right; a hold behind the car keeps it)
var _pass_rp := 0                  # the running pass's outward re-targets on its own side (PASS_CHASE_N)
var _rs_car: CarModel = null       # the reserve's hold (_reserve): the car whose follow cap keeps the AI below its own
var _rs_tick := -10                # target, the last tick it did, the tick since which it has without a break, and that
var _rs_since := -10               # car's speed per tick from then on
var _rs_vs := PackedFloat32Array()
var aborts := 0                    # statistics: passes aborted (PASS_GAIN_T, no longer slower, pulling away, room)
var _move_accel := 0.0             # lateral budget of the running pass merge (m/s^2)
var _ev := Vector3(-1.0, 0.0, 0.0) # this tick's evasion of the passed car: [lateral budget, braking, speed loss]; x < 0: none
var _def_s := 0.0                  # the running defence's side (+1: right): its reference is the racing line, never
                                   # further from that side than plan_t (shift_at)
var _def_cend := NAN               # the end of the corner the running defence is for (fractional node; NAN: none yet)
var _def_grip_on := false          # the running defence is in / into a corner: its path's curve limits cap the speed (_path_cap)
var _def_cap := false              # the running defence is a partial move on a straight: held at plan_t also where the line
                                   # goes further towards the defended side (a car there, DEF_ROOM). In / into a corner the
                                   # line beyond the door is the AI's own (rule 1; held there it would be the corner's outside)
var _def_lock: CarModel = null     # one move per attack: no new defence against this car (the last one's) until it
var _def_lock_f := NAN             # dropped back (DEF_DROP), got past, or the AI is past this node (that corner's end)
var def_d := 0.0                   # the running / last defence's door (m) and why (debug, checks)
var def_why := ""
var def_end := ""                  # debug: why the last defence ended (over / side / reach / line / cost / ...)
var def_backs := 0                 # statistics: back-offs of a running defence from a car at the AI's rear (_def_back)
var _def_x0 := 0.0                 # the AI's lateral when the running defence started (_def_end: the attacker's side)
var _def_apex := NAN               # the running defence's corner apex (NAN: none, a straight; _def_end "line")
var _def_line_min := INF           # the running defence: closest the AI's line came to its held lateral (m, + = beyond it
                                   # towards the other side; _def_end "line")
var _def_last: CarModel = null     # the car of the last defence, and the ticks the AI has been back on its line since
var _def_on := 0                   # (DEF_REARM_T, DEF_ONLINE)
var _def_loss := 0.0               # the running defence: speed lost (m/s) on ticks with the driver's understeer response,
var _def_v := 0.0                  # and the AI's speed last tick (_def_end: "cost")
var def_corners := {}              # debug: corner apex (straight: -node) -> the last defence decision there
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
var _rel_seen := {}                # CarModel -> Vector3(tick, rel then, relv filtered): a car behind against the AI's track
var _track := {}                   # node -> the AI's own lateral when it last passed it (where a follower in its track is)
var _trk_last := Vector2(-100.0, 0.0)   # the AI's fractional node and lateral at the last tick (_track_add)

func _init() -> void:
	rng.seed = 0x79d0a

func reset() -> void:
	plan = Plan.NONE; plan_car = null; cap = INF; cap_dec = 0.0; honk_ticks = 0; honking = false
	_burst0 = -1; _burst_last = 0; _horn_cool = 0
	moves = 0; passes = 0; defends = 0; honks = 0; squeezed = 0; nogain = 0; why = ""; obs.clear(); cap_brake = INF
	sq_holds = 0; sq_lifts = 0; sq_brakes = 0; _sq_lift = 0; _sq_brk = 0; _sq_free = SQUEEZE_RESET
	_ticks = 0; _air = 0; _replan = 0; _def_s = 0.0; _def_cend = NAN; _def_grip_on = false; _def_cap = false; _def_lock = null; _def_lock_f = NAN; def_d = 0.0; def_why = ""; def_end = ""; def_backs = 0; _def_last = null; _def_on = 0; _def_line_min = INF; _fl_car = null; _fl_tick = -10; _held_car = null; _held_tick = -10
	_nogap = 0; _held_pass = false; _hu_car = null; _hu_tick = -10; _rs_car = null; _rs_tick = -10; _rs_since = -10; replans = 0; switches = 0; chases = 0
	_pa_d.clear(); _cool_car = null; _cool_until = -1; _gone_car = null; _gone_until = -1; _d_seen.clear(); _strict.clear(); _passed_at.clear(); aborts = 0; _pass_out = false
	_block_reset(); blocks = 0; blk_tight = 0; blk_gravel = 0; blk_push = 0; push_ticks = 0; backs = 0
	def_corners.clear(); _pp = {}; _lat_seen.clear(); _acc_seen.clear(); _rel_seen.clear(); _track.clear(); _trk_last = Vector2(-100.0, 0.0)
	cap_add = 0.0; tucks = 0; tucked = 0; tk_why = ""; _tk_car = null; _tk_last = null

var active: bool:
	get: return plan != Plan.NONE

## The follow cap holds the AI behind a car this tick (_follow: the cap within HELD_DV of its speed): it waits there.
func waiting() -> bool:
	return _held_car != null and _held_tick == _ticks

## Held behind a car (the follow cap within the last BLOCK_CLEAR s) or in the blocked-road escalation: no progress is
## not "stuck" yet (AiDriver._watch: the long limit STUCK_BLOCKED instead of STUCK_TIME; owner 2026-12-09: the reset
## only when a long, absolute standstill threatens, after the push).
func held_back() -> bool:
	return block > 0 or (_held_car != null and _ticks - _held_tick <= roundi(BLOCK_CLEAR * CarModel.TICK))

## The push moves nothing (BLOCK_PUSH_DEAD s): AiDriver._watch recovers now.
func push_dead() -> bool:
	return push_dead_t > BLOCK_PUSH_DEAD

## A blocked-road gravel path runs (stage 2) or is being planned: the driver's reference may leave the tarmac, up to
## the walls (AiDriver._edges).
func off_road() -> bool:
	return plan == Plan.PASS and (_bk == 2 or (_blk_pass and block == 2))

## The blocked-road state without the statistics (the start, a recovery, past the finish line, a crash).
func _block_reset() -> void:
	block = 0; pushing = false; _blk_ticks = 0; _blk_free = 0; _blk_pass = false; _blk_m = PASS_MARGIN; _bk = 0
	backing = false; _pd_reset(); _push_cars.clear()

## The driver put the car somewhere else (AiDriver.recover): what belongs to the place and the situation before is
## dropped. The plan and its path without a merge (the driver captures at the new place), the defence's lock (that
## attack is over), the pass waits, the car followed and its filters (the gap jumped: its change is no speed), the cars
## that held it, the squeeze's counters, the AI's own track (no car was behind it there) and the other cars' places
## against it. What was measured about the other cars themselves (_lat_seen, _acc_seen), the horn and the statistics stay.
func placed() -> void:
	plan = Plan.NONE; plan_car = null; _pp = {}; plan_end = 0.0; _move_accel = 0.0
	_def_s = 0.0; _def_cend = NAN; _def_grip_on = false; _def_cap = false; _def_lock = null; _def_lock_f = NAN
	_def_last = null; _def_on = 0; _def_line_min = INF
	_replan = 0; _nogap = 0; _held_pass = false; _pass_out = false; _pa_d.clear(); _cool_car = null; _cool_until = -1; _gone_car = null; _gone_until = -1
	_d_seen.clear(); _strict.clear(); _passed_at.clear()
	_fl_car = null; _fl_tick = -10; _held_car = null; _held_tick = -10; _hu_car = null; _hu_tick = -10; _rs_car = null; _rs_tick = -10; _rs_since = -10
	_sq_lift = 0; _sq_brk = 0; _sq_free = SQUEEZE_RESET
	_tk_car = null; _tk_last = null
	_block_reset()
	_track.clear(); _trk_last = Vector2(-100.0, 0.0); _rel_seen.clear()

## The reference shift from the racing line (+ AiDriver.offset) to the plan's lateral at fractional node f:
## [r (m, + = right), dr / d line length, d2r/ds2 as the curvature difference line - plan path (1/m)]; zero without a plan.
## DEFEND: the racing line, held at plan_t where it is further from the defended side _def_s (constant there); a partial
## move (_def_cap): plan_t everywhere (the line beyond it would go into the car it leaves DEF_ROOM to).
func shift_at(ai: AiDriver, f: float) -> Vector3:
	if plan == Plan.NONE: return Vector3.ZERO
	if plan == Plan.DEFEND and not _def_cap and _def_s * (plan_t - _line_at(ai, f) - ai.offset) <= 0.0: return Vector3.ZERO
	if (plan == Plan.PASS or plan == Plan.SIDE) and not _pp.is_empty(): return _pass_shift(ai, _pp, f)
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
	cap = INF; cap_dec = 0.0; why = ""; cap_brake = INF; follow_cap = INF; path_cap = INF; cap_add = 0.0
	var car := ai.car
	_ticks += 1
	_sq_free += 1
	_sq_cars.clear()
	_f = ai.car_f()
	_track_add(ai, ai.road.lateral(car.segment, car.pos))              # also in the air (track_at)
	_air = 0 if car.on_ground else _air + 1
	if ai.hold or car.crashed or not car.on_ground or ai.launching or ai.spin != AiDriver.Spin.NONE:
		# no moves at the start, in the air, crashed, spun or turning round (AiDriver._spin_update: the others see it as a
		# car on the road, it plans nothing against them). A hop shorter than AiDriver.REJOIN_AIR_TICKS keeps its plan, frozen
		# (no perception, no cap): the driver captures nothing after it, so a plan dropped there snapped the reference to
		# the racing line and the next plan merged from the line instead of from the car, towards the car being passed.
		# Else (a real flight, a crash) the plan ends as every plan does (_set_plan: the reference merges on from where
		# it was, a defence's lock is set), and the driver's rejoin takes the car back from where it comes down
		var hop := not car.on_ground and _air < AiDriver.REJOIN_AIR_TICKS and not (ai.hold or car.crashed or ai.launching)
		if plan != Plan.NONE and not hop: _set_plan(ai, Plan.NONE, 0.0, null, MOVE_ACCEL)
		if not hop: _tk_car = null
		# the cars standing in front on the grid before the lights / the launch never count as a blocked road
		if not hop: _block_reset()
		return
	_perceive(ai)
	# _strict ends once the car is out of the pass trigger's reach, behind the AI or gone
	for c: CarModel in _strict.keys():
		var so := _obs_of(c)
		if so.is_empty() or (so.d < 0.0 and so.gap > 0.0) or not _near(ai, so): _strict.erase(c); _passed_at.erase(c)
	var v := car.v_long
	pushing = false
	_block_update(ai)
	if backing:
		_back_up(ai)
		if backing: _horn(v); return                                       # no plans, no caps: the driver backs up
	var bounds := _side_bounds(ai, SIDE_LONG, plan_car if plan == Plan.PASS else null)
	_keep_clear(ai, bounds)
	_maintain(ai, bounds)
	_tuck_check(ai, bounds)
	if plan == Plan.PASS: _repass(ai, bounds)
	if block > 0 and (plan == Plan.NONE or plan == Plan.PUSH): _block_plan(ai, bounds)
	elif plan == Plan.NONE: _try_pass(ai, bounds)
	_ev = Vector3(-1.0, 0.0, 0.0)
	if plan == Plan.PASS: _pass_refresh(ai)
	if plan == Plan.PASS and not _blk_pass and not _pp.has("pr") and not _pass_out: _hurry(ai)
	if block > 0 and (plan == Plan.PUSH or (plan == Plan.PASS and _blk_pass)): _block_merge(ai)
	# DEF_REARM_T: the ticks the AI has been back on its line (no plan, within DEF_ONLINE of where it merges to) in a row
	_def_on = _def_on + 1 if plan == Plan.NONE and absf(_my_lat - _plan_lat(ai, _f, false)) <= DEF_ONLINE else 0
	if plan == Plan.NONE and not ai.crossed and block == 0: _try_defend(ai, bounds)   # past the finish line: nothing to defend
	_tuck_step(ai, v)
	_follow(ai, v)
	if block > 0: _block_caps(ai, v)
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
	# along-track distances from the continuous coordinate (TrackRoad.along_f), not node_f: node_f jumps at the node
	# crossings of a car beside the centre line in a corner (AL2: up to 0.49 m at 6 m), which jolted the gaps, the speed
	# the follow cap derives from them (up to 2.7 m/s off) and the alongside / behind classification near its limits
	var fme := road.along_f(car.segment, car.pos)
	for c: CarModel in others:
		if c == null or c == car or c.track != road: continue
		var p := CarCollision._pos(c)
		var fo := ai.node_f(c)
		var d := _dist(ai, fme, road.along_f(c.segment, p))
		if d > LOOK_AHEAD or d < -LOOK_BEHIND: continue
		var h := road.heading[road.node(c.segment)]
		var vel := CarCollision._vel(c)
		var vo := vel.dot(Vector2(sin(h), cos(h)))
		var ho := _half(c, road)
		var lat := road.lateral(c.segment, p)
		var gap := absf(d) - _hl - ho.y
		# it got ahead of the AI (behind it a moment ago, its centre behind the AI's, now no overlap along the road: its rear
		# ahead of the AI's front): it has just passed the AI (_strict)
		var ds: Vector2 = _d_seen.get(c, Vector2(-10.0, 0.0))
		var was_behind: bool = ds.y > 0.5 and int(ds.x) >= _ticks - CarModel.TICK
		if d < 0.0: was_behind = true
		elif gap > 0.0 and was_behind: _strict[c] = "passed"; _passed_at[c] = _ticks; was_behind = false
		_d_seen[c] = Vector2(_ticks, 1.0 if was_behind else 0.0)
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
		# a car behind: its lateral place against the AI's own track where it is (rel, m, + = right of it; the AI's lateral
		# when it passed there, else the line's swing since added to the AI's place now) and how fast that changes (relv,
		# m/s, filtered by REL_VF): has it pulled out of the AI's track, or is it heading out (defending)
		var rel := 0.0; var relv := 0.0
		if d < 0.0:
			rel = lat - track_at(ai, fo)
			var rs: Vector3 = _rel_seen.get(c, Vector3(-10.0, rel, 0.0))
			if int(rs.x) == _ticks - 1 and absf(rel - rs.y) < LAT_JUMP:
				relv = lerpf(rs.z, (rel - rs.y) * CarModel.TICK / CarModel.POS_SCALE, REL_VF)
			_rel_seen[c] = Vector3(_ticks, rel, relv)
		obs.append({car = c, f = fo, d = d, lat = lat, lp = lp, lo = minf(lat + dstop, lp), hi = maxf(lat + dstop, lp),
			v = vo, hw = ho.x, hl = ho.y, gap = gap, vlat = vlat, acc = acc, kind = kinds.get(c, Kind.RACER), rel = rel,
			relv = relv})

## Records the AI's own track: its lateral where it crossed each node since the last tick (interpolated between the
## two ticks' places; a jump back or across the lap's end: the node it is in now).
func _track_add(ai: AiDriver, lat: float) -> void:
	var df := _f - _trk_last.x
	if df > 0.0 and df < 10.0:
		var n := floorf(_trk_last.x) + 1.0
		while n <= _f:
			_track[ai.road.node(int(n))] = lerpf(_trk_last.y, lat, (n - _trk_last.x) / df)
			n += 1.0
	elif not _track.has(ai.road.node(int(floorf(_f)))):
		_track[ai.road.node(int(floorf(_f)))] = lat
	_trk_last = Vector2(_f, lat)

## The AI's own track at fractional node f behind it (m right of the node line): its lateral when it last passed there
## (_track), else its place now + the line's swing from here to f.
func track_at(ai: AiDriver, f: float) -> float:
	var n0 := ai.road.node(int(floorf(f))); var n1 := ai.road.node(int(floorf(f)) + 1)
	if _track.has(n0) and _track.has(n1): return lerpf(float(_track[n0]), float(_track[n1]), f - floorf(f))
	return _my_lat + _line_at(ai, f) - _line_at(ai, _f)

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
## and alongside within SIDE_SOON; a car behind only once its bumpers overlap the AI's): SIDE_MARGIN on the side the AI is on now; to `pass_car` (the running pass's car: its
## path keeps PASS_MARGIN) PASS_MARGIN - PASS_TOL. Also the car closest to squeezing it.
func _side_bounds(ai: AiDriver, long := SIDE_LONG, pass_car: CarModel = null, owned := true) -> Dictionary:
	var lo := -INF; var hi := INF; var lo_car = null; var hi_car = null; var lo_c := 0.0; var hi_c := 0.0
	var v := ai.car.v_long
	for o: Dictionary in obs:
		# a car behind: not alongside while the bumpers do not overlap (owner 2026-12-08; since rule 1 below, 2026-12-09:
		# not before its front reaches the AI's centre); the one coming from behind keeps clear. Before 2026-12-08, a follower a little to the side
		# counted from SIDE_LONG back (or SIDE_SOON of closing) and its place became a static limit over the next 20 ...
		# 60 m: where the line swept towards its side the AI held a constant lateral away from it (AL1 604: up to 7 m off
		# the line, onto the outside of the corner; case u)
		if o.d < 0.0 and o.gap > 0.0: continue
		# owner's rule 1 (2026-12-09): the car ahead owns its line. While the other car's front is behind the AI's centre
		# the AI is ahead: no alongside limit from it at all (no move away, no prediction of its move; at the start too),
		# a contact is the other car's business. `owned` false (a pass target, the defence): such a car still limits
		# where the AI may move to (it never steers into a car). Before, it counted from the bumpers overlapping (case oa:
		# an attacker 1 m over the AI's rear on the inside of AL1 604 held the AI 14 m to the outside; case ob: at the AL1
		# start a car behind to the right moved it 1.2 m to the left)
		if owned and _owns(ai, o): continue
		# a blocked road: no alongside limit from its standing cars (the path keeps the stage's margin, contact accepted)
		if _slow(o): continue
		var sd := 1.0 if _my_lat >= o.lat else -1.0
		var clear: float = _hw + o.hw + (PASS_MARGIN - PASS_TOL + _xtra(ai, o, sd) if o.car == pass_car else SIDE_MARGIN)
		var beside: bool = absf(_my_lat - o.lat) >= _hw + o.hw
		var closing: float = maxf(v - o.v, 0.0) if o.d > 0.0 else 0.0    # behind: only overlapping cars are left
		var soon: float = o.gap - 1.25 * closing * SIDE_SOON if beside else o.gap
		if soon > long: continue
		if not beside and o.gap > 0.0: continue      # in the same lane ahead: following / passing, not alongside
		# ahead with no overlap along the road (rear BEHIND_GAP ahead of the AI's front), the AI not closing on it and it not
		# moving across towards the AI faster than LIGHT_VLAT (a cut-in): followed (the follow cap keeps the bumper gap),
		# not alongside; the AI may cross behind it (2026-12-08: held up behind two cars abreast, the AI could not take a
		# gap that opened on the far side of the other car, case r)
		if o.d > 0.0 and o.gap > BEHIND_GAP and closing < CLOSE_MIN \
				and -(1.0 if o.lat > _my_lat else -1.0) * o.vlat <= LIGHT_VLAT: continue
		# the car of an alongside plan that just ended with it ahead and pulling away (SIDE_REARM_T): not a cut-in again
		# while it stays ahead without overlap and faster (2026-12-09, owner's log AL2 1389 ... 1402: its lateral speed
		# towards the AI crossed LIGHT_VLAT back and forth, the plan flipped alongside / merge back 6 times in 13 ticks)
		if o.car == _gone_car and _ticks < _gone_until and o.d > 0.0 and o.gap > 0.0 and o.v > v: continue
		# a car ahead the AI is catching (closing by CLOSE_MIN), alongside only within SIDE_SOON by its closing (its bumper gap
		# still above `long`): following / passing too. The path from the meeting on is kept clear of it by _blocker (follow
		# cap, pass); the static limit over the next 1.5 s forbade the line to cross its lane behind it (AL2, 2026-12-08: held
		# on the outside at the path cap, then following)
		if o.d > 0.0 and o.gap > long and closing >= CLOSE_MIN: continue
		if _my_lat >= o.lat:
			if o.lat + clear > lo: lo = o.lat + clear; lo_car = o; lo_c = clear
		elif o.lat - clear < hi: hi = o.lat - clear; hi_car = o; hi_c = clear
	return {lo = lo, hi = hi, lo_car = lo_car, hi_car = hi_car, lo_c = lo_c, hi_c = hi_c,
		lo_x = _along_x(ai, lo_car) if lo_car != null else 0.0, hi_x = _along_x(ai, hi_car) if hi_car != null else 0.0}

## Owner's rule 1 (2026-12-09): the AI is ahead of car o and owns its line against it while o's front bumper is behind
## the AI's centre along the road (the centre distance after the AI's own move of this tick: the other cars are seen
## before it). A car the alongside rule already keeps clear of counts as alongside until its front is OWN_HYST behind.
func _owns(ai: AiDriver, o: Dictionary) -> bool:
	if o.d >= 0.0: return false
	return _front(ai, o) < (-OWN_HYST if plan == Plan.SIDE and plan_car == o.car else 0.0)

## Car o's front bumper along the road from the AI's centre (m, + = ahead), after the AI's own move of this tick.
func _front(ai: AiDriver, o: Dictionary) -> float:
	return o.d - CarModel.POS_SCALE * maxf(ai.car.v_long, 0.0) / CarModel.TICK + o.hl

## The running pass's gain on its car (m/s) over the last PASS_GAIN_T: the change of its centre distance / (1.25 x that
## time; positions advance 1.25 x v); INF until the AI has been out to the side of the car (no lateral overlap: its
## move into the gap done; held up, a pass starts at the car's speed and speeds up only once it is out, case r) for
## that long. Called once per tick (_maintain).
func _pass_gain(o: Dictionary) -> float:
	if _off(o, _my_lat) < _hw + o.hw: _pa_d.clear(); return INF
	_pa_d.append(o.d)
	var n := roundi(PASS_GAIN_T * CarModel.TICK)
	if _pa_d.size() > n + 1: _pa_d = _pa_d.slice(_pa_d.size() - n - 1)
	if _pa_d.size() <= n: return INF
	return (_pa_d[0] - _pa_d[n]) / (CarModel.POS_SCALE * PASS_GAIN_T)

## Line metres ahead over which car o (beside the AI) stays alongside at the speeds now: until its centre is the
## alongside distance (both half lengths + SIDE_LONG) ahead or behind the AI's, at least 6 m, at most the alongside
## rule's look-ahead (1.5 s of travel, 20 ... 60 m; as fast as the AI: all of it).
func _along_x(ai: AiDriver, o: Dictionary) -> float:
	var v := maxf(ai.car.v_long, 0.0)
	var len := clampf(1.25 * v * 1.5, 20.0, 60.0)
	var dv: float = o.v - ai.car.v_long
	if absf(dv) < 0.1: return len
	var lim: float = _hl + o.hl + SIDE_LONG
	var rel: float = (lim - o.d) if dv > 0.0 else (o.d + lim)
	return clampf(v * maxf(rel, 0.0) / absf(dv), 6.0, len)

## Where car o will be across the road `k` line metres ahead of the AI (at fractional node f, the AI at _f), on the
## side towards the AI (s = +1: the AI right of it) the nearer of two guesses: it keeps its lateral speed across the road
## (a car holding its lateral: 0), or it follows the racing line's sweep at its offset from it + its lateral speed
## against that sweep (a racing car beside); each for at most PREDICT_T of travel and PREDICT_MAX across, kept on the
## road (not further out than it is now). The alongside limit there: + s x `c`.
func _bound(ai: AiDriver, o: Dictionary, c: float, s: float, k: float, f: float) -> float:
	return _pred_lat(ai, _pred_of(ai, o), s, k, f) + s * c

## The prediction's data for car o seen now: {lat, f0 (the AI's place), l0 (the line there), vr (its lateral speed per m
## along the road), ov (the same against the line's sweep), xm (PREDICT_T of travel), hw}.
func _pred_of(ai: AiDriver, o: Dictionary) -> Dictionary:
	var v := maxf(ai.car.v_long, 5.0)
	var i := int(floorf(_f))
	var d1 := lerpf(_line_slope(ai, i), _line_slope(ai, i + 1), _f - floorf(_f))
	return {lat = o.lat, f0 = _f, l0 = _line_at(ai, _f), vr = o.vlat / v, ov = o.vlat / v - d1, xm = 1.25 * v * PREDICT_T,
		hw = o.hw}

static func _pred_lat(ai: AiDriver, pr: Dictionary, s: float, x: float, f: float) -> float:
	var xc := clampf(x, 0.0, pr.xm)
	var a := clampf(pr.vr * xc, -PREDICT_MAX, PREDICT_MAX)
	var fc := _f_ahead(ai, pr.f0, xc) if x > xc else f
	var b := clampf(_line_at(ai, fc) - pr.l0 + pr.ov * xc, -PREDICT_MAX, PREDICT_MAX)
	var n := ai.road.node(int(floorf(f)))
	var lat: float = pr.lat
	var lo := minf(lat, -ai.road.verge_l[n] + pr.hw); var hi := maxf(lat, ai.road.verge_r[n] - pr.hw)
	return clampf(lat + (maxf(a, b) if s > 0.0 else minf(a, b)), lo, hi)

## Does the planned reference over the next stretch leave the alongside limits? The place it merges to counts (the
## plan's target or the line): a merge runs from the car's place to it without overshoot.
func _violates(ai: AiDriver, b: Dictionary) -> bool:
	if b.lo == -INF and b.hi == INF: return false
	var len := clampf(1.25 * absf(ai.car.v_long) * 1.5, 20.0, 60.0)
	var k := 0.0
	while k <= len:
		var f := _f + k / 6.0
		var p := _plan_lat(ai, f, false)
		# a limit beyond the tarmac further on (the car predicted to come over that far): the tarmac's edge, the most there
		# is (at the car: as it is, a squeeze now)
		var e := ai._edges(f) if k > 0.0 else Vector2(INF, -INF)
		if b.lo_car != null and k <= b.lo_x and p < minf(_bound(ai, b.lo_car, b.lo_c, 1.0, k, f), e.y - 0.05) - 0.05: return true
		if b.hi_car != null and k <= b.hi_x and p > maxf(_bound(ai, b.hi_car, b.hi_c, -1.0, k, f), e.x + 0.05) + 0.05: return true
		k += 6.0
	return false

## Alongside rule: the planned reference never comes closer than SIDE_MARGIN to a car beside; if it would (the line
## or a plan heading there, the other car moving over), the target becomes the nearest lateral that keeps the margin
## (away from that car only). Squeezed without that room (against the verge), the owner's rules: the target holds the
## edge of the tarmac (AiDriver._edges: EDGE_MARGIN from the verge, a little more than the usable range), never the
## gravel. Ahead of every car squeezing it (its front bumper ahead of their centres): full speed, the contact is
## accepted. Behind one: lift; a minimal brake impulse only if needed (_squeeze); SQUEEZE_LOSS at most per squeeze.
func _keep_clear(ai: AiDriver, b: Dictionary) -> void:
	if plan == Plan.SIDE and not _pp.is_empty(): _side_refresh(ai)
	elif plan == Plan.PASS and _pp.has("pr"): _beside_refresh(ai)
	elif plan == Plan.PASS and _pass_out:
		var oo := _obs_of(plan_car)
		if not oo.is_empty(): _pp = _out_build(ai, oo, _pp.s); plan_t = _pp.t
	var viol := _violates(ai, b)
	# a constant lateral (squeezed before, or a car on each side) with one car beside left and room again: the side path
	var upgrade: bool = not viol and plan == Plan.SIDE and _pp.is_empty() and (b.lo == -INF) != (b.hi == INF)
	if not viol and not upgrade: _sq_lift = 0; return
	var room := _room(ai, _f, 60.0)
	var want: float = clampf(_plan_lat(ai, _f, false), b.lo + SIDE_EXTRA, b.hi - SIDE_EXTRA)
	if b.lo + SIDE_EXTRA > b.hi - SIDE_EXTRA: want = (b.lo + b.hi) * 0.5
	var squeeze: bool = want < room.x or want > room.y or b.lo > b.hi
	if upgrade and squeeze: _sq_lift = 0; return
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
	# a car alongside on one side, room left (owner 2026-12-08): the racing line pushed away from it just as far as the
	# margin needs, only over the stretch it stays alongside, against where it will be (_side_path); before: a constant
	# lateral over the whole look-ahead, which held the AI up to 11 m off its line where the line swept away (case u)
	if not squeeze and (b.lo == -INF or b.hi == INF) and plan != Plan.PASS:
		_side_path(ai, other, b); _sq_lift = 0; return
	# a defence (the line held at a lateral: fine at the car, it may run into the car further on) always becomes the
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
	var mine: bool = plan == Plan.PASS and plan_car == o.car
	# a running pass keeps its side unless the AI is already out beside the car on the other one (log B 1431: the AI a
	# few cm right of the car's centre, still behind it, flipped a left pass to a path on the right)
	var ps := _pass_s if _pass_s != 0.0 else _side(o, plan_t)
	var other: bool = mine and ps != s
	if other and (_off(o, _my_lat) < o.hw or _pass_sw >= PASS_SWITCH_MAX): s = ps; other = false
	# a pass path beside it runs already (built again every tick, _beside_refresh); a car the AI may not pass now
	# (_pass_mode: its pass just aborted, or it just passed the AI; after that only when really closing): the side path
	if mine and _pp.has("pr") and _pp.s == s: return false
	if not mine:
		var mode := _pass_mode(ai, o)
		if mode == 0 or (mode == 1 and o.v >= ai.car.v_long - PASS_CLOSE_DV): return false
	var t: float = (o.hi if s > 0.0 else o.lo) + s * (_hw + o.hw + PASS_MARGIN + _xtra(ai, o, s))
	if t < room.x or t > room.y: return false
	var v := ai.car.v_long
	b = _side_bounds(ai, SIDE_LONG, o.car, false) # with the pass's own clearance to that car (and the cars it is ahead of)
	var pp := _beside_build(ai, o, s)
	var len := clampf(1.25 * absf(v) * 1.5, 20.0, 60.0)
	var x := 0.0
	while x <= len:
		var f := _f_ahead(ai, _f, x)
		var p := _line_at(ai, f) + ai.offset + _pass_shift(ai, pp, f).x
		if p < b.lo - 0.05 or p > b.hi + 0.05: return false
		x += 6.0
	var fresh: bool = plan != Plan.PASS or plan_car != o.car
	_set_plan(ai, Plan.PASS, pp.t, o.car, SIDE_ACCEL, pp)
	if fresh: passes += 1; _pass_sw = 0; _pass_rp = 0; _pass_s = s
	elif other: _pass_sw += 1; switches += 1; _pass_rp = 0; _pass_s = s
	return true

## The room kept to the passed car while it still overlaps the AI's rear (the pass is over, _pass_out): the racing line,
## held at DEF_ROOM beside its place now (no prediction of its move: owner's rule 1) on the AI's side s where the line
## would go closer, over the stretch it stays alongside (_along_x). Built again every tick (_keep_clear).
func _out_build(ai: AiDriver, o: Dictionary, s: float) -> Dictionary:
	var pp := {s = s, t = o.lat + s * (_hw + o.hw + DEF_ROOM), fa = _f, fb = _f_ahead(ai, _f, maxf(_along_x(ai, o), 6.0)),
		lin = 0.0, lout = 0.0, dk = {}}
	return _pass_build(ai, pp, ai.car.v_long)

## The pass path beside car o once the AI is at it (2026-12-09, the owner's log): the racing line (+ offset) pushed to side
## s just as far as PASS_MARGIN (+ the tracking error, _xtra) beside where o WILL be needs (the side path's prediction,
## _pred_of / _side_t: the nearer to the AI of o keeping its lateral speed or following the line's sweep), from the AI's
## place to the pass window's end (RETURN_GAP + RETURN_T x v past o; at least the stretch it stays alongside). Built
## again every tick from o's place then (_beside_refresh, as _side_refresh: not a new move): it follows the car, as close
## to the line as the margin allows. Before, the pass held the lateral the car's place at the meeting asked for: where
## the line swept away and the car followed the line, the AI kept that lateral, up to 10.4 m off its own line beside a car
## it no longer gained on (marker 1); and beside the car the alongside rule re-planned it every tick by a few cm against
## the car's predicted place (55 re-plans in 2 s, marker 2).
func _beside_build(ai: AiDriver, o: Dictionary, s: float) -> Dictionary:
	var oc: float = _hw + o.hw + PASS_MARGIN + _xtra(ai, o, s)
	var x := maxf(maxf(_pass_xs(ai, o).y, _along_x(ai, o)), 6.0)
	var pp := {s = s, t = o.lat + s * oc, fa = _f, fb = _f_ahead(ai, _f, x), lin = 0.0, lout = 0.0, dk = {},
		pr = _pred_of(ai, o), oc = oc, h = PASS_SOFT}
	return _pass_build(ai, pp, ai.car.v_long)

## Per tick while a pass path beside its car runs: built again from the car's place now (_beside_build).
func _beside_refresh(ai: AiDriver) -> void:
	var o := _obs_of(plan_car)
	if o.is_empty(): return
	_pp = _beside_build(ai, o, _pp.s)
	plan_t = _pp.t

## The alongside rule's side path beside car o (the only side limit b): the racing line (+ offset) pushed away from o just
## as far as its alongside limit + SIDE_EXTRA needs (a pass path's smooth max, _pn), the limit where o will be (_bound's
## prediction), from the car on over the stretch o stays alongside (_along_x), then back to the line (the fade-out); at
## most to the tarmac's edge (_pn; a squeeze now is the constant lateral's, below). Set as Plan.SIDE with SIDE_ACCEL for
## the jump at the car.
func _side_path(ai: AiDriver, o: Dictionary, b: Dictionary) -> void:
	var s := 1.0 if b.hi == INF else -1.0
	var pp := _side_build(ai, o, s, (b.lo_c if s > 0.0 else b.hi_c) + SIDE_EXTRA, b.lo_x if s > 0.0 else b.hi_x)
	_set_plan(ai, Plan.SIDE, pp.t, o.car, SIDE_ACCEL, pp)

## A side path beside car o on side s (+1: the AI right of it), clearance c (both half widths + the margin + SIDE_EXTRA),
## held over x line m from the car on.
func _side_build(ai: AiDriver, o: Dictionary, s: float, c: float, x: float) -> Dictionary:
	var v := ai.car.v_long
	var pp := {s = s, t = o.lat + s * c, fa = _f, fb = _f_ahead(ai, _f, x), lin = 0.0, lout = 0.0, dk = {},
		pr = _pred_of(ai, o), oc = c, h = SIDE_SOFT}
	return _pass_build(ai, pp, v)

## Per tick while a side path runs: built again from the car's place and lateral speed now (it follows the car: as
## close to the line as the margin allows, also where the car moves away), over the stretch it stays alongside. Its
## window starts at the car, so the reference there only moves with the other car's own move (no rejoin: one started
## every tick lagged behind, 1.7 m in the AL1 sweep 633 ... 651). Not a new move (moves).
func _side_refresh(ai: AiDriver) -> void:
	var o := _obs_of(plan_car)
	if o.is_empty(): return
	_pp = _side_build(ai, o, _pp.s, _hw + o.hw + SIDE_MARGIN + SIDE_EXTRA, _along_x(ai, o))
	plan_t = _pp.t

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

## Tuck-in (owner's decision 2026-12-09, the rest of the owner's log marker 2; speed has priority): really alongside a
## car (owner's rule 3: its front at the AI's centre or ahead, the bumpers overlapping; one car beside only, not squeezed,
## not a blocked road) whose place the AI's own line needs in a corner ahead, the AI drops in behind it just before that
## instead of running beside it far off its line. Checked every tick until it decides (one decision per alongside episode: no flip-flop with the
## side path). The room-keeping path the alongside rule would hold if the car stayed alongside for the next TUCK_LOOK_T
## s (_side_build over that stretch, the side path's prediction of the car) must really cost speed in a corner (x_dead):
## more than TUCK_OFF off the line at a node where the line itself bends by CORNER_K, its curve limit there
## (AiDriver.v_curv_eff) more than TUCK_DV below the speed the AI would do there on its line: from its speed now at full
## throttle (_full_acc), under its target (target_at). So never on a straight (a lane change or the line sweeping across
## bends a path too), nor at a start, where the AI is far too slow for any curve limit (owner 2026-12-09: until then any
## bend of 2e-4 1/m more than the line's counted, and it lifted at 1 m/s on the CY1 grid beside the player).
## Not when the AI wins the place anyway: at the speeds now its centre passes the car's front by OWN_HYST (owner's rule 1)
## before x_dead. As late as possible: it must be behind the car by TUCK_GAP where the path leaves the line or where the AI
## brakes for the corner (both cars brake there: no drop-back), whichever comes first; flat out beside the car until that
## (_tuck_need) takes TUCK_LATE of what off the throttle + TUCK_BRAKE give. More than they give: the side path as before. A
## running pass (also one beside the car) is aborted for it (as an abort: _strict) and becomes the side path.
func _tuck_check(ai: AiDriver, b: Dictionary) -> void:
	if _tk_last != null:
		var ol := _obs_of(_tk_last)
		if ol.is_empty() or ol.gap > 0.0 or _front(ai, ol) < 0.0: _tk_last = null      # that alongside episode is over
	if _tk_car != null or block > 0 or ai.crossed: return
	if plan != Plan.NONE and plan != Plan.SIDE and not (plan == Plan.PASS and not _pass_out and not _blk_pass): return
	if plan == Plan.SIDE and _pp.is_empty(): return                 # squeezed / cars on both sides: a constant lateral
	if (b.lo_car == null) == (b.hi_car == null): return            # nobody beside, or one on each side
	var o: Dictionary = b.lo_car if b.lo_car != null else b.hi_car
	if plan != Plan.NONE and plan_car != o.car: return
	if o.car == _tk_last: return
	if o.gap > 0.0 or _front(ai, o) < 0.0: return                   # not really alongside (rule 3)
	var v := maxf(ai.car.v_long, 1.0)
	var s := 1.0 if b.lo_car != null else -1.0                     # the AI's side of the car (+1: right of it)
	var look := minf(TUCK_LOOK_T * 1.25 * v, TUCK_LOOK_MAX)
	var pp := _side_build(ai, o, s, _hw + o.hw + SIDE_MARGIN + SIDE_EXTRA, look)
	# along the path: how far off the line, the first costly node (x_dead), the last one before it still on the line, where
	# the AI starts to brake for its own line (more than coasting); u: its speed there on its line
	var off := 0.0; var x_dead := -1.0; var x_leave := 0.0; var x_brk := INF
	var u := v; var acc := _full_acc(ai); var xp := 0.0
	var i := int(floorf(_f)) + 1
	var x := _dist(ai, _f, float(i))
	while x <= look:
		if not ai.road.closed and i >= ai.road.count - 1: break
		var n := ai.road.node(i)
		var sh := absf(_pass_shift(ai, pp, float(i)).x)
		off = maxf(off, sh)
		var dx := (x - xp) / CarModel.POS_SCALE
		var vt := ai.target_at(float(i))
		if x_brk == INF and u * u - vt * vt > 2.0 * TUCK_LIFT_A * dx: x_brk = xp
		u = minf(sqrt(u * u + 2.0 * acc.x * maxf(1.0 - u * u / (acc.y * acc.y), 0.0) * dx), vt)
		if sh > TUCK_OFF and absf(ai.curv[n]) >= CORNER_K \
				and ai.v_curv_eff(ai.curv[n] + float(pp.dk.get(n, 0.0)), n) < u - TUCK_DV:
			x_dead = x; break
		if sh < TUCK_LEAVE: x_leave = x                                  # (the path still on the line here)
		xp = x; x += ai.slen[n]; i += 1
	if x_dead < 0.0: tk_why = "cheap %.1f" % off; return
	# the AI wins the place anyway (rule 1 before the costly stretch, at the speeds now)
	var dv: float = ai.car.v_long - o.v
	var ahead: float = _front(ai, o) + OWN_HYST
	if dv > 0.0 and ahead * v <= dv * x_dead: tk_why = "winning"; return
	# dropping back: the car's rear TUCK_GAP ahead of the AI's front before the path leaves the line (x_leave; a path
	# already off the line here, a pass or the side path: by the costly node) and before the braking point
	var x_end := minf(x_leave if x_leave > 0.0 else x_dead, x_brk)
	var nd := _tuck_need(ai, o, x_end)
	var avail := _tuck_avail(ai, v)
	if nd.x > avail: tk_why = "heavy %.1f" % nd.x; return
	if nd.x < TUCK_LATE * avail: tk_why = "later %.1f" % nd.x; return      # still time: flat out beside the car
	tk_why = "tuck %.1f" % nd.x
	_tk_car = o.car; _tk_f = _f_ahead(ai, _f, x_end); _tk_t0 = _ticks; _tk_tc = _ticks; _tk_d0 = o.d; tucks += 1
	_tk_on = true
	_cool_car = o.car; _cool_until = _ticks + roundi((TUCK_MAX_T + PASS_COOL_T) * CarModel.TICK)
	if plan == Plan.PASS:
		aborts += 1; _strict[o.car] = "abort"
		var b2 := _side_bounds(ai)
		if (b2.lo_car == null) != (b2.hi_car == null): _side_path(ai, b2.lo_car if b2.lo_car != null else b2.hi_car, b2)
		else: _set_plan(ai, Plan.NONE, 0.0, null, MOVE_ACCEL)

## What the drop-back can take (m/s^2): off the throttle and TUCK_BRAKE.
func _tuck_avail(ai: AiDriver, v: float) -> float:
	return TUCK_LIFT_A + TUCK_BRAKE / AiDriver.BRAKE_MAX * ai.brake_eff(v)

## The running tuck-in: off the throttle with TUCK_BRAKE (AiDriver.inputs: never below the profile's own pedal) until the
## car gets TUCK_GAP clear by itself at the speeds then, by TUCK_FREE x the way left, before the place it must be behind by
## (_tk_f); then the throttle again, and back on the brake only when it needs TUCK_LATE of it again (no flicker). Done
## once behind by TUCK_GAP: the alongside rule has let go (BEHIND_GAP), the AI merges onto its
## line behind the car and follows it (the follow cap); no pass of it for PASS_COOL_T. Ends also when the AI is ahead
## by rule 1 after all, the car is gone, the car does not drop back (TUCK_PROG_T / TUCK_PROG / TUCK_PROG_DV: it slows
## with the AI), or after TUCK_MAX_T; then none against that car until the alongside episode is over (_tk_last).
func _tuck_step(ai: AiDriver, v: float) -> void:
	if _tk_car == null: return
	var o := _obs_of(_tk_car)
	var done: bool = not o.is_empty() and o.d > 0.0 and o.gap >= TUCK_GAP
	if done: tucked += 1
	# progress: every TUCK_PROG_T the car's lead must have grown by TUCK_PROG or the car must be pulling away (a car
	# that slows with the AI stays alongside: the lift only costs speed)
	var stuck := false
	if not o.is_empty() and _ticks - _tk_tc >= roundi(TUCK_PROG_T * CarModel.TICK):
		stuck = o.d - _tk_d0 < TUCK_PROG and o.v - v < TUCK_PROG_DV
		_tk_tc = _ticks; _tk_d0 = o.d
	var ahead: bool = not o.is_empty() and o.d < 0.0 and _front(ai, o) < -OWN_HYST
	var late := _ticks - _tk_t0 > roundi(TUCK_MAX_T * CarModel.TICK)
	if done or o.is_empty() or block > 0 or ahead or stuck or late:
		_cool_car = _tk_car; _cool_until = _ticks + roundi(PASS_COOL_T * CarModel.TICK)
		if not done: _tk_last = _tk_car
		_tk_car = null
		tk_why = "behind" if done else "gone" if o.is_empty() or block > 0 else "ahead" if ahead else "stays alongside" \
			if stuck else "timeout"
		return
	var nd := _tuck_need(ai, o, _dist(ai, _f, _tk_f))
	if _tk_on and nd.z >= TUCK_FREE * (TUCK_GAP + o.hl + _hl - o.d): _tk_on = false
	elif not _tk_on and nd.x >= TUCK_LATE * _tuck_avail(ai, v): _tk_on = true
	if not _tk_on: return
	# the cap 2 x SQUEEZE_LIFT_DV below: the pedal's speed term asks for more than TUCK_BRAKE, AiDriver.inputs limits it
	_set_cap(v - 2.0 * SQUEEZE_LIFT_DV, 0.0, "tuck-in: brake")
	if why == "tuck-in: brake": cap_add = TUCK_BRAKE

## The deceleration (m/s^2, x) the AI needs on top of its own speed to have car `o`'s rear TUCK_GAP ahead of its front
## after the next `x_to` m, the time for that (y, s) and the drop-back without it (z, m). Both cars
## modelled at their speed now, neither above the AI's own target at a node (a braking zone: both brake for the corner,
## so no drop-back there from braking alone; the car beside slower than the AI's target: it drops back by itself).
func _tuck_need(ai: AiDriver, o: Dictionary, x_to: float) -> Vector3:
	var dd: float = TUCK_GAP + o.hl + _hl - o.d
	var va := maxf(ai.car.v_long, 1.0); var vc: float = maxf(o.v, 0.0)
	var t := 0.0; var gain := 0.0; var xp := 0.0
	var i := int(floorf(_f))
	var x := _dist(ai, _f, float(i + 1))
	while xp < x_to:
		var vt := ai.target_at(float(i))
		var a := maxf(minf(va, vt), 1.0); var c := minf(vc, vt)
		var dt := (minf(x, x_to) - xp) / (CarModel.POS_SCALE * a)
		t += dt; gain += CarModel.POS_SCALE * (c - a) * dt
		xp = minf(x, x_to); i += 1; x += ai.slen[ai.road.node(i)]
		if not ai.road.closed and i >= ai.road.count - 1: break
	t = maxf(t, 0.1)
	var need := 2.0 * maxf(dd - gain, 0.0) / CarModel.POS_SCALE / (t * t)
	return Vector3(need, t, gain)

## A running pass is given up (no gain, out of room, a chase: PASS_CHASE_N): that car is not passed again for
## PASS_COOL_T, then only when really closing while it stays near or with a reserve (_pass_mode).
func _abort_pass(ai: AiDriver) -> void:
	_cool_car = plan_car; _cool_until = _ticks + roundi(PASS_COOL_T * CarModel.TICK); aborts += 1; _strict[plan_car] = "abort"
	_set_plan(ai, Plan.NONE, 0.0, null, MOVE_ACCEL)
	_replan = REPLAN_TICKS

## Ends plans that are done: a pass past the car (or no longer worth it, or out of room before alongside), the
## alongside plan when nothing is beside any more, defending at the apex. The line must not lead into a car beside.
func _maintain(ai: AiDriver, b: Dictionary) -> void:
	if plan == Plan.NONE: return
	var v := ai.car.v_long
	var end := false
	var abort := false
	var o := _obs_of(plan_car)
	match plan:
		Plan.PASS:
			if o.is_empty() or _pass_out:
				# (the pass is over, only the room to the car still at the AI's rear is kept: until it no longer overlaps)
				end = o.is_empty() or o.gap >= 0.0 or o.d >= 0.0
			else:
				# owner's rule 1 (2026-12-09): the pass ends as soon as the AI is ahead of the car (its front OWN_HYST behind
				# the AI's centre, _owns' hysteresis): the AI owns its line and takes it back at once, no clearance kept to the
				# car behind (a contact is its business). Before, it ended only RETURN_GAP + RETURN_T x v past (18 m at 46
				# m/s): with the passed car following close behind, the owner's log (marker 2) held the pass path for 9 s,
				# up to 7.7 m off the line, 4 m/s slower, until that car was alongside again
				var past: bool = (o.d < 0.0 and _front(ai, o) < -OWN_HYST) or (o.d < 0.0 and o.gap > RETURN_GAP + RETURN_T * absf(v))
				# (a pass started held up: the car only has to be slower than the profile by HELD_DV)
				var slower: bool = o.v < ai.target_at(o.f) - (HELD_DV if _held_pass else 0.5 * PASS_DV)
				# pulling away (faster than the AI) and not alongside: nothing to pass, back to the line (2026-12-08: an
				# accelerating car on a full-throttle stretch looked slower than the profile, vtop, and a 45 s pass ran)
				# (not a blocked-road pass: its car stands, and the AI itself may roll backwards after a back-up)
				var away: bool = o.v > v + PULL_DV and not _blk_pass
				var room := _stage_room(ai, block if _blk_pass else 0, minf(maxf(o.d, 0.0) + 50.0, PASS_WINDOW_MAX))
				var fits := plan_t >= room.x - 0.05 and plan_t <= room.y + 0.05
				var off: bool = o.gap > SIDE_LONG and o.d > 0.0 and (not slower or away or not fits)
				# the AI no longer gains (2026-12-09, speed has priority: no manoeuvre that costs speed without gaining a
				# place): less than HELD_DV over the last PASS_GAIN_T, measured on the centre distance (the owner's log,
				# marker 1: 1.3 s level with the car's rear, 9 m beside it), and not faster than it by HELD_DV now (a pass
				# started held up, at the car's speed, speeds up into the gap: case r)
				var gain := _pass_gain(o)
				if _blk_pass: end = past or off
				else: abort = not past and (off or (gain < HELD_DV and v - o.v < HELD_DV))
				end = end or past
				# ahead, the passed car still overlapping the AI's rear (its front between the AI's rear and centre): the
				# line, but DEF_ROOM to that car's place (owner's rule 2 for a car at the rear: the AI takes the room, never
				# steers into it; a scripted car in the middle of AL2's S-bends, case q, was hit by the line's sweep
				# across it and the AI spun). Over once it no longer overlaps
				if past and o.gap < 0.0 and not _blk_pass:
					_pass_out = true
					var was := shift_at(ai, _f)
					_pp = _out_build(ai, o, 1.0 if _my_lat >= o.lat else -1.0)
					plan_t = _pp.t
					var now := shift_at(ai, _f)
					ai.rc_jump(_f, was.x - now.x, was.y - now.y, MOVE_ACCEL)
					moves += 1
					return
		Plan.SIDE:
			end = b.lo == -INF and b.hi == INF
		Plan.DEFEND:
			# the attack is over (dropped back, past, gone), the corner needs the line (_def_hold_end), the road narrows
			if is_nan(plan_end): plan_end = _def_hold_end(ai, def_d, v)
			# a partial move's cap ends once its car is no longer at the AI's rear (DEF_NOSE behind or more)
			if _def_cap and (o.is_empty() or o.gap > DEF_NOSE): _def_cap = false
			var room := _room(ai, _f, 30.0)
			end = o.is_empty() or (o.gap > DEF_DROP and o.v <= v) or (o.d > 0.0 and o.gap > 0.0) \
				or (not is_nan(plan_end) and _dist(ai, _f, plan_end) <= 0.0) or plan_t < room.x - 0.05 or plan_t > room.y + 0.05
			if end: def_end = "over"
			else:
				# owner's rule 2 for a car at the AI's rear, every tick (2026-12-09): DEF_ROOM to it, never into it
				_def_back(ai)
				var de := _def_end(ai, o, v)
				if de != "": end = true; def_end = de
		Plan.PUSH:
			end = block == 0               # (ended by _block_update; here only if the state was dropped elsewhere)
	# an aborted pass ends also beside a car (the next tick's alongside rule keeps the margin with a side path) and that
	# car is not passed again for PASS_COOL_T, then only when really closing while it stays near (_pass_mode)
	if abort:
		_abort_pass(ai)
		return
	if end and not _violates_line(ai, b):
		var passed := plan_car if plan == Plan.PASS else null
		# an alongside plan whose car is ahead now and pulling away: no flip back to it as a cut-in (SIDE_REARM_T)
		if plan == Plan.SIDE and not o.is_empty() and o.d > 0.0 and o.gap > 0.0 and o.v > v:
			_gone_car = plan_car; _gone_until = _ticks + roundi(SIDE_REARM_T * CarModel.TICK)
		_set_plan(ai, Plan.NONE, 0.0, null, MOVE_ACCEL)
		if plan == Plan.NONE: _replan = REPLAN_TICKS
		# the car just passed is no attack yet: no defence against it until it dropped back (DEF_DROP) or got past
		# (_def_lock; 2026-12-09: with the pass ending at once, the AI defended against the car still at its rear, case q)
		if passed != null and plan == Plan.NONE: _def_lock = passed; _def_lock_f = NAN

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
## `skip`: a car left out (the one being evaded). `no_slow`: without a blocked road's standing cars (the follow cap:
## _block_caps has them).
func _blocker(ai: AiDriver, skip: CarModel = null, no_slow := false) -> Dictionary:
	var best := {}
	for o: Dictionary in obs:
		if o.d <= 0.0 or o.gap < -0.5 or o.car == skip or (no_slow and _slow(o)): continue
		if not _hits(ai, o): continue
		# cars level within LEVEL_TIE: the running plan's car (two cars abreast are level to rounding with along_f;
		# the order flipped with it and re-planned the pass 4 times in case r)
		if best.is_empty() or o.d < best.d - LEVEL_TIE or (o.d <= best.d + LEVEL_TIE and o.car == plan_car): best = o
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
	if o.gap <= SIDE_LONG and v - o.v < CLOSE_MIN and not _slow(o):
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
	# a blocked road's standing car: the running stage 1 / 2 path's own margin (its tolerance on top); pushing: nominal
	if _slow(o): return _blk_m - PASS_TOL if _blk_pass and plan == Plan.PASS else CORRIDOR_MARGIN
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
		var vp := ai.target_at(float(i))
		u = maxf(u, absf(ai.curv[n]) * vp * vp / maxf(ai.lat_eff(vp), 1.0))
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
	var a := MEET_ACCEL if ai.target_at(o.f) > v + 1.0 else 0.0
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
	return maxf(share * (ai.lat_eff(absf(v)) - km * v * v), MOVE_ACCEL)

## Lateral budget a merge by `amp` m needs to be done within `len` m at speed v (the rejoin's length formula solved
## for the budget): REJOIN_K x |amp| x max(v, REJOIN_V_MIN)^2 / len^2.
static func _accel_for(amp: float, v: float, len: float) -> float:
	var vv := maxf(absf(v), AiDriver.REJOIN_V_MIN)
	return AiDriver.REJOIN_K * absf(amp) * vv * vv / maxf(len, 1.0) ** 2

## While a pass runs: a new target in the same tick when the car moved into the planned path or another car is in the
## way (no wait: the hysteresis against flip-flopping is SWITCH_COST).
func _repass(ai: AiDriver, b: Dictionary) -> void:
	var o := _obs_of(plan_car)
	if o.is_empty() or o.d <= 0.0 or o.gap <= 0.0 or _pass_out: return
	var bl := _blocker(ai)
	if bl.is_empty() or not _near(ai, bl): return
	if bl.car != plan_car or _off(bl, plan_t) < _hw + bl.hw + _corridor(ai, bl, _side(bl, plan_t)):
		_try_pass(ai, b, true)

## The stricter pass trigger (2026-12-09): 0 = no new pass of car o: its last pass was aborted less than PASS_COOL_T ago
## (_maintain); 1 = it has just passed the AI or its pass was aborted, and it stays near (_strict): only a really
## closing pass (PASS_CLOSE_DV), the held-up exemption off (the owner's log: behind the car that had just passed it the
## AI started passes at 1.5 m/s more and, held up, at 0.8 and -0.7 m/s, and never got by); 2 = the normal rules. A car
## slower than SLOW_SHARE of the AI's profile (around it wherever there is room): 2. A car whose pass was aborted, once
## PASS_COOL_T is over and the AI has a reserve against it (_reserve: held behind it for PASS_RESERVE_T, its own target
## PASS_RESERVE_DV above the car's speed, the car not speeding up): 2 again (owner 2026-12-09: no permanent block). A
## car that got past the AI likewise (owner 2026-12-09), but only from PASS_BACK_T after it got past and with its
## speeding up measured from PASS_RESERVE_T before then: right after the pass it showed it is faster, and on a
## full-throttle stretch the AI's profile is the top speed, no reserve against it (case m1, the owner's marker 1); a car
## that keeps accelerating is no reserve either (case pb2).
func _pass_mode(ai: AiDriver, o: Dictionary) -> int:
	if o.v < SLOW_SHARE * ai.target_at(o.f): return 2
	if o.car == _cool_car and _ticks < _cool_until: return 0
	if not _strict.has(o.car): return 2
	if _strict[o.car] == "abort": return 2 if _reserve(ai, o) else 1
	var t0: int = _passed_at.get(o.car, _ticks)
	return 2 if _reserve(ai, o, t0 + roundi((PASS_BACK_T - PASS_RESERVE_T) * CarModel.TICK)) else 1

## A reserve against car o (owner 2026-12-09): the follow cap has kept the AI below its own target by HELD_DV behind it
## for PASS_RESERVE_T without a break (_rs_since; a binding cap, c < v + HELD_DV, flickered behind a car at a steady
## speed, case pb1), the AI's own target (_own) is PASS_RESERVE_DV above the car's speed and the car sped up by less than
## PASS_RESERVE_A over the hold: the stricter trigger (_strict) is off, the normal rules (held up: a gap every tick) and
## the gain check (_gains, full throttle up to vtop_eff) decide. `from`: the hold counts only from this tick on (a car
## that passed the AI: PASS_BACK_T).
func _reserve(ai: AiDriver, o: Dictionary, from := -1) -> bool:
	var t0 := maxi(_rs_since, from)
	var n := _ticks - t0
	if _rs_car != o.car or _ticks - _rs_tick > 2 or n < roundi(PASS_RESERVE_T * CarModel.TICK): return false
	if float(o.v) - _rs_vs[mini(t0 - _rs_since, _rs_vs.size() - 1)] > PASS_RESERVE_A * float(n) / CarModel.TICK: return false
	return _own(ai, ai.car.v_long) - float(o.v) >= PASS_RESERVE_DV

## Held up behind car o (owner 2026-12-08: then a gap is looked for every tick and taken regardless of PASS_DV): its
## follow cap (_follow, within the last 2 ticks) holds or brakes the AI (below its speed + HELD_DV) and is below the
## AI's own target by HELD_DV (it cannot run its own profile), the car within the pass trigger's reach.
func _held_up(ai: AiDriver, o: Dictionary) -> bool:
	return _hu_car == o.car and _ticks - _hu_tick <= 2 and _near(ai, o)

## The AI's own target speed (as AiDriver.inputs: the lowest profile speed over the pedal lead ahead, under the rubber
## band's ahead cap: target_at).
func _own(ai: AiDriver, v: float) -> float:
	var lead := 1.25 * maxf(v, 0.0) * AiDriver.PEDAL_LEAD + 2.0
	var vt := INF; var k := 0.0
	while true:
		vt = minf(vt, ai.target_at(_f + minf(k, lead) / 6.0))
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
	var bfull := ai.brake_eff(maxf(v, 1.0))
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
## Blocked road (_block_plan: _bk 1 / 2, or a blocked-road pass re-planned): no waits, no trigger; the margin to every
## car _bk_m / _blk_m instead of PASS_MARGIN + the tracking error; the room the tarmac to its edge (stage 1) or the
## shoulders to the walls (stage 2); no gap: the plan is dropped (the next tick searches every stage anew).
func _try_pass(ai: AiDriver, b: Dictionary, again := false) -> void:
	var st := _bk if _bk > 0 else (block if again and _blk_pass else 0)
	var bm := _bk_m if _bk > 0 else _blk_m
	if not again and _replan > 0 and st == 0: _replan -= 1; return    # a pass just ended: no start / end flip-flop
	var wait := false
	if not again and _nogap > 0 and st == 0: _nogap -= 1; wait = true  # no gap a moment ago ...
	var bl := _blocker(ai)
	if bl.is_empty(): return
	var v := ai.car.v_long
	var prof: float = ai.target_at(bl.f)
	# held up behind it (owner 2026-12-08: always look for a gap then, and react at once): no PASS_DV, every tick
	var up := _held_up(ai, bl) or st > 0
	# not a car whose pass was just aborted, nor one that has just passed the AI (held up or not; _pass_mode); after that
	# only a really closing pass of it while it stays near
	var mode := _pass_mode(ai, bl) if not again and st == 0 else 2
	if mode == 0: return
	if mode == 1: up = false
	if wait and not up: return                                          # ... look again after REPLAN_TICKS
	if not up and not (again and _held_pass and bl.car == plan_car):
		if bl.v >= prof - PASS_DV: return                               # not slower than the AI wants to be: follow
		# a new pass only when the AI is really closing on it (2026-12-08: on a full-throttle stretch the profile is the
		# top speed, so a car accelerating away looked slower and the AI started a pass behind a car pulling away; since
		# 2026-12-09 by PASS_CLOSE_DV: at 1.5 m/s the owner's log never got by); held back behind it by the follow cap
		# (following tight at its speed) the profile alone counts
		var held: bool = _held_car == bl.car and _ticks - _held_tick <= 2 and mode == 2
		if not again and not held and bl.v >= v - PASS_CLOSE_DV: return
	var closing := maxf(v - bl.v, 0.1)
	if not again and st == 0 and bl.gap > PASS_TRIGGER_GAP + PASS_TRIGGER_GT * v and bl.gap / (1.25 * closing) > PASS_TRIGGER_T: return
	var plan_close := maxf(maxf(v, prof) - bl.v, PASS_DV)
	var t_clear: float = (maxf(bl.gap, 0.0) + 2.0 * (_hl + bl.hl) + RETURN_GAP) / (1.25 * plan_close)
	var s_end: float = minf(bl.d + 1.25 * bl.v * t_clear + bl.hl + RETURN_GAP, PASS_WINDOW_MAX)
	# how deep the gap must be clear (owner 2026-12-08): against a racer until the AI's front is level with the car's
	# front (at the planned closing) + PASS_DEPTH_T of travel; a traffic car (later): the whole window to s_end
	var vp: float = bl.v + plan_close
	var t_chk: float = (maxf(bl.gap, 0.0) + 2.0 * bl.hl) / (1.25 * plan_close) + PASS_DEPTH_T
	var s_chk: float = s_end if bl.kind == Kind.TRAFFIC else minf(1.25 * vp * t_chk, s_end)
	var room := _stage_room(ai, st, s_chk)
	# the expected tracking error (_xtra) applies towards the verge too: the usable range less it
	var xe := _xtra(ai, bl, 1.0) if st == 0 else 0.0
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
	var ps := _pass_s if _pass_s != 0.0 else _side(bl, plan_t)    # the running pass's side
	b = _side_bounds(ai, SIDE_LONG + SIDE_PASS, bl.car, false)   # (a car the AI is ahead of too: never a pass into it)
	for o: Dictionary in obs:
		if o.d < -(_hl + o.hl) - 2.0 or o.d > s_end: continue
		for side in [-1.0, 1.0]:
			# PASS_MARGIN + the AI's tracking error towards that car (_xtra)
			var t: float = (o.hi if side > 0.0 else o.lo) + side * (_hw + o.hw + (PASS_MARGIN + _xtra(ai, o, side) if st == 0 else bm))
			# a running pass may squeeze a gap to CORRIDOR_MARGIN at the edge of the room (a car moving over late)
			var margin := PASS_MARGIN if st == 0 else bm
			if again and st == 0: t = clampf(t, room.x, room.y); margin = CORRIDOR_MARGIN
			# a blocked road's overlap is one budget for the whole gap, not per car (_block_gap)
			if st > 0 and bm < 0.0 and t >= room_t.x and t <= room_t.y and t >= b.lo and t <= b.hi:
				t = _block_gap(o, side, t, Vector2(maxf(room_t.x, b.lo), minf(room_t.y, b.hi)), s_end, vp, t_chk, -bm)
				if is_nan(t): continue
			if t < room_t.x or t > room_t.y or t < b.lo or t > b.hi: continue
			if not _clear_of_all(ai, t, v, s_end, margin, vp, t_chk, not again and st == 0): continue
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
			var own_side := again and _side(bl, t) == ps
			# no side change once PASS_SWITCH_MAX are used, nor across the car while the AI is already out beside it on the
			# other side (log B: the switch crossed behind it, the reference jumped, the driver's understeer response braked)
			if again and not own_side and (_pass_sw >= PASS_SWITCH_MAX \
					or (_off(bl, _my_lat) >= bl.hw and _side(bl, t) != _side(bl, _my_lat))): continue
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
		if st > 0:
			# a blocked road: the running path no longer fits (the car moved into it): dropped, every stage anew next tick
			if again: _blk_pass = false; _set_plan(ai, Plan.NONE, 0.0, null, MOVE_ACCEL)
			return
		if not again: _nogap = REPLAN_TICKS
		elif _off(bl, plan_t) < _hw + bl.hw + CORRIDOR_MARGIN + _xtra(ai, bl, _side(bl, plan_t)):
			var hold := clampf(_my_lat, room.x, room.y)
			# (the pass keeps its side, _pass_s, even where the AI holds a little across the car's middle: log B 1431, held
			# 0.1 m right of it, the left pass became a right one)
			if absf(hold - plan_t) > 0.3: _set_plan(ai, Plan.PASS, hold, bl.car, SIDE_ACCEL)
		why = "no gain on any pass path" if rejected else "no room to pass"
		return
	# speed first (owner 2026-12-09): a new pass that is not forced (not held up, not around a slow car, not a blocked
	# road) is not started on a path the AI cannot merge to gently, by the grip, before the meeting (an evasion costs
	# speed): it follows and looks again after REPLAN_TICKS (the log: a pass started 26 m behind a car 7 m/s slower took
	# the far side of a sweeping line, 7.5 m off it, and lost 2 m/s)
	if not again and not up and not slow and st == 0 and float(best_p.need) > amax:
		_nogap = REPLAN_TICKS
		why = "no gentle pass path"
		return
	if again and absf(best_t - plan_t) < 0.05: return
	# a re-target on its own side further out (the car moved into the target): PASS_CHASE_STEP beyond what the car needs
	# now (within the room); the (PASS_CHASE_N + 1)-th such move by PASS_TOL or more gives the pass up (a chase)
	# a running pass does not change to a gap on the other side it cannot reach without dropping back (it would cross the
	# car's path): it keeps its target while that is on the road, and the follow cap brakes. On its own side it moves on
	# further out (2026-12-08: following tight, every new target needs that; held behind a car drifting into the target,
	# the pass kept it and followed, case n)
	if again and best >= 100.0 and _side(bl, best_t) != ps and plan_t >= room.x and plan_t <= room.y: return
	var same := again and _side(bl, best_t) == ps
	# (a re-target inwards on its own side by less than the step: the target keeps it; no flip-flop by the step)
	if same and st == 0 and _side(bl, best_t) * (best_t - plan_t) < 0.0 and _side(bl, best_t) * (best_t - plan_t) > -PASS_CHASE_STEP - 0.05: return
	if same and st == 0:
		var sd := _side(bl, best_t)
		if sd * (best_t - plan_t) >= PASS_TOL and bl.gap > 2.0 * _hl:
			if _pass_rp >= PASS_CHASE_N:
				chases += 1; why = "chase"
				_abort_pass(ai)
				return
			_pass_rp += 1
		if sd * (best_t - plan_t) > 0.0 and bl.gap > 2.0 * _hl:
			var tt := clampf(best_t + sd * PASS_CHASE_STEP, maxf(room.x, b.lo), minf(room.y, b.hi))
			if sd * (tt - best_t) < 0.0: tt = best_t
			if tt != best_t: best_t = tt; best_p = _pass_new(ai, best_t, sd, xs, v, now)
	_set_plan(ai, Plan.PASS, best_t, bl.car, best_a, _pass_build(ai, best_p, v))
	_move_accel = best_a
	if best_a > amax: _evade_capture(ai, best_a)
	if not again: passes += 1; _held_pass = up; _pass_sw = 0; _pass_rp = 0; _pass_s = _side(bl, best_t)
	else:
		replans += 1
		if not same: _pass_sw += 1; switches += 1; _pass_rp = 0; _pass_s = _side(bl, best_t)

## The gain check of a pass candidate (owner 2026-12-08: a pass is only taken where the AI can really gain on its path):
## the AI and car o simulated along the line in GAIN_DT steps from now. The AI on the candidate's path `pp` (_pass_new;
## its push held from the meeting on until it is past, as _pass_refresh moves the window's end with the car): at most its
## profile and the path's curve limit (v_curv_eff of the line's curvature + the path's own, as _path_cap) with the braking
## run-up (0.8 x strength x the braking deceleration), speeding up from its speed now at full throttle (the calibrated
## acceleration a0 (1 - v^2 / vtop^2)). The car: at its lateral place `lp` (as the pass path assumes), at most the AI's profile +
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
	var ab := maxf(0.8 * ai.brake_eff(maxf(v, 1.0)), 2.0)
	var va := PackedFloat32Array(); va.resize(nn)
	var vo := PackedFloat32Array(); vo.resize(nn)
	var fa := PackedFloat32Array(); fa.resize(nn)
	var fo := PackedFloat32Array(); fo.resize(nn)
	var dv0: float = o.v - ai.target_at(o.f)
	for m in nn:
		var n := r.node(ii[m])
		var p := ai.target_at(float(ii[m]))
		var kt: float = ai.curv[n] + float(dk.get(n, 0.0))
		va[m] = minf(p, ai.v_curv_eff(kt, n)) if absf(kt) > absf(ai.curv[n]) + 2e-4 else p
		vo[m] = maxf(p + dv0, 0.0)
		var line := ai.line_off[n] + ai.offset
		fa[m] = clampf(1.0 + ai.curv[n] * sh[m], 1.0 - GAIN_FAC, 1.0 + GAIN_FAC)
		fo[m] = clampf(1.0 + ai.curv[n] * (o.lp - line), 1.0 - GAIN_FAC, 1.0 + GAIN_FAC)
	for m in range(nn - 2, -1, -1):
		va[m] = minf(va[m], sqrt(va[m + 1] * va[m + 1] + 2.0 * ab * (dd[m + 1] - dd[m]) / CarModel.POS_SCALE))
	var acc := _full_acc(ai)
	var a0 := acc.x; var vt := acc.y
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

## The AI's full-throttle acceleration (calibrated, as AiDriver._lazy_need): x (1 - v^2 / y^2) m/s^2 at speed v, y its top
## speed under the rubber band (vtop_eff: behind towards the boosted one; the ahead cap is target_at's).
func _full_acc(ai: AiDriver) -> Vector2:
	var vc := float(ai.cal.vtop)
	var x := minf(AiDriver.PERF_V / vc, 0.99)
	return Vector2(vc * 0.5 * log((1.0 + x) / (1.0 - x)) / maxf(float(ai.cal.get("t_acc", 10.0)), 1.0) * ai.car.power_scale,
		ai.vtop_eff())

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
	if xs.x >= PASS_REPLAN and s * (now - line) <= AiDriver.REJOIN_MIN: pp.lin = minf(_merge_len(amp, v), xs.x)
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
	pp.lout = _merge_len(absf(_pn(ai, pp, pp.fb).x), v)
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
	var tt := Vector2(pp.t, 0.0)
	if pp.has("pr"): tt = _side_t(ai, pp, f)
	var u: float = pp.s * (tt.x - _line_at(ai, f) - ai.offset)
	var h: float = pp.get("h", PASS_SOFT)
	if u <= -h: return Vector2.ZERO
	var i := int(floorf(f)); var a := f - floorf(f)
	var d1 := lerpf(_line_slope(ai, i), _line_slope(ai, i + 1), a)
	var g := u; var g1 := 1.0
	if u < h: g = (u + h) * (u + h) / (4.0 * h); g1 = (u + h) / (2.0 * h)
	if pp.has("pr"):
		# a side path stays on the tarmac (AiDriver._edges, 5 cm inside: the driver treats a reference beyond as a
		# gravel exit and kept its offset when the path moved on, AL1 636 ... 645: 1.7 m); the line itself may lie there
		var e := ai._edges(f)
		var room: float = maxf((e.y - 0.05 if pp.s > 0.0 else -(e.x + 0.05)) - pp.s * (_line_at(ai, f) + ai.offset), 0.0)
		if g > room: g = room; g1 = 0.0
	return Vector2(pp.s * g, g1 * (tt.y - d1))

## A side path's held lateral at fractional node f and its slope (per line m): the other car's predicted place
## (_pred_lat, from the plan's start) + s x (its limit's clearance + SIDE_EXTRA).
func _side_t(ai: AiDriver, pp: Dictionary, f: float) -> Vector2:
	var x := _dist(ai, pp.pr.f0, f)
	var l := _pred_lat(ai, pp.pr, pp.s, x, f)
	var l1 := _pred_lat(ai, pp.pr, pp.s, x + 1.0, _f_ahead(ai, f, 1.0))
	return Vector2(l + pp.s * pp.oc, l1 - l)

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
	if _pp.is_empty() or _pp.has("pr") or _pass_out: return        # beside the car: _beside_refresh; over: _keep_clear
	var o := _obs_of(plan_car)
	if o.is_empty(): return
	var v := ai.car.v_long
	# the meeting reached (the AI at the car): from here the path follows the car (_beside_build); the jump at the car goes
	# to the rejoin (away from the car as the alongside rule's moves, towards the line gently)
	if not _blk_pass and _dist(ai, _f, _pp.fa) <= 0.0:
		var was := shift_at(ai, _f)
		_pp = _beside_build(ai, o, _pp.s)
		plan_t = _pp.t
		var now := shift_at(ai, _f)
		ai.rc_jump(_f, was.x - now.x, was.y - now.y, SIDE_ACCEL if _pp.s * (now.x - was.x) > 0.0 else MOVE_ACCEL)
		moves += 1
		return
	var xs := _pass_xs(ai, o)
	var pp := _pp.duplicate()
	var moved := false; var conv := false
	var to_a := _dist(ai, _f, pp.fa)
	if pp.lin > 0.0 and to_a > 0.0:
		if to_a >= pp.lin and xs.x >= PASS_REPLAN:
			if absf(to_a - xs.x) > PASS_REPLAN:
				pp.fa = _f_ahead(ai, _f, xs.x)
				pp.lin = minf(_merge_len(absf(_pn(ai, pp, pp.fa).x), v), xs.x)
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
## left turn), len (m), apex (node, unwrapped), vmin (minimum of the speed the driver targets: AiDriver.target_at, the
## profile under the rubber band)}; {} if none.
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
				vmin = minf(vmin, ai.target_at(float(j))); len += ai.slen[m]; j += 1
				if (not r.closed and j >= r.count - 1) or j - i > r.count: break
			return {start = i, start_d = s, dir = dir, len = len, apex = apex, vmin = vmin, end = j}
		s += ai.slen[n]; i += 1
	return {}

## Defending (see the class description): checked every tick while no plan runs. One move per attack: no new defence
## against the car of the last one (`_def_lock`) until it dropped back (DEF_DROP), got past, or the AI is past the
## corner that defence was for. And no defence -> defence against the same car without the line in between: the AI back
## on its line (DEF_ONLINE) for DEF_REARM_T since the last one ended (2026-12-09; the lock alone was released at that
## corner's end, the same tick the defence ended there: log A went from the inside of one corner straight into a
## defence to the inside of the next).
func _try_defend(ai: AiDriver, b: Dictionary) -> void:
	if not defend: return
	var v := ai.car.v_long
	if _def_lock != null:
		var lo := _obs_of(_def_lock)
		if lo.is_empty() or lo.d > 0.0 or (lo.gap > DEF_DROP and lo.v <= v) or (not is_nan(_def_lock_f) and _dist(ai, _f, _def_lock_f) <= 0.0):
			_def_lock = null
	# the attacker: the nearest car behind within DEF_RANGE, also one right at the AI's rear or overlapping it while its
	# front is behind the AI's centre (owner's rule 2, 2026-12-09; until then from DEF_NEAR, 2 m bumper gap, on). A car
	# whose front is at the AI's centre or ahead is alongside: the alongside rule leaves it room (rule 3)
	var att := {}
	for o: Dictionary in obs:
		if o.d >= 0.0 or o.gap > DEF_RANGE or o.car == _def_lock: continue
		if o.gap <= 0.0 and not _owns(ai, o): continue
		if o.car == _def_last and _def_on < roundi(DEF_REARM_T * CarModel.TICK): continue
		if att.is_empty() or o.gap < att.gap: att = o
	if att.is_empty(): return
	var over: bool = att.gap <= 0.0                                     # overlapping the AI's rear
	var dv: float = att.v - v
	var fast := dv >= DEF_FAST_DV
	# in a corner (|curvature| >= CORNER_K / 2 at the car): only ever towards its inside (owner's rule 2: into and in a
	# corner too; until 2026-12-09 never a move in a corner)
	var cur := _cur_corner(ai) if absf(ai.curv[ai.road.node(int(floorf(_f)))]) >= CORNER_K * 0.5 else {}
	var cn := {} if not cur.is_empty() else _next_corner(ai, _f, DEF_LOOK)
	var ins := 0.0; var before := INF
	if not cn.is_empty():
		ins = -signf(cn.dir)                                             # left turn: the inside is the left (-)
		before = cn.start_d - _brake_dist(ai, v, cn.vmin)
	# the side the follower pulls out to (or heads for), 0: none (straight behind: only following); a car overlapping the
	# AI's rear: the side it is on
	var side := 0.0
	for s: float in [-1.0, 1.0]:
		if s * att.rel >= DEF_PULL or (s * att.rel >= DEF_PULL_MIN and s * att.relv >= DEF_VLAT): side = s
	if over and absf(att.lat - _my_lat) >= _hw + att.hw: side = signf(att.lat - _my_lat)
	var why := ""; var s := 0.0; var x0 := 0.0; var x1 := DEF_AHEAD; var t := 0.0; var mv := Vector2.ZERO
	var corner := false; var grip := false; var f_hold := NAN; var key := 0
	if not cur.is_empty():
		# in a corner: the door on its inside, closed over the rest of the corner (at most DEF_AHEAD), held to its end;
		# the tighter line limited by the grip (_def_grip)
		s = -signf(cur.dir); key = int(cur.apex)
		if side != s: return
		x1 = clampf(_dist(ai, _f, float(cur.end)), 0.0, DEF_AHEAD)
		t = _def_target(ai, s, att, 0.0, x1)
		mv = _def_move(ai, s, t, x1, v)
		if not over and att.gap > _def_reach(dv, mv.x, v): return
		why = "in corner"; grip = true; f_hold = float(cur.end)
	else:
		if not cn.is_empty():
			# before a corner: the door on its inside at the braking point (where an attacker dives in), done there: the
			# move starts at most DEF_SLACK before it must (the merge's length for it, as gentle as MOVE_ACCEL)
			x0 = maxf(before, 0.0); x1 = x0
			t = _def_target(ai, ins, att, x0, x1)
			mv = _def_move(ai, ins, t, x0, v)
			corner = before <= mv.x + DEF_SLACK if mv.x > 0.0 else mv.y <= DEF_SLACK
		# trigger 1's reach (owner 2026-12-09): DEF_CLOSE, and for a follower closing on the AI as far back as the move to
		# its side needs to be done with its nose still DEF_NOSE behind (_def_reach; the move as below: before the corner
		# the one to its inside, else the straight one); a car overlapping the AI's rear: always
		var close := false
		if side != 0.0:
			var len_s := mv.x
			if not (corner and side == ins):
				len_s = _def_move(ai, side, _def_target(ai, side, att, 0.0, DEF_AHEAD), DEF_AHEAD, v).x
			close = over or att.gap <= _def_reach(dv, len_s, v)
		key = int(cn.apex) if corner else -int(floorf(_f))
		if corner:
			s = ins
			if close and side == ins: why = "follower inside"
			elif fast and not over:
				# closing fast: alongside (its nose at the AI's rear) at the turn-in, at the closing speed now
				var t_in: float = cn.start_d / (CarModel.POS_SCALE * maxf(0.5 * (v + minf(cn.vmin, v)), 5.0))
				if att.gap - CarModel.POS_SCALE * dv * t_in <= 0.0: why = "fast attacker"
			if why == "": return
			# too late to be done by the braking point (owner's rule 2: into a corner too; until 2026-12-09 no move then):
			# the move starts now and the door is held through the corner to its end, the tighter line limited by the grip
			if mv.x > 0.0 and before < mv.x - DEF_LATE:
				x0 = 0.0; x1 = clampf(_dist(ai, _f, float(cn.end)), 0.0, DEF_AHEAD)
				t = _def_target(ai, ins, att, x0, x1)
				mv = _def_move(ai, ins, t, x1, v)
				grip = true; f_hold = float(cn.end); why += " late"
		elif close and (before > 0.0 or (over and side == ins)):
			# on the straight: the follower pulled out of the AI's track (or overlaps its rear on that side); close that
			# side, held until the attack is over or the next corner needs the line (a side that is that corner's outside:
			# only with time to hold it and merge back). In the braking zone only towards the corner's inside
			s = side; why = "pulled out" if not over else "beside the rear"; x0 = 0.0; x1 = DEF_AHEAD
			t = _def_target(ai, s, att, x0, x1)
			mv = _def_move(ai, s, t, x1, v)
			if mv.y > DEF_SLACK: return
			if not cn.is_empty() and s != ins and before - _merge_len(maxf(s * (t - _plan_lat(ai, _f)), DEF_MIN), v) < mv.x + DEF_SLACK:
				return
		else:
			return
	# safety (owner's rule 2): never steer into a car. An attacker on that side whose nose would be at the AI's rear before
	# the move is done (closer than DEF_NOSE then, at its closing speed now), and every car overlapping the AI's rear on
	# that side: the move goes only as far as leaves DEF_ROOM between the sides at its place now (a partial move: the
	# door closed as far as is safe; until 2026-12-09 no move at all, "nose"); smaller than DEF_MIN: no move ("nose")
	var len := mv.x
	var gap_end: float = att.gap - CarModel.POS_SCALE * maxf(dv, 0.0) * _def_time(len, v)
	# (the attacker: DEF_SIDE or more to that side or heading there, trigger 1's side; one still in the AI's track leaves
	# no room at all in front of it)
	var t_full := t
	for o: Dictionary in obs:
		if o.d >= 0.0: continue
		var near: bool = o.gap <= 0.0 and _owns(ai, o) and s * (o.lat - _my_lat) > 0.0
		if o.car == att.car and gap_end < DEF_NOSE and (s * (att.lat - _my_lat) > DEF_SIDE or side == s): near = true
		if not near: continue
		var lim: float = o.lat - s * (o.hw + _hw + DEF_ROOM)
		if s * (t - lim) > 0.0: t = lim
	var part := s * (t_full - t) > 0.01
	# in / into a corner: the tighter line costs at most DEF_LOSS of the speed the AI targets there (_def_grip)
	if grip: t = _def_grip(ai, s, t, f_hold)
	var d0 := maxf(s * (t - _plan_lat(ai, _f)), 0.0)                   # the lane change at the car
	t = _plan_lat(ai, _f) + s * d0                                       # on the door side already: held where it is
	# the door the move closes: how far the AI's reference goes towards s beyond where it would drive without it
	var door := -INF
	var x := x0
	while x <= x1 + 0.01:
		door = maxf(door, s * (t - _plan_lat(ai, _f_ahead(ai, _f, x))))
		x += 3.0
	if door < DEF_MIN:
		def_corners[key] = "nose" if part else "closed"; return
	if why.begins_with("fast attacker") and gap_end < DEF_FAST_LEN * 2.0 * _hl: def_corners[key] = "late"; return
	if t < b.lo or t > b.hi: def_corners[key] = "alongside"; return
	_def_s = s; _def_cend = NAN; _def_grip_on = grip; _def_cap = part and not grip
	_def_apex = float(cur.apex) if not cur.is_empty() else (float(cn.apex) if corner else NAN)
	_def_x0 = _my_lat; _def_line_min = INF; def_end = ""; _def_loss = 0.0; _def_v = v
	_set_plan(ai, Plan.DEFEND, t, att.car, MOVE_ACCEL)
	if grip:
		plan_end = f_hold; _def_cend = f_hold
	elif corner:
		# held to the braking point (or the move's end, if later); then the line again, with the usual merge back
		plan_end = _f_ahead(ai, _f, maxf(before, len)); _def_cend = float(cn.end)
	else:
		plan_end = _def_hold_end(ai, door, v)
	if part: why += " partial"
	def_d = door; def_why = why; def_corners[key] = "%s %.2f m" % [why, door]
	defends += 1

## The corner the AI is in (|curvature| >= CORNER_K / 2 at the car): {dir (+1: left turn), end (the first node past
## it, unwrapped), apex (the node of the largest curvature from the car on, unwrapped)}.
func _cur_corner(ai: AiDriver) -> Dictionary:
	var r := ai.road
	var i := int(floorf(_f))
	var dir := signf(ai.curv[r.node(i)])
	var j := i; var apex := i; var km := 0.0
	while true:
		var m := r.node(j)
		if signf(ai.curv[m]) != dir or absf(ai.curv[m]) < CORNER_K * 0.5: break
		if absf(ai.curv[m]) > km: km = absf(ai.curv[m]); apex = j
		j += 1
		if (not r.closed and j >= r.count - 1) or j - i > r.count: break
	return {dir = dir, end = j, apex = apex}

## A defence in or into a corner towards side s (its inside): target t moved back towards the line in DEF_STEP steps
## until the path it gives (the line, held at t where the line is further from s) keeps the curve limit (AiDriver.
## v_curv_eff) within DEF_LOSS of the speed the AI targets there (AiDriver.target_at) from the car to `f_end` (owner's
## rule 2: speed has priority; _path_cap holds it to that limit).
func _def_grip(ai: AiDriver, s: float, t: float, f_end: float) -> float:
	var r := ai.road
	var i1 := int(floorf(f_end))
	for _k in 40:
		var ok := true
		var i := int(floorf(_f)) + 1
		while i <= i1:
			var n := r.node(i)
			if s * (t - ai.line_off[n] - ai.offset) > 0.0 and ai.v_curv_eff(k_lat(ai, i, t), n) < ai.target_at(float(i)) - DEF_LOSS:
				ok = false; break
			i += 1
		if ok: return t
		t -= s * DEF_STEP
	return t

## Why a running defence ends now ("" = it goes on; owner 2026-12-09, AL2's S-bends: held 4 m off its line on the
## inside of a corner the attacker had left, then straight into a defence to the other side, braking):
## - "side": its attacker o is DEF_OFF_SIDE on the other side of both where the AI was when the defence started and the
##   AI's own track where the attacker is (`rel`; either alone flipped where the door move or the line took the AI across
##   in front of an attacker that stayed: the door closed, not the attack gone);
## - "reach": it can no longer reach the AI before the defence's corner ends (or its hold, without a corner): its bumper
##   gap less its closing until then above DEF_DROP;
## - "line": past the apex of the defence's corner, the AI's own line moves away from the held lateral towards the other
##   side, DEF_LINE_OFF further than where it came closest to it since the apex (`_def_line_min`) and at least
##   DEF_LINE_OFF from it (the line takes the AI away from that side anyway: the corner is over for this purpose; before
##   the apex the line swinging out for the turn-in is what the door closes against; a straight has no apex: a lane
##   change there is not ended by this);
## - "cost": holding it costs more than DEF_LOSS (rule 2's speed limit for the whole defence, not only at its start):
##   in / into a corner (the path's curve limits cap the speed, _path_cap) that cap below the AI's speed (its target
##   alone if lower) by more than DEF_LOSS (_def_costly), or the speed lost while the driver's understeer response lifts
##   and brakes (AiDriver.us_level: the path asks more than the car follows) summed over the defence above DEF_LOSS (log
##   A: braking at pedal 45-50, 37.6 -> 34.2 m/s). A straight defence has no path cap (speed has priority, owner
##   2026-12-08): its curve limits are not looked at there, only the understeer response's loss.
func _def_end(ai: AiDriver, o: Dictionary, v: float) -> String:
	var s := _def_s
	if s * (o.lat - _def_x0) < -DEF_OFF_SIDE and s * float(o.rel) < -DEF_OFF_SIDE: return "side"
	var fe := _def_cend if not is_nan(_def_cend) else plan_end
	if not is_nan(fe) and o.gap > DEF_DROP:
		var t_left := maxf(_dist(ai, _f, fe), 0.0) / (CarModel.POS_SCALE * maxf(v, 5.0))
		if o.gap - CarModel.POS_SCALE * maxf(o.v - v, 0.0) * t_left > DEF_DROP: return "reach"
	var ln := _line_at(ai, _f) + ai.offset
	if not is_nan(_def_apex) and _dist(ai, _def_apex, _f) >= 0.0:
		var lo := s * (plan_t - ln)
		_def_line_min = minf(_def_line_min, lo)
		if lo - _def_line_min > DEF_LINE_OFF and lo > DEF_LINE_OFF: return "line"
	# (the speed lost while the driver's understeer response lifts / brakes, summed over the defence)
	if ai.us_level > 0.0: _def_loss += maxf(_def_v - v, 0.0)
	_def_v = v
	if _def_loss > DEF_LOSS or (_def_grip_on and _def_costly(ai, v)): return "cost"
	return ""

## The running defence's path cap (as _path_cap: the curve limits, AiDriver.v_curv_eff, of its path within the braking
## horizon before its end, each with the braking run-up to it) is below the AI's speed (or the speed it targets here
## alone, AiDriver.target_at, if lower) by more than DEF_LOSS: it would brake for the defence's path. The start's limit
## (_def_grip) for the whole defence (owner 2026-12-09).
func _def_costly(ai: AiDriver, v: float) -> bool:
	var a := maxf(0.8 * ai.brake_eff(maxf(v, 1.0)), 2.0)
	var horizon := minf(CarModel.POS_SCALE * v * v / (2.0 * a) + 20.0, 300.0)
	var lim := minf(ai.target_at(_f), v) - DEF_LOSS
	var i := int(floorf(_f)) + 1
	var d := _dist(ai, _f, float(i))
	while d <= horizon:
		if not ai.road.closed and i >= ai.road.count - 1: break
		if not is_nan(plan_end) and _dist(ai, float(i), plan_end) < 0.0: break
		var n := ai.road.node(i)
		if _def_cap or _def_s * (plan_t - ai.line_off[n] - ai.offset) > 0.0:
			var kt := k_lat(ai, i, plan_t)
			if absf(kt) > absf(ai.curv[n]) + 2e-4:
				var vc := ai.v_curv_eff(kt, n)
				if sqrt(vc * vc + 2.0 * a * d / CarModel.POS_SCALE) < lim: return true
		d += ai.slen[n]; i += 1
	return false

## Owner's rule 2 for a running defence (2026-12-09; log C, AL2 355 ... 364: an "in corner" defence held its lane under a
## car whose front had come over the AI's rear and steered into it for about 50 ticks): every car on the defended side
## whose front is at the AI's rear or over it (its front behind the AI's centre) gets DEF_ROOM between the sides where the
## defence holds the AI towards it (plan_t beyond the line, or a partial move's plan_t everywhere; where the line itself
## goes further over, that is the AI's own line, rule 1, not the defence): that hold closer than DEF_ROOM by more than
## DEF_BACK_TOL backs plan_t off to DEF_ROOM + DEF_BACK from it, held there (`_def_cap`: also where the line goes
## further towards it), the jump merged at SIDE_ACCEL (a move away from a car).
## Only ever away from the car, and only when it needs more than the last back-off left (no flutter). A car whose nose is
## still behind the AI's rear is the start's matter (the nose rule, DEF_NOSE): the door move goes on in front of it.
func _def_back(ai: AiDriver) -> void:
	var s := _def_s
	var ln := _line_at(ai, _f) + ai.offset
	# (where the line itself is further towards that side the defence holds nothing: the line is the AI's own, rule 1)
	if not _def_cap and s * (plan_t - ln) <= 0.0: return
	var t := plan_t; var need := false
	for o: Dictionary in obs:
		if o.d >= 0.0 or not _owns(ai, o) or s * (o.lat - _my_lat) <= 0.0: continue
		if o.gap > 0.0: continue
		var lim: float = o.lat - s * (o.hw + _hw + DEF_ROOM)
		if s * (plan_t - lim) > DEF_BACK_TOL:
			need = true
			if s * (t - (lim - s * DEF_BACK)) > 0.0: t = lim - s * DEF_BACK
	if not need or (_def_cap and absf(t - plan_t) <= 0.01): return
	var was := shift_at(ai, _f)
	plan_t = t; _def_cap = true
	var now := shift_at(ai, _f)
	ai.rc_jump(_f, was.x - now.x, was.y - now.y, SIDE_ACCEL)
	moves += 1; def_backs += 1
	if not def_why.ends_with(" room"): def_why += " room"

## When a defence towards side s with target t must start, the door wanted up to `x_end` m ahead: [the move's length
## (the merge at MOVE_ACCEL for the lane change at the car; 0: the AI's path is on the door side of t at the car already,
## no move), how far ahead the path would leave the door side (0 with a move; INF: it does not before x_end): the hold
## starts DEF_SLACK before that].
func _def_move(ai: AiDriver, s: float, t: float, x_end: float, v: float) -> Vector2:
	var dc := s * (t - _plan_lat(ai, _f))
	if dc > 0.0: return Vector2(_merge_len(maxf(dc, DEF_MIN), v), 0.0)
	var x := 3.0
	while x <= x_end + 0.01:
		if s * (t - _plan_lat(ai, _f_ahead(ai, _f, x))) > 0.0: return Vector2(0.0, x)
		x += 3.0
	return Vector2(0.0, INF)

## Line metres the AI needs from speed v to brake to vmin (as the profile, with 0.9 x strength of the braking).
static func _brake_dist(ai: AiDriver, v: float, vmin: float) -> float:
	var a := maxf(ai.brake_eff(v) * 0.9, 2.0)
	return CarModel.POS_SCALE * maxf(v * v - vmin * vmin, 0.0) / (2.0 * a)

## The defence's target lateral towards side s: the attacker (half width att.hw) finds no room for itself + PASS_MARGIN
## beside the AI at the widest place of the stretch x0 ... x1 m ahead (less DEF_SHUT: closed, not just barely), kept
## within the usable range from the car to x1.
func _def_target(ai: AiDriver, s: float, att: Dictionary, x0: float, x1: float) -> float:
	var need: float = _hw + att.hw + PASS_MARGIN - DEF_SHUT
	var wide := -INF
	var x := x0
	while x <= x1 + 0.01:
		var n := ai.road.node(int(floorf(_f_ahead(ai, _f, x))))
		wide = maxf(wide, s * (ai.lat_hi[n] if s > 0.0 else ai.lat_lo[n]))
		x += 3.0
	var room := _room(ai, _f, x1)
	return clampf(s * (wide - need), room.x, room.y)

## Where a straight defence towards _def_s ends (fractional node; NAN: no corner within DEF_LOOK yet): the door side the
## inside of the next corner: at its braking point (the door closed there too); else back on the line by then (the merge
## back from the door `d` before it). Sets _def_cend (that corner's end: the attack's lock).
func _def_hold_end(ai: AiDriver, d: float, v: float) -> float:
	var cn := _next_corner(ai, _f, DEF_LOOK)
	if cn.is_empty(): return NAN
	_def_cend = float(cn.end)
	var before: float = cn.start_d - _brake_dist(ai, v, cn.vmin)
	if -signf(cn.dir) == _def_s: return _f_ahead(ai, _f, maxf(before, 0.0))
	return _f_ahead(ai, _f, maxf(before - _merge_len(d, v), 0.0))

## The time (s) a defence's move of length `len` m takes (0: no lane change, a hold; at least REJOIN_LEN_MIN) at speed
## v: the merge at v (_merge_len is proportional to v: about 0.55 s for DEF_MIN, 1.1 s for 1 m, 2.5 s for 5 m).
static func _def_time(len: float, v: float) -> float:
	return maxf(len, AiDriver.REJOIN_LEN_MIN) / (CarModel.POS_SCALE * maxf(absf(v), AiDriver.REJOIN_V_MIN))

## Trigger 1's reach (bumper gap, m) against a follower closing at dv (m/s) for a move of `len` m at speed v (owner
## 2026-12-09: the trigger grows with the attacker's surplus): far enough back that the move is done with its nose still
## DEF_NOSE behind (the nose rule in _try_defend), + DEF_EARLY s of its closing (it closes during the tick the trigger
## waits for and between the estimate and the start); at least DEF_CLOSE (a follower not closing), at most DEF_RANGE.
static func _def_reach(dv: float, len: float, v: float) -> float:
	return clampf(DEF_NOSE + CarModel.POS_SCALE * maxf(dv, 0.0) * (_def_time(len, v) + DEF_EARLY), DEF_CLOSE, DEF_RANGE)

## A merge's length (m) for a lateral move d at speed v: the rejoin's at MOVE_ACCEL (AiDriver._capture's formula).
static func _merge_len(d: float, v: float) -> float:
	var vv := maxf(absf(v), AiDriver.REJOIN_V_MIN)
	return clampf(vv * sqrt(AiDriver.REJOIN_K * d / MOVE_ACCEL), AiDriver.REJOIN_LEN_MIN, AiDriver.REJOIN_LEN_MAX)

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

## 10 t^3 - 15 t^4 + 6 t^5 and its first two derivatives (the rejoin's quintic).
static func _q5(t: float) -> Vector3:
	t = clampf(t, 0.0, 1.0)
	var t2 := t * t
	return Vector3(t2 * t * (10.0 - 15.0 * t + 6.0 * t2), 30.0 * t2 * (1.0 - t) * (1.0 - t), 60.0 * t * (1.0 - t) * (1.0 - 2.0 * t))

# --- blocked road (see the class description) ---

## Car o is a standing / crawling car of the blocked road the escalation runs for (only then: else the normal rules).
func _slow(o: Dictionary) -> bool:
	return block > 0 and absf(o.v) < BLOCK_V_OFF

## The room for the AI's centre over the line from the car for `len` m by stage: 0 the usable range (_room), 1 the
## tarmac to its edge (_edge_room), 2 the shoulders up to the walls (_wall_room).
func _stage_room(ai: AiDriver, st: int, len: float) -> Vector2:
	if st == 1: return _edge_room(ai, _f, len)
	if st == 2: return _wall_room(ai, _f, len)
	return _room(ai, _f, len)

## Between the walls: the car's centre at least its half width + BLOCK_WALL inside the walls' limits (TrackRoad
## barrier_l / _r; CarModel._road_edges puts a car back that comes closer than its half extent), the narrowest place
## over the line from `f` for `len` m.
func _wall_room(ai: AiDriver, f: float, len: float) -> Vector2:
	var lo := -INF; var hi := INF
	var i := int(floorf(f)); var s := 0.0
	while s <= len:
		var e := wall_edges(ai.road, float(i), _hw)
		lo = maxf(lo, e.x); hi = minf(hi, e.y)
		if not ai.road.closed and i >= ai.road.count - 1: break
		s += ai.slen[ai.road.node(i)]; i += 1
	return Vector2(lo, hi)

## [lo, hi] for a car's centre at fractional node f (half width hw): BLOCK_WALL between its side and the walls' limits.
static func wall_edges(r: TrackRoad, f: float, hw: float) -> Vector2:
	var i := int(floorf(f)); var u := f - floorf(f)
	var a := r.node(i); var b := r.node(i + 1)
	var lo := -lerpf(r.barrier_l[a], r.barrier_l[b], u) + hw + BLOCK_WALL
	var hi := lerpf(r.barrier_r[a], r.barrier_r[b], u) - hw - BLOCK_WALL
	if lo > hi: lo = (lo + hi) * 0.5; hi = lo
	return Vector2(lo, hi)

## A blocked-road candidate with overlap (_try_pass, a margin < 0): lateral t beside car o on `side`, overlapping its
## side by `near` m. The overlap is one budget for the gap (owner 2026-12-09): between two obstacles at most
## BLOCK_OVERLAP in total, not per car. The gap's other side: the nearest car there in the pass window (as
## _clear_of_all's) or the limit `lim` (the stage's room, the side bounds: the tarmac's edge / the wall's limit, never
## overlapped). Between two cars t moves into the middle of the gap (the overlap shared; at most to no overlap with o,
## not past the limit); with only the limit beyond (a car beside the tarmac's edge / the wall) t stays: the whole
## overlap with o, as before. NAN: the gap is more than BLOCK_OVERLAP narrower than the AI.
func _block_gap(o: Dictionary, side: float, t: float, lim: Vector2, s_end: float, vp: float, t_chk: float,
		near: float) -> float:
	var far := INF                         # clearance (m between the sides; < 0: overlap) to the nearest car beyond t
	for q: Dictionary in obs:
		if q.car == o.car or q.d < -(_hl + q.hl) - 2.0 or q.d > s_end: continue
		if q.kind != Kind.TRAFFIC and q.d > 0.0 and q.gap > 1.25 * maxf(vp - q.v, 0.0) * t_chk + SIDE_LONG: continue
		if side * ((q.lo + q.hi) * 0.5 - t) <= 0.0: continue      # on o's side of t: not this gap's other side
		far = minf(far, _off(q, t) - _hw - q.hw)
	if is_inf(far): return t               # only the limit beyond: the whole overlap with o (at most BLOCK_OVERLAP), as before
	var edge: float = lim.y - t if side > 0.0 else t - lim.x
	var dt :=maxf(minf(minf((far + near) * 0.5, edge), near), 0.0)
	if near - dt + maxf(dt - far, 0.0) > BLOCK_OVERLAP + 0.005: return NAN
	return t + side * dt

## Per tick, after the perception: is the road blocked, is it free again.
## Blocked: the follow cap of the last tick held the AI (_held_car) behind a car slower than BLOCK_V (|speed| along the
## road: standing, crawling, creeping backwards) within the pass trigger's reach (_near: from there the normal pass looks
## for a gap, every tick while held up), for BLOCK_TIME s (ticks counted; BLOCK_CLEAR s without such a tick drop the
## count; once counting the car may be up to BLOCK_V_OFF fast). Behind a car that is merely slower nothing changes. Not
## past the finish line (the AI stops there itself), not at the start, crashed or in the air (update()).
## Free again: no car slower than BLOCK_V_OFF ahead in reach and no blocked-road plan running for BLOCK_CLEAR s (the car
## drives again, the AI is past, or it was shoved away): the normal rules; a running push ends. A blocked-road pass
## whose car drives again is a normal pass from then on (its margin too: the corridor, the alongside rule).
func _block_update(ai: AiDriver) -> void:
	if ai._past_line():
		if block > 0 and plan == Plan.PUSH: _set_plan(ai, Plan.NONE, 0.0, null, MOVE_ACCEL)
		_block_reset(); return
	var clear := roundi(BLOCK_CLEAR * CarModel.TICK)
	if block == 0:
		var o := _obs_of(_held_car) if _held_tick == _ticks - 1 else {}
		if not o.is_empty() and o.d > 0.0 and absf(o.v) < (BLOCK_V_OFF if _blk_ticks > 0 else BLOCK_V) and _near(ai, o):
			_blk_ticks += 1; _blk_free = 0
		else:
			_blk_free += 1
			if _blk_free > clear: _blk_ticks = 0
		if _blk_ticks >= roundi(BLOCK_TIME * CarModel.TICK):
			block = 3; blocks += 1; _blk_free = 0; _blk_pass = false       # the stage: _block_plan, this tick
			# a normal pass that runs and does not get the AI by (it stands behind the car, its path's merge not done):
			# a blocked-road pass from here, with its own margin (the caps instead of the follow cap, the back-up)
			if plan == Plan.PASS: block = 1; _blk_pass = true; _blk_m = PASS_MARGIN
		return
	if _blk_pass and plan != Plan.PASS: _blk_pass = false
	if _blk_pass:
		var po := _obs_of(plan_car)
		if po.is_empty() or not _slow(po): _blk_pass = false               # it drives again: a normal pass from here
	var near := _blk_pass
	for o: Dictionary in obs:
		if _slow(o) and o.d > 0.0 and o.gap > -0.5 and _near(ai, o): near = true
	_blk_free = 0 if near else _blk_free + 1
	if _blk_free > clear:
		if plan == Plan.PUSH: _set_plan(ai, Plan.NONE, 0.0, null, MOVE_ACCEL)
		_block_reset()

## The blocked road's plan (per tick while no stage 1 / 2 path runs), each stage only when the one before finds nothing:
## 1. a tight gap on the tarmac: the normal pass search (_try_pass) with the margins BLOCK_MARGINS in turn (the last one
##    an overlap of BLOCK_OVERLAP: contact accepted) and the tarmac to its edge (_edge_room) as the room;
## 2. over the gravel: the same with the shoulders up to the walls as the room (_wall_room: BLOCK_WALL from the wall's
##    limit; the driver's reference may leave the tarmac while it runs, AiDriver._edges);
## 3. push: no path wall to wall: Plan.PUSH, a constant lateral at the widest gap of the barrier (_push_target), driven
##    into at BLOCK_PUSH_V (_block_caps).
## While pushing, stages 1 and 2 are tried again every tick (a car shoved aside opens a gap). A path the planned
## reference does not run into (no car in the way): nothing to do.
func _block_plan(ai: AiDriver, b: Dictionary) -> void:
	var bl := _blocker(ai)
	if bl.is_empty(): return
	if not _slow(bl):
		if plan == Plan.NONE: _try_pass(ai, b)                             # a driving car in the way: the normal rules
		return
	for st: int in [1, 2]:
		for m: float in BLOCK_MARGINS:
			_bk = st; _bk_m = m
			_try_pass(ai, b)
			_bk = 0
			if plan != Plan.PASS: continue
			block = st; _blk_m = m; _blk_pass = true
			if st == 1: blk_tight += 1
			else: blk_gravel += 1
			return
	var t := _push_target(ai, bl)
	if plan == Plan.PUSH and absf(t - plan_t) <= BLOCK_RETARGET: return
	if plan != Plan.PUSH: blk_push += 1
	block = 3
	_set_plan(ai, Plan.PUSH, t, bl.car, SIDE_ACCEL)

## Where the push aims (m right of the node line): the middle of the widest gap of the barrier car `bl` belongs to (the
## standing cars overlapping it along the road; between them and to the walls' limits), kept between the walls
## (_wall_room: a gap at a wall narrower than the car: along the wall). The most room is where the least has to be
## shoved aside; which end of a car is the lighter one is not looked at.
func _push_target(ai: AiDriver, bl: Dictionary) -> float:
	var room := _wall_room(ai, _f, maxf(bl.d + bl.hl, 0.0))
	var iv: Array = []
	for o: Dictionary in obs:
		if _slow(o) and absf(o.d - bl.d) < o.hl + bl.hl: iv.append(Vector2(o.lat - o.hw, o.lat + o.hw))
	iv.sort_custom(func(p: Vector2, q: Vector2) -> bool: return p.x < q.x)
	var edge := room.x - _hw; var best := -INF; var t := _my_lat
	iv.append(Vector2(room.y + _hw, INF))
	for g: Vector2 in iv:
		# among equal gaps the one nearer to the AI
		var w := g.x - edge; var c := (edge + g.x) * 0.5
		if w > best + 0.05 or (w > best - 0.05 and absf(c - _my_lat) < absf(t - _my_lat)): best = maxf(w, best); t = c
		edge = maxf(edge, g.y)
	return clampf(t, room.x, room.y)

## Per tick while a blocked-road plan runs: its merge at the car shortened. The rejoin plans a merge for at least
## REJOIN_V_MIN and REJOIN_LEN_MIN m; behind a standing car the AI is at walking pace with a few metres to go, where the
## steering's curvature is the limit (BLOCK_STEER_K), not the lateral grip: the rest of the merge done by the meeting,
## at least the length that curvature and the lateral budget at the speed now need, and BLOCK_MERGE_MIN.
func _block_merge(ai: AiDriver) -> void:
	if ai.rj_len <= 0.0 or ai.rj_exit: return
	var v := absf(ai.car.v_long)
	var amp := absf(ai._rejoin_at(_f).x)
	var lmin := maxf(sqrt(AiDriver.REJOIN_K * amp / BLOCK_STEER_K), v * sqrt(AiDriver.REJOIN_K * amp / _grip_accel(ai, v, 20.0)))
	var o := _obs_of(plan_car)
	var m := _meet(ai, o) if not o.is_empty() and o.d > 0.0 and o.gap > 0.0 else 0.0
	var want := maxf(maxf(m, lmin), BLOCK_MERGE_MIN)
	if ai.rj_len - ai._rj_dist(_f) > want * 1.1: ai.rc_merge(_f, want)

## The speed caps of a blocked road (instead of the follow cap, which would stop the AI behind its standing cars): for
## every such car ahead or alongside the speed the AI may have when their bumpers meet, with the braking run-up to it
## (as the follow cap's: FOLLOW_BRAKE of the braking). Driving into it (its lane overlaps the car's by more than
## BLOCK_OVERLAP at the car, or the planned path runs into it: stage 3, a stage 1 / 2 merge not done in time):
## BLOCK_PUSH_V, a push and no crash, held against it (the pedals' own control: the throttle rises while the car is
## slower). Else past it: BLOCK_PASS_V on the tarmac, BLOCK_GRAVEL_V on a gravel path, until its bumpers are behind.
func _block_caps(ai: AiDriver, v: float) -> void:
	var a := maxf(FOLLOW_BRAKE * ai.brake_eff(maxf(v, 1.0)), 1.0)
	_push_cars.clear()
	for o: Dictionary in obs:
		if not _slow(o) or o.d <= -(_hl + o.hl): continue
		var push := false
		if o.d > 0.0:
			if o.gap <= HIT_GAP: push = absf(_my_lat - o.lat) < _hw + o.hw - BLOCK_OVERLAP - 0.1
			else: push = _hits(ai, o)
		var vp := BLOCK_PUSH_V if push else (BLOCK_GRAVEL_V if off_road() else BLOCK_PASS_V)
		var room: float = maxf(o.gap - CarModel.POS_SCALE * maxf(v, 0.0) / CarModel.TICK, 0.0)
		var allow := sqrt(vp * vp + 2.0 * a * room / CarModel.POS_SCALE)
		var dec := 0.0
		if v > vp and v >= allow - 0.5: dec = minf(CarModel.POS_SCALE * (v * v - vp * vp) / (2.0 * maxf(room, 0.5)), 12.0)
		_set_cap(allow, dec, "blocked: push" if push else "blocked: pass")
		if push and o.gap <= HIT_GAP: pushing = true; _push_cars.append(o.car)
		# standing right behind it with a stage 1 / 2 path beside it that cannot be steered onto from here: back up
		if push and _blk_pass and plan == Plan.PASS and absf(v) < BLOCK_BACK_STAND and o.gap < BLOCK_BACK_NEAR and not backing:
			backing = true; _back_ticks = 0; backs += 1
	if pushing: push_ticks += 1
	_push_watch(ai)

## Per tick of a blocked road: does the push move anything (BLOCK_PUSH_DEAD)? The time counts only while pushing (in
## contact with a car the AI drives into, _block_caps); the window starts anew when the AI got BLOCK_PUSH_MOVE further
## along the road or a pushed car moved that far (a car that yields, however slowly, is pushed on: STUCK_BLOCKED stays
## the outer limit). Without a push for BLOCK_CLEAR s (backing up, waiting, a path past) the window is dropped: waiting
## behind a blocked road never counts.
func _push_watch(ai: AiDriver) -> void:
	if not pushing:
		_pd_free += 1
		if _pd_free > roundi(BLOCK_CLEAR * CarModel.TICK): _pd_reset()
		return
	_pd_free = 0
	var n := ai.road.node(int(floorf(_f)))
	var moved := is_nan(_pd_prog) or (ai.progress - _pd_prog) * ai.slen[n] > BLOCK_PUSH_MOVE
	for c: CarModel in _push_cars:
		if not _pd_pos.has(c): _pd_pos[c] = c.pos
		elif c.pos.distance_to(_pd_pos[c]) > BLOCK_PUSH_MOVE: moved = true
	if moved:
		push_dead_t = 0.0; _pd_prog = ai.progress; _pd_pos.clear()
		for c: CarModel in _push_cars: _pd_pos[c] = c.pos
	else:
		push_dead_t += 1.0 / CarModel.TICK

func _pd_reset() -> void:
	push_dead_t = 0.0; _pd_free = 0; _pd_prog = NAN; _pd_pos.clear()

## Per tick while the AI backs up (AiDriver.tick drives: R, the wheel straight): until its front bumper is
## BLOCK_BACK_GAP from the nearest standing car in its lane, at most BLOCK_BACK_T s, not into a car behind
## (BLOCK_BACK_REAR), not off the tarmac; ended also when the road is free again. Then the plan is dropped: _block_plan
## plans from the new place (its merge with that room, _block_merge).
func _back_up(ai: AiDriver) -> void:
	_back_ticks += 1
	_pd_reset()                        # (backing up is no push: BLOCK_PUSH_DEAD's window starts anew after it)
	why = "blocked: backing up"
	var gap := INF; var rear := INF
	for o: Dictionary in obs:
		if absf(_my_lat - o.lat) >= _hw + o.hw: continue
		if o.d > 0.0 and _slow(o): gap = minf(gap, o.gap)
		if o.d < 0.0: rear = minf(rear, o.gap)
	if block > 0 and gap < BLOCK_BACK_GAP and rear > BLOCK_BACK_REAR and ai.car.surface == 0 \
			and _back_ticks <= roundi(BLOCK_BACK_T * CarModel.TICK): return
	backing = false
	_blk_pass = false
	if plan != Plan.NONE: _set_plan(ai, Plan.NONE, 0.0, null, MOVE_ACCEL)

## Following: the nearest car ahead in the planned corridor caps the speed (see the class description).
func _follow(ai: AiDriver, v: float) -> void:
	# (a blocked road's standing cars: never the follow cap, which would stop the AI; _block_caps)
	var bl := _blocker(ai, null, block > 0)
	if bl.is_empty(): return
	if plan == Plan.PASS and bl.car == plan_car and _ev.x > 0.0:
		# evading it (_hurry): only the braking the move needs, not following; another car in the way is still followed
		# (2026-12-08: crossing behind the player's neighbour while evading the player, the AI hit it; case e as it was)
		if _ev.y > 0.0: _set_cap(v - _ev.z, _ev.y, "evade")
		bl = _blocker(ai, plan_car, block > 0)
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
	# (vo < 0: a car coming the other way or reversing; its approach is part of the closing the cap and the braking
	# plan for. Until 2026-12-09 it counted as standing at the gap now: the AI was still driving when it arrived)
	var a := maxf(FOLLOW_BRAKE * ai.brake_eff(maxf(v, 1.0)), 1.0)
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
	# (a standing car, below HELD_DV, is not pulling away: the AI standing behind it inside the margin, its speed 0 as
	# the leader's, got 0 as the cap now and then, the pedals' holding throttle with it, and crept into the car within
	# 10 s; seen 2026-12-09 once it waits there instead of being recovered after 4 s)
	if vo >= v and vo > HELD_DV and gap > 0.0: c = maxf(c, v)
	var own := _own(ai, v)
	if c < v + HELD_DV:
		_held_car = bl.car; _held_tick = _ticks
		if c < own - HELD_DV: _hu_car = bl.car; _hu_tick = _ticks           # held up below its own target (_held_up)
	# the reserve's hold (_reserve): the cap keeps the AI below its own target, binding or not (behind a car at a steady
	# speed the AI's pedals settle a few tenths below the cap: c < v + HELD_DV flickered, pb1 at 48 m/s)
	if c < own - HELD_DV:
		if _rs_car != bl.car or _ticks - _rs_tick > 2: _rs_since = _ticks; _rs_vs.clear()
		while _rs_vs.size() <= _ticks - _rs_since: _rs_vs.append(bl.v)       # a tick or two without the cap: this speed
		_rs_car = bl.car; _rs_tick = _ticks
	var dec := 0.0
	if v > vo and v >= c - 0.5:
		dec = minf(CarModel.POS_SCALE * (v - vo) * (v - vo) / (2.0 * maxf(room, 0.5)), 12.0)
	var sq_brk := cap_brake if cap_brake < INF else 0.0               # the squeeze's lift / impulse set before
	follow_cap = c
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
	if plan == Plan.NONE: _merge_cap(ai, v); return
	# a running tuck-in, up to the place it is behind the car by: the side path beside that car is not driven into the
	# corner, its curve limits there do not count (they pulsed the brake on the way)
	if _tk_car != null and plan == Plan.SIDE and plan_car == _tk_car and _dist(ai, _f, _tk_f) > 0.0: return
	# a defence never costs speed by the pedals (owner 2026-12-08): a short lane change at MOVE_ACCEL on the approach;
	# in / into a corner (owner's rule 2, 2026-12-09) its tighter line's curve limits apply, chosen within DEF_LOSS
	if plan == Plan.DEFEND and not _def_grip_on: return
	var a := maxf(0.8 * ai.brake_eff(maxf(v, 1.0)), 2.0)
	var horizon := minf(CarModel.POS_SCALE * v * v / (2.0 * a) + 20.0, 300.0)
	var i := int(floorf(_f)) + 1
	var d := ai._line_dist(float(i)) - ai._line_dist(_f)
	if ai.road.closed: d = fposmod(d, ai.cum[ai.road.count - 1] + ai.slen[ai.road.count - 1])
	var best := INF; var bdec := 0.0
	var gravel := off_road()
	while d <= horizon:
		if not ai.road.closed and i >= ai.road.count - 1: break
		var n := ai.road.node(i)
		# a pass path: the line's curvature + the path's own against it (none where it follows the line); else the constant
		# lateral's
		var kt: float = ai.curv[n] + float(_pp.dk.get(n, 0.0)) if (plan == Plan.PASS or plan == Plan.SIDE) and not _pp.is_empty() else k_lat(ai, i, plan_t)
		# a defence: the line, held at plan_t only where the line is further from the defended side; until its end
		if plan == Plan.DEFEND:
			if not is_nan(plan_end) and _dist(ai, float(i), plan_end) < 0.0: break
			if not _def_cap and _def_s * (plan_t - ai.line_off[n] - ai.offset) <= 0.0: kt = ai.curv[n]
		# a blocked road's gravel path: where it is off the tarmac the curve limit with the shoulder's grip (v^2 ~ grip),
		# also where the path only follows the line's own curve
		var sg := 1.0
		if gravel:
			var x := _plan_lat(ai, float(i), false)
			if x - _hw < -ai.road.verge_l[n] or x + _hw > ai.road.verge_r[n]: sg = sqrt(minf(float(ai.car.surf_shoulder.grip), 1.0))
		if absf(kt) > absf(ai.curv[n]) + 2e-4 or sg < 1.0:
			var vc := ai.v_curv_eff(kt, n) * sg
			var allow := sqrt(vc * vc + 2.0 * a * d / CarModel.POS_SCALE)
			if allow < best:
				best = allow
				bdec = CarModel.POS_SCALE * maxf(v * v - vc * vc, 0.0) / (2.0 * maxf(d, 1.0)) if v >= allow - 0.5 else 0.0
		d += ai.slen[n]; i += 1
	path_cap = best
	if best < INF: _set_cap(best, bdec, "path")

## The merge back's path cap (2026-12-09): where a merge back holds its lateral (AiDriver.merge_held: the base swept away
## from the car's side, the merge keeps the lateral it started at or the tarmac's edge), the curve of that lateral limits
## the speed as a plan's path does (_path_cap; the braking run-up the same). Elsewhere a merge never costs speed (the
## line's profile: the quintic's own curve is within REJOIN_ACCEL / MOVE_ACCEL).
func _merge_cap(ai: AiDriver, v: float) -> void:
	if ai.rj_len <= 0.0 or is_nan(ai.rj_x0): return
	var a := maxf(0.8 * ai.brake_eff(maxf(v, 1.0)), 2.0)
	var horizon := minf(CarModel.POS_SCALE * v * v / (2.0 * a) + 20.0, 300.0)
	var i := int(floorf(_f)) + 1
	var d := ai._line_dist(float(i)) - ai._line_dist(_f)
	if ai.road.closed: d = fposmod(d, ai.cum[ai.road.count - 1] + ai.slen[ai.road.count - 1])
	var best := INF; var bdec := 0.0
	while d <= horizon:
		if not ai.road.closed and i >= ai.road.count - 1: break
		var n := ai.road.node(i)
		var t := ai.merge_held(float(i))
		if not is_nan(t):
			var kt := k_lat(ai, i, t)
			if absf(kt) > absf(ai.curv[n]) + 2e-4:
				var vc := ai.v_curv_eff(kt, n)
				var allow := sqrt(vc * vc + 2.0 * a * d / CarModel.POS_SCALE)
				if allow < best:
					best = allow
					bdec = CarModel.POS_SCALE * maxf(v * v - vc * vc, 0.0) / (2.0 * maxf(d, 1.0)) if v >= allow - 0.5 else 0.0
		d += ai.slen[n]; i += 1
	path_cap = best
	if best < INF: _set_cap(best, bdec, "merge")

func _set_cap(c: float, dec: float, what: String) -> void:
	if c < cap:
		cap = c; cap_dec = dec; why = what; cap_brake = INF; cap_add = 0.0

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
	# a defence that ends (or becomes the alongside plan): that attack had its one move
	if plan == Plan.DEFEND and kind != Plan.DEFEND: _def_lock = plan_car; _def_lock_f = _def_cend; _def_last = plan_car; _def_on = 0
	if kind == Plan.PASS and (plan != Plan.PASS or plan_car != c): _pa_d.clear()     # a new pass: its own gain window
	_pass_out = false
	plan = kind; plan_t = t; plan_car = c
	if kind != Plan.DEFEND: _def_grip_on = false; _def_cap = false
	_pp = path if kind == Plan.PASS or kind == Plan.SIDE else {}
	# the lazy line (AiDriver "Lazy line") gives way to a plan; a plan that ends keeps its side where the stretch allows
	if kind != Plan.NONE: ai.lz_on = false
	elif not is_nan(was): ai.lazy_resume(_f, was)
	var nw := ai.base_shift(_f)
	ai.rc_jump(_f, old.x - nw.x, old.y - nw.y, accel, kind == Plan.NONE)
	moves += 1

## One line for main.gd's debug text (F3).
func text() -> String:
	return "Opponent racecraft: %s%s%s   cap %s%s   defend %s   passes %d  defends %d  moves %d  honks %d%s" % [
		PLAN_NAMES[plan], ((" %+.1f m" % plan_t) + ((" (%s, door %.2f m)" % [def_why, def_d]) if plan == Plan.DEFEND else "")) \
			if plan != Plan.NONE else "", (" [blocked: %s]" % BLOCK_NAMES[block]) if block > 0 else "",
		("%.0f m/s" % cap) if cap < INF else "-", (" (%s)" % why) if why != "" else "",
		"on" if defend else "off", passes, defends, moves, honks, "   HONK" if honking else ""]
