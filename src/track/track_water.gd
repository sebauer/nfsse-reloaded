## The sea (Reloaded only; docs/GRAPHICS.md "Sea"; on by default, panel "Sea to the horizon" in Graphics → "Scenery & effects", --nosea /
## --sea): the game paints the sea into one terrain strip of a track (CL1: the outermost strip on the right, texture
## 8/C000: blue water with painted waves, dark shore rocks, sand) and the world ends there. With an entry in SEA
##   - that strip gets WATER_SHADER (variant SHORE): its sand and rocks stay the game's picture, the water part of
##     it becomes real water (moving wave normals, the sky mirrored by Fresnel, a foam fringe at the rocks);
##   - one big level plane with the same shader lies at the strip's height and reaches 3.2 km beyond the track on
##     every side, further than the camera sees (far plane 3000 m). Towards the horizon the water fades into the
##     sky's own picture in that direction (the painted horizon shows the sea below its horizon line), so the two
##     meet without a line.
## The plane must not show inland (through the open edges of the world, under the track): a mask bitmap of the
## track's surroundings (20 m per texel) says where the sea is, and the plane is cut away everywhere else. The mask
## is flood-filled from a point on the sea side of the strip, stopped by the strip's centre line and by its straight
## continuation beyond both ends of the strip. So the plane ends inside the strip (in its water part), where the
## strip itself draws the same water at the same height: no edge and nothing to fight over, both give the same
## colour for a point (the shader works in world space). A track whose sea strips lie on both sides of the road
## (CL3 at the lighthouse) gets one mask and one plane per side (strip number of the terrain chunk).
##
## The classic look's water. Born in Reimagined, whose own sea is ReimaginedOcean (reimagined_ocean.gd, driven from
## ReimaginedMaterial: --reimagined, the table entry "ocean" of data/reimagined/<T>.json, the HDRI sky, the look variants, the far
## plane under the distant landscape); a track drawn in Reimagined gets that one and none of this (apply()'s
## `reimagined`). Here on its own: the switch `enabled`, the table SEA below,
## its own noise texture, the painted horizon as the sky, the sun's glitter capped like the car's sun highlights
## (CarMesh.SUN_SPEC_GLSL) and the haze computed in the shader, towards the sky picture's colour.
##
## Lakes (the table's "kind": "lake", AL2 / AL22): the lake strips become water the same way, and one level plane
## (LAKE_DROP under the strips, which hide it where they are) continues the lake to the horizon. Its mask is not a
## flood fill from a coast line (a lake strip has gaps, AL2's bridge, and its ends turn away) but the open ground
## nearer to the lake strips than to any low world edge of the rest of the track (one the void beyond could be seen
## over), within LAKE_RANGE, fading into the horizon picture at its edges (_build_lake_mask). The lake strips lie level at the water's height, painted bank included; their few sloped faces (closing
## edges at a strip's start) stay the game's picture (variant LAKE: a face that is not level is land). The horizon
## picture below its horizon line is the near bank (AL2: forest and rocks, a thin painted lake band at the bottom), so
## the far water fades not into the picture in its own direction but into the picture mirrored at the horizon line
## over the deep colour (LAKE_FAR, `far_mirror`): it meets the painted far shore at the horizon line.
##
## main.gd keeps one instance (`track_water`): apply() after TrackMaterial.apply_to, set_sky() after _set_horizon,
## whenever the sun moves (SceneLight.coat_sun_changed) or the horizon's scale changes, set_fog() every frame.
class_name TrackWater
extends RefCounted

const REACH := 3200.0           # m the plane and its mask reach beyond the track's sea strip (camera far plane: 3000)
const MASK_TEXEL := 20.0        # m per mask texel (the strip is some 56 m wide: the cut stays inside it)
const LAKE_SEE := 3.0           # m: an outer edge higher than its road + this hides what lies beyond it (no land seed)
const LAKE_DIP := 2.0           # m: an outer edge this far under the water near the lake is its shore, not land ...
const LAKE_NEAR := 60           # ... within this many chunks of the lake's section
const LAKE_VALLEY_UP := 0.5     # m: a valley's own lake lies this far above its outer edges' low heights
const LAKE_SPLIT := Vector2(0.6, 0.95)   # two lakes: one fades out between these ratios of its distance to the other's
const LAKE_SHARE := 1.6         # the lake fades out between the halfway line to another world edge and this ratio
const LAKE_RANGE := 2600.0      # m: a lake's water reaches at most this far from its strips ...
const LAKE_EDGE := 500.0        # m ... and fades into the horizon picture over this at the mask's edges
const LAKE_DROP := 0.3          # m a lake's plane lies below its strips: they hide it where they are (no fighting)
const END_DIR := 40.0           # m back along the strip's centre line for the direction of its straight continuation
const FADE := Vector2(1100.0, 2700.0)   # m: over this distance the water turns into the sky picture's colour
const DEEP := Color(0.03, 0.15, 0.24)   # water colour looking down (sRGB)
const SHALLOW := Color(0.10, 0.40, 0.42)   # ... near the shore
const WAVE := 0.5               # wave steepness near the camera (0 = a mirror)
const ROUGH := 0.07             # roughness of the water surface (the sun's glitter, how sharp the sky's picture is)
const FOAM := 0.7               # strength of the foam fringe along the shore rocks
## The sun's glitter (emission, CarMesh.SUN_SPEC_GLSL: GGX of the water's F0 and roughness, the sun's brightness
## capped at CarMesh.COAT_SUN_ENERGY_MAX, the peak through CarMesh.COAT_SUN_KNEE) × GLITTER. Godot's own light
## specular is off (specular_disabled): fed by the low-sun floor's energy (CL3 T: 7.1) it blew the sun's path out.
const GLITTER := 0.5

## Per track (and "<T>/<V>" for a texture variant, laid over the track's entry): "material" = the glb material
## name(s) of the sea strip, "shore" = the v range of its texture where the water ends and the painted rocks and sand
## begin (v 0 = the strip's outer edge), optional "deep" / "shallow" (sRGB) for a track or variant whose painted
## sea has other colours, optional "reflect" (× the sky's mirror picture, default 1: under CL3's golden sky the full
## reflection covered the painted blue sea). A track without an entry keeps its painted sea. (Reimagined's sea has
## its own entry, data/reimagined/<T>.json "ocean".) "kind": "lake" = an enclosed lake (see
## the header), optional "wave" / "foam" / "glitter" for calmer water (defaults WAVE, FOAM, GLITTER), "far_mirror" =
## the share of the mirrored horizon picture in a lake's far colour (default 0).

# the mountain lake of AL2 / AL22 (and their variants), see SEA
const LAKE_AL2 := {"kind": "lake", "material": ["background/7/C000", "background/8/C000"], "shore": [0.51, 0.55],
	"deep": Color(0.03, 0.11, 0.13), "shallow": Color(0.06, 0.18, 0.17), "wave": 0.22, "foam": 0.0, "reflect": 0.65,
	"far_mirror": 0.75}
const LAKE_AL2_T := {"deep": Color(0.03, 0.05, 0.06), "shallow": Color(0.07, 0.10, 0.09)}
const SEA := {
	"CL1": {"material": ["background/8/C000"], "shore": [0.47, 0.6]},
	"CL1/T": {"deep": Color(0.16, 0.08, 0.09), "shallow": Color(0.45, 0.25, 0.24)},
	"CL3": {"material": ["background/8/C000", "background/7/C000"], "shore": [0.40, 0.52], "reflect": 0.35,
		"deep": Color(0.04, 0.14, 0.40), "shallow": Color(0.10, 0.36, 0.62)},
	"CL3/T": {"deep": Color(0.17, 0.11, 0.05), "shallow": Color(0.42, 0.30, 0.12), "reflect": 1.0},
	# the mountain lake: strip 0 (left) at nodes 640-1112 (7/C000) and strip 9 (right) around the bridge 712-871
	# (8/C000), level at y -30; the painted water ends at v 0.52, the dark bank line and the green bank follow
	"AL2": LAKE_AL2, "AL22": LAKE_AL2,
	"AL2/T": LAKE_AL2_T, "AL22/T": LAKE_AL2_T,
}

## Placeholders: 1 = #defines (MASK: the plane, cut by the mask; SHORE: the track's strip, shore from the game's
## texture by its v; LAKE: a lake strip, faces that are not level stay land; LAKE_FAR: a lake's far colour and haze
## from the mirrored picture), 2 = CarMesh.SUN_SPEC_GLSL. The mirror picture of the sky is Godot's own (SPECULAR, low
## ROUGHNESS: Fresnel by the engine); the sun's glitter is emission (SUN_SPEC_GLSL, GLITTER); the far fade writes
## the sky picture's colour as emission instead; the haze (FOG) has the environment's exponential fog density and
## goes towards the same sky colour.
const WATER_SHADER := """
shader_type spatial;
render_mode cull_disabled, specular_disabled;
%s
%s
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mask_tex : filter_linear, repeat_disable;
uniform vec4 mask_rect = vec4(0.0, 0.0, 1.0, 1.0);     // world x, z of the mask's corner; 1 / its size
// the sky: the horizon picture mapped as main.gd HORIZON_SHADER (with its horizon fog)
uniform sampler2D sky_pic : source_color, filter_linear, repeat_enable;
uniform bool has_sky = false;
uniform vec4 sky_map = vec4(2.0, 174.6, 105.0, 130.0);   // widths per turn, rows per tan, horizon row, height
uniform bool sky_mirror = false;
uniform vec3 sky_top : source_color = vec3(0.3, 0.45, 0.8);
uniform vec3 sky_bottom : source_color = vec3(0.1, 0.2, 0.3);
uniform vec3 sky_fog = vec3(0.0, 15.0, 0.0);              // horizon fog amount, fall (degrees)
uniform vec3 sky_fog_col : source_color = vec3(0.7);
// ... and its sun haze (HORIZON_SHADER sun_hazed)
uniform vec2 sun_haze = vec2(0.0, 10.0);                 // amount straight at the sun, fall (degrees); 0 = off (unchanged)
uniform vec3 sun_haze_base = vec3(0.0);                  // the haze's colour, the sun's part, the sun's direction
uniform vec3 sun_haze_col = vec3(0.0);
uniform vec3 sun_haze_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 horizon_col : source_color = vec3(0.6, 0.65, 0.72);
// the environment's haze (SceneLight.apply_haze): density per m, colour
uniform float fog_dens = 0.0;
uniform vec3 fog_col : source_color = vec3(0.7);
uniform vec3 deep : source_color;
uniform vec3 shallow : source_color;
uniform float wave = 0.5;
uniform float rough = 0.07;
uniform float foam = 0.7;
uniform float glitter = 0.5;
uniform float reflect = 1.0;                           // × SPECULAR: the sky's mirror picture (the table's "reflect")
uniform vec2 fade = vec2(1100.0, 2700.0);
uniform float haze_d = 1500.0;                          // LAKE_FAR: m the reflected far shore lies beyond the water point
uniform float far_mirror = 0.0;                        // LAKE_FAR: share of the mirrored picture in the far colour
uniform vec2 shore = vec2(0.47, 0.6);                   // v of the game texture: water before, shore picture after
varying vec3 world_p;
void vertex() { world_p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float waves(vec2 p, float t) {
	return texture(noise_tex, p / 41.0 + t * vec2(0.011, 0.006)).r
		+ 0.5 * texture(noise_tex, p / 13.0 + t * vec2(-0.021, 0.015)).r
		+ 0.25 * texture(noise_tex, p / 4.3 + t * vec2(0.03, -0.041)).r;
}
vec3 sun_hazed(vec3 c, vec3 d) {
	float lobe = pow(max(dot(d, sun_haze_dir), 0.0), 4.0);       // its square = Godot's fog_sun_scatter lobe (^8)
	float el = degrees(atan(d.y, max(length(d.xz), 1e-5)));
	return mix(c, sun_haze_base + sun_haze_col * lobe * lobe, sun_haze.x * lobe * exp(-max(el, 0.0) / sun_haze.y));
}
vec3 sky_col(vec3 d) {
	float u = atan(-d.x, d.z) / TAU * sky_map.x;
	if (sky_mirror) {
		float t = fract(u * 0.5) * 2.0;
		u = t < 1.0 ? t : 2.0 - t;
		float half_texel = 0.5 / float(textureSize(sky_pic, 0).x);
		u = clamp(u, half_texel, 1.0 - half_texel);
	}
	float row = sky_map.z - d.y / max(length(d.xz), 1e-5) * sky_map.y;
	vec3 c;
	if (row <= 0.5) c = sky_top;
	else if (row >= sky_map.w - 0.5) c = sky_bottom;
	else { vec4 t = textureLod(sky_pic, vec2(u, row / sky_map.w), 0.0); c = mix(sky_top, t.rgb, t.a); }
	if (sky_fog.x > 0.0) {
		float el = degrees(atan(d.y, max(length(d.xz), 1e-5)));
		c = mix(c, sky_fog_col, sky_fog.x * (1.0 - smoothstep(0.0, sky_fog.y, el)));
	}
	if (sun_haze.x > 0.0) c = sun_hazed(c, d);
	return c;
}
void fragment() {
	float mk = 1.0;
#ifdef MASK
	mk = texture(mask_tex, (world_p.xz - mask_rect.xy) * mask_rect.zw).r;
#ifdef LAKE_FAR
	if (mk < 0.004) discard;
	mk = smoothstep(0.0, 1.0, mk);
#else
	if (mk < 0.5) discard;
	mk = 1.0;
#endif
#endif
	vec3 to_cam = CAMERA_POSITION_WORLD - world_p;
	float dist = length(to_cam);
	vec2 p = world_p.xz;
	float e = 0.35;
	float k = wave * 4.0 / (1.0 + dist / 250.0);          // far water is flatter (and does not flicker)
	vec3 n = normalize(vec3(-(waves(p + vec2(e, 0.0), TIME) - waves(p - vec2(e, 0.0), TIME)) * k, 1.0,
		-(waves(p + vec2(0.0, e), TIME) - waves(p - vec2(0.0, e), TIME)) * k));
	vec3 col = deep;
	float spec = 0.5;
	float r = mix(rough, rough * 3.0, smoothstep(200.0, 1500.0, dist));
	float land = 0.0;
#ifdef SHORE
	{
#ifdef LAKE
		// as TrackMaterial samples the track: v held inside the texture's first and last texel row of the mip level
		// in use (the repeat sampler blended the painted water row v 0 into the bank's yellow row v 1: blue streaks)
		float hv = min(0.5 * exp2(max(ceil(textureQueryLod(albedo_tex, UV).y), 0.0)) / float(textureSize(albedo_tex, 0).y), 0.5);
		vec4 g = textureGrad(albedo_tex, vec2(UV.x, clamp(UV.y, hv, 1.0 - hv)), dFdx(UV), dFdy(UV));
#else
		vec4 g = texture(albedo_tex, UV);
#endif
		float edge = UV.y + (texture(noise_tex, p / 9.0).r - 0.5) * 0.08 + 0.012 * sin(TIME * 0.7 + p.x * 0.05 + p.y * 0.07);
		land = smoothstep(shore.x, shore.y, edge);
#ifdef LAKE
		// a face that is not level (a strip's closing edge running up the bank) keeps the game's picture
		land = max(land, step(0.002, 1.0 - abs(normalize(cross(dFdx(world_p), dFdy(world_p))).y)));
#endif
		col = mix(deep, shallow, smoothstep(shore.x - 0.4, shore.x, edge));
		float fringe = smoothstep(shore.x - 0.09, shore.x + 0.02, edge) * (1.0 - smoothstep(shore.x + 0.02, shore.y, edge));
		fringe *= 0.55 + 0.45 * texture(noise_tex, p / 2.1 + TIME * vec2(0.02, 0.013)).r;
		col = mix(col, vec3(0.85, 0.88, 0.88), clamp(fringe * foam, 0.0, 1.0));
		col = mix(col, g.rgb, land);
		spec *= (1.0 - land) * (1.0 - fringe * foam); r = mix(r, 1.0, max(land, fringe * foam));
		n = normalize(mix(n, vec3(0.0, 1.0, 0.0), land));
	}
#endif
	// RoadReflections tags the road by roughness 0.96 ... 0.99 in the normal-roughness buffer: keep the shore's blend off it
	r = r > 0.98 ? 1.0 : min(r, 0.95);
	// towards the horizon: the sky picture's colour in this direction (where the plane ends, the sky goes on)
	float far = smoothstep(fade.x, fade.y, dist);
	vec3 vd = -to_cam / max(dist, 1e-3);
#ifdef LAKE_FAR
	// a lake: its own reflection instead of Godot's (that one mirrors the sky picture crisp and unhazed, while the
	// direct view sees the far shore through the haze). The reflected direction off the wave normal looks up the
	// horizon picture (the painted far shore and mountains, mirrored and broken up by the waves), hazed as if it lay
	// LAKE_HAZE_D m further away than the water point (the far shore), × Schlick Fresnel (F0 0.02: looking down the
	// water's own colour, at a flat angle the reflection) × reflect. Far out (the far fade) the same with a flat
	// normal; the picture below its horizon line is the near bank, never water, so only the mirrored half is used.
	float hr = 1.0 - exp(-(dist + haze_d) * fog_dens);
	vec3 rd = reflect(vd, n); rd.y = abs(rd.y);
	float fr = 0.02 + 0.98 * pow(1.0 - clamp(dot(-vd, n), 0.0, 1.0), 5.0);
	vec3 refl = mix(has_sky ? sky_col(rd) : horizon_col, fog_col, hr) * fr * reflect * (1.0 - land);
	vec3 rm = mix(has_sky ? sky_col(vec3(vd.x, abs(vd.y), vd.z)) : horizon_col, fog_col, hr);
	vec3 hz = mix(deep, rm, far_mirror);
	ALBEDO = col * (1.0 - far) * (1.0 - fr * (1.0 - land));
	SPECULAR = 0.0; ROUGHNESS = r; METALLIC = 0.0;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	EMISSION = hz * far + refl * (1.0 - far)
		+ glitter * (spec / 0.5) * (1.0 - far) * sun_specular(NORMAL, VIEW, INV_VIEW_MATRIX, vec3(0.02), r);
	// the haze as on the land around (the environment's fog colour), the bank included
	FOG = vec4(fog_col, 1.0 - exp(-dist * fog_dens));
#else
	vec3 hz = has_sky ? sky_col(vd) : horizon_col;
	ALBEDO = col * (1.0 - far);
	SPECULAR = spec * reflect * (1.0 - far); ROUGHNESS = r; METALLIC = 0.0;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	// the sun's glitter: Godot's light specular is off; capped and knee'd as on the car (SUN_SPEC_GLSL)
	EMISSION = hz * far + glitter * (spec / 0.5) * (1.0 - far) * sun_specular(NORMAL, VIEW, INV_VIEW_MATRIX, vec3(0.02), r);
	// the haze with Godot's exponential fog density, but towards the sky picture's colour in this direction (the
	// painted sea at the horizon, in the sea mist the horizon fog's colour): with the haze colour (the skyline's
	// mean, CL3 beige) the open sea turned beige where the game shows its painted blue sea
	FOG = vec4(has_sky ? hz : fog_col, 1.0 - exp(-dist * fog_dens));
#endif
#ifdef LAKE_FAR
	// towards a lake mask's edge: the horizon picture as the sky behind the plane shows it (no cut line in the open)
	if (mk < 1.0) {
		ALBEDO *= mk; SPECULAR *= mk;
		EMISSION = mix(has_sky ? sky_col(vd) : horizon_col, EMISSION, mk);
		FOG.a *= mk;
	}
#endif
}
"""

static var _masks := {}          # track -> [[ImageTexture, Rect2 (world x, z), sea level], ...] (one per strip side)
static var _noise: ImageTexture
var enabled := true              # panel "Sea" (--nosea / --sea)
var active := false
var mats: Array[ShaderMaterial] = []   # the planes' and the strips' water materials of the current track
var planes: Array[MeshInstance3D] = []
var _fog := Vector4(-1.0, 0.0, 0.0, 0.0)   # density, colour last set (set_fog)
var _sun_haze := []                        # the sky's sun haze last copied

func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--nosea": enabled = false
		if a == "--sea": enabled = true

## The table entry of track `track` in texture variant `variant` (SEA; the variant's entry over the track's).
static func entry(track: String, variant: String = "") -> Dictionary:
	var e: Dictionary = (SEA.get(track, {}) as Dictionary).duplicate()
	if not e.is_empty() and variant != "": e.merge(SEA.get(track + "/" + variant, {}), true)
	return e

## Puts the water on the strips named by SEA (see there) and adds the planes under `parent`. Nothing while the sea
## is off, the track has no entry, or the track is drawn in Reimagined (`reimagined`: its materials and its own sea,
## ReimaginedOcean, are on the strips).
func apply(model: Node3D, track: String, variant: String, parent: Node3D, reimagined := false) -> void:
	mats.clear(); planes.clear(); active = false; _fog = Vector4(-1.0, 0.0, 0.0, 0.0)
	var e := entry(track, variant) if enabled and not reimagined else {}
	if e.is_empty(): return
	var want: Array = e.get("material", [])
	var strips: Array[MeshInstance3D] = []
	var stack: Array[Node] = [model]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null or not str(mi.name).begins_with("terrain_chunk_"): continue
		var m := mi.mesh.surface_get_material(0)
		if m != null and m.resource_name in want: strips.append(mi)
	if strips.is_empty(): return
	var sh: Array = e.get("shore", [0.47, 0.6])
	var lake: bool = e.get("kind", "sea") == "lake"
	for mi in strips:
		var tm := mi.mesh.surface_get_material(0) as ShaderMaterial
		if tm == null: continue
		if not tm.has_meta("track_water"):
			var wm := _material(e, "#define SHORE\n" + ("#define LAKE\n#define LAKE_FAR\n" if lake else ""))
			wm.resource_name = tm.resource_name
			wm.set_shader_parameter("albedo_tex", tm.get_shader_parameter("albedo_tex"))
			wm.set_shader_parameter("shore", Vector2(sh[0], sh[1]))
			tm.set_meta("track_water", wm)
		var strip_mat: ShaderMaterial = tm.get_meta("track_water")
		mi.mesh.surface_set_material(0, strip_mat)
		if not strip_mat in mats: mats.append(strip_mat)
	if not _masks.has(track):
		# one mask per side of the road: the strips grouped by their strip number (terrain_chunk_<chunk>_<strip>_...)
		var sides := {}
		for mi in strips:
			var s := str(mi.name).get_slice("_", 3)
			if not sides.has(s): sides[s] = [] as Array[MeshInstance3D]
			(sides[s] as Array[MeshInstance3D]).append(mi)
		var list := []
		if lake:
			list.append_array(_build_lake_mask(strips, model))   # the lake, and a lower one in a valley near it
		else:
			for s: String in sides:
				var mk := _build_mask(sides[s], model)
				if not mk.is_empty(): list.append(mk)
		_masks[track] = list
	for mk: Array in _masks[track]:
		var rect: Rect2 = mk[1]; var level: float = mk[2]
		var pm := _material(e, "#define MASK\n" + ("#define LAKE_FAR\n" if lake else ""))
		pm.set_shader_parameter("mask_tex", mk[0])
		pm.set_shader_parameter("mask_rect", Vector4(rect.position.x, rect.position.y, 1.0 / rect.size.x, 1.0 / rect.size.y))
		mats.append(pm)
		var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var c := [rect.position, Vector2(rect.end.x, rect.position.y), rect.end, rect.position, rect.end, Vector2(rect.position.x, rect.end.y)]
		for q: Vector2 in c:
			st.set_normal(Vector3.UP); st.add_vertex(Vector3(q.x, level, q.y))
		var plane := MeshInstance3D.new(); plane.name = "track_water"; plane.mesh = st.commit(); plane.material_override = pm
		plane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		plane.extra_cull_margin = 100.0
		parent.add_child(plane)
		planes.append(plane)
	active = true

func _material(e: Dictionary, defs: String) -> ShaderMaterial:
	var s := Shader.new(); s.code = WATER_SHADER % [defs, CarMesh.SUN_SPEC_GLSL]
	var m := ShaderMaterial.new(); m.shader = s
	m.set_shader_parameter("noise_tex", noise())
	m.set_shader_parameter("deep", e.get("deep", DEEP)); m.set_shader_parameter("shallow", e.get("shallow", SHALLOW))
	m.set_shader_parameter("wave", float(e.get("wave", WAVE))); m.set_shader_parameter("rough", ROUGH)
	m.set_shader_parameter("foam", float(e.get("foam", FOAM)))
	m.set_shader_parameter("fade", FADE); m.set_shader_parameter("glitter", float(e.get("glitter", GLITTER)))
	m.set_shader_parameter("reflect", float(e.get("reflect", 1.0)))
	m.set_shader_parameter("far_mirror", float(e.get("far_mirror", 0.0)))
	m.set_shader_parameter("haze_d", float(e.get("haze_d", 1500.0)))
	m.set_shader_parameter("sun_spec", Vector4(CarMesh.COAT_SUN_ENERGY_MAX, CarMesh.COAT_SUN_KNEE.x, CarMesh.COAT_SUN_KNEE.y, 1.0))
	m.set_shader_parameter("sun_min_a", CarMesh.SUN_SPEC_MIN_ALPHA)
	return m

## Tiling value noise for the waves and the shore's edge (made here, no asset; the same as ReimaginedMaterial.noise).
static func noise() -> ImageTexture:
	if _noise == null:
		var fn := FastNoiseLite.new(); fn.seed = 7; fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		fn.frequency = 0.02; fn.fractal_octaves = 4
		var img := fn.get_seamless_image(256, 256)
		img.generate_mipmaps()
		_noise = ImageTexture.create_from_image(img)
	return _noise

## The sky picture (main.gd's horizon sky material `sm`: HORIZON_SHADER's picture, mapping and horizon fog; null =
## no picture: the haze colour) for the far fade, and the sun of the glitter (CarMesh.sky, SceneLight.car_sun).
## main.gd: after _set_horizon, when the sun moves (SceneLight.coat_sun_changed), when the horizon's scale changes.
func set_sky(sm: ShaderMaterial, sl: SceneLight) -> void:
	if mats.is_empty(): return
	var pic := sm != null and sl.env != null and sl.env.sky != null and sl.env.sky.sky_material == sm
	for m in mats:
		m.set_shader_parameter("has_sky", pic)
		m.set_shader_parameter("horizon_col", sl.haze_auto_color)
		if CarMesh.sky.has("sun_dir"):
			m.set_shader_parameter("sun_dir", CarMesh.sky.sun_dir); m.set_shader_parameter("sun_col", CarMesh.sky.sun_col)
		if not pic: continue
		m.set_shader_parameter("sky_pic", sm.get_shader_parameter("horizon"))
		m.set_shader_parameter("sky_mirror", sm.get_shader_parameter("mirror"))
		m.set_shader_parameter("sky_top", sm.get_shader_parameter("top_color"))
		m.set_shader_parameter("sky_bottom", sm.get_shader_parameter("bottom_color"))
		m.set_shader_parameter("sky_map", Vector4(sm.get_shader_parameter("widths_per_turn"),
				sm.get_shader_parameter("rows_per_tan"), sm.get_shader_parameter("horizon_row"),
				sm.get_shader_parameter("height")))
	_fog = Vector4(-1.0, 0.0, 0.0, 0.0); _sun_haze = []
	set_fog(sl)

## The haze at the camera (the environment's fog density and colour, the sky's horizon fog) into the water's own fog
## (main.gd every frame; sets only what changed).
func set_fog(sl: SceneLight) -> void:
	if mats.is_empty() or sl.env == null: return
	var env := sl.env
	var d := env.fog_density if env.fog_enabled else 0.0
	var c := env.fog_light_color
	var sm := env.sky.sky_material as ShaderMaterial if env.sky != null else null
	var fa := 0.0
	if sm != null and sm.shader != null and sm.shader.code.contains("fog_amount"):
		var v: Variant = sm.get_shader_parameter("fog_amount")      # null until SceneLight.apply_horizon_fog set it
		if v != null: fa = float(v)
	var sh: Variant = sm.get_shader_parameter("sun_haze") if sm != null else null      # null: a sky without it
	if sh != null and [sh, sl.sunhaze_now] != _sun_haze:
		_sun_haze = [sh, sl.sunhaze_now]
		for m in mats:
			for p in ["sun_haze", "sun_haze_base", "sun_haze_col", "sun_haze_dir"]: m.set_shader_parameter(p, sm.get_shader_parameter(p))
	var now := Vector4(d, c.r + 2.0 * c.g + 4.0 * c.b, fa, 0.0)
	if now == _fog: return
	_fog = now
	for m in mats:
		m.set_shader_parameter("fog_dens", d); m.set_shader_parameter("fog_col", Color(c.r, c.g, c.b))
		m.set_shader_parameter("sky_fog", Vector3(fa, float(sm.get_shader_parameter("fog_fall")) if fa > 0.0 else 15.0, 0.0))
		if fa > 0.0: m.set_shader_parameter("sky_fog_col", sm.get_shader_parameter("fog_color"))

## The sea mask of one side's sea strips (see the header): [texture, world rect, sea level], [] on failure.
static func _build_mask(strips: Array[MeshInstance3D], _model: Node3D) -> Array:
	# the strip's centre line in track order: per mesh the outer (v 0) and inner (v 1) edge, paired along u
	var rows := []
	for mi in strips:
		var arr := mi.mesh.surface_get_arrays(0)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]; var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		var g := mi.global_transform
		var outer := {}; var inner := {}
		for i in v.size():
			var key := snappedf(uv[i].x, 0.01)
			if uv[i].y < 0.5: outer[key] = g * v[i]
			else: inner[key] = g * v[i]
		var chunk := int(str(mi.name).get_slice("_", 2))
		var us := outer.keys(); us.sort()
		for u: float in us:
			if inner.has(u): rows.append([chunk * 10.0 + u, outer[u], inner[u]])
	if rows.size() < 4: return []
	rows.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var line := PackedVector2Array(); var level := -INF
	var lo := Vector2(INF, INF); var hi := Vector2(-INF, -INF)
	for r: Array in rows:
		var o: Vector3 = r[1]; var n: Vector3 = r[2]
		var mid := (o + n) * 0.5
		line.append(Vector2(mid.x, mid.z)); level = maxf(level, o.y)
		lo = lo.min(Vector2(o.x, o.z)); hi = hi.max(Vector2(o.x, o.z))
	var rect := Rect2(lo - Vector2.ONE * REACH, hi - lo + Vector2.ONE * REACH * 2.0)
	var w := int(ceil(rect.size.x / MASK_TEXEL)); var h := int(ceil(rect.size.y / MASK_TEXEL))
	rect.size = Vector2(w, h) * MASK_TEXEL
	var grid := PackedByteArray(); grid.resize(w * h)        # 0 = unknown / land, 1 = barrier, 2 = sea
	var mark := func(a: Vector2, b: Vector2) -> void:
		var steps := int(a.distance_to(b) / (MASK_TEXEL * 0.4)) + 1
		for k in steps + 1:
			var q := (a.lerp(b, float(k) / steps) - rect.position) / MASK_TEXEL
			var x := int(q.x); var y := int(q.y)
			if x >= 0 and y >= 0 and x < w and y < h: grid[y * w + x] = 1
	for i in line.size() - 1: mark.call(line[i], line[i + 1])
	# beyond both ends of the strip the coast goes straight on, out of the mask
	# (direction from the point some END_DIR m back along the line: a strip's last rows can repeat a point, CL3)
	var far := rect.size.length()
	var last := line.size() - 1
	var i0 := 0
	while i0 < last and line[i0].distance_to(line[0]) < END_DIR: i0 += 1
	var i1 := last
	while i1 > 0 and line[i1].distance_to(line[last]) < END_DIR: i1 -= 1
	mark.call(line[0], line[0] + (line[0] - line[i0]).normalized() * far)
	mark.call(line[last], line[last] + (line[last] - line[i1]).normalized() * far)
	# the seed: off the middle of the strip, on its outer side
	var mr: Array = rows[rows.size() / 2]
	var out := Vector2((mr[1] as Vector3).x - (mr[2] as Vector3).x, (mr[1] as Vector3).z - (mr[2] as Vector3).z).normalized()
	var seed := ((Vector2((mr[1] as Vector3).x, (mr[1] as Vector3).z) + out * 150.0) - rect.position) / MASK_TEXEL
	var stack := PackedInt32Array([int(seed.y) * w + int(seed.x)])
	while not stack.is_empty():
		var i := stack[stack.size() - 1]; stack.remove_at(stack.size() - 1)
		if grid[i] != 0: continue
		grid[i] = 2
		var x := i % w
		if x > 0 and grid[i - 1] == 0: stack.append(i - 1)
		if x < w - 1 and grid[i + 1] == 0: stack.append(i + 1)
		if i >= w and grid[i - w] == 0: stack.append(i - w)
		if i < w * (h - 1) and grid[i + w] == 0: stack.append(i + w)
	for i in grid.size(): grid[i] = 255 if grid[i] == 2 else 0
	var img := Image.create_from_data(w, h, false, Image.FORMAT_R8, grid)
	return [ImageTexture.create_from_image(img), rect, level]

## The lake's mask (see the header): [texture, world rect, water level], [] on failure; values 0 ... 1 (the plane fades
## into the horizon picture with them). Two distance fields (texels to the nearest seed, _seed_dist):
##   water seeds: the outer half (v < 0.5) of every lake strip, and every terrain piece of a chunk inside the lake's
##          section that has no lake strip (AL2: the bridge, chunks 180-203: water under and beside it);
##   land seeds: the outer edge of the outermost strips (0, 9; not lake) of the whole track, where it lies no higher
##          than its road + LAKE_SEE: there the void beyond it can be seen from the road. A higher edge (the forest
##          bank right of the road before AL2's bridge, the hillside outside the bend after it) hides what lies
##          beyond, so the water may go on behind it.
## Full water where the lake is the nearer edge, fading out until the land edge is LAKE_SHARE times nearer (a ratio:
## sharp near the track, soft far out), and within LAKE_RANGE of the lake, fading out over LAKE_EDGE. Road, bank and
## verges seed nothing: the plane lies under them, hidden (LAKE_DROP).
static func _build_lake_mask(strips: Array[MeshInstance3D], model: Node3D) -> Array:
	# returns a list of masks: [the lake, the valley's lake]
	var lake_chunks := {}
	var lo := Vector2(INF, INF); var hi := Vector2(-INF, -INF)
	var ys := PackedFloat32Array()
	for mi in strips:
		lake_chunks[int(str(mi.name).get_slice("_", 2))] = true
		var arr := mi.mesh.surface_get_arrays(0)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]; var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		var g := mi.global_transform
		for i in v.size():
			if uv[i].y >= 0.5: continue
			var p := g * v[i]
			ys.append(p.y); lo = lo.min(Vector2(p.x, p.z)); hi = hi.max(Vector2(p.x, p.z))
	if ys.size() < 4: return []
	ys.sort()
	var level := ys[ys.size() / 2] - LAKE_DROP       # the strips' outer edge, the closing edges up the bank aside
	var first: int = lake_chunks.keys().min(); var last: int = lake_chunks.keys().max()
	var rect := Rect2(lo - Vector2.ONE * REACH, hi - lo + Vector2.ONE * REACH * 2.0)
	var w := int(ceil(rect.size.x / MASK_TEXEL)); var h := int(ceil(rect.size.y / MASK_TEXEL))
	rect.size = Vector2(w, h) * MASK_TEXEL
	# per chunk the road's centre and height (strip 4)
	var road := {}
	for mi: MeshInstance3D in model.find_children("terrain_chunk_*_4_*", "MeshInstance3D", true, false):
		var vv: PackedVector3Array = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var cen := Vector3.ZERO
		for p in vv: cen += mi.global_transform * p / vv.size()
		road[int(str(mi.name).get_slice("_", 2))] = cen
	var w_idx := PackedInt32Array(); var w_pos := PackedVector2Array()   # water seeds: texel, position (texels)
	var l_idx := PackedInt32Array(); var l_pos := PackedVector2Array()   # land seeds
	var d_idx := PackedInt32Array(); var d_pos := PackedVector2Array(); var d_y := PackedFloat32Array()   # valley
	for mi: MeshInstance3D in model.find_children("terrain_chunk_*", "MeshInstance3D", true, false):
		var c := int(str(mi.name).get_slice("_", 2))
		var sn := str(mi.name).get_slice("_", 3)
		if not sn.is_valid_int(): continue                  # the fences
		var strip := int(sn)
		var lake_strip := mi in strips
		var gap := c > first and c < last and not lake_chunks.has(c)
		if not gap and not lake_strip and ((strip != 0 and strip != 9) or not road.has(c)): continue
		var g := mi.global_transform
		var rc: Vector3 = road.get(c, Vector3.ZERO)
		for s in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(s)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]; var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
			# an outermost strip's outer edge: its vertices farther from the road than the strip's mean
			var mean_d := 0.0
			for i in v.size():
				var p := g * v[i]; mean_d += Vector2(p.x - rc.x, p.z - rc.z).length() / v.size()
			for i in v.size():
				if lake_strip and uv[i].y >= 0.5: continue
				var p := g * v[i]
				if not gap and not lake_strip and (Vector2(p.x - rc.x, p.z - rc.z).length() < mean_d or p.y > rc.y + LAKE_SEE):
					continue
				var q := (Vector2(p.x, p.z) - rect.position) / MASK_TEXEL
				var x := int(q.x); var y := int(q.y)
				if x < 0 or y < 0 or x >= w or y >= h: continue
				# an outer edge that dips under the water (AL2: the valley left of the road at nodes 428-560, down to
				# y -59) near the lake's section is shore: the lake fills the valley up to the water line
				var dip := not gap and not lake_strip and p.y < level - LAKE_DIP and c >= first - LAKE_NEAR and c <= last + LAKE_NEAR
				if gap or lake_strip: w_idx.append(y * w + x); w_pos.append(q)
				elif dip: d_idx.append(y * w + x); d_pos.append(q); d_y.append(p.y)
				else:
					l_idx.append(y * w + x); l_pos.append(q)
	var dw := _seed_dist(w_idx, w_pos, w, h); var dl := _seed_dist(l_idx, l_pos, w, h)
	var out := [_lake_mask(dw, dl, _seed_dist(d_idx, d_pos, w, h), w, h, rect, level)]
	if d_idx.size() >= 4:
		# the valley's own lake: at its outer edges' lowest heights (5th percentile + LAKE_VALLEY_UP), so it meets the
		# valley floor instead of drowning its slopes at the main lake's level
		d_y.sort()
		var vl := d_y[d_y.size() / 20] + LAKE_VALLEY_UP
		out.append(_lake_mask(_seed_dist(d_idx, d_pos, w, h), dl, dw, w, h, rect, vl))
	return out

## One lake's mask from the distance fields (texels) to its own water seeds `dw`, to land `dl` and to the other lake's
## water `do`: water where the lake is the nearer world edge, fading out (into the horizon picture: the shader blends
## towards it, no cut line in the open) until land is LAKE_SHARE times nearer; gone before the halfway line to the
## other lake (LAKE_SPLIT: the two lie at different heights and must never meet in a step); within LAKE_RANGE of the
## lake, fading out over LAKE_EDGE. [texture, rect, level].
static func _lake_mask(dw: PackedFloat32Array, dl: PackedFloat32Array, do: PackedFloat32Array, w: int, h: int,
		rect: Rect2, level: float) -> Array:
	var mask := PackedByteArray(); mask.resize(w * h)
	var edge := LAKE_EDGE / MASK_TEXEL; var rng := LAKE_RANGE / MASK_TEXEL
	for k in mask.size():
		var r := dw[k] / maxf(dl[k], 1e-3)
		var r2 := dw[k] / maxf(do[k], 1e-3)
		var m := clampf((LAKE_SHARE - r) / (LAKE_SHARE - 1.0), 0.0, 1.0) * clampf((rng - dw[k]) / edge, 0.0, 1.0) \
			* clampf((LAKE_SPLIT.y - r2) / (LAKE_SPLIT.y - LAKE_SPLIT.x), 0.0, 1.0)
		mask[k] = int(round(m * 255.0))
	var img := Image.create_from_data(w, h, false, Image.FORMAT_R8, mask)
	return [ImageTexture.create_from_image(img), rect, level]

## Distance (texels) from every texel of a w x h grid to the nearest of the seeds (texel index, position in texels):
## a flood from all seeds at once, each texel keeping the nearest seed its neighbours pass on. INF without seeds.
static func _seed_dist(idx: PackedInt32Array, pos: PackedVector2Array, w: int, h: int) -> PackedFloat32Array:
	var seed := PackedVector2Array(); seed.resize(w * h)
	var has := PackedByteArray(); has.resize(w * h)
	var queue := PackedInt32Array()
	for i in idx.size():
		if has[idx[i]] == 0: queue.append(idx[i])
		has[idx[i]] = 1; seed[idx[i]] = pos[i]
	var head := 0
	while head < queue.size():
		var k := queue[head]; head += 1
		var x := k % w; var y := k / w
		var sk := seed[k]
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var nx := x + dx; var ny := y + dy
				if nx < 0 or ny < 0 or nx >= w or ny >= h: continue
				var j := ny * w + nx
				if has[j] != 0 and seed[j] == sk: continue
				var cj := Vector2(nx + 0.5, ny + 0.5)
				if has[j] == 0 or cj.distance_squared_to(sk) < cj.distance_squared_to(seed[j]) - 0.01:
					has[j] = 1; seed[j] = sk; queue.append(j)
	var d := PackedFloat32Array(); d.resize(w * h)
	for k in d.size(): d[k] = Vector2((k % w) + 0.5, (k / w) + 0.5).distance_to(seed[k]) if has[k] != 0 else INF
	return d
