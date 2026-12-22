## Disk cache of the AI's precomputed data (AiDriver's static caches: calibration and its test drives per car, the
## minimum curvature line per track, racing line + speed profile and the two rubber band profiles per track, car and
## settings), so a track's full field loads fast from the second time on. Pure caching: the entries are the in-memory
## values written with var_to_bytes (floats bit-exact: 64-bit unless float32 holds them exactly; packed float32 arrays
## as they are) and read back with bytes_to_var, so the driver behaves bit-identical whether they came from disk or were
## computed (verify/ai_cache.gd).
##
## Where: user://cache/ai/<code hash>/<kind>_<key hash>.bin (--aicache=<dir> another root, for checks; --noaicache: off,
## nothing read or written). Key: md5 over the kind, the entry's inputs (the car's PBS dictionary hash, the road data
## hash, strength, keep_lane, the rubber band's grip / power / strength values: AiDriver passes them, exact floats) and
## the code hash (the folder name). Code hash: md5 over CACHE_VERSION, the Godot version, OS and CPU architecture and
## the bytes of the scripts the computation runs (_scripts). An exported build reads them as the .gdc binary tokens when
## the .gd text is not in the pack; if neither can be read the disk cache switches itself off (never a stale entry).
## Raise CACHE_VERSION when the results change through something not hashed (another script, a data file).
##
## File: "NFAI", md5 of the payload (16 bytes), payload = var_to_bytes([key hash, value]). A missing, truncated,
## corrupt, foreign or wrong-typed file is a miss (the entry is computed and the file written anew); writes go to a
## temporary file first, then renamed over the entry (atomic).
class_name AiCache
extends RefCounted

const CACHE_VERSION := 1
const MAGIC := "NFAI"
const DEFAULT_ROOT := "user://cache/ai"
## The scripts whose code the cached values come from: the AI's calibration, line and profile (ai_driver.gd), the car
## physics its test drives run (car_model.gd and what it uses: crash_body.gd, car_collision.gd), the road
## (track_road.gd), the finish line (race_end.gd: RaceEnd.finish_segment) and this file. Taken from the classes, not
## written as paths: a missing file would switch the disk cache off.
static func _scripts() -> PackedStringArray:
	var out := PackedStringArray()
	for s: GDScript in [AiDriver, CarModel, CrashBody, CarCollision, TrackRoad, RaceEnd, AiCache]: out.append(s.resource_path)
	return out

static var enabled := not OS.get_cmdline_user_args().has("--noaicache")
static var root := _arg_root()
static var hits := 0               # entries read from disk
static var writes := 0             # entries written
static var bad := 0                # files ignored (corrupt, truncated, wrong key or type)
static var _code := ""             # the code hash ("" = not computed yet, "-" = not available: cache off)

static func _arg_root() -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--aicache="): return a.substr(10)
	return DEFAULT_ROOT

## The code hash (see the top); "" when the scripts cannot be read (the disk cache is off then).
static func code_hash() -> String:
	if _code == "":
		var h := HashingContext.new(); h.start(HashingContext.HASH_MD5)
		h.update(var_to_bytes([CACHE_VERSION, Engine.get_version_info(), OS.get_name(), Engine.get_architecture_name()]))
		var ok := true
		for p: String in _scripts():
			var b := FileAccess.get_file_as_bytes(p) if FileAccess.file_exists(p) else PackedByteArray()
			if b.is_empty() and FileAccess.file_exists(p.get_basename() + ".gdc"):
				b = FileAccess.get_file_as_bytes(p.get_basename() + ".gdc")
			if b.is_empty(): ok = false; break
			h.update(p.to_utf8_buffer()); h.update(b)
		_code = h.finish().hex_encode() if ok else "-"
		if not ok: push_warning("AiCache: script code not readable, disk cache off")
	return "" if _code == "-" else _code

static func active() -> bool:
	return enabled and code_hash() != ""

## Hash of a car's PBS dictionary (sorted keys, full float precision).
static func pbs_hash(pbs: Dictionary) -> String:
	return JSON.stringify(pbs, "", true, true).md5_text()

## Hash of the road data the AI reads (everything TrackRoad.load_json fills except the roadside objects).
static func road_hash(r: TrackRoad) -> String:
	return _md5(var_to_bytes([r.track_name, r.closed, r.count, r.pos, r.heading, r.slope, r.right, r.verge_l, r.verge_r,
		r.barrier_l, r.barrier_r, r.surface_l, r.surface_r, r.fence_l, r.fence_r, r.mode, r.lanes_l, r.lanes_r])).hex_encode()

static func _key(kind: String, parts: Array) -> String:
	return _md5(var_to_bytes([CACHE_VERSION, kind, parts])).hex_encode()

static func _path(kind: String, key: String) -> String:
	return root.path_join(code_hash()).path_join("%s_%s.bin" % [kind, key])

static func _md5(b: PackedByteArray) -> PackedByteArray:
	var h := HashingContext.new(); h.start(HashingContext.HASH_MD5); h.update(b)
	return h.finish()

## The entry `kind` with the inputs `parts` from disk, null when there is none (or it is unusable, or the cache is off).
## `type`: the Variant type the value must have.
static func fetch(kind: String, parts: Array, type: int) -> Variant:
	if not active(): return null
	var key := _key(kind, parts)
	var path := _path(kind, key)
	if not FileAccess.file_exists(path): return null
	var b := FileAccess.get_file_as_bytes(path)
	if b.size() < 20 or b.slice(0, 4).get_string_from_ascii() != MAGIC: bad += 1; return null
	var payload := b.slice(20)
	if _md5(payload) != b.slice(4, 20): bad += 1; return null
	var v: Variant = bytes_to_var(payload)
	if typeof(v) != TYPE_ARRAY or (v as Array).size() != 2 or str(v[0]) != key or typeof(v[1]) != type:
		bad += 1; return null
	hits += 1
	return v[1]

## Writes the entry (atomic: a temporary file renamed over it). Errors only skip the write.
static func store(kind: String, parts: Array, value: Variant) -> void:
	if not active(): return
	var key := _key(kind, parts)
	var path := _path(kind, key)
	if DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK: return
	var payload := var_to_bytes([key, value])
	var data := MAGIC.to_ascii_buffer(); data.append_array(_md5(payload)); data.append_array(payload)
	var tmp := "%s.%d.tmp" % [path, OS.get_process_id()]
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null: return
	f.store_buffer(data); f.close()
	if DirAccess.rename_absolute(tmp, path) != OK:
		DirAccess.remove_absolute(path)
		if DirAccess.rename_absolute(tmp, path) != OK: DirAccess.remove_absolute(tmp); return
	writes += 1

## Deletes every file under the cache root (all code hashes). Returns the number of files removed.
static func clear() -> int:
	return _clear_dir(root)

static func _clear_dir(dir: String) -> int:
	var d := DirAccess.open(dir)
	if d == null: return 0
	var n := 0
	for sub in d.get_directories(): n += _clear_dir(dir.path_join(sub)); DirAccess.remove_absolute(dir.path_join(sub))
	for f in d.get_files():
		if DirAccess.remove_absolute(dir.path_join(f)) == OK: n += 1
	return n

## Total size of the cache's files (bytes) and their count.
static func size_on_disk(dir := "") -> Vector2i:
	if dir == "": dir = root
	var d := DirAccess.open(dir)
	if d == null: return Vector2i.ZERO
	var out := Vector2i.ZERO
	for sub in d.get_directories(): out += size_on_disk(dir.path_join(sub))
	for f in d.get_files():
		var fa := FileAccess.open(dir.path_join(f), FileAccess.READ)
		if fa != null: out += Vector2i(fa.get_length(), 1)
	return out
