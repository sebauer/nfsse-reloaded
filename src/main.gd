## NFSSE Reloaded: drive a PBS car on a flat test ground or on a track of the game and tune its
## values live.
## Cars are read from res://gamedata/cars/*.json (made by `python3 toolkit/nfsse/pbs.py export <CARSPECS dir>
## gamedata/cars`).
## Tracks are read from res://gamedata/tracks/<T>/: <T>_road.json (the virtual road for the physics, made by
## `python3 toolkit/nfsse/tri.py export`), <T>.glb (the visual model, optional) and <T>_horizon.png/.json (the
## game's horizon, optional, made by `python3 toolkit/nfsse/fam.py horizon`). See docs/PORT_STATUS.md "Tracks".
extends Node3D

const FLAT_NAME := "Test ground"

var car := CarModel.new()
var car_files: Array[String] = []
var body: Node3D
var car_mesh: CarMesh     # the game's 3D model of the car (null: box placeholder)
var cam: Camera3D
var hud: Label
var debug_overlay: DebugOverlay   # top left (F3): `hud` is its text, its log_label the drive log's line
const HUD_TEXT_S := 0.1       # s (real time) between two debug texts: a new one is laid out again (0.5 ms)
var hud_text_wait := 0.0       # ... until the next one; 0 = in this frame
var debug_map: DebugMap     # Reloaded's debug track map (debug_map.gd, F4; --nodebugmap hides it at startup)
var status: Label
var sliders := {}            # param -> HSlider
var car_select: OptionButton
var skids: SkidMarks         # skid marks of every car (skid_marks.gd; the player's live strips: SKID_KEY)
var fx: CarParticles         # tyre smoke, dust, stones, snow grains, crash smoke of every car (particles.gd; the player's: SKID_KEY; --noparticles)
var accum := 0.0
var shot_frames := -1        # --shot=<path>: save a screenshot after a few seconds of driving
var shot_seg := -1           # --seg=<n>: start on segment n of the track (with --shot: short straight run)
var shot_stand := false      # --stand: with --seg and --shot, no throttle (the car stands still)
var shot_speed := 0.0        # --speed=<km/h>: with --seg, start at this speed (m/s here)
var shot_lat := 0.0          # --shotlat=<m>: with --seg, start this far to the right of the right lane's middle (screenshots off the road)
var shot_steer := 0.0       # --steer=<-1..1>: with --seg and --shot, hold the steering (1 = left key)
var shot_crash := 0.0       # --crashangle=<deg>: with --seg, the car starts turned this far to the right (crash camera shots)
var shot_brake := false      # --brake: with --seg and --shot, full brake from the start (no throttle), shot below 50 km/h
var shot_air := 0            # --shotair=<n>: with --shot, shoot after n ticks in the air; -1 = right after a landing
var fps_acc := Vector2.ZERO   # --print-fps (with --shot; vsync off): frame time sum, frames
var shot_at := -1            # --shotframe=<n>: with --seg and --shot, shoot at drawn frame n (default 120)
var shot_release := -1       # --release=<n>: with --brake, release the brake below 50 km/h and shoot n frames later
var shot_released := -1      # the frame of that release
var shot_launch := -1       # --launch=<n>: start in N at full throttle (with --seg there, else on the grid), shift up
                            # at physics tick n (a burnout from the revs: wheelspin, smoke_source.gd)
var shot_steer_ticks := -1  # --steerticks=<n>: with --seg and --steer, steer only up to physics tick n, then straight on
var shot_steer_seq: Array = []   # --steerseq=<v>:<n>,<v>:<n>,...: with --seg, steering v held for n physics ticks each
                            # in turn, then straight on (overrides --steer; clips of a car leaving the road and coming back)
var shot_handbrake := -1    # --handbrake=<n>: with --seg, hold the handbrake up to physics tick n
var shot_clip := -1         # --clip=<n>: a scripted run as --shot (with --seg ...) that quits at drawn frame n, no picture
                            # unless --shot is given too (video: --write-movie <file>.avi --fixed-fps 60; docs/GRAPHICS.md)
var bench: Array = []        # --fxbench=<from>,<to> (with --clip; vsync off): per drawn frame from physics tick `from`
                            # [frame ms, particle step CPU us, puffs, render CPU ms, render GPU ms, smoking cars]; quits
                            # at tick `to` (the field start: --track=AL1 --field --race --launch=150 --clip=100000
                            # --fxbench=145,265, docs/GRAPHICS.md "Performance")
var bench_ticks := Vector2i(-1, -1)
var perf: PerfProbe          # --perf: the render cost probe (perf_probe.gd), null without
var flicker: FlickerProbe    # --flicker: the flicker probe (src/debug/flicker_probe.gd), null without
var trail_cam := 0.0          # --trailcam=<s>: the camera of a car following the player's path s seconds behind (its far
                            # chase view: the player's drawn pose of then, GAME_CAMS mode 3 offset; clips of the dust
                            # cloud seen from behind, as when following an opponent; docs/GRAPHICS.md "Dust clouds")
var trail_hist: Array = []   # [body transform] per drawn frame for --trailcam
var trail_up := 0.0          # --trailup=<m>: with --trailcam, the camera this much higher, looking down at the ground
                            # 12 m ahead of the follower's pose (clips of the skid marks / rolling tracks)
var shot_go := 0             # --shotgo=<n>: with --seg and --shot, brake until drawn frame n, then full throttle straight on (race screenshots)
var shot_d := NAN            # --lat=<m>: with --seg, the start's lateral (m right of the node line; default half the right verge)
var shot_opp_ahead := 0      # --oppahead=<n>: with --seg, the first opponent n nodes ahead of the player in its lane, held
                            # there (no AI pedals: lit by the player's beams, docs/LIGHTING.md 1.8 "Headlights on cars")
var shot_pause := -1         # --pauseat=<n>: with --shot / --clip, pause (P) at drawn frame n (screenshots, checks)
var paused := false          # the game's pause (P / pad Start, set_paused)
var pause_box: Control       # its box 'paus' over the frozen picture (GameHud.draw_pause), below the panels
var flat_root: Node3D        # the flat test ground and its layout
var track_root: Node3D       # the loaded track: glb model and debug lines (null on the test ground)
var road_lines: MeshInstance3D
var road: TrackRoad          # null = test ground
var lighthouse: Lighthouse = null   # the rotating beam of a track with LIGHT_SCENE "lighthouse" (CL3), else null
var beam_on := true                   # panel "Lighthouse beam" / --nobeam
var beam_angle_fixed := NAN           # --beamangle=<deg>: the beam stands at that heading (screenshots, checks)
var prop_meshes := {}        # prop index -> Array of the glb's prop_<i> / prop_<i>_2 nodes (bitmaps only)
var prop_rest := {}          # such a node -> its standing global transform
var prop_turned := {}        # glb material names of the track's one-plane props whose sun shadow is turned to the sun
var prop_depth := {}         # the other ones: glb material name -> depth of its shadow body in m (PropShadowBody)
var prop_bodies: PropShadowBody
var prop_drawn := PackedByteArray()   # road.knocked as last drawn
var prop_anim: Array[Dictionary] = []  # animated prop descriptions of the track (_collect_prop_anim)
var animated_props := true    # game panel "Animated props" (--staticprops: off = the glb's first frame, as before)
var track_names: Array[String] = []
var track_select: OptionButton
var variant := ""             # texture variant of the track: "" = standard (the glb's 001 textures), "T", "R" (_apply_variant)
var variant_select: OptionButton   # "Variant" selector beside the track selector (--variant=T|R)
var variant_codes: Array[String] = []   # its items' codes for the current track
var variant_tex := {}         # "<T>/<V>" -> {glb material name: ImageTexture} of the loaded variant (_variant_textures)
var show_road := false
var ai_lines := AiLines.new()   # the opponents' racing line and anticipated path on the road (ai_lines.gd; --ailines, panel)
var ai_legend: Control          # the AI lines' colour legend (bottom left, shown with them)
var ai_plan_label := Label.new() # under the AI lines toggle: the first opponent's plan kind (AiLines.kind_text)
var body_up := Vector3.UP    # smoothed road normal under the car
var env: Environment
var sky_flat: Sky            # procedural sky of the test ground
var sky_horizon: Sky         # the game's horizon as a panorama (HORIZON_SHADER), built on first use
var snd: CarSound            # the car's sounds (car_sound.gd, 3D voices under `body`; silent without the export)
## Where every car's 3D sound is heard from (docs/SOUND.md "Listener"): on the player's car, the driver's head
## (listener_head()), with the camera's orientation; in the views from the seat the camera itself. The player's own
## voices are shifted by listener - camera (CarSound.listen_shift), so they keep the camera's distance and direction.
## Doppler from its own movement (the car's velocity). The mirror's SubViewport is no listener. Any jump of its place
## in the car body's frame (a view switch: camera <-> head, cockpit <-> in-car centre) is eased over LISTENER_EASE_S, so
## the opponents' Doppler sees no jump (docs/SOUND.md "Listener").
var listener: AudioListener3D
var listen_at_cam := false   # this frame's view is from the seat (cockpit, in-car): the listener is the camera
const LISTENER_EASE_S := 0.1
const LISTENER_JUMP_M := 0.05      # a move of the body-frame target by more than this in one frame starts the ease
var listen_local := Vector3.ZERO   # the listener's eased position in the body's frame
var listen_from := Vector3.ZERO    # where the ease started (body frame)
var listen_t := 1.0                # the ease 0 ... 1 (1 = on the target)
var listen_last := Vector3.ZERO    # last frame's target (body frame)
var listen_snap := true            # the next frame puts the listener on its target at once (start-up, _reset)
var cockpit: Cockpit         # the dashboard overlay of the cockpit view (camera mode 0)
var game_hud: GameHud        # the game's race HUD (bar, tachometer, map) over the 3D view and the dashboard
var mirror_vp: SubViewport   # rear-view mirror of the cockpit view
var mirror_cam: Camera3D
var door_vp: SubViewport     # door mirror of the cockpit side art, renders only while its glass is in the window
var door_cam: Camera3D
var ui_panel: PanelContainer # the game settings panel on the right (F1 hides it, e.g. to see the cockpit's mirror)
var phys_panel: PanelContainer   # the car's physics panel (PBS sliders, export), beside it; F2 / --physics, closed by default
var sound_view := 0          # 0 = sound follows the view (cockpit sound in modes 0 and 1, closed cabin only with the dashboard drawn), 1 = always cockpit + closed cabin, 2 = always outside
var race_end := RaceEnd.new()  # the game's take-over before the start area / past the finish of an open road
							   # (only with the race simulation on), and the reset after leaving the road (always)
var race_on := false           # race simulation running (--race, "Configure Race…", set_race): the game's race logic
var cancel_race_btn: Button    # "Cancel Race" beside "Configure Race…": enabled only while a race runs
var race_start := RaceStart.new()  # race clock, start countdown and lights, start camera (race simulation only)
var race := RaceOrder.new()    # the race's standings: laps, race order, finish and lap times of every racer (race_order.gd)
var race_laps := RaceOrder.LAPS_DEFAULT   # circuits: laps of a race (race setup "Laps", --laps=<n>; free driving: no limit)
var race_ticks := 0            # physics ticks since the race's start (its time without the race simulation)
var results: RaceResults       # the results table after the player's finish (results.gd)
var results_shown := false     # opened once per race
var crash_cam := CrashCamera.new()  # the game's camera mode logic around a crash: modes 13, 10 / 11 (crash_camera.gd)
var scene_light: SceneLight   # Reloaded: sun, ambient, bloom, haze per track and their panel rows (scene_light.gd)
var sun: DirectionalLight3D  # = scene_light.sun
var car_shade: CarShade      # sun or shade around the cars (car_shade.gd)
var post: PostFx              # Reloaded: anti-aliasing, ambient occlusion, eye adaptation, colour grade (post_fx.gd)
var sdfgi: Sdfgi             # Reloaded: dynamic global illumination (sdfgi.gd, --nosdfgi)
var track_mat := TrackMaterial.new()   # Reloaded: the track shader, emissive lights, far glow (track_material.gd)
var remastered := RemasteredMaterial.new()     # Reloaded: the optional Remastered (remastered_material.gd, --remastered)
var remastered_props := RemasteredProps.new()  # ... its 3D roadside props (remastered_props.gd)
var remastered_ocean := RemasteredOcean.new()  # ... its sea (remastered_ocean.gd)
var remastered_rails := RemasteredRails.new()  # ... its guard rails and fences (remastered_rails.gd)
var remastered_scatter := RemasteredScatter.new()  # ... its bushes and rocks on the slopes (remastered_scatter.gd)
var remastered_posts := RemasteredPosts.new()  # ... its delineator posts along the road's edges (remastered_posts.gd)
var remastered_smooth := RemasteredSmooth.new()  # ... its smooth terrain normals (remastered_smooth.gd)
var remastered_grass := RemasteredGrass.new()  # ... its grass tufts on the verges (remastered_grass.gd)
var remastered_forest := RemasteredForest.new()  # ... its forest in place of the painted tree walls (remastered_forest.gd)
var remastered_horizon := RemasteredHorizon.new()  # ... its distant landscape beyond the track's terrain (remastered_horizon.gd)
var reimagined := ReimaginedWorld.new()      # Reloaded: the optional Reimagined look, a completely new world around the road (reimagined_world.gd, --reimagined)
var track_water := TrackWater.new()    # Reloaded: the painted sea / lake as water to the horizon (track_water.gd, --nosea)
var track_overlaps := TrackOverlaps.new()   # Reloaded: where far road parts overlap, only the camera's leg
var track_lights: TrackLights  # Reloaded: lights at the lamps painted into the tunnels (track_lights.gd)
var car_lights: CarLights      # Reloaded: the car's headlights, tail and brake lights (car_lights.gd)
var horizon_mirror_mode := "auto"      # game panel "Horizon mirror" (--horizonmirror=auto|on|off, HORIZON_MIRROR)
var horizon_key := ""                  # "<T>" or "<T>/<V>" of the horizon shown (_set_horizon)
var horizon_json_mirror := false       # its <T>_horizon.json "mirror" flag
var opponents: Array = []              # Opponent: the AI cars (opponent.gd, ai_driver.gd): --opponent=<CAR> one (a duel),
                                       # --field / --opponents= / race setup "Single race" up to 7; in race order (car 1 ... 7)
var opponent: Opponent:                # the first opponent (the duel's; the panel, the F3 text, the AI lines label)
	get: return opponents[0] if not opponents.is_empty() else null
## A single race's field (--field, race setup "Single race"): the 8 racers in the game's car order; the 7 other than the
## player's car are the opponents.
const FIELD_CARS := ["TSUPRA", "LDIABL", "P911", "CZR1", "F512TR", "DVIPER", "ANSX", "MRX7"]
var collision := CarCollision.new()     # car-to-car collisions (car_collision.gd), every pair, only with opponents or traffic on a road
var traffic := Traffic.new()           # road traffic on the open roads (traffic.gd, docs/TRAFFIC.md); both densities 0 = off
var traffic_own := Traffic.DENSITY_OWN_DEFAULT   # cars per km in the player's direction / oncoming (race setup, panel
var traffic_onc := Traffic.DENSITY_ONC_DEFAULT   # Driving -> "Road traffic", --traffic=<n> both, --traffic-own=, --traffic-oncoming=);
                                       # headless runs (the checks) default to 0 so their references stay as they were
var traffic_own_cli := -1.0            # --traffic= / --traffic-own=: this value stays when the track changes (-1: not given)
var traffic_label: Label
var traffic_slider: HSlider            # the player's direction
var traffic_onc_label: Label
var traffic_onc_slider: HSlider        # oncoming
var traffic_scene := ""                # --trafficscene=pass|queue: a staged scene in front of the player (screenshots)
var shot_when := ""                    # --shotwhen=pass|queue: with --shot, shoot when a traffic car passes beside the one it
                                       # passes on the oncoming lane / when two traffic cars stand in a queue
var lockstep := false                  # this frame: player and opponents ticked together with the collisions (_simulate)
var rubber_band := true                # the opponent's rubber band (AiDriver.rubber; --norubber, race setup checkbox)
var defend := AiTactics.DEFEND_DEFAULT   # the opponent closes the door against an attack (not in the tactics yet; --nodefend, race setup)
var race_setup: RaceSetup              # "Configure Race…" popup (race_setup.gd)
var loading: Loading                   # the loading overlay and the steps of a load (loading.gd, run_load)
var load_stepped := DisplayServer.get_name() != "headless"   # loads yield between their steps (--loadsteps forces it headless)
var load_ms := 0                       # time of the last load (run_load, ms)
signal load_finished                   ## a load (run_load) is done, before the first tick after it
var render_scale := 1.0                # game panel "Render scale" (--renderscale=<f>, 0.5 ... 1): 3D resolution × f
# Reloaded: drive log (telemetry), one CSV line per physics tick (--drivelog[=<path>], physics panel "Drive log", key W).
# Armed (those three are one state, owner 2026-12-09) it records only races: a new file from each race start (the race
# fresh, nothing ticked yet: _drivelog_race_fresh) to the race's end (finish, R, race off, a new track or car) or W.
var drivelog_armed := false            # W / checkbox / --drivelog: record every race from its start
var drivelog_target := ""              # --drivelog=<path>: the first file; later ones <name>_2.<ext>, _3 ... ("" = user://)
var drivelog_files := 0                # files started for drivelog_target in this session
# No effect on the physics: it only reads the car after each tick (car.ticked) and the inputs of the frame.
const DRIVELOG_FLUSH := 900            # buffered lines (30 s of ticks) before they are written
var drivelog_file: FileAccess = null   # open while recording to a file
var drivelog_on := false               # logging: into drivelog_buf, to drivelog_file once it is open (pre-roll: not yet)
var drivelog_path := ""                # absolute path of the file being written
var drivelog_buf := PackedStringArray()
var drivelog_tick := 0                 # ticks since the log was started
var drivelog_in := [0.0, 0.0, 0.0, 0]  # throttle, brake, steer input of the frame, shift key of the tick (_simulate, _tick_shift)
var drivelog_check: CheckBox
# with opponents also their state, racecraft's plan and the player against it per tick, '#ev' event lines, '#path' snapshots
# of the planned path, and markers (key Q: '#mark'); verify/replay_log.gd rebuilds the race from it (docs/AI_DRIVER.md
# "Drive log")
const DRIVELOG_OPP := 1                # opponent column groups o0_ ... at least (more opponents: one group each)
var drivelog_groups := DRIVELOG_OPP    # groups of the running log (from its begin)
var drivelog_pend := ""                # lockstep: the player's part of this tick's line (car.ticked), finished after the collisions
var drivelog_frame := 0                # drawn frames with a lockstep (the opponents' prepare(): column frame)
var drivelog_prev: Array = []          # per opponent: last tick's values the events compare against (_drivelog_events)
var drivelog_race := {}                # race clock, player finish: the same for the race events
var drivelog_marks := 0
var mark_label := Label.new()          # short confirmation of the marker key (top centre)
var mark_hide := 0.0                   # s left to show it

## How the game maps its horizon picture (toolkit/docs/EXE.md "Horizon"; read from the code, not compared in game).
## Horizontally the picture is a cylinder panorama: image x = heading × 1280 px / full turn (EXE 0x4a8f0,
## column table 0x49a78), heading 0 = TRI +z, growing towards TRI +x; the picture repeats after its width.
## The width-per-turn value comes from <T>_horizon.json (span_deg); this is the fallback without the JSON.
const HORIZON_PX_PER_TURN := 1280.0
## Vertically the game does not project: it draws the rows flat on the screen, HORIZON_ROW_SCALE screen
## rows per image row at 640x480 (EXE 0x14191), with the shape's centre row on the projected horizon line.
## The angle of a row therefore depends on the game's field of view: the chase views use view object 1
## (data 0xe8e08, 96 degrees across the 640 px width, square pixels; the cockpit uses 85, data 0xe8de8).
## Static reading, see toolkit/docs/EXE.md "Camera". The panorama uses rows = tan(elevation) × f / scale.
const HORIZON_GAME_FOV_DEG := 96.0        # = GAME_CAM_FOV_DEG; per view: _set_horizon_scale
const HORIZON_GAME_WIDTH := 640.0
const HORIZON_ROW_SCALE := 2.0
## Fallback for the row on the true horizon if <T>_horizon.json is missing (fraction of the height).
const HORIZON_ROW_FALLBACK := 0.8
## Circuits (tr1 ... tr7, horizon table +0x38 = 1) draw the picture on a 3D ring (EXE 0x4ace8) and ignore the
## shape's centre row: each ring quad (image rows 1 ... h-2, uv built at 0x4a741) is stretched in screen space
## from the projected ring line − (hi − lo) to + (hi + lo) rows of 480 (0x4ae07 ... 0x4b067, turned by the
## camera roll), lo = table +0x3c, hi = table +0x40 (112 for all). So the picture always covers 2 × hi = 224
## screen rows whatever its height, and the ring line (on the horizon) falls on image row
## 1 + (h − 3) × (hi − lo) / (2 hi). The JSON's horizon_row (the shape's y centre) is wrong there: 0 on TR6/TR7
## (picture entirely below the horizon, hidden by the ground), 222 of 250 on TR3 (far too high).
## <T>_horizon.json may carry ring_lo / ring_hi itself; else these values from the EXE table (data 0xec5dc) apply.
const HORIZON_RING_LO := {"TR1": -60, "TR2": -80, "TR3": -20, "TR4": -100, "TR5": -50, "TR6": -20, "TR7": -50}
const HORIZON_RING_HI := 112
## Mirrored horizons (Reloaded override, on top of <T>_horizon.json "mirror"; the JSON's flag comes from the EXE's
## per-track table, true for TR3, TR5, TR7 only). Key "<T>" or "<T>/<V>" like SceneLight.LIGHT_SCENE. The T pictures of CL3, TR1
## and TR2 have HALF a sun cut exactly at the left edge (x = 0): drawn plainly, half a disc sits at the seam
## (heading 0 and 180); mirrored, the two halves meet as one whole sun at heading 0. They were clearly made to be
## mirrored, but the game's mechanism for these T pictures is not found in the EXE yet (toolkit docs/EXE.md "Horizon",
## the T variant does not pick another table entry), so this is an override. TR6 T (no half sun, the sunset glow
## behind the buttes in the middle): mirrored by Sebastian's decision (2026-12-05), so its plain seams at heading 0
## and 180 (dark left edge against the brighter right edge) close; the glow keeps its place in the first half. Panel "Horizon mirror" Auto / On / Off
## (--horizonmirror=auto|on|off): Auto = JSON flag, then this table; On / Off force it for the horizon shown.
const HORIZON_MIRROR := {"CL3/T": true, "TR1/T": true, "TR2/T": true, "TR6/T": true}
const HORIZON_MIRROR_MODES := ["auto", "on", "off"]


## Skid marks (Reloaded drawing; the skid condition is the game's, 0x671dc, plus rolling tracks on loose ground):
## skid_marks.gd (SkidMarks), one ring buffer
## for every car; the player's live strips under this key (the opponents': Opponent.skid_key).
const SKID_KEY := "player"

## Camera: the game's views (toolkit/docs/EXE.md "Camera" and "Cockpit view"; static reading of the EXE, not compared
## in game). Mode table at data 0xe80f0, 0x58 bytes per mode: +0 view object (fov), +4 offset x/y/z in
## metres in the car's frame (y up, z forward; the game's x is to the right: the cockpit's -0.4 m is the
## driver's seat on the left, the wheel is centred in the dashboard art), +0x18 behaviour type, +0x2c easing
## shift. In a race the view key cycles 0, 1, 2, 3 (table +0x24), then 10 (a move back into the seat) and 0;
## Reloaded's key C cycles 0, 1, 2, 3 without the transition.
## Modes 0 and 1 are type 0: the offset is turned by the car's pitch, heading and roll, and the camera looks
## with the car's angles (0x13780 ... 0x1387c, 0x140ef). The game adds two small pitch/roll offsets (camera
## +0x5c/+0x64: car +0x365/+0x369 and a shake on rough ground, 0x316af) that Reloaded leaves out.
## Only mode 0 draws the dashboard (0x5c00d) and the mirror (table +0x38 -> camera +0x68, 0x5be1c).
## Modes 2 and 3 are type 3: the offset is turned by the car's pitch and roll and by a heading that follows
## the car's heading by 1/8 per update (shift 3, 0x13cd1); the camera looks along that heading, pitched
## 1.25 × the car's pitch (0x1409c), rolled with the car. No look-at point, so on a level road the horizon
## is on the row of the projection centre.
## Projection centre (toolkit/docs/EXE.md "Camera", "Projection"): the centre of the view record's rectangle
## (0x83c5b: [0x17a28] = x + w/2, [0x17a2c] = y + h/2; read back in 0x1486c and used by 0x83bec/0x83c06).
## The view object's config (+0xc) picks the record: fov 96 (0xe8e08) -> config 1 + [0x4c30c] -> record 3 at
## 640x480 (data 0xe88e0: 640x384 at row 32) -> centre row 32 + 192 = 224. fov 85 (0xe8de8, cockpit) ->
## config 0 -> record 0 (data 0xe8868: 640x480 at row 0), whose y is set per car by 0x147cf ... 0x14855:
## y = trunc((PBS 0x370 - 108) × 480 / 200) -> centre row 240 + y (Viper 76: 164, 34 % from the top).
## The same routine writes PBS 0x36c into the cockpit's eye height (mode 0 and 10 offset y, 0x147be/0x147c4).
## Entries: name, offset in the Reloaded frame (x left, y up, z forward), fov across the 640 px width,
## projection centre row on the 640x480 screen (cockpit: replaced by the car's value, cockpit_centre_row()).
const GAME_CAMS := [
	["Game: cockpit (mode 0)", Vector3(0.4, 0.9, 0.0), 85.0, 240.0],
	["Game: in-car, centre (mode 1)", Vector3(0.0, 0.9, 0.0), 96.0, 224.0],
	["Game: chase, near (mode 2)", Vector3(0, 1.7, -4.0), 96.0, 224.0],
	["Game: chase, far (mode 3)", Vector3(0, 2.8, -6.2), 96.0, 224.0],
]
const CAM_COCKPIT := 0
const CAM_IN_CAR := 1
## Without a dashboard export the cockpit view falls back to this mode.
const CAM_COCKPIT_FALLBACK := 3
## Row of GAME_CAMS with view object 1 (fov 96, centre row 224): also the projection of modes 10, 11 and 13.
const CAM_CHASE_VIEW := 2
## View objects (data 0xe8de8 fov 85, 0xe8e08 fov 96): the angle across the 640 px width of 640x480 with
## square pixels (the projection 0x83b5c scales x and y by the same 320 / tan(fov / 2)). Reloaded keeps
## the game's vertical angle (Hor+): 2 × atan(tan(48°) × 480 / 640) = 79.6° at any aspect ratio. In the
## cockpit view the angle is fitted to the 4:3 dashboard instead (the same unless the window is taller than 4:3).
## The camera uses an off-centre frustum (Camera3D frustum_offset) so that the projection centre lands on the
## game's row of the 4:3 frame (_game_projection).
const GAME_CAM_FOV_DEG := 96.0
## Rear-view mirror: view object 0xe8e28, fov 70 (taken across the mirror rectangle's width), looking back
## from the cockpit camera. NOT CONFIRMED: the position of the mirror camera (camera +0xb8 matrix, not traced;
## Reloaded uses the driver's eye) and that the picture is reversed left to right like a real mirror.
const MIRROR_FOV_DEG := 70.0
const GAME_CAM_EASE := 1.0 / 8.0        # heading easing per update (table +0x2c = 3)
## The camera routine 0x136b0 runs once per world step (0x51f0f, after the crash camera check 0x6324c; static
## reading), and also from the frame routine 0x5bc40 under the flags [0x65c8c] / [0x63e1c] (not traced when).
## Reloaded eases per 30 Hz tick.
const GAME_CAM_RATE := 30.0
const GAME_CAM_PITCH_SCALE := 1.25
## Old Reloaded camera (smoothed heading, 9 m behind, 3.5 m up, looking at a point 4 m ahead).
const OLD_CAM_FOV := 65.0
## Look back (Reloaded only, not in NFS SE; panel checkbox "Look back with B", default on): while B is held the
## chase views (modes 2, 3 and the old Reloaded camera) turn 180° about the car, offset and view heading together
## like the camera pan, in LOOK_BACK_TIME with smoothstep easing; releasing B turns back the same way, from
## wherever the turn is (look_back_t runs linearly between 0 and 1, the angle is PI × smoothstep of it). Modes 2
## and 3 blend into a camera rigid in the car frame (always the offset's height above the car, same angle to it;
## chase_pose). `--lookback` holds it from the start (screenshots). The views
## from the driver's seat (cockpit, in-car) cut at once to a rear bumper camera instead: in the car's frame
## (heading, pitch, roll, no easing), BUMPER_CAM_HEIGHT above the road and BUMPER_CAM_GAP behind the rear end
## (half the model box length, else half the PBS length), looking backwards with the chase views' projection
## (fov 96, centre row 224); no dashboard and no mirror while it is on. Camera only: car, physics and the sound
## view are untouched.
const LOOK_BACK_TIME := 0.10
const BUMPER_CAM_HEIGHT := 0.8
const BUMPER_CAM_GAP := 0.1

## Sky shader: heading -> u (repeating, optionally every second width mirrored), tan(elevation) -> row.
## Above the picture the colour of its first pixel, below it the colour of its last pixel, as in the game
## (EXE 0x4a94a, 0x4a9a2). A sky has no position, so there is no parallax.
## Not in the game: the game draws the rows flat, so the picture's top edge is a straight line. Mapped onto
## constant elevations it becomes a curve, which shows as a hard arc near the top of a wide view where the
## first row differs from the fill colour. Reloaded fades the rows of the top HORIZON_TOP_FADE_DEG degrees
## of the picture into the fill colour; the mapping itself is unchanged.
const HORIZON_TOP_FADE_DEG := 4.0
const HORIZON_SHADER := """
shader_type sky;
uniform sampler2D horizon : source_color, filter_linear, repeat_enable;
uniform vec3 top_color : source_color;
uniform vec3 bottom_color : source_color;
uniform float widths_per_turn = 2.0;
uniform bool mirror = false;
uniform float rows_per_tan = 174.6;
uniform float horizon_row = 105.0;
uniform float height = 130.0;
uniform float top_fade_rows = 0.0;
// Reloaded horizon fog (SceneLight.apply_horizon_fog, LIGHT_SCENE "horizon_fog"): the picture mixed towards the
// haze colour, fog_amount at and below eye level, fading out over fog_fall degrees of elevation. 0 = off (unchanged)
uniform vec3 fog_color : source_color;
uniform float fog_amount = 0.0;
uniform float fog_fall = 15.0;
// Reloaded horizon haze (LIGHT_SCENE "horizon_haze"): the picture's painted ground band in the track's own haze, haze_amount
// from picture row haze_rows.y down, none above row haze_rows.x. 0 = off (unchanged)
uniform float haze_amount = 0.0;
uniform vec2 haze_rows = vec2(0.0, 1.0);
// Reloaded sun haze (SceneLight.apply_sun_haze, LIGHT_SCENE "sun_haze"): the haze glowing towards the low sun goes on in the
// picture, with the colour the 3D fog has in that direction
uniform vec2 sun_haze = vec2(0.0, 10.0);                 // amount straight at the sun, fall (degrees); 0 = off (unchanged)
uniform vec3 sun_haze_base = vec3(0.0);                  // the haze's colour, the sun's part, the sun's direction
uniform vec3 sun_haze_col = vec3(0.0);
uniform vec3 sun_haze_dir = vec3(0.0, 1.0, 0.0);
uniform vec4 gi_tint = vec4(1.0, 1.0, 1.0, 0.0);   // SDFGI only (sdfgi.gd): colour of the sky's light in the radiance map, a = 0: as drawn
uniform float gi_low = 1.0e6;   // ... and the most luminance it has below the horizon there

vec3 sun_hazed(vec3 c, vec3 d) {
	float lobe = pow(max(dot(d, sun_haze_dir), 0.0), 4.0);       // its square = Godot's fog_sun_scatter lobe (^8)
	float el = degrees(atan(d.y, max(length(d.xz), 1e-5)));
	return mix(c, sun_haze_base + sun_haze_col * lobe * lobe, sun_haze.x * lobe * exp(-max(el, 0.0) / sun_haze.y));
}

void sky() {
	// Reloaded frame = TRI (-x, y, z): game heading 0 looks along +z and grows towards TRI +x = Reloaded -x
	float u = atan(-EYEDIR.x, EYEDIR.z) / TAU * widths_per_turn;
	if (mirror) {
		float t = fract(u * 0.5) * 2.0;
		u = t < 1.0 ? t : 2.0 - t;
		// the fold is at the picture's edges: keep the linear filter off the repeat wrap there, or it blends
		// in the opposite edge column and draws a thin line at the fold
		float half_texel = 0.5 / float(textureSize(horizon, 0).x);
		u = clamp(u, half_texel, 1.0 - half_texel);
	}
	float row = horizon_row - EYEDIR.y / max(length(EYEDIR.xz), 1e-5) * rows_per_tan;
	if (row <= 0.5) {
		COLOR = top_color;
	} else if (row >= height - 0.5) {
		COLOR = bottom_color;
	} else {
		vec4 c = texture(horizon, vec2(u, row / height));
		vec3 col = mix(top_color, c.rgb, c.a);   // index 255 of the few keyed pictures shows the fill colour
		// Reloaded only: the top rows fade into the fill colour (HORIZON_TOP_FADE_DEG in main.gd)
		COLOR = row < top_fade_rows ? mix(top_color, col, smoothstep(0.5, top_fade_rows, row)) : col;
	}
	float fog = 0.0;
	if (fog_amount > 0.0) {
		float el = degrees(atan(EYEDIR.y, max(length(EYEDIR.xz), 1e-5)));
		fog = fog_amount * (1.0 - smoothstep(0.0, fog_fall, el));
	}
	if (haze_amount > 0.0 && !AT_CUBEMAP_PASS) {     // not in the radiance map: the scene's light (SDFGI) stays as it is
		// sky, clouds and snow showing between or above the painted trees have more blue than the haze: they keep their colour
		float band = smoothstep(haze_rows.x, haze_rows.y, row) * (1.0 - smoothstep(fog_color.b, 2.0 * fog_color.b, COLOR.b));
		fog = max(fog, haze_amount * band);            // the larger one: a fog zone's amount already holds the haze under it
	}
	if (fog > 0.0) COLOR = mix(COLOR, fog_color, fog);
	if (sun_haze.x > 0.0 && !AT_CUBEMAP_PASS) COLOR = sun_hazed(COLOR, EYEDIR);   // not in the radiance map: light and reflections stay
	if (AT_CUBEMAP_PASS && EYEDIR.y < 0.0) COLOR *= min(1.0, gi_low / max(dot(COLOR, vec3(0.2126, 0.7152, 0.0722)), 1e-5));
	if (AT_CUBEMAP_PASS) COLOR = mix(COLOR, gi_tint.rgb * dot(COLOR, vec3(0.2126, 0.7152, 0.0722)), gi_tint.a);
}
"""

# param, min, max, step, label, from PBS?
const PARAMS := [
	["mass", 600.0, 2500.0, 1.0, "Mass kg (0x008)", true],
	["front_share", 0.3, 0.7, 0.01, "Front weight share (0x000/0x004)", true],
	["wheelbase", 2.0, 3.2, 0.01, "Wheelbase m (0x040)", true],
	["weight_transfer", 0.0, 1.5, 0.01, "Weight transfer (0x024)", true],
	["grip_front", 0.5, 6.0, 0.01, "Front grip (0x2DC)", true],
	["grip_rear", 0.5, 6.0, 0.01, "Rear grip (0x2E0)", true],
	["curve_scale_front", 0.3, 1.8, 0.01, "Front grip curve × (0x374)", true],
	["curve_scale_rear", 0.3, 1.8, 0.01, "Rear grip curve × (0x574)", true],
	["lat_max", 5.0, 40.0, 0.1, "Max. lateral accel. (0x31C)", true],
	["efficiency", 0.2, 1.5, 0.01, "Drivetrain efficiency (0x03C)", true],
	["drive_scale", 100.0, 1500.0, 1.0, "Drive force scale (0x328)", true],
	["final_drive", 2.0, 5.5, 0.01, "Final drive (0x05C)", true],
	["front_drive", 0.0, 1.0, 0.01, "Front drive share (0x018)", true],
	["brake_front", 0.3, 0.9, 0.01, "Front brake bias (0x01C)", true],
	["brake_max_low", 5.0, 60.0, 0.1, "Max. brake <27 m/s (0x028)", true],
	["drag", 0.05, 1.5, 0.01, "Drag (0x034)", true],
	["top_speed", 40.0, 110.0, 0.1, "Top speed m/s (0x038)", true],
	["engine_brake", 0.0, 60.0, 1.0, "Engine braking (0x368)", true],
	["steer_step_kbd", 1.0, 16.0, 1.0, "Keyboard steering step (0x300)", true],
]


func _ready() -> void:
	# Godot hands _process at most max_physics_steps_per_frame physics steps of time (8 / 60 = 0.133 s): the only cap of
	# the car ticks one frame catches up after a stall (_simulate). push_error, not assert: it must show in release too.
	if float(Engine.max_physics_steps_per_frame) / Engine.physics_ticks_per_second > 0.15:
		push_error("main.gd: max_physics_steps_per_frame %d / physics_ticks_per_second %d = %.3f s > 0.15 s: a stalled frame catches up that many car ticks at once" % [
			Engine.max_physics_steps_per_frame, Engine.physics_ticks_per_second,
			float(Engine.max_physics_steps_per_frame) / Engine.physics_ticks_per_second])
	_setup_input()
	_build_world()
	snd = CarSound.new(); snd.name = "sound"; body.add_child(snd); snd.attach(car)   # stays when the body is rebuilt
	SoundBuses.apply_cmdline(OS.get_cmdline_user_args())   # --vol-<group>=<percent>
	CarSound.field_db = 0.0                                 # static: no budget left from an earlier instance
	ai_lines.visible = "--ailines" in OS.get_cmdline_user_args(); add_child(ai_lines)
	traffic.name = "traffic"; add_child(traffic)
	var probing := false                    # --perf / --flicker place the car themselves (no ticks): no traffic there unless asked for
	for a in OS.get_cmdline_user_args(): probing = probing or a.get_slice("=", 0) in ["--perf", "--flicker"]
	if DisplayServer.get_name() == "headless" or probing: traffic_own = 0.0; traffic_onc = 0.0
	var seed_fixed := DisplayServer.get_name() == "headless"   # headless: Traffic's fixed seed (reproducible)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--traffic="): traffic_own = clampf(float(a.substr(10)), 0.0, Traffic.DENSITY_MAX); traffic_onc = traffic_own; traffic_own_cli = traffic_own
		if a.begins_with("--traffic-own="): traffic_own = clampf(float(a.substr(14)), 0.0, Traffic.DENSITY_MAX); traffic_own_cli = traffic_own
		if a.begins_with("--traffic-oncoming="): traffic_onc = clampf(float(a.substr(19)), 0.0, Traffic.DENSITY_MAX)
		if a.begins_with("--trafficseed="): traffic.seed_ = int(a.substr(14)); seed_fixed = true
		if a.begins_with("--trafficscene="): traffic_scene = a.substr(15)
		if a.begins_with("--shotwhen="): shot_when = a.substr(11)
	traffic.density_own = traffic_own; traffic.density_onc = traffic_onc
	traffic.random_seed = not seed_fixed   # every race start its own traffic (the seed in the drive log's '# setup')
	_build_ui()
	loading = Loading.new(); loading.name = "loading"; add_child(loading)
	race_end.start = race_start; game_hud.start = race_start
	race_end.race = race; game_hud.race = race; debug_map.race = race; results.race = race
	car.ticked.connect(_on_car_tick)       # the game's world step after the car: crash camera (0x6324c, 0x136b0)
	car.ticked.connect(_drivelog_line)     # drive log (no-op unless logging)
	_scan_cars()
	# a track or opponents: one load (run_load: in steps with the loading overlay in a window, in one go headless)
	var loads := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--variant="): variant = a.substr(10).to_upper()   # texture variant T / R (with --track)
		if a == "--loadsteps": load_stepped = true                       # stepped loads also headless (checks)
		if a.begins_with("--shotload="): loading.shot_step = int(a.substr(11))   # with --shot=: the overlay at this step
		if a.begins_with("--shot="): loading.shot_path = a.substr(7)
		for o in ["--track=", "--opponent=", "--opponents=", "--field"]: loads = loads or a.begins_with(o)
	if loads:
		_load_begin()
		var pcar := ""; var has_track := false; var ids: Array = []
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--car="): pcar = a.substr(6).to_upper()
			if a.begins_with("--track="): has_track = a.substr(8) in track_names
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--opponent="): ids.append(a.substr(11).to_upper())
			if a == "--field": ids = field_cars(pcar)
			if a.begins_with("--opponents="): ids = Array(a.substr(12).to_upper().split(",", false)).slice(0, 7)
		load_plan(has_track, false, ids, RaceSetup.STRENGTH_DEFAULT, not "--norubber" in OS.get_cmdline_user_args())
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="): shot_frames = 0; car.start_in_gear = true; car.reset()   # scripted runs start in D
		if a == "--manual": gearbox_check.button_pressed = false                            # manual gearbox
		if a == "--auto": gearbox_check.button_pressed = true                               # automatic gearbox
		if a.begins_with("--seg="): shot_seg = int(a.substr(6))
		if a.begins_with("--oppahead="): shot_opp_ahead = int(a.substr(11))
		if a == "--nopanel": ui_panel.visible = false; phys_panel.visible = false
		if a == "--physics": phys_panel.visible = true                                     # open the physics panel
		if a.begins_with("--laps="): set_laps(int(a.substr(7)))                            # circuits: laps of a race
		if a == "--race": set_race(true)                                                   # race simulation on
		if a == "--stand": shot_stand = true
		if a == "--print-fps": DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		if a == "--brake": shot_brake = true
		if a.begins_with("--speed="): shot_speed = float(a.substr(8)) / 3.6
		if a.begins_with("--shotlat="): shot_lat = float(a.substr(10))
		if a.begins_with("--shotair="): shot_air = int(a.substr(10))
		if a.begins_with("--steer="): shot_steer = float(a.substr(8))
		if a.begins_with("--shotframe="): shot_at = int(a.substr(12))
		if a.begins_with("--release="): shot_release = int(a.substr(10))
		if a.begins_with("--shotgo="): shot_go = int(a.substr(9))
		if a.begins_with("--lat="): shot_d = float(a.substr(6))
		if a.begins_with("--pauseat="): shot_pause = int(a.substr(10))
		if a.begins_with("--trailcam="): trail_cam = float(a.substr(11))
		if a.begins_with("--trailup="): trail_up = float(a.substr(10))
		if a.begins_with("--clip="): shot_clip = int(a.substr(7)); shot_frames = 0; car.start_in_gear = true; car.reset()
		if a.begins_with("--steerticks="): shot_steer_ticks = int(a.substr(13))
		if a.begins_with("--steerseq="):
			for e in a.substr(11).split(","): shot_steer_seq.append(Vector2(float(e.get_slice(":", 0)), float(e.get_slice(":", 1))))
		if a.begins_with("--handbrake="): shot_handbrake = int(a.substr(12))
		if a.begins_with("--launch="): shot_launch = int(a.substr(9))
		if a.begins_with("--pan="): pan_slider.value = float(a.substr(6))   # camera pan in degrees
		if a == "--lookback": look_back_hold = true; look_back_t = 1.0       # look back as if B were held
		if a.begins_with("--hudscale="): hud_scale_slider.value = float(a.substr(11))   # tachometer + map size
		if a.begins_with("--car="):        # start with this car, e.g. -- --car=CZR1
			var ci := car_files.find(a.substr(6).to_upper() + ".json")
			if ci >= 0: car_select.select(ci); _on_car_selected(ci)
		if a.begins_with("--cam="): cam_mode = clampi(int(a.substr(6)), 0, GAME_CAMS.size())   # game mode 0..3, 4 = old
		if a.begins_with("--crashangle="): shot_crash = deg_to_rad(float(a.substr(13)))   # with --seg: towards the right wall
		if a.begins_with("--track="):      # start on a track, e.g. -- --track=AL1
			var i := track_names.find(a.substr(8))
			if i >= 0: track_select.select(i + 1); await track_load(i + 1)
	var strength := RaceSetup.STRENGTH_DEFAULT
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--strength="): strength = clampf(float(a.substr(11)), 0.3, 1.0)   # the opponent's AiDriver.strength
		if a == "--norubber": rubber_band = false                                            # the opponent's rubber band off
		if a == "--nodefend": defend = false                                                 # the opponent does not defend (racecraft)
		if a == "--nolazy": AiDriver.lazy_default = false                                    # the opponent always on its line (no lazy line)
	next_strength = strength; _sync_rubber_panel()          # the panel's strength slider (also without an opponent)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--opponent="):
			await _warm_car(a.substr(11).to_upper(), strength, rubber_band, 0, 1)   # stepped load: its AI parts first
			_add_opponent(a.substr(11).to_upper(), strength)
		# a single race: the 7 cars other than the player's (FIELD_CARS) or the listed ones, on the staggered grid
		if a == "--field": await set_field(field_cars(), strength, rubber_band, defend)
		if a.begins_with("--opponents="): await set_field(Array(a.substr(12).to_upper().split(",", false)), strength, rubber_band, defend)
	if "--racesetup" in OS.get_cmdline_user_args(): race_setup.open()   # the "Configure Race…" popup open (screenshots)
	if shot_launch >= 0: car.start_in_gear = false; car.reset(); _player_grid()   # --launch: from N (after --shot / --clip)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--fxbench="):
			var bt := a.substr(10).split(",")
			bench_ticks = Vector2i(int(bt[0]), int(bt[1]))
	for a in OS.get_cmdline_user_args():
		if a == "--perf" or a.begins_with("--perf="):      # the render cost probe (perf_probe.gd); with --seg
			perf = PerfProbe.new(self); perf.seg = maxi(shot_seg, 0); perf.driving = not shot_stand
			if shot_speed > 0.0: perf.speed = shot_speed
			shot_frames = 0; shot_clip = 1 << 30; car.start_in_gear = true
			if shot_stand: shot_speed = 0.0
		if a == "--flicker" or a.begins_with("--flicker="):   # the flicker probe (src/debug/flicker_probe.gd); with --seg
			flicker = FlickerProbe.new(self); flicker.seg = maxi(shot_seg, 0)
			shot_frames = 0; shot_clip = 1 << 30; car.start_in_gear = true; shot_speed = 0.0
	if bench_ticks.y >= 0:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	if shot_seg >= 0: _start_at(shot_seg)
	if traffic_scene != "": _stage_traffic(traffic_scene)
	for a in OS.get_cmdline_user_args():
		if a == "--drivelog": set_drivelog_armed(true)                    # armed, default files in user://
		elif a.begins_with("--drivelog="): drivelog_target = a.substr(11); set_drivelog_armed(true)   # armed, this file first
	cam_select.select(cam_mode)
	crash_cam.reset(car, mini(cam_mode, CAM_COCKPIT_FALLBACK))
	if loads: await _load_end()
	else: _warm_up()                     # the test ground: nothing loads

# --- loads in steps (loading.gd) ---

## The loading overlay's weights of the main parts (s when not cached, about; AiDriver.WARM_COST the AI's).
const LOAD_TRACK := 1.0
const LOAD_CAR := 0.3
const LOAD_MODEL := 0.2
const LOAD_WARM := 0.2
const WARM_FRAMES := 2             # drawn frames of _warm_up (a particle system is processed one frame after its first draw)

## Runs `job` (a function of main.gd / race_setup.gd that loads through track_load, set_field, set_opponent, ...) as
## one load: in a window in steps with the loading overlay (load_stepped; the scene tree paused meanwhile: no physics
## tick, no input on the car or the panels, the race countdown starts after it), headless in one go as before. A
## request while a load runs is ignored (returns false). Await it for its end.
func run_load(job: Callable) -> bool:
	if not _load_begin(): return false
	await job.call()
	await _load_end()
	return true

## Begins a load (false: one runs already). Stepped: the tree paused until _load_end.
func _load_begin() -> bool:
	if loading.active: return false
	set_paused(false)                  # a load ends the pause
	loading.begin(load_stepped)
	if load_stepped: get_tree().paused = true
	return true

## Ends the load: stepped, one more frame (a short one, so the first tick after it does not see the last step's
## time) and the tree runs again. --shotload: quits once the overlay has been saved.
func _load_end() -> void:
	if loading.stepping:
		await _warm_up()
		await get_tree().process_frame
		get_tree().paused = false
	load_ms = loading.end()
	load_finished.emit()
	if loading.stepping and loading.steps > 0:
		print("Loading: %d ms, %d steps, %d frames drawn" % [load_ms, loading.steps, loading.yields])
	if AiCache.hits + AiCache.writes + AiCache.bad > 0:
		print("AI cache: %d entries read, %d written, %d ignored (so far; %s)" % [AiCache.hits, AiCache.writes, AiCache.bad, AiCache.root])
	if loading.shot_taken: get_tree().quit()

## What the race would set up at its first use, prepared at the end of a load (after a car change too): the HUD's glyphs, the
## particle effects, the first skid mark, every car's lights (docs/SETUP.md "Loading"). The last three are drawn for
## WARM_FRAMES frames by the main view and the mirror (the pipelines depend on the viewport's settings) without anything to
## see, so it works with or without the overlay and with the tree paused or not. Nothing headless.
func _warm_up() -> void:
	if DisplayServer.get_name() == "headless": return
	await loading.step("Effects…", LOAD_WARM, false)
	game_hud.warm_up()
	_warm_effects(true)
	for i in WARM_FRAMES: await get_tree().process_frame
	_warm_effects(false)

func _warm_effects(on: bool) -> void:
	fx.warm_up(on); skids.warm_up(on)
	car_lights.warm_up(on, cam.global_transform)
	for o: Opponent in opponents:
		if o.lights != null: o.lights.warm_up(on, cam.global_transform)
	if cockpit.loaded():                 # the mirror: its size and environment; seen or not, _update_camera sets it again
		_update_mirror(); mirror_cam.transform = cam.transform
		_mirrors_on(on)

## A car's PBS JSON from gamedata/cars/ ({} if there is none).
func car_pbs(id: String) -> Dictionary:
	var path := GamePaths.car_json(id)
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	return data if typeof(data) == TYPE_DICTIONARY else {}

## The work of a stepped load for the overlay's bar (Loading.plan), before it starts: a track (`track`; `ground`: the
## test ground, no AI on it), the player's car (`car_`), the opponents `ids` (with their model and sound: `models`)
## for `strength` / `rubber` (their AI parts: on the current road what is not cached; on a new track the line and
## profiles, the calibration unless cached). Nothing when not stepping.
func load_plan(track: bool, car_: bool, ids: Array, strength: float, rubber: bool, models := true, ground := false) -> void:
	if not (loading.active and loading.stepping): return
	var wt := (LOAD_TRACK if track else 0.0) + (LOAD_CAR if car_ else 0.0)
	var ai := not ids.is_empty() and not ground and (track or road != null)
	for id: String in ids:
		var pbs := car_pbs(id)
		if pbs.is_empty(): continue
		if models: wt += LOAD_MODEL
		if not ai: continue
		if not track:
			var w := AiDriver.warmer(pbs, road, strength, rubber)
			for part in w.warm_count(): wt += 0.01 if w.warm_cached(part) else float(AiDriver.WARM_COST[part])
		else:
			wt += (0.01 if AiDriver.calibrated(pbs) else float(AiDriver.WARM_COST[0])) + float(AiDriver.WARM_COST[1])
			if rubber: wt += float(AiDriver.WARM_COST[2]) + float(AiDriver.WARM_COST[3])
	if ai and rubber and not AiDriver.calibrated(car.pbs): wt += float(AiDriver.WARM_COST[0])
	loading.plan(wt + (LOAD_WARM if DisplayServer.get_name() != "headless" else 0.0))

## Stepped load: the AI parts of opponent car `id` (k of n) for `strength` / `rubber` on the current road built
## ahead (_warm_pbs). Nothing when not stepping: the sync path builds them in Opponent.set_road.
func _warm_car(id: String, strength: float, rubber: bool, k: int, n: int) -> void:
	if not (loading.active and loading.stepping) or road == null: return
	var pbs := car_pbs(id)
	if not pbs.is_empty(): await _warm_pbs(pbs, k, n, strength, rubber)

## Stepped load: the AI parts of the car `pbs` (opponent k of n) built by a scratch driver (AiDriver.warmer), one step
## each, so the opponent's setup / start_here / rebuild_profiles then finds them in the caches (the same values); after
## the last opponent with the rubber band the player's car's calibration (Opponent.prepare: set_player_car).
func _warm_pbs(pbs: Dictionary, k: int, n: int, strength: float, rubber: bool) -> void:
	if not (loading.active and loading.stepping) or road == null: return
	var w := AiDriver.warmer(pbs, road, strength, rubber)
	var title := "Opponent %d/%d %s" % [k + 1, n, RaceOrder.car_title(str(pbs.get("_name", "car")))]
	for part in w.warm_count():
		var cached := w.warm_cached(part)
		await loading.step("%s: %s…" % [title, AiDriver.WARM_PARTS[part]], 0.01 if cached else AiDriver.WARM_COST[part], not cached)
		w.warm(part)
	if rubber and k == n - 1 and not AiDriver.calibrated(car.pbs):
		await loading.step("Your car %s: calibration…" % RaceOrder.car_title(car.car_name), AiDriver.WARM_COST[0])
		AiDriver.calibrate(car.pbs)

## One more AI opponent (opponent.gd) with the car `id` (the names of --car): the first beside the player on the grid
## (Head To Head); with more (`racers` > 2) the staggered grid of a single race (Opponent.FIELD_SLOTS, set_field).
## `on_road` false: not put on the road yet (set_field does it once all are there). Returns it (null: no such car).
func _add_opponent(id: String, strength := RaceSetup.STRENGTH_DEFAULT, on_road := true) -> Opponent:
	var path := GamePaths.car_json(id)
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	if typeof(data) != TYPE_DICTIONARY:
		status.text += "\nOpponent: no car %s in gamedata/cars/" % id; return null
	var k := opponents.size()
	var o := Opponent.new(); o.name = "opponent" if k == 0 else "opponent%d" % k; add_child(o)
	opponents.append(o)
	o.car_id = id; o.strength = strength
	o.race_start = race_start; o.skids = skids; o.fx = fx
	o.player = car; o.rubber = rubber_band; o.defend = defend; o.traffic = traffic
	o.restarted.connect(_drivelog_restart.bind(o))   # drive log: the start state (no-op unless logging)
	scene_light.coat_sun_changed.connect(o.apply_sky)
	var note := o.load_car(data)
	if note != "": status.text += "\n" + note
	var no_sound := o.load_sound()                   # engine, wind, tyres, crashes and horn in 3D (car_sound.gd)
	if no_sound != "": status.text += "\n" + no_sound
	if on_road: o.set_road(road)
	_sync_rubber_panel()
	return o

## Every opponent removed (their sounds stopped).
func _clear_opponents() -> void:
	for o: Opponent in opponents:
		if o.sound != null: o.sound.silence()     # its voices (car_sound.gd) quiet now, freed with it
		o.queue_free()
	opponents.clear()
	CarSound.field_db = 0.0                         # the budget of a field that is gone

## The cars of a single race against the player's car (`pc`, "" = the selected one): FIELD_CARS without it (7 cars, the
## game's order).
func field_cars(pc := "") -> Array:
	if pc == "":
		pc = car_files[car_select.selected].get_basename() if car_select != null and car_select.selected >= 0 \
			and car_select.selected < car_files.size() else car.car_name
	var out: Array = []
	for id: String in FIELD_CARS:
		if id != pc.trim_suffix("_tuned") and out.size() < 7: out.append(id)
	return out

## A single race (race setup "Single race", --field, --opponents=): the opponents `ids` (car 1 ... 7 of the race, at
## most 7) with one strength, rubber band and defending for all, on the staggered grid of the EXE (Opponent.FIELD_SLOTS:
## car k on slot FIELD_SLOTS[k], node 32 - 2 x slot; the player on slot 7, node 18). An existing field with the same
## cars in the same order is kept (new strength / rubber band as set_opponent). 0 or 1 id: as set_opponent.
func set_field(ids: Array, strength: float, rubber := true, defend_ := AiTactics.DEFEND_DEFAULT) -> void:
	if ids.size() > 7: ids = ids.slice(0, 7)
	if ids.size() <= 1:
		await set_opponent(ids[0] if ids.size() == 1 else "", strength, rubber, defend_); return
	var same := ids.size() == opponents.size()
	for k in opponents.size():
		if same and (opponents[k] as Opponent).car_id != ids[k]: same = false
	rubber_band = rubber; defend = defend_
	# a stepped load (run_load): every car's AI parts first, a frame drawn between them (nothing when not stepping)
	for k in ids.size(): await _warm_car(ids[k], strength, rubber, k, ids.size())
	if not same:
		_clear_opponents()
		for k in ids.size():
			await loading.step("Opponent %d/%d %s: model and sound…" % [k + 1, ids.size(), RaceOrder.car_title(ids[k])], LOAD_MODEL)
			_add_opponent(ids[k], strength, false)
	var racers := 1 + opponents.size()
	for k in opponents.size():
		var o: Opponent = opponents[k]
		o.slot = Opponent.FIELD_SLOTS[k + 1]; o.racers = racers
		if not same or o.strength != strength or o.rubber != rubber or o.road != road:
			o.strength = strength; o.rubber = rubber; o.defend = defend; o.set_road(road)
		else:
			o.defend = defend; o.ai.rc.defend = defend; o.restart()
	_player_grid(); cam_heading = car.heading; cam_seg = car.segment
	crash_cam.reset(car, mini(cam_mode, CAM_COCKPIT_FALLBACK))
	_sync_rubber_panel()

## A single race (more than 2 racers): the player from CarModel.reset's Head To Head place to its own, slot 7 of the
## staggered grid (node 18; Opponent.put, toolkit docs/EXE.md "Start grid", the human 0x7c938: no random). Head To
## Head and time trial: nothing (CarModel.reset's place).
func _player_grid() -> void:
	if road == null or opponents.size() < 2: return
	Opponent.put(car, road, TrackRoad.GRID_PLAYER_SLOT, 1 + opponents.size())

## The opponent for the race setup (race_setup.gd): car `id` ("" = none) with `strength`, the rubber band on / off
## (`rubber`) and defending on / off (`defend_`); an existing one is kept (new strength / rubber band) if the car is the
## same, else replaced.
func set_opponent(id: String, strength: float, rubber := true, defend_ := AiTactics.DEFEND_DEFAULT) -> void:
	if id != "": await _warm_car(id, strength, rubber, 0, 1)   # a stepped load (run_load): its AI parts first
	if opponents.size() > 1 or (opponent != null and (id == "" or id != opponent.car_id)):
		var field := opponents.size() > 1
		_clear_opponents()
		if field: car.reset(); cam_heading = car.heading; cam_seg = car.segment   # off the staggered grid
	if id == "": _sync_rubber_panel(); return
	rubber_band = rubber; defend = defend_
	if opponent == null: _add_opponent(id, strength)
	elif opponent.strength != strength or opponent.rubber != rubber:
		opponent.strength = strength; opponent.rubber = rubber; opponent.defend = defend; opponent.set_road(road)
	else:
		opponent.defend = defend; opponent.ai.rc.defend = defend
	_sync_rubber_panel()

## Puts the car on segment `seg` of the track, in the right lane (like the reset does for the start).
func _start_at(seg: int) -> void:
	if road == null: return
	var n := road.node(seg)
	var s := road.start(n, (shot_d if not is_nan(shot_d) else road.verge_r[n] * 0.5) + shot_lat)
	var h: float = s.heading; var p: Vector2 = s.pos
	car.heading = h; car.segment = n; car.pos = p
	car.place_on_road()      # height, pitch and roll from the road plane, as at the race start
	car.heading -= shot_crash   # --crashangle: turned towards the right wall (a crash with --speed=180)
	car.set_speed(shot_speed)
	car.snap_prev()
	race_end.reset(car); race_start.reset(car)
	race.start_mid(car)          # a start mid-lap: no time for its first lap
	cam_heading = car.heading; cam_seg = car.segment
	crash_cam.reset(car, mini(cam_mode, CAM_COCKPIT_FALLBACK))
	game_hud.reset()
	if car_lights != null: car_lights.auto_reset()   # headlights Auto: from the new node at once
	if shot_opp_ahead > 0 and not opponents.is_empty() and opponents[0].road != null:
		var oc: CarModel = opponents[0].car
		var os_ := road.start(road.node(n + shot_opp_ahead), road.verge_r[n] * 0.5)
		oc.reset(); oc.heading = os_.heading; oc.segment = os_.segment; oc.pos = os_.pos; oc.place_on_road()
		oc.snap_prev()
		opponents[0].ai.start_here()
		if opponents[0].lights != null: opponents[0].lights.auto_reset()
	post.adapted = NAN                               # the eye adaptation from the new place at once
	traffic.reset_window(car, false, _race_cars())   # the traffic windows around the new place (screenshots)

## --shotwhen: "pass": a traffic car on the oncoming lane beside the car it passes; "queue": two traffic cars standing;
## "signal": a car within 40 m shows a lit indicator or hazard light.
func _traffic_shot_due() -> bool:
	var stand := 0
	for c: TrafficCar in traffic.cars:
		if shot_when == "pass" and c.state == TrafficCar.State.PASS and not c.pass_back and c.pass_tgt != null \
				and absf(c.x - c.pass_tgt.x) < 4.0 and absf(c.d - c.pass_tgt.d) > 3.0: return true
		if c.state == TrafficCar.State.DRIVE and c.v < 1.0: stand += 1
		if shot_when == "signal" and c.node != null and c.lamp_ind.length() > 0.95 and absf(c.x - traffic.me.x) < 40.0: return true
	return shot_when == "queue" and stand >= 2

func _setup_input() -> void:
	var map := {
		"throttle": [KEY_UP], "brake": [KEY_DOWN],    # W / S / D are no driving keys (owner 2026-12-09)
		"left": [KEY_LEFT], "right": [KEY_RIGHT], "reset": [KEY_R], "horn": [KEY_H], "view": [KEY_C], "panel": [KEY_F1],
		"look_back": [KEY_B],          # Reloaded: look back while held (LOOK_BACK_TIME)
		"physics_panel": [KEY_F2],     # F3 (debug overlay) and F8 (game HUD) are handled in hud.gd
		"pause": [KEY_P],              # the game's pause key (set_paused); gamepad: Start
		# the game's shift keys A / Z (0x48714); T switches automatic / manual (Reloaded)
		"shift_up": [KEY_A], "shift_down": [KEY_Z], "gearbox": [KEY_T],
		"handbrake": [KEY_SPACE],      # the game's handbrake (control word bit 0x8000); gamepad: A / south button
		"mark": [KEY_Q],               # Reloaded: a marker in the drive log ('#mark', with a snapshot of the AI)
		"drivelog": [KEY_W],           # Reloaded: the drive log armed on / off (set_drivelog_armed)
		"flash": [KEY_L],              # Reloaded: headlight flash (traffic ahead in your lane makes room, traffic.gd)
	}
	for action in map:
		if not InputMap.has_action(action): InputMap.add_action(action)
		for k in map[action]:
			var e := InputEventKey.new(); e.physical_keycode = k
			InputMap.action_add_event(action, e)
	# gamepad (Xbox layout; stick and triggers are read directly in _input_axis): A handbrake, B shift up, X shift down,
	# Y view, right stick down = look back (held), R3 = horn, LB = headlight flash, Start = pause
	var pad_buttons := {"handbrake": JOY_BUTTON_A, "shift_up": JOY_BUTTON_B, "shift_down": JOY_BUTTON_X,
		"view": JOY_BUTTON_Y, "horn": JOY_BUTTON_RIGHT_STICK, "flash": JOY_BUTTON_LEFT_SHOULDER, "pause": JOY_BUTTON_START}
	for action in pad_buttons:
		var pe := InputEventJoypadButton.new(); pe.button_index = pad_buttons[action]
		InputMap.action_add_event(action, pe)
	var lb := InputEventJoypadMotion.new(); lb.axis = JOY_AXIS_RIGHT_Y; lb.axis_value = 1.0   # stick down = positive
	InputMap.action_add_event("look_back", lb)
	InputMap.action_set_deadzone("look_back", 0.5)

func _build_world() -> void:
	var we := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_SKY
	sky_flat = Sky.new(); sky_flat.sky_material = ProceduralSkyMaterial.new(); e.sky = sky_flat
	we.environment = e; add_child(we); env = e
	scene_light = SceneLight.new(); scene_light.name = "scene_light"; add_child(scene_light)
	scene_light.sun_moved.connect(_turn_sun_shadows)
	scene_light.coat_sun_changed.connect(remastered.update_sun)      # Remastered: the HDRI's sun follows the sun sliders (before the coat reads its turn)
	scene_light.coat_sun_changed.connect(func() -> void: if car_mesh != null: car_mesh.apply_sky())
	scene_light.coat_sun_changed.connect(func() -> void: traffic.apply_sky())
	scene_light.coat_sun_changed.connect(func() -> void: remastered_ocean.set_sky(remastered, scene_light))
	scene_light.coat_sun_changed.connect(func() -> void: remastered_horizon.set_sky(remastered, scene_light))
	scene_light.coat_sun_changed.connect(func() -> void: track_water.set_sky(_sky_pic(), scene_light))   # the sea's sun
	scene_light.coat_sun_changed.connect(func() -> void: reimagined.update_sun(scene_light))
	scene_light.build(e); sun = scene_light.sun     # light part of the environment, the sun and the coat's sun
	car_shade = CarShade.new(); car_shade.name = "car_shade"; add_child(car_shade); car_shade.setup(sun)
	scene_light.sun_moved.connect(car_shade.restart)       # (after the props' shadow copies were turned)
	post = PostFx.new(); post.name = "post_fx"; add_child(post); post.scene_light = scene_light
	post.build(e); post.add_viewport(get_viewport())    # MSAA / SMAA of the main view (the mirror: _build_cockpit)
	sdfgi = Sdfgi.new(self); add_child(sdfgi)
	track_mat.refl = post.road_refl                     # the road reflections follow "Road gloss" (track_material.gd)
	track_lights = TrackLights.new(); track_lights.name = "track_lights"; add_child(track_lights)
	car_lights = CarLights.new(); car_lights.name = "car_lights"; add_child(car_lights)    # not under `body` (hidden from the seat)
	scene_light.car_lights = car_lights

	# ground with a 10 m grid
	flat_root = Node3D.new(); add_child(flat_root)
	var ground := MeshInstance3D.new(); var pm := PlaneMesh.new(); pm.size = Vector2(2000, 2000)
	ground.mesh = pm
	var gm := StandardMaterial3D.new(); gm.albedo_color = Color(1, 1, 1)     # the grid texture alone (the old tint was for filmic + sky light)
	gm.albedo_texture = _grid_texture(); gm.uv1_scale = Vector3(200, 200, 1)
	gm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	ground.material_override = gm; flat_root.add_child(ground)

	# test layout: oval track (asphalt ribbon) + slalom cones + skidpad circle
	flat_root.add_child(_ribbon(_oval(250.0, 60.0, 120), 12.0, Color(0.18, 0.18, 0.2)))
	flat_root.add_child(_ribbon(_circle(Vector2(-120, 0), 40.0, 64), 10.0, Color(0.22, 0.2, 0.2)))
	for i in 12:
		_cone(Vector3(4.0 if i % 2 else -4.0, 0, 30 + i * 18))
	for i in 4:
		_cone(Vector3(-6 + i * 4, 0, -20))

	body = Node3D.new(); add_child(body); _build_box()     # replaced by the car's model in _load_body

	# skid marks: a ring of continuous strips for every car (skid_marks.gd)
	skids = SkidMarks.new(); add_child(skids)
	# particle effects of every car (particles.gd; panel "Particle effects", --noparticles = off)
	fx = CarParticles.new(); fx.name = "particles"; add_child(fx)
	fx.set_enabled(not "--noparticles" in OS.get_cmdline_user_args())
	fx.sun = sun; fx.env = env                     # the puffs are lit by the scene's sun and ambient (assets/fx/puff.gdshader)

	cam = Camera3D.new(); cam.fov = OLD_CAM_FOV; cam.far = 3000; add_child(cam)
	inspect = InspectCam.new(); inspect.name = "inspect"; add_child(inspect); inspect.parse_args(OS.get_cmdline_user_args())
	cam.cull_mask &= ~Cockpit.PROBE_LAYERS        # the cockpit light probe is seen by its own camera only
	post.attach_camera(cam)                        # Reloaded: road reflections, sun glare, vignette (post_fx.gd)
	# the listener of every car's 3D sounds (car_sound.gd), placed per drawn frame in _place_listener; its velocity
	# for their Doppler shift, per drawn frame as it moves
	listener = AudioListener3D.new(); listener.name = "listener"
	listener.doppler_tracking = AudioListener3D.DOPPLER_TRACKING_IDLE_STEP
	add_child(listener); listener.make_current()

## The car body: the game's 3D model if it has been exported (CarMesh, `python3 toolkit/nfsse/cfm.py export`), else
## the box placeholder. Returns a note for the status line ("" if the model was found).
func _load_body(car_id: String) -> String:
	for c in body.get_children():
		if c != snd: body.remove_child(c); c.queue_free()     # the car's sound voices stay
	car_mesh = CarMesh.create(car_id); skids.end(SKID_KEY)
	if car_mesh != null:
		body.add_child(car_mesh); car_lights.setup(car_mesh, true); return ""
	car_lights.setup(null)
	_build_box()
	return "No 3D model for %s, box placeholder (python3 toolkit/nfsse/cfm.py export <CARFAMS> gamedata/cars/model)" % car_id

## Placeholder body: box + cabin + four cylinders (wheel_fl ... steered in _process).
func _build_box() -> void:
	var shell := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = Vector3(1.9, 0.7, 4.4)
	shell.mesh = bm; shell.position.y = 0.55
	var cm := StandardMaterial3D.new(); cm.albedo_color = Color(0.85, 0.1, 0.1); shell.material_override = cm
	body.add_child(shell)
	var cab := MeshInstance3D.new(); var cb := BoxMesh.new(); cb.size = Vector3(1.6, 0.5, 2.0)
	cab.mesh = cb; cab.position = Vector3(0, 1.1, -0.3)
	var glass := StandardMaterial3D.new(); glass.albedo_color = Color(0.1, 0.12, 0.15)
	cab.material_override = glass; body.add_child(cab)
	for z in [1.3, -1.3]:
		for x in [0.95, -0.95]:
			var w := MeshInstance3D.new(); var cy := CylinderMesh.new()
			cy.top_radius = 0.32; cy.bottom_radius = 0.32; cy.height = 0.25
			w.mesh = cy; w.rotation_degrees.z = 90; w.position = Vector3(x, 0.32, z)
			w.name = ("wheel_f" if z > 0 else "wheel_r") + ("l" if x > 0 else "r")   # unique: Godot renames duplicates
			var wm := StandardMaterial3D.new(); wm.albedo_color = Color(0.05, 0.05, 0.05)
			w.material_override = wm; body.add_child(w)


func _grid_texture() -> ImageTexture:
	var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
	img.fill(Color(0.36, 0.42, 0.33))
	for i in 64:
		img.set_pixel(i, 0, Color(0.25, 0.3, 0.22)); img.set_pixel(0, i, Color(0.25, 0.3, 0.22))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

func _oval(len: float, r: float, n: int) -> PackedVector2Array:
	# stadium: half circle around (cx, len), then around (cx, 0); the straights join them
	var pts := PackedVector2Array()
	var cx := r - 6.0      # right straight runs along x = -6 next to the start
	for i in n:
		var t := float(i) / n * TAU
		var cz := len if t < PI else 0.0
		pts.append(Vector2(cx + r * cos(t + PI), cz + r * sin(t)))
	return pts

func _circle(c: Vector2, r: float, n: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		var t := float(i) / n * TAU
		pts.append(c + Vector2(cos(t), sin(t)) * r)
	return pts

func _ribbon(pts: PackedVector2Array, w: float, col: Color) -> MeshInstance3D:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := pts.size()
	for i in n:
		var p0 := pts[i]; var p1 := pts[(i + 1) % n]; var p2 := pts[(i + 2) % n]
		var n0 := (p1 - p0).orthogonal().normalized() * w / 2.0
		var n1 := (p2 - p1).orthogonal().normalized() * w / 2.0
		var a := Vector3(p0.x + n0.x, 0.02, p0.y + n0.y); var b := Vector3(p0.x - n0.x, 0.02, p0.y - n0.y)
		var c := Vector3(p1.x + n1.x, 0.02, p1.y + n1.y); var d := Vector3(p1.x - n1.x, 0.02, p1.y - n1.y)
		for v in [a, b, c, b, d, c]:
			st.set_normal(Vector3.UP); st.add_vertex(v)
	var mi := MeshInstance3D.new(); mi.mesh = st.commit()
	var m := StandardMaterial3D.new(); m.albedo_color = col; m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	return mi

func _cone(p: Vector3) -> void:
	var c := MeshInstance3D.new(); var cm := CylinderMesh.new()
	cm.top_radius = 0.02; cm.bottom_radius = 0.2; cm.height = 0.6; c.mesh = cm
	c.position = p + Vector3(0, 0.3, 0)
	var m := StandardMaterial3D.new(); m.albedo_color = Color(1, 0.45, 0); c.material_override = m
	flat_root.add_child(c)

# --- tracks ---

func _scan_tracks() -> void:
	track_names.clear()
	var d := DirAccess.open(GamePaths.TRACKS)
	if d:
		for t in d.get_directories():
			if FileAccess.file_exists(GamePaths.road_json(t)): track_names.append(t)
	track_names.sort()
	track_select.clear(); track_select.add_item(FLAT_NAME)
	for t in track_names: track_select.add_item(t)

## Texture variants of the game's track FAMs (docs/LIGHTING.md "Variants"; exported by build_assets.py, step
## variants, into gamedata/tracks/<T>/var/<V>/): T = <T3>_T01.FAM, the evening / weather variant the track menu switches on
## (sunset on AL, CL, CY, TR6; overcast or storm on TR1, TR2, TR3, TR7), R = <T3>_R01.FAM, the rally cheat's road
## without lines. M (mirror cheat, the track mirrored) is not supported (TODO.md).
const VARIANT_NAMES := {"": "Standard", "T": "Evening (T)", "R": "Rally (R)"}

## Fills the "Variant" selector with the variants gamedata/tracks/<T>/var/<V>/ holds for `track` ("" = test ground: only
## Standard) and selects `variant` if it exists, else Standard.
func _scan_variants(track: String) -> void:
	variant_codes = [""]
	for v in ["T", "R"]:
		if track != "" and FileAccess.file_exists(GamePaths.variant_dir(track, v) + "/map.json"): variant_codes.append(v)
	if not variant in variant_codes: variant = ""
	if variant_select == null: return
	variant_select.clear()
	for i in variant_codes.size():
		var v: String = variant_codes[i]
		variant_select.add_item(VARIANT_NAMES[v])
		var tip: String = {"": "The standard textures (ETRACKFM <T>_001.FAM, as the glb)",
			"T": "<T>_T01.FAM: the evening / weather variant of the game's track menu (horizon, scenery, some sprites)",
			"R": "<T>_R01.FAM: the rally cheat EARALLYE's textures (road without lines)"}[v]
		if v == "R" and track == "TR1": tip += ".\nThe game never used it on TR1: the rally cheat skips this track"
		variant_select.set_item_tooltip(i, tip.replace("<T>", track.substr(0, 3)))
	variant_select.select(variant_codes.find(variant))
	variant_select.disabled = variant_codes.size() < 2

func _on_variant_selected(i: int) -> void:
	variant = variant_codes[i]
	_on_track_selected(track_select.selected)     # reload the track with the variant's textures, horizon and light

func _on_track_selected(i: int) -> void:
	_load_track(i)
	for o: Opponent in opponents: o.set_road(road)

## The track selector's and the variant selector's load (run_load): track list entry `i`, planned for the overlay.
func _track_job(i: int) -> void:
	var ids: Array = []
	for o: Opponent in opponents: ids.append(o.car_id)
	load_plan(true, false, ids, opponent.strength if opponent != null else next_strength, rubber_band, false, i == 0)
	await track_load(i)

## The track list's entry `i` (0 = test ground) in steps (run_load): the track, then every opponent's AI parts for
## it; as _on_track_selected when not stepping.
func track_load(i: int) -> void:
	await loading.step("Track %s…" % (track_names[i - 1] if i > 0 else FLAT_NAME), LOAD_TRACK)
	_load_track(i)
	for k in opponents.size():
		var o: Opponent = opponents[k]
		await _warm_pbs(o.car.pbs, k, opponents.size(), o.strength, o.rubber and o.player != null)
	for o: Opponent in opponents: o.set_road(road)

## The track list's entry `i` (0 = test ground) without handing it to the opponents (_on_track_selected, track_load).
func _load_track(i: int) -> void:
	_drivelog_end("track")      # a new road: the race starts anew (an armed log: a new file from it)
	var old_track := road.track_name if road != null else ""
	if CarGlb.begin_load():     # "New car models" switched: every car built again
		if car_mesh != null: _load_body(car.car_name)
		for o: Opponent in opponents: o.load_body()
		traffic.drop_models()
	if track_root: track_root.queue_free(); track_root = null
	track_overlaps.load_track(null, null, "")
	road_lines = null
	road = null
	if car_lights != null: car_lights.auto_reset(); car_lights.prop_cache.clear()
	prop_meshes.clear(); prop_rest.clear(); prop_anim.clear()
	lighthouse = null                 # freed with track_root
	if i > 0:
		var t := track_names[i - 1]
		road = TrackRoad.load_json(GamePaths.road_json(t))
		if road == null: status.text = "Cannot read road JSON: " + t
	_scan_variants(road.track_name if road != null else "")
	# the sun sliders back to the scene's values (or --sunelev / --sunheading), the sun turned to the scene's direction
	# before the props: their sun-facing shadows are turned to it
	if reimagined.enabled: remastered.enabled = false            # one look at a time
	remastered.begin_track(road.track_name if road != null else "", variant, post)   # Remastered: the track's look variant (light, film curve)
	reimagined.begin_track(road.track_name if road != null else "", variant, post)      # Reimagined: its light and film curve
	scene_light.start_track(road.track_name if road != null else "", variant)
	if cockpit != null: cockpit.reset_light()           # the cockpit light takes the new scene at once
	var vdir := GamePaths.variant_dir(road.track_name, variant) if road != null and variant != "" else ""
	flat_root.visible = road == null
	skids.set_road(road)                     # every mark gone; the marks lie on this road's planes
	fx.load_track(null)
	if road != null:
		track_root = Node3D.new(); add_child(track_root)
		var model := _load_glb(GamePaths.track_glb(road.track_name))
		if model:
			# The converter's glb holds TRI (x, y, z) as (-z, y, -x). Reloaded uses (-x, y, z)
			# (see TrackRoad), which is the glb turned by +90 degrees about the y axis.
			model.rotation.y = PI / 2.0
			_apply_variant(model, road.track_name)     # first: alpha and emission follow the variant's textures
			_fix_alpha_materials(model)
			track_mat.apply_to(model, road.track_name, variant, road)
			remastered.apply_to(model, road.track_name, variant, track_mat)     # the optional Remastered (nothing while it is off)
			track_mat.set_road_gloss(track_mat.road_gloss)      # ... its road strips take the road's sheen too (apply_to ran before they joined)
			track_root.add_child(model)
			_collect_props(model)
			remastered_ocean.apply(remastered, model, road.track_name, track_root)   # Remastered: the sea (off: nothing)
			track_water.apply(model, road.track_name, variant, track_root, remastered.active or reimagined.active)   # the classic look's sea / lake (off, no water, Remastered, Reimagined: nothing)
			remastered_rails.apply(remastered, model, road.track_name, road, track_root)
			remastered_smooth.apply(remastered, model, road.track_name)
			remastered_grass.apply(remastered, model, road.track_name, road, track_root, maxi(shot_seg, 0))
			fx.load_track(road)                 # dust colour, the drawn terrain (TrackSurfaces: height, snow)
			track_overlaps.load_track(model, road, GamePaths.track_file(road.track_name, "_overlaps.json"))
			var anim := "%s/%s_anim.json" % [vdir, road.track_name]
			if vdir == "" or not FileAccess.file_exists(anim): anim = GamePaths.track_file(road.track_name, "_anim.json")
			_collect_prop_anim(anim)
			remastered_props.apply(remastered, road.track_name, variant, road, prop_meshes, _animated_prop_nodes(), model)   # Remastered (off: nothing)
			remastered_scatter.apply(remastered, remastered_props, model, road.track_name, road, track_root, maxi(shot_seg, 0))
			remastered_posts.apply(remastered, remastered_props, remastered_rails, road, road.track_name, track_root)   # Remastered: delineator posts
			remastered_horizon.apply(remastered, remastered_ocean, remastered_props, model, road.track_name, road, track_root)   # Remastered: the distant landscape
			remastered_forest.apply(remastered, remastered_props, remastered_horizon, model, road.track_name, track_root)   # ... and the forest on it, in place of the painted tree walls
			if reimagined.active: reimagined.apply(road.track_name, road, model, track_root, prop_meshes, prop_rest, prop_anim, track_mat)   # Reimagined: the new world; the model stays, unseen
			else: _build_lighthouse(model)
			status.text = "%s loaded (%d nodes)" % [road.track_name, road.count]
		else:
			status.text = "%s: no %s.glb found, virtual road only" % [road.track_name, road.track_name]
		road_lines = _road_lines(road)
		road_lines.visible = show_road or model == null
		track_root.add_child(road_lines)
	var std_horizon := GamePaths.track_file(road.track_name, "_horizon") if road != null else ""
	var has_horizon := road != null and vdir != "" and _set_horizon("%s/%s_horizon" % [vdir, road.track_name], std_horizon)
	has_horizon = has_horizon or (road != null and _set_horizon(std_horizon))
	if not has_horizon:      # test ground, or a track without a horizon picture: the procedural sky
		env.sky = sky_flat
		CarMesh.sky_top = Color(0.30, 0.45, 0.80); CarMesh.sky_horizon = Color(0.70, 0.75, 0.80); CarMesh.sky_material = null
	if road != null and remastered.apply_sky(env, scene_light, road.track_name):   # Remastered: an HDRI instead (off: nothing)
		# ... and the car's coat mirrors that sky, not the horizon picture (CarMesh SKY_GROUND_EST)
		CarMesh.sky_material = remastered.sky.sky_material
		CarMesh.sky_top = remastered.sky_zenith_color(); CarMesh.sky_horizon = scene_light.haze_auto_color
	if road != null and reimagined.active: reimagined.apply_sky(env, scene_light)      # Reimagined: its own sky
	if road == null or track_root == null or remastered_horizon.nodes.is_empty() or not is_instance_valid(remastered_horizon.nodes[0]) \
			or not track_root.is_ancestor_of(remastered_horizon.nodes[0]): remastered_horizon.active = false   # (no model: no landscape)
	cam.far = reimagined.far_plane(remastered_horizon.far_plane())         # the game's 3000 m; with Remastered's distant landscape as far as that reaches
	if mirror_cam != null: mirror_cam.far = cam.far; door_cam.far = cam.far
	if scene_light.haze_far != remastered_horizon.haze_k():      # ... and the track's haze is thinner then
		scene_light.haze_far = remastered_horizon.haze_k(); scene_light.apply_haze(true)
	scene_light.coat_sun_changed.emit()    # the coat's sky colours (CarMesh.sky_top / sky_horizon) on every car; Remastered's sea's sky
	race_end.reset(car)
	car.set_track(road)
	_player_grid()                    # a single race: the player's slot of the staggered grid
	if drivelog_on: _drivelog_car_line()
	race_start.reset(car)
	_take_traffic(traffic_own_on(traffic_own, old_track, road.track_name if road != null else ""), traffic_onc)
	traffic.set_road(road); traffic.reset_window(car)   # open roads only (traffic.gd)
	track_lights.load_track(road, variant)
	scene_light.apply()
	post.apply()                      # the track's colour grade; the eye adaptation snaps to the new place
	sdfgi.load_track()                # (off: nothing)
	cam_heading = car.heading; cam_seg = car.segment; body_up = Vector3.UP
	game_hud.reset()

## The lighthouse beam (Lighthouse) when the track's LIGHT_SCENE has "lighthouse" and its prop is in the model;
## nothing at all otherwise.
func _build_lighthouse(model: Node3D) -> void:
	var p := Lighthouse.settings(SceneLight.light_scene(road.track_name, variant))
	if p.is_empty(): return
	var f := Lighthouse.find_lantern(model, str(p.material), p.window)
	if not f[0]: push_warning("lighthouse: prop material %s not found" % p.material); return
	lighthouse = Lighthouse.new(); lighthouse.fixed_angle = beam_angle_fixed
	track_root.add_child(lighthouse)
	lighthouse.setup(p, f[1]); lighthouse.set_enabled(beam_on)

func set_beam(on: bool) -> void:
	beam_on = on
	if lighthouse != null: lighthouse.set_enabled(on)

## Finds the converter's prop meshes (prop_<i>, prop_<i>_2 of two-sided bitmaps) for the knocked-over
## drawing. 3D-model props are hit as well, but the game draws them unchanged.
func _collect_props(model: Node3D) -> void:
	prop_meshes.clear(); prop_rest.clear()
	prop_turned = SceneLight.turned_prop_shadows(road.track_name)
	prop_depth = SceneLight.prop_shadow_depths(road.track_name); prop_bodies = PropShadowBody.new()
	prop_drawn = PackedByteArray(); prop_drawn.resize(road.knocked.size())
	var re := RegEx.create_from_string("^prop_(\\d+)(_2)?$")
	var stack: Array[Node] = [model]
	while not stack.is_empty():
		var nd: Node = stack.pop_back()
		stack.append_array(nd.get_children())
		var m := re.search(str(nd.name))
		if m == null or not (nd is Node3D): continue
		var i := int(m.get_string(1))
		if i < road.prop_type.size() and road.prop_type[i] != 4: _head_shadow_layer(nd)
		if i >= road.prop_type.size() or road.prop_type[i] == 1: continue
		if not prop_meshes.has(i): prop_meshes[i] = []
		(prop_meshes[i] as Array).append(nd)
		prop_rest[nd] = (nd as Node3D).global_transform
		if road.prop_type[i] == 4 and nd is MeshInstance3D:
			var v: PackedVector3Array = (nd as MeshInstance3D).mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			_add_sun_facing_shadow(nd, v)
			car_lights.cache_prop(nd, v)          # the lamp-facing copies (CarLights.facing_xform)

## 3D roadside models and two-sided bitmaps (two planes at right angles) cast into the car's headlights as they are:
## their meshes join CarLights.HEAD_SHADOW_LAYER (the one-plane bitmaps get lamp-facing copies, car_lights.gd).
func _head_shadow_layer(nd: Node) -> void:
	if nd is GeometryInstance3D: (nd as GeometryInstance3D).layers |= CarLights.HEAD_SHADOW_LAYER
	for c in nd.get_children(): _head_shadow_layer(c)

## A bitmap prop is one flat plane, so its shadow is as wide as the plane seen from the sun: one standing edge-on
## to the (fixed) sun casts a line, and which signs and trees have a shadow depended on the road's direction
## (CL1: a fifth of them nearly edge-on). The shadow comes from a copy (shadows only; a child, hidden while the prop
## lies knocked over); the plane itself casts none and its material receives none, else a crossing copy would shade
## half of it. For plants and bodies with depth (_sun_shadow_turns) the copy is turned about the plane's vertical
## centre line to face the sun; flat and built things (signs, gantries, railings, lamps, banners) keep it in the
## plane itself, else their shadow leaves the posts or the bridge they belong to, with a mesh of its own: the plane plus
## a body of the picture's outline (prop_depth, PropShadowBody), so it is not a hairline edge-on. Reloaded only.
func _add_sun_facing_shadow(mi: MeshInstance3D, v: PackedVector3Array) -> void:
	var x: Variant = mi.global_transform
	if _sun_shadow_turns(mi): x = scene_light.sun_shadow_xform(mi, mi.global_transform, v)
	if x == null: return
	var mesh := mi.mesh; var m := mesh.surface_get_material(0)
	var depth: float = prop_depth.get(m.resource_name, 0.0) if m != null else 0.0
	var solid := prop_bodies.build(mi, depth) if depth > 0.0 else []
	if not solid.is_empty(): mesh = solid[0]; x = solid[1]
	var copy := MeshInstance3D.new(); copy.mesh = mesh; copy.name = "sun_shadow"
	copy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	mi.add_child(copy); copy.global_transform = x
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for s in mi.mesh.get_surface_count():
		var bm := mi.mesh.surface_get_material(s) as BaseMaterial3D
		if bm: bm.disable_receive_shadows = true

## Whether the sun shadow of one-plane prop `mi` is turned to face the sun (data/lights/prop_shadows.json "turn").
func _sun_shadow_turns(mi: MeshInstance3D) -> bool:
	var m := mi.mesh.surface_get_material(0)
	return m != null and prop_turned.has(m.resource_name)

## The sun moved at run time ("Sun elevation" / "Sun heading"; SceneLight.sun_moved): turns every sun-facing shadow
## copy to it again, from its prop's rest pose (prop_rest), as _add_sun_facing_shadow would have at load with that sun.
## The copies of flat and built props stay in their plane.
func _turn_sun_shadows() -> void:
	for arr: Array in prop_meshes.values():
		for nd: Node in arr:
			var copy := nd.get_node_or_null("sun_shadow") as MeshInstance3D
			if copy == null or not prop_rest.has(nd) or not _sun_shadow_turns(nd as MeshInstance3D): continue
			var g: Transform3D = prop_rest[nd]
			var x: Variant = scene_light.sun_shadow_xform(nd as MeshInstance3D, g)
			if x != null: copy.transform = g.affine_inverse() * (x as Transform3D)

## Animated props (EXE 0x595f6, toolkit/docs/EXE.md "Animated props"): a description with flag bit 2 draws texture
## slot `texture + (clock / delay) % frames`, clock = the 60 Hz race clock [0x65c94] (race_start.clock, +2 per tick),
## one clock for every prop, so all props of a description are in step. The frames are the FAM's consecutive object
## slots, exported by `toolkit/nfsse/fam.py anim` as `<T>_anim.json` + `<T>_anim_<slot>.png` (the glb holds only
## the first). Per description one copy of the glb material (alpha scissor from _fix_alpha_materials) goes on all
## its prop planes and their sun_shadow copies as a surface override, so a frame change is one texture swap per
## description (cost independent of the prop count and the distance) and the shadow follows the frame's outline.
## Off ("Animated props", --staticprops): the overrides are removed, the glb's own first frame as before.
## Glowing sprites (Reloaded only): descriptions listed under "sprites" in data/lights/emissive_<T>.json get an emission
## texture per frame (the frame × the mask of its bright texels, TrackMaterial.sprite_emission) on the glb material (so the first
## frame glows with "Animated props" off too) and on the description's copy (swapped with the frame); emission energy
## = the entry's strength × "Light glow" (TrackMaterial.set_glow).
func _collect_prop_anim(path: String) -> void:
	prop_anim.clear(); track_mat.sprite_emit_mats.clear(); track_mat.far_glow_texs.clear()
	track_mat.static_sprite_emission(track_root, road.track_name, variant)
	if not FileAccess.file_exists(path):
		if not track_mat.sprite_emit_mats.is_empty(): track_mat.set_glow(track_mat.glow_gain)
		return
	var glow := TrackMaterial.load_sprite_emissive(road.track_name)    # description -> entry
	var js: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(js) != TYPE_DICTIONARY: return
	for a: Dictionary in js.get("anim", []):
		var nodes: Array[MeshInstance3D] = []
		for p in a["props"]:
			for nd in prop_meshes.get(int(p), []):
				if nd is MeshInstance3D: nodes.append(nd)
		if nodes.is_empty(): continue            # not placed on the track (or no glb prop)
		var frames: Array[Texture2D] = []
		var emits: Array[Texture2D] = []
		var ge: Dictionary = glow.get(int(a["descr"]), {})
		for f in a["files"]:
			var img: Image = null
			if f != null: img = Image.load_from_file(ProjectSettings.globalize_path(path.get_base_dir() + "/" + str(f)))
			if img == null or img.is_empty(): frames.clear(); break   # a frame missing: leave the description static
			if not ge.is_empty(): emits.append(track_mat.sprite_emission(img, ge))
			img.generate_mipmaps()
			frames.append(ImageTexture.create_from_image(img))
		var base := nodes[0].mesh.surface_get_material(0) as BaseMaterial3D
		if frames.is_empty() or base == null: continue
		if not emits.is_empty():
			base.emission_enabled = true; base.emission_texture = emits[0]
			base.emission = Color.WHITE; base.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY   # Add would add white
			track_mat.sprite_emit_mats.append([base, float(ge.get("strength", 1.0))])
		var mat := base.duplicate() as BaseMaterial3D
		mat.albedo_texture = frames[0]
		if not emits.is_empty(): track_mat.sprite_emit_mats.append([mat, float(ge.get("strength", 1.0))])
		prop_anim.append({"descr": int(a["descr"]), "delay": maxi(int(a["delay"]), 1), "frames": frames,
			"emission": emits, "material": mat, "nodes": nodes, "shown": 0})
	if not track_mat.sprite_emit_mats.is_empty(): track_mat.set_glow(track_mat.glow_gain)
	_apply_prop_anim()

## The prop nodes of the animated descriptions (prop_anim) as a set: RemasteredProps leaves them as they are.
func _animated_prop_nodes() -> Dictionary:
	var out := {}
	for a in prop_anim:
		for mi: MeshInstance3D in a["nodes"]: out[mi] = true
	return out

## The overrides on (animated) or off (the glb's material), then the current frame.
func _apply_prop_anim() -> void:
	for a in prop_anim:
		for mi: MeshInstance3D in a["nodes"]:
			for g: MeshInstance3D in [mi, mi.get_node_or_null("sun_shadow") as MeshInstance3D]:
				if g == null: continue
				for s in g.mesh.get_surface_count():
					g.set_surface_override_material(s, a["material"] if animated_props else null)
	_animate_props()

## Frame of an animated description at race clock c (60 Hz), as the EXE picks it (0x595f6).
static func prop_anim_frame(c: int, delay: int, count: int) -> int:
	return (c / delay) % count

func _animate_props() -> void:
	if not animated_props: return
	for a in prop_anim:
		var fr: Array[Texture2D] = a["frames"]
		var f := prop_anim_frame(race_start.clock, a["delay"], fr.size())
		if f != a["shown"]:
			a["shown"] = f
			(a["material"] as BaseMaterial3D).albedo_texture = fr[f]
			var em: Array[Texture2D] = a["emission"]
			if not em.is_empty(): (a["material"] as BaseMaterial3D).emission_texture = em[f]

func set_animated_props(on: bool) -> void:
	animated_props = on
	_apply_prop_anim()

## Knocked-over bitmap props (0x4f9c2): the height vector is laid down, horizontal, at the sprite's angle
## + 90 degrees; the angle is -rotation - node orientation, the rotation first folded into +-90 degrees
## (0x4fb1a), so the sign falls along the road for rotation 0. Turned about its foot point P here; 3 cm
## above the ground (Reloaded, against z-fighting).
func _draw_props() -> void:
	if prop_drawn.size() != road.knocked.size(): prop_drawn.resize(road.knocked.size())    # no glb
	for i in road.knocked.size():
		if road.knocked[i] == prop_drawn[i] or not prop_meshes.has(i): continue
		for nd: Node3D in prop_meshes[i]:
			var sh := nd.get_node_or_null("sun_shadow") as Node3D
			if sh: sh.visible = road.knocked[i] == 0
			var rest: Transform3D = prop_rest[nd]
			if road.knocked[i] == 0: nd.global_transform = rest; continue
			var n := road.node(road.prop_node[i])
			var r := -road.prop_rotation[i]
			if r < -64: r += 128
			var b := (r + 64) * TAU / 256.0 + road.heading[n]     # game angle; Reloaded heading = -game
			var fall := Vector3(-cos(b), 0.0, sin(b))            # game (cos b, sin b) with x mirrored
			var p := road.prop_pos[i]
			var rot := Basis(Vector3.UP.cross(fall).normalized(), PI / 2.0)
			nd.global_transform = Transform3D(rot, p - rot * p + Vector3(0, 0.03, 0)) * rest
	prop_drawn = road.knocked.duplicate()

## Shows `<base>.png` (with the values of `<base>.json`, both from `toolkit/nfsse/fam.py horizon`) as the sky.
## Returns false if there is no picture. The PNG is read directly, so it needs no import by the editor.
## `std_base`: for a variant's picture, the standard one; an open road's variant picture with its centre row 0
## (CL3 T: the whole picture would lie below the horizon) takes the standard picture's row.
func _set_horizon(base: String, std_base: String = "") -> bool:
	if not FileAccess.file_exists(base + ".png"): return false
	var img := Image.load_from_file(ProjectSettings.globalize_path(base + ".png"))
	if img == null or img.is_empty(): return false
	var w := float(img.get_width()); var h := float(img.get_height())
	var span := w * 360.0 / HORIZON_PX_PER_TURN
	var row := h * HORIZON_ROW_FALLBACK
	var mirror := false
	var d := {}
	if FileAccess.file_exists(base + ".json"):
		var info: Variant = JSON.parse_string(FileAccess.get_file_as_string(base + ".json"))
		if typeof(info) == TYPE_DICTIONARY:
			d = info
			span = float(d.get("span_deg", span)); row = float(d.get("horizon_row", row))
			mirror = bool(d.get("mirror", false))
	var row_scale := HORIZON_ROW_SCALE
	var trk := base.get_file().trim_suffix("_horizon").to_upper()
	var vd := base.get_base_dir()      # gamedata/tracks/<T>/var/<V> for a variant's picture
	horizon_key = trk + ("/" + vd.get_file().to_upper() if vd.get_base_dir().get_file() == "var" else "")
	horizon_json_mirror = mirror
	if row <= 0.5 and std_base != "" and not d.has("ring_lo") and not HORIZON_RING_LO.has(trk) \
			and FileAccess.file_exists(std_base + ".json"):
		var sd: Variant = JSON.parse_string(FileAccess.get_file_as_string(std_base + ".json"))
		if typeof(sd) == TYPE_DICTIONARY: row = float(sd.get("horizon_row", row))
	if d.has("ring_lo") or HORIZON_RING_LO.has(trk):      # circuit: the 3D ring's vertical placement
		var lo := float(d.get("ring_lo", HORIZON_RING_LO.get(trk, 0)))
		var hi := float(d.get("ring_hi", HORIZON_RING_HI))
		row = 1.0 + (h - 3.0) * (hi - lo) / (2.0 * hi)
		row_scale = 2.0 * hi / (h - 3.0)
	if sky_horizon == null:
		var sh := Shader.new(); sh.code = HORIZON_SHADER
		var sm := ShaderMaterial.new(); sm.shader = sh
		sky_horizon = Sky.new(); sky_horizon.sky_material = sm
	var m := sky_horizon.sky_material as ShaderMaterial
	var top := img.get_pixel(0, 0); var bottom := img.get_pixel(img.get_width() - 1, img.get_height() - 1)
	img.generate_mipmaps()               # for the soft sky of a rough car paint (CarMesh ENV_SOFT); the sky itself is drawn without
	m.set_shader_parameter("horizon", ImageTexture.create_from_image(img))
	# as Color, not Vector3: only a Color gets the sRGB -> linear conversion of a source_color uniform. As a
	# Vector3 the fill came out lighter than the picture's own first rows, a visible arc above the picture.
	m.set_shader_parameter("top_color", Color(top.r, top.g, top.b))
	m.set_shader_parameter("bottom_color", Color(bottom.r, bottom.g, bottom.b))
	m.set_shader_parameter("widths_per_turn", 360.0 / span)
	m.set_shader_parameter("mirror", horizon_mirror(horizon_key, mirror, horizon_mirror_mode))
	m.set_shader_parameter("horizon_row", row)
	m.set_shader_parameter("height", h)
	horizon_row_scale = row_scale
	# the chase view's rows per tan: the scene suns sit on the painted sun there (PostFx.sun_view_dir)
	m.set_meta("rows_per_tan_ref", HORIZON_GAME_WIDTH / 2.0 / tan(deg_to_rad(HORIZON_GAME_FOV_DEG / 2.0)) / row_scale)
	scene_light.haze_auto_color = SceneLight.horizon_haze_color(img, row)
	CarMesh.sky_top = Color(top.r, top.g, top.b); CarMesh.sky_horizon = scene_light.haze_auto_color   # the coat's sky
	CarMesh.sky_material = m
	horizon_fov = -1.0; _set_horizon_scale(HORIZON_GAME_FOV_DEG)
	env.sky = sky_horizon
	return true

## The horizon picture's sky material while it is the environment's sky, else null (TrackWater.set_sky).
func _sky_pic() -> ShaderMaterial:
	return sky_horizon.sky_material as ShaderMaterial if sky_horizon != null and env != null and env.sky == sky_horizon else null

## Whether the horizon `key` ("<T>" or "<T>/<V>") is drawn mirrored: mode "on" / "off" force it, "auto" = the JSON's
## flag `json_mirror` or HORIZON_MIRROR.
static func horizon_mirror(key: String, json_mirror: bool, mode: String = "auto") -> bool:
	if mode == "on": return true
	if mode == "off": return false
	return json_mirror or bool(HORIZON_MIRROR.get(key, false))

## Panel "Horizon mirror" / --horizonmirror: re-applies the mirror flag to the horizon shown (no reload).
func _set_horizon_mirror_mode(mode: String) -> void:
	horizon_mirror_mode = mode if mode in HORIZON_MIRROR_MODES else "auto"
	if sky_horizon != null and horizon_key != "":
		(sky_horizon.sky_material as ShaderMaterial).set_shader_parameter("mirror",
			horizon_mirror(horizon_key, horizon_json_mirror, horizon_mirror_mode))

## The game draws the picture's rows flat, HORIZON_ROW_SCALE screen rows each, around the projected horizon,
## so in angle the picture depends on the view's fov (f = 320 / tan(fov / 2)): taller in the cockpit (85°)
## than in the chase views (96°). As a sky the rows map to tan(elevation) × f / HORIZON_ROW_SCALE.
## Screen rows (of 480) per image row: HORIZON_ROW_SCALE on the open roads, 2 hi / (h - 3) on the circuits.
var horizon_fov := -1.0
var horizon_row_scale := HORIZON_ROW_SCALE
func _set_horizon_scale(fov: float) -> void:
	if sky_horizon == null or fov == horizon_fov: return
	horizon_fov = fov
	var m := sky_horizon.sky_material as ShaderMaterial
	var rpt := HORIZON_GAME_WIDTH / 2.0 / tan(deg_to_rad(fov / 2.0)) / horizon_row_scale
	var row: float = m.get_shader_parameter("horizon_row"); var h: float = m.get_shader_parameter("height")
	m.set_shader_parameter("rows_per_tan", rpt)
	# rows of the fade: from the picture's top edge (elevation atan(row / rows_per_tan)) down by the fade angle
	var top_el := atan(row / rpt)
	m.set_shader_parameter("top_fade_rows", clampf(row - tan(top_el - deg_to_rad(HORIZON_TOP_FADE_DEG)) * rpt, 0.0, h))
	track_water.set_sky(_sky_pic(), scene_light)     # the sea's far fade maps the picture the same way

## The track model: the imported scene if the editor has imported it, else read at run time.
func _load_glb(path: String) -> Node3D:
	if ResourceLoader.exists(path):
		var res: Resource = load(path)
		if res is PackedScene: return (res as PackedScene).instantiate() as Node3D
	if not FileAccess.file_exists(path): return null
	var doc := GLTFDocument.new(); var st := GLTFState.new()
	if doc.append_from_file(ProjectSettings.globalize_path(path), st) != OK: return null
	return doc.generate_scene(st) as Node3D

## Texture variant (Variant selector, --variant; VARIANT_NAMES): the glb material named in gamedata/tracks/<T>/var/<V>/map.json
## gets that PNG (toolkit `fam.py textures`: the converter's names and decoding, so the 001 export equals the glb's own
## textures), every other one keeps the glb's 001 texture (a variant lacks some entries: TR4 GA00, CY2 left / rite,
## TR1 R cutp). The glb's meshes and materials are shared by every load of the cached scene and TrackMaterial.apply_to
## replaces the surface materials, so each mesh keeps its glb materials (meta "glb_mats", recorded on first sight)
## and their 001 texture (meta "tex_001"); here every surface gets its glb material back with the texture set
## explicitly, also back to 001 for the standard. Runs before _fix_alpha_materials and TrackMaterial.apply_to, so alpha
## scissor, the emissive masks and the far-glow peaks follow the variant's textures (cached per variant). Returns the
## number of materials that got a variant texture.
func _apply_variant(root: Node, track: String) -> int:
	var tex := _variant_textures(track, variant)
	var n := 0
	var seen := {}
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var nd: Node = stack.pop_back()
		stack.append_array(nd.get_children())
		var mi := nd as MeshInstance3D
		if mi == null or mi.mesh == null: continue
		var mesh := mi.mesh
		if not mesh.has_meta("glb_mats"):
			var mats := []
			for s in mesh.get_surface_count(): mats.append(mesh.surface_get_material(s))
			mesh.set_meta("glb_mats", mats)
		var glb: Array = mesh.get_meta("glb_mats")
		for s in mesh.get_surface_count():
			var bm := glb[s] as BaseMaterial3D
			if bm == null: continue
			mesh.surface_set_material(s, bm)
			if seen.has(bm): continue
			seen[bm] = true
			if not bm.has_meta("tex_001"):
				if bm.albedo_texture == null: continue          # untextured (the glb has a few)
				bm.set_meta("tex_001", bm.albedo_texture)
			var t: Texture2D = tex.get(bm.resource_name, null)
			if t != null: n += 1
			bm.albedo_texture = t if t != null else bm.get_meta("tex_001")
	return n

## {glb material name: ImageTexture} of gamedata/tracks/<T>/var/<v>/ (map.json), {} for the standard or a missing variant.
## Loaded like the editor imports the glb's textures: mipmaps, transparent edges filled (fix_alpha_border), sRGB by
## the materials (source_color); the filter (anisotropic) comes from the material. Kept for the current track.
func _variant_textures(track: String, v: String) -> Dictionary:
	if v == "": return {}
	var key := track + "/" + v
	if variant_tex.has(key): return variant_tex[key]
	var dir := GamePaths.variant_dir(track, v)
	var out := {}
	var js: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir + "/map.json")) if FileAccess.file_exists(dir + "/map.json") else null
	if typeof(js) == TYPE_DICTIONARY:
		var texs: Dictionary = js.get("textures", {})
		for name: String in texs:
			var img := Image.load_from_file(ProjectSettings.globalize_path(dir + "/" + str(texs[name]["file"])))
			if img == null or img.is_empty(): continue
			if img.detect_alpha() != Image.ALPHA_NONE: img.fix_alpha_edges()
			img.generate_mipmaps()
			out[name] = ImageTexture.create_from_image(img)
	for k in variant_tex.keys():           # one track's variants at a time
		if not str(k).begins_with(track + "/"): variant_tex.erase(k)
	variant_tex[key] = out
	return out

## The converter's glb marks every material opaque. The game keys roadside sprites with palette index 255
## (binary transparency), so every material whose texture has alpha gets alpha scissor. Returns the names of
## the switched materials.
## Also, for every material: no specular. The glb asks for that (KHR_materials_specular, factor 0), but
## Godot's importer ignores it and keeps 0.5, so the ground mirrored the bright sky at grazing angles and the
## distance looked hazy. And anisotropic filtering (the glb sampler gives plain trilinear), so the road and
## ground stay sharp towards the horizon.
func _fix_alpha_materials(root: Node) -> PackedStringArray:
	var switched := PackedStringArray()
	var tex_alpha := {}   # Texture2D -> bool
	var seen := {}        # Material -> true
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children(): stack.append(c)
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null: continue
		var mats: Array[Material] = [mi.material_override]
		for s in mi.mesh.get_surface_count():
			mats.append(mi.mesh.surface_get_material(s))
			mats.append(mi.get_surface_override_material(s))
		for m in mats:
			var bm := m as BaseMaterial3D
			if bm == null or seen.has(bm): continue
			seen[bm] = true
			bm.metallic = 0.0; bm.metallic_specular = 0.0; bm.roughness = 1.0
			bm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			var tex := bm.albedo_texture
			if tex == null: continue
			if not tex_alpha.has(tex): tex_alpha[tex] = _texture_has_alpha(tex)
			var has_alpha: bool = tex_alpha[tex]
			if not has_alpha:
				bm.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED   # as the glb (a variant texture may differ)
				continue
			bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			bm.alpha_scissor_threshold = 0.5
			# Reloaded: alpha to coverage on the cut (smooth sprite edges under MSAA). The edge is ADDED to the scissor
			# threshold by Godot, so 0 keeps the cut at 0.5 (the default 0.3 made it 0.8: near trees half transparent).
			bm.alpha_antialiasing_mode = BaseMaterial3D.ALPHA_ANTIALIASING_ALPHA_TO_COVERAGE_AND_TO_ONE
			bm.alpha_antialiasing_edge = PostFx.ALPHA_EDGE
			bm.cull_mode = BaseMaterial3D.CULL_DISABLED
			switched.append(bm.resource_name)
	return switched

func _texture_has_alpha(tex: Texture2D) -> bool:
	var img := tex.get_image()
	if img == null or img.is_empty(): return false
	if img.is_compressed():
		img = img.duplicate() as Image
		if img.decompress() != OK: return false
	return img.detect_alpha() != Image.ALPHA_NONE

## Debug lines of the virtual road: centre (white), verges (yellow), barriers (red).
func _road_lines(r: TrackRoad) -> MeshInstance3D:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_LINES)
	var last := r.count if r.closed else r.count - 1
	for i in last:
		var j := r.node(i + 1)
		var up := Vector3(0, 0.15, 0)
		for line in [[0.0, 0.0, Color.WHITE], [-r.verge_l[i], -r.verge_l[j], Color.YELLOW],
				[r.verge_r[i], r.verge_r[j], Color.YELLOW], [-r.barrier_l[i], -r.barrier_l[j], Color.RED],
				[r.barrier_r[i], r.barrier_r[j], Color.RED]]:
			var o0: float = line[0]; var o1: float = line[1]; var col: Color = line[2]
			st.set_color(col); st.add_vertex(r.pos[i] + r.right[i] * o0 + up)
			st.set_color(col); st.add_vertex(r.pos[j] + r.right[j] * o1 + up)
	var mi := MeshInstance3D.new(); mi.mesh = st.commit()
	var m := StandardMaterial3D.new(); m.vertex_color_use_as_albedo = true
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = m
	return mi

## The cockpit overlay (own canvas layer below the UI) and the mirror's viewport with its rear camera.
func _build_cockpit() -> void:
	var cl := CanvasLayer.new(); cl.layer = 0; add_child(cl)
	cockpit = Cockpit.new(); cockpit.visible = false; cl.add_child(cockpit)
	game_hud = GameHud.new(); cl.add_child(game_hud)     # over the dashboard
	game_hud.cockpit = cockpit; cockpit.map_on = game_hud.map_on   # the map in the cockpit view (M), gear lever
	pause_box = Control.new(); pause_box.name = "pause_box"; pause_box.visible = false   # over the HUD (also with F8 off)
	pause_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); pause_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pause_box.texture_filter = GameHud.ART_FILTER
	pause_box.draw.connect(func() -> void: game_hud.draw_pause(pause_box))   # drawn natively (hud.gd)
	pause_box.resized.connect(pause_box.queue_redraw)
	cl.add_child(pause_box)
	mirror_cam = _new_mirror(); mirror_vp = mirror_cam.get_parent()
	door_cam = _new_mirror(); door_vp = door_cam.get_parent()
	cockpit.mirror_texture = mirror_vp.get_texture(); cockpit.door_texture = door_vp.get_texture()

## A mirror's viewport (off) with its camera, which is returned.
func _new_mirror() -> Camera3D:
	var vp := SubViewport.new(); vp.size = Vector2i(8, 8)
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vp)
	var c := Camera3D.new(); c.keep_aspect = Camera3D.KEEP_WIDTH
	c.fov = MIRROR_FOV_DEG; c.far = cam.far; vp.add_child(c)
	c.cull_mask &= ~Cockpit.PROBE_LAYERS
	post.add_viewport(vp)                           # the mirror gets the same anti-aliasing
	return c

## The mirrors render or not; the door mirror only while its glass is in the window (Cockpit.door_rect).
func _mirrors_on(on: bool) -> void:
	mirror_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	door_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on and cockpit.door_rect().has_area() else SubViewport.UPDATE_DISABLED

func _build_ui() -> void:
	_build_cockpit()
	var layer := CanvasLayer.new(); add_child(layer)
	var dbg := DebugOverlay.new(); hud = dbg.label; dbg.fps.car = car; debug_overlay = dbg   # debug text + FPS line / graph (F3 cycles), top left
	layer.add_child(dbg)
	game_hud.debug_label = dbg   # F3 cycles it, hud.gd keeps it below the bar
	if "--nodebug" in OS.get_cmdline_user_args(): dbg.mode = 0   # debug overlay off at startup (screenshots)
	debug_map = DebugMap.new(); debug_map.debug_box = dbg; debug_map.hud = game_hud; layer.add_child(debug_map)
	if "--nodebugmap" in OS.get_cmdline_user_args(): debug_map.visible = false
	results = RaceResults.new(); layer.add_child(results)     # after the player's finish (results.gd)

	# two panels at the right edge: game settings (F1, open) and, beside it on its left, the physics panel (F2, closed)
	var box := _ui_panel_box(layer); ui_panel = box.get_parent().get_parent() as PanelContainer
	var pbox := _ui_panel_box(layer); phys_panel = pbox.get_parent().get_parent() as PanelContainer; phys_panel.visible = false
	ui_panel.visibility_changed.connect(_place_panels); _place_panels()

	car_select = OptionButton.new(); car_select.item_selected.connect(func(i: int) -> void: _on_car_selected(i); _warm_up())
	car_select.focus_mode = Control.FOCUS_NONE
	box.add_child(car_select)
	track_select = OptionButton.new(); track_select.item_selected.connect(func(i: int) -> void: run_load(_track_job.bind(i)))
	track_select.focus_mode = Control.FOCUS_NONE
	track_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# texture variant of the track (_scan_variants, --variant=T|R) beside the track selector
	variant_select = OptionButton.new(); variant_select.item_selected.connect(func(i: int) -> void:
		variant = variant_codes[i]; run_load(_track_job.bind(track_select.selected)))   # = _on_variant_selected, stepped
	variant_select.focus_mode = Control.FOCUS_NONE
	variant_select.tooltip_text = "Variant: the game's other texture sets of this track (gamedata/tracks/<T>/var/; build_assets.py)"
	var track_row := HBoxContainer.new(); track_row.add_child(track_select); track_row.add_child(variant_select)
	box.add_child(track_row)
	# race: "Configure Race…" popup (race_setup.gd) and "Cancel Race" (back to free driving, RaceSetup.end_race)
	race_setup = RaceSetup.new(self); add_child(race_setup)
	var race_row := HBoxContainer.new(); box.add_child(race_row)
	var rs_btn := Button.new(); rs_btn.text = "Configure Race…"; rs_btn.focus_mode = Control.FOCUS_NONE
	rs_btn.pressed.connect(race_setup.open); race_row.add_child(rs_btn)
	cancel_race_btn = Button.new(); cancel_race_btn.text = "Cancel Race"; cancel_race_btn.focus_mode = Control.FOCUS_NONE
	cancel_race_btn.pressed.connect(race_setup.end_race); race_row.add_child(cancel_race_btn)
	cancel_race_btn.disabled = not race_on
	_scan_tracks()
	_scan_variants("")
	# below the race controls: one page per tab (PANEL_TABS, _panel_tabs), each with collapsible groups (_group: the
	# tab's first group open, the rest and the "Advanced: ..." tuning groups folded at startup); the panel is built
	# once, so the tab and each group's state last while the program runs
	_panel_tabs(box)
	var g_aids := _group("Driving", "Gearbox & aids")
	var g_steer := _group("Driving", "Steering & gamepad")
	var g_opp := _group("Driving", "Opponents")
	var g_traffic := _group("Driving", "Road traffic")
	var g_cheat := _group("Driving", "Cheats")
	var g_rb := _group("Driving", "Advanced: rubber band", true)
	var g_cam := _group("Camera", "Camera & views")
	var g_vol := _group("Sound", "Volume")
	var g_mix := _group("Sound", "Mixer")
	var g_tun := _group("Sound", "Tunnel")
	var g_cab := _group("Sound", "Cabin")
	var g_snd_adv := _group("Sound", "Advanced: cabin room & stereo", true)
	var g_hud := _group("HUD & Debug", "HUD")
	var g_dbg := _group("HUD & Debug", "Debug views")
	var g_quality := _group("Graphics", "Quality & performance")
	var g_scenery := _group("Graphics", "Scenery & effects")
	var g_gfx_adv := _group("Graphics", "Advanced: horizon", true)
	var g_sun := _group("Lighting", "Sun & brightness")
	var g_shadow := _group("Lighting", "Shadows")
	var g_fog := _group("Lighting", "Haze & fog")
	var g_lamps := _group("Lighting", "Track lights & glow")
	var g_road := _group("Lighting", "Road surface")
	var g_car_l := _group("Lighting", "Car lights")
	var g_cockpit := _group("Lighting", "Cockpit")
	var g_light_adv := _group("Lighting", "Advanced: light tuning", true)
	var g_look := _group("Post FX", "Look & exposure")
	var g_glare := _group("Post FX", "Sun glare")
	var g_post_adv := _group("Post FX", "Advanced: grading tuning", true)
	var g_car := _group("Car", "Car look")
	var g_paint := _group("Car", "Advanced: paint & reflections", true)
	var g_re := _group("Track look", "Remastered track")
	var g_nature := _group("Track look", "Nature & landscape")
	var g_reimagined := _group("Track look", "Reimagined track")
	_add_rubber_controls(g_opp, g_rb)
	_add_traffic_controls(g_traffic)
	cam_select = OptionButton.new(); cam_select.focus_mode = Control.FOCUS_NONE
	for c in GAME_CAMS: cam_select.add_item(c[0])
	cam_select.add_item("Reloaded camera (old)")
	cam_select.select(cam_mode)
	cam_select.item_selected.connect(func(i: int) -> void:
		cam_mode = i
		if i < GAME_CAMS.size(): crash_cam.choose(car, road, i))   # Reloaded: the next mode, at once unless the timer runs
	cam_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cam_select.tooltip_text = "The view (C cycles the game's four)"
	var cam_label := Label.new(); cam_label.text = "Camera"; cam_label.add_theme_font_size_override("font_size", 13)
	cam_label.tooltip_text = cam_select.tooltip_text; cam_label.mouse_filter = Control.MOUSE_FILTER_PASS
	var cam_row := HBoxContainer.new(); g_cam.add_child(cam_row); cam_row.add_child(cam_label); cam_row.add_child(cam_select)
	# camera pan (Reloaded): orbits the chase views around the car
	var pan_label := Label.new(); pan_label.add_theme_font_size_override("font_size", 13)
	pan_label.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	pan_slider = HSlider.new(); pan_slider.min_value = -180; pan_slider.max_value = 180; pan_slider.step = 1
	pan_slider.focus_mode = Control.FOCUS_NONE
	pan_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL; pan_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pan_slider.tooltip_text = "Orbits the chase views around the car (0 = the game's camera). --pan=<deg>"
	pan_label.tooltip_text = pan_slider.tooltip_text; pan_label.mouse_filter = Control.MOUSE_FILTER_PASS
	pan_slider.value_changed.connect(func(v: float):
		cam_pan = deg_to_rad(v)
		pan_label.text = "Camera pan %+d°" % int(v))
	var pan_row := HBoxContainer.new(); pan_row.add_child(pan_label); pan_row.add_child(pan_slider)
	pan_label.text = "Camera pan +0°"
	# Reloaded only: look back while B is held (LOOK_BACK_TIME; --nolookback = off)
	# Reloaded only: gamepad rumble strength (rumble.gd strength; --rumble=<k>, --norumble = 0 = off)
	var rum_label := Label.new(); rum_label.add_theme_font_size_override("font_size", 13)
	rum_label.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	var rum := HSlider.new(); rum.min_value = 0.0; rum.max_value = 1.5; rum.step = 0.05
	rum.focus_mode = Control.FOCUS_NONE
	rum.size_flags_horizontal = Control.SIZE_EXPAND_FILL; rum.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rum.tooltip_text = "Strength of the gamepad's rumble (1 = default, 0 = off). --rumble=<k>, --norumble"
	rum_label.tooltip_text = rum.tooltip_text; rum_label.mouse_filter = Control.MOUSE_FILTER_PASS
	rum.value_changed.connect(func(v: float) -> void:
		rumble.strength = v
		if v <= 0.0: rumble.stop()
		rum_label.text = "Gamepad rumble × %.2f" % v if v > 0.0 else "Gamepad rumble off")
	var rum_row := HBoxContainer.new(); rum_row.add_child(rum_label); rum_row.add_child(rum)
	var rum_k := 1.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--rumble="): rum_k = clampf(float(a.substr(9)), 0.0, 1.5)
		if a == "--norumble": rum_k = 0.0
	rum.value = rum_k; rumble.strength = rum_k
	rum.value_changed.emit(rum_k)   # the label also when the value stays at the slider's start
	var look := CheckBox.new(); look.text = "Look back with B"
	look.tooltip_text = "While B is held: the chase views turn round, cockpit and in-car show the rear bumper camera. --nolookback"
	look.focus_mode = Control.FOCUS_NONE
	look_back_on = not "--nolookback" in OS.get_cmdline_user_args(); look.button_pressed = look_back_on
	for k in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color"]:
		look.add_theme_color_override(k, Color(1, 0.85, 0.3))
	look.toggled.connect(func(on: bool) -> void: look_back_on = on)
	g_cam.add_child(look)
	# Reloaded option: the game's camera logic around a crash (crash_camera.gd `classic`; --classiccam = on)
	var classic := CheckBox.new()
	classic.text = "Classic crash camera"
	classic.tooltip_text = "The game's camera logic around a crash: spins and driving the wrong way also switch to the road camera\n(2 s hold). --classiccam"
	classic.focus_mode = Control.FOCUS_NONE
	crash_cam.classic = "--classiccam" in OS.get_cmdline_user_args(); classic.button_pressed = crash_cam.classic
	for k in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color"]:
		classic.add_theme_color_override(k, Color(1, 0.85, 0.3))
	classic.toggled.connect(func(on: bool) -> void: crash_cam.classic = on)
	g_cam.add_child(classic)
	g_cam.add_child(pan_row)
	var lines := CheckBox.new(); lines.text = "Show virtual road (centre, verges, walls)"
	lines.focus_mode = Control.FOCUS_NONE
	lines.toggled.connect(func(on):
		show_road = on
		if road_lines: road_lines.visible = on)
	g_dbg.add_child(lines)
	# the opponents' racing line (green) and the path the driver steers to (ai_lines.gd; --ailines)
	var ail := CheckBox.new(); ail.text = "Show AI lines (racing line, planned path)"
	ail.focus_mode = Control.FOCUS_NONE; ail.button_pressed = ai_lines.visible
	ail.tooltip_text = "Green: the racing line. Path ahead: cyan on the line, orange passing, yellow alongside (leaving room),\nmagenta merging back"
	ail.toggled.connect(func(on: bool) -> void:
		ai_lines.visible = on; ai_plan_label.visible = on; ai_legend.visible = on)
	g_dbg.add_child(ail)
	# what the opponent does now, in its path's colour (AiLines.kind_text; shown with the AI lines)
	ai_plan_label.visible = ai_lines.visible
	# the colours' legend, small, bottom left of the screen, only with the lines
	var ail_layer := CanvasLayer.new(); add_child(ail_layer)
	ai_legend = AiLines.legend(); ai_legend.visible = ai_lines.visible; ail_layer.add_child(ai_legend)
	g_dbg.add_child(ai_plan_label)
	# the drive log's marker key Q: a short confirmation at the top centre (drivelog_mark)
	mark_label.visible = false; mark_label.add_theme_font_size_override("font_size", 20)
	mark_label.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	mark_label.add_theme_color_override("font_outline_color", Color.BLACK); mark_label.add_theme_constant_override("outline_size", 5)
	mark_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 60)
	mark_label.grow_horizontal = Control.GROW_DIRECTION_BOTH; mark_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ail_layer.add_child(mark_label)
	# the game's animated roadside sprites (_collect_prop_anim); off = every prop its first frame (--staticprops)
	var anim := CheckBox.new(); anim.text = "Animated props"; anim.focus_mode = Control.FOCUS_NONE
	animated_props = not "--staticprops" in OS.get_cmdline_user_args()
	anim.button_pressed = animated_props
	anim.toggled.connect(set_animated_props)
	g_scenery.add_child(anim)
	# Reloaded: tyre smoke, dust / stones on the shoulder, snow grains (particles.gd); --noparticles = off
	var pfx := CheckBox.new(); pfx.text = "Particle effects"; pfx.focus_mode = Control.FOCUS_NONE
	pfx.tooltip_text = "Tyre smoke, dust and stones on the shoulder, snow grains, crash smoke. --noparticles"
	pfx.button_pressed = fx.enabled
	pfx.toggled.connect(fx.set_enabled)
	g_scenery.add_child(pfx)
	# Reloaded: CL3's lighthouse turns two beams (Lighthouse, LIGHT_SCENE "lighthouse"); --nobeam, --beamangle=<deg>
	var lhb := CheckBox.new(); lhb.text = "Lighthouse beam"; lhb.focus_mode = Control.FOCUS_NONE
	for a in OS.get_cmdline_user_args():
		if a == "--nobeam": beam_on = false
		if a.begins_with("--beamangle="): beam_angle_fixed = float(a.substr(12))
	lhb.button_pressed = beam_on
	lhb.toggled.connect(set_beam)
	lhb.tooltip_text = "CL3's lighthouse turns two light beams. --nobeam"
	g_scenery.add_child(lhb)
	# Reloaded: the painted sea of CL1 / CL3 as water to the horizon (TrackWater; Remastered has its own sea); --nosea / --sea; reloads the track
	var sea := CheckBox.new(); sea.text = "Sea to the horizon (CL1, CL3)"; sea.focus_mode = Control.FOCUS_NONE
	sea.button_pressed = track_water.enabled
	sea.tooltip_text = "The sea painted into the coast's outermost terrain strip becomes water (waves, sky reflection,\nfoam at the rocks) and goes on to the horizon. Reloads the track."
	sea.toggled.connect(func(on: bool) -> void:
		track_water.enabled = on
		run_load(_track_job.bind(track_select.selected)))
	g_scenery.add_child(sea)

	var mode := CheckBox.new(); mode.text = "Rally mode (cheat)"
	mode.tooltip_text = "The game's EARALLYE cheat (flag [0x4dd2c]): rally driving"
	mode.focus_mode = Control.FOCUS_NONE
	mode.toggled.connect(func(on): car.mode_m = on; car._update_limits(0.0))
	var nitro := CheckBox.new(); nitro.text = "NITRO cheat (N + Shift)"
	nitro.tooltip_text = "The game's NITRO cheat (flag [0x4cca0]): N + Shift gives a 2 s boost"
	nitro.focus_mode = Control.FOCUS_NONE
	nitro.toggled.connect(func(on: bool) -> void: car.nitro_cheat = on)
	gearbox_check = CheckBox.new(); gearbox_check.text = "Automatic gearbox (T)"
	gearbox_check.tooltip_text = "The game's player option +0x3e9; T switches it. Manual: shift up / down with A / Z. --auto"
	car.set_automatic(false)                      # default: manual gearbox (Sebastian, 2026-12-03); --auto / T / checkbox: automatic
	gearbox_check.focus_mode = Control.FOCUS_NONE; gearbox_check.button_pressed = car.auto_shift
	gearbox_check.toggled.connect(func(on: bool) -> void: car.set_automatic(on))
	g_aids.add_child(gearbox_check)
	# driving aids, player options with the game's defaults (ABS on, traction control off); greyed out for a car
	# without them (PBS 0x334 / 0x338), as the game's menu shows N/A (_update_aid_checks)
	abs_check = CheckBox.new(); abs_check.focus_mode = Control.FOCUS_NONE; abs_check.button_pressed = car.abs_option
	abs_check.toggled.connect(func(on: bool) -> void: car.abs_option = on)
	abs_check.tooltip_text = "The game's player option (PBS 0x334); greyed out on a car without ABS"
	g_aids.add_child(abs_check)
	tc_check = CheckBox.new(); tc_check.focus_mode = Control.FOCUS_NONE; tc_check.button_pressed = car.tc_option
	tc_check.toggled.connect(func(on: bool) -> void: car.tc_option = on)
	tc_check.tooltip_text = "The game's player option (PBS 0x338); greyed out on a car without traction control"
	g_aids.add_child(tc_check)
	_update_aid_checks()
	# keyboard steering x 2 and "Fix steering overflow" are off by default; the gamepad is always direct (CarModel.steer_analog)
	car.steer_kbd_mult = 1
	for opt in [["Keyboard steering × 2", func(on: bool) -> void: car.steer_kbd_mult = 2 if on else 1, false,
				"The keyboard's steering input × 2, as NFS SE Enhanced's steer=2 (the gamepad is always direct)"],
			["Fix steering overflow", func(on: bool) -> void: car.fix_steer_overflow = on, car.fix_steer_overflow,
				"Fixes the game's steering overflow (EXE 0x40e3c); off = as the game"]]:
		var cb := CheckBox.new(); cb.text = opt[0]; cb.focus_mode = Control.FOCUS_NONE; cb.button_pressed = opt[2]
		cb.tooltip_text = opt[3]; cb.toggled.connect(opt[1]); g_steer.add_child(cb)
	g_steer.add_child(rum_row)
	# the game's cheats change the car's driving too: their own group
	g_cheat.add_child(mode); g_cheat.add_child(nitro)

	# sound: the game's effects volume (0..127, the SFX bus: master of every group below) and which view the sound
	# logic assumes
	var vol_label := Label.new(); vol_label.add_theme_font_size_override("font_size", 13)
	vol_label.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	var vol := HSlider.new(); vol.min_value = 0; vol.max_value = 127; vol.step = 1
	vol.focus_mode = Control.FOCUS_NONE
	vol.size_flags_horizontal = Control.SIZE_EXPAND_FILL; vol.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	vol.tooltip_text = "The game's effects volume (0 ... 127): the master of every sound group in the mixer"
	vol_label.tooltip_text = vol.tooltip_text; vol_label.mouse_filter = Control.MOUSE_FILTER_PASS
	vol.value_changed.connect(func(v: float):
		SoundBuses.set_master(int(v))
		vol_label.text = "Effects volume %d / 127%s" % [int(v), "  (off)" if int(v) == 0 else ""])
	var vol_row := HBoxContainer.new(); g_vol.add_child(vol_row); vol_row.add_child(vol_label); vol_row.add_child(vol)
	vol.value = 100
	var incar := OptionButton.new(); incar.focus_mode = Control.FOCUS_NONE
	for t in ["By view", "Always cockpit", "Always outside"]:
		incar.add_item(t)
	incar.tooltip_text = ("By view: the cockpit sound in the cockpit and in-car views, the outside sound in the others.\n"
		+ "Always cockpit: shift sound and the closed cabin (muffled world) in every view.\n"
		+ "Always outside: the outside sound in every view")
	incar.select(sound_view)
	incar.item_selected.connect(func(i: int) -> void: sound_view = i)
	incar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var incar_label := Label.new(); incar_label.text = "Sound view"; incar_label.add_theme_font_size_override("font_size", 13)
	incar_label.tooltip_text = incar.tooltip_text; incar_label.mouse_filter = Control.MOUSE_FILTER_PASS
	var incar_row := HBoxContainer.new(); g_vol.add_child(incar_row); incar_row.add_child(incar_label); incar_row.add_child(incar)
	# HUD scale (Reloaded): size of the game HUD's tachometer and map, 1.0 = the game's (hud.gd element_scale)
	var hs_label := Label.new(); hs_label.add_theme_font_size_override("font_size", 13)
	hs_label.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	hud_scale_slider = HSlider.new(); hud_scale_slider.min_value = GameHud.ELEMENT_SCALE_MIN
	hud_scale_slider.max_value = GameHud.ELEMENT_SCALE_MAX; hud_scale_slider.step = 0.05
	hud_scale_slider.focus_mode = Control.FOCUS_NONE
	hud_scale_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL; hud_scale_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hud_scale_slider.tooltip_text = "Size of the game HUD's tachometer and map (1 = the game's). --hudscale=<k>"
	hs_label.tooltip_text = hud_scale_slider.tooltip_text; hs_label.mouse_filter = Control.MOUSE_FILTER_PASS
	hud_scale_slider.value_changed.connect(func(v: float):
		game_hud.element_scale = v; hs_label.text = "HUD scale × %.2f" % v)
	var hs_row := HBoxContainer.new(); g_hud.add_child(hs_row); hs_row.add_child(hs_label); hs_row.add_child(hud_scale_slider)
	hud_scale_slider.value = GameHud.ELEMENT_SCALE_DEFAULT

	# Reloaded only: fade the tunnel-dependent sounds in and out (sound_logic.gd smooth_tunnel; off = the game)
	var tun := CheckBox.new(); tun.text = "Smooth tunnel sound"; tun.focus_mode = Control.FOCUS_NONE
	tun.button_pressed = snd.logic.smooth_tunnel; tun.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tun.size_flags_stretch_ratio = 3.0
	for k in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color"]:
		tun.add_theme_color_override(k, Color(1, 0.85, 0.3))
	tun.toggled.connect(func(on: bool) -> void: snd.logic.smooth_tunnel = on)
	var fade_label := Label.new(); fade_label.add_theme_font_size_override("font_size", 13)
	fade_label.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	var fade := HSlider.new(); fade.min_value = 0.05; fade.max_value = 1.0; fade.step = 0.05
	fade.focus_mode = Control.FOCUS_NONE; fade.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fade.size_flags_vertical = Control.SIZE_SHRINK_CENTER; fade.tooltip_text = "Tunnel sound fade time"
	fade.value = snd.logic.tunnel_fade; fade_label.text = "fade %.2f s" % fade.value
	fade.value_changed.connect(func(v: float) -> void:
		snd.logic.tunnel_fade = v
		fade_label.text = "fade %.2f s" % v)
	var tun_row := HBoxContainer.new(); g_tun.add_child(tun_row)
	for w: Control in [tun, fade_label, fade]: tun_row.add_child(w)
	_add_mixer_controls(g_tun, g_cab, g_snd_adv, g_mix)
	# the light rows (Reloaded only), by tab: Lighting: sun, brightness, ambient (scene_light.gd); shadows (sun shadow,
	# shadow contrast, low-sun shadow); haze and fog (scene_light.gd); track lights, light glow, far glow
	# (track_lights.gd, track_material.gd); road gloss (track_material.gd); car lights (car_lights.gd); cockpit light
	# (cockpit.gd); their tuning rows in "Advanced: light tuning". Post FX: look, eye adaptation, bloom, colour grade,
	# vignette; sun glare (post_fx.gd); the grading tuning rows in "Advanced"
	scene_light.add_sun_controls(g_sun)
	scene_light.add_brightness_control(g_sun)
	scene_light.add_ambient_control(g_sun)
	scene_light.add_shadow_controls(g_shadow)
	scene_light.add_shadow_contrast_control(g_shadow)
	TrackLights.add_controls(g_lamps, g_light_adv)
	track_mat.add_glow_control(g_lamps, g_road)
	CarLights.add_controls(g_car_l, g_light_adv)
	Cockpit.add_controls(g_cockpit)
	post.add_look_controls(g_look, g_post_adv)
	post.add_exposure_control(g_look)
	scene_light.add_post_controls(g_look, g_fog)
	post.add_grade_control(g_look)
	post.add_sun_glare_controls(g_glare)
	post.add_aa_controls(g_quality)
	_add_render_scale_control(g_quality)
	post.add_ao_control(g_quality)
	sdfgi.add_controls(g_quality)
	_add_horizon_mirror_control(g_gfx_adv)
	remastered.add_control(g_re, func() -> void:
		if remastered.enabled: reimagined.switch_off()
		run_load(_track_job.bind(track_select.selected)))
	reimagined.add_control(g_reimagined, func() -> void:
		if reimagined.enabled: remastered.switch_off()
		run_load(_track_job.bind(track_select.selected)))
	remastered_grass.add_control(g_nature, func() -> int: return cam_seg)
	remastered_props.add_control(g_nature, remastered, func() -> void: run_load(_track_job.bind(track_select.selected)))
	remastered_smooth.add_control(g_nature, remastered, func() -> void: run_load(_track_job.bind(track_select.selected)))
	remastered_horizon.add_control(g_nature, remastered, func() -> void: run_load(_track_job.bind(track_select.selected)))
	_add_car_look_controls(g_car, g_paint)
	var keys := Label.new(); keys.text = "F1 = this panel · F2 = physics panel · F3 = debug overlay · F8 = HUD"
	keys.add_theme_font_size_override("font_size", 12); keys.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(keys)

	var legend := Label.new(); legend.text = "white = PBS field · yellow = Reloaded only · physics 30 Hz (EXE)"
	legend.add_theme_font_size_override("font_size", 12); pbox.add_child(legend)
	for prm in PARAMS:
		var lab := Label.new(); lab.name = "L_" + prm[0]
		lab.add_theme_font_size_override("font_size", 13)
		if not prm[5]: lab.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
		pbox.add_child(lab)
		var s := HSlider.new(); s.min_value = prm[1]; s.max_value = prm[2]; s.step = prm[3]
		s.focus_mode = Control.FOCUS_NONE
		s.value_changed.connect(_on_slider.bind(prm[0]))
		pbox.add_child(s); sliders[prm[0]] = s

	var row := HBoxContainer.new(); pbox.add_child(row)
	for b in [["Reload", _reload_car], ["Reset (R)", _reset], ["Export JSON", _export]]:
		var btn := Button.new(); btn.text = b[0]; btn.focus_mode = Control.FOCUS_NONE
		btn.pressed.connect(b[1]); row.add_child(btn)
	status = Label.new(); status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.add_theme_font_size_override("font_size", 12); pbox.add_child(status)
	# Reloaded: drive log (telemetry CSV, one line per physics tick; --drivelog[=<path>], W): armed, it records each race
	drivelog_check = CheckBox.new(); drivelog_check.text = "Drive log (W; records each race from its start, path in the F3 overlay)"
	drivelog_check.focus_mode = Control.FOCUS_NONE
	drivelog_check.add_theme_font_size_override("font_size", 13)
	for k in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color"]:
		drivelog_check.add_theme_color_override(k, Color(1, 0.85, 0.3))
	drivelog_check.button_pressed = drivelog_armed
	drivelog_check.toggled.connect(set_drivelog_armed)
	pbox.add_child(drivelog_check)
	_style_panel(box); _style_panel(pbox)

## The Sound tab's mixer rows (docs/SOUND.md section 2), all live: the tunnel reverb (on / off, wet level) into `tunnel`,
## the cabin damping into `cabin`, the by-ear tuning rows (cabin room, its width, stereo width, rear shading) into
## `adv`, one slider per bus group (sound_buses.gd: 0..200 % of linear amplitude, 100 % = 0 dB) and a Reset button for
## the groups into `mixer`.
func _add_mixer_controls(tunnel: VBoxContainer, cabin: VBoxContainer, adv: VBoxContainer, mixer: VBoxContainer) -> void:
	var box := tunnel
	var gold := Color(1, 0.85, 0.3)
	var rev := CheckBox.new(); rev.text = "Tunnel reverb"; rev.focus_mode = Control.FOCUS_NONE
	rev.button_pressed = SoundBuses.reverb_on; rev.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rev.size_flags_stretch_ratio = 3.0
	rev.tooltip_text = "Reloaded only: a reverb on every sound while your car is in a tunnel (faded in and out)"
	for k in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color"]:
		rev.add_theme_color_override(k, gold)
	rev.toggled.connect(func(on: bool) -> void:
		SoundBuses.reverb_on = on; SoundBuses.apply_reverb())
	var wet_label := Label.new(); wet_label.add_theme_font_size_override("font_size", 13)
	wet_label.add_theme_color_override("font_color", gold)
	var wet := HSlider.new(); wet.min_value = 0.0; wet.max_value = 1.0; wet.step = 0.05
	wet.focus_mode = Control.FOCUS_NONE; wet.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wet.size_flags_vertical = Control.SIZE_SHRINK_CENTER; wet.tooltip_text = "Tunnel reverb: wet level deep in a tunnel"
	wet.value = SoundBuses.reverb_wet; wet_label.text = "wet %.2f" % wet.value
	wet.value_changed.connect(func(v: float) -> void:
		SoundBuses.reverb_wet = v; SoundBuses.apply_reverb(); wet_label.text = "wet %.2f" % v)
	var rev_row := HBoxContainer.new(); box.add_child(rev_row)
	for w: Control in [rev, wet_label, wet]: rev_row.add_child(w)
	# closed cabin (sound_buses.gd): how strongly the cockpit view muffles the world and colours the own car
	var cab_label := Label.new(); cab_label.add_theme_font_size_override("font_size", 13)
	cab_label.add_theme_color_override("font_color", gold); cab_label.custom_minimum_size.x = 230
	cab_label.tooltip_text = "Reloaded only: the closed cabin in the cockpit view (not the bumper camera): the world outside muffled, your car through its body with a little boom, room and heavier impacts"
	cab_label.mouse_filter = Control.MOUSE_FILTER_PASS
	var cab := HSlider.new(); cab.min_value = 0; cab.max_value = SoundBuses.CABIN_DAMPING_MAX; cab.step = 5
	cab.focus_mode = Control.FOCUS_NONE; cab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cab.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cab.tooltip_text = "%s\n0 ... 200 %% of the cabin effects (100 %% = as designed, 0 = off; default %d %%); --cabin=<percent>" % [cab_label.tooltip_text, int(SoundBuses.CABIN_DAMPING_DEFAULT)]
	cab.value_changed.connect(func(v: float) -> void:
		SoundBuses.set_cabin_damping(v)
		cab_label.text = "Cabin damping %d %%%s" % [int(v), "  (off)" if v <= 0.0 else ""])
	cab.value = SoundBuses.cabin_damping
	cab.value_changed.emit(cab.value)
	var cab_row := HBoxContainer.new(); cabin.add_child(cab_row)
	cab_row.add_child(cab_label); cab_row.add_child(cab)
	box = adv
	# the cabin's small room (sound_buses.gd, Cabin bus reverb): its wet level (still scaled by the damping up to 100 %
	# and faded with the stage) and its stereo width; tuning by ear, not part of "Reset mixer"
	var room_tip := "Reloaded only: the small-room reverb on your own car in the closed cabin (cockpit view)"
	var room_defs := [
		["Cabin room", "wet", 0.0, SoundBuses.CABIN_ROOM_WET_MAX, 0.01, SoundBuses.cabin_room_wet, SoundBuses.CABIN_ROOM_WET,
			"its wet level at full cabin strength, scaled by Cabin damping up to 100 %% and faded with the view",
			SoundBuses.set_cabin_room_wet],
		["Cabin room width", "spread", 0.0, 1.0, 0.05, SoundBuses.cabin_room_spread, SoundBuses.CABIN_ROOM_SPREAD,
			"its stereo spread (0 = narrow, 1 = wide)", SoundBuses.set_cabin_room_spread]]
	for d: Array in room_defs:
		var r_label := Label.new(); r_label.add_theme_font_size_override("font_size", 13)
		r_label.add_theme_color_override("font_color", gold); r_label.custom_minimum_size.x = 230
		r_label.tooltip_text = room_tip; r_label.mouse_filter = Control.MOUSE_FILTER_PASS
		var r := HSlider.new(); r.min_value = d[2]; r.max_value = d[3]; r.step = d[4]
		r.focus_mode = Control.FOCUS_NONE; r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		r.tooltip_text = ("%s\n%s: " + d[7] + " (%.2f ... %.2f, default %.2f)") % [room_tip, d[0], d[2], d[3], d[6]]
		var setter: Callable = d[8]
		var r_name: String = d[0]; var unit: String = d[1]
		r.value_changed.connect(func(v: float) -> void:
			setter.call(v)
			r_label.text = "%s %s %.2f%s" % [r_name, unit, v, "  (off)" if v <= 0.0 and unit == "wet" else ""])
		r.value = d[5]
		r.value_changed.emit(r.value)
		var r_row := HBoxContainer.new(); box.add_child(r_row)
		r_row.add_child(r_label); r_row.add_child(r)
	# stereo width and rear shading (car_sound.gd STEREO_WIDTH / REAR_*): by-ear A / B, not part of "Reset mixer"
	var sw_label := Label.new(); sw_label.add_theme_font_size_override("font_size", 13)
	sw_label.add_theme_color_override("font_color", gold); sw_label.custom_minimum_size.x = 230
	sw_label.tooltip_text = "Reloaded only: how far the 3D sounds pan to the side (Godot's effective 3D panning strength)"
	sw_label.mouse_filter = Control.MOUSE_FILTER_PASS
	var sw := HSlider.new(); sw.min_value = 0.0; sw.max_value = 1.0; sw.step = 0.05
	sw.focus_mode = Control.FOCUS_NONE; sw.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sw.tooltip_text = "%s\n0 = mono, %.2f = Godot's default (the width until 2026-12-15), 1 = the far channel silent at 90 degrees; default %.2f; stereo width" % [
		sw_label.tooltip_text, CarSound.STEREO_WIDTH_OLD, CarSound.STEREO_WIDTH]
	sw.value_changed.connect(func(v: float) -> void:
		CarSound.stereo_width = v
		var lr := CarSound.pan_db(Vector3(-1.0, 0.0, 0.0), v)
		sw_label.text = "Stereo width %.2f  (%s)" % [v, "mono" if v <= 0.0 else ("far side off" if v >= 1.0 else "%.0f dB L / R at the side" % (lr.x - lr.y))])
	sw.value = CarSound.stereo_width
	sw.value_changed.emit(sw.value)
	var sw_row := HBoxContainer.new(); box.add_child(sw_row)
	sw_row.add_child(sw_label); sw_row.add_child(sw)
	var rear := CheckBox.new(); rear.text = "Rear shading"; rear.focus_mode = Control.FOCUS_NONE
	rear.button_pressed = CarSound.rear_shading
	rear.tooltip_text = "Reloaded only: the opponents and car-to-car hits behind you sound a little duller and quieter (%+.0f dB above %.0f Hz, %+.1f dB straight behind)" % [
		CarSound.REAR_SHADE_DB, CarSound.REAR_CUTOFF_HZ, CarSound.REAR_LEVEL_DB]
	for k in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color"]:
		rear.add_theme_color_override(k, gold)
	rear.toggled.connect(func(on: bool) -> void: CarSound.rear_shading = on)
	box.add_child(rear)
	box = mixer
	var sliders: Array[HSlider] = []
	for g: Array in SoundBuses.GROUPS:
		var bus: StringName = g[0]
		var label := Label.new(); label.add_theme_font_size_override("font_size", 13)
		label.add_theme_color_override("font_color", gold); label.custom_minimum_size.x = 230
		label.tooltip_text = g[2]; label.mouse_filter = Control.MOUSE_FILTER_PASS
		var sl := HSlider.new(); sl.min_value = 0; sl.max_value = SoundBuses.PERCENT_MAX; sl.step = 5
		sl.focus_mode = Control.FOCUS_NONE; sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		sl.tooltip_text = "%s\n0 ... 200 %% of the level (100 %% = as designed, 200 %% = +6 dB, 0 = off; default %d %%); bus \"%s\"" % [g[2], int(g[3]), bus]
		sl.value_changed.connect(func(v: float) -> void:
			SoundBuses.set_group(bus, v)
			label.text = "%s %d %%%s" % [bus, int(v), "  (off)" if v <= 0.0 else "  (%+.1f dB)" % linear_to_db(v / 100.0)])
		sl.value = SoundBuses.group(bus)
		sl.value_changed.emit(sl.value)          # the label, also at 100 % (no change signal then)
		var row := HBoxContainer.new(); box.add_child(row)
		row.add_child(label); row.add_child(sl)
		sliders.append(sl)
	var reset := Button.new(); reset.text = "Reset mixer"; reset.focus_mode = Control.FOCUS_NONE
	reset.tooltip_text = "Every group slider back to its default: 100 %, Road Noise 70 % (the effects volume, the reverb, the cabin damping and the cabin room stay)"
	reset.pressed.connect(func() -> void:
		for k in sliders.size(): sliders[k].value = SoundBuses.GROUPS[k][3])
	box.add_child(reset)

## The game panel's tabs, in this order (one page each; docs/SETUP.md "Game panel").
const PANEL_TABS := ["Driving", "Camera", "Sound", "HUD & Debug", "Graphics", "Lighting", "Post FX", "Car", "Track look"]
var panel_pages := {}                # tab -> its page (VBoxContainer, meta "panel_tab")
var panel_tab_buttons := {}          # tab -> its button
var panel_tab := ""                  # the tab shown
var _panel_open_all := false         # --paneltab=<tab>: every group of that tab open (screenshots)

## The tab buttons (PANEL_TABS, three per row, one pressed) and below them the pages, one shown at a time (the first, or
## --paneltab=<tab>: that one with all its groups open). The tab and the groups keep their state while the program runs.
func _panel_tabs(box: VBoxContainer) -> void:
	var grid := GridContainer.new(); grid.columns = 3; box.add_child(grid)
	grid.add_theme_constant_override("h_separation", 2); grid.add_theme_constant_override("v_separation", 2)
	var bg := ButtonGroup.new()
	var start: String = PANEL_TABS[0]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--paneltab="):
			var want := a.substr(11).to_lower()
			for t: String in PANEL_TABS:
				if t.to_lower() == want or t.to_lower().begins_with(want): start = t; _panel_open_all = true; break
	for t: String in PANEL_TABS:
		var b := Button.new(); b.text = t; b.toggle_mode = true; b.button_group = bg; b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL; b.clip_text = true; b.set_meta("panel_tab_button", true)
		b.pressed.connect(_show_panel_tab.bind(t))
		grid.add_child(b); panel_tab_buttons[t] = b
		var page := VBoxContainer.new(); page.set_meta("panel_tab", t); page.visible = false
		box.add_child(page); panel_pages[t] = page
	box.add_child(HSeparator.new())
	_show_panel_tab(start)

func _show_panel_tab(t: String) -> void:
	panel_tab = t
	for k: String in panel_pages: (panel_pages[k] as Control).visible = k == t
	(panel_tab_buttons[t] as Button).set_pressed_no_signal(true)

## A collapsible group (FoldableContainer) on the tab's page titled `title`; returns its box. The tab's first group
## starts open, the others folded; `advanced` (developer / tuning rows): a dimmer title, always folded at startup.
## --paneltab opens every group of that tab.
func _group(tab: String, title: String, advanced := false) -> VBoxContainer:
	var page: VBoxContainer = panel_pages[tab]
	var fc := FoldableContainer.new(); fc.title = title; fc.focus_mode = Control.FOCUS_NONE
	fc.folded = page.get_child_count() > 0 or advanced
	if _panel_open_all and tab == panel_tab: fc.folded = false
	if advanced:
		for k in ["font_color", "collapsed_font_color"]: fc.add_theme_color_override(k, Color(0.7, 0.7, 0.7))
	page.add_child(fc)
	var v := VBoxContainer.new(); fc.add_child(v)
	return v

## Game panel, section "Opponent / rubber band": live sliders for the opponent's strength (Opponent.strength /
## AiDriver.strength) and the rubber band's knobs (the static AiDriver.rb_*; defaults AiDriver.RB_*), a "Reset to
## defaults" button and a status line. The knobs that shape the profiles (strength, ahead strength reduction, behind
## grip and power) rebuild them (AiDriver.rebuild_profiles, the car drives on) once the slider is released or after
## RB_REBUILD_PAUSE s without a change (a new value costs a profile build: AL1 about 1 ... 2 s); the others act at once.
## The effect shows in the F3 debug text's "Opponent rubber band" line.
const RB_REBUILD_PAUSE := 0.4
var rb_sliders := {}               # knob name -> HSlider
var rb_status: Label
var rb_timer: Timer
var rb_dirty := false              # a profile knob changed since the last rebuild
var next_strength := AiDriver.STRENGTH_DEFAULT   # the panel's strength while there is no opponent (race setup default)

## The road traffic's densities (traffic.gd): cars per km in the player's direction and oncoming, both 0 = off (open
## roads only).
func _add_traffic_controls(box: VBoxContainer) -> void:
	var tips := ["Road traffic on the open roads, your direction: cars per km (0 = none; default %.1f, on the one-way CY freeways %.1f)" % [Traffic.DENSITY_OWN_DEFAULT, Traffic.DENSITY_OWN_CY],
		"Road traffic on the open roads, oncoming: cars per km (0 = none; default %.1f; none on the one-way CY freeways)" % Traffic.DENSITY_ONC_DEFAULT]
	for k in 2:
		var l := Label.new(); l.add_theme_font_size_override("font_size", 13)
		l.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
		var sl := HSlider.new(); sl.min_value = 0.0; sl.max_value = Traffic.DENSITY_MAX
		sl.step = 0.5; sl.focus_mode = Control.FOCUS_NONE
		sl.tooltip_text = tips[k]; l.tooltip_text = tips[k]; l.mouse_filter = Control.MOUSE_FILTER_PASS
		box.add_child(l); box.add_child(sl)
		sl.value = traffic_own if k == 0 else traffic_onc
		l.text = traffic_text(sl.value, k == 1)
		var onc := k == 1
		sl.value_changed.connect(func(v: float) -> void:
			l.text = traffic_text(v, onc)
			if onc: set_traffic(traffic_own, v)
			else: set_traffic(v, traffic_onc))
		if k == 0: traffic_label = l; traffic_slider = sl
		else: traffic_onc_label = l; traffic_onc_slider = sl

## A traffic slider's label (the panel's and the race setup's).
static func traffic_text(v: float, oncoming: bool) -> String:
	var w := "oncoming" if oncoming else "your direction"
	return "Traffic, %s: none" % w if v <= 0.0 else "Traffic, %s: %.1f cars per km" % [w, v]

## The traffic densities (race setup, panel, --traffic*): cars per km in the player's direction and oncoming; a new value
## fills the window anew (both 0 removes every car).
func set_traffic(own: float, onc: float) -> void:
	own = clampf(own, 0.0, Traffic.DENSITY_MAX); onc = clampf(onc, 0.0, Traffic.DENSITY_MAX)
	if own == traffic_own and onc == traffic_onc and traffic.density_own == own and traffic.density_onc == onc: return
	_take_traffic(own, onc)
	traffic.reset_window(car, false, _race_cars())   # every racer's window (none put right in front of one)

## The player's direction's density `own` after a change from track `old` to `new`: the new track's default where it was
## the old one's; a value the user chose (another one, or the command line's) stays.
func traffic_own_on(own: float, old: String, new: String) -> float:
	return Traffic.own_default(new) if own == Traffic.own_default(old) and own != traffic_own_cli else own

## Stores the densities and shows them in the panel (the windows as they are).
func _take_traffic(own: float, onc: float) -> void:
	traffic_own = own; traffic_onc = onc; traffic.density_own = own; traffic.density_onc = onc
	if traffic_slider != null and traffic_slider.value != own:
		traffic_slider.set_value_no_signal(own); traffic_label.text = traffic_text(own, false)
	if traffic_onc_slider != null and traffic_onc_slider.value != onc:
		traffic_onc_slider.set_value_no_signal(onc); traffic_onc_label.text = traffic_text(onc, true)

## --trafficscene: a staged scene in front of the player's car (screenshots; the traffic's own spawning off):
## "pass": a slow car 670 m behind the player in the first lane of his direction and a faster one 40 m behind it,
## which passes it on the oncoming lane once it can see far enough (AL1 --seg=1079: right behind the player; use
## --lookback); "queue": a wreck 32 m ahead in the player's lane, two cars queueing behind it, oncoming traffic;
## "lane": a car 9 m ahead on the right that keeps its left indicator on (a lane change that waits), one 26 m ahead in the
## player's lane braking, two oncoming cars, all crawling; "wreck": a wreck 14 m ahead on the right (hazard
## lights), a car standing on its brakes ahead, two cars behind (--lookback: their headlights). Both on a road with two
## lanes in the player's direction: AL1 --seg=650.
func _stage_traffic(scene: String) -> void:
	if road == null or road.closed: return
	traffic.density_own = maxf(traffic.density_own, 1.0); traffic.scripted = true
	traffic.reset_window(car, false)
	traffic.tick(car, _race_cars())                  # the player's proxy
	var x: float = traffic.me.x
	var lane := traffic.lo[traffic._seg_of(x)]       # the first lane of the player's direction
	match scene:
		"pass":
			traffic.spawn_at(x - 670.0, lane, 1, 15.0, "VANDURA", 0.5)
			traffic.spawn_at(x - 710.0, lane, 1, 30.0, "PROBE", 1.1)
		"queue":
			var w := traffic.spawn_at(x + 32.0, lane, 1, 0.0, "JETTA", -1.0, 5.0)
			if w != null: traffic.make_wreck(w); w.shell.crash.w = Vector3(0.0, 1.2, 0.0)
			traffic.spawn_at(x + 20.0, lane, 1, 1.0, "BMW", -1.0, 5.0)
			traffic.spawn_at(x + 9.5, lane, 1, 0.5, "PICKUP", -1.0, 3.0)
			for k in 4: traffic.spawn_at(x + 200.0 + 60.0 * k, lane - 1, -1, 30.0, "")
		"lane":
			var a := traffic.spawn_at(x + 9.0, lane + 1, 1, 0.8, "WAGON", 0.03, 1.0)
			if a != null: a.lane_to = lane; a.indicator = -1; a.sig_wait = 600.0; a.decide_t = 600.0
			traffic.spawn_at(x + 26.0, lane, 1, 0.4, "SUNBIRD", 0.01, 1.0)
			traffic.spawn_at(x + 21.0, lane - 1, -1, 1.0, "JETTA", 0.04, 1.0)
			traffic.spawn_at(x + 45.0, lane - 1, -1, 1.0, "VANDURA", 0.04, 1.0)
		"wreck":
			var w := traffic.spawn_at(x + 14.0, lane + 1, 1, 0.0, "JETTA", -1.0, 1.0)
			if w != null: traffic.make_wreck(w); w.shell.crash.w = Vector3(0.0, 1.2, 0.0)
			traffic.spawn_at(x + 11.0, lane, 1, 0.0, "PROBE", 0.001, 1.0)
			traffic.spawn_at(x - 13.0, lane, 1, 0.0, "BMW", 0.001, 1.0)
			traffic.spawn_at(x - 24.0, lane + 1, 1, 1.0, "RODEO", 0.04, 1.0)

func _add_rubber_controls(box: VBoxContainer, adv: VBoxContainer) -> void:
	rb_timer = Timer.new(); rb_timer.one_shot = true; rb_timer.wait_time = RB_REBUILD_PAUSE; add_child(rb_timer)
	rb_timer.timeout.connect(_rb_rebuild)
	# [name, label format, min, max, step, rebuild, tooltip]
	for k in [["strength", "Opponent strength %.2f", 0.6, 1.0, 0.01, true,
				"Share of the car's calibrated grip and braking limits the AI uses (AiDriver.strength; default %.2f)" % AiDriver.STRENGTH_DEFAULT],
			["rb_dead", "Dead zone %.0f m", 0.0, 100.0, 5.0, false, "No rubber band within this gap either side (RB_DEAD %.0f m)" % AiDriver.RB_DEAD],
			["rb_full", "Full effect from %.0f m", 50.0, 500.0, 10.0, false, "Full effect from this gap on, smooth between (RB_FULL %.0f m)" % AiDriver.RB_FULL],
			["rb_tau", "Reaction time %.1f s", 0.5, 5.0, 0.1, false, "Filter time constant of the effect (RB_TAU %.1f s)" % AiDriver.RB_TAU],
			["rb_grip_behind", "Behind: grip +%.0f %%", 0.0, 0.2, 0.01, true,
				"Behind: grip up to this more, the profile planned for it: faster corners, later braking (RB_GRIP_BEHIND %.2f)" % AiDriver.RB_GRIP_BEHIND],
			["rb_power_behind", "Behind: power +%.0f %% (straights)", 0.0, 0.3, 0.01, true,
				"Behind: engine power up to this more on straights (RB_POWER_BEHIND %.2f)" % AiDriver.RB_POWER_BEHIND],
			["rb_strength_ahead", "Ahead: strength −%.2f (corners)", 0.0, 0.3, 0.01, true,
				"Ahead: strength lowered by up to this: slower corners, earlier braking (RB_STRENGTH_AHEAD %.2f)" % AiDriver.RB_STRENGTH_AHEAD],
			["rb_speed_ahead", "Ahead: speed cap −%.0f %% (straights)", 0.0, 0.4, 0.01, false,
				"Ahead: target speed capped at up to this under the top speed (RB_SPEED_AHEAD %.2f; more for a clearly faster AI car)" % AiDriver.RB_SPEED_AHEAD]]:
		var lb := Label.new(); lb.add_theme_font_size_override("font_size", 13)
		lb.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
		var sl := HSlider.new(); sl.min_value = k[2]; sl.max_value = k[3]; sl.step = k[4]; sl.focus_mode = Control.FOCUS_NONE
		sl.tooltip_text = k[6]; lb.tooltip_text = k[6]; lb.mouse_filter = Control.MOUSE_FILTER_PASS
		var dest := box if k[0] == "strength" else adv     # the opponent's strength; the rubber band's knobs: tuning
		dest.add_child(lb); dest.add_child(sl); rb_sliders[k[0]] = sl
		var fmt: String = k[1]; var pct: bool = fmt.contains("%%"); var knob: String = k[0]; var rebuild: bool = k[5]
		lb.text = fmt % (_rb_get(knob) * 100.0 if pct else _rb_get(knob))   # (a knob at the slider's minimum sends no change)
		sl.value_changed.connect(func(v: float) -> void:
			lb.text = fmt % (v * 100.0 if pct else v)
			_rb_set(knob, v)
			if rebuild: rb_dirty = true; rb_timer.start())
		if rebuild:
			sl.drag_ended.connect(func(_changed: bool) -> void:
				if rb_dirty: rb_timer.stop(); _rb_rebuild())
	var row := HBoxContainer.new(); adv.add_child(row)
	var reset := Button.new(); reset.text = "Reset to defaults"; reset.focus_mode = Control.FOCUS_NONE
	reset.tooltip_text = "Strength %.2f and the rubber band's RB_* defaults" % AiDriver.STRENGTH_DEFAULT
	reset.pressed.connect(func() -> void:
		AiDriver.rb_reset(); _rb_set("strength", AiDriver.STRENGTH_DEFAULT)
		_sync_rubber_panel(); _rb_rebuild())
	row.add_child(reset)
	# the AI's precomputed data on disk (ai_cache.gd, user://cache/ai): deleted with the in-memory caches; the next
	# load computes them again (an opponent on the road keeps what it holds)
	var clear := Button.new(); clear.text = "Clear AI cache"; clear.focus_mode = Control.FOCUS_NONE
	clear.tooltip_text = "Delete the AI's precomputed calibration, racing lines and profiles (%s)%s" % [
		AiCache.root, "" if AiCache.enabled else "; disk cache off (--noaicache)"]
	clear.pressed.connect(func() -> void:
		var n := AiCache.clear(); AiDriver.clear_caches()
		_rb_status("AI cache cleared: %d files deleted" % n))
	row.add_child(clear)
	rb_status = Label.new(); rb_status.add_theme_font_size_override("font_size", 12)
	rb_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; box.add_child(rb_status)
	_sync_rubber_panel()

## A rubber band slider's value to its knob. strength: the opponent's (and next_strength, the race setup's default
## for a new one).
func _rb_set(knob: String, v: float) -> void:
	match knob:
		"strength":
			next_strength = v
			for o: Opponent in opponents: o.strength = v; o.ai.strength = clampf(v, 0.3, 1.0)
		"rb_dead": AiDriver.rb_dead = v
		"rb_full": AiDriver.rb_full = v
		"rb_tau": AiDriver.rb_tau = v
		"rb_grip_behind": AiDriver.rb_grip_behind = v
		"rb_power_behind": AiDriver.rb_power_behind = v
		"rb_strength_ahead": AiDriver.rb_strength_ahead = v
		"rb_speed_ahead": AiDriver.rb_speed_ahead = v

func _rb_get(knob: String) -> float:
	match knob:
		"strength": return opponent.strength if opponent != null else next_strength
		"rb_dead": return AiDriver.rb_dead
		"rb_full": return AiDriver.rb_full
		"rb_tau": return AiDriver.rb_tau
		"rb_grip_behind": return AiDriver.rb_grip_behind
		"rb_power_behind": return AiDriver.rb_power_behind
		"rb_strength_ahead": return AiDriver.rb_strength_ahead
		"rb_speed_ahead": return AiDriver.rb_speed_ahead
	return 0.0

## The rubber band sliders from the knobs and the opponent (main.gd calls it when the opponent changes); the status.
func _sync_rubber_panel() -> void:
	if rb_sliders.is_empty(): return
	for knob: String in rb_sliders:
		(rb_sliders[knob] as HSlider).value = _rb_get(knob)   # writes the same value back; no rebuild (cleared below)
	rb_dirty = false; rb_timer.stop()
	_rb_status("")

func _rb_status(extra: String) -> void:
	var t := "No opponent (Configure Race…): the values apply to the next one" if opponent == null else (
		"Opponent %s, rubber band %s" % [opponent.car.car_name, "on" if opponent.ai.rubber else "off (race setup)"]) if opponents.size() < 2 else (
		"%d opponents (strength for all), rubber band %s" % [opponents.size(), "on" if opponent.ai.rubber else "off (race setup)"])
	rb_status.text = t + ("\n" + extra if extra != "" else "") + "\nLive effect: F3 debug text, line \"Opponent rubber band\""

## The profiles again for the changed knobs (every opponent; the car drives on), as a load (run_load: in steps with the
## overlay; a rebuild while a load runs waits for the next change).
func _rb_rebuild() -> void:
	rb_dirty = false
	run_load(_rb_rebuild_steps)

func _rb_rebuild_steps() -> void:
	var ms := 0.0
	var t0 := Time.get_ticks_usec()
	var ops := _opponents()
	if not ops.is_empty():
		var ids: Array = []
		for o: Opponent in ops: ids.append(o.car_id)
		load_plan(false, false, ids, (ops[0] as Opponent).ai.strength, (ops[0] as Opponent).ai.rubber, false)
	for k in ops.size():
		var o: Opponent = ops[k]
		await _warm_pbs(o.car.pbs, k, ops.size(), o.ai.strength, o.ai.rubber)   # stepped: line and profiles first
	for o in ops: ms += (o as Opponent).ai.rebuild_profiles()
	if loading.yields > 0: ms = (Time.get_ticks_usec() - t0) / 1000.0     # stepped: built in the steps
	if opponent != null: _rb_status("Profiles rebuilt in %.0f ms" % ms if ms >= 1.0 else "Profiles from the cache")

## Game panel, light group below "Haze" (Reloaded only): "Horizon mirror" Auto / On / Off (--horizonmirror=auto|on|off,
## default auto): Auto = the horizon JSON's mirror flag (the EXE's table) or the HORIZON_MIRROR override (CL3, TR1,
## TR2, TR6 T); On / Off force it for the horizon shown. Applied at once (_set_horizon_mirror_mode).
func _add_horizon_mirror_control(box: VBoxContainer) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--horizonmirror="): _set_horizon_mirror_mode(a.substr(16).to_lower())
	var l := Label.new(); l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", Color(1, 0.85, 0.3)); l.text = "Horizon mirror"
	var ob := OptionButton.new(); ob.focus_mode = Control.FOCUS_NONE
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for t in ["Auto (game table + overrides)", "On", "Off"]: ob.add_item(t)
	ob.select(HORIZON_MIRROR_MODES.find(horizon_mirror_mode))
	ob.tooltip_text = "Draw every second width of the 180° horizon picture mirrored.\nAuto: the game's per-track flag (TR3, TR5, TR7) and the T pictures of CL3, TR1, TR2 (half a sun at the edge) and TR6"
	l.tooltip_text = ob.tooltip_text; l.mouse_filter = Control.MOUSE_FILTER_PASS
	ob.item_selected.connect(func(i: int) -> void: _set_horizon_mirror_mode(HORIZON_MIRROR_MODES[i]))
	var row := HBoxContainer.new(); box.add_child(row); row.add_child(l); row.add_child(ob)

## Game panel, light group below "Light glow" (Reloaded only): "Render scale" slider 0.5 ... 1 (step 0.05), default 1,
## --renderscale=<f>: the 3D scene is rendered at f × the window's pixels and scaled up bilinearly (by FSR 2 with
## the anti-aliasing mode "FSR 2": PostFx.apply_aa owns the scaler's mode)
## (Viewport.scaling_3d_scale); the 2D UI (HUD, panels, overlay) stays at full resolution. 1 = unchanged rendering.
## For slow GPUs; project.godot has allow_hidpi off, so a Retina screen already renders at the logical window size.
func _add_render_scale_control(box: VBoxContainer) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--renderscale="): render_scale = clampf(float(a.substr(14)), 0.5, 1.0)
	var rl := Label.new(); rl.add_theme_font_size_override("font_size", 13)
	rl.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	var rs := HSlider.new(); rs.min_value = 0.5; rs.max_value = 1.0; rs.step = 0.05; rs.value = render_scale
	rs.focus_mode = Control.FOCUS_NONE; rs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rs.tooltip_text = "3D resolution × f, scaled up bilinearly, or by FSR 2 with that anti-aliasing mode (1 = full resolution); the UI stays sharp"
	rl.tooltip_text = rs.tooltip_text; rl.mouse_filter = Control.MOUSE_FILTER_PASS
	var vp := get_viewport()          # (the scaler's mode: PostFx.apply_aa, FSR 2 or bilinear)
	var set_r := func(v: float) -> void:
		render_scale = v; vp.scaling_3d_scale = v; rl.text = "Render scale × %.2f" % v
	rs.value_changed.connect(set_r); set_r.call(rs.value)
	var row := HBoxContainer.new(); box.add_child(row); row.add_child(rl); row.add_child(rs)

## Game panel: "New car models" (CarGlb.enabled; --carglb), "Car materials" (CarMesh.materials_on; --nocarmat), "Reflect scenery" (CarMesh.scenery, default on; --noscenery)
## and the reflection strength slider 0 ... 2 (--reflect=<k>); the paint's clear coat "Coat" 0 ... 1 (--coat=<k>) and
## base roughness "Paint roughness" 0 ... 1 (--roughness=<k>); "Coat reflection" 0 ... 3 (--coatsky=<k>), "Coat limit" 0 ... 1
## (--coatknee=<k>), "Sun glint" 0 ... 3 (--sunglint=<k>), "Metallic flakes" 0 ... 1 (--flakes=<k>), "Car fill light" 0 ... 2
## (--carfill=<k>), "Light in the shade" 0 ... 1 (--carshade=<k>), "Metallic base" 0 ... 1
## (--metalbase=<k>) and "Lamp reflections" 0 ... 1
## (--lampreflect=<k>, on its own, not × "Reflections"); --matview shows the material classes.
func _add_car_look_controls(box: VBoxContainer, adv: VBoxContainer) -> void:
	var args := OS.get_cmdline_user_args()
	CarMesh.materials_on = not "--nocarmat" in args
	CarMesh.scenery = not "--noscenery" in args
	CarMesh.matview = "--matview" in args
	for a in args:
		if a.begins_with("--reflect="): CarMesh.reflect_strength = clampf(float(a.substr(10)), 0.0, 2.0)
		if a.begins_with("--coat="): CarMesh.coat_strength = clampf(float(a.substr(7)), 0.0, 1.0)
		if a.begins_with("--roughness="): CarMesh.paint_roughness = clampf(float(a.substr(12)), 0.0, 1.0)
		if a.begins_with("--coatsky="): CarMesh.coat_sky_gain = clampf(float(a.substr(10)), 0.0, 3.0)
		if a.begins_with("--coatknee="): CarMesh.coat_knee = clampf(float(a.substr(11)), 0.0, 1.0)
		if a.begins_with("--sunglint="): CarMesh.sun_glint = clampf(float(a.substr(11)), 0.0, 3.0)
		if a.begins_with("--flakes="): CarMesh.flakes = clampf(float(a.substr(9)), 0.0, 1.0)
		if a.begins_with("--lampreflect="): CarMesh.lamp_reflect = clampf(float(a.substr(14)), 0.0, 1.0)
		if a.begins_with("--carfill="): CarMesh.car_fill = clampf(float(a.substr(10)), 0.0, 2.0)
		if a.begins_with("--carshade="): CarMesh.car_shade = clampf(float(a.substr(11)), 0.0, 1.0)
		if a.begins_with("--metalbase="): CarMesh.metal_base = clampf(float(a.substr(12)), 0.0, 1.0)
	var refresh := func() -> void:
		if car_mesh != null: car_mesh.apply_look()
	var glb := CheckBox.new(); glb.text = "New car models"; glb.button_pressed = CarGlb.enabled
	glb.tooltip_text = "The high-resolution car models if they are installed (gamedata/cars/reloaded/), off = the original game's.\nReloads the track. --carglb=off"
	glb.toggled.connect(func(on: bool) -> void:
		CarGlb.enabled = on          # read by _load_track
		run_load(_track_job.bind(track_select.selected)))
	var mat := CheckBox.new(); mat.text = "Car materials"; mat.button_pressed = CarMesh.materials_on
	mat.toggled.connect(func(on: bool) -> void: CarMesh.materials_on = on; refresh.call())
	var sce := CheckBox.new(); sce.text = "Reflect scenery"; sce.button_pressed = CarMesh.scenery
	sce.toggled.connect(func(on: bool) -> void: CarMesh.scenery = on; refresh.call())
	for cb: CheckBox in [glb, mat, sce]: cb.focus_mode = Control.FOCUS_NONE; box.add_child(cb)    # one per line: two do not fit the panel
	var rl := Label.new(); rl.add_theme_font_size_override("font_size", 13)
	var rs := HSlider.new(); rs.min_value = 0.0; rs.max_value = 2.0; rs.step = 0.05; rs.value = CarMesh.reflect_strength
	rs.focus_mode = Control.FOCUS_NONE; rs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rs.size_flags_vertical = Control.SIZE_SHRINK_CENTER; rs.tooltip_text = "Car reflection strength (1 = default)"
	var set_k := func(v: float) -> void:
		CarMesh.reflect_strength = v; rl.text = "Reflections × %.2f" % v; refresh.call()
	rs.value_changed.connect(set_k); set_k.call(rs.value)
	var rrow := HBoxContainer.new(); box.add_child(rrow); rrow.add_child(rl); rrow.add_child(rs)
	# the paint's tuning rows (Car tab, "Advanced: paint & reflections"): the clear coat and its base roughness, 0 ... 1, ...
	box = adv
	_look_slider(box, "Coat", CarMesh.coat_strength, "Clear coat of the paint (%.2f = default)" % CarMesh.MAT_PARAMS.paint[3],
			func(v: float) -> void: CarMesh.coat_strength = v; refresh.call())
	_look_slider(box, "Paint roughness", CarMesh.paint_roughness,
			"Roughness of the paint under the clear coat (%.2f = default)" % CarMesh.MAT_PARAMS.paint[0],
			func(v: float) -> void: CarMesh.paint_roughness = v; refresh.call())
	_look_slider(box, "Coat reflection", CarMesh.coat_sky_gain,
			"Real scenery and sky in the clear coat: × its Fresnel F0 0.04 (1 = physical, %.2f = default).\nThe same in every scene and in tunnels" % CarMesh.COAT_SKY_GAIN,
			func(v: float) -> void: CarMesh.coat_sky_gain = v; refresh.call(), 3.0)
	_look_slider(box, "Coat limit", CarMesh.coat_knee,
			"Soft limit on bright sky and scenery in the paint's clear coat (%.2f = default, 0 = off; Remastered HDRI sky: × %.1f).\nNot deep in tunnels (it is measured on the sky), not on the sun glint" % [CarMesh.COAT_KNEE, CarMesh.COAT_KNEE_HDRI],
			func(v: float) -> void: CarMesh.coat_knee = v; refresh.call())
	_look_slider(box, "Sun glint", CarMesh.sun_glint, "The sun's highlight in the clear coat (1 = default)",
			func(v: float) -> void: CarMesh.sun_glint = v; refresh.call(), 3.0)
	_look_slider(box, "Metallic flakes", CarMesh.flakes,
			"Metallic flakes in the paint: fine glitter around the sun's reflection, seen up close (%.2f = default, 0 = off)" % CarMesh.FLAKES_DEFAULT,
			func(v: float) -> void: CarMesh.flakes = v; refresh.call())
	_look_slider(box, "Car fill light", CarMesh.car_fill,
			"Ambient once more on the car's side and down-facing faces (%.2f = default, 0 = off).\nOff in tunnels, at night and under overcast skies" % CarMesh.CAR_FILL,
			func(v: float) -> void: CarMesh.car_fill = v; refresh.call(), 2.0)
	_look_slider(box, "Light in the shade", CarMesh.car_shade,
			"How much of the car fill light and of the metallic base's surroundings is left where no sun reaches the road\naround the car (%.2f = default, 1 = the same as in the sun, also for the road the car mirrors). Only with the metallic base,\nnot at night or under overcast skies" % CarMesh.CAR_SHADE,
			func(v: float) -> void: CarMesh.car_shade = v)
	_look_slider(box, "Metallic base", CarMesh.metal_base,
			"Base coat of the paint as metal flakes: bright towards sun, sky and lamps, dark at steep angles;\nand a less blue sky in the reflections of paint, glass and rims\n(%.2f = default, 0 = off)" % CarMesh.METAL_BASE_DEFAULT,
			func(v: float) -> void: CarMesh.metal_base = v; refresh.call())
	_look_slider(box, "Lamp reflections", CarMesh.lamp_reflect,
			"Track lamps reflected by the car (%.2f = default); not × Reflections" % CarMesh.LAMP_REFLECT,
			func(v: float) -> void: CarMesh.lamp_reflect = v; refresh.call())

## A labelled 0 ... `top` slider row of the car look controls; `apply` gets the value.
func _look_slider(box: VBoxContainer, text: String, value: float, tip: String, apply: Callable, top := 1.0) -> void:
	var lb := Label.new(); lb.add_theme_font_size_override("font_size", 13)
	var sl := HSlider.new(); sl.min_value = 0.0; sl.max_value = top; sl.step = 0.01; sl.value = value
	sl.focus_mode = Control.FOCUS_NONE; sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER; sl.tooltip_text = tip
	var set_v := func(v: float) -> void:
		lb.text = "%s %.2f" % [text, v]; apply.call(v)
	sl.value_changed.connect(set_v); set_v.call(sl.value)
	var row := HBoxContainer.new(); box.add_child(row); row.add_child(lb); row.add_child(sl)

## Panels: PANEL_W px wide, fonts PANEL_SCALE of Godot's default 16 px and of the labels' own sizes.
const PANEL_W := 280.0
const PANEL_SCALE := 0.75

## A panel (PanelContainer > ScrollContainer > VBoxContainer) on the layer, full height; returns the box.
func _ui_panel_box(layer: CanvasLayer) -> VBoxContainer:
	var panel := PanelContainer.new()
	var th := Theme.new(); th.default_font_size = roundi(16 * PANEL_SCALE); panel.theme = th
	panel.anchor_left = 1.0; panel.anchor_right = 1.0; panel.anchor_bottom = 1.0
	panel.offset_top = 8; panel.offset_bottom = -8
	layer.add_child(panel)
	var scroll := ScrollContainer.new(); panel.add_child(scroll)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var box := VBoxContainer.new(); box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)
	return box

## Smaller labels (PANEL_SCALE) and long texts wrapped instead of cut at the panel's right edge; buttons and drop-downs
## that fill their width never widen the panel (their text is cut with an ellipsis, a drop-down's width does not follow
## its longest item).
func _style_panel(box: Control) -> void:
	for c in box.find_children("*", "Control", true, false):
		if c is Label and (c as Label).has_theme_font_size_override("font_size"):
			c.add_theme_font_size_override("font_size", roundi((c as Label).get_theme_font_size("font_size") * PANEL_SCALE))
		if c is CheckBox: (c as CheckBox).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		# (only where the button fills its width: one sized by its text in a row would shrink to nothing)
		if c is Button and not c is CheckBox and _fills_width(c as Control):
			(c as Button).clip_text = true; (c as Button).text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			if c is OptionButton: (c as OptionButton).fit_to_longest_item = false

## A control that takes the width it is given: expand-fill, or alone across a vertical box.
static func _fills_width(c: Control) -> bool:
	return c.size_flags_horizontal & Control.SIZE_EXPAND != 0 or not c.get_parent() is HBoxContainer

## Game settings panel at the right edge; the physics panel on its left, or at the edge while the other is hidden.
## Both start below the game HUD's bar, like the debug overlay (GameHud.bar_bottom, per frame from _process).
func _place_panels() -> void:
	var top := 8.0 + (game_hud.bar_bottom() if game_hud != null else 0.0)
	ui_panel.offset_left = -8 - PANEL_W; ui_panel.offset_right = -8; ui_panel.offset_top = top
	var x := -(PANEL_W + 8.0) if ui_panel.visible else 0.0
	phys_panel.offset_left = -8 - PANEL_W + x; phys_panel.offset_right = -8 + x; phys_panel.offset_top = top

func _scan_cars() -> void:
	car_files.clear(); car_select.clear()
	var d := DirAccess.open(GamePaths.CARS)
	if d:
		for f in d.get_files():
			if f.ends_with(".json") and not f.ends_with("_tuned.json"): car_files.append(f)
	car_files.sort()
	for f in car_files: car_select.add_item(f.get_basename())
	if car_files.is_empty():
		status.text = "No cars in gamedata/cars/. Export them first:\npython3 toolkit/nfsse/pbs.py export <CARSPECS> gamedata/cars"
		_sync_sliders()
	else:
		var i := maxi(car_files.find("DVIPER.json"), 0)
		car_select.select(i); _on_car_selected(i)

func _on_car_selected(i: int) -> void:
	var txt := FileAccess.get_file_as_string(GamePaths.CARS + "/" + car_files[i])
	var data = JSON.parse_string(txt)
	if typeof(data) != TYPE_DICTIONARY:
		status.text = "Cannot read JSON: " + car_files[i]; return
	if not car.load_pbs(data):          # invalid values (CarModel.pbs_problems, in the log): the previous car stays
		status.text = "Invalid car values in %s (see the log); %s kept" % [car_files[i], car.car_name]
		var prev := car_files.find(car.car_name + ".json")
		if prev >= 0: car_select.select(prev)
		return
	cam_heading = car.heading
	crash_cam.eye_y = float(car.pbs.get("menu_36c", 0.9))   # modes 0 and 10 (0x147be / 0x147c4)
	_sync_sliders()
	_update_aid_checks()
	_drivelog_end("car")        # another car: the race's log ends (an armed log: a new file from the next race start)
	status.text = "%s loaded" % car.car_name
	var no_sound := snd.load_car(car.car_name)       # reloads the sound banks for this car
	if no_sound != "": status.text += "\n" + no_sound
	var no_dash := cockpit.load_car(car, car.car_name)   # and the dashboard of the cockpit view
	if no_dash != "": status.text += "\n" + no_dash
	var no_model := _load_body(car.car_name)             # and its 3D model
	if no_model != "": status.text += "\n" + no_model
	if game_hud.hint != "": status.text += "\n" + game_hud.hint

## ABS / traction control checkboxes: enabled only for a car that has the aid (PBS 0x334 / 0x338).
func _update_aid_checks() -> void:
	if abs_check == null: return
	abs_check.disabled = not car.abs_pbs; tc_check.disabled = not car.tc_pbs
	abs_check.text = "ABS%s" % ("" if car.abs_pbs else " (not on this car)")
	tc_check.text = "Traction control%s" % ("" if car.tc_pbs else " (not on this car)")

func _reload_car() -> void:
	if car_select.selected >= 0: _on_car_selected(car_select.selected)

func _sync_sliders() -> void:
	for k in sliders:
		if car.p.has(k): sliders[k].set_value_no_signal(car.p[k]); _label(k)

func _label(k: String) -> void:
	for prm in PARAMS:
		if prm[0] == k:
			var l: Label = sliders[k].get_parent().get_node("L_" + k)
			l.text = "%s: %s" % [prm[4], str(snappedf(car.p[k], prm[3]))]

func _on_slider(v: float, k: String) -> void:
	car.p[k] = v; _label(k)

func _export() -> void:
	var c := car.to_pbs()
	if c.is_empty(): status.text = "No PBS car loaded."; return
	var path := GamePaths.car_json(car.car_name + "_tuned")
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		status.text = "Cannot write %s (error %d)" % [ProjectSettings.globalize_path(path), FileAccess.get_open_error()]; return
	f.store_string(JSON.stringify(c, " "))
	f.close()
	status.text = "Written: %s\npython3 toolkit/nfsse/pbs.py build gamedata/cars/%s_tuned.json %s.PBS" % [
		ProjectSettings.globalize_path(path), car.car_name, car.car_name]

func _input_axis() -> Array:
	var thr := Input.get_action_strength("throttle")
	var brk := Input.get_action_strength("brake")
	var st := Input.get_action_strength("left") - Input.get_action_strength("right")
	# steering and pedal devices: keys (the game's ramps, 0x483e4 / 0x48990) or the gamepad (Reloaded: direct analog input,
	# CarModel.steer_analog / pedal_analog, no ramp); per input the last device used wins
	var pads := Input.get_connected_joypads()
	var sd := steer_device(st, -Input.get_joy_axis(pads[0], JOY_AXIS_LEFT_X) if pads.size() > 0 else 0.0, steer_pad,
		pads.size() > 0)
	steer_pad = sd[0]; st = sd[1]
	if thr != 0.0 or brk != 0.0: pedal_pad = false
	if pads.size() > 0:
		var j := pads[0]
		var tr := Input.get_joy_axis(j, JOY_AXIS_TRIGGER_RIGHT); var tl := Input.get_joy_axis(j, JOY_AXIS_TRIGGER_LEFT)
		if thr == 0.0 and brk == 0.0 and (tr > 0.05 or tl > 0.05): pedal_pad = true
		if pedal_pad: thr = tr; brk = tl
	else:
		pedal_pad = false
	if shot_frames >= 0 and shot_seg >= 0:   # screenshot on a track segment: short run, straight on
		var go := shot_frames - shot_go
		thr = 1.0 if go >= 0 and (go < 60 or shot_go > 0) and not shot_stand and not shot_brake else 0.0; st = shot_steer; steer_pad = false; pedal_pad = false
		if go < 0: brk = 1.0
		if shot_brake and shot_released < 0: brk = 1.0
		if shot_launch >= 0: thr = 1.0; brk = 0.0
		if shot_steer_ticks >= 0 and car.race_tick > shot_steer_ticks: st = 0.0
		if not shot_steer_seq.is_empty():
			st = 0.0
			var t0 := 0.0
			for e: Vector2 in shot_steer_seq:
				if car.race_tick >= t0 and car.race_tick < t0 + e.y: st = e.x; break
				t0 += e.y
	elif shot_frames >= 0:   # scripted run for the screenshot: accelerate, then turn
		thr = 1.0; st = 0.6 if shot_frames > 240 and shot_launch < 0 else 0.0; steer_pad = false; pedal_pad = false
	car.steer_analog = steer_pad; car.pedal_analog = pedal_pad
	return [thr, brk, st]

## Which device steers (`_input_axis`): `key` = the keys' axis (left - right), `pad` = the stick's x (+ = left), `was` =
## the stick steered before (steer_pad), `connected` = a gamepad is there. The last device used wins: a key turns the
## stick off, a stick outside the steering curve's dead zone (CarModel.STEER_DEAD_ZONE, below it the angle is 0 anyway)
## turns it on and wins over a key held at the same time; inside the dead zone the stick keeps what it had. Returns
## [steer_pad, the steering input]; no gamepad: the keys.
static func steer_device(key: float, pad: float, was: bool, connected: bool) -> Array:
	if not connected: return [false, key]
	var on := was and key == 0.0
	if absf(pad) > CarModel.STEER_DEAD_ZONE: on = true
	return [on, pad if on else key]

var cam_heading := 0.0       # camera heading (camera struct +0x78), follows the car's heading
var cam_mode := 3            # game camera mode = index into GAME_CAMS; GAME_CAMS.size() = the old Reloaded camera
var cam_seg := 0             # the camera's own track segment (camera struct +0x38)
var cam_shake := 0.0         # [0x4ba20], pitch shake of the cockpit view in game angle units (1/256 circle)
var cam_select: OptionButton
var inspect: InspectCam     # Reloaded: the inspection camera (I; --inspect / --inspectat / --inspectpose; inspect_cam.gd)
var cam_pan := 0.0           # Reloaded: chase views orbit the car by this angle (radians; positive = counter-clockwise
							 # seen from above, the camera swings out to the car's right)
var pan_slider: HSlider
var rumble := Rumble.new()    # gamepad rumble (rumble.gd)
var rumble_prop_hits := 0     # CarModel.prop_hits at the last frame (a rise = a new roadside object hit)
var rumble_landed := false    # _rumble_tick: a landing in a tick since the last frame ...
var rumble_landing := 0.0     # ... the hardest one's speed (m/s)
var rumble_shift := -1.0      # _rumble_tick: the shift sound since the last frame, throttle 0 ... 1 (< 0 = none)
var rumble_gate := false      # _rumble_tick: a gear change began since the last frame (shift stage 1)
var look_back_on := true     # Reloaded: B looks back (LOOK_BACK_TIME); panel checkbox, --nolookback = off
var look_back_t := 0.0       # chase views' turn, 0 = forward ... 1 = backwards (linear; eased in _update_camera)
var cam_view_key := Vector2i(-1, 0)   # the drawn view (mode, bumper camera) of the last frame: a change is a cut (post_fx.gd camera_cut)
var look_back_hold := false  # --lookback: look back as if B were held (screenshots)
var hud_scale_slider: HSlider   # game panel: GameHud.element_scale (--hudscale=<0.4..1>)
var steer_pad := false       # steering with the gamepad's left stick (direct analog input, CarModel.steer_analog)
var pedal_pad := false       # pedals with the gamepad's triggers (direct analog input, CarModel.pedal_analog)
var shift_latch := 0         # Reloaded: a shift key press (2 = up, 1 = down) not yet seen by a tick (shift_for_tick)
var gearbox_check: CheckBox  # automatic / manual gearbox (T)
var abs_check: CheckBox      # player options ABS / traction control
var tc_check: CheckBox

## Simulation runs in the car's own fixed 30 Hz ticks; stepped here per rendered frame.
func _simulate(dt: float) -> void:
	if Input.is_action_just_pressed("reset"): _reset()
	if Input.is_action_just_pressed("drivelog"): set_drivelog_armed(not drivelog_armed)
	_race_sync()
	# every race start (the race start, R, a new track, Configure Race) begins the log in memory: the pre-roll keeps
	# the countdown (dropped at the green light unless armed); armed, the file opens at once with what is buffered, so
	# a log armed during the countdown still holds the race start (replayable). After green W only arms.
	if not drivelog_on and _drivelog_race_fresh(): _drivelog_begin()
	if drivelog_armed and drivelog_on and drivelog_file == null:
		if race_start.clock > 0:
			drivelog_buf.append("#ev %d armed countdown=1 to_go=%d" % [drivelog_tick,
				roundi(float(RaceStart.GO - race_start.clock) / RaceStart.CLOCK_PER_TICK)])
		_drivelog_open(_drivelog_next_path())
	# nitro (0x3ed8e): with the NITRO cheat checkbox on, N + Shift starts a boost (the game's N + B alternative and
	# its B + R + W combination with the automatic are not wired in Reloaded: B is the look-back key)
	car.nitro_keys = Input.is_physical_key_pressed(KEY_N) and Input.is_physical_key_pressed(KEY_SHIFT)
	if Input.is_action_just_pressed("gearbox"): gearbox_check.button_pressed = not car.auto_shift   # calls set_automatic
	car.handbrake = Input.is_action_pressed("handbrake")     # the race take-over (race_end.gd) overrides it per tick
	if shot_handbrake >= 0 and shot_frames >= 0: car.handbrake = car.race_tick <= shot_handbrake   # --handbrake
	var i := _input_axis()
	snd.horn = Input.is_action_pressed("horn")
	# shift key held (the car acts on a new press, 0x48714): 1 = down (Z), 2 = up (A)
	var shift := 2 if Input.is_action_pressed("shift_up") else (1 if Input.is_action_pressed("shift_down") else 0)
	if shot_launch >= 0 and car.race_tick >= shot_launch and car.race_tick < shot_launch + 4: shift = 2   # --launch
	# Reloaded: a press is latched until a tick sees it (the level alone loses a tap between two 30 Hz ticks); the newest
	# press wins, up over down in the same frame as for the level
	if Input.is_action_just_pressed("shift_up"): shift_latch = 2
	elif Input.is_action_just_pressed("shift_down"): shift_latch = 1
	var latch_due := true        # only the frame's first tick takes the latch (_tick_shift)
	var resets := race_end.void_resets
	if Input.is_action_just_pressed("mark"): drivelog_mark()
	drivelog_in = [i[0], i[1], i[2], shift]
	var ops := _opponents()
	traffic.player_horn = snd.horn
	if Input.is_action_just_pressed("flash"): traffic.player_flash = true
	lockstep = road != null and (not ops.is_empty() or traffic.active)
	if lockstep:
		# with other cars: every car's tick (the player, then the opponents in race order), then the car-to-car
		# collisions of every pair, once per physics tick (the game's 0x1c878 after all car ticks); the opponents' own
		# accumulators follow the player's for the drawing
		Opponent.link_field(ops, car)
		for o: Opponent in ops: o.prepare()
		if shot_opp_ahead > 0: ops[0].ai.hold = true      # --oppahead: the opponent stands where it was put
		drivelog_frame += 1
		car._acc += dt
		var t0 := Time.get_ticks_usec()
		var nt := 0
		while car._acc >= 1.0 / CarModel.TICK:
			car._acc -= 1.0 / CarModel.TICK
			race_end.tick_one(car, i[0], i[1], i[2], _tick_shift(shift, latch_due))
			latch_due = false
			_rumble_tick()
			for o: Opponent in ops: o.ai.tick()
			if traffic.active: traffic.tick(car, _race_cars())   # the road traffic after the racers (traffic.gd)
			_collide()
			_race_tick()
			if drivelog_on: _drivelog_finish()
			for o: Opponent in ops: o.sound_tick()   # engine, wind, tyres, crashes and horn (3D, car_sound.gd; horn: ai_tactics.gd)
			nt += 1
		if nt > 0: tick_usec = lerpf(tick_usec, float(Time.get_ticks_usec() - t0) / nt, 0.1) if tick_usec > 0.0 else float(Time.get_ticks_usec() - t0) / nt
		for o: Opponent in ops: o.car._acc = car._acc
	else:
		# = car.step, unless the game takes the car over (race_end.step, with the standings after each tick)
		car._acc += dt
		while car._acc >= 1.0 / CarModel.TICK:
			car._acc -= 1.0 / CarModel.TICK
			race_end.tick_one(car, i[0], i[1], i[2], _tick_shift(shift, latch_due))
			latch_due = false
			_rumble_tick()
			_race_tick()
	# the car left the road: the rest of the reset (camera, HUD); with an opponent only the player is put back
	if race_end.void_resets != resets:
		if drivelog_on: drivelog_buf.append("#ev %d reset player left_road=1" % drivelog_tick)
		_reset(not _opponents().is_empty())
	# the race's end: the player past the finish (race_end.gd status 2: open roads the finish segment, circuits the laps)
	if drivelog_on and race_end.enabled and road != null and race_end.car_status(car) == 2:
		_drivelog_end("finish")
	if drivelog_on and drivelog_file == null and not race_start.counting(): stop_drivelog()   # green: pre-roll dropped
	if car.wall_hit_peak > 0.0: rumble.hit_wall(car.wall_hit_peak); car.wall_hit_peak = 0.0
	if car.prop_hits > rumble_prop_hits: rumble.hit_prop(absf(car.v_long))     # a sign, lamp, tree ...: a thump by the speed
	rumble_prop_hits = car.prop_hits
	if rumble_landed: rumble.land(rumble_landing)
	if rumble_gate: rumble.shift_gate()
	if rumble_shift >= 0.0: rumble.shift(rumble_shift)
	rumble_landed = false; rumble_landing = 0.0; rumble_shift = -1.0; rumble_gate = false
	rumble.update(car, dt)

## The shift key of the next player tick: the frame's level, on the frame's first tick (`latch_due`) with the latched
## press (shift_for_tick); also the drive log's shift_key column (the value the tick gets, before the countdown's gate).
func _tick_shift(level: int, latch_due: bool) -> int:
	var d := shift_for_tick(level, shift_latch, car.shift_key_prev, race_start.counting(), latch_due)
	shift_latch = d.y
	drivelog_in[3] = d.x
	return d.x

## Reloaded's shift latch (the input layer in front of the port; CarModel._shift_keys, 0x48714, acts on a change of the
## key value between two ticks): `level` = the key held now (0 none, 1 down, 2 up), `latch` = a press since the last
## tick that took it, `prev` = the key value the car's last tick saw (CarModel.shift_key_prev), `gated` = the countdown
## (RaceStart.gate_shift: no press reaches the car), `first` = the frame's first tick (only it takes the latch; a later
## one gets the level, and when the level is the latched key's change itself, the latch is spent with it). Returns (the
## tick's key value, the latch afterwards):
## - no latch, or the countdown: the level; the latch is dropped (a press in the countdown never shifts, not at green).
## - the pressed key still held: the level; it is the press's change unless the last tick saw that key too (pressed
##   again between two ticks): then 0 for this tick and the latch kept, so the next frame's first tick has the change.
## - no key held: the latch (a tap between two ticks); if the last tick saw that key, 0 and the latch kept as above.
## - the other key held: the latch first when both are new to the car (the held key's change follows on the next tick);
##   when the last tick saw the held key already, the latch is dropped: the tick after it would hand the held key over
##   as a new press (a second, unwanted shift), which only a change of CarModel could avoid; likewise dropped when the
##   last tick saw the latched key (it cannot change twice in one tick).
static func shift_for_tick(level: int, latch: int, prev: int, gated: bool, first := true) -> Vector2i:
	if latch == 0 or gated: return Vector2i(level, 0)
	if not first: return Vector2i(level, 0 if level == latch and prev != level else latch)
	if level == 0 or level == latch:
		if prev == latch: return Vector2i(0, latch)
		return Vector2i(latch, 0)
	if prev != level and prev != latch: return Vector2i(latch, 0)
	return Vector2i(level, 0)

## Rumble events of the player's car that hold for one physics tick only, kept until the next drawn frame takes them
## (several ticks per frame: the hardest landing, a gear change's start and its shift sound).
func _rumble_tick() -> void:
	if car.landed: rumble_landed = true; rumble_landing = maxf(rumble_landing, car.landing)
	# a gear change sets shift_anim to 16 and the same tick counts it down to 15 (0x40c18): 15 only in that tick
	if car.shift_anim == 15: rumble_gate = true
	if car.shift_sound: rumble_shift = maxf(rumble_shift, maxi(car.pedal_pos, car.pedal_saved) / 255.0)

## Car-to-car collisions of this tick (car_collision.gd) and their sounds (the player's sound object plays every
## contact once, at the contact point).
func _collide() -> void:
	if traffic.active: collision.step(_race_cars() + traffic.collide_cars(_race_cars()))
	else: collision.step(_race_cars())
	if traffic.active: traffic.after_collisions(collision.last_events)   # a hit traffic car becomes a wreck
	for e: Dictionary in collision.last_events:
		if e.sound: snd.car_hit(e.j, e.pos)
		if (e.a == car or e.b == car) and e.j >= CarCollision.SOUND_GATE: rumble.hit_cars(e.j)   # resting contacts stay quiet
		for o: Opponent in _opponents():
			if e.a == o.car or e.b == o.car: o.ai.contact(e.j_ai)   # the AI merges back from where it was put (a light one: holds its track)

var tick_usec := 0.0                   # lockstep: physics + AI + collisions per tick (us, smoothed; the F3 text)

## The race's standings follow the racers (race_order.gd): another set of cars or another road starts them anew, as
## does `force` (the race's start: _reset). The laps count only in a race (free driving: no finish on a circuit).
func _race_sync(force := false) -> void:
	race.laps = race_laps if race_on else 0
	var cars := _race_cars()
	var same := not force and race.road == road and race.racers.size() == cars.size()
	if same:
		for k in cars.size():
			if race.racers[k].car != cars[k]: same = false; break
	if same: return
	var ais: Array = [null]
	for o: Opponent in _opponents(): ais.append(o.ai)
	race.setup(road, cars, ais)
	race_ticks = 0
	results_shown = false
	if results != null: results.close()

## After every physics tick (all cars and the collisions): the standings with the race time (the race clock with the
## race simulation, else the ticks since the start).
func _race_tick() -> void:
	race_ticks += 1
	race.update(race_start.race_time() if race_start.enabled else float(race_ticks) / CarModel.TICK)

## Circuits: laps of a race (race setup, --laps), from the next race start.
func set_laps(n: int) -> void:
	race_laps = clampi(n, 1, RaceOrder.LAPS_MAX)
	race.laps = race_laps if race_on else 0

## Every AI opponent of the race on a road (traffic and police join here later).
func _opponents() -> Array:
	var r: Array = []
	for o: Opponent in opponents:
		if o.road != null: r.append(o)
	return r

## Every car of the race: the player's and every opponent's. Collisions and every AI's racecraft use this list.
func _race_cars() -> Array:
	var r: Array = [car]
	for o: Opponent in _opponents(): r.append(o.car)
	return r

## Race simulation (Reloaded option, default off): the game's race logic: the ends of the open roads
## (race_end.gd: finish take-over 0x10180, start-area hold) and the race start (race_start.gd: race clock,
## countdown with the start lights, shift keys ignored until the green light, start camera). Switching it on
## starts a race: back to the start with the countdown.
func _set_race_sim(on: bool) -> void:
	race_end.enabled = on; race_start.enabled = on
	if on: _reset()
	else: race_start.end_intro()

## Starts (on: back to the start with the countdown) or ends the race simulation; keeps "Cancel Race" in sync.
func set_race(on: bool) -> void:
	set_paused(false)                                # a new race or Cancel Race ends the pause
	_drivelog_end("race_on" if on else "race_off")   # on: a new race (_reset), off: free driving, nothing recorded
	race_on = on; _set_race_sim(on)
	if not on and results != null: results.close()
	race.laps = race_laps if race_on else 0
	if cancel_race_btn != null: cancel_race_btn.disabled = not on

## Back to the start: the origin of the test ground or the start of the track.
## `player_only` (the player's car left the road data while an opponent races, race_end.gd "Leaving the road"; owner
## 2026-12-09): only the player's car is put back on its grid place (standing, in N, as after R: camera, skid marks,
## crash camera, suspension, headlights); the race goes on: the opponent drives on from where it is, the race clock and
## the HUD's time run on (no countdown, no start camera: the shift keys work at once), the collision counters stay.
## The opponent's rubber band and racecraft see the player at the start from the next tick on.
func _reset(player_only := false) -> void:
	if drivelog_on:
		drivelog_buf.append("# reset")
		drivelog_buf.append("#ev %d reset player only=%d" % [drivelog_tick, int(player_only)])
		drivelog_race.fin = false
		_drivelog_flush()
		if not player_only: _drivelog_end("reset")   # the race starts anew: a new file from it (_simulate)
	if not player_only: set_paused(false)   # a new race (the race start, a new track, the race simulation switched)
	shift_latch = 0                # a press before the reset does not shift the car at its new start
	race_end.reset(car); car.reset(); _player_grid(); skids.end(SKID_KEY); cam_heading = car.heading; cam_seg = car.segment; cam_shake = 0.0   # 0x2f23e
	crash_cam.reset(car, mini(cam_mode, CAM_COCKPIT_FALLBACK))   # 0x635c8: timer 0
	post.camera_cut()                 # the camera jumps with the car (post_fx.gd camera_cut)
	if car_mesh != null: car_mesh.reset_suspension()
	if not player_only:
		game_hud.reset()
		race_start.reset(car)          # race clock 0; with the race simulation the countdown and the start camera
		for o: Opponent in opponents: o.restart()
		collision.reset()
		traffic.reset_window(car, true, _race_cars())   # the windows filled anew around the start (the grid kept free)
		_race_sync(true)               # the standings start anew (laps, times, order)
	else:
		race.reset_car(car)            # his lap count starts again (finished stays finished)
	if car_lights != null: car_lights.auto_reset()   # headlights Auto: from the start node at once
	listen_snap = true             # the listener without an ease, its Doppler velocity anew (_place_listener)

## Orientation of the car body: heading, tilted onto the road plane (`up`).
func _body_basis(h: float, up: Vector3) -> Basis:
	var fwd := Vector3(sin(h), 0, cos(h))
	fwd = (fwd - up * fwd.dot(up)).normalized()
	return Basis(up.cross(fwd), up, fwd)

## The pause (the game's P, pad Start; Reloaded's own state, not get_tree().paused, which would stop this script and the
## panels): no physics tick of any car (_simulate skipped: no AI, collisions, race clock, countdown, standings, drive
## log lines, rumble, driving keys) and nothing that runs on the frame time (`fdt` 0: camera easing, HUD clock, light
## fades, lighthouse; the car meshes, skid marks and particles are not stepped). car._acc gathers nothing meanwhile, so
## the resume has no catch-up. The panels, F3 / F4 / F8 / M and C go on.
func set_paused(on: bool) -> void:
	if on and (loading.active or results.visible): return     # no pause during a load or over the results table
	if on == paused: return
	paused = on
	shift_latch = 0                          # no press from before the pause (or during it) shifts after it
	snd.set_paused(on)                       # every voice held where it is (CarSound.set_paused), the SFX bus muted
	for o: Opponent in opponents:
		if o.sound != null: o.sound.set_paused(on)
	traffic.set_paused(on)                  # its honks held too
	SoundBuses.set_paused(on)
	fx.set_frozen(on)                        # the particles in the air stand
	skids.set_process(not on)                # the skid marks' fade clock stands
	if on: rumble.stop()
	pause_box.visible = on

## The inspection camera (I) on / off: the game pauses while it is on (without the pause box) and resumes on
## leaving unless it was paused before (inspect_cam.gd).
func _set_inspect(on: bool) -> void:
	if on:
		inspect.was_paused = paused
		set_paused(true); pause_box.visible = false
	inspect.set_active(on, cam)
	hud_text_wait = 0.0                      # the text with / without the pose at once
	if not on:
		if not inspect.was_paused: set_paused(false)
		pause_box.visible = paused
	post.camera_cut()

## The inspection camera's view (free while on, or the command line's placement relative to the car): the body
## drawn, no dashboard or mirror, the sound as outside.
func _inspect_view() -> void:
	if cam_view_key != Vector2i(-2, 0): cam_view_key = Vector2i(-2, 0); post.camera_cut()
	look_back_t = 0.0; listen_at_cam = false
	body.visible = true; cockpit.visible = false
	_mirrors_on(false)
	snd.in_car = sound_view == 1; snd.closed_cabin = sound_view == 1; snd.seat_x = 0.0
	if road != null: cam_seg = car.segment
	inspect.place_camera(cam, body, car_mesh, get_process_delta_time())
	_set_horizon_scale(inspect.hfov_43())

func _process(dt: float) -> void:
	if inspect.take_toggle(): _set_inspect(not inspect.active)
	if Input.is_action_just_pressed("pause") and not inspect.active: set_paused(not paused)
	if shot_pause >= 0 and shot_frames == shot_pause: set_paused(true)   # --pauseat
	var fdt := 0.0 if paused else dt          # the frame time of what freezes with the pause
	if not paused:
		if not ((perf != null and perf.place()) or (flicker != null and flicker.place())): _simulate(dt)   # (--perf / --flicker place the car themselves)
		for o: Opponent in opponents: o.place(dt)    # ticked in _simulate (lockstep); without a road nothing
		traffic.place(car._acc, dt)                    # the traffic's models (between ticks) and its honks
	ai_lines.update(_opponents())
	if ai_legend.visible:      # right of the tachometer (about 310 px wide at HUD scale 1 on 900 px of height)
		ai_legend.offset_left = 16.0 + 310.0 * game_hud.element_scale * get_viewport().get_visible_rect().size.y / 900.0
		ai_legend.offset_right = ai_legend.offset_left + ai_legend.get_combined_minimum_size().x
	if ai_plan_label.visible:
		var ops := _opponents()
		if ops.is_empty(): ai_plan_label.text = "AI: -"
		else:
			var oai: AiDriver = (ops[0] as Opponent).ai
			ai_plan_label.text = "AI: " + AiLines.kind_text(oai)
			ai_plan_label.add_theme_color_override("font_color", AiLines.KIND_COLORS[AiLines.kind(oai)])
	var rp := car.render_pos(); var rh := car.render_heading()
	body.position = Vector3(rp.x, car.render_height(), rp.y)
	if road != null: body.basis = car.render_basis(rh)     # height, pitch and roll of the car (0x38808)
	else: body.basis = _body_basis(rh, Vector3.UP)
	if not paused:
		skids.draw(SKID_KEY, body.transform, car_mesh, car.skid_f, car.skid_r, car.slide_f, car.slide_r,
				car.segment if road != null else -1)   # after the body is placed; the look is per wheel
		fx.draw(SKID_KEY, body.transform, car_mesh, car, road)
	if road != null and road.knocked != prop_drawn: _draw_props()
	_animate_props()
	_update_camera(fdt, rh)
	if trail_cam > 0.0 and not paused: _trail_camera(dt)
	if traffic.active: traffic.cam_eye = cam.global_position   # one more eye of the traffic's "in view" (the start camera ...)
	_place_listener(fdt)
	track_overlaps.update(cam_seg)                        # after the camera: main view, mirror, look back
	remastered_grass.update(cam_seg)                          # Remastered: grass around the camera (off: nothing)
	remastered_scatter.update(cam_seg)
	remastered_horizon.update(env)                            # ... its haze follows the scene's
	game_hud.map_cars = [{"car": car, "slot": 0}]           # the map's cars by race slot (hud.gd)
	for k in opponents.size():                              # car k + 1 of the race: map slot k + 1
		if (opponents[k] as Opponent).road != null: game_hud.map_cars.append({"car": opponents[k].car, "slot": k + 1})
	game_hud.step(fdt, car, road, not cockpit.visible)      # tachometer outside the cockpit view; map board / dashboard
	if race_on and not results_shown and race.finished(car):  # the player's finish: the results table (results.gd)
		set_paused(false)
		results.track_title = road.track_name if road != null else ""
		results.open(); results_shown = true
	_place_panels()                                         # below the HUD's bar (start lights, F8)
	_tunnel_light(fdt)
	_car_shade(fdt)
	if lighthouse != null: lighthouse.update(fdt, scene_light.haze_now)   # after the fog's place (_tunnel_light)
	if paused: pass                                    # paused: the body as it was
	elif car_mesh != null: car_mesh.update(car, dt)    # lean, suspension, wheels, brake lights
	else:
		for w in body.get_children():
			if w.name.begins_with("wheel_f"): w.rotation.y = deg_to_rad(car.steer_eff * 360.0 / 256.0)
	_car_lights(fdt)
	hud_text_wait -= dt
	if not debug_overlay.visible: hud_text_wait = 0.0      # off (F3): not built, fresh when it is switched on
	elif hud_text_wait <= 0.0 or loading.shot_path != "":   # (--shot: the picture's own frame)
		hud_text_wait = HUD_TEXT_S; hud.text = _hud_text()
	if debug_map.visible:                                   # the map's cars: one entry per CarModel
		debug_map.road = road
		debug_map.entries = [{"car": car, "kind": "player"}]
		for k in opponents.size():
			var o: Opponent = opponents[k]
			if o.road != null: debug_map.entries.append({"car": o.car, "kind": "opponent", "slot": k + 1, "info": o.ai.rubber_short()})
		if traffic.active: debug_map.entries.append_array(traffic.map_entries())
	_drivelog_overlay()
	if mark_hide > 0.0:
		mark_hide -= dt
		if mark_hide <= 0.0: mark_label.visible = false
	if perf != null: perf.step(dt)
	if flicker != null: flicker.step()
	if shot_frames >= 0:
		shot_frames += 1
		if shot_frames > 60: fps_acc += Vector2(dt, 1.0)      # --print-fps: mean frame time from frame 60 on
		var due := shot_frames == ((shot_at if shot_at > 0 else 120) if shot_seg >= 0 else 330)
		if shot_brake: due = car.v_long < 50.0 / 3.6 or shot_frames == 3000
		if shot_brake and shot_release >= 0:
			if due and shot_released < 0: shot_released = shot_frames
			due = shot_released >= 0 and shot_frames == shot_released + shot_release
		if shot_when != "": due = (shot_frames > 240 and _traffic_shot_due()) or shot_frames == 30000
		if shot_air > 0: due = car.air_ticks >= shot_air or shot_frames == 600
		elif shot_air < 0: due = car.air_ticks < 0 or shot_frames == 600
		if shot_clip >= 0: due = shot_frames >= shot_clip
		if bench_ticks.y >= 0:
			var st_ := fx.stat_take()
			var vp := get_viewport().get_viewport_rid()
			due = car.race_tick >= bench_ticks.y
			if car.race_tick >= bench_ticks.x:
				bench.append([dt * 1000.0, st_.x, st_.y, RenderingServer.viewport_get_measured_render_time_cpu(vp),
						RenderingServer.viewport_get_measured_render_time_gpu(vp), fx._smoking])
			if due: _bench_report()
		if "--fxlog" in OS.get_cmdline_user_args() and shot_frames % 10 == 0:   # particle sources per 10 frames (debug)
			var fl: Dictionary = fx.last.get(SKID_KEY, {})
			var ht: Array = fx.heats[SKID_KEY].axle if fx.heats.has(SKID_KEY) else [0.0, 0.0]
			print("fx f%d t%d %.0f km/h gear %d rpm %d spin %s lock %s%s rear %.0f deg | power f %.0f r %.0f W/kg heat f %.2f r %.2f lim %.1f %.1f | smoke %.2f dust %.2f snow %.2f crash %.0f | %s" % [
				shot_frames, car.race_tick, car.vel.length() * 3.6, car.gear, int(car.rpm), car.wheelspin, car.locked_f,
				car.locked_r, SmokeSource.rear_slip_deg(car), SmokeSource.axle_power(car, true), SmokeSource.axle_power(car, false),
				ht[0], ht[1], car.lim_front, car.lim_rear, fl.get("smoke", 0.0), fl.get("dust", 0.0), fl.get("snow", 0.0),
				fl.get("crash", 0.0), fx.emitted(SKID_KEY)])
		if due:
			if fps_acc.y > 0.0 and "--print-fps" in OS.get_cmdline_user_args():
				print("FPS %.1f (%.2f ms, %d frames)" % [fps_acc.y / fps_acc.x, 1000.0 * fps_acc.x / fps_acc.y, int(fps_acc.y)])
			for a in OS.get_cmdline_user_args():
				if a.begins_with("--shot=") and DisplayServer.get_name() != "headless":
					get_viewport().get_texture().get_image().save_png(a.substr(7))
			get_tree().quit()

## The debug overlay's text (F3).
func _hud_text() -> String:
	var d := car.dbg
	var gname := "%s (%s; A/Z shift, T)" % [car.gear_name(), "auto" if car.auto_shift else "manual"]
	var t := "%s   %3d km/h   Gear %s   %5d rpm%s\nSlip angle F %5.1f°  R %5.1f°   Grip usage F %3d%%  R %3d%%\nGrip limit F %4.1f  R %4.1f m/s²   Long. %5.1f  Lat. %5.1f m/s²   Yaw %5.1f°/s\nSteering %s %5.1f  effective %5.1f (1/256 circle)%s%s\n%s\nArrows · R = reset · H = horn · C = view · B = look back · L = flash · F1 = settings · F2 = physics · F3 = this text / FPS graph · F4 = track map · F8 = HUD · M = map · P = pause · W = drive log · Q = log marker · I = inspect camera · gamepad" % [
		car.car_name, int(car.v_long * 3.6), gname, int(car.rpm), "  [Rally]" if car.mode_m else "",
		d.get("slip_f", 0.0), d.get("slip_r", 0.0), int(d.get("sat_f", 0.0) * 100), int(d.get("sat_r", 0.0) * 100),
		d.get("lim_f", 0.0), d.get("lim_r", 0.0), d.get("ax", 0.0), d.get("ay", 0.0), rad_to_deg(car.yaw_rate),
		"pad" if car.steer_analog else "keys", car.steer, car.steer_eff,
		"   Squeal" if car.squeal else "", "   Skid marks" if car.skid_f or car.skid_r else "", _track_hud()]
	if inspect.active:
		t += "\nInspect camera %s   (WASD / arrows, E / Q = up / down, right mouse = look, wheel = zoom, Shift / Ctrl = faster / slower, I = back)" % inspect.pose_text(cam, body, car_mesh)
	if opponent != null and road != null: t += "\n" + opponent.ai.rubber_text() + "\n" + opponent.ai.rc.text()
	if opponents.size() > 1 and road != null:
		t += "\n%d opponents: physics + AI + collisions %.2f ms per tick (first opponent above)" % [opponents.size(), tick_usec / 1000.0]
	if traffic.active: t += "\n" + traffic.text() + ("; all cars %.2f ms per tick" % (tick_usec / 1000.0))
	return t

## --fxbench: mean, 99th percentile and worst of the frame time, the particle step's CPU time, the puffs per frame and
## the viewport's render CPU / GPU time over the recorded frames, plus a series per 30 frames.
func _bench_report() -> void:
	if bench.is_empty(): return
	var names := ["frame ms", "fx cpu us", "puffs", "render cpu ms", "render gpu ms", "smoking cars"]
	print("FXBENCH %d frames (physics ticks %d ... %d), particles %s" % [bench.size(), bench_ticks.x, bench_ticks.y,
			"on" if fx.enabled else "off"])
	for i in names.size():
		var v: Array = []
		for b in bench: v.append(float(b[i]))
		v.sort()
		var m := 0.0
		for x in v: m += x
		print("FXBENCH %-14s mean %8.2f  p50 %8.2f  p99 %8.2f  max %8.2f" % [names[i], m / v.size(), v[v.size() / 2],
				v[mini(v.size() - 1, int(v.size() * 0.99))], v[-1]])
	if traffic.active:
		print("FXBENCH traffic at the end: %d cars, %d drawn; %s" % [traffic.cars.size(),
				traffic.cars.filter(func(c: TrafficCar) -> bool: return c.node != null).size(), traffic.lights.text()])
	var line := "FXBENCH series (30-frame means: frame ms / puffs / gpu ms):"
	for k in range(0, bench.size(), 30):
		var a := Vector3.ZERO; var n := 0
		for b in bench.slice(k, k + 30): a += Vector3(b[0], b[2], b[4]); n += 1
		line += " %.1f/%d/%.1f" % [a.x / n, int(a.y / n), a.z / n]
	print(line)

## --trailcam: the camera where a follower's far chase camera would be, driving the player's drawn path trail_cam s
## later (the player's body pose of then, the mode 3 offset turned by its heading, looking along it). Before the
## history is long enough: the oldest pose.
func _trail_camera(dt: float) -> void:
	trail_hist.append(body.transform)
	var n := maxi(int(round(trail_cam / maxf(dt, 1e-3))), 1)
	if trail_hist.size() > n + 1: trail_hist = trail_hist.slice(trail_hist.size() - n - 1)
	var t: Transform3D = trail_hist[0]
	var f := t.basis.z; f.y = 0.0; f = f.normalized()
	var off: Vector3 = GAME_CAMS[3][1]
	cam.position = t.origin + f * off.z + Vector3(0, off.y + trail_up, 0)
	cam.basis = Basis.looking_at(f if trail_up <= 0.0 else t.origin + f * 12.0 - cam.position, Vector3.UP)

## Camera of the selected view: the game's modes 0 ... 3 as read from the EXE (0x136b0; see the consts at the
## top and toolkit/docs/EXE.md "Camera" / "Cockpit view"), or the old Reloaded camera. Also what goes with the view:
## the car body (hidden in the views from the driver's seat), the dashboard, the mirror and the sound.
func _update_camera(dt: float, rh: float) -> void:
	if Input.is_action_just_pressed("panel"): ui_panel.visible = not ui_panel.visible
	if Input.is_action_just_pressed("physics_panel"): phys_panel.visible = not phys_panel.visible
	if inspect.active or inspect.fixed: _inspect_view(); return
	if Input.is_action_just_pressed("view"):
		# the game's view key (mode table +0x24): 0, 1, 2, 3, 10 (the move back into the seat), 0; refused while
		# the crash timer runs (0x14aa9, crash_camera.gd)
		if race_start.intro: cam_mode = 0 if cam_mode >= CAM_COCKPIT_FALLBACK else cam_mode + 1
		elif cam_mode >= GAME_CAMS.size(): cam_mode = 0; crash_cam.choose(car, road, 0)
		elif crash_cam.view_key(car, road): cam_mode = crash_cam.selection()
		cam_select.select(cam_mode)
		race_start.end_intro()                           # the game: mode 8 -> view key -> mode 0
	listen_at_cam = false
	if race_start.intro:
		look_back_t = 0.0
		cam_view_key = Vector2i(-1, 0)
		_start_camera(); return
	# the drawn mode: the game's current mode (+0) of the selected view, incl. 13 (crash), 10 / 11 (into the seat)
	crash_cam.has_cockpit = cockpit.loaded()
	var mode := cam_mode if cam_mode >= GAME_CAMS.size() else crash_cam.mode
	if mode == CAM_COCKPIT and not cockpit.loaded(): mode = CAM_COCKPIT_FALLBACK   # no dashboard export
	var inside := mode == CAM_COCKPIT or mode == CAM_IN_CAR
	var chase := mode == 2 or mode == 3 or mode >= GAME_CAMS.size() and mode < CrashCamera.SEAT
	var seat := mode == CrashCamera.SEAT or mode == CrashCamera.SEAT_CENTRE
	# Reloaded: look back (LOOK_BACK_TIME): the bumper camera for the views from the seat, else the chase turn;
	# never in the crash's mode 13; in the move back into the seat (10, 11) only without the classic camera
	if seat and not crash_cam.classic: chase = true
	var back := look_back_on and (Input.is_action_pressed("look_back") and not paused or look_back_hold)
	var bumper := back and inside
	# Reloaded: a view change (also into / out of the bumper camera, the end of the start camera) is a cut for the
	# post effects (post_fx.gd camera_cut: the sun glare snaps to the new view)
	if Vector2i(mode, int(bumper)) != cam_view_key:
		cam_view_key = Vector2i(mode, int(bumper)); post.camera_cut()
	look_back_t = move_toward(look_back_t, 1.0 if back and chase else 0.0, dt / LOOK_BACK_TIME)
	var look := PI * smoothstep(0.0, 1.0, look_back_t)
	body.visible = not inside
	cockpit.visible = mode == CAM_COCKPIT and not bumper
	_mirrors_on(cockpit.visible)
	snd.in_car = inside if sound_view == 0 else sound_view == 1
	snd.closed_cabin = cockpit.visible if sound_view == 0 else sound_view == 1   # not the bumper cam / look-back
	snd.seat_x = GAME_CAMS[mode][1].x if inside and not bumper else 0.0   # the voices centred on the driver's ear
	if mode == GAME_CAMS.size():
		# old Reloaded camera: follows only the smoothed heading, fixed distance and height
		cam.projection = Camera3D.PROJECTION_PERSPECTIVE; cam.fov = OLD_CAM_FOV
		_set_horizon_scale(GAME_CAM_FOV_DEG)
		cam_heading = lerp_angle(cam_heading, rh, 1.0 - exp(-6.0 * dt))
		var fwd := Vector3(sin(cam_heading + cam_pan + look), 0, cos(cam_heading + cam_pan + look))
		cam.position = body.position - fwd * 9.0 + Vector3(0, 3.5, 0)
		cam.look_at(body.position + fwd * 4.0 + Vector3(0, 1.0, 0))
		return
	# modes 10, 11, 13 use view object 1 (fov 96) like the chase views
	_game_projection(CAM_IN_CAR if bumper else (mode if mode < GAME_CAMS.size() else CAM_CHASE_VIEW))
	if inside:
		# type 0: fixed in the car with its heading, pitch and roll, no easing (0x13780 ... 0x1387c, 0x140ef)
		cam_heading = rh; cam_seg = car.segment
		# Reloaded: pitch, roll, lean and body shake interpolated between the 30 Hz ticks like the body (drawing only)
		var ip := car.render_pitch(); var ir := car.render_roll()
		var cb := Basis(Vector3.UP, rh) * Basis(Vector3.RIGHT, -ip) * Basis(Vector3(0, 0, 1), ir)
		if bumper:
			# Reloaded: rear bumper camera, looking backwards along the car's -z (no PI turn as below)
			var l: float = car.model_box.z if car.model_box != Vector3.ZERO else float(car.pbs.get("length", 4.4))
			cam.position = body.position + cb * Vector3(0, BUMPER_CAM_HEIGHT, -(l / 2.0 + BUMPER_CAM_GAP))
			cam.basis = cb
			_crash_cam_sync()
			return
		var o: Vector3 = GAME_CAMS[mode][1]
		if mode == CAM_COCKPIT: o.y = float(car.pbs.get("menu_36c", o.y))   # eye height PBS 0x36c (0x147b2)
		cam.position = body.position + cb * o
		listen_at_cam = true
		# the view angles get offsets the position does not (camera +0x5c / +0x64, 0x1378c ... 0x137ee):
		# pitch + lean +0x369 + shake [0x4ba20] - body shake, roll + lean +0x365 / 2 - body shake. Game angles
		# are the negated Reloaded ones, the body shake (car.shake_*) is already in Reloaded radians.
		if mode == CAM_COCKPIT and not paused: cam_shake = _cockpit_shake()   # the pause holds the picture
		var u := CarModel.ANGLE_UNIT
		var lean := car.render_lean(); var shake := car.render_shake()
		var dp := -(lean.x / 65536.0 + cam_shake) * u - shake.x
		var dr := -(lean.y / 131072.0) * u - shake.y
		cam.basis = Basis(Vector3.UP, rh) * Basis(Vector3.RIGHT, -(ip + dp)) * Basis(Vector3(0, 0, 1), ir + dr) \
				* Basis(Vector3.UP, PI)
		if cockpit.visible: _update_mirror()
		_crash_cam_sync()
		return
	var pose: Transform3D
	if mode == CrashCamera.ROAD:
		# the crash's road camera (type 4), updated per tick in crash_camera.gd, drawn between the updates
		pose = crash_cam.road_draw(car, road, body.position, cam_pan)
		cam_heading = crash_cam.draw_heading(car)
	elif mode == CrashCamera.SEAT or mode == CrashCamera.SEAT_CENTRE:
		# the move back into the seat (type 3 like the chase views, offset and heading eased per tick, >> 4)
		cam_heading = crash_cam.draw_heading(car)
		pose = chase_pose(car, road, body.position, crash_cam.draw_off(car), cam_heading, rh, cam_pan,
				0.0 if crash_cam.classic else look_back_t)
	else:
		# heading += (car heading - heading) >> 3 per update (0x13cd1); keeps easing while looking back, so the
		# camera returns smoothly on release. The offset eases after a mode change (crash_camera.gd, 0x13630).
		cam_heading = lerp_angle(cam_heading, rh, 1.0 - pow(1.0 - GAME_CAM_EASE, dt * GAME_CAM_RATE))
		var off: Vector3 = crash_cam.draw_off(car) if crash_cam.mode == mode else GAME_CAMS[mode][1]   # cockpit fallback: 3
		pose = chase_pose(car, road, body.position, off, cam_heading, rh, cam_pan, look_back_t)
	var p := CrashCamera.clamp_height(car, road, cam_seg, pose.origin)   # at most 6 m above the road in a crash (0x13e9a)
	# keep the camera between the track's invisible walls (0x13eb7 ... 0x14067): its own segment, and the
	# offset across the road clamped to the barrier distances of that node
	var w := CrashCamera.walls(road, car.segment, cam_seg, p)
	cam_seg = w[0]
	cam.position = w[1]
	cam.basis = pose.basis
	if mode != CrashCamera.ROAD and mode != CrashCamera.SEAT and mode != CrashCamera.SEAT_CENTRE: _crash_cam_sync()

## Chase camera (modes 2, 3) before the wall clamp, as a pure function of its inputs (main.gd and
## verify/camera_jitter.gd both call it). origin = the drawn car position, off = GAME_CAMS offset (x left, y up,
## z forward), heading = the eased camera heading (cam_heading), rh = the drawn car heading, pan = cam_pan,
## back_t = look_back_t (0 = forward ... 1 = looking back, linear).
## Game (0x136b0, back_t = 0, pan = 0): the offset turned by the car's pitch and roll and the camera heading
## (0x13544), plus the slope term (0x13dbe); the view along the same frame, pitch × 1.25 (0x1409c), rolled with
## the car. Reloaded: the inputs (pitch, roll, position for the slope term) are interpolated between the 30 Hz
## ticks like the drawn body, so the camera does not step at 30 Hz.
## Reloaded look back: w = smoothstep(back_t) turns the offset and the view by PI × w about the car's up axis
## (inside the car frame, so the offset never dips under the car on a slope), fades the slope term by 1 - w,
## the view pitch scale from 1.25 to 1 and the heading from the eased camera heading to the car's. At w = 1 the
## camera is rigid in the car frame: always off.y above the car, the same angle to it. The pan turns inside the
## car frame too (with pitch / roll the panned camera tilts with the car; at pan 0 the game's formula exactly).
## Crash: the car's pitch and roll as in the game; the game leaves these views for mode 13 when they pass 50.6°
## (crash_camera.gd).
static func chase_pose(car: CarModel, road: TrackRoad, origin: Vector3, off: Vector3, heading: float, rh: float,
		pan: float, back_t: float) -> Transform3D:
	var w := smoothstep(0.0, 1.0, back_t)
	var turn := Basis(Vector3.UP, pan + PI * w)
	var cpitch := car.render_pitch()
	var tilt := Basis(Vector3(0, 0, 1), car.render_roll())
	var yaw := Basis(Vector3.UP, lerp_angle(heading, rh, w) if w > 0.0 else heading)
	var p := origin + yaw * Basis(Vector3.RIGHT, -cpitch) * tilt * turn * off
	if road != null and w < 1.0:
		# slope term (0x13dbe, CrashCamera.slope_lift): + sin(k × slope) × z offset / 2: higher behind the car
		# downhill, lower uphill; × the cosine of the pan (along the car only) and faded out while looking back
		p.y += CrashCamera.slope_lift(car, road) * off.z * cos(pan + PI * w) * (1.0 - w)
	var vb := yaw * Basis(Vector3.RIGHT, -cpitch * lerpf(GAME_CAM_PITCH_SCALE, 1.0, w)) * tilt * turn * Basis(Vector3.UP, PI)
	return Transform3D(vb, p)

## The world step after every car tick (CarModel.ticked): the game's crash camera logic (0x6324c) and the
## update of its modes (0x136b0), for the game's views only (not the old Reloaded camera, not the start camera).
func _on_car_tick() -> void:
	if cam_mode >= GAME_CAMS.size() or race_start.intro: return
	crash_cam.tick(car, road)
	if crash_cam.selection() != cam_mode:
		cam_mode = crash_cam.selection(); cam_select.select(cam_mode)

## The views main.gd draws itself (0 ... 3) hand their camera to crash_camera.gd for a switch to mode 13:
## position, heading and segment (the game's +0x1c, +0x78, +0x38).
func _crash_cam_sync() -> void:
	crash_cam.pos = cam.position; crash_cam.heading = cam_heading; crash_cam.seg = cam_seg

## The driver's head in the car body's frame (x left, y up, z forward): the cockpit eye (GAME_CAMS mode 0, eye height
## PBS 0x36c), where the listener sits in the views that are not from the seat.
func listener_head() -> Vector3:
	var o: Vector3 = GAME_CAMS[CAM_COCKPIT][1]
	return Vector3(o.x, float(car.pbs.get("menu_36c", o.y)), o.z)

## The listener after the camera (docs/SOUND.md "Listener"): in the views from the seat the camera itself, else the
## driver's head on the drawn body with the camera's orientation (left / right as in the picture, also looking back);
## the player's own voices follow with listener - camera. The outside views make the other cars quieter by as much as
## the own engine (CarSound.view_db, eased so a view switch does not click). Then the opponents' level budget
## (CarSound.field_db).
## The listener's position eases over LISTENER_EASE_S (smoothstep, in the body's frame: the car moves up to 80 m/s)
## whenever its target there jumps by more than LISTENER_JUMP_M in one frame (any view switch: camera <-> head, cockpit
## <-> in-car centre); otherwise it is the target exactly. At start-up and after _reset it is set at once and its Doppler velocity
## tracking starts anew there (a teleport is no movement).
func _place_listener(dt: float) -> void:
	var c := cam.global_transform
	var bt := body.global_transform
	var head := bt * listener_head()
	var target := bt.affine_inverse() * (c.origin if listen_at_cam else head)
	if listen_snap: listen_t = 1.0
	elif target.distance_to(listen_last) > LISTENER_JUMP_M: listen_from = listen_local; listen_t = 0.0
	listen_last = target
	listen_t = minf(1.0, listen_t + dt / LISTENER_EASE_S)
	listen_local = target if listen_t >= 1.0 else listen_from.lerp(target, smoothstep(0.0, 1.0, listen_t))
	var at := bt * listen_local
	listener.global_transform = Transform3D(c.basis.orthonormalized(), at)
	if listen_snap:
		listen_snap = false
		listener.doppler_tracking = AudioListener3D.DOPPLER_TRACKING_DISABLED     # re-enabling resets the tracker
		listener.doppler_tracking = AudioListener3D.DOPPLER_TRACKING_IDLE_STEP    # at the new place
	snd.listen_shift = at - c.origin
	var view_target := 0.0
	if not listen_at_cam:
		var eng := bt * snd.engine_on.player.position      # the own engine on the drawn car (seat_x is 0 here)
		view_target = CarSound.view_target_db(eng.distance_to(c.origin), eng.distance_to(head))
	CarSound.view_db = move_toward(CarSound.view_db, view_target, CarSound.VIEW_DB_RATE * dt)
	# the opponents' level budget (docs/SOUND.md "Headroom"): from their voices' levels of the last update (never
	# including field_db itself), eased down fast and up slower; no opponents (or no sound): back to 0
	var sounds: Array = []
	for o: Opponent in opponents:
		if is_instance_valid(o) and o.sound != null: sounds.append(o.sound)
	CarSound.ease_field_db(CarSound.field_target_db(sounds), dt)

## Start camera of the race simulation (race_start.gd, the game's camera mode 8): from 38 m behind and 9 m up
## towards the driver's eye, then the selected view. Drawn like the chase views (view object fov 96).
func _start_camera() -> void:
	body.visible = true; cockpit.visible = false
	_mirrors_on(false)
	snd.in_car = false if sound_view == 0 else sound_view == 1
	snd.closed_cabin = false if sound_view == 0 else sound_view == 1
	snd.seat_x = 0.0
	_game_projection(RaceStart.INTRO_FOV_MODE)
	cam.transform = race_start.intro_transform(car, body.position, car._acc * CarModel.TICK)
	cam_heading = car.heading; cam_seg = car.segment

## Pitch shake of the cockpit view (0x316af), computed in the dashboard draw 0x31684, which runs per frame
## and only in camera mode 0: mode 1 keeps the last value. While the landing counter [0x4ba24] is above 1
## -0.5 units; else on a surface with the traction flag (car +0x4a6) above 1 m/s rand(128) x 256 - 64
## (16.16, 0 ... 0.5 units, up to 0.7 degrees); else 0.
func _cockpit_shake() -> float:
	if car.land_shake > 1: return -0.5
	if car.surf_flag != 0 and absf(car.v_long) > 1.0: return (randi_range(0, 127) * 256 - 64) / 65536.0
	return 0.0

## Projection centre row of the cockpit view on the 640x480 screen: view record 0 gets
## y = trunc((PBS 0x370 - 108) × 480 / 200) (0x147cf ... 0x14855), its centre is y + 480 / 2.
func cockpit_centre_row() -> float:
	var v := int(car.pbs.get("menu_370", 108))
	@warning_ignore("integer_division")
	return 240.0 + float(((v - 108) * 480) / 200)

## The game's projection for view `mode`: f = 320 / tan(fov / 2) px across the 640-wide 4:3 frame (square
## pixels), centre at (320, row) of that frame. The frame is the cockpit's 4:3 art rectangle in the cockpit
## view, else the window height with the width 4/3 of it centred (Hor+: wider windows see more at the sides).
## Godot: an off-centre frustum, keep height; near-plane height and offset scale with near / f.
func _game_projection(mode: int) -> void:
	var hfov: float = GAME_CAMS[mode][2]
	var row: float = cockpit_centre_row() if mode == CAM_COCKPIT else float(GAME_CAMS[mode][3])
	var vs := get_viewport().get_visible_rect().size
	var frame := Rect2((vs.x - vs.y * 4.0 / 3.0) * 0.5, 0.0, vs.y * 4.0 / 3.0, vs.y)
	if mode == CAM_COCKPIT: frame = cockpit.art_rect()
	var k := frame.size.y / 480.0
	var f := 320.0 / tan(deg_to_rad(hfov) / 2.0) * k            # focal length in window pixels
	var c := frame.position + Vector2(320.0, row) * k            # projection centre in window pixels
	var n := cam.near
	cam.keep_aspect = Camera3D.KEEP_HEIGHT
	cam.set_frustum(vs.y * n / f, Vector2(vs.x * 0.5 - c.x, c.y - vs.y * 0.5) * n / f, n, cam.far)
	_set_horizon_scale(hfov)

## The mirror's viewport gets the size of the mirror rectangle in window pixels; its camera sits at the driver's
## eye and looks back (Cockpit draws the picture reversed left to right). The door mirror of the side art the same way,
## from the mirror's own place (sides.json, in the frame of the driver's view: x right, y up, z back), turned outwards.
func _update_mirror() -> void:
	_size_mirror(mirror_vp, cockpit.mirror_rect())
	mirror_cam.fov = cockpit.mirror_fov(MIRROR_FOV_DEG)      # wider with the completed mirror of the side art
	mirror_cam.transform = Transform3D(cam.basis * Basis(Vector3.UP, PI), cam.position)
	# 0x5adbc: in tunnels the game fills the mirror with one colour instead of drawing the horizon
	var fill: Variant = TrackModes.mirror_fill(road, cam_seg) if road != null else null
	if fill == null:
		if scene_light.mirror_open_env == null: scene_light.mirror_open_env = sdfgi.mirror_env()   # (null while SDFGI is off)
		mirror_cam.environment = scene_light.mirror_open_env   # null (the world's) unless volumetric fog (SceneLight) or SDFGI is on
	else:
		if scene_light.mirror_env == null:
			scene_light.mirror_env = env.duplicate(); scene_light.mirror_env.volumetric_fog_enabled = false
		var me := scene_light.mirror_env
		me.sdfgi_enabled = false
		me.background_mode = Environment.BG_COLOR; me.background_color = fill
		me.ambient_light_energy = env.ambient_light_energy
		mirror_cam.environment = me
	var dr := cockpit.door_rect()
	if not dr.has_area(): return
	_size_mirror(door_vp, dr)
	var d := cockpit.door
	door_cam.fov = float(d["fov"]); door_cam.environment = mirror_cam.environment
	var out := Basis(Vector3.UP, PI - deg_to_rad(float(d["yaw"]))) * Basis(Vector3.RIGHT, deg_to_rad(float(d["pitch"])))
	door_cam.transform = Transform3D(cam.basis * out, cam.position + cam.basis * Vector3(d["eye"][0], d["eye"][1], d["eye"][2]))

## A mirror's viewport takes the size of its rectangle `r` in window pixels.
func _size_mirror(vp: SubViewport, r: Rect2) -> void:
	var sz := Vector2i(maxi(roundi(r.size.x), 1), maxi(roundi(r.size.y), 1))
	if vp.size != sz: vp.size = sz

## Tunnel look of the car by the camera's place on the road (TrackModes.tunnel_amount) and the tunnel darkness of the
## scene (TrackModes.tunnel_dark, the depth into a long tunnel: SceneLight.set_tunnel_dark lowers the ambient, see the
## "Tunnels" notes in scene_light.gd); the tunnel lights (track_lights.gd) follow the camera. The darkness works
## relative to the track's value set by SceneLight.apply (LIGHT_SCENE × "Ambient" × "Brightness", shadow contrast).
func _tunnel_light(dt: float) -> void:
	var t := 0.0; var seg := 0; var dark := 0.0; var lum := 1.0
	if road != null:
		var p := Vector2(cam.position.x, cam.position.z)
		seg = road.track_segment(car.segment, p)
		t = TrackModes.tunnel_amount(road, seg, p)
		dark = TrackModes.tunnel_dark(road, seg, p)
		lum = PostFx.scene_luminance(road, seg, p)
		# Reloaded: the haze of LIGHT_SCENE "fog_zones" follows the camera's place along the road (SceneLight.set_fog_pos)
		scene_light.set_fog_pos(road.along_f(seg, p), road.count, road.closed)
		track_water.set_fog(scene_light)         # the sea's own haze (track_water.gd)
	scene_light.set_tunnel_dark(dark)
	post.update_exposure(dt, lum)    # Reloaded: the eye adaptation at tunnel portals (post_fx.gd)
	# lights of animated sprites (TR4's fire barrels) follow the frame the sprite shows (_animate_props)
	track_lights.race_clock = race_start.clock; track_lights.anim_on = animated_props
	track_lights.update(cam, seg, t, dt)
	# Reloaded: the dashboard of the cockpit view takes the light measured by its probe (cockpit.gd)
	if cockpit.loaded(): cockpit.update_light(dt, scene_light, cam)
	if traffic.active: traffic.set_daylight(1.0 - t, 1.0 - dark)
	if car_mesh != null:
		car_mesh.set_daylight(1.0 - t, 1.0 - dark)
		# the track lights the car reflects: the pool lights with energy nearest to it (after their fades)
		var n := track_lights.car_lights(car_mesh.global_position)
		car_mesh.set_lights(track_lights.refl_ps, track_lights.refl_cl, n)
		# the lights contributing most at the car cast its shadow (car layer only; TrackLights.car_shadows)
		track_lights.car_shadows(car_mesh.global_position + Vector3.UP * 0.7, dt)
	for o: Opponent in opponents:
		if o.mesh != null and o.road != null: o.mesh.set_daylight(1.0 - TrackModes.tunnel_amount(o.road, o.car.segment, o.car.pos),
				1.0 - TrackModes.tunnel_dark(o.road, o.car.segment, o.car.pos))

## Sun or shade around every car (CarShade), for the light of its paint ("Light in the shade").
func _car_shade(dt: float) -> void:
	var cars := []
	if car_mesh != null: cars.append([car_mesh, car])
	for o: Opponent in opponents:
		if o.mesh != null and o.road != null: cars.append([o.mesh, o.car])
	car_shade.update(dt, road, cars)

## The car's lights (car_lights.gd): headlights by "Headlights" (Auto: the scene's "dark" flag, else the tunnel switch
## of the car's own segment, CarLights.auto_update in _car_lights), brake lights by the pedal; then the lamp-facing
## shadow copies of the props ahead. Every opponent's lights too (Opponent.step_lights: the same settings and scene,
## its own segment's tunnel switch, beam shadows only near the camera; no prop copies), and the traffic's (traffic_lights.gd).
func car_light_target() -> float:
	return CarLights.target(scene_light.dark and road != null, car_lights.auto_amount if road != null else 0.0)

func _car_lights(dt: float) -> void:
	CarLights.haze = maxf(scene_light.haze_now, 0.0) if road != null else 0.0   # the fog cones (after _tunnel_light)
	for o: Opponent in _opponents():
		o.step_lights(dt, scene_light.dark and road != null, car_lights.scene_head, cam.global_position)
	if traffic.active: traffic.lights.step(dt, traffic.cars, road, scene_light.dark, car_lights.scene_head, cam.global_transform)
	if car_mesh == null: return
	car_lights.auto_update(road, car.segment, car.timer_ticks)     # game time: the car's physics ticks
	car_lights.step(dt, car_light_target())
	car_lights.update_prop_shadows(road, car.segment, prop_meshes)

## HUD line for the track: segment (car +0x48), offset from the road centre, surface, grip bonus.
func _track_hud() -> String:
	if road == null: return FLAT_NAME
	var tp := TrackRoad.tri_pos(car.pos)
	return "%s   Segment %d/%d   Road offset %4.1f m %s   %s   Grip bonus %+5.1f m/s²   Assist 1/2^%d   Height %6.1f m   TRI x %.0f z %.0f%s" % [
		road.track_name, car.segment, road.count - 1, abs(car.road_offset), "right" if car.road_offset > 0.0 else "left",
		"Road" if car.surface == 0 else "Shoulder (%d)" % car.surface, car.grip_bonus,
		int(car.dbg.get("assist_k", 0)), car.height, tp.x, tp.y,
		("   WALL" if car.wall_side != 0 else "") + ("   AIRBORNE %d" % car.air_ticks if not car.on_ground else "")
		+ ("   Signs %d" % car.prop_hits if car.prop_hits > 0 else "")
		+ ("   CRASH (game) %d" % car.wall_spins if car.wall_spins > 0 else "")
		+ ("   TUNNEL" if TrackModes.is_tunnel(TrackModes.mode_at(road, car.segment)) else "")
		+ (["", "   NOT RACING (start area)", "   FINISHED"][race_end.car_status(car)] if race_end.enabled else "")
		+ ("   COUNTDOWN %.1f s" % race_start.to_go() if race_start.counting() else "")
		+ "   Cam %d %s%s" % [crash_cam.mode, "classic" if crash_cam.classic else "modern",
			" (hold %d)" % crash_cam.timer if crash_cam.timer > 0 else ""]]

## Drive log (Reloaded, telemetry): starts writing one CSV line per physics tick to `path` (absolute, res:// or
## user://; "" = user://drivelog_<car>_<track>_<time>.csv). Header lines start with '#'. Buffered; written on stop,
## reset, exit, a marker and every DRIVELOG_FLUSH lines; a car or track change adds a '#' line. Units: speeds m/s (mph
## also), lat_m = metres right of the centre line, steer / steer_eff 1/256 circle (positive = left), drive = the
## engine force in car_model.gd's tyre force unit (dbg.drive), ax = the axles' longitudinal force sum in m/s²
## (accel_long), res_long_est = rolling + air resistance m/s² recomputed from this tick's v_long and surface (the
## tick uses the previous tick's speed and the top_speed clamp), slope_acc m/s²: v_long grows by about
## (ax - res_long_est + slope_acc) / 30 per tick. pedal_pos = +0x3b1 after the tick,
## pedal_tick = the pedal the tick used (0 during a gear change).
## Added at the end (2026-12-09; docs/AI_DRIVER.md "Drive log"): the player's place for an exact replay (clock = race
## clock before this tick's advance, x z heading vx vz yaw height crashed, p_state = drivelog_pstate base64), the
## frame (lockstep frames: the opponents' prepare() came before the first tick of a new number), and per opponent
## (DRIVELOG_O_COLS, prefix o<k>_) its state, racecraft and the player against it. With an opponent also '#ev' event
## lines, '#path' snapshots of the planned path and the markers (key Q, '#mark' + '#snap'). Read only: no effect on the race.
func start_drivelog(path: String) -> void:
	stop_drivelog()
	_drivelog_begin()
	_drivelog_open(path)

## Opens the file `path` ("" = user://drivelog_<car>_<track>_<time>.csv) for the log begun in memory (_drivelog_begin)
## and writes what is buffered so far (the countdown's ticks when armed during the countdown).
func _drivelog_open(path: String) -> void:
	if path == "":
		path = "user://drivelog_%s_%s_%s.csv" % [car.car_name, road.track_name if road != null else "flat",
			Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "_")]
	drivelog_file = FileAccess.open(path, FileAccess.WRITE)
	if drivelog_file == null:
		push_error("Drive log: cannot write %s (%s)" % [path, error_string(FileAccess.get_open_error())])
		drivelog_on = false; drivelog_buf.clear(); return
	drivelog_path = ProjectSettings.globalize_path(path) if path.begins_with("res://") or path.begins_with("user://") \
			else path
	_drivelog_flush()
	print("Drive log: writing %s" % drivelog_path)

## Starts the log in memory (header, columns, the '#ev start' lines; no file yet, _drivelog_open adds it): the race
## start's pre-roll (_simulate) keeps the countdown so that a log armed during it still holds its race start.
func _drivelog_begin() -> void:
	drivelog_on = true
	drivelog_tick = 0
	drivelog_buf.clear()
	drivelog_buf.append("# NFSSE Reloaded drive log, %s" % Time.get_datetime_string_from_system())
	_drivelog_car_line()
	drivelog_buf.append(_drivelog_setup())
	var cols := "tick,race_tick,track,segment,lat_m,surface,on_ground,v_long,mph,v_lat,gear,rpm,rpm_road," \
		+ "pedal_pos,pedal_tick,brake_pos,thr_in,brake_in,steer_in,shift_key,steer,steer_eff,auto_shift,clutch," \
		+ "clutch_ticks,shifting,handbrake,drive,ax,res_long_est,slope_acc,clock,x,z,heading,vx,vz,yaw,height,crashed,p_state,frame"
	drivelog_groups = maxi(DRIVELOG_OPP, _opponents().size())
	for k in drivelog_groups:
		for n: String in DRIVELOG_O_COLS: cols += ",o%d_%s" % [k, n]
	drivelog_buf.append(cols)
	drivelog_frame = 0; drivelog_marks = 0; drivelog_pend = ""; drivelog_prev.clear()
	drivelog_race = {"clock": race_start.clock, "fin": road != null and race_end.car_status(car) == 2}
	var ops := _opponents()
	if ops.is_empty(): drivelog_buf.append("#ev 0 start o0=none")
	for k in ops.size():
		var o: Opponent = ops[k]
		# fresh: nothing has ticked since the opponent was put on the grid (the replay can start here)
		drivelog_buf.append(_drivelog_state_ev("start", k, o) + " fresh=%d" % int(o.ai.ticks == 0 and car.race_tick == 0))
		_drivelog_prev_set(k, o)

func stop_drivelog() -> void:
	if not drivelog_on: return
	drivelog_on = false
	if drivelog_file == null:          # a pre-roll nobody armed: dropped
		drivelog_buf.clear(); return
	_drivelog_flush()
	drivelog_file.close(); drivelog_file = null
	print("Drive log: %d ticks written to %s" % [drivelog_tick, drivelog_path])

## W, the physics panel's checkbox and --drivelog: the drive log armed (`on`) or not; the three stay in sync (the
## checkbox without its signal). Armed during a race's countdown the file starts at once with the race start (the
## pre-roll, _simulate); after the green light arming only arms: the file starts with the next race start. Disarming
## ends a running file (re-arming waits for the next race start).
func set_drivelog_armed(on: bool) -> void:
	drivelog_armed = on
	if drivelog_check != null: drivelog_check.set_pressed_no_signal(on)
	if not on: _drivelog_end("off")

## A race that has not ticked since its start: the race simulation on a track (--race, "Configure Race…": a time trial or
## a duel), the race clock 0 and no car ticked since the start (the player after its reset, every opponent after its
## restart). Only then a new file can start: every file holds its race start (verify/replay_log.gd needs it).
func _drivelog_race_fresh() -> bool:
	if not race_on or road == null or car.race_tick != 0 or race_start.clock != 0: return false
	for o: Opponent in _opponents():
		if o.ai.ticks != 0: return false
	return true

static var _commit: Variant = null   # commit_id: null = git not asked yet in this run, "" = git gave nothing
static var commit_runs := 0          # how often commit_id ran git (verify)

## The checkout's short commit id for the drive log's setup line ("" without git or outside a checkout): git runs once
## per program run (a blocking OS.execute), on the first call; every later call returns the remembered answer.
static func commit_id() -> String:
	if _commit == null:
		commit_runs += 1
		var out := []
		_commit = ""
		if OS.execute("git", ["-C", ProjectSettings.globalize_path("res://"), "rev-parse", "--short", "HEAD"], out) == 0 \
				and not out.is_empty():
			_commit = str(out[0]).strip_edges()
	return _commit

## The path of the next file: --drivelog=<path> first that path, then <name>_2.<ext>, _3 ... (no file of this session
## overwritten); without a path "" (start_drivelog's user://drivelog_<car>_<track>_<time>.csv, _2 ... if it exists).
func _drivelog_next_path() -> String:
	drivelog_files += 1
	if drivelog_target == "":
		var trk := road.track_name if road != null else "flat"
		var base := "user://drivelog_%s_%s_%s" % [car.car_name, trk,
			Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "_")]
		var p := base + ".csv"; var n := 1
		while FileAccess.file_exists(p):
			n += 1; p = "%s_%d.csv" % [base, n]
		return p
	if drivelog_files == 1: return drivelog_target
	var ext := drivelog_target.get_extension()
	var stem := drivelog_target.get_basename() if ext != "" else drivelog_target
	return "%s_%d%s" % [stem, drivelog_files, "." + ext if ext != "" else ""]

## Ends a running file at the race's end or when disarmed: '#ev <tick> end reason=<reason>' (finish, reset, race_on /
## race_off, track, car, off), then closed. Armed it stays armed.
func _drivelog_end(reason: String) -> void:
	if not drivelog_on: return
	if drivelog_file != null: drivelog_buf.append("#ev %d end reason=%s" % [drivelog_tick, reason])
	stop_drivelog()

## The overlay's drive log line (DebugOverlay.log_label): red while recording, normal while armed, hidden when off.
func _drivelog_overlay() -> void:
	var l := debug_overlay.log_label
	var t := ""
	if drivelog_file != null:
		t = "● REC drive log: " + drivelog_path
		l.add_theme_color_override("font_color", Color(1.0, 0.25, 0.2))
	elif drivelog_armed:
		t = "Drive log armed: starts with the next race" + ("" if race_on and road != null else
			" (free driving: nothing is recorded)")
		l.remove_theme_color_override("font_color")
	if l.text != t: l.text = t
	l.visible = t != ""

func _drivelog_car_line() -> void:
	drivelog_buf.append("# car %s  track %s  top_speed %.3f m/s (%.1f mph)  redline %d  gearbox %s  rally %s" % [
		car.car_name, road.track_name if road != null else "flat", car.p.get("top_speed", 0.0),
		float(car.p.get("top_speed", 0.0)) * 2.23694, int(car.p.get("redline", 0)),
		"auto" if car.auto_shift else "manual", car.mode_m])

## '# setup' header line: what restarts the same race (the opponents' own values: the start / restart events).
func _drivelog_setup() -> String:
	var commit := commit_id()
	var pc := car_files[car_select.selected].get_basename() if car_select != null and car_select.selected >= 0 \
			and car_select.selected < car_files.size() else car.car_name
	return "# setup track=%s variant=%s player_car=%s auto=%d abs=%d tc=%d race_sim=%d opponents=%d tick_hz=%d laps=%d commit=%s" % [
		road.track_name if road != null else "flat", variant if variant != "" else "-", pc, int(car.auto_shift),
		int(car.abs_option), int(car.tc_option), int(race_start.enabled), _opponents().size(), CarModel.TICK,
		race.laps, commit if commit != "" else "-"] + (" traffic=%.1f/%.1f traffic_seed=%d" % [traffic.density_own, traffic.density_onc, traffic.seed_] if traffic.active else "")

func _drivelog_flush() -> void:
	if drivelog_file == null or drivelog_buf.is_empty(): return
	drivelog_file.store_string("\n".join(drivelog_buf) + "\n")
	drivelog_file.flush()
	drivelog_buf.clear()

## One line after each physics tick (car.ticked). In lockstep with opponents only the player's part: the line is
## finished after the opponents' ticks and the collisions (_drivelog_finish).
func _drivelog_line() -> void:
	if not drivelog_on: return
	drivelog_tick += 1
	var line := _drivelog_player()
	if lockstep:
		drivelog_pend = line
		return
	drivelog_buf.append(line + ",".repeat(1 + drivelog_groups * DRIVELOG_O_COLS.size()))   # frame and opponents empty
	if drivelog_buf.size() >= DRIVELOG_FLUSH: _drivelog_flush()

## The player's columns of this tick (after its tick, before the collisions).
func _drivelog_player() -> String:
	var c := car
	var s: Dictionary = c._surface()
	var vi := floorf(c.v_long)
	var res: float = roundf(c.p.drag * floorf(65536.0 / c.p.mass)) / 65536.0 * s.drag * vi * vi + s.roll
	var trk := road.track_name if road != null else "flat"
	return "%d,%d,%s,%d,%.3f,%d,%d,%.4f,%.2f,%.4f,%s,%d,%d,%d,%d,%d,%.3f,%.3f,%.3f,%d,%.3f,%.3f,%d,%d,%d,%d,%d,%.4f,%.4f,%.4f,%.4f" % [
		drivelog_tick, c.race_tick, trk, c.segment, road.lateral(c.segment, c.pos) if road != null else c.pos.x,
		c.surface, int(c.on_ground), c.v_long, c.v_long * 2.23694, c.v_lat, c.gear_name(), c.rpm, c.rpm_road,
		c.pedal_pos, c.sound_pedal, c.brake_pos, drivelog_in[0], drivelog_in[1], drivelog_in[2], drivelog_in[3],
		c.steer, c.steer_eff, int(c.auto_shift), int(c.clutch), c.clutch_ticks, int(c.shifting), int(c.handbrake_on),
		float(c.dbg.get("drive", 0.0)), c.accel_long, res, c.slope_acc] \
		+ ",%d,%.4f,%.4f,%.6f,%.4f,%.4f,%.3f,%.3f,%d,%s" % [race_start.clock, c.pos.x, c.pos.y, c.heading, c.vel.x, c.vel.y,
		c.yaw, c.height, int(c.crashed), _b64(drivelog_pstate(c))]

## Lockstep, after the opponents' ticks and the collisions: the frame, the opponents' columns, the events.
func _drivelog_finish() -> void:
	if drivelog_pend == "":
		drivelog_tick += 1; drivelog_pend = _drivelog_player()
	var ops := _opponents()
	var t := drivelog_pend + ",%d" % drivelog_frame
	for k in drivelog_groups:
		t += "," + (_drivelog_opp(ops[k]) if k < ops.size() else ",".repeat(DRIVELOG_O_COLS.size() - 1))
	drivelog_buf.append(t)
	drivelog_pend = ""
	if traffic.active: _drivelog_traffic()
	_drivelog_events(ops)
	if drivelog_buf.size() >= DRIVELOG_FLUSH: _drivelog_flush()

## Columns of an opponent group (prefix o<k>_), in this order. off_line = lat - line, ref = the reference the driver
## steers to at the car (AiDriver.ref_lateral_at), kind = AiLines.kind (as the AI lines show it), why = racecraft's cap
## reason, cap = racecraft's cap (follow_cap: AiTactics._live; INF = none), target =
## AiDriver.target_at (profile with the rubber band's blend and cap), rb_k / rb_gap / strength (effective) / grip /
## power / speed_f = the rubber band's, gap (bumper, m) / dlat (player - AI, m) / closing (m/s, + = the gap shrinks) /
## rel = the player against the AI (drivelog_relation), state = exact AI state (drivelog_ostate, base64).
const DRIVELOG_O_COLS := ["x", "z", "heading", "v", "vlat", "seg", "f", "lat", "line", "off_line", "ref", "thr", "brk",
	"steer", "gear", "hold", "kind", "plan_t", "plan_car", "why", "cap", "follow_cap",
	"target", "rb_k", "rb_gap", "strength", "grip", "power", "speed_f", "gap", "dlat", "closing", "rel", "state",
	"choice", "score_margin", "in_way"]               # the tactics' choice (ai_tactics.gd)

func _drivelog_opp(o: Opponent) -> String:
	var ai := o.ai; var c := o.car; var rc := ai.rc; var r := ai.road
	var f := ai.car_f()
	var lat := r.lateral(c.segment, c.pos)
	var line := AiTactics._line_at(ai, f)
	var rel := drivelog_relation(ai, car)
	var planned := rc.plan != AiTactics.Plan.NONE
	var tcols := ",%s,%.2f,%s" % [rc.cand_run if planned else "", rc.cand_margin,
		_drivelog_name(rc.in_way) if rc.in_way != null else ""]
	return "%.4f,%.4f,%.6f,%.4f,%.4f,%d,%.4f,%.3f,%.3f,%.3f,%.3f,%d,%d,%.3f,%s,%d,%s,%s,%s,%s,%s,%s,%.3f,%.4f,%.1f,%.4f,%.4f,%.4f,%.4f,%.3f,%.3f,%.3f,%s,%s" % [
		c.pos.x, c.pos.y, c.heading, c.v_long, c.v_lat, c.segment, f, lat, line, lat - line, ai.ref_lateral_at(f),
		c.pedal_pos, c.brake_pos, c.steer, c.gear_name(), int(ai.hold), AiLines.KIND_NAMES[AiLines.kind(ai)],
		_dl(rc.plan_t) if planned else "", _drivelog_name(rc.plan_car), rc.why.replace(",", ";"),
		_dl(rc.cap, "%.2f"), _dl(rc.follow_cap, "%.2f"), ai.target_at(f), ai.rb_k, ai.rb_gap,
		ai.strength_eff(), c.grip_scale, c.power_scale, ai.speed_factor(), rel[0], rel[1], rel[2], rel[3],
		_b64(drivelog_ostate(c))] + tcols

const DRIVELOG_TRF_NEAR := 150.0   # m along the road: the traffic cars this close to a racer are in the '#trf' line

## With road traffic: '#trf <tick> <car>;<car>...' after the tick's data line, the traffic cars within DRIVELOG_TRF_NEAR m
## (along the road) of any racer, after the traffic's tick and the collisions. Per car
## `t<n>:<model>:<dir>:<lane>:<state>:<f>:<d>:<v>:<vd>:<offset>`: its spawn number (the contacts' name), +1 the player's
## direction / -1 oncoming, its lane (`<from>><to>` while it changes lanes), state D drive / P pass (Pb returning,
## Pa aborted) / S shaken by a hit (driving) / W wreck, fractional node, lateral (m right of the node line), world speed
## along its direction and across (m/s), its lateral offset in the lane (evading, yielding). No line without traffic (the
## log is as before).
func _drivelog_traffic() -> void:
	var parts := PackedStringArray()
	for q: TrafficCar in traffic.cars:
		var near := false
		for p: TrafficCar in traffic.proxies.values():
			if absf(p.x - q.x) <= DRIVELOG_TRF_NEAR: near = true; break
		if not near: continue
		var st := "W" if q.state == TrafficCar.State.WRECK else ("P" + ("a" if q.pass_abort else ("b" if q.pass_back else "")) \
			if q.state == TrafficCar.State.PASS else ("S" if q.shaken_t > 0.0 else "D"))
		var ln := str(q.lane) + (">%d" % q.lane_to if q.lane_to >= 0 else "")
		var f := float(q.seg) + clampf((q.x - traffic.cs[q.seg]) / maxf(traffic.slen[q.seg], 0.01), 0.0, 1.0)
		parts.append("t%d:%s:%d:%s:%s:%.2f:%.2f:%.1f:%.2f:%.2f" % [q.serial, q.model, q.dir, ln, st, f, q.d, q.v, q.vd, q.offset])
	if not parts.is_empty(): drivelog_buf.append("#trf %d %s" % [drivelog_tick, ";".join(parts)])

## Event lines of this tick ('#ev <tick> <kind> key=value ...', values without spaces): contacts, the green light, the
## player's finish; per opponent the tactics' decisions with a choice ('#cand'), plan changes (+ a '#path' snapshot),
## recoveries, its finish, its start (hold off), changed settings.
func _drivelog_events(ops: Array) -> void:
	var t := drivelog_tick
	for e: Dictionary in collision.last_events:
		drivelog_buf.append("#ev %d contact a=%s b=%s j=%.3f crash=%d sound=%d x=%.2f z=%.2f" % [t, _drivelog_name(e.a),
			_drivelog_name(e.b), e.j, int(e.crash), int(e.sound), e.pos.x, e.pos.z])
	if race_start.enabled and int(drivelog_race.get("clock", 0)) < RaceStart.GO and race_start.clock >= RaceStart.GO:
		drivelog_buf.append("#ev %d green clock=%d" % [t, race_start.clock])
	drivelog_race.clock = race_start.clock
	var fin := road != null and race_end.car_status(car) == 2
	if fin and not drivelog_race.get("fin", false): drivelog_buf.append("#ev %d finish player seg=%d" % [t, car.segment])
	drivelog_race.fin = fin
	for k in ops.size():
		var o: Opponent = ops[k]
		if k >= drivelog_prev.size(): _drivelog_prev_set(k, o)
		var ai := o.ai; var rc := ai.rc; var pv: Dictionary = drivelog_prev[k]
		var kind := AiLines.kind(ai)
		# the tactics: every decision that had a choice (more than the driver's own way), with the candidates
		if rc.cand_serial != int(pv.get("cand", -1)):
			pv.cand = rc.cand_serial
			if rc.cands.size() > 1: drivelog_buf.append("#cand %d o%d %s" % [t, k, rc.cand_line()])
		if rc.moves != pv.moves or kind != pv.kind:
			drivelog_buf.append("#ev %d plan o%d from=%s to=%s target=%s car=%s why=%s moves=%d" % [
				t, k, _ev_s(AiLines.KIND_NAMES[pv.kind]), _ev_s(AiLines.KIND_NAMES[kind]),
				_dl(rc.plan_t) if rc.plan != AiTactics.Plan.NONE else "-", _ev_s(_drivelog_name(rc.plan_car)),
				_ev_s(rc.why), rc.moves])
			_drivelog_path(k, o)
		if ai.recoveries != pv.rec: drivelog_buf.append("#ev %d recover o%d seg=%d n=%d" % [t, k, o.car.segment, ai.recoveries])
		if ai.crossed and not pv.crossed: drivelog_buf.append("#ev %d finish o%d seg=%d" % [t, k, o.car.segment])
		if pv.hold and not ai.hold: drivelog_buf.append("#ev %d go o%d" % [t, k])
		var sg := _drivelog_sig(o)
		if sg != pv.sig: drivelog_buf.append("#ev %d settings o%d%s" % [t, k, _drivelog_settings(o)])
		pv.moves = rc.moves; pv.kind = kind; pv.rec = ai.recoveries; pv.crossed = ai.crossed
		pv.hold = ai.hold; pv.sig = sg

## What the events of opponent k compare against, from its state now.
func _drivelog_prev_set(k: int, o: Opponent) -> void:
	while drivelog_prev.size() <= k: drivelog_prev.append({})
	drivelog_prev[k] = {"moves": o.ai.rc.moves, "kind": AiLines.kind(o.ai), "rec": o.ai.recoveries,
		"crossed": o.ai.crossed, "hold": o.ai.hold, "sig": _drivelog_sig(o)}

## The values that change the AI's behaviour and can change during a race (race setup, panel sliders).
func _drivelog_sig(o: Opponent) -> Array:
	return [o.ai.strength, o.ai.rubber, o.defend, AiDriver.lazy_default, AiDriver.rb_dead, AiDriver.rb_full, AiDriver.rb_tau,
		AiDriver.rb_strength_ahead, AiDriver.rb_speed_ahead, AiDriver.rb_grip_behind, AiDriver.rb_power_behind]

func _drivelog_settings(o: Opponent) -> String:
	return " car=%s strength=%.4f rubber=%d defend=%d lazy=%d rb_dead=%.4f rb_full=%.4f rb_tau=%.4f rb_strength_ahead=%.4f rb_speed_ahead=%.4f rb_grip_behind=%.4f rb_power_behind=%.4f" % [
		o.car_id, o.ai.strength, int(o.ai.rubber), int(o.defend), int(o.ai.lazy), AiDriver.rb_dead, AiDriver.rb_full,
		AiDriver.rb_tau, AiDriver.rb_strength_ahead, AiDriver.rb_speed_ahead, AiDriver.rb_grip_behind, AiDriver.rb_power_behind]

## '#ev <tick> start|restart o<k> ...': opponent k on its grid place (exact: grid = base64 of x, z, heading), its
## racecraft's and the collisions' random states and its settings: the replay's start (verify/replay_log.gd).
func _drivelog_state_ev(kind: String, k: int, o: Opponent) -> String:
	var c := o.car
	return "#ev %d %s o%d x=%.4f z=%.4f heading=%.6f grid=%s rng=%d col_rng=%d%s" % [drivelog_tick, kind, k, c.pos.x,
		c.pos.y, c.heading, _b64([c.pos.x, c.pos.y, c.heading]), o.ai.rc.rng.state, collision.rng.state,
		_drivelog_settings(o)]

## Opponent.restarted (the race start, R, a new road or strength): the start state for the replay.
func _drivelog_restart(o: Opponent) -> void:
	if not drivelog_on: return
	var k := _opponents().find(o)
	if k < 0: return
	drivelog_buf.append(_drivelog_state_ev("restart", k, o))
	_drivelog_prev_set(k, o)

## '#path <tick> o<k> kind=... pts=f:ref:line:v;...': the path the AI steers to now (AiLines.path_samples: fractional
## node, the reference's lateral, the racing line's there, AiDriver.target_at there), every AiLines.PATH_STEP m.
func _drivelog_path(k: int, o: Opponent) -> void:
	var ai := o.ai
	if ai.road == null or ai.pts.size() != ai.road.count: return
	var pts := PackedStringArray()
	for smp: Array in AiLines.path_samples(ai):
		var f: float = smp[0]
		pts.append("%.4f:%.3f:%.3f:%.2f" % [f, smp[1], AiTactics._line_at(ai, f), ai.target_at(f)])
	drivelog_buf.append("#path %d o%d kind=%s n=%d step=%.0f pts=%s" % [drivelog_tick, k, _ev_s(AiLines.KIND_NAMES[AiLines.kind(ai)]),
		pts.size(), AiLines.PATH_STEP, ";".join(pts)])

## Marker key Q: '#mark <tick>' (after that tick) with a snapshot of every opponent ('#snap': plan, racecraft and rubber
## band text; '#path'), written at once; a short confirmation on the screen.
func drivelog_mark() -> void:
	if drivelog_file == null:
		_mark_toast("Marker: no drive log running"); return
	drivelog_marks += 1
	drivelog_buf.append("#mark %d n=%d race_clock=%d" % [drivelog_tick, drivelog_marks, race_start.clock])
	var ops := _opponents()
	for k in ops.size():
		var o: Opponent = ops[k]
		drivelog_buf.append("#snap %d o%d %s | %s | %s" % [drivelog_tick, k, AiLines.kind_text(o.ai), o.ai.rc.text().replace("\n", " /"),
			o.ai.rubber_text()])
		_drivelog_path(k, o)
	_drivelog_flush()
	_mark_toast("Marker %d set (drive log tick %d)" % [drivelog_marks, drivelog_tick])

func _mark_toast(t: String) -> void:
	mark_label.text = t; mark_label.visible = true; mark_hide = 2.0

## "player", "o<k>", "t<n>" (a traffic car: its spawn number, as in the '#trf' lines) or "" for a car of the race.
func _drivelog_name(c: CarModel) -> String:
	if c == null: return ""
	if c == car: return "player"
	var ops := _opponents()
	for k in ops.size():
		if (ops[k] as Opponent).car == c: return "o%d" % k
	for q: TrafficCar in traffic.cars:
		if q.shell == c: return "t%d" % q.serial
	return "?"

## The player's car `p` against the AI `ai` after the tick: [bumper gap along the road (m, < 0: overlapping), lateral
## p - AI (m), closing speed along the road (m/s, + = the gap shrinks), relation]. Relation under the ownership rule
## (docs/AI_RACECRAFT_DESIGN.md P2, owner's rule 1; centres along the road, TrackRoad.along_f, without racecraft's own-move term):
## "behind" (gap > 0), "rear" (overlapping the AI's rear, its front behind the AI's centre: the AI owns its line),
## "alongside" (its front at the AI's centre or further, the AI's front at its centre or further), "ahead" (in front,
## or the AI's front behind its centre).
static func drivelog_relation(ai: AiDriver, p: CarModel) -> Array:
	var r := ai.road; var c := ai.car
	var pc := CarCollision._pos(c); var pp := CarCollision._pos(p)
	var d := AiTactics._dist(ai, r.along_f(c.segment, pc), r.along_f(p.segment, pp))   # + = the player ahead
	var hm := AiTactics._half(c, r); var ho := AiTactics._half(p, r)
	var gap := absf(d) - hm.y - ho.y
	var hn := r.heading[r.node(c.segment)]; var fwd := Vector2(sin(hn), cos(hn))
	var dv := CarCollision._vel(p).dot(fwd) - CarCollision._vel(c).dot(fwd)
	var rel := "ahead"
	if d < 0.0: rel = "behind" if gap > 0.0 else ("rear" if d + ho.y < 0.0 else "alongside")
	elif gap <= 0.0 and -d + hm.y >= 0.0: rel = "alongside"
	return [gap, r.lateral(p.segment, pp) - r.lateral(c.segment, pc), -dv if d >= 0.0 else dv, rel]

## The player's state the replay puts on its puppet (verify/replay_log.gd), exact (base64 of float64 in this order).
static func drivelog_pstate(c: CarModel) -> Array:
	return [c.pos.x, c.pos.y, c.heading, c.vel.x, c.vel.y, c.v_long, c.v_lat, c.yaw, c.height, c.pitch, c.roll, c.vy,
		c.prev_pos.x, c.prev_pos.y, c.prev_heading, c.prev_height, c.prev_pitch, c.prev_roll, c.road_height, c.segment,
		int(c.crashed), int(c.on_ground), c.steer, c.steer_eff, c.surface]

static func drivelog_set_pstate(c: CarModel, a: PackedFloat64Array) -> void:
	c.pos = Vector2(a[0], a[1]); c.heading = a[2]; c.vel = Vector2(a[3], a[4]); c.v_long = a[5]; c.v_lat = a[6]
	c.yaw = a[7]; c.height = a[8]; c.pitch = a[9]; c.roll = a[10]; c.vy = a[11]; c.prev_pos = Vector2(a[12], a[13])
	c.prev_heading = a[14]; c.prev_height = a[15]; c.prev_pitch = a[16]; c.prev_roll = a[17]; c.road_height = a[18]
	c.segment = int(a[19]); c.crashed = a[20] != 0.0; c.on_ground = a[21] != 0.0; c.steer = a[22]; c.steer_eff = a[23]
	c.surface = int(a[24])

## An opponent's exact state (o<k>_state; the replay compares it).
static func drivelog_ostate(c: CarModel) -> Array:
	return [c.pos.x, c.pos.y, c.heading, c.vel.x, c.vel.y, c.v_long, c.yaw, c.steer]

static func _b64(vals: Array) -> String:
	return Marshalls.raw_to_base64(PackedFloat64Array(vals).to_byte_array())

static func drivelog_unb64(s: String) -> PackedFloat64Array:
	return Marshalls.base64_to_raw(s).to_float64_array()

static func _dl(v: float, fmt := "%.3f") -> String:
	return fmt % v if is_finite(v) else ""

static func _ev_s(s: String) -> String:
	return s.replace(" ", "_") if s != "" else "-"

func _exit_tree() -> void:
	stop_drivelog(); rumble.stop()
	if paused: SoundBuses.set_paused(false)   # static: the next main.gd (checks) starts unmuted

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST: stop_drivelog()
