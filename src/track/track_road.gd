## The "virtual road" of a TRI track file: what the game's car physics reads from its segment table
## [0x57430] (36 bytes per node, see toolkit/docs/FORMATS.md "TRI track files" and toolkit/docs/EXE.md "Car physics").
## Loaded from the JSON written by `python3 toolkit/nfsse/tri.py export`.
##
## Axes. The JSON holds raw TRI coordinates (x right, y up, z forward: left-handed). Reloaded uses
## x = -TRI x, the same y and z. That is the axis of the game's own velocity (car +0x54 is positive to
## the left; the position update subtracts it from the position, 0x4127c), it is what CarModel already
## uses (heading 0 = +z, positive = left) and it makes the frame right-handed for Godot. Angles follow:
## Reloaded heading = -TRI orientation. Use tri_pos() for values to compare with the game.
class_name TrackRoad
extends RefCounted

var track_name := ""
var closed := false
var count := 0
var pos := PackedVector3Array()      # node positions (Reloaded axes)
var heading := PackedFloat32Array()  # road direction at the node, radians, 0 = +z, positive = left
var slope := PackedFloat32Array()    # radians, positive = uphill (node +0x14)
var right := PackedVector3Array()    # unit vector to the right side, tilted with the bank (node +0x1c)
var verge_l := PackedFloat32Array()  # distance from the node to the road edge (node +0, +1)
var verge_r := PackedFloat32Array()
var barrier_l := PackedFloat32Array()  # distance to the invisible wall (node +2, +3)
var barrier_r := PackedFloat32Array()
var surface_l := PackedInt32Array()  # shoulder surface index (node +6, high / low nibble)
var surface_r := PackedInt32Array()
var fence_l := PackedInt32Array()    # wall type (node +5, high / low nibble)
var fence_r := PackedInt32Array()
var mode := PackedInt32Array()       # node +7
var lanes_l := PackedInt32Array()    # node +4 high nibble: lanes left of the centre line
var lanes_r := PackedInt32Array()    # node +4 low nibble: lanes right of it
# Roadside objects (TRI 'SJBO', list [0x5bb94]); index = the converter's glb node prop_<index>
var prop_node := PackedInt32Array()
var prop_type := PackedInt32Array()      # 1 = 3D model, 4 = bitmap, 6 = two-sided bitmap
var prop_rotation := PackedInt32Array()  # 1/256 circle, relative to the node orientation
var prop_pos := PackedVector3Array()     # Reloaded axes: node position + offset (world axes in the TRI)
var prop_size := PackedVector2Array()    # bitmap width, height in metres (0 for models)
var props_at := {}                       # node -> PackedInt32Array of prop indices, in list order
var knocked := PackedByteArray()         # per prop: 0 = standing, else hit ([0xa5d8], 2 bytes per prop)
var ai_tab: RefCounted = null             # AiDriver.RoadTab: what the AI needs of the nodes, computed once (AiDriver.road_tab)

static func load_json(path: String) -> TrackRoad:
	if not FileAccess.file_exists(path): return null
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY: return null
	var d: Dictionary = data
	var t := TrackRoad.new()
	t.track_name = str(d.get("_name", ""))
	t.closed = bool(d.get("closed", false))
	t.count = int(d.get("count", 0))
	var x: Array = d.x; var y: Array = d.y; var z: Array = d.z
	var rx: Array = d.right_x; var ry: Array = d.right_y; var rz: Array = d.right_z
	var hd: Array = d.heading; var sl: Array = d.slope
	for i in t.count:
		t.pos.append(Vector3(-float(x[i]), float(y[i]), float(z[i])))
		t.right.append(Vector3(-float(rx[i]), float(ry[i]), float(rz[i])).normalized())
		t.heading.append(-float(hd[i]))
		t.slope.append(float(sl[i]))
	t.verge_l = PackedFloat32Array(d.verge_l); t.verge_r = PackedFloat32Array(d.verge_r)
	t.barrier_l = PackedFloat32Array(d.barrier_l); t.barrier_r = PackedFloat32Array(d.barrier_r)
	t.surface_l = PackedInt32Array(d.surface_l); t.surface_r = PackedInt32Array(d.surface_r)
	t.fence_l = PackedInt32Array(d.fence_l); t.fence_r = PackedInt32Array(d.fence_r)
	t.mode = PackedInt32Array(d.mode)
	if d.has("lanes_l"):
		t.lanes_l = PackedInt32Array(d.lanes_l); t.lanes_r = PackedInt32Array(d.lanes_r)
	else:
		t.lanes_l.resize(t.count); t.lanes_r.resize(t.count)
	if d.has("prop_node"):
		var pn: Array = d.prop_node; var px: Array = d.prop_x; var py: Array = d.prop_y; var pz: Array = d.prop_z
		var pw: Array = d.prop_width; var ph: Array = d.prop_height
		t.prop_type = PackedInt32Array(d.prop_type); t.prop_rotation = PackedInt32Array(d.prop_rotation)
		for i in pn.size():
			var n := int(pn[i])
			t.prop_node.append(n)
			var np := t.pos[clampi(n, 0, t.count - 1)]
			t.prop_pos.append(np + Vector3(-float(px[i]), float(py[i]), float(pz[i])))
			t.prop_size.append(Vector2(float(pw[i]), float(ph[i])))
			if not t.props_at.has(n): t.props_at[n] = PackedInt32Array()
			var l: PackedInt32Array = t.props_at[n]
			l.append(i); t.props_at[n] = l
		t.knocked.resize(pn.size())
	return t

## Node index for a segment number: wraps on closed tracks ([0x5bb88] mask), clamps on open roads.
func node(i: int) -> int:
	if closed: return posmod(i, count)
	return clampi(i, 0, count - 1)

## Reloaded (x, z) to the game's position values (TRI x, z).
static func tri_pos(p: Vector2) -> Vector2:
	return Vector2(-p.x, p.y)

## A Reloaded point or vector in TRI coordinates (x negated).
static func tri3(p: Vector3) -> Vector3:
	return Vector3(-p.x, p.y, p.z)

func _mid_dist2(i: int, p: Vector2) -> float:
	var a := pos[node(i)]; var b := pos[node(i + 1)]
	return Vector2((a.x + b.x) * 0.5, (a.z + b.z) * 0.5).distance_squared_to(p)

## The game's segment tracking (0x4f534): move to the next segment while the midpoint of its two
## nodes is closer than the midpoint of the current one, else back while the previous one is closer.
func track_segment(seg: int, p: Vector2) -> int:
	for _guard in count:
		var d0 := _mid_dist2(seg, p)
		if (closed or seg < count - 2) and _mid_dist2(seg + 1, p) < d0:
			seg += 1
		elif (seg > 0 or closed) and _mid_dist2(seg - 1, p) < d0:
			seg -= 1
		else:
			break
	return posmod(seg, count) if closed else seg

## Segment nearest to a point, searching all of them (start and reset only).
func nearest_segment(p: Vector2) -> int:
	var best := 0; var bd := INF
	for i in (count if closed else count - 1):
		var d := _mid_dist2(i, p)
		if d < bd: bd = d; best = i
	return best

## Offset of a point from the node of segment `seg`, across the road; positive = right (0x40230).
func lateral(seg: int, p: Vector2) -> float:
	var n := pos[node(seg)]; var h := heading[node(seg)]
	# right of the road direction (sin h, cos h) is (-cos h, sin h) in Reloaded axes
	return (p.x - n.x) * -cos(h) + (p.y - n.z) * sin(h)

## Distance along the road from the node of segment `seg`.
func along(seg: int, p: Vector2) -> float:
	var n := pos[node(seg)]; var h := heading[node(seg)]
	return (p.x - n.x) * sin(h) + (p.y - n.z) * cos(h)

## Continuous fractional node of point p (Reloaded x, z), searched from segment `seg`: segment i + u where the road's
## normal, interpolated between the normals of nodes i and i + 1 (the node headings), through the point
## lerp(node i, node i + 1, u) passes through p. Why: along() / AiDriver.node_f measure against the node's own heading,
## which is piecewise constant, so a car beside the centre line jumps at every node crossing in a corner (lateral x the
## heading step: AL2 up to 0.38 m at 3 m, 0.49 m at 6 m; TR1 0.21 m); here both sides of a node agree. Only racecraft's
## along-track distances between cars use it (AiTactics._see); node_f stays for everything else (steering,
## profile, rubber band). Unwrapped around seg (seg - 1 ... seg + 2 at most); open roads clamped to -0.5 ... 1.5 at the ends.
func along_f(seg: int, p: Vector2) -> float:
	var i := seg; var u := 0.0; var last := 0
	for _k in 4:
		var a := pos[node(i)]; var b := pos[node(i + 1)]
		var h0 := heading[node(i)]; var h1 := heading[node(i + 1)]
		var n0 := Vector2(-cos(h0), sin(h0)); var dn := Vector2(-cos(h1), sin(h1)) - n0
		var w := p - Vector2(a.x, a.z); var e := Vector2(b.x - a.x, b.z - a.z)
		# cross(w - u e, n0 + u dn) = 0: qa u^2 + qb u + qc = 0, the root near the straight one (-qc / qb)
		var qa := -e.cross(dn); var qb := w.cross(dn) - e.cross(n0); var qc := w.cross(n0)
		u = -qc / qb if absf(qb) > 1e-9 else 0.0
		var disc := qb * qb - 4.0 * qa * qc
		if absf(qa) > 1e-9 and disc >= 0.0:
			var q := -0.5 * (qb + signf(qb) * sqrt(disc))
			if absf(q) > 1e-9: u = qc / q
		var step := -1 if u < 0.0 and (closed or i > 0) else (1 if u > 1.0 and (closed or i < count - 2) else 0)
		if step == 0 or step == -last: break
		i += step; last = step
	return float(i) + clampf(u, -0.5, 1.5)

## Road plane of a segment as the game builds it (0x38548): through the node A, B = A + right vector
## and the next node C. Returns the plane; its normal points up.
func plane(seg: int) -> Plane:
	var a := pos[node(seg)]; var c := pos[node(seg + 1)]
	var b := a + right[node(seg)]
	var n := (c - a).cross(b - a)
	if n.length_squared() < 1e-9: return Plane(Vector3.UP, a.y)
	n = n.normalized()
	if n.y < 0.0: n = -n
	return Plane(n, n.dot(a))

## Height of the road plane of segment `seg` under a point.
func height(seg: int, p: Vector2) -> float:
	var pl := plane(seg)
	return (pl.d - pl.normal.x * p.x - pl.normal.z * p.y) / pl.normal.y

## Is the straight line from a to b (Reloaded axes, y up; a near segment sa, b near sb) clear of the road and of the
## solid things beside it? Checked where the line passes each node between the two (no ray cast: about 6 m apart):
## not under the road surface there (a crest, a dip; beyond the invisible wall the ground is taken as level with the
## road at the wall), and not beyond the invisible wall on a side whose wall is hard (node +5 wall type 0: rock, a
## tunnel's side, concrete). A fence or guard rail (the other wall types) and open ground do not hide anything.
func sight_clear(sa: int, a: Vector3, sb: int, b: Vector3) -> bool:
	var dn := sb - sa
	@warning_ignore("integer_division")
	if closed: dn = posmod(dn + count / 2, count) - count / 2
	if dn < 0: return sight_clear(sb, b, sa, a)
	if _sight_sin.size() != count: _sight_tab()
	# (the components as 64-bit variables, the tables in locals: this loop runs some 1000 times per tick with a full field)
	var ax := a.x; var ay := a.y; var az := a.z
	var ab := b - a
	var bx := ab.x; var by := ab.y; var bz := ab.z
	var ps := pos; var ss := _sight_sin; var cs := _sight_cos; var bl := barrier_l; var br := barrier_r
	for i in range(sa + 1, sa + dn + 1):
		var n := node(i) if i >= count or i < 0 else i
		var p0 := ps[n]
		var sh := ss[n]; var ch := cs[n]
		var den := bx * sh + bz * ch                        # the line's advance along the road here
		if den < 1e-3: continue
		var t := ((p0.x - ax) * sh + (p0.z - az) * ch) / den
		if t <= 0.0 or t >= 1.0: continue
		var lat := (ax + bx * t - p0.x) * -ch + (az + bz * t - p0.z) * sh
		if lat < -bl[n]:
			if fence_l[n] == 0: return false
			lat = -bl[n]
		elif lat > br[n]:
			if fence_r[n] == 0: return false
			lat = br[n]
		if ay + by * t < p0.y + lat * right[n].y / _sight_flat[n]: return false
	return true

# sight_clear's values per node, computed at its first call (the road data does not change after the load): sine and
# cosine of the heading, the horizontal length of the right vector (at least 0.1)
var _sight_sin := PackedFloat64Array()
var _sight_cos := PackedFloat64Array()
var _sight_flat := PackedFloat64Array()

func _sight_tab() -> void:
	_sight_sin.resize(count); _sight_cos.resize(count); _sight_flat.resize(count)
	for n in count:
		var h := heading[n]; var r := right[n]
		_sight_sin[n] = sin(h); _sight_cos[n] = cos(h)
		_sight_flat[n] = maxf(sqrt(r.x * r.x + r.z * r.z), 0.1)

## Heading difference between this node and the next, radians, wrapped.
func heading_step(seg: int) -> float:
	return wrapf(heading[node(seg + 1)] - heading[node(seg)], -PI, PI)

func slope_step(seg: int) -> float:
	return slope[node(seg + 1)] - slope[node(seg)]

## Start position: on node `seg`, `offset` metres to the right of it.
func start(seg: int, offset := 0.0) -> Dictionary:
	var n := pos[node(seg)]; var h := heading[node(seg)]
	return {"pos": Vector2(n.x - cos(h) * offset, n.z + sin(h) * offset), "heading": h, "segment": seg}

# --- start grid (toolkit docs/EXE.md "Start grid": 0x370c0 slots, 0x7c938 human, 0x7c7e8 racer) ---
const GRID_PLAYER_SLOT := 7        # Head To Head and the first single race: the player starts last
const GRID_OPPONENT_SLOT := 6

## Grid node of slot g: 32 - 4 x floor(g / 2) with at most 2 racers (side by side), else 32 - 2 g (staggered).
static func grid_node(slot: int, racers := 2) -> int:
	@warning_ignore("integer_division")
	return 32 - 4 * (slot / 2) if racers <= 2 else 32 - 2 * slot

## Lane width of the grid: the whole metres of node 10's right verge over its right lanes (table 0x7d15c).
func grid_lane_width() -> float:
	var i := node(10)
	return floorf(verge_r[i]) / maxi(lanes_r[i], 1)

## Lateral place of slot g at node n (m right of the node line): (g mod 2) x w - w / 2, - w more for even slots where
## node n has 2 left lanes and 1 right lane (TR3), + w where node 0 has no left lanes (CY: the racers' 0x7c7e8; the
## human's 0x7c938 ignores it but sets world x = b, and CY's node line lies w left of x = 0, so the same place results).
## Open roads: the EXE's human ignores the node's own x as well (up to 0.66 m at node 20, not reproduced).
func grid_lateral(slot: int, n: int) -> float:
	var w := grid_lane_width()
	var b := (slot % 2) * w - w * 0.5
	n = node(n)
	if slot % 2 == 0 and lanes_l[n] == 2 and lanes_r[n] == 1: b -= w
	if lanes_l[node(0)] == 0: b += w
	return b
