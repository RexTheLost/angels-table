extends SceneTree
## Housing + raising animals (step 12): buy a plot, add materials, building work through the
## interlude's Crafting action, hired builders, a Stable, then an egg hatched in it, grown with a
## Growth Potion and trained into a rideable pegasus.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_housing.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_housing"
var fails := 0


func ok(cond: bool, label: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + label)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame


func shot(name: String) -> void:
	await frames(5)
	root.get_texture().get_image().save_png("%s/%s.png" % [out_dir, name])


func rm_dir(d: String) -> void:
	if not DirAccess.dir_exists_absolute(d):
		return
	for sub in DirAccess.get_directories_at(d):
		rm_dir(d.path_join(sub))
	for f in DirAccess.get_files_at(d):
		DirAccess.remove_absolute(d.path_join(f))
	DirAccess.remove_absolute(d)


func _initialize() -> void:
	var args: Array = Array(OS.get_cmdline_user_args())
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	_run.call_deferred()


func _run() -> void:
	var session: Node = root.get_node("Session")
	var test_root := ProjectSettings.globalize_path("res://saves/test-campaigns-house")
	rm_dir(test_root)
	var c := Campaign.create("House Test", test_root)
	c.start_session()
	c.settings.interlude_mode = "auto"
	session.campaign = c
	session.mode = ""
	var t: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(4)
	var src := ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json")
	var pc_path := ProjectSettings.globalize_path("res://saves/test-house-rhea.json")
	DirAccess.copy_absolute(src, pc_path)
	var pc: Dictionary = t.add_character_file(pc_path)
	var cp = t.camp_ui
	var key: String = cp.key_of_token(pc)
	t.adjust_character(pc, 0, 0, 20000, {"growth-potion": 1})
	var sheet: Dictionary = t.sheet_of(pc)
	sheet.materials = {"Pine": 1000, "Iron": 1000, "Alchemy units": 1000}
	t.store_sheet(pc, sheet)
	var clim0 := int(t.sheet_of(pc).clim)
	# buy a tiny plot in the middle of nowhere (3000 Clim)
	cp.house_op("buy", {"token": int(pc.id), "location": "Middle of Nowhere", "size": "Tiny", "name": "Rhea's Hut"})
	ok(c.houses.size() == 1 and int(t.sheet_of(pc).clim) == clim0 - 3000, "a tiny plot bought for 3000 Clim")
	var h: Dictionary = c.houses[0]
	# materials (the test gives the full amounts straight into the project; carrying is capped at 1000)
	cp.house_op("materials", {"house": str(h.id), "facility": "", "token": int(pc.id), "material": "Pine", "as": "Lumber", "units": 1000})
	ok(int(h.done.Lumber) == 1000 and not t.sheet_of(pc).materials.has("Pine"), "1000 pine added as lumber")
	h.done.Lumber = 8000
	h.done.Metal = 2700
	h.done.Alchemy = 2700
	# building work in an interlude: the Crafting action on the house
	Interlude.start(c, 2, [{"key": key, "name": str(pc.name)}])
	cp.do_action(key, "craft", {})
	cp.craft_op(key, "craft_start", {"project": str(h.id), "bonus": 10})
	ok(str(c.crafts[key].get("project", "")) == str(h.id), "building work starts on the house")
	cp.craft_op(key, "craft", {"action": "steady"})
	cp.craft_op(key, "craft", {"action": "basic"})
	cp.craft_op(key, "craft_end", {})
	var pts := int(h.done.points)
	ok(pts >= 26 and not h.finished, "the work adds its points to the house (%d / 180), no failing" % pts)
	cp.craft_op(key, "craft_clear", {})
	# hired builders finish it
	cp.house_op("hire", {"house": str(h.id)})
	ok(bool(h.finished), "hired builders finish it (1200 Clim)")
	t._open_campaign_panel()
	cp.tab = "Housing"
	cp.refresh()
	await frames(3)
	await shot("1_house_built")
	# a stable
	cp.house_op("facility", {"house": str(h.id), "name": "Stable"})
	var st := Housing.facility(h, "Stable")
	ok(bool(st.get("building", false)), "a Stable is being built")
	for k in st.need:
		if k != "points":
			st.done[k] = int(st.need[k])
	cp.house_op("points", {"house": str(h.id), "facility": "Stable", "n": 200})
	ok(int(st.level) == 1, "the Stable is finished (level 1)")
	# an egg that becomes a pegasus
	cp.house_op("give_animal", {"token": int(pc.id), "name": "Sky", "species": "Pegasus egg", "becomes": "pegasus", "stage": "egg", "dc_hatch": 1, "dc_train": 1, "potions": 1})
	ok((t.sheet_of(pc).get("animals", []) as Array).size() == 1, "Rhea gets a pegasus egg")
	var aid := str(t.sheet_of(pc).animals[0].id)
	Interlude.start(c, 3, [{"key": key, "name": str(pc.name)}])
	cp.do_action(key, "hatch", {"animal": aid})
	ok(str(t.sheet_of(pc).animals[0].stage) == "young", "hatched in the stable (DC 1)")
	cp.do_action(key, "grow", {"animal": aid})
	ok(str(t.sheet_of(pc).animals[0].stage) == "grown" and int(t.sheet_of(pc).get("items", {}).get("growth-potion", 0)) == 0, "a Growth Potion grows it up (the potion is used)")
	cp.do_action(key, "train_animal", {"animal": aid})
	ok(str(t.sheet_of(pc).animals[0].stage) == "trained", "trained")
	ok(t.mounts_to_bring(pc).any(func(m): return str(m.item) == "pegasus"), "the trained pegasus can be brought onto the table and ridden")
	cp.refresh()
	await frames(3)
	await shot("2_stable_and_pegasus")
	ok(c.log.any(func(l): return str(l.kind) == "housing"), "housing goes into the campaign log")
	t.queue_free()
	await frames(3)
	session.campaign = null
	DirAccess.remove_absolute(pc_path)
	rm_dir(test_root)
	print("housing capture: %d failed" % fails)
	quit(1 if fails else 0)
