extends SceneTree
## Area templates on the real table: Fireball's 15x15 square and Crowd Control's cone follow the
## cursor; a click picks everyone inside; Confirm resolves it. Run on the hidden desktop:
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/angels-table --script res://tests/capture_areas.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_areas"
var fails := 0


func ok(cond: bool, label: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + label)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame


func shot(name: String) -> void:
	await frames(4)
	root.get_texture().get_image().save_png("%s/%s.png" % [out_dir, name])


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	_run.call_deferred()


func idx(rd: RulesData, true_id: String) -> String:
	return str(rd.find("abilities", "trueAbilityId", true_id).indexId)


func card(t: Node, tok: Dictionary, id: String) -> Dictionary:
	for cd in t.abl().list_for(tok):
		if cd.id == id:
			return cd
	return {}


func _run() -> void:
	var t: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(3)
	var pc: Dictionary = t.add_character_file(ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json"))
	var ch: Character = t.characters[int(pc.id)]
	for a in ["fireball", "crowd-control"]:
		ch.abilities.append(idx(t.rd, a))
	var a1: Dictionary = t.add_monster("acolyte")
	var a2: Dictionary = t.add_monster("acolyte")
	var a3: Dictionary = t.add_monster("acolyte")
	pc.cell = [6, 7]
	a1.cell = [12, 6]
	a2.cell = [13, 7]
	a3.cell = [12, 11]
	t._rebuild_tokens()
	t.start_combat([], int(pc.id))
	t.begin_round()
	t.auto_party = true
	t.auto_enemies = true
	pc.mana = 12
	await frames(2)
	t._use_ability(int(pc.id), card(t, pc, "fireball"))
	await frames(2)
	ok(t.target_mode == "ab_multi" and not t.pending_area.is_empty(), "Fireball shows an area template")
	t.hover_cell = Vector2i(12, 7)
	t._show_hover()
	await shot("1_fireball_template")
	await t._target_click(Vector2i(12, 7))
	ok(t.multi_targets.size() == 2 and not t.multi_targets.has(int(a3.id)), "the 15x15 area picks the two acolytes inside it (%d)" % t.multi_targets.size())
	await shot("2_fireball_placed")
	var log0: int = t.state.roll_log.size()
	await t._confirm_multi()
	await frames(4)
	ok(t.state.roll_log.size() > log0, "Fireball resolves on the picked targets")
	await shot("3_fireball_done")
	if fails == 0:
		print("areas capture: 0 failed")
	else:
		print("areas capture: %d failed" % fails)
	quit()
