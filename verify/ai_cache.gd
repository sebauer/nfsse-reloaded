extends SceneTree
# The AI's disk cache (ai_cache.gd): AL1 with two cars at the default settings (rubber band on). Fresh (empty cache
# folder, in-memory caches empty): every part computed and written; then the in-memory caches emptied and the same
# parts loaded again: every part reported cached (warm_cached) before it is built, nothing computed or written, and
# every cached value (calibration, test drives, line, profiles) bit-identical to the computed one (var_to_bytes), as
# are a driver's line and profiles after setup + start_here. A changed input (strength) is a miss; a corrupt and a
# truncated file are ignored (miss, recomputed, the same values, the file written anew).
# Uses its own folder user://cache/ai_verify (deleted at the end), never the game's cache.
#   Godot --headless --path . -s res://verify/ai_cache.gd
const CARS := ["DVIPER", "CZR1"]
const ROOT := "user://cache/ai_verify"
var ok := true

func _initialize() -> void:
	AiCache.enabled = true; AiCache.root = ROOT; AiCache.clear()
	var road := TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	var pbs := {}
	for id: String in CARS:
		pbs[id] = JSON.parse_string(FileAccess.get_file_as_string("res://cars/%s.json" % id))
	var s := AiDriver.STRENGTH_DEFAULT
	# 1. fresh
	AiDriver.clear_caches()
	var t0 := Time.get_ticks_msec()
	var cached0 := _warm_all(road, pbs, s)
	var drv_a := _drivers(road, pbs, s)
	var ms_cold := Time.get_ticks_msec() - t0
	var w1 := AiCache.writes
	var snap := {"cal": AiDriver._cal_cache.duplicate(), "base": AiDriver._base_cache.duplicate(), "relax": AiDriver._relax_cache.duplicate()}
	_check("fresh: nothing cached, %d entries written (%d ms)" % [w1, ms_cold], cached0 == 0 and w1 > 0 and AiCache.hits == 0)
	# 2. from disk
	AiDriver.clear_caches()
	t0 = Time.get_ticks_msec()
	var h0 := AiCache.hits
	var cached1 := _warm_all(road, pbs, s)
	var drv_b := _drivers(road, pbs, s)
	var ms_warm := Time.get_ticks_msec() - t0
	_check("from disk: %d of %d parts cached, %d entries read, %d written (%d ms)" % [cached1, 4 * CARS.size(), AiCache.hits - h0, AiCache.writes - w1, ms_warm],
		cached1 == 4 * CARS.size() and AiCache.writes == w1 and AiCache.hits > h0)
	var n := 0; var diff := 0
	for c in ["cal", "base"]:
		var a: Dictionary = snap[c]
		var b: Dictionary = AiDriver._cal_cache if c == "cal" else AiDriver._base_cache
		for k in a:
			n += 1
			if not b.has(k) or var_to_bytes(a[k]) != var_to_bytes(b[k]): diff += 1; print("  differs: %s" % k)
	for k in snap.relax:       # not loaded when the line is (the base has it): read directly
		n += 1
		var v: Variant = AiCache.fetch("relax", [AiCache.road_hash(road), false], TYPE_PACKED_FLOAT32_ARRAY)
		if v == null or var_to_bytes(v) != var_to_bytes(snap.relax[k]): diff += 1; print("  differs: relax %s" % k)
	_check("values: %d cache entries compared bit for bit, %d differ" % [n, diff], diff == 0 and n > 0)
	_check("drivers: line and profiles (base, ahead, behind) bit-identical", var_to_bytes(drv_a) == var_to_bytes(drv_b))
	# 3. a changed input: another strength is a miss
	var w := AiDriver.warmer(pbs[CARS[0]], road, s - 0.05, true)
	w.warm(0)
	_check("strength %.2f: line not cached (calibration cached)" % (s - 0.05), not w.warm_cached(1) and w.warm_cached(0))
	# 4. a corrupt and a truncated file: ignored, recomputed with the same values, written anew
	var dir := ROOT.path_join(AiCache.code_hash())
	var base_f := ""; var rb_f := ""
	for f in DirAccess.get_files_at(dir):
		if f.begins_with("base_") and base_f == "": base_f = f
		if f.begins_with("rb_") and rb_f == "": rb_f = f
	var b := FileAccess.get_file_as_bytes(dir.path_join(base_f))
	b[b.size() / 2] = b[b.size() / 2] ^ 0x5a
	_write(dir.path_join(base_f), b)
	_write(dir.path_join(rb_f), FileAccess.get_file_as_bytes(dir.path_join(rb_f)).slice(0, 30))
	AiDriver.clear_caches()
	var bad0 := AiCache.bad; var wr0 := AiCache.writes
	_warm_all(road, pbs, s)
	diff = 0
	for k in snap.base:
		if not AiDriver._base_cache.has(k) or var_to_bytes(_no_ms(snap.base[k])) != var_to_bytes(_no_ms(AiDriver._base_cache[k])):
			diff += 1; print("  recomputed differs: %s" % k)
			if AiDriver._base_cache.has(k):
				for f in snap.base[k]:
					if var_to_bytes(snap.base[k][f]) != var_to_bytes(AiDriver._base_cache[k][f]): print("    field %s" % f)
	AiDriver.clear_caches()
	var h1 := AiCache.hits
	var cached2 := _warm_all(road, pbs, s)
	_check("corrupt + truncated file: %d ignored, %d rewritten, values the same (%d differ), then all %d parts cached" % [
		AiCache.bad - bad0, AiCache.writes - wr0, diff, cached2],
		AiCache.bad - bad0 >= 2 and AiCache.writes - wr0 >= 2 and diff == 0 and cached2 == 4 * CARS.size() and AiCache.hits > h1)
	var sz := AiCache.size_on_disk()
	print("cache folder: %d files, %d bytes" % [sz.y, sz.x])
	AiCache.clear(); DirAccess.remove_absolute(ROOT)
	print("ai_cache: %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

## Every part of every car built by a warmer, as main.gd's stepped load does. Returns how many were cached before.
func _warm_all(road: TrackRoad, pbs: Dictionary, s: float) -> int:
	var cached := 0
	for id: String in CARS:
		var w := AiDriver.warmer(pbs[id], road, s, true)
		for part in w.warm_count():
			if w.warm_cached(part): cached += 1
			w.warm(part)
	return cached

## A real driver per car (setup + start_here with the rubber band): its line and the three profiles.
func _drivers(road: TrackRoad, pbs: Dictionary, s: float) -> Array:
	var out := []
	for id: String in CARS:
		var c := CarModel.new(); c.load_pbs(pbs[id])
		var d := AiDriver.new(); d.rubber = true
		d.setup(c, road, s); d.start_here()
		out.append([d.line_off, d.vlim, d.vmax, d.vmax_lo, d.vmax_hi, d.air, d.cal])
	return out

func _no_ms(d: Dictionary) -> Dictionary:
	var e := d.duplicate(); e.erase("ms"); return e

func _write(path: String, b: PackedByteArray) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE); f.store_buffer(b); f.close()

func _check(what: String, cond: bool) -> void:
	print("%s: %s" % [what, "ok" if cond else "FAIL"])
	ok = ok and cond
