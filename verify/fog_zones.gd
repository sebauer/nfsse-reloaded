extends SceneTree
# Zone fog (scene_light.gd LIGHT_SCENE "fog_zones", fog_zone_weight, zone_haze, apply_haze, set_fog_pos):
#   Godot --headless --path . -s res://verify/fog_zones.gd
#     1. every LIGHT_SCENE track and variant without "fog_zones" (and the test ground): the environment's fog density
#        and colour at any place on the road are exactly the old ones (track haze × "Haze", haze_color or the
#        horizon colour), also with "Haze" 0.5 / 0 (0 = fog off).
#     2. every track with "fog_zones": the density along the whole road in steps of 0.01 segment never jumps (at most
#        the smoothstep's steepest slope allows, plus a margin), also over the wrap of a closed road; it stays within
#        the track's haze and the zones' values; "Haze" 0 turns the fog off everywhere.
#     3. TR3 (the tuned zones): the values in the cores of the valley and the heights zones and on the climb between;
#        the descent 760-870 (left-hand hairpin from 794, town sign 837, forest 859) only thickens, 0.003 ... 0.004
#        at the hairpin's start.
#     3b. CL3 / CL3 T: the haze default outside the zones, the redwood forest's mist 428-635, the sea mist from 1075
#        and the denser core at the lighthouse; CL3's zone light (section 5) only in the forest.
#     3c. AL2 / AL22 and their T (2312 nodes, open): no fog outside the lake zone (exactly 0 before 500 and after 1140),
#        the zone's density and colour from the crest before the lake over the lake and the bridge (590-1100), rising
#        all the way up from the forest hollow (500-590), AL22 the same as AL2 at every 0.01
#        segment; AL1, AL3, CY1, TR2 have no zones. "No fog" = haze 0 on T, the new day light's thin 0.0005 (AL1 0.0004) on the standard.
#     3d. CL1 / CL1 T (1920 nodes, open): exactly the haze default 0.0006 before 125 and after 615, the promenade's
#        sea mist 225-565 (day 0.0012, T 0.004), rising all the way over the beach road 125-225; CL1 T in its haze_color.
#     4. volumetric fog (LIGHT_SCENE "vol_fog", vol_density, apply_vol_settings): every entry without it leaves
#        volumetric_fog_enabled false and no mirror copy (mirror_open_env null); with it the density follows the named
#        zone's weight continuously (0.01-segment steps), is 0 on TR3's heights and full in the forest, the mirror
#        copy has no volumetric fog, and "Volumetric fog" 0 turns it off.
#     6. horizon fog (LIGHT_SCENE "horizon_fog"): entries without it never set the sky's fog_amount above 0 (the shader
#        skips the mix: bit-exact); with it the amount is continuous along the road, at its max in the dense zones,
#        0 where the zones add no mist and with "Haze" 0, and the sky's fog colour is the 3D fog's.
#     5. zone light (LIGHT_SCENE "zone_light", zone_light_factor): every entry without it keeps factor 1 and the unscaled
#        haze colour; with it the factor follows its range continuously within light ... 1, TR3's forest (860-928) is
#        darker (< 1), the ramp 928-950 lies between, its village, start, climb and heights are exactly 1 (the
#        village's mist stays 0.010), and ambient energy and haze colour follow it live; the short form {"zone": i}.
#     7. horizon haze ("horizon_haze"): the painted ground band's amount is 1 - exp(-track haze x dist) on AL1, AL2, AL22 and
#        CY1 by day, the same along the whole road (AL2's lake zone does not add to it), and 0 on everything else, on
#        every T, with "Haze" 0 and with --olddaylight; the band's rows lie inside the picture, above its skyline row.
# Prints PASS / FAIL, exits 1 on a FAIL.
var fails := 0
var checks := 0

func _expect(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		fails += 1; print("FAIL ", msg)

## Node count and closed flag of track `t`'s road for the checks: CL3 1840 nodes, open; else 1024, closed on TR*
## (the other tracks' real counts do not matter where they have no zones).
func _road(t: String) -> Array:
	if t == "CL3": return [1840, false]
	if t == "AL2" or t == "AL22": return [2312, false]
	if t == "CL1": return [1920, false]
	return [1024, t.begins_with("TR")]

## The haze of AL1, AL2, AL22, AL3, CY1 and TR2: SceneLight.DAY_SCENE's thin one, none on T and with --olddaylight.
static func _thin(v: String, t := "") -> float:
	return (0.0004 if t == "AL1" else 0.0005) if v == "" and SceneLight.day_light else 0.0

func _initialize() -> void:
	var sl := SceneLight.new()
	sl.env = Environment.new()
	var keys: Array = [""]
	for k in SceneLight.LIGHT_SCENE: keys.append(k)
	for key in keys:
		var t: String = key.get_slice("/", 0); var v: String = key.get_slice("/", 1) if key.contains("/") else ""
		sl.track_name = t; sl.variant = v; sl.fog_s = NAN
		var ls := SceneLight.light_scene(t, v)
		var zones: Array = ls.get("fog_zones", []) if t != "" else []
		var th := float(ls.get("haze", SceneLight.HAZE_DEFAULT)) if t != "" else 0.0
		var col: Color = ls.get("haze_color", sl.haze_auto_color)
		var road := _road(t); var count: int = road[0]; var closed: bool = road[1]
		if zones.is_empty():
			for k: float in [1.0, 0.5, 0.0]:
				sl.haze_k = k; sl.apply_post()
				for s: float in [0.0, 17.3, 400.5, 1023.9]:
					sl.set_fog_pos(s, count, closed)
					var want: float = th * k
					var old := Environment.new(); old.fog_density = want; old.fog_light_color = col   # what the old apply_post stored
					_expect(sl.env.fog_density == old.fog_density and sl.env.fog_light_color == old.fog_light_color
						and sl.env.fog_enabled == (want > 0.0),
						"%s: no zones, k %.1f, s %.1f: density %f colour %s (want %f %s)" % [key, k, s, sl.env.fog_density,
						sl.env.fog_light_color, want, col])
			continue
		# a track with zones: continuity, range, "Haze" 0
		var lo := th; var hi := th; var max_slope := 0.0
		for zv in zones:
			var z: Dictionary = zv
			lo = minf(lo, float(z.haze)); hi = maxf(hi, float(z.haze))
			var f := float(z.get("fade", SceneLight.FOG_ZONE_FADE_DEFAULT))
			var fmin := minf(float(z.get("fade_in", f)), float(z.get("fade_out", f)))
			max_slope += 1.5 / maxf(fmin, 1e-3)           # smoothstep's steepest slope per segment, per zone
		var step := 0.01; var bound := (hi - lo) * max_slope * step * 1.05 + 1e-9
		var prev := NAN; var worst := 0.0; var out_of_range := 0
		var n := int(count / step)
		for i in n + 1:
			var s := i * step
			var d: float = SceneLight.zone_haze(zones, th, col, s, count, closed)[0]
			if d < lo - 1e-9 or d > hi + 1e-9: out_of_range += 1
			if not is_nan(prev): worst = maxf(worst, absf(d - prev))
			prev = d
		_expect(worst <= bound, "%s: density jumps by %.6f between neighbouring 0.01-segment steps (bound %.6f)" % [key, worst, bound])
		_expect(out_of_range == 0, "%s: %d samples outside %.4f ... %.4f" % [key, out_of_range, lo, hi])
		if closed:
			var a: float = SceneLight.zone_haze(zones, th, col, 0.0, count, closed)[0]
			var b: float = SceneLight.zone_haze(zones, th, col, float(count), count, closed)[0]
			_expect(a == b, "%s: density differs across the wrap (%f, %f)" % [key, a, b])
		sl.haze_k = 0.0; sl.apply_post()
		for s in [0.0, 150.0, 900.0]:
			sl.set_fog_pos(s, count, closed)
			_expect(not sl.env.fog_enabled and sl.env.fog_density == 0.0, "%s: Haze 0 at s %.0f leaves fog on" % [key, s])
		sl.haze_k = 1.0
		print("%s: zones, density %.4f ... %.4f, largest step %.7f per 0.01 segment" % [key, lo, hi, worst])
	# CL3's zones (1840 nodes, open): clear before the coast, sea mist from the descent's end, denser at the lighthouse
	for v in ["", "T"]:
		var ls := SceneLight.light_scene("CL3", v)
		var z: Array = ls.fog_zones; var cc := Color.WHITE
		var coast := 0.004 if v == "" else 0.0056; var core := 0.009 if v == "" else 0.0126; var forest := 0.0035 if v == "" else 0.0055
		for p in [[0.0, SceneLight.HAZE_DEFAULT], [250.0, SceneLight.HAZE_DEFAULT], [900.0, SceneLight.HAZE_DEFAULT],
				[999.0, SceneLight.HAZE_DEFAULT], [1075.0, coast], [1200.0, coast], [1382.0, core], [1300.0, core],
				[1600.0, coast], [1839.0, coast], [428.0, forest], [500.0, forest], [635.0, forest], [368.0, SceneLight.HAZE_DEFAULT],
				[685.0, SceneLight.HAZE_DEFAULT]]:
			var d: float = SceneLight.zone_haze(z, SceneLight.HAZE_DEFAULT, cc, p[0], 1840, false)[0]
			_expect(absf(d - p[1]) < 1e-9, "CL3%s at segment %.0f: density %f, want %f" % ["/" + v if v != "" else "", p[0], d, p[1]])
	# AL2 / AL22 (2312 nodes, open): lake mist 590-1100 (fades 500-590, 1100-1140), clear elsewhere; AL22 = AL2
	for v in ["", "T"]:
		var la := SceneLight.light_scene("AL2", v); var lb := SceneLight.light_scene("AL22", v)
		var nm: String = "AL2" + ("/" + v if v != "" else "")
		var za: Array = la.get("fog_zones", []); var zb: Array = lb.get("fog_zones", [])
		var h0 := _thin(v)
		_expect(za.size() == 1 and float(la.get("haze", -1.0)) == h0 and float(lb.get("haze", -1.0)) == h0, "%s: want one zone over haze %.4f" % [nm, h0])
		if za.is_empty(): continue
		var want := 0.0009 if v == "" else 0.0035
		var zc: Color = (za[0] as Dictionary).color; var cc := Color.WHITE
		for p in [[0.0, h0], [300.0, h0], [450.0, h0], [500.0, h0], [1140.0, h0], [1500.0, h0], [2132.0, h0], [2311.0, h0],
				[590.0, want], [600.0, want], [640.0, want], [724.0, want], [811.0, want], [900.0, want], [1020.0, want], [1100.0, want]]:
			var r: Array = SceneLight.zone_haze(za, h0, cc, p[0], 2312, false)
			_expect(absf(float(r[0]) - p[1]) < 1e-12, "%s at segment %.0f: density %f, want %f" % [nm, p[0], r[0], p[1]])
			if p[1] == want: _expect((r[1] as Color).is_equal_approx(zc), "%s at segment %.0f: colour %s, want the zone's %s" % [nm, p[0], r[1], zc])
		# the fade-in rises all the way from the forest hollow (500) up to the crest (590), never falls
		var d545: float = SceneLight.zone_haze(za, h0, cc, 545.0, 2312, false)[0]
		_expect(d545 > h0 and d545 < want, "%s: the fade-in at 545 %f is not between %f and %f" % [nm, d545, h0, want])
		var lastd := 0.0; var falls := 0
		for i in range(50000, 59001):
			var d: float = SceneLight.zone_haze(za, h0, cc, i * 0.01, 2312, false)[0]
			if d < lastd - 1e-12: falls += 1
			lastd = d
		_expect(falls == 0, "%s: the density falls %d times on the way up to the crest" % [nm, falls])
		var same := 0
		for i in 231201:
			var ra: Array = SceneLight.zone_haze(za, h0, cc, i * 0.01, 2312, false)
			var rb: Array = SceneLight.zone_haze(zb, h0, cc, i * 0.01, 2312, false)
			if ra[0] == rb[0] and ra[1] == rb[1]: same += 1
		_expect(same == 231201, "%s: AL22 differs from AL2 at %d samples" % [nm, 231201 - same])
		_expect(la.get("horizon_fog") == lb.get("horizon_fog"), "%s: AL22's horizon fog differs" % nm)
	# CL1 (1920 nodes, open): sea mist over the promenade 225-565 (fades 125-225, 565-615), the default haze elsewhere
	for v in ["", "T"]:
		var ls := SceneLight.light_scene("CL1", v)
		var nm: String = "CL1" + ("/" + v if v != "" else "")
		var z: Array = ls.get("fog_zones", [])
		_expect(z.size() == 1 and not ls.has("haze"), "%s: want one zone over the default haze" % nm)
		if z.is_empty(): continue
		var want := 0.0012 if v == "" else 0.004
		var th := SceneLight.HAZE_DEFAULT; var cc: Color = ls.get("haze_color", Color.WHITE)
		for p in [[0.0, th], [60.0, th], [125.0, th], [615.0, th], [700.0, th], [1200.0, th], [1919.0, th],
				[225.0, want], [237.0, want], [320.0, want], [400.0, want], [480.0, want], [562.0, want], [565.0, want]]:
			var r: Array = SceneLight.zone_haze(z, th, cc, p[0], 1920, false)
			_expect(absf(float(r[0]) - p[1]) < 1e-12, "%s at segment %.0f: density %f, want %f" % [nm, p[0], r[0], p[1]])
			_expect((r[1] as Color).is_equal_approx(cc), "%s at segment %.0f: colour %s, want %s" % [nm, p[0], r[1], cc])
		var d200: float = SceneLight.zone_haze(z, th, cc, 200.0, 1920, false)[0]
		_expect(d200 > th + 0.75 * (want - th) and d200 < want, "%s: at 200 (the hotels in view) %f, want most of %f" % [nm, d200, want])
		var lastd := 0.0; var falls := 0
		for i in range(12500, 22501):
			var d: float = SceneLight.zone_haze(z, th, cc, i * 0.01, 1920, false)[0]
			if d < lastd - 1e-12: falls += 1
			lastd = d
		_expect(falls == 0, "%s: the density falls %d times on the beach road 125-225" % [nm, falls])
	_expect(SceneLight.light_scene("CL1", "T").haze_color == Color(0.62, 0.42, 0.38), "CL1/T: haze_color changed")
	for t in ["AL1", "AL3", "CY1", "TR2"]:
		for v in ["", "T"]:
			var ls := SceneLight.light_scene(t, v)
			_expect(float(ls.get("haze", -1.0)) == _thin(v, t) and not ls.has("fog_zones") and not ls.has("horizon_fog"),
				"%s%s: want haze %.4f without zones" % [t, "/" + v if v != "" else "", _thin(v, t)])
	# TR3's zones (count 1024, closed): cores and the slope between
	var tr3: Array = SceneLight.light_scene("TR3").fog_zones
	var c := Color.WHITE
	for p in [[900.0, 0.010], [1010.0, 0.010], [5.0, 0.010], [150.0, 0.0018], [660.0, 0.0018], [770.0, 0.0018],
			[860.0, 0.010], [50.0, 0.004]]:
		var d: float = SceneLight.zone_haze(tr3, 0.004, c, p[0], 1024, true)[0]
		_expect(absf(d - p[1]) < 1e-9, "TR3 at segment %.0f: density %f, want %f" % [p[0], d, p[1]])
	# the descent from the heights into the forest only thickens (no clear -> medium -> dense steps back)
	var last := 0.0; var down := 0
	for i in range(76000, 87001):
		var d: float = SceneLight.zone_haze(tr3, 0.004, c, i * 0.01, 1024, true)[0]
		if d < last - 1e-12: down += 1
		last = d
	_expect(down == 0, "TR3 760-870: the density falls %d times on the way down" % down)
	# the mist is already noticeable where the left-hand hairpin starts (794) and grows over the whole bend
	var d794: float = SceneLight.zone_haze(tr3, 0.004, c, 794.0, 1024, true)[0]
	var d837: float = SceneLight.zone_haze(tr3, 0.004, c, 837.0, 1024, true)[0]
	_expect(d794 >= 0.003 and d794 <= 0.004, "TR3 at the hairpin's start 794: density %f, want 0.003 ... 0.004" % d794)
	_expect(d837 > d794 + 0.004, "TR3 at the town sign 837: density %f, not much above the bend's start %f" % [d837, d794])
	# volumetric fog
	for key in keys:
		var t: String = key.get_slice("/", 0); var v: String = key.get_slice("/", 1) if key.contains("/") else ""
		sl.track_name = t; sl.variant = v; sl.volfog_k = 1.0; sl.fog_s = NAN; sl.apply_post()
		var ls := SceneLight.light_scene(t, v)
		for s in [0.0, 150.0, 900.0]:
			sl.set_fog_pos(s, 1024, t.begins_with("TR"))
			if not ls.has("vol_fog") or t == "":
				_expect(not sl.env.volumetric_fog_enabled and sl.mirror_open_env == null,
					"%s: no vol_fog, but volumetric fog %s / mirror copy %s at s %.0f" % [key, sl.env.volumetric_fog_enabled, sl.mirror_open_env, s])
		if not ls.has("vol_fog") or t == "": continue
		var prev := NAN; var worst := 0.0
		for i in 102401:
			var d := SceneLight.vol_density(ls, i * 0.01, 1024, true)
			if not is_nan(prev): worst = maxf(worst, absf(d - prev))
			prev = d
		var vd := float(ls.vol_fog.density)
		_expect(worst <= vd * 1.5 / 25.0 * 0.01 * 1.05, "%s: volumetric density jumps by %f per 0.01 segment" % [key, worst])
		_expect(SceneLight.vol_density(ls, 150.0, 1024, true) == 0.0 and absf(SceneLight.vol_density(ls, 900.0, 1024, true) - vd) < 1e-12,
			"%s: volumetric density not 0 on the heights / full in the forest" % key)
		sl.set_fog_pos(900.0, 1024, true)
		_expect(sl.env.volumetric_fog_enabled and absf(sl.env.volumetric_fog_density - vd) < 1e-6 and sl.mirror_open_env != null
			and not sl.mirror_open_env.volumetric_fog_enabled, "%s: forest: volumetric fog not on, or on in the mirror copy" % key)
		sl.volfog_k = 0.0; sl.apply_post()
		_expect(not sl.env.volumetric_fog_enabled, "%s: Volumetric fog 0 leaves it on" % key)
		sl.volfog_k = 1.0
		print("%s: volumetric fog, density %.4f, largest step %.7f per 0.01 segment" % [key, vd, worst])
	# zone light (LIGHT_SCENE "zone_light", zone_light_factor, apply_haze -> apply_light_energy)
	for key in keys:
		var t: String = key.get_slice("/", 0); var v: String = key.get_slice("/", 1) if key.contains("/") else ""
		sl.track_name = t; sl.variant = v; sl.fog_s = NAN; sl.haze_k = 1.0; sl.apply_post()
		var ls := SceneLight.light_scene(t, v)
		var th := float(ls.get("haze", SceneLight.HAZE_DEFAULT)) if t != "" else 0.0
		var col: Color = ls.get("haze_color", sl.haze_auto_color)
		var zones: Array = ls.get("fog_zones", []) if t != "" else []
		var road := _road(t); var cnt: int = road[0]; var cl: bool = road[1]
		sl.ambient_base = 0.5; sl.tunnel_dark = 0.0; sl.light_zone_now = 1.0
		if not ls.has("zone_light") or t == "":
			for s: float in [0.0, 150.0, 830.0, 900.0, 1023.9]:
				sl.set_fog_pos(s, cnt, cl)
				var want_col: Color = col if zones.is_empty() else SceneLight.zone_haze(zones, th, col, s, cnt, cl)[1]
				_expect(SceneLight.zone_light_factor(ls, s, cnt, cl) == 1.0 and sl.light_zone_now == 1.0
					and sl.env.fog_light_color == want_col, "%s: no zone_light, but factor %f / colour %s at s %.0f" % [key, sl.light_zone_now, sl.env.fog_light_color, s])
			continue
		var f := float(ls.zone_light.light)
		var prev := NAN; var worst := 0.0; var out := 0
		for i in cnt * 100 + 1:
			var z := SceneLight.zone_light_factor(ls, i * 0.01, cnt, cl)
			if z < minf(f, 1.0) - 1e-9 or z > maxf(f, 1.0) + 1e-9: out += 1
			if not is_nan(prev): worst = maxf(worst, absf(z - prev))
			prev = z
		_expect(worst <= absf(1.0 - f) * 1.5 / 20.0 * 0.01 * 1.05, "%s: zone light jumps by %f per 0.01 segment" % [key, worst])
		_expect(out == 0, "%s: zone light outside %f ... 1 at %d samples" % [key, f, out])
		if t == "TR3":
			_expect(f < 1.0, "%s: zone light %f does not darken the forest" % [key, f])
			for s: float in [860.0, 900.0, 920.0, 928.0]:
				_expect(absf(SceneLight.zone_light_factor(ls, s, cnt, cl) - f) < 1e-9, "%s: zone light not full in the forest at %.0f" % [key, s])
			for s: float in [950.0, 960.0, 980.0, 990.0, 1010.0, 5.0, 60.0, 150.0, 400.0, 660.0, 760.0]:
				_expect(SceneLight.zone_light_factor(ls, s, cnt, cl) == 1.0, "%s: zone light not 1 in the village / on the heights at %.0f" % [key, s])
			var z960 := SceneLight.zone_light_factor(ls, 940.0, cnt, cl)
			_expect(z960 > f and z960 < 1.0, "%s: zone light at 940 %f, want between %f and 1 (ramp forest -> village)" % [key, z960, f])
			_expect(absf(SceneLight.zone_haze(zones, th, col, 990.0, cnt, cl)[0] - 0.010) < 1e-9, "%s: the village's mist changed" % key)
		var pts: Array = [900.0, 400.0, 990.0] if t == "TR3" else [500.0, 1000.0, 700.0]   # dark, clear before, clear after
		if t == "CL3":
			_expect(f < 1.0, "%s: zone light %f does not darken the forest" % [key, f])
			for s: float in [430.0, 500.0, 610.0]:
				_expect(absf(SceneLight.zone_light_factor(ls, s, cnt, cl) - f) < 1e-9, "%s: zone light not full in the forest at %.0f" % [key, s])
			for s: float in [0.0, 250.0, 390.0, 630.0, 700.0, 1050.0, 1382.0, 1839.0]:
				_expect(SceneLight.zone_light_factor(ls, s, cnt, cl) == 1.0, "%s: zone light not 1 outside the forest at %.0f" % [key, s])
		sl.set_fog_pos(pts[0], cnt, cl)
		var zc: Color = SceneLight.zone_haze(zones, th, col, pts[0], cnt, cl)[1]
		_expect(absf(sl.env.ambient_light_energy - 0.5 * f) < 1e-6 and sl.env.fog_light_color.is_equal_approx(Color(zc.r * f, zc.g * f, zc.b * f, zc.a)),
			"%s: forest: ambient %f (want %f), fog colour %s" % [key, sl.env.ambient_light_energy, 0.5 * f, sl.env.fog_light_color])
		sl.set_fog_pos(pts[1], cnt, cl)
		_expect(sl.env.ambient_light_energy == 0.5 and sl.env.fog_light_color == SceneLight.zone_haze(zones, th, col, pts[1], cnt, cl)[1],
			"%s: heights: ambient %f / fog colour not back to the unscaled values" % [key, sl.env.ambient_light_energy])
		sl.set_fog_pos(pts[2], cnt, cl)
		_expect(sl.env.ambient_light_energy == 0.5 and sl.env.fog_light_color == SceneLight.zone_haze(zones, th, col, pts[2], cnt, cl)[1],
			"%s: village: ambient %f / fog colour not back to the unscaled values" % [key, sl.env.ambient_light_energy])
		print("%s: zone light %.2f, largest step %.7f per 0.01 segment" % [key, f, worst])
	# the short form {"zone": i, "light": f} takes the range of fog_zones[i]
	var ref := {"fog_zones": SceneLight.light_scene("TR3").fog_zones, "zone_light": {"zone": 1, "light": 0.5}}
	_expect(SceneLight.zone_light_factor(ref, 990.0, 1024, true) == 0.5 and SceneLight.zone_light_factor(ref, 400.0, 1024, true) == 1.0
		and SceneLight.zone_light_factor({"zone_light": {"zone": 3, "light": 0.5}}, 990.0, 1024, true) == 1.0,
		"zone_light {zone: i}: range of the fog zone not used / bad index not ignored")
	# horizon fog (LIGHT_SCENE "horizon_fog", horizon_fog_amount, apply_horizon_fog -> the sky shader's uniforms)
	var sky := Sky.new(); var hm := ShaderMaterial.new(); hm.shader = Shader.new()
	hm.shader.code = load("res://src/main.gd").HORIZON_SHADER; sky.sky_material = hm; sl.env.sky = sky
	for key in keys:
		var t: String = key.get_slice("/", 0); var v: String = key.get_slice("/", 1) if key.contains("/") else ""
		sl.track_name = t; sl.variant = v; sl.fog_s = NAN; sl.haze_k = 1.0; sl.apply_post()
		var ls := SceneLight.light_scene(t, v)
		var road := _road(t); var cnt: int = road[0]; var cl: bool = road[1]
		var th := float(ls.get("haze", SceneLight.HAZE_DEFAULT)) if t != "" else 0.0
		var zones: Array = ls.get("fog_zones", []) if t != "" else []
		if not ls.has("horizon_fog") or t == "":
			for s: float in [0.0, 150.0, 500.0, 900.0, 1350.0]:
				sl.set_fog_pos(s, cnt, cl)
				var fa: Variant = hm.get_shader_parameter("fog_amount")
				_expect(fa == null or float(fa) == 0.0, "%s: no horizon_fog, but the sky's fog_amount is %s at s %.0f" % [key, fa, s])
			continue
		var hf: Dictionary = ls.horizon_fog; var mx := float(hf.max)
		var prev := NAN; var worst := 0.0
		for i in cnt * 100 + 1:
			var d: float = th if zones.is_empty() else SceneLight.zone_haze(zones, th, Color.WHITE, i * 0.01, cnt, cl)[0]
			var a := SceneLight.horizon_fog_amount(ls, d, th)
			if not is_nan(prev): worst = maxf(worst, absf(a - prev))
			prev = a
		_expect(worst <= 0.01, "%s: horizon fog amount jumps by %f per 0.01 segment" % [key, worst])
		var pts: Dictionary = {"TR3": [[900.0, true], [990.0, true], [50.0, false], [400.0, false]],
			"CL3": [[1350.0, true], [1200.0, true], [200.0, false], [900.0, false]],
			"AL2": [[900.0, true], [724.0, true], [300.0, false], [1500.0, false]],
			"AL22": [[900.0, true], [724.0, true], [300.0, false], [1500.0, false]],
			"CL1": [[400.0, true], [250.0, true], [60.0, false], [700.0, false]]}
		for p: Array in pts.get(t, []):
			sl.set_fog_pos(p[0], cnt, cl)
			var fa := float(hm.get_shader_parameter("fog_amount"))
			# full amount in the dense zones: the max, or below it where the zone is thin (AL2 0.0009 over its thin haze: 0.63; T 0.85)
			var dz: float = SceneLight.zone_haze(zones, th, Color.WHITE, p[0], cnt, cl)[0]
			var full := minf(mx, 1.0 - exp(-(dz - th) * float(hf.dist)))
			if p[1]: _expect(absf(fa - full) < 1e-6 and fa > 0.3, "%s: horizon fog %f at %.0f, want %f (max %f)" % [key, fa, p[0], full, mx])
			else: _expect(fa == 0.0, "%s: horizon fog %f at %.0f, want 0 (no zone mist)" % [key, fa, p[0]])
			if p[1] and t.begins_with("AL2"):   # the tuned values: day 0.63, T 0.85 (the max)
				_expect(absf(fa - (0.85 if v == "T" else 0.628)) < 0.005, "%s: horizon fog %f at %.0f, want 0.63 / T 0.85" % [key, fa, p[0]])
			if p[1] and t == "CL1":   # day 0.59 (0.0012 over the haze 0.0006 at 1500 m), T 0.85 (the max)
				_expect(absf(fa - (0.85 if v == "T" else 0.593)) < 0.005, "%s: horizon fog %f at %.0f, want 0.59 / T 0.85" % [key, fa, p[0]])
		sl.set_fog_pos(pts[t][0][0], cnt, cl)
		var hc: Color = hm.get_shader_parameter("fog_color")
		_expect(absf(hc.r - sl.env.fog_light_color.r) < 0.003 and absf(hc.b - sl.env.fog_light_color.b) < 0.003,
			"%s: horizon fog colour %s, the 3D fog's %s" % [key, hc, sl.env.fog_light_color])
		sl.haze_k = 0.0; sl.apply_post()
		_expect(float(hm.get_shader_parameter("fog_amount")) == 0.0, "%s: Haze 0 leaves horizon fog" % key)
		sl.haze_k = 1.0; sl.apply_post()
		print("%s: horizon fog max %.2f, largest step %.4f per 0.01 segment" % [key, mx, worst])
	# horizon haze (DAY_SCENE "horizon_haze", horizon_haze_amount, apply_horizon_fog -> haze_amount, haze_rows)
	var day_was := SceneLight.day_light
	for on: bool in [true, false]:
		SceneLight.day_light = on
		for key in keys:
			var t: String = key.get_slice("/", 0); var v: String = key.get_slice("/", 1) if key.contains("/") else ""
			sl.track_name = t; sl.variant = v; sl.fog_s = NAN; sl.haze_k = 1.0; sl.apply_post()
			var ls := SceneLight.light_scene(t, v); var road := _road(t)
			var has: bool = on and v == "" and t in ["AL1", "AL2", "AL22", "CY1"]
			_expect(ls.has("horizon_haze") == has, "%s: horizon_haze %s, want %s (day light %s)" % [key, ls.has("horizon_haze"), has, on])
			var want := 1.0 - exp(-float(ls.get("haze", 0.0)) * float(ls.horizon_haze.dist)) if has else 0.0
			for s: float in [0.0, 545.0, 900.0]:
				sl.set_fog_pos(s, road[0], road[1])
				_expect(absf(float(hm.get_shader_parameter("haze_amount")) - want) < 1e-6, "%s: horizon haze %f at %.0f, want %f" % [key, hm.get_shader_parameter("haze_amount"), s, want])
			if not has: continue
			var hr: Vector2 = hm.get_shader_parameter("haze_rows")
			var f := "%s/%s/%s_horizon.json" % [GamePaths.TRACKS, t, t]
			var row := float(JSON.parse_string(FileAccess.get_file_as_string(f)).horizon_row) if FileAccess.file_exists(f) else 1e6
			_expect(hr.x > 0.0 and hr.x < hr.y and hr.y < row, "%s: haze rows %s, the skyline is row %.0f" % [key, hr, row])
			_expect((hm.get_shader_parameter("fog_color") as Color).is_equal_approx(sl.env.fog_light_color), "%s: the band's haze colour is not the 3D haze's" % key)
			sl.haze_k = 0.0; sl.apply_post()
			_expect(float(hm.get_shader_parameter("haze_amount")) == 0.0, "%s: Haze 0 leaves horizon haze" % key)
			sl.haze_k = 1.0
			print("%s: horizon haze %.2f from picture row %.0f down, none above %.0f" % [key, want, hr.y, hr.x])
	SceneLight.day_light = day_was
	sl.free()
	print("%s fog_zones: %d checks, %d failed" % ["PASS" if fails == 0 else "FAIL", checks, fails])
	quit(1 if fails > 0 else 0)
