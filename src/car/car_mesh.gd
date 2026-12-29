## The game's 3D car model, read from the export of toolkit/nfsse/cfm.py (res://gamedata/cars/model/<CAR>/<CAR>.json and the
## texture PNGs; EA data, git-ignored). Format: toolkit/docs/FORMATS.md "Car models", the game's use: toolkit/docs/EXE.md "Car model".
## The high-poly ORIP is built into ArrayMeshes at run time: model units × 1/128 m, game axes (x right, y up,
## z forward) with x negated into the Reloaded frame (x left), origin = the car's origin on the road (the tyres
## reach 3 units = 2.3 cm below it). The high-poly model's four wheels are separate nodes with 3D tyres in cut-out
## arches (see below): the front ones steer by the physics' front axle angle, all of them roll (visual only, see
## update()); the wheels stay on the road while the body pitches, rolls and heaves on a visual suspension (SPRING_HZ,
## HEAVE_HZ); in the air they hang down.
## No level of detail (Reloaded, departs from the game on purpose): the high-poly model is drawn at every distance. The
## game draws the low-poly ORIP (4 ... 6 polygons) from 50 m on and no car beyond 180 m (0x66d08, toolkit/docs/EXE.md).
class_name CarMesh
extends Node3D

const MODEL_DIR := GamePaths.CARS + "/model"

## Rolling wheels (Reloaded, not in the game: the game swaps tyre pictures, 0x66148: 'tire1' standing below
## 0.1 m/s or with the axle flag bit 0, 'tire2'/'tire3' alternated per frame while rolling, 'tire4' above 30 m/s
## or with flag bit 1, wheelspin). Here the standing picture turns for real, angle += v / r × dt, r = the drawn
## tyre's radius (half the tyre quad's height, Viper 45 units = 0.35 m; the physics keeps PBS 0x60, 0.28 m), and
## fades into the 'tire4' blur picture while the turn per drawn frame crosses WHEEL_BLUR_FROM_DEG ...
## WHEEL_BLUR_FULL_DEG. A rim with n spokes aliases (wagon-wheel effect) from 180 / n degrees per frame: 60 for
## the Viper's three spokes, 36 for five. At 60 fps and r = 0.35 m: from 27 km/h, all blur at 53 km/h.
const WHEEL_BLUR_FROM_DEG := 20.0
const WHEEL_BLUR_FULL_DEG := 40.0

## Front wheel turn (Reloaded, departs from the game on purpose): both front wheels turn in every view about a kingpin
## (STEER_PIVOT) by the angle the physics gives the front axle (car.steer_eff, 0x40e05). The game turns only
## the wheel on the camera's side, none within 14° of the car's axis, by steering +0x18 / 32 × the morph's own turn
## (0x6634c, toolkit/docs/EXE.md "Car model"); the export keeps that turn as steer_full_deg, unused here.

## 3D wheels (Reloaded modernisation, not in the game). The game's wheel is two flat discs: the tyre quad with the
## rim picture (render group 'outside', drawn over the body) and the dark disc 'circ' further in; the body's side
## panels run flat through the wheel with the arch painted dark. Here each wheel is a cylinder instead (the original
## quad and 'circ' are not drawn): outer face = the tyre picture as on the quad (same (y, z) -> uv mapping),
## inner face = the same picture darkened by TYRE_INNER_DARK (seen from inside, so mirrored), tread band in the
## colour of the picture's outer ring with fine grooves, all at the drawn radius (roll_radius). Pixels of the
## picture that are transparent inside the disc show the sidewall colour. Width: the real car's tyre section width
## (TYRE_WIDTH, front / rear, the cars' stock tyres of the time), TYRE_WIDTH_DEFAULT for others; the 'circ' discs
## sit 0.24 ... 0.41 m inboard, and follow the same front/rear proportions (CZR1 31 / 43 units). The front wheels
## steer about a vertical axis STEER_PIVOT × width inboard of the outer face (the kingpin; the game's morph turns
## about the tyre quad's centre).
const TYRE_SEGMENTS := 32
const TYRE_WIDTH := {"DVIPER": [0.275, 0.335], "CZR1": [0.275, 0.315], "F512TR": [0.235, 0.295],
		"TSUPRA": [0.235, 0.255], "ANSX": [0.205, 0.225], "LDIABL": [0.245, 0.335], "MRX7": [0.225, 0.225],
		"P911": [0.205, 0.245]}
const TYRE_WIDTH_DEFAULT := 0.24
## Outer face inboard of the tyre quad (m, front / rear), per car; others 0. The MRX7's tyre quads sit at the body
## box's widest x (front 114, rear 117 units), but its flanks curve inward at wheel height: the body side just above
## the tyres measures 112 ... 115 units front, 112 ... 114 rear (horizontal rays, _ray_x), so the 3D tyres stuck
## out of the body. Moved to about 112.5 units, just under the fender edge. The whole wheel moves (pivot, travel
## rays, well depth, skid marks: wheels[k].centre); the well's outer end stays at the body side.
const TYRE_INSET := {"MRX7": [0.012, 0.035]}
const TYRE_INNER_DARK := 0.45
const TYRE_GROOVES := 60
const STEER_PIVOT := 0.5

## Wheel arches and wells (Reloaded modernisation): per wheel a tube along the car's x axis, cross-section = the arch
## (y, z) profile: within ARCH_MARGIN + roll radius of the wheel centre along the car, up to the circle of that
## radius but never higher than the body's lowest upward-facing surface above it minus FENDER_MARGIN (found by
## vertical rays through the body triangles at ARCH_SAMPLES positions along the car × WELL_RAYS_X across the tube),
## down to the body's lowest point there. The tube runs from the body's side (tyre quad + body_gap) inboard by the
## depth the steered tyre needs (STEER_MAX_DEG at STEER_PIVOT, + WELL_CLEARANCE). STEER_MAX_DEG also limits the
## drawn front wheel angle (a real car locks at about 35°; the physics angle reaches 57° standing). The body shader discards every
## body pixel inside the tube (the side panels within the arch and the underside in the well; the 'shad' strips are not drawn);
## a dark liner (WELL_COLOR, faces visible from inside only) closes the tube's roof, ends and inner side.
const ARCH_MARGIN := 0.04
const FENDER_MARGIN := 0.012
const ARCH_SAMPLES := 24                # = N in BODY_SHADER
const WELL_RAYS_X := 8
const STEER_MAX_DEG := 35.0
const WELL_CLEARANCE := 0.04
const WELL_COLOR := Color(0.045, 0.045, 0.05)

## Suspension travel (Reloaded modernisation, visual only; the game tilts the whole model, wheels included, by the
## lean, 0x66dd9). The wheels stay on the road; only the sprung part (node `sprung`: body_mesh + wells_mesh, so the
## arch cut-out, tested in the body mesh's own frame, moves with the body) pitches and rolls about `sprung_pivot` =
## (car centre in x, the wheel centres' mean height, halfway between the axles), so the body does not slide fore/aft
## over the wheels. The game's lean (pitch +0x369, roll ¾ of +0x365, 30 Hz steps) is the TARGET of a damped spring
## per axis, stepped exactly per drawn frame (any dt): natural frequency SPRING_HZ, damping ratio SPRING_ZETA
## (underdamped, about 13 % overshoot: the body settles with a small rebound after braking or a gear change).
## Travel: the game's tyres reach the fender (Viper tyre top 87 units, fender 85 ... 90), so there is no room to
## compress; the body is raised by RIDE_LIFT (a small gap above the tyres in the arches). Per wheel the body point
## above the tyre top may come down by at most RIDE_LIFT + the gap between the tyre and the body surface above it
## (vertical rays through all body triangles across the tyre width over the middle 80 % of its length; the
## smaller of the axle's two sides; 0 where the tyre already reaches through: Viper front 3.2 cm, MRX7 7 ... 8 cm,
## TSUPRA rear 0.7 cm, all others 0) and rise by at most EXTEND_MAX. A pose beyond that is scaled back (pitch and roll
## together) and the spring's speed dropped (bump stop): with 1.75 cm about 0.75 ... 0.85° pitch (Viper braking 1.6°:
## front gap) and 0.8 ... 1° roll, the game's
## targets reach 1.6 ... 2.3° braking, 1.5° accelerating, 3.5° roll.
const SPRING_HZ := 1.7
const SPRING_ZETA := 0.55
const RIDE_LIFT := 0.0175
const EXTEND_MAX := 0.05

## Heave (Reloaded modernisation, visual only; the physics is untouched and the body is drawn where it puts it).
## h = the sprung part's height above its rest position relative to the wheels (+ extension, - compression), a damped
## spring of its own (HEAVE_HZ, HEAVE_ZETA, stepped like the pitch/roll spring). Clearance c = the car's height above
## the road plane (car.render_clearance(), interpolated like the drawn height): while c > AIR_EPS the target is
## DROOP_MAX (the unloaded suspension: the wheels hang down below the body, the tyre top stays well inside the arch,
## whose cut-out reaches down to the body's underside at about the axle height) and the wheels are drawn
## max(h, 0) below the body, never below the road (h <= c: on the way down the drooped tyres touch the road first and
## the body closes the gap). On the road the target is 0, the wheels stay on the road and the sprung part moves by h.
## Landing (c drops to 0 after more than AIR_EPS): the spring's speed is set so that its first swing compresses by
## LAND_COMPRESS × the fastest descent relative to the road since the apex (m/s, from the drawn clearance, so jumps
## and crest floats alike; the last frames are no measure: the landing tick covers only the rest of the drop and the
## interpolation smears it), then it rebounds. AL1 at full throttle: small hops 0.3 ... 3 m/s, the long jumps 13 ...
## 14 m/s (on the stop). Long jumps (the game snaps pitch to the road after more than
## 10 ticks, the nose having dropped in the air) also kick the pitch spring by LAND_PITCH × that snap (as a first
## swing): nose first compresses the front more. Travel per wheel (heave + pitch + roll together): the pitch/roll
## pose is limited first (as before, see SPRING_HZ), then h is clamped to what every wheel's travel leaves (bump
## stop, the heave speed dropped): pitch has priority, so a nose-first landing puts the front on the stop and the
## rear less deep. Most cars have only RIDE_LIFT (1.75 cm) of compression, the Viper front 4.95 cm, MRX7 8 ... 10 cm.
const HEAVE_HZ := 1.8
const HEAVE_ZETA := 0.4
const DROOP_MAX := 0.04
const AIR_EPS := 0.005
const LAND_COMPRESS := 0.004
const LAND_PITCH := 0.3

## Car materials (Reloaded modernisation, game panel "Car materials", default on; off = the game's unlit look,
## the old shaders TYRE_SHADER / BODY_SHADER, pixel-identical). The game's model is split only by texture, paint,
## windows, trim and lamps are painted into the same pictures, so a material map (res://data/materials/<CAR>.json,
## written by toolkit/nfsse/car_materials.py, format in toolkit/docs/FORMATS.md "Car material maps") gives every
## texel a class, rasterised at load into a class-id texture at the texture's size (nearest). The lit shaders
## (BODY_LIT_SHADER, TYRE_LIT_SHADER) use Godot's standard lighting: the sun with its shadows (soft-shadow and
## shadow-distance settings included), the ambient and the environment's radiance, i.e. the sky (the horizon
## panorama of HORIZON_SHADER, a sky shader, is rendered into Godot's radiance cubemap like any sky), so
## reflections show the track's own horizon and sky colours. Lit like the track (scene_light.gd: sun energy ×
## sin(elevation) + ambient ≈ 1), a level, sunlit surface shows its texture colour; faces away from the sun get the
## ambient only. A car without a map is drawn as paint everywhere.
## Per class: roughness, specular (Godot SPECULAR, 0.5 = F0 4 %), metallic, clearcoat, clearcoat roughness,
## preview colour (--matview, the same colours as car_materials.py preview). The clear coat roughness is used by the
## tunnel look and the light reflections only. Paint: a smooth base (roughness 0.03, panel "Paint roughness") whose specular path carries the
## clear coat (panel "Coat"; COAT_F0 below; the class's specular 0.1 is used by the tunnel look and the light
## reflections only) and a
## sun glint (COAT_SUN_RADIANCE); metallic flakes (FLAKES_DEFAULT);
## glass: dark, smooth, the Fresnel reflection only;
## trim: matt plastic; chrome: metallic, the reflection tinted by the texture; rubber: matt; light: lamp lenses,
## smooth plastic. Lamp glow (car_lights.gd, set_lamps / set_glow): the tail mask's texels glow in the car's lit
## tail colour (tail lights, brake lights), the head lamp's lenses in warm white (LAMP_GLSL).
## Reflection strength (panel slider, --reflect=<k>, 0 ... 2) scales specular, the clear coat and metallic; in tunnels
## without the probe they fade out with the sun (set_daylight, from main.gd _tunnel_light): the sky must not shine on
## a car in a tunnel; with the probe they stay (refl_p: the probe sees the tunnel).
## Tunnel look (part of "Car materials", Reloaded only): with the sun and the sky reflection gone a car in a tunnel
## would show only the flat ambient (it looked switched off). Instead, by the same amount (1 - daylight, i.e.
## TrackModes.tunnel_amount with its portal ramps and tunnel_weights: arches have none), the lit shaders reflect
## the tunnel's dark walls (TUNNEL_GLSL: a uniform radiance .wall all around), per class with the class's own
## Fresnel (F0 from specular / metallic / clear coat; Karis' analytic environment BRDF), added as emission, × the
## reflection strength. Plus a soft top-down shade of the ambient (AO: down-facing faces × (1 - .shade)), so the shape
## reads under the flat tunnel ambient. The tunnel's lamps are the real track lights (LIGHT_GLSL below). Only the
## car's materials: track, props and sky unchanged; outside (tunnel = 0) the shaders are unchanged (the code runs only
## for tunnel > 0).
const TUNNEL_LOOK := {
	"wall": Color(0.13, 0.125, 0.12),   # radiance of the walls / road seen in the reflection
	"shade": 0.3,                       # ambient taken off faces pointing down (half of it on vertical ones)
}
## Light reflections (part of "Car materials", Reloaded only): the track's lights (track_lights.gd pool, up to
## LIGHT_MAX nearest the car, set_lights from main.gd _tunnel_light) are reflected by every lit class as extended
## sources, inside and outside tunnels (LIGHT_GLSL light_refl): each light is a sphere (position of the painted lamp,
## radius = the class's size, radiance = colour × the class's radiance × its current energy share). Per light and
## lobe (base: the class's F0 and roughness; paint also the clear coat lobe, F0 0.04 at the coat roughness) the
## specular of Karis 2013 ("Real Shading in Unreal Engine 4", area lights): the representative point = the point of
## the sphere closest to the reflection ray, GGX D with alpha = max(roughness², LIGHT_MIN_ALPHA) at that direction ×
## the energy normalisation (alpha / alpha')², alpha' = clamp(alpha + radius / (2 distance)), Smith-Schlick
## visibility, Schlick Fresnel on v·h, × N·L × the sphere's irradiance π r² / d². That is capped per light at
## F × radiance (a reflection is never brighter than the mirror image of the lamp). Added as emission, × the
## reflection strength. A smooth coat mirrors the lamp's disc, rough classes spread it into a weak sheen. No light
## in the pool (outside the lamp stretches, --nolights): lr_n = 0, the shaders give the same pixels as before.
const LIGHT_MAX := 12                   # the one value: lights handed over (TrackLights.car_lights) and the GLSL array size
const LIGHT_MIN_ALPHA := 0.02           # GGX alpha floor of the light glints: a soft glare around the lamp disc on smooth paint
## Panel "Lamp reflections" (lamp_reflect, --lampreflect=<k>, 0 ... 1): × the lamp term (LIGHT_GLSL lr_k), on its own,
## not × "Reflections × k" (the lamps were already near the limit; more gloss must not make them brighter). 1 = the
## strength of before 2026-12-16; the default is LAMP_REFLECT (see docs/LIGHTING.md 1.4: measured under the Modern
## look against Classic).
const LAMP_REFLECT := 0.8
## Sun highlights on everything else (2026-12-16, part E follow-up): Godot's own light specular is off on the car's lit
## shaders (render_mode specular_disabled; the environment / probe reflections stay, they are not light specular).
## It gave the glass (roughness 0.1) and the paint's base (roughness 0, the coat's F0) a sun highlight of GGX peak ×
## the light's full energy: with the low-sun floor's boost (TR3 at 12° sun 2.95, CL3 T 7.1) a huge blown blot on the
## rear window. Instead SUN_SPEC_GLSL adds the sun's specular of the base layer (the class's F0 and roughness, GGX with
## alpha at least SUN_SPEC_MIN_ALPHA, Smith-Schlick, Schlick Fresnel, × N·L), with the same treatment as the
## coat glint: the sun's brightness capped at COAT_SUN_ENERGY_MAX and the peak through COAT_SUN_KNEE, × "Sun glint",
## × reflection strength × daylight. The paint's smooth layer gets it only with a "Paint roughness" above the floor
## (the coat's F0 at that roughness, next to the coat glint): at 0 the glint's core is the sun's image
## in the coat (until the merge with the paint rework, 2026-12-18, the floor's lobe was drawn there too: next to the
## core + halo glint it was a second, wider image of the same sun, the bonnet's highlight a quarter brighter than
## in the paint review). Like the glint shadowed in light() (CAR_LIGHT_GLSL, sun_hl). The other lights (opponents'
## headlights) no longer give the car a Godot highlight (the track lamps have their own term, LIGHT_GLSL).
const SUN_SPEC_MIN_ALPHA := 0.0036
const SUN_SPEC_GLSL := """
uniform vec3 sun_dir = vec3(0.321, 0.766, 0.557);   // towards the sun (world; SceneLight.SUN_ROTATION_DEG)
uniform vec3 sun_col = vec3(0.8);               // sun colour × energy
uniform vec4 sun_spec = vec4(1.5, 1.5, 4.0, 1.0);   // COAT_SUN_ENERGY_MAX, COAT_SUN_KNEE, "Sun glint"
uniform float sun_min_a = 0.0036;               // SUN_SPEC_MIN_ALPHA
// the sun's brightness for highlights: max channel of colour × energy, capped (the low-sun floor's boost lights the
// ground, it does not make the sun disc brighter)
float sun_bright() { return min(max(max(sun_col.r, sun_col.g), sun_col.b), sun_spec.x); }
// soft knee of a highlight's peak (COAT_SUN_KNEE): linear up to x, then towards y
float sun_knee_at(float g, float x, float y) {
	float d = max(g - x, 0.0);
	return min(g, x) + d / (1.0 + d / (y - x));
}
float sun_knee(float g) { return sun_knee_at(g, sun_spec.y, sun_spec.z); }
// the sun's colour, normalised to its brightest channel
vec3 sun_hue() { return sun_col / max(max(max(sun_col.r, sun_col.g), sun_col.b), 1e-4); }
// the sun's specular of one lobe (f0, roughness) as radiance (world-space normal / view), knee'd, × "Sun glint"
vec3 sun_specular(vec3 nrm, vec3 view, mat4 inv_view, vec3 f0, float rough) {
	vec3 n = normalize((inv_view * vec4(nrm, 0.0)).xyz);
	vec3 v = normalize((inv_view * vec4(view, 0.0)).xyz);
	float nl = dot(n, sun_dir);
	if (nl <= 0.0) return vec3(0.0);
	float nv = clamp(dot(n, v), 0.001, 1.0);
	vec3 h = normalize(sun_dir + v);
	float a = max(rough * rough, sun_min_a);
	float k = 0.5 * a;
	float nh = clamp(dot(n, h), 0.0, 1.0);
	float dd = nh * nh * (a * a - 1.0) + 1.0;
	float dn = a * a / (PI * dd * dd);
	float vis = 0.25 / ((nl * (1.0 - k) + k) * (nv * (1.0 - k) + k));
	vec3 f = f0 + (1.0 - f0) * pow(1.0 - clamp(dot(v, h), 0.0, 1.0), 5.0);
	vec3 sp = f * (dn * vis * nl);
	float m = max(max(sp.r, sp.g), sp.b);
	if (m <= 0.0) return vec3(0.0);
	return sun_spec.w * sun_knee(m * sun_bright()) * (sp / m) * sun_hue();
}
"""

## Headlights on cars (2026-12-17, docs/LIGHTING.md 1.8 "Headlights on cars"): the lit car shaders' light(). The car
## headlights' SpotLight3Ds are told apart by their light_specular (CarLights.HEAD_SPECULAR: Godot hands 2 × it to the
## shader as SPECULAR_AMOUNT, the same mark the track shader uses; no extra lights or cull masks). Every other light (the
## sun, the track lamps' omni pool, the red rear lights) gets what Godot 4.7's light_compute (scene_forward_lights_inc.glsl)
## gave these materials before: Lambert, N·L / π × colour × attenuation (measured: the player's car in AL1's daylight is
## unchanged to within the run-to-run noise; Burley was 1 ... 4 % darker on the paint), with size A = 0 (spots and omnis
## have no light_size; the sun's angle is 0 unless soft shadows are on, then A = 1 - cos(angle): a hair of light on faces
## turned from the sun is lost); the light specular is off anyway (specular_disabled). A headlight gets Lambert
## (N·L, faded in over HEAD_ONSET), capped at head_car.z ("Headlights on cars", CarLights.car_head) × what a level
## face at this spot gets (max(lamp elevation, HEAD_K), the track's HEAD_CAP rule), then the track's soft knee
## HEAD_WHITE on what the lamp adds to the pixel (albedo × light, brightest channel). Without it a car's back facing
## the beam head-on got about 1 / HEAD_K = 10 × the grazing road beside it and blew out white. The lamp reflections in
## the paint (LIGHT_GLSL, the probe) are emission / environment, not light(): untouched.
## The sun's highlights in the sun's shadow (2026-12-27): fragment() works out all of them (the coat's glint core and
## halo, the flakes' sheen and sparkle, sun_specular on glass, chrome, trim, lenses, rims and rubber) as finished
## radiance, caps and knees included, and hands the sum on in sun_hl; light() adds it to SPECULAR_LIGHT × ATTENUATION,
## which for the sun is its shadow alone (the factor the diffuse has: soft edge, fade at the shadow distance, 1 without
## shadows). Until then they were EMISSION, which knows no shadow, and stayed under trees and behind hills. In the sun
## the picture is the same: Godot adds SPECULAR_LIGHT to the pixel as it adds EMISSION, not × ALBEDO, metallic or the
## light's energy. SSAO would dim it by its direct-light share, but in a shader that writes AO that share counts only
## with Environment.ssao_ao_channel_affect, which is 0 here.
const CAR_LIGHT_GLSL := """
uniform vec4 head_car = vec4(0.9, 0.1, 10.0, 0.6);   // HEAD_MARK (2 × HEAD_SPECULAR), HEAD_K, "Headlights on cars", HEAD_WHITE
uniform vec2 head_onset = vec2(-0.035, 0.005);      // CarLights.HEAD_ONSET
varying vec3 sun_hl;                                // the sun's highlights of this pixel (from fragment()), radiance
void light() {
	// no colour, energy, albedo or metallic in it: in the sun exactly what fragment() worked out
	if (LIGHT_IS_DIRECTIONAL) SPECULAR_LIGHT += sun_hl * ATTENUATION;
	float ndl = dot(NORMAL, LIGHT);
#ifdef METAL_BASE
	// the metallic base coat (METAL_*): every light also as the flakes' lobe, shadowed like the diffuse
	vec3 dif = metal_d;
	vec3 lobe = vec3(0.0);
	if (metal_l != vec3(0.0)) lobe = metal_l * metal_lobe(NORMAL, VIEW, LIGHT) * (LIGHT_IS_DIRECTIONAL ? 1.0 : metal_lamp);
#else
	const vec3 dif = vec3(1.0);
	const vec3 lobe = vec3(0.0);
#endif
	if (LIGHT_IS_DIRECTIONAL || abs(SPECULAR_AMOUNT - head_car.x) > 1e-4) {
		DIFFUSE_LIGHT += LIGHT_COLOR * (clamp(ndl, 0.0, 1.0) / PI * dif + lobe) * ATTENUATION;
	} else {
		float ly = dot(LIGHT, VIEW_MATRIX[1].xyz);      // the lamp's elevation seen from here (world up in view space)
		float ng = min(max(ndl, 0.0), head_car.z * max(ly, head_car.y)) * smoothstep(head_onset.x, head_onset.y, ndl);
		vec3 e = LIGHT_COLOR * (ng / PI * dif + lobe * (ng / max(ndl, 1e-3))) * ATTENUATION;
		float o = max(max(e.r * ALBEDO.r, e.g * ALBEDO.g), e.b * ALBEDO.b);
		if (o > 1e-6) e *= head_car.w * (1.0 - exp(-o / head_car.w)) / o;
		DIFFUSE_LIGHT += e;
	}
}
"""
const MAT_DIR := GamePaths.MATERIALS
## Fine class maps (Reloaded 2026-12-18, the TODO "Car material maps in a higher resolution"): res://data/materials/fine/
## <CAR>.json (toolkit/nfsse/car_materials.py fine, format in toolkit/docs/FORMATS.md "Car material maps") holds per
## texture a class map at 4 × the picture's size with smooth borders (the grid's class masks upsampled and smoothed,
## pulled towards the picture's colour edges; regions rasterised as vectors), made from exactly the map's raster
## ("src" = the MD5 of class_image's ids): when the map is edited (tools/material_editor) a texture falls back to its
## normal raster until the fine map is made again (verify/car_materials.gd fails until then). BODY_LIT_SHADER blends
## the classes' values bilinearly over the 2 × 2 nearest class texels at the pixel's footprint (cls_fetch, a nearest
## mip chain), so paint / trim / glass / chrome borders are smooth lines, not texel stair-steps.
const FINE_DIR := GamePaths.MATERIALS + "/fine"
const MAT_CLASSES := ["paint", "glass", "trim", "chrome", "rubber", "light"]
## The art-directed values of glass, lamp lenses and chrome on Godot's path (sky / probe and the sun's specular; the
## same in every scene and in tunnels; the lamp reflections and the tunnel look keep MAT_PARAMS), Reloaded
## 2026-12-18 after the paint review (glass read as dark tinted plastic, tail lights as painted patches): roughness,
## specular, diffuse (× the albedo: glass shows the dark interior, not a lit tint). Glass: F0 0.10 (a pane's two
## surfaces give 0.08, the paint's coat has 0.12; 0.058 until 2026-12-27), smooth (a small sun highlight), half the
## diffuse; lenses: smooth like a coat. Chrome: polished (roughness 0.03; 0.3 until 2026-12-27), specular and metallic
## as in MAT_PARAMS; how much it mirrors is its texel's colour. The rims have their own values (RIM_ROUGHNESS). Glass
## and lenses mirror only what Godot's path sees; the painted sky they had on top until 2026-12-27 knew no trees or
## hills and drew white streaks on the windows.
const MAT_LOOK := {
	#          rough  spec  diffuse
	"glass":  Vector3(0.06, 0.79, 0.5),
	"light":  Vector3(0.05, 0.5, 1.0),
	"chrome": Vector3(0.03, 0.5, 1.0),
}
const MAT_PARAMS := {
	#           rough  spec  metal  coat  coat_rough  preview colour
	"paint":  [0.03, 0.1, 0.0, 1.0, 0.05, Color8(40, 110, 255)],
	"glass":  [0.1, 0.5, 0.0, 0.0, 0.0, Color8(0, 230, 230)],
	"trim":   [0.85, 0.15, 0.0, 0.0, 0.0, Color8(255, 140, 0)],
	"chrome": [0.3, 0.5, 0.8, 0.0, 0.0, Color8(255, 255, 255)],
	"rubber": [0.95, 0.1, 0.0, 0.0, 0.0, Color8(120, 60, 20)],
	"light":  [0.3, 0.3, 0.0, 0.0, 0.0, Color8(255, 0, 200)],
}
## Clear coat (paint; rebuilt 2026-12-16 after the model of modern racing games): the base coat is the paint colour
## (diffuse, plus the metallic flakes below), on top a clear coat, a dielectric with Schlick Fresnel, F0 = COAT_F0
## (0.04, lacquer): 4 % head-on, a near mirror at grazing angles, sharp (the paint's ROUGHNESS, "Paint roughness",
## default 0.15 since 2026-12-27, the owner's decision: at 0 the flat faces of the game's car models looked like mirrors). Godot's CLEARCOAT is not
## used: it reflects only the sky cubemap (inside the "Reflect scenery" probe Godot replaces it by the probe's result,
## Godot 4.5 scene_forward_clustered.glsl) and has no strength of its own. Instead the coat rides on the base layer's
## specular path (BODY_LIT_SHADER), which Godot feeds with the probe (scenery and sky) or, with the probe off, with
## the sky's radiance cubemap. Godot's reflectance there is f0 + (f90 - f0) × the environment BRDF's Fresnel part with
## f90 = clamp(50 f0); f0 = COAT_F0 × gain × coat × reflection strength (SPECULAR = sqrt(f0 / 0.16)), so at gain 1
## exactly Schlick with F0 0.04 and f90 1 (gain ≥ 0.5 keeps f90 = 1; below it f90 = 2 × gain). The paint colour ×
## (1 - that reflectance): what the coat reflects does not reach the base coat.
## Panel "Coat reflection" (coat_sky_gain, --coatsky=<k>, 0 ... 3, default COAT_SKY_GAIN). 1 = physical (F0 0.04);
## above 1 art-directed (2026-12-16, after the model of Forza / GT: their paint reflects far more than a real coat
## would on a low-poly body seen from the chase camera): at 2 the face-on panels (bonnet, roof, boot) mirror twice
## as much, grazing stays a mirror. "Probe at maximum" (2026-12-27, the owner's decision): the default is 3 (F0 0.12),
## with the limit (COAT_KNEE) at 0.05, and the paint mirrors only what that path sees: the painted sky it had on top until
## then ("Sky in coat", "Horizon in coat") knew no trees or hills and made the car look like chrome. Before: 1.15 = F0 0.046.
## Until 2026-12-16 the coat was damped to f0 0.007, f90 0.35 (gain 0.175 here) because a sunlit white surface and the LDR
## sky picture are both about 1.0. The same gain in every scene and in tunnels: until 2026-12-27 it
## was held at that 0.175 in tunnels and "dark" scenes, because lamps in a sharp mirror looked wrong; the coat is soft now
## ("Paint roughness").
## In tunnels: with the probe the reflection stays (the probe sees the tunnel), without it it fades with the daylight
## (refl_p, the sky must not shine in a tunnel). Below the horizon picture the cubemap has the picture's bottom colour
## (the sea on the coast tracks): with the probe off the lower sides reflect it at grazing angles (the probe shows
## the real ground).
const COAT_F0 := 0.04
const COAT_SKY_GAIN := 3.0
## The sky picture in the car's shaders (coat_sky_lod): the track's horizon picture mapped as the sky (main.gd
## HORIZON_SHADER via sky_material; above it the zenith fill colour sky_top), on the test ground a gradient from sky_horizon
## to sky_top over SKY_GRADIENT (sin of the elevation). Nothing shows it by itself: it stands for the sky in the "Coat
## limit"'s estimate and in sky_swap / sky_swap_metal (the opponents' less blue sky).
const SKY_GRADIENT := 0.5
## Coat highlight limit (Reloaded 2026-12-16; panel "Coat limit", coat_knee, --coatknee=<k>, 0 ... 1, default
## COAT_KNEE, 0 = off): a soft knee on the environment radiance the clear coat reflects, so a bright sky and bright
## scenery (CY1: an almost white-cyan sky at the horizon, light concrete, light buildings) no longer dominate the paint.
## Godot's specular path reflects the probe, which a spatial shader cannot read,
## so the radiance in the reflection direction is estimated from the sky as the probe sees it (env_est: the horizon
## picture as coat_sky_lod, plus the sky's horizon fog; below the horizon the picture's bottom rows); with y its linear
## luminance and k the knee: y' = y up to k, above it k + (y - k) / (1 + (y - k) / k) (slope 1 at k, at most 2 k).
## The coat's F0 on Godot's path is × y' / y (the coat's own reflectance for the base colour stays). In every scene: the
## estimate is the scene's own sky, so an evening glow is held down as a
## bright day sky is, and under a dark night sky (below the knee) nothing happens and lamps keep their strength. In a tunnel
## the coat goes on mirroring the sky through the portal, so the limit goes with the depth (sky_seen: full for 25 m, none
## from 75 m on), not with the daylight: that let the unlimited sky flash up in the paint at the entrance. The factor is ≤ 1, so
## it never brightens anything. Not on the sun glint, the flakes or the lamp term (LIGHT_GLSL). The knob is in units of
## the game's horizon picture (classic look); with Remastered's HDRI sky the knee is × COAT_KNEE_HDRI (the knee
## normalised per sky source: the HDRI as its shader draws it is about 2 ... 2.5 × as bright as the horizon pictures,
## zenith 0.2 linear against 0.06 ... 0.09, so the same knob gives the same perceived coat on both). Per sky source,
## not per track: the knee exists to hold CY1's pale bright sky down against AL1 / CL1's deep blue ones; a per-track
## normalisation to the sky's own brightness would undo exactly that. Default 0.05 since 2026-12-27 (the owner's decision with
## "probe at maximum", COAT_SKY_GAIN): it holds down bright skies and clouds (CY1). Paint only:
## glass and lenses are not limited. Before: 0.12 (the owner's classic tuning: at the
## default coat the boot / roof's coat contribution on CY1 seg 60 was 35 / 255 (59 without the knee), AL1 seg 200 36
## (37.5), CL1 seg 300 15 (16)); Remastered 0.12 × 2.5 = 0.3 (the owner, 2026-12-18, after the paint review: against the
## HDRI 0.12 clamped the clouds out of bonnet and roof; 0.3 brings them back, 0.5 is about the same as off on CL1).
## 2026-12-18 (9aaece7 ... this fix) the default was 0.3 for both looks: the classic look's roof and boot mirrored
## the horizon picture's clouds at near full strength (AL1 seg 20, chase cam).
const COAT_KNEE := 0.05
const COAT_KNEE_HDRI := 2.5
## Remastered (HDRI sky, remastered_material.gd apply_sky; main.gd hands its material over as sky_material): the
## estimate of the "Coat limit" and sky_swap read the HDRI as the sky shader draws it (hdri_sky in
## BODY_LIT_SHADER: grade, exposure, contrast, the HDRI sun's cap, the deeper zenith blue, roll-off; not the drawn sun
## disc, the sun glint is the coat's sun), the same sky Godot's reflection path shows (the probe's sky and the
## radiance cubemap), not the game's horizon picture, which Remastered does not draw.
## sky_top is then the HDRI's zenith blue (RemasteredMaterial.sky_zenith_color, for metal_env), sky_horizon its
## horizon (haze_auto_color). Below the horizon the knee's estimate is the HDRI's horizon × SKY_GROUND_EST (the probe
## shows road and ground there; the picture's bottom rows played that part before).
const SKY_GROUND_EST := 0.4
## How wide (radians per roughness) the sky picture is averaged where it stands for what a rough paint mirrors (env_est_soft,
## 2026-12-27 with "Paint roughness" 0.15, since then 0.03): the "Coat limit"'s estimate and the opponents' less blue sky (sky_swap).
const ENV_SOFT := 1.5
## Sun glint on the coat (Reloaded; Godot's own sun specular is a point at roughness 0): the sun's mirror
## image in the same coat, a gaussian lobe around the sun's mirror direction COAT_SUN_SIZE radians wide (the sun disc;
## wider and dimmer with "Paint roughness") plus a faint wide halo (COAT_SUN_HALO: width in radians, peak relative to
## the core):
##   g = COAT_SUN_RADIANCE × min(Schlick Fresnel at v·h, COAT_SUN_FRESNEL_MAX) × (core + halo) × e,
##   e = the sun's brightness (max channel of colour × energy), at most COAT_SUN_ENERGY_MAX,
##   glint = coat × reflection strength × "Sun glint" × knee(g) × sun colour (normalised),
##   knee(g) = g up to COAT_SUN_GLINT_KNEE.x, above it compressed towards COAT_SUN_GLINT_KNEE.y
##   (x + d / (1 + d / (y - x))),
## faded out on faces turned from the sun; "Sun glint" (sun_glint, --sunglint=<k>, 0 ... 3, default 1) scales after
## the knee, so it raises every glint linearly. The shape (2026-12-18, the paint review: one lobe of 100 at 0.06 rad
## was a big blown-out disc as large as a headlight): a core of a third of that width, 1.6 × as hot (about a fifth
## of the energy, so the bloom stays small), and the halo for the gentle falloff. The limits (2026-12-16, part E: a
## low evening sun made a big blown white blot on the roof / boot, CL3 T): the Fresnel (F0 0.04) rises 25-fold to
## grazing, exactly where a chase camera sees the roof against a low sun (capped at 0.25: × 6 of head-on); the
## low-sun floor (scene_light.gd shadow_floor) raises the light's energy to light level ground (CL3 T 7.1), which
## says nothing about the sun disc's own radiance (capped at 1.5, the evening light at 20° is 1.15); and the knee
## bounds the core. Its knee is not COAT_SUN_KNEE (1.5 ... 4, made for part E's 0.06 rad lobe and still the knee of
## the other sun highlights, SUN_SPEC_GLSL) but that knee × the lobes' area ratio (0.06 / 0.022)² ≈ 7.4: the same
## light into the bloom at the limit, and the day sun's core (0.8: 5 head-on, 6 ... 8 on a roof in the chase view) is
## below the knee, as tuned in the paint review; at most 30 (CL3 T's sun at grazing angles: 60 without it). The core
## is above the bloom threshold (1.3 × look exposure), a small halo of bloom stays. In the sun's shadow (trees, hills,
## the car itself) it goes, by the shadow as drawn (CAR_LIGHT_GLSL, sun_hl); in tunnels it fades with the daylight. Before
## part E: radiance 100, no cap, no knee (peak 4 head-on, 100 grazing × sun); before 2026-12-16: peak 3 × (1 ... 2
## to grazing), 0.06 rad.
const COAT_SUN_RADIANCE := 160.0
const COAT_SUN_SIZE := 0.022
const COAT_SUN_HALO := Vector2(0.15, 0.015)
const COAT_SUN_FRESNEL_MAX := 0.25
const COAT_SUN_ENERGY_MAX := 1.5
const COAT_SUN_KNEE := Vector2(1.5, 4.0)
const COAT_SUN_GLINT_KNEE := Vector2(11.0, 30.0)
## Metallic flakes (Reloaded, panel "Metallic flakes", flakes, --flakes=<k>, 0 ... 1, 0 = off, more = stronger, not
## coarser): glitter in the base coat, sun only (no lamp, no sky). Rebuilt 2026-12-28 (before: one flake per 4 mm cube of
## the model, coarse splinters right at the glint). Every flake is a small round mirror with its own tilt (Gaussian,
## FLAKE_TILT radians) and shines when its normal is within about FLAKE_LOBE radians of the half vector of sun and eye: dense
## at the sun's reflection, thinning out around it. In the paint's hue at full value, 30 % white, × FLAKE_SPARK.x × (the
## paint's largest channel, linear) ^ FLAKE_SPARK.y (× the paint itself, a dark paint's flakes were invisible; without it they
## were a grey veil on black and lost on silver) × sun colour × energy × coat × reflection strength; shadowed like the glint.
## They lie in a grid on the model, projected along the largest axis of the normal. FLAKE_CELL = the finest grid, the real
## flakes (0.5 ... 1 mm across). A grid narrower than FLAKE_PIXELS pixels would alias, so the next coarser one (× 2) fades
## in for it (after Zirr & Kaplanyan 2016): one of its dots stands for 4 × as many real flakes, whose sparkle should average
## out, so it is half as strong: fine glitter up close, faint grain further off, only the sheen (the lobe below, METAL_*) far
## away. Two grids lie over each other (FLAKE_GLSL). A material's flake_on = 0 takes the flakes off (solid paints:
## is_solid, CarGlb.SOLID).
const FLAKES_DEFAULT := 0.3
const FLAKE_CELL := 0.0011
const FLAKE_PIXELS := 2.5
const FLAKE_TILT := 0.13
const FLAKE_LOBE := 0.1
const FLAKE_SPARK := Vector2(2.5, 0.35)
## The strength per step to a coarser grid: 0.5 is the statistics' value (above), but left hardly any glitter from 2 m on. Between
## FLAKE_FAR.x and .y metres per pixel (the footprint's longer axis) the glitter ends; beyond nothing is computed. At 900 lines
## that is 4 ... 6 m in a 40° view and before the far chase camera's distance, where it would only flicker.
const FLAKE_FADE := 0.7
const FLAKE_FAR := Vector2(0.005, 0.012)
## The flakes' coloured sheen without the metallic base coat (METAL_* has its own lobe, × 1 - "Metallic base"): a wide sun
## lobe (FLAKE_SIZE radians) in the paint's colour, peak flakes × FLAKE_GAIN.
const FLAKE_GAIN := 0.6
const FLAKE_SIZE := 0.35
## Car fill light (Reloaded 2026-12-18, panel "Car fill light", car_fill, --carfill=<k>, 0 ... 2, default CAR_FILL): the
## game's car textures carry the artist's own shading (doors, sills and lower bumpers painted 2 ... 4 × darker than the
## roof, for the unlit game), so lit by the scene's flat ambient alone the faces turned from the sun fell to near black
## under Remastered (dark paints became silhouettes). The fill adds the ambient once more on side and
## down-facing faces, as emission: albedo (after the coat) × the scene's ambient colour × energy (SceneLight
## ambient_track, CarMesh.sky.amb) × car_fill × FILL_SHAPE (smoothstep from FILL_SHAPE.x (normal's world y, none above)
## down to FILL_SHAPE.y (full)) × (1 - smoothstep(0, FILL_SUN, N·L)) (faces lit by the sun keep their light). A sky / ground
## bounce in spirit, but uncoloured: the scene's ambient is a flat colour. Not occluded (emission knows no AO), so the
## wheel arches lift a little too. Only in scenes with a sun (sunny(): day and evening; night and overcast scenes are meant
## to be dark) and × daylight: none in tunnels.
const CAR_FILL := 1.5
const FILL_SHAPE := Vector2(0.7, -0.3)
const FILL_SUN := 0.4
## Light in the shade (Reloaded 2026-12-27; panel "Light in the shade", car_shade, --carshade=<k>, 0 ... 1, default CAR_SHADE,
## 1 = the same light in sun and shade): the car fill light and the surroundings' part of the metallic base (metal_amb) are
## the same everywhere, so a car in deep shade was about as bright as one on a sunlit road. Both are × shade_gain(): from
## car_shade where no sun reaches the car's surroundings (sun_share 0, CarShade) to 1 in the sun. By the strength of the
## "Metallic base" (none with it off). Godot's ambient / SDFGI are not touched; what the car mirrors of the ground has
## its own factor (GROUND_EDGE). In a tunnel the paint takes the tunnel's own ambient instead (METAL_*), without this
## factor. In every scene with a sun (sunny()).
const CAR_SHADE := 0.55
## The mirrored ground in the shade (Reloaded 2026-12-27): the car's probe is rendered without sun shadows (with them the
## frame time and its worst frames were too high), so in the shade paint, glass, chrome and rims mirrored a sunlit road:
## sills and bumper corners glowed at grazing angles. What a surface mirrors from below the horizon is × ground_gain(): 1
## in the sun (exactly the picture without it), ground_in_shade() where no sun reaches the car's surroundings (sun_share 0,
## CarShade): ambient / (ambient + the sun on a level surface), from the scene's light (CarMesh.sky). Faded in from the
## horizon down to GROUND_EDGE (minus the sine of the elevation: the road within about 18 m; at 0.15, 6 m, a flank seen
## at a grazing angle still glowed), wider with the roughness; sky, trees and hills above the horizon stay as they are.
## GROUND_GLSL: Godot's path cannot be scaled on its own, so the F0 is chosen that gives the smaller reflectance (its F90 is
## min(50 F0, 1): F0 x k alone hardly dims grazing angles). The base coat's share (1 - the coat's reflectance) stays: the
## coat reflects as much, the road is darker. Belongs to "Light in the shade": full at its default and below, none at 1. In
## tunnels too (the sun shines through their roof in the probe); 1 in scenes without a sun.
const GROUND_EDGE := 0.05
## Paint value floor (Reloaded 2026-12-18): the paint texels' colour (linear) is lifted to a soft minimum of its
## largest channel, m' = sqrt(m² + PAINT_FLOOR²), the hue kept (× m' / m): at 0.02 the black Diablo (0.006) became a
## dark grey (0.021), at 0.01 (below) 0.012. Paint class only, both looks, also in tunnels and at night (it is the
## paint's colour, not a light).
## Dark paint fix (2026-12-18, the owner: a black Diablo 10 ... 20 m ahead read as a uniform silver-grey "mirror blob"):
## 0.02 lifted the Diablo's and the Corvette's whole side (median 0.009) to about 0.022 and flattened the painted
## shading (0.005 ... 0.03) into 0.02 ... 0.036; 0.01 keeps a black body black (0.009 -> 0.013) with its shading,
## and every paint above about 0.04 changes by less than 3 %.
const PAINT_FLOOR := 0.01
## Metallic base coat (Reloaded 2026-12-27; every car; panel "Metallic base", metal_base, --metalbase=<k>, 0 ... 1,
## default METAL_BASE_DEFAULT, 0 = the paint as before): the base coat was a plain Lambert colour under a
## flat ambient, so bonnet, fenders and sides had nearly the same brightness. Now only METAL_DIFFUSE of the paint
## colour stays diffuse; the rest is the flakes' reflection, a wide lobe in the paint's colour under the clear coat
## (× 1 - the coat's reflectance), GGX of roughness METAL_ROUGHNESS without Fresnel:
## - every light: in light() (metal_lobe), so with the sun's shadows; the sun at its peak 1.9 × the diffuse it replaces, a
##   fraction off it. Track lamps and headlights × METAL_LAMP: the lobe gives back only 1 / 1.38 of what falls on it (mean
##   over all directions; Lambert: all), so with it a lamp lights the paint as brightly as before on average.
## - the surroundings: the ambient (and the car fill light) the paint gets anyway, spread by direction: × metal_env()
##   (sky overhead, horizon, ground; mean 1) around the lobe's main direction, × 1 - METAL_FLOP × (1 - N·V) ^ 3 (darker
##   at steep angles). The three levels are the luminances of sky_top, sky_horizon and a road of METAL_GROUND_ALBEDO in
##   the scene's light (low: next to the car it lies half in its shadow) relative to their mean (METAL_ENV_WEIGHTS)
##   ^ METAL_ENV_CONTRAST, clamped to METAL_ENV_RANGE, with METAL_ENV_SAT of their colour (0:
##   at 0.2 the deep blue zenith drew a blue band on the shoulders of light cars, silver NSX on AL2). In a tunnel (by the
##   tunnel amount) there is no sky or horizon: the lobe takes the ambient Godot has there, SDFGI's or the dimmed flat one,
##   evenly from all sides. It gets it through ALBEDO, light() takes that out again (metal_d).
## Dark paints (largest channel below METAL_FLAKE_RANGE, linear) get METAL_FLAKE more lobe reflectance, METAL_FLAKE_WHITE
## of it neutral, the rest in the paint's hue: form on black bodies and on the darkly painted doors of the original textures,
## and only where the lobe sees something bright (no grey added evenly).
## The sky in the reflections (paint, and since 2026-12-27 glass, chrome, rims): an even, deep blue sky turned green
## paint into petrol, black into navy and glass and rims into cobalt. The blue part of the sky (METAL_SKY.y ... .z of its blueness
## (b - r) / b: clouds and a hazy horizon stay) is replaced, METAL_SKY.x of it, by the same sky at METAL_SKY.w of its
## saturation and × METAL_SKY_GAIN (the film curve shows a grey sky brighter than a blue one of the same luminance).
## The car's own probe renders the sky that way (sky_dome, METAL_SKY_LAYER), so all classes mirror it at their own
## roughness, behind the real scenery. The other cars mirror a like probe within its box (in_dome), sky
## and all. Without a probe (opponents farther away, "Reflect scenery" off): sky_swap for paint, glass and lenses,
## sky_swap_metal for rims and chrome.
## The same in every scene; the lamps' reflections (LIGHT_GLSL) as without it.
const METAL_BASE_DEFAULT := 1.0
const METAL_DIFFUSE := 0.3
const METAL_ROUGHNESS := 0.6
const METAL_FLOP := 0.35
const METAL_LAMP := 1.38
const METAL_FLAKE := 0.003
const METAL_FLAKE_RANGE := Vector2(0.03, 0.15)
const METAL_FLAKE_WHITE := 0.6
const METAL_ENV_CONTRAST := 0.6
const METAL_ENV_RANGE := Vector2(0.6, 2.0)
const METAL_ENV_SAT := 0.0
const METAL_ENV_WEIGHTS := Vector3(0.3, 0.35, 0.35)
const METAL_GROUND_ALBEDO := 0.08
const METAL_SKY := Vector4(0.9, 0.05, 0.4, 0.3)
const METAL_SKY_GAIN := 0.85
## Wheels (TYRE_LIT_SHADER, see there).
## Tyre fix (2026-12-18, after the owner's review of the paint round: light grey, plastic-like tyres as bright as
## the asphalt, a whitish sidewall sheen, pale rims): the rubber is near-black (RUBBER_ALBEDO: its linear luminance
## clamped to this range, neutral; the tyre picture's rubber taken as linear read as 0.1 ... 0.2), matt with a faint
## broad sheen only towards grazing angles (RUBBER_ROUGHNESS / RUBBER_SPECULAR: F0 0.16 × 0.2² = 0.6 %), and the car
## fill light only × RUBBER_FILL on it (the fill lifted the down-facing sidewall to the asphalt's grey). Until then
## TYRE_ALBEDO_MIN 0.06 as a floor, specular 0.35 at roughness 0.7, the full fill.
const RUBBER_ALBEDO := Vector2(0.02, 0.035)
const RUBBER_FILL := 0.15
const RIM_DESAT := 1.0
const RIM_ROUGHNESS := 0.25
const RIM_METALLIC := 0.6
const RUBBER_ROUGHNESS := 0.8
const RUBBER_SPECULAR := 0.2
## Smooth normals for the lit body: a corner takes the area-weighted mean of the face normals around its position
## that differ from its own face by less than CREASE_DEG (the game's model has no normals; it is drawn unlit).
const CREASE_DEG := 40.0
## Reflect scenery (panel, default on, --noscenery): a ReflectionProbe that follows the car and renders the
## track around it PROBE_HZ times a second (_update_probe; Godot Forward+), so paint, glass and chrome mirror the
## road side, not only the sky. The car
## itself is on layer CAR_LAYER, which the probe does not render; of the other cars it sees stand-ins (car_reflections.gd).
const CAR_LAYER := 1 << 19
## What a car's meshes mirror, one of the two on top of CAR_LAYER (_set_mirror): the player's car its own probe, every other car
## the one without the cars' stand-ins (car_reflections.gd). Above the cameras' 20 layers; lights that leave out cars leave out CAR_LAYERS.
const MIRROR_OWN := 1 << 21
const MIRROR_OTHERS := 1 << 22
const CAR_LAYERS := CAR_LAYER | MIRROR_OWN | MIRROR_OTHERS
const PROBE_SIZE := Vector3(80, 40, 80)
const PROBE_HEIGHT := 0.9
const PROBE_MAX_DISTANCE := 250.0
const PROBE_HZ := 30.0
## The sky of the "Metallic base" in that probe (METAL_SKY): a box around the probe that only it renders
## (METAL_SKY_LAYER, above the cameras' 20 layers), at the far plane, so every piece of scenery stays in front of it. Its
## shader is the sky's own (dome_code), its blue taken out by metal_sky_col. The
## setting is the same for every car, so one probe serves all of them.
const METAL_SKY_LAYER := 1 << 20

static var materials_on := true         # "Car materials"
static var reflect_strength := 1.0      # "Reflection strength"
static var matview := false             # --matview: the classes in their preview colours
static var scenery := true              # "Reflect scenery"
static var coat_strength: float = MAT_PARAMS.paint[3]       # "Coat" (--coat=<k>): the paint's clear coat 0 ... 1
static var paint_roughness: float = MAT_PARAMS.paint[0]     # "Paint roughness" (--roughness=<k>): its base layer
static var coat_sky_gain := COAT_SKY_GAIN   # "Coat reflection" (--coatsky=<k>): × the coat's F0, 0 ... 3 (1 = physical)
static var coat_knee := COAT_KNEE           # "Coat limit" (--coatknee=<k>): knee of the coat's reflection (horizon picture units; HDRI × COAT_KNEE_HDRI), 0 = off
static var sky_top := Color(0.30, 0.45, 0.80)   # zenith colour of the sky (main.gd _set_horizon: picture top)
static var sky_horizon := Color(0.70, 0.75, 0.80)   # horizon colour of the sky (the picture at its skyline)
static var sky_material: ShaderMaterial     # the sky coat_sky_lod maps: main.gd HORIZON_SHADER or the Remastered HDRI sky, null = gradient
static var sun_glint := 1.0                 # "Sun glint" (--sunglint=<k>): × the sun highlights after their knee (COAT_SUN_GLINT_KNEE, COAT_SUN_KNEE), 0 ... 3
static var flakes := FLAKES_DEFAULT         # "Metallic flakes" (--flakes=<k>): 0 ... 1, 0 = off
static var lamp_reflect := LAMP_REFLECT     # "Lamp reflections" (--lampreflect=<k>): × the lamp term, 0 ... 1
static var car_fill := CAR_FILL             # "Car fill light" (--carfill=<k>): ambient once more on side / down faces, 0 ... 2
static var car_shade := CAR_SHADE           # "Light in the shade" (--carshade=<k>): 0 ... 1, 1 = as in the sun
static var metal_base := METAL_BASE_DEFAULT # "Metallic base" (--metalbase=<k>): 0 ... 1, 0 = off (METAL_*)
static var sky := {}                    # the scene's light (SceneLight.car_sun): sun_dir, sun_col, amb (ambient, linear), sunny
static var dome_at := Vector4.ZERO      # the centre of the other cars' probe, w = 1 while it exists and shows the less blue sky (sky_swap_metal)
static var _shaders := {}               # shader code -> Shader (shared by all materials)
var _fine_map := {}                     # material-map key -> entry of data/materials/fine/<CAR>.json (while building)

const TYRE_SHADER := """
shader_type spatial;
render_mode unshaded, cull_back;
uniform sampler2D tyre_still : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D tyre_blur : source_color, filter_linear_mipmap_anisotropic;
uniform float blur = 0.0;
uniform vec3 rubber = vec3(0.08);
uniform float inner_dark = 0.45;
uniform float grooves = 60.0;
varying vec3 wn;
void vertex() {
	wn = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
}
void fragment() {
	// COLOR.r: 0 outer face, 0.5 inner face, 1 tread (UV.x around, UV.y across)
	if (COLOR.r > 0.75) {
		float g = smoothstep(0.35, 0.5, abs(fract(UV.x * grooves) - 0.5)) * step(0.12, UV.y) * step(UV.y, 0.88);
		float shade = 0.65 + 0.35 * clamp(normalize(wn).y, 0.0, 1.0);
		ALBEDO = rubber * shade * mix(1.0 - 0.35 * g, 0.88, blur);
	} else {
		vec4 c = mix(texture(tyre_still, UV), texture(tyre_blur, UV), blur);
		vec3 col = mix(rubber, c.rgb, step(0.5, c.a));
		ALBEDO = col * (COLOR.r > 0.25 ? inner_dark : 1.0);
	}
}
"""

## Lamp glow of both body shaders (car_lights.gd: set_lamps, set_glow): the tail mask's texels (palette index 254)
## glow tail_glow × the car's lit tail colour (tail lights, brake lights); the brake-only texels (the mask's green
## channel: third brake lights listed in data/lights/cars.json "brake_only", brake_mask) glow tail_glow - tail_only, the
## brake part alone (tail_only = the tail lights' part of tail_glow: 0 with the lights off or at full brake); the texels of class head_cls within
## head_ps.w m of the head lamp (head_ps.xyz, the left lamp, x mirrored) glow head_glow × warm white, a little of the
## texture's brightness kept, the edge soft. Both 0: nothing of this runs.
const LAMP_GLSL := """
uniform sampler2D tail_tex : hint_default_black, filter_nearest, repeat_disable;   // r: the 254 texels, g: brake only
uniform float tail_glow = 0.0;
uniform float tail_only = 0.0;
uniform vec3 tail_rgb = vec3(0.96, 0.007, 0.007);  // the lit tail colour, linear
uniform float head_glow = 0.0;
uniform vec3 head_rgb = vec3(1.0, 0.9, 0.7);
uniform vec4 head_ps = vec4(0.0, 0.0, 0.0, 0.0);    // the left head lamp (model frame, m), radius
uniform int head_cls = 5;
bool lamps_on() { return tail_glow > 0.0 || head_glow > 0.0; }
vec3 lamp_glow(vec3 col, int id, vec3 mp, vec2 uv) {
	vec3 e = vec3(0.0);
	if (tail_glow > 0.0) { vec2 tm = texture(tail_tex, uv).rg; e += tail_rgb * (tail_glow * tm.x - tail_only * tm.y); }
	if (head_glow > 0.0 && id == head_cls) {
		float d = length(vec3(abs(mp.x), mp.y, mp.z) - head_ps.xyz);
		float k = 1.0 - smoothstep(head_ps.w * 0.6, head_ps.w, d);
		e += head_rgb * head_glow * k * (0.6 + 0.4 * dot(col, vec3(0.3, 0.59, 0.11)));
	}
	return e;
}
"""

## The traffic cars' lamp glow instead of LAMP_GLSL (use_lamp_map; traffic_lights.gd): the lamps are texel rects
## (data/lights/cars.json "traffic"), their states per car as instance uniforms, since every car of a model shares
## the materials. lamp_e: x head lenses, y tail + brake lamps, z / w the left / right indicators (front and rear;
## mp.x > 0 = left); lamp_b: the third brake light. A rect smaller than a pixel (from about 60 m on) is widened to one
## pixel: the lamp stays lit at full strength instead of flickering with the pixels that hit or miss it; nearer than
## that nothing changes. Inwards from the outermost lamps (lamp_lo, lamp_hi: the body often ends there, above them the
## texture goes on to the window) and a little wider than a pixel (the body ends up to 2 texels before the texture);
## only on faces looking ahead or back: the hood and boot lid share the texture, and seen edge-on a pixel there spans
## all of it. Widened lamps can overlap: the brighter one per colour channel, not the sum (red + amber = yellow).
const LAMP_RECTS := 8          # array size in LAMP_MAP_GLSL: rects per texture (the models have up to 6)
const LAMP_MAP_GLSL := """
uniform int lamp_n = 0;
uniform vec4 lamp_r[8];        // x0, y0, x1, y1 in texels (x1, y1 exclusive)
uniform int lamp_c[8];         // 0 head, 1 tail / brake, 2 indicator, 3 third brake light
uniform vec2 lamp_size = vec2(1.0);     // the texture's size, texels
uniform vec2 lamp_lo = vec2(0.0);       // the widened rects stay within: the lamps' extent, down to the texture's end
uniform vec2 lamp_hi = vec2(1.0);
uniform vec3 tail_rgb = vec3(0.96, 0.007, 0.007);
uniform vec3 head_rgb = vec3(1.0, 0.9, 0.7);
uniform vec3 ind_rgb = vec3(1.0, 0.25, 0.0);
instance uniform vec4 lamp_e = vec4(0.0);
instance uniform float lamp_b = 0.0;
bool lamps_on() { return lamp_e.x + lamp_e.y + lamp_e.z + lamp_e.w + lamp_b > 0.0; }
vec3 lamp_glow(vec3 col, int id, vec3 mp, vec2 uv) {
	vec4 m = vec4(0.0);
	vec2 p = uv * lamp_size;
	vec3 n = cross(dFdx(mp), dFdy(mp));         // the face's normal (model frame)
	vec2 px = abs(n.z) > 0.4 * length(n) ? min(fwidth(p) * vec2(1.15, 1.0), lamp_hi - lamp_lo) : vec2(0.0);   // a pixel's size, texels
	for (int i = 0; i < lamp_n; i++) {
		vec4 r = lamp_r[i];
		vec2 h = max(r.zw - r.xy, px) * 0.5;
		vec2 d = p - clamp((r.xy + r.zw) * 0.5, lamp_lo + h, lamp_hi - h);
		if (d.x >= -h.x && d.x < h.x && d.y >= -h.y && d.y < h.y) m[lamp_c[i]] = 1.0;
	}
	float k = 0.6 + 0.4 * dot(col, vec3(0.3, 0.59, 0.11));
	return max(k * max(head_rgb * lamp_e.x * m.r, ind_rgb * (mp.x > 0.0 ? lamp_e.z : lamp_e.w) * m.b),
			tail_rgb * max(lamp_e.y * m.g, lamp_b * m.a));
}
"""

## The body's textures are sampled clamped (repeat_disable), not wrapped: many models put the car's centre line on
## a texture edge (both mirrored halves of the roof / hood map to v = 0 or u = 1, e.g. the F512TR's J001, the
## MRX7's topv), and with wrapping the bilinear / mip filter blended that edge with the opposite one: a line down
## the middle of the car (F512TR: dark and red, depending on the rows). The game's own uvs stay within 0 ... 1
## (exception: two vertices of the non-drivable MF512M / MP911T at u 1.36).
const BODY_SHADER := """
shader_type spatial;
render_mode unshaded, cull_back;
const int N = 24;              // ARCH_SAMPLES
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform int wells = 0;
uniform vec4 well_a[4];             // sign of the side (model x), |x| of the inner end, centre z, half length
uniform float well_top[96];         // the arch's top per wheel at N points along the car (4 × N)
uniform sampler2D mat_tex : filter_nearest, repeat_disable;           // class id × 1/255 per texel (lamp glow)
""" + LAMP_GLSL + """
varying vec3 mpos;
void vertex() {
	mpos = VERTEX;
}
void fragment() {
	for (int i = 0; i < wells; i++) {
		vec4 a = well_a[i];
		float dz = mpos.z - a.z;
		if (mpos.x * a.x > a.y && abs(dz) < a.w) {
			float t = (dz / a.w * 0.5 + 0.5) * float(N - 1);
			int k = clamp(int(t), 0, N - 2);
			if (mpos.y < mix(well_top[i * N + k], well_top[i * N + k + 1], t - float(k))) discard;
		}
	}
	vec4 c = texture(albedo_tex, UV);
	if (c.a < 0.5) discard;
	ALBEDO = c.rgb;
	if (lamps_on()) ALBEDO += lamp_glow(c.rgb, int(texture(mat_tex, UV).r * 255.0 + 0.5), mpos, UV);
}
"""

## The tunnel look of the lit shaders (TUNNEL_LOOK): uniforms and tunnel_refl() / tunnel_ao().
const TUNNEL_GLSL := """
uniform float tunnel = 0.0;     // 1 - daylight (0 outside: nothing of this runs)
uniform float refl_s = 1.0;     // reflection strength
uniform vec3 tun_wall = vec3(0.13);
uniform float tun_shade = 0.3;
// split-sum environment BRDF, analytic (Karis 2014): scale, bias of F0
vec2 tun_brdf(float nv, float rough) {
	vec4 r = rough * vec4(-1.0, -0.0275, -0.572, 0.022) + vec4(1.0, 0.0425, 1.04, -0.04);
	float a004 = min(r.x * r.x, exp2(-9.28 * nv)) * r.x + r.y;
	return vec2(-1.04, 1.04) * a004 + r.zw;
}
// the tunnel's dark walls for a surface: base lobe (f0, rough) + clear coat lobe (coat, coat_rough), world space
vec3 tunnel_refl(vec3 nrm, vec3 view, mat4 inv_view, vec3 f0, float rough, float coat, float coat_rough) {
	vec3 n = normalize((inv_view * vec4(nrm, 0.0)).xyz);
	vec3 v = normalize((inv_view * vec4(view, 0.0)).xyz);
	float nv = clamp(dot(n, v), 0.001, 1.0);
	vec2 ab = tun_brdf(nv, rough);
	vec3 col = (f0 * ab.x + ab.y) * tun_wall;
	if (coat > 0.0) {
		vec2 cb = tun_brdf(nv, coat_rough);
		col += coat * (0.04 * cb.x + cb.y) * tun_wall;
	}
	return col * refl_s * tunnel;
}
float tunnel_ao(vec3 nrm, mat4 inv_view) {
	float ny = normalize((inv_view * vec4(nrm, 0.0)).xyz).y;
	return mix(1.0, 1.0 - tun_shade * (0.5 - 0.5 * ny), tunnel);
}
"""

## The mirrored ground in the shade (GROUND_EDGE), for both lit shaders, after TUNNEL_GLSL (tun_brdf: the environment BRDF
## as in Godot's own specular path).
const GROUND_GLSL := """
uniform float ground_shade = 1.0;   // ground_gain(): what is left of the mirrored ground (1: nothing of this runs)
uniform float ground_edge = 0.05;   // GROUND_EDGE
// the factor on what a surface of this roughness mirrors: ground_shade below the horizon, 1 above it
float ground_part(vec3 nrm, vec3 view, mat4 inv_view, float rough) {
	if (ground_shade >= 1.0) return 1.0;
	float up = reflect(-normalize((inv_view * vec4(view, 0.0)).xyz), normalize((inv_view * vec4(nrm, 0.0)).xyz)).y;
	float a = rough * rough;
	return mix(ground_shade, 1.0, smoothstep(-ground_edge - a, a, up));
}
// the reflectance of Godot's path, f0 x ab.x + min(50 f0, 1) x ab.y, x g: by a smaller F0. Metal: ALBEDO and METALLIC that
// give that F0 and keep the diffuse share A (1 - m) (as sky_swap_metal)
void ground_dim(float g, vec3 nrm, vec3 view, float rough, inout vec3 alb, inout float met, inout float spec) {
	if (g >= 1.0) return;
	float al = dot(alb, vec3(0.2126, 0.7152, 0.0722));
	float d0 = 0.16 * spec * spec;
	float f0 = mix(d0, al, met);
	if (f0 <= 1e-6) return;
	vec2 ab = max(tun_brdf(clamp(dot(nrm, view), 0.001, 1.0), rough), vec2(0.0));
	float to = g * (ab.x * f0 + ab.y * clamp(50.0 * f0, met, 1.0));
	float f = to / (ab.x + 50.0 * ab.y);
	if (f > 0.02) f = (to - ab.y) / ab.x;       // 50 f0 above 1
	d0 *= f / f0;
	spec = sqrt(d0 / 0.16);
	if (met <= 0.0 || al <= 1e-4) return;
	float d = al * (1.0 - met);
	float a = 0.5 * (f + d + sqrt(max((f + d) * (f + d) - 4.0 * d0 * d, 0.0)));
	alb *= a / al;
	met = clamp(1.0 - d / a, 0.0, 1.0);
}
"""

## The light reflections of the lit shaders (LIGHT_MAX, set_lights): uniforms and light_refl(); the arrays are sized
## by LIGHT_MAX (filled in with %, so the text must hold no other %). lr_cl.w is the length of a tube light (0 = sphere; tubes are not drawn as tubes yet: a tube would need
## its axis (another vec4 array) and Karis' representative point on the segment first (the point of the segment
## closest to the reflection ray), then the sphere step around it, with the normalisation alpha / alpha' once per
## widened dimension instead of squared).
const LIGHT_GLSL := """
uniform int lr_n = 0;           // lights in lr_ps / lr_cl (0: nothing of this runs)
uniform vec4 lr_ps[%d];         // LIGHT_MAX: world position, radius
uniform vec4 lr_cl[%d];         // radiance (colour × class radiance × energy share), length (0 = sphere)
uniform float lr_min_a = 0.02;  // LIGHT_MIN_ALPHA
uniform float lr_k = 1.0;       // "Lamp reflections" (LAMP_REFLECT): on its own, not × the reflection strength
// one specular lobe (f0, rough) of all lights: Karis' representative point on the sphere, GGX, energy normalised
vec3 lr_lobe(vec3 p, vec3 n, vec3 v, vec3 r, float nv, vec3 f0, float rough) {
	float a = max(rough * rough, lr_min_a);
	float k = 0.5 * a;
	float gv = nv * (1.0 - k) + k;
	vec3 sum = vec3(0.0);
	for (int i = 0; i < lr_n; i++) {
		vec3 lv = lr_ps[i].xyz - p;
		float rad = lr_ps[i].w;
		float d = max(length(lv), rad + 0.01);
		vec3 c2r = dot(lv, r) * r - lv;
		vec3 q = lv + c2r * clamp(rad / max(length(c2r), 1e-5), 0.0, 1.0);
		vec3 l = normalize(q);
		float nl = dot(n, l);
		if (nl <= 0.0) continue;
		vec3 h = normalize(l + v);
		float nh = clamp(dot(n, h), 0.0, 1.0);
		float vh = clamp(dot(v, h), 0.0, 1.0);
		float a2 = clamp(a + rad / (2.0 * d), 0.0, 1.0);
		float dd = nh * nh * (a * a - 1.0) + 1.0;
		float dn = a * a / (PI * dd * dd) * (a / a2) * (a / a2);
		float vis = 0.25 / ((nl * (1.0 - k) + k) * gv);
		vec3 f = f0 + (1.0 - f0) * pow(1.0 - vh, 5.0);
		float e = PI * rad * rad / (d * d);
		sum += min(f * (dn * vis * nl * e), f) * lr_cl[i].rgb;
	}
	return sum;
}
// the track's lights for a surface: base lobe (f0, rough) + clear coat lobe (coat, coat_rough), world space
vec3 light_refl(vec3 vtx, vec3 nrm, vec3 view, mat4 inv_view, vec3 f0, float rough, float coat, float coat_rough) {
	vec3 p = (inv_view * vec4(vtx, 1.0)).xyz;
	vec3 n = normalize((inv_view * vec4(nrm, 0.0)).xyz);
	vec3 v = normalize((inv_view * vec4(view, 0.0)).xyz);
	float nv = clamp(dot(n, v), 0.001, 1.0);
	vec3 r = reflect(-v, n);
	vec3 col = lr_lobe(p, n, v, r, nv, f0, rough);
	if (coat > 0.0) col += coat * lr_lobe(p, n, v, r, nv, vec3(0.04), coat_rough);
	return col * lr_k;
}
""" % [LIGHT_MAX, LIGHT_MAX]

## The less blue sky of the "Metallic base" cars' reflections (METAL_SKY), for the body shader and the sky dome.
const METAL_SKY_GLSL := """
uniform vec4 metal_sky = vec4(0.9, 0.05, 0.4, 0.3);  // METAL_SKY
uniform float metal_sky_gain = 0.85;                 // METAL_SKY_GAIN
// how much of the sky colour c is replaced (its blue: the clouds and a hazy horizon stay), and by what
float metal_sky_w(vec3 c) { return metal_sky.x * smoothstep(metal_sky.y, metal_sky.z, (c.b - c.r) / max(c.b, 1e-4)); }
vec3 metal_sky_col(vec3 c) { return metal_sky_gain * mix(vec3(dot(c, vec3(0.2126, 0.7152, 0.0722))), c, metal_sky.w); }
"""

## The sky picture sampled in the shader (BODY_LIT_SHADER, TYRE_LIT_SHADER), for the "Coat limit"'s estimate,
## sky_swap and sky_swap_metal.
const COAT_SKY_GLSL := """
uniform vec3 sky_top : source_color = vec3(0.3, 0.45, 0.8);   // zenith colour of the sky
uniform vec3 sky_hor : source_color = vec3(0.7, 0.75, 0.8);   // horizon colour of the sky
uniform float sky_gradient = 0.5;                             // SKY_GRADIENT
uniform sampler2D sky_pic : source_color, filter_linear_mipmap, repeat_enable;   // the horizon picture (main.gd HORIZON_SHADER)
uniform bool sky_has_pic = false;
uniform vec4 sky_map = vec4(2.0, 174.6, 105.0, 130.0);   // widths per turn, rows per tan, horizon row, height
uniform bool sky_mirror = false;
uniform vec2 coat_knee = vec2(0.0);  // COAT_KNEE: level (0 = off), how much sky the car still sees (set_daylight)
uniform vec3 sky_fog = vec3(0.0, 15.0, 0.0);   // the sky's horizon fog: amount, fall (degrees), unused
uniform vec3 sky_fog_col : source_color = vec3(0.7);
// Remastered: the HDRI sky (remastered_material.gd SKY_SHADER) instead of the horizon picture
uniform bool sky_hdri = false;
uniform sampler2D sky_pano : filter_linear, repeat_enable;
uniform vec4 sky_hd = vec4(0.0, 1.0, 0.7, 1.0);   // yaw, exposure, knee, gamma
uniform mat3 sky_grade = mat3(1.0);
uniform vec3 sky_zen = vec3(1.0);                 // zenith, zenith_el
uniform vec2 sky_zen_el = vec2(2.0, 30.0);
uniform vec3 sky_hsun = vec3(0.0, 1.0, 0.0);      // hdri_sun, sun_cap
uniform vec3 sky_scap = vec3(1.0e4, 6.0, 40.0);
uniform float sky_ground = 0.4;                   // SKY_GROUND_EST
uniform float env_soft = 1.5;                     // ENV_SOFT
// the HDRI sky in direction e as SKY_SHADER draws it (grade, exposure, contrast, the HDRI sun's cap, the deeper blue
// towards the zenith, the roll-off), without the drawn sun disc (the sun's highlights are terms of their own)
vec3 hdri_sky(vec3 e) {
	vec2 uv = vec2(atan(e.x, -e.z) / TAU + 0.5 + sky_hd.x, acos(clamp(e.y, -1.0, 1.0)) / PI);
	vec3 c = pow(max(sky_grade * textureLod(sky_pano, uv, 0.0).rgb, vec3(0.0)) * sky_hd.y, vec3(sky_hd.w));
	float el = degrees(asin(clamp(e.y, -1.0, 1.0)));
	float ah = degrees(acos(clamp(dot(e, sky_hsun), -1.0, 1.0)));
	float cap = mix(sky_scap.x, 1.0e4, smoothstep(sky_scap.y, sky_scap.z, ah));
	float lum = dot(c, vec3(0.2126, 0.7152, 0.0722));
	if (lum > cap) c *= (cap + (lum - cap) * 0.15) / lum;
	float blue = smoothstep(0.2, 0.55, (c.b - c.r) / max(c.b, 1e-4));
	c *= mix(vec3(1.0), sky_zen, blue * smoothstep(sky_zen_el.x, sky_zen_el.y, el));
	float m = max(c.r, max(c.g, c.b));
	if (m > sky_hd.z) c *= (sky_hd.z + (1.0 - sky_hd.z) * (1.0 - exp(-(m - sky_hd.z) / (1.0 - sky_hd.z)))) / m;
	return c;
}
// the sky in direction r: the HDRI sky (Remastered; below the horizon its horizon row), the horizon picture
// mapped as main.gd HORIZON_SHADER (above it the top colour), else a gradient horizon colour -> top colour; lod: the
// picture's mip level (0 = sharp)
vec3 coat_sky_lod(vec3 r, float lod) {
	if (sky_hdri) return hdri_sky(normalize(vec3(r.x, max(r.y, 0.0), r.z)));
	if (!sky_has_pic) return mix(sky_hor, sky_top, smoothstep(0.0, sky_gradient, r.y));
	float u = atan(-r.x, r.z) / TAU * sky_map.x;
	if (sky_mirror) {
		float t = fract(u * 0.5) * 2.0;
		u = t < 1.0 ? t : 2.0 - t;
		float half_texel = 0.5 / float(textureSize(sky_pic, 0).x);
		u = clamp(u, half_texel, 1.0 - half_texel);
	}
	float row = sky_map.z - r.y / max(length(r.xz), 1e-5) * sky_map.y;
	if (row <= 0.5) return sky_top;
	float edge = 0.5 * exp2(lod);        // the picture repeats: its top and bottom rows do not mix in the coarse levels
	vec4 c = textureLod(sky_pic, vec2(u, clamp(row, edge - 0.5, sky_map.w - edge) / sky_map.w), lod);
	return mix(sky_top, c.rgb, c.a);
}
// the environment's radiance in direction r as the probe sees its sky: coat_sky_lod plus the sky's horizon fog
// (main.gd HORIZON_SHADER, remastered_material.gd SKY_SHADER); below the horizon the picture's bottom rows, with the
// HDRI its horizon × SKY_GROUND_EST (an estimate of the scenery)
vec3 env_est_lod(vec3 r, float lod) {
	vec3 col = coat_sky_lod(r, lod);
	if (sky_hdri && r.y < 0.0) col *= sky_ground;
	if (sky_fog.x > 0.0) {
		float el = degrees(atan(r.y, max(length(r.xz), 1e-5)));
		col = mix(col, sky_fog_col, sky_fog.x * (1.0 - smoothstep(0.0, sky_fog.y, el)));
	}
	return col;
}
vec3 env_est(vec3 r) { return env_est_lod(r, 0.0); }
// the same as a surface of this roughness mirrors it (ENV_SOFT): the mean over a disc of directions around r. Sharp it
// printed the picture's hills and clouds into a paint whose own reflection is soft
vec3 env_est_soft(vec3 r, float rough) {
	float rad = min(env_soft * rough, 1.0);
	if (rad <= 0.0) return env_est(r);
	float lod = sky_hdri || !sky_has_pic ? 0.0 : clamp(log2(rad * 0.5 * float(textureSize(sky_pic, 0).x) * sky_map.x / TAU), 0.0, 4.0);
	vec3 t = normalize(cross(r, abs(r.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
	vec3 b = cross(r, t);
	vec3 col = vec3(0.0);
	for (int i = 0; i < 12; i++) {
		float q = rad * sqrt((float(i) + 0.5) / 12.0);
		float w = 2.39996 * float(i);
		col += env_est_lod(normalize(r + q * (cos(w) * t + sin(w) * b)), lod);
	}
	return col / 12.0;
}
"""
## The less blue sky (METAL_SKY) where no probe of the car's own shows it (after METAL_SKY_GLSL and COAT_SKY_GLSL).
const SKY_SWAP_GLSL := """
// inside the other cars' probe (dome_box: its centre, w = 1 while it shows the less blue sky): there every car mirrors that
// probe, whose sky is less blue already and stands behind the real trees and hills. p = the position in the view
uniform vec4 dome_box = vec4(0.0);
uniform vec3 dome_half = vec3(40.0, 20.0, 40.0);     // half of PROBE_SIZE
bool in_dome(vec3 p, mat4 inv_view) {
	return dome_box.w > 0.0 && all(lessThan(abs((inv_view * vec4(p, 1.0)).xyz - dome_box.xyz), dome_half));
}
// METAL_SKY without the probe's own less blue sky (metal_dome, in_dome): for a mirror direction r into the sky the blue part of
// what Godot's path would mirror there (F0 f1, at this roughness) is taken away by a smaller F0 (returned) and drawn from the sky
// itself (add); scenery above the horizon is weaker there
float sky_swap(vec3 r, float f1, float nv, float k, float rough, out vec3 add) {
	vec3 sk = env_est_soft(r, rough);
	float f2 = f1 * (1.0 - k * metal_sky_w(sk) * smoothstep(0.0, 0.25, r.y));
	float sch = pow(1.0 - nv, 5.0);
	add = (mix(f1, min(50.0 * f1, 1.0), sch) - mix(f2, min(50.0 * f2, 1.0), sch)) * metal_sky_col(sk);
	return f2;
}
// the same for a rough metal (rims, chrome). What it mirrors is a wide, pale mean of the sky (with SDFGI its reflection, not
// the sky picture), so the sky here is a mean over the whole turn, and only as much as needed is taken off the F0: the
// channel that has too much sets it, the others are given back as light. ALBEDO and METALLIC that give the smaller F0 and
// keep the diffuse share (A (1 - m) as it was, mix(d0, A, m) = the smaller F0). Not inside the other cars' probe (in_dome).
void sky_swap_metal(vec3 p, vec3 n, vec3 v, mat4 inv_view, float spec, float k, inout vec3 alb, inout float met, inout vec3 emi) {
	const vec3 lw = vec3(0.2126, 0.7152, 0.0722);
	if (in_dome(p, inv_view)) return;
	vec3 r = reflect(-normalize((inv_view * vec4(v, 0.0)).xyz), normalize((inv_view * vec4(n, 0.0)).xyz));
	float d0 = 0.16 * spec * spec;
	vec3 f0 = mix(vec3(d0), alb, met);
	float al = dot(alb, lw);
	if (met <= 0.0 || al <= 1e-4) return;
	vec3 sk = vec3(1e-3);
	for (int i = 0; i < 8; i++) {
		float az = TAU * float(i) / 8.0;
		sk += env_est(vec3(sin(az), (i & 1) == 0 ? 0.25 : 0.8, cos(az))) / 8.0;     // 14 and 39 degrees up
	}
	vec3 to = mix(sk, metal_sky_col(sk), k * metal_sky_w(sk) * smoothstep(0.0, 0.25, r.y));
	vec3 q = to / sk;
	float keep = min(min(q.r, q.g), min(q.b, 1.0));
	emi += f0 * (to - keep * sk);
	float d = al * (1.0 - met);
	float g = keep * dot(f0, lw) + d;
	float a = 0.5 * (g + sqrt(max(g * g - 4.0 * d0 * d, 0.0)));
	alb *= a / al;
	met = clamp(1.0 - d / a, 0.0, 1.0);
}
"""

## The metallic base coat's part of the body shader (METAL_*): metal_l goes from fragment() to light() (CAR_LIGHT_GLSL).
const METAL_GLSL := """
#define METAL_BASE
uniform float metal_base = 0.0;                      // "Metallic base" of this car (0: nothing of this runs)
uniform vec3 metal_mix = vec3(0.3, 0.6, 0.35);      // METAL_DIFFUSE, METAL_ROUGHNESS, METAL_FLOP
uniform vec4 metal_flake = vec4(0.003, 0.03, 0.15, 0.6);   // METAL_FLAKE, METAL_FLAKE_RANGE, METAL_FLAKE_WHITE
uniform vec3 metal_amb = vec3(0.4);                  // the scene's ambient (linear)
uniform vec3 metal_top = vec3(1.0);                  // the surroundings the lobe sees, relative to the ambient (metal_env)
uniform vec3 metal_hor = vec3(1.0);
uniform vec3 metal_gnd = vec3(1.0);
""" + METAL_SKY_GLSL + """
uniform float metal_lamp = 1.38;                     // METAL_LAMP
varying vec3 metal_l;                                // the lobe's colour / ALBEDO (0 = no layer)
varying vec3 metal_d;                                // the diffuse colour / ALBEDO (< 1 only in tunnels)
// the flakes' lobe of one light: GGX (METAL_ROUGHNESS) with Smith-Schlick, x N.L, no Fresnel (metal under a coat)
float metal_lobe(vec3 n, vec3 v, vec3 l) {
	float nl = dot(n, l);
	if (nl <= 0.0) return 0.0;
	float nv = clamp(dot(n, v), 0.001, 1.0);
	float a = metal_mix.y * metal_mix.y;
	float k = 0.5 * a;
	float nh = clamp(dot(n, normalize(l + v)), 0.0, 1.0);
	float dd = nh * nh * (a * a - 1.0) + 1.0;
	return nl * a * a / (PI * dd * dd) * 0.25 / ((nl * (1.0 - k) + k) * (nv * (1.0 - k) + k));
}
uniform float metal_dome = 0.0;                      // 1: this car's probe shows the less blue sky by itself (sky_dome)
// what the lobe sees of the surroundings around direction r (its width is in the soft steps): ground, horizon, sky
vec3 metal_env(vec3 r) {
	vec3 e = mix(metal_gnd, metal_hor, smoothstep(-0.45, 0.2, r.y));
	return mix(e, metal_top, smoothstep(0.1, 0.9, r.y));
}
"""

## The metallic flakes (FLAKES_DEFAULT). flake_glints: the sparkle of the flakes at the point p of the model (metres), n =
## its normal and h = the half vector of sun and eye, both in the model's axes; px = the pixel's footprint on the model.
const FLAKE_GLSL := """
uniform vec3 flake = vec3(0.0, 0.6, 0.35);                   // "Metallic flakes", FLAKE_GAIN, FLAKE_SIZE
uniform vec4 flake_grid = vec4(0.0011, 2.5, 0.13, 0.1);     // FLAKE_CELL, FLAKE_PIXELS, FLAKE_TILT, FLAKE_LOBE
uniform vec2 flake_spark = vec2(2.5, 0.35);                  // FLAKE_SPARK
uniform vec3 flake_far = vec3(0.7, 0.005, 0.012);            // FLAKE_FADE, FLAKE_FAR
uniform float flake_on = 1.0;                                // 0: a solid paint, no flakes
uvec3 pcg3d(uvec3 v) {                                       // Jarzynski & Olano 2020
	v = v * 1664525u + 1013904223u;
	v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
	v ^= v >> uvec3(16u);
	v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
	return v;
}
// one grid of cells s wide: q = the place in the projection plane, slope = the surface's rise over it (so the flakes are round
// on the surface, not in the plane), h, n = as flake_glints, id = the grid
float flake_layer(vec2 q, vec2 slope, vec3 h, vec3 n, float s, float px, uint id) {
	vec2 c = floor(q / s);
	uvec3 r = pcg3d(uvec3(ivec3(ivec2(c), int(id))));
	vec3 a = vec3(r & uvec3(0xffffu)) / 65535.0;
	vec3 b = vec3(r >> uvec3(16u)) / 65535.0;
	float rad = s * (0.22 + 0.24 * a.z);                     // wholly inside its cell
	vec2 d = q - (c + 0.5) * s - (a.xy * 2.0 - 1.0) * (0.5 * s - rad);
	float dist = sqrt(dot(d, d) + dot(d, slope) * dot(d, slope)) / rad;
	if (dist >= 1.0) return 0.0;
	float disc = 1.0 - smoothstep(1.0 - clamp(1.5 * px / rad, 0.05, 1.0), 1.0, dist);
	// the tilt: a Gaussian pair (Box-Muller) in the plane, against the half vector's own tilt from the normal
	float m = flake_grid.z * sqrt(-2.0 * log(max(b.x, 1e-4)));
	vec3 t = normalize(abs(n.y) < 0.9 ? vec3(n.z, 0.0, -n.x) : vec3(0.0, -n.z, n.y));
	vec3 fn = normalize(n + m * (cos(TAU * b.y) * t + sin(TAU * b.y) * cross(n, t)));
	return disc * (0.5 + b.z) * exp((dot(fn, h) - 1.0) * 2.0 / (flake_grid.w * flake_grid.w));
}
float flake_glints(vec3 p, vec3 n, vec3 h, float px) {
	if (px >= flake_far.z) return 0.0;                       // only the sheen is left
	vec3 an = abs(n);
	uint ax = an.x >= an.y && an.x >= an.z ? 0u : (an.y >= an.z ? 1u : 2u);
	vec2 q = ax == 0u ? p.yz : (ax == 1u ? p.zx : p.xy);
	vec3 m = ax == 0u ? n.yzx : (ax == 1u ? n.zxy : n);
	vec2 slope = m.xy / m.z;
	float lv = max(log2(max(px * flake_grid.y / flake_grid.x, 1e-6)), 0.0);
	float l0 = floor(lv);
	float f = lv - l0;
	float s = flake_grid.x * exp2(l0);
	uint id = (uint(l0) * 2u + 1u) * 4u + ax;
	// the second grid is turned and a little coarser, so the two never line up
	vec2 q2 = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * q;
	vec2 sl2 = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * slope;
	float g = 0.0;
	if (f < 1.0) g += (1.0 - f) * (flake_layer(q, slope, h, n, s, px, id) + flake_layer(q2, sl2, h, n, s * 1.3, px, id + 64u));
	if (f > 0.0) g += f * (flake_layer(q, slope, h, n, s * 2.0, px, id + 8u) + flake_layer(q2, sl2, h, n, s * 2.6, px, id + 72u));
	// 0.98: the strength on the finest grid FLAKE_SPARK was tuned with
	return g * 0.98 * pow(flake_far.x, lv) * (1.0 - smoothstep(flake_far.y, flake_far.z, px));
}
"""

## BODY_SHADER lit, per material class (see MAT_PARAMS); the same wells cut-out.
const BODY_LIT_SHADER := """
shader_type spatial;
render_mode cull_back, specular_disabled;
""" + TUNNEL_GLSL + GROUND_GLSL + LIGHT_GLSL + LAMP_GLSL + SUN_SPEC_GLSL + METAL_GLSL + FLAKE_GLSL + CAR_LIGHT_GLSL + """
const int N = 24;              // ARCH_SAMPLES
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D mat_tex : filter_nearest, repeat_disable;           // class id × 1/255 per texel (class_texture)
uniform vec4 cls_a[6];          // roughness, specular, metallic, clearcoat per class
uniform float cls_ccr[6];       // clearcoat roughness
uniform vec4 cls_col[6];        // preview colour
uniform float refl_k = 1.0;    // reflection strength × daylight
uniform bool matview = false;
uniform int wells = 0;
uniform vec4 well_a[4];
uniform float well_top[96];
uniform float refl_p = 1.0;     // reflection strength for Godot's reflection path: × daylight without the probe
uniform float coat_gain = 1.0;  // "Coat reflection": × COAT_F0
""" + COAT_SKY_GLSL + """
// COAT_KNEE: the factor that takes the reflected environment's luminance y through the soft knee (y up to the
// knee k unchanged, above it k + (y - k) / (1 + (y - k) / k), at most 2 k), faded in by the weight w
float knee_scale(float y, float k, float w) {
	if (k <= 0.0 || w <= 0.0 || y <= k) return 1.0;
	float d = y - k;
	return mix(1.0, (k + d / (1.0 + d / k)) / y, w);
}
""" + SKY_SWAP_GLSL + """
uniform vec4 sun_glint = vec4(160.0, 0.022, 0.15, 0.015);   // COAT_SUN_RADIANCE, COAT_SUN_SIZE, COAT_SUN_HALO
uniform vec3 sun_glint_lim = vec3(0.25, 11.0, 30.0);        // COAT_SUN_FRESNEL_MAX, COAT_SUN_GLINT_KNEE
uniform vec3 cls_e[6];          // the art-directed values on Godot's path: roughness, specular, diffuse
uniform vec3 fill_amb = vec3(0.0);                   // CAR_FILL: ambient × car_fill (0 without a sun)
uniform vec3 fill_shape = vec3(0.7, -0.3, 0.4);      // FILL_SHAPE, FILL_SUN
uniform float paint_floor = 0.01;                    // PAINT_FLOOR
varying vec3 mpos;
void vertex() {
	mpos = VERTEX;
}
// the class map around uv (class_texture: one id per texel, finer than the picture where data/materials/fine has it, a
// nearest mip chain): the 2 × 2 class texels around uv at the level of the pixel's footprint (lod) and their
// bilinear weights, so the classes' values blend over a quarter of a picture texel instead of stepping per texel
void cls_fetch(vec2 uv, float lod, out ivec4 ids, out vec4 w) {
	int l = clamp(int(floor(lod)), 0, textureQueryLevels(mat_tex) - 1);
	ivec2 sz = textureSize(mat_tex, l);
	vec2 p = uv * vec2(sz) - 0.5;
	vec2 f = fract(p);
	ivec2 i0 = ivec2(floor(p));
	ivec2 hi = sz - 1;
	ids = ivec4(int(texelFetch(mat_tex, clamp(i0, ivec2(0), hi), l).r * 255.0 + 0.5),
			int(texelFetch(mat_tex, clamp(i0 + ivec2(1, 0), ivec2(0), hi), l).r * 255.0 + 0.5),
			int(texelFetch(mat_tex, clamp(i0 + ivec2(0, 1), ivec2(0), hi), l).r * 255.0 + 0.5),
			int(texelFetch(mat_tex, clamp(i0 + ivec2(1, 1), ivec2(0), hi), l).r * 255.0 + 0.5));
	ids = clamp(ids, ivec4(0), ivec4(5));
	w = vec4((1.0 - f.x) * (1.0 - f.y), f.x * (1.0 - f.y), (1.0 - f.x) * f.y, f.x * f.y);
}
void fragment() {
	// the pixel's footprint on the model, its larger axis (metres; for the flakes; before any branch: derivatives)
	float mpx = max(length(dFdx(mpos)), length(dFdy(mpos)));
	// the class map's level of detail (before any discard: derivatives)
	vec2 msz = vec2(textureSize(mat_tex, 0));
	float mlod = log2(max(max(length(dFdx(UV * msz)), length(dFdy(UV * msz))), 1e-6));
	for (int i = 0; i < wells; i++) {
		vec4 a = well_a[i];
		float dz = mpos.z - a.z;
		if (mpos.x * a.x > a.y && abs(dz) < a.w) {
			float t = (dz / a.w * 0.5 + 0.5) * float(N - 1);
			int k = clamp(int(t), 0, N - 2);
			if (mpos.y < mix(well_top[i * N + k], well_top[i * N + k + 1], t - float(k))) discard;
		}
	}
	vec4 c = texture(albedo_tex, UV);
	if (c.a < 0.5) discard;
	// the classes' values blended over the 2 × 2 class texels (cls_fetch); id = the class of the largest weight
	ivec4 ids; vec4 cw;
	cls_fetch(UV, mlod, ids, cw);
	vec4 a = cw.x * cls_a[ids.x] + cw.y * cls_a[ids.y] + cw.z * cls_a[ids.z] + cw.w * cls_a[ids.w];
	vec3 e = cw.x * cls_e[ids.x] + cw.y * cls_e[ids.y] + cw.z * cls_e[ids.z] + cw.w * cls_e[ids.w];
	float ccr = cw.x * cls_ccr[ids.x] + cw.y * cls_ccr[ids.y] + cw.z * cls_ccr[ids.z] + cw.w * cls_ccr[ids.w];
	vec4 ws = vec4(dot(cw, vec4(equal(ids, ivec4(ids.x)))), dot(cw, vec4(equal(ids, ivec4(ids.y)))),
			dot(cw, vec4(equal(ids, ivec4(ids.z)))), dot(cw, vec4(equal(ids, ivec4(ids.w)))));
	float wmax = max(max(ws.x, ws.y), max(ws.z, ws.w));
	int id = ws.x == wmax ? ids.x : (ws.y == wmax ? ids.y : (ws.z == wmax ? ids.z : ids.w));
	float wp = dot(cw, vec4(equal(ids, ivec4(0))));     // the paint's weight
	float mk = wp * metal_base;                         // the metallic base coat's weight (METAL_*)
	metal_l = vec3(0.0); metal_d = vec3(1.0);
	sun_hl = vec3(0.0);                                 // the sun's highlights, shadowed in light() (CAR_LIGHT_GLSL)
	// roughness not blended but the largest weight's: a mix of smooth paint and rough trim passes through the middle
	// roughnesses, whose broad sun highlight drew a bright line along every border near the glint
	a.x = cls_a[id].x; e.x = cls_e[id].x;
	if (matview) {
		ALBEDO = vec3(0.0); ROUGHNESS = 1.0; SPECULAR = 0.0;
		vec3 pc = cw.x * cls_col[ids.x].rgb + cw.y * cls_col[ids.y].rgb + cw.z * cls_col[ids.z].rgb + cw.w * cls_col[ids.w].rgb;
		EMISSION = pc * (0.35 + 0.65 * dot(c.rgb, vec3(0.3, 0.59, 0.11)));
	} else {
		if (wp > 0.0) {
			// paint value floor (PAINT_FLOOR): dark paints keep their hue instead of turning into silhouettes
			float m = max(c.r, max(c.g, c.b));
			vec3 fl = m > 1e-4 ? c.rgb * (sqrt(m * m + paint_floor * paint_floor) / m) : vec3(paint_floor);
			c.rgb = mix(c.rgb, fl, wp);
		}
		// the class's values on Godot's path (sky / probe, sun): the art-directed ones (cls_e: glass, lamp lenses, chrome);
		// the lamp reflections and the tunnel look keep cls_a
		ALBEDO = c.rgb * e.z;
		ROUGHNESS = e.x;
		SPECULAR = clamp(e.y * refl_p, 0.0, 1.0);
		METALLIC = a.z * clamp(refl_p, 0.0, 1.0);
		EMISSION = vec3(0.0);
		float gp = ground_part(NORMAL, VIEW, INV_VIEW_MATRIX, ROUGHNESS);     // the mirrored ground in the shade (GROUND_EDGE)
		vec3 mc = vec3(0.0);         // the flakes' reflectance (METAL_*)
		if (mk > 0.0) {
			// the diffuse share down to METAL_DIFFUSE, the rest (and the flakes of dark paints) into the lobe
			float m = max(c.r, max(c.g, c.b));
			vec3 fl = mix(c.rgb / max(m, 1e-4), vec3(1.0), metal_flake.w) * metal_flake.x * (1.0 - smoothstep(metal_flake.y, metal_flake.z, m));
			mc = mk * ((1.0 - metal_mix.x) * c.rgb + fl);
			ALBEDO *= 1.0 - mk * (1.0 - metal_mix.x);
		}
		if (lamps_on()) EMISSION = lamp_glow(c.rgb, id, mpos, UV);
		if (a.w > 0.0) {
			// the clear coat (COAT_F0, Schlick) rides on Godot's specular path, so it reflects what that path
			// sees: the "Reflect scenery" probe (scenery and sky) or, without it, the sky's radiance cubemap.
			// Godot's reflectance is f0 + (f90 - f0) × (Fresnel part of the environment BRDF), f90 = clamp(50 f0)
			float f0c = 0.04 * coat_gain * a.w * refl_p;
			vec3 cw_n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
			vec3 cw_v = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
			vec3 cw_r = reflect(-cw_v, cw_n);
			// soft knee on the reflected environment (COAT_KNEE): Godot's path reflects the probe, which we cannot
			// read here, so its radiance is estimated from the sky picture in the reflection direction and the
			// coat's F0 scaled by knee(y) / y (bright skies and scenery compressed, dark ones unchanged; y in the shade as
			// dark as ground_dim makes it)
			float ks = knee_scale(dot(env_est_soft(cw_r, ROUGHNESS), vec3(0.2126, 0.7152, 0.0722)) * gp, coat_knee.x, coat_knee.y);
			SPECULAR = clamp(sqrt(f0c * ks / 0.16), 0.0, 1.0);
			float nv = clamp(dot(cw_n, cw_v), 0.0, 1.0);
			float fr = f0c + (min(50.0 * f0c, 1.0) - f0c) * pow(1.0 - nv, 5.0);
			ALBEDO *= 1.0 - fr;      // what the coat reflects does not reach the base coat
			if (mk > 0.0) {
				mc *= 1.0 - fr;
				if (metal_dome < 1.0 && !in_dome(VERTEX, INV_VIEW_MATRIX)) {
					vec3 add;
					SPECULAR = clamp(sqrt(sky_swap(cw_r, f0c * ks, nv, mk * (1.0 - metal_dome) * (1.0 - tunnel), ROUGHNESS, add) / 0.16), 0.0, 1.0);
					EMISSION += add;
				}
			}
			// the sun's specular of this smooth layer (Godot's own is off: specular_disabled; SUN_SPEC_GLSL), only
			// with a "Paint roughness" above the highlights' floor: at the floor (0) the sun's image
			// in the coat is the glint below (core + halo), and the floor's GGX lobe would be a second, wider one
			if (refl_k > 0.0 && ROUGHNESS * ROUGHNESS > sun_min_a) sun_hl += refl_k * sun_specular(NORMAL, VIEW, INV_VIEW_MATRIX, vec3(f0c * ks), ROUGHNESS);
			// sun glint (COAT_SUN_RADIANCE): the sun's image in the same coat, Schlick F0 0.04 at v·h; fades out
			// in tunnels (refl_k)
			float coat = a.w * refl_k;
			float nl = dot(cw_n, sun_dir);
			if (nl > 0.0 && coat > 0.0) {
				float th = acos(clamp(dot(cw_r, sun_dir), -1.0, 1.0));
				// two lobes: a small hot core (the sun's disc) and a faint wide halo (COAT_SUN_HALO), both wider and
				// dimmer with "Paint roughness"
				float sz = sun_glint.y + a.x * a.x;
				float szh = sun_glint.z + a.x * a.x;
				float lobe = exp(-th * th / (sz * sz)) * (sun_glint.y / sz) * (sun_glint.y / sz)
						+ sun_glint.w * exp(-th * th / (szh * szh)) * (sun_glint.z / szh) * (sun_glint.z / szh);
				vec3 hv = normalize(sun_dir + cw_v);
				float fs = min(0.04 + 0.96 * pow(1.0 - clamp(dot(sun_dir, hv), 0.0, 1.0), 5.0), sun_glint_lim.x);
				float sf = smoothstep(0.0, 0.15, nl);
				// the sun disc's brightness (not the low-sun floor's energy boost), then the knee (COAT_SUN_GLINT_KNEE)
				float g = sun_knee_at(sun_glint.x * fs * lobe * sf * sun_bright(), sun_glint_lim.y, sun_glint_lim.z);
				sun_hl += coat * sun_spec.w * g * sun_hue();
				float fk = flake.x * flake_on;
				if (fk > 0.0) {
					// metallic flakes (FLAKES_DEFAULT), in the base coat under the clear coat: glitter around the sun's
					// reflection, and the sheen in the paint's colour (the metallic base coat has its own lobe for it)
					vec3 fc = exp(-th * th / (flake.z * flake.z)) * c.rgb * (1.0 - mk) * flake.y;
					// beyond 3.5 × the tilt (0.2 % of the flakes) nothing shines any more
					float ft = length(hv - cw_n) / (3.5 * flake_grid.z);
					if (ft < 1.0) {
						float m = max(max(c.r, max(c.g, c.b)), 1e-3);
						// into the model's axes: the flakes are fixed to the body
						mat3 mw = mat3(MODEL_MATRIX);
						float g = flake_glints(mpos, normalize(cw_n * mw), normalize(hv * mw), mpx);
						fc += g * smoothstep(1.0, 0.8, ft) * flake_spark.x * pow(m, flake_spark.y) * mix(c.rgb / m, vec3(1.0), 0.3);
					}
					sun_hl += coat * fk * fc * sf * (1.0 - fr) * sun_col;
				}
			}
		}
		float wgl = dot(cw, vec4(equal(ids, ivec4(1)))) + dot(cw, vec4(equal(ids, ivec4(5))));   // glass and lenses
		if (a.w <= 0.0 && wgl > 0.0 && metal_base > 0.0 && metal_dome < 1.0 && !in_dome(VERTEX, INV_VIEW_MATRIX)) {
			// glass and lamp lenses without a probe of the car's own: the less blue sky (METAL_SKY)
			vec3 gw_n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
			vec3 gw_v = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
			vec3 add;
			SPECULAR = clamp(sqrt(sky_swap(reflect(-gw_v, gw_n), 0.16 * SPECULAR * SPECULAR, clamp(dot(gw_n, gw_v), 0.0, 1.0),
					metal_base * (1.0 - metal_dome) * (1.0 - tunnel), ROUGHNESS, add) / 0.16), 0.0, 1.0);
			EMISSION += add;
		}
		// car fill light (CAR_FILL): the ambient once more on side and down-facing faces turned from the sun; not in tunnels
		vec3 fn_w = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
		float fw = smoothstep(fill_shape.x, fill_shape.y, fn_w.y) * (1.0 - smoothstep(0.0, fill_shape.z, dot(fn_w, sun_dir)));
		fw *= 1.0 - tunnel;
		EMISSION += ALBEDO * (1.0 - METALLIC) * fill_amb * fw;
		if (mk > 0.0) {
			// the metallic base coat's surroundings, darker at steep angles. Outside: the ambient (and the fill light) the
			// paint gets, spread by direction (metal_env: 1 on average) around the lobe's main direction
			vec3 mv = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
			float ma = metal_mix.y * metal_mix.y;
			vec3 md = normalize(mix(fn_w, reflect(-mv, fn_w), (1.0 - ma) * (sqrt(1.0 - ma) + ma)));
			float mf = 1.0 - metal_mix.z * pow(1.0 - clamp(dot(fn_w, mv), 0.0, 1.0), 3.0);
			EMISSION += mc * (metal_amb * (1.0 - tunnel) + fill_amb * fw) * metal_env(md) * mf;
			// in a tunnel: the ambient Godot has there (SDFGI or the dimmed flat one), from no direction. It gets it as ALBEDO;
			// light() takes that out again (metal_d)
			vec3 dif = ALBEDO;
			ALBEDO += mc * mf * tunnel;
			metal_l = mc / max(ALBEDO, vec3(1e-5));
			if (tunnel > 0.0) metal_d = dif / max(ALBEDO, vec3(1e-5));
		}
		if (a.w <= 0.0 && refl_k > 0.0) {
			// the sun's specular of the base layer (SUN_SPEC_GLSL; Godot's own is off: specular_disabled), with
			// the values Godot's path has
			vec3 f0 = mix(vec3(0.16 * e.y * e.y), ALBEDO, a.z);
			sun_hl += refl_k * sun_specular(NORMAL, VIEW, INV_VIEW_MATRIX, f0, ROUGHNESS);
		}
		if (tunnel > 0.0) {
			vec3 f0 = mix(vec3(0.16 * a.y * a.y), c.rgb, a.z);
			EMISSION += tunnel_refl(NORMAL, VIEW, INV_VIEW_MATRIX, f0, a.x, a.w, ccr);
			AO = tunnel_ao(NORMAL, INV_VIEW_MATRIX);
		}
		if (lr_n > 0) {
			vec3 f0 = mix(vec3(0.16 * a.y * a.y), c.rgb, a.z);
			EMISSION += light_refl(VERTEX, NORMAL, VIEW, INV_VIEW_MATRIX, f0, a.x, a.w, ccr);
		}
		if (a.z > 0.0 && metal_base > 0.0 && metal_dome < 1.0)
			sky_swap_metal(VERTEX, NORMAL, VIEW, INV_VIEW_MATRIX, SPECULAR, metal_base * (1.0 - metal_dome) * (1.0 - tunnel), ALBEDO, METALLIC, EMISSION);
		ground_dim(gp, NORMAL, VIEW, ROUGHNESS, ALBEDO, METALLIC, SPECULAR);
	}
}
"""

## TYRE_SHADER lit: rubber (tread, sidewall) matt; the rim's light grey texels of the picture a little metallic.
## Art-directed (2026-12-18, the paint review: beige printed discs, pure black tyres merging with the black lower body;
## the lamp and tunnel terms keep the old values): the rim's colour desaturated by RIM_DESAT (a neutral
## metal), RIM_ROUGHNESS / RIM_METALLIC (a sun highlight); tread and sidewall near-black rubber (RUBBER_ALBEDO,
## linear luminance range) with RUBBER_ROUGHNESS / RUBBER_SPECULAR (a faint sheen towards grazing angles) and only
## RUBBER_FILL of the car fill light.
const TYRE_LIT_SHADER := """
shader_type spatial;
render_mode cull_back, specular_disabled;
""" + TUNNEL_GLSL + GROUND_GLSL + LIGHT_GLSL + SUN_SPEC_GLSL + CAR_LIGHT_GLSL + METAL_SKY_GLSL + COAT_SKY_GLSL + SKY_SWAP_GLSL + """
uniform float metal_base = 0.0;                 // "Metallic base" (METAL_SKY: the rims' sky)
uniform float metal_dome = 0.0;                 // 1: this car's probe shows the less blue sky by itself
uniform sampler2D tyre_still : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D tyre_blur : source_color, filter_linear_mipmap_anisotropic;
uniform float blur = 0.0;
uniform vec3 rubber = vec3(0.08);
uniform float inner_dark = 0.45;
uniform float grooves = 60.0;
uniform float refl_k = 1.0;                      // as in BODY_LIT_SHADER
uniform float refl_p = 1.0;
uniform bool matview = false;
uniform vec4 wheel_look = vec4(0.0, 1.0, 0.25, 0.6);   // (unused), RIM_DESAT, RIM_ROUGHNESS, RIM_METALLIC
uniform vec3 rubber_tone = vec3(0.02, 0.035, 0.15);    // RUBBER_ALBEDO (linear luminance range), RUBBER_FILL
// near-black neutral rubber: the colour's luminance clamped to RUBBER_ALBEDO, its shading (grooves, lettering) kept
vec3 rubber_col(vec3 c) {
	float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
	return vec3(clamp(l, rubber_tone.x, rubber_tone.y));
}
uniform vec2 rubber_look = vec2(0.7, 0.35);      // RUBBER_ROUGHNESS, RUBBER_SPECULAR
uniform vec3 fill_amb = vec3(0.0);               // CAR_FILL (BODY_LIT_SHADER)
uniform vec3 fill_shape = vec3(0.7, -0.3, 0.4);
void fragment() {
	// COLOR.r: 0 outer face, 0.5 inner face, 1 tread (UV.x around, UV.y across)
	float rim = 0.0;
	float rim0 = 0.0;                            // the rim's metal before the art-directed look (lamp and tunnel terms)
	vec3 base;                                   // the albedo before the art-directed look (lamp and tunnel terms)
	sun_hl = vec3(0.0);                          // the sun's highlight, shadowed in light() (CAR_LIGHT_GLSL)
	if (COLOR.r > 0.75) {
		float g = smoothstep(0.35, 0.5, abs(fract(UV.x * grooves) - 0.5)) * step(0.12, UV.y) * step(UV.y, 0.88);
		base = rubber * mix(1.0 - 0.35 * g, 0.88, blur);
		// near-black rubber (RUBBER_ALBEDO), the grooves' shading kept
		ALBEDO = rubber_col(rubber) * mix(1.0 - 0.35 * g, 0.88, blur);
	} else {
		vec4 c = mix(texture(tyre_still, UV), texture(tyre_blur, UV), blur);
		vec3 col = mix(rubber, c.rgb, step(0.5, c.a));
		float mx = max(col.r, max(col.g, col.b));
		float sat = mx > 0.0 ? (mx - min(col.r, min(col.g, col.b))) / mx : 0.0;
		rim0 = step(0.5, c.a) * smoothstep(0.3, 0.55, mx) * (1.0 - smoothstep(0.15, 0.35, sat));
		float side = COLOR.r > 0.25 ? inner_dark : 1.0;
		base = col * side;
		// the wheel picture neutral (RIM_DESAT: its beige would tint the metal's reflection), so its tinted texels
		// count as rim metal too; the sidewall near-black rubber (RUBBER_ALBEDO)
		vec3 neutral = mix(col, vec3(dot(col, vec3(0.2126, 0.7152, 0.0722))), wheel_look.y * step(0.5, c.a));
		float nsat = mx > 0.0 ? (max(neutral.r, max(neutral.g, neutral.b)) - min(neutral.r, min(neutral.g, neutral.b))) / mx : 0.0;
		rim = step(0.5, c.a) * smoothstep(0.3, 0.55, mx) * (1.0 - smoothstep(0.15, 0.35, nsat));
		// rubber only where the picture is about as dark as the tyre's own rubber (the sidewall ring); the wheel's
		// darker shading (spoke edges, recesses) keeps its value
		float rl = dot(rubber, vec3(0.2126, 0.7152, 0.0722));
		float wl = step(0.5, c.a) * smoothstep(rl * 1.3, rl * 2.5 + 0.02, dot(col, vec3(0.2126, 0.7152, 0.0722)));
		ALBEDO = mix(rubber_col(neutral), neutral, max(rim, wl)) * side;
		if (COLOR.r <= 0.25 && fill_amb != vec3(0.0)) {
			// the car fill light (CAR_FILL) on the outer face: the rim as on the body, the rubber × RUBBER_FILL
			vec3 tw = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
			float fw = smoothstep(fill_shape.x, fill_shape.y, tw.y) * (1.0 - smoothstep(0.0, fill_shape.z, dot(tw, sun_dir))) * (1.0 - tunnel);
			EMISSION = ALBEDO * mix(rubber_tone.z, 1.0 - wheel_look.w, rim) * fill_amb * fw;
		}
	}
	if (matview) {
		EMISSION = mix(vec3(0.47, 0.235, 0.08), vec3(1.0), rim) * (0.35 + 0.65 * dot(base, vec3(0.3, 0.59, 0.11)));
		ALBEDO = vec3(0.0); ROUGHNESS = 1.0; SPECULAR = 0.0;
	} else {
		float rough0 = mix(0.95, 0.35, rim0);
		float sp = mix(0.2, 0.5, rim0);
		// Godot's path (sky / probe, the sun): rubber with a faint sheen, the rim a polished metal with a highlight
		// (RIM_ROUGHNESS, RIM_METALLIC); the lamp and tunnel terms keep the old values
		float spn = mix(rubber_look.y, 0.5, rim);
		ROUGHNESS = mix(rubber_look.x, wheel_look.z, rim);
		SPECULAR = clamp(spn * refl_p, 0.0, 1.0);
		METALLIC = wheel_look.w * rim * clamp(refl_p, 0.0, 1.0);
		if (tunnel > 0.0) {
			vec3 f0 = mix(vec3(0.16 * sp * sp), base, 0.5 * rim0);
			EMISSION += tunnel_refl(NORMAL, VIEW, INV_VIEW_MATRIX, f0, rough0, 0.0, 0.0);
			AO = tunnel_ao(NORMAL, INV_VIEW_MATRIX);
		}
		if (lr_n > 0) {
			vec3 f0 = mix(vec3(0.16 * sp * sp), base, 0.5 * rim0);
			EMISSION += light_refl(VERTEX, NORMAL, VIEW, INV_VIEW_MATRIX, f0, rough0, 0.0, 0.0);
		}
		if (refl_k > 0.0) {
			// the sun's specular (SUN_SPEC_GLSL; Godot's own is off: specular_disabled), with the values Godot's
			// path has
			vec3 f0 = mix(vec3(0.16 * spn * spn), ALBEDO, wheel_look.w * rim);
			sun_hl += refl_k * sun_specular(NORMAL, VIEW, INV_VIEW_MATRIX, f0, ROUGHNESS);
		}
		if (rim > 0.0 && metal_base > 0.0 && metal_dome < 1.0)
			sky_swap_metal(VERTEX, NORMAL, VIEW, INV_VIEW_MATRIX, SPECULAR, metal_base * (1.0 - metal_dome) * (1.0 - tunnel), ALBEDO, METALLIC, EMISSION);
		ground_dim(ground_part(NORMAL, VIEW, INV_VIEW_MATRIX, ROUGHNESS), NORMAL, VIEW, ROUGHNESS, ALBEDO, METALLIC, SPECULAR);
	}
}
"""

var car_name := ""
var unit := 1.0 / 128.0
var bbox_size := Vector3.ZERO           # the game's model box in metres (x width, y height, z length)
var wheels := {}                        # "fl" -> {pivot, spin, front, angle, mat, centre, radius, width}
var tail := []                          # [material, off texture, on texture] of textures with index 254
var tail_pedal := 10                    # brake lights on while the brake pedal +0x3b9 > this (0x66921)
var brake_lit := false
var lamp_pos := {}                      # "front" / "tail": left lamp of a GLB model (CarGlb), instead of data/lights/cars.json
var traffic_lamps := {}                 # a traffic car's GLB model (TrafficGlb): its lamps' places, as data/lights/cars.json "traffic"
var tail_on := Color(0.98, 0.08, 0.08)  # the lit tail colour (the EXE's table, sRGB)
var body_box := AABB()                  # the high model's body (no wheels) in the model frame, m: front end = end.z
var smok := Vector3.ZERO                # CFM effect point "smok" (crash smoke, EXE +0x616) in the model frame, m
var has_smok := false                   # the model has it (traffic models do not; SmokeSource then uses a fallback)
var glow := Vector2.ZERO                # lamp glow: x the head lamps' lenses, y the tail mask (set_glow)
var tail_only := 0.0                    # the tail lights' part of glow.y: not on the brake-only texels (set_glow)
var lamp_ps := Vector4.ZERO             # the left head lamp (model frame) and the lens radius (set_lamps)
var lamp_cls := 5                       # the lens texels' class (MAT_CLASSES index)
var high: Node3D                        # the high-poly model (ORIP +0x52e)
var sprung: Node3D                      # body_mesh + wells_mesh of the high-poly model (suspension, see SPRING_HZ)
var sprung_pivot := Vector3.ZERO        # the sprung part's rotation centre (model frame)
var travel := []                        # per wheel [tyre top point (model frame), max compression m, max extension m, front]
var spring := [Vector2.ZERO, Vector2.ZERO]    # [angle, angular speed] per axis: x pitch, y roll (radians, as drawn)
var heave := Vector2.ZERO               # x: h (m, + = body up relative to the wheels), y: its speed (see HEAVE_HZ)
var clear_prev := 0.0                   # the clearance of the previous frame
var fall_rate := 0.0                    # the fastest descent relative to the road since the apex (in the air), m/s
var air_pitch := NAN                    # car.pitch while in the air for more than 0 ticks (landing pitch kick)
var wheel_drop := 0.0                   # as drawn: the wheels below their rest position (m)
var land_speed := 0.0                   # the descent speed of the last landing (m/s; verify/suspension.gd)
var mat_map := {}                       # texture key -> entry of data/materials/<CAR>.json ({} = no map: all paint)
var mat_source := ""                    # the map's 'source' ("" = no map)
var mat_solid := false                  # the map's "paint": "solid": no metallic flakes (is_solid)
var mat_fine := {}                      # material-map key -> the scale of its class texture (1 = the picture's, FINE_DIR)
var mat_keys := {}                      # material-map key -> its body ShaderMaterials (tools/material_editor.gd: live update)
var look := []                          # [ShaderMaterial, lit shader, unlit shader] of every body and tyre material
var daylight := 1.0                     # 0 in tunnels (set_daylight)
var sky_seen := 1.0                     # 0 deep in long tunnels (set_daylight)
var lr_n := 0                           # reflected track lights (set_lights); 0 = none
var head_car_set := -1.0                # CarLights.car_head as set on the materials (CarLights.step re-sets it on a change)
var lr_ps := PackedVector4Array()       # their position (world) and radius, LIGHT_MAX entries
var lr_cl := PackedVector4Array()       # their radiance and length
var sun_share := 1.0                    # how much sun the car's surroundings get (CarShade.step)
var shade_at := Vector3.INF             # where that was (CarShade), INF = no value yet
var shade_set := 1.0                    # shade_gain() as on the materials
var ground_set := 1.0                   # ground_gain() as on the materials
var dome_set := Vector4.ZERO            # dome_at as on this car's materials (opponents)
var probe: ReflectionProbe              # "Reflect scenery", null while off
var own_probe := true                   # false: drop_probe (opponents)
var reflections: CarReflections         # the other cars in that probe, and the probe of the other cars; exists with `probe`
var sky_dome: MeshInstance3D            # the probe's less blue sky (METAL_SKY_LAYER), null without "Metallic base"
var probe_wait := 0.0                   # s until the probe's next render (PROBE_HZ)

## The model of `car` or null if it has not been exported.
static func create(car: String) -> CarMesh:
	var js := _load_json(car)
	if js.is_empty(): return null
	var m := CarMesh.new()
	m.name = "car_mesh"
	m._build(js, "%s/%s" % [MODEL_DIR, car])
	CarGlb.apply(m)          # its meshes replaced by an own model's, if one is installed
	m._set_mirror()
	return m

## The game's model box of `car` in metres (x width, y height, z length; EXE 0x65160 -> +0x64e, +0x652,
## +0x64a), Vector3.ZERO if the model has not been exported.
static func box_size(car: String) -> Vector3:
	var js := _load_json(car)
	if js.is_empty(): return Vector3.ZERO
	var sz: Array = js.models.high.get("bbox", {}).get("size_m", [0, 0, 0])
	return Vector3(sz[0], sz[1], sz[2])

static func _load_json(car: String) -> Dictionary:
	var path := "%s/%s/%s.json" % [MODEL_DIR, car, car]
	if not FileAccess.file_exists(path): return {}
	var js: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(js) != TYPE_DICTIONARY or not (js as Dictionary).get("models", {}).has("high"): return {}
	return js

func _build(js: Dictionary, dir: String) -> void:
	car_name = js.get("car", "")
	unit = float(js.get("scale", unit))
	var pal: Dictionary = js.get("palette", {})
	tail_pedal = int(pal.get("brake_pedal_above", tail_pedal))
	var off := _rgb(pal.get("tail_off_rgb", [61, 12, 12])); var on := _rgb(pal.get("tail_on_rgb", [251, 20, 20]))
	tail_on = on
	var mdl: Dictionary = js.models.high
	var sz: Array = mdl.get("bbox", {}).get("size_m", [0, 0, 0])
	bbox_size = Vector3(sz[0], sz[1], sz[2])
	var fxp: Dictionary = mdl.get("fx_points", {})
	if fxp.has("smok"): smok = _mv(fxp.smok.pos); has_smok = true
	var mm := load_material_map(car_name)
	mat_map = mm.get("textures", {}); mat_source = str(mm.get("source", "")); mat_solid = is_solid(mm, car_name)
	_fine_map = load_fine_map(car_name).get("textures", {})
	high = Node3D.new(); high.name = "high"; add_child(high)
	_build_model(mdl, dir, off, on, high)
	apply_look()

## One ORIP into `root`; the wheel parts become pivot / spin nodes.
func _build_model(mdl: Dictionary, dir: String, off: Color, on: Color, root: Node3D) -> void:
	# textures
	var texs := {}      # shape name -> {tex, alpha, on, key (the PNG's name: the material map's key), size, mask}
	var files: Dictionary = mdl.get("texture_files", {})
	for n in files:
		var f: Dictionary = files[n]
		var img := Image.load_from_file(ProjectSettings.globalize_path(dir + "/" + str(f.file)))
		if img == null or img.is_empty(): continue
		var on_img: Image = null
		var mask_tex: Texture2D = null
		if f.get("tail_mask") != null:
			var mask := Image.load_from_file(ProjectSettings.globalize_path(dir + "/" + str(f.tail_mask)))
			if mask != null and not mask.is_empty():
				on_img = img.duplicate() as Image
				for y in img.get_height():
					for x in img.get_width():
						if mask.get_pixel(x, y).r > 0.5: on_img.set_pixel(x, y, Color(on, 1.0))
				on_img.generate_mipmaps()
				mask_tex = ImageTexture.create_from_image(brake_mask(mask, str(f.file).get_basename(),
						CarLights.data().get(car_name, {}).get("brake_only", [])))
		img.generate_mipmaps()
		texs[n] = {"tex": ImageTexture.create_from_image(img), "alpha": bool(f.get("transparent", false)),
				"on": ImageTexture.create_from_image(on_img) if on_img else null,
				"key": str(f.file).get_basename(), "size": Vector2i(img.get_width(), img.get_height()), "mask": mask_tex}
	var tyres: Dictionary = mdl.get("tyre_textures", {})
	# the traffic models: wheels cut out of their side picture (traffic_wheels.gd); {} for every other car
	var tw := TrafficWheels.prepare(mdl, car_name, dir)
	if not tw.is_empty():
		texs["@still"] = {"tex": tw.still}; texs["@blur"] = {"tex": tw.blur}
		tyres = {"tire1": "@still", "tire4": "@blur"}
		texs["side"].tex = tw.side
	# body triangles in metres (Reloaded frame) for the arch rays; the tyre quads' corners and uvs per wheel
	var tris := PackedVector3Array()
	var quads: Dictionary = tw.get("quads", {})     # wheel key -> [positions, uvs] of the tyre quad
	for s: Dictionary in mdl.submeshes:
		var part: String = s.part
		if part.begins_with("wheel_"):
			if str(s.texture).begins_with("@") and not quads.has(part.substr(6)): quads[part.substr(6)] = [s.positions, s.uvs]
			continue
		if s.texture == null or str(s.texture) == "shad": continue
		if not tw.is_empty() and str(s.texture) in TrafficWheels.UNDER: continue
		for i in s.triangles: tris.append(_mv(s.positions[int(i)]))
	# wheels: pivot (steering, at the kingpin) -> spin (roll) -> the 3D tyre; arch and well per wheel
	var wheel_info: Dictionary = mdl.get("wheels", {})
	var well_a: Array[Vector4] = []
	var well_top := PackedFloat32Array()
	var liner := PackedVector3Array()
	var widths: Array = TYRE_WIDTH.get(car_name, [TYRE_WIDTH_DEFAULT, TYRE_WIDTH_DEFAULT])
	if not tw.is_empty(): widths = [tw.width, tw.width]
	for k in wheel_info:
		var wi: Dictionary = wheel_info[k]
		var front: bool = k.begins_with("f")
		var centre := _mv(wi.centre)
		var sx := signf(centre.x) if centre.x != 0.0 else 1.0
		var x_side := absf(centre.x)      # the tyre quad's x: the body side (the well's outer end)
		centre.x -= sx * float(TYRE_INSET.get(car_name, [0.0, 0.0])[0 if front else 1])
		var r := float(wi.get("roll_radius", wi.get("radius", 40.0))) * unit
		var w := float(widths[0] if front else widths[1])
		var piv_in := STEER_PIVOT * w if front else 0.0
		var pivot := Node3D.new(); pivot.name = "wheel_" + k
		pivot.position = centre - Vector3(sx * piv_in, 0, 0); root.add_child(pivot)
		var spin := Node3D.new(); spin.name = "spin"; pivot.add_child(spin)
		var sm := ShaderMaterial.new()
		sm.shader = _shader(TYRE_SHADER if tw.is_empty() else TrafficWheels.shader_code(TYRE_SHADER))
		look.append([sm, _shader(TYRE_LIT_SHADER if tw.is_empty() else TrafficWheels.shader_code(TYRE_LIT_SHADER)), sm.shader])
		var still: Variant = texs.get(str(tyres.get("tire1", "")), {}).get("tex")
		var blur: Variant = texs.get(str(tyres.get("tire4", "")), {}).get("tex")
		if still: sm.set_shader_parameter("tyre_still", still)
		sm.set_shader_parameter("tyre_blur", blur if blur else still)
		sm.set_shader_parameter("rubber", tw.rubber if not tw.is_empty() else _rubber(still))
		sm.set_shader_parameter("inner_dark", TYRE_INNER_DARK)
		sm.set_shader_parameter("grooves", float(TYRE_GROOVES))
		var q: Array = quads.get(k, [])
		var mi := MeshInstance3D.new(); mi.name = "tyre_mesh"
		mi.mesh = _tyre_mesh(q, centre, sx, piv_in, w, r); mi.material_override = sm; mi.layers = CAR_LAYER
		spin.add_child(mi)
		wheels[k] = {"pivot": pivot, "spin": spin, "front": front, "angle": 0.0, "mat": sm, "centre": centre,
				"radius": r, "width": w}
		# suspension travel: the gap between the tyre and the body surface above it (rays across the tyre's width,
		# over the middle 80 % of its length), 0 where the tyre already reaches through
		var gap := INF
		for i in 9:
			var dz := r * 0.8 * (-1.0 + 2.0 * i / 8.0)
			for j in 5:
				var x := sx * (absf(centre.x) - w * j / 4.0)
				var hit := _ray(tris, x, centre.z + dz, centre.y, true, 0.0)
				if hit < INF: gap = minf(gap, hit - (centre.y + sqrt(r * r - dz * dz)))
		gap = maxf(gap, 0.0) if gap < INF else 0.0
		travel.append([centre + Vector3(0, r, 0), gap + RIDE_LIFT, EXTEND_MAX, front])
		# the well: from the body side inboard as deep as the steered tyre reaches
		var th := deg_to_rad(STEER_MAX_DEG) if front else 0.0
		var depth := maxf(w, piv_in + (w - piv_in) * cos(th) + r * sin(th)) + WELL_CLEARANCE
		var x_out := x_side + float(wi.get("body_gap", 0.0)) * unit + 0.005
		var x_in := absf(centre.x) - depth
		var arch := r + ARCH_MARGIN
		var tops := PackedFloat32Array()
		for i in ARCH_SAMPLES:
			var dz := arch * (-1.0 + 2.0 * i / (ARCH_SAMPLES - 1))
			var z := centre.z + dz
			var top := centre.y + sqrt(maxf(arch * arch - dz * dz, 0.0))
			for j in WELL_RAYS_X:
				var x := sx * lerpf(x_in, x_out, float(j) / (WELL_RAYS_X - 1))
				var hit := _ray(tris, x, z, centre.y, true)
				if hit < INF: top = minf(top, hit - FENDER_MARGIN)
			tops.append(top)
		# the bottom of the well's front and rear wall: the body's underside there (the lowest downward ray hit
		# across the tube), the axle height where the body has none
		var y_bot := Vector2(centre.y, centre.y)
		for e in 2:
			var z := centre.z + (arch if e == 1 else -arch) * 0.98
			for j in WELL_RAYS_X:
				var x := sx * lerpf(x_in, x_out, float(j) / (WELL_RAYS_X - 1))
				var hit := _ray(tris, x, z, centre.y, false)
				if hit > -INF: y_bot[e] = minf(y_bot[e], hit)
		well_a.append(Vector4(sx, x_in, centre.z, arch))
		well_top.append_array(tops)
		liner.append_array(_liner(tris, sx, x_in, x_out, centre.z, arch, y_bot, tops))
	# the same travel on both sides of an axle (the models are not quite symmetrical): the smaller one
	for t: Array in travel:
		for o: Array in travel:
			if o[3] == t[3]: t[1] = minf(t[1], o[1])
	# the sprung part: body and well liners, about the wheel centres' mean height halfway between the axles
	var body_root := root
	if not wheels.is_empty():
		var lo := Vector3(INF, INF, INF); var hi := -lo
		for k in wheels:
			var c: Vector3 = wheels[k].centre
			lo = lo.min(c); hi = hi.max(c)
		sprung_pivot = Vector3(0, (lo.y + hi.y) * 0.5, (lo.z + hi.z) * 0.5)
		sprung = Node3D.new(); sprung.name = "sprung"; root.add_child(sprung)
		sprung.position.y = RIDE_LIFT if tw.is_empty() else 0.0      # (traffic: no suspension, the lamps stay in place)
		body_root = sprung
	while well_a.size() < 4: well_a.append(Vector4(1, 1e6, 0, 0))
	well_top.resize(ARCH_SAMPLES * 4)
	if liner.size() > 0:
		var lm := StandardMaterial3D.new(); lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		lm.albedo_color = WELL_COLOR
		var arr := []; arr.resize(Mesh.ARRAY_MAX); arr[Mesh.ARRAY_VERTEX] = liner
		var lam := ArrayMesh.new(); lam.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		lam.surface_set_material(0, lm)
		var li := MeshInstance3D.new(); li.mesh = lam; li.name = "wells_mesh"; li.layers = CAR_LAYER; body_root.add_child(li)
	# body: one ArrayMesh, a surface per texture; the tyre quads and the inner discs 'circ' are replaced by the
	# 3D tyres (only where the wheel was built)
	var body := ArrayMesh.new()
	var mats := {}      # texture -> ShaderMaterial (shared by its submeshes)
	var parts := []     # [texture, corner positions (metres, Reloaded frame), corner uvs] per drawn submesh
	for s: Dictionary in mdl.submeshes:
		var part: String = s.part
		var tn: Variant = s.texture
		if tn == null: continue
		if part.begins_with("wheel_") and (wheels.has(part.substr(6)) or str(tn).begins_with("@")): continue
		var t := str(tn)
		if t == "@frntires" or t == "@rertires": continue
		# the 'shad' strips: the game's flat tyres seen end-on (a vertical quad across the car at each axle from axle
		# height to the road, opaque only in its outer quarters = the tyres' width); with 3D tyres they are not
		# drawn (inboard of the wells they hung below the body as dark blocks next to the tyres)
		if t == "shad" and not wheels.is_empty(): continue
		if not tw.is_empty() and t in TrafficWheels.STRIPS: continue
		if not mats.has(t):
			var tex: Texture2D = null
			var size := Vector2i(1, 1)
			if t.begins_with("@"):
				# a texture entry without a shape (F512TR 'red' at the tail): ASSUMED flat tail light colour
				var im := Image.create(1, 1, false, Image.FORMAT_RGBA8); im.fill(Color(off, 1.0))
				tex = ImageTexture.create_from_image(im)
			elif texs.has(t): tex = texs[t].tex; size = texs[t].size
			if tex == null: continue
			var bm := ShaderMaterial.new(); bm.shader = _shader(BODY_SHADER if tw.is_empty() else TrafficWheels.body_code(BODY_SHADER))
			look.append([bm, _shader(BODY_LIT_SHADER if tw.is_empty() else TrafficWheels.body_code(BODY_LIT_SHADER)), bm.shader])
			bm.set_shader_parameter("albedo_tex", tex)
			bm.set_shader_parameter("wells", wheel_info.size())
			bm.set_shader_parameter("well_a", well_a)
			bm.set_shader_parameter("well_top", well_top)
			var key: String = t if t.begins_with("@") else str(texs[t].key)
			var ct := class_texture(mat_map.get(key, {}), size, _fine_map.get(key, {}))
			mat_fine[key] = ct.get_width() / maxi(size.x, 1)
			bm.set_shader_parameter("mat_tex", ct)
			bm.set_shader_parameter("flake_on", 0.0 if mat_solid else 1.0)
			if texs.has(t) and texs[t].mask != null: bm.set_shader_parameter("tail_tex", texs[t].mask)
			if texs.has(t) and texs[t].on != null: tail.append([bm, texs[t].tex, texs[t].on])
			mats[t] = bm
			(mat_keys.get_or_add(key, []) as Array).append(bm)
		# the JSON's order has the right-handed normal (game axes) on the visible side; negating x mirrors it, so in
		# the Reloaded frame the visible side sees the triangle clockwise, Godot's front face. One vertex per corner
		# (the lit shader needs a normal per corner, smooth_normals); the unlit look is the same as indexed.
		var verts := PackedVector3Array(); var uvs := PackedVector2Array()
		for i in s.triangles:
			verts.append(_mv(s.positions[int(i)])); var u: Array = s.uvs[int(i)]; uvs.append(Vector2(u[0], u[1]))
		parts.append([t, verts, uvs])
	var all := PackedVector3Array()
	for pt: Array in parts: all.append_array(pt[1])
	if all.size() > 0:
		var bb := AABB(all[0], Vector3.ZERO)
		for p in all: bb = bb.expand(p)
		body_box = bb
	var normals := smooth_normals(all)
	var at := 0
	for pt: Array in parts:
		var verts: PackedVector3Array = pt[1]
		var arr := []; arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = verts; arr[Mesh.ARRAY_TEX_UV] = pt[2]
		arr[Mesh.ARRAY_NORMAL] = normals.slice(at, at + verts.size()); at += verts.size()
		body.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		body.surface_set_material(body.get_surface_count() - 1, mats[pt[0]])
	var bi := MeshInstance3D.new(); bi.mesh = body; bi.name = "body_mesh"; bi.layers = CAR_LAYER; body_root.add_child(bi)
	if not tw.is_empty(): TrafficWheels.merge(self)

## A model vertex (units, game axes) in metres in the Reloaded frame (x negated).
func _mv(p: Array) -> Vector3:
	return Vector3(-float(p[0]), float(p[1]), float(p[2])) * unit

## Vertical ray from (x, y0, z) through the body triangles that are not steep (|n.y| > 0.25 of |n|, either
## vertex order): `up` the lowest hit above y0 (INF if none), else the highest hit below y0 (-INF if none).
static func _ray(tris: PackedVector3Array, x: float, z: float, y0: float, up: bool, steep := 0.25) -> float:
	var best := INF if up else -INF
	for i in range(0, tris.size(), 3):
		var a := tris[i]; var b := tris[i + 1]; var c := tris[i + 2]
		var n := (b - a).cross(c - a)
		if absf(n.y) < steep * n.length() or n.y == 0.0: continue
		# barycentric in the x-z plane
		var d := (b.x - a.x) * (c.z - a.z) - (c.x - a.x) * (b.z - a.z)
		var u := ((x - a.x) * (c.z - a.z) - (c.x - a.x) * (z - a.z)) / d
		var v := ((b.x - a.x) * (z - a.z) - (x - a.x) * (b.z - a.z)) / d
		if u < 0.0 or v < 0.0 or u + v > 1.0: continue
		var y := a.y + u * (b.y - a.y) + v * (c.y - a.y)
		if up and y > y0 and y < best: best = y
		elif not up and y < y0 and y > best: best = y
	return best

## The colour of the tyre picture's outer ring (the rubber): mean of the opaque pixels between 80 and 95 % of the
## half size.
static func _rubber(tex: Variant) -> Color:
	if tex == null: return Color(0.08, 0.08, 0.08)
	var img: Image = (tex as Texture2D).get_image()
	if img.is_compressed(): img.decompress()
	var w := img.get_width(); var h := img.get_height()
	var acc := Color(0, 0, 0); var n := 0
	for y in h:
		for x in w:
			var e := Vector2((x + 0.5 - w * 0.5) / (w * 0.5), (y + 0.5 - h * 0.5) / (h * 0.5)).length()
			var c := img.get_pixel(x, y)
			if e > 0.8 and e < 0.95 and c.a > 0.5: acc += c; n += 1
	return Color(acc.r / n, acc.g / n, acc.b / n) if n > 0 else Color(0.08, 0.08, 0.08)

## Appends a triangle so that its front face (clockwise in Godot) looks along `n`.
static func _tri(v: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3, n: Vector3) -> void:
	if (b - a).cross(c - a).dot(n) < 0.0: v.append_array([a, b, c])
	else: v.append_array([a, c, b])

## The 3D tyre in the spin node's frame (origin on the axle at the steering pivot, `piv_in` inboard of the outer
## face): outer and inner disc and the tread, TYRE_SEGMENTS around. The discs take the tyre quad's (y, z) -> uv
## mapping (`q` = its positions and uvs), so the outer face shows the picture as the quad did.
func _tyre_mesh(q: Array, centre: Vector3, sx: float, piv_in: float, w: float, r: float) -> ArrayMesh:
	# affine (y, z) -> uv from three corners of the quad
	var ua := Vector3(0, 0, 0.5 / r); var va := Vector3(-0.5 / r, 0, 0); var uo := 0.5; var vo := 0.5
	if q.size() == 2 and (q[0] as Array).size() >= 3:
		var p := []; var t := []
		for i in 3:
			var m := _mv(q[0][i]) - centre; p.append(Vector2(m.y, m.z)); t.append(Vector2(q[1][i][0], q[1][i][1]))
		var e1: Vector2 = p[1] - p[0]; var e2: Vector2 = p[2] - p[0]
		var det := e1.x * e2.y - e2.x * e1.y
		if absf(det) > 1e-9:
			var t1: Vector2 = t[1] - t[0]; var t2: Vector2 = t[2] - t[0]
			# uv = t0 + M (pos - p0), M from [e1 e2] -> [t1 t2]
			var m00 := (t1.x * e2.y - t2.x * e1.y) / det; var m01 := (t2.x * e1.x - t1.x * e2.x) / det
			var m10 := (t1.y * e2.y - t2.y * e1.y) / det; var m11 := (t2.y * e1.x - t1.y * e2.x) / det
			var p0: Vector2 = p[0]; var t0: Vector2 = t[0]
			ua = Vector3(m00, 0, m01); va = Vector3(m10, 0, m11)   # x = dy coefficient, z = dz coefficient
			uo = t0.x - m00 * p0.x - m01 * p0.y; vo = t0.y - m10 * p0.x - m11 * p0.y
	var xo := sx * piv_in; var xi := sx * (piv_in - w)
	var pos := PackedVector3Array(); var nor := PackedVector3Array(); var uv := PackedVector2Array()
	var col := PackedColorArray()
	var n := TYRE_SEGMENTS
	for face in 2:
		var x := xo if face == 0 else xi
		var fn := Vector3(sx if face == 0 else -sx, 0, 0)
		var cc := Color(0.0 if face == 0 else 0.5, 0, 0)
		for i in n:
			var a0 := TAU * i / n; var a1 := TAU * (i + 1) / n
			var c0 := Vector3(x, 0, 0)
			var p0 := Vector3(x, r * sin(a0), r * cos(a0)); var p1 := Vector3(x, r * sin(a1), r * cos(a1))
			var tri := PackedVector3Array(); _tri(tri, c0, p0, p1, fn)
			for v in tri:
				pos.append(v); nor.append(fn); col.append(cc)
				uv.append(Vector2(ua.x * v.y + ua.z * v.z + uo, va.x * v.y + va.z * v.z + vo))
	for i in n:
		var a0 := TAU * i / n; var a1 := TAU * (i + 1) / n
		var n0 := Vector3(0, sin(a0), cos(a0)); var n1 := Vector3(0, sin(a1), cos(a1))
		var q00 := Vector3(xo, 0, 0) + n0 * r; var q01 := Vector3(xo, 0, 0) + n1 * r
		var q10 := Vector3(xi, 0, 0) + n0 * r; var q11 := Vector3(xi, 0, 0) + n1 * r
		var nm := (n0 + n1).normalized()
		var uvm := {q00: Vector2(float(i) / n, 0), q01: Vector2(float(i + 1) / n, 0),
				q10: Vector2(float(i) / n, 1), q11: Vector2(float(i + 1) / n, 1)}
		var nrm := {q00: n0, q01: n1, q10: n0, q11: n1}
		for tri3 in [[q00, q01, q11], [q00, q11, q10]]:
			var tri := PackedVector3Array(); _tri(tri, tri3[0], tri3[1], tri3[2], nm)
			for v in tri:
				pos.append(v); nor.append(nrm[v]); uv.append(uvm[v]); col.append(Color(1, 0, 0))
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = pos; arr[Mesh.ARRAY_NORMAL] = nor; arr[Mesh.ARRAY_TEX_UV] = uv; arr[Mesh.ARRAY_COLOR] = col
	var am := ArrayMesh.new(); am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return am

## The well's liner (model frame): roof along the arch profile `tops`, rear and front wall down to `y_bot` (rear,
## front), inner end at |x| = x_in; the faces look into the tube (open at the side and at the bottom). The outer edge
## follows the body's side (a horizontal ray per profile point, at most x_out), so no wall sticks out of a body
## that narrows towards the bottom (the Warrior's skirts).
static func _liner(tris: PackedVector3Array, sx: float, x_in: float, x_out: float, zc: float, arch: float,
		y_bot: Vector2, tops: PackedFloat32Array) -> PackedVector3Array:
	var v := PackedVector3Array()
	var m := tops.size()
	var xi := sx * x_in
	var prof: Array[Vector2] = []          # (z, y) around the profile, rear bottom -> roof -> front bottom
	const WALL_STEPS := 6
	for k in WALL_STEPS: prof.append(Vector2(zc - arch, lerpf(y_bot[0], tops[0], float(k) / WALL_STEPS)))
	for i in m: prof.append(Vector2(zc + arch * (-1.0 + 2.0 * i / (m - 1)), tops[i]))
	for k in range(1, WALL_STEPS + 1): prof.append(Vector2(zc + arch, lerpf(tops[m - 1], y_bot[1], float(k) / WALL_STEPS)))
	var xo := PackedFloat32Array()
	for q in prof:
		var side := _ray_x(tris, q.y, q.x, sx)
		xo.append(sx * clampf(side, x_in, x_out) if side > -INF else xi)
	var yb := (y_bot[0] + y_bot[1]) * 0.5
	var mid := Vector2(zc, (yb + tops[m >> 1]) * 0.5)
	for i in prof.size() - 1:
		var a := prof[i]; var b := prof[i + 1]
		var e := b - a
		if e.length() < 1e-5: continue
		var nin := Vector2(-e.y, e.x)        # a normal of the edge, turned towards the inside of the profile
		if nin.dot(mid - a) < 0.0: nin = -nin
		var n3 := Vector3(0, nin.y, nin.x)
		_tri(v, Vector3(xi, a.y, a.x), Vector3(xo[i], a.y, a.x), Vector3(xo[i + 1], b.y, b.x), n3)
		_tri(v, Vector3(xi, a.y, a.x), Vector3(xo[i + 1], b.y, b.x), Vector3(xi, b.y, b.x), n3)
		# inner end: a fan from the bottom centre, looking outwards
		_tri(v, Vector3(xi, yb, zc), Vector3(xi, a.y, a.x), Vector3(xi, b.y, b.x), Vector3(sx, 0, 0))
	return v

## The body's outermost side at (y, z) on the side `sx`: |x| of the farthest hit of a horizontal ray along x
## through the triangles that are not flat (|n.x| > 0.25 of |n|), -INF if none.
static func _ray_x(tris: PackedVector3Array, y: float, z: float, sx: float) -> float:
	var best := -INF
	for i in range(0, tris.size(), 3):
		var a := tris[i]; var b := tris[i + 1]; var c := tris[i + 2]
		var n := (b - a).cross(c - a)
		if absf(n.x) < 0.25 * n.length() or n.x == 0.0: continue
		var d := (b.y - a.y) * (c.z - a.z) - (c.y - a.y) * (b.z - a.z)
		var u := ((y - a.y) * (c.z - a.z) - (c.y - a.y) * (z - a.z)) / d
		var w := ((b.y - a.y) * (z - a.z) - (y - a.y) * (b.z - a.z)) / d
		if u < 0.0 or w < 0.0 or u + w > 1.0: continue
		var x := (a.x + u * (b.x - a.x) + w * (c.x - a.x)) * sx
		if x > best: best = x
	return best

static func _rgb(a: Array) -> Color:
	return Color8(int(a[0]), int(a[1]), int(a[2]))

static func _shader(code: String) -> Shader:
	if not _shaders.has(code):
		var sh := Shader.new(); sh.code = code; _shaders[code] = sh
	return _shaders[code]

## The material map of `car` (res://data/materials/<CAR>.json, see MAT_DIR), {} if there is none or it is not valid
## (check_material_map; the reasons are printed).
static func load_material_map(car: String) -> Dictionary:
	var path := "%s/%s.json" % [MAT_DIR, car]
	if not FileAccess.file_exists(path): return {}
	var js: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	var err := check_material_map(js)
	if not err.is_empty():
		push_warning("%s: %s (drawn as paint)" % [path, "; ".join(err)]); return {}
	return js

## Whether the material map `m` of `car` says "paint": "solid": a paint without metallic flakes (FLAKES_DEFAULT); the
## metallic base coat stays. Without the field a paint is metallic; any other value too, with a warning.
static func is_solid(m: Dictionary, car: String) -> bool:
	if not m.has("paint"): return false
	if m.paint is String and m.paint == "solid": return true
	push_warning("%s/%s.json: unknown \"paint\" %s (drawn as metallic)" % [MAT_DIR, car, JSON.stringify(m.paint)])
	return false

## The problems of a material map (empty = valid): format, class names, grid letters and row lengths, regions.
static func check_material_map(js: Variant) -> PackedStringArray:
	var err := PackedStringArray()
	if typeof(js) != TYPE_DICTIONARY: return PackedStringArray(["not a JSON object"])
	if str(js.get("format", "")) != "nfsse-car-materials/1": err.append("format is not nfsse-car-materials/1")
	var tx: Variant = js.get("textures")
	if typeof(tx) != TYPE_DICTIONARY or (tx as Dictionary).is_empty(): err.append("no textures"); return err
	var letters := "pgtcrl"
	for n in tx:
		var e: Dictionary = tx[n]
		if not str(e.get("default", "paint")) in MAT_CLASSES: err.append("%s: unknown default class" % n)
		var g: Array = e.get("grid", [])
		for row in g:
			if str(row).length() != str(g[0]).length(): err.append("%s: grid rows differ in length" % n); break
			var bad := false
			for ch in str(row): bad = bad or letters.find(ch) < 0
			if bad: err.append("%s: unknown grid letter" % n); break
		for r: Dictionary in e.get("regions", []):
			if not str(r.get("class", "")) in MAT_CLASSES: err.append("%s: region with unknown class" % n)
			if r.has("rect") == r.has("poly"): err.append("%s: a region needs rect or poly" % n)
	return err

## The class ids (0 ... 5, MAT_CLASSES order, × 1/255 in R8) of one texture entry of a material map at `size`:
## default, then the grid (scaled nearest), then the regions in order (UV, or texels of the entry's size with
## px; a texel belongs to a region if its centre lies inside). The same as car_materials.py rasterize().
@warning_ignore("integer_division")
static func class_image(e: Dictionary, size: Vector2i) -> Image:
	var w := maxi(size.x, 1); var h := maxi(size.y, 1)
	var ids := PackedByteArray(); ids.resize(w * h)
	ids.fill(maxi(MAT_CLASSES.find(str(e.get("default", "paint"))), 0))
	var letters := "pgtcrl"
	var g: Array = e.get("grid", [])
	if not g.is_empty():
		var gh := g.size(); var gw := str(g[0]).length()
		for y in h:
			var row := str(g[y * gh / h])
			for x in w: ids[y * w + x] = maxi(letters.find(row[x * gw / w]), 0)
	var es: Array = e.get("size", [w, h])
	for r: Dictionary in e.get("regions", []):
		var c := MAT_CLASSES.find(str(r.get("class", "")))
		if c < 0: continue
		var k := Vector2(1.0 / float(es[0]), 1.0 / float(es[1])) if r.get("px", false) else Vector2.ONE
		var poly := PackedVector2Array()
		if r.has("rect"):
			var q: Array = r.rect
			var a := Vector2(q[0], q[1]) * k; var b := Vector2(q[2], q[3]) * k
			poly = PackedVector2Array([a.min(b), Vector2(maxf(a.x, b.x), minf(a.y, b.y)), a.max(b), Vector2(minf(a.x, b.x), maxf(a.y, b.y))])
		else:
			for p: Array in r.get("poly", []): poly.append(Vector2(p[0], p[1]) * k)
		if poly.size() < 3: continue
		var rect := r.has("rect")
		for y in h:
			for x in w:
				var uv := Vector2((x + 0.5) / w, (y + 0.5) / h)
				var inside := (uv.x >= poly[0].x and uv.x <= poly[2].x and uv.y >= poly[0].y and uv.y <= poly[2].y) \
						if rect else Geometry2D.is_point_in_polygon(uv, poly)
				if inside: ids[y * w + x] = c
	return Image.create_from_data(w, h, false, Image.FORMAT_R8, ids)

## The fine class map of `car` (res://data/materials/fine/<CAR>.json, see FINE_DIR), {} if there is none or it is not of
## the format.
static func load_fine_map(car: String) -> Dictionary:
	var path := "%s/%s.json" % [FINE_DIR, car]
	if not FileAccess.file_exists(path): return {}
	var js: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(js) != TYPE_DICTIONARY or str(js.get("format", "")) != "nfsse-car-materials-fine/1":
		push_warning("%s: not a fine class map (ignored)" % path); return {}
	return js

## MD5 (hex) of a class image's ids: the "src" of its fine map (car_materials.py raster_md5).
static func ids_md5(ids: PackedByteArray) -> String:
	var h := HashingContext.new(); h.start(HashingContext.HASH_MD5); h.update(ids)
	return h.finish().hex_encode()

## The class-id image of one fine map entry `f` for the texture entry `e` at `size`, or null: when it is missing,
## not made from this entry (its "src" is not the MD5 of class_image's ids: the map was edited since, run
## car_materials.py fine again) or not a whole multiple of the size.
static func fine_image(e: Dictionary, size: Vector2i, f: Dictionary) -> Image:
	if f.is_empty(): return null
	if str(f.get("src", "")) != ids_md5(class_image(e, size).get_data()): return null
	var img := Image.new()
	if img.load_png_from_buffer(Marshalls.base64_to_raw(str(f.get("png", "")))) != OK: return null
	img.convert(Image.FORMAT_R8)
	var k := img.get_width() / maxi(size.x, 1)
	if k < 1 or img.get_width() != size.x * k or img.get_height() != size.y * k: return null
	return img

## The class texture of a texture entry `e` at `size` for BODY_LIT_SHADER's cls_fetch: the fine map `f` when it
## matches (fine_image), else class_image; with a mip chain of nearest-picked ids (a mip of ids must not average: the
## mean of paint 0 and trim 2 would be glass 1).
static func class_texture(e: Dictionary, size: Vector2i, f: Dictionary) -> ImageTexture:
	var img := fine_image(e, size, f)
	if img == null: img = class_image(e, size)
	var w := img.get_width(); var h := img.get_height()
	var data := img.get_data()
	var lw := w; var lh := h
	while lw > 1 or lh > 1:
		lw = maxi(lw >> 1, 1); lh = maxi(lh >> 1, 1)
		var lv := img.duplicate() as Image; lv.resize(lw, lh, Image.INTERPOLATE_NEAREST)
		data.append_array(lv.get_data())
	return ImageTexture.create_from_image(Image.create_from_data(w, h, true, Image.FORMAT_R8, data))

## Per corner of the triangle list `v` (three corners per triangle, Godot's clockwise front face): the
## area-weighted mean of the normals of the faces at the same position within CREASE_DEG of its own face.
@warning_ignore("integer_division")
static func smooth_normals(v: PackedVector3Array) -> PackedVector3Array:
	var fn := PackedVector3Array()          # per face: the outward normal × 2 × area
	var at := {}                             # position (rounded to 0.1 mm) -> faces
	for f in v.size() / 3:
		var a := v[f * 3]; var b := v[f * 3 + 1]; var c := v[f * 3 + 2]
		fn.append((c - a).cross(b - a))
		for p in [a, b, c]:
			var key := Vector3i((p * 10000.0).round())
			if not at.has(key): at[key] = []
			(at[key] as Array).append(f)
	var cos_c := cos(deg_to_rad(CREASE_DEG))
	var out := PackedVector3Array(); out.resize(v.size())
	for i in v.size():
		var f := i / 3
		var own := fn[f].normalized()
		var sum := Vector3.ZERO
		for g: int in at[Vector3i((v[i] * 10000.0).round())]:
			if fn[g].normalized().dot(own) >= cos_c: sum += fn[g]
		out[i] = sum.normalized() if sum.length() > 0.0 else own
	return out

## Puts the look settings (materials_on, reflect_strength, matview, scenery and this car's daylight) on the
## materials. Off: the unlit shaders, exactly the old look.
func apply_look() -> void:
	for l: Array in look:
		var m := l[0] as ShaderMaterial
		m.shader = l[1] if materials_on else l[2]
		m.set_shader_parameter("refl_s", reflect_strength)
		var tl: Dictionary = TUNNEL_LOOK
		m.set_shader_parameter("tun_wall", tl.wall); m.set_shader_parameter("tun_shade", tl.shade)
		m.set_shader_parameter("lr_min_a", LIGHT_MIN_ALPHA)
		_set_light_params(m)
		m.set_shader_parameter("matview", matview)
		_set_glow_params(m)
		var a := PackedVector4Array(); var ccr := PackedFloat32Array(); var col := PackedVector4Array()
		for n in MAT_CLASSES:
			var p: Array = MAT_PARAMS[n]
			if n == "paint": a.append(Vector4(minf(paint_roughness, 0.95), p[1], p[2], coat_strength))   # (above 0.95: the road's tag, RoadReflections)
			else: a.append(Vector4(p[0], p[1], p[2], p[3]))
			ccr.append(p[4])
			var c: Color = p[5]; col.append(Vector4(c.r, c.g, c.b, 1.0))
		m.set_shader_parameter("cls_a", a); m.set_shader_parameter("cls_ccr", ccr); m.set_shader_parameter("cls_col", col)
		var e := PackedVector3Array()
		for i in MAT_CLASSES.size():
			var n: String = MAT_CLASSES[i]
			e.append(MAT_LOOK[n] if MAT_LOOK.has(n) else Vector3(a[i].x, a[i].y, 1.0))
		m.set_shader_parameter("cls_e", e)
		m.set_shader_parameter("coat_gain", coat_sky_gain)
		m.set_shader_parameter("sun_glint", Vector4(COAT_SUN_RADIANCE, COAT_SUN_SIZE, COAT_SUN_HALO.x, COAT_SUN_HALO.y))
		m.set_shader_parameter("sun_glint_lim", Vector3(COAT_SUN_FRESNEL_MAX, COAT_SUN_GLINT_KNEE.x, COAT_SUN_GLINT_KNEE.y))
		m.set_shader_parameter("sun_spec", Vector4(COAT_SUN_ENERGY_MAX, COAT_SUN_KNEE.x, COAT_SUN_KNEE.y, sun_glint))
		m.set_shader_parameter("env_soft", ENV_SOFT)
		m.set_shader_parameter("sun_min_a", SUN_SPEC_MIN_ALPHA)
		m.set_shader_parameter("flake_spark", FLAKE_SPARK)
		m.set_shader_parameter("wheel_look", Vector4(0.0, RIM_DESAT, RIM_ROUGHNESS, RIM_METALLIC))
		m.set_shader_parameter("rubber_tone", Vector3(RUBBER_ALBEDO.x, RUBBER_ALBEDO.y, RUBBER_FILL))
		m.set_shader_parameter("rubber_look", Vector2(RUBBER_ROUGHNESS, RUBBER_SPECULAR))
		m.set_shader_parameter("flake", Vector3(flakes, FLAKE_GAIN, FLAKE_SIZE))
		m.set_shader_parameter("flake_grid", Vector4(FLAKE_CELL, FLAKE_PIXELS, FLAKE_TILT, FLAKE_LOBE))
		m.set_shader_parameter("flake_far", Vector3(FLAKE_FADE, FLAKE_FAR.x, FLAKE_FAR.y))
		m.set_shader_parameter("lr_k", lamp_reflect)
		m.set_shader_parameter("paint_floor", PAINT_FLOOR)
		m.set_shader_parameter("metal_base", metal_k())
		m.set_shader_parameter("metal_dome", 1.0 if metal_k() > 0.0 and scenery and own_probe else 0.0)
		m.set_shader_parameter("metal_mix", Vector3(METAL_DIFFUSE, METAL_ROUGHNESS, METAL_FLOP))
		m.set_shader_parameter("metal_lamp", METAL_LAMP)
		m.set_shader_parameter("fill_shape", Vector3(FILL_SHAPE.x, FILL_SHAPE.y, FILL_SUN));
		m.set_shader_parameter("metal_flake", Vector4(METAL_FLAKE, METAL_FLAKE_RANGE.x, METAL_FLAKE_RANGE.y, METAL_FLAKE_WHITE))
		m.set_shader_parameter("metal_sky", METAL_SKY); m.set_shader_parameter("metal_sky_gain", METAL_SKY_GAIN)
	_set_daylight(); apply_sky()
	_set_probe(materials_on and scenery and own_probe)
	_set_metal_sky()

## Sets the sun of the coat's glint (COAT_SUN_RADIANCE) on all of the car's materials, from `sky` (SceneLight.car_sun):
## sun_dir (world, towards the sun), sun_col (colour × energy); with it all that follows from the sky and the scene's light.
func apply_sky() -> void:
	_set_shade_params()
	var me := metal_env()
	for l: Array in look:
		var m := l[0] as ShaderMaterial
		m.set_shader_parameter("coat_knee", Vector2(coat_knee_level(), sky_seen))
		m.set_shader_parameter("metal_top", me[1])
		m.set_shader_parameter("metal_hor", me[2]); m.set_shader_parameter("metal_gnd", me[3])
		m.set_shader_parameter("sky_top", sky_top); m.set_shader_parameter("sky_hor", sky_horizon)
		m.set_shader_parameter("sky_gradient", SKY_GRADIENT)
		var sm := sky_material
		var hd := sm != null and sm.get_shader_parameter("pano") != null     # Remastered: the HDRI sky
		m.set_shader_parameter("sky_hdri", hd)
		m.set_shader_parameter("sky_has_pic", sm != null and not hd)
		m.set_shader_parameter("sky_fog", Vector3.ZERO)
		if sm != null:
			var fa = sm.get_shader_parameter("fog_amount")
			if fa != null and float(fa) > 0.0:
				m.set_shader_parameter("sky_fog", Vector3(float(fa), float(sm.get_shader_parameter("fog_fall")), 0.0))
				m.set_shader_parameter("sky_fog_col", sm.get_shader_parameter("fog_color"))
		if hd:
			m.set_shader_parameter("sky_pano", sm.get_shader_parameter("pano"))
			m.set_shader_parameter("sky_hd", Vector4(_sp(sm, "yaw", 0.0), _sp(sm, "exposure", 1.0), _sp(sm, "knee", 0.7), _sp(sm, "gamma", 1.0)))
			m.set_shader_parameter("sky_grade", _sp(sm, "grade", Basis.IDENTITY))
			m.set_shader_parameter("sky_zen", _sp(sm, "zenith", Vector3.ONE)); m.set_shader_parameter("sky_zen_el", _sp(sm, "zenith_el", Vector2(2.0, 30.0)))
			m.set_shader_parameter("sky_hsun", _sp(sm, "hdri_sun", Vector3.UP)); m.set_shader_parameter("sky_scap", _sp(sm, "sun_cap", Vector3(1.0e4, 6.0, 40.0)))
			m.set_shader_parameter("sky_ground", SKY_GROUND_EST)
		elif sm != null:
			m.set_shader_parameter("sky_pic", sm.get_shader_parameter("horizon"))
			m.set_shader_parameter("sky_mirror", sm.get_shader_parameter("mirror"))
			m.set_shader_parameter("sky_map", Vector4(sm.get_shader_parameter("widths_per_turn"),
					sm.get_shader_parameter("rows_per_tan"), sm.get_shader_parameter("horizon_row"),
					sm.get_shader_parameter("height")))
	if not sky.has("sun_dir"): return
	for l: Array in look:
		var m := l[0] as ShaderMaterial
		m.set_shader_parameter("sun_dir", sky.sun_dir); m.set_shader_parameter("sun_col", sky.sun_col)

## A uniform of the sky's material, `def` while it was never set.
static func _sp(sm: ShaderMaterial, name: String, def: Variant) -> Variant:
	var v: Variant = sm.get_shader_parameter(name)
	return def if v == null else v


## The knee level of the "Coat limit" for the sky the coat mirrors: coat_knee is in units of the horizon picture;
## with Remastered's HDRI sky (sky_material has a panorama) × COAT_KNEE_HDRI.
static func coat_knee_level() -> float:
	var sm := sky_material
	var hd := sm != null and sm.get_shader_parameter("pano") != null
	return coat_knee * (COAT_KNEE_HDRI if hd else 1.0)

## The road as the metallic base coat's lobe sees it (metal_env): METAL_GROUND_ALBEDO × (the sun × the sine of its
## elevation + the ambient), from CarMesh.sky (linear); a grey road lit like the scene.
static func ground_colour() -> Vector3:
	var sc: Vector3 = sky.get("sun_col", Vector3(0.8, 0.8, 0.8)); var sd: Vector3 = sky.get("sun_dir", Vector3.UP)
	var amb: Vector3 = sky.get("amb", Vector3(0.4, 0.4, 0.4))
	return (sc * maxf(sd.y, 0.0) + amb) * METAL_GROUND_ALBEDO

## What is left of a road's light where the sun does not reach it: the ambient's share of ambient + sun (luminance).
static func ground_in_shade() -> float:
	var sc: Vector3 = sky.get("sun_col", Vector3(0.8, 0.8, 0.8)); var sd: Vector3 = sky.get("sun_dir", Vector3.UP)
	var amb: Vector3 = sky.get("amb", Vector3(0.4, 0.4, 0.4))
	var lw := Vector3(0.2126, 0.7152, 0.0722)
	var a := amb.dot(lw); var s := sc.dot(lw) * maxf(sd.y, 0.0)
	return a / (a + s) if a + s > 0.0 else 1.0

## The strength of the "Metallic base" (0 = off), the same for every car.
static func metal_k() -> float:
	return metal_base if materials_on else 0.0

## What the metallic base coat's lobe sees (METAL_ENV_*): [the scene's ambient, then relative to it (linear) the sky
## overhead, the horizon, the ground], the three with a mean luminance (METAL_ENV_WEIGHTS) of 1.
static func metal_env() -> Array[Vector3]:
	var amb: Vector3 = sky.get("amb", Vector3(0.4, 0.4, 0.4))
	var lw := Vector3(0.2126, 0.7152, 0.0722)
	var t := sky_top.srgb_to_linear(); var h := sky_horizon.srgb_to_linear()
	var c: Array[Vector3] = [Vector3(t.r, t.g, t.b), Vector3(h.r, h.g, h.b), ground_colour()]
	var mean := 0.0
	for i in 3: mean += METAL_ENV_WEIGHTS[i] * maxf(c[i].dot(lw), 1e-4)
	var sum := 0.0
	for i in 3:
		var l := maxf(c[i].dot(lw), 1e-4)
		var k := clampf(pow(l / mean, METAL_ENV_CONTRAST), METAL_ENV_RANGE.x, METAL_ENV_RANGE.y)
		c[i] = Vector3.ONE.lerp(c[i] / l, METAL_ENV_SAT) * k
		sum += METAL_ENV_WEIGHTS[i] * k
	return [amb, c[0] / sum, c[1] / sum, c[2] / sum]

## A scene with a sun (SceneLight.sunny; not night, not overcast): "Car fill light" and "Light in the shade".
static func sunny() -> bool:
	return bool(sky.get("sunny", true))

## Whether this car's light follows sun and shade ("Light in the shade").
func shade_on() -> bool:
	return car_shade < 1.0 and metal_k() > 0.0 and sunny()

## The factor on the car fill light and on the surroundings of the metallic base (CAR_SHADE).
func shade_gain() -> float:
	return lerpf(1.0, lerpf(car_shade, 1.0, sun_share), metal_k()) if shade_on() else 1.0

## The factor on what the car mirrors of the ground (GROUND_EDGE): the light left on the road around it.
func ground_gain() -> float:
	if not shade_on(): return 1.0
	return lerpf(1.0, lerpf(ground_in_shade(), 1.0, sun_share), metal_k() * minf((1.0 - car_shade) / (1.0 - CAR_SHADE), 1.0))

## The shade values of this frame on the materials (CarShade.update), only when they changed.
func set_shade() -> void:
	if _same(shade_gain(), shade_set) and _same(ground_gain(), ground_set): return
	_set_shade_params()

static func _same(g: float, was: float) -> bool:
	return g == was or (absf(g - was) < 0.001 and g > 0.0 and g < 1.0)

func _set_shade_params() -> void:
	shade_set = shade_gain(); ground_set = ground_gain()
	var amb: Vector3 = sky.get("amb", Vector3(0.4, 0.4, 0.4))
	for l: Array in look:
		var m := l[0] as ShaderMaterial
		m.set_shader_parameter("fill_amb", amb * (car_fill * shade_set if sunny() else 0.0))
		m.set_shader_parameter("metal_amb", amb * shade_set)
		m.set_shader_parameter("ground_shade", ground_set); m.set_shader_parameter("ground_edge", GROUND_EDGE)

## Daylight on the car (1 outside, 0 deep in a tunnel; main.gd _tunnel_light): fades the sky reflection out and
## the tunnel look (TUNNEL_LOOK) in. The ends 0 and 1 are always set exactly (outside: tunnel = 0, shaders as before).
## `open`: how much of the sky it still sees through the portals (1 - TrackModes.tunnel_dark), for the "Coat limit".
func set_daylight(d: float, open := 1.0) -> void:
	if _same(d, daylight) and _same(open, sky_seen) and (own_probe or d == 1.0): return
	daylight = d; sky_seen = open
	_set_daylight()

## refl_p, the reflection Godot draws: at full strength where the car mirrors a probe, which sees the tunnel (its own, or the
## other cars' within its box); elsewhere it is the sky's and fades with the daylight.
func _set_daylight() -> void:
	var in_probe := 0.0
	if scenery and own_probe: in_probe = 1.0
	elif scenery and dome_at.w > 0.0 and is_inside_tree():
		var q := (global_position - Vector3(dome_at.x, dome_at.y, dome_at.z)).abs() / (PROBE_SIZE * 0.5)
		in_probe = 1.0 - smoothstep(0.7, 0.9, maxf(q.x, maxf(q.y, q.z)))
	for l: Array in look:
		(l[0] as ShaderMaterial).set_shader_parameter("refl_k", reflect_strength * daylight)
		(l[0] as ShaderMaterial).set_shader_parameter("refl_p", reflect_strength * lerpf(daylight, 1.0, in_probe))
		(l[0] as ShaderMaterial).set_shader_parameter("coat_knee", Vector2(coat_knee_level(), sky_seen))
		(l[0] as ShaderMaterial).set_shader_parameter("tunnel", 1.0 - daylight)

## The head lamp for the lens glow (car_lights.gd, data/lights/cars.json): `p` the left lamp in the model frame (m, x =
## left; the right one mirrored), `r` the lens radius, `cls` the lens texels' class (MAT_CLASSES index).
func set_lamps(p: Vector3, r: float, cls: int) -> void:
	lamp_ps = Vector4(p.x, p.y, p.z, r); lamp_cls = cls if cls >= 0 else 5
	for l: Array in look: _set_glow_params(l[0] as ShaderMaterial)

## Lamp glow (LAMP_GLSL, from car_lights.gd every frame): `head` = the lenses' emission, `tail` = the tail mask's
## (× the lit tail colour), `only` = the tail lights' part of it (the brake-only texels get tail - only). Materials
## are only touched when a value changed.
func set_glow(head: float, tail: float, only := 0.0) -> void:
	var g := Vector2(head, tail)
	if g == glow and only == tail_only: return
	glow = g; tail_only = only
	for l: Array in look:
		var m := l[0] as ShaderMaterial
		m.set_shader_parameter("head_glow", glow.x); m.set_shader_parameter("tail_glow", glow.y)
		m.set_shader_parameter("tail_only", tail_only)

## The tail mask texture of `mask` (the 254 texels white) for texture `tex` (its PNG's base name): r = every 254
## texel, g = the brake-only ones: the 8-connected components whose bounding box lies inside a rect of a `rules`
## entry {"texture": tex, "rect": [x0, y0, x1, y1]} (texels, inclusive; data/lights/cars.json "brake_only": third brake
## lights, which glow with the brake only, not as tail lights).
static func brake_mask(mask: Image, tex: String, rules: Array) -> Image:
	var w := mask.get_width(); var h := mask.get_height()
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var on := PackedByteArray(); on.resize(w * h)
	for y in h:
		for x in w:
			if mask.get_pixel(x, y).r > 0.5: on[y * w + x] = 1; out.set_pixel(x, y, Color(1, 0, 0, 1))
			else: out.set_pixel(x, y, Color(0, 0, 0, 1))
	var rects: Array[Rect2i] = []
	for r: Dictionary in rules:
		if str(r.get("texture", "")) != tex: continue
		var a: Array = r.get("rect", [])
		if a.size() == 4: rects.append(Rect2i(int(a[0]), int(a[1]), int(a[2]) - int(a[0]) + 1, int(a[3]) - int(a[1]) + 1))
	if rects.is_empty(): return out
	var seen := PackedByteArray(); seen.resize(w * h)
	for i0 in w * h:
		if on[i0] == 0 or seen[i0] == 1: continue
		var comp := PackedInt32Array([i0]); seen[i0] = 1
		var k := 0
		var lo := Vector2i(w, h); var hi := Vector2i(-1, -1)
		while k < comp.size():
			var i := comp[k]; k += 1
			var p := Vector2i(i % w, i / w)
			lo = Vector2i(mini(lo.x, p.x), mini(lo.y, p.y)); hi = Vector2i(maxi(hi.x, p.x), maxi(hi.y, p.y))
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var q := p + Vector2i(dx, dy)
					if q.x < 0 or q.y < 0 or q.x >= w or q.y >= h: continue
					var j := q.y * w + q.x
					if on[j] == 1 and seen[j] == 0: seen[j] = 1; comp.append(j)
		var box := Rect2i(lo, hi - lo + Vector2i.ONE)
		var only := false
		for r in rects: if r.encloses(box): only = true
		if only:
			for i in comp: out.set_pixel(i % w, i / w, Color(1, 1, 0, 1))
	return out

## Traffic models (traffic.gd): the lamp glow from the lamps' texel rects (`e` = the model's entry of
## data/lights/cars.json "traffic") with per-car states (LAMP_MAP_GLSL) instead of the tail mask and one head lamp position.
func use_lamp_map(e: Dictionary) -> void:
	for l: Array in look:
		for i in [1, 2]:
			var code := (l[i] as Shader).code
			if not code.contains("lamp_glow("): continue           # the tyres' shaders have no lamps
			var to := code.replace(LAMP_GLSL, LAMP_MAP_GLSL)
			assert(to != code and not to.contains("tail_glow") and not to.contains("head_glow"), "LAMP_MAP_GLSL does not fit the body shader")
			l[i] = _shader(to)
	for key: String in mat_keys:
		for m: ShaderMaterial in mat_keys[key]:
			var t := m.get_shader_parameter("albedo_tex") as Texture2D
			_set_lamp_rects(m, e, key, t.get_size())
			var ic := TrafficLights.IND_COLOR.srgb_to_linear()
			m.set_shader_parameter("ind_rgb", Vector3(ic.r, ic.g, ic.b))
	apply_look()

## The lamps of texture `key` (`size` texels) as LAMP_MAP_GLSL's uniforms.
static func _set_lamp_rects(m: ShaderMaterial, e: Dictionary, key: String, size: Vector2) -> void:
	var rs := PackedVector4Array(); var cs := PackedInt32Array()
	for k: Array in [["head", 0], ["tail", 1], ["ind_f", 2], ["ind_r", 2], ["brake", 3]]:
		for a: Array in (e.get(k[0], {}) as Dictionary).get("rects", []):
			if str(a[0]) == key: rs.append(Vector4(a[1], a[2], a[3] + 1, a[4] + 1)); cs.append(k[1])
	assert(rs.size() <= LAMP_RECTS)
	m.set_shader_parameter("lamp_n", mini(rs.size(), LAMP_RECTS))
	var lo := size; var hi := Vector2(0.0, size.y)
	for r in rs: lo = lo.min(Vector2(r.x, r.y)); hi.x = maxf(hi.x, r.z)
	m.set_shader_parameter("lamp_lo", lo); m.set_shader_parameter("lamp_hi", hi)
	rs.resize(LAMP_RECTS); cs.resize(LAMP_RECTS)
	m.set_shader_parameter("lamp_r", rs); m.set_shader_parameter("lamp_c", cs)
	m.set_shader_parameter("lamp_size", size)

func _set_glow_params(m: ShaderMaterial) -> void:
	var tl := tail_on.srgb_to_linear(); var hc := CarLights.LENS_COLOR.srgb_to_linear()
	m.set_shader_parameter("tail_rgb", Vector3(tl.r, tl.g, tl.b))
	m.set_shader_parameter("head_rgb", Vector3(hc.r, hc.g, hc.b))
	m.set_shader_parameter("head_ps", lamp_ps); m.set_shader_parameter("head_cls", lamp_cls)
	m.set_shader_parameter("head_glow", glow.x); m.set_shader_parameter("tail_glow", glow.y)
	m.set_shader_parameter("tail_only", tail_only)

## The track lights the car reflects (LIGHT_GLSL; main.gd _tunnel_light with TrackLights.car_lights): the first `n`
## entries of `ps` (world position, radius) and `cl` (radiance, length), at most LIGHT_MAX. n = 0: none.
func set_lights(ps: PackedVector4Array, cl: PackedVector4Array, n: int) -> void:
	n = clampi(mini(n, mini(ps.size(), cl.size())), 0, LIGHT_MAX)
	if n == 0 and lr_n == 0: return
	lr_n = n
	lr_ps = ps.slice(0, n); lr_ps.resize(LIGHT_MAX)
	lr_cl = cl.slice(0, n); lr_cl.resize(LIGHT_MAX)
	for l: Array in look: _set_light_params(l[0] as ShaderMaterial)

## "Headlights on cars" (CarLights.car_head) on every material of the car (CarLights.step after a change).
func set_head_car() -> void:
	for l: Array in look: _set_light_params(l[0] as ShaderMaterial)
	head_car_set = CarLights.car_head

func _set_light_params(m: ShaderMaterial) -> void:
	m.set_shader_parameter("head_car", Vector4(2.0 * CarLights.HEAD_SPECULAR, CarLights.HEAD_K, CarLights.car_head,
		CarLights.HEAD_WHITE))
	m.set_shader_parameter("head_onset", CarLights.HEAD_ONSET)
	head_car_set = CarLights.car_head
	if lr_ps.size() != LIGHT_MAX: lr_ps.resize(LIGHT_MAX); lr_cl.resize(LIGHT_MAX)
	m.set_shader_parameter("lr_n", lr_n)
	m.set_shader_parameter("lr_ps", lr_ps); m.set_shader_parameter("lr_cl", lr_cl)

## The other cars have no "Reflect scenery" probe each: near the player they share one (CarReflections.others).
func drop_probe() -> void:
	own_probe = false; _set_mirror(); apply_look()

func _set_mirror() -> void:
	for n: VisualInstance3D in high.find_children("*", "VisualInstance3D", true, false):
		if n.layers & CAR_LAYER: n.layers = (n.layers & ~CAR_LAYERS) | CAR_LAYER | (MIRROR_OWN if own_probe else MIRROR_OTHERS)

## "Reflect scenery": a ReflectionProbe at the car (see CAR_LAYER), rendered at PROBE_HZ (_update_probe).
func _set_probe(on: bool) -> void:
	if on == (probe != null): return
	if not on:
		probe.queue_free(); probe = null
		reflections.queue_free(); reflections = null
		_set_metal_sky(); return
	probe = make_probe("scenery_probe", MIRROR_OWN); probe_wait = 0.0
	probe.cull_mask |= CarReflections.STAND_IN_LAYER
	add_child(probe)
	if is_inside_tree(): probe.global_position = to_global(Vector3(0, PROBE_HEIGHT, 0))
	reflections = CarReflections.new(self); add_child(reflections)
	_set_metal_sky()

## A probe of the scenery around this car, without any car, for the meshes on the layers `mirror`.
func make_probe(nm: String, mirror: int) -> ReflectionProbe:
	var p := ReflectionProbe.new(); p.name = nm
	p.size = PROBE_SIZE; p.top_level = true
	p.update_mode = ReflectionProbe.UPDATE_ONCE
	p.max_distance = PROBE_MAX_DISTANCE
	p.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
	p.cull_mask = 0xFFFFF & ~CAR_LAYER & ~Cockpit.PROBE_LAYERS & ~CarLights.GLARE_LAYER & ~RemasteredMaterial.DETAIL_LAYER   # no per-view glare / fog cones
	if sky_dome != null: p.cull_mask |= METAL_SKY_LAYER
	p.reflection_mask = mirror
	p.blend_distance = 0.0
	return p

## The sky dome (METAL_SKY_LAYER) of this car's probe: without "Metallic base" the probe is as ever.
func _set_metal_sky() -> void:
	var dome := metal_k() > 0.0 and probe != null
	for p: ReflectionProbe in [probe, reflections.others if reflections != null else null]:
		if p != null: p.cull_mask = (p.cull_mask & ~METAL_SKY_LAYER) | (METAL_SKY_LAYER if dome else 0)
	if dome and sky_dome == null:
		sky_dome = MeshInstance3D.new(); sky_dome.name = "sky_dome"; sky_dome.top_level = true
		var bm := BoxMesh.new(); bm.size = Vector3(2, 2, 2); sky_dome.mesh = bm
		sky_dome.layers = METAL_SKY_LAYER; sky_dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sky_dome.gi_mode = GeometryInstance3D.GI_MODE_DISABLED; sky_dome.ignore_occlusion_culling = true
		sky_dome.extra_cull_margin = 16.0          # the others' probe stands up to a few metres off (it renders in other frames)
		sky_dome.material_override = ShaderMaterial.new()
		add_child(sky_dome)
		_update_sky_dome()
	elif not dome and sky_dome != null:
		sky_dome.queue_free(); sky_dome = null

## A sky shader's code as a mesh shader for the sky dome: the same picture, drawn at the far plane (reversed z: just above
## 0) around the probe, then the blue taken out by metal_dome_k.
static func dome_code(sky_code: String) -> String:
	var body := sky_code.replace("shader_type sky;", "").replace("void sky() {", "void fragment() {\n\tvec3 EYEDIR = normalize(dome_dir);\n\tvec3 dome_col = vec3(0.0);")
	body = body.replace("COLOR", "dome_col").replace("AT_CUBEMAP_PASS", "false").strip_edges()
	body = body.trim_suffix("}") + "	ALBEDO = mix(dome_col, metal_sky_col(dome_col), metal_dome_k * metal_sky_w(dome_col));\n}\n"
	return "shader_type spatial;\nrender_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;\n" + METAL_SKY_GLSL + """
uniform float metal_dome_k = 0.0;     // "Metallic base"
varying vec3 dome_dir;
void vertex() {
	dome_dir = VERTEX;
	POSITION = PROJECTION_MATRIX * vec4((VIEW_MATRIX * vec4(VERTEX, 0.0)).xyz, 1.0);
	POSITION.z = 1e-6 * POSITION.w;
}
""" + body

## The dome's picture and strength as the sky is now (its material's uniforms); hidden under a sky without a shader material
## (the test ground).
func _update_sky_dome() -> void:
	sky_dome.visible = sky_material != null
	if not sky_dome.visible: return
	var m := sky_dome.material_override as ShaderMaterial
	var code := dome_code(sky_material.shader.code)
	if m.shader == null or m.shader.code != code: m.shader = _shader(code)
	for u: Dictionary in sky_material.shader.get_shader_uniform_list():
		var v: Variant = sky_material.get_shader_parameter(u.name)
		if v != null and m.get_shader_parameter(u.name) != v: m.set_shader_parameter(u.name, v)
	m.set_shader_parameter("metal_dome_k", metal_k())
	m.set_shader_parameter("metal_sky", METAL_SKY); m.set_shader_parameter("metal_sky_gain", METAL_SKY_GAIN)

## The probe renders at about PROBE_HZ, not every drawn frame: it is top level and stays where it was rendered;
## on a due frame it moves to the car and renders in full that frame (UPDATE_ALWAYS), on the others it is in
## UPDATE_ONCE and does not move, so Godot has nothing to redraw (Godot 4.5 renderer_scene_cull.cpp: a probe is
## queued when its transform or settings changed (dirty) or while it is in UPDATE_ALWAYS; ALWAYS renders all six
## faces at once, ONCE one step per frame).
## The other cars' probe (CarReflections.others) the same way, never in the same frame: if both are due, the one that waited longer.
func _update_probe(dt: float) -> void:
	if own_probe:
		var o := reflections.others if reflections != null else null
		dome_at = Vector4.ZERO if o == null or sky_dome == null else Vector4(o.global_position.x, o.global_position.y, o.global_position.z, 1.0)
	elif metal_k() > 0.0 and dome_set != dome_at:
		dome_set = dome_at
		for l: Array in look: (l[0] as ShaderMaterial).set_shader_parameter("dome_box", dome_at)
	if probe == null: return
	var at := to_global(Vector3(0, PROBE_HEIGHT, 0))
	reflections.step(dt, at)
	var others := reflections.others
	probe_wait -= dt
	var theirs := others != null and reflections.others_wait <= 0.0 and (probe_wait > 0.0 or reflections.others_wait < probe_wait)
	var ours := probe_wait <= 0.0 and not theirs
	if ours:
		probe_wait = maxf(probe_wait + 1.0 / PROBE_HZ, 0.0)
		reflections.due()
	elif theirs: reflections.others_wait = maxf(reflections.others_wait + 1.0 / CarReflections.OTHERS_HZ, 0.0)
	_render_probe(probe, ours, at)
	if others != null: _render_probe(others, theirs, at)
	if sky_dome != null and ours:
		sky_dome.global_position = at
		_update_sky_dome()

static func _render_probe(p: ReflectionProbe, now: bool, at: Vector3) -> void:
	if now: p.global_position = at
	var mode := ReflectionProbe.UPDATE_ALWAYS if now else ReflectionProbe.UPDATE_ONCE
	if p.update_mode != mode: p.update_mode = mode

## Per drawn frame: body lean, steering, wheel roll and brake lights from the
## car's state. Wheel speed: the road speed (+0x68) for free wheels, the engine's road speed (+0x6c, above it while
## the wheels spin) for the driven axle, 0 while the axle is locked (0x3f56c). In the air the wheels keep that speed.
func update(car: CarModel, dt: float) -> void:
	# body lean (0x66dd9): the game draws the whole model, wheels included, with pitch + lean +0x369 and roll + 3/4
	# of lean +0x365 (the body shake is already in the parent's basis). Here that pose is the target of the
	# suspension spring, which tilts only the sprung part (SPRING_HZ). Game angles are the negated Reloaded ones.
	var u := CarModel.ANGLE_UNIT
	@warning_ignore("integer_division")
	var roll_lean := car.lean_roll - car.lean_roll / 4
	_landing(car, dt)
	_update_probe(dt)
	_suspension(Vector2(car.lean_pitch / 65536.0 * u, -roll_lean / 65536.0 * u), dt)
	var lit := car.brake_pos > tail_pedal
	if lit != brake_lit:
		brake_lit = lit
		for t: Array in tail:
			(t[0] as ShaderMaterial).set_shader_parameter("albedo_tex", t[2] if lit else t[1])
	var turn_f := deg_to_rad(clampf(car.steer_eff * 360.0 / 256.0, -STEER_MAX_DEG, STEER_MAX_DEG))   # front axle angle, positive = left, drawn at most 35°
	var fd := float(car.p.get("front_drive", 0.0))
	for k in wheels:
		var w: Dictionary = wheels[k]
		var front: bool = w.front
		var driven := fd > 0.0 if front else fd < 1.0
		var locked := car.on_ground and (car.locked_f if front else car.locked_r)
		var v := 0.0 if locked else (car.v_engine if driven else car.v_long)
		var da := v / float(w.radius) * dt
		w.angle = fposmod(float(w.angle) + da, TAU)
		(w.spin as Node3D).rotation.x = w.angle          # +x = left: positive turns the top forward
		var deg := rad_to_deg(absf(da))
		var mat := w.mat as ShaderMaterial
		mat.set_shader_parameter("blur", smoothstep(WHEEL_BLUR_FROM_DEG, WHEEL_BLUR_FULL_DEG, deg))
		for t: MeshInstance3D in w.get("glb_tyres", []): t.set_instance_shader_parameter("tyre_blur", mat.get_shader_parameter("blur"))   # CarGlb
		if w.has("glb_rims"): RimBlur.update(w.glb_rims, mat.get_shader_parameter("blur"))
		(w.pivot as Node3D).rotation.y = turn_f if front else 0.0

## The sprung part's rotation for the spring angles `a` (x pitch about +x, y roll about +z, as drawn).
static func _lean_basis(a: Vector2) -> Basis:
	return Basis(Vector3.RIGHT, a.x) * Basis(Vector3.BACK, a.y)

## The speed that gives an underdamped spring (frequency `hz`, damping `zeta`) at rest a first swing of `peak`.
static func _kick(peak: float, hz: float, zeta: float) -> float:
	var w := TAU * hz; var a := zeta * w; var wd := w * sqrt(1.0 - zeta * zeta)
	return peak * w * exp(a * atan2(wd, a) / wd)

## The exact step over `dt` of x'' = w² (target - x) - 2 zeta w x' (target held), per component; returns [x, v].
static func _spring_step(x0: Variant, v0: Variant, target: Variant, hz: float, zeta: float, dt: float) -> Array:
	var w := TAU * hz; var a := zeta * w; var wd := w * sqrt(1.0 - zeta * zeta)
	var e := exp(-a * dt); var c := cos(wd * dt); var s := sin(wd * dt)
	var x: Variant = x0 - target; var v: Variant = v0
	var b: Variant = (v + x * a) / wd               # x(t) = e^-at (x0 cos wd t + b sin wd t)
	return [target + (x * c + b * s) * e, ((b * wd - x * a) * c - (x * wd + b * a) * s) * e]

## One drawn frame of the heave (see HEAVE_HZ): droop target in the air, the wheels never below the road, the
## landing kick from the descent speed and the pitch kick from the game's landing snap. Clamped in _suspension().
func _landing(car: CarModel, dt: float) -> void:
	if dt <= 0.0: return
	var cl := car.render_clearance()
	var air := cl > AIR_EPS; var was_air := clear_prev > AIR_EPS
	var r := _spring_step(heave.x, heave.y, DROOP_MAX if air else 0.0, HEAVE_HZ, HEAVE_ZETA, dt)
	heave = Vector2(r[0], r[1])
	var rate := (cl - clear_prev) / dt
	if air or was_air:
		if heave.x > cl: heave = Vector2(cl, minf(heave.y, rate))    # the tyres on the road, the body comes down
		if was_air and not air:
			land_speed = maxf(maxf(fall_rate, -rate), 0.0)
			heave.y = -_kick(LAND_COMPRESS * land_speed, HEAVE_HZ, HEAVE_ZETA)
	fall_rate = maxf(fall_rate, -rate) if air and rate < 0.0 else 0.0     # the fastest descent since the apex
	clear_prev = cl
	# the game snaps pitch to the road on a landing after more than 10 ticks (air_ticks -2): kick the pitch spring
	if car.air_ticks > 0: air_pitch = car.pitch
	elif car.air_ticks < 0 and not is_nan(air_pitch):
		spring[1].x += _kick(LAND_PITCH * (car.pitch - air_pitch), SPRING_HZ, SPRING_ZETA)
		air_pitch = NAN
	elif car.air_ticks == 0: air_pitch = NAN

## One drawn frame of the suspension: the pitch/roll spring (_spring_step) towards the game's lean, its travel limit
## (see SPRING_HZ), the heave clamped to the travel the pose leaves (see HEAVE_HZ), then the pose of the sprung part
## and the wheels (droop).
func _suspension(target: Vector2, dt: float) -> void:
	var r := _spring_step(spring[0], spring[1], target, SPRING_HZ, SPRING_ZETA, dt)
	spring[0] = r[0]; spring[1] = r[1]
	# travel limit: scale the pose back until no wheel's body point leaves its travel
	var ang: Vector2 = spring[0]
	var bs := _lean_basis(ang)
	var k := 1.0
	for t: Array in travel:
		var q: Vector3 = t[0]
		var dy := (sprung_pivot + bs * (q - sprung_pivot)).y - q.y
		if dy < -float(t[1]): k = minf(k, float(t[1]) / -dy)
		elif dy > float(t[2]): k = minf(k, float(t[2]) / dy)
	if k < 1.0:
		ang *= k; spring[0] = ang; spring[1] = Vector2.ZERO
		bs = _lean_basis(ang)
	# heave: what every wheel's travel leaves beside the pose (h = 0 always fits)
	var lo := -INF; var hi := INF
	for t: Array in travel:
		var q: Vector3 = t[0]
		var dy := (sprung_pivot + bs * (q - sprung_pivot)).y - q.y
		lo = maxf(lo, -float(t[1]) - dy); hi = minf(hi, float(t[2]) - dy)
	if travel.is_empty(): lo = 0.0; hi = 0.0
	if heave.x < lo or heave.x > hi:
		heave = Vector2(clampf(heave.x, minf(lo, 0.0), maxf(hi, 0.0)), 0.0)
	# the wheels hang below the body by the extension in the air (the body stays where the physics puts it); on the
	# road they stay on it and the body moves
	wheel_drop = clampf(heave.x, 0.0, clear_prev) if clear_prev > AIR_EPS else 0.0
	for key in wheels:
		var wh: Dictionary = wheels[key]
		(wh.pivot as Node3D).position.y = (wh.centre as Vector3).y - wheel_drop
	var tf := Transform3D(bs, sprung_pivot - bs * sprung_pivot)
	if sprung != null: sprung.transform = tf.translated(Vector3(0, RIDE_LIFT + heave.x - wheel_drop, 0))

## Puts the suspension at rest (after a reset of the car).
func reset_suspension() -> void:
	spring = [Vector2.ZERO, Vector2.ZERO]
	heave = Vector2.ZERO; clear_prev = 0.0; fall_rate = 0.0; air_pitch = NAN; wheel_drop = 0.0; land_speed = 0.0
