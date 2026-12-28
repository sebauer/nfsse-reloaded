## The project's data folders and the file name patterns in them: the only place that knows where they are.
class_name GamePaths
extends RefCounted

# exported from the game disc by build_assets.py (EA data, ignored by git)
const CARS := "res://gamedata/cars"
const CAR_GLBS := CARS + "/reloaded"                  # own car models, not from the disc (car_glb.gd); may be missing
const TRACKS := "res://gamedata/tracks"
const ANALYSIS := "res://gamedata/analysis"           # output of the analysis tools
# our own tables
const LIGHTS := "res://data/lights"
const PROP_SHADOWS := LIGHTS + "/prop_shadows.json"    # which roadside bitmaps cast their sun shadow turned to the sun
const MATERIALS := "res://data/materials"
const REMASTERED := "res://data/remastered"
const REIMAGINED := "res://data/reimagined"
# models, textures, fonts and shaders
const REMASTERED_ASSETS := "res://assets/remastered"
const REIMAGINED_ASSETS := "res://assets/reimagined"
const FONTS := "res://assets/fonts"
const FX := "res://assets/fx"
const TYRE := "res://assets/tyre"
const DISC := "res://assets/disc"
const COCKPIT_SIDES := "res://assets/cockpit_sides"    # own art beside the cockpit pictures, a folder per car (cockpit.gd)

## The car specs (PBS values) of car `id`.
static func car_json(id: String) -> String:
	return "%s/%s.json" % [CARS, id]

static func track_dir(track: String) -> String:
	return "%s/%s" % [TRACKS, track]

## The export <track><suffix> of a track, e.g. "_anim.json"; "_horizon" = the horizon's .png / .json without extension.
static func track_file(track: String, suffix: String) -> String:
	return "%s/%s/%s%s" % [TRACKS, track, track, suffix]

static func road_json(track: String) -> String:
	return track_file(track, "_road.json")

static func track_glb(track: String) -> String:
	return track_file(track, ".glb")

## The design table of a track's Reimagined world, and the folder with the world built from it (tools/reimagined).
static func reimagined_json(track: String) -> String:
	return "%s/%s.json" % [REIMAGINED, track]

static func reimagined_dir(track: String) -> String:
	return "%s/%s/reimagined" % [TRACKS, track]

## The folder of a track's texture variant (T, R).
static func variant_dir(track: String, variant: String) -> String:
	return "%s/%s/var/%s" % [TRACKS, track, variant]

## The light table <kind>_<track>.json.
static func light_json(kind: String, track: String) -> String:
	return "%s/%s_%s.json" % [LIGHTS, kind, track]
