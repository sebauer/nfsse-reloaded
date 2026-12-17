## Reloaded only: the reflection table of a track (tracks/<T>/<T>_reflect.json, made by tools/track_reflect.py, step
## "reflect" of build_assets.py): per TRI node how far the nearest real surface (terrain, fence, roadside model or
## bitmap; from the drawn glb, not the TRI's invisible walls) is to the left and right of the centre line at ear height,
## how high it stands and how high a ceiling is above the road. Read only; for the engine-echo reflections of the sound
## and the F3 overlay line. Format and how it is built: docs/SOUND.md "Reflections: geometry table".
class_name TrackReflect
extends RefCounted

const FORMAT := "nfsse-reloaded-reflect/1"
const KIND_NAMES: Array[String] = ["-", "terrain", "fence", "model", "bitmap"]

var track_name := ""
var count := 0
var closed := false
var max_side := 40.0
var max_up := 50.0
var left_d := PackedFloat32Array()    # m from the centre line, -1 = nothing within max_side
var left_h := PackedFloat32Array()    # wall height above the road (lower bound), m; 0 = none
var left_k := PackedByteArray()       # kind: KIND_NAMES
var left_a := PackedFloat32Array()    # angle of the hit surface to the road plane, degrees (90 = upright)
var right_d := PackedFloat32Array()
var right_h := PackedFloat32Array()
var right_k := PackedByteArray()
var right_a := PackedFloat32Array()
var up_d := PackedFloat32Array()      # ceiling height above the road, m, -1 = none within max_up
var up_k := PackedByteArray()

## The table of track `t` under `dir` (main.gd TRACK_DIR), null when it is missing or of another format.
static func load_track(dir: String, t: String) -> TrackReflect:
	var path := "%s/%s/%s_reflect.json" % [dir, t, t]
	if not FileAccess.file_exists(path): return null
	var js: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(js) != TYPE_DICTIONARY or str((js as Dictionary).get("format", "")) != FORMAT:
		push_warning("%s: not a %s table" % [path, FORMAT]); return null
	var d: Dictionary = js
	var r := TrackReflect.new()
	r.track_name = str(d.get("track", t)); r.count = int(d.count); r.closed = bool(d.get("closed", false))
	r.max_side = float(d.get("max_side", 40.0)); r.max_up = float(d.get("max_up", 50.0))
	var l: Dictionary = d.left; var g: Dictionary = d.right; var u: Dictionary = d.up
	r.left_d = PackedFloat32Array(l.d); r.left_h = PackedFloat32Array(l.h); r.left_k = PackedByteArray(l.k)
	r.right_d = PackedFloat32Array(g.d); r.right_h = PackedFloat32Array(g.h); r.right_k = PackedByteArray(g.k)
	r.up_d = PackedFloat32Array(u.d); r.up_k = PackedByteArray(u.k)
	r.left_a = PackedFloat32Array(l.get("a", [])); r.right_a = PackedFloat32Array(g.get("a", []))
	if r.left_a.size() != r.count: r.left_a.resize(r.count); r.left_a.fill(90.0)
	if r.right_a.size() != r.count: r.right_a.resize(r.count); r.right_a.fill(90.0)
	if r.left_d.size() != r.count or r.up_d.size() != r.count:
		push_warning("%s: %d nodes, arrays of %d" % [path, r.count, r.left_d.size()]); return null
	return r

func _node(i: int) -> int:
	return posmod(i, count) if closed else clampi(i, 0, count - 1)

## Value between nodes i and i + 1 at fraction u: interpolated when both have one, else the nearer node's (-1 = none).
static func _mix(a: float, b: float, u: float) -> float:
	if a >= 0.0 and b >= 0.0: return lerpf(a, b, u)
	return a if u < 0.5 else b

## The surfaces around a place on the road: `f` = fractional node (TrackRoad.along_f, or segment + fraction),
## `lat` = metres right of the centre line (car.road_offset). Distances are from that place across the road
## (-1 = none): {left, right, up (ceiling height above the road), left_h, right_h (wall heights), left_k, right_k,
## up_k (kinds of the nearer node, KIND_NAMES), left_a, right_a (the surfaces' angles to the road plane, degrees,
## interpolated like the heights; 90 = upright)}.
func at(f: float, lat := 0.0) -> Dictionary:
	var i := floori(f); var u := clampf(f - i, 0.0, 1.0)
	var a := _node(i); var b := _node(i + 1)
	var n := a if u < 0.5 else b
	var l := _mix(left_d[a], left_d[b], u); var r := _mix(right_d[a], right_d[b], u)
	return {
		"left": maxf(l + lat, 0.0) if l >= 0.0 else -1.0,
		"right": maxf(r - lat, 0.0) if r >= 0.0 else -1.0,
		"up": _mix(up_d[a], up_d[b], u),
		"left_h": _mix(left_h[a] if left_d[a] >= 0.0 else -1.0, left_h[b] if left_d[b] >= 0.0 else -1.0, u),
		"right_h": _mix(right_h[a] if right_d[a] >= 0.0 else -1.0, right_h[b] if right_d[b] >= 0.0 else -1.0, u),
		"left_a": _mix(left_a[a] if left_d[a] >= 0.0 else -1.0, left_a[b] if left_d[b] >= 0.0 else -1.0, u),
		"right_a": _mix(right_a[a] if right_d[a] >= 0.0 else -1.0, right_a[b] if right_d[b] >= 0.0 else -1.0, u),
		"left_k": left_k[n], "right_k": right_k[n], "up_k": up_k[n],
	}

## One line for the F3 overlay: "Walls L x.x m / R x.x m / up x.x m" ("-" = none), then heights and kinds.
static func text(s: Dictionary) -> String:
	var m := func(v: float) -> String: return "%.1f m" % v if v >= 0.0 else "-"
	return "Walls L %s / R %s / up %s   high L %s R %s   %s | %s | %s" % [
		m.call(s.left), m.call(s.right), m.call(s.up), m.call(s.left_h), m.call(s.right_h),
		KIND_NAMES[s.left_k], KIND_NAMES[s.right_k], KIND_NAMES[s.up_k]]
