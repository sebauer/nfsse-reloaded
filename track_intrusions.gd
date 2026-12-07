## Terrain strips that lie over the road of far-away nodes (CL3: strip 0 of chunks 324-336 and 362-365, the two
## legs of the hairpin around nodes 1309-1332 and 1432-1481 reach over each other's road, up to 8.5 m above it).
## The game never shows such a pair together: it draws only the blocks from the viewer's block forward (28 blocks,
## toolkit docs/EXE.md "Track rendering internals"). Reloaded sees farther, so it shows each listed strip only while
## the camera's node (main.gd cam_seg; the mirror and the look-back view use the same camera place) is within the
## strip's `window` nodes of its own chunk (rows 4 chunk ... 4 chunk + 4; circuits wrap). The list is
## tracks/<T>/<T>_intrusions.json, made next to the glb by build_assets.py (toolkit track_glb.py intrusions;
## the window is half the node distance to the nearest road the strip covers). Reloaded only.
class_name TrackIntrusions
extends RefCounted

var strips: Array[Dictionary] = []      # {meshes: Array[Node3D], lo, hi, window}
var count := 0
var closed := false
var last_seg := -1

## Reads the list for the track and finds the strip meshes in the loaded model (glb node names
## terrain_chunk_<chunk>_<strip>_<material>, Godot turns '/' into '_'). Without a list nothing is hidden.
func load_track(model: Node, road: TrackRoad, path: String) -> void:
	strips.clear(); last_seg = -1
	if model == null or road == null or not FileAccess.file_exists(path): return
	count = road.count; closed = road.closed
	var js: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(js) != TYPE_DICTIONARY: return
	for e: Dictionary in (js as Dictionary).get("strips", []):
		var c := int(e["chunk"])
		var pattern := "terrain_chunk_%d_%d_*" % [c, int(e["strip"])]
		var ms: Array[Node3D] = []
		for n in model.find_children(pattern, "Node3D", true, false): ms.append(n as Node3D)
		if ms.is_empty(): push_warning("%s: no mesh %s" % [path, pattern]); continue
		strips.append({"meshes": ms, "lo": 4 * c, "hi": 4 * c + 4, "window": int(e["window"])})

## Node distance from seg to rows lo ... hi.
func distance(seg: int, lo: int, hi: int) -> int:
	if seg >= lo and seg <= hi: return 0
	var d := mini(absi(seg - lo), absi(seg - hi))
	return mini(d, count - d) if closed else d

## Shows or hides the listed strips for a camera on node `seg` (call after the camera has moved).
func update(seg: int) -> void:
	if strips.is_empty() or seg == last_seg: return
	last_seg = seg
	for s: Dictionary in strips:
		var on: bool = distance(seg, s["lo"], s["hi"]) <= int(s["window"])
		for m: Node3D in s["meshes"]: m.visible = on

## Number of listed strips that are visible now (verify scripts).
func visible_count() -> int:
	var n := 0
	for s: Dictionary in strips:
		if (s["meshes"][0] as Node3D).visible: n += 1
	return n
