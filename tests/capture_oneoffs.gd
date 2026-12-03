extends SceneTree
## The one-off combat abilities on the real table: a Bunshin body double shares HP and AP, a trap
## springs on an enemy coming close, Corpse Domination raises the fallen, Mage Armor, Just a Hug
## (the hugger Blocks for the target), Iai (sheathed -> strike -> Resheathe), Fluttering Blade.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_oneoffs.gd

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
	var foe: Dictionary = t.add_monster("acolyte")
	var foe2: Dictionary = t.add_monster("acolyte")
	pc.cell = [5, 5]
	foe.cell = [14, 5]
	foe2.cell = [6, 6]
	t._rebuild_tokens()
	t.auto_party = true
	t.auto_enemies = true
	t.start_combat([], int(pc.id))
	t.begin_round()
	await frames(2)
	var c = t.cmb()
	t.state.combat.turn = (t.state.combat.order as Array).find(int(pc.id))
	refill(pc)
	# Bunshin
	await t._odd_ability(pc, card("bunshin-tai-no-jutsu"), "bunshin", [pc], 0, {})
	var cl: Dictionary = t.state.tokens.filter(func(o): return o.has("clone_of"))[0]
	var hp0 := int(pc.hp)
	c.apply_damage(cl, 5)
	ok(int(pc.hp) == hp0 - 5 and int(cl.hp) == int(pc.hp), "Bunshin: damage to the double comes off the shared HP")
	ok(c.is_current(cl), "the double acts on its maker's turn")
	var ap0 := int(pc.ap)
	c.spend_ap(cl, 2)
	ok(int(pc.ap) == ap0 - 2, "...spending the shared AP")
	# trap
	await t._odd_ability(pc, card("place-trap"), "traps", [pc], 0, {})
	ok((pc.get("traps", []) as Array).size() == 1, "Place Trap: a trap is ready")
	var fh := int(foe.hp)
	var path: Array[Vector2i] = [Vector2i(13, 5), Vector2i(12, 5), Vector2i(11, 5), Vector2i(10, 5), Vector2i(9, 5)]
	var rch := {}
	for p in path:
		rch[p] = {"cost": (14 - p.x) * 5, "from": p + Vector2i(1, 0)}
	t.state.combat.turn = (t.state.combat.order as Array).find(int(foe.id))
	foe.ap = 4
	await t._move_token(foe, path, rch, "move", false)
	ok((pc.get("traps", []) as Array).is_empty() and int(foe.hp) < fh, "an enemy coming within 20 ft springs the trap")
	t.state.combat.turn = (t.state.combat.order as Array).find(int(pc.id))
	# Corpse Domination
	foe2.hp = 0
	foe2.dead = true
	refill(pc)
	ok(t.abl().valid_target(pc, foe2, card("corpse-domination"), t._weapon_of(pc)).ok, "Corpse Domination targets the fallen")
	await t._execute_ability(pc, card("corpse-domination"), [foe2], 0)
	ok(not foe2.get("dead", false) and str(foe2.side) == str(pc.side) and int(foe2.hp) == int(foe2.max_hp) / 2, "...it rises on your side at half HP")
	# Mage Armor
	var g0: int = c.guard_of(pc)
	t.auto_party = true
	await t._odd_ability(pc, card("mage-armor"), "mage_armor", [pc], 0, {})
	var ch = t.characters[int(pc.id)]
	ok(int(ch.armor_guard) > 0 or c.guard_of(pc) == g0 + 1, "Mage Armor (light): +1 Guard (unless armour is worn)")
	# Iai
	ok(c.has_cond(pc, "sheathed") or not t.abl().list_for(pc).any(func(cd): return str(cd.id) == "iai-strike"), "Iai fighters start sheathed")
	await t._odd_ability(pc, card("resheathe"), "resheathe", [pc], 0, {})
	ok(c.has_cond(pc, "sheathed") and c.has_cond(pc, "iai_pierce"), "Resheathe: sheathed again, next strike Full Pierce")
	# Fluttering Blade
	await t._odd_ability(pc, card("fluttering-blade"), "blade", [pc], 0, {})
	var bl: Array = t.state.tokens.filter(func(o): return str(o.name) == "Fluttering Blade")
	ok(not bl.is_empty() and c.evasion_of(bl[0]) == 7 + int(c.profile(pc).agility), "Fluttering Blade: a blade token with Evasion 7 + Agility")
	print("ONEOFFS OK" if fails == 0 else "ONEOFFS FAILED %d" % fails)
	quit()
