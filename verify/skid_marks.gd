extends SceneTree
# Skid marks (skid_marks.gd, docs/GRAPHICS.md "Skid marks"): synthetic skid strips fed into SkidMarks, no physics.
# Headless checks (--check prints PASS / FAIL):
# 1. AL1 crest (nodes 1415 ... 1440, the steepest slope change): every vertex on the road surface (<= 1 cm)
#    (SkidMarks.surface_at, continuous from node row to node row), the chords between two points never more than 5 mm
#    off it (a point on each bending node row), a sane point count, the strips end exactly under the last contact
#    points, no NaN.
# 2. AL1 gravel: a strip sliding from the road (3 m right) out onto the shoulder (verge + 2.5 m): asphalt then
#    gravel ground, no snow; every point's ground is the one under it (TrackSurfaces; the look blends from there, 3b).
# 3. AL3 snow: the same on AL3: asphalt then snow.
# 3a. Per wheel (the look follows each wheel, not the game's whole-car surface): AL1, the car's centre beyond the
#    verge (CarModel.surface != 0) but its left wheels on the asphalt strip: rubber on the left wheels, gravel on the
#    right ones; the reverse (centre within the verge, the right wheels already on the shoulder strip); AL3, the car
#    straddling the edge of the snow: rubber on the left wheels, snow on the right ones.
# 3b. Transitions (the look blends with the distance after the edge, SkidMarks.PAIR): AL1 asphalt -> dirt, AL3
#    asphalt -> snow, AL1 dirt -> asphalt, AL3 snow -> asphalt (a car sliding across the edge, 4 wheels): per strip
#    crossing the edge once, the pure old look before the edge, every look weight monotone after it, the new ground's
#    pure look (and rut) from the pair's transition length on; asphalt -> snow: ruts within the cross-fade, a grimy
#    first part; dirt -> asphalt: dirt still carried halfway through the carry distance, pure rubber after it, no
#    snow; snow -> asphalt: the snow behaviour (a slush trace, never dirt, gone sooner than the dirt carry, no rut).
# 3c. A wheel oscillating along the AL1 shoulder edge (the right wheels crossing it again and again): no jump of the
#    look weights or the rut between neighbouring points beyond OSC_STEP.
# 4. Strip breaks: a jump of more than PIECE_MAX starts a new strip, a wheel in the air (AIR_GAP) marks nothing,
#    end(car) ends only that car's strips.
# 5. Ring wrap: 8 cars × 4 wheels marking for 1500 frames at 48 m/s (more than twice the capacity): the ring wraps,
#    every page in use, vertex / triangle counts within the capacity, the pages ahead fading (kill_t0), no NaN; prints
#    the time of draw + flush per frame for the 32 wheels.
# --classes: prints every track's texture classes (TrackSurfaces: texture -> rubber / dirt / snow, with the average
# colour) and the time to read each track's glb.
# Screenshot mode (windowed, with main.gd's own --shot / --seg / --stand): -- --track=AL1 --seg=300 --stand
# --shot=<png> --skidshot=asphalt|crest|snow: main.tscn loads, the script lays the strips of a car that slid through
# 2 ... 42 m ahead of the standing player car (key "shot"), main.gd saves the picture at its shot frame.
var check := false
var classes := false
var ok := true
var main: Node
var shot := ""
var done := false
const OSC_STEP := 0.3            # largest change of a look weight / the rut between neighbouring points (3c)

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--check": check = true
		if a == "--classes": classes = true
		if a.begins_with("--skidshot="): shot = a.substr(11)
	if shot != "":
		var sc: PackedScene = load(ProjectSettings.get_setting("application/run/main_scene"))
		main = sc.instantiate(); root.add_child(main)
		return
	if classes: _classes(); quit(); return
	_crest(); _shoulder("AL1", SkidMarks.KIND_GRAVEL); _shoulder("AL3", SkidMarks.KIND_SNOW)
	_per_wheel("AL1", SkidMarks.KIND_GRAVEL, "beyond"); _per_wheel("AL1", SkidMarks.KIND_GRAVEL, "inside")
	_per_wheel("AL3", SkidMarks.KIND_SNOW, "straddle")
	_transition("AL1", SkidMarks.KIND_ASPHALT, SkidMarks.KIND_GRAVEL)
	_transition("AL3", SkidMarks.KIND_ASPHALT, SkidMarks.KIND_SNOW)
	_transition("AL1", SkidMarks.KIND_GRAVEL, SkidMarks.KIND_ASPHALT)
	_transition("AL3", SkidMarks.KIND_SNOW, SkidMarks.KIND_ASPHALT)
	_oscillate()
	_breaks(); _wrap()
	if check: print("skid_marks: ", "PASS" if ok else "FAIL")
	quit()

func _expect(cond: bool, what: String) -> void:
	if not cond: ok = false
	print("  %s %s" % ["ok  " if cond else "FAIL", what])

func _marks(road: TrackRoad) -> SkidMarks:
	var m := SkidMarks.new(); root.add_child(m); m.set_road(road)
	return m

## A body transform on the road at fractional node f, `lat` m right of the node line, heading turned by `yaw`
## (a sliding car); also its segment and surface (by the centre, as CarModel).
static func body_at(road: TrackRoad, f: float, lat: float, yaw := 0.0) -> Dictionary:
	var i := floori(f); var u := f - i
	var a := road.pos[road.node(i)]; var b := road.pos[road.node(i + 1)]
	var h := lerp_angle(road.heading[road.node(i)], road.heading[road.node(i + 1)], u)
	var c := a.lerp(b, u)
	var xz := Vector2(c.x - cos(h) * lat, c.z + sin(h) * lat)
	var seg := road.node(i)
	var pl := road.plane(seg)
	var y := road.height(seg, xz)
	var n := pl.normal
	var hh := h + yaw
	var z := Vector3(sin(hh), 0, cos(hh)); z = (z - n * z.dot(n)).normalized()
	var surface := 0
	var lt := road.lateral(seg, xz)
	if lt < -road.verge_l[seg]: surface = road.surface_l[seg]
	elif lt > road.verge_r[seg]: surface = road.surface_r[seg]
	return {"t": Transform3D(Basis(n.cross(z), n, z), Vector3(xz.x, y, xz.y)), "seg": seg, "surface": surface}

## Every vertex / custom value finite.
static func finite(m: SkidMarks) -> bool:
	for p in m.pages:
		for i in p.nv:
			var v: Vector3 = p.pos[i]
			if not (is_finite(v.x) and is_finite(v.y) and is_finite(v.z)): return false
			for j in 4:
				if not is_finite(p.cus[i * 4 + j]) or not is_finite(p.tan[i * 4 + j]) or not is_finite(p.look[i * 4 + j]):
					return false
	return true

## The surface looks used by the vertices.
static func kinds(m: SkidMarks) -> Dictionary:
	var r := {}
	for p in m.pages:
		for i in p.nv: r[int(p.cus[i * 4 + 1])] = true
	return r

func _crest() -> void:
	print("crest (AL1 1415 ... 1440):")
	var road := TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	var m := _marks(road)
	var f := 1415.0; var last: Dictionary
	var seg_len := (road.pos[1428] - road.pos[1427]).length()
	while f < 1440.0:
		last = body_at(road, f, 2.0)
		m.clock += 1.0 / 60.0
		m.draw("c", last.t, null, true, true, 110.0, 110.0, last.seg)
		f += 0.8 / seg_len                    # 0.8 m per frame: 48 m/s
	m.flush()
	_expect(finite(m), "no NaN")
	# vertices on their road plane, chords between neighbouring points close to the road
	var worst := 0.0; var chord := 0.0
	var pg: SkidMarks.Page = m.pages[0]
	var seg := 1415
	for i in pg.nv:
		var v: Vector3 = pg.pos[i]
		var sf := m.surface_at(seg, v.x, v.z); seg = sf[0]
		worst = maxf(worst, absf(v.y - (sf[1] as Vector3).y))
	seg = 1415
	for t in pg.ni / 3:
		var a: Vector3 = pg.pos[pg.idx[t * 3]]; var b: Vector3 = pg.pos[pg.idx[t * 3 + 1]]
		var mid := (a + b) * 0.5
		var sf := m.surface_at(seg, mid.x, mid.z); seg = sf[0]
		chord = maxf(chord, absf(mid.y - (sf[1] as Vector3).y))
	_expect(worst <= 0.01, "vertices on the road surface (worst %.4f m)" % worst)
	_expect(chord <= 0.005, "chords hug the road (worst %.4f m)" % chord)
	var st := m.stats()
	var length := 25.0 * seg_len
	var frames := ceili(length / 0.8)
	print("    %d vertices, %d triangles over %.0f m of road (%d frames), 4 wheels" % [st.verts, st.tris, length, frames])
	# one point per frame (0.8 m > SEG_LEN), one more per node line crossed (at most 26), a start pair per strip
	_expect(st.tris >= 4 * 2 * (frames - 1) and st.tris <= 4 * 2 * (frames + 27), "segment count sane (%d ... %d)" %
			[4 * 2 * (frames - 1), 4 * 2 * (frames + 27)])
	# the head of each strip under its contact point
	var under := true
	for w in SkidMarks.wheels(null):
		var s: SkidMarks.Strip = m.live["c/" + w[0]]
		var c: Vector3 = (last.t as Transform3D) * (w[2] as Vector3)
		var hp: SkidMarks.Page = m.pages[s.page]
		var mid: Vector3 = (hp.pos[s.head] + hp.pos[s.head + 1]) * 0.5
		under = under and Vector2(mid.x, mid.z).distance_to(Vector2(c.x, c.z)) < 1e-4
	_expect(under, "strips end under the contact points")
	m.queue_free()

func _shoulder(track: String, want: int) -> void:
	print("%s shoulder:" % track)
	var road := TrackRoad.load_json("res://tracks/%s/%s_road.json" % [track, track])
	if road == null: _expect(false, "tracks/%s exported" % track); return
	var m := _marks(road)
	var start := 300.0; var seg_len := (road.pos[301] - road.pos[300]).length()
	var off := 0
	for k in 60:
		var lat := lerpf(3.0, road.verge_r[300] + 2.5, k / 59.0)
		var b := body_at(road, start + k * 0.8 / seg_len, lat, 0.3)
		if b.surface != 0: off += 1
		m.clock += 1.0 / 60.0
		m.draw("s", b.t, null, true, true, 130.0, 130.0, b.seg)
	m.flush()
	var ks := kinds(m)
	_expect(finite(m), "no NaN")
	_expect(off > 0, "the car reached the shoulder (%d of 60 frames)" % off)
	_expect(ks.has(SkidMarks.KIND_ASPHALT) and ks.has(want) and ks.size() == 2,
			"asphalt and %s look (%s)" % [["asphalt", "gravel", "snow"][want], ks.keys()])
	var bad := off_look(m, 300)
	_expect(bad == 0, "every point has the ground under it (%d off)" % bad)
	m.queue_free()

## The first lateral (m right of the node line, 2 cm steps from `from` to `to`) at fractional node f where the look
## is `want`; NAN if none.
static func edge_lat(m: SkidMarks, road: TrackRoad, f: float, from: float, to: float, want: int) -> float:
	var lat := from
	while lat < to:
		var b := body_at(road, f, lat)
		var o: Vector3 = (b.t as Transform3D).origin
		var sf := m.surface_at(b.seg, o.x, o.z)
		if m.kind_at(sf[0], sf[1], sf[4]) == want: return lat
		lat += 0.02
	return NAN

## Points (vertex pair centres) whose ground is not the one under them: none of the point and four probes 3 cm around
## it has it (a point's ground is probed at the point itself; 3 cm: slack for the probes' own surface fit).
static func off_look(m: SkidMarks, seg0: int) -> int:
	var bad := 0
	var seg := seg0
	for p in m.pages:
		for i in range(0, p.nv, 2):
			var c: Vector3 = (p.pos[i] + p.pos[i + 1]) * 0.5
			var k := int(p.cus[i * 4 + 1])
			var hit := false
			for o in [Vector3.ZERO, Vector3(0.03, 0, 0), Vector3(-0.03, 0, 0), Vector3(0, 0, 0.03), Vector3(0, 0, -0.03)]:
				var q: Vector3 = c + o
				var sf := m.surface_at(seg, q.x, q.z)
				seg = sf[0]
				if m.kind_at(sf[0], sf[1], sf[4]) == k: hit = true; break
			if not hit: bad += 1
	return bad

## The look per wheel: 30 frames along the road from node 300 (48 m/s, no yaw), the box car placed by `mode` against
## the edge where the look turns to `want` on the right: "beyond" its centre beyond the verge (the game's surface !=
## 0) and its left wheels short of the edge, "inside" its centre within the verge and its right wheels past the edge,
## "straddle" its centre on the edge. Left wheels rubber, right wheels `want`.
func _per_wheel(track: String, want: int, mode: String) -> void:
	print("%s per wheel, centre %s:" % [track, mode])
	var road := TrackRoad.load_json("res://tracks/%s/%s_road.json" % [track, track])
	if road == null: _expect(false, "tracks/%s exported" % track); return
	var m := _marks(road)
	var f := 300.0; var seg_len := (road.pos[301] - road.pos[300]).length()
	var placed := 0; var game := 0; var edges := PackedFloat32Array(); var verges := PackedFloat32Array()
	var bx := SkidMarks.BOX_X
	for k in 30:
		var vr: float = road.verge_r[road.node(floori(f))]
		var e := edge_lat(m, road, f, 0.0, vr + 4.0, want)
		f += 0.8 / seg_len
		if is_nan(e): continue
		var c := e
		if mode == "beyond": c = maxf(vr + 0.15, e - 0.6)
		elif mode == "inside": c = minf(vr - 0.15, e + 0.6)
		if c - bx > e - 0.05 or c + bx < e + 0.05: continue      # the wheels would not straddle the edge here
		var b := body_at(road, f - 0.8 / seg_len, c)
		if mode == "beyond" and b.surface != 0 or mode == "inside" and b.surface == 0: game += 1
		edges.append(e); verges.append(vr)
		m.clock += 1.0 / 60.0
		m.draw("w", b.t, null, true, true, 130.0, 130.0, b.seg)
		placed += 1
	m.flush()
	print("    edge %.2f ... %.2f m right, verge %.2f ... %.2f m" % [Array(edges).min() if edges.size() else NAN,
			Array(edges).max() if edges.size() else NAN, Array(verges).min() if verges.size() else NAN,
			Array(verges).max() if verges.size() else NAN])
	_expect(placed >= 20, "the car straddles the edge (%d of 30 frames)" % placed)
	if mode != "straddle":
		_expect(game == placed, "the game's whole-car surface is %s (%d of %d frames)" %
				["the shoulder" if mode == "beyond" else "the road", game, placed])
	var names := ["asphalt", "gravel", "snow"]
	var got := {}
	for w in ["fl", "rl", "fr", "rr"]:
		got[w] = names[(m.live["w/" + w] as SkidMarks.Strip).kind] if m.live.has("w/" + w) else "-"
	_expect(got.fl == "asphalt" and got.rl == "asphalt" and got.fr == names[want] and got.rr == names[want],
			"left wheels asphalt, right wheels %s (%s)" % [names[want], got])
	var ks := kinds(m)
	_expect(ks.size() == 2 and ks.has(SkidMarks.KIND_ASPHALT) and ks.has(want), "only asphalt and %s marks (%s)" %
			[names[want], ks.keys()])
	var bad := off_look(m, 300)
	_expect(bad == 0, "every point has the ground under it (%d off)" % bad)
	_expect(finite(m), "no NaN")
	m.queue_free()

## The strips as chains of points (a page change joined): per point {v (m along), w (look weights), r (rut), g (ground)}.
static func chains(m: SkidMarks) -> Array:
	var out := []
	for p in m.pages:
		var nxt := {}; var has_prev := {}
		for q in p.ni / 6:
			nxt[p.idx[q * 6]] = p.idx[q * 6 + 1]; has_prev[p.idx[q * 6 + 1]] = true
		for a in nxt:
			if has_prev.has(a): continue
			var ch := []
			var i: int = a
			while true:
				ch.append({"v": p.uv[i].y, "w": Vector3(p.look[i * 4], p.look[i * 4 + 1], p.look[i * 4 + 2]),
						"r": p.look[i * 4 + 3], "g": int(p.cus[i * 4 + 1]), "pos": (p.pos[i] + p.pos[i + 1]) * 0.5})
				if not nxt.has(i): break
				i = nxt[i]
			out.append(ch)
	# a strip going on in the next page starts where it ended (same place, same distance along): join
	var joined := true
	while joined:
		joined = false
		for x in out:
			var e: Dictionary = x[x.size() - 1]
			for y in out:
				if y == x: continue
				var b: Dictionary = y[0]
				if absf(b.v - e.v) < 1e-4 and (b.pos as Vector3).distance_to(e.pos) < 1e-4:
					x.append_array(y.slice(1)); out.erase(y); joined = true; break
			if joined: break
	return out

## The look weight of ground `k` in look weights `w`.
static func wk(w: Vector3, k: int) -> float:
	return w[k]

## A car sliding across the edge from ground `from` to `to` (AL1 shoulder: gravel, AL3: snow), 4 wheels: 20 frames on
## the old ground, 40 frames across, 30 frames on the new ground (0.8 m per frame along the road).
func _transition(track: String, from: int, to: int) -> void:
	var names := ["asphalt", "dirt", "snow"]
	print("%s transition %s -> %s:" % [track, names[from], names[to]])
	var road := TrackRoad.load_json("res://tracks/%s/%s_road.json" % [track, track])
	if road == null: _expect(false, "tracks/%s exported" % track); return
	var m := _marks(road)
	var seg_len := (road.pos[301] - road.pos[300]).length()
	var on_road := 3.0; var off: float = road.verge_r[300] + 2.5
	var a := on_road if from == SkidMarks.KIND_ASPHALT else off
	var b := off if from == SkidMarks.KIND_ASPHALT else on_road
	for k in 90:
		var lat := lerpf(a, b, clampf((k - 20) / 39.0, 0.0, 1.0))
		var bd := body_at(road, 300.0 + k * 0.8 / seg_len, lat, 0.15)
		m.clock += 1.0 / 60.0
		m.draw("x", bd.t, null, true, true, 130.0, 130.0, bd.seg)
	m.flush()
	_expect(finite(m), "no NaN")
	var pr: Vector3 = SkidMarks.PAIR[from][to]
	var end := maxf(pr.x, pr.z if pr.y > 0.0 else 0.0)
	var tw: Vector3 = SkidMarks.LOOK_W[to]; var fw: Vector3 = SkidMarks.LOOK_W[from]
	var tr: float = SkidMarks.LOOK_RUT[to]
	var clean := 0; var pure_before := true; var mono := true; var settled := true; var short := 0
	var probes := []                       # per clean strip: [distance after the edge, weights, rut] of every point
	for ch in chains(m):
		var e := -1; var changes := 0
		for i in range(1, ch.size()):
			if ch[i].g != ch[i - 1].g: changes += 1; e = i
		if changes != 1 or ch[0].g != from or ch[e].g != to: continue
		var ve: float = ch[e].v
		if ch[ch.size() - 1].v - ve < end + 0.5: short += 1; continue
		clean += 1
		for i in e: pure_before = pure_before and (ch[i].w as Vector3).distance_to(fw) < 1e-4
		var pts := []
		for i in range(e, ch.size()):
			var dv: float = ch[i].v - ve
			pts.append([dv, ch[i].w, ch[i].r])
			if i > e:
				for c in 3:
					var dw: float = wk(ch[i].w, c) - wk(ch[i - 1].w, c)
					if (c == to and dw < -1e-5) or (c != to and dw > 1e-5): mono = false
				var drr: float = ch[i].r - ch[i - 1].r
				if (tr > 0.5 and drr < -1e-5) or (tr < 0.5 and drr > 1e-5): mono = false
			if dv >= end + SkidMarks.BLEND_SEG:
				settled = settled and (ch[i].w as Vector3).distance_to(tw) < 1e-3 and absf(ch[i].r - tr) < 1e-3
		probes.append(pts)
	_expect(clean >= 2, "strips crossing the edge once (%d of 4, %d too short)" % [clean, short])
	_expect(pure_before, "the pure %s look before the edge" % names[from])
	_expect(mono, "look weights and rut monotone after the edge")
	_expect(settled, "the pure %s look from %.2f m after the edge on (pair %s)" % [names[to], end, pr])
	# the look at distance x after the edge (first point at or beyond it) for every clean strip
	var at := func(x: float) -> Array:
		var r := []
		for pts in probes:
			for q in pts:
				if q[0] >= x: r.append(q); break
		return r
	if from == SkidMarks.KIND_ASPHALT:
		var rut_ok := true
		for q in at.call(pr.x + SkidMarks.BLEND_SEG): rut_ok = rut_ok and q[2] > 0.999
		_expect(rut_ok, "the rut is cut within the cross-fade (%.2f m)" % pr.x)
		if to == SkidMarks.KIND_SNOW:
			var grime := true
			for q in at.call(pr.x): grime = grime and (q[1] as Vector3).x > 0.25 * pr.y
			_expect(grime, "the first snow ruts greyed by road grime (rubber share > %.3f at %.2f m)" % [0.25 * pr.y, pr.x])
	elif from == SkidMarks.KIND_GRAVEL:
		var carried := true; var no_snow := true
		for q in at.call(0.5 * pr.z): carried = carried and (q[1] as Vector3).y > 0.05
		for pts in probes:
			for q in pts: no_snow = no_snow and (q[1] as Vector3).z < 1e-6
		_expect(carried, "dirt still carried %.2f m after the edge (half the carry distance)" % (0.5 * pr.z))
		_expect(no_snow, "no snow in the dirt carry")
	else:
		var slush := true; var no_dirt := true; var flat := true
		for q in at.call(pr.x): slush = slush and (q[1] as Vector3).z > 0.5 * pr.y
		for pts in probes:
			for q in pts:
				no_dirt = no_dirt and (q[1] as Vector3).y < 1e-6
				if q[0] >= pr.x + SkidMarks.BLEND_SEG: flat = flat and q[2] < 1e-3
		var dirt_end := SkidMarks.DIRT_TO_ASPHALT.z
		_expect(slush, "a slush trace after the cross-fade (snow share > %.2f at %.2f m)" % [0.5 * pr.y, pr.x])
		_expect(no_dirt, "never dirt (not brown)")
		_expect(flat, "no rut on the asphalt after the cross-fade")
		_expect(end < dirt_end, "gone sooner than the dirt carry (%.2f < %.2f m)" % [end, dirt_end])
	m.queue_free()

## The right wheels oscillating across the AL1 shoulder edge (±0.3 m, 160 frames at 0.4 m per frame): the look and the
## rut change smoothly from point to point.
func _oscillate() -> void:
	print("AL1 oscillating along the edge:")
	var road := TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	var m := _marks(road)
	var seg_len := (road.pos[301] - road.pos[300]).length()
	var f := 300.0
	for k in 160:
		var vr: float = road.verge_r[road.node(floori(f))]
		var e := edge_lat(m, road, f, 0.0, vr + 4.0, SkidMarks.KIND_GRAVEL)
		if is_nan(e): e = vr
		var bd := body_at(road, f, e - SkidMarks.BOX_X + 0.3 * sin(k * 0.7), 0.05 * sin(k * 0.3))
		m.clock += 1.0 / 60.0
		m.draw("o", bd.t, null, true, true, 130.0, 130.0, bd.seg)
		f += 0.4 / seg_len
	m.flush()
	var flips := 0; var worst := 0.0; var worst_r := 0.0
	for ch in chains(m):
		for i in range(1, ch.size()):
			if ch[i].g != ch[i - 1].g: flips += 1
			var dw: Vector3 = (ch[i].w as Vector3) - (ch[i - 1].w as Vector3)
			worst = maxf(worst, maxf(absf(dw.x), maxf(absf(dw.y), absf(dw.z))))
			worst_r = maxf(worst_r, absf(ch[i].r - ch[i - 1].r))
	_expect(flips >= 8, "the wheels crossed the edge again and again (%d ground changes)" % flips)
	_expect(worst <= OSC_STEP and worst_r <= OSC_STEP, "no jumps between neighbouring points (weights %.3f, rut %.3f <= %.2f)"
			% [worst, worst_r, OSC_STEP])
	_expect(finite(m), "no NaN")
	m.queue_free()

## Every track's texture classes (the report for checking the classification by eye).
func _classes() -> void:
	var tracks := []
	for t in DirAccess.get_directories_at("res://tracks"):
		if FileAccess.file_exists("res://tracks/%s/%s_road.json" % [t, t]): tracks.append(t)
	for t in tracks:
		var road := TrackRoad.load_json("res://tracks/%s/%s_road.json" % [t, t])
		var t0 := Time.get_ticks_usec()
		var s := TrackSurfaces.for_road(road)
		var ms := (Time.get_ticks_usec() - t0) / 1000.0
		if s == null: print("%s: no glb" % t); continue
		print("%s (%.0f ms):" % [t, ms])
		for line in s.describe(): print("    " + line)

func _breaks() -> void:
	print("strip breaks:")
	var road := TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	var m := _marks(road)
	var b := body_at(road, 300.0, 2.0)
	m.draw("a", b.t, null, true, true, 100.0, 100.0, b.seg)
	m.draw("b", b.t, null, true, true, 100.0, 100.0, b.seg)
	var s0: SkidMarks.Strip = m.live["a/rl"]
	b = body_at(road, 303.0, 2.0)                 # about 18 m in one frame
	m.draw("a", b.t, null, true, true, 100.0, 100.0, b.seg)
	_expect(m.live["a/rl"] != s0, "a jump starts a new strip")
	var tr: Transform3D = b.t; tr.origin.y += 1.0
	m.draw("a", tr, null, true, true, 100.0, 100.0, b.seg)
	_expect(not m.live.has("a/rl"), "a wheel 1 m above the road marks nothing")
	m.draw("a", b.t, null, true, true, 100.0, 100.0, b.seg)
	m.end("a")
	_expect(not m.live.has("a/rl") and m.live.has("b/rl"), "end() ends only that car's strips")
	m.queue_free()

func _wrap() -> void:
	print("ring wrap (8 cars × 4 wheels, 1500 frames):")
	var road := TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	var m := _marks(road)
	var seg_len := (road.pos[11] - road.pos[10]).length()
	var us := 0; var worst := 0
	var wraps := 0; var prev := 0
	for fr in 1500:
		m.clock += 1.0 / 60.0
		var t0 := Time.get_ticks_usec()
		for c in 8:
			var b := body_at(road, 10.0 + c * 3.0 + fr * 0.8 / seg_len, -4.0 + c, 0.2 * sin(fr * 0.05 + c))
			m.draw("car%d" % c, b.t, null, true, true, 60.0 + 90.0 * (0.5 + 0.5 * sin(fr * 0.1)), 120.0, b.seg)
		m.flush()
		var d := Time.get_ticks_usec() - t0
		us += d; worst = maxi(worst, d)
		if m.cur < prev: wraps += 1
		prev = m.cur
	var st := m.stats()
	print("    %s, %d wraps; %.2f ms per frame on average, %.2f ms worst" % [st, wraps, us / 1500.0 / 1000.0, worst / 1000.0])
	_expect(wraps >= 2, "the ring wrapped")
	_expect(st.pages == SkidMarks.PAGES, "every page in use")
	_expect(st.verts <= SkidMarks.PAGES * SkidMarks.PAGE_VERTS, "vertices within the capacity")
	_expect(st.live == 32, "32 live strips")
	var fading := 0
	for k in range(1, SkidMarks.WRAP_AHEAD + 1):
		var p: SkidMarks.Page = m.pages[(m.cur + k) % SkidMarks.PAGES]
		if float(p.mi.get_instance_shader_parameter("kill_t0")) < 1e8: fading += 1
	_expect(fading >= 1, "the pages ahead fade out before reuse (%d of %d)" % [fading, SkidMarks.WRAP_AHEAD])
	_expect(float(m.pages[m.cur].mi.get_instance_shader_parameter("kill_t0")) > 1e8, "the current page is not fading")
	_expect(finite(m), "no NaN")
	m.queue_free()

# --- screenshot mode ---

func _process(_d: float) -> bool:
	if shot == "" or done or main == null: return false
	if int(main.get("shot_frames")) < 20: return false
	var road: TrackRoad = main.get("road")
	var car: CarModel = main.get("car")
	if road == null: print("skid_marks: no track loaded"); return true
	done = true
	var skids: SkidMarks = main.get("skids")
	var mesh: CarMesh = main.get("car_mesh")
	var seg_len := (road.pos[road.node(car.segment + 1)] - road.pos[road.node(car.segment)]).length()
	var lat0 := road.lateral(car.segment, car.pos)
	var end_f := float(car.segment) + road.along(car.segment, car.pos) / seg_len
	var frames := 70
	for k in frames + 1:                                # a car that slid through here before: 2 ... 42 m ahead
		var q := k / float(frames)
		var f := end_f + (2.0 + 40.0 * q) / seg_len
		var lat := lat0; var yaw := 0.0; var slide := 150.0
		match shot:
			"asphalt":   # a slide swinging out to the left and back
				lat = lat0 - 3.5 * sin(q * PI * 0.8); yaw = 0.3 * cos(q * PI * 0.8); slide = lerpf(150.0, 80.0, q)
			"crest":     # straight on over the crest ahead
				slide = 120.0
			"snow":      # from the road out onto the snow shoulder
				lat = lat0 + (road.verge_r[road.node(int(f))] - lat0 + 1.8) * smoothstep(0.0, 0.3, q); yaw = -0.25 * sin(q * PI)
				slide = 140.0
		var b := body_at(road, f, lat, yaw)
		skids.clock += 1.0 / 60.0
		skids.draw("shot", b.t, mesh, true, true, slide, slide, b.seg)
	print("skid_marks shot %s: %s" % [shot, skids.stats()])
	return false
