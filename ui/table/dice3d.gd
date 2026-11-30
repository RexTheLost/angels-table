class_name Dice3D
extends Node3D
## 3D dice that tumble on the table for every roll (PC and Quest alike).
## The number never comes from the physics: the rules RNG rolls first, and while the die slows down
## its face labels are swapped so the face that ends up on top shows the rolled value.
##
## Dice are plain RigidBody3Ds in world space (physics bodies can't sit under a scaled node), on a
## tray made of an invisible floor + walls: the map on the PC (set_area), the table top on Quest.

signal settled(die: RigidBody3D, value: int)

const LAYER := 1 << 7              # dice + tray only collide with each other
const MAX_DICE := 10
const LINGER := 2.5                # seconds a settled die stays before it shrinks away
const COLORS := {4: Color("4f8fe0"), 6: Color("e2b55a"), 8: Color("7fcf8a"), 10: Color("c77dd8"),
	12: Color("ee7a6e"), 20: Color("d9773a")}

var die_size := 0.7                # world units across
var gravity := 2.5                 # gravity scale (the PC map is 1 unit = 5 ft, so dice fall faster)
var spawn_hint := Vector3.ZERO     # where pressed rolls land (the PC camera target)
var spawn_from := Vector3.ZERO     # where they are thrown from (set by the Quest rig)
var use_spawn_from := false
var labels_hidden := false
var claims: Array = []             # Quest: dice you just threw take the next rolls of their size
var tray: StaticBody3D
var area := Rect2(0, 0, 10, 10)
var floor_y := 0.0
var _defs := {}                    # sides -> geometry
var _mats := {}


func _ready() -> void:
	tray = StaticBody3D.new()
	tray.collision_layer = LAYER
	tray.collision_mask = LAYER
	var pm := PhysicsMaterial.new()
	pm.bounce = 0.25
	pm.friction = 0.7
	tray.physics_material_override = pm
	add_child(tray)


## The tray: a rectangle on the plane y = floor (world space), with walls `wall_h` high.
func set_area(rect: Rect2, y: float, size: float, grav: float, wall_h := -1.0, open_front := false, room_floor := false) -> void:
	area = rect
	floor_y = y
	die_size = size
	gravity = grav
	for c in tray.get_children():
		c.queue_free()
	var t := size * 2.0
	var h := wall_h if wall_h > 0.0 else size * 6.0
	var c3 := Vector3(rect.get_center().x, y, rect.get_center().y)
	_box(c3 + Vector3(0, -t * 0.5, 0), Vector3(rect.size.x + t * 2, t, rect.size.y + t * 2))
	_box(c3 + Vector3(-rect.size.x * 0.5 - t * 0.5, h * 0.5, 0), Vector3(t, h, rect.size.y + t * 2))
	_box(c3 + Vector3(rect.size.x * 0.5 + t * 0.5, h * 0.5, 0), Vector3(t, h, rect.size.y + t * 2))
	_box(c3 + Vector3(0, h * 0.5, -rect.size.y * 0.5 - t * 0.5), Vector3(rect.size.x + t * 2, h, t))
	if open_front:
		# your side (Quest): only a low lip, so dice thrown from your hand fly in over it
		_box(c3 + Vector3(0, size * 0.75, rect.size.y * 0.5 + t * 0.5), Vector3(rect.size.x + t * 2, size * 1.5, t))
	else:
		_box(c3 + Vector3(0, h * 0.5, rect.size.y * 0.5 + t * 0.5), Vector3(rect.size.x + t * 2, h, t))
		_box(c3 + Vector3(0, h + t * 0.5, 0), Vector3(rect.size.x + t * 2, t, rect.size.y + t * 2))
	if room_floor:
		_box(Vector3(c3.x, -0.05, c3.z), Vector3(12, 0.1, 12))     # dice that fall off land on the floor


func _box(pos: Vector3, size: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	cs.shape = b
	cs.position = pos
	tray.add_child(cs)


## A roll from the rules (Dice.rolled): a die is tossed onto the tray and lands on `value`.
func show_roll(sides: int, value: int) -> void:
	if not _defs.has(sides) and not [4, 6, 8, 10, 12, 20].has(sides):
		return
	if not is_inside_tree():
		return
	for i in claims.size():
		var cd: RigidBody3D = claims[i]
		if is_instance_valid(cd) and int(cd.get_meta("sides")) == sides:
			claims.remove_at(i)
			if cd.get_meta("blank", false):
				cd.remove_meta("blank")      # an online player's thrown die gets the host's result
				_draw_labels(cd)
			set_value(cd, value)
			return
	var d := make_die(sides)
	add_child(d)
	var c := Vector3(area.get_center().x, floor_y, area.get_center().y)
	var aim := spawn_hint if spawn_hint != Vector3.ZERO else c
	aim.x = clampf(aim.x, area.position.x + die_size * 2, area.end.x - die_size * 2)
	aim.z = clampf(aim.z, area.position.y + die_size * 2, area.end.y - die_size * 2)
	aim.y = floor_y
	var from := spawn_from if use_spawn_from else aim + Vector3(randf_range(-1, 1), 0, 1).normalized() * die_size * 5.0
	from.y = maxf(from.y, floor_y + die_size * 3.0)
	from += Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)) * die_size * 0.8
	d.global_position = from
	d.rotation = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
	var flight := (aim - from)
	flight.y = 0
	d.linear_velocity = flight * 1.6 + Vector3(0, die_size * 2.0, 0)
	d.angular_velocity = Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 18.0
	set_value(d, value)
	_trim()


## Starts a die you threw (Quest): it already flies; it lands on `value`.
func set_value(d: RigidBody3D, value: int) -> void:
	d.set_meta("value", value)
	d.set_meta("still", 0.0)
	d.set_meta("age", 0.0)
	d.freeze = false
	d.sleeping = false


func live_dice() -> Array:
	return get_children().filter(func(n): return n is RigidBody3D and n.has_meta("sides") and not n.has_meta("tray"))


func _trim() -> void:
	var all := live_dice()
	while all.size() > MAX_DICE:
		var old: Node = all.pop_front()
		old.queue_free()


# ------------------------------------------------------------------ the dice

## A loose die (frozen until set_value). The Quest dice tray uses these too.
func make_die(sides: int) -> RigidBody3D:
	var def := _def(sides)
	var b := RigidBody3D.new()
	b.set_meta("sides", sides)
	b.collision_layer = LAYER
	b.collision_mask = LAYER
	b.continuous_cd = true
	b.mass = 0.02
	b.gravity_scale = gravity
	b.can_sleep = true
	var pm := PhysicsMaterial.new()
	pm.bounce = 0.3
	pm.friction = 0.6
	b.physics_material_override = pm
	var s := die_size
	var cs := CollisionShape3D.new()
	var shape := ConvexPolygonShape3D.new()
	var pts := PackedVector3Array()
	for p in def.points:
		pts.append(p * s)
	shape.points = pts
	cs.shape = shape
	b.add_child(cs)
	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	mi.mesh = def.mesh
	mi.scale = Vector3.ONE * s
	mi.material_override = _mat(sides)
	b.add_child(mi)
	var labels: Array = []
	for spot in def.spots:
		var l := Label3D.new()
		l.font_size = 64
		l.outline_size = 10
		l.modulate = Color(1, 1, 1)
		l.outline_modulate = Color(0, 0, 0, 0.8)
		l.pixel_size = spot.height * s / 64.0
		l.double_sided = false
		l.transform = Transform3D(spot.basis, spot.pos * s)
		l.set_meta("slot", spot.slot)
		b.add_child(l)
		labels.append(l)
	var vals: Array = []
	for i in def.dirs.size():
		vals.append(i + 1)
	b.set_meta("labels", labels)
	b.set_meta("vals", vals)
	_draw_labels(b)
	b.freeze = true
	b.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	return b


func _draw_labels(b: RigidBody3D) -> void:
	var vals: Array = b.get_meta("vals")
	for l in b.get_meta("labels"):
		var v: int = vals[int(l.get_meta("slot"))]
		(l as Label3D).text = "" if labels_hidden or b.get_meta("blank", false) else (str(v) + ("." if (v == 6 or v == 9) and vals.size() > 8 else ""))


## Which result direction points up right now (a face for most dice, a corner for the d4).
func up_slot(b: RigidBody3D) -> int:
	var def := _def(int(b.get_meta("sides")))
	var best := -1
	var best_d := -2.0
	for i in def.dirs.size():
		var w: Vector3 = b.global_transform.basis * (def.dirs[i] as Vector3)
		var d := w.normalized().dot(Vector3.UP)
		if d > best_d:
			best_d = d
			best = i
	return best


func shown_value(b: RigidBody3D) -> int:
	return int((b.get_meta("vals") as Array)[up_slot(b)])


## Puts `value` on the slot that faces up (swaps two labels).
func _force_up(b: RigidBody3D) -> void:
	var value := int(b.get_meta("value"))
	if value < 1:
		return      # an online player's throw: the host rolls it, the faces are blank
	var vals: Array = b.get_meta("vals")
	var u := up_slot(b)
	if vals[u] == value:
		return
	var w := vals.find(value)
	if w < 0:
		return
	vals[w] = vals[u]
	vals[u] = value
	_draw_labels(b)


func _physics_process(delta: float) -> void:
	for b in live_dice():
		var d := b as RigidBody3D
		if not d.has_meta("value") or d.freeze:
			continue
		d.set_meta("age", float(d.get_meta("age")) + delta)
		if d.has_meta("done"):
			continue
		var lin := d.linear_velocity.length() / maxf(die_size, 0.001)
		var ang := d.angular_velocity.length()
		if lin < 4.0 and ang < 6.0:
			_force_up(d)      # slowing down: the top face is nearly decided, show the result there
		if (lin < 0.15 and ang < 0.3) or d.sleeping:
			d.set_meta("still", float(d.get_meta("still")) + delta)
		else:
			d.set_meta("still", 0.0)
		var age := float(d.get_meta("age"))
		if float(d.get_meta("still")) > 0.35 or age > 8.0:
			_force_up(d)
			d.set_meta("done", true)
			var tag := _result_tag(d)
			settled.emit(d, int(d.get_meta("value")))
			var tw := create_tween()
			tw.tween_interval(LINGER)
			tw.tween_property(d.get_node("Mesh"), "scale", Vector3.ONE * 0.001, 0.4)
			tw.tween_callback(d.queue_free)
			if tag:
				tw.parallel().tween_property(tag, "modulate:a", 0.0, 0.4)
		elif d.global_position.y < minf(floor_y - die_size * 4.0, -0.5):
			d.queue_free()      # fell out of the tray


## The rolled number floating above a die that has landed: big, bright yellow on a black outline,
## always facing you and drawn over everything, so it reads at a glance (PC and Quest).
func _result_tag(d: RigidBody3D) -> Label3D:
	var v := int(d.get_meta("value"))
	if v < 1:
		return null      # an online player's throw: the host's result is in the log
	var l := Label3D.new()
	l.name = "Result"
	l.text = str(v)
	l.font_size = 96
	l.outline_size = 22
	l.modulate = Color(1.0, 0.93, 0.15)
	l.outline_modulate = Color(0, 0, 0, 1)
	l.pixel_size = die_size * 1.6 / 96.0
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.render_priority = 20
	l.top_level = true
	d.add_child(l)
	l.global_position = d.global_position + Vector3.UP * die_size * 1.8
	return l


# ------------------------------------------------------------------ geometry

const PHI := 1.618033988749895


func _def(sides: int) -> Dictionary:
	if _defs.has(sides):
		return _defs[sides]
	var normals: Array[Vector3] = []
	match sides:
		4:
			for n in [Vector3(1, 1, 1), Vector3(1, -1, -1), Vector3(-1, 1, -1), Vector3(-1, -1, 1)]:
				normals.append(n.normalized())
		6:
			for n in [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]:
				normals.append(n)
		8:
			for x in [-1, 1]:
				for y in [-1, 1]:
					for z in [-1, 1]:
						normals.append(Vector3(x, y, z).normalized())
		10:
			for k in 10:
				var a := k * TAU / 10.0
				normals.append(Vector3(cos(a), 0.62 if k % 2 == 0 else -0.62, sin(a)).normalized())
		12:
			for s1 in [-1, 1]:
				for s2 in [-1, 1]:
					normals.append(Vector3(0, s1, s2 * PHI).normalized())
					normals.append(Vector3(s1, s2 * PHI, 0).normalized())
					normals.append(Vector3(s2 * PHI, 0, s1).normalized())
		20:
			for x in [-1, 1]:
				for y in [-1, 1]:
					for z in [-1, 1]:
						normals.append(Vector3(x, y, z).normalized())
			for s1 in [-1, 1]:
				for s2 in [-1, 1]:
					normals.append(Vector3(0, s1 / PHI, s2 * PHI).normalized())
					normals.append(Vector3(s1 / PHI, s2 * PHI, 0).normalized())
					normals.append(Vector3(s2 * PHI, 0, s1 / PHI).normalized())
	var planes: Array[Plane] = []
	for n in normals:
		planes.append(Plane(n, 0.5))
	var raw := Geometry3D.compute_convex_mesh_points(planes)
	var pts: Array[Vector3] = []
	for p in raw:
		var dup := false
		for q in pts:
			if q.distance_to(p) < 0.0005:
				dup = true
				break
		if not dup:
			pts.append(p)
	# scale so every die is about the same size
	var r := 0.0
	for p in pts:
		r = maxf(r, p.length())
	var k := 0.62 / r
	for i in pts.size():
		pts[i] *= k
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces := []           # [normal, centre, corners]
	for n in normals:
		var on: Array[Vector3] = []
		var dist := 0.5 * k
		for p in pts:
			if absf(p.dot(n) - dist) < 0.002:
				on.append(p)
		var ctr := Vector3.ZERO
		for p in on:
			ctr += p
		ctr /= maxf(on.size(), 1)
		var ax := (on[0] - ctr).normalized()
		var ay := n.cross(ax)
		on.sort_custom(func(a, b): return atan2((a - ctr).dot(ay), (a - ctr).dot(ax)) < atan2((b - ctr).dot(ay), (b - ctr).dot(ax)))
		for i in range(1, on.size() - 1):
			for p in [on[0], on[i + 1], on[i]]:   # Godot's front faces wind clockwise
				st.set_normal(n)
				st.add_vertex(p)
		faces.append([n, ctr, on])
	st.index()
	var mesh := st.commit()
	var dirs: Array = []
	var spots: Array = []
	if sides == 4:
		# a d4 is read from the corner on top: each corner's number is printed near it on 3 faces
		var corners: Array[Vector3] = []
		for n in normals:
			var best := pts[0]
			for p in pts:
				if p.dot(-n) > best.dot(-n):
					best = p
			corners.append(best)
			dirs.append(-n)
		for f in faces:
			for ci in corners.size():
				var cpos: Vector3 = corners[ci]
				if absf(cpos.dot(f[0]) - 0.5 * k) > 0.002:
					continue
				var up := (cpos - (f[1] as Vector3)).normalized()
				var pos: Vector3 = (f[1] as Vector3).lerp(cpos, 0.5) + (f[0] as Vector3) * 0.004
				spots.append({"pos": pos, "basis": _face_basis(f[0], up), "height": 0.22, "slot": ci})
	else:
		for i in faces.size():
			var f: Array = faces[i]
			dirs.append(f[0])
			var corners_arr: Array = f[2]
			var inr := 10.0
			for j in corners_arr.size():
				var a: Vector3 = corners_arr[j]
				var b: Vector3 = corners_arr[(j + 1) % corners_arr.size()]
				inr = minf(inr, _seg_dist(f[1], a, b))
			var ctr: Vector3 = f[1]
			var upv: Vector3 = (corners_arr[0] - ctr).normalized()
			if sides == 6:
				upv = Vector3.UP if absf((f[0] as Vector3).y) < 0.5 else Vector3.BACK
			spots.append({"pos": ctr + (f[0] as Vector3) * 0.004, "basis": _face_basis(f[0], upv),
				"height": inr * (1.1 if sides <= 8 else 0.95), "slot": i})
	var def := {"mesh": mesh, "points": pts, "dirs": dirs, "spots": spots}
	_defs[sides] = def
	return def


func _face_basis(n: Vector3, up: Vector3) -> Basis:
	var z := n.normalized()
	var x := up.cross(z).normalized()
	if x.length() < 0.01:
		x = Vector3.RIGHT
	var y := z.cross(x)
	return Basis(x, y, z)       # Label3D text faces +Z


func _seg_dist(p: Vector3, a: Vector3, b: Vector3) -> float:
	return p.distance_to(Geometry3D.get_closest_point_to_segment(p, a, b))


func _mat(sides: int) -> StandardMaterial3D:
	if not _mats.has(sides):
		var m := StandardMaterial3D.new()
		m.albedo_color = COLORS.get(sides, Color.WHITE)
		m.roughness = 0.35
		m.metallic = 0.1
		_mats[sides] = m
	return _mats[sides]
