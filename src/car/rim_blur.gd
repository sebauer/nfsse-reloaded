## The blurred rims of fast wheels on the own car models (CarGlb; docs/GRAPHICS.md "Own car models (GLB)"): what a rim looks like
## averaged over a turn, as a lathe mesh (a surface of revolution) that does not turn. It is worked out once per wheel shape when
## the car is loaded: the wheel's surfaces are drawn into a small picture seen from outside along the axle, and every ring of it
## gives the rim's coverage (the share of the circle where it is what one sees), mean colour, height and normal. CarMesh.update
## cross-fades with the tyres' blur (FADE). Where the rim goes all round (hub, lip: coverage above SOLID) the lathe mesh is opaque,
## between the spokes it is blended. While both are drawn the rim is blended too (its triangles from the outside inwards, so that only the
## outermost layer shows): over hub and lip it fades out by f on the opaque lathe mesh, so nothing gets see-through; between the spokes the
## lathe mesh fades in over it by f and the rim fades out by g = 1 - (1 - f) / (1 - f c), c = the ring's coverage, which keeps the wheel's
## mean brightness. No screen pattern: FSR 2 keeps one as visible dots. `--rimblur=off`: the rims stay sharp.
## Not blended everywhere: a blended surface takes the SDFGI light of the opaque one behind it from the screen's buffers (gi_mode DISABLED,
## sdfgi.gd; DYNAMIC has no such light at all: a tunnel's rims were black), and hub and lip showed the brake disc's edges and the barrel.
class_name RimBlur
extends RefCounted

const PIXELS := 208                # the picture's width and height; it spans the rim's diameter
const RINGS := 64
const SEGMENTS := 48               # of the lathe mesh
const BANDS := 16                  # the picture is drawn in this many bands of rows, on the worker threads
## A dark surface (`opening`) this close (m) below the rim's mean height is a pocket in it (around the wheel nuts), not the barrel
## behind it: it does not go around the whole circle, so it is averaged with the rim, or it would flicker through the coverage.
const POCKET := 0.03
## Over which part of the wheels' blur (CarMesh.WHEEL_BLUR_*) the lathe mesh replaces the rim.
const FADE := Vector2(0.0, 0.9)
const SOLID := 0.97
const BARREL := 4                  # strips of the barrel's wall (_barrel)

enum Kind { RIM, OPENING, TYRE, DISC }

static var on := not "--rimblur=off" in OS.get_cmdline_user_args()
static var _shapes := {}           # wheel mesh -> [the mesh without the rim, the rim, the rim to fade (_outside_first), the lathe mesh's blended part, its opaque part, the rings' coverage, the rim's radius]
static var _profiles := {}         # car -> [[shape, rings, barrel], ...]

## The wheel mesh `mesh` (at `xf` from the wheel's centre, `sx` = the outer side) in parts, see _shapes; [] without a rim.
## `kind_of`: a material's Kind; `wall`: the normal's share along the axle over which a surface counts as open (CarGlb.LACQUER_WALL).
static func shape(car: String, mesh: Mesh, xf: Transform3D, sx: float, kind_of: Callable, wall: Vector2) -> Array:
	if _shapes.has(mesh): return _shapes[mesh]
	var t0 := Time.get_ticks_usec()
	var surf: Array[Dictionary] = []
	var rest := ArrayMesh.new(); var rim := ArrayMesh.new(); var fading := ArrayMesh.new()
	var out := Transform3D(Basis.from_scale(Vector3(sx, 1, 1)), Vector3.ZERO) * xf       # x = the height towards the outside
	for i in mesh.get_surface_count():
		var src := mesh.surface_get_material(i); var arr := mesh.surface_get_arrays(i)
		var v: PackedVector3Array = out * (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array)
		surf.append({"kind": kind_of.call(src), "src": src, "arr": arr, "v": v, "n": Transform3D(out.basis, Vector3.ZERO) * (arr[Mesh.ARRAY_NORMAL] as PackedVector3Array),
			"uv": arr[Mesh.ARRAY_TEX_UV] if arr[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array(),
			"idx": arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(v.size()))})
	if not surf.any(func(s: Dictionary) -> bool: return s.kind == Kind.RIM):
		_shapes[mesh] = []; return []
	var t1 := Time.get_ticks_usec()
	var turned := _rings_of(car, surf, wall)
	var rows: Array[Dictionary] = turned[1]
	var t2 := Time.get_ticks_usec()
	for s in surf:
		var to := rim if s.kind == Kind.RIM else rest
		to.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, s.arr)
		to.surface_set_material(to.get_surface_count() - 1, s.src)
		if to == rim:
			var arr: Array = (s.arr as Array).duplicate(); arr[Mesh.ARRAY_INDEX] = _outside_first(s)
			fading.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			fading.surface_set_material(fading.get_surface_count() - 1, s.src)
	var cover := PackedFloat32Array()
	for q in rows: cover.append(q.cover)
	_shapes[mesh] = [rest, rim, fading, _lathe(rows, [], surf, sx, false), _lathe(rows, turned[2], surf, sx, true), cover, _radius(surf)]
	if "--rimblurlog" in OS.get_cmdline_user_args():
		print("rim blur: %s %s: read %.1f ms, rings %.1f ms, meshes %.1f ms" % [car, mesh.resource_name, (t1 - t0) / 1000.0,
				(t2 - t1) / 1000.0, (Time.get_ticks_usec() - t2) / 1000.0])
	return _shapes[mesh]

## The barrel's wall behind the lip: it looks at the axle, so the picture along the axle does not show it, but at a slant one sees it between
## the spokes, and right through the wheel without it where no dark surface lies behind. As a ring's BARREL + 1 points from its depth up to
## the lip, like _merge's rings; [] when the rim's walls there do not make a whole one.
static func _barrel(surf: Array[Dictionary], rows: Array[Dictionary], radius: float, lut: PackedFloat32Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var k := RINGS - 1
	while k > 0 and rows[k - 1].cover > SOLID: k -= 1          # the first ring of the lip
	var r0 := float(k) / RINGS * radius - 0.003; var top: float = rows[k].h
	var got: Array[Array] = []                                 # [height, radius, area, colour, surface]
	var low := top; var area := 0.0; var rad := 0.0
	for si in surf.size():
		var s := surf[si]
		if s.kind != Kind.RIM: continue
		var v: PackedVector3Array = s.v; var n: PackedVector3Array = s.n; var idx: PackedInt32Array = s.idx
		for t in range(0, idx.size(), 3):
			var i0 := idx[t]; var i1 := idx[t + 1]; var i2 := idx[t + 2]
			var c := (v[i0] + v[i1] + v[i2]) / 3.0
			if c.x > top: continue
			var r := Vector2(c.y, c.z).length()
			var m := n[i0] + n[i1] + n[i2]
			if r < r0 or m.y * c.y + m.z * c.z > -1.8 * r: continue
			var a := 0.5 * (v[i1] - v[i0]).cross(v[i2] - v[i0]).length()
			got.append([c.x, r, a, _texel(s, (s.uv[i0] + s.uv[i1] + s.uv[i2]) / 3.0, lut) * s.col if s.size.x > 0 else s.col, si])
			low = minf(low, minf(v[i0].x, minf(v[i1].x, v[i2].x))); area += a; rad += a * r
	if area <= 0.0 or top - low < 0.005 or area < 0.6 * TAU * rad / area * (top - low): return out
	for q in BARREL + 1:
		var h := lerpf(low, top, float(q) / BARREL); var col := Vector3.ZERO; var w := 0.0; var r := 0.0; var of: int = got[0][4]
		for g in got:
			var x: float = g[2] * maxf(1.0 - absf(g[0] - h) * BARREL / (top - low), 0.001)
			col += x * (g[3] as Vector3); w += x; r += x * float(g[1])
		out.append({"r": r / w, "h": h, "top": h, "low": h, "cover": 1.0, "open": 0.0, "nrm": Vector3(0, -1, 0), "spread": 0.0, "col": col / w, "surf": of})
	# on into the dark surface behind it, or one sees the road through the slit between them
	var deep := out[0].duplicate(); deep.h -= 0.06; deep.top = deep.h; deep.low = deep.h; out.push_front(deep)
	return out

## The shade texture's texel (linear) at the uv of a surface prepared by _rings_of.
static func _texel(s: Dictionary, uv: Vector2, lut: PackedFloat32Array) -> Vector3:
	var sz: Vector2i = s.size
	var o := 3 * (clampi(int(fposmod(uv.y * s.uvx.y + s.uvx.w, 1.0) * sz.y), 0, sz.y - 1) * sz.x
			+ clampi(int(fposmod(uv.x * s.uvx.x + s.uvx.z, 1.0) * sz.x), 0, sz.x - 1))
	return Vector3(lut[s.tex[o]], lut[s.tex[o + 1]], lut[s.tex[o + 2]])

## A surface's triangles in the order of their height, the outermost first (in steps of a 64th of the surface's range).
static func _outside_first(s: Dictionary) -> PackedInt32Array:
	var idx: PackedInt32Array = s.idx; var v: PackedVector3Array = s.v
	var lo := INF; var hi := -INF
	for p in v: lo = minf(lo, p.x); hi = maxf(hi, p.x)
	var bins: Array[PackedInt32Array] = []; bins.resize(64)
	for t in range(0, idx.size(), 3):
		var h := (v[idx[t]].x + v[idx[t + 1]].x + v[idx[t + 2]].x) / 3.0
		var b := clampi(int((hi - h) / maxf(hi - lo, 1e-4) * 64.0), 0, 63)
		bins[b].append(idx[t]); bins[b].append(idx[t + 1]); bins[b].append(idx[t + 2])
	var out := PackedInt32Array()
	for b in bins: out.append_array(b)
	return out

static func _radius(surf: Array[Dictionary]) -> float:
	var r2 := 0.0
	for s in surf: if s.kind == Kind.RIM: for p: Vector3 in s.v: r2 = maxf(r2, p.y * p.y + p.z * p.z)
	return sqrt(r2)

## [the shape, its rings, its barrel] of a wheel; those of the same shape on the other side of the car are taken over.
static func _rings_of(car: String, surf: Array[Dictionary], wall: Vector2) -> Array:
	var h := Vector2(INF, -INF); var n := 0
	for s in surf:
		if s.kind != Kind.RIM: continue
		n += s.v.size()
		for p: Vector3 in s.v: h = Vector2(minf(h.x, p.x), maxf(h.y, p.x))
	var key := Vector4(n / 50000.0, _radius(surf), h.x, h.y)       # (the two sides can differ by a few vertices)
	if not _profiles.has(car): _profiles[car] = []
	for p: Array in _profiles[car]: if (key - p[0] as Vector4).length() < 0.002: return p
	for s in surf:
		if s.kind != Kind.RIM and s.kind != Kind.OPENING: continue
		var m := s.src as BaseMaterial3D
		var c := (m.albedo_color if m != null else Color.WHITE).srgb_to_linear()
		s.col = Vector3(c.r, c.g, c.b)
		s.tex = PackedByteArray(); s.size = Vector2i.ZERO; s.uvx = Vector4(1, 1, 0, 0)
		var img: Image = m.albedo_texture.get_image() if m != null and m.albedo_texture != null and s.uv.size() > 0 else null
		if img == null or img.is_empty(): continue
		if img.is_compressed(): img.decompress()
		img.clear_mipmaps(); img.convert(Image.FORMAT_RGB8)
		s.tex = img.get_data(); s.size = img.get_size()
		s.uvx = Vector4(m.uv1_scale.x, m.uv1_scale.y, m.uv1_offset.x, m.uv1_offset.y)
	var lut := PackedFloat32Array()
	for i in 256: lut.append(Color8(i, i, i).srgb_to_linear().r)
	var got := []; got.resize(BANDS)
	var job := WorkerThreadPool.add_group_task(_band.bind(surf, key.y, wall, lut, got), BANDS, -1, true, "rim blur")
	WorkerThreadPool.wait_for_group_task_completion(job)
	var rows := _merge(got, surf)
	_profiles[car].append([key, rows, _barrel(surf, rows, key.y, lut)])
	return _profiles[car][-1]

## Draws the picture's rows of `band` and sums up its rings into got[band]: [per ring the pixels, those of tyre, those of the rim;
## the sums of colour, (height, open, 0), normal (along the axle, outwards); the rim's top; the pixels per surface; the
## openings' pixels (ring, height, surface); the rim's lowest height].
static func _band(band: int, surf: Array[Dictionary], radius: float, wall: Vector2, lut: PackedFloat32Array, got: Array) -> void:
	@warning_ignore("integer_division")
	var y0 := band * PIXELS / BANDS
	@warning_ignore("integer_division")
	var y1 := (band + 1) * PIXELS / BANDS
	var px := 2.0 * radius / PIXELS; var ofs := 0.5 * PIXELS - 0.5
	var depth := PackedFloat32Array(); depth.resize(PIXELS * (y1 - y0)); depth.fill(-INF)
	var hit := PackedInt32Array(); hit.resize(depth.size()); hit.fill(-1)          # surface << 24 | triangle
	var bary := PackedVector2Array(); bary.resize(depth.size())
	for si in surf.size():
		var v: PackedVector3Array = surf[si].v; var idx: PackedInt32Array = surf[si].idx
		@warning_ignore("integer_division")
		for t in idx.size() / 3:
			var a := v[idx[t * 3]]; var b := v[idx[t * 3 + 1]]; var c := v[idx[t * 3 + 2]]
			var ay := a.y / px + ofs; var by := b.y / px + ofs; var cy := c.y / px + ofs
			var r0 := maxi(ceili(minf(ay, minf(by, cy))), y0); var r1 := mini(floori(maxf(ay, maxf(by, cy))), y1 - 1)
			if r1 < r0: continue
			var az := a.z / px + ofs; var bz := b.z / px + ofs; var cz := c.z / px + ofs
			var c0 := maxi(ceili(minf(az, minf(bz, cz))), 0); var c1 := mini(floori(maxf(az, maxf(bz, cz))), PIXELS - 1)
			if c1 < c0: continue
			var d := (by - ay) * (cz - az) - (bz - az) * (cy - ay)
			if absf(d) < 1e-6: continue
			var uy := (cz - az) / d; var uz := -(cy - ay) / d       # u, v = the shares of b, c
			var vy := -(bz - az) / d; var vz := (by - ay) / d
			for y in range(r0, r1 + 1):
				var u := (y - ay) * uy + (c0 - az) * uz; var w := (y - ay) * vy + (c0 - az) * vz
				var k := (y - y0) * PIXELS + c0
				for x in range(c0, c1 + 1):
					if u >= 0.0 and w >= 0.0 and u + w <= 1.0:
						var h := a.x + u * (b.x - a.x) + w * (c.x - a.x)
						if h > depth[k]: depth[k] = h; hit[k] = si << 24 | t; bary[k] = Vector2(u, w)
					u += uz; w += vz; k += 1
	var all := PackedInt32Array(); all.resize(RINGS)
	var tyre := all.duplicate(); var rim := all.duplicate()
	var col := PackedVector3Array(); col.resize(RINGS)
	var geo := col.duplicate(); var nrm := col.duplicate()
	var top := PackedFloat32Array(); top.resize(RINGS); top.fill(-INF)
	var low := PackedFloat32Array(); low.resize(RINGS); low.fill(INF)
	var of := PackedInt32Array(); of.resize(RINGS * surf.size())
	var open := PackedVector3Array()
	for k in depth.size():
		@warning_ignore("integer_division")
		var y := (k / PIXELS + y0 - ofs) * px; var z := (k % PIXELS - ofs) * px
		var r := sqrt(y * y + z * z)
		var i := int(r / radius * RINGS)
		if i >= RINGS: continue
		all[i] += 1
		if hit[k] < 0: continue
		var si := hit[k] >> 24
		var s := surf[si]
		if s.kind == Kind.TYRE: tyre[i] += 1
		elif s.kind == Kind.OPENING: open.append(Vector3(i, depth[k], si))
		elif s.kind == Kind.RIM:
			var t := (hit[k] & 0xffffff) * 3
			var i0: int = s.idx[t]; var i1: int = s.idx[t + 1]; var i2: int = s.idx[t + 2]
			var u := bary[k].x; var w := bary[k].y; var q := 1.0 - u - w
			var n: Vector3 = (s.n[i0] * q + s.n[i1] * u + s.n[i2] * w).normalized()
			if n.x < 0.0: n = -n                 # a double-sided face seen from behind
			var shade := _texel(s, s.uv[i0] * q + s.uv[i1] * u + s.uv[i2] * w, lut) if s.size.x > 0 else Vector3.ONE
			rim[i] += 1; of[i * surf.size() + si] += 1
			col[i] += shade * s.col
			geo[i] += Vector3(depth[k], smoothstep(wall.x, wall.y, n.x) * shade.y, 0.0)
			nrm[i] += Vector3(n.x, (n.y * y + n.z * z) / maxf(r, 1e-4), 0.0)
			top[i] = maxf(top[i], depth[k]); low[i] = minf(low[i], depth[k])
	got[band] = [all, tyre, rim, col, geo, nrm, top, of, open, low]

## The rings from the bands' sums: {r, cover, col, h, top, low (h of the highest, lowest part), n (along the axle, outwards), open, spread (_merge), surf}.
static func _merge(got: Array, surf: Array[Dictionary]) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for i in RINGS:
		var n := 0; var rim := 0; var col := Vector3.ZERO; var geo := Vector3.ZERO; var nrm := Vector3.ZERO; var top := -INF; var low := INF
		var of := PackedInt32Array(); of.resize(surf.size())
		for g: Array in got:
			n += g[0][i] - g[1][i]; rim += g[2][i]; col += g[3][i]; geo += g[4][i]; nrm += g[5][i]; top = maxf(top, g[6][i]); low = minf(low, g[9][i])
			for s in surf.size(): of[s] += g[7][i * surf.size() + s]
		var best := 0
		for s in surf.size(): if of[s] > of[best]: best = s
		rows.append({"n": n, "rim": rim, "col": col, "h": geo.x / maxi(rim, 1), "open": geo.y, "nrm": nrm, "top": top, "low": low, "surf": best, "all": rim})
	for g: Array in got:
		for o: Vector3 in g[8]:
			var q := rows[int(o.x)]
			if q.rim > 0 and o.y > q.h - POCKET: q.all += 1; q.col += surf[int(o.z)].col; q.top = maxf(q.top, o.y)
	for q in rows:
		q.cover = clampf(float(q.all) / maxi(q.n, 1), 0.0, 1.0)
		if q.rim == 0: continue
		q.col /= q.all; q.open /= q.all
		q.mean = Vector2(q.nrm.x, q.nrm.y) / q.rim
		var nn := Vector2(q.nrm.x, q.nrm.y).normalized()
		q.nrm = Vector3(maxf(nn.x, 0.05), nn.y, 0.0).normalized()
	# the heights a little evened out: beside a step (deep parts between the spokes) the strip would be seen edge-on or from behind
	var was := PackedFloat32Array()
	for q in rows: was.append(q.h)
	for i in range(1, RINGS - 1):
		if mini(rows[i - 1].rim, mini(rows[i].rim, rows[i + 1].rim)) > 0: rows[i].h = 0.25 * (was[i - 1] + 2.0 * was[i] + was[i + 1])
	# How far a ring's normals and its neighbours' spread: as a wider highlight (a slope variance added to alpha², as in normal map
	# filtering), or the sun drew a dashed white line where one averaged normal of a polished lip points exactly at it
	for i in RINGS:
		var q := rows[i]
		if q.rim == 0: continue
		var m: Vector2 = 2.0 * q.mean; var n := 2.0
		for k in [i - 1, i + 1]: if k >= 0 and k < RINGS and rows[k].rim > 0: m += rows[k].mean; n += 1.0
		var l := clampf(m.length() / n, 0.3, 1.0)
		q.spread = 2.0 * (1.0 - l) / l
	# a ring without rim takes the look of the nearest one with it, the coverage runs out to 0 there
	for i in RINGS:
		if rows[i].rim > 0: continue
		for d in range(1, RINGS):
			var k := i - d if i >= d and rows[i - d].rim > 0 else (i + d if i + d < RINGS and rows[i + d].rim > 0 else -1)
			if k < 0: continue
			var cover: float = rows[i].cover
			var near := rows[k].duplicate(); near.rim = 0; near.cover = cover; rows[i] = near
			break
	return rows

## The opaque or the blended part of the lathe mesh about the wheel's centre: a strip between the middles of neighbouring rings, one surface per material (of the
## inner ring's largest part). UV = coverage, open; UV2 = how far the highest part lies above it, the lowest below (m); CUSTOM0 = the colour (linear), the normals' spread.
static func _lathe(rows: Array[Dictionary], barrel: Array, surf: Array[Dictionary], sx: float, solid: bool) -> ArrayMesh:
	var pts: Array[Dictionary] = [rows[0].duplicate()]
	pts[0].r = 0.0; pts[0].nrm = Vector3(1, 0, 0)
	var radius := _radius(surf)
	for i in RINGS:
		var q := rows[i].duplicate(); q.r = (i + 0.5) / RINGS * radius; pts.append(q)
	var last := rows[RINGS - 1].duplicate(); last.r = radius; pts.append(last)
	var strips: Array[Array] = []
	for i in pts.size() - 1: strips.append([pts[i], pts[i + 1]])
	# the edge's outer flank down into the tyre: at a slant one saw between the two
	var flank := last.duplicate(); flank.nrm = Vector3(0, 1, 0)
	var foot := flank.duplicate(); foot.h = last.low - 0.02
	for q: Dictionary in [flank, foot]: q.top = q.h; q.low = q.h
	strips.append([flank, foot])
	for i in barrel.size() - 1: strips.append([barrel[i], barrel[i + 1]])
	var mesh := ArrayMesh.new()
	for si in surf.size():
		if surf[si].kind != Kind.RIM: continue
		var v := PackedVector3Array(); var n := PackedVector3Array(); var uv := PackedVector2Array(); var uv2 := PackedVector2Array()
		var col := PackedFloat32Array(); var idx := PackedInt32Array()
		for p in strips:
			if p[0].surf != si or (p[0].cover <= 0.0 and p[1].cover <= 0.0): continue
			if solid != (minf(p[0].cover, p[1].cover) > SOLID): continue
			var o := v.size()
			for q: Dictionary in p:
				for k in SEGMENTS + 1:
					var a := TAU * k / SEGMENTS
					var e := Vector3(0, cos(a), sin(a))
					v.append(Vector3(sx * q.h, 0, 0) + e * q.r)
					n.append(Vector3(sx * q.nrm.x, 0, 0) + e * q.nrm.y)
					uv.append(Vector2(q.cover, q.open)); uv2.append(Vector2(maxf(q.top - q.h, 0.0), maxf(q.h - q.low, 0.0)))
					col.append_array([q.col.x, q.col.y, q.col.z, q.spread])
			for k in SEGMENTS:
				var a := o + k; var b := a + SEGMENTS + 1
				idx.append_array([a, b + 1, b, a, a + 1, b + 1] if sx > 0.0 else [a, b, b + 1, a, b + 1, a + 1])
		if idx.is_empty(): continue
		var arr := []; arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v; arr[Mesh.ARRAY_NORMAL] = n; arr[Mesh.ARRAY_TEX_UV] = uv; arr[Mesh.ARRAY_TEX_UV2] = uv2
		arr[Mesh.ARRAY_CUSTOM0] = col; arr[Mesh.ARRAY_INDEX] = idx
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
		mesh.surface_set_material(mesh.get_surface_count() - 1, surf[si].src)
	return mesh

## Per drawn frame (CarMesh.update): the rims `parts` ([rim, fading rim, lathe mesh's blended part, its shadow, the opaque part, f] per
## wheel mesh) at the wheel's blur.
static func update(parts: Array, blur: float) -> void:
	var f := smoothstep(FADE.x, FADE.y, blur)
	for p: Array in parts:
		if p[5] == f: continue
		p[5] = f
		(p[0] as MeshInstance3D).visible = f <= 0.0
		(p[1] as MeshInstance3D).visible = f > 0.0 and f < 1.0
		for i in [2, 3, 4]: (p[i] as MeshInstance3D).visible = f > 0.0
		for i in [1, 2, 4]: (p[i] as MeshInstance3D).set_instance_shader_parameter("rim_fade", f)

## The blended part's shadow, for the brake disc and the caliper behind it: blended surfaces cast none, so a mesh that only casts one
## does it, with holes in a fixed pattern as many as the coverage leaves (the shadow filter evens them out).
const SHADOW_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled;
void fragment() {
	if (fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715)))) >= UV.x) discard;
}
"""
static var _shadow: ShaderMaterial

static func shadow_material() -> ShaderMaterial:
	if _shadow == null:
		_shadow = ShaderMaterial.new(); _shadow.shader = Shader.new(); _shadow.shader.code = SHADOW_SHADER
	return _shadow
