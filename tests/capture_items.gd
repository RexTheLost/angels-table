extends SceneTree
## Items on the real table: a Healing Potion heals and is used up, a Corrosive Flask sunders, an
## elixir's 11 true damage and +1 Power, a poisoned weapon's hit, Throw Potion to an ally, Chair Grab
## (improvised damage), Shooting Form, and a talisman cast and used up.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_items.gd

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


func item(id: String) -> Dictionary:
	return Abilities.item_card(t.rd.find("items", "itemId", id))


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
	var pc: Dictionary = t.add_character_file(ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json"))
	pc.erase("character")        # don't write the test's changes into the saved sheet
	pc.sheet = t.characters[int(pc.id)].to_dict()
	var ch = t.characters[int(pc.id)]
	for id in ["throw-potion", "chair_grab", "shooting-form", "create-talisman", "magic-missile"]:
		ch.abilities.append(str(t.rd.find("abilities", "trueAbilityId", id).get("indexId", "")))
	ch.talismans = ["magic-missile"]
	pc.sheet = ch.to_dict()
	t.adjust_character(pc, 0, 0, 0, {"healing-potion": 2, "shielding-potion": 1})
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
	ok(t._item_cards(pc).any(func(o): return str(o.item) == "healing-potion"), "the sheet's potions show as usable items")
	pc.hp = int(pc.max_hp) - 20
	await t._execute_ability(pc, item("healing-potion"), [pc], 0)
	ok(int(pc.hp) == int(pc.max_hp) - 5, "Healing Potion heals 15")
	ok(int(t.characters[int(pc.id)].items.get("healing-potion", 0)) == 1, "...and one is used up")
	refill(pc)
	await t._execute_ability(pc, item("corrosive-flask"), [foe], 0)
	ok(c.has_cond(foe, "sunder") and c.cond_value(foe, "sunder") == 3, "Corrosive Flask: armor -3")
	refill(pc)
	var hp0 := int(pc.hp)
	var p0 := int(c.profile(pc).power)
	await t._execute_ability(pc, item("reaper-elixir"), [pc], 0)
	ok(int(pc.hp) == hp0 - 11 and int(c.profile(pc).power) == p0 + 1, "Reaper Elixir: 11 true damage, +1 Power")
	# poison on the weapon
	refill(pc)
	await t._execute_ability(pc, item("weak-wyvern-poison"), [pc], 0)
	ok(pc.has("weapon_poison"), "a poison goes on the weapon")
	for i in 20:
		if not pc.has("weapon_poison"):
			break
		refill(pc)
		foe.hp = int(foe.max_hp)
		await t.attack(pc, foe, "light")
	ok(c.has_cond(foe, "wyvern_poison"), "...and poisons the next target it damages")
	# Throw Potion: the ally drinks it
	refill(pc)
	ally.hp = int(ally.max_hp) - 20
	var n0: int = int(t.characters[int(pc.id)].items.get("healing-potion", 0))
	await t._execute_ability(pc, card("throw-potion"), [ally], 0)
	ok(int(ally.hp) == int(ally.max_hp) - 5, "Throw Potion: the ally is healed")
	ok(int(t.characters[int(pc.id)].items.get("healing-potion", 0)) == n0 - 1, "...from the thrower's potions")
	# Chair Grab
	refill(pc)
	await t._execute_ability(pc, card("chair_grab"), [pc], 0)
	var w: Dictionary = t._weapon_of(pc)
	ok(w.get("improvised", false), "Chair Grab: an improvised weapon in hand")
	var r: Dictionary = c.roll_attack(pc, "light", w)
	ok(str(r.expr) == "2d4", "improvised Light damage is 2d4")
	# Shooting Form needs a melee weapon (the chair is one)
	refill(pc)
	await t._execute_ability(pc, card("shooting-form"), [pc], 0)
	ok(t._weapon_of(pc).get("ranged", false) and t._weapon_of(pc).get("wand_form", false), "Shooting Form: the weapon fires like a wand")
	# talisman
	refill(pc)
	var tal: Dictionary = card("magic-missile")
	tal.talisman = 0
	foe.hp = int(foe.max_hp)
	await t._execute_ability(pc, tal, [foe], 1)
	ok((t.characters[int(pc.id)].talismans as Array).is_empty(), "a talisman is used up when cast")
	print("ITEMS OK" if fails == 0 else "ITEMS FAILED %d" % fails)
	quit()
