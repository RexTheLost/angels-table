extends SceneTree
## Every automated ability once on the real table (smoke test): a fresh fight, the ability used on a
## sensible target, any script error is reported with the ability's id. Reactions are skipped (they
## run inside attacks); terrain / zone placement is cancelled after it starts.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_all_abilities.gd

var t: Node3D
var done := 0
var skipped := 0


func frames(n: int) -> void:
	for i in n:
		await process_frame


func _initialize() -> void:
	root.size = Vector2i(1280, 720)
	_run.call_deferred()


func _run() -> void:
	t = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(3)
	var pc: Dictionary = t.add_character_file(ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json"))
	var ally: Dictionary = t.add_monster("acolyte", "party")
	var foe: Dictionary = t.add_monster("acolyte")
	var foe2: Dictionary = t.add_monster("acolyte")
	pc.cell = [8, 7]
	ally.cell = [8, 8]
	foe.cell = [9, 7]
	foe2.cell = [11, 7]
	t._rebuild_tokens()
	t.auto_party = true
	t.auto_enemies = true
	t.start_combat([], int(pc.id))
	t.begin_round()
	await frames(2)
	var table: Dictionary = Abilities.effects_table()
	var ids := table.keys()
	ids.sort()
	for id in ids:
		var sp = table[id]
		if not (sp is Dictionary) or not t.abl().automated({"id": id}) or sp.has("reaction") or sp.has("trick"):
			skipped += 1
			continue
		var e: Dictionary = t.rd.find("abilities", "trueAbilityId", str(id))
		if e.is_empty():
			e = t.rd.find("monster_actions", "monsterActiveActionsId", str(id))
		if e.is_empty():
			skipped += 1
			continue
		var cd := Abilities.card(e)
		# reset the fight state so every ability can be paid for and has targets
		for tok in [pc, ally, foe, foe2]:
			tok.hp = int(tok.max_hp)
			tok.erase("dead")
			tok.erase("downed")
			tok.erase("prone")
			tok.conditions = {}
			tok.effects = []
		pc.cell = [8, 7]
		ally.cell = [8, 8]
		foe.cell = [9, 7]
		foe2.cell = [11, 7]
		t.state.combat.erase("interrupt")
		t.state.combat.erase("act_queue")
		for tok in [pc, ally, foe, foe2]:
			tok.erase("acting_out")
			tok.erase("free_move")
		pc.ap = 12
		pc.rp = 6
		pc.mana = 40
		t.state.combat.turn = (t.state.combat.order as Array).find(int(pc.id))
		var targets := []
		match t.abl().target_kind(cd):
			"self", "none":
				targets = [pc]
			"ally", "ally_or_self", "allies_in_range":
				targets = [ally]
			"multi", "enemies_in_range":
				targets = [foe, foe2]
			_:
				targets = [foe]
		print("ABILITY ", id)
		await t._execute_ability(pc, cd, targets, 1)
		await frames(1)
		if t.target_mode != "":
			t._cancel_target()
		t.busy = false
		t._close_modal()
		done += 1
	# clean up anything the abilities put on the map
	t.state.zones.clear()
	print("all abilities: %d used, %d skipped" % [done, skipped])
	quit()
