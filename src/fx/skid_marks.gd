## Skid marks (Reloaded drawing; the SKID condition is the game's: car_model.gd skid_f / skid_r per axle, 0x671dc).
## Look and every knob: docs/GRAPHICS.md "Skid marks".
## A wheel marks while it skids (the game's condition), while it rolls on loose ground (dirt, snow: the look's ground
## below, beyond the verge lines unless ROLL_WITHIN_VERGE) and while it still carries dirt / slush onto asphalt (its
## Carry's transition to asphalt not finished). Rolling tracks (not skidding) are weaker: ROLL_INTENSITY (× a gentle
## speed factor), ROLL_WIDTH, a shallower rut (ROLL_RUT) and no rubber on flat ground (rubber needs a slide); the slide
## share is smoothed per strip, so a rolling track blends into a skid mark and back. Back on asphalt without a slide
## only the carried trace shows, fading over the PAIR carry length; then the strip ends (tapered).
##
## One store for every car of the race; the live strips are per car and wheel (`car` key + wheel key, e.g.
## "player/fl", "opp<id>/rr"). Per wheel a continuous strip from the contact patch's centre (wheel centre x, z of the
## car model, moved inboard by half the tyre width; without a model the old box's axles) on the drawn (interpolated)
## body, so the mark ends exactly under the drawn tyre and never ahead of it. The strip's last point (its head) follows
## the tyre every frame; a point is committed (a new head starts there) after SEG_LEN, on the node row where the road
## bends (BEND_DEG: crests, dips, banks) and every BLEND_SEG while the look is changing. Points lie on the road surface
## (surface_at: straight from node row to node row, as the track model's road strips), so the strip hugs the road;
## beyond the verge on the terrain strip under the wheel (TrackSurfaces.lookup: its height and normal), blended from
## the road surface over TERRAIN_BLEND (ground_at), with a point wherever a chord would leave the terrain (TERRAIN_TOL);
## instead of the old fixed 2 cm lift the shader lifts by NORMAL_LIFT and pulls the mark towards the camera along the
## view ray (PULL_BASE + PULL_PER_M × distance: no z-fighting, no visible floating, the screen position does not change).
##
## Storage: a ring of PAGES pages (MeshInstance3D with one ArrayMesh each, indexed triangles; neighbouring points of a
## strip share their vertices, so there is no overlap and no seam). New points go into the current page; only the
## pages touched in a frame are rebuilt (normally one). When the ring wraps, the pages next in line fade out over
## WRAP_FADE_S (instance uniform kill_t0) before they are reused.
## The ground is per wheel, from what is visibly under its contact point: the class of the texture of the TRI terrain
## strip there (TrackSurfaces: rubber, dirt, snow), not the game's whole-car surface value (CarModel.surface, which the
## physics, the tyre sound and the rumble keep). Without a glb, on a transparent strip or beyond the terrain the
## wheel's side of the road decides (within the verge rubber, beyond it the node's shoulder surface: 0 rubber, else dirt).
## On VERGE_TRACKS the verge lines decide instead of the texture class (beyond them dirt, within them rubber; snow and
## the fallback keep priority).
## The look does not switch hard at the ground's edge: per wheel a Carry (what the tyre carries, kept per strip key
## across strip breaks) blends the look weights (rubber, dirt, snow) and the rut depth over the distance travelled
## since the last ground change, per from -> to pair (ASPHALT_TO_DIRT ... SNOW_TO_DIRT: a cross-fade, then a share of
## the old look the tyre drags on, fading over a longer distance; see docs/GRAPHICS.md "Skid marks").
## Per vertex: intensity (slide amount, smoothed), ground kind, birth time (slow fade over FADE_TIME towards
## FADE_FLOOR), look weights and rut. A wheel moving more than PIECE_MAX in one frame (reset, teleport) or lifting off
## the road (AIR_GAP) starts a new strip; strip ends taper to nothing over their last segment.
class_name SkidMarks
extends Node3D

# --- geometry ---
const SEG_LEN := 0.5            # m, longest committed segment of a strip (at most one per drawn frame; shorter on bends)
const SEG_MIN := 0.05           # m, shortest segment committed for a bend
const BEND_DEG := 0.25          # an extra point on a node row where the road surface bends by more than this
const PIECE_MAX := 5.0          # m a wheel may move in one frame; more (reset, teleport) starts a new strip
const AIR_GAP := 0.25           # m the drawn contact point may be above the ground (ground_at); higher = in the air, no mark
const TERRAIN_BLEND := 0.5      # m beyond the verge over which the mark's ground goes from the road surface to the terrain
const TERRAIN_SEG := 0.2        # m, ground probe step while a wheel marks beyond the verge
const TERRAIN_TOL := 0.003      # m a chord may leave the probed ground before a point is committed where it bends
const DRAPE_MARGIN := 0.05      # m: a point this much more than half the tyre width inside the verge drapes its vertices
const BOX_X := 0.95             # the box placeholder's wheel positions (no car model)
const BOX_Z := 1.3
# --- intensity and width from the slide amount (car_model.gd slide_f / slide_r, +0x405 / +0x409) ---
const SLIDE_MIN := 60.0         # CarModel.SKID_MIN: the faintest mark
const SLIDE_FULL := 150.0       # the darkest and widest mark from here on
const INTENSITY_MIN := 0.6      # opacity factor at SLIDE_MIN (1 at SLIDE_FULL)
const WIDTH_MIN := 0.75         # width factor (× tyre width) at SLIDE_MIN (1 at SLIDE_FULL)
const INTENSITY_SMOOTH_S := 0.08   # s, time constant of the per-strip smoothing of intensity and width
# --- rolling tracks: a wheel on loose ground without sliding (and the dirt / slush it carries onto asphalt) ---
const ROLL_INTENSITY := 0.5     # opacity factor of a rolling track at speed (skid marks: INTENSITY_MIN ... 1)
const ROLL_SLOW := 0.6          # share of ROLL_INTENSITY at a standstill, rising to 1 at ROLL_SPEED_REF (smoothstep)
const ROLL_SPEED_REF := 20.0    # m/s (the car's drawn speed)
const ROLL_WIDTH := 0.85        # width factor (× tyre width; skid marks WIDTH_MIN ... 1)
const ROLL_RUT := 0.5           # rut shading depth factor (the groove's walls and bottom; skid marks 1)
const ROLL_SEG_LEN := 1.0       # m, longest committed segment of a rolling track (slide share < 0.5; skids SEG_LEN)
const ROLL_BLEND_S := 0.15      # s, time constant of the per-strip smoothing of the slide share (rolling <-> skidding)
## Loose ground within the verge lines takes rolling tracks too (false: only beyond them; TR5's road texture is dirt
## by its colour, rolling tracks would cover the whole road).
const ROLL_WITHIN_VERGE := false
# --- storage ---
const PAGES := 80               # pages in the ring (40 before the rolling tracks)
const MESH_FLAGS := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT \
		| Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT   # the pages' vertex format
const PAGE_SEGS := 512          # segments per page: PAGES × PAGE_SEGS = 40960 of up to SEG_LEN (old: 20000 × 0.4 m)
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
const DUST_COLOR := Color(0.56, 0.47, 0.36)        # dirt the tyre drags onto asphalt: dusty brown, no rut
const DUST_ALPHA := 0.5
const DUST_PATCH := 0.6         # how patchy the dragged dirt is (0 = even)
const SLUSH_COLOR := Color(0.66, 0.68, 0.70)       # snow the tyre drags onto asphalt / dirt: whitish-grey wet trace
const SLUSH_ALPHA := 0.35       # low contrast
const KIND_ASPHALT := 0         # = TrackSurfaces.RUBBER
const KIND_GRAVEL := 1          # = TrackSurfaces.DIRT
const KIND_SNOW := 2            # = TrackSurfaces.SNOW
# --- transitions between grounds (per wheel, over the distance travelled since the wheel reached the new ground) ---
# Per from -> to pair: Vector3(cross-fade m, carry share, carry m). The look weights go from the old look (the
# tyre's state at the edge) to the new ground's look: the share (1 - carry share) over the cross-fade length, the
# carried share over the (longer) carry length (both smoothstep). The rut depth follows the cross-fade (the ground's
# shape changes with the ground, only the colour is carried). Carry m >= cross-fade m when the share is > 0.
const ASPHALT_TO_DIRT := Vector3(0.75, 0.0, 0.0)   # rubber does not stick to gravel: a short cross-fade only
const DIRT_TO_ASPHALT := Vector3(0.5, 0.6, 3.0)    # the tyre drags dirt: dusty brown, fading to pure rubber in 3 m
const ASPHALT_TO_SNOW := Vector3(0.5, 0.3, 1.0)    # ruts at once; the first metre greyed by road grime
const SNOW_TO_ASPHALT := Vector3(0.4, 0.7, 1.5)    # packed snow / slush in the tread: a whitish wet trace, dies fast
const DIRT_TO_SNOW := Vector3(0.6, 0.35, 2.0)      # mud in the tread browns the first snow ruts
const SNOW_TO_DIRT := Vector3(0.6, 0.25, 1.0)      # snow grains lighten the first gravel ruts a little
const PAIR := [[Vector3.ZERO, ASPHALT_TO_DIRT, ASPHALT_TO_SNOW], [DIRT_TO_ASPHALT, Vector3.ZERO, DIRT_TO_SNOW],
		[SNOW_TO_ASPHALT, SNOW_TO_DIRT, Vector3.ZERO]]
const LOOK_W := [Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)]   # look weights (rubber, dirt, snow) per ground
const LOOK_RUT := [0.0, 1.0, 1.0]                  # rut depth per ground
const BLEND_SEG := 0.1          # m, point spacing (and ground probe step) while a wheel's look is changing
const BLEND_STEPS_MAX := 64     # most probes per wheel and frame
## Tracks whose texture classes do not show where the road ends (TR3: grey gravel shoulders look like asphalt to the
## colour rule): beyond the verge lines (TrackRoad.verge_l / verge_r, the yellow debug lines) dirt, within them rubber.
const VERGE_TRACKS := ["TR3"]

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
uniform float rut_tilt; uniform float roll_rut; uniform float snow_imprint; uniform float snow_imprint_depth;
uniform vec3 dust_col : source_color; uniform float dust_alpha; uniform float dust_patch;
uniform vec3 slush_col : source_color; uniform float slush_alpha;
uniform float fade_time; uniform float fade_floor; uniform float wrap_fade;
varying vec4 info;            // intensity, ground kind (0 asphalt, 1 gravel, 2 snow), birth time, slide share
varying vec4 look;            // look weights rubber, dirt, snow (sum 1), rut depth 0 ... 1
%s
void vertex() {
	info = CUSTOM0;
	look = CUSTOM1;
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
	float rut = clamp(look.w, 0.0, 1.0);
	float slide = clamp(info.w, 0.0, 1.0);                         // 0 a rolling track, 1 a skid mark
	float depth = rut * mix(roll_rut, 1.0, slide);                 // a rolling tyre presses a shallower groove
	// a rut (gravel, snow): its walls tilt the normal across the strip (lit from one side, shaded on the other)
	float w = (u - 0.5) * 2.0;
	float wall = smoothstep(0.35, 0.95, abs(w)) * sign(w);
	NORMAL = normalize(NORMAL - TANGENT * wall * rut_tilt * depth);
	float bottom = 1.0 - 0.25 * (1.0 - abs(w)) * depth;          // a little darker in the bottom of the rut
	// rubber (in a rut: road grime pressed into the snow / gravel)
	vec3 c_r = rubber_col; float a_r = rubber_alpha * streak * tread;
	// dirt: a rut in the gravel; without a rut the dust the tyre drags onto the asphalt (patchy, lighter)
	vec3 c_d = mix(dust_col * (0.85 + 0.3 * n), gravel_col * (0.8 + 0.4 * n) * bottom, rut);
	float a_d = mix(dust_alpha * mix(1.0, n, dust_patch) * streak, gravel_alpha * mix(1.0, streak, 0.6), rut);
	// snow: a pressed track with a tread imprint; without a rut the wet whitish trace of the slush the tyre drags
	float imprint = 1.0 - snow_imprint_depth * (0.5 + 0.5 * sin(s * 6.2832 / snow_imprint)) * (1.0 - g);
	vec3 c_s = mix(slush_col * (0.95 + 0.1 * n), snow_col * (0.9 + 0.2 * n) * bottom * imprint, rut);
	float a_s = mix(slush_alpha * streak, snow_alpha, rut);
	// the looks mixed by their weights (premultiplied: a faint look counts less in the colour)
	// rubber on flat ground needs a slide (a rolling tyre leaves none); in a rut it is grime and stays
	float pr = max(look.x, 0.0) * a_r * mix(slide, 1.0, rut); float pd = max(look.y, 0.0) * a_d; float ps = max(look.z, 0.0) * a_s;
	float alpha = pr + pd + ps;
	vec3 col = (c_r * pr + c_d * pd + c_s * ps) / max(alpha, 1e-4);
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
	var cus := PackedFloat32Array()      # 4 per vertex: intensity, ground kind, birth time, slide share
	var look := PackedFloat32Array()     # 4 per vertex: look weights rubber, dirt, snow, rut depth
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
	var kind := 0                        # the ground under the head
	var c: Carry                         # its wheel's look state
	var k := 0.0                         # smoothed slide factor 0 ... 1
	var sl := 1.0                        # smoothed slide share: 1 skidding, 0 rolling (loose ground, carried dirt)
	var ri := ROLL_INTENSITY             # smoothed rolling intensity (ROLL_INTENSITY × the speed factor)
	var t := 0.0                         # clock of its last update (smoothing)
	var head_v := 0.0                    # metres along the strip at the head
	var head_n := Vector3.UP             # the road normal at the head
	var seg := -1                        # road segment of the head
	var head_off := false                # the head is beyond the verge (on the terrain or blending into it)
	var drape := false                   # the head is near or beyond the verge: its vertices are put on the ground
	var pts := PackedVector3Array()      # ground probes since the last committed point (chord test off the road)

## What a wheel's tyre carries: the look weights and the rut depth on its way from one ground to the next. Kept per
## strip key across strip breaks (a skid that stops, a wheel in the air); end(), clear() and a teleport drop it.
class Carry:
	var w := Vector3(1, 0, 0)            # look weights (rubber, dirt, snow) at pos
	var r := 0.0                         # rut depth at pos
	var w0 := Vector3(1, 0, 0)           # weights and rut where the wheel reached the current ground
	var r0 := 0.0
	var ground := 0                      # the ground under the wheel (KIND_*)
	var pair := Vector3.ZERO             # the running transition (PAIR[from][to])
	var d := 1e9                         # m travelled since the wheel reached the current ground
	var end := 0.0                       # d where the running transition ends (look steady from there on)
	var roll := 0.0                      # m rolled since the last marked point (ground not probed)
	var pos := Vector3.ZERO              # where the wheel was last

var pages: Array[Page] = []
var cur := 0                             # the page new points go into
var live := {}                           # car key + "/" + wheel key -> Strip
var carry := {}                          # car key + "/" + wheel key -> Carry
var road: TrackRoad = null               # set_road: the surface under the points (surface_at)
var surfaces: TrackSurfaces = null       # set_road: the look under each wheel (null: no glb, the verge decides)
var verge_rule := false                  # set_road: the track is in VERGE_TRACKS
var clock := 0.0                         # s, the marks' own time (birth times, fades)
var cars := {}                           # car key -> [drawn origin, clock, speed m/s] (the rolling tracks' speed factor)
var mat := ShaderMaterial.new()
var _flush_pending := false
var _warm: MeshInstance3D             # warm_up: an empty mark

func _init() -> void:
	var sh := Shader.new()
	# the road's light() (TrackMaterial.TRACK_LIGHT): the marks take the sun, the lamps and the headlights as the road
	# under them; without the road's gloss (its slot left empty: the marks are matte rubber, gravel, snow)
	sh.code = SHADER % [CarLights.track_light_consts() + TrackMaterial.sun_light_consts(), TrackMaterial.TRACK_LIGHT % ""]
	mat.shader = sh
	mat.render_priority = -10            # first among the transparent things: the marks lie under everything
	var u := {"pull_base": PULL_BASE, "pull_per_m": PULL_PER_M, "normal_lift": NORMAL_LIFT, "edge_soft": EDGE_SOFT,
		"streaks": STREAKS, "streak_len": STREAK_LEN, "streak_depth": STREAK_DEPTH, "tread_grooves": TREAD_GROOVES,
		"tread_width": TREAD_WIDTH, "tread_depth": TREAD_DEPTH, "rubber_col": RUBBER_COLOR, "rubber_alpha": RUBBER_ALPHA, "gravel_col": GRAVEL_COLOR,
		"gravel_alpha": GRAVEL_ALPHA, "snow_col": SNOW_COLOR, "snow_alpha": SNOW_ALPHA, "rut_tilt": RUT_TILT,
		"snow_imprint": SNOW_IMPRINT, "snow_imprint_depth": SNOW_IMPRINT_DEPTH, "fade_time": FADE_TIME,
		"fade_floor": FADE_FLOOR, "wrap_fade": WRAP_FADE_S, "roll_rut": ROLL_RUT, "dust_col": DUST_COLOR, "dust_alpha": DUST_ALPHA,
		"dust_patch": DUST_PATCH, "slush_col": SLUSH_COLOR, "slush_alpha": SLUSH_ALPHA}
	for k in u: mat.set_shader_parameter(k, u[k])
	for i in PAGES:
		var p := Page.new()
		p.pos.resize(PAGE_VERTS); p.nrm.resize(PAGE_VERTS); p.tan.resize(PAGE_VERTS * 4); p.uv.resize(PAGE_VERTS)
		p.cus.resize(PAGE_VERTS * 4); p.look.resize(PAGE_VERTS * 4); p.idx.resize(PAGE_SEGS * 6 + 6 * 64)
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
	cur = 0; live.clear(); carry.clear(); cars.clear()
	flush()

## A new road (null: flat ground): clears every mark; the points lie on its surface, its terrain strips decide the look
## (TrackSurfaces, read from the track's glb on the first load of the track).
func set_road(r: TrackRoad) -> void:
	road = r
	surfaces = TrackSurfaces.for_road(r)
	verge_rule = r != null and VERGE_TRACKS.has(r.track_name.to_upper())
	clear()

## Ends the live strips of car `car_key` (its reset or restart, a new body) and drops what its tyres carry: the marks
## stay, the next skid starts a new strip with the ground's own look.
func end(car_key: String) -> void:
	for k in live.keys():
		if (k as String).begins_with(car_key + "/"): _finish(live[k]); live.erase(k)
	for k in carry.keys():
		if (k as String).begins_with(car_key + "/"): carry.erase(k)
	cars.erase(car_key)

## The look of a mark at point `p` on the road surface of segment `seg`, `lat` m right of the node line, `u` along
## the segment (surface_at): the class of the terrain strip under it (TrackSurfaces); on VERGE_TRACKS the verge lines
## instead (beyond them dirt, within rubber; snow keeps its class); fallback (no glb, a transparent strip, beyond the
## terrain): within the verge rubber, beyond it the shoulder surface of that side (0 rubber, else dirt).
func kind_at(seg: int, p: Vector3, lat: float, u := 0.0) -> int:
	if road == null or seg < 0: return KIND_ASPHALT
	return _kind(seg, lat, u, surfaces.lookup(seg, p) if surfaces != null else -1)

## The look from the class `k` found under the point (TrackSurfaces.lookup; -1 none), see kind_at.
func _kind(seg: int, lat: float, u: float, k: int) -> int:
	var n := road.node(seg)
	if k >= 0 and k != TrackSurfaces.CLEAR:
		if not verge_rule or k == TrackSurfaces.SNOW: return k
		var n1 := road.node(seg + 1)
		if lat < -lerpf(road.verge_l[n], road.verge_l[n1], u) or lat > lerpf(road.verge_r[n], road.verge_r[n1], u):
			return KIND_GRAVEL
		return KIND_ASPHALT
	if lat < -road.verge_l[n]: return KIND_GRAVEL if road.surface_l[n] != 0 else KIND_ASPHALT
	if lat > road.verge_r[n]: return KIND_GRAVEL if road.surface_r[n] != 0 else KIND_ASPHALT
	return KIND_ASPHALT

## The ground of a mark at (x, z), searched from segment `seg`: [segment, point, normal, u, lateral, look, off,
## beyond] (surface_at's five, the look of kind_at, the terrain's share 0 ... 1, m past the verge line or -INF without
## terrain). Within the verge the road surface (surface_at); beyond it the terrain strip under the point
## (TrackSurfaces.lookup, not a transparent one): its height and normal, blended in from the road surface over
## TERRAIN_BLEND past the verge line, so the strip has no step where the road strips and the terrain do not meet
## exactly. No terrain found: the road surface, as on the road.
func ground_at(seg: int, x: float, z: float) -> Array:
	return _ground_from(surface_at(seg, x, z))

## ground_at from the road surface `sf` already found there (surface_at).
func _ground_from(sf: Array) -> Array:
	var sg: int = sf[0]; var u: float = sf[3]; var l: float = sf[4]
	var k := -1; var off := 0.0; var beyond := -INF
	if surfaces != null:
		k = surfaces.lookup(sg, sf[1])
		if k >= 0 and k != TrackSurfaces.CLEAR:
			var n0 := road.node(sg); var n1 := road.node(sg + 1)
			beyond = maxf(l - lerpf(road.verge_r[n0], road.verge_r[n1], u), -l - lerpf(road.verge_l[n0], road.verge_l[n1], u))
			if beyond > 0.0:
				off = smoothstep(0.0, TERRAIN_BLEND, beyond)
				var p: Vector3 = sf[1]
				p.y = lerpf(p.y, surfaces.hit_y, off)
				sf[1] = p
				sf[2] = (sf[2] as Vector3).lerp(surfaces.hit_n, off).normalized()
	sf.append(_kind(sg, l, u, k))
	sf.append(off); sf.append(beyond)
	return sf

## The marks of one car this frame: `t` its drawn body's transform, `mesh` its CarMesh (null: the box's axles),
## `skid_f` / `skid_r` the axles marking (CarModel, the game's condition), `slide_f` / `slide_r` their slide amounts
## (CarModel, 60 ... 150 while marking), `segment` CarModel.segment (-1: unknown; then the body's own plane is used,
## the ground is asphalt and only skids mark). The ground is per wheel (ground_at: the road surface, beyond the verge
## the terrain; its look kind_at), the look blends from it per wheel (Carry, PAIR). A wheel marks while it skids, rolls
## on loose ground or carries dirt / slush onto asphalt (see the header); the rolling tracks' speed factor comes from
## the body's own move between calls.
## Called after the body is placed.
func draw(car_key: String, t: Transform3D, mesh: CarMesh, skid_f: bool, skid_r: bool, slide_f := SLIDE_FULL,
		slide_r := SLIDE_FULL, segment := -1) -> void:
	var body_n := t.basis.y.normalized()
	var roll_i := _roll_intensity(car_key, t.origin)
	for w in wheels(mesh):
		var key: String = car_key + "/" + w[0]
		var s: Strip = live.get(key)
		var tyre_w := float(w[3])
		var p: Vector3 = t * (w[2] as Vector3)
		var skid: bool = skid_f if w[1] else skid_r
		var n := body_n
		var seg := segment
		var kind := KIND_ASPHALT
		var off := 0.0; var drape := false
		var loose := false
		if road != null and segment >= 0:
			var sf := surface_at(s.seg if s != null and s.seg >= 0 else segment, p.x, p.z)
			var past := _past_verge(sf)
			var c0: Carry = carry.get(key)
			if not skid and s == null and past <= 0.0 and not ROLL_WITHIN_VERGE and \
					(c0 == null or c0.ground == KIND_ASPHALT and c0.d >= c0.end):
				_roll(key, p)                         # on the road, nothing carried, not sliding: nothing to probe
				continue
			var g := _ground_from(sf)
			if p.y - (g[1] as Vector3).y > AIR_GAP:      # in the air (above the road or the terrain): no mark
				if s != null: _finish(s); live.erase(key)
				_roll(key, p)
				continue
			seg = g[0]; p = g[1]; n = g[2]; kind = g[5]; off = g[6]; drape = float(g[7]) > -0.5 * tyre_w - DRAPE_MARGIN
			loose = kind != KIND_ASPHALT and (past > 0.0 or ROLL_WITHIN_VERGE)
			if not skid and not loose and not (c0 != null and _carries(c0, p, kind)):
				if s != null: _finish(s); live.erase(key)
				_roll_on(key, p, kind)
				continue
		elif not skid:
			if s != null: _finish(s); live.erase(key)
			_roll(key, p)
			continue
		var target := clampf(((slide_f if w[1] else slide_r) - SLIDE_MIN) / (SLIDE_FULL - SLIDE_MIN), 0.0, 1.0)
		var share := 1.0 if skid else 0.0
		var fwd := t.basis.z.normalized()
		if s != null and s.head_pos.distance_to(p) > PIECE_MAX:   # a reset or teleport: a new strip
			_finish(s); s = null
		if s == null:
			s = Strip.new(); s.c = _carry(key, p, kind); s.k = target; s.kind = kind; s.last = p; s.last_n = n
			s.sl = share; s.ri = roll_i
			s.head_pos = p; s.seg = seg; s.t = clock; s.head_off = off > 0.0; s.drape = drape
			live[key] = s
			_open(s, p, n, fwd, tyre_w, false)
			continue
		var dt := clampf(clock - s.t, 0.0, 0.1)
		var a := 1.0 - exp(-dt / INTENSITY_SMOOTH_S)
		s.k += (target - s.k) * a; s.ri += (roll_i - s.ri) * a
		s.sl += (share - s.sl) * (1.0 - exp(-dt / ROLL_BLEND_S))
		if s.page != cur or pages[s.page].gen != s.gen:   # its page is full (or reused): go on in the current one
			s.last = s.head_pos; s.last_v = s.head_v
			_open(s, s.head_pos, s.last_n, fwd, tyre_w, true)
		var prev_seg := s.seg
		s.seg = seg; s.t = clock
		var c := s.c
		var terrain := off > 0.0 or s.head_off or not s.pts.is_empty()
		if kind == c.ground and c.d >= c.end and not terrain:
			# the look is steady on the road: one step to the tyre (and a point on a bending node row on the way); the
			# head's look is already the ground's
			if road != null and prev_seg >= 0 and seg != prev_seg: _cross(s, prev_seg, seg, p, n, fwd, tyre_w, false)
			c.pos = p
			s.drape = drape
			_step(s, p, n, fwd, tyre_w, false, false)
			if drape: _drape(s.page, s.head, s.seg)
			continue
		if road == null or prev_seg < 0:
			_carry_to(c, p, kind); s.kind = kind
			_step(s, p, n, fwd, tyre_w)
			continue
		# the look is changing (or the ground under the tyre did), or the wheel is off the road: probe the ground every
		# BLEND_SEG (TERRAIN_SEG) along the move. While the look changes a point is committed at each probe, so the
		# blend is drawn smoothly and starts where the wheel reaches the new ground; on the terrain a point is committed
		# where the chord from the last point would leave the probed ground by more than TERRAIN_TOL (where it bends)
		var from := s.head_pos
		var step_len := BLEND_SEG if kind != c.ground or c.d < c.end else TERRAIN_SEG
		var steps := clampi(ceili(Vector2(p.x - from.x, p.z - from.z).length() / step_len), 1, BLEND_STEPS_MAX)
		var cs := prev_seg
		for i in range(1, steps + 1):
			var q := p; var qn := n; var qs := seg; var qk := kind; var qo := off; var qd := drape
			if i < steps:
				var x := from.lerp(p, float(i) / steps)
				var g := ground_at(cs, x.x, x.z)
				qs = g[0]; q = g[1]; qn = g[2]; qk = g[5]; qo = g[6]; qd = float(g[7]) > -0.5 * tyre_w - DRAPE_MARGIN
			if qs != cs: _cross(s, cs, qs, q, qn, fwd, tyre_w, true)
			cs = qs
			var changing := qk != c.ground or c.d < c.end
			if not changing and not s.pts.is_empty() and _leaves(s, q):
				_step(s, s.head_pos, s.head_n, fwd, tyre_w, true)    # the chord would leave the ground: a point here
			_carry_to(c, q, qk); s.kind = qk
			s.head_off = qo > 0.0; s.drape = qd
			_step(s, q, qn, fwd, tyre_w, changing)
			if s.last != q and (s.head_off or not s.pts.is_empty()): s.pts.append(q)
		if s.drape: _drape(s.page, s.head, s.seg)
		if not skid and not loose and c.ground == KIND_ASPHALT and c.d >= c.end:
			_finish(s); live.erase(key)              # the carried dirt / slush is gone: the rolling track ends
	_request_flush()

## Metres the road surface point `sf` (surface_at) lies beyond the nearer verge line (negative: within the verge).
func _past_verge(sf: Array) -> float:
	var sg: int = sf[0]; var u: float = sf[3]; var l: float = sf[4]
	var n0 := road.node(sg); var n1 := road.node(sg + 1)
	return maxf(l - lerpf(road.verge_r[n0], road.verge_r[n1], u), -l - lerpf(road.verge_l[n0], road.verge_l[n1], u))

## The rolling tracks' intensity for car `car_key` whose drawn body is at `o` now: ROLL_INTENSITY × the speed factor
## (ROLL_SLOW at a standstill, 1 from ROLL_SPEED_REF, smoothstep), the speed from the body's move since the last call
## (kept when the clock has not moved or stood longer than 0.25 s; ROLL_SPEED_REF before the first move).
func _roll_intensity(car_key: String, o: Vector3) -> float:
	var e: Array = cars.get(car_key, [])
	var v := ROLL_SPEED_REF
	if not e.is_empty():
		v = e[2]
		var dt: float = clock - float(e[1])
		if dt > 1e-4:
			if dt <= 0.25: v = (o - (e[0] as Vector3)).length() / dt
			cars[car_key] = [o, clock, v]
	else:
		cars[car_key] = [o, clock, v]
	return ROLL_INTENSITY * lerpf(ROLL_SLOW, 1.0, smoothstep(0.0, ROLL_SPEED_REF, v))

## Whether Carry `c`, moved on to `p` on ground `kind`, still carries dirt / slush there: only onto asphalt, while
## the transition to asphalt runs (the one running, or the one starting at `p`).
func _carries(c: Carry, p: Vector3, kind: int) -> bool:
	if kind != KIND_ASPHALT: return false
	var l := c.pos.distance_to(p)
	if l > PIECE_MAX: return false
	if c.ground == kind: return c.d + c.roll + l < c.end
	var pr: Vector3 = PAIR[c.ground][kind]
	return pr.y > 0.0 or pr.x > 0.0

## Wheel `key` moves to `p` on ground `kind` without marking (probed): its Carry (if any) follows the ground there.
func _roll_on(key: String, p: Vector3, kind: int) -> void:
	var c: Carry = carry.get(key)
	if c == null: return
	if c.pos.distance_to(p) > PIECE_MAX: carry.erase(key); return
	c.d += c.roll; c.roll = 0.0
	_carry_to(c, p, kind)

## The Carry of wheel `key` as it starts a strip at `p` on ground `kind`: the kept one, moved on by the distance rolled
## since its last marked point (unprobed: if the ground changed, it changed where the wheel stopped marking), or a
## fresh one with the ground's own look (none kept, or a teleport).
func _carry(key: String, p: Vector3, kind: int) -> Carry:
	var c: Carry = carry.get(key)
	if c == null or c.pos.distance_to(p) > PIECE_MAX:
		c = Carry.new(); c.ground = kind; c.w = LOOK_W[kind]; c.r = LOOK_RUT[kind]; c.w0 = c.w; c.r0 = c.r; c.pos = p
		carry[key] = c
		return c
	var rolled := c.roll + c.pos.distance_to(p)
	c.roll = 0.0; c.pos = p
	if kind == c.ground:
		c.d += rolled
	else:
		_ground(c, kind); c.d = rolled
	_blend(c)
	return c

## Wheel `key` moves to `p` without marking: its Carry (if any) remembers the distance (a teleport drops it).
func _roll(key: String, p: Vector3) -> void:
	var c: Carry = carry.get(key)
	if c == null: return
	var l := c.pos.distance_to(p)
	if l > PIECE_MAX: carry.erase(key); return
	c.roll += l; c.pos = p

## Carry `c` moves to `q` (marking) on ground `kind`: the distance counts, a new ground starts a transition there.
func _carry_to(c: Carry, q: Vector3, kind: int) -> void:
	var was := c.d < c.end
	c.d += c.pos.distance_to(q); c.pos = q
	if kind != c.ground:
		if was: _blend(c)
		_ground(c, kind)
		_blend(c)
	elif was: _blend(c)

## Carry `c` reaches ground `kind`: the transition from its current look (PAIR[old][new]) starts here.
func _ground(c: Carry, kind: int) -> void:
	c.w0 = c.w; c.r0 = c.r; c.pair = PAIR[c.ground][kind]; c.ground = kind; c.d = 0.0
	c.end = maxf(c.pair.x, c.pair.z if c.pair.y > 0.0 else 0.0)

## Carry `c`'s look at its distance d on its ground: from (w0, r0) to the ground's look, the share 1 - carry share
## over the cross-fade length, the carried share over the carry length (smoothstep each); the rut over the cross-fade.
func _blend(c: Carry) -> void:
	var tw: Vector3 = LOOK_W[c.ground]; var tr: float = LOOK_RUT[c.ground]
	if c.d >= c.end: c.w = tw; c.r = tr; return
	var pr := c.pair
	var x := smoothstep(0.0, pr.x, c.d)
	var f := (1.0 - pr.y) * (1.0 - x)
	if pr.y > 0.0: f += pr.y * (1.0 - smoothstep(0.0, pr.z, c.d))
	c.w = tw + (c.w0 - tw) * f; c.r = tr + (c.r0 - tr) * (1.0 - x)

## Whether the chord from strip `s`'s last committed point to `q` leaves the ground probed since that point (s.pts)
## by more than TERRAIN_TOL (the terrain bends in between).
func _leaves(s: Strip, q: Vector3) -> bool:
	var a := s.last
	var d := Vector2(q.x - a.x, q.z - a.z)
	var l2 := d.length_squared()
	if l2 < 1e-8: return false
	for r in s.pts:
		var t := clampf(Vector2(r.x - a.x, r.z - a.z).dot(d) / l2, 0.0, 1.0)
		if absf(r.y - lerpf(a.y, q.y, t)) > TERRAIN_TOL: return true
	return false

## The strip's head moved from segment `a` to `b` (neighbours): where the road surface bends there by more than
## BEND_DEG, a point is committed on the node row between them (the kink of the road), so no chord cuts through a
## crest or hangs over a dip.
func _cross(s: Strip, a: int, b: int, p: Vector3, n: Vector3, fwd: Vector3, tyre_w: float, probe: bool) -> void:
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
	var g := ground_at(nb, q.x, q.z)
	q.y = (g[1] as Vector3).y
	var kind: int = g[5] if probe else s.kind   # probe: the look is changing, the ground may too
	_carry_to(s.c, q, kind); s.kind = kind
	_step(s, q, (s.head_n + n).normalized(), fwd, tyre_w, true)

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

## Moves strip `s`'s head to `p` (its look: s.kind, s.c) and commits it when the segment is long enough (or `force`).
## `look` false: the head's ground and look are already s.kind / s.c (steady), only its place changes.
func _step(s: Strip, p: Vector3, n: Vector3, fwd: Vector3, tyre_w: float, force := false, look := true) -> void:
	var d := p - s.last; d -= n * d.dot(n)
	var l := d.length()
	var dir := d / l if l > 1e-3 else fwd
	var v := s.last_v + l
	_set_pair(s.page, s.head, p, n, dir, tyre_w, s, v, true, look)
	s.head_pos = p; s.head_v = v; s.head_n = n
	if l >= (SEG_LEN if s.sl >= 0.5 else ROLL_SEG_LEN) or (force and l >= SEG_MIN):
		s.last = p; s.last_n = n; s.last_v = v; s.pts.clear()
		var pg := pages[cur]
		if pg.nv + 2 > PAGE_VERTS or pg.ni + 6 > pg.idx.size():
			_next_page(); _open(s, p, n, dir, tyre_w, true)
			return
		if s.drape: _drape(s.page, s.head, s.seg)      # the head pair stays here as the committed point
		var h := pg.nv
		_set_pair(cur, h, p, n, dir, tyre_w, s, v)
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
	s.pts.clear()
	var a := pg.nv
	_set_pair(cur, a, p, n, dir, tyre_w, s, v, cont)
	_set_pair(cur, a + 2, p, n, dir, tyre_w, s, v)
	if s.drape: _drape(cur, a, s.seg); _drape(cur, a + 2, s.seg)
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

## The left and right vertex of a point of strip `s` (its intensity, ground and look now; `on` false: intensity 0, a
## tapered strip end).
func _set_pair(page: int, i: int, p: Vector3, n: Vector3, dir: Vector3, tyre_w: float, s: Strip, v: float,
		on := true, look := true) -> void:
	var pg := pages[page]
	var across := n.cross(dir).normalized()
	var hw := 0.5 * tyre_w * lerpf(ROLL_WIDTH, lerpf(WIDTH_MIN, 1.0, s.k), s.sl)
	var inten := lerpf(s.ri, lerpf(INTENSITY_MIN, 1.0, s.k), s.sl) if on else 0.0
	var kind := s.kind; var lw := s.c.w if look else Vector3.ZERO; var lr := s.c.r if look else 0.0
	for j in 2:
		var q := i + j
		pg.pos[q] = p + across * (hw if j == 1 else -hw)
		pg.nrm[q] = n
		pg.tan[q * 4] = across.x; pg.tan[q * 4 + 1] = across.y; pg.tan[q * 4 + 2] = across.z; pg.tan[q * 4 + 3] = 1.0
		pg.uv[q] = Vector2(float(j), v)
		pg.cus[q * 4] = inten; pg.cus[q * 4 + 2] = clock; pg.cus[q * 4 + 3] = s.sl
		if look:
			pg.cus[q * 4 + 1] = float(kind)
			pg.look[q * 4] = lw.x; pg.look[q * 4 + 1] = lw.y; pg.look[q * 4 + 2] = lw.z; pg.look[q * 4 + 3] = lr
	pg.dirty = true

## The left and right vertex at `i` in page `page` put on the ground under them where that is (blending into) the
## terrain (ground_at, searched from segment `seg`): across a bending terrain or the verge blend the strip's plane
## would leave it. On the road surface they stay as placed.
func _drape(page: int, i: int, seg: int) -> void:
	var pg := pages[page]
	for j in 2:
		var v := pg.pos[i + j]
		var g := ground_at(seg, v.x, v.z)
		if float(g[6]) > 0.0: v.y = (g[1] as Vector3).y; pg.pos[i + j] = v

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
		a[Mesh.ARRAY_CUSTOM1] = p.look.slice(0, p.nv * 4)
		a[Mesh.ARRAY_INDEX] = p.idx.slice(0, p.ni)
		p.mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, MESH_FLAGS)

## The marks' material drawn once ahead of the first mark (main.gd _warm_up; `on` for a few drawn frames, then off): a triangle
## without area in the pages' vertex format, no page and no strip touched.
func warm_up(on: bool) -> void:
	if _warm != null: _warm.queue_free(); _warm = null
	if not on: return
	var a := []; a.resize(Mesh.ARRAY_MAX)
	var f := PackedFloat32Array(); f.resize(12)
	a[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
	a[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP])
	a[Mesh.ARRAY_TANGENT] = PackedFloat32Array([1, 0, 0, 1, 1, 0, 0, 1, 1, 0, 0, 1])
	a[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	a[Mesh.ARRAY_CUSTOM0] = f; a[Mesh.ARRAY_CUSTOM1] = f
	a[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2])
	var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, MESH_FLAGS)
	_warm = MeshInstance3D.new(); _warm.name = "warm"; _warm.mesh = m; _warm.material_override = mat
	_warm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_warm.extra_cull_margin = 16384.0       # drawn wherever the camera is
	add_child(_warm)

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
