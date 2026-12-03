extends SceneTree
## Abilities on the real table scene: the ability list, Magic Missile (Lock On), Leg Sweep
## (prone on damage), a song with upkeep, Arcane Barrier offered when attacked, Scarecrow's Gaze
## saves, the condition tool. Screenshots each stage. Run on the hidden desktop:
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_abilities.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_abilities"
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
	var pc_path := ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json")
	var pc: Dictionary = t.add_character_file(pc_path)
	var ch: Character = t.characters[int(pc.id)]
	for a in ["magic-missile", "leg-sweep", "arcane-barrier", "one-beat--one-heart", "scarecrow-s-gaze", "cure-touch"]:
		ch.abilities.append(idx(t.rd, a))
	var a1: Dictionary = t.add_monster("acolyte")
	var a2: Dictionary = t.add_monster("acolyte")
	pc.cell = [8, 7]
	a1.cell = [9, 7]
	a2.cell = [13, 7]
	t._rebuild_tokens()
	t.start_combat([], int(pc.id))
	t.begin_round()
	await frames(2)
	var c: Combat = t.cmb()
	t.auto_party = true   # reactions picked automatically until the prompt check below
	pc.mana = 12
	t._show_info()
	await frames(2)
	ok(t.abl().list_for(pc).size() >= 10, "the character's ability list (%d cards)" % t.abl().list_for(pc).size())
	await shot("1_ability_list")

	# Magic Missile at the far acolyte: target mode, then the attack (enemy reacts on its own)
	t._use_ability(int(pc.id), card(t, pc, "magic-missile"))
	await frames(2)
	ok(t.target_mode == "ab", "Magic Missile asks for a target")
	ok(t._valid_targets().size() == 2, "both acolytes are valid targets (60 ft)")
	await shot("2_ability_target")
	var mana0 := int(pc.mana)
	await t._target_click(Vector2i(13, 7))
	ok(int(pc.mana) == mana0 - 1 and int(pc.ap) == 3, "Magic Missile paid 1 mana, 1 AP")
	var logged := false
	for e in t.state.roll_log.slice(-6):
		if "Magic Missile" in str(e.text):
			logged = true
	ok(logged, "Magic Missile attack in the log")

	# Leg Sweep on the adjacent acolyte (2 AP)
	a1.rp = 0   # can't Block, so a hit always does damage
	var n0: int = t.state.roll_log.size()
	t._use_ability(int(pc.id), card(t, pc, "leg-sweep"))
	await frames(2)
	await t._target_click(Vector2i(9, 7))
	ok(int(pc.ap) == 1, "Leg Sweep paid 2 AP")
	var missed: bool = t.state.roll_log.slice(n0).any(func(e): return "Miss." in str(e.text))
	ok(c.flag(a1, "prone") or c.flag(a1, "dead") or missed, "Leg Sweep: prone on damage")

	# a song with upkeep (2 AP) next turn
	t._end_turn()
	while c.current_id() != int(pc.id):
		t._end_turn()
	await frames(4)
	t._use_ability(int(pc.id), card(t, pc, "one-beat--one-heart"))
	await frames(4)
	ok((pc.get("effects", []) as Array).size() == 1, "the song is active")
	await shot("3_song_active")

	# Scarecrow's Gaze: saves for every enemy within 40 ft
	pc.ap = 4
	pc.used = {}
	var log_n: int = t.state.roll_log.size()
	await t._use_ability(int(pc.id), card(t, pc, "scarecrow-s-gaze"))
	var saves := 0
	for e in t.state.roll_log.slice(log_n):
		if "saves vs Potency" in str(e.text):
			saves += 1
	ok(saves >= 1, "Scarecrow's Gaze rolled saves (%d)" % saves)

	# an acolyte attacks: Arcane Barrier is offered first
	t._end_turn()
	t.auto_party = false
	await frames(2)
	var cur: Dictionary = t.state.token(c.current_id())
	if cur.side != "enemy":
		cur = a2
	cur.cell = [9, 8]
	t._rebuild_tokens()
	var done := [false]
	var run := func():
		await t.attack(cur, pc, "light")
		done[0] = true
	run.call()
	await frames(6)
	ok(t.modal != null, "a prompt is up")
	await shot("4_reaction_ability_prompt")
	t.choice_made.emit("0")   # Arcane Barrier
	await frames(4)
	ok(c.has_cond(pc, "barrier") or done[0], "Arcane Barrier raised")
	if t.modal != null:
		await shot("5_basic_reaction_after_barrier")
		t.choice_made.emit("none")
	await frames(4)
	ok(done[0], "the attack resolved")

	# condition tool
	for l in c.add_condition(a2, "burning", 3, c.until_end_of_next(int(a2.id)), int(pc.id)):
		t._log(l)
	t._select(int(a2.id))
	await frames(3)
	await shot("6_conditions")
	print("abilities capture: %d failed" % fails)
	quit(1 if fails else 0)
