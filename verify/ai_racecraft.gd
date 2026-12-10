extends SceneTree
# Headless check of the AI's racecraft (ai_racecraft.gd, docs/AI_DRIVER.md "Racecraft"): the AI (Viper, strength 0.85;
# cases p, q, t, u: CZR1 at AiDriver.STRENGTH_DEFAULT, partly on AL2) with scripted other cars on AL1. A scripted car is a CarModel moved kinematically along the road (fractional node,
# lateral m right of the node line, speed; the position advances 1.25 x v like every car, 0x41241), so the AI and the
# collisions see it like any car. Ticks as main.gd's lockstep: the scripted cars, the AI, then CarCollision.step (the
# AI's contact() for its contacts). The AI first drives SETTLE_TICKS alone from its place on the line, then the
# scripted cars appear relative to it.
#   cf along_f    racecraft's along-track coordinate (TrackRoad.along_f, used for the gaps since 2026-12-09) stepped a
#                 whole lap of AL2 and TR1 at CF_OFFS m beside the centre line (geometry only, no cars): its per-tick jump
#                 against the stepped place below CF_JUMP (node_f's way: AL2 0.26 / 0.53 m at 3 / 6 m); a missing track:
#                 SKIP (printed)
#   a  straight   a car on the AI's line at 30 m/s ahead on the straight (nodes 230 ...): the AI passes, 0 contacts
#   x  hop        as a; once the pass path is X_SHIFT m off the line the AI is in the air for 2 / 6 ticks (X_AIR;
#                 CarModel.on_ground forced false before those ticks: a hop cannot be placed with the kinematic cars and
#                 the track data): 2 (a hop, below AiDriver.REJOIN_AIR_TICKS): the plan stays (the same pass, no plan
#                 change); 6 (a flight): it ends; either way the steering reference at the car moves at most X_JUMP m in
#                 one tick until X_WATCH ticks after (before 2026-12-09 the plan was dropped without a merge on the first
#                 tick in the air: 1.5 / 1.8 m), passed, 0 contacts
#   y  squeeze    the squeeze's lift / brake impulse against the profile's own braking (AiDriver.inputs, 2026-12-09): the
#      brake      AI alone from node 985 into the braking zone of the right-hander at 1055, a squeeze's cap set by hand (its
#                 speed - SQUEEZE_LIFT_DV, the brake pedal limited to 0 / SQUEEZE_BRAKE): on the straight the lift is
#                 throttle 0, brake 0 and the impulse pedal 51; in the braking zone (at least Y_TICKS ticks with the pedal
#                 >= Y_BRAKE without the cap) the pedal with the cap is never below the pedal without it (Y_TOL; before:
#                 the lift replaced the profile's braking, -95 of 95)
#   b  corner     a car on the AI's line at 30 m/s just before the right-hander at node 1055: passes or waits; light
#                 contacts allowed since owner's rule 1 (2026-12-09: the AI ahead no longer evades the passed car, which
#                 follows its racing line into the AI's rear: 1 contact, impulse 0.29; before: 0; since the pass ends
#                 at rule 1 with DEF_ROOM to a car still at its rear, 2026-12-09: 0 again)
#   c  narrow     two cars side by side at 25 m/s on the 10 m road (nodes 390 ...), no room beside them: the AI follows
#                 tight (bumper gap at the end FOLLOW_GAP_MIN ... FOLLOW_GAP_MAX m; before 2026-12-08 it kept 4 m + 0.5 s
#                 = 16.5 m), no full stop, 0 contacts
#   v  blocked    the blocked road (owner 2026-12-09: speed has priority again, a complete standstill is never an
#                 option; AiRacecraft "Blocked road"). Standing scripted cars V_AHEAD m ahead of the AI at 40 m/s (they
#                 are kinematic: a push does not move them):
#      tight      two abreast on the 10 m road as c (lateral +- 1.8 m: 2.24 m to the verge, too little for the car +
#                 PASS_MARGIN in the usable range): the normal pass finds nothing, the follow cap brakes; after
#                 BLOCK_TIME the escalation takes stage 1 (a tight gap on the tarmac): past them within V_PAST s, never
#                 standing longer than V_STAND s, never on the shoulder, no wall, no recovery, no crash. (Until
#                 2026-12-09 it waited behind them for ever.)
#      gravel     four abreast closing the tarmac (+- 1.25, +- 3.75 m: 0.58 m between them, 0.29 m to the verges), the
#                 shoulders free: stage 2, a path over the gravel between the car and the wall: past within V_PAST s,
#                 on the shoulder, no wall tick, no recovery, no crash
#      wall       three standing across the road, wall to wall (16 m between the walls; +- 5.1 m and the middle, turned
#                 90 degrees: 0.58 m between them, 0.64 m to the walls): no path: stage 3, it drives into them at
#                 BLOCK_PUSH_V or less (contact, impulse below V_PUSH_J, no crash) and keeps pushing with the throttle on;
#                 the push moves nothing (kinematic cars): the recovery AiRacecraft.BLOCK_PUSH_DEAD s after the push
#                 stalled (not before, at most V_DEAD_TOL s later than that after the first contact, before
#                 AiDriver.STUCK_BLOCKED; until 2026-12-09 only after STUCK_BLOCKED 10 s): beyond them (RECOVER_GAP
#                 ahead), racecraft's state dropped, it drives on without a contact
#      creep      as wall, the three cars creeping away along the road at V_CREEP_V (a car that yields slowly): the AI
#                 keeps pushing behind them for the whole run (V_SECONDS), no recovery, no crash, no wall
#      gap        two cars abreast in the middle with a gap between them V_GAP_NARROW m narrower than the AI, two more
#                 outside them V_GAP_OUT m apart (the tarmac otherwise closed; the shoulders free). The overlap is one
#                 budget for the whole gap (owner 2026-12-09: AiRacecraft.BLOCK_OVERLAP in total, not per car):
#                 (0.2 m narrower, out of the check since 2026-12-10: stage 1 through the gap, its target in the gap's
#                 middle (V_GAP_MID), past within V_PAST s, no crash, no recovery, never on the shoulder); 0.5 m narrower: never stage 1 (until
#                 2026-12-09 taken: 0.3 m per car), over the gravel past them instead, no recovery, no crash, no wall
#      stop       two abreast as tight, V_STOP_AHEAD m ahead at V_STOP_V, braking to a stop from V_STOP_T s on (the AI
#                 follows them down, nose to tail): standing there the stage 1 path cannot be steered onto, it backs up
#                 (AiRacecraft.backing: R) and drives round: past within V_STOP_PAST s after they stand, standing at most
#                 V_STAND s, light contacts only, no wall, no shoulder, no recovery
#      grid       the start: the AI standing on its line (N, the countdown's hold for V_GRID_HOLD s), a car standing
#                 V_GRID_GAP m in front of its bumper in its lane. The car launches at the green light (V_GRID_ACC):
#                 no escalation at all, no contact. The car stays where it is (stalled): none before the green light +
#                 BLOCK_TIME, then it gets past (no recovery)
#      (regression: c, a road closed by cars at 25 m/s, 15 m/s below the AI: no escalation; verify/ai_start.gd: the grid)
#      --case=vx  exploration (no check): --mode=tight|wall|mid|line (two abreast, three across wall to wall, one across
#                 the middle, one on the AI's line) + "free" (real cars with nobody at the wheel instead of scripted
#                 ones: they can be pushed) --ahead=<m> --v0=<m/s> --node=<AI start>
#   z  oncoming   two cars abreast (as c) Z_AHEAD m ahead coming towards the AI (40 m/s) at Z_V (facing the AI's way,
#                 moving backwards along the road): the AI is standing (at most Z_VMAX) when their bumpers are Z_GAP from
#                 its own (2026-12-09: the follow cap counts a negative speed of the car ahead; before, it took them as
#                 standing at the gap now and was still at 2.2 m/s then), no wall, no shoulder, no recovery
#   d  alongside  a car held beside the AI (right of it, 0.9 m between the sides) where the line swings to the right
#                 (nodes 20 ... 80): the AI does not steer into it (gap between the sides >= SIDE_GAP_MIN), 0 contacts
#   e  horn       the player's car (and a car beside it, both HORN_LAT from the middle: no room) 2 m in front of the AI, both slowing from its speed to
#                 70 % of it, from HORN_PULL_T s on pulling away at HORN_PULL_A: the AI honks while close (honk lengths
#                 5 ... 19 ticks, a new one only when the last has ended, checks every 4 ticks; the last honk of a series
#                 may be cut), series of at most HORN_BURST s with at least HORN_COOLDOWN s between them (two series:
#                 close for longer than burst + cooldown), none once the gap is open (last HORN_QUIET s); the same with a
#                 car that is not a player: no honk
#   f  defend     a faster car 15 m behind before the right-hander at node 1055 (it follows the AI's line, brakes for the
#                 AI): defend on: at most one defend, at most DEF_REVERSALS direction changes of the steering reference
#                 against the line (REV_HYST) up to DEF_END, 0 contacts; defend off: no move, the same path as without the
#                 other car (OFF_SAME). Since the door-closing defence (2026-12-08): no defend (the AI's line at the braking
#                 point, about node 1011, is on the inside already: the door is closed; before: one, 4.7 m inside)
#   w  wiring     an Opponent set up as main.gd does (race_cars, humans, prepare()): rc.others = the player's car,
#                 rc.players = the human (the earlier bug: only this check filled rc.others, the game's AI ignored the player)
#   g  straight   a car 50 m ahead on the AI's racing line (nodes 229 ...) brakes from the AI's speed at STOP_DECEL
#                 towards a standstill where the line crosses the middle of the road (about node 316): the AI passes,
#                 its speed stays above STOP_VMIN of its start speed (before: stale pass target, followed to a stop)
#   h  standing   a car standing in the middle of the road (node 512) 275 m ahead, the AI at 63 m/s: passes, no braking
#   i  corner     as g from node 1029, just before the corners at 1055 ... 1090 (reference speed: the lower of the
#                 start speed and the AI's own minimum there without the other car)
#   Every car of g / h / i: passed, 0 contacts; i (the car swerves into the AI's side as the AI passes it, owner's
#   squeeze rules 2026-12-08): light contacts allowed (impulse below AiDriver.CONTACT_LIGHT_J, no crash) and no squeeze
#   lift / brake while the AI is ahead (its front bumper ahead of the car's centre).
#   j  cut-in     the AI passes a slower car (36 m/s, on the AI's line, AL1 straight from node 220); when the AI would
#                 reach it within dt + the move time, the car moves into the AI's pass target (smoothstep, at most
#                 CUT_ACCEL across, at least CUT_T) and is there dt = 1.0 / 0.6 / 0.3 s before the AI reaches it: the AI
#                 takes another gap, passed, 0 contacts; for dt > CUT_HARD its speed from the cut on stays above CUT_VMIN
#                 of its speed at the cut (or its own minimum without the car over the same ticks)
#   k  cut-in     the same before the right-hander at node 1055 (car at 42 m/s from node 1020, at most CUT_SHARE of the
#                 AI's profile, so it slows for the corners too)
#   l  squeeze    a car beside on the right (0.9 m between the sides, AL1 straight from node 214, the AI's line at the
#                 left edge of the usable range) moves slowly across (SQ_VLAT) until it takes SQ_OVER m of the AI's place at
#                 the edge of the tarmac (AiDriver.EDGE_MARGIN from the verge) and stays level (its speed the AI's, at least
#                 the start speed): level = the AI ahead (its front ahead of the car's centre): it holds its track at the
#                 edge on the throttle (light contacts allowed: owner's rules), no lift, no brake, keeps its speed (v min
#                 >= SQ_VKEEP of the start), never on the shoulder, no crash
#   m  cut-in     a car beside on the right, its centre SQM_AHEAD m ahead (the AI behind), cuts across fast (smoothstep
#                 over SQM_T s, peak about 4 m/s) until it takes SQM_OVER m of the AI's place at the edge: strong, the AI
#                 lifts and at most the minimal impulse (brake pedal <= AiRacecraft.SQUEEZE_BRAKE, v min >= start -
#                 SQUEEZE_LOSS), light contacts allowed, never on the shoulder, no crash. Mirrored: the car level
#                 (SQM_BEHIND, the AI ahead), the same fast move but taking only SQ_OVER (a scripted car cannot be pushed
#                 back): the AI holds the throttle as in l
#   n  cut-in     a car beside the AI's line, its rear N_GAP m ahead of the AI's front, cuts across in N_T s until it
#                 overlaps the AI's lane by N_OVER m (AL1 straight from node 220), N_DV faster than the AI: the AI never
#                 brakes and the follow cap never asks for less than its speed (owner 2026-12-08: no braking without a
#                 collision threat); N_DV slower: the AI, held up behind it after the cut, passes it (2026-12-08: held up
#                 = a gap every tick, no PASS_DV; from d48d608 until then it followed to the end); 0 contacts
#   o  pulls away a car on the AI's line PULL_GAP m ahead on the AL1 straight (from node 220), always at least PULL_DV0
#                 m/s faster than the AI, its speed rising by PULL_A m/s^2 (the AI's profile there is its top speed, so the
#                 car is "slower than the profile" all the time): the AI plans no pass (2026-12-08: a pass needs closing),
#                 stays within PULL_LAT m of its path (the line, or the side the lazy line holds), never brakes, 0 contacts
#   rb rubber     racecraft under the rubber band at full effect (all other cases run with it off): ahead (AL1
#      band       straight from node 400, a player RB_X_BEHIND m behind fed in) at its capped speed (AiDriver.rb_cap)
#                 behind a car on its line RB_X_DV below that cap (far below the uncapped profile): no pass plan, 0
#                 contacts (before 2026-12-09 racecraft compared with the uncapped profile: held up, it planned a pass it
#                 could not complete); behind: racecraft's curve limit (AiDriver.v_curv_eff, _path_cap / _gains) at the
#                 line's own curvature not below the boosted profile anywhere in AL1's corners up to the finish (before: the unboosted
#                 v_for_curv, up to several m/s below it: a pass / side path braked below the profile)
#   p  defend     the door-closing defence (owner's decision 2026-12-08, replacing the racing line shifted over the
#                 whole approach). CZR1 (default strength) at its profile speed, alone for P_SETTLE ticks, then one scripted
#                 car behind it, placed against the AI's own track (AiRacecraft.track_at) and its speed. Each sub-case:
#                 the number of defends, the side, the AI within P_DONE m of its target when the plan ends, no re-target
#                 (no weaving), 0 contacts, walls / shoulder no more than alone; the largest lateral difference from the
#                 run alone is printed. (a) a close follower P_GAP m behind in the AI's track, as fast, AL2 700 ... 900
#                 (the left-hander from 858, braking from about 822) and AL1 990 ... 1100: 0 defends. (b) the same
#                 follower heads P_OUT m towards the corner's inside: AL2 from P_B_HEAD (the AI still on its lazy side on
#                 the inside: it stays there instead of crossing) and AL2 from P_B2_HEAD before the right-hander at 1280:
#                 1 defend each, to the inside. (c) a car P_C_GAP m behind closing at P_C_DV in the AI's track (from
#                 P_KEEP at the AI's speed - 1): 1 defend (fast attacker). (d) a car P_D_GAP m behind closes at P_D_DV from
#                 P_B_HEAD on, heading P_D_OUT to the inside: 1 defend to the inside, pulled out (since the trigger's reach,
#                 2026-12-09; before: 0, at the AI's rear by then). The scripted car holds its lateral once its front is
#                 past the AI's rear (ahead, the AI's track would steer it into the AI). (e) AL1 straight
#                 400 ... 560: the close follower pulls out of the AI's track to the left at P_E_T0, to the right at
#                 P_E_T1: exactly one defend, to the left. (f) as b at AL2 858, the close follower closing at P_F_DV
#                 (its gap held by the script, its speed reads faster; owner 2026-12-09: a close attacker closing fast is
#                 moved against while its nose is still DEF_NOSE behind when the move is done; before: always "late"):
#                 P_F_GAP and P_F_NEAR behind: 1 defend to the inside (the AI holds the inside it is on; P_F_NEAR: until
#                 2026-12-09 0, "nose"). (g) as e, the follower pulling out P_G_OUT to the left while really closing at
#                 P_F_DV from P_G_GAP: 1 partial defend (owner's rule 2, 2026-12-09: the door closed as far as leaves
#                 DEF_ROOM to its side; before: 0, "nose", it went past), the attacker lifts, 0 contacts. (i) the same
#                 from P_I_GAP: 1 partial defend. (j) a car P_J_OVER over the AI's rear (its front behind the AI's
#                 centre), P_J_SIDE beside it, as fast, its lateral held: 1 defend "beside the rear", the room taken down
#                 to DEF_ROOM (+- P_J_ROOM), no contact. (k) the same really alongside (P_K_BACK behind centre to centre):
#                 0 defends, the alongside rule leaves it room (side gap >= SIDE_GAP_MIN). (l) AL1 990 ... 1100, an
#                 attacker P_L_GAP behind closing at P_L_DV heads P_L_OUT to the inside of 1055 from P_L_HEAD: a defence
#                 to the inside, its front never past the AI's centre, the AI's v min at most P_L_LOSS below alone.
#                 (h) trigger 1's reach (owner 2026-12-09: it grows with the attacker's surplus): AL1 straight from 400, a
#                 car pulled out P_G_OUT to the left from the start, P_H_GAP + P_H_T s of its closing behind, closing at
#                 each of P_H_DV m/s until P_H_KEEP: the AI's 5.3 m lane change starts at about _def_reach and is done
#                 (within P_DONE of its target) with the car still DEF_NOSE behind: "move" (printed: the gaps; before: no
#                 move for any of them), 1 defend, 0 contacts.
#                 Until 2026-12-08 p checked the shifted-line defence's grip
#                 budget and speeds on AL1 520 ... 690 and 990 ... 1075.
#   q  AL2 mid    CZR1 (default strength) on AL2 (10 m road, many corners); a car holds the middle of the road (variant:
#                 Q_LAT_OFF m right of it) from node Q_NODE, Q_DV below the AI's profile at its place (2026-12-08, owner: the
#                 AI stayed behind him in the middle of AL2 although it could squeeze by; the pass target was a constant
#                 lateral, its path cap dropped the AI to the car's speed in the corners and it switched sides 3 times).
#                 Expect: passed within Q_PASS_T s of the car's appearance, at most Q_SWITCH side changes, no racecraft path
#                 cap below the car's speed + Q_CAP_DV while near it, 0 contacts, no shoulder / wall / recovery. From node
#                 300 again since the margin rule adds the AI's expected tracking error (AiRacecraft.ERR_GRIP, 2026-12-08);
#                 at 320 the pass through the S-bend 384 ... 393 still touches the car (known limit). --qnode= / --qlat=:
#                 another start node / only this lateral (exploration)
#   r  gap opens  two cars abreast (as c: no room beside them) R_GAP m ahead on the AL1 10 m road (from node R_NODE),
#                 at the AI's start speed R_V (not PASS_DV slower than the AI: only being held up behind them triggers
#                 the pass); after R_T0 s they drift R_SHIFT m across together within R_DRIFT s, which opens a tight gap
#                 on the other side (owner 2026-12-08: always look for a gap when held up, react at once). Expect: the
#                 pass starts at most R_REACT s after the gap is open (the AI's place beside the near car within the
#                 usable range, PASS_MARGIN to it), the AI past that car within R_PAST s, 0 contacts
#   s  inside     a car appears S_AHEAD m ahead of the AI before the left-hander at AL1 655 ... 679 (15 m road, 145 m long:
#                 longer than LONG_CORNER, so the outside is the preferred side) on the inside line (the AI's line S_IN m
#                 to the left, at most to the usable range's edge), S_DV below the AI's profile (the AI a bit faster), out
#                 of the corner speeding up at S_ACC at most, from the corner's end holding its lateral (owner 2026-12-08:
#                 the AI planned its pass around the outside, longer and slower). Expect: no pass plan on the outside
#                 before the corner's end whose path speed (the profile and its curve limit) is below the car's (the
#                 profile - S_DV) anywhere in the corner, no racecraft path cap below the AI's speed in the corner, passed
#                 (10 m ahead) after the corner and before node S_PASS_NODE, 0 contacts, no shoulder / wall / recovery
#   m1 just      the owner's log (2026-12-09, marker 1): a car passes the AI on the AL1 straight (M1_OVER_DV faster,
#      passed    M1_LAT m beside its line, defend off); once M1_GAP m ahead it is M1_DV slower (the log: 1.5 m/s) for
#                M1_SLOW_T s while it moves back onto the AI's line, then as fast as the AI was. Expect: no pass of it that
#                runs longer than M1_PASS_T (none, or aborted: it no longer gains), from M1_SETTLE s on the AI's lateral
#                within M1_OFF of its run alone at the same node (before: a pass at 1.6 m/s, 4.9 s, 5.2 m off), 0 contacts;
#                both within PASS_BACK_T after it got past (_passed_at): later the reserve rule may pass it (reported)
#   m2 pass,     the owner's log (marker 2): the AI passes a car (M2_V on its line from M2_F0, as b) in the braking zone of
#      then      AL1 1055; once the AI is ahead (the car's front OWN_HYST behind the AI's centre) the car follows close
#      follow    behind as fast as the AI (at least M2_GAP_MIN, to its line at M2_LAT_V once it no longer overlaps).
#                Expect: the pass plan over within M2_END_T (or only DEF_ROOM to a car still at the AI's rear); from
#                M2_MERGE_T s on the AI's lateral within M2_OFF of its run alone, at most M2_LOSS slower than alone at the
#                same node (before: the pass held until 18 m ahead, never; 4.3 m off, 2.7 m/s slower); light contacts only
#   t  follow lap a whole lap of AL1 and AL2 (CZR1 from node T_NODE), a car closing at T_DV to T_GAP m behind and
#                 following there in the AI's own track (T_TRACK; owner 2026-12-08: merely following triggers nothing):
#                 at most T_DEFENDS defends, the AI's lateral at every node within T_LAT m of its run alone. With the
#                 shifted-line defence (e48beea; the follower on the racing line): AL1 8 / AL2 24 defends, 6.3 / 7.2 m
#   u  follower   a follower U_GAP m behind (bumper gap), U_DV m/s faster while further back, then as fast, in the AI's
#                 own track but U_OFFS m beside it (both sides; owner 2026-12-08, AL1 ~604: a follower a little to the side
#                 counted as alongside from SIDE_LONG back and its place held the AI up to 7 m off its line, onto the
#                 outside of the corner; a car behind is alongside only once its front reaches the AI's rear), on AL1
#                 U_NODE ... U_END and a whole lap of AL2, defend off (a follower out of the AI's track towards a corner's
#                 inside is an attack, case p b): no side move, the AI's lateral at every node within U_LAT m of its run
#                 alone, 0 contacts, walls / shoulder no more than alone. Before the fix 6 of 8 failed: side moves AL1
#                 +2.5 / -2.5: 51 / 6 (13.2 / 3.4 m off its run alone; +-1.2 passed), AL2 +1.2 / -1.2 / +2.5 / -2.5: 17 / 25
#                 / 273 / 263 (0.8 / 2.8 / 13.9 / 11.6 m)
#      beside     (--case=ub; uf: the follower part only) a car alongside the AI (U_B_BACK m behind centre to centre, its
#                 front ahead of the AI's centre: really alongside, owner's rule 3; until 2026-12-09 it came up from 5 m
#                 behind, now the AI's own line by rule 1, case oa), as fast, on its own path U_B_W m beside the AI's
#                 racing line, inside / outside,
#                 AL1 U_B_FROM ... U_B_END (owner 2026-12-08: alongside, the AI stays as close to its line as the
#                 clearance allows): the reference at most U_B_REF m and the AI U_B_EXCESS m further from the line than
#                 the clearance needs, at most 1 side move, 0 contacts. Before (constant lateral): 10.6 / 11.1 m beyond the
#                 need, 22 / 3 side moves, 81 / 0 contacts
#   oa own line   owner's situation A (2026-12-09, rule 1: the car ahead owns its line; the AI is ahead while the other
#                 car's front is behind its centre): CZR1 on AL1 545 ... 640 into the right-hander 604, an attacker from
#                 OA_GAP m behind in its track closing at OA_DV, from OA_HEAD m OA_OFF m to the corner's inside, up to
#                 OA_OVER m over the AI's rear; finding no room beside the AI's line (OA_LOOK) it drops back. Defend off / on:
#                 the AI never more than OA_OUT further out than alone, no alongside-rule plan against it, 0 contacts. Before:
#                 the alongside rule from the bumpers overlapping (+ the prediction of its move): 6.1 m to the outside at node
#                 628, v min 40 instead of 47 m/s. Defend on (owner's rule 2): a partial move to the corner's inside in the
#                 corner, DEF_ROOM to the attacker
#   ob own line   owner's situation B: the AL1 start (CZR1 from the grid, the countdown hold, the real launch), a car OB_OVER m
#                 over its rear, OB_SIDE m to the right, as fast: the AI no more than OB_OUT further left than alone. Before:
#                 the alongside plan all the way, 1.17 m to the left
#   tk tuck in   owner's decision 2026-12-09 (rest of marker 2): AL1 before the left-hander 1305 ... 1345, the AI on its
#                 line at the right edge, a car alongside on its left (centre TK_BACK ahead, TK_LAT), where the AI's line
#                 sweeps across: the AI lifts and tucks in behind it (bumper gap TK_GAP when done), off its line <= TK_OFF,
#                 v min within TK_VLOSS of alone, no brake beyond alone's and the impulse, 0 contacts. Before: the side path
#                 around the outside, 7.85 m off the line, v min 30.6 instead of 47.7 m/s, 62 m behind the car at the end
#                 As late as possible: on the throttle as alone until TK_LATE before the turn-in (TK_TURN), no on / off
#   ts no tuck    owner's log 2026-12-09 (CY1 start, "why would it lift when I am beside it on a straight?!"): (a) CY1 from
#                 the grid, LDIABL, the real launch, a car level with it in the next lane (TS_LANE), pulling away at TS_ACC:
#                 no tuck-in, its speed over TS_T s as in its launch alone (TS_DV); (b) AL1's straight at speed (TS_NODE,
#                 the log's AL1 235), a car alongside where the line sweeps across, as fast, drifting a little: no tuck-in, never off the
#                 throttle, speed as alone (TS_DV). Before: (a) lift at 1.2 m/s, (b) TUCK_BRAKE
#   mb merge back owner's log 2026-12-09 (AL2 381 ... 392): F512TR from the grid; from node MB_PLACE a car alongside on
#                 its right (MB_HOLD ahead) holds it left of its line at the right edge; from MB_CUT it pulls away
#                 (MB_DV) and moves left once MB_CUT_D ahead, while the line sweeps to the left edge. The merge back
#                 after the alongside plan: its reference never beyond both where it started and the line (MB_OUT),
#                 never on the shoulder, no wall, v min within MB_VLOSS of alone, plan changes until the merge back
#                 <= MB_PLANS. Before: the merge (line + decaying shift) ran 1.40 m beyond (log: to the gravel, 7.5 m
#                 left). A missing AL2 / F512TR: SKIP (printed)
#   s1 S-bend    owner's log A 2026-12-09 (AL2 345 ... 400): F512TR from the grid; a car S1_GAP behind on the inside of the
#                 left-hander 355 (S1_LAT) closes at S1_DV to S1_KEEP, from S1_CROSS crosses at S1_VLAT to the inside of
#                 380. The defence ends once it left that side (held after <= S1_HELD ticks), no new defence within
#                 S1_REARM ticks of the last one's end, off the line <= alone + S1_OFF, no brake beyond alone's (S1_BRK),
#                 v min within S1_VLOSS, 0 contacts. Before: held 23 ticks towards the left, 3.91 m off its line
#   s2 rear      owner's log C 2026-12-09 (AL2 343 ... 372): a car closes on the inside of 355 (S2_SIDE beside the AI's line)
#                 to S2_OVER m over the AI's rear, its lateral held, during an "in corner" defence: where the defence
#                 holds the AI towards it the gap between the sides >= DEF_ROOM - S2_ROOM, no contact. Before: 0.10 m,
#                 1 contact. A missing AL2 / F512TR / TSUPRA: SKIP (printed)
#   p1 reserve   owner 2026-12-09 (AL1 400 ...): the Viper held P1_GAP behind a car on its line at P1_V, its pass of it
#                 just aborted (stricter trigger, PASS_COOL_T running): a new pass within PASS_COOL_T + P1_START_T, the AI
#                 gets by, 0 contacts. Before: no pass at all (the stricter trigger wants a closing it never has)
#   pb1 / pb2    owner 2026-12-09 (AL1 PB_NODE ...): a car passes the Viper PB_OVER_DV faster from PB_LAT beside its line
#   pass back     until PB_GAP ahead, then moves onto its line and holds the AI's speed then (pb1: steady, PB_DV or more
#                 below the AI's own target) or speeds up at PB_ACC (pb2, above PASS_RESERVE_A). Expect pb1: no pass in
#                 the first PASS_BACK_T after it got past (the racecraft's _passed_at), then one within PB_START_T that
#                 gets by; pb2: no pass, the AI stays behind; 0 contacts. Before: pb1 no pass at all (a car that passed the
#                 AI stayed strict while near)
#   p2 chase     owner's log A 2026-12-09 (6271 ... 6475): a car P2_GAP ahead at P2_V drifts towards the AI at P2_VLAT
#                 once the pass runs: new targets (>= PASS_TOL) per pass <= P2_REPLANS, the AI beyond the first target
#                 <= P2_OFF, 0 contacts. Before: 12 new targets
#   (p: a scripted attacker at the AI's rear lifts where the AI's place or its planned path leaves it less than P_CLR
#   beside the AI (_no_room): a human sees the line of the car ahead coming; since rule 1 the AI no longer makes room)
#   Options for j / k (exploration): --vp= car speed, --at= its start (node), --beside= m beside the AI's line instead of
#   on it (it cuts into the AI's line), --cutt= / --cuta= move time / lateral acceleration limit.
# Scripted cars head along their own path (a lateral move shows in their velocity, as a driven car's would).
# Everywhere: no NaN, no wall ticks, no recovery, never on the shoulder; 0 contacts except i / l / m (light ones). --check: PASS / FAIL with the values.
#   Godot --headless --path . -s res://verify/ai_racecraft.gd -- [--check] [--trace] [--case=cf|a|x|b|y|c|d|v|z|e|f|w|g|h|i|j|k|l|m|n|o|rb|p|q|r|s|t|u|own|oa|ob|tk|ts|mb|s1|s2|p1|p2|pb|pb1|pb2]
const SETTLE_TICKS := 60
const FOLLOW_GAP_MIN := 0.2
const FOLLOW_GAP_MAX := 3.0
const SIDE_GAP_MIN := 0.3
const HORN_QUIET := 2.0
const HORN_PULL_T := 9.5           # e: s: the cars ahead pull away from here on ...
const HORN_PULL_A := 8.0           # ... at this many m/s^2 (kinematic)
const HORN_LAT := 1.8              # e: m from the middle of the road of the two cars abreast (as c: no room beside them)
const DEF_REVERSALS := 2
const REV_HYST := 0.5              # m: a lateral move against the line counts from this size on
const DEF_END := 1075              # f runs until the AI reaches this node (past the apex, about 1060)
const OFF_SAME := 0.01
const STOP_DECEL := 3.0            # m/s^2: g / i: the car ahead brakes to a standstill with this
const STOP_VMIN := 0.6             # g / h / i: the AI's speed stays above this share of its speed at the start ...
const CUT_DT := [1.0, 0.6, 0.3]    # j / k: the car is in the AI's pass lane this many s before the AI reaches it ...
const CUT_T := 1.0                 # ... after a move over at least this many s (smoothstep; peak 6 x move / time^2 m/s^2) ...
const CUT_ACCEL := 15.0            # ... but at most this lateral acceleration (m/s^2, smoothstep peak; a car at its grip)
const CUT_BESIDE := 0.0            # ... from this many m beside the AI's line (its path clear until then)
const CUT_SHARE := 0.9             # j / k: the car drives at most this share of the AI's speed profile (slower in corners)
const CUT_VMIN := 0.9              # j / k: the AI's speed stays above this share of its speed at the cut (1.0 / 0.6 s)
const CUT_HARD := 0.5              # s: a cut this close or closer (dt) only needs 0 contacts (the speed may be lost)
const SQ_VLAT := 0.5               # l: m/s across the slow squeeze
const SQ_OVER := 0.2               # l: m of the AI's place at the tarmac's edge it takes in the end
const SQ_VKEEP := 0.97             # l: the AI's speed stays above this share of its start speed (no dropping back)
const SQM_AHEAD := 4.0             # m: m's car this far ahead (centre to centre; 0.5 m of the cars' lengths overlap): the
                                   # AI's front (half length 2.26 m) behind its centre
const SQM_BEHIND := 0.0            # m: the mirrored m: level (the AI's front ahead of the car's centre)
const SQM_T := 0.8                 # s: m's move across ...
const SQM_OVER := 1.0              # ... until it takes this many m of the AI's place at the tarmac's edge
const N_GAP := 2.0                 # n: m bumper gap ahead of the AI when the car starts its move across ...
const N_T := 1.0                   # ... over this many s (smoothstep) ...
const N_OVER := 0.4                # ... until it overlaps the AI's lane (its line) by this many m
const N_DV := 3.0                  # n: m/s faster (slower) than the AI at the start, constant
const PULL_GAP := 15.0             # o: m bumper gap ahead at the start (within the pass trigger) ...
const PULL_DV0 := 2.0              # ... the car at least this many m/s faster than the AI ...
const PULL_A := 1.0                # ... its speed rising by this many m/s^2
const PULL_LAT := 0.3              # o: m the AI may be off its path
const PULL_SECONDS := 10.0
const P_NODE := 700                # p: AL2 start (on the long straight 644 ... 820, at the profile speed) ...
const P_END := 900                 # ... until the AI reaches this node (through the left-hander at 858, braking from ~822)
const P_GAP := 4.0                 # p: the close follower this many m behind (bumper gap), at the AI's speed
const P_B_HEAD := 775              # p b / d: from this node the car heads for the inside (left) ...
const P_B2_NODE := 1176            # p b: the same before the right-hander at AL2 1280 (braking from ~1246) ...
const P_B2_END := 1300
const P_B2_HEAD := 1195
const P_OUT := 1.5                 # ... this far from the AI's track (m), within 8 nodes
const P_SETTLE := 60               # p: ticks the AI drives alone at its profile speed before the other car appears
const P_CLR := 0.2                 # p: a scripted attacker at the AI's rear (the AI owns its line, owner's rule 1 2026-12-09):
                                   # where the AI's path comes closer to its side than this (_no_room) it drops back ...
const P_LOOK := 40.0               # ... (the AI's place or its planned reference over this many m) ...
const P_YIELD := 3.0               # ... at this many m/s slower than the AI ...
const P_BACK := 1.0                # ... to this bumper gap behind, and closes no more (a human lifts; a scripted car cannot be
                                   # pushed, so a contact would shove the AI onto the shoulder)
const P_DONE := 0.3                # p: m the AI may still be short of its target at the plan's end (the braking point)
const P_C_NODE := 700              # p c: AI start; a car P_C_GAP behind (bumper gap), P_C_DV faster, in the AI's track ...
const P_C_GAP := 75.0
const P_C_GO := 0                  # ... from this node on (0: at once)
const P_C_DV := 8.0
const P_KEEP := 6.0                # ... from this bumper gap on at the AI's speed - 1 m/s (it drops back: no contact)
const P_D_GAP := 10.0              # p d: a car this far behind closes at P_D_DV from P_HEAD on, heading P_D_OUT inside
const P_D_DV := 4.0
const P_D_OUT := 2.5
const P_E_NODE := 400              # p e: AL1 straight 400 ... 600 (the line at the right edge, no corner before 618)
const P_E_END := 560
const P_E_T0 := 1.0                # p e: s: the follower pulls out to the left (P_OUT) ...
const P_E_T1 := 4.0                # ... and from here to the right (P_OUT)
const P_F_DV := 3.0                # p f / g: the close attacker closes this fast (DEF_FAST_DV or more) ...
const P_F_GAP := 4.8               # p f: ... held this far behind (bumper gap): its nose still DEF_NOSE behind after the hold's 30 m ...
const P_F_NEAR := 3.5              # ... and this far: not ("nose")
const P_G_GAP := 14.0              # p g: it starts this far behind (bumper gap) ...
const P_G_OUT := 3.0               # ... and pulls out this far to the left (clear of the AI when it goes past)
const P_H_DV := [1.0, 2.0, 3.0, 5.0, 8.0]   # p h: the attacker's surpluses (m/s) ...
const P_H_T := 3.0                 # ... it starts this many s of its closing ...
const P_H_GAP := 4.0               # ... + this far behind (bumper gap) ...
const P_H_KEEP := 2.0              # ... and closes until this bumper gap (then 1 m/s slower than the AI)
const P_I_GAP := 8.0               # p i: a close follower this far behind (bumper gap) pulls out P_G_OUT to the left at P_E_T0
                                   # while closing at P_F_DV (owner's rule 2: at least a partial door)
const P_J_OVER := 1.0              # p j / k: a car this far over the AI's rear (its front behind the AI's centre) ...
const P_J_SIDE := 0.8              # ... this far beside it (m between the sides), to its left, as fast, its lateral held ...
const P_J_T := 2.0                 # ... for this long (AL1 straight from P_E_NODE; later the AI's line itself turns left into it)
const P_J_ROOM := 0.1              # p j: m the room left may differ from AiRacecraft.DEF_ROOM at the end
const P_K_BACK := 1.0              # p k: really alongside: its centre this far behind the AI's (its front ahead of the AI's centre)
const P_L_NODE := 990              # p l: AL1, the right-hander at 1055 (the AI's line on the left before it, apex right) ...
const P_L_END := 1100
const P_L_GAP := 10.0              # ... an attacker this far behind in the AI's track closes at P_L_DV ...
const P_L_DV := 2.5
const P_L_HEAD := 6.0              # ... from this bumper gap on it heads P_L_OUT to the corner's inside (over 8 nodes) ...
const P_L_OUT := 2.4
const P_L_LOSS := 1.5              # ... the AI's speed through the corner at most this below its run alone (DEF_LOSS + tracking)
const X_AIR := [2, 6]              # x: ticks in the air: a hop (below AiDriver.REJOIN_AIR_TICKS), a flight
const X_SHIFT := 1.5               # x: ... from where the pass path is this far off the racing line (m)
const X_JUMP := 0.5                # x: the reference at the car moves at most this much in one tick (m) ...
const X_WATCH := 15                # ... until this many ticks after the air ticks
const Y_BRAKE := 60                # y: the braking zone: ticks with the brake pedal (0 ... 255) at least this without the cap ...
const Y_TICKS := 20                # ... at least this many of them
const Y_TOL := 3                   # y: pedal units the brake with the squeeze's cap may be below the one without (the calls' own effect)
const Z_AHEAD := 200.0             # z: the two oncoming cars this far ahead of the AI (40 m/s) ...
const Z_V := 8.0                   # ... coming towards it at this speed (m/s)
const Z_GAP := 1.0                 # z: the AI's speed is taken when the bumper gap is down to this (or at a contact) ...
const Z_VMAX := 1.0                # ... and must be at most this (m/s: standing)
const V_AHEAD := 150.0             # v: the standing cars this far ahead of the AI (40 m/s) ...
const V_SECONDS := 30.0            # ... the run's length at most ...
const V_PAST := 14.0               # ... tight / gravel: the AI's rear is past their fronts within this many s ...
const V_STAND := 1.0               # ... and it never stands (below V_STAND_V) longer than this (s)
const V_STAND_V := 0.5
const V_PUSH_J := 4.0              # v wall: the largest contact impulse (CarCollision.CRASH_IMPULSE 20 is the crash)
const V_PUSH_THR := 100            # v wall: the throttle pedal (0 ... 255) reaches at least this while pushing
const V_STOP_AHEAD := 40.0         # v stop: the two cars this far ahead ...
const V_STOP_V := 12.0             # ... at this speed (m/s) ...
const V_STOP_T := 6.0              # ... braking from this time (s) on ...
const V_STOP_DECEL := 3.0          # ... with this (m/s^2) to a standstill
const V_STOP_PAST := 9.0           # v stop: s after they stand within which the AI is past them
const V_GRID_HOLD := 4.0           # v grid: s of countdown (AiDriver.hold) ...
const V_GRID_GAP := 2.0            # ... a car this far in front of the AI's bumper ...
const V_GRID_ACC := 4.0            # ... launching at the green light with this (m/s^2), or not at all
const V_GRID_SECONDS := 16.0
const V_DEAD_TOL := 1.5            # v wall: s the recovery may come later than BLOCK_PUSH_DEAD after the first contact
const V_CREEP_V := 0.3             # v creep: m/s the cars across the road creep away at
# Owner 2026-12-10: the 0.2 m variant is out of the check. The old AI rams through a too-narrow gap, which contradicts
# the hitter rule (car_collision.gd: the car that runs into another pays); what the new AI should do on a blocked road
# is decided later. _blocked_gap itself still handles 0.2 m.
const V_GAP_NARROW := [0.5]        # v gap: m the gap between the middle cars is narrower than the AI
const V_GAP_OUT := 0.1             # v gap: m between a middle car and the outer one beside it
const V_GAP_MID := 0.05            # v gap: m the stage 1 target may be off the gap's middle
const Q_NODE := 300                # q: AL2, the car appears here (the AI Q_BEHIND nodes behind it; the owner's scenario;
                                   # 320 from e03b5bb until the margin rule's ERR_GRIP, 2026-12-08) ...
const Q_BEHIND := 12               # (driven from the grid alone, about 30 m behind the car when it appears) ...
const Q_LAT := 0.0                 # ... at this lateral from the middle of the 10 m road ...
const Q_LAT_OFF := 1.0             # ... (variant: slightly off-centre)
const Q_DV := 3.0                  # ... this many m/s below the AI's speed profile at its place (at most the AI's speed - this)
const Q_PASS_T := 12.5             # s: passed (10 m behind the AI) within this from the car's appearance (from node 300 with
                                   # ERR_GRIP, 2026-12-08: 11.5 / 12.0 s; from 320: before the pass path 12.1 / 13.6 s, then 11.3 / 11.0)
const Q_SWITCH := 1                # at most this many changes of the pass's side
const Q_CAP_DV := 1.0              # a racecraft path cap below the car's speed + this while near it: capped down to its speed
const S_FROM := 590                # s: the AI's start (AL1, at its profile speed, settled alone) ...
const S_NODE := 642                # ... the car appears here (just before the left-hander at 655 ... 679, 15 m road), ...
const S_AHEAD := 12.0              # ... this many m ahead of the AI (centre to centre) ...
const S_IN := 1.0                  # ... on the inside line: the AI's line this many m towards the corner's inside (left),
                                   # at most to the usable range's edge ...
const S_DV := 2.0                  # ... this many m/s below the AI's profile at its place (the AI a bit faster) ...
const S_ACC := 0.5                 # ... speeding up at most this many m/s^2 (out of the corner the AI is clearly faster);
                                   # from the corner's end on it holds its lateral
const S_C0 := 645                  # s: the corner (from its braking zone) ...
const S_C1 := 679                  # ... to its end
const S_PASS_NODE := 740           # s: passed (10 m ahead) before the AI reaches this node (the exit straight 672 ... 730)
const M1_NODE := 200               # m1: the AI's start (AL1 straight, M1_V0, settled alone, defend off) ...
const M1_V0 := 45.0
const M1_LAT := 3.5                # ... a car M1_LAT m right of the AI's line, its front level with the AI's rear, passes it
const M1_OVER_DV := 4.0            # ... this many m/s faster until its rear is M1_GAP m ahead of the AI's front, ...
const M1_GAP := 5.0
const M1_DV := 1.6                 # ... then this many m/s slower than the AI was then (the owner's log: 1.51 / 1.54) for
const M1_SLOW_T := 1.5             # M1_SLOW_T s, moving back to the AI's line at M1_LAT_V m/s, then as fast as the AI was
                                   # (constant speeds: matched to the AI's speed tick by tick the follow cap and the car
                                   # would brake each other down)
const M1_LAT_V := 2.5
const P1_NODE := 400               # p1: AL1 straight from here (the Viper settled alone at P1_V0) ...
const P1_V0 := 42.0
const P1_V := 40.0                 # ... a car P1_GAP m ahead on its line at this constant speed (well below the AI's profile:
const P1_GAP := 4.0                # the AI is held behind it by the follow cap), its pass just aborted (cool-down and the
                                   # stricter trigger set as _abort_pass does) ...
const P1_START_T := 2.0            # ... a new pass starts within PASS_COOL_T + this many s and the AI gets by
const P1_END := 700
const P2_NODE := 400               # p2: AL1 straight from here (the Viper settled alone at P2_V0) ...
const P2_V0 := 48.0
const P2_GAP := 30.0               # ... a car this far ahead (bumper gap) on its line at P2_V; once the AI's pass of it runs
const P2_V := 44.0                 # it drifts towards the AI's lateral at P2_VLAT m/s while ahead (within the road: a car
const P2_VLAT := 1.0               # moving into the pass, the owner's log A 6271 ... 6475)
const P2_END := 600
const P2_REPLANS := 8              # p2: new targets (each PASS_TOL or more) per pass at most (before: 12)
const P2_OFF := 4.5                # p2: m the AI may go beyond the pass's first target at most
const PB_NODE := 360             # pb1 / pb2: AL1 straight from here (the Viper settled alone at PB_V0, defend off) ...
const PB_V0 := 38.0
const PB_LAT := 3.5                # ... a car PB_LAT m right of its line, its front level with the AI's rear, passes it
const PB_OVER_DV := 4.0            # ... this many m/s faster until its rear is PB_GAP m ahead of the AI's front, then moves
const PB_GAP := 2.0                # to the AI's line at PB_LAT_V m/s and holds the AI's speed then (pb1; steady, PB_DV
const PB_LAT_V := 2.5              # or more below the AI's own target) or speeds up from it at PB_ACC m/s^2 (pb2)
const PB_DV := 5.0
const PB_ACC := 1.0
const PB_START_T := 2.0            # pb1: a pass starts within PASS_BACK_T + this many s after the car got past, gets by
const PB_RUN_T := 15.0             # pb1 / pb2: s watched after the car got past
const PB_END := 700
const M1_RUN_T := 8.0              # m1: s watched after the car got ahead
const M1_SETTLE := 1.5             # m1: from this many s after it got ahead: the AI's lateral at most M1_OFF m from its run
const M1_OFF := 1.0                # alone at the same node (before 2026-12-09: a pass at 1.6 m/s, 5 m off)
const M1_PASS_T := 1.0             # m1: a pass plan of that car runs at most this many s (aborted: no gain)
const M2_NODE := 985               # m2: the AI's start (AL1, 65 m/s, settled alone) and a car on its line at M2_V from node
const M2_F0 := 1030.0              # M2_F0 (case b: the AI passes it in the right-hander at 1055); once the AI is ahead of it
const M2_V := 30.0                 # (its front OWN_HYST behind the AI's centre) it follows on its racing line exactly as fast
                                   # as the AI (the owner's log, marker 2: 0.7 ... 6.7 m behind)
const M2_LAT_V := 2.0              # m2: m/s: behind the AI (no overlap) the car moves to its line at most this fast (beside
                                   # the AI it holds its lateral) ...
const M2_GAP_MIN := 1.5            # ... and it stays this many m behind at least (M2_GAP_DV slower when closer)
const M2_GAP_DV := 1.0
const M2_END_T := 0.5              # m2: the pass plan ends (or holds only the room to a car still at the AI's rear,
                                   # _pass_out) at most this many s after the AI got ahead (before: 18 m ahead, never)
const M2_MERGE_T := 1.5            # m2: from this many s after the AI got ahead until M2_RUN_T s ...
const M2_RUN_T := 5.0
const M2_OFF := 0.75               # ... the AI's lateral at most this many m from its run alone at the same node (0.53;
                                   # before: 4.29) ...
const M2_LOSS := 2.0               # ... and at most this many m/s slower than alone at the same node (2026-12-09: 1.46, the
                                   # pass in the braking zone of 1055 itself; before: 2.68, held on the pass path)
const T_NODE := 20                 # t: the AI's start (at its profile speed, settled alone) ...
const T_GAP := 5.0                 # ... the follower this many m behind (bumper gap) on the AI's line ...
const T_DV := 1.5                  # ... this many m/s faster while further back than T_GAP
const T_TRACK := true             # t: the follower in the AI's own track (AiRacecraft.track_at; false: on its racing line)
const T_DEFENDS := 0               # t: defences at most (merely following: none)
const T_LAT := 0.5                 # t: m: the AI's lateral at a node at most this far from its run alone
const U_NODE := 520                # u: AL1: the AI's start (at its profile speed, settled alone) ...
const U_END := 700                 # ... until it reaches this node (the corners 604 ... 679); AL2: a whole lap from T_NODE
const U_GAP := 5.0                 # u: the follower this many m behind (bumper gap) ...
const U_DV := 1.5                  # ... this many m/s faster while further back, then as fast as the AI ...
const U_OFFS := [1.2, -1.2, 2.5, -2.5]   # ... this many m beside the AI's own track (AiRacecraft.track_at; + = right)
const U_LAT := 0.5                 # u: m: the AI's lateral at a node at most this far from its run alone
const U_B_FROM := 578               # u beside: the AI's start on AL1 (at its profile speed, settled alone; then about 600) ...
const U_B_END := 680               # ... until it reaches this node (the right-hander 604 ... 634, the left-hander 650 ... 668)
const U_B_BACK := 1.0              # ... a car alongside, held this far behind (centre to centre: its front ahead of the AI's
                                   # centre, as racecraft measures, _place_behind) ... (until 2026-12-09 it came up from 5 m
                                   # behind, U_B_K 2 / s, at most U_B_DV 4 m/s, to 1 m: the approach, its front behind the AI's
                                   # centre, is now the AI's own line, owner's rule 1, case oa)
const U_B_W := 2.7                 # ... on its own path: the AI's line this far to the side, kept on the road (verge - half width)
const U_B_REF := 0.9                # u beside: m the reference may be further from the line than the clearance needs
                                   # (SIDE_EXTRA 0.3 + the smooth max SIDE_SOFT / 4 0.375 + the car's move in a tick)
const U_B_EXCESS := 3.0            # u beside: m the AI itself may be (the driver's tracking where the line sweeps across off
                                   # the held lateral, AL1 633 / 669 at 0.1 m per m: about 2.3 / 2.6 m; before: 10.6 / 11.1)
const R_NODE := 380                # r: the AI's start (AL1 10 m road; at R_V0, settled alone) ...
const R_V0 := 40.0
const R_GAP := 10.0                # ... two cars abreast this far ahead (bumper gap) ...
const R_LAT := 1.8                 # ... at +- this from the middle of the road (as c: no room beside them) ...
const R_V := 40.0                  # ... at this speed (the AI's start speed: no PASS_DV slower), constant
const R_T0 := 4.0                  # s: then they drift together ...
const R_SHIFT := 1.25              # ... this many m across (+ = right: the gap opens on the left, the far side from the AI's line) ...
const R_DRIFT := 1.0               # ... over this many s (smoothstep), opening a tight gap on the other side
const R_REACT := 0.5               # s: the pass must start at most this long after the gap is open
const R_PAST := 8.0                # s: past the near car (its centre behind the AI's) within this after the gap is open
const RB_X_BEHIND := 600.0         # rb: the rubber band's player this far behind the AI (full effect ahead) ...
const RB_X_GAP := 10.0             # ... a car this far ahead (bumper gap) on the AI's line ...
const RB_X_DV := 0.5               # ... this many m/s below the AI's capped speed (AiDriver.rb_cap) ...
const RB_X_SECONDS := 12.0         # ... for this long (or to node 590, before the corner at 618)
const CF_TRACKS := ["AL2", "TR1"]  # cf: tracks stepped through (a whole lap) ...
const CF_OFFS := [3.0, -3.0, 6.0, -6.0]   # ... at these laterals (m right of the centre line) ...
const CF_V := 40.0                 # ... at this speed (m/s; positions advance 1.25 x v)
const CF_JUMP := 0.05              # cf: m: the along-track place may change by at most this against the stepped one per tick
const RB_X_TOL := 0.01             # rb behind: m/s racecraft's curve limit may be below the boosted profile (rounding)
const OA_NODE := 545               # oa: AL1: the AI's start (at its profile speed, settled alone) before the right-hander 604 ...
const OA_END := 640                # ... until it reaches this node
const OA_GAP := 8.0                # oa: the attacker starts this far behind (bumper gap) in the AI's track ...
const OA_DV := 2.5                 # ... closing this many m/s faster ...
const OA_HEAD := 6.0               # ... from this bumper gap on it moves to the inside of the corner (smoothstep, 1 s) ...
const OA_OFF := 2.4                # ... this many m beside the AI's track (0.5 m between the sides) ...
const OA_OVER := 1.0               # ... until its front overlaps the AI's rear by this (its front 1.3 m behind the AI's
                                   # centre: the AI ahead owns its line), then as fast as the AI
const OA_CLR := 0.2                # oa: while overlapping it keeps at least this between the sides (a careful attacker) ...
const OA_LOOK := 80.0              # ... and drops back (2 x OA_DV) when the AI's line over this many m leaves no room for that
const OA_BACK := 2.0               # ... to this bumper gap behind, then as fast as the AI
const OA_OUT := 0.3                # oa: m the AI may be further to the corner's outside than in its run alone (owner 2026-12-09)
const OB_OVER := 0.5               # ob: AL1 start: a car this far overlapping the AI's rear (its front behind the AI's centre) ...
const OB_SIDE := 2.4               # ... this far to the right of the AI's grid place (0.5 m between the sides), its lateral held
const OB_SECONDS := 15.0           # ... for this long after the green light
const OB_OUT := 0.3                # ob: m the AI may be further to the left than in its start alone
const TK_NODE := 1255              # tk: AL1: the AI's start (CZR1 at TK_V0, then SETTLE_TICKS alone: about node 1275, on its
const TK_V0 := 50.0                # line at the right edge on the straight before the left-hander 1305 ... 1345) ...
const TK_BACK := -1.0              # ... a car alongside to its left, its centre this far behind the AI's (- : ahead; really
                                   # alongside, owner's rule 3) ...
const TK_LAT := -1.0               # ... at this lateral (m right of the node line), where the AI's line sweeps across ...
const TK_FREE := 1280              # ... held there (the AI's speed) until the AI reaches this node, then on its own at the
                                   # AI's speed alone at its node, until the AI reaches ...
const TK_END := 1350
const TK_OFF := 2.5                # tk: m the AI may be off its line at most (before: 7.85 m, the side path around the outside)
const TK_VLOSS := 3.0              # tk: m/s its speed minimum may be below its run alone's (before: 30.6 against 47.7)
const TK_GAP := [0.5, 2.0]         # tk: m bumper gap behind the car when the tuck-in is done (AiRacecraft.TUCK_GAP = 1.0)
const TK_TURN := 1313              # tk: the node where the side path leaves the line (turn-in) ...
const TK_LATE := 2.0               # ... the tuck-in starts at most this many s before it (before: 3.5 s)
const TS_LANE := 5.0               # ts a: CY1: the car beside, m right of the AI's grid place (the log's player) ...
const TS_ACC := 6.1                # ... its acceleration from the AI's green light on (m/s^2; the log's F512TR)
const TS_T := 4.0                  # ts: s compared with the run alone
const TS_DV := 0.3                 # ts: m/s the AI may be slower than alone at the same time
const TS_NODE := 225               # ts b: AL1: the AI's start node, its speed ...
const TS_V0 := 65.0
const TS_SIDE := 0.9               # ... the car between the AI and its line: m between the sides, TS_OFF: the AI off its line
const TS_OFF := 4.0
const TS_VLAT := 0.5               # ... drifting towards the AI at this (m/s) for the first second, as a driven car does
const MB_NODE := 330               # mb: AL2: the AI from the grid alone to this node (F512TR) ...
const MB_PLACE := 366              # ... when it reaches this node a car appears alongside on its right ...
const MB_BACK := 1.5               # ... its centre this far behind the AI's (really alongside, rule 3) ...
const MB_SIDE := 0.4               # ... this far beside it (m between the sides) ...
const MB_HOLD := 3.0               # ... it moves up to its centre this far ahead of the AI's and holds that (as fast as
                                   # the AI, MB_DV0 m/s faster at most; still overlapping: alongside) ...
const MB_DV0 := 1.0
const MB_CUT := 383                # ... until it reaches this node (the line sweeps left from 384): then MB_DV faster than
                                   # the AI's run alone at the AI's node (at least as fast as it was) ...
const MB_DV := 6.0                 # ... and once its centre is MB_CUT_D m ahead of the AI's moving left at MB_VLAT ...
const MB_CUT_D := 6.0
const MB_VLAT := 3.5               # ... (m/s across; the owner's log: 2 ... 7) until it is on the racing line, then on it
const MB_END := 420                # mb: until the AI reaches this node
const MB_OUT := 0.3                # mb: m the merge back's reference may be beyond both where it started and the line
const MB_VLOSS := 3.0              # mb: m/s the AI's speed minimum may be below its run alone's
const MB_PLANS := 3                # mb: plan changes at most from the car's appearance until the merge back runs
const S1_NODE := 345               # s1: AL2: the AI (F512TR) from the grid alone to this node, then a car S1_GAP m behind ...
const S1_GAP := 16.0               # ... (bumper gap), at S1_LAT m (left of the AI's line there: the inside of the left-hander
const S1_LAT := -4.8               # 355) ...
const S1_DV := 7.0                 # ... closes at this (the owner's log: 7 ... 8 m/s) until S1_KEEP m behind, then as fast ...
const S1_KEEP := 3.0
const S1_CROSS := 357              # ... and once the AI reaches this node it moves right at S1_VLAT m/s to S1_TO m right of the
const S1_VLAT := 6.0               # AI's line there (the inside of the right-hander 380), staying behind (log: 7 ... 8 m/s)
const S1_TO := 1.0
const S1_END := 400
const S1_HELD := 6                 # s1: ticks the AI may still hold a defence towards the side the attacker has left
const S1_REARM := 15               # s1: ticks (0.5 s, as DEF_REARM_T) between a defence's end and the next one at least
const S1_BRK := 10                 # s1: brake (0 ... 255) above its run alone's at the node (+-1) that counts as a brake tick
const S2_NODE := 343               # s2: AL2: the AI (F512TR) from the grid alone to this node, then a car S2_GAP m behind
const S2_GAP := 8.0                # (bumper gap) on the inside of the left-hander 355, S2_SIDE m between the sides from the
const S2_SIDE := 0.0               # line there (-3.70 m), closes at S2_DV until its front is S2_OVER m over the AI's rear,
const S2_DV := 3.0                 # then as fast, its lateral held (owner's log C: 1265 ... 1324)
const S2_OVER := 1.0
const S2_END := 372
const S2_ROOM := 0.1               # s2: m the gap between the sides may be below DEF_ROOM where the defence holds the AI
const S1_OFF := 1.0                # s1: m the AI may be further off its line than alone
const S1_VLOSS := 2.0              # s1: m/s the AI's v min may be below its run alone's

var pbs: Dictionary
var road: TrackRoad
var trace := false
var cut_vp := 0.0                  # --vp=: j / k with this speed of the car instead (exploration)
var cut_t := CUT_T                 # --cutt=: j / k with this move time instead
var cut_at := 0.0                  # --at=: j / k with the car starting here instead
var cut_accel := CUT_ACCEL         # --cuta=: j / k with this lateral acceleration limit of the car's move instead
var cut_beside := CUT_BESIDE       # --beside=: j / k with the car this far beside the AI's line (0: on it)
var q_node := Q_NODE               # --qnode=: q with the car appearing at this node instead (exploration)
var q_lats: Array = [Q_LAT, Q_LAT_OFF]   # --qlat=: q with only this lateral from the middle

## A scripted car: kinematic along the road.
class Puppet:
	var car := CarModel.new()
	var road: TrackRoad
	var f := 0.0                   # fractional node (node + along / node spacing)
	var lat := 0.0                 # m right of the node line
	var v := 0.0                   # m/s
	var p_last := Vector2.ZERO     # its own scripted place on the last tick (a contact's push on car.pos is not its move)
	var turn := 0.0                # radians its heading is turned against its path (a car standing across the road)
	var free := false              # true: no longer scripted: a real car standing there, nobody at the wheel (it can be pushed)
	func _init(pbs: Dictionary, r: TrackRoad, f0: float, lat0: float, v0: float) -> void:
		road = r; f = f0; lat = lat0; v = v0
		car.load_pbs(pbs); car.set_track(r); car.driver = true
		place(true)
	func place(first := false) -> void:
		var i := int(floorf(f)); var u := f - floorf(f)
		var a := road.pos[road.node(i)]; var b := road.pos[road.node(i + 1)]
		var h0 := road.heading[road.node(i)]
		var h := h0 + wrapf(road.heading[road.node(i + 1)] - h0, -PI, PI) * u
		var p := Vector2(lerpf(a.x, b.x, u), lerpf(a.z, b.z, u)) + Vector2(-cos(h), sin(h)) * lat
		# heading along its own path (a lateral move shows in its velocity, as a driven car's would)
		if not first and p.distance_to(p_last) > 0.01: h = atan2(p.x - p_last.x, p.y - p_last.y)
		p_last = p
		car.prev_pos = car.pos; car.prev_heading = car.heading; car.prev_height = car.height
		car.pos = p; car.heading = h + turn
		car.segment = road.nearest_segment(p) if first else car.segment
		car.place_on_road()
		car.set_speed(v)
		if first: car.prev_pos = car.pos; car.prev_heading = car.heading; car.prev_height = car.height
	func step() -> void:
		if free: car.drive_tick(0.0, 0, 0); return
		var i := int(floorf(f))
		var seg := road.pos[road.node(i)].distance_to(road.pos[road.node(i + 1)])
		f += 1.25 * v / CarModel.TICK / maxf(seg, 0.1)
		place()

func _init() -> void:
	pbs = JSON.parse_string(FileAccess.get_file_as_string("res://cars/DVIPER.json"))
	road = TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	var args := OS.get_cmdline_user_args()
	trace = args.has("--trace")
	var ok := road != null
	var only := ""
	for a in args:
		if a.begins_with("--case="): only = a.substr(7)
		if a.begins_with("--vp="): cut_vp = float(a.substr(5))
		if a.begins_with("--cutt="): cut_t = float(a.substr(7))
		if a.begins_with("--at="): cut_at = float(a.substr(5))
		if a.begins_with("--beside="): cut_beside = float(a.substr(9))
		if a.begins_with("--cuta="): cut_accel = float(a.substr(7))
		if a.begins_with("--qnode="): q_node = int(a.substr(8))
		if a.begins_with("--qlat="): q_lats = [float(a.substr(7))]
	if not ok: print("ai_racecraft: tracks/AL1 missing")
	else:
		if only in ["", "cf"]: ok = _along_cont() and ok
		if only in ["", "a"]: ok = _straight() and ok
		for xa: int in X_AIR:
			if only in ["", "x"]: ok = _hop(xa) and ok
		if only in ["", "b"]: ok = _corner() and ok
		if only in ["", "y"]: ok = _squeeze_brake() and ok
		if only in ["", "c"]: ok = _narrow() and ok
		if only in ["", "d"]: ok = _alongside() and ok
		if only in ["", "v", "v1"]: ok = _blocked_tight() and ok
		if only in ["", "v", "v2"]: ok = _blocked_gravel() and ok
		if only in ["", "v", "v3"]: ok = _blocked_wall() and ok
		if only in ["", "v", "v3"]: ok = _blocked_wall(V_CREEP_V) and ok
		for gn: float in V_GAP_NARROW:
			if only in ["", "v", "v6"]: ok = _blocked_gap(gn) and ok
		if only in ["", "v", "v4"]: ok = _blocked_stop() and ok
		if only in ["", "v", "v5"]: ok = _blocked_grid(true) and ok
		if only in ["", "v", "v5"]: ok = _blocked_grid(false) and ok
		if only in ["vx"]: _explore(args)
		if only in ["", "z"]: ok = _oncoming() and ok
		if only in ["", "e"]: ok = _horn(true) and ok
		if only in ["", "e"]: ok = _horn(false) and ok
		if only in ["", "f"]: ok = _defend(true) and ok
		if only in ["", "f"]: ok = _defend(false) and ok
		if only in ["", "w"]: ok = _wiring() and ok
		if only in ["", "g"]: ok = _stop_ahead("g straight", 200, 50.0, 50.0, STOP_DECEL, true) and ok
		if only in ["", "h"]: ok = _stop_ahead("h standing", 440, 60.0, 275.0, -1.0, false) and ok
		if only in ["", "i"]: ok = _stop_ahead("i corner", 1000, 50.0, 50.0, STOP_DECEL, true, true) and ok
		for dt in CUT_DT:
			if only in ["", "j"]: ok = _cut_in("j straight", 220, 45.0, -60.0, 36.0, cut_beside, dt) and ok
		for dt in CUT_DT:
			if only in ["", "k"]: ok = _cut_in("k corner", 985, 65.0, 1020.0, 42.0, cut_beside, dt) and ok
		if only in ["", "l"]: ok = _squeeze(false) and ok
		if only in ["", "m"]: ok = _squeeze(true) and ok
		if only in ["", "m"]: ok = _squeeze(true, SQM_BEHIND) and ok
		if only in ["", "n"]: ok = _cut_front(N_DV) and ok
		if only in ["", "n"]: ok = _cut_front(-N_DV) and ok
		if only in ["", "o"]: ok = _pull_away() and ok
		if only in ["", "rb"]: ok = _rubber_limits() and ok
		if only in ["", "p"]: ok = _p_defend() and ok
		for ql in q_lats:
			if only in ["", "q"]: ok = _al2_mid(ql) and ok
		if only in ["", "r"]: ok = _gap_opens() and ok
		# s (no outside pass at the corner) is out of the check list (owner 2026-12-09): the outside pass is not wrong in
		# itself; what counts is the outcome after the following corners (verify/ai_tactics.gd, case outcome). The case
		# stays for exploration: --case=s
		if only == "s": ok = _inside_corner() and ok
		if only in ["", "m1"]: ok = _just_passed() and ok
		if only in ["", "m2"]: ok = _pass_then_follow() and ok
		for tr in ["AL1", "AL2"]:
			if only in ["", "t"]: ok = _follow_lap(tr) and ok
		for tr in ["AL1", "AL2"]:
			for uo: float in U_OFFS:
				if only in ["", "u", "uf"]: ok = _follower_beside(tr, uo) and ok
		for us: float in [1.0, -1.0]:
			if only in ["", "u", "ub"]: ok = _alongside_line(us) and ok
		for od: bool in [false, true]:
			if only in ["", "own", "oa"]: ok = _own_corner(od) and ok
		if only in ["", "own", "ob"]: ok = _own_start() and ok
		if only in ["", "tk"]: ok = _tuck_in() and ok
		if only in ["", "ts"]: ok = _no_tuck_start() and ok
		if only in ["", "ts"]: ok = _no_tuck_straight() and ok
		if only in ["", "mb"]: ok = _merge_back() and ok
		if only in ["", "s1"]: ok = _s_bend() and ok
		if only in ["", "s2"]: ok = _s_rear() and ok
		if only in ["", "p1"]: ok = _pass_reserve() and ok
		if only in ["", "p2"]: ok = _pass_chase() and ok
		if only in ["", "pb", "pb1"]: ok = _pass_back(false) and ok
		if only in ["", "pb", "pb2"]: ok = _pass_back(true) and ok
	if args.has("--check"):
		print("ai_racecraft: %s (expect cf: the gaps' along-track coordinate jumps < 0.05 m per tick beside the centre line, a: pass on the straight, x: a hop during the pass keeps the plan, a flight ends it, the reference never jumps, y: a squeeze's lift / impulse never takes away braking the profile asks for, b: pass or wait before a corner, c: follow two cars abreast tight, no stop, d: no steering into a car alongside, v: a road blocked by standing cars: through a tight gap on the tarmac (0.3 m of overlap in total, not per car), else over the gravel (no wall), else it pushes and is recovered beyond them 3 s after the push stalled (behind cars that yield slowly it keeps pushing), standing nose to tail behind cars that stopped it backs up and takes the gap (c: behind cars that merely drive slower no escalation), z: standing before two oncoming cars abreast reach it, e: honk behind the player only, lengths 5..19 ticks, one at a time, series <= 2.5 s at least 6 s apart, quiet once they pull away, f: at most one defend, no weaving, off = on the line, w: Opponent.prepare gives the AI the player's car, g / h / i: around a braking / standing car, speed kept above 60 %%, j / k: a car moving into the pass lane 1.0 / 0.6 / 0.3 s before: another gap, speed kept above 90 %% (1.0 / 0.6 s), i: light contacts allowed, no squeeze lift / brake while ahead, l: squeezed slowly against the verge, level (ahead): holds the edge on the throttle, light contacts only, speed kept, m: a fast cut-in beside, the AI behind: lift and at most the minimal impulse, speed lost <= SQUEEZE_LOSS; ahead: throttle held, n: a car cutting in just ahead: faster: no braking, slower: passed, o: behind a car pulling away: no pass, on its path, rb: rubber band full ahead: no pass of a car it could not get by at its capped speed; full behind: racecraft's curve limit not below the boosted profile, p: the door-closing defence: none against a follower in the track, one to the inside against a follower heading there or a fast attacker detected early (done by the braking point), none against a fast attacker at the rear, one on the straight against a pull-out (no second move), a close attacker closing at 3 m/s (also from 8 m): at least a partial door (DEF_ROOM to its side), a car over the AI's rear behind its centre: the room taken down to DEF_ROOM, really alongside: room left, a corner inside dive: the door closes, no room for it, speed kept within 1.5 m/s, h: a car pulled out closing at 1 ... 8 m/s: the move starts early enough to be done with its nose 3 m behind, q: a car in the middle of AL2 passed within Q_PASS_T s, at most one side change, no path cap below its speed, r: held behind two cars abreast, a gap opens: the pass starts within R_REACT s, past without contact, s: a car on the inside of a corner, the AI a bit faster: no outside pass that loses speed there, no path cap, passed on the exit, m1: a car that just passed the AI, then 1.6 m/s slower, then as fast: no pass of it (or aborted at once), the AI on its run alone's lateral, m2: passed in a corner, the car following close behind on its line: the pass over at once, the AI on its run alone's lateral, speed within M2_LOSS of alone, t: a whole lap of AL1 / AL2 with a close follower in the track: no defend, the path as alone, u: a close follower beside the AI's track (AL1 520 ... 700, AL2 lap, defend off): not alongside, no side move, the path as alone, oa / ob: a car at the AI's rear, its front behind the AI's centre (the corner's inside of AL1 604, the AL1 start): the AI keeps its line (defend on: closes the inside, never to the outside); tk: really alongside a car on the side its line sweeps across to before a corner: it tucks in behind it (gap 0.5 ... 2 m) from at most 2 s before the turn-in on, off its line <= 2.5 m, speed within 3 m/s of alone, no brake beyond the impulse; ts: no tuck-in at a start or on a straight beside a car, speed as alone; mb: the merge back after an alongside plan, the line sweeping to the AI's side: held, never beyond both its start and the line, never on the shoulder, speed within 3 m/s of alone; s1: a defence in an S-bend ends as the attacker crosses to the other corner's inside, no defend -> defend within 0.5 s, no brake for it; s2: a car over the AI's rear in a corner defence keeps DEF_ROOM, no contact; p1: held behind a slower car right after an aborted pass of it: a new pass within PASS_COOL_T + 2 s, gets by; p2: a car drifting into the running pass: at most 8 new targets per pass, at most 4.5 m beyond the first; pb1: a car that passed the AI and holds a steady speed right ahead: no pass in the first PASS_BACK_T, then one within 2 s that gets by; pb2: one that keeps accelerating: no pass; m1 checks the first PASS_BACK_T after being passed; 0 contacts (i / l / m / mb: light ones allowed, no crash), never on the shoulder, no NaN, no walls, no recovery)" % ("PASS" if ok else "FAIL"))
		quit(0 if ok else 1)
		return
	quit()

## The AI on its line at `node` with speed v0, driven SETTLE_TICKS alone.
func _ai(node: int, v0: float, defend := true, car_pbs := {}, strength := 0.85) -> AiDriver:
	var car := CarModel.new()
	car.load_pbs(pbs if car_pbs.is_empty() else car_pbs); car.set_track(road)
	Opponent.grid(car, road, 0.5)
	var ai := AiDriver.new()
	ai.setup(car, road, strength)
	ai.start_here()
	car.start_in_gear = true; car.reset(); car.start_in_gear = false
	var s := road.start(node, ai.line_off[node])
	car.heading = s.heading; car.segment = s.segment; car.pos = s.pos
	car.place_on_road()
	car.prev_pos = car.pos; car.prev_heading = car.heading; car.prev_height = car.height
	car.set_speed(v0)
	ai.restart()
	ai.rc.defend = defend
	for _t in SETTLE_TICKS: ai.tick()
	return ai

class Run:
	var ticks := 0
	var contacts := 0
	var walls := 0
	var nan := false
	var vmin := INF
	var side_gap := INF            # smallest gap between the sides while the bumpers overlap
	var bump_gap := INF            # smallest bumper gap to a car ahead in the AI's lane
	var shoulder := 0              # ticks with the AI on the shoulder (CarModel.surface != 0)
	var crashes := 0               # crash-mode hits (CarCollision.CRASH_IMPULSE)
	var j_max := 0.0               # largest contact impulse on the AI
	var brk_max := 0               # largest brake pedal of the AI
	var sq_ahead := 0              # ticks the squeeze lifted / braked while the AI's front was ahead of every car beside's centre

## One tick of everything; `script` (Callable(t)) sets the scripted cars' speed / lateral before they move.
func _tick(ai: AiDriver, pups: Array, col: CarCollision, run: Run) -> void:
	for p: Puppet in pups: p.step()
	ai.tick()
	var cars: Array = [ai.car]
	for p: Puppet in pups: cars.append(p.car)
	var before := col.contacts
	col.step(cars)
	for e: Dictionary in col.last_events:
		if e.a == ai.car or e.b == ai.car: ai.contact(e.j)
	run.contacts += col.contacts - before
	for e: Dictionary in col.last_events:
		if e.a == ai.car or e.b == ai.car:
			run.j_max = maxf(run.j_max, e.j)
			if e.crash: run.crashes += 1
	run.ticks += 1
	var c := ai.car
	if c.wall_side != 0: run.walls += 1
	if c.surface != 0: run.shoulder += 1
	run.brk_max = maxi(run.brk_max, c.brake_pos)
	for x: float in [c.pos.x, c.pos.y, c.v_long, c.heading, c.height, c.steer]:
		if not is_finite(x): run.nan = true
	if c.on_ground: run.vmin = minf(run.vmin, c.v_long)
	var my := road.lateral(c.segment, c.pos)
	# owner's rule (2026-12-08): ahead (the AI's front bumper ahead of the other car's centre) no lift, no brake
	if ai.rc.why.begins_with("squeezed: lift") or ai.rc.why.begins_with("squeezed: brake"):
		var ahead := true
		for p: Puppet in pups:
			var dp := _d(ai, p)
			if absf(dp) < c.crash.half.z + p.car.crash.half.z + AiRacecraft.SIDE_LONG and dp >= ai.rc._hl: ahead = false
		if ahead: run.sq_ahead += 1
	for p: Puppet in pups:
		var d := AiRacecraft._dist(ai, ai.car_f(), ai.node_f(p.car))
		var hl := c.crash.half.z + p.car.crash.half.z
		var lg := absf(my - road.lateral(p.car.segment, p.car.pos)) - c.crash.half.x - p.car.crash.half.x
		if absf(d) < hl: run.side_gap = minf(run.side_gap, lg)
		elif d > 0.0 and lg < 0.0: run.bump_gap = minf(run.bump_gap, d - hl)
	if trace and (run.ticks % 5 == 0 or c.brake_pos > 0):
		var ps := ""
		for p: Puppet in pups: ps += " | d %5.1f lat %5.2f v %4.1f" % [AiRacecraft._dist(ai, ai.car_f(), ai.node_f(p.car)), road.lateral(p.car.segment, p.car.pos), p.v]
		print("    t %5.1f seg %4d v %5.1f brk %3d lat %5.2f line %5.2f err %+5.2f kff %+.4f c %d%s  %s" % [run.ticks / 30.0, c.segment, c.v_long, c.brake_pos, my,
			AiRacecraft._line_at(ai, ai.car_f()), float(ai.dbg.get("err", 0.0)), float(ai.dbg.get("kff", 0.0)), run.contacts, ps, ai.rc.text()])

func _common(ai: AiDriver, run: Run) -> bool:
	return run.contacts == 0 and _common_light(ai, run)

## As _common, but light contacts allowed (impulse below AiDriver.CONTACT_LIGHT_J, no crash), and no squeeze lift / brake
## while the AI is ahead.
func _common_light(ai: AiDriver, run: Run) -> bool:
	return run.j_max < AiDriver.CONTACT_LIGHT_J and run.crashes == 0 and run.sq_ahead == 0 and not run.nan \
		and run.walls == 0 and ai.recoveries == 0 and run.shoulder == 0

func _flags(ai: AiDriver, run: Run) -> String:
	return "contacts %d, wall ticks %d, shoulder ticks %d, recoveries %d, NaN %s" % [run.contacts, run.walls, run.shoulder,
		ai.recoveries, run.nan]

## d (m, + = puppet ahead) of a puppet from the AI.
func _d(ai: AiDriver, p: Puppet) -> float:
	return AiRacecraft._dist(ai, ai.car_f(), ai.node_f(p.car))

func _start(ai: AiDriver, pups: Array) -> void:
	for p: Puppet in pups: ai.rc.others.append(p.car)

## a: a slower car on the AI's line ahead on the straight.
func _straight() -> bool:
	var ai := _ai(220, 45.0)
	var f0 := ai.car_f() + 60.0 / 6.0
	var p := Puppet.new(pbs, road, f0, AiRacecraft._line_at(ai, f0), 30.0)
	_start(ai, [p])
	var col := CarCollision.new(); var run := Run.new()
	var t_pass := -1.0; var lat_max := 0.0
	while run.ticks < 30 * 25:
		p.lat = AiRacecraft._line_at(ai, p.f)
		_tick(ai, [p], col, run)
		lat_max = maxf(lat_max, absf(road.lateral(ai.car.segment, ai.car.pos) - ai.line_off[road.node(ai.car.segment)]))
		if t_pass < 0.0 and _d(ai, p) < -10.0: t_pass = run.ticks / 30.0
		if t_pass > 0.0 and run.ticks / 30.0 > t_pass + 4.0: break
	var ok := t_pass > 0.0 and _common(ai, run)
	print("a straight AL1 (car 60 m ahead at 30 m/s on the AI's line): passed after %.1f s, side gap min %.2f m, AI v min %.1f m/s, off the line max %.1f m, passes %d, moves %d, %s: %s" % [
		t_pass, run.side_gap, run.vmin, lat_max, ai.rc.passes, ai.rc.moves, _flags(ai, run), "ok" if ok else "FAIL"])
	return ok

## x: as a; once the pass path is X_SHIFT off the line the AI is in the air for `air` ticks (CarModel.on_ground forced
## false before each of those ticks: the axles deliver no force, racecraft and the driver see a car in the air; the
## kinematic cars and the track data give no hop at a chosen place). Fewer than AiDriver.REJOIN_AIR_TICKS: the plan
## stays; more: it ends. Either way the steering reference at the car must not jump.
func _hop(air: int) -> bool:
	var ai := _ai(220, 45.0)
	var f0 := ai.car_f() + 60.0 / 6.0
	var p := Puppet.new(pbs, road, f0, AiRacecraft._line_at(ai, f0), 30.0)
	_start(ai, [p])
	var col := CarCollision.new(); var run := Run.new()
	var t_pass := -1.0; var left := -1; var watch := 0; var jump := 0.0; var shift0 := 0.0; var plan_after := -1; var moves0 := 0
	var rc := ai.rc
	while run.ticks < 30 * 25:
		p.lat = AiRacecraft._line_at(ai, p.f)
		if left < 0 and rc.plan == AiRacecraft.Plan.PASS and absf(rc.shift_at(ai, ai.car_f()).x) > X_SHIFT and ai.car.on_ground:
			left = air; watch = air + X_WATCH; shift0 = rc.shift_at(ai, ai.car_f()).x; moves0 = rc.moves
		if left > 0: ai.car.on_ground = false
		var ref0 := ai.ref_lateral_at(ai.car_f())
		_tick(ai, [p], col, run)
		if watch > 0:
			watch -= 1
			jump = maxf(jump, absf(ai.ref_lateral_at(ai.car_f()) - ref0))
		if left > 0:
			left -= 1
			if left == 0: plan_after = rc.plan if rc.moves == moves0 or air >= AiDriver.REJOIN_AIR_TICKS else -2
		if t_pass < 0.0 and _d(ai, p) < -10.0: t_pass = run.ticks / 30.0
		if t_pass > 0.0 and run.ticks / 30.0 > t_pass + 4.0: break
	var want := AiRacecraft.Plan.PASS if air < AiDriver.REJOIN_AIR_TICKS else AiRacecraft.Plan.NONE
	var ok := t_pass > 0.0 and _common(ai, run) and plan_after == want and jump <= X_JUMP
	print("x hop AL1 (as a; %d ticks in the air with the pass path %+.1f m off the line): plan after them %s (want %s), the reference at the car moved at most %.2f m in a tick (<= %.1f) until %d ticks after, passed after %.1f s, side gap min %.2f m, %s: %s" % [
		air, shift0, AiRacecraft.PLAN_NAMES[plan_after] if plan_after >= 0 else "changed", AiRacecraft.PLAN_NAMES[want], jump, X_JUMP,
		X_WATCH, t_pass, run.side_gap, _flags(ai, run), "ok" if ok else "FAIL"])
	return ok

## y: the squeeze's lift / brake impulse against the profile's own braking (AiDriver.inputs): the AI alone (no other car:
## racecraft does not run, so its cap can be set here as a squeeze behind a car sets it: the AI's speed -
## SQUEEZE_LIFT_DV, the brake pedal limited to 0 = a lift, or to SQUEEZE_BRAKE) from node 985 into the braking zone of
## the right-hander at 1055. Per tick the pedals the driver asks for without and with that cap (inputs() called for
## each, then the tick without it). On the straight the lift is a lift (throttle and brake 0) and the impulse the
## impulse; where the profile brakes, the pedal with the cap is never below the pedal without it.
func _squeeze_brake() -> bool:
	var ai := _ai(985, 65.0)
	var rc := ai.rc
	var st := [0, 0, 0, 255]       # straight: pedal without the cap max, with the lift: brake max, throttle max, with the impulse: brake min
	var bz := [0, 0, INF, INF]     # braking zone: ticks, pedal without the cap max, (with the lift - without) min, (with the impulse - without) min
	var t := 0
	while t < 30 * 12 and ai.car.segment < 1075:
		var free: Array = ai.inputs()
		var lift: Array = _sq_inputs(ai, 0.0)
		var imp: Array = _sq_inputs(ai, AiRacecraft.SQUEEZE_BRAKE)
		if int(free[2]) == 0 and bz[0] == 0:
			st[0] = maxi(st[0], int(free[2])); st[1] = maxi(st[1], int(lift[2])); st[2] = maxi(st[2], int(lift[1]))
			st[3] = mini(st[3], int(imp[2]))
		elif int(free[2]) >= Y_BRAKE:
			bz[0] += 1; bz[1] = maxi(bz[1], int(free[2]))
			bz[2] = minf(bz[2], int(lift[2]) - int(free[2])); bz[3] = minf(bz[3], int(imp[2]) - int(free[2]))
		rc.cap = INF; rc.cap_dec = 0.0; rc.cap_brake = INF
		ai.tick(); t += 1
	var imp_pedal := roundi(AiRacecraft.SQUEEZE_BRAKE * 255.0)
	var ok: bool = st[1] == 0 and st[2] == 0 and st[3] == imp_pedal and bz[0] >= Y_TICKS and bz[2] >= -Y_TOL and bz[3] >= -Y_TOL \
		and ai.recoveries == 0
	print("y squeeze brake AL1 985 ... 1075 (the AI alone, a squeeze's cap set by hand): straight: lift = brake %d, throttle %d, impulse = brake %d (%d); braking zone (%d ticks, pedal without the cap up to %d): with the lift at least %+.0f, with the impulse at least %+.0f of the pedal without it (>= -%d): %s" % [
		st[1], st[2], st[3], imp_pedal, bz[0], bz[1], bz[2], bz[3], Y_TOL, "ok" if ok else "FAIL"])
	return ok

## The driver's inputs with a squeeze's cap (the AI behind the car: its speed - SQUEEZE_LIFT_DV, the brake pedal `brk`).
func _sq_inputs(ai: AiDriver, brk: float) -> Array:
	ai.rc.cap = ai.car.v_long - AiRacecraft.SQUEEZE_LIFT_DV; ai.rc.cap_dec = 0.0; ai.rc.cap_brake = brk
	return ai.inputs()

## b: a slower car on the AI's line just before the right-hander at node 1055 (10 m road).
func _corner() -> bool:
	var ai := _ai(985, 65.0)
	var f0 := 1030.0
	var p := Puppet.new(pbs, road, f0, AiRacecraft._line_at(ai, f0), 30.0)
	_start(ai, [p])
	var col := CarCollision.new(); var run := Run.new()
	var t_pass := -1.0; var n_pass := -1
	while run.ticks < 30 * 20 and ai.car.segment < 1180:
		p.lat = AiRacecraft._line_at(ai, p.f)
		_tick(ai, [p], col, run)
		if t_pass < 0.0 and _d(ai, p) < -10.0: t_pass = run.ticks / 30.0; n_pass = ai.car.segment
	var what := ("passed after %.1f s (10 m ahead at node %d)" % [t_pass, n_pass]) if t_pass > 0.0 else "waited behind"
	# light contacts allowed since owner's rule 1 (2026-12-09): the car being passed, on its racing line, moves into the
	# AI's rear once the AI is ahead of it (its front behind the AI's centre): the AI no longer evades it (before: 0)
	var ok := _common_light(ai, run) and (t_pass > 0.0 or run.bump_gap > 0.0)
	print("b corner AL1 1055 (car at 30 m/s on the AI's line from node 1030): %s, bumper gap min %.1f m, side gap min %.2f m, AI v min %.1f m/s, passes %d, contact impulse max %.2f, %s: %s" % [
		what, run.bump_gap, run.side_gap, run.vmin, ai.rc.passes, run.j_max, _flags(ai, run), "ok" if ok else "FAIL"])
	return ok

## c: two cars side by side, no room to pass on the 10 m road.
func _narrow() -> bool:
	var ai := _ai(380, 40.0)
	var f0 := ai.car_f() + 70.0 / 6.0
	var p1 := Puppet.new(pbs, road, f0, -1.8, 25.0)
	var p2 := Puppet.new(pbs, road, f0, 1.8, 25.0)
	_start(ai, [p1, p2])
	var col := CarCollision.new(); var run := Run.new()
	var passed := false; var v_late := INF
	while run.ticks < 30 * 15:
		_tick(ai, [p1, p2], col, run)
		if _d(ai, p1) < 0.0 or _d(ai, p2) < 0.0: passed = true
		if run.ticks > 30 * 8: v_late = minf(v_late, ai.car.v_long)
	var gap_end := minf(_d(ai, p1), _d(ai, p2)) - ai.car.crash.half.z - p1.car.crash.half.z
	# (15 m/s below the AI, no gap: following, never the blocked-road escalation)
	var ok := _common(ai, run) and not passed and run.vmin > 12.5 and gap_end >= FOLLOW_GAP_MIN and gap_end <= FOLLOW_GAP_MAX \
		and ai.rc.blocks == 0
	print("c narrow AL1 390 (two cars abreast at 25 m/s, lateral -1.8 / +1.8 m): passed %s, bumper gap at 15 s %.1f m (%.0f ... %.0f), min %.1f m, AI v min %.1f m/s (after 8 s %.1f), blocked-road escalations %d, %s: %s" % [
		passed, gap_end, FOLLOW_GAP_MIN, FOLLOW_GAP_MAX, run.bump_gap, run.vmin, v_late, ai.rc.blocks, _flags(ai, run), "ok" if ok else "FAIL"])
	return ok

## v: the blocked road's run: the AI against the standing scripted cars `pups` until it is past them (its rear past
## their fronts) + 3 s, a recovery, or V_SECONDS. {run, col, t_past (s; -1: not), stand (the longest time below
## V_STAND_V until then, s), stages (AiRacecraft.block values seen), t_block (the escalation's start), t_rec / stuck_rec
## (a recovery's time and the stuck timer just before it), dead_rec (AiRacecraft.push_dead_t just before it), t1 (the
## first stage 1 path's target lateral), t_hit / v_hit (the first contact and the AI's speed going
## into it), push_thr (the largest throttle pedal while pushing), push_v (the largest speed while pushing)}.
func _block_run(ai: AiDriver, pups: Array, script := Callable()) -> Dictionary:
	_start(ai, pups)
	var col := CarCollision.new(); var run := Run.new()
	var r := {run = run, col = col, t_past = -1.0, stand = 0.0, stages = [], t_block = -1.0, t_rec = -1.0, stuck_rec = 0.0,
		dead_rec = 0.0, t_hit = -1.0, v_hit = 0.0, push_thr = 0, push_v = 0.0, t1 = NAN}
	var streak := 0
	while run.ticks < roundi(30 * V_SECONDS):
		var stuck0 := ai.stuck_t; var dead0 := ai.rc.push_dead_t; var rec0 := ai.recoveries; var v0 := ai.car.v_long
		var c0 := run.contacts
		if script.is_valid(): script.call(run.ticks / 30.0)
		_tick(ai, pups, col, run)
		var t := run.ticks / 30.0
		if ai.recoveries > rec0: r.t_rec = t; r.stuck_rec = stuck0; r.dead_rec = dead0; break
		if is_nan(r.t1) and ai.rc.block == 1 and ai.rc.plan == AiRacecraft.Plan.PASS: r.t1 = ai.rc.plan_t
		if run.contacts > c0 and r.t_hit < 0.0: r.t_hit = t; r.v_hit = v0
		var blk := ai.rc.block
		if blk > 0 and r.t_block < 0.0: r.t_block = t
		if blk > 0 and not r.stages.has(blk): r.stages.append(blk)
		if ai.rc.pushing:
			r.push_thr = maxi(r.push_thr, ai.car.pedal_pos); r.push_v = maxf(r.push_v, ai.car.v_long)
		var past := true
		for p: Puppet in pups:
			if _d(ai, p) + ai.car.crash.half.z + AiRacecraft._half(p.car, road).y > 0.0: past = false
		if past and r.t_past < 0.0: r.t_past = t
		if r.t_past < 0.0:
			streak = streak + 1 if absf(ai.car.v_long) < V_STAND_V else 0
			r.stand = maxf(r.stand, streak / 30.0)
		elif t > r.t_past + 3.0: break
	return r

func _block_text(ai: AiDriver, r: Dictionary) -> String:
	var run: Run = r.run
	return "escalation from %.1f s, stages %s (plans: tight %d, gravel %d, push %d; %d push ticks), first contact %s, contact ticks %d (impulse max %.1f, crashes %d), standing at most %.1f s, %s" % [
		r.t_block, str(r.stages), ai.rc.blk_tight, ai.rc.blk_gravel, ai.rc.blk_push, ai.rc.push_ticks,
		("at %.1f s with %.1f m/s" % [r.t_hit, r.v_hit]) if r.t_hit >= 0.0 else "none", run.contacts, run.j_max, run.crashes,
		r.stand, _flags(ai, run)]

## v tight: two standing cars abreast as c (no room beside them for the normal pass): stage 1, a tight gap on the tarmac.
func _blocked_tight() -> bool:
	var ai := _ai(380, 40.0)
	var f0 := ai.car_f() + V_AHEAD / 6.0
	var pups := [Puppet.new(pbs, road, f0, -1.8, 0.0), Puppet.new(pbs, road, f0, 1.8, 0.0)]
	var r := _block_run(ai, pups)
	var run: Run = r.run
	var ok: bool = r.t_past >= 0.0 and r.t_past <= V_PAST and r.stand <= V_STAND and r.stages == [1] and run.crashes == 0 \
		and run.j_max < AiDriver.CONTACT_LIGHT_J and not run.nan and run.walls == 0 and run.shoulder == 0 and ai.recoveries == 0 \
		and ai.rc.block == 0 and ai.car.v_long > 10.0
	print("v blocked tight AL1 %d (two cars standing abreast %.0f m ahead, lateral -1.8 / +1.8 m): past after %.1f s (<= %.0f), %s; 3 s later %.1f m/s, escalation %s: %s" % [
		road.node(int(floorf(f0))), V_AHEAD, r.t_past, V_PAST, _block_text(ai, r), ai.car.v_long,
		"over" if ai.rc.block == 0 else "still on", "ok" if ok else "FAIL"])
	return ok

## v gravel: four standing cars abreast close the tarmac, the shoulders are free: stage 2, over the gravel, no wall.
func _blocked_gravel() -> bool:
	var ai := _ai(380, 40.0)
	var f0 := ai.car_f() + V_AHEAD / 6.0
	var pups := []
	for l: float in [-3.75, -1.25, 1.25, 3.75]: pups.append(Puppet.new(pbs, road, f0, l, 0.0))
	var r := _block_run(ai, pups)
	var run: Run = r.run
	var ok: bool = r.t_past >= 0.0 and r.t_past <= V_PAST and r.stand <= V_STAND and r.stages == [2] and run.crashes == 0 \
		and run.j_max < AiDriver.CONTACT_LIGHT_J and not run.nan and run.walls == 0 and run.shoulder > 0 and ai.recoveries == 0 \
		and ai.rc.block == 0 and ai.car.surface == 0
	print("v blocked gravel AL1 %d (four cars standing abreast %.0f m ahead, lateral -3.75 / -1.25 / +1.25 / +3.75 m): past after %.1f s (<= %.0f), %s; 3 s later %.1f m/s on %s, escalation %s: %s" % [
		road.node(int(floorf(f0))), V_AHEAD, r.t_past, V_PAST, _block_text(ai, r), ai.car.v_long,
		"the road" if ai.car.surface == 0 else "the shoulder", "over" if ai.rc.block == 0 else "still on", "ok" if ok else "FAIL"])
	return ok

## v wall: three cars standing across the road, wall to wall: stage 3, it pushes; the push moves nothing (kinematic
## cars): the recovery AiRacecraft.BLOCK_PUSH_DEAD s after it stalled, beyond them. `creep` > 0: the cars creep away
## along the road at that speed (they yield): it keeps pushing, no recovery.
func _blocked_wall(creep := 0.0) -> bool:
	var ai := _ai(405, 40.0)
	var f0 := ai.car_f() + V_AHEAD / 6.0
	var pups := []
	for l: float in [-5.1, 0.0, 5.1]:
		var p := Puppet.new(pbs, road, f0, l, creep)
		p.turn = PI * 0.5; p.place(true)
		pups.append(p)
	var r := _block_run(ai, pups)
	var run: Run = r.run
	var rc := ai.rc
	if creep > 0.0:
		var okc: bool = r.t_rec < 0.0 and ai.recoveries == 0 and r.t_past < 0.0 and r.stages.has(3) and r.t_hit >= 0.0 \
			and rc.push_ticks >= 30 * 10 and run.crashes == 0 and run.j_max < V_PUSH_J and not run.nan and run.walls == 0
		print("v blocked creep AL1 %d (three cars across the road %.0f m ahead as wall, creeping away at %.1f m/s): %s; pushing: throttle pedal up to %d, at most %.1f m/s; after %.0f s: AI %.1f m/s, stuck timer %.1f s, push-dead timer %.1f s, recoveries %d: %s" % [
			road.node(int(floorf(f0))), V_AHEAD, creep, _block_text(ai, r), r.push_thr, r.push_v, run.ticks / 30.0,
			ai.car.v_long, ai.stuck_t, rc.push_dead_t, ai.recoveries, "ok" if okc else "FAIL"])
		return okc
	var hl := ai.car.crash.half.z + AiRacecraft._half(pups[0].car, road).y
	var seg_rec := ai.car.segment
	var ahead := INF
	for p: Puppet in pups: ahead = minf(ahead, -_d(ai, p) - hl)        # bumper gap of the AI ahead of the nearest car
	var clean: bool = rc.plan == AiRacecraft.Plan.NONE and rc.block == 0 and rc._fl_car == null and rc._held_car == null \
		and rc._track.is_empty()
	var run2 := Run.new()
	for _t in 30 * 4: _tick(ai, pups, r.col, run2)
	var dead := AiRacecraft.BLOCK_PUSH_DEAD
	var ok: bool = r.t_rec >= 0.0 and r.dead_rec >= dead - 0.05 and r.stuck_rec < AiDriver.STUCK_BLOCKED \
		and r.t_hit >= 0.0 and r.t_rec - r.t_hit >= dead and r.t_rec - r.t_hit <= dead + V_DEAD_TOL and r.t_past < 0.0 \
		and r.stages.has(3) and r.v_hit <= AiRacecraft.BLOCK_PUSH_V + 0.5 and rc.push_ticks >= roundi(30 * dead) \
		and r.push_thr >= V_PUSH_THR and run.j_max < V_PUSH_J and run.crashes == 0 and not run.nan and run.walls == 0 \
		and ahead >= AiDriver.RECOVER_GAP - 0.05 and clean and ai.recoveries == 1 and run2.contacts == 0 and not run2.nan \
		and run2.walls == 0 and run2.shoulder == 0 and ai.car.v_long > 10.0
	print("v blocked wall AL1 %d (three cars standing across the road %.0f m ahead, lateral -5.1 / 0 / +5.1 m, wall to wall): %s; pushing: throttle pedal up to %d (>= %d), at most %.1f m/s; recovery at %.1f s, %.1f s after the first contact (%.1f ... %.1f), the push moving nothing for %.1f s, stuck timer %.1f s (< %.1f), not past before; recovered to node %d (the cars at %d), %.1f m ahead of them (>= %.1f), racecraft state dropped %s, 4 s on: %.1f m/s, contacts %d, recoveries %d: %s" % [
		road.node(int(floorf(f0))), V_AHEAD, _block_text(ai, r), r.push_thr, V_PUSH_THR, r.push_v, r.t_rec, r.t_rec - r.t_hit,
		dead, dead + V_DEAD_TOL, r.dead_rec, r.stuck_rec, AiDriver.STUCK_BLOCKED, seg_rec, road.node(int(floorf(f0))), ahead,
		AiDriver.RECOVER_GAP, clean, ai.car.v_long, run2.contacts, ai.recoveries, "ok" if ok else "FAIL"])
	return ok

## v gap: a gap `narrow` m narrower than the AI between two standing cars in the middle, the tarmac beside them closed
## by two more (V_GAP_OUT apart), the shoulders free: 0.2 m: stage 1 through the middle of the gap; 0.5 m: not on the
## tarmac (BLOCK_OVERLAP in total), over the gravel.
func _blocked_gap(narrow: float) -> bool:
	var ai := _ai(380, 40.0)
	var f0 := ai.car_f() + V_AHEAD / 6.0
	var hw := ai.car.crash.half.x
	var pw := Puppet.new(pbs, road, f0, 0.0, 0.0).car.crash.half.x
	var li := hw - 0.5 * narrow + pw                   # the middle cars' centres: 2 hw - narrow between their sides
	var lo := li + 2.0 * pw + V_GAP_OUT                # the outer ones
	var pups := []
	for l: float in [-lo, -li, li, lo]: pups.append(Puppet.new(pbs, road, f0, l, 0.0))
	var r := _block_run(ai, pups)
	var run: Run = r.run
	var ok: bool = r.t_past >= 0.0 and r.t_past <= V_PAST and run.crashes == 0 and not run.nan and run.walls == 0 \
		and ai.recoveries == 0
	if narrow <= AiRacecraft.BLOCK_OVERLAP:
		ok = ok and r.stages == [1] and absf(r.t1) <= V_GAP_MID and run.shoulder == 0
	else:
		ok = ok and not r.stages.has(1) and r.stages.has(2) and ai.rc.blk_tight == 0
	print("v blocked gap AL1 %d (the gap between two cars standing in the middle %.1f m narrower than the AI: lateral +- %.2f m, two more at +- %.2f m): stage 1 target %s, past after %.1f s (<= %.0f), %s: %s" % [
		road.node(int(floorf(f0))), narrow, li, lo, ("%+.2f m" % r.t1) if not is_nan(r.t1) else "none", r.t_past, V_PAST,
		_block_text(ai, r), "ok" if ok else "FAIL"])
	return ok

## v stop: the two cars of `tight` brake to a stop in front of the AI: it stands nose to tail behind them, backs up and
## takes the tight gap.
func _blocked_stop() -> bool:
	var ai := _ai(380, 15.0)
	var f0 := ai.car_f() + V_STOP_AHEAD / 6.0
	var pups := [Puppet.new(pbs, road, f0, -1.8, V_STOP_V), Puppet.new(pbs, road, f0, 1.8, V_STOP_V)]
	var scr := func(t: float) -> void:
		for p: Puppet in pups: p.v = clampf(V_STOP_V - V_STOP_DECEL * maxf(t - V_STOP_T, 0.0), 0.0, V_STOP_V)
	var r := _block_run(ai, pups, scr)
	var run: Run = r.run
	var t_stand := V_STOP_T + V_STOP_V / V_STOP_DECEL
	var ok: bool = r.t_past >= 0.0 and r.t_past <= t_stand + V_STOP_PAST and r.stand <= V_STAND and ai.rc.backs >= 1 \
		and run.crashes == 0 and run.j_max < AiDriver.CONTACT_LIGHT_J and not run.nan and run.walls == 0 and run.shoulder == 0 \
		and ai.recoveries == 0 and ai.rc.block == 0 and ai.car.v_long > 10.0
	print("v blocked stop AL1 (two cars abreast %.0f m ahead at %.0f m/s, lateral -1.8 / +1.8 m, braking to a stop from %.0f s, standing from %.0f s): past after %.1f s (<= %.0f), back-ups %d, %s; 3 s later %.1f m/s: %s" % [
		V_STOP_AHEAD, V_STOP_V, V_STOP_T, t_stand, r.t_past, t_stand + V_STOP_PAST, ai.rc.backs, _block_text(ai, r),
		ai.car.v_long, "ok" if ok else "FAIL"])
	return ok

## v grid: the AI at a standing start behind a car standing in its lane: `go`: the car launches at the green light (no
## escalation), else it stays (the escalation only after the green light + BLOCK_TIME; then past it).
func _blocked_grid(go: bool) -> bool:
	var car := CarModel.new()
	car.load_pbs(pbs); car.set_track(road)
	Opponent.grid(car, road, 0.5)
	var ai := AiDriver.new()
	ai.setup(car, road, 0.85)
	ai.start_here()
	car.reset()
	var s := road.start(380, ai.line_off[380])
	car.heading = s.heading; car.segment = s.segment; car.pos = s.pos
	car.place_on_road()
	car.prev_pos = car.pos; car.prev_heading = car.heading; car.prev_height = car.height
	ai.restart()
	var f0 := ai.car_f() + (V_GRID_GAP + 2.0 * car.crash.half.z) / 6.0
	var p := Puppet.new(pbs, road, f0, AiRacecraft._line_at(ai, f0), 0.0)
	_start(ai, [p])
	var col := CarCollision.new(); var run := Run.new()
	var hold_ticks := roundi(V_GRID_HOLD * 30)
	var blk_hold := 0; var t_block := -1.0; var t_past := -1.0; var cnt_hold := 0
	while run.ticks < roundi(V_GRID_SECONDS * 30):
		ai.hold = run.ticks < hold_ticks
		if go and not ai.hold: p.v += V_GRID_ACC / 30.0
		_tick(ai, [p], col, run)
		if ai.hold: blk_hold = maxi(blk_hold, ai.rc.block); cnt_hold = maxi(cnt_hold, ai.rc._blk_ticks)
		if ai.rc.block > 0 and t_block < 0.0: t_block = run.ticks / 30.0
		if t_past < 0.0 and _d(ai, p) + 2.0 * car.crash.half.z < 0.0: t_past = run.ticks / 30.0
	var ok: bool = blk_hold == 0 and cnt_hold == 0 and not run.nan and run.walls == 0 and ai.recoveries == 0 and run.crashes == 0
	if go: ok = ok and ai.rc.blocks == 0 and run.contacts == 0 and car.v_long > 20.0
	else: ok = ok and t_block >= V_GRID_HOLD + AiRacecraft.BLOCK_TIME and t_past >= 0.0 and run.j_max < AiDriver.CONTACT_LIGHT_J
	print("v blocked grid AL1 380 (standing start, %.0f s countdown, a car %.0f m in front in its lane, %s): during the countdown escalation %d, held ticks counted %d; escalations %d (the first at %.1f s), back-ups %d, past the car at %.1f s, AI at the end %.1f m/s, contact ticks %d (impulse max %.1f), %s: %s" % [
		V_GRID_HOLD, V_GRID_GAP, "launching at the green light" if go else "not starting", blk_hold, cnt_hold, ai.rc.blocks, t_block,
		ai.rc.backs, t_past, car.v_long, run.contacts, run.j_max, _flags(ai, run), "ok" if ok else "FAIL"])
	return ok

## vx: exploration of the blocked road (see the header), no check.
func _explore(args: Array) -> void:
	var mode := "tight"; var ahead := 150.0; var v0 := 40.0; var node := 380
	for a: String in args:
		if a.begins_with("--mode="): mode = a.substr(7)
		if a.begins_with("--ahead="): ahead = float(a.substr(8))
		if a.begins_with("--v0="): v0 = float(a.substr(5))
		if a.begins_with("--node="): node = int(a.substr(7))
	var ai := _ai(node, v0)
	var f0 := ai.car_f() + ahead / 6.0
	var pups := []
	var lats := [-1.8, 1.8]
	if mode.begins_with("wall"): lats = [-5.1, 0.0, 5.1]
	if mode.begins_with("mid"): lats = [0.0]
	if mode.begins_with("line"): lats = [AiRacecraft._line_at(ai, f0)]
	for l: float in lats:
		var p := Puppet.new(pbs, road, f0, l, 0.0)
		if mode.begins_with("wall") or mode.begins_with("mid"): p.turn = PI * 0.5; p.place(true)
		if mode.ends_with("free"): p.free = true; p.car.driver = false
		pups.append(p)
	var r := _block_run(ai, pups)
	var mv := ""
	for p: Puppet in pups: mv += " [%.1f m ahead, lateral %.2f m, turned %.0f deg]" % [_d(ai, p), road.lateral(p.car.segment, p.car.pos), rad_to_deg(wrapf(p.car.heading - road.heading[road.node(p.car.segment)], -PI, PI))]
	print("vx %s (AI from node %d at %.0f m/s, the cars %.0f m ahead): past after %.1f s, recovery at %.1f s (stuck timer %.1f s), back-ups %d, %s; the cars at the end:%s; AI %.1f m/s" % [
		mode, node, v0, ahead, r.t_past, r.t_rec, r.stuck_rec, ai.rc.backs, _block_text(ai, r), mv, ai.car.v_long])

## z: two cars abreast (as c: no room beside them) coming towards the AI (the wrong way, or reversing) at Z_V from
## Z_AHEAD m: the follow cap counts their approach, so the AI is standing (below Z_VMAX) when they reach it (the
## bumper gap down to Z_GAP); before 2026-12-09 it took them as standing at the gap now and was still driving.
func _oncoming() -> bool:
	var ai := _ai(380, 40.0)
	var f0 := ai.car_f() + Z_AHEAD / 6.0
	var p1 := Puppet.new(pbs, road, f0, -1.8, -Z_V)
	var p2 := Puppet.new(pbs, road, f0, 1.8, -Z_V)
	_start(ai, [p1, p2])
	var col := CarCollision.new(); var run := Run.new()
	var hl := ai.car.crash.half.z + p1.car.crash.half.z
	var v_meet := NAN; var gap := INF; var cap_min := INF
	while run.ticks < 30 * 20:
		for p: Puppet in [p1, p2]:
			# facing the AI's way, moving backwards along the road (Puppet.place turns a car along its own move)
			var i := int(floorf(p.f))
			p.car.heading = road.heading[road.node(i)]; p.car.set_speed(-Z_V)
		_tick(ai, [p1, p2], col, run)
		for p: Puppet in [p1, p2]:
			p.car.heading = road.heading[road.node(int(floorf(p.f)))]; p.car.set_speed(-Z_V)
		gap = minf(_d(ai, p1), _d(ai, p2)) - hl
		if ai.rc.why.begins_with("follow"): cap_min = minf(cap_min, ai.rc.cap)
		if gap <= Z_GAP or run.contacts > 0: v_meet = ai.car.v_long; break
	var ok := not run.nan and run.walls == 0 and run.shoulder == 0 and ai.recoveries == 0 and v_meet <= Z_VMAX
	print("z oncoming AL1 (two cars abreast %.0f m ahead coming towards the AI at %.0f m/s, lateral -1.8 / +1.8 m): the AI at %.1f m/s (<= %.1f) when they are %.1f m from it after %.1f s (bumper gap %.1f m, contacts %d), follow cap min %.1f m/s, %s: %s" % [
		Z_AHEAD, Z_V, v_meet, Z_VMAX, Z_GAP, run.ticks / 30.0, gap, run.contacts, cap_min, _flags(ai, run), "ok" if ok else "FAIL"])
	return ok

## d: a car held beside the AI where the AI's line swings over to its side.
func _alongside() -> bool:
	var ai := _ai(8, 30.0)
	var my := road.lateral(ai.car.segment, ai.car.pos)
	var lat := my + ai.car.crash.half.x * 2.0 + 0.9
	var p := Puppet.new(pbs, road, ai.node_f(ai.car), lat, ai.car.v_long)
	_start(ai, [p])
	var col := CarCollision.new(); var run := Run.new()
	var line_max := -INF
	while run.ticks < 30 * 6:
		p.v = ai.car.v_long
		p.f = ai.node_f(ai.car) - 1.25 * p.v / CarModel.TICK / 6.0    # step() moves it level with the AI again
		_tick(ai, [p], col, run)
		line_max = maxf(line_max, ai.line_off[road.node(ai.car.segment)])
	var ok := _common(ai, run) and run.side_gap >= SIDE_GAP_MIN
	print("d alongside AL1 20 ... (car held beside on the right at lateral %.1f m, the AI's line goes to %+.1f m): gap between the sides min %.2f m (>= %.1f), AI at node %d, %s: %s" % [
		lat, line_max, run.side_gap, SIDE_GAP_MIN, ai.car.segment, _flags(ai, run), "ok" if ok else "FAIL"])
	return ok

## e: the player's car close in front (with a car beside it: no room), both slowing down.
func _horn(player: bool) -> bool:
	var ai := _ai(385, 30.0)
	var v0 := ai.car.v_long
	# the two cars abreast as in c (HORN_LAT from the middle: no room on either side), the player on the AI's side (in
	# its lane). Until 2026-12-08 the player was at the AI's lateral and the other car 2.5 m beside it towards the middle:
	# that left room on the far side of the other car, which the AI, held up, now takes (crossing behind it)
	var f0 := ai.car_f() + (ai.car.crash.half.z * 2.0 + 2.0) / 6.0
	var sd := 1.0 if road.lateral(ai.car.segment, ai.car.pos) >= _mid(f0) else -1.0
	var p1 := Puppet.new(pbs, road, f0, _mid(f0) + sd * HORN_LAT, v0)
	var p2 := Puppet.new(pbs, road, f0, _mid(f0) - sd * HORN_LAT, v0)
	_start(ai, [p1, p2])
	if player: ai.rc.players = [p1.car]
	var col := CarCollision.new(); var run := Run.new()
	var on := PackedByteArray(); var late := 0; var hs: Array[int] = []
	var n := 30 * 14
	while run.ticks < n:
		var t := run.ticks / 30.0
		var vp := maxf(v0 - 3.0 * t, 0.7 * v0)
		if t > HORN_PULL_T: vp = 0.7 * v0 + HORN_PULL_A * (t - HORN_PULL_T)
		p1.v = vp; p2.v = vp
		var h0 := ai.rc.honks
		_tick(ai, [p1, p2], col, run)
		on.append(1 if ai.rc.honking else 0)
		if ai.rc.honks > h0: hs.append(run.ticks - 1)
		if ai.rc.honking and run.ticks > n - 30 * HORN_QUIET: late += 1
	# honks: from each start (the honk counter went up) the ticks with the horn on, up to the next start (a follower
	# close behind honks one after the other with gaps of 0 ... 3 ticks, so runs of the horn can join)
	var lens: Array[int] = []; var starts: Array[int] = []
	for i in hs.size():
		var k := hs[i]; var e := hs[i + 1] if i + 1 < hs.size() else on.size()
		while k < e and on[k] == 1: k += 1
		lens.append(k - hs[i]); starts.append(hs[i])
		if k < e and on.slice(k, e).has(1): lens[i] = 99      # the horn on again without a new honk: not one at a time
	# series: honks whose starts are less than HORN_COOLDOWN s apart; their span (first start to the horn's last tick)
	var bursts: Array = []             # [first start, last horn tick]
	for i in starts.size():
		var last := starts[i] + lens[i] - 1
		if bursts.is_empty() or starts[i] - bursts[-1][1] > 30 * AiRacecraft.HORN_COOLDOWN * 0.5: bursts.append([starts[i], last])
		else: bursts[-1][1] = last
	var spans: Array[float] = []; var gaps: Array[float] = []
	var burst_ok := true
	for b in bursts.size():
		spans.append((bursts[b][1] - bursts[b][0] + 1) / 30.0)
		if spans[b] > AiRacecraft.HORN_BURST + 0.05: burst_ok = false
		if b > 0:
			gaps.append((bursts[b][0] - bursts[b - 1][1] - 1) / 30.0)
			if gaps[-1] < AiRacecraft.HORN_COOLDOWN - 0.05: burst_ok = false
	var len_ok := true; var res_ok := true
	for i in lens.size():
		# a honk that runs into the next one would show as one run longer than 19 ticks; starts follow 4-tick checks
		# (within a series; the last honk of a series may be cut by HORN_BURST)
		var cut := i + 1 == lens.size() or starts[i + 1] - starts[i] > 30 * AiRacecraft.HORN_COOLDOWN * 0.5
		if (lens[i] < AiRacecraft.HORN_LEN and not cut) or lens[i] > AiRacecraft.HORN_LEN + AiRacecraft.HORN_RAND - 1: len_ok = false
		if i > 0 and not (starts[i] - starts[i - 1] > 30 * AiRacecraft.HORN_COOLDOWN * 0.5) and (starts[i] - starts[i - 1]) % AiRacecraft.HORN_CHECK != 0: res_ok = false
	var good := _common(ai, run) and late == 0 and len_ok and res_ok and burst_ok
	if player: good = good and bursts.size() == 2 and ai.rc.honks == lens.size()
	else: good = good and ai.rc.honks == 0
	print("e horn (%s 2 m ahead, both slowing from %.0f to %.0f m/s, pulling away from %.1f s, no room beside): honks %d, lengths %s ticks, series %s s apart %s s, starts on the 4-tick checks %s, honk ticks in the last %.0f s %d, bumper gap min %.1f m, AI v min %.1f m/s, %s: %s" % [
		"the player's car" if player else "a car that is not a player", v0, 0.7 * v0, HORN_PULL_T, ai.rc.honks, str(lens), str(spans), str(gaps), res_ok, HORN_QUIET, late,
		run.bump_gap, run.vmin, _flags(ai, run), "ok" if good else "FAIL"])
	return good

## f: a faster car close behind before the right-hander at node 1055. Defend off: compared with the AI's own run
## without the other car (the same ticks, every position within OFF_SAME m).
func _defend(on: bool) -> bool:
	var r := _defend_run(on, true)
	var good: bool = r.ok
	var same := ""
	if on: good = good and r.defends <= 1 and r.rev <= DEF_REVERSALS
	else:
		var alone := _defend_run(false, false)
		var dmax := 0.0
		for i in mini(r.pos.size(), alone.pos.size()): dmax = maxf(dmax, (r.pos[i] - alone.pos[i]).length())
		good = good and r.defends == 0 and r.moves == 0 and dmax <= OFF_SAME
		same = ", largest distance from its run without the other car %.3f m (<= %.2f)" % [dmax, OFF_SAME]
	print("f defend %s (car 15 m behind, 3 m/s faster, right-hander at node 1055): defends %d (<= 1; committed at node %d), moves %d, inside of the line max %.1f m, direction changes of the steering reference against the line %d (<= %d)%s, AI at node %d, v min %.1f m/s, decisions %s, %s: %s" % [
		"on " if on else "off", r.defends, r.commit, r.moves, r.shift_max, r.rev, DEF_REVERSALS, same, r.seg, r.run.vmin,
		r.ai.rc.def_corners, _flags(r.ai, r.run), "ok" if good else "FAIL"])
	return good

func _defend_run(on: bool, attacker: bool) -> Dictionary:
	var ai := _ai(935, 68.0, on)
	var f0 := ai.car_f() - (ai.car.crash.half.z * 2.0 + 15.0) / 6.0
	var p := Puppet.new(pbs, road, f0, AiRacecraft._line_at(ai, f0), ai.car.v_long + 3.0)
	var pups: Array = [p] if attacker else []
	_start(ai, pups)
	var col := CarCollision.new(); var run := Run.new()
	var shift_max := 0.0; var rev := 0; var dir := 0; var ext := 0.0; var commit_seg := -1
	var pos := PackedVector2Array()
	while run.ticks < 30 * 15 and ai.car.segment < DEF_END:
		# the attacker: on the AI's line, 3 m/s faster; behind the AI in its lane it keeps 8 m, beside it keeps 0.6 m
		# between the sides (a scripted car that never steers into the AI)
		var my := road.lateral(ai.car.segment, ai.car.pos)
		p.lat = AiRacecraft._line_at(ai, p.f)
		var d := _d(ai, p)
		var hl := ai.car.crash.half.z + p.car.crash.half.z
		var clear := ai.car.crash.half.x + p.car.crash.half.x + 0.6
		if absf(d) < hl + 3.0:
			var pl := road.lateral(p.car.segment, p.car.pos)
			p.lat = minf(p.lat, my - clear) if pl < my else maxf(p.lat, my + clear)
		var same := absf(p.lat - my) < clear
		p.v = ai.car.v_long + 3.0 if (not same or -d - hl > 8.0) else ai.car.v_long - 1.0
		_tick(ai, pups, col, run)
		pos.append(ai.car.pos)
		if commit_seg < 0 and ai.rc.plan == AiRacecraft.Plan.DEFEND: commit_seg = ai.car.segment
		# the AI's lateral against its line, + = towards the inside (right)
		shift_max = maxf(shift_max, road.lateral(ai.car.segment, ai.car.pos) - AiRacecraft._line_at(ai, ai.car_f()))
		# direction changes of the reference the AI steers to, against its line (plan + merge at the car)
		var x: float = ai.dbg.get("rc", 0.0) + ai.dbg.get("rejoin", 0.0)
		if dir >= 0 and x < ext - REV_HYST:
			if dir > 0: rev += 1
			dir = -1; ext = x
		elif dir <= 0 and x > ext + REV_HYST:
			if dir < 0: rev += 1
			dir = 1; ext = x
		elif (dir > 0 and x > ext) or (dir < 0 and x < ext): ext = x
	return {ok = _common(ai, run), ai = ai, run = run, defends = ai.rc.defends, moves = ai.rc.moves, commit = commit_seg,
		shift_max = shift_max, rev = rev, seg = ai.car.segment, pos = pos}

## g / h / i: a car `gap` m ahead (bumper to bumper) of the AI (on its line at `node`, v0, settled), braking from the
## AI's speed to a standstill with `decel` (m/s^2; < 0: standing from the start). `on_line`: it drives the AI's racing
## line while it brakes (as a player would; g would stand where the line crosses the middle of the road, about node 316),
## else it holds the middle of the road. The AI goes around it: passed, 0 contacts, its speed above STOP_VMIN of its
## speed at the scenario's start (of the lower of that and its own minimum over the same ticks without the other car:
## i brakes for the corners at 1055 ... 1090 anyway).
## `light`: light contacts allowed (i: the car swerves into the AI as it passes; owner 2026-12-08: the AI ahead holds
## its place, the contact is accepted): impulse below AiDriver.CONTACT_LIGHT_J, no crash, no squeeze lift / brake ahead.
func _stop_ahead(name: String, node: int, v0: float, gap: float, decel: float, on_line: bool, light := false) -> bool:
	var r := _stop_run(node, v0, gap, decel, true, on_line)
	var alone := _stop_run(node, v0, gap, decel, false, on_line)
	var ref: float = minf(r.v_start, alone.run.vmin)
	var base: bool = r.ok
	if light: base = _common_light(r.ai, r.run)
	var ok: bool = base and r.t_pass > 0.0 and r.run.vmin >= STOP_VMIN * ref
	print("%s AL1 (car %s %.0f m ahead at node %d, %s): passed after %.1f s, side gap min %.2f m, bumper gap min %.1f m, AI v at the start %.1f m/s, min %.1f m/s (%.0f %% of %.1f; alone %.1f), passes %d, moves %d, %s: %s" % [
		name, "on the AI's line" if on_line else "in the middle", gap, r.node_p, ("braking from %.0f m/s at %.0f m/s^2, stands at node %s" % [r.v_start, decel, str(r.stop) if r.stop >= 0 else "- (passed before)"]) if decel > 0.0 else "standing",
		r.t_pass, r.run.side_gap, r.run.bump_gap, r.v_start, r.run.vmin, 100.0 * r.run.vmin / ref, ref, alone.run.vmin,
		r.ai.rc.passes, r.ai.rc.moves, _flags(r.ai, r.run) + (", contact impulse max %.2f, crashes %d, squeeze lift / brake ticks while ahead %d" % [r.run.j_max, r.run.crashes, r.run.sq_ahead] if light else ""), "ok" if ok else "FAIL"])
	return ok

func _stop_run(node: int, v0: float, gap: float, decel: float, other: bool, on_line := false) -> Dictionary:
	# on_line: the car drives on the AI's racing line (its lateral follows the line) instead of holding the middle
	var ai := _ai(node, v0)
	var v_start := ai.car.v_long
	var f0 := ai.car_f() + (gap + 2.0 * ai.car.crash.half.z) / 6.0
	var p := Puppet.new(pbs, road, f0, AiRacecraft._line_at(ai, f0) if on_line else _mid(f0), v_start if decel > 0.0 else 0.0)
	var pups: Array = [p] if other else []
	_start(ai, pups)
	var col := CarCollision.new(); var run := Run.new()
	var t_pass := -1.0; var n := 30 * 25; var stop := -1
	while run.ticks < n:
		if decel > 0.0: p.v = maxf(p.v - decel / 30.0, 0.0)
		if stop < 0 and p.v <= 0.0: stop = int(p.f)
		if on_line and p.v > 0.0: p.lat = AiRacecraft._line_at(ai, p.f)
		if other: _tick(ai, pups, col, run)
		else:
			p.step(); _tick(ai, [], col, run)
		if t_pass < 0.0 and _d(ai, p) < -10.0:
			t_pass = run.ticks / 30.0; n = mini(n, run.ticks + 30 * 3)
	return {ok = _common(ai, run), ai = ai, run = run, t_pass = t_pass, v_start = v_start, node_p = int(f0), stop = stop}

## j / k: a slower car ahead (`at` > 0: at that node, < 0: -at m ahead of the AI); `beside` 0: on the AI's line (the
## AI plans its pass), else this many m beside it, towards the middle of the road (the AI's path is clear). When the AI
## would reach it (bumper gap / closing speed now) within dt + cut_t, it moves into the AI's path (the pass target, or
## the AI's line where it is; smoothstep over cut_t) and holds it there: it is in the AI's path dt before the AI
## reaches it. Expect: the AI takes another gap, passed, 0 contacts, and (dt > CUT_HARD) its speed from the cut on
## stays above CUT_VMIN of the lower of its speed at the cut and its own minimum over the same ticks without the car.
func _cut_in(name: String, node: int, v0: float, at: float, vp: float, beside: float, dt: float) -> bool:
	if cut_vp > 0.0: vp = cut_vp
	if cut_at != 0.0: at = cut_at
	var r := _cut_run(node, v0, at, vp, beside, dt, true)
	var alone := _cut_run(node, v0, at, vp, beside, dt, false)
	var c0: int = r.cut_tick
	var va := INF
	if c0 >= 0:
		for i in range(c0, mini(r.end_tick, alone.vs.size())): va = minf(va, alone.vs[i])
	var ref: float = minf(r.v_cut, va)
	var vmin := INF
	if c0 >= 0:
		for i in range(c0, r.vs.size()): vmin = minf(vmin, r.vs[i])
	var ok: bool = r.ok and r.t_pass > 0.0 and c0 >= 0
	if dt > CUT_HARD: ok = ok and vmin >= CUT_VMIN * ref
	print("%s cut-in %.1f s (car at %.0f m/s from node %d, %s, moves %+.1f -> %+.1f m in %.1f s, into the AI's %s, AI at node %d): passed after %.1f s on the %s, AI v at the cut %.1f m/s, min %.1f m/s (%.0f %% of %.1f; alone %.1f), brake max %d, side gap min %.2f m, bumper gap min %.1f m, passes %d, moves %d, %s: %s" % [
		name, dt, vp, r.node_p, ("%.1f m beside the AI's line" % beside) if beside != 0.0 else "on the AI's line", r.lat0, r.lat1, r.cut_len,
		"line" if r.into_line else "pass target", r.cut_node, r.t_pass, r.side, r.v_cut, vmin, 100.0 * vmin / maxf(ref, 0.1), ref, va,
		r.brk, r.run.side_gap, r.run.bump_gap, r.ai.rc.passes, r.ai.rc.moves, _flags(r.ai, r.run), "ok" if ok else "FAIL"])
	return ok

func _cut_run(node: int, v0: float, at: float, vp: float, beside: float, dt: float, other: bool) -> Dictionary:
	var ai := _ai(node, v0)
	var f0 := at if at > 0.0 else ai.car_f() - at / 6.0
	var off := 0.0
	if beside != 0.0: off = beside * (-1.0 if AiRacecraft._line_at(ai, f0) > _mid(f0) else 1.0)
	var p := Puppet.new(pbs, road, f0, AiRacecraft._line_at(ai, f0) + off, vp)
	var pups: Array = [p] if other else []
	_start(ai, pups)
	var col := CarCollision.new(); var run := Run.new()
	var t_pass := -1.0; var n := 30 * 20; var cut := -1; var lat0 := 0.0; var lat1 := 0.0; var into_line := false
	var v_cut := 0.0; var cut_node := -1; var side := "-"; var brk := 0; var cut_len := cut_t
	var vs := PackedFloat32Array()
	while run.ticks < n:
		p.v = minf(vp, CUT_SHARE * ai.profile_at(p.f))      # slower than the AI, also in the corners
		var d := _d(ai, p)
		var gap := d - ai.car.crash.half.z - p.car.crash.half.z
		if cut < 0:
			p.lat = AiRacecraft._line_at(ai, p.f) + off
			var rc := ai.rc
			var ready: bool = (rc.plan == AiRacecraft.Plan.PASS and rc.plan_car == p.car) or beside != 0.0
			var to: float = rc.plan_t if rc.plan != AiRacecraft.Plan.NONE else AiRacecraft._line_at(ai, p.f)
			var tt := maxf(cut_t, sqrt(6.0 * absf(to - p.lat) / cut_accel))
			if other and ready and gap > 0.0 and gap / (1.25 * maxf(ai.car.v_long - p.v, 0.1)) <= dt + tt:
				cut = run.ticks; lat0 = p.lat; v_cut = ai.car.v_long; cut_node = ai.car.segment
				into_line = rc.plan == AiRacecraft.Plan.NONE
				lat1 = to; cut_len = tt
		if cut >= 0:
			if into_line: lat1 = AiRacecraft._line_at(ai, p.f)
			p.lat = lerpf(lat0, lat1, smoothstep(0.0, 1.0, (run.ticks - cut) / (30.0 * cut_len)))
		if other: _tick(ai, pups, col, run)
		else:
			p.step(); _tick(ai, [], col, run)
		vs.append(ai.car.v_long)
		if trace and other and cut >= 0 and t_pass < 0.0:
			var ob := ai.rc._obs_of(p.car)
			print("    t %5.2f v %5.1f brk %3d lat %5.2f | p d %5.1f gap %5.1f lat %5.2f lp %5.2f | %s ev %s" % [(run.ticks - cut) / 30.0, ai.car.v_long,
				ai.car.brake_pos, road.lateral(ai.car.segment, ai.car.pos), d, gap, p.lat, ob.get("lp", 0.0), ("G" if ai.car.on_ground else "A") + ("C" if ai.car.crashed else "") + ai.rc.text().substr(19), str(ai.rc._ev) + " bl %s m %.1f pl %.2f" % [str(not ai.rc._blocker(ai).is_empty()), ai.rc._meet(ai, ob) if not ob.is_empty() else 0.0, ai.rc._plan_lat(ai, ai.rc._f_ahead(ai, ai.rc._f, ai.rc._meet(ai, ob) if not ob.is_empty() else 0.0))]])
		if cut >= 0 and t_pass < 0.0: brk = maxi(brk, ai.car.brake_pos)
		if other and t_pass < 0.0 and _d(ai, p) < -10.0:
			t_pass = (run.ticks - cut) / 30.0 if cut >= 0 else -2.0; n = mini(n, run.ticks + 30 * 2)
			side = "left" if road.lateral(ai.car.segment, ai.car.pos) < road.lateral(p.car.segment, p.car.pos) else "right"
	if not other: return {vs = vs}
	return {ok = _common(ai, run), ai = ai, run = run, t_pass = t_pass, cut_tick = cut, end_tick = run.ticks, v_cut = v_cut,
		node_p = int(f0), lat0 = lat0, lat1 = lat1, cut_node = cut_node, side = side, brk = brk, vs = vs, into_line = into_line,
		cut_len = cut_len}

## l / m: a car beside the AI on the right (0.9 m between the sides; m: SQM_AHEAD m ahead) moves across towards the AI
## until it takes SQ_OVER / SQM_OVER m of the AI's place at the edge of the tarmac (AiDriver.EDGE_MARGIN from the left
## verge); l slowly (SQ_VLAT), m fast (smoothstep over SQM_T). Its speed: the AI's, at least the start speed (the AI can
## only drop back by lifting or braking). AL1 straight from node 214 (the AI's line 1.3 m from the left verge).
func _squeeze(fast: bool, ahead := SQM_AHEAD) -> bool:
	var ai := _ai(214, 45.0)
	var c := ai.car
	var v0 := c.v_long
	var my := road.lateral(c.segment, c.pos)
	var hw := c.crash.half.x
	var lat0 := my + 2.0 * hw + 0.9
	var f0 := ai.node_f(c) + (ahead / 6.0 if fast else 0.0)
	var p := Puppet.new(pbs, road, f0, lat0, v0)
	_start(ai, [p])
	var col := CarCollision.new(); var run := Run.new()
	var edge := -road.verge_l[road.node(c.segment)] + AiDriver.EDGE_MARGIN
	# the scripted car cannot be pushed back: the mirrored m (the AI ahead, holding the edge) takes only SQ_OVER, else
	# it would shove the AI onto the shoulder whatever it does
	var behind := fast and ahead >= c.crash.half.z
	var lat1 := edge + hw - (SQM_OVER if behind else SQ_OVER) + p.car.crash.half.x
	var lat_min := INF; var d_end := 0.0
	while run.ticks < 30 * 8:
		var t := run.ticks / 30.0
		if fast: p.lat = lerpf(lat0, lat1, smoothstep(0.0, SQM_T, t))
		else: p.lat = maxf(lat0 - SQ_VLAT * t, lat1)
		p.v = maxf(c.v_long, v0)
		_tick(ai, [p], col, run)
		lat_min = minf(lat_min, road.lateral(c.segment, c.pos))
		d_end = _d(ai, p)
		if trace and run.ticks % 3 == 0:
			print("    t %4.2f lat %+5.2f v %4.1f steer %+5.1f thr %3d brk %3d rj %+5.2f rc %+5.2f err %+5.2f exit %s edge %s us %.2f | p lat %+5.2f d %+4.1f | %s" % [
				t, road.lateral(c.segment, c.pos), c.v_long, c.steer, c.pedal_pos, c.brake_pos, ai.dbg.rejoin, ai.dbg.rc, ai.dbg.err,
				ai.dbg.exit, ai.dbg.edge, ai.dbg.us, p.lat, _d(ai, p), ai.rc.why])
	var rc := ai.rc
	var ok := _common_light(ai, run)
	if behind:
		# the AI behind: it gives way with a lift and at most the minimal impulse, the speed lost within SQUEEZE_LOSS
		ok = ok and rc.sq_lifts + rc.sq_brakes > 0 and run.brk_max <= ceili(AiRacecraft.SQUEEZE_BRAKE * 255.0) \
			and run.vmin >= v0 - AiRacecraft.SQUEEZE_LOSS
	else:
		# the AI ahead (l: level, m: the car's centre behind the AI's front): on the throttle, no lift, no brake
		ok = ok and run.brk_max == 0 and rc.sq_lifts + rc.sq_brakes == 0 and run.vmin >= SQ_VKEEP * v0
	print("%s (car beside on the right moves %s from %+.1f to %+.1f m, the tarmac's edge for the AI's centre %+.1f m, verge %+.1f m): AI lateral min %+.2f m, v at the start %.1f m/s, min %.1f m/s, brake max %d, squeezed ticks %d (hold %s, lift %s, brake %s), the other car %+.1f m ahead at the end, contact impulse max %.2f, crashes %d, %s: %s" % [
		("m cut-in, AI %s, car centre %+.1f m ahead," % ["behind" if behind else "ahead", ahead]) if fast else "l squeeze", ("fast (%.1f s)" % SQM_T) if fast else ("slowly (%.1f m/s)" % SQ_VLAT), lat0, lat1, edge,
		-road.verge_l[road.node(c.segment)], lat_min, v0, run.vmin, run.brk_max, rc.squeezed, rc.get("sq_holds"), rc.get("sq_lifts"), rc.get("sq_brakes"),
		d_end, run.j_max, run.crashes, _flags(ai, run), "ok" if ok else "FAIL"])
	return ok

## n: a car beside the AI's line just ahead (rear N_GAP m ahead of the AI's front) cuts across until it overlaps the
## AI's lane by N_OVER m, `dv` m/s faster (or slower) than the AI, its speed constant. AL1 straight from node 220.
func _cut_front(dv: float) -> bool:
	var ai := _ai(220, 45.0)
	var c := ai.car
	var v0 := c.v_long
	var hw := c.crash.half.x
	var f0 := ai.car_f() + (2.0 * c.crash.half.z + N_GAP) / 6.0
	var line0 := AiRacecraft._line_at(ai, f0)
	var side := -1.0 if line0 > _mid(f0) else 1.0                       # beside the line towards the middle of the road
	var off0 := side * (2.0 * hw + 0.6)
	var off1 := side * (2.0 * hw - N_OVER)
	var p := Puppet.new(pbs, road, f0, line0 + off0, v0 + dv)
	_start(ai, [p])
	var col := CarCollision.new(); var run := Run.new()
	var below := 0; var below_max := 0.0; var passed := false; var gaps := PackedFloat32Array(); var caught := false
	while run.ticks < 30 * 8:
		var t := run.ticks / 30.0
		p.lat = AiRacecraft._line_at(ai, p.f) + lerpf(off0, off1, smoothstep(0.0, N_T, t))
		_tick(ai, [p], col, run)
		# the follow cap below the AI's speed (it would lift or brake for the car) until the AI first reaches the car's
		# speed (from then on it is a slower car: the AI, below its profile, follows it tight and passes it; since
		# 2026-12-08 a pass starts only when the AI is really closing, no longer behind the faster car at the cut)
		caught = caught or c.v_long >= p.v
		if ai.rc.why.begins_with("follow") and ai.rc.cap < c.v_long - 0.01 and not (dv > 0.0 and caught):
			below += 1; below_max = maxf(below_max, c.v_long - ai.rc.cap)
		if _d(ai, p) < 0.0: passed = true
		if run.ticks > 30 * 5: gaps.append(_d(ai, p) - c.crash.half.z - p.car.crash.half.z)
	var g_end := gaps[gaps.size() - 1]
	var ok := _common(ai, run)
	if dv > 0.0: ok = ok and run.brk_max == 0 and below == 0 and run.vmin >= v0 - 0.1
	else: ok = ok and passed
	print("n cut-in %s (car %+.0f m/s, rear %.0f m ahead, cuts across in %.1f s to %.1f m into the AI's lane): AI v at the start %.1f m/s, min %.1f m/s, brake max %d, follow cap below the AI's speed %d ticks (max %.1f m/s), passed %s, bumper gap min %.1f m, at the end %.1f m, passes %d, %s: %s" % [
		"faster" if dv > 0.0 else "slower", dv, N_GAP, N_T, N_OVER, v0, run.vmin, run.brk_max, below, below_max, passed,
		run.bump_gap, g_end, ai.rc.passes, _flags(ai, run), "ok" if ok else "FAIL"])
	return ok

## o: a car on the AI's line just ahead that pulls away (faster than the AI and accelerating harder): no pass plan,
## the AI stays on its line and does not brake.
func _pull_away() -> bool:
	var ai := _ai(220, 45.0)
	var c := ai.car
	var f0 := ai.car_f() + (2.0 * c.crash.half.z + PULL_GAP) / 6.0
	var p := Puppet.new(pbs, road, f0, AiRacecraft._line_at(ai, f0), c.v_long + PULL_DV0)
	_start(ai, [p])
	var col := CarCollision.new(); var run := Run.new()
	var pass_ticks := 0; var off_max := 0.0
	while run.ticks < int(30 * PULL_SECONDS):
		p.lat = AiRacecraft._line_at(ai, p.f)
		p.v = maxf(p.v, c.v_long + PULL_DV0) + PULL_A / 30.0
		_tick(ai, [p], col, run)
		if ai.rc.plan == AiRacecraft.Plan.PASS: pass_ticks += 1
		# off its own path: the line, or the side the lazy line holds there (AiDriver "Lazy line"; no plan runs)
		off_max = maxf(off_max, absf(road.lateral(c.segment, c.pos) - ai._ref_base(ai.car_f())))
	var gap_end := _d(ai, p) - c.crash.half.z - p.car.crash.half.z
	var ok := _common(ai, run) and ai.rc.passes == 0 and pass_ticks == 0 and off_max <= PULL_LAT and run.brk_max == 0
	print("o pulls away AL1 220 (car on the AI's line %.0f m ahead, at least %.0f m/s faster than the AI, speeding up at %.0f m/s^2): passes %d, pass ticks %d, off its path (line / lazy side) max %.2f m (<= %.1f), brake max %d, AI v %.1f -> %.1f m/s, gap at the end %.0f m, %s: %s" % [
		PULL_GAP, PULL_DV0, PULL_A, ai.rc.passes, pass_ticks, off_max, PULL_LAT, run.brk_max, run.vmin, c.v_long, gap_end,
		_flags(ai, run), "ok" if ok else "FAIL"])
	return ok

## rb: racecraft plans with the speed and limits the driver really uses under the rubber band (2026-12-09). (1) The AI
## ahead at full effect (rb_k -1: a player RB_X_BEHIND m behind fed in every tick) on the AL1 straight from node 400 at its
## capped speed (AiDriver.rb_cap), a car on its line RB_X_GAP m ahead (bumper gap) RB_X_DV slower than that cap, far
## below the uncapped profile: no pass (it could not get by at the cap; before, the profile counted: held up behind it, a
## gain on the profile's path, a pass planned), it follows, 0 contacts. (2) Behind at full effect (rb_k +1): racecraft's
## curve limit (AiDriver.v_curv_eff, _path_cap / _gains) at the line's own curvature is nowhere in AL1's corners below
## the boosted profile (RB_X_TOL; before: AiDriver.v_for_curv, the unboosted limit, printed for comparison).
func _rubber_limits() -> bool:
	var ai := _ai(400, 45.0)
	ai.rubber = true
	ai.rebuild_profiles(); ai.set_player_car(pbs)
	ai.rb_k = -1.0
	var cap := ai.rb_cap()
	var prof0 := ai.profile_at(ai.car_f())
	ai.car.set_speed(cap)
	var c := ai.car
	var f0 := ai.car_f() + (2.0 * c.crash.half.z + RB_X_GAP) / 6.0
	var p := Puppet.new(pbs, road, f0, AiRacecraft._line_at(ai, f0), cap - RB_X_DV)
	_start(ai, [p])
	var col := CarCollision.new(); var run := Run.new()
	var pass_ticks := 0; var k_max := -1.0; var v_max := 0.0
	while run.ticks < int(30 * RB_X_SECONDS) and c.segment < 590:
		ai.set_player(ai.car_f() - RB_X_BEHIND / AiDriver.RB_NODE_LEN, c.v_long)
		p.lat = AiRacecraft._line_at(ai, p.f)
		_tick(ai, [p], col, run)
		if ai.rc.plan == AiRacecraft.Plan.PASS: pass_ticks += 1
		k_max = maxf(k_max, ai.rb_k); v_max = maxf(v_max, c.v_long)
	var gap_end := _d(ai, p) - c.crash.half.z - p.car.crash.half.z
	var ok1 := _common(ai, run) and ai.rc.passes == 0 and pass_ticks == 0 and prof0 - cap > AiRacecraft.PASS_DV
	print("rb ahead AL1 400 (rubber band full ahead, rb_k max %+.2f: cap %.1f m/s, profile %.1f m/s; a car %.0f m ahead on the line %.1f m/s below the cap): passes %d, pass ticks %d, AI v max %.1f m/s, bumper gap at the end %.1f m, %s: %s" % [
		k_max, cap, prof0, RB_X_GAP, RB_X_DV, ai.rc.passes, pass_ticks, v_max, gap_end, _flags(ai, run), "ok" if ok1 else "FAIL"])
	# (2) behind, full effect: the curve limit racecraft uses against the profile the driver follows
	ai.rb_k = 1.0
	var worst := INF; var worst_n := -1; var old := INF; var corners := 0
	for n in road.count - 1:
		if ai.stop_node >= 0 and n >= ai.stop_node: break               # past the finish line the profile ignores curves
		if absf(ai.curv[n]) < AiRacecraft.CORNER_K: continue
		corners += 1
		var pv := ai.profile_at(float(n))
		var d := ai.v_curv_eff(ai.curv[n], n) - pv
		if d < worst: worst = d; worst_n = n
		old = minf(old, ai.v_for_curv(ai.curv[n], n) - pv)
	ai.rb_k = 0.0
	var ok2 := corners > 0 and worst >= -RB_X_TOL
	print("rb behind AL1 (rubber band full behind, %d corner nodes): racecraft's curve limit at the line's curvature - the boosted profile min %+.3f m/s at node %d (>= -%.2f; the unboosted v_for_curv: min %+.2f m/s): %s" % [
		corners, worst, worst_n, RB_X_TOL, old, "ok" if ok2 else "FAIL"])
	return ok1 and ok2

## p: the defence (owner's decision 2026-12-08: a short door-closing move against a real attack). CZR1 (default
## strength) at its profile speed from `node` on `track` until `end` (node); one scripted car behind it: `script`
## (Callable(ai, t) -> Vector2(rel, dv)) gives its place against the AI's own track (rel, m, + = right; AiRacecraft._track)
## and its speed against the AI's (dv); it starts `gap0` m behind (bumper gap), the gap follows from dv. Returns the
## defences ({node, side, t, why, door, done: how far the AI got towards its target at the plan's end (m, + = beyond)}),
## re-targets of a running defence, the AI's largest lateral difference from its run alone at the same node, the run.
## `held`: the script holds the car at `gap0` whatever dv (a kinematic car: its speed reads dv faster, its place does not
## follow it), so a decision at one gap and closing speed can be checked without timing the approach.
func _p_run(track: String, node: int, end: int, gap0: float, script: Callable, other := true, held := false) -> Dictionary:
	var al1 := road
	road = TrackRoad.load_json("res://tracks/%s/%s_road.json" % [track, track])
	var czr: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cars/CZR1.json"))
	var ai := _ai(node, 0.0, true, czr, AiDriver.STRENGTH_DEFAULT)
	ai.car.set_speed(ai.profile_at(ai.car_f()))
	for _t in P_SETTLE: ai.tick()                                      # alone at its profile speed first
	var hl := ai.car.crash.half.z
	var g := gap0
	var f0 := ai.car_f() - (2.0 * hl + g) / AiDriver.RB_NODE_LEN
	var p := Puppet.new(pbs, road, f0, road.lateral(ai.car.segment, ai.car.pos), ai.car.v_long)
	var pups: Array = [p] if other else []
	_start(ai, pups)
	var col := CarCollision.new(); var run := Run.new()
	var defs: Array = []; var retarget := 0; var was := false; var pt := 0.0; var lat := {}; var yielded := 0; var front_max := -INF
	var nb := 0
	while run.ticks < 30 * 25 and ai.car.segment < end:
		var x: Vector2 = script.call(ai, run.ticks / 30.0)
		# owner's rule 1: overlapping the AI's rear with no room left beside it the attacker lifts (see P_CLR)
		var gp := -_d(ai, p) - hl - p.car.crash.half.z
		if other and yielded == 0 and gp < P_BACK and _no_room(ai, p, P_CLR, P_LOOK): yielded = 1
		if yielded > 0:
			x.y = -P_YIELD if gp < P_BACK else minf(x.y, 0.0)
			yielded += 1
			if held: g -= CarModel.POS_SCALE * x.y / CarModel.TICK         # (its gap is the script's no longer)
		p.v = maxf(ai.car.v_long + x.y, 0.0)
		if not held: g -= CarModel.POS_SCALE * x.y / CarModel.TICK
		p.f = ai.car_f() - (2.0 * hl + g) / AiDriver.RB_NODE_LEN - CarModel.POS_SCALE * p.v / CarModel.TICK / AiDriver.RB_NODE_LEN
		var n := road.node(int(floorf(p.f)))
		# once its front is past the AI's rear it holds its lateral: ahead, the AI's track (extrapolated from the AI's place)
		# would steer it into the AI (case d since the trigger's reach, 2026-12-09: pushed the AI onto the shoulder)
		if -_d(ai, p) - hl - p.car.crash.half.z > 0.0:
			p.lat = clampf(_trk(ai, p.f) + x.x, -road.verge_l[n] + p.car.crash.half.x, road.verge_r[n] - p.car.crash.half.x)
		_tick(ai, pups, col, run)
		if other: front_max = maxf(front_max, _d(ai, p) + p.car.crash.half.z)
		var rc := ai.rc
		var my := road.lateral(ai.car.segment, ai.car.pos)
		var dfd := rc.plan == AiRacecraft.Plan.DEFEND
		if dfd and not was:
			defs.append({node = ai.car.segment, side = rc._def_s, t = rc.plan_t, why = rc.def_why, door = rc.def_d, done = NAN, end = "", backs = 0})
		# (a back-off from a car at the AI's rear, rule 2, is no re-target: only ever away from it, counted apart)
		if dfd and was and absf(rc.plan_t - pt) > 0.01:
			if rc.def_backs > nb: defs[defs.size() - 1].backs += 1
			else: retarget += 1
		nb = rc.def_backs
		if was and not dfd:
			defs[defs.size() - 1].done = defs[defs.size() - 1].side * (my - pt); defs[defs.size() - 1].end = rc.def_end
		was = dfd; pt = rc.plan_t
		if not lat.has(ai.car.segment): lat[ai.car.segment] = my
	road = al1
	return {ai = ai, run = run, defs = defs, retarget = retarget, lat = lat, yielded = yielded, front_max = front_max}

## A scripted car p beside the AI has no room there: the AI's place now or its planned reference (the plan, the lazy
## line, a running merge: AiRacecraft._plan_lat) over the next `look` m comes closer to p's side than `clr` (p at its
## lateral now). A human beside a car ahead sees its line coming and lifts (owner's rule 1, 2026-12-09).
func _no_room(ai: AiDriver, p: Puppet, clr: float, look: float) -> bool:
	var my := road.lateral(ai.car.segment, ai.car.pos)
	var pl := road.lateral(p.car.segment, p.car.pos)
	var s := 1.0 if pl > my else -1.0
	var need := ai.car.crash.half.x + p.car.crash.half.x + clr
	if s * (pl - my) < need: return true
	var x := 0.0
	while x <= look:
		if s * (pl - ai.rc._plan_lat(ai, AiRacecraft._f_ahead(ai, ai.car_f(), x))) < need: return true
		x += 5.0
	return false

## The AI's own track at fractional node f (where it drove there, as its racecraft sees it: AiRacecraft.track_at).
func _trk(ai: AiDriver, f: float) -> float:
	# before the racecraft's first tick it has no place of the AI yet (track_at would start from lateral 0 at node 0: the
	# car appeared up to 4 m beside the AI and turned across the road for its first tick): the AI's place + the line's swing
	if ai.rc._ticks == 0:
		return road.lateral(ai.car.segment, ai.car.pos) + AiRacecraft._line_at(ai, f) - AiRacecraft._line_at(ai, ai.car_f())
	return ai.rc.track_at(ai, f)

## p: one sub-case: the defences against `want` (count, the side, the move done by the braking point / plan end within
## P_DONE m of its target), no re-target (no weaving), 0 contacts; the largest lateral difference from the run alone.
## `held`: see _p_run; `decision`: one of the decisions (AiRacecraft.def_corners) must be this.
func _p_case(name: String, track: String, node: int, end: int, gap0: float, script: Callable, want: int, side := 0.0,
		held := false, decision := "", why := "") -> bool:
	var r := _p_run(track, node, end, gap0, script, true, held)
	var alone := _p_run(track, node, end, gap0, script, false, held)
	var dmax := 0.0
	for n: int in r.lat:
		if alone.lat.has(n): dmax = maxf(dmax, absf(float(r.lat[n]) - float(alone.lat[n])))
	# walls / shoulder no more than alone (CZR1 alone brushes the verge at some AL1 corners)
	var ok: bool = r.defs.size() == want and r.retarget == 0 and r.run.contacts == 0 and not r.run.nan \
		and r.ai.recoveries == 0 and r.run.walls <= alone.run.walls and r.run.shoulder <= alone.run.shoulder
	if decision != "": ok = ok and r.ai.rc.def_corners.values().has(decision)
	for d: Dictionary in r.defs:
		if why != "": ok = ok and String(d.why).begins_with(why) and d.door >= AiRacecraft.DEF_MIN
	var ds := ""
	for d: Dictionary in r.defs:
		ok = ok and (side == 0.0 or d.side == side) and (is_nan(d.done) or d.done >= -P_DONE)
		ds += " [node %d, %s, target %+.2f m, door %.2f m, at the end %+.2f m from it, ended: %s, back-offs %d]" % [d.node, d.why, d.t, d.door, d.done, d.end, d.backs]
	print("p %s (CZR1 on %s %d ... %d): defends %d (want %d%s)%s, re-targets %d, lateral difference from the run alone max %.2f m, the attacker lifted (no room beside the AI) %s, decisions %s, %s: %s" % [
		name, track, node, end, r.defs.size(), want, (", side %+d" % int(side)) if side != 0.0 else "", ds, r.retarget, dmax, r.yielded > 0,
		r.ai.rc.def_corners, _flags(r.ai, r.run) + " (alone: wall ticks %d, shoulder ticks %d)" % [alone.run.walls, alone.run.shoulder], "ok" if ok else "FAIL"])
	return ok

## p (a) ... (e), see the header.
func _p_defend() -> bool:
	var ok := true
	# (a) a close follower straight behind in the AI's track, as fast: following, no attack
	ok = _p_case("a follower in the track", "AL2", P_NODE, P_END, P_GAP, func(_ai_: AiDriver, _t: float) -> Vector2: return Vector2.ZERO, 0) and ok
	ok = _p_case("a follower in the track", "AL1", 990, 1100, P_GAP, func(_ai_: AiDriver, _t: float) -> Vector2: return Vector2.ZERO, 0) and ok
	# (b) the close follower heads for the inside of the next corner from node P_B_HEAD on: AL2 858 (left; the AI still on
	# the inside: it stays there) and AL2 1280 (right; the AI on the outside: a lane change done by the braking point)
	ok = _p_case("b follower heads inside", "AL2", P_NODE, P_END, P_GAP, func(a: AiDriver, _t: float) -> Vector2:
		return Vector2(-P_OUT * clampf(float(a.car.segment - P_B_HEAD) / 8.0, 0.0, 1.0), 0.0), 1, -1.0) and ok
	ok = _p_case("b follower heads inside", "AL2", P_B2_NODE, P_B2_END, P_GAP, func(a: AiDriver, _t: float) -> Vector2:
		return Vector2(P_OUT * clampf(float(a.car.segment - P_B2_HEAD) / 8.0, 0.0, 1.0), 0.0), 1, 1.0) and ok
	# (c) a fast attacker P_C_DV faster from P_C_GAP behind, in the AI's track; from P_KEEP m behind at the AI's speed - 1
	var gc := {g = P_C_GAP}
	ok = _p_case("c fast attacker early", "AL2", P_C_NODE, P_END, P_C_GAP, func(a: AiDriver, _t: float) -> Vector2:
		var dv := P_C_DV if gc.g > P_KEEP and a.car.segment >= P_C_GO else (0.0 if gc.g > P_KEEP else -1.0)
		gc.g -= CarModel.POS_SCALE * dv / CarModel.TICK
		return Vector2(0.0, dv), 1, -1.0) and ok
	# (d) a car P_D_GAP behind closes at P_D_DV from P_HEAD on, heading P_D_OUT to the inside: the trigger's reach for
	# that closing (2026-12-09) covers it: one move (before: none, it was beyond DEF_CLOSE and then at the AI's rear)
	ok = _p_case("d fast attacker heads inside", "AL2", P_NODE, P_END, P_D_GAP, func(a: AiDriver, _t: float) -> Vector2:
		var k := clampf(float(a.car.segment - P_B_HEAD) / 8.0, 0.0, 1.0)
		return Vector2(-P_D_OUT * k, P_D_DV if k > 0.0 else 0.0), 1, -1.0) and ok
	# (e) on the AL1 straight the close follower pulls out of the AI's track to the left at P_E_T0, to the right at P_E_T1
	ok = _p_case("e straight pull-out", "AL1", P_E_NODE, P_E_END, P_GAP, func(_a: AiDriver, t: float) -> Vector2:
		return Vector2(-P_OUT * smoothstep(P_E_T0, P_E_T0 + 1.0, t) + 2.0 * P_OUT * smoothstep(P_E_T1, P_E_T1 + 1.0, t), 0.0), 1, -1.0) and ok
	# (f) as b (AL2 858), but the close follower closes at P_F_DV (owner 2026-12-09: a close attacker with a real speed
	# surplus is moved against while its nose is still DEF_NOSE behind when the move is done): held P_F_GAP behind: the AI,
	# on the inside already, holds it (no lane change: done in REJOIN_LEN_MIN); held P_F_NEAR behind: the same (owner's
	# rule 2, 2026-12-09: a partial move, never none; before: "nose", no move)
	for fg: float in [P_F_GAP, P_F_NEAR]:
		ok = _p_case("f close attacker +%.0f m/s %.1f m behind heads inside" % [P_F_DV, fg], "AL2", P_NODE, P_END, fg, func(a: AiDriver, _t: float) -> Vector2:
			return Vector2(-P_OUT * clampf(float(a.car.segment - P_B_HEAD) / 8.0, 0.0, 1.0), P_F_DV), 1, -1.0,
			true, "", "follower inside") and ok
	# (g) as e (AL1 straight), the follower pulling out P_G_OUT to the left while really closing at P_F_DV from P_G_GAP
	# behind: the 5 m lane change is not done before its nose is there: a partial move, as far as leaves DEF_ROOM to its
	# side (owner's rule 2, 2026-12-09; before: "nose", no move, it went past)
	ok = _p_case("g straight pull-out closing +%.0f m/s" % P_F_DV, "AL1", P_E_NODE, P_E_END, P_G_GAP, func(_a: AiDriver, t: float) -> Vector2:
		return Vector2(-P_G_OUT * smoothstep(P_E_T0, P_E_T0 + 1.0, t), P_F_DV), 1, -1.0, false, "", "pulled out") and ok
	# (h) the trigger's reach (owner 2026-12-09): on the AL1 straight a car pulled out P_G_OUT to the left from the start,
	# closing at each of P_H_DV from P_H_T s of that closing + P_H_GAP behind (until P_H_KEEP, then dropping back)
	for hv: float in P_H_DV:
		ok = _p_reach(hv) and ok
	# owner's rule 2 (2026-12-09): (i) a close pull-out (P_I_GAP, closing at P_F_DV): at least a partial door
	ok = _p_case("i close pull-out closing +%.0f m/s from %.0f m" % [P_F_DV, P_I_GAP], "AL1", P_E_NODE, P_E_END, P_I_GAP, func(_a: AiDriver, t: float) -> Vector2:
		return Vector2(-P_G_OUT * smoothstep(P_E_T0, P_E_T0 + 1.0, t), P_F_DV), 1, -1.0, false, "", "pulled out") and ok
	# (j) a car overlapping the AI's rear, its front behind the AI's centre: the room taken (DEF_ROOM left); (k) really
	# alongside (its front ahead of the AI's centre): no defence, the alongside rule leaves it room as before
	ok = _p_beside(true) and ok
	ok = _p_beside(false) and ok
	# (l) a corner inside dive: the door closes in / into AL1 1055, the attacker finds no room, the AI's speed kept
	ok = _p_dive() and ok
	return ok

## p j / k: a car to the left of the AI (P_J_SIDE between the sides, its lateral held, as fast), j: P_J_OVER over the
## AI's rear (its front behind the AI's centre: rule 2, the AI takes the room, DEF_ROOM left), k: really alongside
## (P_K_BACK behind centre to centre: rule 3, no defence, the alongside rule keeps SIDE_MARGIN). The scripted car lifts
## where the AI's path leaves it no room (_no_room). AL1 straight from P_E_NODE, CZR1.
func _p_beside(behind: bool) -> bool:
	var czr: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cars/CZR1.json"))
	var ai := _ai(P_E_NODE, 0.0, true, czr, AiDriver.STRENGTH_DEFAULT)
	ai.car.set_speed(ai.profile_at(ai.car_f()))
	for _t in P_SETTLE: ai.tick()
	var c := ai.car
	var hl := c.crash.half.z
	var my := road.lateral(c.segment, c.pos)
	var p := Puppet.new(pbs, road, ai.car_f() - 4.0 / AiDriver.RB_NODE_LEN, my - c.crash.half.x - 0.96 - P_J_SIDE, c.v_long)
	var hlp := p.car.crash.half.z
	var lat0 := my - c.crash.half.x - p.car.crash.half.x - P_J_SIDE
	var back := hl + hlp - P_J_OVER if behind else P_K_BACK
	_start(ai, [p])
	var col := CarCollision.new(); var run := Run.new()
	var defs := 0; var why := ""; var was := false; var sg_end := NAN; var pushed := 0; var yielded := false; var sides := 0
	var my_last := my
	while run.ticks < int(P_J_T * 30.0):
		p.v = c.v_long
		_place_behind(ai, p, back)
		p.lat = lat0
		var n0 := run.contacts
		_tick(ai, [p], col, run)
		var rc := ai.rc
		if rc.plan == AiRacecraft.Plan.DEFEND and not was: defs += 1; why = rc.def_why
		if rc.plan == AiRacecraft.Plan.SIDE and not was and rc.plan_car == p.car: sides += 1
		was = rc.plan == AiRacecraft.Plan.DEFEND or rc.plan == AiRacecraft.Plan.SIDE
		var m := road.lateral(c.segment, c.pos)
		# a contact the AI caused: it moved across towards the car in that tick
		if run.contacts > n0 and (my_last - m) > 0.02: pushed += 1
		my_last = m
		sg_end = absf(m - road.lateral(p.car.segment, p.car.pos)) - c.crash.half.x - p.car.crash.half.x
		if trace and run.ticks % 3 == 0: print("  j t %d my %.2f p %.2f sg %.2f plan %s t %.2f d %.2f c %d" % [run.ticks, m, road.lateral(p.car.segment, p.car.pos), sg_end, AiRacecraft.PLAN_NAMES[rc.plan], rc.plan_t, _d(ai, p), run.contacts])
	var ok: bool
	if behind: ok = defs == 1 and why.begins_with("beside the rear") and absf(sg_end - AiRacecraft.DEF_ROOM) <= P_J_ROOM \
		and run.side_gap >= AiRacecraft.DEF_ROOM - P_J_ROOM and pushed == 0 and run.contacts == 0
	else: ok = defs == 0 and run.side_gap >= SIDE_GAP_MIN and run.contacts == 0
	ok = ok and not run.nan and ai.recoveries == 0 and run.walls == 0 and run.shoulder == 0
	print("p %s (CZR1 on AL1 %d ..., a car %.1f m to the left, %s, as fast, %.1f s): defends %d (%s), alongside plans %d, between the sides at the end %.2f m (%s), min while overlapping %.2f m, the car lifted %s, AI-caused contacts %d, %s: %s" % [
		"j beside the rear" if behind else "k really alongside", P_E_NODE, P_J_SIDE,
		("%.1f m over the AI's rear" % P_J_OVER) if behind else ("%.1f m behind centre to centre" % P_K_BACK), P_J_T, defs, why, sides, sg_end,
		("room taken, DEF_ROOM %.2f +- %.2f" % [AiRacecraft.DEF_ROOM, P_J_ROOM]) if behind else "room left", run.side_gap, yielded, pushed,
		_flags(ai, run), "ok" if ok else "FAIL"])
	return ok

## p l: a corner inside dive (owner's rule 2): CZR1 on AL1 from P_L_NODE into the right-hander at 1055 (its line on the
## left before it); an attacker P_L_GAP behind in its track closes at P_L_DV and from P_L_HEAD heads P_L_OUT to the
## inside. Expect: a defence to the inside (+1), the attacker finds no room (its front never past the AI's centre), the
## AI's speed through the corner at most P_L_LOSS below its run alone, 0 contacts. Printed: the door, the AI's lateral
## difference from alone, the speeds and the time to P_L_END.
func _p_dive() -> bool:
	var st := {head = -1}
	var script := func(a: AiDriver, _t: float) -> Vector2:
		var gp := INF
		for o: Dictionary in a.rc.obs:
			if o.d < 0.0: gp = minf(gp, o.gap)
		if st.head < 0 and gp <= P_L_HEAD: st.head = a.car.segment
		var k := clampf(float(a.car.segment - st.head) / 8.0, 0.0, 1.0) if st.head >= 0 else 0.0
		return Vector2(P_L_OUT * k, P_L_DV if gp > -OA_OVER else 0.0)
	var r := _p_run("AL1", P_L_NODE, P_L_END, P_L_GAP, script)
	st.head = -1
	var alone := _p_run("AL1", P_L_NODE, P_L_END, P_L_GAP, script, false)
	var dmax := 0.0
	for n: int in r.lat:
		if alone.lat.has(n): dmax = maxf(dmax, float(r.lat[n]) - float(alone.lat[n]))
	var ai: AiDriver = r.ai
	var d: Dictionary = r.defs[0] if r.defs.size() > 0 else {}
	var loss: float = alone.run.vmin - r.run.vmin
	var ok: bool = r.defs.size() >= 1 and float(d.get("side", 0.0)) == 1.0 and loss <= P_L_LOSS and r.retarget == 0 \
		and r.front_max < 0.0 and r.run.contacts == 0 and not r.run.nan and ai.recoveries == 0 and r.run.walls <= alone.run.walls \
		and r.run.shoulder <= alone.run.shoulder
	print("p l corner inside dive (CZR1 on AL1 %d ... %d, an attacker %.0f m behind closing at %.1f m/s, from %.0f m %.1f m to the inside of 1055): defends %d [%s, target %+.2f m, door %.2f m], to the inside of the run alone max %.2f m, the attacker's front past the AI's centre max %+.2f m (< 0), it lifted %s, AI v min %.1f m/s (alone %.1f, loss %.2f <= %.1f), time to node %d %.2f s (alone %.2f), %s: %s" % [
		P_L_NODE, P_L_END, P_L_GAP, P_L_DV, P_L_HEAD, P_L_OUT, r.defs.size(), d.get("why", ""), d.get("t", NAN), d.get("door", NAN), dmax,
		r.front_max, r.yielded > 0, r.run.vmin, alone.run.vmin, loss, P_L_LOSS, P_L_END, r.run.ticks / 30.0, alone.run.ticks / 30.0,
		_flags(ai, r.run), "ok" if ok else "FAIL"])
	return ok

## p h: one surplus dv: the AI starts its move (the 5.25 m lane change to the left edge) at the gap _def_reach gives and
## has it done (within P_DONE of its target) with the attacker's bumper gap still DEF_NOSE or more ("move"); "partial":
## started, the nose closer when done; "hold": no defence. Printed: the gap at the start, the lane change, the gap when
## done, the result.
func _p_reach(dv: float) -> bool:
	var g0 := P_H_GAP + CarModel.POS_SCALE * dv * P_H_T
	var gh := {g = g0, start = NAN, done = NAN, d0 = 0.0}
	var r := _p_run("AL1", P_E_NODE, P_E_END + 60, g0, func(a: AiDriver, _t: float) -> Vector2:
		var rc := a.rc
		if rc.plan == AiRacecraft.Plan.DEFEND:
			var my := road.lateral(a.car.segment, a.car.pos)
			if is_nan(gh.start): gh.start = gh.g; gh.d0 = absf(rc.plan_t - my)
			if is_nan(gh.done) and absf(rc.plan_t - my) <= P_DONE: gh.done = gh.g
		var w := dv if gh.g > P_H_KEEP else -1.0
		gh.g -= CarModel.POS_SCALE * w / CarModel.TICK
		return Vector2(-P_G_OUT, w))
	var res := "hold" if r.defs.is_empty() else ("move" if not is_nan(gh.done) and gh.done >= AiRacecraft.DEF_NOSE else "partial")
	var ok: bool = res == "move" and r.defs.size() == 1 and r.retarget == 0 and r.run.contacts == 0 and not r.run.nan \
		and r.ai.recoveries == 0
	print("p h reach +%.0f m/s (CZR1 on AL1 %d ..., pulled out %.1f m left from %.1f m behind): the move starts at a gap of %.1f m (reach %.1f m), lane change %.2f m, done at a gap of %.1f m (>= %.0f): %s, defends %d, decisions %s, %s: %s" % [
		dv, P_E_NODE, P_G_OUT, g0, gh.start, AiRacecraft._def_reach(dv, AiRacecraft._merge_len(gh.d0, r.ai.car.v_long) if gh.d0 > 0.0 else 0.0, r.ai.car.v_long),
		gh.d0, gh.done, AiRacecraft.DEF_NOSE, res, r.defs.size(), r.ai.rc.def_corners, _flags(r.ai, r.run), "ok" if ok else "FAIL"])
	return ok

## q: a car in the middle of AL2 (`lat` m right of it), Q_DV below the AI's profile: passed soon, one side, not capped.
func _al2_mid(lat: float) -> bool:
	var al1 := road
	road = TrackRoad.load_json("res://tracks/AL2/AL2_road.json")
	var czr: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cars/CZR1.json"))
	var ai := _ai(0, 0.0, true, czr, AiDriver.STRENGTH_DEFAULT)
	Opponent.grid(ai.car, road, 0.5); ai.restart()         # from the grid, alone, to Q_BEHIND nodes before the car
	while ai.car.segment < q_node - Q_BEHIND: ai.tick()
	var p := Puppet.new(pbs, road, float(q_node), _mid(float(q_node)) + lat, maxf(ai.car.v_long - Q_DV, 10.0))
	_start(ai, [p])
	var col := CarCollision.new(); var run := Run.new()
	var t_pass := -1.0; var d0 := _d(ai, p); var side := 0.0; var switches := 0; var capped := 0; var vmin := INF
	var plans := 0; var was := false
	while run.ticks < 30 * 25:
		p.v = minf(p.v, ai.profile_at(p.f) - Q_DV)
		p.lat = _mid(p.f) + lat
		_tick(ai, [p], col, run)
		var rc := ai.rc
		var passing := rc.plan == AiRacecraft.Plan.PASS and rc.plan_car == p.car
		if passing:
			var sd := signf(rc.plan_t - road.lateral(p.car.segment, p.car.pos))
			if side != 0.0 and sd != side: switches += 1
			side = sd
			if not was: plans += 1
		was = passing
		if t_pass < 0.0 and _d(ai, p) < 30.0:
			vmin = minf(vmin, ai.car.v_long - p.v)
			if rc.why == "path" and rc.cap < p.v + Q_CAP_DV: capped += 1
		if t_pass < 0.0 and _d(ai, p) < -10.0: t_pass = run.ticks / 30.0
		if t_pass > 0.0 and run.ticks / 30.0 > t_pass + 2.0: break
	road = al1
	var ok := _common(ai, run) and t_pass > 0.0 and t_pass <= Q_PASS_T and switches <= Q_SWITCH and capped == 0
	print("q AL2 mid (CZR1, a car %+.1f m from the middle of the road %.0f m ahead from node %d, %.0f m/s below the AI's profile): passed after %.1f s (<= %.1f), pass plans %d, side changes %d (<= %d), path cap below the car's speed + %.0f m/s %d ticks, AI speed - the car's speed while near min %+.1f m/s, side gap min %.2f m, AI v min %.1f m/s, %s: %s" % [
		lat, d0, q_node, Q_DV, t_pass, Q_PASS_T, plans, switches, Q_SWITCH, Q_CAP_DV, capped, vmin, run.side_gap, run.vmin,
		_flags(ai, run), "ok" if ok else "FAIL"])
	return ok

## r: two cars abreast ahead (no room), at the AI's speed; they drift across together and open a tight gap on the other
## side: the AI, held up behind them, starts its pass at once and gets past without contact.
func _gap_opens() -> bool:
	var ai := _ai(R_NODE, R_V0)
	var c := ai.car
	var f0 := ai.car_f() + (2.0 * c.crash.half.z + R_GAP) / 6.0
	var p1 := Puppet.new(pbs, road, f0, _mid(f0) - R_LAT, R_V)
	var p2 := Puppet.new(pbs, road, f0, _mid(f0) + R_LAT, R_V)
	var pups: Array = [p1, p2]
	_start(ai, pups)
	# the car beside the gap (a drift to the right opens it on the left, beside the left car)
	var near: Puppet = p2 if R_SHIFT < 0.0 else p1
	var col := CarCollision.new(); var run := Run.new()
	var t_open := -1.0; var t_start := -1.0; var t_past := -1.0; var gap0 := INF; var pass_early := 0
	var brk := 0
	while run.ticks < 30 * 20:
		var t := run.ticks / 30.0
		var sh := R_SHIFT * smoothstep(0.0, 1.0, (t - R_T0) / R_DRIFT) if t >= R_T0 else 0.0
		p1.lat = _mid(p1.f) - R_LAT + sh; p2.lat = _mid(p2.f) + R_LAT + sh
		_tick(ai, pups, col, run)
		var rc := ai.rc
		var passing := rc.plan == AiRacecraft.Plan.PASS and (rc.plan_car == p1.car or rc.plan_car == p2.car)
		if t < R_T0:
			gap0 = minf(_d(ai, p1), _d(ai, p2)) - c.crash.half.z - p1.car.crash.half.z
			if passing: pass_early += 1
		else:
			# the gap is open: the AI's centre fits PASS_MARGIN beside the near car within the usable range over the next 30 m
			var room := AiRacecraft._room(ai, near.f, 30.0)
			var nl := road.lateral(near.car.segment, near.car.pos)
			var need := c.crash.half.x + near.car.crash.half.x + AiRacecraft.PASS_MARGIN
			var open := (nl + need <= room.y) if R_SHIFT < 0.0 else (nl - need >= room.x)
			if t_open < 0.0 and open: t_open = t
			if t_start < 0.0 and passing: t_start = t
			if t_start >= 0.0 and t_past < 0.0: brk = maxi(brk, c.brake_pos)
			if t_past < 0.0 and _d(ai, near) < 0.0: t_past = t
		if t_past > 0.0 and t > t_past + 2.0: break
	var react := t_start - t_open if t_open >= 0.0 and t_start >= 0.0 else INF
	var ok := _common(ai, run) and pass_early == 0 and react <= R_REACT and t_past > 0.0 and t_past - t_open <= R_PAST
	print("r gap opens AL1 %d (two cars abreast %.0f m ahead at %.0f m/s, +-%.1f m from the middle, from %.1f s drifting %+.2f m in %.1f s): bumper gap before the drift %.1f m, pass ticks before %d, gap open at %.2f s, pass started at %.2f s (%+.2f s, <= %.1f), past the near car at %.2f s (%.1f s after the gap opened, <= %.0f), brake max from the start %d, side gap min %.2f m, AI v min %.1f m/s, passes %d, moves %d, %s: %s" % [
		R_NODE, R_GAP, R_V, R_LAT, R_T0, R_SHIFT, R_DRIFT, gap0, pass_early, t_open, t_start, react, R_REACT, t_past,
		t_past - t_open, R_PAST, brk, run.side_gap, run.vmin, ai.rc.passes, ai.rc.moves, _flags(ai, run), "ok" if ok else "FAIL"])
	return ok

## s: a car on the inside of a left-hander, a bit slower than the AI's profile, the AI close behind: no pass planned
## around the outside that loses speed there, no racecraft path cap in the corner, passed on the exit.
func _inside_corner() -> bool:
	var ai := _ai(S_FROM, 55.0)
	while ai.car.segment < S_NODE - 3: ai.tick()
	var f0 := ai.car_f() + S_AHEAD / 6.0
	var lat0 := maxf(AiRacecraft._line_at(ai, f0) - S_IN, ai.lat_lo[road.node(int(f0))])
	var p := Puppet.new(pbs, road, f0, lat0, minf(ai.car.v_long, ai.profile_at(f0) - S_DV))
	_start(ai, [p])
	var col := CarCollision.new(); var run := Run.new()
	var t_pass := -1.0; var n_pass := -1; var bad := 0; var plans := 0; var capped := 0; var cap_dv := 0.0
	var side := 0.0; var was := false; var v_c := INF; var v_alone := INF
	while run.ticks < 30 * 20:
		p.v = minf(ai.profile_at(p.f) - S_DV, p.v + S_ACC / 30.0)
		if p.f < S_C1: p.lat = maxf(AiRacecraft._line_at(ai, p.f) - S_IN, ai.lat_lo[road.node(int(p.f))])
		_tick(ai, [p], col, run)
		var rc := ai.rc
		var seg := ai.car.segment
		var passing := rc.plan == AiRacecraft.Plan.PASS and rc.plan_car == p.car
		var sd := signf(rc.plan_t - road.lateral(p.car.segment, p.car.pos)) if passing else 0.0
		if passing and (not was or sd != side) and t_pass < 0.0:
			plans += 1
			# on the outside (right of the car, a left-hander) before the corner's end: its path speed against the car's
			if sd > 0.0 and seg < S_C1 and not rc._pp.is_empty():
				var dk: Dictionary = rc._pp.dk
				for i in range(maxi(seg, S_C0), S_C1 + 1):
					var kt: float = ai.curv[i] + float(dk.get(i, 0.0))
					var vp := minf(ai.profile_at(float(i)), ai.v_for_curv(kt, i)) if absf(kt) > absf(ai.curv[i]) + 2e-4 else ai.profile_at(float(i))
					if vp < ai.profile_at(float(i)) - S_DV: bad += 1; break
		was = passing; side = sd
		if seg >= S_C0 - 15 and seg <= S_C1 and rc.why == "path" and rc.cap < ai.car.v_long:
			capped += 1; cap_dv = maxf(cap_dv, ai.car.v_long - rc.cap)
		if seg >= S_C0 and seg <= S_C1: v_c = minf(v_c, ai.car.v_long)
		if t_pass < 0.0 and _d(ai, p) < -10.0: t_pass = run.ticks / 30.0; n_pass = seg
		if t_pass > 0.0 and run.ticks / 30.0 > t_pass + 2.0: break
	var ok := _common(ai, run) and bad == 0 and capped == 0 and t_pass > 0.0 and n_pass > S_C1 and n_pass <= S_PASS_NODE
	print("s inside AL1 %d ... %d (car %.0f m ahead on the inside line from node %d, %.1f m/s below the AI's profile, +%.1f m/s^2 at most): outside pass plans losing speed in the corner %d (of %d plans), path cap below the AI's speed in the corner %d ticks (max %.1f m/s), AI v min in the corner %.1f m/s, passed after %.1f s at node %d (%d ... %d), no-gain rejections %d, side gap min %.2f m, %s: %s" % [
		S_C0, S_C1, S_AHEAD, S_NODE, S_DV, S_ACC, bad, plans, capped, cap_dv, v_c, t_pass, n_pass, S_C1 + 1, S_PASS_NODE,
		ai.rc.nogain, run.side_gap, _flags(ai, run), "ok" if ok else "FAIL"])
	return ok

## The AI's run alone from `node` at v0 (as _ai): node -> [lateral, speed] at its first tick there.
func _alone(node: int, v0: float, defend: bool, ticks: int) -> Dictionary:
	var ai := _ai(node, v0, defend)
	var out := {}
	for _t in ticks:
		ai.tick()
		var n := road.node(ai.car.segment)
		if not out.has(n): out[n] = [road.lateral(ai.car.segment, ai.car.pos), ai.car.v_long]
	return out

## m1: a car that has just passed the AI, a bit slower than it for a moment, then as fast (the owner's log, marker 1).
## The AI's lateral against its run alone at the same node.
func _just_passed() -> bool:
	var al := _alone(M1_NODE, M1_V0, false, 30 * 20)
	var ai := _ai(M1_NODE, M1_V0, false)
	var hl := ai.car.crash.half.z
	var f0 := ai.car_f() - 2.0 * hl / 6.0
	var p := Puppet.new(pbs, road, f0, AiRacecraft._line_at(ai, f0) + M1_LAT, ai.car.v_long + M1_OVER_DV)
	_start(ai, [p])
	var col := CarCollision.new(); var run := Run.new()
	var t_got := -1.0; var off := 0.0; var plan_t := 0.0; var plan_max := 0.0; var n_plans := 0; var was := false
	var lat := M1_LAT; var v_got := 0.0; var t_back := -1.0; var t_past := -1.0; var t_plan0 := 0.0
	while run.ticks < 30 * 20:
		var t := run.ticks / 30.0
		var gap := _d(ai, p) - hl - p.car.crash.half.z
		if t_got < 0.0:
			p.v = ai.car.v_long + M1_OVER_DV
			if gap >= M1_GAP: t_got = t; v_got = ai.car.v_long
		elif t < t_got + M1_SLOW_T:
			p.v = v_got - M1_DV
		else:
			p.v = v_got
		if t_got >= 0.0: lat = maxf(lat - M1_LAT_V / 30.0, 0.0)
		p.lat = AiRacecraft._line_at(ai, p.f) + lat
		_tick(ai, [p], col, run)
		if t_past < 0.0 and ai.rc._passed_at.has(p.car): t_past = t     # the racecraft's own record (_strict "passed")
		if t_got < 0.0: continue
		var rc := ai.rc
		var passing := rc.plan == AiRacecraft.Plan.PASS and rc.plan_car == p.car
		# from PASS_BACK_T after it got past (its rear ahead of the AI's front) the reserve rule may pass it (it no longer
		# speeds up, the AI's top-speed target 5 m/s above it on the straight): not this case's question, only reported
		var early := t < t_past + AiRacecraft.PASS_BACK_T
		if passing and not was:
			if early: n_plans += 1
			elif t_back < 0.0: t_back = t - t_past
			t_plan0 = t; plan_t = 0.0
		if passing: plan_t += 1.0 / 30.0
		if passing and t_plan0 < t_past + AiRacecraft.PASS_BACK_T: plan_max = maxf(plan_max, plan_t)
		was = passing
		var n := road.node(ai.car.segment)
		if early and t >= t_got + M1_SETTLE and al.has(n):
			off = maxf(off, absf(road.lateral(ai.car.segment, ai.car.pos) - float(al[n][0])))
		if t > t_got + M1_RUN_T: break
	var ok := _common(ai, run) and t_got > 0.0 and off <= M1_OFF and plan_max <= M1_PASS_T
	print("m1 just passed AL1 %d (a car passes the AI %.0f m/s faster %.1f m beside its line, then %.1f m/s slower for %.1f s back to the line, then as fast as the AI was): past at %.1f s, %.0f m ahead at %.1f s, within PASS_BACK_T %.1f s of past: pass plans of it %d (longest %.1f s, <= %.1f), AI's lateral off its run alone max %.2f m from %.1f s after %.0f m ahead (<= %.2f); after: reserve pass at %.1f s after past (info), aborts %d, %s: %s" % [
		M1_NODE, M1_OVER_DV, M1_LAT, M1_DV, M1_SLOW_T, t_past, M1_GAP, t_got, AiRacecraft.PASS_BACK_T, n_plans, plan_max, M1_PASS_T, off, M1_SETTLE, M1_GAP, M1_OFF, t_back, int(ai.rc.get("aborts") if ai.rc.get("aborts") != null else -1),
		_flags(ai, run), "ok" if ok else "FAIL"])
	return ok

## p1 (owner 2026-12-09, a pass with a reserve): the AI held behind a slower car on a long straight right after an aborted
## pass of it (_strict "abort", PASS_COOL_T running). Expect: a new pass starts within PASS_COOL_T + P1_START_T and gets
## by (the AI ahead), 0 contacts. Before: the stricter trigger wanted a closing of PASS_CLOSE_DV, which a car held behind
## at its speed never has: no pass at all (the AI followed to the end).
func _pass_reserve() -> bool:
	var ai := _ai(P1_NODE, P1_V0, false)
	var hl := ai.car.crash.half.z
	var p := Puppet.new(pbs, road, ai.car_f() + (2.0 * hl + P1_GAP) / AiDriver.RB_NODE_LEN, AiRacecraft._line_at(ai, ai.car_f()), P1_V)
	_start(ai, [p])
	var rc := ai.rc
	rc._strict[p.car] = "abort"; rc._cool_car = p.car; rc._cool_until = rc._ticks + roundi(AiRacecraft.PASS_COOL_T * 30.0)
	var col := CarCollision.new(); var run := Run.new()
	var t_pass := -1.0; var t_by := -1.0; var n_plans := 0; var was := false
	while run.ticks < 30 * 20 and ai.car.segment < P1_END:
		p.v = P1_V
		p.lat = AiRacecraft._line_at(ai, p.f)
		_tick(ai, [p], col, run)
		var t := run.ticks / 30.0
		var passing := rc.plan == AiRacecraft.Plan.PASS and rc.plan_car == p.car
		if passing and not was:
			n_plans += 1
			if t_pass < 0.0: t_pass = t
		was = passing
		if t_by < 0.0 and _d(ai, p) < -(hl + p.car.crash.half.z): t_by = t
		if trace and run.ticks % 6 == 0:
			print("    t %4.1f seg %4d v %4.1f lat %+5.2f | p d %+5.2f | %s" % [t, ai.car.segment, ai.car.v_long, road.lateral(ai.car.segment, ai.car.pos), _d(ai, p), rc.text().substr(0, 70)])
	var t_max := AiRacecraft.PASS_COOL_T + P1_START_T
	var ok := _common(ai, run) and t_pass >= 0.0 and t_pass <= t_max and t_by > 0.0
	print("p1 pass with a reserve AL1 %d (Viper at %.0f m/s, a car %.0f m ahead on its line at %.0f m/s, its pass just aborted): the first new pass at %.1f s (<= %.1f), pass plans %d, by at %.1f s, aborts %d, %s: %s" % [
		P1_NODE, P1_V0, P1_GAP, P1_V, t_pass, t_max, n_plans, t_by, rc.aborts, _flags(ai, run), "ok" if ok else "FAIL"])
	return ok

## pb1 / pb2 (owner 2026-12-09, the reserve rule for a car that passed the AI): a weaker car (a scripted speed profile)
## passes the Viper on the AL1 straight and settles right ahead on its line. pb1: it holds a steady speed (PB_DV or
## more below the AI's own target): no pass in the first PASS_BACK_T after it got past (the racecraft's own record),
## then a pass starts within PB_START_T and gets by (the AI's rear ahead of the car's front), 0 contacts. Before: no
## pass at all (a car that passed the AI stayed strict while near). pb2: it keeps speeding up at PB_ACC (above
## PASS_RESERVE_A): no pass of it while it does.
func _pass_back(acc: bool) -> bool:
	var name := "pb2" if acc else "pb1"
	var ai := _ai(PB_NODE, PB_V0, false)
	var hl := ai.car.crash.half.z
	var f0 := ai.car_f() - 2.0 * hl / AiDriver.RB_NODE_LEN
	var p := Puppet.new(pbs, road, f0, AiRacecraft._line_at(ai, f0) + PB_LAT, ai.car.v_long + PB_OVER_DV)
	_start(ai, [p])
	var rc := ai.rc
	var col := CarCollision.new(); var run := Run.new()
	var t_got := -1.0; var t_past := -1.0; var v_got := 0.0; var lat := PB_LAT
	var early := 0; var t_pass := -1.0; var t_by := -1.0; var n_plans := 0; var was := false
	var dv_min := INF; var g_min := INF; var g_max := -INF
	while run.ticks < 30 * 30 and ai.car.segment < PB_END:
		var t := run.ticks / 30.0
		var gap := _d(ai, p) - hl - p.car.crash.half.z
		if t_got < 0.0:
			p.v = ai.car.v_long + PB_OVER_DV
			if gap >= PB_GAP: t_got = t; v_got = ai.car.v_long
		else:
			p.v = v_got + (PB_ACC * (t - t_got) if acc else 0.0)
			lat = maxf(lat - PB_LAT_V / 30.0, 0.0)
		p.lat = AiRacecraft._line_at(ai, p.f) + lat
		_tick(ai, [p], col, run)
		if t_past < 0.0 and rc._passed_at.has(p.car): t_past = t
		if t_past < 0.0: continue
		var passing := rc.plan == AiRacecraft.Plan.PASS and rc.plan_car == p.car
		if passing and not was:
			n_plans += 1
			if t < t_past + AiRacecraft.PASS_BACK_T: early += 1
			if t_pass < 0.0: t_pass = t - t_past
		was = passing
		if t_pass < 0.0 and t_got >= 0.0:
			g_min = minf(g_min, gap); g_max = maxf(g_max, gap)
			dv_min = minf(dv_min, rc._own(ai, ai.car.v_long) - p.v)
		if t_by < 0.0 and _d(ai, p) < -(hl + p.car.crash.half.z): t_by = t - t_past
		if trace and run.ticks % 3 == 0:
			var o := rc._obs_of(p.car)
			print("    pb t %4.1f v %4.1f follow_cap %4.1f held %s n %d up %s mode %d nogain %d cap %s" % [t, ai.car.v_long, rc.follow_cap, rc._held_car == p.car and rc._ticks - rc._held_tick <= 2, rc._ticks - rc._rs_since, rc._held_up(ai, o) if not o.is_empty() else false, rc._pass_mode(ai, o) if not o.is_empty() else -1, rc.nogain, rc.why])
		if t > t_past + PB_RUN_T: break
	var t_max := AiRacecraft.PASS_BACK_T + PB_START_T
	var ok := _common(ai, run) and t_past >= 0.0
	if acc: ok = ok and n_plans == 0 and t_by < 0.0
	else: ok = ok and early == 0 and t_pass >= AiRacecraft.PASS_BACK_T and t_pass <= t_max and t_by > 0.0
	var what := "speeding up at %.1f m/s^2" % PB_ACC if acc else "steady"
	var want := "no pass" if acc else "no pass before %.1f s, then one by %.1f s, by" % [AiRacecraft.PASS_BACK_T, t_max]
	print("%s pass back AL1 %d (a car passes the Viper %.0f m/s faster, %.0f m ahead on its line, then %s): past at %.1f s; until the first pass the bumper gap %.1f ... %.1f m, the AI's own target above the car's speed by %.1f m/s at least; expect %s: pass plans %d (within PASS_BACK_T %d), the first at %.1f s after past, by at %.1f s, aborts %d, %s: %s" % [
		name, PB_NODE, PB_OVER_DV, PB_GAP, what, t_past, g_min, g_max, dv_min, want, n_plans, early, t_pass, t_by, rc.aborts, _flags(ai, run), "ok" if ok else "FAIL"])
	return ok

## p2 (owner's log A 2026-12-09, 6271 ... 6475: 35 new targets of one pass, the target creeping outwards, 7.8 m off the
## line): a car ahead drifts sideways into the running pass (towards the AI's lateral). Expect: new targets per pass
## <= P2_REPLANS (the chase rule: given up after PASS_CHASE_N outward re-targets), the AI beyond the pass's first target
## <= P2_OFF, 0 contacts, no wall / shoulder.
func _pass_chase() -> bool:
	var ai := _ai(P2_NODE, P2_V0, false)
	var hl := ai.car.crash.half.z
	var p := Puppet.new(pbs, road, ai.car_f() + (2.0 * hl + P2_GAP) / AiDriver.RB_NODE_LEN, AiRacecraft._line_at(ai, ai.car_f()), P2_V)
	_start(ai, [p])
	var rc := ai.rc
	var col := CarCollision.new(); var run := Run.new()
	var lat := NAN; var side := 0.0; var m0 := 0; var pt := 0.0; var rp_max := 0; var was := false; var passes := 0; var off := 0.0; var t0 := 0.0
	while run.ticks < 30 * 20 and ai.car.segment < P2_END:
		p.v = P2_V
		var n := road.node(int(floorf(p.f)))
		if is_nan(lat): lat = AiRacecraft._line_at(ai, p.f)
		if side != 0.0 and _d(ai, p) > 0.0:
			var al := road.lateral(ai.car.segment, ai.car.pos)
			lat = clampf(move_toward(lat, al, P2_VLAT / 30.0), -road.verge_l[n] + p.car.crash.half.x, road.verge_r[n] - p.car.crash.half.x)
		p.lat = lat
		_tick(ai, [p], col, run)
		var passing := rc.plan == AiRacecraft.Plan.PASS and rc.plan_car == p.car
		if passing and not was:
			passes += 1; m0 = 0; pt = rc.plan_t
			if side == 0.0: side = signf(rc.plan_t - road.lateral(p.car.segment, p.car.pos)); t0 = rc.plan_t
		if passing and absf(rc.plan_t - pt) >= AiRacecraft.PASS_TOL: m0 += 1; rp_max = maxi(rp_max, m0); pt = rc.plan_t
		was = passing
		if passing: off = maxf(off, side * (road.lateral(ai.car.segment, ai.car.pos) - t0))
		if trace and run.ticks % 3 == 0:
			print("    t %4.1f seg %4d v %4.1f lat %+5.2f line %+5.2f | p d %+5.2f lat %+5.2f | %s" % [run.ticks / 30.0, ai.car.segment, ai.car.v_long, road.lateral(ai.car.segment, ai.car.pos), AiRacecraft._line_at(ai, ai.car_f()), _d(ai, p), road.lateral(p.car.segment, p.car.pos), rc.text().substr(0, 70)])
	var ok := _common(ai, run) and passes >= 1 and rp_max <= P2_REPLANS and off <= P2_OFF
	print("p2 pass chase AL1 %d (Viper at %.0f m/s, a car %.0f m ahead on its line at %.0f m/s drifting towards the AI at %.1f m/s once the pass runs): passes %d, new targets per pass max %d (<= %d), the AI beyond the first target max %.2f m (<= %.1f), aborts %d, %s: %s" % [
		P2_NODE, P2_V0, P2_GAP, P2_V, P2_VLAT, passes, rp_max, P2_REPLANS, off, P2_OFF, rc.aborts, _flags(ai, run), "ok" if ok else "FAIL"])
	return ok

## m2: the AI passes a slower car in a corner (as b), the car then follows close behind on its racing line as fast as the
## AI (the owner's log, marker 2). Against the AI's run alone from the same start.
func _pass_then_follow() -> bool:
	var al := _alone(M2_NODE, 65.0, true, 30 * 25)
	var ai := _ai(M2_NODE, 65.0)
	var p := Puppet.new(pbs, road, M2_F0, AiRacecraft._line_at(ai, M2_F0), M2_V)
	_start(ai, [p])
	var col := CarCollision.new(); var run := Run.new()
	var t_ahead := -1.0; var t_end := -1.0; var off := 0.0; var loss := -INF; var gmax := -INF; var gmin := INF
	while run.ticks < 30 * 25:
		var t := run.ticks / 30.0
		if t_ahead >= 0.0:
			# behind the AI (no overlap) it moves to its line at M2_LAT_V at most, beside it holds its lateral; as fast as
			# the AI, M2_GAP_MIN m behind at least
			var g := -_d(ai, p) - ai.car.crash.half.z - p.car.crash.half.z
			var ln := AiRacecraft._line_at(ai, p.f)
			if g > 0.0: p.lat = move_toward(p.lat, ln, M2_LAT_V / 30.0)
			p.v = ai.car.v_long - (M2_GAP_DV if g < M2_GAP_MIN else 0.0)
		else: p.lat = AiRacecraft._line_at(ai, p.f)
		_tick(ai, [p], col, run)
		var rc := ai.rc
		var front := _d(ai, p) + p.car.crash.half.z
		if t_ahead < 0.0:
			if front < -AiRacecraft.OWN_HYST and rc.passes > 0: t_ahead = t
			continue
		var gap := -_d(ai, p) - ai.car.crash.half.z - p.car.crash.half.z
		var passing: bool = rc.plan == AiRacecraft.Plan.PASS and rc.plan_car == p.car and rc.get("_pass_out") != true
		if t_end < 0.0 and not passing: t_end = t
		if t >= t_ahead + M2_MERGE_T:
			gmax = maxf(gmax, gap); gmin = minf(gmin, gap)
			var n := road.node(ai.car.segment)
			if al.has(n):
				off = maxf(off, absf(road.lateral(ai.car.segment, ai.car.pos) - float(al[n][0])))
				loss = maxf(loss, float(al[n][1]) - ai.car.v_long)
		if t > t_ahead + M2_RUN_T: break
	var dt := t_end - t_ahead if t_end >= 0.0 else INF
	var ok := _common_light(ai, run) and t_ahead > 0.0 and dt <= M2_END_T and off <= M2_OFF and loss <= M2_LOSS
	print("m2 pass then follow AL1 1055 (a car at %.0f m/s on the AI's line from node %.0f, once passed on its line as fast as the AI): AI ahead at %.1f s, the pass plan over %.2f s after (<= %.2f), from %.1f s after: the car %.1f ... %.1f m behind, AI's lateral off its run alone max %.2f m (<= %.2f), slower than alone max %.2f m/s (<= %.2f), passes %d, moves %d, contact impulse max %.2f, %s: %s" % [
		M2_V, M2_F0, t_ahead, dt, M2_END_T, M2_MERGE_T, gmin, gmax, off, M2_OFF, loss, M2_LOSS, ai.rc.passes, ai.rc.moves,
		run.j_max, _flags(ai, run), "ok" if ok else "FAIL"])
	return ok

## The middle of the road at fractional node f (m right of the node line).
func _mid(f: float) -> float:
	var n := road.node(int(floorf(f)))
	return (road.verge_r[n] - road.verge_l[n]) * 0.5

## w: the game's wiring (the earlier bug: rc.others was only filled by this check, so in the game the AI ignored the
## player). An Opponent set up as main.gd does (player, set_road, per frame race_cars = main.gd _race_cars(): the
## player's car and every opponent's, humans = [the player's car]), then prepare() and one lockstep tick with the
## player's car ahead: the AI's rc.others holds the player's car (not its own), rc.players the human, its perception
## sees the player.
func _wiring() -> bool:
	var player := CarModel.new()
	player.load_pbs(pbs); player.set_track(road)
	var o := Opponent.new()
	o.car.load_pbs(pbs)
	o.player = player
	o.set_road(road)
	var s := road.start(40, 0.0)
	player.heading = s.heading; player.segment = s.segment; player.pos = s.pos; player.place_on_road()
	player.prev_pos = player.pos; player.prev_heading = player.heading; player.prev_height = player.height
	var cars: Array = [player]
	for c in [o.car]: cars.append(c)                     # main.gd _race_cars(): the player, then every opponent
	o.race_cars = cars; o.humans = [player]
	o.prepare()
	o.ai.tick()
	var rc := o.ai.rc
	var seen := false
	for ob: Dictionary in rc.obs: seen = seen or ob.car == player
	var ok: bool = rc.others.size() == 1 and rc.others[0] == player and rc.players == [player] and seen
	print("w wiring (Opponent.prepare with race_cars / humans as main.gd sets them): rc.others %d car(s), the player's %s, its own %s, rc.players the player %s, perception sees the player %s: %s" % [
		rc.others.size(), rc.others.has(player), rc.others.has(o.car), rc.players == [player], seen, "ok" if ok else "FAIL"])
	o.free()
	return ok

## t: a whole lap with a car following T_GAP m behind (bumper gap) on the AI's line, T_DV faster while further back
## (it keeps the gap: at the AI's speed - 0.5 m/s once closer): it never pulls out, so no defence (owner 2026-12-08: merely
## following on the line triggers nothing). Reported: defends, and the AI's largest lateral difference from its run
## alone at the same node (what racecraft changed).
func _follow_lap(track: String) -> bool:
	var al1 := road
	road = TrackRoad.load_json("res://tracks/%s/%s_road.json" % [track, track])
	var czr: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cars/CZR1.json"))
	var r := _lap_run(czr, true)
	var alone := _lap_run(czr, false)
	var dmax := 0.0; var at := -1
	for n: int in r.lat:
		if alone.lat.has(n) and absf(float(r.lat[n]) - float(alone.lat[n])) > dmax:
			dmax = absf(float(r.lat[n]) - float(alone.lat[n])); at = n
	road = al1
	var ai: AiDriver = r.ai
	var ok: bool = ai.rc.defends <= T_DEFENDS and dmax <= T_LAT and _common(ai, r.run)
	print("t follow lap %s (CZR1, a car %.0f m behind in its track, %.1f m/s faster while further back, %.0f m driven): defends %d (<= %d), moves %d, passes %d, lateral difference from the run alone max %.2f m at node %d (<= %.1f), bumper gap min %.1f m, decisions %s, %s: %s" % [
		track, T_GAP, T_DV, r.dist, ai.rc.defends, T_DEFENDS, ai.rc.moves, ai.rc.passes, dmax, at, T_LAT, r.gmin,
		ai.rc.def_corners, _flags(ai, r.run), "ok" if ok else "FAIL"])
	return ok

func _lap_run(czr: Dictionary, other: bool) -> Dictionary:
	var ai := _ai(T_NODE, 0.0, true, czr, AiDriver.STRENGTH_DEFAULT)
	ai.car.set_speed(ai.profile_at(ai.car_f()))
	var hl := ai.car.crash.half.z
	var f0 := ai.car_f() - (2.0 * hl + T_GAP + 5.0) / 6.0             # it closes up to T_GAP first
	# behind the AI's start (no track there yet) the follower is as far from the line as the AI (until 2026-12-09 it
	# started at rc's track before rc's first tick: the road's centre, 3.7 m beside the AI, a pull-out to the defence)
	var off0 := road.lateral(ai.car.segment, ai.car.pos) - AiRacecraft._line_at(ai, ai.car_f())
	var p := Puppet.new(pbs, road, f0, AiRacecraft._line_at(ai, f0) + (off0 if T_TRACK else ai.offset), ai.car.v_long)
	var pups: Array = [p] if other else []
	_start(ai, pups)
	var col := CarCollision.new(); var run := Run.new()
	var lat := {}; var dist := 0.0; var last := ai.car_f(); var gmin := INF
	var total: float = ai.cum[road.count - 1] + ai.slen[road.count - 1]
	while run.ticks < 30 * 400 and dist < total - 60.0 and (road.closed or ai.car.segment < road.count - 20):
		if run.ticks > 0: p.lat = ai.rc.track_at(ai, p.f) if T_TRACK else AiRacecraft._line_at(ai, p.f) + ai.offset
		var gap := -_d(ai, p) - hl - p.car.crash.half.z
		p.v = ai.car.v_long + T_DV if gap > T_GAP else ai.car.v_long - 0.5
		_tick(ai, pups, col, run)
		if other: gmin = minf(gmin, gap)
		var f := ai.car_f()
		dist += AiRacecraft._dist(ai, last, f); last = f
		var n := road.node(ai.car.segment)
		if not lat.has(n): lat[n] = road.lateral(ai.car.segment, ai.car.pos)
	return {ai = ai, run = run, lat = lat, dist = dist, gmin = gmin}

## u: a follower U_GAP m behind (bumper gap), `off` m beside the AI's own track, U_DV faster while further back, then as
## fast: behind it is not alongside (owner 2026-12-08: alongside only once its front reaches the AI's rear), so no side
## move, the AI's path as alone (defend off: only the alongside rule). AL1: U_NODE ... U_END; AL2: a whole lap from T_NODE.
func _follower_beside(track: String, off: float) -> bool:
	var al1 := road
	road = TrackRoad.load_json("res://tracks/%s/%s_road.json" % [track, track])
	var czr: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cars/CZR1.json"))
	var node := U_NODE if track == "AL1" else T_NODE
	var end := U_END if track == "AL1" else -1
	var r := _u_run(czr, node, end, off, true)
	var alone := _u_run(czr, node, end, off, false)
	var dmax := 0.0; var at := -1
	for n: int in r.lat:
		if alone.lat.has(n) and absf(float(r.lat[n]) - float(alone.lat[n])) > dmax:
			dmax = absf(float(r.lat[n]) - float(alone.lat[n])); at = n
	road = al1
	var ai: AiDriver = r.ai
	# walls / shoulder no more than alone (CZR1 alone brushes the verge at some AL1 corners)
	var ok: bool = r.side == 0 and ai.rc.defends == 0 and dmax <= U_LAT and r.run.contacts == 0 and not r.run.nan \
		and ai.recoveries == 0 and r.run.walls <= alone.run.walls and r.run.shoulder <= alone.run.shoulder
	print("u follower beside %s %s (CZR1, a car %.0f m behind, %+.1f m beside the AI's track, %.0f m driven): side moves %d, defends %d, moves %d, lateral difference from the run alone max %.2f m at node %d (<= %.1f), bumper gap min %.1f m, %s (alone: wall ticks %d, shoulder ticks %d): %s" % [
		track, "%d ... %d" % [node, end] if end >= 0 else "lap", U_GAP, off, r.dist, r.side, ai.rc.defends, ai.rc.moves, dmax, at,
		U_LAT, r.gmin, _flags(ai, r.run), alone.run.walls, alone.run.shoulder, "ok" if ok else "FAIL"])
	return ok

func _u_run(czr: Dictionary, node: int, end: int, off: float, other: bool) -> Dictionary:
	var ai := _ai(node, 0.0, false, czr, AiDriver.STRENGTH_DEFAULT)      # defend off: only the alongside rule
	ai.car.set_speed(ai.profile_at(ai.car_f()))
	var hl := ai.car.crash.half.z
	var f0 := ai.car_f() - (2.0 * hl + U_GAP + 5.0) / 6.0             # it closes up to U_GAP first
	var p := Puppet.new(pbs, road, f0, _u_lat(ai, f0, off), ai.car.v_long)
	var pups: Array = [p] if other else []
	_start(ai, pups)
	var col := CarCollision.new(); var run := Run.new()
	var lat := {}; var dist := 0.0; var last := ai.car_f(); var gmin := INF; var side := 0; var mv := ai.rc.moves
	var total: float = ai.cum[road.count - 1] + ai.slen[road.count - 1]
	while run.ticks < 30 * 400 and dist < total - 60.0 and (road.closed or ai.car.segment < road.count - 20) \
			and (end < 0 or ai.car.segment < end):
		p.lat = _u_lat(ai, p.f, off)
		var gap := -_d(ai, p) - hl - p.car.crash.half.z
		p.v = ai.car.v_long + U_DV if gap > U_GAP else ai.car.v_long
		_tick(ai, pups, col, run)
		if ai.rc.moves > mv and ai.rc.plan == AiRacecraft.Plan.SIDE: side += 1
		mv = ai.rc.moves
		if other: gmin = minf(gmin, gap)
		var f := ai.car_f()
		dist += AiRacecraft._dist(ai, last, f); last = f
		var n := road.node(ai.car.segment)
		if not lat.has(n): lat[n] = road.lateral(ai.car.segment, ai.car.pos)
	return {ai = ai, run = run, lat = lat, dist = dist, gmin = gmin, side = side}

## u: the follower's lateral at fractional node f: `off` m beside the AI's own track there, kept on the road.
func _u_lat(ai: AiDriver, f: float, off: float) -> float:
	var n := road.node(int(floorf(f)))
	var hx := 0.96
	return clampf(ai.rc.track_at(ai, f) + off, -road.verge_l[n] + hx, road.verge_r[n] - hx)

## u beside: a car alongside the AI (U_B_BACK centre to centre, as fast) on its own path U_B_W beside the AI's racing line
## on side `side` (+1: right, the inside of the right-hander 604 ... 634; -1: left, its outside and the inside of the
## left-hander 650 ... 668), kept on the road: the AI keeps as close to its line as the clearance allows (owner 2026-12-08:
## the line pushed away from the car only as far as SIDE_MARGIN needs, only where it is alongside; before: a constant
## lateral). Measured while overlapping: the AI's largest distance from its line against the shift the clearance needs
## there (both half widths + SIDE_MARGIN), the largest excess, racecraft path cap ticks, 0 contacts.
func _alongside_line(side: float) -> bool:
	var czr: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cars/CZR1.json"))
	var ai := _ai(U_B_FROM, 0.0, false, czr, AiDriver.STRENGTH_DEFAULT)
	ai.car.set_speed(ai.profile_at(ai.car_f()))
	for _t in P_SETTLE: ai.tick()
	var c := ai.car
	var hx := 0.96
	var f0 := ai.car_f() - U_B_BACK / AiDriver.RB_NODE_LEN
	var p := Puppet.new(pbs, road, f0, _ub_lat(ai, f0, side, hx), c.v_long)
	var pups: Array = [p]
	_start(ai, pups)
	var col := CarCollision.new(); var run := Run.new()
	var dev := 0.0; var need := 0.0; var excess := -INF; var at := -1; var caps := 0; var side_mv := 0; var mv := ai.rc.moves
	var rex := -INF; var rat := -1
	var w := c.crash.half.x + p.car.crash.half.x + AiRacecraft.SIDE_MARGIN
	while run.ticks < 30 * 30 and c.segment < U_B_END:
		p.v = c.v_long
		_place_behind(ai, p, U_B_BACK)
		p.lat = _ub_lat(ai, p.f, side, hx)
		_tick(ai, pups, col, run)
		if ai.rc.moves > mv and ai.rc.plan == AiRacecraft.Plan.SIDE: side_mv += 1
		mv = ai.rc.moves
		if ai.rc.why == "path": caps += 1
		var f := ai.car_f()
		var my := road.lateral(c.segment, c.pos)
		var line := AiRacecraft._line_at(ai, f) + ai.offset
		var pl := road.lateral(p.car.segment, p.car.pos)
		var d := _d(ai, p)
		if absf(d) >= c.crash.half.z + p.car.crash.half.z: continue
		var nd := maxf(side * (line - pl) + w, 0.0)
		var dv := absf(my - line)
		dev = maxf(dev, dv); need = maxf(need, nd)
		if dv - nd > excess: excess = dv - nd; at = c.segment
		# the reference the driver follows (the plan's path + the rejoin): what racecraft chose
		var rf := absf(ai._ref_base(f) + ai._rejoin_at(f).x - line)
		if rf - nd > rex: rex = rf - nd; rat = c.segment
	var ok: bool = rex <= U_B_REF and excess <= U_B_EXCESS and side_mv <= 1 and _common(ai, run)
	print("u beside AL1 %d ... %d (CZR1, a car alongside %.0f m behind centre to centre, as fast, %s, %.1f m beside the AI's line): the clearance needs max %.2f m off the line; the reference beyond that max %.2f m at node %d (<= %.1f), the AI off its line max %.2f m, beyond the need max %.2f m at node %d (<= %.1f), side moves %d, path cap ticks %d, v min %.1f m/s, %s: %s" % [
		U_B_FROM, U_B_END, U_B_BACK, "right" if side > 0.0 else "left", U_B_W, need, rex, rat, U_B_REF, dev, excess, at, U_B_EXCESS,
		side_mv, caps, run.vmin, _flags(ai, run), "ok" if ok else "FAIL"])
	return ok

## u beside: the car's lateral at fractional node f: U_B_W to `side` of the AI's racing line, on the road.
func _ub_lat(ai: AiDriver, f: float, side: float, hx: float) -> float:
	var n := road.node(int(floorf(f)))
	return clampf(AiRacecraft._line_at(ai, f) + ai.offset + side * U_B_W, -road.verge_l[n] + hx, road.verge_r[n] - hx)

## oa (owner's situation A, 2026-12-09): the AI ahead owns its line. CZR1 on AL1 from OA_NODE into the right-hander at
## 604; an attacker OA_GAP m behind in its track closes at OA_DV, from OA_HEAD m moves OA_OFF m to the corner's inside
## and comes up to overlap the AI's rear by up to OA_OVER (its front still behind the AI's centre), keeping OA_CLR between
## the sides; once it overlaps by half that and the AI's line over OA_LOOK leaves it no room on the inside it drops back
## to OA_BACK. `dfd`: the AI's defence on / off. Expect: the AI never further to the corner's outside than in its run
## alone by more than OA_OUT, no alongside-rule plan against the car while its front is behind the AI's centre, 0
## contacts (before: the alongside rule from the bumpers overlapping, 6.1 m to the outside at node 628, v min 40 vs 47).
func _own_corner(dfd: bool) -> bool:
	var czr: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cars/CZR1.json"))
	var r := _oa_run(czr, dfd, true)
	var alone := _oa_run(czr, dfd, false)
	var ins: float = r.ins
	var out := 0.0; var out_at := -1; var inn := 0.0
	for n: int in r.lat:
		if not alone.lat.has(n): continue
		var dl: float = (float(r.lat[n]) - float(alone.lat[n])) * ins
		if -dl > out: out = -dl; out_at = n
		inn = maxf(inn, dl)
	var ai: AiDriver = r.ai
	var ok: bool = out <= OA_OUT and r.side_own == 0 and r.run.contacts == 0 and not r.run.nan and ai.recoveries == 0 \
		and r.run.walls <= alone.run.walls and r.run.shoulder <= alone.run.shoulder
	print("oa own line AL1 %d ... %d, defend %s (CZR1, an attacker %.0f m behind closing at %.1f m/s, from %.0f m %.1f m to the inside (%+d) of the right-hander 604, up to %.1f m over the AI's rear): the AI to the outside of its run alone max %.2f m at node %d (<= %.1f), to the inside max %.2f m, plan ticks %s, alongside-rule ticks against the car while its front was behind the AI's centre %d (0), defends %d, decisions %s, attacker's bumper gap min %.1f m, ticks it found no room on the inside (dropping back) %d, side gap min %.2f m, v min %.1f (alone %.1f) m/s, %s (alone: wall ticks %d, shoulder ticks %d): %s" % [
		OA_NODE, OA_END, "on" if dfd else "off", OA_GAP, OA_DV, OA_HEAD, OA_OFF, int(ins), OA_OVER, out, out_at, OA_OUT, inn,
		r.plans, r.side_own, ai.rc.defends, ai.rc.def_corners, r.gmin, r.shut, r.run.side_gap, r.run.vmin, alone.run.vmin, _flags(ai, r.run),
		alone.run.walls, alone.run.shoulder, "ok" if ok else "FAIL"])
	return ok

func _oa_run(czr: Dictionary, dfd: bool, other: bool) -> Dictionary:
	var ai := _ai(OA_NODE, 0.0, dfd, czr, AiDriver.STRENGTH_DEFAULT)
	ai.car.set_speed(ai.profile_at(ai.car_f()))
	for _t in P_SETTLE: ai.tick()
	var cn := ai.rc._next_corner(ai, ai.car_f(), 400.0)
	var ins := -signf(cn.dir)                                          # the corner's inside (+1: right)
	var c := ai.car
	var hl := c.crash.half.z
	var p := Puppet.new(pbs, road, ai.car_f() - (2.0 * hl + OA_GAP) / AiDriver.RB_NODE_LEN, road.lateral(c.segment, c.pos), c.v_long)
	var hlp := p.car.crash.half.z
	var pups: Array = [p] if other else []
	_start(ai, pups)
	var col := CarCollision.new(); var run := Run.new()
	var g := OA_GAP; var t_head := -1.0; var lat := {}; var plans := {}; var side_own := 0; var gmin := INF; var shut_ticks := 0
	while run.ticks < 30 * 20 and c.segment < OA_END:
		var t := run.ticks / 30.0
		var n := road.node(int(floorf(p.f)))
		var k := smoothstep(t_head, t_head + 1.0, t) if t_head >= 0.0 else 0.0
		var pl := _trk(ai, p.f) + ins * OA_OFF * k
		var my := road.lateral(c.segment, c.pos)
		var need := c.crash.half.x + p.car.crash.half.x + OA_CLR
		var lim := Vector2(-road.verge_l[n] + p.car.crash.half.x, road.verge_r[n] - p.car.crash.half.x)
		# overlapping: at least OA_CLR beside the AI. No room for that on the inside along the AI's line over the next
		# OA_LOOK m (the AI keeps its line): it drops back (a scripted car cannot be pushed; a contact would be its own)
		if g < 0.0 and ins * (pl - my) < need: pl = my + ins * need
		var shut := shut_ticks > 0 and g < OA_BACK                      # once shut out: dropping back to OA_BACK behind
		if not shut and shut_ticks == 0 and g <= -0.5 * OA_OVER:
			var x := 0.0
			while x <= OA_LOOK and not shut:
				var fx := AiRacecraft._f_ahead(ai, ai.car_f(), x)
				var nx := road.node(int(floorf(fx)))
				var edge := road.verge_r[nx] - p.car.crash.half.x if ins > 0.0 else -road.verge_l[nx] + p.car.crash.half.x
				shut = ins * edge - maxf(ins * my, ins * (AiRacecraft._line_at(ai, fx) + ai.offset)) < need
				x += 5.0
		var dv := -2.0 * OA_DV if shut else (0.0 if shut_ticks > 0 or g <= -OA_OVER else OA_DV)
		if shut: shut_ticks += 1
		p.v = c.v_long + dv
		g -= CarModel.POS_SCALE * dv / CarModel.TICK
		_place_behind(ai, p, hl + hlp + g)
		if t_head < 0.0 and g <= OA_HEAD: t_head = t
		p.lat = clampf(pl, lim.x, lim.y)
		_tick(ai, pups, col, run)
		var rc := ai.rc
		var nm: String = AiRacecraft.PLAN_NAMES[rc.plan] + ((" " + rc.def_why) if rc.plan == AiRacecraft.Plan.DEFEND else "")
		plans[nm] = int(plans.get(nm, 0)) + 1
		if other:
			gmin = minf(gmin, -_d(ai, p) - hl - hlp)
			if rc.plan == AiRacecraft.Plan.SIDE and rc.plan_car == p.car and _d(ai, p) + hlp < 0.0: side_own += 1
		if trace and other and run.ticks % 3 == 0:
			var o := rc._obs_of(p.car)
			print("    t %4.2f seg %4d v %4.1f lat %+5.2f line %+5.2f | p g %+5.2f d %+5.2f (after the tick %+5.2f) gap %+5.2f lat %+5.2f | %s %s" % [t, c.segment, c.v_long, my,
				AiRacecraft._line_at(ai, ai.car_f()), g, o.get("d", NAN), AiRacecraft._dist(ai, road.along_f(c.segment, CarCollision._pos(c)), road.along_f(p.car.segment, CarCollision._pos(p.car))), o.get("gap", NAN), road.lateral(p.car.segment, p.car.pos), rc.text(), rc.def_corners])
		if not lat.has(c.segment): lat[c.segment] = road.lateral(c.segment, c.pos)
	return {ai = ai, run = run, lat = lat, plans = plans, side_own = side_own, gmin = gmin, ins = ins, shut = shut_ticks}

## Places scripted car p (before its step of this tick) so that after both cars moved its centre is m metres behind the
## AI's along the line, as racecraft measures (TrackRoad.along_f, AiRacecraft._dist).
func _place_behind(ai: AiDriver, p: Puppet, m: float) -> void:
	var c := ai.car
	var fa := road.along_f(c.segment, CarCollision._pos(c))
	var fa1 := AiRacecraft._f_ahead(ai, fa, CarModel.POS_SCALE * maxf(c.v_long, 0.0) / CarModel.TICK)   # the AI after its move
	var ft := fa1 - m / AiDriver.RB_NODE_LEN
	for _k in 4:
		ft += (-m - AiRacecraft._dist(ai, fa1, ft)) / maxf(ai.slen[road.node(int(floorf(ft)))], 0.1)
	var seg := road.pos[road.node(int(floorf(ft)))].distance_to(road.pos[road.node(int(floorf(ft)) + 1)])
	p.f = ft - CarModel.POS_SCALE * p.v / CarModel.TICK / maxf(seg, 0.1)

## ob (owner's situation B, 2026-12-09): the AL1 start, CZR1 from the opponent's grid place with the countdown hold and
## the real launch; a car close behind it to the right: its front OB_OVER m over the AI's rear (behind the AI's centre),
## OB_SIDE m to the right of the AI's grid place (held), as fast as the AI. Expect: the AI no further left than in its
## start alone by more than OB_OUT (before: the alongside rule moved it to the left edge).
func _own_start() -> bool:
	var czr: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cars/CZR1.json"))
	var r := _ob_run(czr, true)
	var alone := _ob_run(czr, false)
	var out := 0.0; var out_t := -1.0
	for i in mini(r.lats.size(), alone.lats.size()):
		if alone.lats[i] - r.lats[i] > out: out = alone.lats[i] - r.lats[i]; out_t = i / 30.0
	var ai: AiDriver = r.ai
	var ok: bool = out <= OB_OUT and r.side_own == 0 and r.run.contacts == 0 and not r.run.nan and ai.recoveries == 0 \
		and r.run.walls == 0 and r.run.shoulder == 0
	print("ob own line AL1 start (CZR1 from the grid, a car %.1f m over its rear, %.1f m to the right, as fast, %.0f s): the AI further left than alone max %.2f m at %.1f s after the green light (<= %.1f), plan ticks %s, alongside-rule ticks against the car %d (0), %s: %s" % [
		OB_OVER, OB_SIDE, OB_SECONDS, out, out_t, OB_OUT, r.plans, r.side_own, _flags(ai, r.run), "ok" if ok else "FAIL"])
	return ok

func _ob_run(czr: Dictionary, other: bool) -> Dictionary:
	var car := CarModel.new()
	car.load_pbs(czr); car.set_track(road)
	Opponent.grid(car, road, 0.5)
	var ai := AiDriver.new()
	ai.setup(car, road, AiDriver.STRENGTH_DEFAULT); ai.start_here()
	var hold: int = Opponent.START_CLOCK / RaceStart.CLOCK_PER_TICK
	var hl := car.crash.half.z
	var lat0 := road.lateral(car.segment, car.pos) + OB_SIDE
	var p := Puppet.new(pbs, road, ai.car_f() - (hl + 2.26 - OB_OVER) / AiDriver.RB_NODE_LEN, lat0, 0.0)
	var hlp := p.car.crash.half.z
	var pups: Array = [p] if other else []
	_start(ai, pups)
	var col := CarCollision.new(); var run := Run.new()
	var lats := PackedFloat32Array(); var plans := {}; var side_own := 0
	var t := 0
	while t < hold + int(OB_SECONDS * 30.0):
		ai.hold = t < hold
		p.v = maxf(car.v_long, 0.0)
		_place_behind(ai, p, hl + hlp - OB_OVER)
		p.lat = lat0
		_tick(ai, pups, col, run)
		t += 1
		var rc := ai.rc
		if t > hold:
			lats.append(road.lateral(car.segment, car.pos))
			var nm: String = AiRacecraft.PLAN_NAMES[rc.plan]
			plans[nm] = int(plans.get(nm, 0)) + 1
		if other and rc.plan == AiRacecraft.Plan.SIDE and rc.plan_car == p.car and _d(ai, p) + hlp < 0.0: side_own += 1
		if trace and other and t > hold and t % 6 == 0:
			print("    t %4.1f seg %4d v %4.1f lat %+5.2f line %+5.2f | p d %+5.2f lat %+5.2f | %s" % [(t - hold) / 30.0, car.segment, car.v_long,
				road.lateral(car.segment, car.pos), AiRacecraft._line_at(ai, ai.car_f()), _d(ai, p), road.lateral(p.car.segment, p.car.pos), rc.text()])
	return {ai = ai, run = run, lats = lats, plans = plans, side_own = side_own}

## tk (owner's decision 2026-12-09, the rest of marker 2): really alongside a car on the side the AI's line sweeps
## across to, before a corner: lift and tuck in behind it instead of the side path far off the line.
func _tuck_in() -> bool:
	var czr: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cars/CZR1.json"))
	var alone := _tk_run(czr, false, {})
	var r := _tk_run(czr, true, alone.at)
	var ai: AiDriver = r.ai
	var g_ok: bool = r.g_tuck >= TK_GAP[0] and r.g_tuck <= TK_GAP[1]
	var t_turn: float = (r.t_turn - r.t_tuck) / 30.0
	var ok: bool = t_turn <= TK_LATE and r.offs <= 1 and r.off <= TK_OFF and r.run.vmin >= alone.run.vmin - TK_VLOSS and ai.rc.tucks == 1 and ai.rc.tucked == 1 \
		and g_ok and r.brk_over == 0 and r.run.contacts == 0 and not r.run.nan and ai.recoveries == 0 and r.run.walls == 0 \
		and r.run.shoulder == 0
	print("tk tuck in AL1 %d ... %d (CZR1, a car alongside on the left, centre %.1f m ahead, lateral %+.1f, held until %d, then at the AI's speed alone): the AI off its line max %.2f m at node %d (<= %.1f; alone %.2f), v min %.1f m/s (alone %.1f, >= alone - %.1f), tuck-ins %d / done %d (1 / 1), bumper gap behind the car when done %.2f m (%.1f ... %.1f), at the end %.2f m, brake ticks beyond alone's and the impulse %d (0), started %.1f s before the turn-in at %d (<= %.1f), pedal phases of the tuck-in %d (1), plans %s, %s: %s" % [
		TK_NODE, TK_END, -TK_BACK, TK_LAT, TK_FREE, r.off, r.off_at, TK_OFF, alone.off, r.run.vmin, alone.run.vmin, TK_VLOSS,
		ai.rc.tucks, ai.rc.tucked, r.g_tuck, TK_GAP[0], TK_GAP[1], r.g_end, r.brk_over, t_turn, TK_TURN, TK_LATE, r.offs, r.plans, _flags(ai, r.run),
		"ok" if ok else "FAIL"])
	return ok

func _tk_run(czr: Dictionary, other: bool, al: Dictionary) -> Dictionary:
	var ai := _ai(TK_NODE, TK_V0, true, czr, AiDriver.STRENGTH_DEFAULT)
	var c := ai.car
	var hl := c.crash.half.z
	var p := Puppet.new(pbs, road, ai.car_f() - TK_BACK / AiDriver.RB_NODE_LEN, TK_LAT, c.v_long)
	var hlp := p.car.crash.half.z
	var pups: Array = [p] if other else []
	_start(ai, pups)
	var col := CarCollision.new(); var run := Run.new()
	var at := {}; var off := 0.0; var off_at := -1; var plans := {}; var g_tuck := NAN; var g_end := NAN; var brk_over := 0
	var t_tuck := -1; var t_turn := -1; var offs := 0; var on := false      # the tuck-in's start, the turn-in (ticks), its pedal phases
	while run.ticks < 30 * 20 and c.segment < TK_END:
		var n := road.node(int(floorf(p.f)))
		# held alongside (TK_BACK behind centre to centre, as fast as the AI) until the AI reaches TK_FREE, then on its own:
		# the AI's speed alone at its node
		if other and c.segment < TK_FREE:
			p.v = c.v_long
			_place_behind(ai, p, TK_BACK)
		elif other: p.v = float(al[n][0]) if al.has(n) else c.v_long
		p.lat = TK_LAT
		var tr := trace; trace = false
		_tick(ai, pups, col, run)
		trace = tr
		var rc := ai.rc
		var my := road.lateral(c.segment, c.pos)
		var o := absf(my - AiRacecraft._line_at(ai, ai.car_f()) - ai.offset)
		if o > off: off = o; off_at = c.segment
		if not at.has(c.segment): at[c.segment] = [c.v_long, c.brake_pos]
		var nm: String = AiRacecraft.PLAN_NAMES[rc.plan]
		plans[nm] = int(plans.get(nm, 0)) + 1
		if other:
			# the bumper gap as racecraft measures it (+ = the car's rear ahead of the AI's front)
			var ob := rc._obs_of(p.car)
			var gp: float = float(ob.d) - rc._hl - float(ob.hl) if not ob.is_empty() else NAN
			if rc.why.begins_with("tuck") and al.has(c.segment) and c.brake_pos > maxi(int(al[c.segment][1]), roundi(AiRacecraft.SQUEEZE_BRAKE * 255.0) + 1): brk_over += 1
			g_end = gp
			if t_tuck < 0 and rc.tucks > 0: t_tuck = run.ticks
			if t_turn < 0 and c.segment >= TK_TURN: t_turn = run.ticks
			if rc.why.begins_with("tuck") and not on: offs += 1
			on = rc.why.begins_with("tuck")
			if is_nan(g_tuck) and rc.tucked > 0: g_tuck = gp
		if trace and other:
			print("    t %4.2f seg %4d v %4.1f thr %3d brk %3d lat %+5.2f line %+5.2f ref %+5.2f surf %d | p d %+5.2f v %4.1f lat %+5.2f | %s why %s cb %.2f tk %s" % [run.ticks / 30.0, c.segment, c.v_long, c.pedal_pos, c.brake_pos, my,
				AiRacecraft._line_at(ai, ai.car_f()), ai._ref_base(ai.car_f()) + ai._rejoin_at(ai.car_f()).x, c.surface, _d(ai, p), p.v, road.lateral(p.car.segment, p.car.pos), rc.text().substr(20, 40), rc.why, rc.cap_brake, rc.tk_why])
	return {ai = ai, run = run, at = at, off = off, off_at = off_at, plans = plans, g_tuck = g_tuck, g_end = g_end, brk_over = brk_over,
		t_tuck = t_tuck, t_turn = t_turn, offs = offs}

## ts a (owner's log 2026-12-09): the CY1 start beside a car that pulls away: no tuck-in, the launch as alone. A missing
## CY1 or LDIABL: SKIP (printed).
func _no_tuck_start() -> bool:
	if not FileAccess.file_exists("res://tracks/CY1/CY1_road.json") or not FileAccess.file_exists("res://cars/LDIABL.json"):
		print("ts no tuck start CY1: SKIP (tracks/CY1 or cars/LDIABL missing)")
		return true
	var al1 := road
	road = TrackRoad.load_json("res://tracks/CY1/CY1_road.json")
	var car_pbs: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cars/LDIABL.json"))
	var runs: Array = []
	for other: bool in [false, true]:
		var car := CarModel.new()
		car.load_pbs(car_pbs); car.set_track(road)
		Opponent.grid(car, road, 0.5)
		var ai := AiDriver.new()
		ai.setup(car, road, AiDriver.STRENGTH_DEFAULT); ai.start_here()
		var p := Puppet.new(pbs, road, ai.car_f(), road.lateral(car.segment, car.pos) + TS_LANE, 0.0)
		var hold: int = Opponent.START_CLOCK / RaceStart.CLOCK_PER_TICK
		runs.append(_ts_run(ai, [p] if other else [], hold, func(t: int) -> void: p.v = TS_ACC * maxi(t - hold, 0) / 30.0))
	road = al1
	return _ts_result("start CY1 (LDIABL from the grid, a car level with it %.1f m to the right pulling away at %.1f m/s^2)" % [TS_LANE,
		TS_ACC], runs[0], runs[1], false)

## ts b: a car alongside at speed on AL1's straight, between the AI and its line, as fast.
func _no_tuck_straight() -> bool:
	var czr: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cars/CZR1.json"))
	var runs: Array = []
	for other: bool in [false, true]:
		var ai := _ai(TS_NODE, TS_V0, true, czr, AiDriver.STRENGTH_DEFAULT)
		var c := ai.car
		var s := road.start(c.segment, AiRacecraft._line_at(ai, ai.car_f()) + TS_OFF)      # beside its line, as after a pass
		c.heading = s.heading; c.pos = s.pos; c.place_on_road()
		c.prev_pos = c.pos; c.prev_heading = c.heading; c.prev_height = c.height
		c.set_speed(TS_V0); ai.restart()
		var p := Puppet.new(pbs, road, ai.car_f(), 0.0, TS_V0)
		p.lat = road.lateral(c.segment, c.pos) - c.crash.half.x - p.car.crash.half.x - TS_SIDE
		p.place(true)
		runs.append(_ts_run(ai, [p] if other else [], 0, func(t: int) -> void:
			if t < 30: p.lat += TS_VLAT / 30.0
			p.v = maxf(c.v_long, p.v)                  # as fast as the AI, never slowing with it
			if p.v == c.v_long: _place_behind(ai, p, -1.0)))
	return _ts_result("straight AL1 %d (CZR1 at %.0f m/s %.1f m right of its line, a car alongside on its left, as fast, drifting towards it at %.1f m/s for 1 s)" % [TS_NODE, TS_V0,
		TS_OFF, TS_VLAT], runs[0], runs[1], true)

func _ts_run(ai: AiDriver, pups: Array, hold: int, script: Callable) -> Dictionary:
	_start(ai, pups)
	var col := CarCollision.new(); var run := Run.new()
	var vs := PackedFloat32Array(); var lifts := 0; var along := 0
	for t in hold + int(TS_T * 30.0):
		ai.hold = t < hold
		script.call(t)
		_tick(ai, pups, col, run)
		if t < hold: continue
		vs.append(ai.car.v_long)
		if ai.car.pedal_pos < 255: lifts += 1
		if not pups.is_empty() and absf(_d(ai, pups[0])) < ai.car.crash.half.z + pups[0].car.crash.half.z: along += 1
	return {ai = ai, run = run, vs = vs, lifts = lifts, along = along}

func _ts_result(what: String, alone: Dictionary, r: Dictionary, flat: bool) -> bool:
	var dv := 0.0; var at := 0
	for i in r.vs.size():
		if alone.vs[i] - r.vs[i] > dv: dv = alone.vs[i] - r.vs[i]; at = i
	var ai: AiDriver = r.ai
	var ok: bool = ai.rc.tucks == 0 and dv <= TS_DV and (not flat or r.lifts <= alone.lifts) and r.along > 0 and _common(ai, r.run)
	print("ts no tuck %s: tuck-ins %d (0), slower than alone max %.2f m/s at %.1f s (<= %.1f), after %.0f s %.1f m/s (alone %.1f), ticks not flat out %d (alone %d), alongside %d ticks, %s: %s" % [
		what, ai.rc.tucks, dv, at / 30.0, TS_DV, TS_T, r.vs[-1], alone.vs[-1], r.lifts, alone.lifts, r.along, _flags(ai, r.run),
		"ok" if ok else "FAIL"])
	return ok

## mb (owner's log 2026-12-09, AL2 381 ... 392): a car passes the AI on the right while the AI, alongside it, is left of
## its line; once it is ahead it moves left (as the log's player, across the AI's nose) and the racing line sweeps from
## the right edge to the left one. Expect: the merge back after the alongside plan never further from the line than where
## it started (MB_OUT), never on the shoulder, no wall, the AI's v min within MB_VLOSS of its run alone, at most MB_PLANS
## plan changes until the merge back runs (before: the merge path ran to the gravel, 7.5 m left; the plan flipped
## alongside / merge back 6 times). A missing AL2 or F512TR: SKIP (printed).
func _merge_back() -> bool:
	if not FileAccess.file_exists("res://tracks/AL2/AL2_road.json") or not FileAccess.file_exists("res://cars/F512TR.json"):
		print("mb merge back AL2: SKIP (tracks/AL2 or cars/F512TR missing)")
		return true
	var al1 := road
	road = TrackRoad.load_json("res://tracks/AL2/AL2_road.json")
	var f512: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cars/F512TR.json"))
	var alone := _mb_run(f512, false)
	var r := _mb_run(f512, true, alone.trace)
	road = al1
	var ai: AiDriver = r.ai
	var ok: bool = r.started and r.out <= MB_OUT and r.run.vmin >= alone.run.vmin - MB_VLOSS and r.plans <= MB_PLANS \
		and not r.run.nan and r.run.walls == 0 and r.run.shoulder == 0 and ai.recoveries == 0 and r.run.crashes == 0
	print("mb merge back AL2 %d ... %d (F512TR, a car alongside on its right from node %d, %.1f m ahead, from node %d %.1f m/s faster and moving left at %.1f m/s, the line sweeping left from 384): merge back from %+.2f m (line %+.2f) at node %d, its reference beyond that and the line max %.2f m (<= %.1f), the AI max %+.2f m left (tarmac edge %+.2f), off the line max %.2f m, v min %.1f m/s (alone %.1f, >= alone - %.1f), plan changes until the merge back %d (<= %d), all %d, merge back's own cap ticks %d, at the end %.1f m behind the car, %s: %s" % [
		MB_NODE, MB_END, MB_PLACE, MB_HOLD, MB_CUT, MB_DV, MB_VLAT, r.x0, r.l0, r.n0, r.out, MB_OUT, r.lat_min, r.edge, r.off,
		r.run.vmin, alone.run.vmin, MB_VLOSS, r.plans, MB_PLANS, ai.rc.moves, r.mcap, r.gap_end, _flags(ai, r.run),
		"ok" if ok else "FAIL"])
	return ok

func _mb_run(f512: Dictionary, other: bool, alone := {}) -> Dictionary:
	var ai := _ai(0, 0.0, true, f512, AiDriver.STRENGTH_DEFAULT)
	var c := ai.car
	Opponent.grid(c, road, 0.5); ai.restart()             # from the grid, alone, to MB_NODE (on its line, at speed)
	while c.segment < MB_NODE: ai.tick()
	var tsupra: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cars/TSUPRA.json"))
	var p: Puppet = null
	var pups: Array = []
	var col := CarCollision.new(); var run := Run.new()
	var started := false; var on_line := false; var tr := {}
	var plans := 0; var was := -1; var merging := false; var x0 := NAN; var l0 := NAN; var n0 := -1; var s0 := 0.0
	var out := 0.0; var lat_min := INF; var edge := NAN; var off := 0.0; var mcap := 0; var gap_end := NAN
	while run.ticks < 30 * 30 and c.segment < MB_END:
		if other and p == null and c.segment >= MB_PLACE:
			var my := road.lateral(c.segment, c.pos)
			p = Puppet.new(tsupra, road, ai.car_f(), my + c.crash.half.x + MB_SIDE + 0.96, c.v_long + MB_DV0)
			p.lat = my + c.crash.half.x + MB_SIDE + p.car.crash.half.x
			_place_behind(ai, p, MB_BACK)
			p.place(true)
			pups = [p]; _start(ai, pups); started = true
		if p != null:
			var n := road.node(int(floorf(p.f)))
			var va: float = alone.get(road.node(c.segment), [0.0, c.v_long])[1]
			if int(floorf(p.f)) >= MB_CUT: p.v = maxf(p.v, maxf(c.v_long, va) + MB_DV)
			else: p.v = c.v_long + clampf(2.0 * (MB_HOLD - _d(ai, p)), -MB_DV0, MB_DV0)
			if int(floorf(p.f)) >= MB_CUT and _d(ai, p) >= MB_CUT_D:
				var ln := AiRacecraft._line_at(ai, p.f)
				if not on_line:
					p.lat = maxf(p.lat - MB_VLAT * CarModel.POS_SCALE / CarModel.TICK, ln)
					on_line = p.lat <= ln + 0.01
				else: p.lat = ln
			p.lat = clampf(p.lat, -road.verge_l[n] + p.car.crash.half.x, road.verge_r[n] - p.car.crash.half.x)
		_tick(ai, pups, col, run)
		var rc := ai.rc
		var f := ai.car_f()
		var my := road.lateral(c.segment, c.pos)
		if not tr.has(road.node(c.segment)): tr[road.node(c.segment)] = [my, c.v_long]
		var line := AiRacecraft._line_at(ai, f)
		off = maxf(off, absf(my - line))
		if my < lat_min: lat_min = my; edge = ai._edges(f).x
		if p != null:
			var k := int(rc.plan)
			if was >= 0 and k != was and not merging: plans += 1
			# the merge back: the first tick without a plan after the alongside plan against the car
			if not merging and was == AiRacecraft.Plan.SIDE and rc.plan == AiRacecraft.Plan.NONE:
				merging = true; x0 = ai.ref_lateral_at(f); l0 = line; n0 = c.segment; s0 = signf(x0 - line)
			if merging and rc.plan == AiRacecraft.Plan.NONE and ai.rj_len > 0.0:
				out = maxf(out, s0 * ai.ref_lateral_at(f) - maxf(s0 * x0, s0 * line))
				if rc.why == "merge": mcap += 1
			was = k
			gap_end = -_d(ai, p) - c.crash.half.z - p.car.crash.half.z
		if trace and other and p != null:
			print("    t %4.2f seg %4d v %4.1f thr %3d brk %3d lat %+5.2f line %+5.2f ref %+5.2f surf %d | p d %+5.2f v %4.1f lat %+5.2f | %s why %s" % [run.ticks / 30.0, c.segment, c.v_long, c.pedal_pos, c.brake_pos, my,
				line, ai.ref_lateral_at(f), c.surface, _d(ai, p), p.v, road.lateral(p.car.segment, p.car.pos), rc.text().substr(20, 40), rc.why])
	return {ai = ai, run = run, trace = tr, started = started or not other, plans = plans, x0 = x0, l0 = l0, n0 = n0, out = out,
		lat_min = lat_min, edge = edge, off = off, mcap = mcap, gap_end = gap_end}

## s1 (owner's log A 2026-12-09, AL2 355 ... 390): a defence in an S-bend. F512TR from the grid; a car closes from S1_GAP
## behind on the inside of the left-hander 355 (the AI defends there), then crosses behind the AI to the inside of the
## right-hander 380. Expect: the defence ends once the attacker has left its side (at most S1_HELD ticks held after), no
## defence to the other side before the AI was DEF_REARM_T back on its line (no defend -> defend), no brake beyond its run
## alone's, v min within S1_VLOSS of alone, 0 contacts. Before: held 4 m off its line on the left, then straight into a
## defence to the right (braking, pedal 45). A missing AL2 / F512TR / TSUPRA: SKIP (printed).
func _s_bend() -> bool:
	for f: String in ["res://tracks/AL2/AL2_road.json", "res://cars/F512TR.json", "res://cars/TSUPRA.json"]:
		if not FileAccess.file_exists(f):
			print("s1 S-bend defence AL2: SKIP (%s missing)" % f)
			return true
	var al1 := road
	road = TrackRoad.load_json("res://tracks/AL2/AL2_road.json")
	var f512: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cars/F512TR.json"))
	var alone := _s1_run(f512, false)
	var r := _s1_run(f512, true, alone.at)
	road = al1
	var ai: AiDriver = r.ai
	var ok: bool = r.flips == 0 and r.held <= S1_HELD and r.off <= alone.off + S1_OFF and r.brk_over == 0 and r.run.vmin >= alone.run.vmin - S1_VLOSS \
		and r.run.contacts == 0 and not r.run.nan and r.run.walls == 0 and r.run.shoulder == 0 and ai.recoveries == 0
	print("s1 S-bend defence AL2 %d ... %d (F512TR, a car %.0f m behind at %+.1f m, closing at %.0f m/s to %.0f m, from node %d across to %+.1f m right of the line at %.0f m/s): defences %s, defend -> defend (a new one before %.1f s back on the line) %d (0), ticks held towards the side the attacker had left %d (<= %d), the AI off its line max %.2f m (alone %.2f, <= alone + %.1f), brake ticks beyond alone's %d (0), brake max %d (alone %d), v min %.1f m/s (alone %.1f, >= alone - %.1f), %s: %s" % [
		S1_NODE, S1_END, S1_GAP, S1_LAT, S1_DV, S1_KEEP, S1_CROSS, S1_TO, S1_VLAT, r.defs, S1_REARM / 30.0,
		r.flips, r.held, S1_HELD, r.off, alone.off, S1_OFF, r.brk_over, r.brk_max, alone.brk_max, r.run.vmin, alone.run.vmin, S1_VLOSS,
		_flags(ai, r.run), "ok" if ok else "FAIL"])
	return ok

## s2 (owner's log C 2026-12-09, AL2 352 ... 364): a car comes over the AI's rear during a corner defence. F512TR from the
## grid; a car closes on the inside of the left-hander 355 until its front is S2_OVER m over the AI's rear, its lateral
## held S2_SIDE m beside the AI's line there. Expect: a defence; where it holds the AI towards the car (beyond its line)
## the gap between the sides never below DEF_ROOM - S2_ROOM; no contact. Before: held its lane under the car and steered
## into it (contacts for about 50 ticks). A missing AL2 / F512TR / TSUPRA: SKIP (printed).
func _s_rear() -> bool:
	for f: String in ["res://tracks/AL2/AL2_road.json", "res://cars/F512TR.json", "res://cars/TSUPRA.json"]:
		if not FileAccess.file_exists(f):
			print("s2 rear in a corner defence AL2: SKIP (%s missing)" % f)
			return true
	var al1 := road
	road = TrackRoad.load_json("res://tracks/AL2/AL2_road.json")
	var f512: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cars/F512TR.json"))
	var ai := _ai(0, 0.0, true, f512, AiDriver.STRENGTH_DEFAULT)
	var c := ai.car
	Opponent.grid(c, road, 0.5); ai.restart()
	while c.segment < S2_NODE: ai.tick()
	var tsupra: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cars/TSUPRA.json"))
	var hl := c.crash.half.z
	var p := Puppet.new(tsupra, road, ai.car_f() - (2.0 * hl + S2_GAP) / AiDriver.RB_NODE_LEN, -3.7, c.v_long)
	var hlp := p.car.crash.half.z
	var lat := -3.70 - c.crash.half.x - p.car.crash.half.x - S2_SIDE
	var m := hl + hlp + S2_GAP
	_start(ai, [p])
	var col := CarCollision.new(); var run := Run.new()
	var defs := 0; var was := false; var held := 0; var sg_min := INF; var pushed := 0; var my_last := road.lateral(c.segment, c.pos)
	while run.ticks < 30 * 20 and c.segment < S2_END:
		var dv := S2_DV if m > hl + hlp - S2_OVER else 0.0
		m = maxf(m - CarModel.POS_SCALE * dv / CarModel.TICK, hl + hlp - S2_OVER)
		p.v = c.v_long + dv
		_place_behind(ai, p, m)
		p.lat = lat
		var n0 := run.contacts
		_tick(ai, [p], col, run)
		var rc := ai.rc
		var my := road.lateral(c.segment, c.pos)
		if run.contacts > n0 and (my_last - my) > 0.02: pushed += 1
		my_last = my
		var dfd := rc.plan == AiRacecraft.Plan.DEFEND
		if dfd and not was: defs += 1
		was = dfd
		var line := AiRacecraft._line_at(ai, ai.car_f()) + ai.offset
		var sg := absf(my - road.lateral(p.car.segment, p.car.pos)) - c.crash.half.x - p.car.crash.half.x
		# where the defence holds the AI towards the car (beyond its line by DEF_ROOM or more) with the car over its rear
		if dfd and rc._def_s * (rc.plan_t - line) > AiRacecraft.DEF_ROOM and -_d(ai, p) < hl + hlp:
			held += 1; sg_min = minf(sg_min, sg)
		if trace and run.ticks % 3 == 0:
			print("    t %4.2f seg %4d v %4.1f brk %3d lat %+5.2f line %+5.2f sg %5.2f d %+5.2f c %d | %s" % [run.ticks / 30.0, c.segment, c.v_long, c.brake_pos, my, line, sg, _d(ai, p), run.contacts, rc.text().substr(0, 70)])
	road = al1
	var ok: bool = defs >= 1 and held > 0 and sg_min >= AiRacecraft.DEF_ROOM - S2_ROOM and run.contacts == 0 and pushed == 0 \
		and not run.nan and run.walls == 0 and run.shoulder == 0 and ai.recoveries == 0
	print("s2 rear in a corner defence AL2 %d ... %d (F512TR, a car %.0f m behind closing at %.0f m/s to %.1f m over its rear, %.2f m beside its line): defences %d, ticks held beyond the line with the car over the rear %d, the gap between the sides there min %.2f m (>= DEF_ROOM %.2f - %.2f), AI-caused contacts %d, %s: %s" % [
		S2_NODE, S2_END, S2_GAP, S2_DV, S2_OVER, S2_SIDE, defs, held, sg_min, AiRacecraft.DEF_ROOM, S2_ROOM, pushed, _flags(ai, run), "ok" if ok else "FAIL"])
	return ok

func _s1_run(f512: Dictionary, other: bool, al := {}) -> Dictionary:
	var ai := _ai(0, 0.0, true, f512, AiDriver.STRENGTH_DEFAULT)
	var c := ai.car
	Opponent.grid(c, road, 0.5); ai.restart()             # from the grid, alone, to S1_NODE (on its line, at speed)
	while c.segment < S1_NODE: ai.tick()
	var tsupra: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cars/TSUPRA.json"))
	var hl := c.crash.half.z
	var g := S1_GAP
	var p := Puppet.new(tsupra, road, ai.car_f() - (2.0 * hl + g) / AiDriver.RB_NODE_LEN, S1_LAT, c.v_long + S1_DV)
	var pups: Array = [p] if other else []
	_start(ai, pups)
	var col := CarCollision.new(); var run := Run.new()
	var at := {}; var defs: Array = []; var flips := 0; var held := 0; var off := 0.0; var brk_over := 0; var brk_max := 0
	var was := false; var ended := -1; var crossing := false
	while run.ticks < 30 * 30 and c.segment < S1_END:
		if other:
			var dv := S1_DV if g > S1_KEEP else 0.0
			p.v = c.v_long + dv
			g -= CarModel.POS_SCALE * dv / CarModel.TICK
			p.f = ai.car_f() - (2.0 * hl + g) / AiDriver.RB_NODE_LEN
			if c.segment >= S1_CROSS: crossing = true
			if crossing:
				var to := AiRacecraft._line_at(ai, p.f) + S1_TO
				p.lat = minf(p.lat + S1_VLAT * CarModel.POS_SCALE / CarModel.TICK, maxf(to, p.lat))
			var n := road.node(int(floorf(p.f)))
			p.lat = clampf(p.lat, -road.verge_l[n] + p.car.crash.half.x, road.verge_r[n] - p.car.crash.half.x)
		_tick(ai, pups, col, run)
		var rc := ai.rc
		var f := ai.car_f()
		var my := road.lateral(c.segment, c.pos)
		var line := AiRacecraft._line_at(ai, f) + ai.offset
		off = maxf(off, absf(my - line))
		brk_max = maxi(brk_max, c.brake_pos)
		if not at.has(c.segment): at[c.segment] = c.brake_pos
		if other:
			var ab := 0
			for k in [-1, 0, 1]: ab = maxi(ab, int(al.get(c.segment + k, 255)))
			if c.brake_pos > ab + S1_BRK: brk_over += 1
			var dfd := rc.plan == AiRacecraft.Plan.DEFEND
			if dfd and not was:
				defs.append("%d %+d" % [c.segment, int(rc._def_s)])
				if ended >= 0 and run.ticks - ended < S1_REARM: flips += 1
			if was and not dfd: ended = run.ticks
			# held towards the side the attacker has left: it is DEF_OFF_SIDE (0.5 m) on the other side of the AI
			if dfd and rc._def_s * (road.lateral(p.car.segment, p.car.pos) - my) < -0.5: held += 1
			was = dfd
			if trace and run.ticks % 3 == 0:
				print("    t %4.2f seg %4d v %4.1f thr %3d brk %3d lat %+5.2f line %+5.2f | p gap %5.2f lat %+5.2f | %s" % [run.ticks / 30.0, c.segment, c.v_long, c.pedal_pos, c.brake_pos, my,
					line, g, road.lateral(p.car.segment, p.car.pos), rc.text().substr(0, 60)])
	return {ai = ai, run = run, at = at, defs = defs, flips = flips, held = held, off = off, brk_over = brk_over, brk_max = brk_max}

## cf: racecraft's along-track coordinate (TrackRoad.along_f) is continuous across node crossings for a car beside the
## centre line in corners. A point stepped along the road at a constant lateral (CF_OFFS m, as a scripted car is placed:
## positions and headings interpolated between the nodes) at CF_V m/s, a whole lap of AL2 and TR1; its segment as the
## game tracks it (TrackRoad.track_segment). Per tick the error of the measured place against the stepped one (m along
## the centre line); its largest change in one tick must stay below CF_JUMP. Also printed: the same for node_f's way
## (along() against the node heading; before 2026-12-09 racecraft's gaps came from it: AL2 0.38 / 0.49 m at 3 / 6 m) and
## the speed error a gap-derived speed shows through the follow filter (FOLLOW_VF). A missing track: SKIP (printed).
func _along_cont() -> bool:
	var ok := true
	for tr: String in CF_TRACKS:
		var path := "res://tracks/%s/%s_road.json" % [tr, tr]
		if not FileAccess.file_exists(path):
			print("cf %s: SKIP (%s missing)" % [tr, path]); continue
		var r := TrackRoad.load_json(path)
		var cum := PackedFloat64Array(); cum.resize(r.count + 1)
		for i in r.count:
			cum[i + 1] = cum[i] + Vector2(r.pos[i].x, r.pos[i].z).distance_to(Vector2(r.pos[r.node(i + 1)].x, r.pos[r.node(i + 1)].z))
		var total := cum[r.count]
		var x_at := func(f: float) -> float:
			var i := int(floorf(f)); var k := posmod(i, r.count) if r.closed else clampi(i, 0, r.count - 1)
			var ln := cum[k + 1] - cum[k]
			return cum[k] + (f - floorf(f)) * ln + (total * float(floori(float(i) / r.count)) if r.closed else 0.0)
		var res := ""
		for off: float in CF_OFFS:
			var f := 0.5; var seg := -1
			var e_old := NAN; var e_new := NAN; var j_old := 0.0; var j_new := 0.0
			var sv_old := 0.0; var sv_new := 0.0; var fv_old := 0.0; var fv_new := 0.0
			var f_end := float(r.count) + 0.5 if r.closed else float(r.count - 3)
			while f < f_end:
				var i := int(floorf(f)); var u := f - floorf(f)
				var a := r.pos[r.node(i)]; var b := r.pos[r.node(i + 1)]
				var h0 := r.heading[r.node(i)]
				var h := h0 + wrapf(r.heading[r.node(i + 1)] - h0, -PI, PI) * u
				var p := Vector2(lerpf(a.x, b.x, u), lerpf(a.z, b.z, u)) + Vector2(-cos(h), sin(h)) * off
				seg = r.nearest_segment(p) if seg < 0 else r.track_segment(seg, p)
				var xt: float = x_at.call(f)
				var xo: float = x_at.call(float(seg) + r.along(seg, p) / maxf(cum[seg + 1] - cum[seg], 0.1))
				var xn: float = x_at.call(r.along_f(seg, p))
				var eo := wrapf(xo - xt, -total * 0.5, total * 0.5); var en := wrapf(xn - xt, -total * 0.5, total * 0.5)
				if not is_nan(e_old):
					j_old = maxf(j_old, absf(eo - e_old)); j_new = maxf(j_new, absf(en - e_new))
					fv_old = lerpf(fv_old, (eo - e_old) * CarModel.TICK / CarModel.POS_SCALE, AiRacecraft.FOLLOW_VF)
					fv_new = lerpf(fv_new, (en - e_new) * CarModel.TICK / CarModel.POS_SCALE, AiRacecraft.FOLLOW_VF)
					sv_old = maxf(sv_old, absf(fv_old)); sv_new = maxf(sv_new, absf(fv_new))
				e_old = eo; e_new = en
				f += CarModel.POS_SCALE * CF_V / CarModel.TICK / maxf(Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z)), 0.1)
			ok = ok and j_new < CF_JUMP
			res += " | %+.0f m: jump %.3f m (node_f %.2f), speed error %.2f m/s (node_f %.2f)" % [off, j_new, j_old, sv_new, sv_old]
		print("cf %s along_f (a whole lap at %.0f m/s, the largest per-tick jump of the along-track place, < %.2f m)%s: %s" % [
			tr, CF_V, CF_JUMP, res, "ok" if ok else "FAIL"])
	return ok
