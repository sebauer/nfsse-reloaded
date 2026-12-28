## The live engine simulation's native extension (native/engine_sim, docs/SOUND.md "Live engine"): loaded when it has
## been built, else the game plays every engine from the game's samples. It is not registered with the project (its
## folder carries .gdignore), so a missing build is no error.
class_name EngineSim
extends RefCounted

const CLASS := &"NfsseEngineStream"
## The cars it can play (native/engine_sim/engines.h).
const CARS: Array[String] = ["DVIPER"]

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

## A new engine with its own thread (gone with its last reference), or null.
static func create() -> AudioStream:
	return ClassDB.instantiate(CLASS) as AudioStream if available() else null
