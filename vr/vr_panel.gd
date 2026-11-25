class_name VrPanel
extends MeshInstance3D
## A flat panel in VR that shows part of a SubViewport (a crop of the off-screen 2D UI, the wrist
## menu or the keyboard). Its front faces +Z. hit() turns a laser into a pixel in that viewport.

var vp: SubViewport
var crop := Rect2()
var px := 0.001                 # metres per pixel
var key := ""
var modal := false
var grabbable := true
var _mat: StandardMaterial3D


func _init(viewport: SubViewport, metres_per_px := 0.001, priority := 1) -> void:
	vp = viewport
	px = metres_per_px
	mesh = QuadMesh.new()
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.albedo_texture = vp.get_texture()
	_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	_mat.no_depth_test = true
	_mat.render_priority = priority
	material_override = _mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	set_crop(Rect2(Vector2.ZERO, Vector2(vp.size)))


func set_crop(r: Rect2) -> void:
	if r == crop and (mesh as QuadMesh).size == r.size * px:
		return
	crop = r
	(mesh as QuadMesh).size = r.size * px
	var vs := Vector2(vp.size)
	_mat.uv1_scale = Vector3(r.size.x / vs.x, r.size.y / vs.y, 1)
	_mat.uv1_offset = Vector3(r.position.x / vs.x, r.position.y / vs.y, 0)


func set_priority(p: int) -> void:
	_mat.render_priority = p


func size_m() -> Vector2:
	return (mesh as QuadMesh).size


## {dist, pixel, point} where a world-space ray (normalised d) meets the panel, or {}.
func hit(o: Vector3, d: Vector3) -> Dictionary:
	if not is_visible_in_tree():
		return {}
	var inv := global_transform.affine_inverse()
	var lo := inv * o
	var ld := inv.basis * d
	if absf(ld.z) < 0.00001:
		return {}
	var t := -lo.z / ld.z
	if t < 0.0:
		return {}
	var p := lo + ld * t
	var sz := size_m()
	if absf(p.x) > sz.x * 0.5 or absf(p.y) > sz.y * 0.5:
		return {}
	var uv := Vector2(p.x / sz.x + 0.5, 0.5 - p.y / sz.y)
	return {"dist": t, "pixel": crop.position + uv * crop.size, "point": global_transform * p}
