## Terrain of far-apart road parts that overlaps (CL3: the two legs of the lighthouse hairpin, nodes about 1280-1355
## and 1424-1495; AL2: 1652-1680 and 1740-1772). The game never shows both: it draws only the blocks from the
## viewer's block forward (toolkit docs/EXE.md "Track rendering internals"). Reloaded sees farther, so where such
## terrain overlaps only the leg the camera is on is drawn. The toolkit's exporter (track_overlaps.py overlaps()) has
## already cut every overlapping terrain triangle along the other leg's outline: the overlapped pieces are separate
## meshes (<strip>_over<k>), and fences and props standing over the other leg's terrain are listed as a whole.
## Each listed mesh is shown only while the camera's node (main.gd cam_seg; the mirror and the look-back view use the
## same camera place) is nearer to its own node range than to every partner range (equal distance: the lower range
## wins), so at every place exactly one leg's terrain is drawn, without holes. Unlisted meshes are always shown.
## The list is gamedata/tracks/<T>/<T>_overlaps.json, made next to the glb by build_assets.py (toolkit track_glb.py
## overlaps, track_overlaps.py). Reloaded only.
class_name TrackOverlaps
extends RefCounted

var entries: Array[Dictionary] = []     # {meshes: Array[Node3D], lo, hi, partners: Array (of [lo, hi])}
var count := 0
var closed := false
var last_seg := -1

## Reads the list for the track and finds the listed meshes in the loaded model (glb node names; Godot turns '/'
## into '_'; a prop also has its second side prop_<i>_2 / submeshes prop_<i>_<name>). Without a list nothing is hidden.
func load_track(model: Node, road: TrackRoad, path: String) -> void:
	entries.clear(); last_seg = -1
	if model == null or road == null or not FileAccess.file_exists(path): return
	count = road.count; closed = road.closed
	var js: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(js) != TYPE_DICTIONARY: return
	for e: Dictionary in (js as Dictionary).get("meshes", []):
		var nm := str(e["name"]).replace("/", "_")
		var ms: Array[Node3D] = []
		var n := model.find_child(nm, true, false)
		if n is Node3D: ms.append(n as Node3D)
		if nm.begins_with("prop_"):
			for c in model.find_children(nm + "_*", "Node3D", true, false): ms.append(c as Node3D)
		if ms.is_empty(): push_warning("%s: no mesh %s" % [path, nm]); continue
		var ps := []
		for p: Array in e["partners"]: ps.append([int(p[0]), int(p[1])])
		entries.append({"meshes": ms, "lo": int(e["nodes"][0]), "hi": int(e["nodes"][1]), "partners": ps})

## Node distance from seg to rows lo ... hi (circuits wrap).
func distance(seg: int, lo: int, hi: int) -> int:
	if closed:
		if posmod(seg - lo, count) <= hi - lo: return 0
	elif seg >= lo and seg <= hi: return 0
	var d := mini(absi(seg - lo), absi(seg - hi))
	return mini(d, count - d) if closed else d

## Is a listed mesh with rows lo ... hi and these partner ranges shown for a camera on node seg?
func shown(seg: int, lo: int, hi: int, partners: Array) -> bool:
	var own := distance(seg, lo, hi)
	for p: Array in partners:
		var d := distance(seg, p[0], p[1])
		if d < own or (d == own and p[0] < lo): return false
	return true

## Shows or hides the listed meshes for a camera on node `seg` (call after the camera has moved).
func update(seg: int) -> void:
	if entries.is_empty() or seg == last_seg: return
	last_seg = seg
	for e: Dictionary in entries:
		var on := shown(seg, e["lo"], e["hi"], e["partners"])
		for m: Node3D in e["meshes"]: m.visible = on

## Number of listed meshes that are visible now (verify scripts).
func visible_count() -> int:
	var n := 0
	for e: Dictionary in entries:
		if (e["meshes"][0] as Node3D).visible: n += 1
	return n
