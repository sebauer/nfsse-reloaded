## The state of the engine sound lab (window: src/ui/engine_lab.gd): every number of the live engine that differs from the
## chosen variant, what is muted or soloed, undo, the second setting for A / B, presets, the text to copy.
## TUNING AID of the branch engine-sound: once the owner has found his sound, its values go into native/engine_sim/engines.h
## and this goes away. CarSound asks here what to hand to the simulation (value_for, rev, build).
class_name EngineLab

## What lies outside the simulation: lowest, highest, default, step.
const MIX := {
	"liveDb": [-12.0, 15.0, 5.0, 0.1], "restDb": [-24.0, 6.0, -2.0, 0.1], "refDistance": [1.0, 20.0, 3.0, 0.1], "distanceHighs": [-24.0, 0.0, -24.0, 1.0],
	"playerEngine": [0.0, 200.0, 100.0, 5.0], "cabinDamping": [0.0, 200.0, 75.0, 5.0], "cabinRoom": [0.0, 0.5, 0.08, 0.01], "cabinRoomWidth": [0.0, 1.0, 0.5, 0.05],
	"revFall": [0.0, 15000.0, 0.0, 250.0],
}
const FILE := "user://engine_lab.json"
const HEAD := "ENGINE LAB"
const BUILD_DELAY_MS := 250          # a slider that rebuilds the engine has to rest this long
const UNDO_MAX := 100

static var names: Array[String] = []          # params.h, by index
static var index := {}                        # name -> index
static var _info := {}                        # [variant, index] -> [lo, hi, default, rebuild]
static var moved := {}                      # name -> value of the simulation's parameters, only those not at the variant's own
static var flags := {}                        # "<source>.mute" / "<source>.solo" -> true
static var rev := 1                           # counts every change (CarSound sends the values again)
static var build := 0                         # counts the changes that need a new engine, after BUILD_DELAY_MS
static var _build_at := 0
static var rev_fall := 0.0                    # main.gd hands it to CarModel.rev_fall_max
static var sliders := {}                      # name of MIX -> the panel's slider (main.gd): both show one value
static var undo_stack: Array[Dictionary] = []
static var stored := {}                       # the other setting of A / B
static var hears_stored := false
static var presets := {}
static var message := ""                      # for the window's status line
static var path := ""                         # where it is kept; "" = not kept (checks, screenshots, --nolab)
static var window := {}
static var _dirty_at := 0

static func variant() -> int: return CarSound.live_variant

## The parameters' names and ranges out of the extension (once). False without it.
static func ready() -> bool:
	if not names.is_empty(): return true
	var s := EngineSim.bare()
	if s == null: return false
	for i in int(s.call("info", 1.0, -1.0, 0.0)):
		var n := ""; var k := 0
		while true:
			var c := int(s.call("letter", float(i), float(k)))
			if c == 0: break
			n += char(c); k += 1
		names.append(n); index[n] = i
	for v in EngineSim.VARIANTS.size():
		for i in names.size():
			var d := []
			for w in 4: d.append(float(s.call("info", v + 1.0, float(i), float(w))))
			_info[[v + 1, i]] = d
	return true

static func lo(n: String) -> float: return MIX[n][0] if MIX.has(n) else _info[[variant(), index[n]]][0]
static func hi(n: String) -> float: return MIX[n][1] if MIX.has(n) else _info[[variant(), index[n]]][1]
static func default_of(n: String) -> float: return MIX[n][2] if MIX.has(n) else _info[[variant(), index[n]]][2]
static func rebuilds(n: String) -> bool: return not MIX.has(n) and _info[[variant(), index[n]]][3] > 0.5

static func value(n: String) -> float:
	match n:
		"liveDb": return CarSound.live_mix_db
		"restDb": return SoundBuses.live_rest_db
		"refDistance": return CarSound.live_ref_distance
		"distanceHighs": return CarSound.live_filter_db
		"playerEngine": return SoundBuses.group(SoundBuses.PLAYER_ENGINE)
		"cabinDamping": return SoundBuses.cabin_damping
		"cabinRoom": return SoundBuses.cabin_room_wet
		"cabinRoomWidth": return SoundBuses.cabin_room_spread
		"revFall": return rev_fall
	return moved.get(n, default_of(n))

static func is_changed(n: String) -> bool:
	return not is_equal_approx(value(n), default_of(n)) if MIX.has(n) else moved.has(n)

static func any_changed() -> bool:
	if not moved.is_empty() or not flags.is_empty(): return true
	for n: String in MIX:
		if is_changed(n): return true
	return false

## Six decimals: what the text to copy and the files hold, so that a value comes back the same.
static func _round(v: float) -> float: return String.num(v, 6).to_float()

static func set_value(n: String, v: float) -> void:
	v = _round(clampf(v, lo(n), hi(n)))
	if MIX.has(n): _set_mix(n, v)
	else:
		var d := default_of(n)
		if absf(v - d) <= 1e-6 * maxf(1.0, absf(d)): moved.erase(n)
		else: moved[n] = v
		if rebuilds(n): _build_at = Time.get_ticks_msec() + BUILD_DELAY_MS
	_touch()

static func _set_mix(n: String, v: float) -> void:
	var sl: Variant = sliders.get(n)
	if sl != null and is_instance_valid(sl): (sl as Range).value = v; return        # the panel's slider does the rest
	match n:
		"liveDb": CarSound.live_mix_db = v
		"restDb": SoundBuses.set_live_rest(v)
		"refDistance": CarSound.live_ref_distance = v
		"distanceHighs": CarSound.live_filter_db = v
		"playerEngine": SoundBuses.set_group(SoundBuses.PLAYER_ENGINE, v)
		"cabinDamping": SoundBuses.set_cabin_damping(v)
		"cabinRoom": SoundBuses.set_cabin_room_wet(v)
		"cabinRoomWidth": SoundBuses.set_cabin_room_spread(v)
		"revFall": rev_fall = v

static func set_flag(source: String, what: String, on: bool) -> void:
	if on: flags["%s.%s" % [source, what]] = true
	else: flags.erase("%s.%s" % [source, what])
	_touch()

static func flag(source: String, what: String) -> bool: return flags.has("%s.%s" % [source, what])

## False while something else is soloed or it is muted.
static func heard(source: String) -> bool:
	if flag(source, "mute"): return false
	for f: String in flags:
		if f.ends_with(".solo"): return flag(source, "solo")
	return true

static func _touch() -> void:
	rev += 1; _dirty_at = Time.get_ticks_msec()

## What the simulation gets for parameter i: NAN = the variant's own value.
static func value_for(i: int) -> float:
	var n := names[i]
	if n.ends_with("Out") or n.ends_with("Cab"):
		var s := n.substr(0, n.length() - 3)
		if s in EngineParams.SOURCES and not heard(s): return 0.0
	return moved.get(n, NAN)

## Once per frame or tick: a slider that rests orders the new engine; the file is written a second after the last change.
static func poll() -> void:
	var now := Time.get_ticks_msec()
	if _build_at > 0 and now >= _build_at: _build_at = 0; build += 1; rev += 1
	if _dirty_at > 0 and now > _dirty_at + 1000: _dirty_at = 0; save()

## --- the whole state: undo, A / B, presets, text ---

static func state() -> Dictionary:
	var d := {"variant": variant()}
	for n: String in moved: d[n] = moved[n]
	for n: String in MIX:
		if is_changed(n): d[n] = _round(value(n))
	for f: String in flags: d[f] = 1.0
	return d

## Takes a state over; returns the names it does not know.
static func set_state(d: Dictionary) -> PackedStringArray:
	var unknown := PackedStringArray(); var built := _built()
	CarSound.live_variant = clampi(int(d.get("variant", variant())), 1, EngineSim.VARIANTS.size())
	moved.clear(); flags.clear()
	for n: String in MIX:
		if not d.has(n) and is_changed(n): _set_mix(n, default_of(n))
	for k: Variant in d:
		var n := String(k)
		if n == "variant": continue
		if MIX.has(n) or index.has(n): set_value(n, float(d[k]))
		elif n.get_slice(".", 0) in EngineParams.SOURCES and n.get_slice(".", 1) in ["mute", "solo"]: flags[n] = true
		else: unknown.append(n)
	_build_at = Time.get_ticks_msec() if _built() != built else 0
	_touch()
	return unknown

## The values an engine is built with (without the variant, which CarSound follows itself).
static func _built() -> Dictionary:
	var d := {}
	for n: String in moved:
		if rebuilds(n): d[n] = moved[n]
	return d

## Before a change: undo comes back to here.
static func remember() -> void:
	var s := state()
	if undo_stack.is_empty() or undo_stack[-1] != s: undo_stack.append(s)
	if undo_stack.size() > UNDO_MAX: undo_stack.pop_front()

static func undo() -> bool:
	while not undo_stack.is_empty():
		var s: Dictionary = undo_stack.pop_back()
		if s != state(): set_state(s); return true
	return false

## Another starting point: that variant's own engine; the mix and the driving tryout stay.
static func set_variant(v: int) -> void:
	remember()
	var d := {"variant": v}
	for n: String in MIX:
		if is_changed(n): d[n] = value(n)
	set_state(d)

static func reset_all() -> void:
	remember(); set_state({"variant": variant()})

static func store() -> void: stored = state(); hears_stored = false; _dirty_at = Time.get_ticks_msec()

## A / B: changes places with the stored setting.
static func swap() -> void:
	if stored.is_empty(): return
	var s := state(); set_state(stored); stored = s; hears_stored = not hears_stored

## One line with what differs from the variant.
static func to_text(d := {}) -> String:
	if d.is_empty(): d = state()
	var a := PackedStringArray()
	for k: String in d:
		if k != "variant": a.append(k if "." in k else "%s=%s" % [k, String.num(d[k], 6)])
	a.sort()
	return "%s variant=%d%s" % [HEAD, int(d.variant), "".join(["; " if not a.is_empty() else "", "; ".join(a)])]

## The first such line in `t` (chat, log); {} = none.
static func from_text(t: String) -> Dictionary:
	var at := t.find(HEAD + " variant=")
	if at < 0: return {}
	var d := {}
	for part in t.substr(at + HEAD.length()).get_slice("\n", 0).split(";"):
		var kv := part.strip_edges().split("=")
		if kv[0] == "": continue
		if kv.size() == 1: d[kv[0]] = 1.0
		elif kv[1].strip_edges().is_valid_float(): d[kv[0]] = kv[1].strip_edges().to_float()
	d["variant"] = int(d.get("variant", variant()))
	return d

## --- the file ---

static func save() -> void:
	if path == "": return
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null: f.store_string(JSON.stringify({"state": state(), "stored": stored, "presets": presets, "window": window}, "  ", true, true))

## Reads the file at `p` and keeps the state there from now on. main.gd: a game that is played, not a check or a screenshot.
static func load_file(p: String) -> void:
	path = p
	if not ready() or not FileAccess.file_exists(p): return
	var j: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
	if not j is Dictionary: return
	stored = j.get("stored", {}); presets = j.get("presets", {}); window = j.get("window", {})
	if j.get("state") is Dictionary: set_state(j.state)
	if _build_at > 0: _build_at = 0; build += 1             # the first engine is built with it
	if any_changed(): message = "Your last settings are back. Reset all = the default sound."

## The simulation ran away with these values (CarSound): back to those before.
static func broke() -> void:
	if not undo(): moved.clear(); _build_at = Time.get_ticks_msec(); _touch()
	message = "The simulation ran away with that value: taken back."
