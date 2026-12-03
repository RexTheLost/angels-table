extends SceneTree
## Senses, scenes and downtime on the real table: in the dark an enemy can't be targeted (darkvision
## can), Hearthlight lights it up, doors open with Interact, deep water is slow (not for swimmers),
## Psychometry and the Blackbird lift fog, an Alarm Ward rings, a rest heals and feeds, the vendor sells.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_senses.gd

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
	return Abilities.card(t.rd.find("abilities", "trueAbilityId", id))


func _run() -> void:
	t = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(3)
	var pc: Dictionary = t.add_character_file(ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json"))
	pc.erase("character")
	var foe: Dictionary = t.add_monster("acolyte")
	pc.cell = [3, 3]
	foe.cell = [10, 3]
	t._rebuild_tokens()
	var c = t.cmb()
	var w: Dictionary = t._weapon_of(pc)
	# the dark
	t.state.light = "dark"
	ok(not c.can_see(pc, foe) and not c.attack_check(pc, foe, "light", w).ok or c.has_flag(pc, "darkvision"), "dark: an unlit enemy can't be seen or attacked")
	ok(t.state.hidden_from_players(foe), "...and players don't see its token")
	c.add_condition(pc, "darkvision")
	ok(c.can_see(pc, foe), "darkvision (35 ft): seen")
	c.remove_condition(pc, "darkvision")
	await t._sense_ability(foe, card("hearthlight"), "glow", [foe])
	ok(c.can_see(pc, foe) and not t.state.hidden_from_players(foe), "Hearthlight: a glowing creature is seen")
	t.state.light = "bright"
	# doors
	t.state.map.set_terrain(Vector2i(4, 3), BattleMap.T.DOOR)
	ok(not t.state.map.fits(Vector2i(4, 3), 1), "a closed door blocks the way")
	t.start_combat([], int(pc.id))
	t.begin_round()
	await frames(2)
	t.state.combat.turn = (t.state.combat.order as Array).find(int(pc.id))
	pc.ap = 6

	var r: Dictionary = c.do_action(pc, "interact")
	ok(t.state.map.terrain(Vector2i(4, 3)) == BattleMap.T.DOOR_OPEN, "Interact opens the door next to you")
	# water
	t.state.map.set_terrain(Vector2i(3, 4), BattleMap.T.WATER)
	ok(t.state.map.enter_cost(Vector2i(3, 4), 1) == 10, "deep water costs double")
	ok(t.state.map.enter_cost(Vector2i(3, 4), 1, [BattleMap.T.WATER]) == 5, "...swimmers move at full speed")
	# fog: Blackbird
	for y in t.state.map.height:
		for x in t.state.map.width:
			t.state.set_fog(Vector2i(x, y), true)
	await t._sense_ability(pc, card("blackbird"), "blackbird", [pc])
	ok(not t.state.fogged(Vector2i(3, 3)), "the Blackbird lifts the fog around it")
	t.state.fog.clear()
	# Alarm Ward
	var z: Dictionary = t._zone_from(pc, {"name": "Alarm Ward", "keywords": ["Bounded Field", "Spell"]}, {"trigger": "enter", "who": "enemies", "alarm": true, "effects": []}, [[12, 3], [13, 3]])
	c.add_zone(z)
	foe.cell = [12, 3]
	var lines: Array = c.zone_enter(foe, Vector2i(11, 3))
	ok(lines.any(func(l): return "rings out" in str(l)), "the Alarm Ward rings when an enemy walks in")
	# a rest: HP back, food eaten (or not)
	for l in t.cmb().finish_conclusion():
		pass
	t.state.combat = {}
	pc.hp = int(pc.max_hp) - 20
	t.gm.rest_acc = "camp"
	t.gm.rest_plan[int(pc.id)] = {"action": "none", "target": str(pc.name), "food": "nothing"}
	t.gm._do_rest()
	ok(int(pc.hp) > int(pc.max_hp) - 20, "a rest heals Toughness x 2")
	ok(int(t.sheet_of(pc).get("starvation", 0)) >= 1 or t.cmb().has_flag(pc, "ruminant"), "...no food: a level of starvation")
	# the vendor
	t.adjust_character(pc, 0, 0, 500, {})
	var cl0 := int(t.characters[int(pc.id)].clim)
	t.gm.shop_who = str(pc.name)
	t.gm.shop_n = 1
	t.adjust_character(pc, 0, 0, -Rest.buy_price(150, 1, false, false), {"healing-potion": 1})
	ok(int(t.characters[int(pc.id)].clim) == cl0 - 150 and int(t.characters[int(pc.id)].items.get("healing-potion", 0)) >= 1, "buying a Healing Potion for 150 Clim")
	print("SENSES OK" if fails == 0 else "SENSES FAILED %d" % fails)
	quit()
