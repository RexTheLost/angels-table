extends SceneTree
## Reaction windows on the real table scene (ui/table/reactions.gd, rulebook "Reactions"):
## the prompt when an enemy attacks, Evasive Maneuver stepping out of reach (the attack is
## cancelled, nothing spent), an ally's Emergency Shield, an automatic enemy dodging a PC's
## attack, Crippling Poison slowing a declared move, Unrelenting Assault on a Disengaged mover,
## Hold Person cancelling an attack, the "never" setting, nested reactions (a reaction move
## answered by the other side). Run on the hidden desktop:
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_reactions.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_reactions"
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


func logged(t: Node, n0: int, what: String) -> bool:
	return t.state.roll_log.slice(n0).any(func(e): return what in str(e.text))


## A fresh table: two heroes (the same sheet twice) and one hero sheet on the enemy side.
func setup(abil_a: Array, abil_b: Array, abil_e: Array) -> Array:
	var t: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(3)
	var path := ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json")
	var toks := []
	for list in [abil_a, abil_b, abil_e]:
		var tok: Dictionary = t.add_character_file(path)
		var ch: Character = t.characters[int(tok.id)]
		ch.abilities = ch.abilities.duplicate()
		for a in list:
			ch.abilities.append(idx(t.rd, a))
		toks.append(tok)
	toks[1].name = "Brin"
	toks[2].name = "Rival"
	toks[2].side = "enemy"
	toks[0].cell = [8, 7]
	toks[1].cell = [8, 9]
	toks[2].cell = [9, 7]
	t._rebuild_tokens()
	t.start_combat([], int(toks[2].id))
	t.begin_round()
	await frames(2)
	for tok in toks:
		var ws: Array = t.cmb().profile(tok).weapons
		for wi in ws.size():
			if not bool(ws[wi].get("ranged", false)):
				t.weapon_choice[int(tok.id)] = wi      # the sword: melee attacks
				break
		tok.mana = 10
		tok.rp = 3
		tok.ap = 4
		tok.used = {}
	return [t] + toks


func make_current(t: Node, tok: Dictionary) -> void:
	var c: Combat = t.cmb()
	var guard := 0
	while c.current_id() != int(tok.id) and guard < 10:
		t._end_turn()
		guard += 1
	tok.ap = 4
	await frames(2)


func _run() -> void:
	# 1. the prompt: an enemy attacks a hero who has Evasive Maneuver; the player picks it,
	# steps out of reach, and the attack is cancelled with nothing spent
	var s: Array = await setup(["evasive-maneuver"], [], [])
	var t: Node3D = s[0]
	var pc: Dictionary = s[1]
	var en: Dictionary = s[3]
	var c: Combat = t.cmb()
	t.auto_party = false
	await make_current(t, en)
	var ap0 := int(en.ap)
	var n0: int = t.state.roll_log.size()
	var done := [false]
	var run := func():
		await t.attack(en, pc, "light")
		done[0] = true
	run.call()
	await frames(6)
	ok(t.modal != null, "a reaction prompt is up when the enemy attacks")
	await shot("1_reaction_prompt")
	t.choice_made.emit("0")      # Evasive Maneuver
	await frames(4)
	ok(t.modal != null, "Evasive Maneuver asks where to step")
	await shot("2_where_to_step")
	# pick a step that leaves the attacker's reach (the button saying so)
	var pick := "0"
	var rx: TableReactions = t.reax()
	var here := TableState.cell_of(pc)
	var i := 0
	var cells: Array = []
	for cl in t.state.reach_for(pc, 5):
		if cl != here and not bool(t.state.reach_for(pc, 5)[cl].get("pass_only", false)):
			cells.append(cl)
	# the prompt lists one square per direction; find the index of one out of reach by label
	var labels: Array = []
	for b in t.modal.find_children("*", "Button", true, false):
		labels.append((b as Button).text)
	for j in labels.size():
		if "out of its reach" in str(labels[j]):
			pick = str(j)
			break
	t.choice_made.emit(pick)
	for k in 60:
		await frames(2)
		if done[0]:
			break
		if t.modal != null:
			t.choice_made.emit("none")
	ok(done[0], "the attack finished")
	ok(int(pc.rp) == 2, "Evasive Maneuver paid 1 RP (RP %d)" % int(pc.rp))
	ok(TableState.cell_of(pc) != here, "the hero stepped away")
	ok(logged(t, n0, "no longer valid"), "the attack is no longer valid — cancelled")
	ok(int(en.ap) == ap0, "the attacker spent nothing (AP %d -> %d)" % [ap0, int(en.ap)])
	await shot("3_attack_cancelled")
	t.queue_free()
	await frames(2)

	# 2. an ally's Emergency Shield on the one attacked (prompt), then the basic reaction
	s = await setup([], ["emergency-shield"], [])
	t = s[0]
	pc = s[1]
	var brin: Dictionary = s[2]
	en = s[3]
	c = t.cmb()
	t.auto_party = false
	await make_current(t, en)
	pc.temp_hp = 0
	done = [false]
	run = func():
		await t.attack(en, pc, "light")
		done[0] = true
	run.call()
	await frames(6)
	ok(t.modal != null, "Brin is asked to react to the attack on the hero")
	await shot("4_ally_shield_prompt")
	t.choice_made.emit("0")
	for k in 60:
		await frames(2)
		if done[0]:
			break
		if t.modal != null:
			t.choice_made.emit("none")
	ok(int(brin.rp) == 2 and int(brin.mana) == 8, "Emergency Shield paid 1 RP, 2 mana (RP %d, mana %d)" % [int(brin.rp), int(brin.mana)])
	ok(int(pc.get("temp_hp", 0)) > 0 or logged(t, 0, "temporary HP"), "the hero got temporary HP")
	ok(done[0], "the attack went ahead")
	t.queue_free()
	await frames(2)

	# 3. an automatic enemy with Evasive Maneuver steps out of a hero's melee attack
	s = await setup([], [], ["evasive-maneuver"])
	t = s[0]
	pc = s[1]
	en = s[3]
	c = t.cmb()
	t.auto_party = true
	await make_current(t, pc)
	n0 = t.state.roll_log.size()
	var en_cell := TableState.cell_of(en)
	await t.attack(pc, en, "light")
	ok(TableState.cell_of(en) != en_cell, "the enemy sidestepped (automatic)")
	ok(int(pc.ap) == 4, "the hero's attack was cancelled with no AP spent (AP %d)" % int(pc.ap))
	ok(logged(t, n0, "Evasive Maneuver"), "Evasive Maneuver in the log")
	await shot("5_enemy_sidestep")
	t.queue_free()
	await frames(2)

	# 4. Crippling Poison: the enemy slows a hero's declared move (it costs more AP)
	s = await setup([], [], ["crippling-poison"])
	t = s[0]
	pc = s[1]
	en = s[3]
	c = t.cmb()
	t.auto_party = true
	await make_current(t, pc)
	en.cell = [14, 7]
	pc.cell = [8, 12]
	t._rebuild_tokens()
	var spd := c.speed_of(pc)
	var rch: Dictionary = t.state.reach_for(pc, spd)
	var goal := Vector2i(-1, -1)
	for cl in rch:
		if int(rch[cl].cost) == spd and not bool(rch[cl].get("pass_only", false)):
			goal = cl
			break
	var mpath: Array[Vector2i] = BattleMap.path_to(rch, goal)
	n0 = t.state.roll_log.size()
	await t._move_token(pc, mpath, rch, "move", false)
	ok(c.has_cond(pc, "slow"), "Crippling Poison slowed the mover")
	ok(int(pc.ap) == 2, "the slowed move cost 2 AP instead of 1 (AP %d)" % int(pc.ap))
	await shot("6_crippling_poison")
	t.queue_free()
	await frames(2)

	# 5. Unrelenting Assault: a Disengaged hero walks out of reach; the enemy still attacks
	s = await setup([], [], ["unrelenting-assault"])
	t = s[0]
	pc = s[1]
	en = s[3]
	c = t.cmb()
	t.auto_party = true
	await make_current(t, pc)
	c.add_condition(pc, "disengaged", 0, c.until_end_of_this(int(pc.id)), int(pc.id))
	rch = t.state.reach_for(pc, 15)
	mpath = BattleMap.path_to(rch, Vector2i(5, 7))
	n0 = t.state.roll_log.size()
	await t._move_token(pc, mpath, rch, "move", false)
	ok(logged(t, n0, "Unrelenting Assault"), "Unrelenting Assault answered the Disengaged move")
	ok(int(en.rp) == 2, "it cost the enemy 1 RP (RP %d)" % int(en.rp))
	t.queue_free()
	await frames(2)

	# 6. Hold Person: a grunt's attack is answered by a stun — cancelled and refunded
	s = await setup(["faerie-light-eyes--hold-person"], [], [])
	t = s[0]
	pc = s[1]
	c = t.cmb()
	var brute: Dictionary = t.add_monster("brute")
	brute.cell = [9, 8]
	t._rebuild_tokens()
	t.auto_party = false
	ok(c.profile(brute).rank == "grunt", "the brute is a grunt")
	c.add_to_order(brute, 99)
	await make_current(t, brute)
	ok(c.current_id() == int(brute.id), "it's the brute's turn")
	brute.ap = 2
	n0 = t.state.roll_log.size()
	done = [false]
	run = func():
		await t.attack(brute, pc, "light")
		done[0] = true
	run.call()
	await frames(6)
	ok(t.modal != null, "Hold Person is offered against the attack")
	t.choice_made.emit("0")
	for k in 60:
		await frames(2)
		if done[0]:
			break
		if t.modal != null:
			t.choice_made.emit("none")
	for e in t.state.roll_log.slice(n0):
		print("   log: ", str(e.text).left(160))
	ok(c.has_cond(brute, "stun"), "the brute is stunned")
	ok(logged(t, n0, "no longer valid"), "the stunned brute's attack is cancelled")
	t.queue_free()
	await frames(2)

	# 7. the "never" setting: no prompt, the attack goes straight to Dodge / Block
	s = await setup(["evasive-maneuver"], [], [])
	t = s[0]
	pc = s[1]
	en = s[3]
	t.auto_party = false
	pc.react_pref = "off"
	await make_current(t, en)
	var offs: Array = t.reax().offers({"kind": "attacked", "actor": en, "subjects": [pc], "ranged": false, "label": ""})
	ok(offs.is_empty(), "no reaction offered with the setting on never")
	pc.react_pref = "all"
	offs = t.reax().offers({"kind": "enemy_move", "actor": en, "subjects": [en], "label": ""})
	ok(offs.size() >= 1, "every enemy action: Evasive Maneuver listed even for a move (%d)" % offs.size())
	t.queue_free()
	await frames(2)

	# 8. nested: the hero's reaction move is answered by the enemy's Crippling Poison (first in, last out)
	s = await setup(["evasive-maneuver"], [], ["crippling-poison"])
	t = s[0]
	pc = s[1]
	en = s[3]
	c = t.cmb()
	t.auto_party = true
	await make_current(t, en)
	n0 = t.state.roll_log.size()
	await t.attack(en, pc, "light")
	var i_ev := -1
	var i_cp := -1
	var lg: Array = t.state.roll_log.slice(n0)
	for j in lg.size():
		if "Evasive Maneuver" in str(lg[j].text) and i_ev < 0:
			i_ev = j
		if "Crippling Poison" in str(lg[j].text) and i_cp < 0:
			i_cp = j
	ok(i_ev >= 0 and i_cp > i_ev, "the enemy answered the hero's sidestep with Crippling Poison (nested window)")
	await shot("7_nested")
	print("reactions capture: %d failed" % fails)
	quit(1 if fails else 0)
