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

## Reloaded only: the tunnel light (main.gd TUNNEL_AMBIENT_ENERGY) is a change of the whole scene's light, so
## it only suits tunnels long enough that the open track is hardly seen from inside. Short covered stretches
## (the gantries of TR1 / TR2, 18 m; the rock arches of TR1, 42 m; TR5, CY1, CY2, TR7 arches up to 54 m) keep
## the normal light: the roof's own shadow darkens the road under it, and the track seen through the portals
## stays lit as before. A run of tunnel nodes up to TUNNEL_SHORT_M long gets no tunnel light, from
## TUNNEL_LONG_M on the full one, linear in between (AL1's 72 m tunnels about 13 %, TR4's 150 m one full).
const TUNNEL_SHORT_M := 60.0
const TUNNEL_LONG_M := 150.0

## Weight of each node's tunnel light, 0 ... 1 (0 on open nodes): by the length of the run of tunnel nodes it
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
