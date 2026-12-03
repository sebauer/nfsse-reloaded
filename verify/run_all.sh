#!/bin/sh
# Standard regression of the physics sandbox. Run from anywhere:  sh sandbox/verify/run_all.sh [--emu]
#   Godot checks (PASS / FAIL, exit code 1 on any FAIL): accel, full AL1 drive, wheel pose.
#   --emu (or automatically when the venv sandbox/verify/emu/out/venv exists and NFS.EXE is found):
#   the EXE comparisons scen.py, jumps.py --cases and drive_keys.py, printed for reading (no PASS / FAIL).
# Environment: GODOT (Godot 4.5 binary), NFSSE_GAME (game folder, read only), NFSSE_VERIFY_OUT, PYTHON.
HERE=$(cd "$(dirname "$0")" && pwd)
SANDBOX=$(dirname "$HERE")
GODOT=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
export NFSSE_GAME=${NFSSE_GAME:-"/Volumes/mac data/dosbox/NFSSE"}
PYTHON=${PYTHON:-$HERE/emu/out/venv/bin/python}
[ -e "$SANDBOX/cars/DVIPER.json" ] || { echo "sandbox/cars missing (export the cars first, see sandbox/README.md)"; exit 2; }
[ -e "$SANDBOX/tracks/AL1/AL1_road.json" ] || { echo "sandbox/tracks/AL1 missing (convert the track first)"; exit 2; }
# a fresh checkout has no class cache yet: CarModel / TrackRoad are unknown until the project is imported once
[ -d "$SANDBOX/.godot" ] || "$GODOT" --headless --path "$SANDBOX" --import >/dev/null 2>&1
fail=0
run() {
	script=$1; shift
	out=$("$GODOT" --headless --path "$SANDBOX" -s "res://verify/$script" -- "$@" 2>&1)
	code=$?
	printf '%s\n' "$out" | grep -v '^Godot Engine\|^$'
	[ $code -eq 0 ] && printf '%s' "$out" | grep -q ': PASS' || fail=1
}
run accel.gd --check
run full_drive.gd --check
run pose.gd --check
if [ "$1" = "--emu" ] || { [ -x "$PYTHON" ] && [ -e "$NFSSE_GAME/NFS.EXE" ]; }; then
	echo "--- EXE comparisons (largest differences; read, no PASS / FAIL)"
	cd "$HERE/emu" || exit 2
	"$PYTHON" scen.py
	"$PYTHON" jumps.py --cases
	"$PYTHON" drive_keys.py
fi
if [ $fail -eq 0 ]; then echo "ALL PASS"; else echo "FAIL"; fi
exit $fail
