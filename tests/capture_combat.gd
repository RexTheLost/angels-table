extends SceneTree
## Plays a short fight on the real table scene: start combat, attack, the Dodge / Block prompt,
## an opportunity attack while moving, a ranged attack, ending turns, downed, the conclusion.
## Screenshots each stage. Run on the hidden desktop:
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_combat.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_combat"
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


func _run() -> void:
	var t: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(3)
	var pc_path := ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json")
	var pc: Dictionary = t.add_character_file(pc_path) if FileAccess.file_exists(pc_path) else {}
	ok(not pc.is_empty(), "sample character loaded")
	var a1: Dictionary = t.add_monster("acolyte")
	var a2: Dictionary = t.add_monster("acolyte")
	pc.cell = [8, 7]
	a1.cell = [9, 7]
	a2.cell = [13, 7]
	t._rebuild_tokens()
	t.start_combat([], int(pc.id))
	await frames(2)
	ok(t.cmb().phase() == "start", "Encounter Start phase first")
	t.begin_round()
	await frames(2)
	var c: Combat = t.cmb()
	ok(c.current_id() == int(pc.id), "first shot: the character acts first")
	ok(t.selected == int(pc.id), "the current token is selected")
	await shot("1_start")

	# heavy attack with the sword on the adjacent acolyte; enemies react on their own
	var ws: Array = c.profile(pc).weapons
	for i in ws.size():
		if not ws[i].ranged:
			t.weapon_choice[int(pc.id)] = i
			break
	t._begin_target("heavy")
	await frames(2)
	ok(t._valid_targets().size() == 1, "one valid melee target (%d)" % t._valid_targets().size())
	await shot("2_targeting")
	var hp0 := int(a1.hp)
	await t.attack(pc, a1, "heavy")
	ok(int(pc.ap) == 2, "heavy attack cost 2 AP")
	ok(int(a1.hp) < hp0 or t.state.roll_log[-1].text.contains("Miss") or t.state.roll_log[-2].text.contains("Miss"), "the attack hit or missed and was logged")

	# move away from acolyte 1: it gets an opportunity attack (automatic light attack)
	var log_n: int = t.state.roll_log.size()
	t.auto_party = true   # the character's reaction to the opportunity attack is picked for it
	t.move_mode = "move"
	t._recompute_reach()
	var dest := Vector2i(-1, -1)
	for cell in t.reach:
		var info: Dictionary = t.reach[cell]
		if not info.get("pass_only", false) and int(info.cost) <= 40 and c.distance_ft(pc, a1, cell) > 5:
			dest = cell
			break
	ok(dest.x >= 0, "a square out of the acolyte's reach is reachable")
	if not c.flag(a1, "dead"):
		await t._move_selected(BattleMap.path_to(t.reach, dest))
		var opp := false
		for e in t.state.roll_log.slice(log_n):
			if "Opportunity Attack" in str(e.text):
				opp = true
		ok(opp, "leaving the acolyte's reach drew an opportunity attack")
	else:
		await t._move_selected(BattleMap.path_to(t.reach, dest))
	ok(int(pc.ap) <= 1, "the move cost AP")
	t.auto_party = false
	await shot("3_after_move")

	# the acolyte attacks the character: the Dodge / Block prompt appears
	t._end_turn()
	await frames(2)
	var cur: Dictionary = t.state.token(c.current_id())
	ok(cur.side == "enemy", "an acolyte's turn")
	cur.cell = [7, 7]
	t._rebuild_tokens()
	var att_done := [false]
	var run := func():
		await t.attack(cur, pc, "light")
		att_done[0] = true
	run.call()
	await frames(6)
	ok(t.modal != null, "the reaction prompt is up for the player character")
	await shot("4_reaction_prompt")
	t.choice_made.emit("block")
	await frames(4)
	ok(att_done[0] and t.modal == null, "choosing Block resolved the attack")
	var blocked := false
	for e in t.state.roll_log.slice(-4):
		if "Blocks" in str(e.text):
			blocked = true
	ok(blocked, "the log shows the Block")

	# knock the character down and look at the downed turn
	t.auto_party = true
	for l in c.apply_damage(pc, int(pc.hp) + 5):
		t._log(l)
	ok(c.flag(pc, "downed"), "character downed")
	while c.current_id() != int(pc.id):
		t._end_turn()
	await frames(3)
	ok(t.info_box.get_children().any(func(n): return n is GridContainer), "downed turn shows its actions")
	await shot("5_downed_turn")

	# save mid-fight and load it back
	var path: String = t.save_table(ProjectSettings.globalize_path("res://saves/tables/combat-test.json"))
	t.load_table(path)
	await frames(3)
	c = t.cmb()
	ok(c.active() and c.current_id() == int(pc.id), "the fight resumes after loading")
	pc = t.state.token(int(pc.id))

	# end the encounter
	for l in c.begin_conclusion():
		t._log(l)
	t._after_combat_change()
	await shot("6_conclusion")
	for l in c.finish_conclusion():
		t._log(l)
	t._after_combat_change()
	await frames(2)
	ok(not c.active() and int(pc.hp) == 1 and (pc.get("injuries", []) as Array).size() == 1, "after the fight: 1 HP and one injury")
	await shot("7_over")
	DirAccess.remove_absolute(path)
	print("combat capture: %d failed" % fails)
	quit(1 if fails else 0)
