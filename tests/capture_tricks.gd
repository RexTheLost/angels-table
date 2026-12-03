extends SceneTree
## Dice tricks on the real table: an automatic (enemy-side) character with Draw Luck turns an attack
## on them into a 1, rerolls a failed save with Empty Body, and Foretell is stored.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_tricks.gd

var t: Node3D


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
	var ch = t.characters[int(pc.id)]
	for id in ["channel-eidolon--draw-luck", "empty-body"]:
		ch.abilities.append(str(t.rd.find("abilities", "trueAbilityId", id).get("indexId", "")))
	pc.side = "enemy"
	var foe: Dictionary = t.add_monster("acolyte", "party")
	pc.cell = [8, 7]
	foe.cell = [9, 7]
	t._rebuild_tokens()
	t.auto_party = true
	t.auto_enemies = true
	t.start_combat([], int(foe.id))
	t.begin_round()
	await frames(2)
	pc.mana = 20
	pc.rp = 6
	# an attack on her that would hit: Draw Luck makes it a 1
	var hit_found := false
	for i in 30:
		var roll: Dictionary = t.cmb().roll_attack(foe, "light", {"two_handed": false})
		roll.d20 = 19
		roll.accuracy = 19 + int(roll.acc_bonus) + 20
		var tr: Dictionary = await t._attack_tricks(foe, pc, roll, "none")
		if int(roll.d20) == 1:
			hit_found = true
			break
	print("DRAW LUCK to 1: ", hit_found)
	# a save she fails: Empty Body rerolls it (2 mana)
	var before := int(pc.mana)
	var s: Dictionary = await t._save_with_tricks(foe, pc, 99)
	print("EMPTY BODY used: ", int(pc.mana) == before - 2, " success=", s.success)
	# Foretell
	t.abl().apply_effects(foe, foe, [{"foretell": true}], {})
	print("FORETELL stored: ", foe.has("foretell"))
	var ok: bool = hit_found and int(pc.mana) == before - 2 and foe.has("foretell")
	print("TRICKS OK" if ok else "TRICKS FAILED")
	quit()
