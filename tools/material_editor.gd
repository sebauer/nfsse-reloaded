## Material map editor (a tool, not part of the game): paints the material class of every texel of a car's body
## textures (data/materials/<CAR>.json, toolkit/docs/FORMATS.md "Car material maps") by hand, with the car drawn next to
## it exactly as in the game (CarMesh, the same lit shaders) and updated with every stroke. The data side (raster,
## undo-free state, save) is tools/material_map_edit.gd; this file is the UI.
##   Godot --path . res://tools/material_editor.tscn [-- --car=DVIPER]
## Left: car and texture pickers, the six classes (keys 1 ... 6), tools (B brush, R rectangle, F flood fill,
## I eyedropper; Alt+click picks with any tool), brush size, overlay and its opacity, the 3D class tint, the 3D
## highlight of the shown texture's surfaces (H), the sun's azimuth / elevation (preview only), save.
## Middle: the texture, nearest-filtered, with the classes tinted over it; wheel zooms, middle or right drag pans.
## Right: the car; left drag orbits, wheel zooms, Shift+left paints at the clicked texel with the current tool.
## Ctrl+Z / Ctrl+Y (Ctrl+Shift+Z) undo / redo (UNDO_MAX steps), Ctrl+S saves. Unsaved changes are asked about when
## switching the car or quitting.
## Test options: --selftest (headless: scripted edits, undo / redo, the 3D class texture; prints PASS / FAIL, never
## saves), --shot=<abs png> (save a frame after load and quit), --teststroke (with --shot: a scripted stroke first,
## not saved), --texture=<key>, --highlight (highlight on), --sunaz=<deg> / --sunel=<deg> (sun azimuth / elevation).
extends Control

const UNDO_MAX := 100
enum Tool { BRUSH, RECT, FILL, PICK }
const TOOL_NAMES := ["Brush (B)", "Rectangle (R)", "Flood fill (F)", "Eyedropper (I)"]
const TOOL_KEYS := [KEY_B, KEY_R, KEY_F, KEY_I]
const PANEL_W := 270
const SHOT_FRAMES := 45
## Highlight of the surfaces that use the shown texture (H): a hatched overlay in a colour none of the six classes
## has (CarMesh.MAT_PARAMS preview colours), drawn as next_pass of those body materials only; the same wells and alpha
## cut-out as BODY_LIT_SHADER, pulled 0.2 % towards the camera so it never fights the body's depth.
const HL_COLOUR := Color(0.55, 1.0, 0.0)
const HL_SHADER := """
shader_type spatial;
render_mode unshaded, cull_back, blend_mix, depth_draw_never, skip_vertex_transform, shadows_disabled;
const int N = 24;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform int wells = 0;
uniform vec4 well_a[4];
uniform float well_top[96];
uniform vec3 hl_col = vec3(0.55, 1.0, 0.0);
varying vec3 mpos;
void vertex() {
	mpos = VERTEX;
	VERTEX = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz * 0.998;
	NORMAL = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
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
	if (texture(albedo_tex, UV).a < 0.5) discard;
	float stripe = step(0.5, fract((FRAGCOORD.x + FRAGCOORD.y) / 14.0));
	ALBEDO = hl_col;
	ALPHA = mix(0.35, 0.75, stripe);
}
"""
## Sun preview (azimuth = SceneLight's heading, 0 ... 360; elevation SUN_EL_MIN ... SUN_EL_MAX), start and reset =
## SceneLight.SUN_ROTATION_DEG. Turns the editor's SceneLight sun only (with its depth bias and the coat's glint).
const SUN_EL_MIN := 5.0
const SUN_EL_MAX := 90.0

var ed: MaterialMapEdit
var cars := PackedStringArray()
var key := ""                    # the texture shown
var cls := 0                     # the class painted (MAT_CLASSES index)
var tool := Tool.BRUSH
var tool_before_pick := Tool.BRUSH
var brush := 1
var same_colour := false
var overlay_on := true
var overlay_alpha := 0.5
var undo: Array = []             # [key, ids before, ids after]
var redo: Array = []
var stroke_before := PackedByteArray()   # ids of `key` when the current stroke began (empty: no stroke)
var stroke_last := Vector2i(-1, -1)
var pending_3d := {}             # keys whose class texture must be re-uploaded this frame
var pending_overlay := false
var cls_tex := {}                # key -> ImageTexture (R8 class ids) shared with the car's materials
var cls_img := {}                # key -> the Image last uploaded into it (--selftest: headless textures keep no data)
var pic_tex: ImageTexture        # the shown picture
var ov_img: Image
var ov_tex: ImageTexture
var highlight_on := false
var hl_shader: Shader
var hl_mats := {}                # body ShaderMaterial -> its highlight material (next_pass while its key is shown)

# UI
var car_pick: OptionButton
var tex_pick: OptionButton
var cls_buttons: Array[Button] = []
var tool_buttons: Array[Button] = []
var brush_label: Label
var brush_slider: HSlider
var info: Label
var status: Label
var view: TexView
var sun_az_label: Label
var sun_az_slider: HSlider
var sun_el_label: Label
var sun_el_slider: HSlider
var dialog: ConfirmationDialog
var dialog_save: Button
var dialog_then := Callable()

# 3D
var vp: SubViewport
var vp_box: SubViewportContainer
var world: Node3D
var scene_light: SceneLight
var car_root: Node3D
var car_mesh: CarMesh
var cam: Camera3D
var orbit := Vector3(deg_to_rad(-35.0), deg_to_rad(18.0), 6.5)    # yaw, pitch, distance
var orbit_target := Vector3(0, 0.6, 0)
var orbiting := false
var painting_3d := false
var tris := []                   # [key, local positions, uvs] per body surface (Shift+click painting)

var shot_path := ""
var shot_wait := -1
var test_stroke := false

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var want := "DVIPER"
	var want_tex := ""
	var sun0 := SceneLight.sun_elev_heading(SceneLight.SUN_ROTATION_DEG)
	var sun_el := sun0.x; var sun_az := sun0.y
	for a in args:
		if a.begins_with("--sunaz="): sun_az = float(a.substr(8))
		if a.begins_with("--sunel="): sun_el = float(a.substr(8))
		if a.begins_with("--car="): want = a.substr(6).to_upper()
		if a.begins_with("--texture="): want_tex = a.substr(10)
		if a.begins_with("--shot="): shot_path = a.substr(7)
	test_stroke = "--teststroke" in args
	highlight_on = "--highlight" in args
	get_tree().auto_accept_quit = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	CarMesh.materials_on = true
	CarMesh.scenery = false              # no scenery to reflect here: the sky and the sun only
	CarMesh.matview = false
	_build_ui()
	_build_3d()
	_set_sun(sun_az, sun_el)
	cars = MaterialMapEdit.list_cars()
	for c in cars:
		car_pick.add_item(c + ("  (map)" if FileAccess.file_exists("%s/%s.json" % [CarMesh.MAT_DIR, c]) else ""))
	if not want in cars: want = cars[0] if not cars.is_empty() else ""
	if want == "": status.text = "No exported car models in gamedata/cars/model."; return
	_load_car(want)
	if want_tex != "" and want_tex in ed.keys: _show_texture(want_tex)
	if "--selftest" in args:
		var ok: bool = await _selftest()
		print("material_editor selftest: %s" % ("PASS" if ok else "FAIL"))
		get_tree().quit(0 if ok else 1)
		return
	if shot_path != "":
		if test_stroke: _test_stroke()
		shot_wait = SHOT_FRAMES

func _process(_dt: float) -> void:
	if pending_overlay: _rebuild_overlay(); pending_overlay = false
	for k in pending_3d: _upload_3d(k)
	pending_3d.clear()
	_place_camera()
	if shot_wait > 0:
		shot_wait -= 1
		if shot_wait == 0: _shoot()

func _shoot() -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(shot_path)
	print("material_editor: shot %s" % shot_path)
	get_tree().quit()

# ---------------------------------------------------------------- UI

func _build_ui() -> void:
	var bg := ColorRect.new(); bg.color = Color(0.13, 0.13, 0.15); bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var row := HBoxContainer.new(); row.set_anchors_preset(Control.PRESET_FULL_RECT); add_child(row)
	var scroll := ScrollContainer.new(); scroll.custom_minimum_size.x = PANEL_W
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED; row.add_child(scroll)
	var box := VBoxContainer.new(); box.size_flags_horizontal = Control.SIZE_EXPAND_FILL; scroll.add_child(box)
	box.add_theme_constant_override("separation", 6)
	_label(box, "Car")
	car_pick = OptionButton.new(); car_pick.item_selected.connect(_on_car_picked); box.add_child(car_pick)
	_label(box, "Texture")
	tex_pick = OptionButton.new(); tex_pick.item_selected.connect(func(i: int) -> void: _show_texture(ed.keys[i]))
	box.add_child(tex_pick)
	_label(box, "Class (1 ... 6)")
	var grid := GridContainer.new(); grid.columns = 2; box.add_child(grid)
	var group := ButtonGroup.new()
	for i in CarMesh.MAT_CLASSES.size():
		var b := Button.new(); b.toggle_mode = true; b.button_group = group
		b.text = "%d %s" % [i + 1, CarMesh.MAT_CLASSES[i]]; b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.icon = _swatch(_class_colour(i))
		b.pressed.connect(_set_class.bind(i)); grid.add_child(b); cls_buttons.append(b)
	_label(box, "Tool")
	var tg := ButtonGroup.new()
	for i in TOOL_NAMES.size():
		var b := Button.new(); b.toggle_mode = true; b.button_group = tg; b.text = TOOL_NAMES[i]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(_set_tool.bind(i)); box.add_child(b); tool_buttons.append(b)
	brush_label = _label(box, "")
	brush_slider = HSlider.new(); brush_slider.min_value = 1; brush_slider.max_value = 32; brush_slider.step = 1
	brush_slider.value_changed.connect(func(v: float) -> void: brush = int(v); _update_labels(); view.queue_redraw())
	box.add_child(brush_slider)
	var sc := CheckBox.new(); sc.text = "Fill: same colour only"; sc.tooltip_text = "Flood fill only texels of the same class AND the same picture colour"
	sc.toggled.connect(func(on: bool) -> void: same_colour = on); box.add_child(sc)
	box.add_child(HSeparator.new())
	var ov := CheckBox.new(); ov.text = "Class overlay (O)"; ov.button_pressed = overlay_on
	ov.toggled.connect(func(on: bool) -> void: overlay_on = on; view.queue_redraw()); box.add_child(ov)
	ov.name = "overlay"
	var ol := _label(box, "Overlay opacity")
	var os := HSlider.new(); os.min_value = 0.0; os.max_value = 1.0; os.step = 0.05; os.value = overlay_alpha
	os.value_changed.connect(func(v: float) -> void: overlay_alpha = v; ol.text = "Overlay opacity %.2f" % v; view.queue_redraw())
	ol.text = "Overlay opacity %.2f" % overlay_alpha
	box.add_child(os)
	var tint := CheckBox.new(); tint.text = "3D: tint by class (T)"; tint.name = "tint"
	tint.toggled.connect(_set_tint); box.add_child(tint)
	var hl := CheckBox.new(); hl.text = "3D: highlight texture (H)"; hl.name = "highlight"; hl.button_pressed = highlight_on
	hl.tooltip_text = "Marks the car's surfaces that use the texture shown (hatched green); display only"
	hl.toggled.connect(_set_highlight); box.add_child(hl)
	sun_az_label = _label(box, "")
	sun_az_slider = HSlider.new(); sun_az_slider.min_value = 0.0; sun_az_slider.max_value = 360.0; sun_az_slider.step = 1.0
	sun_az_slider.value_changed.connect(func(v: float) -> void: _set_sun(v, sun_el_slider.value)); box.add_child(sun_az_slider)
	sun_el_label = _label(box, "")
	sun_el_slider = HSlider.new(); sun_el_slider.min_value = SUN_EL_MIN; sun_el_slider.max_value = SUN_EL_MAX; sun_el_slider.step = 1.0
	sun_el_slider.value_changed.connect(func(v: float) -> void: _set_sun(sun_az_slider.value, v)); box.add_child(sun_el_slider)
	var sr := Button.new(); sr.text = "Reset sun"; sr.tooltip_text = "The default sun (SceneLight.SUN_ROTATION_DEG); preview only"
	sr.pressed.connect(func() -> void:
		var d := SceneLight.sun_elev_heading(SceneLight.SUN_ROTATION_DEG); _set_sun(d.y, d.x))
	box.add_child(sr)
	box.add_child(HSeparator.new())
	var ur := HBoxContainer.new(); box.add_child(ur)
	var ub := Button.new(); ub.text = "Undo"; ub.pressed.connect(_undo); ub.size_flags_horizontal = Control.SIZE_EXPAND_FILL; ur.add_child(ub)
	var rb := Button.new(); rb.text = "Redo"; rb.pressed.connect(_redo); rb.size_flags_horizontal = Control.SIZE_EXPAND_FILL; ur.add_child(rb)
	var sv := Button.new(); sv.text = "Save (Ctrl+S)"; sv.pressed.connect(_save); box.add_child(sv)
	box.add_child(HSeparator.new())
	info = _label(box, ""); info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status = _label(box, ""); status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var help := _label(box, "2D: wheel zoom, middle / right drag pan.\n3D: left drag orbit, wheel zoom, Shift+left paint.\nAlt+click picks the class.\nCtrl+Z / Ctrl+Y undo / redo.\nT class tint, H highlight the texture (3D).")
	help.add_theme_color_override("font_color", Color(0.65, 0.65, 0.7)); help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	view = TexView.new(); view.ed_ui = self; view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view.size_flags_stretch_ratio = 1.0; view.clip_contents = true; view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	view.focus_mode = Control.FOCUS_CLICK
	row.add_child(view)
	vp_box = SubViewportContainer.new(); vp_box.stretch = true; vp_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vp_box.size_flags_stretch_ratio = 1.0; vp_box.gui_input.connect(_on_3d_input); vp_box.focus_mode = Control.FOCUS_CLICK
	row.add_child(vp_box)
	vp = SubViewport.new(); vp.own_world_3d = true; vp.msaa_3d = Viewport.MSAA_4X; vp.handle_input_locally = false
	vp_box.add_child(vp)
	dialog = ConfirmationDialog.new(); dialog.title = "Unsaved changes"; dialog.ok_button_text = "Discard"
	dialog_save = dialog.add_button("Save", true, "save")
	dialog.confirmed.connect(func() -> void: _run_then())
	dialog.custom_action.connect(func(a: StringName) -> void:
		if a == "save":
			dialog.hide()
			if _save(): _run_then())
	add_child(dialog)
	cls_buttons[0].button_pressed = true; tool_buttons[0].button_pressed = true
	_update_labels()

func _label(box: Container, t: String) -> Label:
	var l := Label.new(); l.text = t; box.add_child(l); return l

func _swatch(c: Color) -> ImageTexture:
	var im := Image.create(14, 14, false, Image.FORMAT_RGBA8); im.fill(c)
	return ImageTexture.create_from_image(im)

static func _class_colour(i: int) -> Color:
	return CarMesh.MAT_PARAMS[CarMesh.MAT_CLASSES[i]][5]

func _update_labels() -> void:
	brush_label.text = "Brush size %d" % brush
	brush_slider.set_value_no_signal(brush)
	if ed == null: return
	var dirty := ed.changed_keys()
	status.text = "%s: %s%s" % [ed.car, "no map yet (all paint)" if ed.text == "" else ed.path.get_file(),
			"\nUnsaved: " + ", ".join(dirty) if not dirty.is_empty() else ""] + \
			("\nUndo %d, redo %d" % [undo.size(), redo.size()])

func _set_class(i: int) -> void:
	cls = i; cls_buttons[i].button_pressed = true

func _set_tool(i: int) -> void:
	if i == Tool.PICK and tool != Tool.PICK: tool_before_pick = tool
	tool = i as Tool; tool_buttons[i].button_pressed = true; view.queue_redraw()

func _set_tint(on: bool) -> void:
	CarMesh.matview = on
	if car_mesh != null: car_mesh.apply_look()
	(find_child("tint", true, false) as CheckBox).set_pressed_no_signal(on)

func _set_highlight(on: bool) -> void:
	highlight_on = on
	_update_highlight()
	(find_child("highlight", true, false) as CheckBox).set_pressed_no_signal(on)

## The highlight (HL_SHADER) as next_pass of the body materials of the shown texture, none on all others.
func _update_highlight() -> void:
	if car_mesh == null: return
	for k in car_mesh.mat_keys:
		for m: ShaderMaterial in car_mesh.mat_keys[k]:
			m.next_pass = _hl_mat(m) if highlight_on and k == key else null

func _hl_mat(m: ShaderMaterial) -> ShaderMaterial:
	if hl_mats.has(m): return hl_mats[m]
	if hl_shader == null: hl_shader = Shader.new(); hl_shader.code = HL_SHADER
	var h := ShaderMaterial.new(); h.shader = hl_shader
	for p in ["albedo_tex", "wells", "well_a", "well_top"]: h.set_shader_parameter(p, m.get_shader_parameter(p))
	h.set_shader_parameter("hl_col", Vector3(HL_COLOUR.r, HL_COLOUR.g, HL_COLOUR.b))
	hl_mats[m] = h
	return h

## Turns the editor's sun to azimuth `az` (SceneLight heading) and elevation `el` in degrees (preview only).
func _set_sun(az: float, el: float) -> void:
	az = fposmod(az, 360.0); el = clampf(el, SUN_EL_MIN, SUN_EL_MAX)
	scene_light.sun.rotation_degrees = SceneLight.sun_rot_with(SceneLight.SUN_ROTATION_DEG, el, az)
	scene_light.sun_bias()
	scene_light.car_sun()
	if car_mesh != null: car_mesh.apply_sky()
	sun_az_slider.set_value_no_signal(az); sun_el_slider.set_value_no_signal(el)
	var d := SceneLight.sun_elev_heading(SceneLight.SUN_ROTATION_DEG)
	sun_az_label.text = "Sun azimuth %.0f° (default %.0f°)" % [az, d.y]
	sun_el_label.text = "Sun elevation %.0f° (default %.0f°)" % [el, d.x]

func _unhandled_key_input(ev: InputEvent) -> void:
	var k := ev as InputEventKey
	if k == null or not k.pressed or (k.echo and not k.ctrl_pressed): return
	if k.ctrl_pressed:
		match k.keycode:
			KEY_Z:
				if k.shift_pressed: _redo()
				else: _undo()
			KEY_Y: _redo()
			KEY_S: _save()
			_: return
		get_viewport().set_input_as_handled(); return
	if k.keycode >= KEY_1 and k.keycode <= KEY_6: _set_class(k.keycode - KEY_1)
	elif k.keycode in TOOL_KEYS: _set_tool(TOOL_KEYS.find(k.keycode))
	elif k.keycode == KEY_O:
		var o := find_child("overlay", true, false) as CheckBox; o.button_pressed = not o.button_pressed
	elif k.keycode == KEY_T: _set_tint(not CarMesh.matview)
	elif k.keycode == KEY_H: _set_highlight(not highlight_on)
	else: return
	get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_ask_then(func() -> void: get_tree().quit())

## Runs `then` now, or after the user discarded / saved the unsaved changes.
func _ask_then(then: Callable) -> void:
	if ed == null or not ed.is_dirty(): then.call(); return
	dialog_then = then
	dialog.dialog_text = "%s has unsaved changes (%s)." % [ed.car, ", ".join(ed.changed_keys())]
	dialog.popup_centered()

func _run_then() -> void:
	var t := dialog_then; dialog_then = Callable()
	if t.is_valid(): t.call()

func _on_car_picked(i: int) -> void:
	var c := cars[i]
	if ed != null and c == ed.car: return
	car_pick.select(cars.find(ed.car))       # stays until the switch really happens
	_ask_then(func() -> void: _load_car(c))

# ---------------------------------------------------------------- car / texture

func _load_car(c: String) -> void:
	ed = MaterialMapEdit.open(c)
	undo.clear(); redo.clear(); stroke_before = PackedByteArray(); cls_tex.clear(); cls_img.clear(); hl_mats.clear()
	car_pick.select(cars.find(c))
	tex_pick.clear()
	for k in ed.keys: tex_pick.add_item("%s  %d × %d" % [k, ed.sizes[k].x, ed.sizes[k].y])
	if ed.text != "" and ed.js.is_empty(): status.text = "%s is not valid; saving is refused." % ed.path
	_build_car()
	var first := ed.keys[0] if not ed.keys.is_empty() else ""
	for k in ["rsid", "side"]:
		if k in ed.keys: first = k; break
	if first != "": _show_texture(first)
	_update_labels()

func _show_texture(k: String) -> void:
	key = k
	tex_pick.select(ed.keys.find(k))
	pic_tex = ImageTexture.create_from_image(ed.images[k])
	_rebuild_overlay()
	_update_highlight()
	view.fit()
	_update_labels()

func _rebuild_overlay() -> void:
	if key == "": return
	var sz: Vector2i = ed.sizes[key]
	var a: PackedByteArray = ed.ids[key]
	var lut := PackedByteArray()
	for i in CarMesh.MAT_CLASSES.size():
		var c := _class_colour(i); lut.append_array(PackedByteArray([c.r8, c.g8, c.b8, 255]))
	var px := PackedByteArray(); px.resize(a.size() * 4)
	for i in a.size():
		var o := int(a[i]) * 4
		px[i * 4] = lut[o]; px[i * 4 + 1] = lut[o + 1]; px[i * 4 + 2] = lut[o + 2]; px[i * 4 + 3] = 255
	ov_img = Image.create_from_data(sz.x, sz.y, false, Image.FORMAT_RGBA8, px)
	if ov_tex != null and Vector2i(ov_tex.get_size()) == sz: ov_tex.update(ov_img)
	else: ov_tex = ImageTexture.create_from_image(ov_img)
	view.queue_redraw()

## The class texture of `k` into the car's materials (CarMesh.mat_keys), the same R8 image class_image makes.
func _upload_3d(k: String) -> void:
	if car_mesh == null or not car_mesh.mat_keys.has(k): return
	var sz: Vector2i = ed.sizes[k]
	var img := Image.create_from_data(sz.x, sz.y, false, Image.FORMAT_R8, ed.ids[k])
	cls_img[k] = img
	if cls_tex.has(k): (cls_tex[k] as ImageTexture).update(img)
	else:
		cls_tex[k] = ImageTexture.create_from_image(img)
		for m: ShaderMaterial in car_mesh.mat_keys[k]: m.set_shader_parameter("mat_tex", cls_tex[k])

func _changed(k: String) -> void:
	pending_3d[k] = true
	if k == key: pending_overlay = true
	_update_labels()

# ---------------------------------------------------------------- editing

func _px(k: String, p: Vector2i) -> bool:
	var sz: Vector2i = ed.sizes[k]
	return p.x >= 0 and p.y >= 0 and p.x < sz.x and p.y < sz.y

func begin_stroke() -> void:
	stroke_before = (ed.ids[key] as PackedByteArray).duplicate()
	stroke_last = Vector2i(-1, -1)

func end_stroke() -> void:
	if stroke_before.is_empty(): return
	var now: PackedByteArray = ed.ids[key]
	if now != stroke_before:
		undo.append([key, stroke_before, now.duplicate()])
		if undo.size() > UNDO_MAX: undo.pop_front()
		redo.clear()
	stroke_before = PackedByteArray()
	_update_labels()

## Brush dab of size `brush` (a disc; 1 = one texel) centred on texel p, and the line from the last dab.
func brush_to(p: Vector2i) -> void:
	var from := p if stroke_last.x < 0 else stroke_last
	var n := maxi(absi(p.x - from.x), absi(p.y - from.y))
	var a: PackedByteArray = ed.ids[key]
	var sz: Vector2i = ed.sizes[key]
	var r := (brush - 1) * 0.5
	@warning_ignore("integer_division")
	var h := (brush - 1) / 2
	for st in n + 1:
		var c := Vector2i(Vector2(from).lerp(Vector2(p), float(st) / maxf(n, 1)).round())
		for dy in brush:
			for dx in brush:
				if brush > 2 and Vector2(dx - r, dy - r).length() > brush * 0.5: continue
				var q := c + Vector2i(dx - h, dy - h)
				if q.x >= 0 and q.y >= 0 and q.x < sz.x and q.y < sz.y: a[q.y * sz.x + q.x] = cls
	ed.ids[key] = a
	stroke_last = p
	_changed(key)

func fill_rect(p0: Vector2i, p1: Vector2i) -> void:
	var a: PackedByteArray = ed.ids[key]
	var sz: Vector2i = ed.sizes[key]
	var lo := p0.min(p1).clamp(Vector2i.ZERO, sz - Vector2i.ONE); var hi := p0.max(p1).clamp(Vector2i.ZERO, sz - Vector2i.ONE)
	for y in range(lo.y, hi.y + 1):
		for x in range(lo.x, hi.x + 1): a[y * sz.x + x] = cls
	ed.ids[key] = a
	_changed(key)

## Flood fill from texel p: the 4-connected texels of p's class (and, with same_colour, p's picture colour).
func flood(p: Vector2i) -> void:
	if not _px(key, p): return
	var a: PackedByteArray = ed.ids[key]
	var sz: Vector2i = ed.sizes[key]
	var img: Image = ed.images[key]
	var from_cls := a[p.y * sz.x + p.x]
	if from_cls == cls: return
	var col := img.get_pixelv(p)
	var stack: Array[Vector2i] = [p]
	a[p.y * sz.x + p.x] = cls
	while not stack.is_empty():
		var q: Vector2i = stack.pop_back()
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var t := q + d
			if t.x < 0 or t.y < 0 or t.x >= sz.x or t.y >= sz.y: continue
			var i := t.y * sz.x + t.x
			if a[i] != from_cls or (same_colour and img.get_pixelv(t) != col): continue
			a[i] = cls; stack.append(t)
	ed.ids[key] = a
	_changed(key)

func pick(p: Vector2i) -> void:
	if not _px(key, p): return
	_set_class(int(ed.ids[key][p.y * ed.sizes[key].x + p.x]))
	if tool == Tool.PICK: _set_tool(tool_before_pick)

func _undo() -> void:
	end_stroke()
	if undo.is_empty(): return
	var u: Array = undo.pop_back(); redo.append(u)
	_restore(u[0], u[1])

func _redo() -> void:
	if redo.is_empty(): return
	var u: Array = redo.pop_back(); undo.append(u)
	_restore(u[0], u[2])

func _restore(k: String, a: PackedByteArray) -> void:
	ed.ids[k] = a.duplicate()
	if k != key: _show_texture(k)
	_changed(k)

func _save() -> bool:
	end_stroke()
	var was := ed.changed_keys()
	var err := ed.save()
	if err != "": status.text = err; push_warning(err); return false
	_update_labels()
	status.text += "\nSaved %s (%s)%s." % [ed.path.get_file(), ", ".join(was) if not was.is_empty() else "nothing changed",
			", old file in .bak" if ed.backed_up else ""]
	car_pick.set_item_text(cars.find(ed.car), ed.car + "  (map)")
	return true

# ---------------------------------------------------------------- 3D

func _build_3d() -> void:
	world = Node3D.new(); world.name = "world"; vp.add_child(world)
	var we := WorldEnvironment.new(); var e := Environment.new()
	e.background_mode = Environment.BG_SKY
	var sky := Sky.new(); sky.sky_material = ProceduralSkyMaterial.new(); e.sky = sky    # as main.gd's test ground
	we.environment = e; world.add_child(we)
	var sl := SceneLight.new(); sl.name = "scene_light"; world.add_child(sl); scene_light = sl
	sl.build(e)                          # the game's light: ambient, tonemapping, the sun and the coat's sun glint
	var ground := MeshInstance3D.new(); var pm := PlaneMesh.new(); pm.size = Vector2(60, 60); ground.mesh = pm
	var gm := StandardMaterial3D.new(); gm.albedo_color = Color(0.32, 0.32, 0.34); ground.material_override = gm
	world.add_child(ground)
	car_root = Node3D.new(); car_root.name = "car"; world.add_child(car_root)
	cam = Camera3D.new(); cam.fov = 45.0; cam.keep_aspect = Camera3D.KEEP_WIDTH; cam.far = 500.0; world.add_child(cam)

func _build_car() -> void:
	for c in car_root.get_children(): car_root.remove_child(c); c.free()
	tris.clear()
	CarGlb.enabled = false               # the maps belong to the game's models
	car_mesh = CarMesh.create(ed.car)
	if car_mesh == null: return
	car_root.add_child(car_mesh)
	car_mesh.apply_look()
	# the map file may differ from the editor's state (never here: both just loaded), so upload every texture
	for k in ed.keys: _upload_3d(k)
	var bb := car_mesh.body_box
	orbit_target = bb.get_center() if bb.size != Vector3.ZERO else Vector3(0, 0.6, 0)
	orbit.z = maxf(bb.size.length() * 1.5, 3.0)
	# triangles per material-map key for Shift+click painting
	var mi := car_mesh.find_child("body_mesh", true, false) as MeshInstance3D
	if mi == null: return
	var key_of := {}
	for k in car_mesh.mat_keys:
		for m: ShaderMaterial in car_mesh.mat_keys[k]: key_of[m] = k
	for s in mi.mesh.get_surface_count():
		var k: Variant = key_of.get(mi.mesh.surface_get_material(s))
		if k == null: continue
		var arr := mi.mesh.surface_get_arrays(s)
		tris.append([k, arr[Mesh.ARRAY_VERTEX], arr[Mesh.ARRAY_TEX_UV]])

func _place_camera() -> void:
	if cam == null: return
	var dir := Vector3(sin(orbit.x) * cos(orbit.y), sin(orbit.y), cos(orbit.x) * cos(orbit.y))
	cam.position = orbit_target + dir * orbit.z
	cam.look_at(orbit_target, Vector3.UP)

func _on_3d_input(ev: InputEvent) -> void:
	var mb := ev as InputEventMouseButton
	if mb != null:
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed: orbit.z = maxf(orbit.z / 1.1, 1.0)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed: orbit.z = minf(orbit.z * 1.1, 60.0)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed and (mb.shift_pressed or mb.alt_pressed):
				painting_3d = true; _paint_3d(mb.position, true, mb.alt_pressed)
			elif mb.pressed: orbiting = true
			else:
				orbiting = false
				if painting_3d:
					painting_3d = false
					if tool == Tool.BRUSH: end_stroke()
		return
	var mm := ev as InputEventMouseMotion
	if mm == null: return
	if orbiting:
		orbit.x -= mm.relative.x * 0.01
		orbit.y = clampf(orbit.y + mm.relative.y * 0.01, deg_to_rad(-10.0), deg_to_rad(85.0))
	elif painting_3d and tool == Tool.BRUSH: _paint_3d(mm.position, false, false)
	else:
		var h: Array = _hit(mm.position)
		if not h.is_empty(): _show_info(h[0], h[1])

## Paints / picks at the texel under the 3D view's point `pos` (switching to its texture).
func _paint_3d(pos: Vector2, press: bool, alt: bool) -> void:
	var h: Array = _hit(pos)
	if h.is_empty(): return
	var k: String = h[0]; var p: Vector2i = h[1]
	if k != key:
		end_stroke(); _show_texture(k)
		if not press and tool == Tool.BRUSH: begin_stroke()
	_show_info(k, p)
	if alt or tool == Tool.PICK: pick(p); return
	match tool:
		Tool.BRUSH:
			if press or stroke_before.is_empty(): begin_stroke()
			brush_to(p)
		Tool.FILL:
			begin_stroke(); flood(p); end_stroke()
		Tool.RECT:
			begin_stroke(); fill_rect(p, p); end_stroke()

## [key, texel] of the nearest body triangle under the 3D view's point `pos`, [] if none.
func _hit(pos: Vector2) -> Array:
	if car_mesh == null or tris.is_empty(): return []
	var mi := car_mesh.find_child("body_mesh", true, false) as MeshInstance3D
	var ks := Vector2(vp.size) / vp_box.size
	var from := cam.project_ray_origin(pos * ks); var dir := cam.project_ray_normal(pos * ks)
	var inv := mi.global_transform.affine_inverse()
	var o := inv * from; var d := (inv.basis * dir).normalized()
	var best := INF; var out := []
	for t: Array in tris:
		var v: PackedVector3Array = t[1]; var uv: PackedVector2Array = t[2]
		for i in range(0, v.size(), 3):
			var e1 := v[i + 1] - v[i]; var e2 := v[i + 2] - v[i]
			var pv := d.cross(e2); var det := e1.dot(pv)
			if absf(det) < 1e-9: continue
			var tv := o - v[i]; var bu := tv.dot(pv) / det
			if bu < 0.0 or bu > 1.0: continue
			var qv := tv.cross(e1); var bv := d.dot(qv) / det
			if bv < 0.0 or bu + bv > 1.0: continue
			var dist := e2.dot(qv) / det
			if dist <= 0.0 or dist >= best: continue
			best = dist
			var w := uv[i] * (1.0 - bu - bv) + uv[i + 1] * bu + uv[i + 2] * bv
			var sz: Vector2i = ed.sizes[t[0]]
			var p := Vector2i(clampi(int(floorf(w.x * sz.x)), 0, sz.x - 1), clampi(int(floorf(w.y * sz.y)), 0, sz.y - 1))
			out = [t[0], p]
	return out

func _show_info(k: String, p: Vector2i) -> void:
	if not ed.sizes.has(k) or not _px(k, p): info.text = ""; return
	var c := int(ed.ids[k][p.y * ed.sizes[k].x + p.x])
	info.text = "%s  texel %d, %d  %s" % [k, p.x, p.y, CarMesh.MAT_CLASSES[c]]

# ---------------------------------------------------------------- tests

## A visible stroke for the --teststroke screenshot: a chrome band across the middle of the side texture.
func _test_stroke() -> void:
	_set_class(CarMesh.MAT_CLASSES.find("chrome"))
	brush = 3; _update_labels()
	var sz: Vector2i = ed.sizes[key]
	begin_stroke()
	brush_to(Vector2i(int(sz.x * 0.1), sz.y / 2))
	brush_to(Vector2i(int(sz.x * 0.9), sz.y / 2))
	end_stroke()

func _selftest() -> bool:
	var fails := []
	var k := key
	var sz: Vector2i = ed.sizes[k]
	var orig: PackedByteArray = (ed.ids[k] as PackedByteArray).duplicate()
	var check := func(cond: bool, what: String) -> void:
		if not cond: print("  FAIL: " + what); fails.append(what)
	# brush
	_set_class(3); brush = 3
	begin_stroke(); brush_to(Vector2i(2, 2)); brush_to(Vector2i(sz.x - 3, 2)); end_stroke()
	check.call(ed.ids[k][2 * sz.x + sz.x / 2] == 3, "brush line")
	check.call(undo.size() == 1 and ed.is_dirty(), "brush undo entry / dirty")
	# rectangle, flood fill, pick
	_set_class(5); begin_stroke(); fill_rect(Vector2i(0, sz.y - 4), Vector2i(5, sz.y - 1)); end_stroke()
	check.call(ed.ids[k][(sz.y - 1) * sz.x + 5] == 5, "rectangle")
	_set_class(1); begin_stroke(); flood(Vector2i(0, sz.y - 1)); end_stroke()
	check.call(ed.ids[k][(sz.y - 4) * sz.x] == 1 and ed.ids[k][(sz.y - 1) * sz.x + 5] == 1, "flood fill")
	pick(Vector2i(2, 2)); check.call(cls == 3, "eyedropper")
	# the 3D class texture follows
	_process(0.0)
	var mats: Array = car_mesh.mat_keys.get(k, [])
	check.call(not mats.is_empty(), "no material for %s" % k)
	for m: ShaderMaterial in mats:
		check.call(m.get_shader_parameter("mat_tex") == cls_tex.get(k), "3D material uses the editor's class texture")
	check.call(cls_img.has(k) and (cls_img[k] as Image).get_data() == ed.ids[k], "3D class texture = edited ids")
	if DisplayServer.get_name() != "headless":       # a real renderer keeps the texture's data: read it back
		await RenderingServer.frame_post_draw
		check.call((cls_tex[k] as ImageTexture).get_image().get_data() == ed.ids[k], "3D class texture on the GPU = edited ids")
		var c := cam.unproject_position(car_mesh.body_box.get_center()) * vp_box.size / Vector2(vp.size)
		var h: Array = _hit(c)
		check.call(not h.is_empty(), "3D pick at the car's centre")
		if not h.is_empty(): print("  3D pick at the car's centre: %s texel %s" % [h[0], h[1]])
	# undo / redo
	_undo(); _undo(); _undo()
	check.call(ed.ids[k] == orig and not ed.is_dirty(), "undo back to the original")
	_redo(); check.call(ed.ids[k][2 * sz.x + sz.x / 2] == 3, "redo")
	_undo()
	for i in UNDO_MAX + 10:
		_set_class(i % 6); begin_stroke(); brush_to(Vector2i(i % sz.x, 0)); end_stroke()
	check.call(undo.size() == UNDO_MAX, "undo depth %d" % undo.size())
	ed.ids[k] = orig.duplicate(); _changed(k); _process(0.0)
	check.call(not ed.is_dirty(), "clean at the end")
	print("  %s %s %d x %d, %d textures, %d pickable surfaces" % [ed.car, k, sz.x, sz.y, ed.keys.size(), tris.size()])
	return fails.is_empty()


## The 2D texture view: draws the picture and the class overlay, turns mouse input into edits.
class TexView extends Control:
	var ed_ui: Node
	var zoom := 4.0
	var origin := Vector2.ZERO           # screen position of texel (0, 0)
	var panning := false
	var hover := Vector2i(-1, -1)
	var rect_from := Vector2i(-1, -1)
	var painting := false

	func fit() -> void:
		var e = ed_ui
		var sz := Vector2(e.ed.sizes[e.key])
		var avail := size if size.x > 10 else Vector2(600, 800)
		zoom = maxf(floorf(minf((avail.x - 20) / sz.x, (avail.y - 20) / sz.y)), 1.0)
		origin = ((avail - sz * zoom) * 0.5).round()
		queue_redraw()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED and ed_ui != null and ed_ui.key != "": fit()

	func texel(p: Vector2) -> Vector2i:
		var t := (p - origin) / zoom
		return Vector2i(floori(t.x), floori(t.y))

	func _draw() -> void:
		var e = ed_ui
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.08, 0.08, 0.09))
		if e.key == "" or e.pic_tex == null: return
		var sz := Vector2(e.ed.sizes[e.key])
		var r := Rect2(origin, sz * zoom)
		draw_texture_rect(e.pic_tex, r, false)
		if e.overlay_on and e.ov_tex != null: draw_texture_rect(e.ov_tex, r, false, Color(1, 1, 1, e.overlay_alpha))
		draw_rect(r.grow(1), Color(0.5, 0.5, 0.55), false, 1.0)
		if rect_from.x >= 0 and hover.x >= 0:
			var lo := Vector2(rect_from.min(hover)); var hi := Vector2(rect_from.max(hover)) + Vector2.ONE
			draw_rect(Rect2(origin + lo * zoom, (hi - lo) * zoom), Color(1, 1, 0), false, 2.0)
		elif hover.x >= 0 and e.tool == 0:
			var b: int = e.brush
			var lo := Vector2(hover) - Vector2(floorf((b - 1) * 0.5), floorf((b - 1) * 0.5))
			draw_rect(Rect2(origin + lo * zoom, Vector2(b, b) * zoom), Color(1, 1, 1, 0.8), false, 1.0)

	func _gui_input(ev: InputEvent) -> void:
		var e = ed_ui
		if e.key == "": return
		var mb := ev as InputEventMouseButton
		if mb != null:
			if mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
				var k := 1.25 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 0.8
				var nz := clampf(zoom * k, 0.5, 64.0)
				origin = mb.position - (mb.position - origin) * (nz / zoom); zoom = nz
				queue_redraw(); accept_event(); return
			if mb.button_index == MOUSE_BUTTON_MIDDLE or mb.button_index == MOUSE_BUTTON_RIGHT:
				panning = mb.pressed; accept_event(); return
			if mb.button_index == MOUSE_BUTTON_LEFT:
				var p := texel(mb.position)
				if mb.pressed:
					if mb.alt_pressed or e.tool == 3: e.pick(p)
					elif e.tool == 0: e.begin_stroke(); painting = true; e.brush_to(p)
					elif e.tool == 1: rect_from = p
					elif e.tool == 2: e.begin_stroke(); e.flood(p); e.end_stroke()
				else:
					if painting: painting = false; e.end_stroke()
					if rect_from.x >= 0:
						e.begin_stroke(); e.fill_rect(rect_from, p); e.end_stroke(); rect_from = Vector2i(-1, -1)
				queue_redraw(); accept_event()
			return
		var mm := ev as InputEventMouseMotion
		if mm != null:
			if panning: origin += mm.relative
			hover = texel(mm.position)
			if painting: e.brush_to(hover)
			e._show_info(e.key, hover)
			queue_redraw()
