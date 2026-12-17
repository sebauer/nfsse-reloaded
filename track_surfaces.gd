## What is VISIBLY under a point of the track, for the skid marks' look (skid_marks.gd, docs/GRAPHICS.md "Skid marks"):
## the terrain strip of the TRI under the point (toolkit docs/FORMATS.md "Terrain chunks": per chunk of 4 nodes 10
## strips from the left edge to the right edge, each with its own texture) and that texture's class: rubber (asphalt,
## concrete, pavement and every other hard or dark surface), dirt (brown / green ground: gravel, grass, sand) or snow.
## The game's own surface value (CarModel.surface, the whole car beyond the verge) stays with the physics, the tyre
## sound and the rumble; this is only the look, per wheel.
##
## Read once per track from the glb (its meshes terrain_chunk_<c>_<s>_background/<texture>, also the cut pieces
## <...>_over<k> of track_overlaps: their triangles and material) and cached for the session. Lookup: the strips of the
## chunk of the wheel's own segment (so the other leg of an overlapping hairpin, CL3 / AL2, is never found), from the
## inside out (shared edges belong to the inner strip), a bounding box first, then the strip's triangles in plan, and
## the strip's height there within HEIGHT_TOL of the wheel (a tunnel roof, strip 0 in the tunnel node modes, lies over
## the road); not found in that chunk: the neighbouring chunk nearer to the segment. No per-frame texture reads.
## Classification: the average colour of the texture's opaque pixels (classify) and OVERRIDES for the few the rule gets
## wrong. Reloaded only.
class_name TrackSurfaces
extends RefCounted

const RUBBER := 0                # = SkidMarks.KIND_ASPHALT
const DIRT := 1                  # = SkidMarks.KIND_GRAVEL
const SNOW := 2                  # = SkidMarks.KIND_SNOW
const CLEAR := 3                 # a fully transparent texture: nothing visible there, the caller's fallback decides
const NO_STRIP := 255
const CLASS_NAMES := ["rubber", "dirt", "snow", "clear"]
const STRIP_ORDER := [4, 5, 3, 6, 2, 7, 1, 8, 0, 9]   # inside out: 4 / 5 the strips either side of the node line
const HEIGHT_TOL := 2.0          # m, how far the strip's surface may be above or below the wheel's point
# --- classification of the average colour (sRGB, HSV; knobs) ---
const DARK_V := 0.13             # darker than this: rubber (tunnels, shadowed walls; hue and saturation are noise)
const SNOW_V := 0.5              # snow: at least this bright ...
const SNOW_S_MIN := 0.045        # ... with a slight tint (snow textures carry blue / green shadows; concrete, paint
const SNOW_S_MAX := 0.16         #     and start lines are neutral grey) but not more ...
const WARM_HUE := Vector2(15.0, 60.0)   # ... and not a warm tint (degrees: sandstone, cream walls)
const DIRT_S := 0.30             # dirt: more saturated than this ...
const DIRT_HUE := Vector2(15.0, 160.0)  # ... with a hue from orange over yellow to green (degrees)
## Textures the rule gets wrong: track -> {texture (material without "background/") -> class}.
const OVERRIDES := {
	"AL2": {"5/A000": RUBBER, "5/C000": RUBBER, "12/A000": RUBBER, "12/B000": RUBBER, "12/C000": RUBBER},  # bridge truss
	"AL22": {"12/A000": RUBBER, "12/B000": RUBBER, "12/C000": RUBBER},                                       # bridge truss
	"CY1": {"14/C000": RUBBER},                     # light stone wall (warm, bright)
	"CY2": {"12/A000": RUBBER, "16/B000": RUBBER},  # tunnel wall with yellow stripes; light concrete barrier
	"CY3": {"4/A000": RUBBER},                      # concrete wall with an orange stripe (saturation at the limit)
	"TR3": {"0/03C0": RUBBER},                      # grey rock face (bright, slightly green)
	"TR4": {"0/03A0": RUBBER, "0/03B0": RUBBER,     # the road and its shoulder under orange street light
		"0/06A0": RUBBER, "0/06B0": RUBBER, "0/06C0": RUBBER, "0/09A0": RUBBER, "0/09B0": RUBBER, "0/09C0": RUBBER},
	"TR6": {"0/04A0": RUBBER, "0/04B0": RUBBER},    # wooden planks (a boardwalk across the road)
	"TR7": {"0/05A0": RUBBER},                      # rusty metal grate
}

static var _cache := {}          # track name -> TrackSurfaces (or null: no glb)

var track := ""
var closed := false
var chunks := 0
var tris: Array[PackedVector3Array] = []   # per chunk × 10 + strip: 3 corners per triangle (Reloaded axes)
var boxes := PackedFloat32Array()          # per chunk × 10 + strip: min x, min z, max x, max z
var kinds := PackedByteArray()             # per chunk × 10 + strip: class, NO_STRIP where the glb has none
var classes := {}                          # texture -> class
var averages := {}                         # texture -> average colour (alpha 0: no opaque pixel)

## The surfaces of `road`'s track (null: no road or no glb). Cached: the first call per track reads the glb.
static func for_road(road: TrackRoad) -> TrackSurfaces:
	if road == null: return null
	var k := road.track_name.to_upper()
	if not _cache.has(k): _cache[k] = load_glb("res://tracks/%s/%s.glb" % [road.track_name, road.track_name], road)
	return _cache[k]

## Reads the terrain strips and classifies their textures. The glb's node rotation and the model's +90 degrees about y
## (main.gd) are applied, so the triangles are in Reloaded axes.
static func load_glb(path: String, road: TrackRoad) -> TrackSurfaces:
	if not FileAccess.file_exists(path): return null
	var d := FileAccess.get_file_as_bytes(path)
	if d.size() < 28 or d.decode_u32(0) != 0x46546C67: return null       # 'glTF'
	var jl := d.decode_u32(12)
	var js: Variant = JSON.parse_string(d.slice(20, 20 + jl).get_string_from_utf8())
	if typeof(js) != TYPE_DICTIONARY: return null
	var j: Dictionary = js
	var bin := 20 + jl + 8
	var t := TrackSurfaces.new()
	t.track = road.track_name.to_upper(); t.closed = road.closed
	t.chunks = (road.count + 3) >> 2
	t.tris.resize(t.chunks * 10); t.boxes.resize(t.chunks * 40); t.kinds.resize(t.chunks * 10); t.kinds.fill(NO_STRIP)
	for i in t.chunks * 10: t.boxes[i * 4] = INF; t.boxes[i * 4 + 1] = INF; t.boxes[i * 4 + 2] = -INF; t.boxes[i * 4 + 3] = -INF
	var nodes: Array = j.get("nodes", []); var meshes: Array = j.get("meshes", []); var mats: Array = j.get("materials", [])
	var accs: Array = j.get("accessors", []); var views: Array = j.get("bufferViews", [])
	var re := RegEx.create_from_string("^terrain_chunk_(\\d+)_(\\d)_")
	var model := Basis(Vector3.UP, PI / 2.0)
	var mat_class := {}                       # material index -> class
	for nd: Dictionary in nodes:
		var m := re.search(str(nd.get("name", "")))
		if m == null or not nd.has("mesh"): continue
		var c := int(m.get_string(1)); var s := int(m.get_string(2))
		if c >= t.chunks: continue
		var i := c * 10 + s
		var q: Array = nd.get("rotation", [0, 0, 0, 1]); var tr: Array = nd.get("translation", [0, 0, 0])
		var xf := Transform3D(model, Vector3.ZERO) * Transform3D(Basis(Quaternion(q[0], q[1], q[2], q[3])),
				Vector3(tr[0], tr[1], tr[2]))
		for pr: Dictionary in (meshes[int(nd["mesh"])] as Dictionary).get("primitives", []):
			var mi := int(pr.get("material", -1))
			if not mat_class.has(mi): mat_class[mi] = t._classify_material(d, bin, j, mi)
			var k: int = mat_class[mi]
			# a strip and its cut pieces share the texture; a strip without class takes the first piece's
			if t.kinds[i] == NO_STRIP: t.kinds[i] = k
			var pos := _positions(d, bin, accs[int(pr["attributes"]["POSITION"])], views, xf)
			var idx := _indices(d, bin, accs[int(pr["indices"])], views) if pr.has("indices") else PackedInt32Array(range(pos.size()))
			var out := t.tris[i]
			for v in idx:
				var p := pos[v]
				out.append(p)
				t.boxes[i * 4] = minf(t.boxes[i * 4], p.x); t.boxes[i * 4 + 1] = minf(t.boxes[i * 4 + 1], p.z)
				t.boxes[i * 4 + 2] = maxf(t.boxes[i * 4 + 2], p.x); t.boxes[i * 4 + 3] = maxf(t.boxes[i * 4 + 3], p.z)
			t.tris[i] = out
	return t

static func _positions(d: PackedByteArray, bin: int, acc: Dictionary, views: Array, xf: Transform3D) -> PackedVector3Array:
	var bv: Dictionary = views[int(acc["bufferView"])]
	var o := bin + int(bv.get("byteOffset", 0)) + int(acc.get("byteOffset", 0))
	var stride := int(bv.get("byteStride", 12))
	var r := PackedVector3Array(); r.resize(int(acc["count"]))
	for k in r.size():
		var b := o + k * stride
		r[k] = xf * Vector3(d.decode_float(b), d.decode_float(b + 4), d.decode_float(b + 8))
	return r

static func _indices(d: PackedByteArray, bin: int, acc: Dictionary, views: Array) -> PackedInt32Array:
	var bv: Dictionary = views[int(acc["bufferView"])]
	var o := bin + int(bv.get("byteOffset", 0)) + int(acc.get("byteOffset", 0))
	var ct := int(acc["componentType"])
	var r := PackedInt32Array(); r.resize(int(acc["count"]))
	for k in r.size():
		match ct:
			5121: r[k] = d[o + k]
			5123: r[k] = d.decode_u16(o + k * 2)
			_: r[k] = d.decode_u32(o + k * 4)
	return r

## The class of glb material `mi` (its base colour texture's average colour, OVERRIDES first); records it by texture.
func _classify_material(d: PackedByteArray, bin: int, j: Dictionary, mi: int) -> int:
	if mi < 0: return CLEAR
	var mat: Dictionary = j["materials"][mi]
	var name := str(mat.get("name", "")).trim_prefix("background/")
	var avg := Color(0, 0, 0, 0)
	var tex: Variant = (mat.get("pbrMetallicRoughness", {}) as Dictionary).get("baseColorTexture")
	if tex != null:
		var img_i := int(j["textures"][int(tex["index"])]["source"])
		var bv: Dictionary = j["bufferViews"][int(j["images"][img_i]["bufferView"])]
		var o := bin + int(bv.get("byteOffset", 0))
		var img := Image.new()
		if img.load_png_from_buffer(d.slice(o, o + int(bv["byteLength"]))) == OK: avg = average(img)
	var k := classify(avg)
	var ov: Dictionary = OVERRIDES.get(track, {})
	if ov.has(name): k = ov[name]
	classes[name] = k; averages[name] = avg
	return k

## Average colour of an image's opaque pixels (alpha > 0.5), sRGB; alpha = share of opaque pixels (0: none).
## At most about 4096 samples (a regular grid).
static func average(img: Image) -> Color:
	if img.is_compressed(): img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width(); var h := img.get_height()
	var step := maxi(1, int(sqrt(w * h / 4096.0)))
	var data := img.get_data()
	var r := 0.0; var g := 0.0; var b := 0.0; var n := 0; var all := 0
	for y in range(0, h, step):
		for x in range(0, w, step):
			var o := (y * w + x) * 4
			all += 1
			if data[o + 3] <= 127: continue
			r += data[o]; g += data[o + 1]; b += data[o + 2]; n += 1
	if n == 0: return Color(0, 0, 0, 0)
	return Color(r / n / 255.0, g / n / 255.0, b / n / 255.0, float(n) / all)

## The class of an average colour (see the knobs above).
static func classify(c: Color) -> int:
	if c.a <= 0.0: return CLEAR
	var hue := c.h * 360.0
	if c.v < DARK_V: return RUBBER
	if c.v >= SNOW_V and c.s >= SNOW_S_MIN and c.s <= SNOW_S_MAX and not (hue >= WARM_HUE.x and hue <= WARM_HUE.y):
		return SNOW
	if c.s > DIRT_S and hue >= DIRT_HUE.x and hue <= DIRT_HUE.y: return DIRT
	return RUBBER

## The class of the strip under point `p` (Reloaded axes, on the road surface) on segment `seg`: RUBBER / DIRT / SNOW,
## CLEAR (a transparent texture) or -1 (no strip there: beyond the terrain, or a strip the game does not draw).
func kind_at(seg: int, p: Vector3) -> int:
	return lookup(seg, p)

## As kind_at, and where a strip is found (result >= 0) its surface under `p`: hit_y (height), hit_n (the triangle's
## normal, upwards) and hit_strip (0 ... 9, from the left edge). One search for the look and the ground of a mark.
var hit_y := 0.0
var hit_n := Vector3.UP
var hit_strip := -1
func lookup(seg: int, p: Vector3) -> int:
	var c0 := posmod(seg, chunks * 4) >> 2 if closed else clampi(seg, 0, chunks * 4 - 1) >> 2
	var k := _in_chunk(c0, p)
	if k >= 0: return k
	var c1 := c0 - 1 if posmod(seg, 4) < 2 else c0 + 1
	if closed: c1 = posmod(c1, chunks)
	if c1 < 0 or c1 >= chunks: return -1
	return _in_chunk(c1, p)

func _in_chunk(c: int, p: Vector3) -> int:
	for s: int in STRIP_ORDER:
		var i := c * 10 + s
		if kinds[i] == NO_STRIP: continue
		if p.x < boxes[i * 4] or p.z < boxes[i * 4 + 1] or p.x > boxes[i * 4 + 2] or p.z > boxes[i * 4 + 3]: continue
		var t := tris[i]
		for j in range(0, t.size(), 3):
			var a := t[j]; var b := t[j + 1]; var e := t[j + 2]
			var den := (b.z - e.z) * (a.x - e.x) + (e.x - b.x) * (a.z - e.z)
			if absf(den) < 1e-9: continue
			var w1 := ((b.z - e.z) * (p.x - e.x) + (e.x - b.x) * (p.z - e.z)) / den
			var w2 := ((e.z - a.z) * (p.x - e.x) + (a.x - e.x) * (p.z - e.z)) / den
			var w3 := 1.0 - w1 - w2
			if w1 < -1e-6 or w2 < -1e-6 or w3 < -1e-6: continue
			var y := w1 * a.y + w2 * b.y + w3 * e.y
			if absf(y - p.y) <= HEIGHT_TOL:
				hit_y = y; hit_strip = s
				hit_n = (b - a).cross(e - a).normalized()
				if hit_n.y < 0.0: hit_n = -hit_n
				return kinds[i]
	return -1

## The strips that are the road itself (Reloaded, the road gloss: TrackMaterial ROAD_*, docs/LIGHTING.md 1.11.8): per
## chunk × 10 + strip 1 = road, 0 = not. A strip is road where its centre lies between the node's verges (TrackRoad
## verge_l / verge_r, ROAD_MARGIN wider), on the road plane (within ROAD_HEIGHT_TOL: not a tunnel roof, strip 0 in the
## tunnel node modes) and parallel to it (|normal · the road plane's normal| ≥ ROAD_MIN_NY: not a wall; TR4's steep
## hills tilt the road itself 35°). On every track the strips 4 and 5 (A6-A0-A1)
## are the road, the wider two-lane sides add strip 3 or 6 (TR3), the lane splits strip 3 in places (AL1, CL1, CY2);
## the shoulders, verges, walls and the terrain beyond stay matte. Computed once per track (cached).
const ROAD_MARGIN := 0.5          # m beyond the verge the strip's centre may lie
const ROAD_HEIGHT_TOL := 1.0      # m between the strip's centre and the road plane
const ROAD_MIN_NY := 0.9
var _road_strips := PackedByteArray()
func road_strips(road: TrackRoad) -> PackedByteArray:
	if not _road_strips.is_empty(): return _road_strips
	_road_strips.resize(chunks * 10)
	for c in chunks:
		for s in 10:
			var t := tris[c * 10 + s]
			if t.is_empty(): continue
			var cen := Vector3(); var n := Vector3()
			for k in range(0, t.size(), 3):
				cen += t[k] + t[k + 1] + t[k + 2]
				n += (t[k + 1] - t[k]).cross(t[k + 2] - t[k])
			cen /= t.size()
			var p := Vector2(cen.x, cen.z)
			var seg := road.track_segment(c * 4, p)
			var i := road.node(seg)
			var lat := road.lateral(seg, p)
			var on := lat > -road.verge_l[i] - ROAD_MARGIN and lat < road.verge_r[i] + ROAD_MARGIN \
				and absf(cen.y - road.height(seg, p)) < ROAD_HEIGHT_TOL and absf(n.normalized().dot(road.plane(seg).normal)) >= ROAD_MIN_NY
			_road_strips[c * 10 + s] = 1 if on else 0
	return _road_strips

## "texture -> class" lines of this track, sorted (verify/skid_marks.gd --classes).
func describe() -> PackedStringArray:
	var r := PackedStringArray()
	var ks := classes.keys(); ks.sort_custom(func(x, y): return str(x).naturalnocasecmp_to(str(y)) < 0)
	for k in ks:
		var c: Color = averages[k]
		r.append("%s -> %s (avg %.2f %.2f %.2f%s)" % [k, CLASS_NAMES[classes[k]], c.r, c.g, c.b,
				", override" if (OVERRIDES.get(track, {}) as Dictionary).has(k) else ""])
	return r
