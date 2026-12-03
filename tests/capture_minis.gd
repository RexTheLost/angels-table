extends SceneTree
## 3D minis on tokens: every catalog mini loads and gets its animation roles, monsters and
## characters auto-pick a fitting mini, walk / attack / hit / down play, the standee toggle.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_minis.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_minis"
var fails := 0


func ok(cond: bool, label: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + label)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame


func shot(name: String) -> void:
	await frames(6)
	root.get_texture().get_image().save_png("%s/%s.png" % [out_dir, name])
	print("shot ", name)


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	_run.call_deferred()


func _run() -> void:
	var session: Node = root.get_node("Session")
	session.settings.minis = true
	var t: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(3)
	# every mini in the catalog: loads, and has idle + walk at least (attack / hit / down may be faked)
	var no_anim := []
	var partial := []
	for info in t.mini_catalog():
		var ps: PackedScene = load(str(info.file))
		if ps == null:
			no_anim.append(str(info.id) + " (missing)")
			continue
		var mm := TokenMini.new()
		root.add_child(mm)
		mm.setup(ps.instantiate(), 1)
		var r: Array = mm.roles()
		if not (r.has("idle") and r.has("walk")):
			no_anim.append(str(info.id))
		elif r.size() < 5:
			partial.append("%s %s" % [info.id, r])
		mm.free()
	ok(no_anim.is_empty(), "all %d minis load with idle + walk (bad: %s)" % [t.mini_catalog().size(), no_anim])
	print("   faked roles (missing clips): ", partial.size(), " ", partial.slice(0, 12))
	# a lineup: a character + monsters of different kinds
	t.state.map = BattleMap.new(16, 10)
	t._rebuild_map()
	var pc: Dictionary = t.add_character_file(ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json"))
	pc.erase("character")
	var ids := ["acolyte", "alpha-wolf", "armored-spider", "ghoul", "drake", "earth-slime", "alchemic-golem", "black-knight", "amanita-mushroom", "dredge-ooze", "efreet"]
	var toks := []
	for i in ids.size():
		var m: Dictionary = t.add_monster(ids[i])
		m.cell = [2 + (i % 6) * 2, 3 + (i / 6) * 3]
		toks.append(m)
	pc.cell = [1, 7]
	t._rebuild_tokens()
	var picks := []
	for m in toks:
		picks.append("%s -> %s" % [m.name, t.mini_for(m)])
	print("   auto picks: ", picks)
	var with_mini := 0
	for m in toks:
		if t.token_nodes[int(m.id)].get_node_or_null("Mini"):
			with_mini += 1
	ok(with_mini == toks.size() and t.token_nodes[int(pc.id)].get_node_or_null("Mini") != null, "every token shows a mini (%d + the character)" % with_mini)
	ok(str(t.mini_for(toks[1])) in ["poly/wolf", "poly/wolf_b"] and str(t.mini_for(toks[2])) == "prop:poly/spider" and str(t.mini_for(toks[4])).contains("dragon"), "auto: wolf -> wolf, spider -> spider, drake -> dragon")
	t.pitch = 0.75
	t.yaw = 0.0
	t.dist = 12.0
	t.cam_pivot.position = Vector3(8, 0, 5.5)
	t._update_camera()
	await shot("1_lineup")
	# animations: walk, attack, hit, down
	var wolf: Dictionary = toks[1]
	var wn: Node3D = t.token_nodes[int(wolf.id)]
	var wm: TokenMini = wn.get_node("Mini")
	var tw := t.create_tween()
	tw.tween_property(wn, "position", wn.position + Vector3(0, 0, 2), 0.8)
	await frames(10)
	ok(wm.moving and wm.anim.current_animation == wm.clips.get("walk", ""), "walking plays the walk clip (%s)" % wm.anim.current_animation)
	await shot("2_walk")
	await tw.finished
	await frames(4)
	ok(not wm.moving, "stops walking when it arrives")
	var gob: Dictionary = toks[0]
	t.mini_attack(gob, wolf)
	await frames(8)
	var gm: TokenMini = t.token_nodes[int(gob.id)].get_node("Mini")
	ok(gm._busy or not gm.clips.has("attack"), "attack plays (%s)" % gm.anim.current_animation)
	await shot("3_attack")
	wolf.hp = int(wolf.hp) - 5
	t._update_token_label(wolf)
	await frames(6)
	ok(wm._busy or not wm.clips.has("hit"), "losing HP plays the hit (%s)" % wm.anim.current_animation)
	wolf.hp = 0
	t._update_token_label(wolf)
	await frames(40)
	ok(wm.down, "0 HP: the mini goes down")
	t.cam_pivot.position = Vector3(4, 0, 5)
	t.dist = 7.0
	t._update_camera()
	await shot("4_down_close")
	# the picker: a token's Mini... dialog with the live preview
	t._select(int(gob.id))
	await frames(2)
	t.pick_mini(gob)
	await frames(4)
	var pk: MiniPicker = t.modal.find_children("*", "MiniPicker", true, false)[0]
	pk.search = "knight"
	pk._fill()
	await frames(30)
	ok(pk.list.item_count >= 1 and pk.preview != null, "picker: search 'knight' finds %d, preview shows" % pk.list.item_count)
	await shot("6_picker")
	pk.picked.emit("kenney/character-knight")
	await frames(3)
	ok(str(gob.get("mini", "")) == "kenney/character-knight" and t.modal == null, "picking a mini sets it on the token")
	var gnode: Node3D = t.token_nodes[int(gob.id)]
	ok(gnode.get_node_or_null("Mini") != null and str(gnode.get_meta("sig")).begins_with("kenney/character-knight"), "the token now shows the knight")
	t.set_mini(gob, "")
	ok(not gob.has("mini") and t.mini_for(gob) != "kenney/character-knight", "Automatic puts the matched mini back")
	# the character keeps its mini in its file
	var ch: Character = t.characters[int(pc.id)]
	t.set_mini(pc, "poly/fox")
	ok(ch.mini == "poly/fox" and Character.from_dict(ch.to_dict()).mini == "poly/fox" and Character.CAMPAIGN_KEYS.has("mini"), "a character's mini is saved with the sheet")
	# a client snapshot keeps the existing mini node (no restart) and slides it when the token moves
	var keep_node: Node3D = t.token_nodes[int(toks[2].id)]
	var snap := {"state": t.state.to_dict(), "sheets": {}, "you": {"tokens": []}}
	(snap.state.tokens as Array).filter(func(x): return int(x.id) == int(toks[2].id))[0].cell = [10, 8]
	t.apply_snapshot(snap)
	await frames(2)
	ok(t.token_nodes[int(toks[2].id)] == keep_node, "client snapshot reuses the token's mini")
	await frames(8)
	ok((keep_node.get_node("Mini") as TokenMini).moving, "and it walks to its new square")
	await frames(60)
	t.player_view = false
	# your own minis: import a .glb and a .gltf, fix an animation, use it, send it chunk by chunk
	var src := ProjectSettings.globalize_path("res://assets/minis/poly/fox.glb")
	var r: Dictionary = UserMinis.import_file(src)
	ok(r.has("id") and UserMinis.has(UserMinis.hash_of(str(r.id))), "import a .glb (%s)" % r)
	var uid: String = str(r.get("id", ""))
	var gdoc := GLTFDocument.new()
	var gst := GLTFState.new()
	gdoc.append_from_file(ProjectSettings.globalize_path("res://assets/minis/poly/goblin.glb"), gst)
	var gl_dir := ProjectSettings.globalize_path("res://saves/tmp_gltf")
	DirAccess.make_dir_recursive_absolute(gl_dir)
	gdoc.write_to_filesystem(gst, gl_dir.path_join("goblin_test.gltf"))
	var r2: Dictionary = UserMinis.import_file(gl_dir.path_join("goblin_test.gltf"))
	ok(r2.has("id") and UserMinis.instantiate(str(r2.id)) != null, "import a .gltf (packed into one .glb)")
	ok(UserMinis.import_file(ProjectSettings.globalize_path("res://data/minis.json")).has("why"), "a non-model file is refused")
	# the picker shows it in My minis, with the animation mapping
	t.pick_mini(gob)
	await frames(3)
	var pk2: MiniPicker = t.modal.find_children("*", "MiniPicker", true, false)[0]
	pk2.group = "My minis"
	pk2.current = uid
	pk2._fill()
	await frames(20)
	var opts: Array = pk2.user_box.find_children("*", "OptionButton", true, false)
	ok(pk2.list.item_count >= 2 and opts.size() == 5, "My minis lists the imports; 5 animation pickers (%d items)" % pk2.list.item_count)
	(opts[2] as OptionButton).select(0)
	(opts[2] as OptionButton).item_selected.emit(0)
	await frames(3)
	ok(str(UserMinis.meta(UserMinis.hash_of(uid)).anims.get("attack", "")) == "-", "attack set to simple motion (saved)")
	await shot("7_my_minis")
	pk2.picked.emit(uid)
	await frames(3)
	var gnode2: Node3D = t.token_nodes[int(gob.id)]
	ok(gnode2.get_node_or_null("Mini") != null and not (gnode2.get_node("Mini") as TokenMini).clips.has("attack"), "the token shows my mini, with its attack as simple motion")
	# online: the file in chunks to a player who doesn't have it
	var tn = load("res://ui/table/table_net.gd").new(t)
	var h := UserMinis.hash_of(uid)
	tn._queue_mini(2, h)
	var parts: Array = tn._mini_out.map(func(o): return o[1])
	var saved := FileAccess.get_file_as_bytes(UserMinis.path(h))
	DirAccess.remove_absolute(UserMinis.path(h))
	ok(not UserMinis.has(h) and parts.size() >= 1, "sent as %d chunk(s)" % parts.size())
	var done := ""
	for part in parts:
		done = tn._take_part(JSON.parse_string(JSON.stringify(part)))
	ok(done == h and FileAccess.get_file_as_bytes(UserMinis.path(h)) == saved, "the player rebuilds the exact file from the chunks")
	var bad: Dictionary = JSON.parse_string(JSON.stringify(parts[0]))
	bad.h = "0123456789abcdef"
	bad.n = 1
	ok(tn._take_part(bad) == "", "a damaged / wrong file is refused (hash check)")
	tn.free()
	t.set_mini(gob, "")
	UserMinis.delete(str(r2.id))
	UserMinis.delete(uid)
	for f in DirAccess.get_files_at(gl_dir):
		DirAccess.remove_absolute(gl_dir.path_join(f))
	DirAccess.remove_absolute(gl_dir)
	# the toggle: flat standees again
	session.settings.minis = false
	t._rebuild_tokens()
	await frames(3)
	ok(t.token_nodes[int(gob.id)].get_node_or_null("Mini") == null and t.token_nodes[int(gob.id)].get_node("Face/Card").visible, "standee toggle: cards back, no minis")
	t.cam_pivot.position = Vector3(8, 0, 5.5)
	t.dist = 12.0
	t._update_camera()
	await shot("5_standees")
	session.settings.minis = true
	print("minis capture: %d failed" % fails)
	quit()
