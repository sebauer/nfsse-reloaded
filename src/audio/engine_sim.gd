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
## Its sliders in percent of the variant's own value (0 = off): name, tooltip; the index is live_engine.h's enum Knob.
const TUNE: Array[Array] = [["Intake", "The tone of the air drawn in, strongest at full throttle around 4500 rpm"],
	["Air noise", "Everything that hisses: air in the exhaust and the intake, and the noise the combustion makes through the engine block"],
	["Idle volume", "Up to 2000 rpm; 0 = silent, 200 = +6 dB"], ["Idle sharpness", "Edge of the single pulses at idle; 200 = about as sharp as the build before"],
	["Bass", "Low notes of the exhaust and the cabin's body"], ["Rasp", "The bright, raspy part of the exhaust: 0 = as good as none, 200 = the open exhaust of the build before"], ["Overrun rasp", "Rattle of the exhaust with the gas shut"],
	["Outside brightness", "Highs of the exhaust above 1 kHz in the outside views; the cockpit stays as it is"]]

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

## A new engine with its own thread (gone with its last reference), or null. It builds in the background: stat(0) = 1
## when it can play, about 0.3 s.
static func create(variant: int) -> AudioStream:
	var s := ClassDB.instantiate(CLASS) as AudioStream if available() else null
	if s != null: s.call("start", float(variant))
	return s
