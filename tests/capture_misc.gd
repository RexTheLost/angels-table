extends SceneTree
## The last batch on the real table: Fight or Flight (a choice), Devil's Curse, Whisper of the Streets
## on a Reason check, Status Assessment, Share Armor, All Out, Living Lightning, Atropos' threads.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_misc.gd

var t: Node3D
var fails := 0


func frames(n: int) -> void:
	for i in n:
		await process_frame


func _initialize() -> void:
	root.size = Vector2i(1280, 720)
	_run.call_deferred()


func ok(cond: bool, what: String) -> void:
	print(("OK   " if cond else "FAIL ") + what)
	if not cond:
		fails += 1


func card(id: String) -> Dictionary:
	var e: Dictionary = t.rd.find("abilities", "trueAbilityId", id)
	if e.is_empty():
		e = t.rd.find("monster_actions", "monsterActiveActionsId", id)
	return Abilities.card(e)


func refill(tok: Dictionary) -> void:
	tok.ap = 12
	tok.rp = 6
	tok.mana = 40
	tok.used = {}


func _run() -> void:
	t = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(3)
	var pc: Dictionary = t.add_character_file(ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json"))
	pc.erase("character")
	var ally: Dictionary = t.add_monster("acolyte", "party")
	var foe: Dictionary = t.add_monster("acolyte")
	pc.cell = [8, 7]
	ally.cell = [8, 8]
	foe.cell = [9, 7]
	t._rebuild_tokens()
	t.auto_party = true
	t.auto_enemies = true
	t.start_combat([], int(pc.id))
	t.begin_round()
	await frames(2)
	var c = t.cmb()
	t.state.combat.turn = (t.state.combat.order as Array).find(int(pc.id))
	refill(pc)
	var ap0 := int(pc.ap)
	await t._execute_ability(pc, card("fight-or-flight"), [pc], 0)
	ok(int(pc.ap) == ap0 + 2, "Fight or Flight (auto picks Fight): +2 AP")
	refill(pc)
	await t._execute_ability(pc, card("whisper-of-the-streets"), [pc], 0)
	var r: Dictionary = await t.do_check(pc, "skill", "History", 15)
	ok(int(r.bonus) == t.characters[int(pc.id)].skill_total("History") + 5, "Whisper of the Streets: +5 on a Reason check")
	refill(pc)
	await t._execute_ability(pc, card("status-assessment"), [foe], 0)
	ok(c.has_cond(foe, "assessed"), "Status Assessment marks the target")
	refill(pc)
	var g0: int = c.guard_of(ally)
	await t._execute_ability(pc, card("share-armor"), [ally], 0)
	ok(c.guard_of(ally) >= maxi(g0, c.guard_of(pc)), "Share Armor: the ally uses the better Guard")
	refill(pc)
	await t._execute_ability(pc, card("esoteric-art--all-out"), [pc], 0)
	ok(c.guard_of(pc) == 0 and c.block_of(pc) == 0, "All Out: Guard and Block 0")
	c.remove_condition(pc, "all_out")
	# Atropos: cut a thread
	c.add_condition(ally, "thread_deliverance", 0, {}, int(pc.id))
	ally.rp = 0
	refill(pc)
	await t._execute_ability(pc, card("atropos---sever-the-thread"), [ally], 0)
	ok(int(ally.rp) == 1 and not c.has_cond(ally, "thread_deliverance"), "Atropos: cutting Deliverance gives 1 RP")
	# Devil's Curse: an attack on you that rolls a 1
	var ch = t.characters[int(pc.id)]
	ch.abilities.append(str(t.rd.find("abilities", "trueAbilityId", "devil-s-curse").get("indexId", "")))
	pc.side = "enemy"         # (so the automatic side uses it)
	foe.side = "party"
	refill(pc)
	var roll: Dictionary = c.roll_attack(foe, "light", {"two_handed": false})
	c.set_attack_d20(roll, 1)
	var fh := int(foe.hp)
	await t._attack_tricks(foe, pc, roll, "none")
	ok(int(foe.hp) < fh, "Devil's Curse: the attacker takes its own damage")
	print("MISC OK" if fails == 0 else "MISC FAILED %d" % fails)
	quit()
