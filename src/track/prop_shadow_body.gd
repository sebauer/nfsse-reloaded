## Shadow bodies of the flat and built roadside bitmaps (Reloaded only; main.gd _add_sun_facing_shadow): the picture's plane
## plus a closed body made of its opaque silhouette, extruded to both sides of the plane by half its depth
## (data/lights/prop_shadows.json "fixed", m). A plane alone casts a line thinner than the shadow map's texel when the
## sun shines along it. The silhouette is cut into rectangles that lie inside it (boxes()), so holes stay open and thin
## masts keep their width. One surface with the picture's own material: the body's UVs all point at an opaque texel, so the
## material's alpha cut keeps it and the animation override of a sprite with a constant outline works as before.
class_name PropShadowBody
extends RefCounted

const MERGE_KEEP := 0.7      # rows are merged into one box while the common columns keep this share of the rows' full span
const ALPHA_MIN := 0.5       # opaque, as the material's alpha scissor

var _meshes := {}            # "<material>|<width>|<height>|<depth>" -> Mesh, shared by all props of the kind

## The shadow mesh of plane `mi` with a body `depth` m deep and its global transform (frame: x along the picture, y up,
## origin = the picture's top left corner, metres), [] if the plane has no picture.
func build(mi: MeshInstance3D, depth: float) -> Array:
	var bm := mi.mesh.surface_get_material(0) as BaseMaterial3D
	var q := RemasteredProps.quad_frame(mi)
	if bm == null or bm.albedo_texture == null or q.is_empty(): return []
	var pu: Vector3 = q[1]; var pv: Vector3 = q[2]
	var w := pu.length(); var h := pv.length()
	if w < 0.01 or h < 0.01: return []
	var x := pu / w; var y := -pv / h
	var key := "%s|%.2f|%.2f|%.2f" % [bm.resource_name, w, h, depth]
	if not _meshes.has(key):
		var tex: Texture2D = bm.get_meta("tex_001", bm.albedo_texture)    # the standard picture, also with a texture variant
		_meshes[key] = _mesh(tex.get_image(), w, h, depth, bm)
	return [_meshes[key], Transform3D(Basis(x, y, x.cross(y)), q[0])]

## The picture's opaque silhouette as rectangles in texels (Rect2i, inside it): the opaque runs of each row, merged
## downwards while they overlap well.
static func boxes(img: Image) -> Array[Rect2i]:
	var out: Array[Rect2i] = []
	img = img.duplicate() as Image
	if img.is_compressed(): img.decompress()
	img.clear_mipmaps(); img.convert(Image.FORMAT_RGBA8)
	var d := img.get_data(); var w := img.get_width(); var h := img.get_height()
	var cut := int(ALPHA_MIN * 255.0)
	var open: Array[PackedInt32Array] = []     # common columns x0, x1; row y0; full span s0, s1
	for y in h + 1:
		var next: Array[PackedInt32Array] = []
		var x := 0
		while y < h and x < w:
			if d[(y * w + x) * 4 + 3] <= cut: x += 1; continue
			var a := x
			while x < w and d[(y * w + x) * 4 + 3] > cut: x += 1
			var run := PackedInt32Array([a, x, y, a, x])
			for i in open.size():
				var o := open[i]
				var x0 := maxi(o[0], a); var x1 := mini(o[1], x); var s0 := mini(o[3], a); var s1 := maxi(o[4], x)
				if x1 - x0 >= MERGE_KEEP * (s1 - s0) and x1 > x0:
					run = PackedInt32Array([x0, x1, o[2], s0, s1]); open.remove_at(i); break
			next.append(run)
		for o in open: out.append(Rect2i(o[0], o[2], o[1] - o[0], y - o[2]))
		open = next
	return out

static func _mesh(img: Image, w: float, h: float, depth: float, mat: Material) -> ArrayMesh:
	var v := PackedVector3Array(); var n := PackedVector3Array(); var uv := PackedVector2Array(); var idx := PackedInt32Array()
	_quad(v, n, uv, idx, Vector3.ZERO, Vector3(w, 0, 0), Vector3(0, -h, 0), Vector3(0, 0, 1))      # the plane itself
	uv[1] = Vector2(1, 0); uv[2] = Vector2(1, 1); uv[3] = Vector2(0, 1)
	var px := Vector2(1.0 / img.get_width(), 1.0 / img.get_height()); var z := depth * 0.5
	for r in boxes(img):
		var t := (Vector2(r.position + r.size / 2) + Vector2(0.5, 0.5)) * px           # the centre of an opaque texel
		var a := Vector3(r.position.x * px.x * w, -r.end.y * px.y * h, -z)
		var s := Vector3(r.size.x * px.x * w, r.size.y * px.y * h, depth)
		for k in 3:
			var e1 := Vector3.ZERO; var e2 := Vector3.ZERO; var e3 := Vector3.ZERO
			e1[(k + 1) % 3] = s[(k + 1) % 3]; e2[(k + 2) % 3] = s[(k + 2) % 3]; e3[k] = s[k]
			_quad(v, n, uv, idx, a + e3, e2, e1, e3.normalized(), t)
			_quad(v, n, uv, idx, a, e1, e2, -e3.normalized(), t)
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v; arr[Mesh.ARRAY_NORMAL] = n; arr[Mesh.ARRAY_TEX_UV] = uv; arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	m.surface_set_material(0, mat)
	return m

## A quad at `o` along a and b, clockwise seen from `nrm` (Godot's front), one UV for all corners.
static func _quad(v: PackedVector3Array, n: PackedVector3Array, uv: PackedVector2Array, idx: PackedInt32Array,
		o: Vector3, a: Vector3, b: Vector3, nrm: Vector3, t := Vector2.ZERO) -> void:
	var i := v.size()
	v.append_array([o, o + a, o + a + b, o + b])
	for k in 4: n.append(nrm); uv.append(t)
	idx.append_array([i, i + 1, i + 2, i, i + 2, i + 3])
