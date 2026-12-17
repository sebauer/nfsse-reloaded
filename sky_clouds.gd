## Clouds above the horizon picture (Reloaded only; docs/GRAPHICS.md "Clouds above the horizon picture",
## docs/LIGHTING.md 2.10; on by default, panel "Clouds" in "Scenery & rendering", --clouds / --noclouds,
## --cloudcover=<k>, --clouddrift=<k>).
##
## The game paints its sky into the horizon picture and fills everything above the picture's top row with one flat
## colour (main.gd HORIZON_SHADER). Reloaded keeps the picture as it is and draws an animated cloud layer into that
## fill, up to the zenith:
##   - a flat cloud plane above the camera (direction d -> d.xz / (d.y + CURVE): the plane bends down towards the
##     horizon, so the clouds get smaller and flatter there, as over a curved earth), in world space: the same
##     clouds in the chase views, the cockpit, the mirror and the coat's sky, whatever the view's fov;
##   - density = a tiling noise (made at run time, no asset; three octaves of one texture, the finer two drifting a
##     little faster so the shapes change slowly) through a soft threshold for the cover;
##   - lit from the scene's sun: two samples of the density towards the sun in the plane (the light's way through
##     the cloud) mix between the shade and the lit colour, thick cores darker, a silver lining of the sun's colour
##     at thin edges looking towards the sun (Henyey-Greenstein forward scatter); under a low sun (evening, 5 ... 25°)
##     the clouds high above turn towards the shade colour, only those near the horizon glow;
##   - the colours are the picture's own (estimate): lit = the brightest cloud pixels of its sky rows, shade = the
##     middle of the upper rows' cloud pixels; the cover = how much of the upper rows is cloud; streaky skies (much
##     more change down the rows than along them) get the noise on rings around the zenith, stretched along them, so
##     the streaks run along the horizon in every heading. So by day the white cumulus of CL1, at evening the orange
##     and brown streaks of CL3 T, overcast grey on TR7.
##   - the seam: the layer fades in over FADE_BELOW_DEG below the picture's top edge (over the picture's own top
##     rows, which main.gd already fades into the fill colour, HORIZON_TOP_FADE_DEG) to FADE_ABOVE_DEG above it, so
##     the painted and the rendered clouds cross-fade instead of meeting at a line. The edge's elevation is the
##     shader's own (horizon_row / rows_per_tan of the view), so it follows the chase / cockpit mapping.
## Per scene, LIGHT_SCENE "clouds" (scene_light.gd; a variant inherits the track's entry unless it lists its own):
## a number = the cover (0 = no clouds), or a Dictionary with any of "cover" (0 ... 1, replaces the estimate),
## "cover_k" (× the estimate), "stretch" (> 1: streaks along the horizon, stratus), "scale", "soft", "silver", "opacity",
## "lit" / "shade" (sRGB Colors, replace the picture's). Without an entry: the estimate.
## Everything is in global shader uniforms (project.godot [shader_globals], sky_cloud_*), so the sky, the coat
## (car_mesh.gd coat_sky: GLSL_LITE, no light samples) and anything else read the same layer without copying.
## The drift (sky_cloud_shift) is a global too, set every frame from the frame time (main.gd _process -> step):
## frame-rate independent, and it does not mark the sky material changed.
class_name SkyClouds
extends RefCounted

const CURVE := 0.12             # d.y offset of the plane mapping: how far the plane bends down to the horizon
const SCALE := 0.42             # plane units per unit of d.xz / (d.y + CURVE): the cloud size (texture repeat = 1)
const SOFT := 0.17              # width of the density's soft threshold (in noise units, the noise sum 0 ... 1)
const OPACITY := 0.92           # the densest cloud's alpha over the fill colour
const FADE_BELOW_DEG := 6.0     # the layer fades in from this many degrees below the picture's top edge ...
const FADE_ABOVE_DEG := 3.0     # ... to full this many degrees above it
const SILVER := 0.55            # strength of the silver lining (× the sun's colour × the lit colour's luminance)
const COVER_MAX := 0.85         # the estimate's cap (a fully painted sky: overcast, but some gaps)
const COVER_MIN := 0.12         # below this estimate the sky counts as clear: a few small clouds (COVER_CLEAR)
const COVER_CLEAR := 0.12
const STRETCH_FROM := 2.0      # estimate: streak ratio (rows' luminance steps down / across) where the stretch starts
const STRETCH_MAX := 3.5        # ... and the most it stretches the noise along the horizon (rings, GLSL_COMMON)
const RING_R := 1.87            # streaky skies: d.xz / (d.y + CURVE) at 22° elevation, where the ring's stretch is right
const RING_K := 3.0             # ... the rings' radial frequency (noise periods per plane unit; GLSL_COMMON holds both)
const CLOUD_DIST := 0.12        # a picture pixel is "cloud" when it is this far (RGB, 0 ... 1) from the fill colour
const WIND := Vector2(1.0, 0.25)  # drift direction in the plane (world x, z), normalised in step()
const DRIFT := 0.0045           # plane units per second at drift 1 (about 0.3 ... 0.5° per second at the zenith)
const COVER_K_MAX := 2.0        # panel "Cloud cover" range 0 ... COVER_K_MAX
const DRIFT_K_MAX := 10.0       # panel "Cloud drift" range 0 ... DRIFT_K_MAX

## GLSL for the sky shader (main.gd HORIZON_SHADER): sky_clouds(d, tan_top) -> rgb (linear) and alpha over the sky's
## colour in direction d (world, y up); tan_top = tan of the picture's top edge elevation (horizon_row / rows_per_tan).
const GLSL_COMMON := """
global uniform sampler2D sky_cloud_tex : filter_linear_mipmap, repeat_enable;
global uniform vec2 sky_cloud_shift;   // the wind's offset in the plane (SkyClouds.step)
global uniform vec4 sky_cloud_a;       // amount (0 = off), threshold, softness, scale
global uniform vec4 sky_cloud_b;       // fade below / above the picture's top edge (deg), stretch, opacity
global uniform vec3 sky_cloud_lit;     // lit colour (linear)
global uniform vec3 sky_cloud_shade;   // shade colour (linear)
global uniform vec4 sky_cloud_sun;     // direction towards the sun, silver lining strength
global uniform vec3 sky_cloud_sun_col; // the silver lining's colour (linear)
// the cloud plane's point in direction d (0.12 = CURVE)
vec2 sky_cloud_p(vec3 d) {
	return d.xz / (max(d.y, 0.0) + 0.12) * sky_cloud_a.w;
}
// the noise coordinates q of plane point p, and their screen derivatives from those of p (dpx, dpy). Stretch 1: the
// plane itself. Stretch > 1 (streaky skies): rings around the zenith (q = sectors, radius × RING_K), stretched along
// the ring, so the streaks run along the horizon in every heading like the painted ones; a whole number of sectors
// keeps the ring seamless, the explicit derivatives keep the mip level steady across the sector seam.
void sky_cloud_q(vec2 p, vec2 dpx, vec2 dpy, out vec2 q, out vec2 dqx, out vec2 dqy) {
	float s = sky_cloud_b.z;
	if (s <= 1.01) { q = p; dqx = dpx; dqy = dpy; return; }
	float r = max(length(p), 1e-4);
	float n = max(1.0, floor(TAU * 1.87 * sky_cloud_a.w * 3.0 / s + 0.5));   // TAU × RING_R × scale × RING_K / stretch
	vec2 gt = vec2(p.y, -p.x) / (r * r) * (n / TAU);
	vec2 gr = p / r * 3.0;   // RING_K
	q = vec2(atan(p.x, p.y) / TAU * n, r * 3.0);
	dqx = vec2(dot(gt, dpx), dot(gr, dpx));
	dqy = vec2(dot(gt, dpy), dot(gr, dpy));
}
float sky_cloud_noise(vec2 q, vec2 dx, vec2 dy) {
	return textureGrad(sky_cloud_tex, q + sky_cloud_shift, dx, dy).r * 0.64
		+ textureGrad(sky_cloud_tex, q * 2.31 + vec2(0.31, 0.57) + sky_cloud_shift * 1.5, dx * 2.31, dy * 2.31).r * 0.25
		+ textureGrad(sky_cloud_tex, q * 5.93 + vec2(0.73, 0.19) + sky_cloud_shift * 2.2, dx * 5.93, dy * 5.93).r * 0.11;
}
// the density at plane point p (p's screen derivatives dpx, dpy)
float sky_cloud_density(vec2 p, vec2 dpx, vec2 dpy) {
	vec2 q, dqx, dqy;
	sky_cloud_q(p, dpx, dpy, q, dqx, dqy);
	return smoothstep(sky_cloud_a.y, sky_cloud_a.y + sky_cloud_a.z, sky_cloud_noise(q, dqx, dqy));
}
float sky_cloud_band(vec3 d, float tan_top) {
	float el = degrees(atan(d.y, max(length(d.xz), 1e-5)));
	float top = degrees(atan(tan_top));
	return smoothstep(top - sky_cloud_b.x, top + sky_cloud_b.y, el);
}
"""

const GLSL := GLSL_COMMON + """
vec4 sky_clouds(vec3 d, float tan_top) {
	if (sky_cloud_a.x <= 0.0) return vec4(0.0);
	vec2 p = sky_cloud_p(d);
	vec2 dpx = dFdx(p), dpy = dFdy(p);
	float dens = sky_cloud_density(p, dpx, dpy);
	// the light's way through the cloud: the density at two points towards the sun in the plane
	vec2 sd = sky_cloud_sun.xz;
	sd = length(sd) > 1e-4 ? normalize(sd) : vec2(0.0);
	float o1 = sky_cloud_density(p + sd * 0.035, dpx, dpy);
	float o2 = sky_cloud_density(p + sd * 0.08, dpx, dpy);
	float light = exp(-(o1 * 0.75 + o2 * 0.45));
	vec3 col = mix(sky_cloud_shade, sky_cloud_lit, light);
	col *= 1.0 - 0.22 * smoothstep(0.55, 1.0, dens) * (1.0 - light);    // thick cores (the bases) darker
	// silver lining: forward scattering towards the sun (Henyey-Greenstein g = 0.6, 1 straight at the sun) at thin edges
	float mu = dot(d, normalize(sky_cloud_sun.xyz + vec3(0.0, 1e-5, 0.0)));
	float hg = 0.1 * 0.64 / pow(1.36 - 1.2 * mu, 1.5);
	col += sky_cloud_sun_col * sky_cloud_sun.w * hg * 4.0 * dens * (1.0 - dens);
	// a low sun (evening) lights the clouds near the horizon; higher up they turn to the shade colour
	float low = 1.0 - smoothstep(0.09, 0.42, sky_cloud_sun.y);      // sun elevation 5 ... 25°
	float el = degrees(atan(d.y, max(length(d.xz), 1e-5)));
	col = mix(col, sky_cloud_shade * 0.85, low * 0.6 * smoothstep(degrees(atan(tan_top)) + 5.0, 70.0, el));
	float a = dens * sky_cloud_b.w * sky_cloud_a.x * sky_cloud_band(d, tan_top) * step(0.0, d.y);
	return vec4(col, a);
}
"""

## The cheap variant for reflections (car_mesh.gd coat_sky): density only, a fixed mix of the two colours.
const GLSL_LITE := GLSL_COMMON + """
vec4 sky_clouds_lite(vec3 d, float tan_top) {
	if (sky_cloud_a.x <= 0.0) return vec4(0.0);
	vec2 p = sky_cloud_p(d);
	float dens = sky_cloud_density(p, dFdx(p), dFdy(p));
	vec3 col = mix(sky_cloud_shade, sky_cloud_lit, 0.65 - 0.3 * dens);
	return vec4(col, dens * sky_cloud_b.w * sky_cloud_a.x * sky_cloud_band(d, tan_top) * step(0.0, d.y));
}
"""

var enabled := true             # "Clouds" (--clouds / --noclouds)
var cover_k := 1.0              # "Cloud cover" × the scene's cover (--cloudcover=<k>)
var drift_k := 1.0              # "Cloud drift" × DRIFT (--clouddrift=<k>, 0 = still)
var shift := Vector2.ZERO
## the current picture's estimate (set_picture): cover 0 ... 1, lit / shade (sRGB); {} = no picture (no clouds)
var pic := {}
## the values in use (apply): cover after the scene and the panel, for the label
var cover_now := 0.0

static var _tex: ImageTexture
static var _sums := PackedFloat32Array()     # sorted noise sums of the density (threshold for a cover)

func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--noclouds": enabled = false
		if a == "--clouds": enabled = true
		if a.begins_with("--cloudcover="): cover_k = clampf(float(a.substr(13)), 0.0, COVER_K_MAX)
		if a.begins_with("--clouddrift="): drift_k = clampf(float(a.substr(13)), 0.0, DRIFT_K_MAX)

## The tiling noise of the layer (made here once, no asset): fractal simplex, its values spread evenly over 0 ... 1
## (rank-equalised) so the cover maps to a threshold predictably.
static func noise_texture() -> ImageTexture:
	if _tex != null: return _tex
	var fn := FastNoiseLite.new(); fn.seed = 1995; fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fn.frequency = 0.012; fn.fractal_type = FastNoiseLite.FRACTAL_FBM; fn.fractal_octaves = 4
	fn.fractal_gain = 0.5
	const N := 256
	var img := fn.get_seamless_image(N, N)
	img.convert(Image.FORMAT_L8)
	var data := img.get_data()
	var hist := PackedInt32Array(); hist.resize(256)
	for v in data: hist[v] += 1
	var lut := PackedByteArray(); lut.resize(256)
	var acc := 0
	for v in 256:      # each value to the middle of its rank range
		lut[v] = clampi(int((acc + hist[v] * 0.5) / data.size() * 255.0 + 0.5), 0, 255); acc += hist[v]
	for i in data.size(): data[i] = lut[data[i]]
	img = Image.create_from_data(N, N, false, Image.FORMAT_L8, data)
	# the density's noise sum (GLSL_COMMON sky_cloud_noise) at random points: its distribution for the threshold
	var rng := RandomNumberGenerator.new(); rng.seed = 7
	var s := PackedFloat32Array(); s.resize(8192)
	for i in s.size():
		var p := Vector2(rng.randf(), rng.randf())
		s[i] = _px(img, p) * 0.64 + _px(img, p * 2.31 + Vector2(0.31, 0.57)) * 0.25 + _px(img, p * 5.93 + Vector2(0.73, 0.19)) * 0.11
	s.sort()
	_sums = s
	img.generate_mipmaps()
	_tex = ImageTexture.create_from_image(img)
	return _tex

static func _px(img: Image, p: Vector2) -> float:
	var w := img.get_width()
	return img.get_pixel(posmod(int(p.x * w), w), posmod(int(p.y * w), w)).r

## The threshold of the noise sum that leaves `cover` (0 ... 1) of the sky above it (the soft edge's middle).
static func threshold(cover: float, soft := SOFT) -> float:
	noise_texture()
	var i := clampi(int((1.0 - clampf(cover, 0.0, 1.0)) * (_sums.size() - 1)), 0, _sums.size() - 1)
	return _sums[i] - soft * 0.5

## Estimates the cover and the colours of the picture's clouds (`row` = the picture's horizon row, `top` = the fill
## colour, the picture's first pixel). A pixel is cloud when it is more than CLOUD_DIST (RGB) from its row's median
## colour: a painted gradient (the clear CY skies) is no cloud, a white cumulus on blue is. Cover = the cloud share
## of the top half of the sky part (rows 0 ... row / 2, what continues upwards); lit = the brightest tenth of the
## cloud pixels of the whole sky part (rows 0 ... 0.85 row), shade = the 30 ... 60 % of the upper half's.
static func estimate(img: Image, top: Color, row: float) -> Dictionary:
	var w := img.get_width(); var h := img.get_height()
	var rows_c := clampi(int(minf(row, h) * 0.5), 3, h)
	var rows_l := clampi(int(minf(row, h) * 0.85), rows_c, h)
	var upper: Array = []     # [luminance, Color] of the cloud pixels, rows 0 ... rows_c
	var all: Array = []       # ... rows 0 ... rows_l
	var n := 0
	var gx := 0.0; var gy := 0.0     # mean luminance steps across and down the sky part (the streaks)
	var prev: Array = []
	for y in rows_l:
		var line: Array = []
		for x in range(0, w, 2):
			var c := img.get_pixel(x, y)
			line.append([0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b, c])
		for i in range(1, line.size()): gx += absf(line[i][0] - line[i - 1][0])
		if not prev.is_empty():
			for i in line.size(): gy += absf(line[i][0] - prev[i][0])
		prev = line
		var by_l := line.duplicate()
		by_l.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		var med: Color = by_l[by_l.size() / 2][1]
		for e: Array in line:
			var c: Color = e[1]
			var cloud := Vector3(c.r - med.r, c.g - med.g, c.b - med.b).length() > CLOUD_DIST
			if y < rows_c:
				n += 1
				if cloud: upper.append(e)
			if cloud: all.append(e)
	var cover := float(upper.size()) / maxf(n, 1)
	var lit: Color; var shade: Color
	if upper.size() < 20 or all.size() < 20:      # a clear sky: light clouds of the sky's own tint
		lit = top.lerp(Color(1, 1, 1), 0.8); shade = top.lerp(Color(0.62, 0.64, 0.68), 0.65)
	else:
		var by := func(a: Array, b: Array) -> bool: return a[0] < b[0]
		all.sort_custom(by); upper.sort_custom(by)
		lit = _mean(all, int(all.size() * 0.9), all.size()).lerp(_mean(upper, int(upper.size() * 0.9), upper.size()), 0.5)
		shade = _mean(upper, int(upper.size() * 0.3), int(upper.size() * 0.6))
	# streaks: much more change down the rows than along them (the evening skies of CL1 T, CL3 T: gy / gx about 5;
	# CL3 3.2; day cumulus and gradients 0.8 ... 2.3) -> the noise stretched along the horizon up to STRETCH_MAX
	var ratio := gy / maxf(gx, 1e-6)
	var stretch := clampf(ratio - STRETCH_FROM + 1.0, 1.0, STRETCH_MAX)
	return {"cover": cover, "lit": lit, "shade": shade, "stretch": stretch, "streaks": ratio}

static func _mean(a: Array, from: int, to: int) -> Color:
	var s := Vector3.ZERO
	for i in range(from, to):
		var c: Color = a[i][1]; s += Vector3(c.r, c.g, c.b)
	s /= maxf(to - from, 1)
	return Color(s.x, s.y, s.z)

## A new horizon picture (main.gd _set_horizon); `img` null = no picture (procedural sky: no clouds).
func set_picture(img: Image, top: Color, row: float) -> void:
	pic = {} if img == null else estimate(img, top, row)

## The layer's globals for scene `ls` (SceneLight.light_scene of the track and variant) and the sun `sun`; after
## set_picture, when the sun moves (SceneLight.coat_sun_changed) and on a panel change.
func apply(ls: Dictionary, sun: DirectionalLight3D) -> void:
	noise_texture()
	var cfg: Variant = ls.get("clouds", {})
	var d: Dictionary = cfg if cfg is Dictionary else {"cover": float(cfg)}
	var cover := 0.0
	if not pic.is_empty():
		var est: float = pic.cover
		est = COVER_CLEAR if est < COVER_MIN else minf(est, COVER_MAX)
		cover = float(d.get("cover", est * float(d.get("cover_k", 1.0))))
	cover_now = clampf(cover * cover_k, 0.0, 1.0) if enabled else 0.0
	var amount := 1.0 if cover_now > 0.0 and not pic.is_empty() else 0.0
	var lit: Color = d.get("lit", pic.get("lit", Color.WHITE))
	var shade: Color = d.get("shade", pic.get("shade", Color.GRAY))
	var scale := float(d.get("scale", SCALE))
	RenderingServer.global_shader_parameter_set("sky_cloud_tex", noise_texture())
	var soft := float(d.get("soft", SOFT))
	RenderingServer.global_shader_parameter_set("sky_cloud_a", Vector4(amount, threshold(cover_now, soft), soft, scale))
	RenderingServer.global_shader_parameter_set("sky_cloud_b", Vector4(FADE_BELOW_DEG, FADE_ABOVE_DEG,
			float(d.get("stretch", pic.get("stretch", 1.0))), float(d.get("opacity", OPACITY))))
	var ll := lit.srgb_to_linear(); var sl := shade.srgb_to_linear()
	RenderingServer.global_shader_parameter_set("sky_cloud_lit", Vector3(ll.r, ll.g, ll.b))
	RenderingServer.global_shader_parameter_set("sky_cloud_shade", Vector3(sl.r, sl.g, sl.b))
	var sdir := sun.global_transform.basis.z.normalized() if sun != null else Vector3(0, 1, 0)
	RenderingServer.global_shader_parameter_set("sky_cloud_sun", Vector4(sdir.x, sdir.y, sdir.z, float(d.get("silver", SILVER))))
	var sc := (sun.light_color if sun != null else Color.WHITE).srgb_to_linear()
	var lum := 0.2126 * ll.r + 0.7152 * ll.g + 0.0722 * ll.b
	RenderingServer.global_shader_parameter_set("sky_cloud_sun_col", Vector3(sc.r, sc.g, sc.b) * lum)

## The wind: every drawn frame (main.gd _process), `dt` = the frame time.
func step(dt: float) -> void:
	if drift_k <= 0.0 or cover_now <= 0.0: return
	shift += WIND.normalized() * DRIFT * drift_k * dt
	shift = Vector2(fposmod(shift.x, 10.0), fposmod(shift.y, 10.0))   # small floats; 10, 15, 22 repeats: no jump
	RenderingServer.global_shader_parameter_set("sky_cloud_shift", shift)
