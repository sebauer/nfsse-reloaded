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
#     4. volumetric fog (LIGHT_SCENE "vol_fog", vol_density, apply_vol_settings): every entry without it leaves
#        volumetric_fog_enabled false and no mirror copy (mirror_open_env null); with it the density follows the named
#        zone's weight continuously (0.01-segment steps), is 0 on TR3's heights and full in the forest, the mirror
#        copy has no volumetric fog, and "Volumetric fog" 0 turns it off.
# Prints PASS / FAIL, exits 1 on a FAIL.
var fails := 0
var checks := 0

func _expect(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		fails += 1; print("FAIL ", msg)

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
		var count := 1024; var closed := t.begins_with("TR")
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
	sl.free()
	print("%s fog_zones: %d checks, %d failed" % ["PASS" if fails == 0 else "FAIL", checks, fails])
	quit(1 if fails > 0 else 0)
