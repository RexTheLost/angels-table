extends SceneTree
## Edge cases round 4 (2026-12-03) on the real table: a Push off a 20 ft ledge, a pegasus rider
## knocked out of the saddle 30 ft up (the pegasus stays in the air), and an Aerial Staff flyer with
## the Up/Down row. Run on the hidden desktop:
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_forced.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_forced"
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


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	_run.call_deferred()


func height_row(t: Node3D) -> Array:
	for sb in t.info_box.find_children("*", "SpinBox", true, false):
		if str((sb as SpinBox).tooltip_text).begins_with("+ = up"):
			return [sb]
	return []


func _run() -> void:
	var t: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(3)
	var s: TableState = t.state
	for x in range(2, 6):
		for y in range(1, 6):
			s.heights["%d,%d" % [x, y]] = 20
	t._rebuild_map()
	var hero: Dictionary = t.add_character_file(ProjectSettings.globalize_path("res://tests/edge_cases/vesper.json"))
	hero.cell = [4, 3]
	var foe: Dictionary = t.add_monster("acolyte")
	foe.cell = [5, 3]
	t._rebuild_tokens()
	await frames(3)
	var c: Combat = t.cmb()
	var hp0 := int(foe.hp)
	var r := c.push(hero, foe, false)
	for l in r.lines:
		t._log(l)
	t._after_combat_change()
	ok(TableState.cell_of(foe) == Vector2i(6, 3), "the acolyte is pushed off the ledge")
	ok(int(foe.hp) < hp0, "and takes fall damage (%d -> %d)" % [hp0, int(foe.hp)])
	t._select(int(foe.id))
	await shot("1_pushed_off_ledge")
	# a pegasus rider 30 ft up, knocked out of the saddle
	var rider: Dictionary = t.add_monster("acolyte")
	rider.side = "party"
	rider.name = "Sky Rider"
	var peg: Dictionary = s.add_token({"name": "Pegasus", "kind": "mount", "side": "party", "cell": [9, 3], "size": "Large", "hp": 45, "max_hp": 45,
		"custom": Mounts.custom_block(Mounts.stats(t.rd.find("items", "name", "Pegasus"))), "flying": true, "elev": 30, "owner_token": int(rider.id)})
	rider.cell = [9, 3]
	rider.mount = int(peg.id)
	peg.rider = int(rider.id)
	var shover: Dictionary = t.add_monster("acolyte")
	shover.cell = [8, 3]
	t._rebuild_tokens()
	await frames(3)
	t._select(int(rider.id))
	await shot("2_rider_30ft_up")
	var rhp := int(rider.hp)
	for l in t.abl()._knockback(shover, rider, 5):
		t._log(l)
	t._after_mount_change()
	t._after_combat_change()
	ok(not rider.has("mount"), "the rider is knocked off the pegasus")
	ok(int(rider.hp) < rhp, "and falls 30 ft (%d -> %d)" % [rhp, int(rider.hp)])
	ok(int(peg.get("elev", 0)) == 30, "the pegasus stays 30 ft up")
	t._rebuild_tokens()
	t._select(int(rider.id))
	await shot("3_rider_fell")
	# an Aerial Staff flyer
	var flyer: Dictionary = t.add_monster("acolyte")
	flyer.side = "party"
	flyer.name = "Staff Flyer"
	flyer.cell = [12, 6]
	var st := Airships.staff(t.air_catalogue(), "Sparrow Model", [], ["Jury-Rigged Cannon"])
	st.merge({"item": "aerial-staff-sparrow", "name": "Aerial Staff (Sparrow)", "mode": "aerial", "strafe": 0, "strafe_target": -1, "last_dir": [0, 0],
		"shield_left": 0, "ammo": {}})
	flyer.staff = st
	flyer.elev = 20
	t._rebuild_tokens()
	t._select(int(flyer.id))
	await frames(3)
	ok(c.is_flying(flyer), "an Aerial Staff rider counts as flying")
	ok(height_row(t).size() == 1, "the staff flyer has the Up/Down row")
	await shot("4_staff_flyer")
	print("forced capture: %d failed" % fails)
	quit()
