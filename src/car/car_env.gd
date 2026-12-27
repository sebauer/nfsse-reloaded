## Own reflections of the car paint (prototype, Reloaded only; panel "Own reflections (prototype)", --ownreflect=<0|1>,
## CarMesh.own_reflect, default off; docs/GRAPHICS.md "Own reflections"): what stands around the player's car as a cube
## map that the car's shader reads along any reflection vector (CarMesh.ENV_GLSL), scenery and sky in one picture.
## One SubViewport with one camera at the car; every drawn frame (at most FACE_HZ) it draws one of the six faces, the one
## that is the most overdue (_pick: the faces the camera sees mirrored come round more often). A CompositorEffect (_Copy)
## takes the linear HDR picture before any tone mapping into that face of an RGBA16F cube and makes its mip levels. Alpha =
## 1 / distance (0 = sky), so the shader can move an old or off-centre picture to where things are seen from the pixel's
## place (each face with its own capture place, env_at). The sky's blue is taken out here (METAL_SKY), so only sky pixels.
## Cheap: no sun shadows (every viewport would render all four cascades again): Godot leaves out lights whose layers the
## camera does not see, so the sun moves to SUN_LAYER, which every other camera sees, and the capture has a copy of it
## without shadows on COPY_LAYER. No lamp shadows, SDFGI, SSAO, bloom, volumetric fog; FAR m of view; coarser LODs.
## Nothing of this exists while it is off, headless or on the Compatibility renderer; no capture in tunnels and dark scenes.
class_name CarEnv
extends Node

const FACE := 256                   # px, a face's edge
const MIPS := 6                     # levels of the cube (256 ... 8 px)
const FACE_HZ := 120.0              # faces per second at most (all six: 50 ms)
const FAR := 400.0                  # m
const LOD_PX := 4.0                 # mesh LOD threshold (the main view: 1)
const MAX_RADIANCE := 16.0          # lamps' cores in the capture (an outlier would smear over the small mips)
const SKY_SAT := 0.2                # saturation of the replaced blue sky (METAL_SKY.w 0.3 x the painted terms' SKY_SATURATION, about)
const SCENERY_LIFT := 0.04          # x the scene's ambient, added to everything but the sky: dark woods do not turn dark paint black
const JUMP := 30.0                  # m in one frame: the car was put somewhere else, all faces anew
const SUN_LAYER := 1 << 1           # the sun's own layer while this is on (nothing else is on it)
const COPY_LAYER := 1 << 24         # above the cameras' 20 layers: the capture's sun
## Cube faces in Vulkan's order +x -x +y -y +z -z: [view direction, up]. A camera's picture is the face mirrored left to
## right (cube maps are left-handed); _Copy turns it round.
const FACES := [[Vector3.RIGHT, Vector3.UP], [Vector3.LEFT, Vector3.UP], [Vector3.UP, Vector3.FORWARD],
	[Vector3.DOWN, Vector3.BACK], [Vector3.BACK, Vector3.UP], [Vector3.FORWARD, Vector3.UP]]

var tex: TextureCubemapRD           # the cube, null = not available
var at := PackedVector3Array()      # where each face was drawn from (world)
var ready_faces := 0                # bits: faces drawn since the last start
var drawn := 0                      # faces drawn so far
var vp: SubViewport
var sun: DirectionalLight3D
var _env: Environment
var _cam: Camera3D
var _copy_sun: DirectionalLight3D
var _fx: _Copy
var _age := PackedFloat32Array()
var _wait := 0.0
var _on := false

func setup(s: DirectionalLight3D) -> void:
	sun = s

## Per drawn frame, after the car was placed: draws a face if the car wants it. True: the shader may read the cube.
func update(dt: float, m: CarMesh, view: Camera3D, env: Environment) -> void:
	var want := m != null and CarMesh.own_reflect and CarMesh.materials_on and m.boost_weight() > 0.0
	if want and vp == null: _build()
	if want and tex == null: want = false
	if want != _on: _switch(want)
	if not _on:
		if m != null: m.set_env(null, at)
		return
	var p := m.to_global(Vector3(0, CarMesh.PROBE_HEIGHT, 0))
	var last := at[_last] if ready_faces != 0 else p
	if last.distance_to(p) > JUMP: ready_faces = 0
	for i in 6: _age[i] += dt
	_wait -= dt
	if _wait <= 0.0 or ready_faces != 63:
		_wait = maxf(_wait + 1.0 / FACE_HZ, 0.0)
		_draw(_pick(view), p, m, env)
	else: vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	m.set_env(tex if ready_faces == 63 else null, at)

var _last := 0

## The most overdue face: its age × how much of it the camera sees mirrored (roof and bonnet: what is ahead and above; the
## doors: the sides), the ground and what lies behind the camera less often.
func _pick(view: Camera3D) -> int:
	var fwd := -view.global_basis.z
	var best := -1; var b := -1.0
	for i in 6:
		var d: Vector3 = FACES[i][0]
		var w := 1.0 + 0.6 * d.dot(Vector3(fwd.x, 0.0, fwd.z).normalized()) if absf(d.y) < 0.5 else 0.7
		var s := _age[i] * w + (1.0e6 if ready_faces & (1 << i) == 0 else 0.0)
		if s > b: b = s; best = i
	return best

func _draw(i: int, p: Vector3, m: CarMesh, env: Environment) -> void:
	_copy_sun.global_transform = sun.global_transform
	_copy_sun.light_color = sun.light_color; _copy_sun.light_energy = sun.light_energy
	_copy_sun.light_specular = sun.light_specular; _copy_sun.visible = sun.visible
	_sync_env(env)
	_cam.global_transform = Transform3D(Basis.looking_at(FACES[i][0], FACES[i][1]), p)
	_fx.face = i
	var k := m.metal_k() * m.boost_weight()
	_fx.sky = PackedFloat32Array([CarMesh.METAL_SKY.x * k, CarMesh.METAL_SKY.y, CarMesh.METAL_SKY.z, SKY_SAT])
	_fx.sky_gain = CarMesh.METAL_SKY_GAIN
	_fx.lift = (CarMesh.sky.get("amb", Vector3.ZERO) as Vector3) * SCENERY_LIFT
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	at[i] = p; _age[i] = 0.0; _last = i; ready_faces |= 1 << i; drawn += 1

func _switch(on: bool) -> void:
	_on = on
	ready_faces = 0; _wait = 0.0
	sun.layers = SUN_LAYER if on else 1
	_copy_sun.visible = on
	if not on: vp.render_target_update_mode = SubViewport.UPDATE_DISABLED

const SYNC := ["sky", "background_mode", "background_color", "background_energy_multiplier", "sky_custom_fov", "sky_rotation",
	"ambient_light_source", "ambient_light_color", "ambient_light_energy", "ambient_light_sky_contribution",
	"reflected_light_source", "fog_enabled", "fog_density", "fog_light_color", "fog_light_energy", "fog_sun_scatter",
	"fog_sky_affect", "fog_aerial_perspective", "fog_mode", "fog_height", "fog_height_density"]

func _sync_env(env: Environment) -> void:
	for n: String in SYNC:
		var v: Variant = env.get(n)
		if _env.get(n) != v: _env.set(n, v)

func _build() -> void:
	at.resize(6); _age.resize(6)
	if DisplayServer.get_name() == "headless" or RenderingServer.get_rendering_device() == null: return
	vp = SubViewport.new(); vp.name = "car_env"; vp.size = Vector2i(FACE, FACE)
	vp.positional_shadow_atlas_size = 0; vp.mesh_lod_threshold = LOD_PX
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vp)
	_env = Environment.new(); _env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	_copy_sun = DirectionalLight3D.new(); _copy_sun.name = "car_env_sun"; _copy_sun.layers = COPY_LAYER; _copy_sun.visible = false
	_copy_sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	vp.add_child(_copy_sun)
	_cam = Camera3D.new(); _cam.fov = 90.0; _cam.near = 0.1; _cam.far = FAR; _cam.environment = _env
	_cam.cull_mask = (0xFFFFF & ~CarMesh.CAR_LAYER & ~Cockpit.PROBE_LAYERS & ~CarLights.GLARE_LAYER & ~ReimaginedMaterial.DETAIL_LAYER
			& ~SUN_LAYER) | COPY_LAYER
	_fx = _Copy.new()
	var c := Compositor.new(); c.compositor_effects = [_fx]; _cam.compositor = c
	vp.add_child(_cam); _cam.current = true
	if not _fx.cube.is_valid(): return
	tex = TextureCubemapRD.new(); tex.texture_rd_rid = _fx.cube

func _exit_tree() -> void:
	if tex != null: tex.texture_rd_rid = RID()

## The drawn face into the cube: colour, sky (METAL_SKY), 1 / distance, mips.
class _Copy extends CompositorEffect:
	const FACE_SHADER := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 0) uniform sampler2D color_tex;
layout(set = 0, binding = 1) uniform sampler2D depth_tex;
layout(rgba16f, set = 0, binding = 2) uniform restrict writeonly image2D face_img;
layout(push_constant, std430) uniform Params {
	vec4 sky;      // METAL_SKY (x x strength)
	vec4 p;        // METAL_SKY_GAIN, the projection's e, f (z' = e z + f), highest radiance
	vec4 lift;     // SCENERY_LIFT
} q;
void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	ivec2 sz = imageSize(face_img);
	if (px.x >= sz.x || px.y >= sz.y) return;
	ivec2 s = ivec2(sz.x - 1 - px.x, px.y);
	vec3 c = max(texelFetch(color_tex, s, 0).rgb, vec3(0.0));
	float d = texelFetch(depth_tex, s, 0).r;
	float inv = 0.0;
	if (d <= 0.0) {
		float w = q.sky.x * smoothstep(q.sky.y, q.sky.z, (c.b - c.r) / max(c.b, 1e-4));
		c = mix(c, q.p.x * mix(vec3(dot(c, vec3(0.2126, 0.7152, 0.0722))), c, q.sky.w), w);
	} else {
		c += q.lift.rgb;
		vec2 n = (vec2(s) + 0.5) / vec2(sz) * 2.0 - 1.0;
		inv = (d + q.p.y) / (q.p.z * sqrt(1.0 + dot(n, n)));
	}
	float m = max(c.r, max(c.g, c.b));
	if (m > q.p.w) c *= q.p.w / m;
	imageStore(face_img, px, vec4(c, inv));
}
"""
	const MIP_SHADER := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 0) uniform sampler2D src_tex;
layout(rgba16f, set = 0, binding = 1) uniform restrict writeonly image2D dst_img;
void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	ivec2 sz = imageSize(dst_img);
	if (px.x >= sz.x || px.y >= sz.y) return;
	imageStore(dst_img, px, textureLod(src_tex, (vec2(px) + 0.5) / vec2(sz), 0.0));   // between 4 texels: their mean
}
"""
	var cube := RID()
	var face := 0
	var sky := PackedFloat32Array([0.0, 0.05, 0.4, 0.3])
	var sky_gain := 0.85
	var lift := Vector3.ZERO
	var _rd: RenderingDevice
	var _shaders: Array[RID] = []
	var _pipes: Array[RID] = []
	var _lin := RID()
	var _views: Array[RID] = []      # [face * MIPS + mip]
	var _warned := false

	func _init() -> void:
		effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
		_rd = RenderingServer.get_rendering_device()
		if _rd != null: RenderingServer.call_on_render_thread(_init_rd)

	func _init_rd() -> void:
		for src: String in [FACE_SHADER, MIP_SHADER]:
			var s := RDShaderSource.new(); s.language = RenderingDevice.SHADER_LANGUAGE_GLSL; s.source_compute = src.strip_edges()
			var spirv := _rd.shader_compile_spirv_from_source(s)
			if spirv.compile_error_compute != "": push_error("CarEnv: " + spirv.compile_error_compute); return
			_shaders.append(_rd.shader_create_from_spirv(spirv)); _pipes.append(_rd.compute_pipeline_create(_shaders[-1]))
		var ss := RDSamplerState.new()
		ss.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR; ss.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
		ss.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE; ss.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
		_lin = _rd.sampler_create(ss)
		var f := RDTextureFormat.new()
		f.texture_type = RenderingDevice.TEXTURE_TYPE_CUBE; f.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
		f.width = FACE; f.height = FACE; f.array_layers = 6; f.mipmaps = MIPS
		f.usage_bits = (RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
				| RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT)
		cube = _rd.texture_create(f, RDTextureView.new())
		_rd.texture_clear(cube, Color(0, 0, 0, 0), 0, MIPS, 0, 6)
		for i in 6:
			for l in MIPS: _views.append(_rd.texture_create_shared_from_slice(RDTextureView.new(), cube, i, l, 1, RenderingDevice.TEXTURE_SLICE_2D))

	func _notification(what: int) -> void:
		if what == NOTIFICATION_PREDELETE and _rd != null:
			for rid: RID in _pipes + _shaders + [_lin] + _views + [cube]:
				if rid.is_valid(): _rd.free_rid(rid)

	func _render_callback(_type: int, rdata: RenderData) -> void:
		var rsb := rdata.get_render_scene_buffers() as RenderSceneBuffersRD
		if rsb == null or _pipes.size() < 2 or rsb.get_internal_size() != Vector2i(FACE, FACE): return
		var proj := rdata.get_render_scene_data().get_cam_projection()
		var v := face * MIPS
		var st := UniformSetCacheRD.get_cache(_shaders[0], 0, [
			RoadReflections._uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 0, [_lin, rsb.get_color_layer(0)]),
			RoadReflections._uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 1, [_lin, rsb.get_depth_layer(0)]),
			RoadReflections._uniform(RenderingDevice.UNIFORM_TYPE_IMAGE, 2, [_views[v]])])
		var pc := sky + PackedFloat32Array([sky_gain, proj.z.z, proj.w.z, MAX_RADIANCE, lift.x, lift.y, lift.z, 0.0])
		_run(0, st, pc.to_byte_array(), FACE)
		for l in range(1, MIPS):
			_run(1, UniformSetCacheRD.get_cache(_shaders[1], 0, [
				RoadReflections._uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 0, [_lin, _views[v + l - 1]]),
				RoadReflections._uniform(RenderingDevice.UNIFORM_TYPE_IMAGE, 1, [_views[v + l]])]), PackedByteArray(), FACE >> l)

	func _run(i: int, uset: RID, pc: PackedByteArray, px: int) -> void:
		var cl := _rd.compute_list_begin()
		_rd.compute_list_bind_compute_pipeline(cl, _pipes[i])
		_rd.compute_list_bind_uniform_set(cl, uset, 0)
		if not pc.is_empty(): _rd.compute_list_set_push_constant(cl, pc, pc.size())
		@warning_ignore("integer_division")
		var g := (px + 7) / 8
		_rd.compute_list_dispatch(cl, g, g, 1)
		_rd.compute_list_end()
