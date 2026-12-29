## The live engine simulation's native extension (native/engine_sim, docs/SOUND.md "Live engine"): loaded when it has
## been built, else the game plays every engine from the game's samples. It is not registered with the project (its
## folder carries .gdignore), so a missing build is no error.
class_name EngineSim
extends RefCounted

const CLASS := &"NfsseEngineStream"
## The cars it can play (native/engine_sim/engines.h).
const CARS: Array[String] = ["DVIPER"]

## TEMPORARY tuning aid (branch engine-sound): the Viper's engine characters to choose from by ear (engines.h viper()).
const VARIANTS: Array[String] = ["1: first demo", "2: second demo", "3: second, less air", "4: last build", "5: the base (first, no air, more bass)"]
## Everything else that can be tuned: EngineLab, EngineParams.

static var _state := 0       # 0 = not tried, 1 = loaded, -1 = not there

## True when the extension is built and loads (tried once).
static func available() -> bool:
	if _state == 0: _state = 1 if load_from(GamePaths.ENGINE_SIM) else -1
	return _state == 1

static func load_from(path: String) -> bool:
	if ClassDB.class_exists(CLASS): return true
	if not FileAccess.file_exists(path): return false
	return GDExtensionManager.load_extension(path) == GDExtensionManager.LOAD_STATUS_OK and ClassDB.class_exists(CLASS)

static func has_car(car_name: String) -> bool:
	return car_name.trim_suffix("_tuned") in CARS

## A new engine with its own thread (gone with its last reference), or null, with the sound lab's values if `lab`. It builds
## in the background: stat(0) = 1 when it can play, about 0.3 s.
static func create(variant: int, lab := false) -> AudioStream:
	var s := bare()
	if s != null:
		if lab: send(s)
		s.call("start", float(variant))
	return s

## One that is not started: only to ask it.
static func bare() -> AudioStream:
	return ClassDB.instantiate(CLASS) as AudioStream if available() else null

static func send(s: AudioStream) -> void:
	if EngineLab.ready():
		for i in EngineLab.names.size(): s.call("param", float(i), EngineLab.value_for(i))
