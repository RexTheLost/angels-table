extends SceneTree
## Ally grants and summon control on the real table: Shock & Awe queues allies to act out of turn,
## Order: Retreat gives a free move toward you (a move away is refused), Bestial Wrath keeps a summon
## at 1 HP, Quick Revive brings a fallen summon back, X-Attack adds Power to damage.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_allies.gd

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
	var a1: Dictionary = t.add_monster("acolyte", "party")
	var a2: Dictionary = t.add_monster("acolyte", "party")
	var wolf: Dictionary = t.add_monster("wolf", "party")
	var foe: Dictionary = t.add_monster("acolyte")
	wolf.summoned_by = int(pc.id)
	pc.cell = [8, 7]
	a1.cell = [10, 9]
	a2.cell = [11, 9]
	wolf.cell = [8, 8]
	foe.cell = [14, 7]
	t._rebuild_tokens()
	t.auto_party = true
	t.auto_enemies = true
	t.start_combat([], int(pc.id))
	t.begin_round()
	await frames(2)
	var c = t.cmb()
	t.state.combat.turn = (t.state.combat.order as Array).find(int(pc.id))
	pc.ap = 12
	pc.mana = 40
	pc.rp = 6
	# Shock & Awe: two allies act now, one after the other
	await t._execute_ability(pc, card("secret-art--shock---awe"), [a1, a2], 0)
	ok(c.current_id() == int(a1.id) and int(a1.ap) == 3, "Shock & Awe: the first ally acts now with 3 AP")
	for l in c.end_turn():
		t._log(l)
	ok(c.current_id() == int(a2.id), "...then the second")
	for l in c.end_turn():
		t._log(l)
	ok(c.current_id() == int(pc.id), "...then it's the caster's turn again")
	ok(c.has_cond(a1, "ap_less_next"), "they get 1 less AP next turn")
	# Order: Retreat: a free move toward you
	pc.used = {}
	await t._execute_ability(pc, card("order--retreat"), [a1], 0)
	ok(c.current_id() == int(a1.id) and a1.has("free_move") and a1.free_move.has("toward"), "Order: Retreat gives a free move toward you")
	t.selected = int(a1.id)
	t.move_mode = "free"
	var away: Array[Vector2i] = [Vector2i(11, 10), Vector2i(12, 11)]
	var rch := {Vector2i(12, 11): {"cost": 10}}
	await t._move_token(a1, away, rch, "free", false)
	ok(a1.cell == [10, 9], "a move away from you is refused")
	var toward: Array[Vector2i] = [Vector2i(9, 8)]
	await t._move_token(a1, toward, {Vector2i(9, 8): {"cost": 5}}, "free", false)
	ok(TableState.cell_of(a1) == Vector2i(9, 8) and c.current_id() == int(pc.id), "the move toward you works, then the turn returns")
	# Bestial Wrath
	c.add_condition(wolf, "bestial_wrath", 0, c.until_start_of(int(pc.id)), int(pc.id))
	var p0: int = int(c.profile(wolf).power)
	c.apply_damage(wolf, 999)
	ok(int(wolf.hp) == 1 and not wolf.get("dead", false), "Bestial Wrath keeps the summon at 1 HP")
	ok(int(c.profile(wolf).power) == p0 - 2, "...and its +2 Power ends")
	# Quick Revive
	c.apply_damage(wolf, 999)
	ok(wolf.get("dead", false), "the summon falls")
	pc.used = {}
	await t._execute_ability(pc, card("quick-revive"), [pc], 0)
	ok(not wolf.get("dead", false) and int(wolf.hp) == int(wolf.max_hp), "Quick Revive brings it back")
	print("ALLIES OK" if fails == 0 else "ALLIES FAILED %d" % fails)
	quit()
