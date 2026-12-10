#!/bin/sh
# Standard regression of NFSSE Reloaded. Run from anywhere:  sh verify/run_all.sh [--emu]
#   Godot checks (PASS / FAIL, exit code 1 on any FAIL): accel, full AL1 drive, wheel pose, ends of the open roads
#   (race simulation on: the game's take-over; off, the default: reset to the start past either end), race start
#   (race simulation on: countdown, shift keys ignored until the green light, lights; off: drives at once),
#   horizon (every track with a horizon picture sets the sky, picture placed across the horizon line),
#   car material maps (materials/<CAR>.json valid and complete for every exported car, "Car materials" switch),
#   chase camera between ticks (no 30 Hz jitter, look back rigid in the car frame),
#   crash camera (crash: mode 13 and back through 10, view key refused meanwhile; a clean AL1 drive never switches),
#   tunnel sound fade (Reloaded only, needs tracks AL3 and TR6: off = the game's hard switch, on = ramps; the tunnel reverb's wet level),
#   animated props (every track with <T>_anim.json from toolkit/nfsse/fam.py anim: frames loaded, frame by the clock),
#   AI driver (ai_drive.gd: AL1 to the stop past the finish and one lap of TR1, crest checks on AL1 / AL2; no NaN, few wall ticks, no recovery),
#   start grid and AI start (ai_start.gd: grid places against the EXE's table; 8 cars on AL1 / CY1 / TR1 / TR3 with the countdown: wheel straight at green, few reversals, launch time, no walls),
#   its lazy line (ai_line.gd: the Viper from the grid on AL1 / CY1 holds its lane until the window before the first node that needs the line, on the line there, no time lost against the start without it),
#   its rubber band (rubber_band.gd: a scripted player 300 m ahead / behind / standing on AL1 and TR1: gap shrinks, neutral; AI Diablo vs RX-7 both ways on AL1),
#   car-to-car collisions (car_collision.gd: a hard off-centre rear hit spins, centred not, side by side smooth, head-on crashes, airborne no contact;
#   steering drivers on AL1: a light rear bump only unsettles both cars, side by side leaning on each other stays calm, a push on the rear quarter turns the AI round;
#   the owner's logged AL2 hit (7 m/s into the AI's rear corner in a corner, rebuilt from the states) only unsettles the AI, held or driving),
#   AI racecraft (ai_racecraft.gd: scripted cars on AL1: pass on a straight and into a corner, follow two cars abreast,
#   no steering into a car alongside, the horn behind the player only, defend on / off, around a car braking to a stop
#   or standing, another gap when a car moves into the pass lane late (straight, before a corner), Opponent.prepare's
#   wiring of the player's car into rc.others, squeezed slowly against the verge: holds the edge with light contacts,
#   a fast cut-in beside: lifts / brakes; a close attacker closing fast: defended only while its nose stays behind,
#   a pulled-out attacker closing at 1 ... 8 m/s: the move starts early enough (the trigger's reach grows with it),
#   a road blocked by standing cars (v): through a tight gap on the tarmac (0.3 m of overlap in total), else over the
#   gravel, else pushing and recovered beyond them 3 s after the push stalled (on behind cars that yield), backing up when it stands nose to tail behind them, no
#   escalation behind cars that merely drive slower or on the grid before the green light, a hop during a pass keeps
#   the plan, the squeeze's lift keeps the profile's braking, standing before oncoming cars arrive, under the rubber
#   band no pass it could not complete at its capped speed and a curve limit not below the boosted profile, the gaps'
#   along-track coordinate continuous across node crossings beside the centre line (AL2 / TR1 laps, cf),
#   tucking in behind a car alongside only just before a corner (tk), never at a start (CY1) or on a straight (ts);
#   0 contacts except the light squeeze, never on the shoulder, no NaN),
#   AI gravel exit (ai_gravel.gd: the AI put onto the AL1 shoulder at 80 / 150 / 220 km/h on a straight and before a
#   corner: back on the road within 1 s, no spin, no walls, no recovery),
#   AI spin and turn-around (ai_spin.gd: standing turned round on the AL1 straight, in a narrow place, with a car
#   arriving (waits); a yaw kick at 20 / 35 m/s; a crash onto its roof (the crash mode ends it as the player's); driving
#   the wrong way: facing the road again within 15 s, on the tarmac, no walls, no contact, no recovery),
#   race setup popup (race_setup.gd, on the test ground and on AL1: Duel creates the opponent, strength / rubber band
#   changes keep it, Time trial removes it, Cancel Race ends the race simulation),
#   opponent sound (opponent_sound.gd: every racer's bank loads, engine crossfade, squeal; the crash
#   sounds' slots from hand-set flags, the one-shot pool, OPPONENT_SQUEAL_DB, the horn; on AL1 the opponent's and the
#   player's 3D voices run on their buses and main.gd's camera is the listener with Doppler tracking),
#   sound logic (sound_logic.gd: the per-tick targets of the game's sound logic on an AL1 drive, TR6 / TR7 sweeps and an
#   opponent against verify/sound_logic_ref.txt, recorded from the old mixer port),
#   sound mixer (sound_mixer.gd: bus layout, a group at 0 % muted, 50 / 200 % = -6 / +6 dB, cabin low-pass, tunnel reverb
#   on AL1, the panel's group sliders and Reset, --vol-ambient=50).
#   ai_drive / ai_start / ai_line FAIL (with a "SKIP ... (missing ...)" line) when a track or car they need is not exported.
#   --emu (or automatically when the venv verify/emu/out/venv exists and NFS.EXE is found):
#   the EXE comparisons scen.py, jumps.py --cases, drive_keys.py, gearbox.py, nitro.py, aids.py and crash.py,
#   printed for reading (no PASS / FAIL),
#   and start_lights.py (start lights, shift keys and clock format of the EXE against race_start.gd's values; prints PASS / FAIL),
#   prop_anim.py (frame choice of the animated props in the EXE against the rule main.gd uses; prints PASS / FAIL),
#   crash_cam.py (the crash camera's attitude check 0x14de8 against crash_camera.gd; prints PASS / FAIL).
# Environment: NFSSE_GAME (required: game folder, read only), GODOT (Godot 4.7 binary), NFSSE_VERIFY_OUT, PYTHON.
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(dirname "$HERE")
GODOT=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
[ -n "$NFSSE_GAME" ] || { echo "error: set NFSSE_GAME to your NFS SE game folder (read only)" >&2; exit 2; }
export NFSSE_GAME
PYTHON=${PYTHON:-$HERE/emu/out/venv/bin/python}
[ -e "$ROOT/cars/DVIPER.json" ] || { echo "cars missing (export the cars first, see README.md)"; exit 2; }
[ -e "$ROOT/tracks/AL1/AL1_road.json" ] || { echo "tracks/AL1 missing (convert the track first)"; exit 2; }
# a fresh checkout has no class cache yet: CarModel / TrackRoad are unknown until the project is imported once
[ -d "$ROOT/.godot" ] || "$GODOT" --headless --path "$ROOT" --import >/dev/null 2>&1
fail=0
run() {
	script=$1; shift
	out=$("$GODOT" --headless --path "$ROOT" -s "res://verify/$script" -- "$@" 2>&1)
	code=$?
	printf '%s\n' "$out" | grep -v '^Godot Engine\|^$'
	[ $code -eq 0 ] && printf '%s' "$out" | grep -q ': PASS' || fail=1
}
run accel.gd --check
run full_drive.gd --check
run pose.gd --check
run race_end.gd --check
run race_start.gd --check
run horizon.gd --check
run car_materials.gd --check
run camera_jitter.gd --check
run crash_camera.gd --check
[ -e "$ROOT/tracks/TR1/TR1_road.json" ] && run tunnel_light.gd --track=TR1 --check
[ -e "$ROOT/tracks/AL3/AL3_road.json" ] && [ -e "$ROOT/tracks/TR6/TR6_road.json" ] && run tunnel_fade.gd --check
ls "$ROOT"/tracks/*/*_anim.json >/dev/null 2>&1 && run prop_anim.gd --check
run ai_drive.gd --check
run ai_start.gd --check
run ai_line.gd --check
run rubber_band.gd --check
run car_collision.gd --check
run ai_racecraft.gd --check
run ai_gravel.gd --check
run ai_spin.gd --check
run race_setup.gd
run race_setup.gd --track=AL1
run opponent_sound.gd --track=AL1 --opponent=DVIPER --cam=0
[ -e "$ROOT/tracks/TR6/TR6_road.json" ] && [ -e "$ROOT/tracks/TR7/TR7_road.json" ] && run sound_logic.gd
run sound_mixer.gd --vol-ambient=50
if [ "$1" = "--emu" ] || { [ -x "$PYTHON" ] && [ -e "$NFSSE_GAME/NFS.EXE" ]; }; then
	echo "--- EXE comparisons (largest differences; read, no PASS / FAIL)"
	cd "$HERE/emu" || exit 2
	"$PYTHON" scen.py
	"$PYTHON" jumps.py --cases
	"$PYTHON" drive_keys.py
	"$PYTHON" gearbox.py
	"$PYTHON" nitro.py
	"$PYTHON" aids.py
	"$PYTHON" crash.py
	"$PYTHON" start_lights.py | tail -1
	"$PYTHON" prop_anim.py | tail -1
	"$PYTHON" crash_cam.py | tail -1
fi
if [ $fail -eq 0 ]; then echo "ALL PASS"; else echo "FAIL"; fi
exit $fail
