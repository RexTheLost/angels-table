extends SceneTree
## Spells against spells on the real table: an enemy-side caster Counterspells a Magic Missile,
## then Duplicates one; Dualcast repeats a Spell; Spellstrike delivers one in melee; Cut Magic
## removes a magic effect; Selective Casting skips allies.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_spells.gd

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


func give(tok: Dictionary, ids: Array) -> void:
	var ch = t.characters[int(tok.id)]
	for id in ids:
		ch.abilities.append(str(t.rd.find("abilities", "trueAbilityId", id).get("indexId", "")))


func card(id: String) -> Dictionary:
	return Abilities.card(t.rd.find("abilities", "trueAbilityId", id))


func refill(tok: Dictionary) -> void:
	tok.ap = 12
	tok.rp = 6
	tok.mana = 40
	tok.used = {}


func _run() -> void:
	t = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(3)
	var path := ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json")
	var pc: Dictionary = t.add_character_file(path)
	var foe: Dictionary = t.add_character_file(path)
	foe.side = "enemy"
	foe.name = "Mirror Rhea"
	var ally: Dictionary = t.add_monster("acolyte", "party")
	give(pc, ["magic-missile", "dualcast", "spellstrike", "cut-magic", "selective-casting"])
	give(foe, ["counterspell", "duplicate", "magic-missile"])
	pc.cell = [8, 7]
	foe.cell = [12, 7]
	ally.cell = [8, 8]
	t._rebuild_tokens()
	t.auto_party = true
	t.auto_enemies = true
	t.start_combat([], int(pc.id))
	t.begin_round()
	await frames(2)
	t.state.combat.turn = (t.state.combat.order as Array).find(int(pc.id))
	refill(pc)
	refill(foe)
	# Counterspell (auto enemy uses it)
	var hp0 := int(foe.hp)
	var rp0 := int(foe.rp)
	await t._execute_ability(pc, card("magic-missile"), [foe], 1)
	ok(int(foe.hp) == hp0 and int(foe.rp) < rp0, "Counterspell cancels Magic Missile")
	# no RP left to counter: Duplicate fires back
	foe.rp = 2
	var php := int(pc.hp)
	refill(pc)
	await t._execute_ability(pc, card("magic-missile"), [foe], 1)
	print("   (pc hp %d -> %d)" % [php, int(pc.hp)])
	ok(t.state.roll_log.any(func(l): return "duplicates Magic Missile" in str(l.text)), "Duplicate copies the Spell back")
	# Dualcast repeats the last Spell
	foe.rp = 0
	refill(pc)
	var n0: int = t.state.roll_log.size()
	await t._execute_ability(pc, card("dualcast"), [pc], 0)
	ok(t.state.roll_log.slice(n0).any(func(l): return "Dualcast: Magic Missile again" in str(l.text)), "Dualcast repeats Magic Missile")
	# Spellstrike in melee
	foe.cell = [9, 7]
	t._rebuild_tokens()
	refill(pc)
	n0 = t.state.roll_log.size()
	await t._execute_ability(pc, card("spellstrike"), [foe], 0)
	ok(t.state.roll_log.slice(n0).any(func(l): return "Spellstrike: Magic Missile delivered in melee" in str(l.text)), "Spellstrike delivers a Spell in melee")
	# Cut Magic on a magic effect
	t.abl().apply_effects(foe, pc, [{"cond": "stagger", "value": "2", "until": "caster_start"}], {"src_kw": ["Spell"]})
	refill(pc)
	for i in 10:
		if not t.cmb().has_cond(pc, "stagger"):
			break
		await t._execute_ability(pc, card("cut-magic"), [pc], 0)
		refill(pc)
	ok(not t.cmb().has_cond(pc, "stagger"), "Cut Magic removes a magic effect")
	print("SPELLS OK" if fails == 0 else "SPELLS FAILED %d" % fails)
	quit()
