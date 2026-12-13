## Skid marks (Reloaded drawing; the CONDITION is the game's: car_model.gd skid_f / skid_r per axle, 0x671dc).
## Look and every knob: docs/GRAPHICS.md "Skid marks".
##
## One store for every car of the race; the live strips are per car and wheel (`car` key + wheel key, e.g.
## "player/fl", "opp<id>/rr"). Per wheel a continuous strip from the contact patch's centre (wheel centre x, z of the
## car model, moved inboard by half the tyre width; without a model the old box's axles) on the drawn (interpolated)
## body, so the mark ends exactly under the drawn tyre and never ahead of it. The strip's last point (its head) follows
## the tyre every frame; a point is committed (a new head starts there) after SEG_LEN, on the node row where the road
## bends (BEND_DEG: crests, dips, banks) and exactly where the wheel crosses into a strip of another look (the strip
## goes on from that point with the new look). Points lie on the road surface (surface_at:
## straight from node row to node row, as the track model's road strips), so the strip hugs the road; instead of the
## old fixed 2 cm lift the shader lifts by NORMAL_LIFT and pulls the mark towards the camera along the view ray
## (PULL_BASE + PULL_PER_M × distance: no z-fighting, no visible floating, the screen position does not change).
##
## Storage: a ring of PAGES pages (MeshInstance3D with one ArrayMesh each, indexed triangles; neighbouring points of a
## strip share their vertices, so there is no overlap and no seam). New points go into the current page; only the
## pages touched in a frame are rebuilt (normally one). When the ring wraps, the pages next in line fade out over
## WRAP_FADE_S (instance uniform kill_t0) before they are reused.
## The look is per wheel, from what is visibly under its contact point: the class of the texture of the TRI terrain
## strip there (TrackSurfaces: rubber, dirt, snow), not the game's whole-car surface value (CarModel.surface, which the
## physics, the tyre sound and the rumble keep). Without a glb, on a transparent strip or beyond the terrain the
## wheel's side of the road decides (within the verge rubber, beyond it the node's shoulder surface: 0 rubber, else dirt).
## Per vertex: intensity (slide amount, smoothed), surface look (asphalt / gravel / snow) and birth time (slow fade
## over FADE_TIME towards FADE_FLOOR). A wheel moving more than PIECE_MAX in one frame (reset, teleport) or lifting off
## the road (AIR_GAP) starts a new strip; strip ends taper to nothing over their last segment.
class_name SkidMarks
extends Node3D

# --- geometry ---
const SEG_LEN := 0.5            # m, longest committed segment of a strip (at most one per drawn frame; shorter on bends)
const SEG_MIN := 0.05           # m, shortest segment committed for a bend
const BEND_DEG := 0.25          # an extra point on a node row where the road surface bends by more than this
const PIECE_MAX := 5.0          # m a wheel may move in one frame; more (reset, teleport) starts a new strip
const AIR_GAP := 0.25           # m the drawn contact point may be above the road surface; higher = in the air, no mark
const BOX_X := 0.95             # the box placeholder's wheel positions (no car model)
const BOX_Z := 1.3
# --- intensity and width from the slide amount (car_model.gd slide_f / slide_r, +0x405 / +0x409) ---
const SLIDE_MIN := 60.0         # CarModel.SKID_MIN: the faintest mark
const SLIDE_FULL := 150.0       # the darkest and widest mark from here on
const INTENSITY_MIN := 0.6      # opacity factor at SLIDE_MIN (1 at SLIDE_FULL)
const WIDTH_MIN := 0.75         # width factor (× tyre width) at SLIDE_MIN (1 at SLIDE_FULL)
const INTENSITY_SMOOTH_S := 0.08   # s, time constant of the per-strip smoothing of intensity and width
# --- storage ---
const PAGES := 40               # pages in the ring
const PAGE_SEGS := 512          # segments per page: PAGES × PAGE_SEGS = 20480 of up to SEG_LEN (old: 20000 × 0.4 m)
const PAGE_VERTS := 2 * PAGE_SEGS + 256   # vertex room per page (strip starts and surface changes need 2 extra each)
const WRAP_AHEAD := 2           # when a page is started, the page this many places ahead starts fading out
const WRAP_FADE_S := 2.0        # s, fade-out of a page before the ring reuses it
# --- look (shader uniforms; colours sRGB) ---
const PULL_BASE := 0.012        # m towards the camera along the view ray (depth offset, replaces the old 2 cm lift)
const PULL_PER_M := 0.0015      # m per m of distance on top (depth precision falls with the distance)
const NORMAL_LIFT := 0.008      # m along the road normal (the virtual road lies a few mm ... cm off the drawn road strips)
const EDGE_SOFT := 0.22         # share of the half width over which the strip's sides fade in
const STREAKS := 14.0           # lengthwise rubber streaks across the tyre width
const STREAK_LEN := 0.35        # 1/m: how fast the streak pattern changes along the strip
const STREAK_DEPTH := 0.25      # how much the streaks thin the mark (0 = even)
const TREAD_GROOVES := 3        # lengthwise tread grooves (lighter lines in the mark)
const TREAD_WIDTH := 0.035      # share of the width per groove
const TREAD_DEPTH := 0.25       # how much a groove thins the mark
const RUBBER_COLOR := Color(0.030, 0.028, 0.026)   # asphalt: dark rubber
const RUBBER_ALPHA := 1.0
const GRAVEL_COLOR := Color(0.50, 0.41, 0.30)      # gravel / dirt shoulder: lighter brownish ruts
const GRAVEL_ALPHA := 0.6
const SNOW_COLOR := Color(0.52, 0.57, 0.68)        # snow: pressed, grey-bluish tracks
const SNOW_ALPHA := 0.75
const RUT_TILT := 0.9           # gravel / snow: normal tilt at the rut's walls (shading of the groove)
const SNOW_IMPRINT := 0.07      # m, pitch of the tread imprint across a snow track
const SNOW_IMPRINT_DEPTH := 0.25
const FADE_TIME := 240.0        # s until a mark has faded to FADE_FLOOR (smoothstep)
const FADE_FLOOR := 0.45        # opacity factor of an old mark
const EDGE_STEPS := 8           # bisection steps for the point where a wheel crosses into another look (1/256 of its move)
const KIND_ASPHALT := 0         # = TrackSurfaces.RUBBER
const KIND_GRAVEL := 1          # = TrackSurfaces.DIRT
const KIND_SNOW := 2            # = TrackSurfaces.SNOW

const SHADER := """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform, diffuse_burley, specular_schlick_ggx;
uniform float now = 0.0;
instance uniform float kill_t0 = 1e9;
uniform float pull_base; uniform float pull_per_m; uniform float normal_lift;
uniform float edge_soft; uniform float streaks; uniform float streak_len; uniform float streak_depth;
uniform int tread_grooves; uniform float tread_width; uniform float tread_depth;
uniform vec3 rubber_col : source_color; uniform float rubber_alpha;
uniform vec3 gravel_col : source_color; uniform float gravel_alpha;
uniform vec3 snow_col : source_color; uniform float snow_alpha;
uniform float rut_tilt; uniform float snow_imprint; uniform float snow_imprint_depth;
uniform float fade_time; uniform float fade_floor; uniform float wrap_fade;
varying vec4 info;            // intensity, kind (0 asphalt, 1 gravel, 2 snow), birth time, -
%s
void vertex() {
	info = CUSTOM0;
	vec3 v = (MODELVIEW_MATRIX * vec4(VERTEX + NORMAL * normal_lift, 1.0)).xyz;
	float d = max(length(v), 1e-3);
	VERTEX = v - v / d * (pull_base + pull_per_m * d);    // along the view ray: same screen spot, nearer depth
	NORMAL = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	TANGENT = normalize((MODELVIEW_MATRIX * vec4(TANGENT.xyz, 0.0)).xyz);
	BINORMAL = cross(NORMAL, TANGENT);
}
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
void fragment() {
	float u = UV.x; float s = UV.y;                       // across 0 ... 1, metres along the strip
	int kind = int(info.y + 0.5);
	float edge = smoothstep(0.0, edge_soft, u) * smoothstep(0.0, edge_soft, 1.0 - u);
	float n = 0.65 * vnoise(vec2(u * streaks, s * streak_len))
		+ 0.35 * vnoise(vec2(u * streaks * 2.3 + 17.0, s * streak_len * 2.9));
	float streak = 1.0 - streak_depth * (1.0 - n);
	float g = 0.0;
	for (int k = 1; k <= tread_grooves; k++) {
		float c = float(k) / float(tread_grooves + 1);
		g = max(g, 1.0 - smoothstep(0.0, tread_width, abs(u - c)));
	}
	float tread = 1.0 - tread_depth * g;
	float age = now - info.z;
	float fade = mix(1.0, fade_floor, smoothstep(0.0, fade_time, age)) * (1.0 - clamp((now - kill_t0) / wrap_fade, 0.0, 1.0));
	float a = clamp(info.x, 0.0, 1.0) * edge * fade;
	vec3 col = rubber_col; float alpha = rubber_alpha * streak * tread;
	if (kind > 0) {
		// a rut: its walls tilt the normal across the strip (lit from one side, shaded on the other)
		float w = (u - 0.5) * 2.0;
		float wall = smoothstep(0.35, 0.95, abs(w)) * sign(w);
		NORMAL = normalize(NORMAL - TANGENT * wall * rut_tilt);
		float bottom = 1.0 - 0.25 * (1.0 - abs(w));            // a little darker in the bottom of the rut
		if (kind == 1) {
			col = gravel_col * (0.8 + 0.4 * n) * bottom; alpha = gravel_alpha * mix(1.0, streak, 0.6);
		} else {
			float imprint = 1.0 - snow_imprint_depth * (0.5 + 0.5 * sin(s * 6.2832 / snow_imprint)) * (1.0 - g);
			col = snow_col * (0.9 + 0.2 * n) * bottom * imprint; alpha = snow_alpha;
		}
	}
	ALBEDO = col;
	ALPHA = a * alpha;
	ROUGHNESS = 1.0; SPECULAR = 0.0; METALLIC = 0.0;
}
%s
"""

class Page:
	var mi: MeshInstance3D
	var mesh := ArrayMesh.new()
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var tan := PackedFloat32Array()      # 4 per vertex: across the strip, w = 1
	var uv := PackedVector2Array()       # across 0 / 1, metres along the strip
	var cus := PackedFloat32Array()      # 4 per vertex: intensity, kind, birth time, 0
	var idx := PackedInt32Array()
	var nv := 0
	var ni := 0
	var gen := 0                         # bumped on reuse: strips pointing here are stale
	var dirty := false

class Strip:
	var page := -1
	var gen := 0
	var head := -1                       # vertex index of the head's left vertex in the page (right = head + 1)
	var head_pos := Vector3.ZERO         # where the head is (the tyre on the last frame)
	var last := Vector3.ZERO             # the last committed point
	var last_n := Vector3.UP             # the road normal there
	var last_v := 0.0                    # metres along the strip there
	var kind := 0
	var k := 0.0                         # smoothed slide factor 0 ... 1
	var t := 0.0                         # clock of its last update (smoothing)
	var head_v := 0.0                    # metres along the strip at the head
	var head_n := Vector3.UP             # the road normal at the head
	var seg := -1                        # road segment of the head

var pages: Array[Page] = []
var cur := 0                             # the page new points go into
var live := {}                           # car key + "/" + wheel key -> Strip
var road: TrackRoad = null               # set_road: the surface under the points (surface_at)
var surfaces: TrackSurfaces = null       # set_road: the look under each wheel (null: no glb, the verge decides)
var clock := 0.0                         # s, the marks' own time (birth times, fades)
var mat := ShaderMaterial.new()
var _flush_pending := false

func _init() -> void:
	var sh := Shader.new()
	var lc := TrackMaterial.TRACK_SHADER
	# the road's light() (TrackMaterial): the marks take the sun, the lamps and the headlights as the road under them
	sh.code = SHADER % [CarLights.track_light_consts(), lc.substr(lc.find("float schlick5"))]
	mat.shader = sh
	mat.render_priority = -10            # first among the transparent things: the marks lie under everything
	var u := {"pull_base": PULL_BASE, "pull_per_m": PULL_PER_M, "normal_lift": NORMAL_LIFT, "edge_soft": EDGE_SOFT,
		"streaks": STREAKS, "streak_len": STREAK_LEN, "streak_depth": STREAK_DEPTH, "tread_grooves": TREAD_GROOVES,
		"tread_width": TREAD_WIDTH, "tread_depth": TREAD_DEPTH, "rubber_col": RUBBER_COLOR, "rubber_alpha": RUBBER_ALPHA, "gravel_col": GRAVEL_COLOR,
		"gravel_alpha": GRAVEL_ALPHA, "snow_col": SNOW_COLOR, "snow_alpha": SNOW_ALPHA, "rut_tilt": RUT_TILT,
		"snow_imprint": SNOW_IMPRINT, "snow_imprint_depth": SNOW_IMPRINT_DEPTH, "fade_time": FADE_TIME,
		"fade_floor": FADE_FLOOR, "wrap_fade": WRAP_FADE_S}
	for k in u: mat.set_shader_parameter(k, u[k])
	for i in PAGES:
		var p := Page.new()
		p.pos.resize(PAGE_VERTS); p.nrm.resize(PAGE_VERTS); p.tan.resize(PAGE_VERTS * 4); p.uv.resize(PAGE_VERTS)
		p.cus.resize(PAGE_VERTS * 4); p.idx.resize(PAGE_SEGS * 6 + 6 * 64)
		p.mi = MeshInstance3D.new(); p.mi.mesh = p.mesh; p.mi.material_override = mat
		p.mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; p.mi.visible = false
		add_child(p.mi)
		pages.append(p)

func _process(dt: float) -> void:
	clock += dt
	mat.set_shader_parameter("now", clock)

## Every mark gone (a new road).
func clear() -> void:
	for p in pages: _reset_page(p)
	cur = 0; live.clear()
	flush()

## A new road (null: flat ground): clears every mark; the points lie on its surface, its terrain strips decide the look
## (TrackSurfaces, read from the track's glb on the first load of the track).
func set_road(r: TrackRoad) -> void:
	road = r
	surfaces = TrackSurfaces.for_road(r)
	clear()

## Ends the live strips of car `car_key` (its reset or restart, a new body): the marks stay, the next skid starts a
## new strip.
func end(car_key: String) -> void:
	for k in live.keys():
		if (k as String).begins_with(car_key + "/"): _finish(live[k]); live.erase(k)

## The look of a mark at point `p` on the road surface of segment `seg`, `lat` m right of the node line (surface_at):
## the class of the terrain strip under it (TrackSurfaces); fallback (no glb, a transparent strip, beyond the
## terrain): within the verge rubber, beyond it the shoulder surface of that side (0 rubber, else dirt).
func kind_at(seg: int, p: Vector3, lat: float) -> int:
	if road == null or seg < 0: return KIND_ASPHALT
	if surfaces != null:
		var k := surfaces.kind_at(seg, p)
		if k >= 0 and k != TrackSurfaces.CLEAR: return k
	var n := road.node(seg)
	if lat < -road.verge_l[n]: return KIND_GRAVEL if road.surface_l[n] != 0 else KIND_ASPHALT
	if lat > road.verge_r[n]: return KIND_GRAVEL if road.surface_r[n] != 0 else KIND_ASPHALT
	return KIND_ASPHALT

## The marks of one car this frame: `t` its drawn body's transform, `mesh` its CarMesh (null: the box's axles),
## `skid_f` / `skid_r` the axles marking (CarModel, the game's condition), `slide_f` / `slide_r` their slide amounts
## (CarModel, 60 ... 150 while marking), `segment` CarModel.segment (-1: unknown; then the body's own plane is used
## and every mark is rubber). The look is per wheel (kind_at). Called after the body is placed.
func draw(car_key: String, t: Transform3D, mesh: CarMesh, skid_f: bool, skid_r: bool, slide_f := SLIDE_FULL,
		slide_r := SLIDE_FULL, segment := -1) -> void:
	var body_n := t.basis.y.normalized()
	for w in wheels(mesh):
		var key: String = car_key + "/" + w[0]
		var s: Strip = live.get(key)
		if not (skid_f if w[1] else skid_r):
			if s != null: _finish(s); live.erase(key)
			continue
		var p: Vector3 = t * (w[2] as Vector3)
		var n := body_n
		var seg := segment
		var lat := 0.0
		if road != null and segment >= 0:
			var sf := surface_at(s.seg if s != null and s.seg >= 0 else segment, p.x, p.z)
			if p.y - (sf[1] as Vector3).y > AIR_GAP:     # in the air: no mark
				if s != null: _finish(s); live.erase(key)
				continue
			seg = sf[0]; p = sf[1]; n = sf[2]; lat = sf[4]
		var kind := kind_at(seg, p, lat)
		var target := clampf(((slide_f if w[1] else slide_r) - SLIDE_MIN) / (SLIDE_FULL - SLIDE_MIN), 0.0, 1.0)
		if s != null and s.head_pos.distance_to(p) > PIECE_MAX:   # a reset or teleport: a new strip
			_finish(s); s = null
		if s == null:
			s = Strip.new(); s.k = target; s.kind = kind; s.last = p; s.last_n = n; s.head_pos = p
			live[key] = s
			_open(s, p, n, t.basis.z.normalized(), float(w[3]), false)
		else:
			var dt := clampf(clock - s.t, 0.0, 0.1)
			s.k += (target - s.k) * (1.0 - exp(-dt / INTENSITY_SMOOTH_S))
			if s.page != cur or pages[s.page].gen != s.gen:   # its page is full (or reused): go on in the current one
				s.last = s.head_pos; s.last_v = s.head_v
				_open(s, s.head_pos, s.last_n, t.basis.z.normalized(), float(w[3]), true)
		var prev_seg := s.seg
		s.seg = seg; s.t = clock
		var fwd := t.basis.z.normalized()
		if kind != s.kind and road != null and prev_seg >= 0:
			# the wheel crossed into another look: the old look ends and the new one starts exactly at the edge
			var e := _edge(s, prev_seg, p, kind)
			if e[0] != prev_seg: _cross(s, prev_seg, e[0], e[1], e[2], s.kind, fwd, float(w[3]))
			_step(s, e[1], e[2], kind, fwd, float(w[3]))
			prev_seg = e[0]
		if road != null and prev_seg >= 0 and seg != prev_seg:
			_cross(s, prev_seg, seg, p, n, kind, fwd, float(w[3]))
		_step(s, p, n, kind, fwd, float(w[3]))
	_request_flush()

## The strip's head moved from segment `a` to `b` (neighbours): where the road surface bends there by more than
## BEND_DEG, a point is committed on the node row between them (the kink of the road), so no chord cuts through a
## crest or hangs over a dip.
func _cross(s: Strip, a: int, b: int, p: Vector3, n: Vector3, kind: int, fwd: Vector3, tyre_w: float) -> void:
	var nb := b if b == road.node(a + 1) else (a if a == road.node(b + 1) else -1)
	if nb < 0 or s.head_n.angle_to(n) <= deg_to_rad(BEND_DEG): return
	var o := road.pos[nb]; var r := road.right[nb]
	var w := Vector2(s.head_pos.x - o.x, s.head_pos.z - o.z); var d := Vector2(p.x - s.head_pos.x, p.z - s.head_pos.z)
	var rv := Vector2(r.x, r.z)
	var den := rv.cross(d)
	if absf(den) < 1e-6: return
	var tau := -rv.cross(w) / den
	if tau <= 0.0 or tau >= 1.0: return
	var q := s.head_pos.lerp(p, tau)
	q.y = (surface_at(nb, q.x, q.z)[1] as Vector3).y
	_step(s, q, (s.head_n + n).normalized(), kind, fwd, tyre_w, true)

## Where strip `s`'s wheel, moving from its head (look s.kind, segment `seg`) to `p`, first stands on look `kind`:
## [segment, point, normal] on the road surface (bisection over EDGE_STEPS; the point lies on the new look's side).
func _edge(s: Strip, seg: int, p: Vector3, kind: int) -> Array:
	var lo := 0.0; var hi := 1.0
	for _i in EDGE_STEPS:
		var mid := (lo + hi) * 0.5
		var q := s.head_pos.lerp(p, mid)
		var sf := surface_at(seg, q.x, q.z)
		if kind_at(sf[0], sf[1], sf[4]) == kind: hi = mid
		else: lo = mid
	var e := s.head_pos.lerp(p, hi)
	return surface_at(seg, e.x, e.z)

## The road surface at (x, z), searched from segment `seg`: [segment, point, normal, u, lateral] (u: 0 ... 1 from the
## segment's node row to the next, lateral: m right of the node line along the right vectors). Between two node rows the surface
## runs straight from row to row (node + right × lateral, as the track model's road strips are built), so it is
## continuous (the segments' road planes, TrackRoad.plane, are not: on crests they part by a few cm at the rows).
func surface_at(seg: int, x: float, z: float) -> Array:
	var u := 0.0; var l := 0.0
	var a := Vector3.ZERO; var b := Vector3.ZERO; var ra := Vector3.ZERO; var rb := Vector3.ZERO
	for _k in 4:
		a = road.pos[road.node(seg)]; b = road.pos[road.node(seg + 1)]
		ra = road.right[road.node(seg)]; rb = road.right[road.node(seg + 1)]
		var e := Vector2(b.x - a.x, b.z - a.z); var r2 := Vector2(ra.x, ra.z); var dr := Vector2(rb.x - ra.x, rb.z - ra.z)
		var q := Vector2(x - a.x, z - a.z)
		u = q.dot(e) / maxf(e.length_squared(), 1e-9); l = q.dot(r2) / maxf(r2.length_squared(), 1e-9)
		for _i in 3:            # Newton on a + u e + l (ra + u dr) = q
			var du := e + dr * l; var dl := r2 + dr * u
			var f := e * u + r2 * l + dr * (u * l) - q
			var det := du.cross(dl)
			if absf(det) < 1e-9: break
			u += (-f).cross(dl) / det; l += du.cross(-f) / det
		if u < 0.0 and (road.closed or seg > 0): seg = road.node(seg - 1)
		elif u > 1.0 and (road.closed or seg < road.count - 2): seg = road.node(seg + 1)
		else: break
	var pt := (a + ra * l).lerp(b + rb * l, u)
	var n := (ra + (rb - ra) * u).cross((b - a) + (rb - ra) * l).normalized()
	if n.y < 0.0: n = -n
	return [seg, Vector3(x, pt.y, z), n, u, l]

## Moves strip `s`'s head to `p` and commits it when the segment is long enough (or `force`); a surface change
## ends the old look there and goes on with the new one from the same point.
func _step(s: Strip, p: Vector3, n: Vector3, kind: int, fwd: Vector3, tyre_w: float, force := false) -> void:
	var d := p - s.last; d -= n * d.dot(n)
	var l := d.length()
	var dir := d / l if l > 1e-3 else fwd
	var v := s.last_v + l
	if kind != s.kind:
		# the surface changes: the head (old look) ends here, the strip goes on from the same point with the new look
		_set_pair(s.page, s.head, p, n, dir, tyre_w, s.k, s.kind, v)
		s.last = p; s.last_n = n; s.last_v = v; s.head_pos = p; s.head_v = v; s.head_n = n; s.kind = kind
		_open(s, p, n, dir, tyre_w, true)
		return
	_set_pair(s.page, s.head, p, n, dir, tyre_w, s.k, s.kind, v)
	s.head_pos = p; s.head_v = v; s.head_n = n
	if l >= SEG_LEN or (force and l >= SEG_MIN):
		s.last = p; s.last_n = n; s.last_v = v
		var pg := pages[cur]
		if pg.nv + 2 > PAGE_VERTS or pg.ni + 6 > pg.idx.size():
			_next_page(); _open(s, p, n, dir, tyre_w, true)
			return
		var h := pg.nv
		_set_pair(cur, h, p, n, dir, tyre_w, s.k, s.kind, v)
		pg.nv += 2
		_quad(pg, s.head, h)
		s.head = h

## Starts strip `s` at `p` in the current page: a start pair and a head pair on it. `cont`: it continues (its
## distance along the strip goes on, same intensity); else a fresh strip that tapers in over its first segment.
func _open(s: Strip, p: Vector3, n: Vector3, dir: Vector3, tyre_w: float, cont: bool) -> void:
	var pg := pages[cur]
	if pg.nv + 4 > PAGE_VERTS or pg.ni + 6 > pg.idx.size():
		_next_page(); pg = pages[cur]
	var v := s.last_v if cont else 0.0
	if not cont: s.last_v = 0.0
	var a := pg.nv
	_set_pair(cur, a, p, n, dir, tyre_w, s.k, s.kind, v, cont)
	_set_pair(cur, a + 2, p, n, dir, tyre_w, s.k, s.kind, v)
	s.head_pos = p; s.head_v = v; s.head_n = n
	pg.nv += 4
	_quad(pg, a, a + 2)
	s.page = cur; s.gen = pg.gen; s.head = a + 2

## Two triangles between the pairs at vertex a and b.
func _quad(pg: Page, a: int, b: int) -> void:
	var i := pg.ni
	pg.idx[i] = a; pg.idx[i + 1] = b; pg.idx[i + 2] = a + 1
	pg.idx[i + 3] = a + 1; pg.idx[i + 4] = b; pg.idx[i + 5] = b + 1
	pg.ni += 6; pg.dirty = true

## The left and right vertex of a strip point (`on` false: intensity 0, a tapered strip end).
func _set_pair(page: int, i: int, p: Vector3, n: Vector3, dir: Vector3, tyre_w: float, k: float, kind: int, v: float,
		on := true) -> void:
	var pg := pages[page]
	var across := n.cross(dir).normalized()
	var hw := 0.5 * tyre_w * lerpf(WIDTH_MIN, 1.0, k)
	var inten := lerpf(INTENSITY_MIN, 1.0, k) if on else 0.0
	for j in 2:
		var q := i + j
		pg.pos[q] = p + across * (hw if j == 1 else -hw)
		pg.nrm[q] = n
		pg.tan[q * 4] = across.x; pg.tan[q * 4 + 1] = across.y; pg.tan[q * 4 + 2] = across.z; pg.tan[q * 4 + 3] = 1.0
		pg.uv[q] = Vector2(float(j), v)
		pg.cus[q * 4] = inten; pg.cus[q * 4 + 1] = float(kind); pg.cus[q * 4 + 2] = clock; pg.cus[q * 4 + 3] = 0.0
	pg.dirty = true

## A strip ends: its head tapers to nothing (the mark fades out over its last segment).
func _finish(s: Strip) -> void:
	if s.page < 0 or s.page >= pages.size() or pages[s.page].gen != s.gen: return
	var pg := pages[s.page]
	pg.cus[s.head * 4] = 0.0; pg.cus[(s.head + 1) * 4] = 0.0
	pg.dirty = true; _request_flush()

## The ring moves on: the next page is emptied for reuse, the page WRAP_AHEAD places ahead starts fading out.
func _next_page() -> void:
	cur = (cur + 1) % PAGES
	_reset_page(pages[cur])
	var ahead := pages[(cur + WRAP_AHEAD) % PAGES]
	if ahead.nv > 0: ahead.mi.set_instance_shader_parameter("kill_t0", clock)

func _reset_page(p: Page) -> void:
	p.nv = 0; p.ni = 0; p.gen += 1; p.dirty = true
	p.mi.set_instance_shader_parameter("kill_t0", 1e9)

func _request_flush() -> void:
	if _flush_pending or not is_inside_tree(): return
	_flush_pending = true
	flush.call_deferred()

## Rebuilds the meshes of the pages changed since the last flush (deferred once per frame; checks call it directly).
func flush() -> void:
	_flush_pending = false
	for p in pages:
		if not p.dirty: continue
		p.dirty = false
		p.mesh.clear_surfaces()
		p.mi.visible = p.ni > 0
		if p.ni == 0: continue
		var a := []; a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = p.pos.slice(0, p.nv)
		a[Mesh.ARRAY_NORMAL] = p.nrm.slice(0, p.nv)
		a[Mesh.ARRAY_TANGENT] = p.tan.slice(0, p.nv * 4)
		a[Mesh.ARRAY_TEX_UV] = p.uv.slice(0, p.nv)
		a[Mesh.ARRAY_CUSTOM0] = p.cus.slice(0, p.nv * 4)
		a[Mesh.ARRAY_INDEX] = p.idx.slice(0, p.ni)
		p.mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {},
				Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)

## Totals for checks: pages in use, vertices, triangles, live strips.
func stats() -> Dictionary:
	var used := 0; var nv := 0; var ni := 0
	for p in pages:
		if p.ni > 0: used += 1
		nv += p.nv; ni += p.ni
	return {"pages": used, "verts": nv, "tris": ni / 3, "live": live.size(), "cur": cur}

## The wheels for the skid marks: [key, front, contact point in the body frame (on the road), tyre width].
static func wheels(mesh: CarMesh) -> Array:
	var r := []
	if mesh != null and not mesh.wheels.is_empty():
		for k in mesh.wheels:
			var w: Dictionary = mesh.wheels[k]
			var c: Vector3 = w.centre; var wd := float(w.width)
			var sx := signf(c.x) if c.x != 0.0 else 1.0
			r.append([k, bool(w.front), Vector3(c.x - sx * wd / 2.0, 0, c.z), wd])
		return r
	for k in ["fl", "fr", "rl", "rr"]:
		r.append([k, k[0] == "f", Vector3(BOX_X * (1.0 if k[1] == "l" else -1.0), 0,
				BOX_Z * (1.0 if k[0] == "f" else -1.0)), CarMesh.TYRE_WIDTH_DEFAULT])
	return r
