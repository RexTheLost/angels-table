extends SceneTree
## Mounts (step 12): bring a horse, mount it, ride (its speed, straight lines), the mount follows,
## mounts take no turns, a mounted rider can be targeted or their mount, a slain mount throws its
## rider prone; a pegasus takes off and lands; mount / dismount cost 1 AP in a fight.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_mounts.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_mounts"
var fails := 0


func ok(cond: bool, label: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + label)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame


func until(cond: Callable, secs := 10.0) -> bool:
	var t0 := Time.get_ticks_msec()
	while not cond.call():
		if Time.get_ticks_msec() - t0 > secs * 1000:
			return false
		await process_frame
	return true


func shot(name: String) -> void:
	await frames(5)
	root.get_texture().get_image().save_png("%s/%s.png" % [out_dir, name])


func _initialize() -> void:
	var args: Array = Array(OS.get_cmdline_user_args())
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	_run.call_deferred()


func _run() -> void:
	var t: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(4)
	t.auto_party = true
	t.auto_enemies = true
	var src := ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json")
	var pc_path := ProjectSettings.globalize_path("res://saves/test-mount-rhea.json")
	DirAccess.copy_absolute(src, pc_path)
	var pc: Dictionary = t.add_character_file(pc_path)
	t.adjust_character(pc, 0, 0, 0, {"horse": 1, "pegasus": 1})
	t._select(int(pc.id))
	await frames(2)
	ok(t.mounts_to_bring(pc).size() == 2, "her sheet has a horse and a pegasus to bring")
	var horse: Dictionary = t.bring_mount(pc, "horse")
	ok(not horse.is_empty() and horse.kind == "mount" and horse.size == "Large", "the horse comes onto the table (Large)")
	# walk next to it, mount up (outside a fight: free)
	t.mount_up(pc, horse)
	ok(int(pc.get("mount", -1)) == int(horse.id) and int(horse.get("rider", -1)) == int(pc.id), "Rhea mounts the horse")
	ok(t._token_speed(pc) == 50, "riding: the horse's 50 ft")
	t._select(int(pc.id))
	await frames(3)
	var straight := true
	var start := TableState.cell_of(horse)
	for c in t.reach:
		var d: Vector2i = c - start
		if not (d.x == 0 or d.y == 0 or absi(d.x) == absi(d.y)):
			straight = false
	ok(straight and t.reach.size() > 5, "Line Movement: only straight lines (%d squares)" % t.reach.size())
	await shot("1_mounted_reach")
	var dest := Vector2i(-1, -1)
	for c in t.reach:
		if (c - start).x >= 3 and (c - start).y == 0 and t.state.token_at(c).is_empty():
			dest = c
	ok(dest != Vector2i(-1, -1), "a square 3+ straight ahead")
	t._left_click(dest)
	await until(func(): return not t.moving, 5.0)
	await frames(3)
	ok(TableState.cell_of(pc) == dest and TableState.cell_of(horse) == dest, "rider and horse move together")
	# a fight: mounts take no turns
	var foe: Dictionary = t.add_monster("acolyte")
	t.start_combat()
	t.begin_round()
	await frames(3)
	ok(not (t.state.combat.order as Array).has(int(horse.id)), "the horse isn't in the turn order")
	# the acolyte attacks: rider or mount? (the mount)
	foe.cell = [dest.x + 2, dest.y]
	t._rebuild_tokens()
	t._select(int(foe.id))
	foe.ap = 4
	var hp0 := int(horse.hp)
	t.target_mode = "light"
	t.call_deferred("_target_click", dest)      # runs on its own; it waits for our answer
	ok(await until(func(): return t.modal != null, 5.0), "attacking a rider asks: the rider or the mount?")
	await shot("2_rider_or_mount")
	t.choice_made.emit("mount")
	await until(func(): return not t.busy and t.modal == null, 10.0)
	await frames(5)
	ok(int(horse.hp) <= hp0, "the attack went at the horse (HP %d -> %d)" % [hp0, int(horse.hp)])
	# the horse falls: Rhea is thrown, prone
	var lines: Array = t.cmb().apply_damage(horse, 999)
	t._after_combat_change()
	await frames(3)
	ok(bool(horse.get("dead", false)) and not pc.has("mount") and bool(pc.get("prone", false)), "a slain mount throws its rider prone")
	await shot("3_mount_slain")
	t.state.combat = {}
	t._after_combat_change()
	pc.erase("prone")
	# the pegasus: walk on the ground at 20, fly straight at 60
	var peg: Dictionary = t.bring_mount(pc, "pegasus")
	t.mount_up(pc, peg)
	ok(t._token_speed(pc) == 20 and not Mounts.line_only(peg), "pegasus on the ground: 20 ft, any direction")
	t.set_flying(pc, true)
	ok(t._token_speed(pc) == 60 and Mounts.line_only(peg), "pegasus flying: 60 ft, straight lines")
	t._select(int(pc.id))
	await frames(3)
	await shot("4_pegasus_flying")
	t.set_flying(pc, false)
	t.dismount(pc)
	ok(not pc.has("mount") and not peg.has("rider") and TableState.cell_of(pc) != TableState.cell_of(peg), "dismounts next to the pegasus")
	# in a fight, mounting costs 1 AP
	t.add_monster("acolyte")
	t.start_combat()
	t.begin_round()
	await frames(3)
	pc.ap = 4
	pc.cell = [TableState.cell_of(peg).x - 1, TableState.cell_of(peg).y]
	t.mount_up(pc, peg)
	ok(int(pc.ap) == 3 and pc.has("mount"), "in a fight, mounting costs 1 AP (4 -> %d)" % int(pc.ap))
	DirAccess.remove_absolute(pc_path)
	print("mounts capture: %d failed" % fails)
	quit(1 if fails else 0)
