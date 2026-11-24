extends SceneTree
## Screenshots every wizard step with a sample character filled in.
## Run on the hidden desktop:  python D:/AI/scratch/tmp/gquiet.py D:/AI/angels-table --script res://tests/capture_creator.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_shots"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	var scene: Control = load("res://ui/creator/creator.tscn").instantiate()
	root.add_child(scene)
	_run.call_deferred(scene)


func _run(ui) -> void:
	await process_frame
	var b: CharacterBuilder = ui.b
	b.name = "Rhea Unvale"
	b.set_race("demon")
	b.clan = "un"
	b.race_skill = "Magic"
	b.main = {"power": 5, "focus": 4, "agility": 4, "toughness": 3}
	b.sub = {"fitness": 2, "cunning": 1, "reason": 5, "awareness": 4, "presence": 3}
	var maid := b.free_class_id()
	b.set_class_steps(maid, 3)
	b.class_entry(maid).skills = {"Negotiation": 5}
	b.set_class_steps("adventurer", 5)
	var adv := b.class_entry("adventurer")
	adv.req_ok = true
	adv.skills = {"Stealth": 3}
	adv.expertises = {"Stealth: Urban": {"skill": "Stealth", "points": 1}}
	adv.heart = "awareness"
	b.free_skills = {"Perception": 4, "Athletics": 2}
	b.free_expertises = {"Magic: Dispel": {"skill": "Magic", "points": 2}}
	var bts: Array = b.rd.get_list("breakthroughs").filter(func(x): return CharacterBuilder.leading_int(x.cost) == 100 and b.race_requirement_mismatch(CharacterBuilder.text_of(x, "requirements")) == "")
	b.breakthroughs = [bts[0].breakthroughId]
	b.items = {b.rd.find("items", "name", "Armor (Light)").itemId: 1,
		b.rd.find("items", "name", "Light Sword (One-Handed)").itemId: 1,
		b.rd.find("items", "name", "Bow (Two-Handed)").itemId: 1}
	b.demon_bonus = "weapon"
	b.set_prof_choice("race", 0, ["Light Swords"])
	var key := "ab:" + str(b.class_data("adventurer").keyAbility)
	b.set_prof_choice(key, 0, ["Polearms"])
	b.set_prof_choice(key, 1, ["Pistol"])
	ui.selected_class = "adventurer"
	for i in ui.STEPS.size():
		ui._show_step(i)
		for f in 6:
			await process_frame
		var img: Image = root.get_texture().get_image()
		img.save_png("%s/step%d_%s.png" % [out_dir, i + 1, ui.STEPS[i].to_lower()])
		print("shot ", i + 1)
	# save through the UI, then reopen the file and compare the sheet
	var before: Dictionary = b.build().to_dict()
	ui._save()
	var path: String = ui.save_dir().path_join("rhea-unvale.json")
	print("saved: ", FileAccess.file_exists(path), "  ", path)
	ui.load_file(path)
	var after: Dictionary = ui.b.build().to_dict()
	print("reopened same sheet: ", JSON.stringify(before) == JSON.stringify(after))
	# cart with the three special price kinds
	var b2: CharacterBuilder = ui.b
	var refr: String = b2.rd.find("items", "name", "Refractor Gun").itemId
	b2.items[refr] = 1
	b2.item_meta[refr] = {"base": b2.rd.find("items", "name", "Musket (Two-Handed)").itemId}
	b2.items[b2.rd.find("items", "name", "Memory Bubble").itemId] = 1
	b2.items[b2.rd.find("items", "name", "Aerial Staff (Custom Model)").itemId] = 1
	ui._show_step(ui.STEPS.find("Equipment"))
	for f in 6:
		await process_frame
	root.get_texture().get_image().save_png("%s/extra_cart.png" % out_dir)
	print("burden with refractor on a musket: ", b2.burden())
	quit(0)
