## Track material (Reloaded): the shader on every surface of the track model (TRACK_SHADER: the same look as the glb's
## StandardMaterial3D in the main view and in the car's scenery probe, the car headlights' light() term), the emissive
## painted lights of the track textures and glowing sprites (data/lights/emissive_<T>.json), their far glow (peak mip
## chains), the road's gloss (ROAD_*: sheen in light(), the tag for road_reflections.gd) and the game panel's "Light
## glow" / "Far glow" / "Road gloss" rows. Every knob: docs/LIGHTING.md; why: docs/GRAPHICS.md
## "Emissive painted lights".
##
## main.gd keeps one instance (`track_mat`): apply_to() after it has loaded a track model (main.gd _apply_variant and
## _fix_alpha_materials first), static_sprite_emission() and sprite_emission() for the roadside props
## (main.gd _collect_prop_anim); the emissive materials it made are in emissive_mats and sprite_emit_mats.
class_name TrackMaterial
extends RefCounted

## Far glow (Reloaded, docs/LIGHTING.md "Far glow"): a thin painted light seen from afar is averaged with its dark
## surroundings by the texture's mipmaps, so its emission (and on the track textures even the mask: the averaged texel
## falls below the luminance threshold) drops below GLOW_HDR_THRESHOLD and it gets no halo. Every emissive texture also
## gets a "peak" mip chain (per-channel max of each 2 × 2 block instead of the mean, peak_mips); the emission is
## mean + k × (peak − mean), k = the panel's "Far glow" (--farglow=<k>, 0 ... FAR_GLOW_MAX; 0 = the old look).
## Mip level 0 is the same in both chains, so a light whose texels are at least one pixel big is unchanged (track
## shader: the blend fades in from mip 0 to 1 by the texture derivatives; sprites: the composed chain's level 0).
const FAR_GLOW_DEFAULT := 1.0
const FAR_GLOW_MAX := 2.0

## Track surfaces (apply_to): the glb's StandardMaterial3D replaced by this shader, same look in the main view
## (albedo texture, Godot's default diffuse, roughness 1, no specular: see main.gd _fix_alpha_materials). Why: every track
## material is two-sided (cull disabled) and the converter's faces are inside out (winding and normals point away
## from the visible side; its axis mapping is a mirror), so Godot's side check (normal = -normal on back faces) turns
## them right in the main view, but in a ReflectionProbe pass that check comes out the other way (Godot 4.5; also
## for a correct Godot PlaneMesh with cull disabled): the faces the probe sees get normals pointing away from it, the
## sun and the lamps light their far side and the probe's picture of the track is ambient only (0.4 instead of ≈ 1:
## TR4's dark night textures went black in the car's paint and glass). Here the normal comes from the vertex normal
## turned towards the viewer (VIEW), so it is right in both passes. With alpha scissor for the materials with alpha.
## The roadside props (prop_<i> nodes: animated sprites, sun-facing shadow copies) keep the StandardMaterial3D.
## Placeholders: 1 = the alpha-to-coverage render mode (PostFx.A2C_RENDER_MODE or ""), 2 = the emission and road
## uniforms (TRACK_EMISSION_UNIFORMS, ROAD_UNIFORMS or ""), 3 = alpha scissor (with PostFx.a2c_fragment: alpha to
## coverage, which smooths the cut edges of trees and fences under MSAA), 4 = the road's roughness tag (ROAD_FRAGMENT
## or ""), 5 = the emission (TRACK_EMISSION or ""), 6 = the headlight constants (CarLights.track_light_consts); TRACK_LIGHT's
## own placeholder = the road's gloss on the sun and the pool lights (ROAD_SPECULAR or ""). Materials without an entry in
## data/lights/emissive_<T>.json get the plain variant; only the road strips (TrackSurfaces.road_strips) the road one.
## light() (TRACK_LIGHT, appended): every light but the car's headlights gets Godot's own diffuse_burley (copied, the same pixels as the
## render_mode before 2026-12-06; the render_mode line only documents it now); the headlights (marked by their
## light_specular) get a Lambert term with a floor and a cap on the incidence, see docs/LIGHTING.md 1.8. The sun's
## term goes through the low-sun face cap (SUN_FACE_CAP).
const TRACK_SHADER := """
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx%s;   // as StandardMaterial3D (a shader's default diffuse is Lambert)
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 albedo_col : source_color = vec4(1.0);
uniform vec3 uv_scale = vec3(1.0);
uniform vec3 uv_offset = vec3(0.0);
uniform vec3 gi_rest = vec3(0.0);   // SDFGI only (sdfgi.gd _apply_rest): the weak light the terrain gives off in its voxels, never drawn
%s
varying vec3 world_n;
void vertex() {
	UV = UV * uv_scale.xy + uv_offset.xy;
	world_n = MODEL_NORMAL_MATRIX * NORMAL;
	if (PROJECTION_MATRIX[3][3] > 0.5) NORMAL = -NORMAL;   // orthogonal = SDFGI's voxel pass (sdfgi.gd): it takes the lit side of a voxel from here, and the glb's normals point inwards
}
void fragment() {
	// v held inside the texture's first and last texel centre of the mip level in use (the u axis still repeats): every
	// track surface spans v 0 ... 1 exactly (a terrain strip or fence across, docs/LIGHTING.md 1.11.1), but the
	// repeat sampler blends the opposite edge row in there, and under MSAA the edge pixels whose centre lies outside
	// the polygon extrapolate v past 0 / 1 (no centroid sampling): the tree walls' opaque dark bottom row showed as
	// dots in the sky along their top edge, a grass texture's light edge row as a seam (AL1 seg 1614)
	vec2 tsz = vec2(textureSize(albedo_tex, 0));
	float hv = min(0.5 * exp2(max(ceil(textureQueryLod(albedo_tex, UV).y), 0.0)) / tsz.y, 0.5);
	vec2 cuv = vec2(UV.x, clamp(UV.y, hv, 1.0 - hv));
	vec4 c = textureGrad(albedo_tex, cuv, dFdx(UV), dFdy(UV)) * albedo_col;
	ALBEDO = c.rgb;
	%s
	ROUGHNESS = 1.0; SPECULAR = 0.0; METALLIC = 0.0;
	%s
	vec3 n = normalize((VIEW_MATRIX * vec4(world_n, 0.0)).xyz);
	NORMAL = dot(n, VIEW) < 0.0 ? -n : n;
	%s
	if (PROJECTION_MATRIX[3][3] > 0.5) EMISSION += gi_rest;   // SDFGI's voxel pass
	// end of fragment() (sdfgi.gd VOXEL_CODE goes here in the copies for SDFGI)
}
%s
"""
## The light() of the track surfaces (see TRACK_SHADER; appended to it and to RemasteredMaterial.SHADER, so both light
## their surfaces the same way). Placeholder: code put behind the diffuse term of the sun and the pool lights
## (h, cndl, cndv, cldh, fdv, fdl and schlick5 are in scope): "" on most surfaces and on the skid marks,
## ROAD_SPECULAR (the road's gloss) on the road strips, RemasteredMaterial's own specular highlight there. The diffuse
## term takes roughness 1, not ROUGHNESS: on a road strip that is only the tag for RoadReflections.
const TRACK_LIGHT := """
float schlick5(float u) { float m = 1.0 - u; float m2 = m * m; return m2 * m2 * m; }
void light() {
	if (LIGHT_IS_DIRECTIONAL || abs(SPECULAR_AMOUNT - HEAD_MARK) > 1e-4) {
		// sun, pool lights, the red rear light: Godot 4.7's light_compute (scene_forward_lights_inc.glsl) for
		// diffuse_burley with size A = 0 (the sun has no disc size); specular_schlick_ggx gives exactly 0
		// here (SPECULAR 0, METALLIC 0: f0 = f90 = 0), so there is no specular term
		float ndl = min(dot(NORMAL, LIGHT), 1.0);
		float cndv = max(dot(NORMAL, VIEW), 1e-4);
		float cndl = max(ndl, 0.0);
		vec3 h = normalize(VIEW + LIGHT);
		float cldh = clamp(dot(LIGHT, h), 0.0, 1.0);
		float fd90_1 = 2.0 * cldh * cldh * 1.0 - 0.5;      // roughness 1 (the road's ROUGHNESS is its buffer tag only)
		float fdv = 1.0 + fd90_1 * schlick5(cndv);
		float fdl = 1.0 + fd90_1 * schlick5(cndl);
		float kd = (1.0 / PI) * fdv * fdl * cndl;
		if (LIGHT_IS_DIRECTIONAL) {
			// low-sun face cap (TrackMaterial.SUN_FACE_CAP, docs/LIGHTING.md 1.5.1): the sun's energy keeps level
			// ground's brightness with 1 / sin(elevation), so at 2 ... 6 deg a face turned to the sun got up to 28 x
			// what a level face gets; here at most about SUN_FACE_CAP x (soft knee from SUN_FACE_KNEE of that,
			// identical below it: every sun above about 20 deg is unchanged)
			float sb = (1.0 / PI) * SUN_FACE_CAP * max(dot(LIGHT, VIEW_MATRIX[1].xyz), 0.0);
			float sa = SUN_FACE_KNEE * sb;
			if (kd > sa) kd = sa + (sb - sa) * (1.0 - exp(-(kd - sa) / max(sb - sa, 1e-6)));
		}
		DIFFUSE_LIGHT += LIGHT_COLOR * kd * ATTENUATION;
%s	} else {
		// car headlights (SPECULAR_AMOUNT = 2 × light_specular = 2 × CarLights.HEAD_SPECULAR, docs/LIGHTING.md 1.8): Lambert with the incidence
		// held at HEAD_K or above (the beam pattern compensates exactly that: the road is evenly lit, no steps at
		// the segment edges), fading in over HEAD_ONSET around 0 (faces turned away stay dark), and capped at HEAD_CAP
		// times what a level face at this spot gets (banks and barriers facing the lamps); no specular. Then a soft
		// knee on what the lamp adds to the pixel (albedo × light, brightest channel): at most HEAD_WHITE per lamp, so
		// white paint (albedo 0.9 next to asphalt of 0.01 ... 0.1 in the same texture) stays below the bloom threshold
		// while the asphalt is lit almost linearly
		float ndl = dot(NORMAL, LIGHT);
		float ly = dot(LIGHT, VIEW_MATRIX[1].xyz);      // the lamp's elevation seen from here (world up in view space)
		float ng = min(max(ndl, HEAD_K), HEAD_CAP * max(ly, HEAD_K)) * smoothstep(HEAD_ONSET.x, HEAD_ONSET.y, ndl);
		vec3 e = LIGHT_COLOR * (ng / PI) * ATTENUATION;
		float o = max(max(e.r * ALBEDO.r, e.g * ALBEDO.g), e.b * ALBEDO.b);
		if (o > 1e-6) e *= HEAD_WHITE * (1.0 - exp(-o / HEAD_WHITE)) / o;
		DIFFUSE_LIGHT += e;
	}
}
"""

## Low-sun face cap (2026-12-17, docs/LIGHTING.md 1.5.1): the sun's energy keeps a level face's brightness L with
## 1 / sin(elevation) (SceneLight shadow_floor), so a face turned to a 2° sun (CL3 T: energy 7.1) got 28 × the sun of
## level ground and burnt out white. In light() the sun's diffuse factor (Burley × N·L / π) is held at about
## SUN_FACE_CAP × sin(elevation) / π (what a level face gets, × the cap), a soft knee from SUN_FACE_KNEE of that
## (identical below it). The Burley factor is at most 1.74, so every sun above asin(1.74 / (CAP × KNEE)) ≈ 20° is
## bit-identical; 10 = the face / ground ratio of a 6° sun (CL3 T before 2026-12-16). Track surfaces (classic and Remastered, the distant landscape) and skid marks only.
const SUN_FACE_CAP := 10.0
const SUN_FACE_KNEE := 0.5
static func sun_light_consts() -> String:
	return "\nconst float SUN_FACE_CAP = %.6f;\nconst float SUN_FACE_KNEE = %.6f;\n" % [SUN_FACE_CAP, SUN_FACE_KNEE]

## Emissive painted lights (Reloaded only; docs/GRAPHICS.md "Emissive painted lights"): the bright texels of the
## textures listed in data/lights/emissive_<T>.json glow. mask = smoothstep(lo, hi) of the texel's sRGB luminance, only inside
## the uv box (u0, v0, u1, v1 of the texture tile: fract(UV)); emission = texel colour × tint × mask × strength × the
## panel's "Light glow" gain. Strength above 1 is HDR: the main view clips at 1 (linear tonemapper), the car's scenery
## probe keeps it, so paint and glass reflect the lamps brightly. mask_view (--glowview) shows the mask in magenta.
## Far glow: emit_peak = texel × mask per texel (sRGB, box applied) with a max-filtered mip chain (track_peak_emission),
## blended in by far_glow × clamp(mip level, 0, 1) (FAR_GLOW_DEFAULT); far_glow 0 = exactly the emission above.
const TRACK_EMISSION_UNIFORMS := """
uniform vec2 emit_lum = vec2(0.5, 0.8);
uniform vec4 emit_box = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec3 emit_tint = vec3(1.0);
uniform float emit_strength = 0.0;
uniform float glow_gain = 1.0;
uniform bool mask_view = false;
uniform sampler2D emit_peak : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float far_glow = 0.0;
"""
const TRACK_EMISSION := """
	vec3 srgb = mix(c.rgb * 12.92, 1.055 * pow(c.rgb, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c.rgb));
	vec2 t = fract(UV);
	float inside = step(emit_box.x, t.x) * step(t.x, emit_box.z) * step(emit_box.y, t.y) * step(t.y, emit_box.w);
	float m = smoothstep(emit_lum.x, emit_lum.y, dot(srgb, vec3(0.2126, 0.7152, 0.0722))) * inside;
	vec3 e = c.rgb * m;
	if (far_glow > 0.0) {      // Far glow: towards the peak mip chain once minified (mip 0 -> 1); near texels unchanged
		vec2 ts = vec2(textureSize(emit_peak, 0));
		vec2 dx = dFdx(UV) * ts, dy = dFdy(UV) * ts;
		float lod = 0.5 * log2(max(max(dot(dx, dx), dot(dy, dy)), 1e-8));
		vec3 pk = textureGrad(emit_peak, cuv, dFdx(UV), dFdy(UV)).rgb * albedo_col.rgb;   // cuv: see fragment()
		e = max(e + far_glow * clamp(lod, 0.0, 1.0) * (pk - e), vec3(0.0));
	}
	EMISSION = e * emit_tint * (emit_strength * glow_gain);
	if (mask_view) { ALBEDO = c.rgb * 0.15; EMISSION = vec3(1.0, 0.0, 1.0) * m * 2.0; }
"""
## Road gloss (Reloaded only, docs/LIGHTING.md 1.11.8): the road surface itself (TrackSurfaces.road_strips: the
## strips between the verges, not the shoulders, walls or terrain) is a dry, rough dielectric instead of perfectly
## matte: (1) in light() a GGX highlight of the sun, the pool lights and the red rear light (F0 ROAD_F0, roughness
## road_r, × ROAD_SPEC × "Road gloss", the pool lights × ROAD_LAMP), each through a soft knee at
## ROAD_SPEC_WHITE (a low sun or a lamp right above the road gives a soft sheen, never a white patch); the car's
## headlights add none (their own term, docs/LIGHTING.md 1.8); (2) the screen-space reflections of road_reflections.gd
## (RoadReflections: the sky, cars, lamps, tunnel lights and walls), strength ROAD_REFL × "Road gloss". The
## diffuse light is the same as on every other surface (roughness 1 in light()); the road's ROUGHNESS is
## RoadReflections' tag, which only marks it in the normal-roughness buffer (SPECULAR 0: no sky radiance from Godot).
## Asphalt is a rough, stony surface: it does not mirror, it takes a broad sheen, broken up by its stones (the owner,
## 2026-12-27; a smoother road before that looked wet). Its sheen (LIGHT_SCENE "road_sheen", 1 = default): roughness
## ROAD_ROUGHNESS.y, and the lamps' highlight (a wide glow at that roughness) held at ROAD_SHEEN_CAP × the light that reaches the
## road there, so unlit road stays dark. 0 = the flat night road of 2026-12-17 (TR4). A low sun's path comes from the
## reflections (RoadReflections sun_path): in light() the shadow of a far guard rail, grazing the road, would cut it with a line nothing else shows.
## The grain (road_grain_at) is part of the surface: it varies the texture's brightness around 1 (ROAD_GRAIN), so it shows in every
## light, and a little the gloss (ROAD_GRAIN_GLOSS): stones of ROAD_STONE_M and coarser noise, each fading
## out where a pixel covers a good part of it, so the far road is evenly rough. In light() and, by the tag, in the reflections.
## "Road dampness": a film of water (ROAD_WET_*: smoother, darker, no cap); no track has one.
## All of it is left out in the car's scenery probe (a road shining there would brighten the lamps in the paint) and in
## SDFGI's voxel pass: both get the road of 2026-12-17.
const ROAD_GLOSS_DEFAULT := 1.0
## The road's base gloss per track: LIGHT_SCENE "road_gloss" (inherited by the variants), else ROAD_GLOSS_BASE; the
## panel's "Road gloss" multiplies it (owner 2026-12-16: 0.5 everywhere, TR4 0.25: at 1 TR4's night road looked wet; 2026-12-17 a quarter of that).
const ROAD_GLOSS_BASE := 0.125
var road_base := ROAD_GLOSS_BASE      # the loaded track's base (apply_to)
const ROAD_GLOSS_MAX := 2.0
const ROAD_SKY_MAX := 2.0
const ROAD_ROUGHNESS := Vector2(0.55, 0.58)   # "road_sheen" 0, 1
const ROAD_WET_ROUGHNESS := 0.12      # under a film of water ("Road dampness" 1) ...
const ROAD_WET_DARK := 0.3            # ... which darkens the texture by this share
const ROAD_WET_WHITE := 0.6           # ... and lifts the cap of the highlights to this
const ROAD_F0 := 0.04                 # a dielectric (asphalt, paint)
const ROAD_SPEC := 0.3                # × "Road gloss" on the light() highlight
const ROAD_LAMP_ROUGHNESS := 0.40     # with the sheen: the lamps' glow on the road, tighter than the sky's (at 0.58 the lamps of a tunnel ran into one even grey)
const ROAD_SHEEN_SPEC := Vector2(0.4, 6.0)   # with the sheen: × the highlight of the sun, of the lamps ...
const ROAD_SHEEN_CAP := 0.75          # ... at most what the light's diffuse makes of a surface with this albedo (× the light's own specular: the red rear light 0.4)
const ROAD_STONE_M := 0.022           # m, the grain's stones (its coarser parts are 3, 8 and 30 × that): somewhat coarser than real grit, a quarter of a texel of the road textures (9.4 cm along the road, 2.0 cm across)
const ROAD_STONE_MEAN := 0.341        # the mean of road_stones (measured over random cells)
const ROAD_GRAIN := 0.27              # the grain in the texture's brightness: × 1 + this × road_grain_at (mean 0, spread about 0.3): stones lighter, gaps darker, in every light
const ROAD_GRAIN_GLOSS := Vector2(0.75, 1.25)   # ... and × the gloss between the stones, on a shiny one (mean 1): weak, or the red light behind the car alone looks pimply
const ROAD_GRAIN_OWN := Vector2(0.2, 1.8)   # × the gloss on Remastered's asphalt, by its own roughness map (no stones, its texture has its own structure)
const ROAD_LAMP := 0.15               # the pool lights' share of it (the sun 1)
const ROAD_SPEC_WHITE := 0.05         # soft knee: what one light's highlight adds is at most about this ...
const ROAD_SPEC_REL := 0.5            # ... and at most about this share of what the light's diffuse gives the texture
## The reflections' strength × the panel's "Road gloss" (1 = physical): LIGHT_SCENE "road_refl" (inherited by the variants), else this.
const ROAD_REFL := 1.0
## Shared with RemasteredMaterial's road strips.
const ROAD_FUNCS := """
uniform float road_sheen = 0.0;                       // LIGHT_SCENE "road_sheen"
uniform float road_grain = 0.0;                       // "Road grain"
uniform float road_damp = 0.0;                        // "Road dampness"
uniform vec2 road_tag_range = vec2(0.75, 1.25);       // the gloss at the tag's 0 and 1 (RoadReflections gloss)
uniform float road_panel = 1.0;                       // "Road gloss"
varying float road_s;                                 // fragment() -> light(): the sheen (0 in the probe), the film, the gloss here
varying float road_film;
varying float road_g;
float road_hash(ivec2 c) {
	uvec2 q = uvec2(c) * uvec2(1597334673u, 3812015801u);
	return float((q.x ^ q.y) * 1597334673u >> 8u) / 16777215.0;
}
float road_noise(vec2 x) {
	ivec2 c = ivec2(floor(x)); vec2 f = fract(x); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(road_hash(c), road_hash(c + ivec2(1, 0)), f.x), mix(road_hash(c + ivec2(0, 1)), road_hash(c + ivec2(1, 1)), f.x), f.y);
}
// stones: each cell one, of its own gloss, dull tar between them; mean STONE_MEAN
float road_stones(vec2 x) {
	ivec2 c = ivec2(floor(x)); float best = 9.0, id = 0.0;
	for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
		ivec2 k = c + ivec2(i, j);
		vec2 q = vec2(k) + 0.15 + 0.7 * vec2(road_hash(k), road_hash(k + ivec2(57, 113))) - x;
		float d = dot(q, q);
		if (d < best) { best = d; id = road_hash(k + ivec2(211, 31)); }
	}
	return (0.25 + 0.75 * id) * (1.0 - smoothstep(0.12, 0.75, sqrt(best)));
}
// the grain at world place w, 0 on average: every size of it only while a pixel is smaller than it
float road_grain_at(vec2 w, float k_stones) {
	float fw = max(length(dFdx(w)), length(dFdy(w)));
	float g = 0.0;
	float k = k_stones * (1.0 - smoothstep(0.5, 1.4, fw / STONE_M));
	if (k > 0.0) g += k * 1.0 * (road_stones(w / STONE_M) - STONE_MEAN);
	k = k_stones * (1.0 - smoothstep(0.5, 1.4, fw / (3.0 * STONE_M)));
	if (k > 0.0) g += k * 0.6 * (road_noise(w / (3.0 * STONE_M) + 5.1) - 0.5);
	k = 1.0 - smoothstep(0.5, 1.4, fw / (8.0 * STONE_M));
	if (k > 0.0) g += k * 0.3 * (road_noise(w / (8.0 * STONE_M) + 9.7) - 0.5);
	g += 0.2 * (1.0 - smoothstep(0.5, 1.4, fw / (30.0 * STONE_M))) * (road_noise(w / (30.0 * STONE_M) + 17.3) - 0.5);
	return road_grain * g;
}
// the gloss in the tag's steps, dithered between them (interleaved gradient noise)
float road_tag(float g, vec2 px) {
	return (TAG_MAX - floor(g * TAG_STEPS + 0.999 * fract(52.9829189 * fract(dot(floor(px), vec2(0.06711056, 0.00583715)))))) / 127.0;
}
// one light's broad glow on the rough road: its GGX term rs, capped by the light that lands here (kd), not by the texture
vec3 road_glow(vec3 light, float rs, float kd, float own, bool sun, float ly) {
	vec3 se = light * (rs * road_panel * road_g * own * own * (sun ? SHEEN_SPEC.x * smoothstep(SUN_LOW.x, SUN_LOW.y, ly) : SHEEN_SPEC.y));
	float sw = mix(SHEEN_CAP * kd * max(max(light.r, light.g), light.b) * own * own * road_panel, WET_WHITE * own * own, road_film) * road_g + 1e-7;
	float so = max(max(se.r, se.g), se.b);
	return so > 1e-7 ? se * (sw * (1.0 - exp(-so / sw)) / so) : se;
}
"""
static func road_funcs() -> String:
	return "\nconst float TAG_STEPS = %.1f;\nconst float TAG_MAX = %.1f;\nconst uint ROAD_MAIN_LAYER = %du;\n" % [
		RoadReflections.TAG_STEPS, RoadReflections.ROAD_TAG_8, RemasteredMaterial.DETAIL_LAYER] + \
		"const float LAMP_ROUGH = %.4f;\nconst float STONE_M = %.4f;\nconst float STONE_MEAN = %.4f;\nconst float GRAIN = %.4f;\nconst vec2 GRAIN_GLOSS = vec2(%.4f, %.4f);\nconst vec2 GRAIN_OWN = vec2(%.4f, %.4f);\nconst float WET_DARK = %.4f;\nconst float WET_WHITE = %.4f;\nconst vec2 SHEEN_SPEC = vec2(%.4f, %.4f);\nconst float SHEEN_CAP = %.4f;\nconst vec2 SUN_LOW = vec2(%.4f, %.4f);\n" % [
		ROAD_LAMP_ROUGHNESS, ROAD_STONE_M, ROAD_STONE_MEAN, ROAD_GRAIN, ROAD_GRAIN_GLOSS.x, ROAD_GRAIN_GLOSS.y, ROAD_GRAIN_OWN.x, ROAD_GRAIN_OWN.y, ROAD_WET_DARK, ROAD_WET_WHITE, ROAD_SHEEN_SPEC.x, ROAD_SHEEN_SPEC.y, ROAD_SHEEN_CAP,
		RoadReflections.SUN_LOW.x, RoadReflections.SUN_LOW.y] + ROAD_FUNCS
## Is this one of the cameras (they draw DETAIL_LAYER, the car's scenery probe does not), not SDFGI's voxel pass?
const ROAD_MAIN := "PROJECTION_MATRIX[3][3] < 0.5 && (CAMERA_VISIBLE_LAYERS & ROAD_MAIN_LAYER) != 0u"
const ROAD_FRAGMENT := """road_s = 0.0; road_film = 0.0; road_g = 1.0;
	float rg = 0.5;
	if (ROAD_MAIN) {
		road_s = road_sheen; road_film = road_damp;
		if (road_grain > 0.0) {
			float gr = road_grain_at((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xz, 1.0);
			float paint = smoothstep(0.25, 0.6, dot(c.rgb, vec3(0.2126, 0.7152, 0.0722)));      // the painted lines: half as much
			ALBEDO *= max(1.0 + GRAIN * (1.0 - 0.5 * paint) * gr, 0.0);
			road_g = mix(GRAIN_GLOSS.x, GRAIN_GLOSS.y, clamp(0.5 + gr, 0.0, 1.0));
			rg = (road_g - road_tag_range.x) / (road_tag_range.y - road_tag_range.x);
		}
		ALBEDO *= 1.0 - WET_DARK * road_film;
	}
	ROUGHNESS = road_tag(rg, FRAGCOORD.xy);   // the road's tag in the normal-roughness buffer (RoadReflections)"""
const ROAD_SPECULAR := """
		// road gloss (ROAD_*): GGX of a rough dielectric (Schlick-GGX visibility), soft knee per light
		float ra = road_s > 0.0 ? (LIGHT_IS_DIRECTIONAL ? road_rough : min(road_rough, LAMP_ROUGH)) : ROAD_ROUGH_OLD; ra *= ra; float ra2 = ra * ra;
		float ndh = clamp(dot(NORMAL, h), 0.0, 1.0);
		float rd = ndh * ndh * (ra2 - 1.0) + 1.0;
		float rk = 0.5 * ra;
		float rv = 0.25 / ((cndl * (1.0 - rk) + rk) * (cndv * (1.0 - rk) + rk));
		float rs = ra2 / (PI * rd * rd) * rv * (ROAD_F0 + (1.0 - ROAD_F0) * schlick5(cldh)) * cndl;
		vec3 se = LIGHT_COLOR * rs * ATTENUATION * road_spec * (LIGHT_IS_DIRECTIONAL ? 1.0 : ROAD_LAMP);
		// soft knee at ROAD_SPEC_WHITE, and at ROAD_SPEC_REL × what this light's diffuse makes of the texture here
		// (the sheen brightens a lit road by a share, never lifts the darks: a dark night road stays dark)
		vec3 dl = LIGHT_COLOR * kd * ATTENUATION * ALBEDO;
		float sw = min(ROAD_SPEC_WHITE, ROAD_SPEC_REL * max(max(dl.r, dl.g), dl.b)) + 1e-7;
		float so = max(max(se.r, se.g), se.b);
		if (so > 1e-7) se *= sw * (1.0 - exp(-so / sw)) / so;
		if (road_s > 0.0) se = mix(se, road_glow(LIGHT_COLOR * ATTENUATION, rs, kd, LIGHT_IS_DIRECTIONAL ? 1.0 : SPECULAR_AMOUNT, LIGHT_IS_DIRECTIONAL, dot(LIGHT, VIEW_MATRIX[1].xyz)), road_s);
		SPECULAR_LIGHT += se;
"""
## A road that brings its own grain: its texture's roughness and normal map (Remastered's road strips, Reimagined's corridor).
## ROAD_OWN, in fragment(): from `rough` (the roughness here, about ROAD_OWN_MEAN on average: road_own) and `world_p` the gloss, the tag
## and `m_rough` (a varying) for ROAD_GLOW, in TRACK_LIGHT's slot: road_glow on that roughness and normal.
const ROAD_OWN := """	road_s = 0.0; road_film = 0.0; road_g = 1.0;
	float rg = 0.5;
	if (ROAD_MAIN) {
		road_s = road_sheen; road_film = road_damp;
		rg = clamp(clamp(0.5 + road_grain_at(world_p.xz, 0.0), 0.0, 1.0) - 3.0 * road_grain * (rough - ROAD_OWN_MEAN), 0.0, 1.0);
		road_g = mix(GRAIN_OWN.x, GRAIN_OWN.y, rg);
		m_rough = mix(rough + 0.08 * road_s, 0.15, road_film);
		ALBEDO *= 1.0 - WET_DARK * road_film;
	}
	ROUGHNESS = road_tag(rg, FRAGCOORD.xy);"""
static func road_own(mean: float) -> String: return ROAD_OWN.replace("ROAD_OWN_MEAN", str(mean))
const ROAD_GLOW := """		if (road_s > 0.0 && cndl > 0.0) {        // the broad glow of the game's road, on this surface's roughness and normal
			float ra = LIGHT_IS_DIRECTIONAL ? m_rough : min(m_rough, LAMP_ROUGH + (m_rough - 0.6)); ra *= ra; float ra2 = ra * ra;
			float ndh = clamp(dot(NORMAL, h), 0.0, 1.0);
			float rd = ndh * ndh * (ra2 - 1.0) + 1.0; float rk = 0.5 * ra;
			float rs = ra2 / (PI * rd * rd) * 0.25 / ((cndl * (1.0 - rk) + rk) * (cndv * (1.0 - rk) + rk)) * (0.04 + 0.96 * schlick5(cldh)) * cndl;
			SPECULAR_LIGHT += road_s * road_glow(LIGHT_COLOR * ATTENUATION, rs, kd, LIGHT_IS_DIRECTIONAL ? 1.0 : SPECULAR_AMOUNT, LIGHT_IS_DIRECTIONAL, dot(LIGHT, VIEW_MATRIX[1].xyz));
		}"""
## A road shader kept as a file (Reimagined's corridor.gdshader; any other whose road is only a part of its surface) with the shared road in it: the define
## ROAD_LIT, road_funcs(), "ROAD_OWN" and "ROAD_MAIN" in it filled in (inside #ifdef ROAD_LIT: the file alone compiles without), and TRACK_LIGHT's
## light() behind it: the headlights as on every track surface, the sun and the lamps with Lambert's diffuse (Godot's default, as what lies
## beside such a road has it) and ROAD_GLOW. Beside the road (road_s 0; the shader scales it) and in the car's probe they get Godot's own highlight for
## `plain` = SPECULAR, ROUGHNESS. Its materials belong into road_extra. `mean`: the mean of its `rough` on the road.
static func with_road(code: String, mean: float) -> String:
	var lit := TRACK_LIGHT.replace("(1.0 / PI) * fdv * fdl * cndl", "(1.0 / PI) * cndl")
	return code.replace("ROAD_OWN", road_own(mean)).replace("ROAD_MAIN", ROAD_MAIN) \
		.replace("shader_type spatial;", "shader_type spatial;\n#define ROAD_LIT" + road_funcs() + "varying float m_rough;\nvarying vec2 plain;\n") + "\n" + CarLights.track_light_consts() + sun_light_consts() + lit % (PLAIN_SPECULAR + ROAD_GLOW + "\n")
const PLAIN_SPECULAR := """
		if (road_s < 1.0 && cndl > 0.0) {        // Godot's own GGX highlight (scene_forward_lights_inc.glsl)
			float pa = plain.y * plain.y; float pa2 = pa * pa; float pf = 0.16 * plain.x * plain.x;
			float ndh = clamp(dot(NORMAL, h), 0.0, 1.0); float pd = ndh * ndh * (pa2 - 1.0) + 1.0;
			float pv = 0.5 / mix(2.0 * cndl * cndv, cndl + cndv, pa);
			SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * ((1.0 - road_s) * SPECULAR_AMOUNT * cndl * pv * pa2 / (PI * pd * pd) * mix(pf, clamp(pf * 16.5, 0.0, 1.0), schlick5(cldh)));
		}
"""
static func road_uniforms() -> String:
	return "uniform float road_rough = %.3f;\nconst float ROAD_ROUGH_OLD = %.4f;\nuniform float road_spec = 0.0;\nconst float ROAD_F0 = %.4f;\nconst float ROAD_LAMP = %.4f;\nconst float ROAD_SPEC_WHITE = %.4f;\nconst float ROAD_SPEC_REL = %.4f;\n" % [
		ROAD_ROUGHNESS.x, ROAD_ROUGHNESS.x, ROAD_F0, ROAD_LAMP, ROAD_SPEC_WHITE, ROAD_SPEC_REL] + road_funcs()
## Road reflections' quality (RoadReflections): march steps (0 = off) and the longest ray.
const SSR_STEPS_DEFAULT := 24
const SSR_STEPS_MAX := 64
const SSR_REACH_DEFAULT := 100.0
const SSR_REACH_MIN := 10.0
const SSR_REACH_MAX := 150.0

## Folder of the per-track emissive light lists (emissive_<T>.json, our own measurement, committed).

var glow_gain := 1.0                   # game panel "Light glow" (--glow=<k>, 0 ... 2): × the emission of painted lights
var far_glow := FAR_GLOW_DEFAULT       # game panel "Far glow" (--farglow=<k>, 0 ... FAR_GLOW_MAX): peak mips of the emission
var far_glow_texs: Array[ImageTexture] = []   # the glowing sprites' emission textures (mean / peak chains as meta)
var glow_view := false                 # --glowview: the emissive mask in magenta (debug)
var emissive_mats: Array[ShaderMaterial] = []   # the current track's emissive materials (apply_to)
var sprite_emit_mats: Array = []      # [BaseMaterial3D, strength] of the glowing sprites (main.gd _collect_prop_anim, static_sprite_emission)
var road_mats: Array[ShaderMaterial] = []   # the current track's road materials (apply_to)
var road_extra: Array[ShaderMaterial] = []  # other shaders' materials on road strips (RemasteredMaterial): get "road_gloss" = road_k()
var road_gloss := ROAD_GLOSS_DEFAULT  # game panel "Road gloss" (--roadgloss=<k>, 0 ... ROAD_GLOSS_MAX; 0 = matte, the old look)
var road_sky := 1.0                   # game panel "Road sky reflection" (--roadsky=<k>, 0 ... ROAD_SKY_MAX)
var road_grain := 1.0                 # game panel "Road grain" (--roadgrain=<k>, 0 ... 1)
var wetness := 0.0                    # game panel "Road dampness" (--roadwet=<k>): 0 = dry ... 1 = wet (for the rain TODO)
var road_scene := {}                  # the loaded track's LIGHT_SCENE entry (apply_to)
var ssr_steps := SSR_STEPS_DEFAULT    # game panel "Road reflection steps" (--ssrsteps=<n>, --nossr = 0: off)
var ssr_reach := SSR_REACH_DEFAULT    # game panel "Road reflection reach" (--ssrreach=<m>)
var refl: RoadReflections             # the reflections effect (PostFx.road_refl, set by main.gd)
var road_labels: Array[Label] = []

## Puts TRACK_SHADER on every surface of the track model except the roadside props (prop_<i>, see TRACK_SHADER),
## one ShaderMaterial per glb material, texture variant and road / not road (kept on the glb material as meta
## "track_mat_<V>" / "track_mat_<V>_road", so a second load of the cached glb finds it; `variant` = main.gd variant;
## main.gd _apply_variant has put the glb materials back on the meshes).
## Materials listed in data/lights/emissive_<track>.json get the emissive variant (TRACK_EMISSION) with their entry's
## values; they are collected in emissive_mats for the "Light glow" gain (set_glow). The road strips (`road`'s
## TrackSurfaces.road_strips, by the mesh name terrain_chunk_<chunk>_<strip>_...) get the road variant (ROAD_*):
## collected in road_mats for the "Road gloss" (set_road_gloss).
func apply_to(root: Node, track: String, variant: String, road: TrackRoad = null) -> void:
	var emit := load_emissive(track)   # glb material name -> entry
	emissive_mats.clear(); road_mats.clear(); road_extra.clear()
	road_scene = SceneLight.light_scene(track, variant)
	road_base = float(road_scene.get("road_gloss", ROAD_GLOSS_BASE))
	var strips := PackedByteArray()
	var surf := TrackSurfaces.for_road(road) if road != null else null
	if surf != null: strips = surf.road_strips(road)
	var re := RegEx.create_from_string("^terrain_chunk_(\\d+)_(\\d)_")
	var shaders := {}     # alpha scissor? + 2 × emissive? + 4 × road? -> Shader
	var done := [{}, {}]  # [not road, road]: BaseMaterial3D -> ShaderMaterial
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		var mi := n as MeshInstance3D
		if mi != null and str(mi.name).begins_with("prop_"): continue     # with its children (sun_shadow)
		for c in n.get_children(): stack.append(c)
		if mi == null or mi.mesh == null: continue
		var is_road := false
		var rm := re.search(str(mi.name))
		if rm != null:
			var si := int(rm.get_string(1)) * 10 + int(rm.get_string(2))
			is_road = si < strips.size() and strips[si] == 1
		for s in mi.mesh.get_surface_count():
			var sm := mi.mesh.surface_get_material(s) as ShaderMaterial    # already replaced (no main.gd _apply_variant)
			if sm != null and sm.has_meta("emissive") and not sm in emissive_mats: emissive_mats.append(sm)
			if sm != null and sm.has_meta("road") and not sm in road_mats: road_mats.append(sm)
			var bm := mi.mesh.surface_get_material(s) as BaseMaterial3D
			if bm == null or bm.albedo_texture == null: continue
			var mkey := "track_mat_" + variant + ("_road" if is_road else "")
			var dn: Dictionary = done[int(is_road)]
			if not dn.has(bm) and bm.has_meta(mkey):         # built on an earlier load of this variant
				var cm: ShaderMaterial = bm.get_meta(mkey)
				if cm.has_meta("emissive") and not cm in emissive_mats: emissive_mats.append(cm)
				if cm.has_meta("road") and not cm in road_mats: road_mats.append(cm)
				dn[bm] = cm
			if not dn.has(bm):
				# the road never has holes: a few stray see-through texels (CY1 T: 0.5 %) would send it, with alpha to coverage,
				# to the transparent pass, drawn over the tyre smoke and the skid marks
				var cut := bm.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR and not is_road
				var e: Dictionary = emit.get(bm.resource_name, {})
				var glow := not e.is_empty()
				var key := int(cut) + 2 * int(glow) + 4 * int(is_road)
				if not shaders.has(key):
					var sh := Shader.new()
					sh.code = TRACK_SHADER % [PostFx.A2C_RENDER_MODE if cut else "",
						(TRACK_EMISSION_UNIFORMS if glow else "") + (road_uniforms() if is_road else ""),
						"ALPHA = c.a; ALPHA_SCISSOR_THRESHOLD = 0.5; " + PostFx.a2c_fragment("albedo_tex") if cut else "",   # as main.gd _fix_alpha_materials
						ROAD_FRAGMENT.replace("ROAD_MAIN", ROAD_MAIN) if is_road else "",
						TRACK_EMISSION if glow else "", CarLights.track_light_consts() + sun_light_consts()] + TRACK_LIGHT % (ROAD_SPECULAR if is_road else "")
					shaders[key] = sh
				var m := ShaderMaterial.new(); m.shader = shaders[key]; m.resource_name = bm.resource_name
				m.set_shader_parameter("albedo_tex", bm.albedo_texture); m.set_shader_parameter("albedo_col", bm.albedo_color)
				m.set_shader_parameter("uv_scale", bm.uv1_scale); m.set_shader_parameter("uv_offset", bm.uv1_offset)
				if not e.is_empty():
					var th: Array = e.get("threshold", [0.5, 0.8])
					var box: Array = e.get("uv", [0.0, 0.0, 1.0, 1.0])
					var tint: Array = e.get("tint", [1.0, 1.0, 1.0])
					m.set_shader_parameter("emit_lum", Vector2(th[0], th[1]))
					m.set_shader_parameter("emit_box", Vector4(box[0], box[1], box[2], box[3]))
					m.set_shader_parameter("emit_tint", Vector3(tint[0], tint[1], tint[2]))
					m.set_shader_parameter("emit_strength", float(e.get("strength", 1.0)))
					m.set_shader_parameter("emit_peak", track_peak_emission(bm.albedo_texture, Vector2(th[0], th[1]),
						Vector4(box[0], box[1], box[2], box[3])))
					m.set_meta("emissive", true)
					emissive_mats.append(m)
				if is_road:
					m.set_meta("road", true)
					road_mats.append(m)
				dn[bm] = m
				bm.set_meta(mkey, m)
			mi.mesh.surface_set_material(s, dn[bm])
	set_glow(glow_gain)
	set_road_gloss(road_gloss)

## data/lights/emissive_<track>.json: {"entries": [{"texture", "threshold": [lo, hi], "strength", "tint"?, "uv"?, "comment"}]}.
## "texture" is the glb material name ("background/0/12A0") or the FAM id ("0/12A0" = background/0/12A0).
## Returns material name -> entry; {} without a file.
static func load_emissive(track: String) -> Dictionary:
	var out := {}
	var path := GamePaths.light_json("emissive", track)
	if not FileAccess.file_exists(path): return out
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (data is Dictionary): push_warning("bad JSON: " + path); return out
	for e in data.get("entries", []):
		var t := str(e.get("texture", ""))
		if not (t.begins_with("background/") or t.begins_with("foreground/")): t = "background/" + t
		out[t] = e
	return out

## data/lights/emissive_<track>.json "sprites": [{"descr" | "material", "threshold": [lo, hi], "strength", "saturation"?, "uv"?,
## "comment"}]. Entries with "descr": animated descriptions; returns description -> entry; {} without a file or list.
static func load_sprite_emissive(track: String) -> Dictionary:
	var out := {}
	for e: Dictionary in sprite_entries(track):
		if e.has("descr"): out[int(e.descr)] = e
	return out

## The static "sprites" entries (with "material", see static_sprite_emission): glb material name -> entry.
static func load_static_sprite_emissive(track: String) -> Dictionary:
	var out := {}
	for e: Dictionary in sprite_entries(track):
		if e.has("material") and not e.has("descr"): out[str(e.material)] = e
	return out

static func sprite_entries(track: String) -> Array:
	var path := GamePaths.light_json("emissive", track)
	if not FileAccess.file_exists(path): return []
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (data is Dictionary): return []
	return data.get("sprites", [])

## Emission texture of a sprite frame: rgb × smoothstep(lo, hi, max(r, g, b)) (the HSV value: neon is saturated, so
## not the luminance) × smoothstep(s_lo, s_hi, HSV saturation) if the entry has "saturation" (keeps white glints of an
## unlit lens dark), 0 outside the entry's uv box (u0, v0, u1, v1, v down), × the entry's "tint" (rgb factor 0 ... 1,
## optional: TR3's grey-green lantern glass glows warm); alpha kept.
func sprite_emission(src: Image, e: Dictionary) -> Texture2D:
	var img := src.duplicate() as Image
	if img.is_compressed(): img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	var th: Array = e.get("threshold", [0.55, 0.8])
	var box: Array = e.get("uv", [0.0, 0.0, 1.0, 1.0])
	var sat: Array = e.get("saturation", [])
	var tn: Array = e.get("tint", [1.0, 1.0, 1.0])
	var w := img.get_width(); var h := img.get_height()
	for y in h:
		for x in w:
			var c := img.get_pixel(x, y)
			var u := (x + 0.5) / w; var v := (y + 0.5) / h
			var mx := maxf(c.r, maxf(c.g, c.b))
			var m := smoothstep(float(th[0]), float(th[1]), mx)
			if sat.size() == 2: m *= smoothstep(float(sat[0]), float(sat[1]), (mx - minf(c.r, minf(c.g, c.b))) / maxf(mx, 1e-4))
			if u < float(box[0]) or u > float(box[2]) or v < float(box[1]) or v > float(box[3]): m = 0.0
			img.set_pixel(x, y, Color(c.r * m * float(tn[0]), c.g * m * float(tn[1]), c.b * m * float(tn[2]), c.a))
	return far_glow_texture(img)

## Emission texture with both mip chains (Far glow, FAR_GLOW_DEFAULT): the mean chain (generate_mipmaps, the old
## texture) and the peak chain (peak_mips) as meta "far_glow" [mean, peak, offset of mip 1]; the texture holds
## mean + far_glow × (peak − mean) (compose_far_glow). Registered in far_glow_texs for the slider.
func far_glow_texture(img: Image) -> ImageTexture:
	var peak := peak_mips(img)
	var mean := img.duplicate() as Image
	mean.generate_mipmaps()
	var t := ImageTexture.create_from_image(mean)
	t.set_meta("far_glow", [mean.get_data(), peak.get_data(), mean.get_mipmap_offset(1) if mean.get_mipmap_count() > 0 else 0])
	t.set_meta("far_k", 0.0)
	compose_far_glow(t)
	far_glow_texs.append(t)
	return t

## The texture's data = mean + far_glow × (peak − mean) per byte (mip 1 and below; mip 0 is the same in both).
func compose_far_glow(t: ImageTexture) -> void:
	if not t.has_meta("far_glow") or is_equal_approx(float(t.get_meta("far_k")), far_glow): return
	var ch: Array = t.get_meta("far_glow")
	var mean: PackedByteArray = ch[0]
	var peak: PackedByteArray = ch[1]
	var d := mean
	if is_equal_approx(far_glow, 1.0): d = peak
	elif far_glow > 0.0:
		d = mean.duplicate()
		var k := far_glow
		for i in range(int(ch[2]), d.size()):
			var a := mean[i]
			d[i] = clampi(int(a + k * (peak[i] - a) + 0.5), 0, 255)
	t.update(Image.create_from_data(t.get_width(), t.get_height(), true, Image.FORMAT_RGBA8, d))
	t.set_meta("far_k", far_glow)

## Mip chain of an RGBA8 image (without mipmaps) where every level is the per-channel maximum of the source block of
## the level above (2 × 2, 3 at an odd edge) instead of the mean: a thin bright line keeps its peak value at every
## distance (Far glow). Same layout as generate_mipmaps.
static func peak_mips(src: Image) -> Image:
	var out := src.duplicate() as Image
	out.generate_mipmaps()
	var data := out.get_data()
	var sw := src.get_width(); var sh := src.get_height()
	var prev := src.get_data()
	for lvl in range(1, out.get_mipmap_count() + 1):
		var dw := maxi(sw / 2, 1); var dh := maxi(sh / 2, 1)
		var cur := PackedByteArray(); cur.resize(dw * dh * 4)
		for y in dh:
			var y0 := y * sh / dh; var y1 := (y + 1) * sh / dh
			for x in dw:
				var x0 := x * sw / dw; var x1 := (x + 1) * sw / dw
				for c in 4:
					var mx := 0
					for yy in range(y0, y1):
						for xx in range(x0, x1):
							mx = maxi(mx, prev[(yy * sw + xx) * 4 + c])
					cur[(y * dw + x) * 4 + c] = mx
		var off := out.get_mipmap_offset(lvl)
		for i in cur.size(): data[off + i] = cur[i]
		prev = cur; sw = dw; sh = dh
	return Image.create_from_data(src.get_width(), src.get_height(), true, Image.FORMAT_RGBA8, data)

## Far glow source of an emissive track texture: texel × the TRACK_EMISSION mask (smoothstep of the sRGB luminance,
## 0 outside the uv box) per texel, sRGB, with the peak mip chain (peak_mips). Kept on the texture (meta) for reloads.
static func track_peak_emission(tex: Texture2D, lum: Vector2, box: Vector4) -> Texture2D:
	var key := "%s %s" % [lum, box]
	var cache: Dictionary = tex.get_meta("far_peak", {})
	if cache.has(key): return cache[key]
	var img := tex.get_image()
	if img == null or img.is_empty(): return null
	img = img.duplicate() as Image
	if img.is_compressed(): img.decompress()
	img.clear_mipmaps(); img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width(); var h := img.get_height()
	for y in h:
		for x in w:
			var c := img.get_pixel(x, y)
			var u := (x + 0.5) / w; var v := (y + 0.5) / h
			var m := smoothstep(lum.x, lum.y, 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b)
			if u < box.x or u > box.z or v < box.y or v > box.w: m = 0.0
			var l := c.srgb_to_linear()
			img.set_pixel(x, y, Color(l.r * m, l.g * m, l.b * m, c.a).linear_to_srgb())
	var t := ImageTexture.create_from_image(peak_mips(img))
	cache[key] = t; tex.set_meta("far_peak", cache)
	return t

## "Light glow" gain on every emissive track material and glowing sprite (0 = no emission at all: the look without
## this feature).
func set_glow(k: float) -> void:
	glow_gain = k
	for m in emissive_mats:
		m.set_shader_parameter("glow_gain", k); m.set_shader_parameter("mask_view", glow_view)
		m.set_shader_parameter("far_glow", far_glow)
	for ms: Array in sprite_emit_mats:
		(ms[0] as BaseMaterial3D).emission_energy_multiplier = float(ms[1]) * k

## Static glowing props (Reloaded only): "sprites" entries of data/lights/emissive_<T>.json with a "material" (the glb
## material name, e.g. "foreground/0/3200" for a bitmap slot or "props/2/0/assets/ANT" for a 3D model's texture; the
## naming differs per track) instead of a "descr": that material of the roadside props (prop_<i>, bitmaps and models)
## gets the emission texture of its own picture (sprite_emission: the same mask as for the animated sprites),
## operator multiply, energy = strength × "Light glow". One material is shared by every prop drawing that texture, so
## the cost does not depend on the prop count. The emission texture is kept on the material (meta), so a reload of
## the cached glb does not build it again. Tracks without such entries are untouched.
func static_sprite_emission(track_root: Node, track: String, variant: String) -> void:
	var want := load_static_sprite_emissive(track)    # material name -> entry
	if want.is_empty() or track_root == null: return
	var done := {}
	var stack: Array[Node] = [track_root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children(): stack.append(c)
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null or not str(mi.name).begins_with("prop_"): continue
		for s in mi.mesh.get_surface_count():
			var bm := mi.mesh.surface_get_material(s) as BaseMaterial3D
			if bm == null or done.has(bm) or not want.has(bm.resource_name) or bm.albedo_texture == null: continue
			done[bm] = true
			var e: Dictionary = want[bm.resource_name]
			var ekey := "sprite_emit_" + variant          # per texture variant (main.gd _apply_variant)
			if not bm.has_meta(ekey):
				var img := bm.albedo_texture.get_image()
				if img == null or img.is_empty(): continue
				bm.set_meta(ekey, sprite_emission(img, e))
			var st: ImageTexture = bm.get_meta(ekey)
			if not st in far_glow_texs: far_glow_texs.append(st)
			compose_far_glow(st)
			bm.emission_enabled = true; bm.emission_texture = st
			bm.emission = Color.WHITE; bm.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
			sprite_emit_mats.append([bm, float(e.get("strength", 1.0))])

## Game panel, light group below "Light strength" (Reloaded only): "Light glow" slider 0 ... 2, default 1, --glow=<k>:
## the gain of the emissive painted lights (data/lights/emissive_<T>.json, TRACK_EMISSION); 0 = the look without them.
## --glowview shows their mask in magenta. Then "Far glow" (same box) and the road rows (`road_box`, null: `box`).
func add_glow_control(box: VBoxContainer, road_box: VBoxContainer = null) -> void:
	var args := OS.get_cmdline_user_args()
	glow_view = "--glowview" in args
	for a in args:
		if a.begins_with("--glow="): glow_gain = clampf(float(a.substr(7)), 0.0, 2.0)
	var gl := Label.new(); gl.add_theme_font_size_override("font_size", 13)
	gl.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	var gs := HSlider.new(); gs.min_value = 0.0; gs.max_value = 2.0; gs.step = 0.05; gs.value = glow_gain
	gs.focus_mode = Control.FOCUS_NONE; gs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	gs.tooltip_text = "Glow of the lights painted into the track textures (1 = default, 0 = off);\nthe car reflects them"
	gl.tooltip_text = gs.tooltip_text; gl.mouse_filter = Control.MOUSE_FILTER_PASS
	var set_g := func(v: float) -> void: set_glow(v); gl.text = "Light glow × %.2f" % v
	gs.value_changed.connect(set_g); set_g.call(gs.value)
	var row := HBoxContainer.new(); box.add_child(row); row.add_child(gl); row.add_child(gs)
	add_far_glow_control(box)
	add_road_controls(road_box if road_box != null else box)

## Game panel, below "Light glow" (Reloaded only): "Far glow" slider 0 ... FAR_GLOW_MAX, default FAR_GLOW_DEFAULT,
## --farglow=<k>: how far the emission of the painted lights and glowing sprites is pulled from the mean towards the
## peak mip chain (FAR_GLOW_DEFAULT), so far thin lights keep their brightness and halo; 0 = the old look.
func add_far_glow_control(box: VBoxContainer) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--farglow="): far_glow = clampf(float(a.substr(10)), 0.0, FAR_GLOW_MAX)
	var fl := Label.new(); fl.add_theme_font_size_override("font_size", 13)
	fl.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	var fs := HSlider.new(); fs.min_value = 0.0; fs.max_value = FAR_GLOW_MAX; fs.step = 0.05; fs.value = far_glow
	fs.focus_mode = Control.FOCUS_NONE; fs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	fs.tooltip_text = "Keeps far thin lights (obelisks, tubes, neon 100 ... 500 m away) bright, so they bloom too\n(1 = default, 0 = the old look: they fade into their dark surroundings); near lights are unchanged"
	fl.tooltip_text = fs.tooltip_text; fl.mouse_filter = Control.MOUSE_FILTER_PASS
	var set_f := func(v: float) -> void: far_glow = v; fl.text = "Far glow × %.2f" % v; set_far_glow(v)
	fs.value_changed.connect(set_f); set_f.call(fs.value)
	var row := HBoxContainer.new(); box.add_child(row); row.add_child(fl); row.add_child(fs)

## "Far glow" on the track materials (uniform) and the sprite textures (composed per byte: TR4's 32 textures
## about 20 ms).
func set_far_glow(k: float) -> void:
	far_glow = k
	for m in emissive_mats: m.set_shader_parameter("far_glow", k)
	for t in far_glow_texs: compose_far_glow(t)

## The road's effective gloss: the panel's "Road gloss" × the track's base (road_base), as on the game's road
## (road_spec, the reflections); RemasteredMaterial's road strips get it as their "road_gloss".
func road_k() -> float:
	return road_gloss * road_base

## "Road gloss" (and the sky, the grain, the dampness, the reflection quality) on the road materials and the
## reflections effect.
func set_road_gloss(k_panel: float) -> void:
	road_gloss = k_panel
	var k := road_k()                    # the track's base × the panel
	var wet := wetness if k_panel > 0.0 else 0.0
	var sheen := maxf(float(road_scene.get("road_sheen", 1.0)), 1.0 if wet > 0.0 else 0.0)
	var rough := lerpf(lerpf(ROAD_ROUGHNESS.x, ROAD_ROUGHNESS.y, sheen), ROAD_WET_ROUGHNESS, wet)
	# the tag's five steps cover the widest grain on the track: Remastered's where it is on
	var span := ROAD_GRAIN_GLOSS if road_extra.is_empty() else ROAD_GRAIN_OWN
	for m in road_mats + road_extra:
		m.set_shader_parameter("road_tag_range", span)
		m.set_shader_parameter("road_sheen", sheen); m.set_shader_parameter("road_panel", k_panel)
		m.set_shader_parameter("road_grain", (road_grain if sheen > 0.0 else 0.0) * (1.0 - wet)); m.set_shader_parameter("road_damp", wet)
	for m in road_mats: m.set_shader_parameter("road_spec", ROAD_SPEC * k); m.set_shader_parameter("road_rough", rough)
	for m in road_extra: m.set_shader_parameter("road_gloss", k)
	if refl != null:
		refl.strength = k_panel * float(road_scene.get("road_refl", ROAD_REFL))
		refl.sky = road_sky * sheen; refl.rough = rough; refl.wet = wet; refl.gloss = span
		refl.steps = ssr_steps; refl.reach = ssr_reach
		refl.enabled = refl.strength > 0.0 and ssr_steps > 0
	if road_labels.size() >= 6:
		road_labels[0].text = "Road gloss × %.2f%s" % [k_panel, " (off)" if k <= 0.0 else ""]
		road_labels[1].text = "Road sky reflection × %.2f" % road_sky
		road_labels[2].text = "Road grain × %.2f" % road_grain
		road_labels[3].text = "Road dampness %.2f" % wetness
		road_labels[4].text = "Road reflection steps %d%s" % [ssr_steps, " (off)" if ssr_steps <= 0 else ""]
		road_labels[5].text = "Road reflection reach %d m" % roundi(ssr_reach)

## Game panel, below "Far glow" (Reloaded only): "Road gloss" 0 ... ROAD_GLOSS_MAX (--roadgloss=<k>), "Road
## sky reflection" (--roadsky=<k>), "Road grain" (--roadgrain=<k>), "Road dampness" (--roadwet=<k>), "Road
## reflection steps" 0 ... SSR_STEPS_MAX (--ssrsteps=<n>, --nossr), "Road reflection reach" (--ssrreach=<m>).
func add_road_controls(box: VBoxContainer) -> void:
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("--roadgloss="): road_gloss = clampf(float(a.substr(12)), 0.0, ROAD_GLOSS_MAX)
		if a.begins_with("--roadsky="): road_sky = clampf(float(a.substr(10)), 0.0, ROAD_SKY_MAX)
		if a.begins_with("--roadgrain="): road_grain = clampf(float(a.substr(12)), 0.0, 1.0)
		if a.begins_with("--roadwet="): wetness = clampf(float(a.substr(10)), 0.0, 1.0)
		if a.begins_with("--ssrsteps="): ssr_steps = clampi(int(a.substr(11)), 0, SSR_STEPS_MAX)
		if a.begins_with("--ssrreach="): ssr_reach = clampf(float(a.substr(11)), SSR_REACH_MIN, SSR_REACH_MAX)
	if "--nossr" in args: ssr_steps = 0
	if refl != null: refl.debug_view = 2 if "--ssrview=gloss" in args else int("--ssrview" in args)
	road_labels.clear()
	var rows := [
		["Gloss of the road surface: a soft sheen towards the sun and the lamps, and a broad reflection of the sky, the\nlamps and the surroundings. × the track's own values; 1 = default, 0 = matte. --roadgloss=<k>",
			ROAD_GLOSS_MAX, road_gloss, 0.05, func(v: float) -> void: set_road_gloss(v)],
		["How much of the sky the road reflects towards the horizon (1 = default, 0 = none). --roadsky=<k>",
			ROAD_SKY_MAX, road_sky, 0.05, func(v: float) -> void: road_sky = v; set_road_gloss(road_gloss)],
		["The stones of the asphalt, in its colour and its gloss (1 = default, 0 = none). --roadgrain=<k>",
			1.0, road_grain, 0.05, func(v: float) -> void: road_grain = v; set_road_gloss(road_gloss)],
		["A film of water on every road: darker, sharper reflections (0 = dry, the default). --roadwet=<k>",
			1.0, wetness, 0.05, func(v: float) -> void: wetness = v; set_road_gloss(road_gloss)],
		["Steps of each reflection ray: more = fewer gaps in thin reflections, a little more GPU time; 0 = no\nreflections (the sheen stays). --ssrsteps=<n>, --nossr",
			float(SSR_STEPS_MAX), float(ssr_steps), 1.0, func(v: float) -> void: ssr_steps = int(v); set_road_gloss(road_gloss)],
		["How far (m) a reflection ray looks for what it reflects. --ssrreach=<m>",
			SSR_REACH_MAX, ssr_reach, 5.0, func(v: float) -> void: ssr_reach = v; set_road_gloss(road_gloss)],
	]
	for i in rows.size():
		var r: Array = rows[i]
		var l := Label.new(); l.add_theme_font_size_override("font_size", 13)
		l.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
		l.tooltip_text = r[0]; l.mouse_filter = Control.MOUSE_FILTER_PASS
		road_labels.append(l)
		var sl := HSlider.new(); sl.min_value = SSR_REACH_MIN if i == rows.size() - 1 else 0.0; sl.max_value = r[1]; sl.step = r[3]
		sl.value = r[2]
		sl.focus_mode = Control.FOCUS_NONE; sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER; sl.tooltip_text = r[0]
		sl.value_changed.connect(r[4])
		var row := HBoxContainer.new(); box.add_child(row); row.add_child(l); row.add_child(sl)
	set_road_gloss(road_gloss)
