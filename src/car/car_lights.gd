## Car lights (Reloaded only; the game has none, toolkit/docs/EXE.md "Lights in the tracks"): headlights, tail
## lights and brake lights of one car. Every knob: docs/LIGHTING.md "Car lights"; why: docs/GRAPHICS.md "Car lights".
##
## When: the headlights (and with them the tail lights) are on in the dark scenes (scene_light.gd LIGHT_SCENE "dark": every
## T variant, TR3, TR4, TR7) and in tunnels on every track like a real car's light sensor (auto_step: on after the car
## has been on tunnel nodes, TrackModes.TUNNEL, or under CL3's forest roof, mode 8, for head_on_delay (default
## HEAD_AUTO_ON_S), whatever the stretch's length; off after head_off_delay (HEAD_AUTO_OFF_S) on open nodes; faded over
## HEAD_AUTO_FADE_S), "Headlights" Auto / On / Off (--headlights=auto|on|off): target().
## Brake lights glow on every track while the brake pedal is above the car's tail_pedal (CarMesh.brake_lit).
##
## Lamps: data/lights/cars.json (our own measurement of the material maps and tail masks, verify/car_lights.gd --write):
## per car the left front lamp and the left tail lamp (model frame, metres, x = left; the right lamp is mirrored),
## the lens glow radius and class. The lights hang in a rig that follows the body's sprung part (pitch and roll of
## the suspension), not under the body node: that is hidden in the views from the driver's seat, the beams must stay.
##
## Front: two SpotLight3D (`spots`: the player's car and the AI opponent, opponent.gd), warm white, with a projector texture that shapes a low beam
## (beam_profile: a horizontal cut-off just below the lamp's horizon, the hot spot under it, a dimmer foreground and a
## wide spread). They sit HEAD_AHEAD in front of the body's front-most vertex, so the own car is behind them: it can
## neither shadow nor catch its own beams. Shadows: casters are the CAR_LAYER (the other cars) and
## HEAD_SHADOW_LAYER: the 3D roadside models and the two-sided bitmaps (main.gd _collect_props adds the layer) and,
## for the one-plane bitmaps, up to PROP_SHADOWS shadow-only copies turned to face the lamps (update_prop_shadows:
## the sun-facing copies of the sun shadow are edge-on to a light from ahead; the player's car only: `prop_shadows`).
## The track itself does not cast (no
## acne on the road at grazing angles; walls do not shadow the beams). The sun ignores HEAD_SHADOW_LAYER.
## Lens glow: the lamp's texels (class `cls` within `r` of the lamp, CarMesh head_ps) glow LENS_GLOW (bloom) × "Headlight
## glare" (head_glare), not × "Headlight strength" (that is the beams on the road only).
## Glare (`glare`, GLARE_SHADER): one additive quad per head lamp, placed per view in the vertex shader at the lens: a hot
## core (HDR, feeds the bloom) and a soft halo, both with a smallest size in pixels (far cars stay a clear point), full
## when the camera looks into the beam, a dim wide part to about 88°, nothing from behind; hidden softly by whatever
## stands in front of the lens (the depth texture at the lens, a few taps; no depth test, so the quad is not clipped by
## the own body or the road); faded by the haze, the halo wider in fog. Hidden with the body (the views from the seat).
## Beam in fog (`cone`, CONE_SHADER): one additive cone per head lamp from the lens, BEAM_LEN m, a low beam's spread,
## aimed BEAM_TILT_DEG down; the light a view ray picks up crossing it (analytic, as lighthouse.gd's beam), brightest at
## the lamp, cut by the scene only where it stands in front of the lit chord (the own body behind the lens does not), × a forward-scatter
## phase (strong from the side and front, BEAM_BACK seen from behind: no wall of mist in the chase view), × fog_sat of
## the haze density (`haze`, main.gd: SceneLight.haze_now; 0 = no cone). Both on GLARE_LAYER (not in the probes).
## Rear: the tail mask texels (palette index 254) glow TAIL_GLOW with the lights on and BRAKE_GLOW while braking
## (bloom above GLOW_HDR_THRESHOLD 1.3), plus one red SpotLight3D behind the car pointing back and down (no shadow),
## REAR_TAIL / REAR_BRAKE. All states fade over FADE_TIME.
## Other cars (the AI opponent: opponent.gd owns its own CarLights, same statics, its own Auto state): their beams fade
## out between LIGHT_DIST.x and .y m from the camera and cast shadows only within OTHER_SHADOW_DIST (beam_lod,
## other_shadow; the road traffic's too, traffic_lights.gd); they get no lamp-facing prop copies (the player's copies,
## turned to the player's lamps, cast into theirs too); their fog cones fade out earlier (beam_fog_lod: BEAM_LOD; the
## road traffic's: LIGHT_DIST), their glare stays at any distance.
class_name CarLights
extends Node3D

const DATA := GamePaths.LIGHTS + "/cars.json"
const HEAD_SHADOW_LAYER := 1 << 18      # render layer 19: what casts into the beams (see above), ignored by the sun
const HEAD_COLOR := Color(1.0, 0.92, 0.8)       # warm white (halogen)
const HEAD_ROAD := 6.0                  # irradiance on the evenly lit road stretch (NEAR ... ) per lamp at "Headlight strength" 1
const HEAD_RANGE := 65.0                # m, default of "Headlight range" (the owner, 2026-12-11, was 60) (spot_range; the pattern reaches out to it)
const HEAD_RANGE_MIN := 30.0
const HEAD_RANGE_MAX := 120.0
const HEAD_ANGLE := 40.0                # half angle (spot_angle): the pattern's spread, a low beam is wide
const HEAD_ANGLE_ATT := 4.0             # spot_angle_attenuation: flat, the projector shapes the cone
const HEAD_DECAY := 1.0                 # spot_attenuation (distance exponent); the pattern compensates the road's
const HEAD_AHEAD := 0.05                # m in front of the body's front-most vertex (the own car never in the beam)
## Scattering of the car's lamps in the volumetric fog (light_volumetric_fog_energy; only where a scene has one,
## SceneLight vol_fog): Godot's default 1.0 made the high-energy low beams a bright wall of mist in front of the car
## that drowned the street lamps' bells (TR3 forest, 2026-12-10), so the beams only hint at their cone.
const HEAD_VOL_FOG := 0.15
const REAR_VOL_FOG := 0.3
const HEAD_SPECULAR := 0.45            # light_specular: props and cars; also the track shader's mark of a headlight
										# (track_material.gd TRACK_SHADER light(), HEAD_MARK): no other light may use this value
## Headlights on the track (track_material.gd TRACK_SHADER light(); the props and cars keep their own physical materials):
## the incidence cos is held at HEAD_K or above (the beam pattern compensates only that, not the true grazing angle
## of 1 ... 2 deg: a facet tilted by 1 deg no longer doubles or halves the light), fades in over HEAD_ONSET (cos;
## faces turned away from the lamps go dark, softly), and is capped at HEAD_CAP × the value of a level face at the
## same spot (max(elevation of the lamp, HEAD_K)): banks, barriers and walls facing the lamps get at most HEAD_CAP ×
## the road's light. Lambert, no specular. HEAD_WHITE: a soft knee on what one lamp adds to a track pixel (albedo ×
## light, brightest channel, o -> HEAD_WHITE × (1 - exp(-o / HEAD_WHITE))): the track textures put white paint (0.9)
## next to asphalt of 0.01 ... 0.1 (TR4's night textures 0.01 ... 0.03), so a road lit enough to see would blow the
## lines out; with the knee both lamps add at most 2 × HEAD_WHITE (below the bloom threshold 1.3), the asphalt stays
## almost linear (-5 % at o = 0.06, -14 % at o = 0.18).
const HEAD_K := 0.1
const HEAD_ONSET := Vector2(-0.035, 0.005)
const HEAD_CAP := 3.0
const HEAD_WHITE := 0.6
## Headlights on cars (car_mesh.gd CAR_LIGHT_GLSL, docs/LIGHTING.md 1.8): the car bodies and tyres get the beams with
## Lambert capped at car_head × what a level face at the same spot gets (the HEAD_CAP rule of the track, with its own
## knob) and the HEAD_WHITE knee. HEAD_CAR = the default of "Headlights on cars" (--headlightcars=<k>, 0 ...
## HEAD_CAR_MAX; HEAD_CAR_MAX = about uncapped: 1 / HEAD_K).
const HEAD_CAR := 10.0                 # the owner, 2026-12-17 (was 3 = HEAD_CAP): the HEAD_WHITE knee alone tames the cars
const HEAD_CAR_MAX := 10.0
const HEAD_SHADOW_BIAS := 0.03
const HEAD_SHADOW_NORMAL_BIAS := 1.0
const HEAD_SHADOW_BLUR := 1.0
## Beam pattern (beam_profile): elevations in degrees below the lamp's horizon. CUT: the cut-off line (left of the
## axis; right of it rising by CUT_RISE over CUT_RISE_W degrees, the kerb side of a right-hand-traffic beam), SPILL:
## what is left above it; the road profile: the road at distance d (lamp height h) is lit as ROAD(d) between NEAR and
## FAR m (ramps in from 0 below NEAR_0, falls to FAR_K at FAR), the pattern divides out the track shader's incidence
## (max(h / d, HEAD_K)) and the distance falloff, so the road is evenly lit before it fades.
const CUT_DEG := 0.1
const CUT_SOFT_DEG := 0.25
const CUT_RISE_DEG := 1.0
const CUT_RISE_W_DEG := 12.0
const SPILL := 0.03
const NEAR_0 := 1.0
const NEAR := 4.0
const FAR := 40.0
const FAR_K := 0.35
const SPREAD_DEG := 28.0                # sideways falloff (gaussian sigma) of the pattern
const SPREAD_WIDE := 0.45               # a wide, dim part to the sides (sigma 2 × SPREAD_DEG)
const PROFILE_W := 128
const PROFILE_H := 512
const LENS_COLOR := Color(1.0, 0.95, 0.85)
const LENS_GLOW := 2.0                  # emission of the lit lenses at "Headlight glare" 1 (× 0.6 ... 1 by the texel: at / above the bloom threshold)
const TAIL_GLOW := 1.8                  # tail lamps with the lights on, × the car's tail_on colour: blooms weakly
const BRAKE_GLOW := 3.5                 # brake lights, every track: clear bloom
const REAR_COLOR := Color(1.0, 0.06, 0.03)
const REAR_TAIL := 0.5                  # red light on the road behind the car with the tail lights on
const REAR_BRAKE := 2.5                 # ... while braking
const REAR_RANGE := 7.0
const REAR_ANGLE := 65.0
const REAR_PITCH_DEG := 30.0            # aimed back and this far down
const REAR_AHEAD := 0.05                # m behind the rear-most vertex
const FADE_TIME := 0.12                 # s, on / off and brake fades
const PROP_SHADOWS := 48                # one-plane bitmaps with a lamp-facing shadow copy at once
const PROP_SHADOW_NODES := 20           # road nodes ahead searched for them (node spacing 4.5 ... 7.8 m)
## Every beam keeps shadow_enabled ON, also where it shall cast no shadow: Godot projects light_projector (the beam
## pattern) with the light's shadow matrix, which is only set while the light has a map in the shadow atlas. Without one
## the pattern is read through a leftover matrix: no beam on the road, or a wrong patch (until 2026-12-15 the beams of
## other cars popped up at OTHER_SHADOW_DIST, where their shadow was switched on). No shadow = opacity 0, no casters.
## Other cars' beams (other_shadow, not the player's) cast only within OTHER_SHADOW_DIST m of the camera (the player's
## car in the beams of an opponent behind it, a car passing close by), faded out over the last OTHER_SHADOW_FADE m
## (shadow_opacity, no pop). Farther the beams still light, without shadows. 0 = never.
const OTHER_SHADOW_DIST := 120.0
const OTHER_SHADOW_FADE := 30.0
## m from the camera: other cars' beams on the road fade out between these (with them the traffic's fog cones and red
## road lights), also to bound the maps in the atlas.
const LIGHT_DIST := Vector2(200.0, 300.0)
## Glare (GLARE_SHADER, one quad per head lamp; docs/LIGHTING.md 1.8 "Glare"). Energies at "Headlight glare" 1 (×
## scene_head × amount): the core GLARE_CORE (HDR: it blooms) is a gaussian of radius GLARE_CORE_R m (not × the
## lens radius: data/lights/cars.json's r runs 0.05 ... 0.3, a chrome-housing lamp would get a big blob), the halo
## GLARE_HALO an exponential of radius GLARE_HALO_R (× 1 + GLARE_HAZE_WIDE × fog_sat in fog); neither drawn smaller
## than GLARE_CORE_PX / GLARE_HALO_PX pixels, where that clamp holds (far cars) the energy goes × sqrt(true / drawn
## size), at least GLARE_FAR_MIN. Direction (θ = angle between the lamp's axis and the lamp -> camera line): a
## gaussian of sigma GLARE_DEG plus GLARE_WIDE, faded out over GLARE_WIDE_DEG (0 from behind). Haze: × exp(-GLARE_HAZE
## × density × distance). Occlusion: the scene depth at the lens (5 taps GLARE_TAP_PX apart) against the lens' depth,
## hidden where the scene is more than GLARE_OCC_TOL m (+ GLARE_OCC_REL × distance) nearer, softly over as much again.
const GLARE_LAYER := 1 << 15            # render layer 16: glare and fog cones (the cockpit probe and the car's reflection probe skip it)
const GLARE_AHEAD := 0.03               # m in front of the lens
const GLARE_CORE := 6.0
const GLARE_HALO := 0.3
const GLARE_CORE_R := 0.07
const GLARE_HALO_R := 0.25
const GLARE_CORE_PX := 1.5
const GLARE_HALO_PX := 2.5
const GLARE_FAR_MIN := 0.15
const GLARE_DEG := 30.0
const GLARE_WIDE := 0.1
const GLARE_WIDE_DEG := Vector2(55.0, 88.0)
const GLARE_HAZE := 1.0
const GLARE_HAZE_WIDE := 1.0
const GLARE_TAP_PX := 2.0
const GLARE_OCC_TOL := 0.25
const GLARE_OCC_REL := 0.005
## Beam in fog (CONE_SHADER, one cone per head lamp; docs/LIGHTING.md 1.8 "Beam in fog"): BEAM_LEN m long, radius
## BEAM_R0 at the lens to BEAM_R1 at the end, aimed BEAM_TILT_DEG down. Energy BEAM_FOG × "Beam in fog" × fog_sat(haze
## density) × scene_head × amount; fog_sat(d) = 1 - exp(-(d / BEAM_FOG_REF)^BEAM_FOG_POW) (track haze 0.0006: 0.06,
## TR4 0.0025: 0.39, CL3 forest 0.0035: 0.56, TR3 valley 0.010: 0.98). Seen from behind (the view ray along the beam)
## × BEAM_BACK, rising to 1 from the side on (forward scattering); along it (1 - a)² / (1 + BEAM_FALL × a) (a = 0 at
## the lens ... 1 at the end: the light spreads over a growing cross-section); near the camera faded over BEAM_NEAR m.
## No depth test: × the share of the ray's lit chord (its stretch inside the cone) that lies in front of the scene's
## depth, softened over at least BEAM_SOFT m, so the road, walls and cars cut it softly while the car's own body right
## behind the lens leaves the start alone (a fade by the hull's depth faded the first metre away: a gap at the lamp).
## The opponents' cones fade out between BEAM_LOD.x and .y m from the camera.
const BEAM_LEN := 16.0
const BEAM_R0 := 0.1
const BEAM_R1 := 2.6
const BEAM_TILT_DEG := 5.0
const BEAM_FOG := 0.4
const BEAM_FOG_REF := 0.004
const BEAM_FOG_POW := 1.5
const BEAM_BACK := 0.08
const BEAM_FALL := 8.0
const BEAM_NEAR := Vector2(2.0, 8.0)
const BEAM_SOFT := 0.6
const BEAM_LOD := Vector2(60.0, 90.0)
const BEAM_SEGMENTS := 16               # around the cone mesh (the profile is analytic per pixel)

const GLARE_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, depth_test_disabled, shadows_disabled, fog_disabled, skip_vertex_transform;
uniform vec3 color : source_color;
uniform float core = 0.0;
uniform float halo = 0.0;
uniform float core_r = 0.07;
uniform float halo_r = 0.25;
uniform vec2 min_px = vec2(1.5, 2.5);
uniform float far_min = 0.15;
uniform float lobe_deg = 30.0;
uniform float wide = 0.1;
uniform vec2 wide_deg = vec2(55.0, 88.0);
uniform float fog_k = 0.0;          // haze density × GLARE_HAZE
uniform float fog_wide = 0.0;       // halo radius × (1 + this)
uniform float tap_px = 2.0;
instance uniform float amp = 1.0;   // per quad: traffic_lights.gd (its cars share the materials); 1 for the racers
uniform vec2 occ = vec2(0.25, 0.005);
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
varying float w_core;
varying float w_halo;
varying float rc;
varying float rh;
varying float rq;
varying vec3 lamp;                  // the lens (view space; the quad's origin)
void vertex() {
	vec3 c = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 ax = normalize(mat3(MODELVIEW_MATRIX) * vec3(0.0, 0.0, 1.0));    // the lamp's axis (the car's +z)
	float dist = max(length(c), 1e-3);
	float th = degrees(acos(clamp(dot(ax, -c / dist), -1.0, 1.0)));     // 0 = looking into the beam
	float lobe = (exp(-(th / lobe_deg) * (th / lobe_deg)) + wide) * (1.0 - smoothstep(wide_deg.x, wide_deg.y, th));   // 0 from behind
	float mpp = 2.0 * max(-c.z, 0.05) / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);   // m per pixel at the lens
	rc = max(core_r, min_px.x * mpp);
	float h0 = halo_r * (1.0 + fog_wide);
	rh = max(h0, min_px.y * mpp);
	float far = clamp(sqrt(core_r / rc), far_min, 1.0);
	float k = lobe * far * exp(-fog_k * dist) * amp;
	w_core = core * k; w_halo = halo * k;
	rq = 5.0 * rh;
	lamp = c;
	VERTEX = c + vec3(VERTEX.xy * 2.0 * rq, 0.0);
}
void fragment() {
	// occlusion: the scene's depth at the lens against the lens' own (a few taps: soft at edges)
	vec4 cp = PROJECTION_MATRIX * vec4(lamp, 1.0);
	vec2 luv = cp.xy / cp.w * 0.5 + 0.5;
	float lz = -lamp.z;
	float tol = occ.x + occ.y * lz;
	vec2 px = tap_px / VIEWPORT_SIZE;
	float vis = 0.0;
	for (int i = 0; i < 5; i++) {
		vec2 o = i == 0 ? vec2(0.0) : (i == 1 ? vec2(1.0, 0.0) : (i == 2 ? vec2(-1.0, 0.0) : (i == 3 ? vec2(0.0, 1.0) : vec2(0.0, -1.0))));
		vec2 u = luv + o * px;
		if (u.x < 0.0 || u.y < 0.0 || u.x > 1.0 || u.y > 1.0) { vis += 1.0; continue; }
		float d = texture(depth_tex, u).r;
		vec4 v = INV_PROJECTION_MATRIX * vec4(u * 2.0 - 1.0, d, 1.0);
		float scene = d <= 1e-7 ? 1e6 : -v.z / v.w;                     // reversed z: 0 = the sky
		vis += smoothstep(lz - 2.0 * tol, lz - tol, scene);
	}
	vis *= 0.2;
	float r = length(UV - 0.5) * 2.0 * rq;
	float a = w_core * exp(-(r * r) / (rc * rc)) + w_halo * exp(-r / rh) * (1.0 - smoothstep(0.6 * rq, rq, r));
	ALBEDO = color * a * vis;
}
"""

const CONE_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, depth_test_disabled, shadows_disabled, fog_disabled;
uniform vec3 color : source_color;
uniform float energy = 0.0;
uniform float fog_k = 0.0;          // haze density: the light's own fade towards the camera
uniform float beam_len = 16.0;
uniform float r0 = 0.1;
uniform float r1 = 2.6;
uniform float back = 0.08;
uniform float fall = 8.0;
uniform vec2 near_fade = vec2(1.0, 4.0);
uniform float soft_m = 0.6;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
void fragment() {
	// as lighthouse.gd BEAM_SHADER: the radial profile at the view ray's closest approach to the axis (front and back
	// face each add half: no depth test, both always drawn); the axis is the node's +z (its origin = the lens)
	vec3 axis_o = MODEL_MATRIX[3].xyz;
	vec3 axis_d = normalize(MODEL_MATRIX[2].xyz);
	vec3 ro = INV_VIEW_MATRIX[3].xyz;
	vec3 rd = normalize((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz - ro);
	vec3 w0 = ro - axis_o;
	float b = dot(rd, axis_d); float dd = dot(rd, w0); float e = dot(axis_d, w0);
	float den = max(1.0 - b * b, 1e-5);
	float tr = max((b * e - dd) / den, 0.0);
	float sa = e + b * tr;
	float along = sa / beam_len;
	float al = clamp(along, 0.0, 1.0);
	float dist_ax = length(ro + rd * tr - (axis_o + axis_d * sa));
	float rad = mix(r0, r1, al);
	float q = dist_ax / rad;
	float radial = max(1.0 - q * q, 0.0); radial *= radial;            // soft to the rim
	// along the beam: the light spreads over a growing cross-section (≈ 1 / (1 + fall × along)), and ends at beam_len
	float lon = (1.0 - al) * (1.0 - al) / (1.0 + fall * al) * smoothstep(0.0, 0.004, along) * step(along, 1.0);
	float phase = mix(back, 1.0, smoothstep(-0.9, 0.2, -b));           // -b = cos(beam, towards the camera)
	float dist = length(VERTEX);
	float d = texture(depth_tex, SCREEN_UV).r;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d, 1.0);
	float scene = d <= 1e-7 ? 1e6 : -v.z / v.w;
	// the share of the lit chord (the ray's stretch inside the cone, tr ± hc) in front of the scene: the road, walls
	// and cars cut it softly; the car's own body right behind the lens does not eat the start of the shaft (a fade by
	// the hull's depth did: the body is just behind the hull there)
	float t_scene = scene / max(dot(rd, -INV_VIEW_MATRIX[2].xyz), 1e-3);   // view depth -> distance along the ray
	float hc = sqrt(max(rad * rad - dist_ax * dist_ax, 0.0) / den);
	float soft = clamp((t_scene - (tr - hc)) / max(2.0 * hc, soft_m), 0.0, 1.0);
	float near = smoothstep(near_fade.x, near_fade.y, dist);
	ALBEDO = color * energy * 0.5 * radial * lon * phase * soft * near * exp(-fog_k * dist);
}
"""
## Auto in a day scene (auto_step): like a real car's light sensor, by the car's own segment (car +0x48: its node's
## mode, TrackModes.TUNNEL or the forest roof TrackModes.COVERED_EXTRA: car_in_tunnel) and game time (physics ticks), not the camera. On once the car has been on tunnel nodes
## for more than head_on_delay without a break, off once it has been on open nodes for more than head_off_delay
## (a short gap between two tunnels keeps them on); the switch fades over HEAD_AUTO_FADE_S. A short underpass passed
## quickly stays dark (24 m at 200 km/h: 0.43 s), every tunnel the car spends more than head_on_delay in lights up,
## whatever its length. Both delays are panel sliders (HEAD_AUTO_ON_S / _OFF_S = their defaults, 0 ...
## HEAD_AUTO_DELAY_MAX). Reset (track load, reset, teleport: auto_reset, or a jump of more than HEAD_AUTO_JUMP nodes):
## the state is taken from the node the car stands on, at once (a start inside a tunnel: on without the delay).
const HEAD_AUTO_ON_S := 0.5    # the author, 2026-12-07 (was 1.0)
const HEAD_AUTO_OFF_S := 0.5   # the author, 2026-12-07 (was 2.0)
const HEAD_AUTO_DELAY_MAX := 3.0       # s, slider / CLI range of both delays (0 ... this)
const HEAD_AUTO_FADE_S := 0.2
## Beams under a roof (2026-12-17, docs/LIGHTING.md 1.8 "Beams under a roof"): while the car's sensor (auto_on, the
## same switch with the same delays as Auto, but read in every mode: On too) says it is under a roof (tunnel modes or
## CL3's forest), the beams' energy is × head_roof ("Beams under a roof", --headlightroof=<k>, 1 ... HEAD_ROOF_MAX; a
## LIGHT_SCENE field "head_roof" replaces it in that scene: scene_roof), faded in / out over HEAD_ROOF_FADE_S
## (roof_amount). Only the beams (road, scenery and cars they light), not the lens glow, glare or fog cones.
const HEAD_ROOF := 2.5
const HEAD_ROOF_MAX := 4.0
const HEAD_ROOF_FADE_S := 0.5
const HEAD_AUTO_JUMP := 8               # nodes between two updates: a teleport (a car at 300 km/h does 1 ... 2 per frame)

enum {AUTO, ON, OFF}
static var mode := AUTO                 # "Headlights" (--headlights=auto|on|off)
static var head_strength := 0.35        # (2026-12-17 with "Headlights on cars"; the owner 2026-12-11 0.15, was 0.25) "Headlight strength" (--headlightstrength=<k>, 0 ... 2): the beams on the road
static var car_head := HEAD_CAR         # "Headlights on cars" (--headlightcars=<k>, 0 ... HEAD_CAR_MAX): the beams' cap on car bodies
static var head_roof := HEAD_ROOF       # "Beams under a roof" (--headlightroof=<k>, 1 ... HEAD_ROOF_MAX)
static var scene_roof := -1.0           # LIGHT_SCENE "head_roof" of the scene (SceneLight.apply), < 0 = none: head_roof
static var head_glare := 1.0            # "Headlight glare" (--headlightglare=<k>, 0 ... 2): glare and lens glow
static var beam_fog := 1.0              # "Beam in fog" (--beamfog=<k>, 0 ... 2, 0 = off): the cones in fog
static var haze := 0.0                  # the haze density now (SceneLight.haze_now at the camera; main.gd _car_lights every frame)
static var head_range := HEAD_RANGE     # "Headlight range" (--headlightrange=<m>)
static var head_on_delay := HEAD_AUTO_ON_S    # "Headlights on delay" (--headlightondelay=<s>, 0 ... 3): Auto only
static var head_off_delay := HEAD_AUTO_OFF_S  # "Headlights off delay" (--headlightoffdelay=<s>, 0 ... 3): Auto only
static var tail_strength := 1.3         # (the owner, 2026-12-17, was 1.7; 2026-12-11 2.0) "Tail light glow" (--tailglow=<k>, 0 ... 2): tail glow and the red road light
static var brake_strength := 1.35       # "Brake light glow" (--brakeglow=<k>, 0 ... 2): brake glow and its road light
static var _data := {}                  # data/lights/cars.json

var mesh: CarMesh
var spots := true                       # real headlight beams (the player's car)
var lamp := {}                          # this car's entry of data/lights/cars.json
var scene_head := 1.0                   # SceneLight LIGHT_SCENE "head" of the scene (SceneLight.apply): × beams and lens glow (T variants 0.5)
var amount := 0.0                       # headlights / tail lights 0 ... 1 (faded)
var brake := 0.0                        # brake lights 0 ... 1 (faded)
var head: Array[SpotLight3D] = []
var rear: SpotLight3D
var profile: ImageTexture
var beam_k := 0.0                       # spot energy per unit of road irradiance (the pattern's normalisation)
var prop_pool: Array[MeshInstance3D] = []
var prop_used := 0                      # copies placed in the last update_prop_shadows
var prop_cache := {}                    # prop node -> [centre, widest horizontal extent] at its rest pose (cache_prop; main.gd clears it with the track)
var warming := false                    # warm_up: every light, glare and cone shown at zero strength
var lens_glow := 0.0                    # as set on the car (verify)
var glare: Array[MeshInstance3D] = []   # per head lamp (GLARE_SHADER)
var cone: Array[MeshInstance3D] = []    # per head lamp (CONE_SHADER)
var glare_mat: ShaderMaterial
var cone_mat: ShaderMaterial
var glare_e := 0.0                      # glare energy factor as set (head_glare × scene_head × amount; verify)
var cone_e := 0.0                       # cone energy as set (verify)
var road_lod := 1.0                     # other cars: the beams' fade by the camera distance (beam_lod)
var cone_lod := 1.0                     # other cars: the cones' fade by the camera distance (beam_fog_lod)
static var _cone_mesh: ArrayMesh
static var _quad: QuadMesh
static var _glare_shader: Shader
static var _cone_shader: Shader
var tail_glow := 0.0
var tail_only := 0.0                    # the tail lights' part of tail_glow (not on the brake-only texels)
var auto_on := false                    # Auto's tunnel switch (auto_step), before the fade
var auto_amount := 0.0                  # ... faded over HEAD_AUTO_FADE_S: what target() gets in a day scene
var auto_t := 0.0                       # s of game time the car has been on the other kind of node than auto_on says
var roof_amount := 0.0                  # under a roof 0 ... 1: auto_on faded over HEAD_ROOF_FADE_S (any "Headlights" mode)
var auto_fresh := true                  # the next auto_step takes the state from the car's node at once
var auto_tick := -1                     # car tick count (CarModel.timer_ticks) of the last auto_update
var auto_node := -1                     # the car's node at the last auto_update

static func _file() -> Dictionary:
	if _data.is_empty() and FileAccess.file_exists(DATA):
		var js: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA))
		if typeof(js) == TYPE_DICTIONARY: _data = js
	return _data

## The lamps of every car (data/lights/cars.json "cars").
static func data() -> Dictionary: return _file().get("cars", {})

## The lamps of the traffic models (data/lights/cars.json "traffic"; traffic_lights.gd).
static func traffic_data() -> Dictionary: return _file().get("traffic", {})

## The headlights' target 0 ... 1: Off 0, On 1, Auto 1 in a dark scene, else `tunnel` (the car's auto_amount).
static func target(dark: bool, tunnel: float) -> float:
	if mode == ON: return 1.0
	if mode == OFF: return 0.0
	return 1.0 if dark else clampf(tunnel, 0.0, 1.0)

## Whether the car on segment `seg` is in a tunnel for Auto: the mode of its node is a tunnel mode (TrackModes.TUNNEL)
## or the forest roof (TrackModes.COVERED_EXTRA, mode 8: CL3's redwoods, nodes 428-635, 1241 m; the game's car flag
## +0x4ae counts it too). Only Auto's switch: the car's tunnel look, the tunnel light and the mirror stay on TUNNEL.
static func car_in_tunnel(road: TrackRoad, seg: int) -> bool:
	if road == null: return false
	var m := TrackModes.mode_at(road, seg)
	return TrackModes.is_tunnel(m) or m in TrackModes.COVERED_EXTRA

## Auto's state back to "unknown": the next auto_step takes it from the car's node at once (track load, reset, teleport).
func auto_reset() -> void:
	auto_fresh = true; auto_tick = -1; auto_node = -1

## Auto's tunnel switch, `dt` s of game time on: `in_tunnel` = the car is on a tunnel (or forest roof) node now (car_in_tunnel).
## On after more than head_on_delay on tunnel nodes, off after more than head_off_delay on open ones (live: a change
## mid-timer applies the new threshold), faded over HEAD_AUTO_FADE_S; after auto_reset the state of `in_tunnel` at
## once. Returns auto_amount.
func auto_step(dt: float, in_tunnel: bool) -> float:
	if auto_fresh:
		auto_fresh = false; auto_on = in_tunnel; auto_t = 0.0; auto_amount = 1.0 if in_tunnel else 0.0
		roof_amount = auto_amount
		return auto_amount
	if in_tunnel == auto_on: auto_t = 0.0
	else:
		auto_t += dt
		if auto_t > (head_on_delay if in_tunnel else head_off_delay) - 1e-6:
			auto_on = in_tunnel; auto_t = 0.0
	auto_amount = move_toward(auto_amount, 1.0 if auto_on else 0.0, dt / HEAD_AUTO_FADE_S)
	roof_amount = move_toward(roof_amount, 1.0 if auto_on else 0.0, dt / HEAD_ROOF_FADE_S)
	return auto_amount

## The beams' factor under a roof now: 1 in the open, "Beams under a roof" (or the scene's "head_roof") under one,
## smoothstep-faded by roof_amount.
func roof_factor() -> float: return roof_gain(roof_amount)

## The same for a roof amount 0 ... 1 (traffic_lights.gd: the road traffic's beams).
static func roof_gain(under: float) -> float:
	var k := scene_roof if scene_roof >= 0.0 else head_roof
	return lerpf(1.0, k, smoothstep(0.0, 1.0, under))

## Auto from the car (main.gd every frame): game time from its physics ticks (`ticks` = CarModel.timer_ticks, TICK per s;
## the pause and a stopped simulation stand still), the car's segment `seg` on `road`. A jump of more than
## HEAD_AUTO_JUMP nodes or ticks running backwards (a new car) count as a teleport (auto_reset). Returns auto_amount.
func auto_update(road: TrackRoad, seg: int, ticks: int) -> float:
	if road == null: auto_reset(); auto_amount = 0.0; roof_amount = 0.0; return 0.0
	var n := road.node(seg)
	if auto_node >= 0:
		var jump := absi(n - auto_node)
		if road.closed: jump = mini(jump, road.count - jump)
		if jump > HEAD_AUTO_JUMP: auto_reset()
	if auto_tick < 0 or ticks < auto_tick: auto_fresh = true
	var dt := float(ticks - auto_tick) / CarModel.TICK if not auto_fresh else 0.0
	auto_tick = ticks; auto_node = n
	return auto_step(dt, car_in_tunnel(road, seg))

static func vec(a: Variant, d := Vector3.ZERO) -> Vector3:
	return Vector3(a[0], a[1], a[2]) if a is Array and (a as Array).size() >= 3 else d

## The headlight constants for TrackMaterial.TRACK_SHADER (light()).
static func track_light_consts() -> String:
	# Godot hands a spot's or omni's light_specular × 2 to the shader (light_storage.cpp specular_amount)
	return "const float HEAD_MARK = %.6f;\nconst float HEAD_K = %.6f;\nconst float HEAD_CAP = %.6f;\nconst vec2 HEAD_ONSET = vec2(%.6f, %.6f);\nconst float HEAD_WHITE = %.6f;" % [
		2.0 * HEAD_SPECULAR, HEAD_K, HEAD_CAP, HEAD_ONSET.x, HEAD_ONSET.y, HEAD_WHITE]

## Builds the lights for car mesh `m` (null: none); `with_spots`: the headlight beams too; `prop_shadows`: with the
## lamp-facing prop copies (update_prop_shadows; the player's car only).
func setup(m: CarMesh, with_spots := true, prop_shadows := true) -> void:
	for c in get_children(): remove_child(c); c.queue_free()
	head.clear(); rear = null; prop_pool.clear(); prop_used = 0
	glare.clear(); cone.clear(); glare_mat = null; cone_mat = null; glare_e = 0.0; cone_e = 0.0
	mesh = m; spots = with_spots; amount = 0.0; brake = 0.0
	if m == null: return
	lamp = data().get(m.car_name, {})
	var bb := m.body_box
	var front: Dictionary = lamp.get("front", {})
	var tail: Dictionary = lamp.get("tail", {})
	# defaults for a car without an entry: the box's front / rear corners
	var fp := vec(front.get("pos"), Vector3(bb.size.x * 0.35, bb.position.y + bb.size.y * 0.35, bb.end.z - 0.1))
	var tp := vec(tail.get("pos"), Vector3(bb.size.x * 0.35, bb.position.y + bb.size.y * 0.5, bb.position.z + 0.1))
	fp = m.lamp_pos.get("front", fp); tp = m.lamp_pos.get("tail", tp)      # an own model's lamps (CarGlb)
	m.set_lamps(fp, float(front.get("r", 0.12)), CarMesh.MAT_CLASSES.find(str(front.get("cls", "light"))))
	if spots:
		var hl := maxf(fp.y, 0.2)
		var bp := beam_profile(hl)
		profile = bp[0]; beam_k = float(bp[1])
		for sx in [1.0, -1.0]:
			var s := make_head_spot(); s.name = "headlight_" + ("l" if sx > 0.0 else "r")
			s.position = Vector3(fp.x * sx, fp.y, maxf(fp.z, bb.end.z) + HEAD_AHEAD)
			s.light_projector = profile
			add_child(s); head.append(s)
		_setup_glare(Vector3(fp.x, fp.y, fp.z + GLARE_AHEAD))
		for i in (PROP_SHADOWS if prop_shadows else 0):
			var c := MeshInstance3D.new(); c.name = "head_shadow_%d" % i; c.top_level = true; c.visible = false
			c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY; c.layers = HEAD_SHADOW_LAYER
			add_child(c); prop_pool.append(c)
	rear = make_rear_spot(); rear.name = "rear_light"
	rear.position = Vector3(0, tp.y, minf(tp.z, bb.position.z) - REAR_AHEAD)
	add_child(rear)

## A headlight beam (hidden, unplaced, without its pattern `light_projector`: beam_profile); traffic_lights.gd too.
static func make_head_spot() -> SpotLight3D:
	var s := SpotLight3D.new()
	s.basis = Basis.looking_at(Vector3(0, 0, 1))            # -z of the light along the car's +z
	s.light_color = HEAD_COLOR; s.light_specular = HEAD_SPECULAR   # also the track shader's headlight mark
	s.light_volumetric_fog_energy = HEAD_VOL_FOG
	s.light_cull_mask = ~Cockpit.PROBE_SUN_LAYER & ~CarReflections.STAND_IN_LAYER   # not on the cockpit probe's "sun" quad (cockpit.gd) nor the mirrored cars
	s.spot_angle = HEAD_ANGLE; s.spot_angle_attenuation = HEAD_ANGLE_ATT; s.spot_attenuation = HEAD_DECAY
	s.shadow_enabled = true        # always: the pattern needs the map (OTHER_SHADOW_DIST)
	s.shadow_caster_mask = CarMesh.CAR_LAYER | HEAD_SHADOW_LAYER
	s.shadow_bias = HEAD_SHADOW_BIAS; s.shadow_normal_bias = HEAD_SHADOW_NORMAL_BIAS; s.shadow_blur = HEAD_SHADOW_BLUR
	s.visible = false
	return s

## The red light behind a car (hidden, unplaced); traffic_lights.gd too.
static func make_rear_spot() -> SpotLight3D:
	var s := SpotLight3D.new()
	s.basis = Basis.looking_at(Vector3(0, -sin(deg_to_rad(REAR_PITCH_DEG)), -cos(deg_to_rad(REAR_PITCH_DEG))))
	s.light_color = REAR_COLOR; s.light_specular = 0.2; s.light_volumetric_fog_energy = REAR_VOL_FOG
	s.light_cull_mask = ~Cockpit.PROBE_SUN_LAYER & ~CarReflections.STAND_IN_LAYER
	s.spot_range = REAR_RANGE; s.spot_angle = REAR_ANGLE; s.spot_angle_attenuation = 1.0
	s.shadow_enabled = false; s.visible = false
	return s

## The glare quads and fog cones at the left lens `p` (model frame, x mirrored for the right one):
## children of the rig (they follow the sprung body), their axis the rig's +z; one material each for both lamps.
func _setup_glare(p: Vector3) -> void:
	glare_mat = make_glare_mat(); cone_mat = make_cone_mat()
	for sx in [1.0, -1.0]:
		var at := Vector3(p.x * sx, p.y, p.z)
		var g := make_glare(glare_mat); g.name = "glare_" + ("l" if sx > 0.0 else "r"); g.position = at
		add_child(g); glare.append(g)
		var c := make_cone(cone_mat); c.name = "fog_cone_" + ("l" if sx > 0.0 else "r"); c.position = at
		add_child(c); cone.append(c)

## The glare's material with the headlamps' values (energies `core` / `halo` 0); traffic_lights.gd too.
static func make_glare_mat() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	if _glare_shader == null: _glare_shader = Shader.new(); _glare_shader.code = GLARE_SHADER
	m.shader = _glare_shader
	m.set_shader_parameter("color", HEAD_COLOR)
	m.set_shader_parameter("core_r", GLARE_CORE_R); m.set_shader_parameter("halo_r", GLARE_HALO_R)
	m.set_shader_parameter("min_px", Vector2(GLARE_CORE_PX, GLARE_HALO_PX))
	m.set_shader_parameter("far_min", GLARE_FAR_MIN); m.set_shader_parameter("lobe_deg", GLARE_DEG)
	m.set_shader_parameter("wide", GLARE_WIDE); m.set_shader_parameter("wide_deg", GLARE_WIDE_DEG)
	m.set_shader_parameter("tap_px", GLARE_TAP_PX)
	m.set_shader_parameter("occ", Vector2(GLARE_OCC_TOL, GLARE_OCC_REL))
	return m

static func make_cone_mat() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	if _cone_shader == null: _cone_shader = Shader.new(); _cone_shader.code = CONE_SHADER
	m.shader = _cone_shader
	m.set_shader_parameter("color", HEAD_COLOR); m.set_shader_parameter("beam_len", BEAM_LEN)
	m.set_shader_parameter("r0", BEAM_R0 * 0.999); m.set_shader_parameter("r1", BEAM_R1 * 0.999)
	m.set_shader_parameter("back", BEAM_BACK); m.set_shader_parameter("fall", BEAM_FALL)
	m.set_shader_parameter("near_fade", BEAM_NEAR)
	m.set_shader_parameter("soft_m", BEAM_SOFT)
	return m

## One glare quad / fog cone of material `m` (hidden, unplaced).
static func make_glare(m: ShaderMaterial) -> MeshInstance3D:
	if _quad == null: _quad = QuadMesh.new(); _quad.size = Vector2(1, 1)
	var g := MeshInstance3D.new(); g.mesh = _quad; g.material_override = m
	g.extra_cull_margin = 16384.0              # placed in the vertex shader
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; g.layers = GLARE_LAYER; g.visible = false
	return g

static func make_cone(m: ShaderMaterial) -> MeshInstance3D:
	if _cone_mesh == null: _cone_mesh = cone_mesh()
	var c := MeshInstance3D.new(); c.mesh = _cone_mesh; c.material_override = m
	c.basis = Basis(Vector3.RIGHT, deg_to_rad(BEAM_TILT_DEG))   # +z tilted down
	c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; c.layers = GLARE_LAYER; c.visible = false
	return c

## The fog cone's hull: along +z from 0 to BEAM_LEN, radius BEAM_R0 ... BEAM_R1 (the shader's profile lies inside it).
static func cone_mesh() -> ArrayMesh:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := 4
	for i in rings:
		for k in BEAM_SEGMENTS:
			var quad: Array[Vector3] = []
			for c: Vector2i in [Vector2i(i, k), Vector2i(i + 1, k), Vector2i(i + 1, k + 1), Vector2i(i, k + 1)]:
				var u := float(c.x) / rings
				var a := TAU * float(c.y) / BEAM_SEGMENTS
				var rad := lerpf(BEAM_R0, BEAM_R1, u) / cos(PI / BEAM_SEGMENTS)   # the polygon encloses the circle
				quad.append(Vector3(cos(a) * rad, sin(a) * rad, u * BEAM_LEN))
			for j in [0, 1, 2, 0, 2, 3]: st.add_vertex(quad[j])
	return st.commit()

## How much a haze density `d` (per m) lights the fog cones, 0 ... 1: 1 - exp(-(d / BEAM_FOG_REF)^BEAM_FOG_POW).
static func fog_sat(d: float) -> float:
	return 1.0 - exp(-pow(d / BEAM_FOG_REF, BEAM_FOG_POW)) if d > 0.0 else 0.0

## Per drawn frame (after the car mesh's update): fades, energies, the rig's place and the glow on the car.
## `tgt` = target() of the scene and Auto's tunnel switch (auto_update).
func step(dt: float, tgt: float) -> void:
	if mesh == null: return
	amount = move_toward(amount, clampf(tgt, 0.0, 1.0), dt / FADE_TIME)
	brake = move_toward(brake, 1.0 if mesh.brake_lit else 0.0, dt / FADE_TIME)
	var n: Node3D = mesh.sprung if mesh.sprung != null else mesh
	if n.is_inside_tree() and is_inside_tree(): global_transform = n.global_transform
	var he := HEAD_ROAD * beam_k * head_strength * scene_head * amount * roof_factor() * road_lod
	for s in head:
		s.spot_range = head_range
		s.light_energy = he
		s.visible = he > 0.0
	var re := REAR_TAIL * tail_strength * amount * (1.0 - brake) + REAR_BRAKE * brake_strength * brake
	if rear != null:
		rear.light_energy = re; rear.visible = re > 0.0
	lens_glow = LENS_GLOW * head_glare * scene_head * amount
	tail_only = TAIL_GLOW * tail_strength * amount * (1.0 - brake)
	tail_glow = tail_only + BRAKE_GLOW * brake_strength * brake
	if mesh.head_car_set != car_head: mesh.set_head_car()   # "Headlights on cars" changed (every car with lights)
	mesh.set_glow(lens_glow, tail_glow, tail_only)   # third brake lights (brake_only) glow with the brake part only
	# glare and fog cones (not with the body hidden: the views from the seat keep only the cones)
	var fs := fog_sat(haze)
	glare_e = head_glare * scene_head * amount if mesh.is_visible_in_tree() else 0.0
	cone_e = BEAM_FOG * beam_fog * fs * scene_head * amount * cone_lod
	if glare_mat != null:
		glare_mat.set_shader_parameter("core", GLARE_CORE * glare_e); glare_mat.set_shader_parameter("halo", GLARE_HALO * glare_e)
		glare_mat.set_shader_parameter("fog_k", GLARE_HAZE * haze); glare_mat.set_shader_parameter("fog_wide", GLARE_HAZE_WIDE * fs)
	for g in glare: g.visible = glare_e > 0.0
	if cone_mat != null:
		cone_mat.set_shader_parameter("energy", cone_e); cone_mat.set_shader_parameter("fog_k", haze)
	for c in cone: c.visible = cone_e > 0.0
	if warming: _warm_show()

## Every light, glare and fog cone of this car drawn once ahead of its first use (main.gd _warm_up; `on` for a few drawn
## frames, then off), at the camera's place `view` and at zero strength: nothing to see. The fades and Auto's state are
## untouched; off: everything as step() last had it.
func warm_up(on: bool, view := Transform3D.IDENTITY) -> void:
	warming = on
	if mesh == null: return
	if not on: step(0.0, amount); return
	global_transform = view.orthonormalized().translated_local(Vector3(0, 0, -5))
	_warm_show()

func _warm_show() -> void:
	for s: SpotLight3D in head + [rear]: s.light_energy = 0.0; s.visible = true
	if glare_mat != null: glare_mat.set_shader_parameter("core", 0.0); glare_mat.set_shader_parameter("halo", 0.0)
	if cone_mat != null: cone_mat.set_shader_parameter("energy", 0.0)
	for g in glare + cone: g.visible = true

## Other cars' fog cones (not the player's): faded out between BEAM_LOD.x and .y m from `view` (the camera), where
## they are a few pixels anyway (no pop); applies from the next step.
func beam_fog_lod(view: Vector3) -> void:
	cone_lod = 1.0 - smoothstep(BEAM_LOD.x, BEAM_LOD.y, global_position.distance_to(view))

## Other cars' beams (not the player's) by the distance to `view` (the camera): their light fades out over LIGHT_DIST
## (from the next step on), their shadows over OTHER_SHADOW_DIST.
func beam_lod(view: Vector3) -> void:
	var d := global_position.distance_to(view)
	road_lod = light_fade(d)
	for s in head: other_shadow(s, d)

static func light_fade(d: float) -> float:
	return 1.0 - smoothstep(LIGHT_DIST.x, LIGHT_DIST.y, d)

## The shadow in another car's beam `s`, `d` m from the camera: faded by its opacity, beyond OTHER_SHADOW_DIST an empty
## map (shadow_enabled stays on: the pattern needs the map, see OTHER_SHADOW_DIST). Returns whether it casts.
static func other_shadow(s: SpotLight3D, d: float) -> bool:
	var k := 1.0 - smoothstep(OTHER_SHADOW_DIST - OTHER_SHADOW_FADE, OTHER_SHADOW_DIST, d) if OTHER_SHADOW_DIST > 0.0 else 0.0
	var mask := CarMesh.CAR_LAYER | HEAD_SHADOW_LAYER if k > 0.0 else 0
	if s.shadow_caster_mask != mask: s.shadow_caster_mask = mask
	if s.shadow_opacity != k: s.shadow_opacity = k
	return k > 0.0

## Lamp-facing shadow copies of the one-plane bitmaps ahead (type 4; see the header): the props of the road nodes
## seg - 1 ... seg + PROP_SHADOW_NODES within the beams' range in front of the lamps, nearest first, at most
## PROP_SHADOWS; each a copy of the prop's mesh (with its animated frame's material) turned about its vertical
## centre line to face the lamps. Knocked-over props are skipped (they lie flat).
func update_prop_shadows(road: TrackRoad, seg: int, prop_meshes: Dictionary) -> void:
	prop_used = 0
	if prop_pool.is_empty() or road == null or head.is_empty() or not head[0].visible:
		for c in prop_pool: c.visible = false
		return
	var lp := (head[0].global_position + head[1].global_position) * 0.5
	var fw := global_transform.basis.z; fw.y = 0.0; fw = fw.normalized()     # the car's forward (+z)
	var cand := []
	for k in range(-1, PROP_SHADOW_NODES + 1):
		var nd := road.node(seg + k)
		if not road.props_at.has(nd): continue
		for i: int in road.props_at[nd]:
			if road.prop_type[i] != 4 or not prop_meshes.has(i): continue
			if i < road.knocked.size() and road.knocked[i] != 0: continue
			var d := road.prop_pos[i] - lp
			var dist := d.length()
			if dist > head_range or d.dot(fw) < -1.0: continue
			cand.append([dist, i])
	cand.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for e: Array in cand:
		if prop_used >= prop_pool.size(): break
		for node: Node in prop_meshes[e[1]]:
			var mi := node as MeshInstance3D
			if mi == null or mi.mesh == null or prop_used >= prop_pool.size(): continue
			if mi.has_meta("remastered_prop"): continue      # drawn as a 3D model (RemasteredProps): it casts by itself
			var x: Variant = facing_xform(mi, lp)
			if x == null: continue
			var c := prop_pool[prop_used]; prop_used += 1
			if c.mesh != mi.mesh: c.mesh = mi.mesh
			for s in mi.mesh.get_surface_count():
				var o := mi.get_surface_override_material(s)
				if c.get_surface_override_material(s) != o: c.set_surface_override_material(s, o)
			c.global_transform = x; c.visible = true
	for j in range(prop_used, prop_pool.size()): prop_pool[j].visible = false

## Centre and widest horizontal extent of plane `mi` (vertices `v`) for facing_xform, at its rest pose: main.gd _collect_props
## at the track's load (reading a mesh back during the race waits for the GPU: up to 16 ms).
func cache_prop(mi: MeshInstance3D, v: PackedVector3Array) -> void:
	var g := mi.global_transform
	var c := Vector3.ZERO; var t := Vector3.ZERO
	for a in v.size():
		c += v[a] / v.size()
		for b in range(a + 1, v.size()):
			var d := g.basis * (v[b] - v[a]); d.y = 0.0
			if d.length() > t.length(): t = d
	prop_cache[mi] = [c, t]

## Global transform of a copy of plane `mi` turned about its vertical centre line to face point `p` (as
## SceneLight.sun_shadow_xform does for the sun); null for a plane without horizontal extent. Centre and extent are cached.
func facing_xform(mi: MeshInstance3D, p: Vector3) -> Variant:
	var g := mi.global_transform
	if not prop_cache.has(mi): cache_prop(mi, mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX])
	var cc: Vector3 = g * (prop_cache[mi][0] as Vector3)
	var t: Vector3 = prop_cache[mi][1]
	var l := cc - p; var want := Vector3(-l.z, 0.0, l.x)
	if t.length() < 0.01 or want.length() < 0.01: return null
	var ang := wrapf(t.signed_angle_to(want, Vector3.UP), -PI / 2.0, PI / 2.0)
	var r := Basis(Vector3.UP, ang)
	return Transform3D(r, cc - r * cc) * g

## The low beam's projector texture for a lamp `h` m above the road (see the CUT_* / NEAR / FAR constants). Godot maps
## it over the spot's cone like its shadow (a perspective projection of 2 × spot_angle): u, v from tan(angle) / tan(
## HEAD_ANGLE), v = 0 at the top. Intensity I(d) for the road point at distance d = h / tan(elevation): the track
## shader's road irradiance is energy × I × max(h / d, HEAD_K) × d^-HEAD_DECAY, so I ∝ ROAD(d) × d^HEAD_DECAY /
## max(h / d, HEAD_K), normalised to 1. Upright track faces get at most HEAD_CAP × the road; props and cars facing
## the lamps (their own materials, physical) about 1 / HEAD_K times: signs and cars ahead light up brightly.
## Returns [texture, normalisation]: the spot energy for a road irradiance E is E × normalisation.
static func beam_profile(h: float) -> Array:
	var img := Image.create(PROFILE_W, PROFILE_H, false, Image.FORMAT_RGBA8)
	var ta := tan(deg_to_rad(HEAD_ANGLE))
	var road := func(d: float) -> float:
		var r := smoothstep(NEAR_0, NEAR, d)
		if d > FAR: r *= lerpf(FAR_K, 0.0, clampf((d - FAR) / FAR, 0.0, 1.0))
		elif d > NEAR: r *= lerpf(1.0, FAR_K, (d - NEAR) / (FAR - NEAR))
		return r * pow(d, HEAD_DECAY) / maxf(h / d, HEAD_K)
	# the largest value along the road (normalisation) and where it is: beyond it the hot spot carries on to the
	# cut-off line (far upright things, signs and cars, stay lit; the road there fades by distance and range)
	var top := 0.0; var d_top := 0.0
	for i in 800:
		var r: float = road.call(0.5 + i * 0.25)
		if r > top: top = r; d_top = 0.5 + i * 0.25
	var col := PackedFloat32Array(); col.resize(PROFILE_H)
	for y in PROFILE_H:
		var e := -rad_to_deg(atan((2.0 * (y + 0.5) / PROFILE_H - 1.0) * ta))   # elevation, + up (v = 0 top)
		col[y] = e
	for x in PROFILE_W:
		var hz := rad_to_deg(atan((2.0 * (x + 0.5) / PROFILE_W - 1.0) * ta))   # + = right of the axis (u = 1 right)
		var side := exp(-pow(hz / SPREAD_DEG, 2.0)) * (1.0 - SPREAD_WIDE) + SPREAD_WIDE * exp(-pow(hz / (2.0 * SPREAD_DEG), 2.0))
		side *= 1.0 - smoothstep(0.8 * HEAD_ANGLE, HEAD_ANGLE, absf(hz))
		var cut := -CUT_DEG + CUT_RISE_DEG * clampf(hz / CUT_RISE_W_DEG, 0.0, 1.0)
		for y in PROFILE_H:
			var e := col[y]
			var below := 1.0 - smoothstep(cut - CUT_SOFT_DEG, cut + CUT_SOFT_DEG, e)
			var d := h / tan(deg_to_rad(maxf(-e, 0.01)))     # the road point seen at this elevation
			var v := 1.0 if d >= d_top else clampf(road.call(d) / top, 0.0, 1.0)
			var i := (v * below + SPILL * (1.0 - below)) * side
			img.set_pixel(x, y, Color(i, i, i, 1.0).linear_to_srgb())   # Godot reads projectors as sRGB
	img.generate_mipmaps()
	return [ImageTexture.create_from_image(img), top]

## Game panel (main.gd _build_ui), light group below the track lights (Reloaded only): "Headlights" Auto / On / Off
## (CarLights.mode, --headlights=auto|on|off; Auto = on in the SceneLight.LIGHT_SCENE "dark" scenes and in tunnels and
## CL3's forest after "Headlights on delay", off "Headlights off delay" after one), "Headlights on delay" / "Headlights
## off delay" (CarLights.head_on_delay / head_off_delay 0 ... HEAD_AUTO_DELAY_MAX s, --headlightondelay=<s>,
## --headlightoffdelay=<s>; Auto only), "Headlight strength" (CarLights.head_strength 0 ... 2,
## --headlightstrength=<k>: the beams), "Beams under a roof" (CarLights.head_roof 1 ... HEAD_ROOF_MAX,
## --headlightroof=<k>), "Headlights on cars" (CarLights.car_head 0 ... HEAD_CAR_MAX, --headlightcars=<k>), "Headlight glare" (CarLights.head_glare 0 ... 2, --headlightglare=<k>: glare and
## lens glow), "Beam in fog" (CarLights.beam_fog 0 ... 2, --beamfog=<k>: the fog cones), "Headlight range" (CarLights.head_range HEAD_RANGE_MIN ... _MAX m, --headlightrange=<m>), "Tail light glow" (CarLights.tail_strength
## 0 ... 2, --tailglow=<k>: tail glow and the red light behind the car) and "Brake light glow" (CarLights.brake_strength
## 0 ... 2, --brakeglow=<k>).
## Lighting tab: the mode, strength, glare, beam in fog, range and the rear glows into `box`; the auto delays, the
## beams under a roof and on cars (tuning) into `adv` (null: `box`).
static func add_controls(box: VBoxContainer, adv: VBoxContainer = null) -> void:
	if adv == null: adv = box
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--headlights="): CarLights.mode = maxi(["auto", "on", "off"].find(a.substr(13).to_lower()), 0)
		if a.begins_with("--headlightstrength="): CarLights.head_strength = clampf(float(a.substr(20)), 0.0, 2.0)
		if a.begins_with("--headlightrange="):
			CarLights.head_range = clampf(float(a.substr(17)), CarLights.HEAD_RANGE_MIN, CarLights.HEAD_RANGE_MAX)
		if a.begins_with("--headlightondelay="):
			CarLights.head_on_delay = clampf(float(a.substr(19)), 0.0, CarLights.HEAD_AUTO_DELAY_MAX)
		if a.begins_with("--headlightoffdelay="):
			CarLights.head_off_delay = clampf(float(a.substr(20)), 0.0, CarLights.HEAD_AUTO_DELAY_MAX)
		if a.begins_with("--headlightcars="): CarLights.car_head = clampf(float(a.substr(16)), 0.0, CarLights.HEAD_CAR_MAX)
		if a.begins_with("--headlightroof="): CarLights.head_roof = clampf(float(a.substr(16)), 1.0, CarLights.HEAD_ROOF_MAX)
		if a.begins_with("--headlightglare="): CarLights.head_glare = clampf(float(a.substr(17)), 0.0, 2.0)
		if a.begins_with("--beamfog="): CarLights.beam_fog = clampf(float(a.substr(10)), 0.0, 2.0)
		if a.begins_with("--tailglow="): CarLights.tail_strength = clampf(float(a.substr(11)), 0.0, 2.0)
		if a.begins_with("--brakeglow="): CarLights.brake_strength = clampf(float(a.substr(12)), 0.0, 2.0)
	var yellow := Color(1, 0.85, 0.3)
	var l := Label.new(); l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", yellow); l.text = "Headlights"
	var ob := OptionButton.new(); ob.focus_mode = Control.FOCUS_NONE
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for t in ["Auto (dark scenes and tunnels)", "On", "Off"]: ob.add_item(t)
	ob.select(CarLights.mode)
	ob.tooltip_text = ("The car's headlights and tail lights. Auto: always on in the dark scenes (every T variant, TR3, TR4, TR7);\n"
		+ "elsewhere like a real car's light sensor: on after the on delay in a tunnel (any length) or CL3's forest,\n"
		+ "off the off delay after leaving it (both sliders below).\n"
		+ "Brake lights glow on every track")
	l.tooltip_text = ob.tooltip_text; l.mouse_filter = Control.MOUSE_FILTER_PASS
	ob.item_selected.connect(func(i: int) -> void: CarLights.mode = i)
	var row := HBoxContainer.new(); box.add_child(row); row.add_child(l); row.add_child(ob)
	var dest := [box]       # where mk puts its row
	var mk := func(lo: float, hi: float, step: float, v: float, tip: String, on_change: Callable) -> void:
		var sl := Label.new(); sl.add_theme_font_size_override("font_size", 13)
		sl.add_theme_color_override("font_color", yellow)
		var s := HSlider.new(); s.min_value = lo; s.max_value = hi; s.step = step; s.value = v
		s.focus_mode = Control.FOCUS_NONE; s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		s.tooltip_text = tip; sl.tooltip_text = tip; sl.mouse_filter = Control.MOUSE_FILTER_PASS
		s.value_changed.connect(func(x: float) -> void: sl.text = on_change.call(x))
		sl.text = on_change.call(v)
		var r := HBoxContainer.new(); (dest[0] as VBoxContainer).add_child(r); r.add_child(sl); r.add_child(s)
	dest[0] = adv
	mk.call(0.0, CarLights.HEAD_AUTO_DELAY_MAX, 0.05, CarLights.head_on_delay,
		("Auto only: time the car must spend on tunnel nodes or under CL3's forest roof (without a break)\n"
		+ "before the headlights switch on; a shorter stay stays dark (%.2f s = default)") % CarLights.HEAD_AUTO_ON_S,
		func(x: float) -> String: CarLights.head_on_delay = x; return "Headlights on delay %.2f s" % x)
	mk.call(0.0, CarLights.HEAD_AUTO_DELAY_MAX, 0.05, CarLights.head_off_delay,
		("Auto only: time the car must spend in the open (without a break) before the headlights switch off;\n"
		+ "a shorter gap between two tunnels keeps them on (%.2f s = default)") % CarLights.HEAD_AUTO_OFF_S,
		func(x: float) -> String: CarLights.head_off_delay = x; return "Headlights off delay %.2f s" % x)
	dest[0] = box
	mk.call(0.0, 2.0, 0.05, CarLights.head_strength, "The headlight beams: their light on the road and the scenery (0.35 = default)",
		func(x: float) -> String: CarLights.head_strength = x; return "Headlight strength × %.2f" % x)
	dest[0] = adv
	mk.call(1.0, CarLights.HEAD_ROOF_MAX, 0.05, CarLights.head_roof,
		("The headlight beams × this while the car is under a roof (tunnels, CL3's forest; the light sensor's\n"
		+ "state, also with the headlights On), faded in and out (%.2f = default, 1 = off)") % CarLights.HEAD_ROOF,
		func(x: float) -> String: CarLights.head_roof = x; return "Beams under a roof × %.2f" % x)
	mk.call(0.0, CarLights.HEAD_CAR_MAX, 0.1, CarLights.car_head,
		("The headlight beams on cars (every car's beams on every other car): a car facing the lamps gets at most\n"
		+ "this × the road's light at its place (%.1f = default, %.0f = about uncapped)") % [CarLights.HEAD_CAR, CarLights.HEAD_CAR_MAX],
		func(x: float) -> String: CarLights.car_head = x; return "Headlights on cars × %.1f" % x)
	dest[0] = box
	mk.call(0.0, 2.0, 0.05, CarLights.head_glare,
		"Glare of the headlights seen from in front (every car, far ones too) and the glow of the lit lenses (1 = default)",
		func(x: float) -> String: CarLights.head_glare = x; return "Headlight glare × %.2f" % x)
	mk.call(0.0, 2.0, 0.05, CarLights.beam_fog,
		("The headlight beams made visible by fog and haze: grows with the haze density, none without haze;\n"
		+ "clearly seen from the side and front, faint from behind (1 = default, 0 = off)"),
		func(x: float) -> String: CarLights.beam_fog = x; return "Beam in fog × %.2f" % x)
	mk.call(CarLights.HEAD_RANGE_MIN, CarLights.HEAD_RANGE_MAX, 5.0, CarLights.head_range,
		"Where the headlight beams end (spot range, %.0f m = default)" % CarLights.HEAD_RANGE,
		func(x: float) -> String: CarLights.head_range = x; return "Headlight range %.0f m" % x)
	mk.call(0.0, 2.0, 0.05, CarLights.tail_strength, "Tail light glow with the lights on and its red light on the road (1.7 = default)",
		func(x: float) -> String: CarLights.tail_strength = x; return "Tail light glow × %.2f" % x)
	mk.call(0.0, 2.0, 0.05, CarLights.brake_strength, "Brake light glow and its red light on the road, every track (1.35 = default)",
		func(x: float) -> String: CarLights.brake_strength = x; return "Brake light glow × %.2f" % x)
