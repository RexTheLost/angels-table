## (From the nanite-swarm project, D:/AI/nanite-swarm/design_nanite: the same bot, used for nanite swarms on the table.)
## Procedural NANITE bot: one ArrayMesh, flat-shaded, < 300 triangles.
##
## Local frame: forward (flight direction, eye) = -Z, thrusters at +Z, up = +Y.
## Shell = hexagonal puck (corners at 0,60,..deg in XY, flat sides facing 30+60i deg).
## Side plates carry dovetail TABS on sides 1,3,5 (90/210/330 deg) and dovetail NOTCHES on
## sides 0,2,4 (30/150/270 deg). Packed in a hex grid (same orientation, neighbour spacing
## 2*apothem = 0.866) every tab lands in the opposite neighbour's notch.
## Arms sit on the +-X corners; their rest pose points straight out along +-X so two locked
## neighbours in the same row meet gripper-to-gripper ("handshake") over the shared seam.
##
## Part encoding (read by nanite.gdshader):
##   UV2.x = part id (see PART_* below), UV2.y = sub index
##     plates / tabs : side index 0..5 (outward dir angle = 30 + 60*side deg)
##     arm parts     : side (0 = right/+X, 1 = left/-X) + 2*finger (0 upper, 1 lower)
##     thruster parts: thruster index (0 = +X, 1 = -X)
##   UV.x = local parameter: flame 0 base -> 1 tip (tip modelled 1 unit long, shader rescales),
##          eye 0 rim -> 1 centre, nozzle 0 outside / 1 inside wall.
## No vertex COLOR is written, so a MultiMesh instance colour (if used) arrives untouched.
extends RefCounted

const PART_CORE := 0
const PART_FRONT := 1
const PART_EYE := 2
const PART_BACK := 3
const PART_PLATE := 4
const PART_TAB := 5
const PART_ARM_UPPER := 6
const PART_ARM_LOWER := 7
const PART_FINGER := 8
const PART_NOZZLE := 9
const PART_GLOW := 10
const PART_FLAME := 11

const R_OUT := 0.5                 # outer circumradius of the shell
const PLATE_T := 0.075             # side plate thickness (= tab length)
const Z_F := -0.25                 # front of core / plates
const Z_B := 0.20                  # back of core / plates
const SHOULDER := Vector3(0.46, 0.0, -0.29)
const ELBOW := Vector3(0.58, 0.0, -0.29)
const WRIST := Vector3(0.68, 0.0, -0.29)
const THRUSTER_X := 0.17
const THRUSTER_Y := -0.06
const FLAME_BASE_Z := 0.31
const NOTCH_OUT := 0.055           # notch half-width at the plate's outer face
const NOTCH_IN := 0.075            # notch half-width at the core face (dovetail)
const TAB_BASE := 0.05             # tab half-width at its root
const TAB_TIP := 0.07              # tab half-width at its tip (dovetail)
const TAB_Z_END := -0.03           # tabs cover the front half of the side (a peg, not a fin)


class Builder:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var part: int = 0
	var sub: int = 0

	## Triangle whose face normal points along `outward`. Godot front faces are clockwise.
	func tri_dir(a: Vector3, b: Vector3, c: Vector3, outward: Vector3,
			ta: float = 0.0, tb: float = 0.0, tc: float = 0.0) -> void:
		var cr: Vector3 = (b - a).cross(c - a)
		if cr.length_squared() < 1e-14:
			return
		if cr.dot(outward) > 0.0:
			var tmp: Vector3 = b
			b = c
			c = tmp
			var tt: float = tb
			tb = tc
			tc = tt
			cr = -cr
		var n: Vector3 = (-cr).normalized()
		var p2 := Vector2(float(part), float(sub))
		verts.append(a)
		verts.append(b)
		verts.append(c)
		for i in 3:
			norms.append(n)
			uv2s.append(p2)
		uvs.append(Vector2(ta, 0.0))
		uvs.append(Vector2(tb, 0.0))
		uvs.append(Vector2(tc, 0.0))

	## Triangle facing away from `center`.
	func tri_c(a: Vector3, b: Vector3, c: Vector3, center: Vector3,
			ta: float = 0.0, tb: float = 0.0, tc: float = 0.0) -> void:
		tri_dir(a, b, c, (a + b + c) / 3.0 - center, ta, tb, tc)

	## Quad a,b,c,d (in order around its rim) facing away from `center`.
	func quad_c(a: Vector3, b: Vector3, c: Vector3, d: Vector3, center: Vector3) -> void:
		var out: Vector3 = (a + b + c + d) * 0.25 - center
		tri_dir(a, b, c, out)
		tri_dir(a, c, d, out)

	func quad_dir(a: Vector3, b: Vector3, c: Vector3, d: Vector3, outward: Vector3,
			ta: float = 0.0, tb: float = 0.0, tc: float = 0.0, td: float = 0.0) -> void:
		tri_dir(a, b, c, outward, ta, tb, tc)
		tri_dir(a, c, d, outward, ta, tc, td)


static func hexv(r: float, k: int, z: float) -> Vector3:
	var a: float = deg_to_rad(60.0 * float(k))
	return Vector3(cos(a) * r, sin(a) * r, z)


## Point on side `i`: d along the outward normal, u along the edge tangent, at depth z.
static func side_pt(i: int, d: float, u: float, z: float) -> Vector3:
	var a: float = deg_to_rad(30.0 + 60.0 * float(i))
	var n := Vector2(cos(a), sin(a))
	var e := Vector2(-sin(a), cos(a))
	var p: Vector2 = n * d + e * u
	return Vector3(p.x, p.y, z)


## Plate slab on side i between u ranges [uo0,uo1] (outer face) and [ui0,ui1] (core face).
## Faces: outer, front edge, two ends (back edge is hidden by the back plate).
static func plate_slab(b: Builder, i: int, uo0: float, uo1: float, ui0: float, ui1: float) -> void:
	var a_out: float = R_OUT * cos(deg_to_rad(30.0))
	var a_in: float = a_out - PLATE_T
	var o0f := side_pt(i, a_out, uo0, Z_F)
	var o1f := side_pt(i, a_out, uo1, Z_F)
	var o0b := side_pt(i, a_out, uo0, Z_B)
	var o1b := side_pt(i, a_out, uo1, Z_B)
	var i0f := side_pt(i, a_in, ui0, Z_F)
	var i1f := side_pt(i, a_in, ui1, Z_F)
	var i0b := side_pt(i, a_in, ui0, Z_B)
	var i1b := side_pt(i, a_in, ui1, Z_B)
	var c: Vector3 = (o0f + o1f + o0b + o1b + i0f + i1f + i0b + i1b) / 8.0
	b.quad_c(o0f, o1f, o1b, o0b, c)     # outer
	b.quad_c(i0f, i1f, o1f, o0f, c)     # front edge (rim seen from the front)
	b.quad_c(i1f, o1f, o1b, i1b, c)     # end +u
	b.quad_c(i0f, o0f, o0b, i0b, c)     # end -u


static func tube(b: Builder, pa: Vector3, pb: Vector3, hwa: float, hwb: float) -> void:
	var d: Vector3 = (pb - pa).normalized()
	var side: Vector3 = d.cross(Vector3.UP)
	if side.length_squared() < 1e-6:
		side = d.cross(Vector3.FORWARD)
	side = side.normalized()
	var up: Vector3 = side.cross(d).normalized()
	var offs: Array[Vector3] = [side + up, -side + up, -side - up, side - up]
	var mid: Vector3 = (pa + pb) * 0.5
	for k in 4:
		var o0: Vector3 = offs[k]
		var o1: Vector3 = offs[(k + 1) % 4]
		b.quad_c(pa + o0 * hwa, pa + o1 * hwa, pb + o1 * hwb, pb + o0 * hwb, mid)


static func tetra(b: Builder, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3) -> void:
	var c: Vector3 = (p0 + p1 + p2 + p3) * 0.25
	b.tri_c(p0, p1, p2, c)
	b.tri_c(p0, p1, p3, c)
	b.tri_c(p0, p2, p3, c)
	b.tri_c(p1, p2, p3, c)


static func build() -> ArrayMesh:
	var b := Builder.new()
	var a_out: float = R_OUT * cos(deg_to_rad(30.0))
	var a_in: float = a_out - PLATE_T
	var r_core: float = a_in / cos(deg_to_rad(30.0))
	var origin := Vector3.ZERO

	# --- core: dark inner hex prism, visible through plate seams (20 tris)
	b.part = PART_CORE
	b.sub = 0
	for k in 6:
		b.quad_c(hexv(r_core, k, Z_F), hexv(r_core, k + 1, Z_F),
				hexv(r_core, k + 1, Z_B), hexv(r_core, k, Z_B), Vector3(0, 0, (Z_F + Z_B) * 0.5))
	for k in range(1, 5):
		b.tri_dir(hexv(r_core, 0, Z_F), hexv(r_core, k, Z_F), hexv(r_core, k + 1, Z_F), Vector3.FORWARD)
		b.tri_dir(hexv(r_core, 0, Z_B), hexv(r_core, k, Z_B), hexv(r_core, k + 1, Z_B), Vector3.BACK)

	# --- front plate: beveled hex face plate around an eye socket (24 tris) + eye (6 tris)
	var r0 := 0.395
	var z0 := -0.255
	var r1 := 0.29
	var z1 := -0.335
	var r2 := 0.12
	var z2 := -0.322
	var z3 := -0.365
	b.part = PART_FRONT
	for k in 6:
		b.quad_c(hexv(r0, k, z0), hexv(r0, k + 1, z0), hexv(r1, k + 1, z1), hexv(r1, k, z1), origin)
		b.quad_c(hexv(r1, k, z1), hexv(r1, k + 1, z1), hexv(r2, k + 1, z2), hexv(r2, k, z2), origin)
	b.part = PART_EYE
	for k in 6:
		b.tri_dir(hexv(r2, k, z2), hexv(r2, k + 1, z2), Vector3(0, 0, z3), Vector3(0, 0, -1), 0.0, 0.0, 1.0)

	# --- back plate (16 tris)
	b.part = PART_BACK
	var zb0 := 0.205
	var zb1 := 0.26
	for k in 6:
		b.quad_c(hexv(r0, k, zb0), hexv(r0, k + 1, zb0), hexv(0.30, k + 1, zb1), hexv(0.30, k, zb1), origin)
	for k in range(1, 5):
		b.tri_dir(hexv(0.30, 0, zb1), hexv(0.30, k, zb1), hexv(0.30, k + 1, zb1), Vector3.BACK)

	# --- side plates with dovetail notches / tabs (102 tris)
	var uo: float = R_OUT * 0.5 - 0.018      # outer half-length (gap at the corners)
	var ui: float = r_core * 0.5 - 0.016     # inner half-length
	for i in 6:
		b.sub = i
		b.part = PART_PLATE
		var is_peg: bool = (i % 2) == 1
		if is_peg:
			plate_slab(b, i, -uo, uo, -ui, ui)
			b.part = PART_TAB
			var t0f := side_pt(i, a_out, -TAB_BASE, Z_F)
			var t1f := side_pt(i, a_out, TAB_BASE, Z_F)
			var t2f := side_pt(i, a_out + PLATE_T, TAB_TIP, Z_F)
			var t3f := side_pt(i, a_out + PLATE_T, -TAB_TIP, Z_F)
			var t0b := side_pt(i, a_out, -TAB_BASE, TAB_Z_END)
			var t1b := side_pt(i, a_out, TAB_BASE, TAB_Z_END)
			var t2b := side_pt(i, a_out + PLATE_T, TAB_TIP, TAB_Z_END)
			var t3b := side_pt(i, a_out + PLATE_T, -TAB_TIP, TAB_Z_END)
			var tc: Vector3 = (t0f + t1f + t2f + t3f + t0b + t1b + t2b + t3b) / 8.0
			b.quad_c(t0f, t1f, t2f, t3f, tc)   # front
			b.quad_c(t3f, t2f, t2b, t3b, tc)   # tip
			b.quad_c(t1f, t2f, t2b, t1b, tc)   # flank +u
			b.quad_c(t0f, t3f, t3b, t0b, tc)   # flank -u
			b.quad_c(t0b, t1b, t2b, t3b, tc)   # back
		else:
			plate_slab(b, i, -uo, -NOTCH_OUT, -ui, -NOTCH_IN)
			plate_slab(b, i, NOTCH_OUT, uo, NOTCH_IN, ui)

	# --- arms: right arm built, left arm mirrored in X (2 x 24 tris)
	for s in 2:
		var m := Vector3(1.0 if s == 0 else -1.0, 1.0, 1.0)
		b.sub = s
		b.part = PART_ARM_UPPER
		tube(b, SHOULDER * m, ELBOW * m, 0.034, 0.026)
		b.part = PART_ARM_LOWER
		tube(b, ELBOW * m, WRIST * m, 0.024, 0.019)
		b.part = PART_FINGER
		for f in 2:
			var fy: float = 1.0 if f == 0 else -1.0
			b.sub = s + 2 * f
			var w := WRIST
			tetra(b,
					(w + Vector3(-0.01, 0.004 * fy, 0.024)) * m,
					(w + Vector3(-0.01, 0.004 * fy, -0.024)) * m,
					(w + Vector3(-0.01, 0.04 * fy, 0.0)) * m,
					(w + Vector3(0.072, 0.014 * fy, 0.0)) * m)

	# --- thrusters: bell nozzle (outer + inner wall), glow disc, flame cone (2 x 36 tris)
	for t in 2:
		b.sub = t
		var cx: float = THRUSTER_X if t == 0 else -THRUSTER_X
		var ax := Vector3(cx, THRUSTER_Y, 0.0)
		var zn0 := 0.25
		var zn1 := 0.37
		var rn0 := 0.062
		var rn1 := 0.085
		for k in 6:
			var a0: float = TAU * float(k) / 6.0
			var a1: float = TAU * float(k + 1) / 6.0
			var d0 := Vector3(cos(a0), sin(a0), 0.0)
			var d1 := Vector3(cos(a1), sin(a1), 0.0)
			var radial: Vector3 = (d0 + d1).normalized()
			var p0: Vector3 = ax + d0 * rn0 + Vector3(0, 0, zn0)
			var p1: Vector3 = ax + d1 * rn0 + Vector3(0, 0, zn0)
			var p2: Vector3 = ax + d1 * rn1 + Vector3(0, 0, zn1)
			var p3: Vector3 = ax + d0 * rn1 + Vector3(0, 0, zn1)
			b.part = PART_NOZZLE
			b.quad_dir(p0, p1, p2, p3, radial, 0.0, 0.0, 0.0, 0.0)
			b.quad_dir(p0, p1, p2, p3, -radial, 1.0, 1.0, 1.0, 1.0)
			b.part = PART_GLOW
			b.tri_dir(ax + d0 * rn0 + Vector3(0, 0, 0.30), ax + d1 * rn0 + Vector3(0, 0, 0.30),
					ax + Vector3(0, 0, 0.30), Vector3.BACK)
			b.part = PART_FLAME
			var rf := 0.05
			b.tri_dir(ax + d0 * rf + Vector3(0, 0, FLAME_BASE_Z), ax + d1 * rf + Vector3(0, 0, FLAME_BASE_Z),
					ax + Vector3(0, 0, FLAME_BASE_Z + 1.0), radial, 0.0, 0.0, 1.0)

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = b.verts
	arrays[Mesh.ARRAY_NORMAL] = b.norms
	arrays[Mesh.ARRAY_TEX_UV] = b.uvs
	arrays[Mesh.ARRAY_TEX_UV2] = b.uv2s
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	# Arms/flames move outside the static bounds in the shader: pad the AABB so culling is safe.
	mesh.custom_aabb = AABB(Vector3(-1.0, -0.8, -1.0), Vector3(2.0, 1.6, 2.6))
	return mesh


static func triangle_count(mesh: ArrayMesh) -> int:
	return mesh.surface_get_array_len(0) / 3
