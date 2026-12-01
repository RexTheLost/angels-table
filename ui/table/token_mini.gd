class_name TokenMini
extends Node3D
## A 3D miniature standing on a token's base (instead of the flat standee): any glTF model, sized to
## the token, with its animations matched to five roles - idle, walk, attack, hit, down. A role the
## model doesn't have is faked with a small tween (a bob, a lunge, a shake, a fall).
##
## The table calls set_moving(), face(), attack(), hit() and set_down(); everything else is here.

const ROLE_WORDS := {
	"idle": ["idle", "stand", "flying_idle", "static"],
	"walk": ["walk", "run", "gallop", "fast_flying", "fly", "swim", "crawl", "sprint", "jump"],
	"attack": ["attack", "punch", "weapon", "slash", "bite", "headbutt", "kick", "shoot", "sword", "melee", "pun", "swo"],
	"hit": ["hitreact", "hit_react", "hitrecieve", "hitreceive", "hit", "damage", "recieve"],
	"down": ["death", "die", "dead", "defeat", "dea"],
}

var model: Node3D
var anim: AnimationPlayer
var clips := {}            # role -> animation name
var height := 1.0          # how tall it stands (squares), for the HP bar
var moving := false
var down := false
var _busy := false         # an attack / hit is playing
var fresh := true          # just made: a down state shows at once (no fall replayed)
var _fake: Tween


## Puts `src` (an instanced glTF scene) on the base: feet at `base_y`, as tall as `cells` squares
## allow (wide creatures are fitted to the base instead). `overrides` maps role -> animation name.
func setup(src: Node3D, cells: int, base_y := 0.08, overrides := {}) -> void:
	model = src
	add_child(model)
	var box := _bounds(model)
	var want_h := 0.95 * cells
	var span := maxf(box.size.x, box.size.z)
	var k := minf(want_h / maxf(box.size.y, 0.01), (1.05 * cells) / maxf(span, 0.01))
	model.scale = Vector3.ONE * k
	model.position = Vector3(-(box.position.x + box.size.x * 0.5) * k, base_y - box.position.y * k, -(box.position.z + box.size.z * 0.5) * k)
	height = base_y + box.size.y * k
	anim = _find_player(model)
	if anim:
		_map_clips(overrides)
		anim.animation_finished.connect(_on_finished)
	_play_base()


static func _find_player(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n
	for c in n.get_children():
		var p := _find_player(c)
		if p:
			return p
	return null


## The model's size (meshes and skinned meshes, in the model's own space, at its rest pose).
static func _bounds(top: Node3D) -> AABB:
	var box := AABB()
	var first := true
	var stack: Array = [top]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		if n is MeshInstance3D and (n as MeshInstance3D).mesh:
			var mi := n as MeshInstance3D
			var sb := _skinned_bounds(mi, top)
			if sb.size != Vector3.ZERO:
				box = sb if first else box.merge(sb)
				first = false
				continue
			var xf := Transform3D()
			var cur: Node = mi
			while cur != null and cur != top:
				if cur is Node3D:
					xf = (cur as Node3D).transform * xf
				cur = cur.get_parent()
			var b := xf * mi.mesh.get_aabb()
			box = b if first else box.merge(b)
			first = false
	if first:
		box = AABB(Vector3(-0.5, 0, -0.5), Vector3.ONE)
	return box


## A skinned mesh's real size at rest: a sample of its vertices moved by their main bone through
## the skin's bind poses (the plain mesh box can be at a very different scale). Zero if not skinned.
static func _skinned_bounds(mi: MeshInstance3D, top: Node3D) -> AABB:
	if mi.skin == null or mi.skeleton == NodePath():
		return AABB()
	var sk := mi.get_node_or_null(mi.skeleton) as Skeleton3D
	if sk == null:
		return AABB()
	var sxf := Transform3D()
	var cur: Node = sk
	while cur != null and cur != top:
		if cur is Node3D:
			sxf = (cur as Node3D).transform * sxf
		cur = cur.get_parent()
	var mats := []
	for j in mi.skin.get_bind_count():
		var bi := mi.skin.get_bind_bone(j)
		if bi < 0:
			bi = sk.find_bone(mi.skin.get_bind_name(j))
		mats.append(sxf * (sk.get_bone_global_rest(bi) if bi >= 0 else Transform3D()) * mi.skin.get_bind_pose(j))
	var box := AABB()
	var first := true
	for si in mi.mesh.get_surface_count():
		var arr := mi.mesh.surface_get_arrays(si)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var bones = arr[Mesh.ARRAY_BONES]
		var weights = arr[Mesh.ARRAY_WEIGHTS]
		if verts.is_empty() or bones == null or weights == null or (bones as PackedInt32Array).is_empty():
			continue
		var per := (bones as PackedInt32Array).size() / verts.size()
		var step := maxi(1, verts.size() / 400)
		for i in range(0, verts.size(), step):
			var bestw := -1.0
			var bj := 0
			for k in per:
				var w: float = weights[i * per + k]
				if w > bestw:
					bestw = w
					bj = bones[i * per + k]
			var p: Vector3 = (mats[bj] if bj < mats.size() else sxf) * verts[i]
			if first:
				box = AABB(p, Vector3.ZERO)
				first = false
			else:
				box = box.expand(p)
	return box


## The skeleton's size from its bones' rest positions (skinned meshes can report a mesh box at a
## very different scale than they draw at). Empty when there's no skeleton.
static func _bone_bounds(top: Node3D) -> AABB:
	var box := AABB()
	var first := true
	var stack: Array = [top]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		if n is Skeleton3D:
			var sk := n as Skeleton3D
			var xf := Transform3D()
			var cur: Node = sk
			while cur != null and cur != top:
				if cur is Node3D:
					xf = (cur as Node3D).transform * xf
				cur = cur.get_parent()
			for i in sk.get_bone_count():
				var p := xf * sk.get_bone_global_rest(i).origin
				if first:
					box = AABB(p, Vector3.ZERO)
					first = false
				else:
					box = box.expand(p)
	return box


## Each role gets the first animation whose name contains one of its words (in order).
func _map_clips(overrides: Dictionary) -> void:
	var names := anim.get_animation_list()
	for role in ROLE_WORDS:
		if str(overrides.get(role, "")) == "-":
			continue           # the player chose "simple motion" for this role
		if overrides.has(role) and names.has(StringName(str(overrides[role]))):
			clips[role] = str(overrides[role])
			continue
		for w in ROLE_WORDS[role]:
			for n in names:
				var short := str(n).to_lower().get_slice("|", str(n).get_slice_count("|") - 1)
				if short.contains(w) and not (role == "idle" and short.contains("hit")) and not clips.values().has(str(n)):
					clips[role] = str(n)
					break
			if clips.has(role):
				break
	if not clips.has("idle") and clips.has("walk"):
		clips.idle = clips.walk          # flyers: hovering is their idle
	for role in ["idle", "walk"]:
		if clips.has(role):
			var a := anim.get_animation(clips[role])
			if a:
				a.loop_mode = Animation.LOOP_LINEAR
	for role in ["attack", "hit", "down"]:
		if clips.has(role):
			var a2 := anim.get_animation(clips[role])
			if a2:
				a2.loop_mode = Animation.LOOP_NONE


func roles() -> Array:
	return clips.keys()


func _play_base() -> void:
	if down:
		return
	var role := "walk" if moving else "idle"
	if anim and clips.has(role):
		if anim.current_animation != clips[role]:
			anim.play(clips[role], 0.15)
	elif anim and clips.has("idle"):
		if anim.current_animation != clips.idle:
			anim.play(clips.idle, 0.15)
	_bob(moving and not clips.has("walk"))


func set_moving(on: bool) -> void:
	if on == moving:
		return
	moving = on
	if not _busy:
		_play_base()


## Turns to face a direction on the map (x, z).
func face(dir: Vector3) -> void:
	if Vector2(dir.x, dir.z).length() > 0.01:
		rotation.y = atan2(dir.x, dir.z)


func attack() -> void:
	_one_shot("attack")


func hit() -> void:
	_one_shot("hit")


func set_down(on: bool) -> void:
	if on == down:
		return
	down = on
	_busy = false
	if on:
		if anim and clips.has("down"):
			anim.play(clips.down, 0.0 if fresh else 0.1)
			if fresh:
				anim.seek(anim.current_animation_length, true)
		elif fresh:
			model.rotation.x = -1.45
		else:
			_tween_fake(func(tw: Tween): tw.tween_property(model, "rotation:x", -1.45, 0.35))
	else:
		if model:
			model.rotation.x = 0.0
		_play_base()


func _one_shot(role: String) -> void:
	if down:
		return
	if anim and clips.has(role):
		_busy = true
		anim.play(clips[role], 0.08)
		return
	# no such clip: a lunge forward, or a shake
	if role == "attack":
		_tween_fake(func(tw: Tween):
			tw.tween_property(model, "position:z", model.position.z + 0.25, 0.1)
			tw.tween_property(model, "position:z", model.position.z, 0.15))
	else:
		var x0 := model.position.x
		_tween_fake(func(tw: Tween):
			for i in 3:
				tw.tween_property(model, "position:x", x0 + 0.06, 0.04)
				tw.tween_property(model, "position:x", x0 - 0.06, 0.04)
			tw.tween_property(model, "position:x", x0, 0.04))


func _on_finished(_name: StringName) -> void:
	if down:
		return
	_busy = false
	_play_base()


func _tween_fake(build: Callable) -> void:
	if _fake and _fake.is_valid():
		_fake.kill()
	_fake = create_tween()
	build.call(_fake)


## A walking bounce for models without a walk clip.
var _bob_on := false
var _bob_t := 0.0
var _bob_y := 0.0


func _bob(on: bool) -> void:
	if on and not _bob_on and model:
		_bob_y = model.position.y
	if not on and _bob_on and model:
		model.position.y = _bob_y
	_bob_on = on


func _process(delta: float) -> void:
	if _bob_on and model:
		_bob_t += delta * 12.0
		model.position.y = _bob_y + absf(sin(_bob_t)) * 0.08
