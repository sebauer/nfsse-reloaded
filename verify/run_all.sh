#!/bin/sh
# Standard regression of NFSSE Reloaded. Run from anywhere:  sh verify/run_all.sh [--emu]
#   Godot checks (PASS / FAIL, exit code 1 on any FAIL): accel, full AL1 drive, wheel pose, ends of the open roads
#   (race simulation on: the game's take-over; off, the default: reset to the start past either end), race start
#   (race simulation on: countdown, shift keys ignored until the green light, lights; off: drives at once),
#   horizon (every track with a horizon picture sets the sky, picture placed across the horizon line),
#   car material maps (data/materials/<CAR>.json valid and complete for every exported car, "Car materials" switch),
#   light in the shade (car_shade.gd: the factor on the car's fill light, its ends, tunnels; the measured table needs a renderer),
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
#   AI tactics (ai_tactics.gd: closed-loop passes on CY1 / AL1 / AL2 against scripted cars: must get by, no crash, no
#   recovery, no NaN; the exploit scenarios' numbers (lean, weave, beside, brake, glue, push) reported, not judged; the
#   CPU per decision),
#   AI gravel exit (ai_gravel.gd: the AI put onto the AL1 shoulder at 80 / 150 / 220 km/h on a straight and before a
#   corner: back on the road within 1 s, no spin, no walls, no recovery),
#   AI spin and turn-around (ai_spin.gd: standing turned round on the AL1 straight, in a narrow place, with a car
#   arriving (waits); a yaw kick at 20 / 35 m/s; a crash onto its roof (the crash mode ends it as the player's); driving
#   the wrong way: facing the road again within 15 s, on the tarmac, no walls, no contact, no recovery),
#   race setup popup (race_setup.gd, on the test ground and on AL1: Duel creates the opponent, strength / rubber band
#   changes keep it, Time trial removes it, Cancel Race ends the race simulation; a stepped Single race load: nothing ticks before all 7 are loaded),
#   opponent sound (opponent_sound.gd: every racer's bank loads, engine crossfade, squeal; the crash
#   sounds' slots from hand-set flags, the one-shot pool, OPPONENT_SQUEAL_DB, the horn; on AL1 the opponent's and the
#   player's 3D voices run on their buses and main.gd's camera is the listener with Doppler tracking),
#   sound logic (sound_logic.gd: the per-tick targets of the game's sound logic on an AL1 drive, TR6 / TR7 sweeps and an
#   opponent against verify/sound_logic_ref.txt, recorded from the old mixer port),
#   sound mixer (sound_mixer.gd: bus layout, a group at 0 % muted, 50 / 200 % = -6 / +6 dB, closed cabin, tunnel reverb
#   on AL1, the panel's group sliders and Reset, --vol-ambient=50, the cabin per view),
#   pause (pause.gd: the P key in a race on AL1 against one opponent: clock, ticks and drive log stand, every voice held
#   and the SFX bus muted, particles stand; the resume ticks at the frame time's rate, no catch-up),
#   road traffic (traffic.gd: AL1 / CY1 flow with an AI-driven player: no NaN, no overlap, nothing appears or vanishes in
#   view, lane changes and overtakes; a pass on the oncoming lane of a 1 + 1 road; cars stop behind a standing car and a
#   wreck without contact, honk and go round; the time per tick with dense traffic),
#   racers in traffic (ai_traffic.gd: one AI on AL1 against scripted traffic, ten scenes: one car to go round, gaps
#   between two cars, the finish: no braking, no time lost, no contact where one car is gone round, parked off the tarmac).
#   snap_prev (snap_prev.gd: after a teleport of the player or an opponent every prev_* field equals its current one,
#   no hanging wheels across the tick), shift latch (shift_latch.gd: a shift key tap between two ticks reaches the car
#   once, not during the countdown), stick dead zone (pad_deadzone.gd: a resting stick does not take the steering from
#   the keys), car values (car_values.gd: unusable car data rejected, the tick guard resets a non-finite car).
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
[ -e "$ROOT/gamedata/cars/DVIPER.json" ] || { echo "gamedata/cars missing (export the cars first, see README.md)"; exit 2; }
[ -e "$ROOT/gamedata/tracks/AL1/AL1_road.json" ] || { echo "gamedata/tracks/AL1 missing (convert the track first)"; exit 2; }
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
run pedals.gd --check
run rumble.gd --check
run full_drive.gd --check
run pose.gd --check
run race_end.gd --check
run race_start.gd --check
run horizon.gd --check
run car_materials.gd --check
run car_shade.gd --track=AL1 --nopanel
run material_editor.gd --check
run camera_jitter.gd --check
run crash_camera.gd --check
[ -e "$ROOT/gamedata/tracks/TR1/TR1_road.json" ] && run tunnel_light.gd --track=TR1 --check
[ -e "$ROOT/gamedata/tracks/AL3/AL3_road.json" ] && [ -e "$ROOT/gamedata/tracks/TR6/TR6_road.json" ] && run tunnel_fade.gd --check
ls "$ROOT"/gamedata/tracks/*/*_anim.json >/dev/null 2>&1 && run prop_anim.gd --check
run ai_drive.gd --check
run ai_start.gd --check
run ai_line.gd --check
run rubber_band.gd --check
run car_collision.gd --check
run ai_tactics.gd --check
run ai_gravel.gd --check
run ai_spin.gd --check
run race_setup.gd
run race_setup.gd --track=AL1
run opponent_sound.gd --track=AL1 --opponent=DVIPER --cam=0
[ -e "$ROOT/gamedata/tracks/TR6/TR6_road.json" ] && [ -e "$ROOT/gamedata/tracks/TR7/TR7_road.json" ] && run sound_logic.gd
run sound_mixer.gd --vol-ambient=50
run pause.gd --track=AL1 --opponent=DVIPER --race
[ -e "$ROOT/gamedata/tracks/CY1/CY1_road.json" ] && run traffic.gd --check
run ai_traffic.gd --check
run snap_prev.gd --track=AL1 --opponent=DVIPER
run shift_latch.gd
run pad_deadzone.gd
run car_values.gd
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
