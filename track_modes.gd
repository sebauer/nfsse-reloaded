## Track node modes: byte +7 of a TRI node ("track type"; toolkit/docs/FORMATS.md "TRI track files").
## Static reading of every place the EXE reads it (2026-12-03):
##
## | Reader | What the mode does there |
## |---|---|
## | `0x4008c` (car tick, `0x416b2`) | car flags: `+0x4aa` tunnel = 4, 7, 9, 12, 13; `+0x4ae` = tunnel or 8 (never read); `+0x4c6` = 5, 18; `+0x4ca` = 14, 17; `+0x4ce` = 15, 18. Only the sound reads them (car_sound.gd) |
## | `0x4f736`, `0x4f841`, `0x4ff37` (track drawing) | row of the detail table (data `0xd284`, 20 rows × 32, one per mode) and of table data `0xdc84`: which vertex structure a block is drawn with (tunnel roofs, galleries, grandstands). The converter's glb already holds that geometry |
## | `0x5adbc` (rear-view mirror background) | camera segment − 3 in mode 4, 7, 9: the mirror is filled grey (palette entry nearest to 6-bit RGB 32,32,32, `[0x5d5d4]`) instead of the horizon; mode 8: dark green (0,32,0, `[0x5d5b0]`) |
## | `0x1d173`, `0x1d293`, `0x1d364` (crash mode, not ported) | the crash walls stand 1 m beyond the barrier with a fence or in mode 5 (`[0xa5c8]`), else 3.25 m (`[0xa5cc]`); mode 4 adds a third plane 7 units along the road normal (a ceiling, assumed) |
##
## Nothing in the car physics (`0x408e0`), the walls (`0x40230`) or the camera (`0x136b0`) reads the mode, so
## driving is the same on every node type. The main view's horizon (`0x4a9d0`) is drawn in tunnels too: the roof
## geometry covers it.
##
## Seen in the converted tracks (names from screenshots): 3 = open road (most nodes), 1 / 16 open road with other
## roadside geometry (rock face, slope), 0 / 2 single nodes where such stretches change, 4 = tunnel (AL3, CY1 ... CY3, TR1, TR2,
## TR4 ... TR7), 5 = bridge (AL2, TR4, TR7), 7 = tunnel (CL2), 8 = forest roof (the redwoods of CL3), 9 = gallery
## with windows (AL3), 11 = grandstands (TR2), 12 / 13 = covered galleries (TR3), 14 / 15 = sound source on the
## left / right (TR2, TR3), 17 = 14 near the start of TR7, 18 = bridge with a sound source on the right (the
## waterfall of TR6).
class_name TrackModes
extends RefCounted

const TUNNEL: Array[int] = [4, 7, 9, 12, 13]            # car +0x4aa (0x400af)
const COVERED_EXTRA: Array[int] = [8]                   # car +0x4ae = tunnel or 8
const MIRROR_GREY: Array[int] = [4, 7, 9]               # 0x5adf1
const MIRROR_GREEN: Array[int] = [8]                    # 0x5ae14
## 6-bit RGB of the mirror fills (0x55bb3, 0x55b0b); the game takes the nearest entry of the track palette.
const MIRROR_GREY_COLOR := Color(32.0 / 63.0, 32.0 / 63.0, 32.0 / 63.0)
const MIRROR_GREEN_COLOR := Color(0.0, 32.0 / 63.0, 0.0)
const MIRROR_SEG_BACK := 3                              # the mirror looks at the mode of camera segment - 3

static func mode_at(road: TrackRoad, seg: int) -> int:
	if road == null or road.mode.is_empty(): return 3
	return road.mode[road.node(seg)]

static func is_tunnel(m: int) -> bool:
	return m in TUNNEL

## Fill colour of the rear-view mirror for a camera on segment `cam_seg` (0x5adbc), or null: the horizon.
static func mirror_fill(road: TrackRoad, cam_seg: int) -> Variant:
	var m := mode_at(road, cam_seg - MIRROR_SEG_BACK)
	if m in MIRROR_GREY: return MIRROR_GREY_COLOR
	if m in MIRROR_GREEN: return MIRROR_GREEN_COLOR
	return null

## Reloaded only: the car's tunnel look (car_mesh.gd set_daylight: the made-up tunnel reflection instead of the
## sky) only suits tunnels long enough that the open track is hardly seen from inside. Short covered stretches
## (the gantries of TR1 / TR2, 18 m; the rock arches of TR1, 42 m; TR5, CY1, CY2, TR7 arches up to 54 m) keep
## the normal look. (The scene light itself is no longer changed in tunnels, see scene_light.gd.) A run of tunnel nodes
## up to TUNNEL_SHORT_M long gets none, from TUNNEL_LONG_M on the full one, linear in between (AL1's 72 m
## tunnels about 13 %, TR4's 150 m one full).
const TUNNEL_SHORT_M := 60.0
const TUNNEL_LONG_M := 150.0

## Weight of each node's tunnel look, 0 ... 1 (0 on open nodes): by the length of the run of tunnel nodes it
## belongs to (sum of the node distances; runs wrap on closed tracks). Cached on the road.
static func tunnel_weights(road: TrackRoad) -> PackedFloat32Array:
	if road.has_meta("tunnel_weights"): return road.get_meta("tunnel_weights")
	var w := PackedFloat32Array(); w.resize(road.count)
	var n := road.count
	var start := 0                     # begin the scan on an open node, so a run over the wrap stays whole
	if road.closed:
		while start < n and is_tunnel(road.mode[start]): start += 1
	if start < n:
		var k := 0
		while k < n:
			if not is_tunnel(road.mode[(start + k) % n]): k += 1; continue
			var run: Array[int] = []; var len := 0.0
			while k < n and is_tunnel(road.mode[(start + k) % n]):
				var j := (start + k) % n
				var nx := road.pos[road.node(j + 1)]
				len += Vector2(nx.x - road.pos[j].x, nx.z - road.pos[j].z).length()
				run.append(j); k += 1
			var wt := clampf((len - TUNNEL_SHORT_M) / (TUNNEL_LONG_M - TUNNEL_SHORT_M), 0.0, 1.0)
			for j in run: w[j] = wt
	else:
		w.fill(1.0)                    # a closed track that is all tunnel
	road.set_meta("tunnel_weights", w)
	return w

## Reloaded only: tunnel darkness (docs/LIGHTING.md "Tunnel darkness"). The game paints a roof's shadow into the
## textures under it; the toolkit's glb gives those darker copies their open-road twin (painted_shadows.json), so
## the light has to darken long tunnels instead. The darkness grows with the depth into the tunnel, the distance
## along the road to the nearer portal of its run of tunnel nodes: 0 up to TUNNEL_DARK_START_M, smoothstep to 1 at
## TUNNEL_DARK_START_M + TUNNEL_DARK_RAMP_M. A passage up to 2 × TUNNEL_DARK_START_M long (underpasses, bridges,
## arches) stays lit like the open road apart from the real sun shadow; AL1's 72 m tunnels reach 0.12 in the middle;
## a tunnel from 2 × (start + ramp) long reaches the full darkness in its middle. SceneLight.set_tunnel_dark scales the ambient
## with it (TUNNEL_AMBIENT_MIN there; 1.0 = off since 2026-12-07, the long tunnels keep their painting).
const TUNNEL_DARK_START_M := 25.0
const TUNNEL_DARK_RAMP_M := 50.0

## Per node: distance (m) along the road from the start of its node to the nearer portal of its tunnel run, with the
## run's portal distances: Vector3(depth at the node, distance from the entrance, distance to the exit); outside
## tunnels (0, -1, -1). Runs wrap on closed tracks. Cached on the road.
static func tunnel_depths(road: TrackRoad) -> Array[Vector3]:
	if road.has_meta("tunnel_depths"): return road.get_meta("tunnel_depths")
	var n := road.count
	var out: Array[Vector3] = []; out.resize(n); out.fill(Vector3(0, -1, -1))
	var seglen := func(j: int) -> float:
		var nx := road.pos[road.node(j + 1)]
		return Vector2(nx.x - road.pos[j].x, nx.z - road.pos[j].z).length()
	var start := 0
	if road.closed:
		while start < n and is_tunnel(road.mode[start]): start += 1
	if start >= n:
		for j in n: out[j] = Vector3(1e6, 1e6, 1e6)      # a closed track that is all tunnel
	else:
		var k := 0
		while k < n:
			if not is_tunnel(road.mode[(start + k) % n]): k += 1; continue
			var run: Array[int] = []; var from: Array[float] = []; var total := 0.0
			while k < n and is_tunnel(road.mode[(start + k) % n]):
				var j := (start + k) % n
				run.append(j); from.append(total); total += seglen.call(j); k += 1
			for q in run.size():
				out[run[q]] = Vector3(minf(from[q], total - from[q]), from[q], total - from[q])
	road.set_meta("tunnel_depths", out)
	return out

## Depth (m) of a point in a tunnel (segment `seg`, plan position p): the distance along the road to the nearer
## portal of its run, continuous along the road (0 outside and at the portals).
static func tunnel_depth(road: TrackRoad, seg: int, p: Vector2) -> float:
	if road == null or road.mode.is_empty(): return 0.0
	var d := tunnel_depths(road)
	var i := road.node(seg)
	if d[i].y < 0.0: return 0.0
	var n1 := road.node(seg + 1)
	var len := Vector2(road.pos[n1].x - road.pos[i].x, road.pos[n1].z - road.pos[i].z).length()
	var a := clampf(road.along(seg, p), 0.0, len)
	return maxf(0.0, minf(d[i].y + a, d[i].z - a))

## Tunnel darkness 0 ... 1 of a point (tunnel_depth through the TUNNEL_DARK_* ramp, smoothstep).
static func tunnel_dark(road: TrackRoad, seg: int, p: Vector2) -> float:
	return smoothstep(TUNNEL_DARK_START_M, TUNNEL_DARK_START_M + TUNNEL_DARK_RAMP_M, tunnel_depth(road, seg, p))

## Reloaded only (the game draws unlit, so its tunnels need nothing): how far a point is inside a tunnel,
## 0 ... 1. The fraction of the stretch `half_width` nodes before and after the point (segment `seg` plus the
## part of it already driven) that lies on tunnel nodes, so the value ramps over two nodes at each portal;
## each node counted with its tunnel_weights() (0 in short tunnels, so these leave the light unchanged).
static func tunnel_amount(road: TrackRoad, seg: int, p: Vector2, half_width := 1.0) -> float:
	if road == null or road.mode.is_empty(): return 0.0
	var w := tunnel_weights(road)
	var n0 := road.node(seg); var n1 := road.node(seg + 1)
	var len := maxf(Vector2(road.pos[n1].x - road.pos[n0].x, road.pos[n1].z - road.pos[n0].z).length(), 0.01)
	var s := float(seg) + clampf(road.along(seg, p) / len, 0.0, 1.0)
	var a := s - half_width; var b := s + half_width
	var inside := 0.0
	for i in range(int(floor(a)), int(floor(b)) + 1):
		if not road.closed and (i < 0 or i >= road.count): continue
		inside += maxf(0.0, minf(b, i + 1.0) - maxf(a, float(i))) * w[road.node(i)]
	return clampf(inside / (b - a), 0.0, 1.0)
