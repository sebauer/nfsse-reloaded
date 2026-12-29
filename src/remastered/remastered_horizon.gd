## Remastered, the distant landscape (Reloaded only, EXPERIMENTAL; with --remastered, own switch: panel "Distant
## landscape", --nohorizon; docs/GRAPHICS.md "Remastered"): the game's world ends at the outer edge of the track's
## terrain strips, some 50 ... 150 m beside the road; what lies beyond is the horizon picture, which Remastered
## replaces by a sky. Here the land goes on: a terrain mesh from the track's own edge out to `reach` (15 km), with
## hills, a mountain skyline, far tree cards and (where the track's table places one) a town of simple tower blocks,
## all fading into the sky by distance (aerial perspective). Table entry "horizon" of data/remastered/<T>.json (see CL1.json).
##
## Where the mountains stand: silhouette() reads the skyline's elevation per heading out of the game's horizon
## picture (gamedata/tracks/<T>/<T>_horizon.png + .json, mapped as main.gd HORIZON_SHADER maps it) and the far ridge is raised
## to it; a table "profile" ([[heading, elevation], ...] in degrees, the game's heading: 0 = +z, growing towards the game's +x = Reloaded's -x)
## adds to it, or stands alone where the picture shows no land at all (the coastal tracks: sea and sky all round).
##
## Three layers, all with the same shader in world space (so they cannot differ in colour where they overlap):
##   - the skirt: a strip that starts at the very vertices of the track's outer terrain edge (no gap; at the foot of a
##     wall such as a fence, not its top: _track_edges; also at the foot of the painted tree walls that are not
##     drawn, where it is the floor of RemasteredForest's forest: skirt_vertices, forest_quads) and reaches
##     SKIRT m outwards along rays that stop where another part of the track's edge is nearer (inner bends), around
##     the open ends of the road too;
##   - the near grid (NEAR_CELL m) around the track, cut away within GRID_CLEAR m of the track's terrain and lying a
##     little lower than the skirt where the two overlap (SINK), so there is nothing coplanar;
##   - the far grid (FAR_CELL m) out to the reach, cut away under the near grid.
## The track itself: the cameras' far plane goes out to the landscape's end, but the track's own meshes (thousands:
## strips, props) are still drawn only up to TRACK_FAR m (a visibility range on each, taken off again without the
## landscape), as the game's far plane had it: further away a stand-in of the track's terrain is drawn instead, a
## coarse strip from edge to edge in the landscape's material, in pieces of PROXY_NODES nodes. So the far shore of a
## bay is land and not a hole, at no cost in draw calls, and in one haze.
## Height: _field(). At the track it is the edge's own height (the lower envelope of the edge vertices), further out
## that fades to a base level, plus rolling hills and the skyline's mountains (ridged noise, at most the skyline's
## elevation seen from the nearest part of the road). Towards a sea (RemasteredOcean's mask and coast line) the land
## comes down to a beach and dips under the water plane; nothing is built beside the track where its outermost
## strip is the sea.
## Visual only, far beyond the road's walls: no collision, nothing of the track is changed.
##
## main.gd keeps one instance (`remastered_horizon`): apply() after RemasteredOcean.apply and RemasteredProps.apply, set_sky()
## with the sea's, update() every frame (the haze follows the scene's), far() for the cameras' far plane.
class_name RemasteredHorizon
extends RefCounted

const REACH := 15000.0           # m beyond the track the land reaches (table "reach")
const RIDGE := 7000.0            # m from the road where the skyline's ridge stands (table "ridge")
const HILLS := 110.0             # m: height of the rolling hills (table "hills")
const SKIRT := 190.0             # m the skirt reaches from the track's edge
const SKIRT_ROWS := [0.0, 0.06, 0.16, 0.34, 0.62, 1.0]   # its rows, fractions of a ray's length
const SKIRT_MIN := 30.0          # m: no ray is shorter
const WALL_STEEP := 0.2          # an outer strip rising more than WALL_RISE m with less than this m across per m up is a wall:
const WALL_STEEP_RUN := 0.35     # ... up to this where it continues a wall (its leaning ends); CL1's cliffs: 0.25 at the steepest node, 1+ mostly
const WALL_RISE := 1.0
const WALL_STRIPS := 3           # strips per side walked inwards over walls to their foot
const GRID_CLEAR := 25.0         # m around the track's terrain where the grids are cut away
const SINK := 3.0                # m the near grid lies below the field under the skirt
const SINK_FAR := 8.0            # m the far grid lies below it under the near grid
const NEAR_CELL := 64.0          # m per cell of the near grid
const NEAR_REACH := 2300.0       # m around the track it covers
const FAR_CELL := 192.0          # m per cell of the far grid
const BASE_FADE := 1800.0        # m over which the track edge's height fades to the base level
const BEACH := 900.0             # m from the sea over which the land comes down to the beach
const SEA_KEEP := 700.0          # m into the sea the grids go on under the water
const BEACH_OUT := 40.0          # m into the sea mask where the beach meets the water, near the track
const BEACH_OUT_FAR := 200.0     # ... far out (the far mask has RemasteredOcean.FAR_TEXEL m per texel)
const HAZE_K := 0.3              # × the track's own haze density while the landscape is shown (SceneLight.haze_far; table "haze")
const AERIAL_FAR := 0.00008      # haze density per m far out (near the camera: the scene's own haze)
const AERIAL_HAND := 8000.0      # m over which the scene's density hands over to AERIAL_FAR
const AERIAL_BLUE := 0.1         # how much bluer than the sky's horizon the haze is at middle distances
const TRACK_FAR := 3000.0        # m: the track's own meshes are drawn up to here (the game's far plane), a stand-in of its terrain beyond
const PROXY_NODES := 16          # road nodes per piece of that stand-in
const PROXY_SINK := 1.5          # m it lies below the track's terrain (both are drawn for a moment where they change over)
const TREE_REACH := 2600.0       # m from the track up to which tree cards stand (table "trees": "reach")
const WALL_TREES := 3.0          # trees right behind a painted tree wall, per 6 m of wall (table "trees": "behind_walls")
const FLOOR_H := 3.3             # m per floor of a town's blocks (windows)

## The aerial perspective shared by the three shaders: how much of the horizon's colour lies over a point at
## `world_pos`, and that colour. Optical depth: the scene's own haze density near the camera (what Godot's fog puts
## on the track; these materials are fog_disabled and do it themselves), handing over to a thin far density, so a
## ridge at 10 km is a pale blue shape and not gone. The scene's haze was made for a world of 3 km with a painted
## horizon behind it (0.0006 / m: 83 % at 3 km); with the landscape the track's own haze is × HAZE_K (main.gd puts
## haze_k() into SceneLight.haze_far; the fog zones' mist keeps its density), or the track's far parts, which the
## cameras now see too, would stand as pale shapes before darker land behind them. The colour: the scene's haze colour near, the sky just above the
## horizon behind the point far out (several taps of the HDRI: its clouds must not show through the land), a little
## bluer at middle distances. `rim` (the land's outer edge) pulls it to the sky altogether.
const AERIAL := """
uniform sampler2D pano : filter_linear, repeat_enable;
uniform float yaw = 0.0;
uniform float exposure = 1.0;
uniform float knee = 0.7;
uniform mat3 grade = mat3(1.0);
uniform float gamma = 1.0;
uniform bool has_sky = false;
uniform vec3 haze_col : source_color = vec3(0.6, 0.65, 0.72);
uniform float haze_dens = 0.0006;
uniform vec3 aerial = vec3(0.00008, 8000.0, 0.1);     // far density, hand-over distance, blue shift
vec3 sky_tap(vec2 dir, float up) {
	vec3 d = normalize(vec3(dir.x, up, dir.y));
	vec3 c = pow(max(grade * textureLod(pano, vec2(atan(d.x, -d.z) / TAU + 0.5 + yaw, acos(clamp(d.y, -1.0, 1.0)) / PI), 0.0).rgb, vec3(0.0)) * exposure, vec3(gamma));
	float m = max(c.r, max(c.g, c.b));
	if (m > knee) c *= (knee + (1.0 - knee) * (1.0 - exp(-(m - knee) / (1.0 - knee)))) / m;
	return c;
}
vec4 aerial_mix(vec3 world_pos, vec3 cam, float rim) {
	vec3 v = world_pos - cam;
	float dist = length(v);
	float tau = aerial.x * dist + max(haze_dens - aerial.x, 0.0) * aerial.y * (1.0 - exp(-dist / aerial.y));
	float a = max(1.0 - exp(-tau), rim);
	vec3 hz = haze_col;
	if (has_sky) {
		vec2 d = normalize(v.xz);
		vec2 s = vec2(-d.y, d.x);
		vec3 c = sky_tap(d, 0.03) + sky_tap(d + s * 0.07, 0.025) + sky_tap(d - s * 0.07, 0.025)
			+ sky_tap(d + s * 0.15, 0.035) + sky_tap(d - s * 0.15, 0.035);
		hz = mix(haze_col, c * 0.2, smoothstep(5000.0, 12000.0, dist));
	}
	hz *= mix(vec3(1.0), mix(vec3(1.0 - aerial.z, 1.0 - 0.45 * aerial.z, 1.0 + 0.2 * aerial.z), vec3(1.0), a * a), smoothstep(3000.0, 9000.0, dist));
	return vec4(hz, a);
}
"""

## The land. Colour by slope and height: grass, dry grass in patches, rock on steep faces, sand at sea level, dark
## woods where the tree mask is (the same mask the tree cards are scattered by); the colours are the track's own
## (the mean of its grass and rock textures: apply), the photographed sets give the grain near the camera (their mip
## levels average it away further out). Relief the mesh is too coarse for: a normal from three scales of noise.
## Light: TrackMaterial's light() (the sun and the car lights as on the track's terrain).
const SHADER := """
shader_type spatial;
render_mode cull_disabled, fog_disabled, diffuse_burley, specular_schlick_ggx;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D grass_alb : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_alb : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 grass_mean = vec3(0.3, 0.24, 0.1);
uniform vec3 rock_mean = vec3(0.23, 0.15, 0.08);
uniform vec3 col_grass : source_color = vec3(0.3, 0.36, 0.16);
uniform vec3 macro_dry = vec3(1.0);     // the grass: x its colour in the dry patches, as the track's grass (sets.json "macro")
uniform vec3 macro_lush = vec3(1.0);    // ... and in the others
uniform float macro_m = 420.0;
uniform vec3 col_rock : source_color = vec3(0.42, 0.38, 0.33);
uniform vec3 col_wood : source_color = vec3(0.12, 0.2, 0.09);
uniform vec3 col_sand : source_color = vec3(0.72, 0.66, 0.5);
uniform float sea_level = -1000.0;
uniform float relief = 1.0;
uniform float wood_k = 1.0;
%s
varying vec3 world_p;
varying vec3 world_n;
varying float rim;
varying float edge_wood;
void vertex() {
	world_p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_n = MODEL_NORMAL_MATRIX * NORMAL;
	rim = COLOR.r;
	edge_wood = COLOR.g;
}
float nz(vec2 p) { return texture(noise_tex, p).r; }
float bumps(vec2 p) { return 55.0 * nz(p / 1900.0) + 14.0 * nz(p / 430.0 + vec2(0.3, 0.7)) + 2.5 * nz(p / 61.0 + vec2(0.6, 0.1)); }
void fragment() {
	vec3 to_cam = CAMERA_POSITION_WORLD - world_p;
	float dist = length(to_cam);
	vec2 p = world_p.xz;
	vec3 n = normalize(world_n);
	if (n.y < 0.0) n = -n;
	vec3 an = abs(n);
	float steep = smoothstep(0.35, 0.6, 1.0 - an.y);
	vec2 side = an.x > an.z ? vec2(world_p.z, world_p.y) : vec2(world_p.x, world_p.y);    // a cliff's rock: from the side
	float e = 6.0 + dist * 0.01;
	float h0 = bumps(p);
	n = normalize(n + relief * vec3(h0 - bumps(p + vec2(e, 0.0)), 0.0, h0 - bumps(p + vec2(0.0, e))) / e);
	float slope = 1.0 - n.y;
	float n_a = nz(p / 97.0 + vec2(0.11, 0.53));
	float n_c = nz(p / 211.0 + vec2(0.41, 0.87));
	// the sets' grain, two scales, as a factor around 1
	float near = 1.0 - smoothstep(60.0, 420.0, dist);
	vec2 p2 = vec2(p.x * 0.966 - p.y * 0.259, p.x * 0.259 + p.y * 0.966);
	vec3 dg = mix(texture(grass_alb, p2 / 37.0).rgb, texture(grass_alb, p / 5.5).rgb, near) / max(grass_mean, vec3(0.02));
	vec3 dr = mix(mix(texture(rock_alb, p2 / 53.0).rgb, texture(rock_alb, p / 9.0).rgb, near),
		mix(texture(rock_alb, side / 41.0).rgb, texture(rock_alb, side / 9.0).rgb, near), steep) / max(rock_mean, vec3(0.02));
	dg = clamp(mix(vec3(1.0), dg, 0.8), vec3(0.4), vec3(1.9));
	dr = clamp(mix(vec3(1.0), dr, 0.8), vec3(0.4), vec3(1.9));
	float dry = macro_patch(noise_tex, p, macro_m);     // the track's own golden-dry and green patches, continued
	float wood = wood_k * smoothstep(0.50, 0.60, nz(p / 2300.0) * 0.7 + nz(p / 610.0 + vec2(0.3, 0.3)) * 0.3)
		* (1.0 - smoothstep(0.16, 0.3, slope));
	wood = max(wood, smoothstep(0.25, 0.6, edge_wood + (n_a - 0.5) * 0.3));          // behind the track's painted tree walls
	float rock = smoothstep(0.17, 0.33, slope + (n_a - 0.5) * 0.14) * (1.0 - 0.85 * smoothstep(0.3, 0.7, edge_wood));
	float sand = 1.0 - smoothstep(1.2, 4.5, world_p.y - sea_level + (n_a - 0.5) * 3.0);
	vec3 col = col_grass * mix(macro_lush, macro_dry, dry) * dg;
	col = mix(col, col_wood * mix(vec3(1.0), dg, 0.5), wood * mix(0.55, 1.0, max(smoothstep(700.0, 2200.0, dist), edge_wood)));
	col = mix(col, col_rock * dr, rock);
	col = mix(col, col_sand * mix(vec3(1.0), dg, 0.3), sand);
	col *= 0.86 + 0.28 * n_c;
	vec4 ae = aerial_mix(world_p, CAMERA_POSITION_WORLD, rim);
	if (PROJECTION_MATRIX[3][3] > 0.5) ae = vec4(0.0);   // SDFGI's voxel pass (sdfgi.gd): the land's colour, no haze as light
	ALBEDO = col * (1.0 - ae.a);
	EMISSION = ae.rgb * ae.a;
	ROUGHNESS = 1.0; SPECULAR = 0.0; METALLIC = 0.0;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}
%s
"""

## A far tree: the plant models' baked pictures (RemasteredProps.impostor) on cards that turn to the view, as
## RemasteredProps.IMPOSTOR_SHADER, with the aerial perspective instead of the scene's fog.
const TREE_SHADER := """
shader_type spatial;
render_mode cull_disabled, fog_disabled, world_vertex_coords%s;
uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float size = 10.0;
uniform float alpha_far = 0.2;
uniform vec3 tint = vec3(1.0);
%s
varying vec3 n_world;
varying vec3 w_pos;
void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 up = MODEL_MATRIX[1].xyz;
	float s = length(up); up /= s;
	// towards the camera's place (not against its view direction: the cards must not turn when the camera pans)
	vec3 to_view = PROJECTION_MATRIX[3][3] > 0.5 ? INV_VIEW_MATRIX[2].xyz : CAMERA_POSITION_WORLD - origin;
	vec3 right = normalize(cross(up, to_view));
	VERTEX = origin + (right * (UV.x - 0.5) + up * (1.0 - UV.y)) * size * s;
	n_world = normalize(up * 0.8 + cross(right, up) * 0.6);
	NORMAL = n_world;
	w_pos = VERTEX;
}
void fragment() {
	float lod;
	vec4 c = card_texel(tex, UV, card_bias, lod);
	vec4 ae = aerial_mix(w_pos, CAMERA_POSITION_WORLD, 0.0);
	ALBEDO = c.rgb * tint * (1.0 - ae.a);
	EMISSION = ae.rgb * ae.a;
	ALPHA = c.a; ALPHA_SCISSOR_THRESHOLD = mix(0.5, alpha_far, clamp(lod / 4.0, 0.0, 1.0));
	ALPHA_ANTIALIASING_EDGE = %.3f;
	ROUGHNESS = 1.0; SPECULAR = 0.0;            // matte, as RemasteredForest's trees: one shading for all woods
	NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);
}
"""

## A town's block: a box (one MultiMesh instance each: its size is the instance's scale, INSTANCE_CUSTOM = random
## numbers), windows drawn by the shader: FLOOR_H m per floor, bays of 3 ... 4.4 m, glass darker and smoother than the
## wall, some panes brighter (blinds, the sky's reflection); averaged out where a window gets smaller than a pixel.
const CITY_SHADER := """
shader_type spatial;
render_mode fog_disabled, diffuse_burley;
uniform float floor_h = 3.3;
%s
varying vec3 w_pos;
varying vec3 local;
varying vec3 l_n;
varying vec3 scale;
varying vec4 rnd;
void vertex() {
	scale = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	local = VERTEX * scale;
	l_n = NORMAL;
	rnd = INSTANCE_CUSTOM;
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
void fragment() {
	vec3 wall = mix(mix(vec3(0.62, 0.58, 0.52), vec3(0.74, 0.73, 0.7), rnd.x), mix(vec3(0.5, 0.4, 0.33), vec3(0.42, 0.46, 0.5), rnd.y), step(0.62, rnd.z));
	vec3 col = wall;
	float rough = 0.9, spec = 0.1;
	if (abs(l_n.y) > 0.5) {
		col = vec3(0.33, 0.33, 0.34);
	} else {
		float bay = mix(3.0, 4.4, rnd.w);
		vec2 q = vec2((abs(l_n.x) > 0.5 ? local.z : local.x) / bay, (local.y + scale.y * 0.5) / floor_h);
		vec2 f = fract(q);
		vec2 fw = max(fwidth(q), vec2(1e-4));
		float glass_share = mix(0.34, 0.62, rnd.y);
		float win = smoothstep(0.5 - 0.5 * sqrt(glass_share) - fw.x, 0.5 - 0.5 * sqrt(glass_share) + fw.x, 0.5 - abs(f.x - 0.5))
			* smoothstep(0.24 - fw.y, 0.24 + fw.y, f.y) * (1.0 - smoothstep(0.80 - fw.y, 0.80 + fw.y, f.y));
		win = mix(win, glass_share * 0.56, smoothstep(0.35, 0.9, max(fw.x, fw.y)));       // smaller than a pixel: the mean
		win *= step(1.0, q.y);                                                            // the ground floor: wall
		float pane = hash(floor(q) + rnd.xy * 71.0);
		vec3 glass = mix(vec3(0.05, 0.07, 0.09), vec3(0.3, 0.36, 0.42), step(0.8, pane) * 0.8 + pane * 0.2);
		col = mix(wall, glass, win);
		rough = mix(0.9, 0.12, win); spec = mix(0.1, 0.6, win);
	}
	vec4 ae = aerial_mix(w_pos, CAMERA_POSITION_WORLD, 0.0);
	ALBEDO = col * (1.0 - ae.a);
	EMISSION = ae.rgb * ae.a;
	ROUGHNESS = rough; SPECULAR = spec * (1.0 - ae.a); METALLIC = 0.0;
}
"""

var enabled := true              # the panel's "Distant landscape" (--nohorizon)
var active := false              # the current track has its landscape
var nodes: Array[Node3D] = []    # what was added to the scene (verify scripts)
var mats: Array[ShaderMaterial] = []
var stats := {}                  # numbers of the current build (verify scripts, the report)
var samples := PackedVector3Array()   # of every 5th grid vertex: (x, height over the sea, distance from the sea; below 0: in it) (verify scripts)
var el := PackedFloat32Array()   # skyline elevation per degree of heading (the game's heading), degrees
var _far := 3000.0

# the track, as _field() needs it
var _n := 0
var _closed := false
var _pos := PackedVector2Array()         # road nodes (x, z)
var _left := PackedVector2Array()        # unit vector to the left at each node
var _e_l := PackedFloat32Array()         # lateral distance of the terrain's edge, left and right
var _e_r := PackedFloat32Array()
var _env_l := PackedFloat32Array()       # lower envelope of the edge's height
var _env_r := PackedFloat32Array()
var _pre_l := PackedFloat32Array()       # running sums of the envelopes (means over a stretch of road)
var _pre_r := PackedFloat32Array()
var _sea_l := PackedByteArray()          # per node: the outermost strip on that side is the sea
var _sea_r := PackedByteArray()
var _has_sea := false
var _wood_l := PackedFloat32Array()      # per node: the outermost strip is a painted tree wall (table "woods_behind"), 0 ... 1
var _wood_r := PackedFloat32Array()
var _q_wood := 0.0                       # _field(): how wooded the land is here for that reason
var _wall_trees := WALL_TREES
var _edge_trees := PackedVector3Array()  # places of trees right behind such walls (_skirt)
var _forest_l := PackedByteArray()       # per node: the outermost strip is a tree wall the forest replaces (RemasteredForest: table "forest")
var _forest_r := PackedByteArray()
var _rise_l := PackedFloat32Array()      # ... and how high that wall stood (m)
var _rise_r := PackedFloat32Array()
var _c_forest := PackedFloat32Array()    # per chain vertex: that height, 0 = no forest starts here (_chain)
## The forest's ground (RemasteredForest.apply): the skirt's vertices (SKIRT_ROWS.size() per chain vertex, from the
## track's edge outwards), the pairs of chain vertices between which a forest stands ([first, second, ...]) and,
## per chain vertex, how high the tree wall stood there.
var skirt_vertices := PackedVector3Array()
var forest_quads := PackedInt32Array()
var forest_rise := PackedFloat32Array()
var _near_sea := Rect2()                 # RemasteredOcean's near plane (fine mask)
var _cap := [[], []]                     # the open ends' cross-sections: [[lateral, height, vertex], ...] by lateral
var _sea := -1.0e6                       # sea level
var _curve: Curve2D                      # the road's centre line (every 2nd node) for nearest-point queries
var _curve_far: Curve2D                  # ... every 16th node (the far grid)
var _cum := PackedFloat32Array()         # length along _curve at each of its points
var _cum_far := PackedFloat32Array()
var _coast: Curve2D                      # the coast line with its straight continuations
var _coast_far: Curve2D
var _mask := {}                          # RemasteredOcean.extend(): the far sea mask
var _centre := Vector2.ZERO
var _base := 20.0
var _reach := REACH
var _ridge := RIDGE
var _hills := HILLS
var _n_hill := FastNoiseLite.new()
var _n_fine := FastNoiseLite.new()
var _n_ridge := FastNoiseLite.new()
# _field()'s other results
var _q_d := 0.0                          # distance from the track's terrain (m; below 0: inside it)
var _q_dc := 0.0                         # distance from the road's centre line
var _q_ds := 1.0e6                       # distance from the sea (below 0: in it)
var _q_ok := false                       # land may be built here
var _into_sea := 0.0                     # how far into the sea mask land stands above the water (m, the furthest)
var _c_pos := PackedVector3Array()       # the skirt's chain while it is built (_chain)
var _c_dir := PackedVector2Array()
var _c_skip := PackedByteArray()

func _init() -> void:
	enabled = not "--nohorizon" in OS.get_cmdline_user_args()
	cache = not "--nohorizoncache" in OS.get_cmdline_user_args()
	_n_hill.seed = 11; _n_hill.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH; _n_hill.frequency = 1.0 / 2100.0
	_n_hill.fractal_octaves = 4
	_n_fine.seed = 12; _n_fine.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH; _n_fine.frequency = 1.0 / 420.0
	_n_fine.fractal_octaves = 3
	_n_ridge.seed = 13; _n_ridge.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH; _n_ridge.frequency = 1.0 / 5200.0
	_n_ridge.fractal_type = FastNoiseLite.FRACTAL_RIDGED; _n_ridge.fractal_octaves = 4

## × the track's own haze density (SceneLight.haze_far): thinner with the landscape (HAZE_K, table "haze"), else 1.
func haze_k() -> float:
	return _haze_k if active else 1.0
var _haze_k := HAZE_K
var _aerial := Vector3(AERIAL_FAR, AERIAL_HAND, AERIAL_BLUE)   # the shaders' "aerial": far density (table "aerial"), hand-over distance, blue shift

## The cameras' far plane: the game's 3000 m, with the landscape as far as it reaches.
func far_plane() -> float:
	return _far if active else 3000.0

## The skyline of a horizon picture: per degree of the game's heading (0 = +z, growing towards Reloaded's -x, as the sky shader
## maps the picture: main.gd HORIZON_SHADER) the elevation of the land's upper edge in degrees, and how much of the
## picture's width shows land at all. `info`: <T>_horizon.json (span_deg, horizon_row, mirror). Sky = every colour
## found in the picture's top rows (a fifth of what lies above the horizon row), every clear blue and every bright
## grey (clouds); going up a column from the horizon row the land ends at the first two sky pixels, smoothed over 5
## columns. A reading by colour, not exact: tried on the game's pictures it finds CL1's sea all round (no land),
## TR1's buttes and CY1's hills and towers, reads AL1's blue-grey mountains too low (8 ... 25 rows of some 25 ... 37)
## and takes the yellow evening skies of CL2 / CL3 for land. A track's table turns it off with "silhouette": false.
## {"el": PackedFloat32Array (360), "land": share of the columns with land, "sea": share with water below the horizon}
static func silhouette(img: Image, info: Dictionary, fov_deg := 96.0, row_scale := 2.0) -> Dictionary:
	var w := img.get_width(); var h := img.get_height()
	var row0 := clampi(int(float(info.get("horizon_row", h * 0.8))), 1, h - 1)
	var rows_per_tan := 320.0 / tan(deg_to_rad(fov_deg * 0.5)) / row_scale
	var sky := {}
	var key := func(c: Color) -> int: return (int(c.r * 31.0 + 0.5) << 10) | (int(c.g * 31.0 + 0.5) << 5) | int(c.b * 31.0 + 0.5)
	for y in maxi(2, row0 / 5):
		for x in w: sky[key.call(img.get_pixel(x, y))] = true
	var sky_like := func(c: Color) -> bool:
		if sky.has(key.call(c)): return true
		var mx := maxf(c.r, maxf(c.g, c.b)); var sat := (mx - minf(c.r, minf(c.g, c.b))) / maxf(mx, 1e-4)
		return (c.b >= maxf(c.r, c.g) * 0.98 and sat > 0.12 and mx > 0.35) or (sat < 0.2 and mx > 0.55)
	var top := PackedFloat32Array(); top.resize(w)
	var land := 0; var sea := 0
	for x in w:
		var y := row0 - 1; var run := 0
		while y >= 0:
			run = run + 1 if sky_like.call(img.get_pixel(x, y)) else 0
			if run >= 2: break
			y -= 1
		top[x] = float(row0 - y - run)          # rows of land above the horizon row
		var c := img.get_pixel(x, mini(row0 + 2, h - 1))
		if c.b > maxf(c.r, c.g) * 1.08: sea += 1
	var out := PackedFloat32Array(); out.resize(360)
	var wpt := 360.0 / float(info.get("span_deg", 180.0))
	var mirror := bool(info.get("mirror", false))
	for x in w:
		if top[x] > 1.5: land += 1
	for d in 360:
		var u := float(d) / 360.0 * wpt
		if mirror:
			var t := fposmod(u * 0.5, 1.0) * 2.0
			u = t if t < 1.0 else 2.0 - t
		var x := int(fposmod(u, 1.0) * w)
		var v := PackedFloat32Array()
		for k in range(-2, 3): v.append(top[posmod(x + k, w)])
		v.sort()
		out[d] = rad_to_deg(atan(v[2] / rows_per_tan))
	return {"el": out, "land": float(land) / w, "sea": float(sea) / w}

## Builds the landscape of `track` under `parent`; nothing while the look or this switch is off or the track's table
## has no "horizon". Working it out takes most of a second (some 60 000 heights, each with a nearest-point search
## on the road and the coast), so the meshes and the trees' and blocks' places are kept in user://remastered_cache/,
## per track, glb file, table entry and version of this script.
func apply(remastered: RemasteredMaterial, ocean: RemasteredOcean, props: RemasteredProps, model: Node3D, track: String, road: TrackRoad, parent: Node3D) -> void:
	active = false; nodes.clear(); mats.clear(); stats = {}; samples = PackedVector3Array(); _mask = {}; _into_sea = 0.0
	skirt_vertices = PackedVector3Array(); forest_quads = PackedInt32Array(); forest_rise = PackedFloat32Array()
	var tab := RemasteredMaterial.load_table(track)
	var e: Dictionary = tab.get("horizon", {}) if remastered.enabled and enabled and road != null else {}
	if e.is_empty():
		_limit_track(model, false); return
	var t0 := Time.get_ticks_usec()
	_reach = float(e.get("reach", REACH)); _ridge = float(e.get("ridge", RIDGE)); _hills = float(e.get("hills", HILLS))
	_haze_k = float(e.get("haze", HAZE_K))
	_aerial = Vector3(float(e.get("aerial", AERIAL_FAR)), AERIAL_HAND, AERIAL_BLUE)
	var sea_mat := str((tab.get("ocean", {}) as Dictionary).get("material", "")) if ocean.active else ""
	_sea = ocean.level if sea_mat != "" else -1.0e6
	_near_sea = ocean.rect
	_mask = ocean.extend(remastered, track, parent, _reach + NEAR_REACH) if sea_mat != "" else {}
	var glb := GamePaths.track_glb(track)
	var forest_walls := RemasteredForest.walls(tab)
	var key := hash([JSON.stringify(e), JSON.stringify(forest_walls), sea_mat, FileAccess.get_modified_time(glb), FileAccess.get_modified_time((RemasteredHorizon as GDScript).resource_path),
		FileAccess.get_modified_time((RemasteredOcean as GDScript).resource_path), FileAccess.get_modified_time(GamePaths.track_file(track, "_horizon.png"))])
	var path := "user://remastered_cache/horizon_%s_%d.bin" % [track, key]
	var built: Variant = bytes_to_var(FileAccess.get_file_as_bytes(path)) if cache and FileAccess.file_exists(path) else null
	var cached := built is Dictionary and (built as Dictionary).has("forest")
	if not cached:
		built = _build(remastered, ocean, props, model, track, road, e, sea_mat, forest_walls)
		if (built as Dictionary).is_empty():
			push_warning("Remastered: no terrain edge found for the distant landscape of " + track); return
		if cache:
			DirAccess.make_dir_recursive_absolute("user://remastered_cache")
			for f in DirAccess.get_files_at("user://remastered_cache"):
				if f.begins_with("horizon_%s_" % track): DirAccess.remove_absolute("user://remastered_cache/" + f)
			var fa := FileAccess.open(path, FileAccess.WRITE)
			if fa != null: fa.store_buffer(var_to_bytes(built))
	var d: Dictionary = built
	_far = d.far_plane; el = d.el; samples = d.samples
	if not (d.meshes.skirt as Array).is_empty(): skirt_vertices = d.meshes.skirt[Mesh.ARRAY_VERTEX]
	forest_quads = d.forest.quads; forest_rise = d.forest.rise
	var mat := _material(remastered, track)
	for name: String in ["skirt", "near", "far"]:
		var arr: Array = d.meshes[name]
		if arr.is_empty(): continue
		var am := ArrayMesh.new(); am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mi := MeshInstance3D.new(); mi.name = "remastered_horizon"; mi.mesh = am; mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mi); nodes.append(mi)
	for arr: Array in d.proxy:
		if arr.is_empty(): continue
		var am := ArrayMesh.new(); am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mi := MeshInstance3D.new(); mi.name = "remastered_horizon"; mi.mesh = am; mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_begin = TRACK_FAR - 150.0
		parent.add_child(mi); nodes.append(mi)
	_limit_track(model, true)
	_add_trees(remastered, props, e.get("trees", {}), d.trees, d.tree_box, parent)
	_add_city(d.city, d.city_box, parent)
	active = true
	stats = (d.stats as Dictionary).duplicate()
	stats["cached"] = cached
	stats["ms_total"] = (Time.get_ticks_usec() - t0) / 1000

var cache := true                # keep the built landscape in user://remastered_cache/ (--nohorizoncache: build every time)

## Works the landscape out: {"meshes": {"skirt", "near", "far": surface arrays ([] = none)}, "proxy": [surface arrays
## per piece of the track's stand-in], "trees": {model name:
## MultiMesh buffer}, "tree_box", "city": MultiMesh buffer, "city_box", "far_plane", "el", "samples", "stats",
## "forest": {"quads", "rise"} (see forest_quads)}; {} without a terrain edge.
func _build(remastered: RemasteredMaterial, ocean: RemasteredOcean, props: RemasteredProps, model: Node3D, track: String, road: TrackRoad, e: Dictionary, sea_mat: String, forest_walls: Array) -> Dictionary:
	var t0 := Time.get_ticks_usec()
	samples = PackedVector3Array(); _into_sea = 0.0
	if not _track_edges(model, road, sea_mat, e.get("woods_behind", []), forest_walls): return {}
	_has_sea = _has_sea and not _mask.is_empty()
	_build_curves(ocean)
	_base = float(e.get("base", _base))
	_skyline(track, e)
	var chain := _chain(road)
	_wall_trees = float((e.get("trees", {}) as Dictionary).get("behind_walls", WALL_TREES))
	var t1 := Time.get_ticks_usec()
	var skirt := _skirt(chain)
	var t2 := Time.get_ticks_usec()
	# the grids: the far one on FAR_CELL lines, the near one inside it on the same lines
	var lo := Vector2(INF, INF); var hi := Vector2(-INF, -INF)
	for p in _pos: lo = lo.min(p); hi = hi.max(p)
	var near := Rect2((lo - Vector2.ONE * NEAR_REACH).snappedf(FAR_CELL), Vector2.ZERO)
	near.end = (hi + Vector2.ONE * NEAR_REACH).snappedf(FAR_CELL)
	var all := Rect2((lo - Vector2.ONE * (_reach + FAR_CELL)).snappedf(FAR_CELL), Vector2.ZERO)
	all.end = (hi + Vector2.ONE * (_reach + FAR_CELL)).snappedf(FAR_CELL)
	var g_near := _grid(near, NEAR_CELL, Rect2(), true)
	var t3 := Time.get_ticks_usec()
	var g_far := _grid(all, FAR_CELL, near, false)
	var t4 := Time.get_ticks_usec()
	var trees := _trees(remastered, props, e.get("trees", {}), g_near, near)
	var city := _city(e.get("city", []))
	return {"meshes": {"skirt": skirt, "near": g_near.mesh, "far": g_far.mesh}, "proxy": _proxy(road), "trees": trees.bufs, "tree_box": trees.box,
		"city": city.buf, "city_box": city.box, "far_plane": _reach + lo.distance_to(hi) + 1000.0, "el": el, "samples": samples,
		"forest": {"quads": _forest_quads, "rise": _c_forest},
		"stats": {"skirt_vertices": chain.pos.size() * SKIRT_ROWS.size(), "near_cells": g_near.cells, "far_cells": g_far.cells,
			"trees": trees.count, "blocks": (city.buf as PackedFloat32Array).size() / 16, "sea_nodes": [_sea_l.count(1), _sea_r.count(1)], "wall_nodes": _walls,
			"forest_nodes": [_forest_l.count(1), _forest_r.count(1)],
			"into_sea": _into_sea, "silhouette": stats_sil, "sea_level": _sea,
			"ms": {"edges": (t1 - t0) / 1000, "skirt": (t2 - t1) / 1000, "near": (t3 - t2) / 1000, "far": (t4 - t3) / 1000,
				"trees_city": (Time.get_ticks_usec() - t4) / 1000}}}

## The track's own meshes under `model` drawn only within TRACK_FAR m (`on`), or without limit again (those this
## set a limit on; nothing when it never did).
func _limit_track(model: Node3D, on: bool) -> void:
	if model == null or (not on and not model.has_meta("remastered_horizon_far")): return
	var stack: Array[Node] = [model]
	while not stack.is_empty():
		var nd: Node = stack.pop_back()
		stack.append_array(nd.get_children())
		var gi := nd as GeometryInstance3D
		if gi == null: continue
		if on and gi.visibility_range_end == 0.0:
			gi.visibility_range_end = TRACK_FAR; gi.set_meta("remastered_horizon_far", true)
		elif not on and gi.has_meta("remastered_horizon_far"):
			gi.visibility_range_end = 0.0; gi.remove_meta("remastered_horizon_far")
	if on: model.set_meta("remastered_horizon_far", true)
	else: model.remove_meta("remastered_horizon_far")

## The stand-in of the track's terrain for the far view: per piece of PROXY_NODES nodes a strip left edge, road,
## right edge (every 2nd node), PROXY_SINK lower. Surface arrays per piece.
func _proxy(road: TrackRoad) -> Array:
	var out := []
	var n := _n
	var i0 := 0
	while i0 < n - 1:
		var i1 := mini(i0 + PROXY_NODES, n - 1)
		var vx := PackedVector3Array(); var idx := PackedInt32Array()
		var rows := 0
		var i := i0
		while true:
			var c := road.pos[i]; var lf := Vector3(_left[i].x, 0.0, _left[i].y)
			for p: Vector3 in [_edge_l[i], c + lf * minf(8.0, _e_l[i] * 0.5), c - lf * minf(8.0, _e_r[i] * 0.5), _edge_r[i]]:
				vx.append(p - Vector3(0, PROXY_SINK, 0))
			rows += 1
			if i >= i1: break
			i = mini(i + 2, i1)
		for r in rows - 1:
			for k in 3:
				var a := r * 4 + k
				idx.append_array(PackedInt32Array([a, a + 4, a + 1, a + 1, a + 4, a + 5]))
		var col := PackedColorArray(); col.resize(vx.size()); col.fill(Color(0, 0, 0, 1))
		out.append(_mesh(vx, col, idx))
		i0 = i1
	return out

## The sky's picture and turn for the haze colour (as RemasteredOcean.set_sky; whenever the sun moves).
func set_sky(remastered: RemasteredMaterial, sl: SceneLight) -> void:
	if mats.is_empty(): return
	var sm := remastered.sky.sky_material as ShaderMaterial if remastered.sky != null and sl.env != null and sl.env.sky == remastered.sky else null
	for m in mats:
		m.set_shader_parameter("has_sky", sm != null)
		if sm == null: continue
		for p in RemasteredMaterial.SKY_PARAMS: m.set_shader_parameter(p, sm.get_shader_parameter(p))
	_haze = Vector4(-1, 0, 0, 0)

## Every frame: the scene's haze (its density changes along the track: SceneLight's fog zones) on the landscape.
var _haze := Vector4(-1, 0, 0, 0)
func update(env: Environment) -> void:
	if not active or env == null: return
	var c := env.fog_light_color
	var h := Vector4(env.fog_density if env.fog_enabled else 0.0, c.r, c.g, c.b)
	if h == _haze: return
	_haze = h
	for m in mats:
		m.set_shader_parameter("haze_dens", h.x); m.set_shader_parameter("haze_col", Color(c.r, c.g, c.b))

## Game panel, below Remastered's rows: "Distant landscape" (default on, --nohorizon); reloads the track.
func add_control(box: VBoxContainer, remastered: RemasteredMaterial, reload: Callable) -> void:
	var cb := CheckBox.new(); cb.text = "Distant landscape"; cb.focus_mode = Control.FOCUS_NONE
	for k in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color"]: cb.add_theme_color_override(k, Color(1, 0.85, 0.3))
	cb.button_pressed = enabled
	cb.tooltip_text = "Remastered: the land goes on beyond the track's terrain, 15 km out: hills, a mountain skyline,\nfar trees and towns, fading into the sky. Off: the sky begins at the track's edge. Reloads the track."
	cb.toggled.connect(func(on: bool) -> void:
		enabled = on
		if remastered.enabled: reload.call())
	box.add_child(cb)

# ---------------------------------------------------------------------------------------------------------------

## The track's outer terrain edges from the glb's strips (track_glb.py: strip 0 = the outermost on the left, 9 on the
## right; a mesh's uv: v 0 = its outer edge, u = row / 2, the rows running against the track from the next chunk's
## first node). `sea_mat`: the sea strip's material ("" = none): that side gets no land. `wood_mats`: the painted
## tree walls (woods stand behind them); `forest_mats`: those of them that are not drawn (RemasteredForest: a forest
## stands in their place, on land that starts at their foot).
func _track_edges(model: Node3D, road: TrackRoad, sea_mat: String, wood_mats: Array, forest_mats: Array) -> bool:
	_n = road.count; _closed = road.closed; _has_sea = false
	var n := _n
	_sea_l = PackedByteArray(); _sea_l.resize(n); _sea_r = PackedByteArray(); _sea_r.resize(n)
	var wl := PackedFloat32Array(); wl.resize(n); var wr := PackedFloat32Array(); wr.resize(n)
	_forest_l = PackedByteArray(); _forest_l.resize(n); _forest_r = PackedByteArray(); _forest_r.resize(n)
	_rise_l = PackedFloat32Array(); _rise_l.resize(n); _rise_r = PackedFloat32Array(); _rise_r.resize(n)
	var l := PackedVector3Array(); l.resize(n); var r := PackedVector3Array(); r.resize(n)
	var have_l := PackedByteArray(); have_l.resize(n); var have_r := PackedByteArray(); have_r.resize(n)
	var caps := [[], []]
	# per strip s and node i at [s * n + i]: the outer and inner vertex (packed arrays are values: one each)
	var outer := PackedVector3Array(); outer.resize(10 * n); var inner := PackedVector3Array(); inner.resize(10 * n)
	var have_out := PackedByteArray(); have_out.resize(10 * n); var have_in := PackedByteArray(); have_in.resize(10 * n)
	var re := RegEx.create_from_string("^terrain_chunk_(\\d+)_(\\d)_")
	var last_chunk := (n - 1) >> 2
	var stack: Array[Node] = [model]
	while not stack.is_empty():
		var nd: Node = stack.pop_back()
		stack.append_array(nd.get_children())
		var mi := nd as MeshInstance3D
		if mi == null or mi.mesh == null: continue
		var m := re.search(str(mi.name))
		if m == null: continue
		var c := int(m.get_string(1)); var s := int(m.get_string(2))
		var edge := s == 0 or s == 9
		var walk := s < WALL_STRIPS or s > 9 - WALL_STRIPS     # (strips a wall's foot is looked for in)
		var cap := not _closed and (c == 0 or c == last_chunk)
		if not walk and not cap: continue
		var mt := mi.mesh.surface_get_material(0)
		if edge and sea_mat != "" and mt != null and mt.resource_name == sea_mat:
			_has_sea = true
			for k in range(c * 4, mini(c * 4 + 5, n)):
				if s == 0: _sea_l[k] = 1
				else: _sea_r[k] = 1
		if edge and mt != null and (mt.resource_name in wood_mats or mt.resource_name in forest_mats):
			for k in range(c * 4, mini(c * 4 + 5, n)):
				if s == 0: wl[k] = 1.0
				else: wr[k] = 1.0
				if mt.resource_name in forest_mats:
					if s == 0: _forest_l[k] = 1
					else: _forest_r[k] = 1
		var arr := mi.mesh.surface_get_arrays(0)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]; var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		var g := mi.global_transform
		var top := 0.0
		for i in uv.size(): top = maxf(top, uv[i].x)
		for i in v.size():
			var node := c * 4 + roundi((top - uv[i].x) * 2.0)
			var p := g * v[i]
			if cap and (node == 0 or node == n - 1): (caps[0 if node == 0 else 1] as Array).append([p, s, uv[i].y <= 0.5])
			if node < 0 or node >= n: continue
			if walk:
				if uv[i].y > 0.5: inner[s * n + node] = p; have_in[s * n + node] = 1
				else: outer[s * n + node] = p; have_out[s * n + node] = 1
			if uv[i].y > 0.5 or not edge: continue
			if s == 0: l[node] = p; have_l[node] = 1
			else: r[node] = p; have_r[node] = 1
	if have_l.count(1) < n / 2 or have_r.count(1) < n / 2: return false
	# walls: where the outermost strip stands (near) vertical (a fence, a railing, a building's front), the land
	# starts at its foot, not at its top (a see-through fence would otherwise be filled with ground at its top's
	# height, and buildings behind it hidden). Walked inwards over up to WALL_STRIPS strips. Not a painted tree
	# wall that is still drawn (table "woods_behind": woods stand behind it, the trees rise over its top) and not a
	# steep terrain slope (a cliff keeps its land on top). A tree wall the forest replaces (`forest_mats`) is not
	# drawn at all: the land starts at its foot however it leans, and the forest stands there.
	var walked := [{}, {}]              # strips walked over at the open ends' nodes (their top edges leave the caps)
	_walls = [0, 0]
	for side in 2:
		var order := range(WALL_STRIPS) if side == 0 else range(9, 9 - WALL_STRIPS, -1)
		var wood := wl if side == 0 else wr
		var forest := _forest_l if side == 0 else _forest_r
		var flags := []
		for s: int in order:
			var raw := PackedFloat32Array(); raw.resize(n)
			for i in n:
				raw[i] = INF
				if have_out[s * n + i] == 0 or have_in[s * n + i] == 0: continue
				var a := outer[s * n + i]; var b := inner[s * n + i]
				var rise := a.y - b.y
				if rise > WALL_RISE: raw[i] = Vector2(a.x - b.x, a.z - b.z).length() / rise
			var fl := PackedByteArray(); fl.resize(n)
			for i in n:
				if raw[i] < WALL_STEEP: fl[i] = 1
				elif raw[i] < WALL_STEEP_RUN:    # a wall's ends lean a little: still the wall where it runs on
					for k in range(-2, 3):
						if k != 0 and raw[_wrap(i + k)] < WALL_STEEP: fl[i] = 1; break
			flags.append(fl)
		for i in n:
			if wood[i] > 0.0 and forest[i] == 0: continue
			var foot := Vector3.ZERO; var got := false
			for k in order.size():
				var at := int(order[k]) * n + i
				if forest[i] != 0 and k == 0:
					if have_in[at] == 0 or have_out[at] == 0: break
					if side == 0: _rise_l[i] = maxf(outer[at].y - inner[at].y, 0.0)
					else: _rise_r[i] = maxf(outer[at].y - inner[at].y, 0.0)
				elif (flags[k] as PackedByteArray)[i] == 0: break
				foot = inner[at]; got = true
				if i == 0 or i == n - 1: (walked[0 if i == 0 else 1] as Dictionary)[order[k]] = true
			if not got:
				if side == 0: _forest_l[i] = 0
				else: _forest_r[i] = 0
				continue
			_walls[side] += 1
			if side == 0: l[i] = foot
			else: r[i] = foot
	for i in range(1, n):
		if have_l[i] == 0: l[i] = l[i - 1]
		if have_r[i] == 0: r[i] = r[i - 1]
	for i in range(n - 2, -1, -1):
		if have_l[i] == 0 and have_l[i + 1] + have_l[mini(i + 2, n - 1)] > 0: l[i] = l[i + 1]
		if have_r[i] == 0 and have_r[i + 1] + have_r[mini(i + 2, n - 1)] > 0: r[i] = r[i + 1]
	_edge_l = l; _edge_r = r
	_pos.resize(n); _left.resize(n); _e_l.resize(n); _e_r.resize(n)
	var yl := PackedFloat32Array(); yl.resize(n); var yr := PackedFloat32Array(); yr.resize(n)
	var sum := 0.0; var cnt := 0
	for i in n:
		_pos[i] = Vector2(road.pos[i].x, road.pos[i].z)
		# left of the road's own direction (not TrackRoad.right: an open road's last node has none of its own)
		var a := road.pos[_wrap(i - 1)]; var b := road.pos[_wrap(i + 1)]
		var fw := Vector2(b.x - a.x, b.z - a.z)
		_left[i] = Vector2(fw.y, -fw.x).normalized() if fw.length() > 1e-3 else (_left[i - 1] if i > 0 else Vector2(1, 0))
		_e_l[i] = maxf((Vector2(l[i].x, l[i].z) - _pos[i]).dot(_left[i]), 1.0)
		_e_r[i] = maxf(-(Vector2(r[i].x, r[i].z) - _pos[i]).dot(_left[i]), 1.0)
		yl[i] = l[i].y; yr[i] = r[i].y
		if _sea_l[i] == 0: sum += l[i].y; cnt += 1
		if _sea_r[i] == 0: sum += r[i].y; cnt += 1
	_base = sum / maxi(cnt, 1)
	_env_l = _envelope(yl); _env_r = _envelope(yr)
	_wood_l.resize(n); _wood_r.resize(n)
	for i in n:                         # (softened along the road)
		var a := 0.0; var b := 0.0
		for k in range(-6, 7): a += wl[_wrap(i + k)]; b += wr[_wrap(i + k)]
		_wood_l[i] = a / 13.0; _wood_r[i] = b / 13.0
	_pre_l = PackedFloat32Array([0.0]); _pre_r = PackedFloat32Array([0.0])
	for i in n: _pre_l.append(_pre_l[i] + _env_l[i]); _pre_r.append(_pre_r[i] + _env_r[i])
	_centre = Vector2.ZERO
	for p in _pos: _centre += p / n
	# the open ends' cross-sections by lateral offset, 1 m lower (the skirt starts above the field)
	for k in 2:
		var node := 0 if k == 0 else n - 1
		var cs := []
		for it: Array in caps[k]:
			if it[2] and (walked[k] as Dictionary).has(it[1]): continue     # a wall's top edge
			var p: Vector3 = it[0]
			cs.append([(Vector2(p.x, p.z) - _pos[node]).dot(_left[node]), p.y - 1.0, p])
		cs.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		var out := []
		for it: Array in cs:
			if out.is_empty() or it[0] - out[out.size() - 1][0] > 0.3: out.append(it)
		_cap[k] = out
	return true

var _edge_l := PackedVector3Array()
var _edge_r := PackedVector3Array()
var _walls := [0, 0]                     # nodes per side where the land starts at a wall's foot (_track_edges)

## The lower envelope of the edge heights `y`: the minimum over 4 nodes each way, smoothed over the same width (so it
## is never above the edge itself).
func _envelope(y: PackedFloat32Array) -> PackedFloat32Array:
	var n := y.size()
	var mn := PackedFloat32Array(); mn.resize(n); var out := PackedFloat32Array(); out.resize(n)
	for i in n:
		var v := INF
		for k in range(-4, 5): v = minf(v, y[_wrap(i + k)])
		mn[i] = v
	for i in n:
		var s := 0.0
		for k in range(-4, 5): s += mn[_wrap(i + k)]
		out[i] = s / 9.0 - 0.3
	return out

func _wrap(i: int) -> int:
	return posmod(i, _n) if _closed else clampi(i, 0, _n - 1)

## Curves for the nearest-point queries (Curve2D's own search is native code): the road's centre line, the coast.
func _build_curves(ocean: RemasteredOcean) -> void:
	_curve = Curve2D.new(); _curve.bake_interval = 12.0; _cum = PackedFloat32Array()
	_curve_far = Curve2D.new(); _curve_far.bake_interval = 96.0; _cum_far = PackedFloat32Array()
	var along := 0.0; var len_far := 0.0; var prev := _pos[0]; var prev_far := _pos[0]
	for i in _n:
		if i % 2 == 0 or i == _n - 1:
			along += prev.distance_to(_pos[i]); prev = _pos[i]
			_curve.add_point(_pos[i]); _cum.append(along)
		if i % 16 == 0 or i == _n - 1:
			len_far += prev_far.distance_to(_pos[i]); prev_far = _pos[i]
			_curve_far.add_point(_pos[i]); _cum_far.append(len_far)
	_coast = null; _coast_far = null
	if not _has_sea or ocean.coast.size() < 10: return
	var line := ocean.coast
	var last := line.size() - 1
	var out := (_reach + NEAR_REACH) * 3.0
	_coast = Curve2D.new(); _coast.bake_interval = 30.0
	_coast_far = Curve2D.new(); _coast_far.bake_interval = 200.0
	var a := line[0] + (line[0] - line[mini(8, last)]).normalized() * out
	var b := line[last] + (line[last] - line[maxi(last - 8, 0)]).normalized() * out
	_coast.add_point(a); _coast_far.add_point(a)
	for i in line.size():
		if i % 4 == 0 or i == last: _coast.add_point(line[i])
		if i % 32 == 0 or i == last: _coast_far.add_point(line[i])
	_coast.add_point(b); _coast_far.add_point(b)

## The skyline per degree of heading: the horizon picture's, raised to the table's "profile" where that is higher.
func _skyline(track: String, e: Dictionary) -> void:
	el = PackedFloat32Array(); el.resize(360); el.fill(0.0)
	var base := GamePaths.track_file(track, "_horizon")
	stats_sil = {}
	if FileAccess.file_exists(base + ".png") and FileAccess.file_exists(base + ".json") and bool(e.get("silhouette", true)):
		var img := Image.load_from_file(ProjectSettings.globalize_path(base + ".png"))
		var info: Variant = JSON.parse_string(FileAccess.get_file_as_string(base + ".json"))
		if img != null and not img.is_empty() and info is Dictionary:
			var s := silhouette(img, info)
			stats_sil = {"land": s.land, "sea": s.sea}
			if float(s.land) > 0.05: el = s.el
	var prof: Array = e.get("profile", [])
	if prof.size() >= 2:
		for d in 360:
			for k in prof.size():
				var a: Array = prof[k]; var b: Array = prof[(k + 1) % prof.size()]
				var span := fposmod(float(b[0]) - float(a[0]), 360.0)
				var t := fposmod(float(d) - float(a[0]), 360.0)
				if span > 0.0 and t <= span:
					var f := t / span
					el[d] = maxf(el[d], lerpf(float(a[1]), float(b[1]), f * f * (3.0 - 2.0 * f)))
					break
var stats_sil := {}

## The height of the land at (x, z), m; also sets _q_d, _q_dc, _q_ds and _q_ok (false: no land here: inside the
## track's terrain, on the track's sea side, or out in the sea). `far`: the coarse curves (the far grid).
func _field(px: float, pz: float, coarse := false) -> float:
	var p := Vector2(px, pz)
	# the nearest road node
	var cv := _curve_far if coarse else _curve
	var cum := _cum_far if coarse else _cum
	var stp := 16 if coarse else 2
	var k := cum.bsearch(cv.get_closest_offset(p))
	var j := mini(k * stp, _n - 1)
	var best := INF; var j0 := j
	for q in range(-stp - 1, stp + 2, 3 if coarse else 1):
		var jj := _wrap(j0 + q)
		var dd := p.distance_squared_to(_pos[jj])
		if dd < best: best = dd; j = jj
	var v := p - _pos[j]
	var lf := _left[j]
	var lat := v.dot(lf)
	var along := v.x * -lf.y + v.y * lf.x            # forward = left turned by -90 degrees
	var beyond := not _closed and ((j == 0 and along < 0.0) or (j == _n - 1 and along > 0.0))
	var d := 0.0; var env := 0.0
	var beach := BEACH
	_q_ok = true
	if beyond:
		var a := absf(along)
		var cs: Array = _cap[0 if j == 0 else 1]
		if lat > _e_l[j]: d = Vector2(a, lat - _e_l[j]).length(); env = _env_l[j]
		elif lat < -_e_r[j]: d = Vector2(a, -lat - _e_r[j]).length(); env = _env_r[j]
		else:
			d = a; env = minf(_env_l[j], _env_r[j])
			for i in cs.size() - 1:
				if lat >= cs[i][0] and lat <= cs[i + 1][0]:
					env = lerpf(cs[i][1], cs[i + 1][1], (lat - cs[i][0]) / maxf(cs[i + 1][0] - cs[i][0], 0.01)); break
		_q_dc = v.length()
		# further out: the mean of both edges over a stretch of the road
		var kk := mini(int(d / 3.0), 400)
		if kk > 0:
			var i0 := maxi(j - kk, 0); var i1 := mini(j + kk, _n - 1) + 1
			var ml := (_pre_l[i1] - _pre_l[i0]) / (i1 - i0); var mr := (_pre_r[i1] - _pre_r[i0]) / (i1 - i0)
			var wl := smoothstep(-_e_r[j], _e_l[j], lat)
			env = lerpf(env, lerpf(mr, ml, wl), smoothstep(30.0, 400.0, d))
		# the coast beyond the road's end goes on as it was at the end (a cliff stays a cliff), then flattens to a beach
		if _sea_r[j] != 0 or _sea_l[j] != 0:
			beach = lerpf(maxf((_e_r[j] if _sea_r[j] != 0 else _e_l[j]) * 0.8, 30.0), BEACH, smoothstep(300.0, 2500.0, d))
		_q_wood = (_wood_l[j] * smoothstep(_e_l[j] * 0.7, _e_l[j], lat) + _wood_r[j] * smoothstep(_e_r[j] * 0.7, _e_r[j], -lat)) \
			* (1.0 - smoothstep(150.0, 700.0, d))
	else:
		var left := lat >= 0.0
		d = absf(lat) - (_e_l[j] if left else _e_r[j])
		_q_dc = absf(lat)
		if (_sea_l[j] if left else _sea_r[j]) != 0: _q_ok = false
		# the edge's height here; further out its mean over a longer and longer stretch of the road (2 m of road
		# each way per m of distance), so the land has no step where the nearest piece of road changes
		var kk := mini(int(maxf(d, 0.0) / 3.0), 400)
		if kk == 0: env = _env_l[j] if left else _env_r[j]
		else:
			var i0 := maxi(j - kk, 0); var i1 := mini(j + kk, _n - 1) + 1
			env = ((_pre_l[i1] - _pre_l[i0]) if left else (_pre_r[i1] - _pre_r[i0])) / (i1 - i0)
		_q_wood = (_wood_l[j] if left else _wood_r[j]) * (1.0 - smoothstep(150.0, 700.0, d))
	_q_d = d
	if d < 0.0: _q_ok = false
	d = maxf(d, 0.0)
	# the sea
	var ds := 1.0e6
	if _coast != null:
		ds = p.distance_to((_coast_far if coarse else _coast).get_closest_point(p))
		var rect: Rect2 = _mask.rect
		var mx := clampi(int((px - rect.position.x) / RemasteredOcean.FAR_TEXEL), 0, int(_mask.w) - 1)
		var mz := clampi(int((pz - rect.position.y) / RemasteredOcean.FAR_TEXEL), 0, int(_mask.h) - 1)
		if (_mask.grid as PackedByteArray)[mz * int(_mask.w) + mx] != 0: ds = -ds
		if ds < -SEA_KEEP: _q_ok = false
	_q_ds = ds
	# base level, hills, the skyline's mountains
	var h := lerpf(env, _base, smoothstep(0.0, BASE_FADE, d))
	var hn := 0.5 + 0.5 * _n_hill.get_noise_2d(px, pz)
	h += _hills * smoothstep(50.0, 1500.0, d) * hn * sqrt(hn) * 1.6
	h += _hills * 0.1 * smoothstep(0.0, 300.0, d) * _n_fine.get_noise_2d(px, pz)
	var hd := fposmod(rad_to_deg(atan2(-(px - _centre.x), pz - _centre.y)), 360.0)
	var e0 := int(hd) % 360
	var elev := lerpf(el[e0], el[(e0 + 1) % 360], hd - floorf(hd))
	if elev > 0.05:
		var dc := _q_dc
		var g := smoothstep(700.0, _ridge, dc) * (1.0 - 0.55 * smoothstep(_ridge * 1.15, _reach, dc))
		var rn := clampf(0.5 + 0.5 * _n_ridge.get_noise_2d(px, pz), 0.0, 1.0)
		h += tan(deg_to_rad(elev)) * dc * g * (0.4 + 0.6 * rn)
	if ds < 1.0e5:
		# the beach meets the water a little out in the sea mask (the mask's own edge stays under the sand): BEACH_OUT
		# m near the track (RemasteredOcean's fine mask), further out by the coarse mask's texel
		var inside := minf(minf(px - _near_sea.position.x, _near_sea.end.x - px), minf(pz - _near_sea.position.y, _near_sea.end.y - pz))
		var out := lerpf(BEACH_OUT_FAR, BEACH_OUT, smoothstep(200.0, 700.0, inside))
		h = _sea + (h - _sea) * smoothstep(0.0, beach, ds) + clampf((ds + out) * 0.02, -4.0, 2.5)
		if _q_ok and h > _sea: _into_sea = maxf(_into_sea, -ds)
	return h

## The chain around the track's terrain the skirt starts from: per vertex its place (a terrain vertex), the
## horizontal direction of its ray and whether it is skipped (the sea's strips: no skirt between two such vertices).
## An open road: one loop, the start's cross-section, the left edge, the end's cross-section, the right edge back,
## with a fan of rays at each corner; a circuit: each side's edge as a loop of its own (chain.breaks: where a loop
## starts).
func _chain(_road: TrackRoad) -> Dictionary:
	_c_pos = PackedVector3Array(); _c_dir = PackedVector2Array(); _c_skip = PackedByteArray(); _c_forest = PackedFloat32Array()
	var breaks := PackedInt32Array()
	var n := _n
	var normals := func(edge: PackedVector3Array, sgn: int) -> PackedVector2Array:
		var out := PackedVector2Array(); out.resize(n)
		for i in n:
			var a := edge[_wrap(i - 4)]; var b := edge[_wrap(i + 4)]
			var t := Vector2(b.x - a.x, b.z - a.z)
			out[i] = (Vector2(t.y, -t.x).normalized() if t.length() > 0.01 else _left[i]) * sgn
			if out[i].dot(_left[i] * sgn) < 0.0: out[i] = _left[i] * sgn
		for _pass in 2:
			var sm := PackedVector2Array(); sm.resize(n)
			for i in n:
				var s := Vector2.ZERO
				for k in range(-6, 7): s += out[_wrap(i + k)]
				sm[i] = s.normalized() if s.length() > 0.01 else out[i]
			out = sm
		return out
	var nl: PackedVector2Array = normals.call(_edge_l, 1); var nr: PackedVector2Array = normals.call(_edge_r, -1)
	if _closed:
		breaks.append(0)
		for i in n: _c_pos.append(_edge_l[i]); _c_dir.append(nl[i]); _c_skip.append(_sea_l[i])
		breaks.append(_c_pos.size())
		for i in n: _c_pos.append(_edge_r[i]); _c_dir.append(nr[i]); _c_skip.append(_sea_r[i])
		_c_forest.resize(_c_pos.size())
		for i in n:
			_c_forest[i] = maxf(_rise_l[i], 0.01) if _forest_l[i] != 0 else 0.0
			_c_forest[n + i] = maxf(_rise_r[i], 0.01) if _forest_r[i] != 0 else 0.0
		return {"pos": _c_pos, "dir": _c_dir, "skip": _c_skip, "breaks": breaks, "closed": true}
	# open road: forward at both ends; the cross-sections run from the right edge to the left
	var f0 := Vector2(-_left[0].y, _left[0].x); var f1 := Vector2(-_left[n - 1].y, _left[n - 1].x)
	breaks.append(0)
	var c0: Array = _cap[0]; var c1: Array = _cap[1]
	if c0.size() >= 2:
		_fan(c0[0][2], nr[0], -f0, _sea_r[0])
		for k in c0.size():
			_c_pos.append(c0[k][2]); _c_dir.append(-f0)
			_c_skip.append(1 if (k == 0 and _sea_r[0] != 0) or (k == c0.size() - 1 and _sea_l[0] != 0) else 0)
	var fan_from := _c_pos.size()
	_fan(_edge_l[0], -f0, nl[0], _sea_l[0])
	_c_forest.resize(_c_pos.size())
	if _forest_l[0] != 0:                # (the forest goes round the road's end: the fan's rays)
		for k in range(fan_from, _c_pos.size()): _c_forest[k] = maxf(_rise_l[0], 0.01)
	for i in n:
		_c_pos.append(_edge_l[i]); _c_dir.append(nl[i]); _c_skip.append(_sea_l[i])
		_c_forest.append(maxf(_rise_l[i], 0.01) if _forest_l[i] != 0 else 0.0)
	fan_from = _c_pos.size()
	_fan(_edge_l[n - 1], nl[n - 1], f1, _sea_l[n - 1])
	_c_forest.resize(_c_pos.size())
	if _forest_l[n - 1] != 0:
		for k in range(fan_from, _c_pos.size()): _c_forest[k] = maxf(_rise_l[n - 1], 0.01)
	if c1.size() >= 2:
		for k in range(c1.size() - 1, -1, -1):
			_c_pos.append(c1[k][2]); _c_dir.append(f1)
			_c_skip.append(1 if (k == 0 and _sea_r[n - 1] != 0) or (k == c1.size() - 1 and _sea_l[n - 1] != 0) else 0)
		_fan(c1[0][2], f1, nr[n - 1], _sea_r[n - 1])
	_c_forest.resize(_c_pos.size())
	for i in range(n - 1, -1, -1):
		_c_pos.append(_edge_r[i]); _c_dir.append(nr[i]); _c_skip.append(_sea_r[i])
		_c_forest.append(maxf(_rise_r[i], 0.01) if _forest_r[i] != 0 else 0.0)
	return {"pos": _c_pos, "dir": _c_dir, "skip": _c_skip, "breaks": breaks, "closed": true}

## Rays at a corner of the chain: at `at`, turning from direction `from` to `to` in steps of 15 degrees (both ends
## are the neighbouring chain vertices' own).
func _fan(at: Vector3, from: Vector2, to: Vector2, skip := 0) -> void:
	var a0 := from.angle(); var da := wrapf(to.angle() - a0, -PI, PI)
	var steps := maxi(int(absf(da) / deg_to_rad(15.0)), 1)
	for s in range(1, steps):
		_c_pos.append(at); _c_dir.append(Vector2.from_angle(a0 + da * s / steps)); _c_skip.append(skip)

## The skirt's mesh. A ray's length: SKIRT, or less where another part of the track is nearer than the ray's own
## start (the centre of the circle through the start and that point, tangent to the edge: the medial axis), so rays
## from two sides of an inner bend meet instead of crossing far over each other, and no ray crosses the road.
func _skirt(chain: Dictionary) -> Array:
	var pos: PackedVector3Array = chain.pos; var dir: PackedVector2Array = chain.dir
	var m := pos.size()
	if m < 2: return []
	# what limits a ray: chain vertices (every 3rd) and the road's centre line (every 4th node)
	var skip: PackedByteArray = chain.skip
	var q := PackedVector2Array(); var qi := PackedInt32Array()
	for i in range(0, m, 3): q.append(Vector2(pos[i].x, pos[i].z)); qi.append(i)
	for i in range(0, _n, 4): q.append(_pos[i]); qi.append(-1000)
	var cell := SKIRT * 2.0
	var cells := {}
	for i in q.size():
		var key := Vector2i((q[i] / cell).floor())
		var lst: PackedInt32Array = cells.get(key, PackedInt32Array())
		lst.append(i); cells[key] = lst
	var ln := PackedFloat32Array(); ln.resize(m)
	for i in m:
		if skip[i] != 0: ln[i] = SKIRT_MIN; continue
		var a := Vector2(pos[i].x, pos[i].z); var nrm := dir[i]
		var t := SKIRT
		var kc := Vector2i((a / cell).floor())
		for cy in range(-1, 2):
			for cx in range(-1, 2):
				var near: Variant = cells.get(kc + Vector2i(cx, cy))
				if near == null: continue
				for k: int in (near as PackedInt32Array):
					if absi(qi[k] - i) <= 14: continue
					var v := q[k] - a
					var dn := v.dot(nrm)
					if dn > 0.5: t = minf(t, v.length_squared() / (2.0 * dn))
		ln[i] = maxf(t, SKIRT_MIN)
	var closed: bool = chain.closed
	for _pass in 2:
		var sm := PackedFloat32Array(); sm.resize(m)
		for i in m:
			var mn := INF; var s := 0.0
			for k in range(-2, 3):
				var j := posmod(i + k, m) if closed else clampi(i + k, 0, m - 1)
				mn = minf(mn, ln[j]); s += ln[j]
			sm[i] = mn if _pass == 0 else s / 5.0
		ln = sm
	var rows := SKIRT_ROWS.size()
	var rng := RandomNumberGenerator.new(); rng.seed = 4711
	_edge_trees = PackedVector3Array()
	var vx := PackedVector3Array(); vx.resize(m * rows)
	var col := PackedColorArray(); col.resize(m * rows); col.fill(Color(0, 0, 0, 1))
	for i in m:
		var a := pos[i]; var d2 := dir[i]
		vx[i * rows] = a
		if skip[i] != 0 and skip[(i + 1) % m] != 0 and skip[posmod(i - 1, m)] != 0:
			for r in range(1, rows): vx[i * rows + r] = a
			continue
		var f0 := _field(a.x + d2.x * 0.5, a.z + d2.y * 0.5)
		var off := a.y - f0
		col[i * rows] = Color(0, _q_wood, 0, 1)
		for r in range(1, rows):
			var f: float = SKIRT_ROWS[r]
			var px := a.x + d2.x * ln[i] * f; var pz := a.z + d2.y * ln[i] * f
			vx[i * rows + r] = Vector3(px, _field(px, pz) + off * (1.0 - f * f * (3.0 - 2.0 * f)), pz)
			col[i * rows + r] = Color(0, _q_wood, 0, 1)
		# trees right behind a painted tree wall: its top edge is no longer a bare line (not where the forest
		# stands in the wall's place)
		if col[i * rows].g > 0.5 and skip[i] == 0 and _c_forest[i] == 0.0:
			var want := _wall_trees
			for k in int(want) + (1 if rng.randf() < want - int(want) else 0):
				var f := rng.randf_range(0.02, 0.16) if k == 0 else rng.randf_range(0.1, 1.0)
				var r := 1
				while r < rows - 1 and float(SKIRT_ROWS[r]) < f: r += 1
				var t := (f - float(SKIRT_ROWS[r - 1])) / (float(SKIRT_ROWS[r]) - float(SKIRT_ROWS[r - 1]))
				_edge_trees.append(vx[i * rows + r - 1].lerp(vx[i * rows + r], t))
	var idx := PackedInt32Array()
	_forest_quads = PackedInt32Array()
	var breaks: PackedInt32Array = chain.breaks
	for b in breaks.size():
		var from := breaks[b]; var to: int = breaks[b + 1] if b + 1 < breaks.size() else m
		var cnt := to - from
		for i in (cnt if closed else cnt - 1):
			var i0 := (from + i) * rows; var i1 := (from + (i + 1) % cnt) * rows
			if skip[from + i] != 0 and skip[from + (i + 1) % cnt] != 0: continue
			if _c_forest[from + i] > 0.0 and _c_forest[from + (i + 1) % cnt] > 0.0 and skip[from + i] == 0 and skip[from + (i + 1) % cnt] == 0:
				_forest_quads.append(from + i); _forest_quads.append(from + (i + 1) % cnt)
			for r in rows - 1:
				idx.append_array(PackedInt32Array([i0 + r, i1 + r, i0 + r + 1, i1 + r, i1 + r + 1, i0 + r + 1]))
	return _mesh(vx, col, idx)

var _forest_quads := PackedInt32Array()

## Surface arrays with smooth normals (pointing up) from vertices, colours and triangle indices ([] without any).
func _mesh(vx: PackedVector3Array, col: PackedColorArray, idx: PackedInt32Array) -> Array:
	if idx.is_empty(): return []
	var nr := PackedVector3Array(); nr.resize(vx.size())
	for t in range(0, idx.size(), 3):
		var a := vx[idx[t]]; var b := vx[idx[t + 1]]; var c := vx[idx[t + 2]]
		var fn := (b - a).cross(c - a)
		if fn.y < 0.0: fn = -fn
		nr[idx[t]] += fn; nr[idx[t + 1]] += fn; nr[idx[t + 2]] += fn
	for i in nr.size(): nr[i] = nr[i].normalized() if nr[i].length_squared() > 1e-12 else Vector3.UP
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = vx; arr[Mesh.ARRAY_NORMAL] = nr; arr[Mesh.ARRAY_COLOR] = col; arr[Mesh.ARRAY_INDEX] = idx
	return arr

## A grid of `cell` m over `rect`: a cell is drawn where all four corners are land (_field's _q_ok), at least
## GRID_CLEAR m from the track's terrain and within the reach. Near the track (`near`) the grid lies SINK lower under
## the skirt. With `hole` (the far grid): nothing inside it but a rim of two cells, SINK_FAR lower.
## {"mesh", "cells", "w", "h", "y", "ok", "d"}: the vertices' heights, whether they count, their distance from the track.
func _grid(rect: Rect2, cell: float, hole: Rect2, near: bool) -> Dictionary:
	var w := int(round(rect.size.x / cell)) + 1; var h := int(round(rect.size.y / cell)) + 1
	var ys := PackedFloat32Array(); ys.resize(w * h)
	var ok := PackedByteArray(); ok.resize(w * h)
	var ds := PackedFloat32Array(); ds.resize(w * h)
	var wd := PackedFloat32Array(); wd.resize(w * h)
	var vx := PackedVector3Array(); vx.resize(w * h)
	var col := PackedColorArray(); col.resize(w * h); col.fill(Color(0, 0, 0, 1))
	var inner := hole.grow(-2.0 * cell) if hole.size.x > 0.0 else Rect2()
	var lo := Vector2(INF, INF); var hi := Vector2(-INF, -INF)
	for p in _pos: lo = lo.min(p); hi = hi.max(p)
	var box := Rect2(lo, hi - lo).grow(_reach + cell)
	var has_mask := not _mask.is_empty()
	var mrect: Rect2 = _mask.get("rect", Rect2()); var mw := int(_mask.get("w", 0)); var mh := int(_mask.get("h", 0))
	var mgrid: PackedByteArray = _mask.get("grid", PackedByteArray())
	var probe := SEA_KEEP + RemasteredOcean.FAR_TEXEL
	var probes := [Vector2.ZERO, Vector2(probe, 0), Vector2(-probe, 0), Vector2(0, probe), Vector2(0, -probe)]
	for z in h:
		var pz := rect.position.y + z * cell
		for x in w:
			var px := rect.position.x + x * cell
			var i := z * w + x
			vx[i] = Vector3(px, _base, pz)
			var p := Vector2(px, pz)
			if not box.has_point(p) or (inner.size.x > 0.0 and inner.has_point(p)): continue
			if has_mask:       # far out at sea: skip the costly part
				var sea := true
				for o: Vector2 in probes:
					var mx := clampi(int((px + o.x - mrect.position.x) / RemasteredOcean.FAR_TEXEL), 0, mw - 1)
					var mz := clampi(int((pz + o.y - mrect.position.y) / RemasteredOcean.FAR_TEXEL), 0, mh - 1)
					if mgrid[mz * mw + mx] == 0: sea = false; break
				if sea: continue
			var y := _field(px, pz, not near)
			if not _q_ok or _q_d < GRID_CLEAR or _q_dc > _reach + cell: continue
			if near: y -= SINK * (1.0 - smoothstep(SKIRT * 0.5, SKIRT, _q_d))
			elif hole.size.x > 0.0 and hole.grow(0.5).has_point(p): y -= SINK_FAR
			ys[i] = y; ok[i] = 1; ds[i] = _q_d; wd[i] = _q_wood
			vx[i].y = y
			col[i] = Color(smoothstep(_reach * 0.8, _reach, _q_dc), _q_wood, 0, 1)
			if (x + z * 3) % 5 == 0: samples.append(Vector3(px, y - _sea, _q_ds))            # (verify: height over the sea, distance from it)
	var idx := PackedInt32Array()
	var cells := 0
	for z in h - 1:
		for x in w - 1:
			var i := z * w + x
			if ok[i] + ok[i + 1] + ok[i + w] + ok[i + w + 1] < 4: continue
			idx.append_array(PackedInt32Array([i, i + w, i + 1, i + 1, i + w, i + w + 1]))
			cells += 1
	return {"mesh": _mesh(vx, col, idx), "cells": cells, "w": w, "h": h, "y": ys, "ok": ok, "d": ds, "wood": wd, "rect": rect, "cell": cell}

## The landscape's material: colours from the track's own textures (the mean of those its table calls grass and
## rock), the grain of the grass and rock sets.
func _material(remastered: RemasteredMaterial, track: String) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = SHADER % [AERIAL + RemasteredMaterial.MACRO_CODE, CarLights.track_light_consts() + TrackMaterial.sun_light_consts() + "\n" + TrackMaterial.TRACK_LIGHT % ""]
	var m := ShaderMaterial.new(); m.shader = sh
	var tab := RemasteredMaterial.load_table(track)
	var e: Dictionary = tab.get("horizon", {})
	var cls: Dictionary = remastered.sets().get("classes", {})
	m.set_shader_parameter("noise_tex", remastered.noise())
	for it: Array in [["grass", "grass"], ["rock", "rock"]]:
		var d: Dictionary = cls.get(it[1], {})
		if d.is_empty(): continue
		m.set_shader_parameter(it[0] + "_alb", remastered.texture("%s/%s/%s_diff_1k.jpg" % [RemasteredMaterial.ASSET_DIR, d.set, d.set]))
		var mean: Array = d.get("mean", [0.2, 0.2, 0.2])
		m.set_shader_parameter(it[0] + "_mean", Vector3(mean[0], mean[1], mean[2]))
	# the track's own colours
	var sums := {"grass": [Vector3.ZERO, 0], "rock": [Vector3.ZERO, 0]}
	var names: Dictionary = tab.get("materials", {})
	for mm in remastered.mats:
		var c := str((names.get(mm.resource_name, {}) as Dictionary).get("class", ""))
		if not sums.has(c): continue
		var tex := mm.get_shader_parameter("albedo_tex") as Texture2D
		var img := tex.get_image() if tex != null else null
		if img == null or img.is_empty(): continue
		if img.is_compressed(): img.decompress()
		var sx := maxi(img.get_width() / 24, 1); var sy := maxi(img.get_height() / 24, 1)
		for y in range(0, img.get_height(), sy):
			for x in range(0, img.get_width(), sx):
				var px := img.get_pixel(x, y).srgb_to_linear()
				sums[c][0] += Vector3(px.r, px.g, px.b); sums[c][1] += 1
	var cols: Dictionary = e.get("colors", {})
	var grass := Color(0.3, 0.36, 0.16); var rock := Color(0.42, 0.38, 0.33)
	var gc := remastered.class_mean("grass")         # the colour the track's grass strips are drawn in (RemasteredMaterial._unify)
	if gc != Vector3.ZERO: grass = Color(gc.x, gc.y, gc.z).linear_to_srgb()
	elif int(sums.grass[1]) > 0:
		var v: Vector3 = sums.grass[0] / float(sums.grass[1]); grass = Color(v.x, v.y, v.z).linear_to_srgb()
	if int(sums.rock[1]) > 0:
		var v: Vector3 = sums.rock[0] / float(sums.rock[1]); rock = Color(v.x, v.y, v.z).linear_to_srgb()
	var pick := func(key: String, def: Color) -> Color:
		var a: Array = cols.get(key, [])
		return Color(a[0], a[1], a[2]) if a.size() == 3 else def
	grass = pick.call("grass", grass); rock = pick.call("rock", rock)
	var gm := remastered.class_mul("grass"); var rm := remastered.class_mul("rock")      # the look variant's colour factors
	grass = Color(grass.r * gm.x, grass.g * gm.y, grass.b * gm.z); rock = Color(rock.r * rm.x, rock.g * rm.y, rock.b * rm.z)
	m.set_shader_parameter("col_grass", grass)
	m.set_shader_parameter("col_rock", rock)
	var mc: Dictionary = (cls.get("grass", {}) as Dictionary).get("macro", {})
	var md: Array = mc.get("dry", [1.0, 1.0, 1.0]); var ml: Array = mc.get("lush", [1.0, 1.0, 1.0])
	m.set_shader_parameter("macro_dry", Vector3(md[0], md[1], md[2])); m.set_shader_parameter("macro_lush", Vector3(ml[0], ml[1], ml[2]))
	m.set_shader_parameter("macro_m", RemasteredMaterial.MACRO_M)
	m.set_shader_parameter("col_wood", pick.call("wood", Color(grass.r * 0.42, grass.g * 0.55, grass.b * 0.5)))
	m.set_shader_parameter("col_sand", pick.call("sand", Color(0.72, 0.66, 0.5)))
	m.set_shader_parameter("sea_level", _sea)
	m.set_shader_parameter("relief", float(e.get("relief", 1.0)))
	m.set_shader_parameter("wood_k", 1.0 if not (e.get("trees", {}) as Dictionary).is_empty() else 0.0)
	m.set_shader_parameter("aerial", _aerial)
	mats.append(m)
	return m

## Far trees (table "trees": {"models": [names of data/remastered/sets.json "models" with a baked picture], "per_km2": density
## inside the woods, "size": [from, to] m, "reach": m from the track}): cards on the near grid where the shader's
## wood mask is (the same noise, read here from the same texture), not on steep ground, the beach or the track, and
## right behind the track's painted tree walls (_skirt's _edge_trees). {"bufs": {model name: MultiMesh buffer},
## "box": [lowest, highest corner], "count"}.
func _trees(remastered: RemasteredMaterial, props: RemasteredProps, t: Dictionary, grid: Dictionary, rect: Rect2) -> Dictionary:
	var out := {"bufs": {}, "box": [Vector3.ZERO, Vector3.ZERO], "count": 0}
	if t.is_empty() or (grid.mesh as Array).is_empty(): return out
	var models := []
	for name: String in t.get("models", []):
		var mm := props.model_mesh(remastered, name)
		if not mm.is_empty() and props.impostor(name, mm[1], mm[2]) != null: models.append([name, mm[1]])
	if models.is_empty(): return out
	var noise := remastered.noise().get_image()
	if noise.is_compressed(): noise.decompress()
	var nw := noise.get_width()
	var nz := func(x: float, z: float) -> float:
		var u := fposmod(x, 1.0) * nw - 0.5; var v := fposmod(z, 1.0) * nw - 0.5
		var x0 := int(floor(u)); var z0 := int(floor(v))
		var fx := u - x0; var fz := v - z0
		var a := noise.get_pixel(posmod(x0, nw), posmod(z0, nw)).r; var b := noise.get_pixel(posmod(x0 + 1, nw), posmod(z0, nw)).r
		var c := noise.get_pixel(posmod(x0, nw), posmod(z0 + 1, nw)).r; var d := noise.get_pixel(posmod(x0 + 1, nw), posmod(z0 + 1, nw)).r
		return lerpf(lerpf(a, b, fx), lerpf(c, d, fx), fz)
	var per_m2 := float(t.get("per_km2", 1500.0)) / 1.0e6
	var size: Array = t.get("size", [7.0, 14.0])
	var reach := float(t.get("reach", TREE_REACH))
	var w: int = grid.w; var h: int = grid.h; var cell: float = grid.cell
	var ys: PackedFloat32Array = grid.y; var ok: PackedByteArray = grid.ok; var ds: PackedFloat32Array = grid.d
	var wd: PackedFloat32Array = grid.wood
	var rng := RandomNumberGenerator.new(); rng.seed = 90210
	var bufs := []
	for _m in models: bufs.append(PackedFloat32Array())
	var lo := Vector3(INF, INF, INF); var hi := Vector3(-INF, -INF, -INF)
	var count := 0
	var places := PackedVector3Array()
	for z in h - 1:
		for x in w - 1:
			var i := z * w + x
			if ok[i] + ok[i + 1] + ok[i + w] + ok[i + w + 1] < 4 or ds[i] > reach: continue
			var slope := maxf(absf(ys[i + 1] - ys[i]), absf(ys[i + w] - ys[i])) / cell
			if slope > 0.3 and wd[i] < 0.3: continue
			var cx := rect.position.x + (x + 0.5) * cell; var cz := rect.position.y + (z + 0.5) * cell
			var wood := smoothstep(0.50, 0.60, nz.call(cx / 2300.0, cz / 2300.0) * 0.7 + nz.call(cx / 610.0 + 0.3, cz / 610.0 + 0.3) * 0.3)
			wood = maxf(wood, wd[i])
			# thinner towards the reach: the ground's wood colour takes over
			var want := cell * cell * per_m2 * (0.04 + 0.96 * wood) * (1.0 - smoothstep(reach * 0.55, reach, ds[i]))
			var n := int(want) + (1 if rng.randf() < want - int(want) else 0)
			for _k in n:
				var fx := rng.randf(); var fz := rng.randf()
				var y := lerpf(lerpf(ys[i], ys[i + 1], fx), lerpf(ys[i + w], ys[i + w + 1], fx), fz)
				var d := lerpf(lerpf(ds[i], ds[i + 1], fx), lerpf(ds[i + w], ds[i + w + 1], fx), fz)
				if y < _sea + 3.0 or d < SKIRT * 0.6: continue
				places.append(Vector3(rect.position.x + (x + fx) * cell, y, rect.position.y + (z + fz) * cell))
	places.append_array(_edge_trees)
	for p in places:
		var which := rng.randi_range(0, models.size() - 1)
		var box: AABB = models[which][1]
		var s := rng.randf_range(float(size[0]), float(size[1])) / maxf(box.end.y, 0.01)
		var b: PackedFloat32Array = bufs[which]
		b.append_array(PackedFloat32Array([s, 0, 0, p.x, 0, s, 0, p.y - 0.3, 0, 0, s, p.z]))
		bufs[which] = b
		lo = lo.min(p); hi = hi.max(p); count += 1
	for k in models.size(): out.bufs[models[k][0]] = bufs[k]
	out.box = [lo, hi]; out.count = count
	return out

## The trees' MultiMeshes from _trees' buffers, one per model.
func _add_trees(remastered: RemasteredMaterial, props: RemasteredProps, t: Dictionary, bufs: Dictionary, box: Array, parent: Node3D) -> void:
	for name: String in bufs:
		var buf: PackedFloat32Array = bufs[name]
		var mm := props.model_mesh(remastered, name)
		if buf.is_empty() or mm.is_empty(): continue
		var card := props.impostor(name, mm[1], mm[2])
		if card == null: continue
		var sh := Shader.new(); sh.code = TREE_SHADER % [PostFx.A2C_RENDER_MODE, RemasteredProps.CARD_TEXEL + AERIAL, PostFx.ALPHA_EDGE]
		var m := ShaderMaterial.new(); m.shader = sh
		for p in ["tex", "size", "alpha_far"]: m.set_shader_parameter(p, card.get_shader_parameter(p))
		var tint: Array = t.get("tint", [0.8, 0.9, 0.75])
		m.set_shader_parameter("tint", Vector3(tint[0], tint[1], tint[2]))
		m.set_shader_parameter("aerial", _aerial)
		mats.append(m)
		var q := QuadMesh.new(); q.size = Vector2.ONE; q.material = m
		var mmesh := MultiMesh.new(); mmesh.transform_format = MultiMesh.TRANSFORM_3D
		mmesh.mesh = q; mmesh.instance_count = buf.size() / 12; mmesh.buffer = buf
		var mi := MultiMeshInstance3D.new(); mi.name = "remastered_horizon"; mi.multimesh = mmesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var lo: Vector3 = box[0]; var hi: Vector3 = box[1]
		mi.custom_aabb = AABB(lo - Vector3.ONE * 30.0, hi - lo + Vector3.ONE * 60.0)
		parent.add_child(mi); nodes.append(mi)

## Towns (table "city": [{"node": road node, "ahead": m along the road's direction there, "left": m to its left,
## "radius": m, "blocks": how many, "height": [from, to] m, "street": m between the streets, "seed"}]): boxes on a
## street grid, the tall ones in the middle, on the land's height; none in the sea, on the beach or on the track.
## {"buf": MultiMesh buffer (transform + 4 random numbers per block), "box": [lowest, highest corner]}.
func _city(list: Array) -> Dictionary:
	var buf := PackedFloat32Array()
	var lo := Vector3(INF, INF, INF); var hi := Vector3(-INF, -INF, -INF)
	for c: Dictionary in list:
		var nd := clampi(int(c.get("node", 0)), 0, _n - 1)
		var fwd := Vector2(-_left[nd].y, _left[nd].x)
		var mid := _pos[nd] + fwd * float(c.get("ahead", 0.0)) + _left[nd] * float(c.get("left", 0.0))
		var radius := float(c.get("radius", 800.0)); var street := float(c.get("street", 70.0))
		var hgt: Array = c.get("height", [10.0, 70.0])
		var rng := RandomNumberGenerator.new(); rng.seed = int(c.get("seed", 1))
		var turn := rng.randf() * PI
		var ax := Vector2.from_angle(turn); var ay := Vector2(-ax.y, ax.x)
		var cells := int(radius / street)
		var share := float(c.get("blocks", 120)) / maxf(PI * cells * cells, 1.0)
		for gz in range(-cells, cells + 1):
			for gx in range(-cells, cells + 1):
				var r := Vector2(gx, gz).length() / maxf(cells, 1)
				if r > 1.0 or rng.randf() > share * (1.6 - r): continue
				var p := mid + (ax * (gx + rng.randf_range(-0.15, 0.15)) + ay * (gz + rng.randf_range(-0.15, 0.15))) * street
				var y := _field(p.x, p.y)
				if not _q_ok or _q_d < SKIRT or _q_ds < 60.0 or y < _sea + 2.0: continue
				var k := (1.0 - r) * (1.0 - r)
				var hh := lerpf(float(hgt[0]), float(hgt[1]), k * rng.randf() + (1.0 - k) * 0.25 * rng.randf())
				hh = maxf(roundf(hh / FLOOR_H), 2.0) * FLOOR_H
				var sx := rng.randf_range(0.3, 0.6) * street; var sz := rng.randf_range(0.3, 0.6) * street
				if hh > float(hgt[1]) * 0.5: sx = minf(sx, 30.0); sz = minf(sz, 30.0)
				var bs := Basis(Vector3.UP, -turn + (PI * 0.5 if rng.randf() < 0.5 else 0.0)) * Basis.from_scale(Vector3(sx, hh + 4.0, sz))
				var o := Vector3(p.x, y - 4.0 + (hh + 4.0) * 0.5, p.y)
				buf.append_array(PackedFloat32Array([bs.x.x, bs.y.x, bs.z.x, o.x, bs.x.y, bs.y.y, bs.z.y, o.y, bs.x.z, bs.y.z, bs.z.z, o.z,
					rng.randf(), rng.randf(), rng.randf(), rng.randf()]))
				lo = lo.min(o - Vector3(sx, hh, sz)); hi = hi.max(o + Vector3(sx, hh, sz))
	return {"buf": buf, "box": [lo, hi]}

## The blocks' MultiMesh from _city's buffer.
func _add_city(buf: PackedFloat32Array, box_: Array, parent: Node3D) -> void:
	if buf.is_empty(): return
	var lo: Vector3 = box_[0]; var hi: Vector3 = box_[1]
	var sh := Shader.new(); sh.code = CITY_SHADER % AERIAL
	var m := ShaderMaterial.new(); m.shader = sh
	m.set_shader_parameter("floor_h", FLOOR_H)
	m.set_shader_parameter("aerial", _aerial)
	mats.append(m)
	var box := BoxMesh.new(); box.size = Vector3.ONE; box.material = m
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_custom_data = true
	mm.mesh = box; mm.instance_count = buf.size() / 16; mm.buffer = buf
	var mi := MultiMeshInstance3D.new(); mi.name = "remastered_horizon"; mi.multimesh = mm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(lo, hi - lo)
	parent.add_child(mi); nodes.append(mi)
