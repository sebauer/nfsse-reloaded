## Reimagined, roadside props (Reloaded only, EXPERIMENTAL, follows ReimaginedMaterial.enabled: --reimagined; docs/GRAPHICS.md
## "Reimagined"): the game's bitmap props (flat sprites) of a track drawn as 3D objects, by the table "props" of
## data/reimagined/<T>.json (glb material name of the sprite -> replacement; only CL1 so far):
##   {"model": <name>}   a plant model of data/reimagined/sets.json "models" (assets/reimagined/props/, ASSETS.md), scaled to the
##                       sprite's height, its foot at the sprite's foot, turned by a fixed random angle per prop;
##                       "thin": this share of them is not drawn at all (only plants no car can reach);
##   {"lamp": {...}}, {"pole": {...}}, {"parasol": {...}}   objects built here from the sprite's own measures
##                       (build_lamp, build_pole, build_parasol): tubes and boxes where the picture has them, the
##                       picture itself only for what is art (a lamp's banner, a pole's notice board);
##   {"sign": "diamond" | "rect"}   a road sign built here (build_sign): a metal plate with the picture's outline,
##                       the game's own sign graphic on its front, a bare back with brackets, a post with clamps.
## The game's artwork that stays (sign faces, lamp banners) is taken upscaled from gamedata/tracks/<T>/upscale/ when
## build_assets.py --only upscale made it ("art" in its map.json), else from the sprite's texture as it is.
## Only the drawing changes. The prop's node (prop_<i>) stays what main.gd, CarLights and the game logic know: the new
## parts are its children, so knocking a prop over (main.gd _draw_props turns the node) lays the model down with it,
## and collisions (TrackRoad's prop data) never see any of this. Props not in the table, animated props and glowing
## sprites (data/lights/emissive_<T>.json, the street lamps' lenses) keep the game's sprite.
## Far away: built objects and signs are drawn within their "range", the game's sprite (and its sun-facing shadow
## copy) beyond it. A plant model is drawn within its "near" distance; beyond that a card with pictures of the
## model itself stands in (baked by tools/bake_impostors.gd: OCTA_SHADER with a view atlas, lit like the model, for
## the models with "octa" in the table; IMPOSTOR_SHADER with one front picture for the others): thousands of leaf
## triangles smaller than a pixel flicker, a filtered picture does not.
##
## main.gd keeps one instance (`reimagined_props`): apply() after _collect_props and _collect_prop_anim.
class_name ReimaginedProps
extends RefCounted

const RANGE_DEFAULT := 300.0     # m: within this distance of the camera the model is drawn, beyond it the sprite
const RANGE_MARGIN := 15.0       # m of hysteresis around the range
const POST_COLOR := Color(0.56, 0.57, 0.58)    # galvanised steel of the sign posts and the boards' backs
const POST_SIDES := 10

## The far stand-in of a plant model: a picture of the model (square, `tex`) on a card that turns about the prop's own
## upright axis to face the view (in the shadow pass: the sun, so it casts the right shadow). Cut-out by alpha test
## (no blending: it sorts and shadows like solid geometry), with alpha to coverage on the cut as the game's sprites
## (PostFx: smooth edges under MSAA, no effect without). The smaller mip levels average the leaves' alpha down, so
## a fixed threshold would thin the crown out with distance: the threshold drops with the mip level instead (0.5 at
## full size ... ALPHA_FAR), which keeps the covered area about the same.
const ALPHA_FAR := 0.2
## Model <-> card (since the stabilisation round): no switch, a dissolve per pixel by the pixel's own distance from
## the camera. Over the last FADE m before "near" the model is thinned out by a fixed screen pattern (interleaved
## gradient noise, as Godot's own distance fade) and the card shows in exactly the pixels the model leaves out
## (`fade`: the model is whole up to x m, gone at y). So nothing pops, and every instance of a MultiMesh changes
## over at its own distance. `far`: the card itself dissolves from x to y m (the scatter's end). Not in the sun's
## shadow pass (an orthogonal projection: `ortho`): there the card is always whole (it casts the plant's shadow
## at every distance, see ReimaginedProps.shadows_full) and faces the sun.
## The card turns about the plant's upright axis towards the CAMERA'S PLACE, not against its view direction: it
## does not turn when the camera pans, and at the edge of a wide picture it is not seen at an angle.
## `temporal_dither` (PostFx, project.godot [shader_globals]): with TAA / FSR 2 the pattern moves every frame and
## adds up to an even cross-fade; 0 otherwise (the pattern stands).
## The cards' picture lookup, shared by every card shader (this one, ReimaginedForest.CARD_SHADER, ReimaginedHorizon.TREE_SHADER).
## `card_bias` (PostFx, project.godot [shader_globals]): with FSR 2 the picture is read this many mip levels
## coarser (colour and alpha; the threshold's `lod` counts it in). The cut then follows a pre-filtered alpha: twigs
## and gaps smaller than about two pixels merge into the crown's outline instead of toggling with FSR 2's camera
## jitter, which it does not settle on (docs/GRAPHICS.md "Flicker of a still picture"). 0 in the other modes and in
## an orthogonal pass (the sun's shadows, the impostor bake).
const CARD_TEXEL := """
global uniform float card_bias;
vec4 card_texel(sampler2D t, vec2 uv, float bias, out float lod) {
	vec2 ts = vec2(textureSize(t, 0));
	vec2 dx = dFdx(uv) * ts, dy = dFdy(uv) * ts;
	lod = 0.5 * log2(max(max(dot(dx, dx), dot(dy, dy)), 1e-8)) + bias;
	return texture(t, uv, bias);
}
"""
const IMPOSTOR_SHADER := """
shader_type spatial;
render_mode cull_disabled, world_vertex_coords%s;
global uniform float temporal_dither;
%s
uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float size = 10.0;
uniform float alpha_far = 0.2;
uniform vec2 fade = vec2(-2.0, -1.0);
uniform vec2 far = vec2(1.0e8, 2.0e8);
varying vec3 n_world;
varying flat float ortho;
void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 up = MODEL_MATRIX[1].xyz;
	float s = length(up); up /= s;
	ortho = PROJECTION_MATRIX[3][3];
	vec3 to_view = ortho > 0.5 ? INV_VIEW_MATRIX[2].xyz : CAMERA_POSITION_WORLD - origin;
	vec3 right = normalize(cross(up, to_view));
	VERTEX = origin + (right * (UV.x - 0.5) + up * (1.0 - UV.y)) * size * s;
	n_world = normalize(up * 0.8 + cross(right, up) * 0.6);
	NORMAL = n_world;
}
void fragment() {
	if (ortho < 0.5) {
		float d = length(VERTEX);
		float ign = fract(52.9829189 * fract(dot(FRAGCOORD.xy + temporal_dither, vec2(0.06711056, 0.00583715))));
		float model = 1.0 - smoothstep(fade.x, fade.y, d);
		if (model >= max(ign, 0.001) || 1.0 - smoothstep(far.x, far.y, d) < max(ign, 0.001)) discard;
	}
	float lod;
	vec4 c = card_texel(tex, UV, ortho > 0.5 ? 0.0 : card_bias, lod);
	ALBEDO = c.rgb;
	ALPHA = c.a; ALPHA_SCISSOR_THRESHOLD = mix(0.5, alpha_far, clamp(lod / 4.0, 0.0, 1.0));
	ALPHA_ANTIALIASING_EDGE = %.3f;             // added to the threshold (PostFx.ALPHA_EDGE)
	ROUGHNESS = 0.7; SPECULAR = 0.2;
	BACKLIGHT = vec3(0.2, 0.25, 0.09);          // as the model's leaves: light through the crown
	NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);
}
"""
## The plant and rock models' material: what their imported StandardMaterial3D did (colour, normal, AO / roughness
## maps, leaves cut out by alpha test with alpha to coverage and lit from behind), plus the dissolve towards the
## card (`fade`, see IMPOSTOR_SHADER; the same pattern, the other half of the pixels). A StandardMaterial3D has a
## distance fade of its own, but it also runs in the shadow passes with the light's distance; and its generated
## shader cannot be changed. Plain trilinear filtering, as the import's materials: anisotropic filtering of the four
## maps on every leaf cost three times the whole material (measured, 5120 x 1440). %s: cull mode, alpha to coverage;
## cut-out lines.
## Crown normals (leaf surfaces only: `crown.y` > 0; 2026-12-17): every leaf of a scanned plant has its own normal,
## so a crown is lit leaf by leaf, a speckle of bright and dark that turns to noise once the leaves are a few pixels
## small. The light's normal is therefore blended towards the crown's: the direction from the crown's centre
## (`crown_mid`, model space) to the leaf, by `crown.x` near the camera ... `crown.y` from `crown_dist.y` m on (and
## in an orthogonal projection: the impostor bake, so the card's picture is the model's far look). The crown gets
## a lit and a shaded side like one body; near the camera a share of the leaves' own play of light stays.
## Far leaves (`alpha_mip`, ALPHA_MIP): the maps have mipmaps (else the minified leaves alias and flicker), and the
## smaller mip levels average a leaf's alpha down, so with one fixed threshold the far leaves thin out and a crown
## falls apart. The threshold follows the mip level instead: per level the value that cuts out as much of the
## texels the mesh shows as level 0 does (measured by tools/make_reimagined_props.py mips, leaf_alpha.json).
## `mip_max` (LEAF_MIP_MAX on the leaves): no level beyond it is read. A level whose texels are bigger than a leaf
## cluster holds the mean alpha of the map's empty parts too; the leaves of a far tree would all pass or all fail
## the cut (found: a jacaranda at 200 m lost half its crown).
const ALPHA_MIP := """
uniform float alpha_mip[8];                   // the alpha threshold per mip level of the colour map
uniform float mip_max = 16.0;
float alpha_at(float lod) {
	float l = clamp(lod, 0.0, 6.999); int i = int(l);
	return mix(alpha_mip[i], alpha_mip[i + 1], l - float(i));
}
vec4 leaf_texel(sampler2D t, vec2 uv, out float lod) {
	vec2 ts = vec2(textureSize(t, 0)); vec2 dx = dFdx(uv) * ts, dy = dFdy(uv) * ts;
	lod = min(0.5 * log2(max(max(dot(dx, dx), dot(dy, dy)), 1e-8)), mip_max);
	return textureLod(t, uv, lod);
}
"""
## Inner shadow of a crown (a look variant's "crown": shade, clump, rim; 2026-12-18): with the crown normals a crown
## is lit as one smooth body, a green lump. A leaf's place in the crown (the leaves' box: `crown_c` centre,
## `crown_h` half size, model space) darkens it: the inside (within `crown_shade.y` ... `.z` of the box's radius)
## and the underside by up to `crown_shade.x`, as if the outer leaves shaded them, and `crown_clump` x a smooth
## pattern of some 1 m gives the clusters their own brightness. Shared by the model and its view atlas card
## (the card finds the leaf's place from its depth map), so they stay alike. crown_rim: the outer leaves pass more
## light from behind (x 1 + rim), the inner ones less.
const CROWN_CODE := """
uniform vec3 crown_c = vec3(0.0, 5.0, 0.0);
uniform vec3 crown_h = vec3(5.0);
uniform vec3 crown_shade = vec3(0.0, 0.3, 0.95);
uniform float crown_clump = 0.0;
uniform float crown_rim = 0.0;
float crown_shell(vec3 p) {                   // 0 deep inside the crown ... 1 at its outer leaves
	return smoothstep(crown_shade.y, crown_shade.z, length((p - crown_c) / crown_h));
}
float crown_occ(vec3 p) {                     // x the leaf's colour
	float under = smoothstep(0.1, -0.7, (p.y - crown_c.y) / crown_h.y);
	float cl = sin(p.x * 3.3 + p.y * 2.6) * sin(p.z * 3.7 - p.y * 1.4);
	return (1.0 - crown_shade.x * max(1.0 - crown_shell(p), under * 0.7)) * (1.0 + crown_clump * cl);
}
// Colour variety of the leaves (a look variant's "plants"; plant_colour, 2026-12-18): x the species' `tone`, then per
// plant (a hash of its place, the same for model and card) and in patches of some 60 m: a hue towards olive-gold
// or blue-green (vary.x), lighter / darker (vary.y), more / less saturated (vary.z), and a share of the plants
// (vary.w, more of them in the dry patches) dry-yellowed (`vary_dry`) or, one in four of those, reddish brown
// (`vary_red`), their brightness kept. Never in the bake (the card applies it itself).
uniform vec3 tone = vec3(1.0);
uniform vec4 vary = vec4(0.0);
uniform vec3 vary_dry : source_color = vec3(0.80, 0.68, 0.36);
uniform vec3 vary_red : source_color = vec3(0.56, 0.42, 0.27);
float plant_hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
vec3 plant_colour(vec3 c, vec3 o) {
	c *= tone;
	if (dot(vary, vec4(1.0)) <= 0.0) return c;
	vec2 q = floor(o.xz * 2.0 + 0.5);
	float h1 = plant_hash(q), h2 = plant_hash(q + 17.3), h3 = plant_hash(q + 41.9), h4 = plant_hash(q + 5.1);
	vec2 pc = o.xz / 60.0; vec2 i = floor(pc); vec2 f = smoothstep(0.0, 1.0, fract(pc));
	float pn = mix(mix(plant_hash(i), plant_hash(i + vec2(1.0, 0.0)), f.x), mix(plant_hash(i + vec2(0.0, 1.0)), plant_hash(i + vec2(1.0, 1.0)), f.x), f.y);
	vec3 luma = vec3(0.2126, 0.7152, 0.0722);
	float l0 = dot(c, luma);
	float hue = clamp((h1 - 0.5) * 1.3 + (pn - 0.5) * 1.4, -1.0, 1.0) * vary.x;   // + olive-gold, - blue-green
	c *= vec3(1.0 + 0.45 * hue, 1.0 + 0.06 * hue, 1.0 - 0.5 * hue);
	c *= l0 / max(dot(c, luma), 1e-4);
	c = mix(vec3(dot(c, luma)), c, 1.0 + ((h3 - 0.5) * 1.2 + (pn - 0.5) * 0.5) * vary.z);
	c *= 1.0 + ((h2 - 0.5) * 1.6 - 0.15) * vary.y;
	float dry = step(1.0 - vary.w * (0.4 + 1.2 * pn), h4);
	vec3 dc = fract(h4 * 7.31) < 0.25 ? vary_red : vary_dry;
	c = mix(c, dc * (dot(c, luma) * 1.05 / max(dot(dc, luma), 1e-4)), dry * (0.4 + 0.25 * h1));
	return max(c, vec3(0.0));
}
"""
const PLANT_SHADER := """
shader_type spatial;
render_mode %s%s;
global uniform float temporal_dither;
""" + ALPHA_MIP + CROWN_CODE + """
uniform sampler2D albedo_tex : source_color, hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float normal_scale = 1.0;
uniform sampler2D rough_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec4 rough_ch = vec4(0.0, 1.0, 0.0, 0.0);
uniform float roughness = 1.0;
uniform sampler2D ao_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec4 ao_ch = vec4(1.0, 0.0, 0.0, 0.0);
uniform float ao_light = 0.0;
uniform float specular = 0.5;
uniform vec3 backlight = vec3(0.0);
uniform float vertex_colour = 0.0;
uniform float scissor = 0.5;
uniform vec2 fade = vec2(1.0e8, 2.0e8);       // whole up to x m, gone at y: the next level (coarser model, card) takes over
uniform vec2 fade_in = vec2(-2.0, -1.0);     // the finer model's `fade`: this one shows in the pixels that one leaves out
uniform vec2 crown = vec2(0.0);              // blend to the crown's normal: near the camera, far (0: none)
uniform vec2 crown_dist = vec2(10.0, 50.0);  // m: near blend up to x, far blend from y
uniform vec3 crown_mid = vec3(0.0, 5.0, 0.0);
varying flat float ortho;
varying vec3 crown_n;
varying vec3 model_p;
void vertex() {
	ortho = PROJECTION_MATRIX[3][3];
	crown_n = MODELVIEW_NORMAL_MATRIX * normalize(VERTEX - crown_mid + vec3(0.0, 1.0e-4, 0.0));
	model_p = VERTEX;
}
void fragment() {
	float d = length(VERTEX);
	if (ortho < 0.5) {
		float ign = max(fract(52.9829189 * fract(dot(FRAGCOORD.xy + temporal_dither, vec2(0.06711056, 0.00583715)))), 0.001);
		if (1.0 - smoothstep(fade.x, fade.y, d) < ign || 1.0 - smoothstep(fade_in.x, fade_in.y, d) >= ign) discard;
	}
	float lod;
	vec4 c = leaf_texel(albedo_tex, UV, lod) * albedo;
	ALBEDO = c.rgb * mix(vec3(1.0), COLOR.rgb, vertex_colour);
%s
	float ck = ortho > 0.5 ? crown.y : mix(crown.x, crown.y, smoothstep(crown_dist.x, crown_dist.y, d));
	if (ck > 0.0) NORMAL = normalize(mix(NORMAL, normalize(crown_n), ck));
	NORMAL_MAP = texture(normal_tex, UV).rgb; NORMAL_MAP_DEPTH = normal_scale * (1.0 - ck);
	ROUGHNESS = min(dot(texture(rough_tex, UV), rough_ch) * roughness, 0.95);   // (above: the road's tag, RoadReflections)
	AO = dot(texture(ao_tex, UV), ao_ch); AO_LIGHT_AFFECT = ao_light;
	SPECULAR = specular * (1.0 - ck); METALLIC = 0.0;     // (one normal for a crown: no sheen of the sun or sky on all of it)
	BACKLIGHT = backlight;
	if (crown.y > 0.0 && ortho < 0.5) {                   // a leaf: its place in the crown (not in the bake: the card does the same)
		ALBEDO = plant_colour(ALBEDO, MODEL_MATRIX[3].xyz) * crown_occ(model_p);
		BACKLIGHT *= mix(1.0 - 0.6 * crown_shade.x, 1.0 + crown_rim, crown_shell(model_p));
	}
}
"""
## The far stand-in of a plant model with a view atlas (data/reimagined/sets.json "octa"; baked by tools/bake_impostors.gd +
## tools/pack_impostors.py): an octahedral impostor (after Ryan Brucks' "Octahedral Impostors", Epic Games 2018; no
## code taken). The atlas holds grid x grid views of the model from the upper half of the directions around it
## (octa_dir: its border is the horizon, its centre the view from above), not lit: `tex_a` colour + coverage,
## `tex_n` the model's light normal (model space) + depth, `tex_m` leaf / wood and roughness.
##   - The card is a square of 2 x `radius` through the model's `centre`, square to the direction from the centre
##     to the camera's place. A camera below the centre's height is treated as one at that height (the atlas ends
##     at the horizon; the card then stands upright, so its foot does not dip into the ground). In an orthogonal
##     pass (the sun's shadows) the card stands upright, turned to the light, and shows the plant as the light sees
##     it: the shadow on the ground is the plant's own outline from the sun, and the plane that shades the far half
##     of the plant itself (model or card) goes through its axis, as IMPOSTOR_SHADER's card does. (Square to the
##     light it would put everything below the centre in shadow: a palm's trunk dark from the middle down.)
##   - The direction, in the model's own frame (so a model's turn shows a different side), picks the three views
##     around it and their weights (vertex(), the same for the whole card). Per view the fragment's line of sight
##     is cut with that view's picture plane and, with the view's depth there, once more with the plane through
##     the surface (`parallax`): the three pictures lie on each other where the crown is, so circling the plant
##     blends them without ghosts or a pop.
##   - Lit like the model, by the engine's own light code with the model's inputs: albedo, the baked normal (the
##     crown normals at their far blend and the normal maps are in it), roughness, the leaves' sheen and light from
##     behind by `tex_m`. LIGHT_VERTEX is the surface's own place (from the depth), so the card takes shadows as
##     the model does: the half of the crown behind its own shadow card lies in shadow on both.
##   - The cut: alpha test with the threshold per mip level that keeps the crown's coverage (`alpha_mip`, measured
##     by the packer); `card_bias` (FSR 2) reads every map that much coarser, as CARD_TEXEL.
##   - `fade`, `far`, `temporal_dither`: the dissolves, as IMPOSTOR_SHADER.
## %s: alpha to coverage; PostFx.ALPHA_EDGE.
const OCTA_SHADER := """
shader_type spatial;
render_mode cull_disabled, world_vertex_coords%s;
global uniform float temporal_dither;
global uniform float card_bias;
""" + ALPHA_MIP + CROWN_CODE + """
uniform sampler2D tex_a : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D tex_n : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D tex_m : filter_linear_mipmap, repeat_disable;
uniform float grid = 8.0;                     // views per side
uniform float frame = 256.0;                  // pixels per view
uniform vec3 centre = vec3(0.0);              // model space
uniform float radius = 5.0;                   // model units: half the side of a view (the bounding sphere's x IMPOSTOR_K)
uniform vec2 fade = vec2(-2.0, -1.0);
uniform vec2 far = vec2(1.0e8, 2.0e8);
uniform vec3 backlight = vec3(0.32, 0.4, 0.14);   // of the leaves
uniform vec2 spec = vec2(0.2, 0.05);          // SPECULAR of wood, leaves
uniform float parallax = 1.0;
varying vec3 rel;                             // the card's point from the centre, in the model's frame (model units)
varying flat vec3 eye;                        // ... the camera's place
varying flat vec3 beam;                       // ... an orthogonal pass' direction of view
varying flat float ortho;
varying flat vec3 m0;                         // the model's axes in the world (unit)
varying flat vec3 m1;
varying flat vec3 m2;
varying flat float scl;
varying flat vec4 cells;                      // the three views: a.xy, b.xy
varying flat vec2 cell_c;
varying flat vec3 wgt;
vec3 octa_dir(vec2 e) {                       // ReimaginedProps.octa_dir
	vec2 t = e * 2.0 - 1.0; vec2 p = vec2(t.x + t.y, t.x - t.y) * 0.5;
	return normalize(vec3(p.x, 1.0 - abs(p.x) - abs(p.y), p.y));
}
vec3 view_right(vec3 d) {                     // a view's picture axes: right, and up = cross(d, right)
	return abs(d.y) > 0.999 ? vec3(1.0, 0.0, 0.0) : normalize(cross(vec3(0.0, 1.0, 0.0), d));
}
void vertex() {
	scl = length(MODEL_MATRIX[1].xyz);
	m0 = MODEL_MATRIX[0].xyz / scl; m1 = MODEL_MATRIX[1].xyz / scl; m2 = MODEL_MATRIX[2].xyz / scl;
	vec3 c = (MODEL_MATRIX * vec4(centre, 1.0)).xyz;
	ortho = PROJECTION_MATRIX[3][3];
	vec3 to_view = ortho > 0.5 ? INV_VIEW_MATRIX[2].xyz : CAMERA_POSITION_WORLD - c;
	eye = vec3(dot(to_view, m0), dot(to_view, m1), dot(to_view, m2)) / scl;
	vec3 vm = normalize(eye);
	beam = -vm;
	vec3 vc = vec3(vm.x, max(vm.y, 0.0), vm.z);
	vc = dot(vc, vc) < 1.0e-6 ? vec3(1.0, 0.0, 0.0) : normalize(vc);
	vec2 pp = vc.xz / (abs(vc.x) + abs(vc.y) + abs(vc.z));
	vec2 g = (vec2(pp.x + pp.y, pp.x - pp.y) * 0.5 + 0.5) * (grid - 1.0);
	vec2 cl = clamp(floor(g), vec2(0.0), vec2(grid - 2.0)); vec2 f = g - cl;
	cells = vec4(cl, cl + (f.x > f.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0))); cell_c = cl + 1.0;
	wgt = vec3(1.0 - max(f.x, f.y), abs(f.x - f.y), min(f.x, f.y));
	// the card: square to that direction; in an orthogonal pass upright (and as much taller as the light is steep)
	vec3 pn = ortho > 0.5 ? normalize(vec3(vc.x, 0.0, vc.z) + vec3(1.0e-5, 0.0, 0.0)) : vc;
	vec3 rm = view_right(pn);
	rel = (rm * (UV.x - 0.5) + cross(pn, rm) * ((0.5 - UV.y) / max(dot(pn, vc), 0.3))) * 2.0 * radius;
	VERTEX = c + (m0 * rel.x + m1 * rel.y + m2 * rel.z) * scl;
	NORMAL = m0 * vc.x + m1 * vc.y + m2 * vc.z;
}
void octa_view(vec2 cell, float w, vec3 o, vec3 dir, float coarse, inout vec4 col, inout vec4 nd, inout vec2 mt, inout float lod) {
	if (w < 0.004) return;
	vec3 dv = octa_dir(cell / (grid - 1.0));
	vec3 r = view_right(dv); vec3 u = cross(dv, r);
	float dn = min(dot(dir, dv), -0.05);          // (the line of sight runs against a view's direction)
	vec3 q = o - dir * (dot(o, dv) / dn);         // ... and meets its picture plane (through the centre) here
	vec2 uv = vec2(dot(q, r), -dot(q, u)) / (2.0 * radius) + 0.5;
	vec2 gx = dFdx(uv) * coarse, gy = dFdy(uv) * coarse;
	vec2 lo = vec2(0.5 / frame), hi = 1.0 - lo;
	if (parallax > 0.0) {                         // the surface is `h` before that plane: cut again there
		float h = (textureGrad(tex_n, (cell + clamp(uv, lo, hi)) / grid, gx / grid, gy / grid).a * 2.0 - 1.0) * radius * parallax;
		q = o + dir * ((h - dot(o, dv)) / dn);
		uv = vec2(dot(q, r), -dot(q, u)) / (2.0 * radius) + 0.5;
	}
	if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) return;
	vec2 at = (cell + clamp(uv, lo, hi)) / grid;
	vec4 a = textureGrad(tex_a, at, gx / grid, gy / grid);
	vec4 n = textureGrad(tex_n, at, gx / grid, gy / grid);
	float k = w * a.a;
	col += vec4(a.rgb * k, k); nd += vec4(n.rgb * 2.0 - 1.0, n.a) * k;
	mt += textureGrad(tex_m, at, gx / grid, gy / grid).rg * k;
	vec2 tx = gx * frame, ty = gy * frame;
	lod = max(lod, 0.5 * log2(max(max(dot(tx, tx), dot(ty, ty)), 1e-8)));
}
void fragment() {
	if (ortho < 0.5) {
		float d = length(VERTEX);
		float ign = fract(52.9829189 * fract(dot(FRAGCOORD.xy + temporal_dither, vec2(0.06711056, 0.00583715))));
		float model = 1.0 - smoothstep(fade.x, fade.y, d);
		if (model >= max(ign, 0.001) || 1.0 - smoothstep(far.x, far.y, d) < max(ign, 0.001)) discard;
	}
	vec3 o = ortho > 0.5 ? rel : eye;
	vec3 dir = ortho > 0.5 ? beam : rel - eye;
	float coarse = ortho > 0.5 ? 1.0 : exp2(card_bias);
	vec4 col = vec4(0.0); vec4 nd = vec4(0.0); vec2 mt = vec2(0.0); float lod = -8.0;
	octa_view(cells.xy, wgt.x, o, dir, coarse, col, nd, mt, lod);
	octa_view(cells.zw, wgt.y, o, dir, coarse, col, nd, mt, lod);
	octa_view(cell_c, wgt.z, o, dir, coarse, col, nd, mt, lod);
	float inv = 1.0 / max(col.a, 1.0e-4);
	ALBEDO = col.rgb * inv;
	ALPHA = col.a; ALPHA_SCISSOR_THRESHOLD = alpha_at(lod);
	ALPHA_ANTIALIASING_EDGE = %.3f;             // added to the threshold (PostFx.ALPHA_EDGE)
	vec3 nm = normalize(nd.xyz + vec3(0.0, 1.0e-5, 0.0));
	NORMAL = normalize((VIEW_MATRIX * vec4(m0 * nm.x + m1 * nm.y + m2 * nm.z, 0.0)).xyz);
	float leaf = mt.x * inv;
	ROUGHNESS = min(mt.y * inv, 0.95); SPECULAR = mix(spec.x, spec.y, leaf); METALLIC = 0.0;
	BACKLIGHT = backlight * leaf;
	if (ortho < 0.5) {
		float h = (nd.a * inv * 2.0 - 1.0) * radius;
		LIGHT_VERTEX = VERTEX + normalize(-VERTEX) * (h * scl);
		vec3 pm = centre + rel + normalize(eye - rel) * h;        // the surface's place in the model (as the model's crown_occ)
		ALBEDO = mix(ALBEDO, plant_colour(ALBEDO, MODEL_MATRIX[3].xyz), leaf) * mix(1.0, crown_occ(pm), leaf);
		BACKLIGHT *= mix(1.0 - 0.6 * crown_shade.x, 1.0 + crown_rim, crown_shell(pm));
	}
}
"""
const FADE := Vector2(0.15, 8.0)   # the dissolve's length: this share of "near", at least y m
const CROWN_DIST := Vector2(10.0, 50.0)   # m: the near blend up to x, the far blend from y
const CROWN_CENTRE := 0.1         # the crown's centre: this share up the leaves' box (low: the normals point up and out, the shaded side stays soft)
const LEAF_MIP_MAX := 5.0         # the leaves' colour maps are read up to this mip level (ALPHA_MIP `mip_max`)
const LEAF_ALPHA := "props/leaf_alpha.json"   # below ASSET_DIR: the leaves' alpha threshold per mip level (ALPHA_MIP)
const LOD_K_MAX := 6.0
const THIN_CLEAR := 2.0           # m beyond the road's barrier from which a plant may be left out ("thin")
const NEAR_DEFAULT := 60.0       # m: a plant model within, its impostor card beyond (data/reimagined/sets.json "near"; x lod_k)
const IMPOSTOR_K := 1.05         # the impostor picture covers this × the model's biggest extent (bake_impostors.gd)
const METAL := Color(0.62, 0.63, 0.64)   # galvanised steel (sRGB): sign backs, posts, brackets

var models := 0                 # props drawn as a model on the current track
var signs := 0                  # props drawn as a 3D sign
var built := 0                  # props drawn as a built object (lamp, pole, parasol)
var thinned := 0                # plants left out (table "props": "thin")
var _road: TrackRoad
var _built := {}                # "<kind> <material> <size>" -> Mesh
var _mesh := {}                 # model name -> [Mesh, AABB] (null: not readable)
var _sign := {}                 # Texture2D -> uv box [u0, v0, u1, v1] of a sign picture's board, [] (none found)
var _art := {}                  # the current track's upscaled artwork: glb material name -> {"tex", "box"}
var _impostor := {}             # model name -> ShaderMaterial of its card (null: no picture baked)
var _octa := {}                 # model name -> ShaderMaterial of its view atlas card (OCTA_SHADER; null: none baked)
var _card: QuadMesh
var _road_dir := Vector3.FORWARD   # the road's direction at the prop being replaced (apply)
var _plant_mats := {}           # model name -> [ShaderMaterial] of its surfaces (PLANT_SHADER): their `fade` follows lod_k
## Panel "Plant detail distance" (--lod=<k>, default 1): x the models' "near" (data/reimagined/sets.json): the plants and
## rocks are models within it and cards beyond. The cost of the plants goes about with its square.
static var lod_k := 4.25
## Panel "Plant shadows from the models" (--plantshadows=full; default off = fast): off, a plant's shadow is cast by
## its card at every distance (2 triangles facing the sun; the model casts none); on, by the model within "near"
## (173 000 triangles for a tree, into every shadow split it reaches).
static var shadows_full := false
## --noocta: the plants' far cards are the one front picture (IMPOSTOR_SHADER) also where a view atlas is baked
## (the cards before 2026-12-18, to compare). --octaparallax=<0..1>: x OCTA_SHADER's depth correction.
static var octa_on := true
static var octa_parallax := 1.0
static var leaf_a2c := true     # --noleafa2c: the models' leaves cut out without alpha to coverage (measuring)
## Crown normals of the plant models' leaves (PLANT_SHADER; --crown=<far>, --crownnear=<near>; 0 = the leaves' own
## normals, 1 = the crown's alone), per model x data/reimagined/sets.json "crown" (0 for the forest's models).
static var crown_far := 0.85
static var crown_near := 0.5
## --noleafmips: the plant models' maps read without their mip levels, the leaves' threshold as before them (x 0.4
## from mip level 1 ... 4): the look and the flicker before 2026-12-18, to compare.
static var leaf_mips := true
static var _leaf_alpha := {}    # LEAF_ALPHA "levels" (read once)

func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--lod="): lod_k = clampf(float(a.substr(6)), 0.25, LOD_K_MAX)
		if a.begins_with("--plantshadows="): shadows_full = a.substr(15) == "full"
		if a == "--noleafa2c": leaf_a2c = false
		if a.begins_with("--crown="): crown_far = clampf(float(a.substr(8)), 0.0, 1.0)
		if a.begins_with("--crownnear="): crown_near = clampf(float(a.substr(12)), 0.0, 1.0)
		if a == "--noleafmips": leaf_mips = false
		if a == "--noocta": octa_on = false
		if a.begins_with("--octaparallax="): octa_parallax = clampf(float(a.substr(15)), 0.0, 1.0)

## Metres within which model `info` (an entry of data/reimagined/sets.json "models") is drawn as a model: its "near" x lod_k,
## at least its "near_min" (a plant whose card cannot stand in for it from near: the palm's feathery fronds).
static func near_of(info: Dictionary) -> float:
	return maxf(float(info.get("near", NEAR_DEFAULT)) * lod_k, float(info.get("near_min", 0.0)))
## ... and within which as its full model, where it has a coarser one too ("lod", "lod_from"); else 0.
static func lod_from(info: Dictionary) -> float:
	return float(info.get("lod_from", 0.0)) * lod_k if info.has("lod") else 0.0
## The dissolve that ends at `d` m: whole up to x, gone at y (= d).
static func band(d: float) -> Vector2:
	return Vector2(d - maxf(d * FADE.x, FADE.y), d)
static func fade_of(info: Dictionary) -> Vector2:
	return band(near_of(info))

## StandardMaterial3D `bm` of a plant model as a PLANT_SHADER material (see there).
static func plant_material(bm: BaseMaterial3D) -> ShaderMaterial:
	var cut := bm.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	var sh := Shader.new()
	sh.code = PLANT_SHADER % ["cull_disabled" if bm.cull_mode == BaseMaterial3D.CULL_DISABLED else "cull_back",
		PostFx.A2C_RENDER_MODE if cut and leaf_a2c else "",
		("\tALPHA = c.a; ALPHA_SCISSOR_THRESHOLD = alpha_at(lod);" + ("\n\tALPHA_ANTIALIASING_EDGE = %.3f;" % PostFx.ALPHA_EDGE if leaf_a2c else "")) if cut else ""]
	if not leaf_mips: sh.code = sh.code.replace("filter_linear_mipmap", "filter_linear")
	var m := ShaderMaterial.new(); m.shader = sh; m.resource_name = bm.resource_name
	var ch := [Vector4(1, 0, 0, 0), Vector4(0, 1, 0, 0), Vector4(0, 0, 1, 0), Vector4(0, 0, 0, 1), Vector4(0.333, 0.333, 0.333, 0)]
	m.set_shader_parameter("albedo_tex", bm.albedo_texture); m.set_shader_parameter("albedo", bm.albedo_color)
	m.set_shader_parameter("vertex_colour", 1.0 if bm.vertex_color_use_as_albedo else 0.0)
	if bm.normal_enabled: m.set_shader_parameter("normal_tex", bm.normal_texture); m.set_shader_parameter("normal_scale", bm.normal_scale)
	m.set_shader_parameter("rough_tex", bm.roughness_texture); m.set_shader_parameter("rough_ch", ch[bm.roughness_texture_channel])
	m.set_shader_parameter("roughness", bm.roughness)
	if bm.ao_enabled:
		m.set_shader_parameter("ao_tex", bm.ao_texture); m.set_shader_parameter("ao_ch", ch[bm.ao_texture_channel])
		m.set_shader_parameter("ao_light", bm.ao_light_affect)
	m.set_shader_parameter("specular", bm.metallic_specular)
	if bm.backlight_enabled: m.set_shader_parameter("backlight", Vector3(bm.backlight.r, bm.backlight.g, bm.backlight.b))
	m.set_shader_parameter("scissor", bm.alpha_scissor_threshold)
	m.set_shader_parameter("alpha_mip", alpha_levels("", "", bm.alpha_scissor_threshold))
	if cut and leaf_mips: m.set_shader_parameter("mip_max", LEAF_MIP_MAX)
	return m

## The alpha threshold per mip level (ALPHA_MIP) of material `mat` of model `file` (below ASSET_DIR): measured
## (LEAF_ALPHA), else the cutoff at every level. With --noleafmips: the ramp used before the maps had mip levels.
static func alpha_levels(file: String, mat: String, cutoff: float, fill := 1.0) -> PackedFloat32Array:
	var out := PackedFloat32Array(); out.resize(8); out.fill(cutoff)
	if not leaf_mips:
		for i in 8: out[i] = cutoff * lerpf(1.0, lerpf(1.0, 0.4, fill), smoothstep(1.0, 4.0, float(i)))
		return out
	if _leaf_alpha.is_empty():
		var fa := FileAccess.open("%s/%s" % [ReimaginedMaterial.ASSET_DIR, LEAF_ALPHA], FileAccess.READ)
		var d: Variant = JSON.parse_string(fa.get_as_text()) if fa != null else null
		_leaf_alpha = (d as Dictionary).get("levels", {}) if d is Dictionary else {}
		if _leaf_alpha.is_empty(): _leaf_alpha = {"": {}}; push_warning("Reimagined: no " + LEAF_ALPHA)
	var lv: Array = (_leaf_alpha.get(file.trim_prefix("props/"), {}) as Dictionary).get(mat, [])
	for i in mini(lv.size(), 8): out[i] = float(lv[i])
	return out

## ... again, after models were read that no prop uses (ReimaginedScatter: a model read after apply() had no
## dissolve until the next load, and ended at once where its node's range ends).
func refresh_fades(reimagined: ReimaginedMaterial) -> void:
	_set_fades(reimagined)

## The models' and cards' dissolve distances from the current lod_k (apply(); the materials outlive a reload).
func _set_fades(reimagined: ReimaginedMaterial) -> void:
	var infos: Dictionary = reimagined.sets().get("models", {})
	# the look variant's "crown": near = the crown-normal blend near the camera (else crown_near; the far blend is
	# in the cards' pictures and stays), dist = [m, m] the near blend up to / the far blend from, shade = [strength,
	# from, to] + clump + rim (CROWN_CODE)
	var cr: Dictionary = reimagined.look_now.get("crown", {})
	var sh: Array = cr.get("shade", [0.0, 0.3, 0.95])
	var shade := Vector3(sh[0], sh[1], sh[2])
	# the look variant's "plants": tone {model: rgb}, vary [hue, value, saturation, dry share], dry / red sRGB (CROWN_CODE)
	var pl: Dictionary = reimagined.look_now.get("plants", {})
	var tones: Dictionary = pl.get("tone", {})
	var va: Array = pl.get("vary", [0.0, 0.0, 0.0, 0.0])
	var dc: Array = pl.get("dry", [0.80, 0.68, 0.36]); var rc: Array = pl.get("red", [0.56, 0.42, 0.27])
	var set_colour := func(m: ShaderMaterial, name: String) -> void:
		var t: Array = tones.get(name, [1.0, 1.0, 1.0])
		m.set_shader_parameter("tone", Vector3(t[0], t[1], t[2]))
		m.set_shader_parameter("vary", Vector4(va[0], va[1], va[2], va[3]))
		m.set_shader_parameter("vary_dry", Color(dc[0], dc[1], dc[2])); m.set_shader_parameter("vary_red", Color(rc[0], rc[1], rc[2]))
	for key: String in _plant_mats:
		for m: ShaderMaterial in _plant_mats[key]: set_colour.call(m, key.trim_suffix("/lod"))
	for name: String in _octa:
		if _octa[name] != null: set_colour.call(_octa[name], name)
	for key: String in _plant_mats:
		var info: Dictionary = infos.get(key.trim_suffix("/lod"), {})
		var from := lod_from(info)
		# the crown normals reach their far blend (what the card's picture holds) where the dissolve to the card
		# starts at the latest: with a short "Plant detail distance" the model has its far look before it hands over
		var dist: Array = cr.get("dist", [CROWN_DIST.x, CROWN_DIST.y])
		var cd := Vector2(minf(float(dist[0]), fade_of(info).x * 0.2), minf(float(dist[1]), fade_of(info).x))
		for m: ShaderMaterial in _plant_mats[key]:
			m.set_shader_parameter("crown_dist", cd)
			if m.has_meta("crown_k"):
				m.set_shader_parameter("crown", Vector2(float(cr.get("near", crown_near)), crown_far) * float(m.get_meta("crown_k")))
				m.set_shader_parameter("crown_shade", shade); m.set_shader_parameter("crown_clump", float(cr.get("clump", 0.0)))
				m.set_shader_parameter("crown_rim", float(cr.get("rim", 0.0)))
			if key.ends_with("/lod"):
				m.set_shader_parameter("fade_in", band(from)); m.set_shader_parameter("fade", fade_of(info))
			else: m.set_shader_parameter("fade", band(from) if from > 0.0 else fade_of(info))
	for cards: Dictionary in [_impostor, _octa]:
		for name: String in cards:
			if cards[name] != null: (cards[name] as ShaderMaterial).set_shader_parameter("fade", fade_of(infos.get(name, {})))
	for name: String in _octa:                 # the cards shade their crowns as the models do
		var om := _octa[name] as ShaderMaterial
		if om == null: continue
		for pm: ShaderMaterial in _plant_mats.get(name, []):
			if not pm.has_meta("crown_k"): continue
			om.set_shader_parameter("crown_c", pm.get_shader_parameter("crown_c")); om.set_shader_parameter("crown_h", pm.get_shader_parameter("crown_h"))
			om.set_shader_parameter("crown_shade", shade); om.set_shader_parameter("crown_clump", float(cr.get("clump", 0.0)))
			om.set_shader_parameter("crown_rim", float(cr.get("rim", 0.0)))
			break

## The mesh of model `name` (data/reimagined/sets.json "models": {"file": path below assets/reimagined/}), read once:
## [Mesh, its box, the table entry].
func model_mesh(reimagined: ReimaginedMaterial, name: String) -> Array:
	if _mesh.has(name): return _mesh[name]
	var info: Dictionary = (reimagined.sets().get("models", {}) as Dictionary).get(name, {})
	var mesh := _load(str(info.get("file", "")), info, name)
	var out := [mesh, mesh.get_aabb(), info] if mesh != null else []
	if out.is_empty(): push_warning("Reimagined: no model " + name)
	_mesh[name] = out
	return out

## The coarser model of `name` for the middle distance ("lod": file; drawn from "lod_from" m to "near"), or null.
func lod_mesh(reimagined: ReimaginedMaterial, name: String) -> Mesh:
	var key := name + "/lod"
	if _mesh.has(key): return _mesh[key][0]
	var info: Dictionary = (reimagined.sets().get("models", {}) as Dictionary).get(name, {})
	var mesh := _load(str(info.get("lod", "")), info, key) if info.has("lod") else null
	_mesh[key] = [mesh]
	return mesh

## Reads a model file's first mesh and gives its surfaces the plants' material (PLANT_SHADER; noted in _plant_mats
## under `key` for _set_fades).
func _load(file: String, info: Dictionary, key: String) -> Mesh:
	var path := "%s/%s" % [ReimaginedMaterial.ASSET_DIR, file]
	var scene: Node = null
	if file != "" and ResourceLoader.exists(path):
		var ps := load(path) as PackedScene
		if ps != null: scene = ps.instantiate()
	if scene == null: return null
	var mesh: Mesh = null
	var stack: Array[Node] = [scene]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null or mesh != null: continue
		mesh = mi.mesh
		for s in mesh.get_surface_count():      # leaves lit from behind a little; no specular glare on bark
			var bm := mesh.surface_get_material(s) as BaseMaterial3D
			if bm == null:                          # (converted in an earlier load of this file: the mesh is cached)
				var had := mesh.surface_get_material(s) as ShaderMaterial
				if had != null:
					if not _plant_mats.has(key): _plant_mats[key] = []
					(_plant_mats[key] as Array).append(had)
				continue
			# The model's own maps do the work (the glTF import sets colour, normal and AO / roughness maps).
			# Leaves: lit from behind (light through the leaf: Godot's backlight, one term per light), a
			# soft sheen; bark and wood: no back light, hardly any specular.
			var leaf := "leaves" in bm.resource_name or "fronds" in bm.resource_name or "twig" in bm.resource_name
			bm.metallic_specular = 0.35 if leaf else 0.2
			if leaf:
				bm.backlight_enabled = true; bm.backlight = Color(0.32, 0.4, 0.14)
				if bm.roughness_texture == null: bm.roughness = 0.5
			if bm.albedo_texture == null: bm.vertex_color_use_as_albedo = true
			var tints: Dictionary = info.get("tint", {})      # material name part -> rgb factor (darker leaves)
			for k: String in tints:
				if k in bm.resource_name: bm.albedo_color = Color(tints[k][0], tints[k][1], tints[k][2])
			var pm := plant_material(bm)
			pm.set_shader_parameter("alpha_mip", alpha_levels(file, bm.resource_name, bm.alpha_scissor_threshold, float(info.get("crown", 1.0))))
			var ck := float(info.get("crown", 1.0))        # (0: the forest's models, drawn in the forest's own shading)
			if leaf and ck > 0.0:
				var lb: AABB = RenderingServer.mesh_get_surface(mesh.get_rid(), s).get("aabb", mesh.get_aabb())
				pm.set_shader_parameter("crown", Vector2(crown_near, crown_far) * ck)
				pm.set_shader_parameter("crown_dist", CROWN_DIST)
				pm.set_shader_parameter("crown_mid", Vector3(lb.get_center().x, lb.position.y + lb.size.y * CROWN_CENTRE, lb.get_center().z))
				pm.set_shader_parameter("crown_c", lb.get_center()); pm.set_shader_parameter("crown_h", (lb.size * 0.5).maxf(0.01))
				pm.set_meta("crown_k", ck)
			mesh.surface_set_material(s, pm)
			if not _plant_mats.has(key): _plant_mats[key] = []
			(_plant_mats[key] as Array).append(pm)
	scene.free()
	return mesh

## Replaces the drawing of the props in `prop_meshes` (main.gd: prop index -> its prop_<i> nodes) by the table of
## `track`; nothing while the look is off or the track has no "props" table. `skip`: nodes main.gd animates.
func apply(reimagined: ReimaginedMaterial, track: String, variant: String, road: TrackRoad, prop_meshes: Dictionary, skip: Dictionary, model: Node3D = null) -> void:
	models = 0; signs = 0; built = 0; thinned = 0; _road = road
	moved = []; _ground = {}; _ground_tris = {}; _off = {}; _mask_img = {}
	if reimagined.enabled and model != null: _collect_ground(model, ReimaginedMaterial.load_table(track))
	if reimagined.enabled: setup_materials(reimagined)
	var lamps_on := TrackLights.street_on(track, variant)
	_art = (reimagined.upscale_textures(track).get("art", {}) as Dictionary) if reimagined.upscaled and variant == "" else {}
	var table: Dictionary = ReimaginedMaterial.load_table(track).get("props", {}) if reimagined.enabled else {}
	if table.is_empty() or road == null: return
	for i: int in prop_meshes:
		for nd: Node in prop_meshes[i]:
			var mi := nd as MeshInstance3D
			if mi == null or mi.mesh == null or mi.mesh.get_surface_count() != 1 or skip.has(mi): continue
			var bm := mi.mesh.surface_get_material(0) as BaseMaterial3D
			if bm == null or not table.has(bm.resource_name) or bm.emission_enabled: continue
			var e: Dictionary = table[bm.resource_name]
			var node := road.node(road.prop_node[i]) if i < road.prop_node.size() else 0
			_road_dir = road.pos[road.node(node + 1)] - road.pos[node]
			if e.has("model"): models += int(_model(reimagined, mi, e, i))
			elif e.has("sign"): signs += int(_built_prop(mi, bm, "sign", e, e, lamps_on))
			else:
				for kind in ["lamp", "pole", "parasol"]:
					if e.has(kind): built += int(_built_prop(mi, bm, kind, e[kind], e, lamps_on))
	_set_fades(reimagined)

## Plants do not stand on the road's hard ground (table "plant_ground" of data/reimagined/<T>.json: {"off": [material
## classes], "clear": m, "max": m}; none: nothing moves). The game puts some trees and bushes into the gravel
## shoulder; as a flat picture that passed, a 3D trunk in the gravel reads as a mistake. A plant whose foot lies on
## a terrain strip of one of the "off" classes (or within "clear" m of one, towards the road) is moved straight
## away from the road, in steps of OFF_STEP, to the first level place that is clear of them, at most "max" m (none
## found: it stays), and stands on the terrain there. Only the drawing moves (model, card, shadows): the game's
## prop point (TrackRoad.prop_pos: what a car hits, where the prop falls over) stays where it was. `moved`:
## [prop index, metres] of the current track (verify/reimagined_surfaces.gd).
const OFF_STEP := 0.25
const OFF_MIN_UP := 0.5           # the new place's ground normal y: not on a bank's face
var moved: Array = []
var _off := {}                    # the table "plant_ground"
var _ground := {}                 # chunk -> [[MeshInstance3D, off class?, two-ground entry, class]] of its terrain strips
var _ground_tris := {}            # MeshInstance3D -> [corners (world), indices, plan box]

func _collect_ground(model: Node3D, table: Dictionary) -> void:
	_off = table.get("plant_ground", {})
	var off: Array = _off.get("off", [])
	if off.is_empty(): return
	var mats: Dictionary = table.get("materials", {})
	var stack: Array[Node] = [model]
	while not stack.is_empty():
		var nd: Node = stack.pop_back()
		stack.append_array(nd.get_children())
		var mi := nd as MeshInstance3D
		if mi == null or mi.mesh == null or not str(mi.name).begins_with("terrain_chunk_"): continue
		var m := mi.mesh.surface_get_material(0)
		var c := int(str(mi.name).get_slice("_", 2))
		if not _ground.has(c): _ground[c] = []
		var e: Dictionary = mats.get(m.resource_name, {}) if m != null else {}
		# a texture of two grounds (the shoulder's gravel running into grass: "b" + "mask") is hard only where the
		# shader shows its first class: the mask is read from the game's texture as the shader reads it
		var two := e.has("b") and e.has("mask") and not str(e.b) in off and m is ShaderMaterial
		(_ground[c] as Array).append([mi, str(e.get("class", "")) in off, e if two else {}, str(e.get("class", ""))])

## The share of layer "b" the Reimagined surface shader shows at `uv` of terrain strip `mi` (table entry `e` with
## "mask"; ReimaginedMaterial.SHADER's `wb` without its noise), from a small copy of the game's texture (some 0.3 m per texel).
var _mask_img := {}               # Texture2D -> Image (48 px, null: not readable)
func _layer_b(mi: MeshInstance3D, e: Dictionary, uv: Vector2) -> float:
	var m := mi.mesh.surface_get_material(0) as ShaderMaterial
	var tex := m.get_shader_parameter("albedo_tex") as Texture2D
	if tex == null: return 0.0
	if not _mask_img.has(tex):
		var img := tex.get_image()
		if img != null and not img.is_empty():
			img = img.duplicate()
			if img.is_compressed(): img.decompress()
			img.convert(Image.FORMAT_RGBA8); img.resize(48, 48, Image.INTERPOLATE_LANCZOS)
		_mask_img[tex] = img
	var img: Image = _mask_img[tex]
	if img == null or img.is_empty(): return 0.0
	var sc: Vector3 = m.get_shader_parameter("uv_scale"); var of: Vector3 = m.get_shader_parameter("uv_offset")
	var q := Vector2(uv.x * sc.x + of.x, uv.y * sc.y + of.y)
	var g := img.get_pixel(clampi(int(fposmod(q.x, 1.0) * 48.0), 0, 47), clampi(int(fposmod(q.y, 1.0) * 48.0), 0, 47)).srgb_to_linear()
	var mx := maxf(g.r, maxf(g.g, g.b))
	var mk: Array = e.mask
	var v := (g.g - g.r) / maxf(mx, 1e-4) if str(mk[0]) == "green" else (mx - minf(g.r, minf(g.g, g.b))) / maxf(mx, 1e-4)
	return smoothstep(float(mk[1]), float(mk[2]), v)

## The terrain under `p` in the chunks around `c` (plan view, the surface within 3 m of p's height):
## [found, on an "off" class, height, normal y].
func _ground_at(c: int, p: Vector3) -> Array:
	var out := [false, false, p.y, 1.0, ""]
	for k: int in [c, c - 1, c + 1]:
		for e: Array in _ground.get(k, []):
			if not _ground_tris.has(e[0]):
				var mi: MeshInstance3D = e[0]
				var arr := mi.mesh.surface_get_arrays(0)
				var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
				var g := mi.global_transform
				var box := Rect2(); var first := true
				for i in v.size():
					v[i] = g * v[i]
					if first: box = Rect2(v[i].x, v[i].z, 0, 0); first = false
					else: box = box.expand(Vector2(v[i].x, v[i].z))
				_ground_tris[mi] = [v, arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(v.size())), box, arr[Mesh.ARRAY_TEX_UV]]
			var t: Array = _ground_tris[e[0]]
			if not (t[2] as Rect2).grow(0.01).has_point(Vector2(p.x, p.z)): continue
			var v: PackedVector3Array = t[0]; var idx: PackedInt32Array = t[1]
			for j in range(0, idx.size() - 2, 3):
				var a := v[idx[j]]; var b := v[idx[j + 1]]; var d := v[idx[j + 2]]
				var den := (b.z - d.z) * (a.x - d.x) + (d.x - b.x) * (a.z - d.z)
				if absf(den) < 1e-9: continue
				var w1 := ((b.z - d.z) * (p.x - d.x) + (d.x - b.x) * (p.z - d.z)) / den
				var w2 := ((d.z - a.z) * (p.x - d.x) + (a.x - d.x) * (p.z - d.z)) / den
				var w3 := 1.0 - w1 - w2
				if w1 < -1e-5 or w2 < -1e-5 or w3 < -1e-5: continue
				var y := w1 * a.y + w2 * b.y + w3 * d.y
				if absf(y - p.y) > 3.0: continue
				var hard: bool = e[1]
				if hard and not (e[2] as Dictionary).is_empty() and t[3] != null:
					var uv: PackedVector2Array = t[3]
					hard = _layer_b(e[0], e[2], uv[idx[j]] * w1 + uv[idx[j + 1]] * w2 + uv[idx[j + 2]] * w3) < 0.5
				if hard: return [true, true, y, 1.0, e[3]]           # (an "off" strip wins where strips overlap)
				if not out[0]: out = [true, false, y, absf((b - a).cross(d - a).normalized().y), e[3]]
	return out

## The terrain under `p` near road segment `seg` (after apply(), with the look on): [found, hard (an "off" class
## there), height, normal y, the strip's material class ("" = not in the table)]. ReimaginedPosts places its posts by it.
func terrain_at(seg: int, p: Vector3) -> Array:
	if _road == null: return [false, false, p.y, 1.0, ""]
	return _ground_at(_road.node(seg) >> 2, p)

func _off_hard(foot: Vector3, index: int) -> Vector3:
	if _ground.is_empty() or _road == null or index >= _road.prop_node.size(): return foot
	var nd := _road.node(_road.prop_node[index]); var c := nd >> 2
	var clear := float(_off.get("clear", 0.8))
	var lat := _road.lateral(nd, Vector2(foot.x, foot.z))
	var out := _road.right[nd] * (1.0 if lat >= 0.0 else -1.0); out.y = 0.0; out = out.normalized()
	var t := 0.0
	while t <= float(_off.get("max", 10.0)):
		var p := foot + out * t
		var g := _ground_at(c, p)
		if t == 0.0 and not g[0]: return foot              # (not on the track's terrain at all)
		if g[0] and not g[1] and float(g[3]) >= (OFF_MIN_UP if t > 0.0 else 0.0) and not _ground_at(c, p - out * clear)[1]:
			if t == 0.0: return foot
			moved.append([index, t])
			return Vector3(p.x, float(g[2]), p.z)
		t += OFF_STEP
	return foot

## The sprite's quad in world space: [foot (bottom centre), height, width, right (unit, along its u), up (unit)].
static func quad_frame(mi: MeshInstance3D) -> Array:
	var arr := mi.mesh.surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	if v.size() < 3 or uv.size() != v.size(): return []
	var g := mi.global_transform
	# the uv gradient over the quad: world position as an affine function of (u, v), from three corners
	var p0 := g * v[0]; var best := -1; var k1 := -1
	for a in range(1, v.size()):
		for b in range(a + 1, v.size()):
			var det := absf((uv[a].x - uv[0].x) * (uv[b].y - uv[0].y) - (uv[b].x - uv[0].x) * (uv[a].y - uv[0].y))
			if det > 1e-6 and best < 0: best = a; k1 = b
	if best < 0: return []
	var du1 := uv[best] - uv[0]; var du2 := uv[k1] - uv[0]
	var e1 := g * v[best] - p0; var e2 := g * v[k1] - p0
	var det := du1.x * du2.y - du2.x * du1.y
	var pu := (e1 * du2.y - e2 * du1.y) / det          # world vector per unit u
	var pv := (e2 * du1.x - e1 * du2.x) / det          # world vector per unit v (down the picture)
	var origin := p0 - pu * uv[0].x - pv * uv[0].y    # world position of uv (0, 0)
	return [origin, pu, pv]

func _model(reimagined: ReimaginedMaterial, mi: MeshInstance3D, e: Dictionary, index: int) -> bool:
	var m := model_mesh(reimagined, str(e.model))
	var q := quad_frame(mi)
	if m.is_empty() or q.is_empty(): return false
	var box: AABB = m[1]
	var info: Dictionary = m[2]
	# "thin": this share of the sprite's plants is left out, of those beyond the road's invisible walls only (no
	# car gets there: what can be hit stays where the game put it); always the same ones (by the prop's number)
	var thin := float(e.get("thin", 0.0))
	if thin > 0.0 and _road != null and index < _road.prop_pos.size() and fposmod(float(index) * 0.6180339887, 1.0) < thin:
		var pp := _road.prop_pos[index]; var nd := _road.node(_road.prop_node[index])
		var lat := _road.lateral(nd, Vector2(pp.x, pp.z))
		if lat < -(_road.barrier_l[nd] + THIN_CLEAR) or lat > _road.barrier_r[nd] + THIN_CLEAR:
			_far_sprite(mi, 1.0e6); thinned += 1
			return false
	var origin: Vector3 = q[0]; var pu: Vector3 = q[1]; var pv: Vector3 = q[2]
	var foot := _off_hard(origin + pu * 0.5 + pv, index)   # bottom centre of the picture (moved off the shoulder's gravel)
	var height := pv.length() * float(e.get("height_k", 1.0))
	var s := height / maxf(box.end.y, 0.01)
	# a fixed "random" turn per prop (the same on every load), the model's own centre over the foot
	var yaw := fposmod(float(index) * 2.399963, TAU)
	var c := MeshInstance3D.new(); c.name = "reimagined_prop"; c.mesh = m[0]
	mi.add_child(c)
	var b := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * s)
	var centre := Vector3(box.get_center().x, 0.0, box.get_center().z) * float(info.get("centre", 0.0))
	c.global_transform = Transform3D(b, foot - b * centre - Vector3(0, float(info.get("sink", 0.0)) * s, 0))
	c.layers = 1 | CarLights.HEAD_SHADOW_LAYER         # casts into the headlights as it is (no lamp-facing copy)
	var atlas := octa(reimagined, str(e.model))
	var card := atlas if atlas != null else impostor(str(e.model), box, info)
	if card == null:                                   # no picture baked: the game's sprite is the far stand-in
		var r := float(e.get("range", RANGE_DEFAULT))
		c.visibility_range_end = r + RANGE_MARGIN; c.visibility_range_end_margin = RANGE_MARGIN
		_far_sprite(mi, r)
		return true
	# Model and card dissolve into each other per pixel (IMPOSTOR_SHADER `fade`); the nodes' ranges only keep what
	# cannot show from being drawn (a node's distance is its box's centre: `r` covers the rest of the plant).
	var near := near_of(info)
	var reach := IMPOSTOR_K * maxf(box.size.x, maxf(box.size.z, box.end.y)) * s
	var cast := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows_full else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	c.visibility_range_end = near + reach + 2.0
	c.cast_shadow = cast
	var coarse := lod_mesh(reimagined, str(e.model))       # the coarser model for the middle distance
	if coarse != null:
		var from := lod_from(info)
		c.visibility_range_end = from + reach + 2.0
		var c1 := MeshInstance3D.new(); c1.name = "reimagined_prop_lod"; c1.mesh = coarse
		mi.add_child(c1)
		c1.global_transform = c.global_transform; c1.layers = c.layers; c1.cast_shadow = cast
		c1.visibility_range_begin = maxf(band(from).x - reach - 2.0, 0.0); c1.visibility_range_end = near + reach + 2.0
		if not shadows_full: c1.layers = 1
	if not shadows_full:           # the model casts into the headlights only (a shadow-only copy the sun ignores)
		c.layers = 1
		var hs := MeshInstance3D.new(); hs.name = "reimagined_prop_head"; hs.mesh = coarse if coarse != null else (m[0] as Mesh)
		mi.add_child(hs); hs.global_transform = c.global_transform
		hs.layers = CarLights.HEAD_SHADOW_LAYER; hs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		hs.visibility_range_end = minf(near + reach + 2.0, 120.0)
	if _card == null: _card = QuadMesh.new(); _card.size = Vector2.ONE
	var f := MeshInstance3D.new(); f.name = "reimagined_far"; f.mesh = _card; f.material_override = card
	mi.add_child(f)
	if atlas != null:              # the view atlas card stands in the model's own frame (its turn picks the views)
		f.global_transform = c.global_transform
		var r: float = atlas.get_shader_parameter("radius")
		f.custom_aabb = AABB((atlas.get_shader_parameter("centre") as Vector3) - Vector3.ONE * r, Vector3.ONE * 2.0 * r)
	else:
		f.global_transform = Transform3D(Basis.from_scale(Vector3.ONE * s), foot)
		f.custom_aabb = AABB(Vector3(-reach, -reach, -reach) / s, Vector3.ONE * 2.0 * reach / s)   # it turns: any side
	# the card casts the plant's shadow: at every distance (it is always drawn: near the camera its pixels are
	# left out), or with the models' own shadows only where the model is not drawn
	if shadows_full: f.visibility_range_begin = maxf(fade_of(info).x - reach - 2.0, 0.0)
	_far_sprite(mi, 1.0e6)                             # the game's sprite: never (the card is the far picture)
	return true

## The card material of model `name` (null without a baked picture <model file>_impostor.png beside the model).
## The picture is read here (alpha edges filled, mipmaps) and covers IMPOSTOR_K × the model's biggest extent.
func impostor(name: String, box: AABB, info: Dictionary) -> ShaderMaterial:
	if _impostor.has(name): return _impostor[name]
	var m: ShaderMaterial = null
	var path := "%s/%s" % [ReimaginedMaterial.ASSET_DIR, str(info.get("file", "")).get_basename() + "_impostor.png"]
	if FileAccess.file_exists(path):
		var img := Image.load_from_file(ProjectSettings.globalize_path(path))
		if img != null and not img.is_empty():
			img.fix_alpha_edges(); img.generate_mipmaps()
			var sh := Shader.new(); sh.code = IMPOSTOR_SHADER % [PostFx.A2C_RENDER_MODE, CARD_TEXEL, PostFx.ALPHA_EDGE]
			m = ShaderMaterial.new(); m.shader = sh
			m.set_shader_parameter("tex", ImageTexture.create_from_image(img))
			m.set_shader_parameter("size", IMPOSTOR_K * maxf(box.size.x, maxf(box.size.z, box.end.y)))
			m.set_shader_parameter("alpha_far", ALPHA_FAR)
			m.set_shader_parameter("fade", fade_of(info))
	_impostor[name] = m
	return m

## The direction of the view at `e` (0 ... 1 on both axes) of a view atlas: a hemi-octahedral map, the square's
## border is the horizon, its centre straight up (OCTA_SHADER `octa_dir`, tools/bake_impostors.gd).
static func octa_dir(e: Vector2) -> Vector3:
	var t := e * 2.0 - Vector2.ONE
	var p := Vector2(t.x + t.y, t.x - t.y) * 0.5
	return Vector3(p.x, 1.0 - absf(p.x) - absf(p.y), p.y).normalized()

## The view atlas card of model `name` (OCTA_SHADER; null without "octa" in the table, without the baked files
## <model file>_octa.json, _octa_a.webp, _octa_n.webp, _octa_m.webp, before Godot imported them, or with --noocta).
## It stands in the model's own frame: give its node or instance the model's transform.
func octa(reimagined: ReimaginedMaterial, name: String) -> ShaderMaterial:
	if _octa.has(name): return _octa[name]
	var m: ShaderMaterial = null
	var mm := model_mesh(reimagined, name)
	var info: Dictionary = mm[2] if not mm.is_empty() else {}
	var base := "%s/%s_octa" % [ReimaginedMaterial.ASSET_DIR, str(info.get("file", "")).get_basename()]
	if octa_on and info.has("octa") and FileAccess.file_exists(base + ".json") and ResourceLoader.exists(base + "_a.webp") \
			and ResourceLoader.exists(base + "_n.webp") and ResourceLoader.exists(base + "_m.webp"):
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(base + ".json"))
		if d is Dictionary:
			var sh := Shader.new(); sh.code = OCTA_SHADER % [PostFx.A2C_RENDER_MODE, PostFx.ALPHA_EDGE]
			m = ShaderMaterial.new(); m.shader = sh
			for t in ["a", "n", "m"]: m.set_shader_parameter("tex_" + t, load("%s_%s.webp" % [base, t]))
			var c: Array = d.centre
			m.set_shader_parameter("grid", float(d.grid)); m.set_shader_parameter("frame", float(d.frame))
			m.set_shader_parameter("centre", Vector3(c[0], c[1], c[2]))
			m.set_shader_parameter("radius", float(d.radius) * float(d.k))
			var lv := PackedFloat32Array(); lv.resize(8); lv.fill(0.5)
			for i in mini((d.alpha as Array).size(), 8): lv[i] = float(d.alpha[i])
			m.set_shader_parameter("alpha_mip", lv)
			m.set_shader_parameter("fade", fade_of(info)); m.set_shader_parameter("parallax", octa_parallax)
			# the leaves' light from behind and the sheen of leaves and wood: the model's own materials' values
			var spec := Vector2(0.2, 0.05)
			for pm: ShaderMaterial in _plant_mats.get(name, []):
				var bl: Variant = pm.get_shader_parameter("backlight")
				var sp: float = pm.get_shader_parameter("specular")
				var ck: Variant = pm.get_shader_parameter("crown")
				if bl is Vector3 and (bl as Vector3).length() > 0.0:
					m.set_shader_parameter("backlight", bl); spec.y = sp * (1.0 - ((ck as Vector2).y if ck is Vector2 else 0.0))
				else: spec.x = sp
			m.set_shader_parameter("spec", spec)
	_octa[name] = m
	return m

## The sprite `mi` (and its sun-facing shadow copy) is drawn only beyond `r` m: the far level of detail of its 3D
## replacement. Marked for CarLights.update_prop_shadows (no lamp-facing sprite copy: the replacement casts itself).
func _far_sprite(mi: MeshInstance3D, r: float) -> void:
	for far: GeometryInstance3D in [mi, mi.get_node_or_null("sun_shadow") as GeometryInstance3D]:
		if far == null: continue
		far.visibility_range_begin = r; far.visibility_range_begin_margin = RANGE_MARGIN
		if far == mi and r < 1.0e5: far.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	mi.set_meta("reimagined_prop", true)

## A built object (lamp, pole, parasol) in place of sprite `mi`: one mesh per kind, picture and size (shared by all
## its props), made in the sprite's own frame (x along the picture's u, y up, z out of the picture; origin = the
## picture's bottom left corner, metres), so every part stands exactly where the picture had it.
func _built_prop(mi: MeshInstance3D, bm: BaseMaterial3D, kind: String, par: Dictionary, e: Dictionary, lamps_on: bool) -> bool:
	var q := quad_frame(mi)
	if q.is_empty(): return false
	var origin: Vector3 = q[0]; var pu: Vector3 = q[1]; var pv: Vector3 = q[2]
	var w := pu.length(); var h := pv.length()
	# A sign faces the traffic it is for: the plate's front is turned against the road's direction at the prop's node
	# (towards the drivers), or with it where the sprite shows a sign from behind ("back_view": a sign for the other
	# direction). The sprite is a two-sided picture, so drivers on its far side saw it mirrored, and the game's
	# placement counts on that (a curve arrow, a chevron pointing the right way): a turned sign gets the mirrored graphic.
	var xa := pu / w; var ya := -pv / h
	var turn := kind == "sign" and (xa.cross(ya).dot(_road_dir) > 0.0) != bool(par.get("back_view", false))
	var key := "%s %s %.1f %.1f %s %s %s" % [kind, bm.resource_name, w, h, lamps_on, not _art.is_empty(), turn]
	if not _built.has(key):
		match kind:
			"sign":
				var face: Dictionary = art_of(str(par.get("face", bm.resource_name)), bm.albedo_texture, [])
				if face.is_empty(): return false
				_built[key] = build_sign(w, h, face, str(par.sign) == "rect", art_of(bm.resource_name, bm.albedo_texture, []).get("box", face.box),
					turn and not par.get("back_view", false))
			"lamp": _built[key] = build_lamp(bm.albedo_texture, w, h, par, lamps_on, art_of(bm.resource_name, bm.albedo_texture, par.get("banner", [])))
			"pole": _built[key] = build_pole(bm.albedo_texture, w, h, par)
			_: _built[key] = build_parasol(w, h, par)
	var c := MeshInstance3D.new(); c.name = "reimagined_prop"; c.mesh = _built[key]
	mi.add_child(c)
	var x := pu / w; var y := -pv / h
	c.global_transform = Transform3D(Basis(x, y, x.cross(y)), origin + pv)
	if turn:                                                # about its post
		var bx: Array = art_of(bm.resource_name, bm.albedo_texture, []).get("box", [0.0, 0.0, 1.0, 1.0])
		var cx := (float(bx[0]) + float(bx[2])) * 0.5 * w
		c.global_transform = c.global_transform * Transform3D(Basis(Vector3.UP, PI), Vector3(2.0 * cx, 0, 0))
	c.layers = 1 | CarLights.HEAD_SHADOW_LAYER
	var r := float(e.get("range", RANGE_DEFAULT))
	# object and sprite fade into each other over the margin (Godot's own fade: both are small that far away)
	c.visibility_range_end = r + RANGE_MARGIN; c.visibility_range_end_margin = RANGE_MARGIN
	c.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	_far_sprite(mi, r)
	return true

# --- mesh building (SurfaceTool; colours as vertex colours, sRGB) ---

## Steel of the built objects (lamp masts, sign backs and posts, clamps, rails, fence posts): ambientCG Metal009
## (colour, normal, roughness maps; assets/reimagined/steel) projected from three sides, the parts' vertex colours on
## top (a lamp's dark paint, bare zinc). `matte`: weathered galvanised steel (guard rails): darker, rougher, less
## metallic. Made once (setup_materials, before anything is built).
static var mat_steel: StandardMaterial3D
static var mat_steel_matte: StandardMaterial3D
## Weathered timber (guard rail posts): Poly Haven weathered_brown_planks, by the parts' own uv (grain upright).
static var mat_wood: StandardMaterial3D

static func setup_materials(reimagined: ReimaginedMaterial) -> void:
	if mat_steel != null: return
	var base := ReimaginedMaterial.ASSET_DIR + "/steel/steel_"
	for matte: bool in [false, true]:
		var m := StandardMaterial3D.new()
		m.albedo_texture = reimagined.texture(base + "diff_1k.jpg")
		m.albedo_color = Color(1.0, 1.0, 1.0) * (1.05 if matte else 1.6)     # (the map's mean is 0.58)
		m.vertex_color_use_as_albedo = true; m.vertex_color_is_srgb = true
		m.normal_enabled = true; m.normal_texture = reimagined.texture(base + "nor_gl_1k.jpg"); m.normal_scale = 0.8
		m.roughness_texture = reimagined.texture(base + "rough_1k.jpg"); m.roughness = 1.0 if not matte else 1.6   # 0.47 / 0.75
		m.metallic = 0.3 if matte else 0.25; m.metallic_specular = 0.5
		m.uv1_triplanar = true; m.uv1_scale = Vector3.ONE * 1.3; m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		if matte: mat_steel_matte = m
		else: mat_steel = m
	var wb := ReimaginedMaterial.ASSET_DIR + "/weathered_brown_planks/weathered_brown_planks_"
	mat_wood = StandardMaterial3D.new()
	mat_wood.albedo_texture = reimagined.texture(wb + "diff_1k.jpg"); mat_wood.albedo_color = Color(0.8, 0.78, 0.74)
	mat_wood.normal_enabled = true; mat_wood.normal_texture = reimagined.texture(wb + "nor_gl_1k.jpg")
	var arm := reimagined.texture(wb + "arm_1k.jpg")
	mat_wood.ao_enabled = true; mat_wood.ao_texture = arm; mat_wood.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	mat_wood.roughness_texture = arm; mat_wood.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	mat_wood.metallic_specular = 0.25; mat_wood.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat_wood.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

## The steel material, or plain paint while the maps are missing.
static func _steel() -> StandardMaterial3D:
	return mat_steel if mat_steel != null else _paint_mat(0.42)

static func _paint_mat(rough: float, emission := Color(0, 0, 0)) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.vertex_color_use_as_albedo = true; m.vertex_color_is_srgb = true
	m.roughness = rough; m.metallic_specular = 0.4; m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if emission != Color(0, 0, 0): m.emission_enabled = true; m.emission = emission; m.emission_energy_multiplier = 3.0
	return m

## The sprite's own picture on built parts (a banner, a notice board, a pole's bark): cut-out, seen from both sides.
static func _picture_mat(tex: Texture2D) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_texture = tex
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR; m.alpha_scissor_threshold = 0.5
	m.cull_mode = BaseMaterial3D.CULL_DISABLED; m.roughness = 0.8; m.metallic_specular = 0.2
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_a2c(m)
	return m

## Alpha to coverage on a cut-out material (leaves, fronds, banners), as main.gd _fix_alpha_materials gives the game's
## sprites: under MSAA the cut's edge is smoothed, without MSAA nothing changes (the cut stays at its threshold).
static func _a2c(m: BaseMaterial3D) -> void:
	if m.transparency != BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR: return
	m.alpha_antialiasing_mode = BaseMaterial3D.ALPHA_ANTIALIASING_ALPHA_TO_COVERAGE_AND_TO_ONE
	m.alpha_antialiasing_edge = PostFx.ALPHA_EDGE

## A tube from a to b (radii ra, rb). With `uv`: (u0, u1, v at a, v at b) of a picture, u running to and fro around.
static func _tube(st: SurfaceTool, a: Vector3, b: Vector3, ra: float, rb: float, col: Color, sides := 10, uv := Vector4(0, 0, 0, 0)) -> void:
	var d := (b - a).normalized()
	var s := d.cross(Vector3.UP if absf(d.y) < 0.95 else Vector3.RIGHT).normalized()
	var t := s.cross(d)
	for i in sides:
		var a0 := TAU * i / sides; var a1 := TAU * (i + 1) / sides
		var n0 := s * cos(a0) + t * sin(a0); var n1 := s * cos(a1) + t * sin(a1)
		var u0 := lerpf(uv.x, uv.y, absf(2.0 * i / sides - 1.0)); var u1 := lerpf(uv.x, uv.y, absf(2.0 * (i + 1) / sides - 1.0))
		var pts := [[a + n0 * ra, n0, Vector2(u0, uv.z)], [b + n0 * rb, n0, Vector2(u0, uv.w)], [b + n1 * rb, n1, Vector2(u1, uv.w)],
			[a + n0 * ra, n0, Vector2(u0, uv.z)], [b + n1 * rb, n1, Vector2(u1, uv.w)], [a + n1 * ra, n1, Vector2(u1, uv.z)]]
		for p: Array in pts:
			st.set_color(col); st.set_normal(p[1]); st.set_uv(p[2]); st.add_vertex(p[0])

## A round tube along `path` with a radius per point: one skin with smooth normals (rings share their corners;
## the cross-section's frame is carried along the path, so bends do not twist or kink).
static func _sweep(st: SurfaceTool, path: Array, radii: Array, col: Color, sides := 16) -> void:
	var rings := []
	var prev_s := Vector3.ZERO
	for i in path.size():
		var d: Vector3 = ((path[mini(i + 1, path.size() - 1)] as Vector3) - (path[maxi(i - 1, 0)] as Vector3)).normalized()
		var s := prev_s - d * prev_s.dot(d)
		if s.length() < 1e-4: s = d.cross(Vector3.FORWARD if absf(d.z) < 0.9 else Vector3.RIGHT)
		s = s.normalized(); prev_s = s
		var t := d.cross(s)
		var ring := []
		for k in sides + 1:
			var a := TAU * k / sides
			var n := s * cos(a) + t * sin(a)
			ring.append([(path[i] as Vector3) + n * float(radii[i]), n])
		rings.append(ring)
	for i in rings.size() - 1:
		for k in sides:
			var q := [rings[i][k], rings[i + 1][k], rings[i + 1][k + 1], rings[i][k + 1]]
			for j: int in [0, 1, 2, 0, 2, 3]:
				st.set_color(col); st.set_normal(q[j][1]); st.set_uv(Vector2.ZERO); st.add_vertex(q[j][0])

## An ellipsoid (smooth). half: 0 = whole, -1 = only its lower half (a bowl), 1 = only its upper half.
static func _ellipsoid(st: SurfaceTool, c: Vector3, rad: Vector3, col: Color, segs := 24, rings := 12, half := 0) -> void:
	var lat0 := -PI / 2.0 if half <= 0 else 0.0; var lat1 := PI / 2.0 if half >= 0 else 0.0
	var pt := func(i: int, j: int) -> Array:
		var lat := lerpf(lat0, lat1, float(j) / rings); var lon := TAU * i / segs
		var u := Vector3(cos(lat) * cos(lon), sin(lat), cos(lat) * sin(lon))
		return [c + u * rad, (u / rad).normalized()]
	for j in rings:
		for i in segs:
			var q := [pt.call(i, j), pt.call(i + 1, j), pt.call(i + 1, j + 1), pt.call(i, j + 1)]
			for k: int in [0, 1, 2, 0, 2, 3]:
				st.set_color(col); st.set_normal(q[k][1]); st.set_uv(Vector2.ZERO); st.add_vertex(q[k][0])

static func _box(st: SurfaceTool, lo: Vector3, hi: Vector3, col: Color) -> void:
	var c := (lo + hi) * 0.5; var e := (hi - lo) * 0.5
	for ax in 3:
		for sg: float in [-1.0, 1.0]:
			var n := Vector3.ZERO; n[ax] = sg
			var u := Vector3.ZERO; u[(ax + 1) % 3] = 1.0
			var v := Vector3.ZERO; v[(ax + 2) % 3] = 1.0
			var o := c + n * e
			var k := [o - u * e - v * e, o + u * e - v * e, o + u * e + v * e, o - u * e - v * e, o + u * e + v * e, o - u * e + v * e]
			for p: Vector3 in k:
				st.set_color(col); st.set_normal(n); st.set_uv(Vector2.ZERO); st.add_vertex(p)

## A flat cut-out of the picture: its uv box (u0, v0, u1, v1) at depth z, in the sprite's frame.
static func _picture_quad(st: SurfaceTool, w: float, h: float, box: Array, z: float) -> void:
	var c := [Vector2(box[0], box[3]), Vector2(box[2], box[3]), Vector2(box[2], box[1]), Vector2(box[0], box[3]), Vector2(box[2], box[1]), Vector2(box[0], box[1])]
	for uv: Vector2 in c:
		st.set_color(Color.WHITE); st.set_normal(Vector3(0, 0, 1)); st.set_uv(uv); st.add_vertex(Vector3(uv.x * w, (1.0 - uv.y) * h, z))

## The surfaces as one mesh. Every triangle is wound so that its front (Godot: clockwise) is the side its vertex
## normals point to: the materials are two-sided, and Godot turns the normal on back faces.
static func _commit(parts: Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for p: Array in parts:
		var arr := (p[0] as SurfaceTool).commit_to_arrays()
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]; var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]; var col: PackedColorArray = arr[Mesh.ARRAY_COLOR]
		for i in range(0, v.size() - 2, 3):
			if (v[i + 2] - v[i]).cross(v[i + 1] - v[i]).dot(n[i] + n[i + 1] + n[i + 2]) >= 0.0: continue
			var a := v[i + 1]; v[i + 1] = v[i + 2]; v[i + 2] = a
			var b := n[i + 1]; n[i + 1] = n[i + 2]; n[i + 2] = b
			if uv.size() == v.size(): var c := uv[i + 1]; uv[i + 1] = uv[i + 2]; uv[i + 2] = c
			if col.size() == v.size(): var d := col[i + 1]; col[i + 1] = col[i + 2]; col[i + 2] = d
		arr[Mesh.ARRAY_VERTEX] = v; arr[Mesh.ARRAY_NORMAL] = n
		if uv.size() == v.size(): arr[Mesh.ARRAY_TEX_UV] = uv
		if col.size() == v.size(): arr[Mesh.ARRAY_COLOR] = col
		arr[Mesh.ARRAY_INDEX] = null
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mesh.surface_set_material(mesh.get_surface_count() - 1, p[1])
	return mesh

## The artwork of sprite material `name`: {"tex", "box" (uv box of the artwork in the SPRITE's picture), "own"
## (true: tex is the cut-out artwork itself, upscaled; false: tex is the whole sprite texture)}. `box`: the uv box
## when no upscaled artwork exists ([]: a sign, its board is looked for in the picture, sign_box).
func art_of(name: String, tex: Texture2D, box: Array) -> Dictionary:
	if _art.has(name): return {"tex": _art[name].tex, "box": _art[name].box, "own": true}
	if box.is_empty(): box = sign_box(tex)
	if box.is_empty(): return {}
	return {"tex": tex, "box": box, "own": false}

## uv of a point of the sprite's picture (u, v) in artwork `art`.
static func _art_uv(art: Dictionary, u: float, v: float) -> Vector2:
	if not art.own: return Vector2(u, v)
	var b: Array = art.box
	return Vector2((u - float(b[0])) / (float(b[2]) - float(b[0])), (v - float(b[1])) / (float(b[3]) - float(b[1])))

## A material showing artwork (opaque: the object's own outline cuts it).
static func _art_mat(tex: Texture2D, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_texture = tex; m.roughness = rough; m.metallic_specular = 0.4
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m

## Road sign in the sprite's frame: a plate SIGN_THICK thick with the outline of the picture's board (`box`, uv;
## a diamond standing on its corner or a rectangle, corners rounded), the graphic `face` on its front (+z, the side
## the picture reads from; `mirror`: the graphic mirrored), a bare metal back with two bracket rails, and a round post behind it held by two clamps.
const SIGN_THICK := 0.006
const SIGN_POST_R := 0.035
static func build_sign(w: float, h: float, face: Dictionary, rect: bool, box: Array, mirror := false) -> ArrayMesh:
	var x0 := float(box[0]) * w; var x1 := float(box[2]) * w
	var y1 := (1.0 - float(box[1])) * h; var y0 := (1.0 - float(box[3])) * h
	var cx := (x0 + x1) * 0.5; var cy := (y0 + y1) * 0.5
	var corners := PackedVector2Array([Vector2(cx, y1), Vector2(x1, cy), Vector2(cx, y0), Vector2(x0, cy)])
	if rect: corners = PackedVector2Array([Vector2(x0, y1), Vector2(x1, y1), Vector2(x1, y0), Vector2(x0, y0)])
	var rr := 0.035 if rect else 0.06
	var outline := PackedVector2Array()
	for i in 4:                                            # every corner rounded (a quadratic arc of 5 points)
		var p := corners[i]; var a := corners[(i + 3) % 4]; var b := corners[(i + 1) % 4]
		var pa := p + (a - p).normalized() * rr; var pb := p + (b - p).normalized() * rr
		for k in 5:
			var t := k / 4.0
			outline.append(pa.lerp(p, t).lerp(p.lerp(pb, t), t))
	var fb: Array = face.box                               # the graphic maps over the board's box, whatever picture it is from
	var fuv := func(q: Vector2) -> Vector2:
		var u := (q.x - x0) / (x1 - x0); var v := (y1 - q.y) / (y1 - y0)
		if mirror: u = 1.0 - u
		return Vector2(u, v) if face.own else Vector2(lerpf(fb[0], fb[2], u), lerpf(fb[1], fb[3], v))
	var front := SurfaceTool.new(); front.begin(Mesh.PRIMITIVE_TRIANGLES)
	var metal := SurfaceTool.new(); metal.begin(Mesh.PRIMITIVE_TRIANGLES)
	var t := SIGN_THICK * 0.5
	var n := outline.size()
	var c2 := Vector2(cx, cy)
	for i in n:
		var a := outline[i]; var b := outline[(i + 1) % n]
		for q: Vector2 in [c2, a, b]:
			front.set_normal(Vector3(0, 0, 1)); front.set_uv(fuv.call(q)); front.set_color(Color.WHITE); front.add_vertex(Vector3(q.x, q.y, t))
		for q: Vector2 in [c2, a, b]:
			metal.set_normal(Vector3(0, 0, -1)); metal.set_uv(Vector2.ZERO); metal.set_color(METAL); metal.add_vertex(Vector3(q.x, q.y, -t))
		var en := Vector3(b.y - a.y, a.x - b.x, 0).normalized()
		if en.dot(Vector3(a.x - cx, a.y - cy, 0)) < 0.0: en = -en
		for q: Array in [[a, t], [b, t], [b, -t], [a, t], [b, -t], [a, -t]]:                  # the rim
			metal.set_normal(en); metal.set_uv(Vector2.ZERO); metal.set_color(METAL.lightened(0.15)); metal.add_vertex(Vector3((q[0] as Vector2).x, (q[0] as Vector2).y, q[1]))
	# back: two bracket rails, the post behind them, a clamp around the post at each rail, a cap
	var pr := SIGN_POST_R
	var pz := -(t + 0.03 + pr)
	var bh := y1 - y0
	for ry: float in [cy + bh * 0.2, cy - bh * 0.2]:
		var half := (x1 - x0) * (0.3 if not rect else 0.42)
		_box(metal, Vector3(cx - half, ry - 0.02, -t - 0.03), Vector3(cx + half, ry + 0.02, -t), METAL.darkened(0.12))
		_box(metal, Vector3(cx - pr - 0.012, ry - 0.03, pz - pr - 0.012), Vector3(cx + pr + 0.012, ry + 0.03, -t - 0.03), METAL.darkened(0.25))
	_tube(metal, Vector3(cx, 0, pz), Vector3(cx, cy + bh * 0.33, pz), pr, pr, METAL, 12)
	_box(metal, Vector3(cx - pr, cy + bh * 0.33 - 0.002, pz - pr), Vector3(cx + pr, cy + bh * 0.33 + 0.012, pz + pr), METAL.darkened(0.2))
	return _commit([[front, _art_mat(face.tex, 0.5)], [metal, _steel()]])

## uv box [u0, v0, u1, v1] of a sign picture's board: everything above its post, the post being the rows whose opaque
## run is narrow (at most a fifth of the widest row), above an optional wider foot (as build_assets.py
## sign_board_box). [] if the picture has no such post, or no pixels can be read (headless).
func sign_box(tex: Texture2D) -> Array:
	if _sign.has(tex): return _sign[tex]
	var out := []
	var img := tex.get_image()
	if img != null and not img.is_empty():
		if img.is_compressed(): img = img.duplicate(); img.decompress()
		var w := img.get_width(); var h := img.get_height()
		var x0 := PackedInt32Array(); var x1 := PackedInt32Array(); var widest := 0
		for y in h:
			var a := -1; var b := -1
			for x in w:
				if img.get_pixel(x, y).a > 0.5:
					if a < 0: a = x
					b = x
			x0.append(a); x1.append(b); widest = maxi(widest, b - a + 1 if a >= 0 else 0)
		var narrow := maxi(widest / 5, 2)
		var bottom := h - 1
		while bottom >= 0 and (x0[bottom] < 0 or x1[bottom] - x0[bottom] + 1 > narrow): bottom -= 1
		var top := bottom
		while top >= 0 and x0[top] >= 0 and x1[top] - x0[top] + 1 <= narrow: top -= 1
		if bottom - top >= 4 and top > 2 and widest >= 8:
			var bx0 := w; var bx1 := 0; var by0 := top
			for y in range(top + 1):
				if x0[y] < 0: continue
				bx0 = mini(bx0, x0[y]); bx1 = maxi(bx1, x1[y] + 1); by0 = mini(by0, y)
			out = [float(bx0) / w, float(by0) / h, float(bx1) / w, float(top + 1) / h]
	_sign[tex] = out
	return out

static func _col(a: Array) -> Color:
	return Color(a[0], a[1], a[2])

## Street lamp: `pole_u` = the pole's place in the picture, `arm_v` = the arm's row, `head` = uv box of the lamp
## head, `lens` = uv of the lens (data/lights/street_<T>.json "uv": the light stands there, so the head must too),
## `banner` = uv box of the banner, kept as the picture. The lens glows when the track's street lamps burn.
static func build_lamp(tex: Texture2D, w: float, h: float, par: Dictionary, lamps_on: bool, art: Dictionary = {}) -> ArrayMesh:
	var steel := _col(par.get("color", [0.45, 0.45, 0.47]))
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var px := float(par.pole_u) * w; var ay := (1.0 - float(par.arm_v)) * h
	var hb: Array = par.head
	var r := float(par.get("radius", 0.09))
	var lu: Array = par.lens
	var lc := Vector3(float(lu[0]) * w, (1.0 - float(lu[1])) * h, 0)        # the lens: where track_lights.gd has the light
	# foot: a base plate with four bolts, a conical shoe, a collar
	_box(st, Vector3(px - 0.2, 0.0, -0.2), Vector3(px + 0.2, 0.03, 0.2), steel.darkened(0.15))
	for bx: float in [-0.15, 0.15]:
		for bz: float in [-0.15, 0.15]:
			_tube(st, Vector3(px + bx, 0.03, bz), Vector3(px + bx, 0.07, bz), 0.018, 0.018, steel.darkened(0.3), 8)
	_sweep(st, [Vector3(px, 0.03, 0), Vector3(px, 0.10, 0), Vector3(px, 0.55, 0), Vector3(px, 0.62, 0)], [r * 1.9, r * 1.9, r * 1.45, r * 1.3], steel, 24)
	# the mast: one conical tube from the shoe up, bent in a smooth quarter circle into the arm, on to the head
	var bend := 0.75
	var path: Array = [Vector3(px, 0.62, 0), Vector3(px, 1.2, 0), Vector3(px, 1.26, 0), Vector3(px, 1.32, 0), Vector3(px, ay - bend, 0)]
	var radii: Array = [r * 1.25, r * 1.2, r * 1.32, r * 1.18, r * 0.95]                 # (a collar at 1.26 m)
	for i in range(1, 19):
		var a := PI / 2.0 * i / 18.0
		path.append(Vector3(px + bend * (1.0 - cos(a)), ay - bend + bend * sin(a), 0)); radii.append(r * lerpf(0.95, 0.8, i / 18.0))
	var neck := Vector3(lc.x - 0.42, ay, 0)
	path.append(neck); radii.append(r * 0.7)
	_sweep(st, path, radii, steel, 20)
	_sweep(st, [neck - Vector3(0.1, 0, 0), neck - Vector3(0.08, 0, 0), neck + Vector3(0.05, 0, 0)], [r * 0.7, r * 0.95, r * 0.95], steel.darkened(0.2), 16)   # the head's socket
	# the luminaire: a cobra head (a flattened shell over the lens), and under it the glass bowl at the lens
	var head_c := Vector3(lc.x + 0.02, lc.y + 0.075, 0)
	_ellipsoid(st, head_c, Vector3(0.47, 0.115, 0.2), steel.darkened(0.3), 28, 14, 0)
	var lens := SurfaceTool.new(); lens.begin(Mesh.PRIMITIVE_TRIANGLES)
	_ellipsoid(lens, lc + Vector3(0.03, 0.045, 0), Vector3(0.3, 0.12, 0.145), _col(par.get("lens_color", [1.0, 0.84, 0.3])) if lamps_on else Color(0.82, 0.84, 0.8), 24, 10, -1)
	var glass := _paint_mat(0.12, _col(par.get("lens_color", [1.0, 0.84, 0.3])) if lamps_on else Color(0, 0, 0))
	glass.metallic_specular = 0.9
	var parts := [[st, _steel()], [lens, glass]]
	if par.has("banner") and not art.is_empty():
		# two banners of cloth, one on each side of the pole, each hung between an upper and a lower bracket arm and
		# bellied a little by the wind; the game's banner artwork on them (both faces)
		var bn: Array = par.banner
		var b := SurfaceTool.new(); b.begin(Mesh.PRIMITIVE_TRIANGLES)
		var yt := (1.0 - float(bn[1])) * h - 0.04; var yb := (1.0 - float(bn[3])) * h + 0.04
		var gap := (r + 0.05) / w
		for arm_y: float in [yt, yb]:
			_tube(st, Vector3(float(bn[0]) * w, arm_y, 0), Vector3(float(bn[2]) * w, arm_y, 0), 0.018, 0.018, steel, 12)
			_sweep(st, [Vector3(px, arm_y - 0.05, 0), Vector3(px, arm_y - 0.03, 0), Vector3(px, arm_y + 0.03, 0), Vector3(px, arm_y + 0.05, 0)], [r * 1.0, r * 1.2, r * 1.2, r * 1.0], steel.darkened(0.15), 20)   # a clamp
		for side: Array in [[float(bn[0]) + 0.01, float(par.pole_u) - gap, 1.0], [float(par.pole_u) + gap, float(bn[2]) - 0.01, -1.0]]:
			var rows := 8; var cols := 3
			var grid := []
			for j in rows + 1:
				for i in cols + 1:
					var tu := float(i) / cols; var tv := float(j) / rows
					var u := lerpf(side[0], side[1], tu)
					var y := lerpf(yt - 0.02, yb + 0.02, tv)
					var free := tu if side[2] > 0.0 else 1.0 - tu            # 0 at the outer edge ... 1 at the pole
					var z := 0.07 * sin(PI * tv) * (0.45 + 0.55 * sin(PI * free)) + 0.012 * sin(tv * 9.0 + tu * 3.0)
					grid.append([Vector3(u * w, y, z), _art_uv(art, u, 1.0 - y / h)])
			for j in rows:
				for i in cols:
					var q := [grid[j * (cols + 1) + i], grid[j * (cols + 1) + i + 1], grid[(j + 1) * (cols + 1) + i + 1], grid[(j + 1) * (cols + 1) + i]]
					var nrm := ((q[1][0] as Vector3) - (q[0][0] as Vector3)).cross((q[3][0] as Vector3) - (q[0][0] as Vector3)).normalized()
					if nrm.z < 0.0: nrm = -nrm
					for k: int in [0, 1, 2, 0, 2, 3]:
						b.set_color(Color.WHITE); b.set_normal(nrm); b.set_uv(q[k][1]); b.add_vertex(q[k][0])
		parts.append([b, _art_mat(art.tex, 0.85) if art.own else _picture_mat(tex)])
	return _commit(parts)

## Pole: a round post carrying the picture's own column `u` (u0, u1) as its bark, radius from that width; `board`
## = a uv box of the picture kept flat in front of it (a notice board).
static func build_pole(tex: Texture2D, w: float, h: float, par: Dictionary) -> ArrayMesh:
	var u: Array = par.u
	var r := (float(u[1]) - float(u[0])) * w * 0.5
	var cx := (float(u[0]) + float(u[1])) * 0.5 * w
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var v0 := float(par.get("top_v", 0.0))
	_tube(st, Vector3(cx, 0, 0), Vector3(cx, (1.0 - v0) * h, 0), r, r * 0.9, Color.WHITE, 10, Vector4(u[0], u[1], 1.0, v0))
	if par.has("board"): _picture_quad(st, w, h, par.board, r + 0.03)
	return _commit([[st, _picture_mat(tex)]])

## Beach parasol: a tilted pole from `foot` to `hub` (uv in the picture) and a shallow cone of coloured panels
## (`colors`, sRGB) of `radius` m around the hub, its axis leaning as in the picture (`lean`: along u, up, out).
static func build_parasol(w: float, h: float, par: Dictionary) -> ArrayMesh:
	var f: Array = par.foot; var hb: Array = par.hub
	var foot := Vector3(float(f[0]) * w, (1.0 - float(f[1])) * h, 0); var hub := Vector3(float(hb[0]) * w, (1.0 - float(hb[1])) * h, 0)
	var ln: Array = par.get("lean", [-0.45, 0.8, 0.35])
	var axis := Vector3(ln[0], ln[1], ln[2]).normalized()
	var radius := float(par.get("radius", 1.3))
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_tube(st, foot, hub, 0.02, 0.02, Color(0.85, 0.85, 0.85), 6)
	var apex := hub + axis * radius * 0.38
	var s := axis.cross(Vector3.FORWARD).normalized(); var t := s.cross(axis)
	var cols: Array = par.colors
	var n := cols.size()
	for i in n:
		var a0 := TAU * i / n; var a1 := TAU * (i + 1) / n
		var p0 := hub + (s * cos(a0) + t * sin(a0)) * radius; var p1 := hub + (s * cos(a1) + t * sin(a1)) * radius
		var nrm := (p0 - apex).cross(p1 - apex).normalized()
		if nrm.dot(axis) < 0.0: nrm = -nrm
		for p: Vector3 in [apex, p0, p1]:
			st.set_color(_col(cols[i])); st.set_normal(nrm); st.set_uv(Vector2.ZERO); st.add_vertex(p)
		_tube(st, hub + axis * 0.03, (p0 + axis * 0.0), 0.006, 0.006, Color(0.8, 0.8, 0.8), 3)     # a rib
	return _commit([[st, _paint_mat(0.75)]])

## Game panel, below the grass row: "Plant detail distance" 0.5 ... LOD_K_MAX (lod_k, --lod=<k>) and "Plant shadows
## from the models" (shadows_full, --plantshadows=full). Both reload the track.
func add_control(box: VBoxContainer, reimagined: ReimaginedMaterial, reload: Callable) -> void:
	var l := Label.new(); l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", Color(1, 0.85, 0.3)); l.text = "Plant detail distance × %.2f" % lod_k
	var sl := HSlider.new(); sl.min_value = 0.5; sl.max_value = LOD_K_MAX; sl.step = 0.25; sl.value = lod_k
	sl.focus_mode = Control.FOCUS_NONE; sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.tooltip_text = "Reimagined: how far from the camera trees, bushes and rocks are 3D models (beyond: a picture of the model).\n1 = default (tree 80 m, palm 120 m, bush 50 m). Lower it on a weaker graphics card. Reloads the track when released."
	l.tooltip_text = sl.tooltip_text; l.mouse_filter = Control.MOUSE_FILTER_PASS
	sl.value_changed.connect(func(v: float) -> void: l.text = "Plant detail distance × %.2f" % v)
	sl.drag_ended.connect(func(changed: bool) -> void:
		if not changed: return
		lod_k = sl.value
		if reimagined.enabled: reload.call())
	var row := HBoxContainer.new(); box.add_child(row); row.add_child(l); row.add_child(sl)
	var cb := CheckBox.new(); cb.text = "Plant shadows from the models"; cb.focus_mode = Control.FOCUS_NONE
	for k in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color"]: cb.add_theme_color_override(k, Color(1, 0.85, 0.3))
	cb.button_pressed = shadows_full
	cb.tooltip_text = "Reimagined: near plants cast their shadow with every leaf (slower: a tree is drawn into every shadow split).\nOff: with the plant's picture, as far plants do. Reloads the track."
	cb.toggled.connect(func(on: bool) -> void:
		shadows_full = on
		if reimagined.enabled: reload.call())
	box.add_child(cb)

