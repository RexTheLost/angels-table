extends SceneTree
## Edge cases round 5 (2026-12-03) on the real table: Caller at the 2-summon limit, Caller
## mortally wounded (their wall and fog vanish at the start of their turn, the summons stay), and
## the First Aid button in the Encounter Conclusion. Run on the hidden desktop:
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_round5.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_round5"
var fails := 0


func ok(cond: bool, label: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + label)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame


func shot(name: String) -> void:
	await frames(6)
	root.get_texture().get_image().save_png("%s/%s.png" % [out_dir, name])


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	_run.call_deferred()


func buttons_with(t: Node3D, prefix: String) -> Array:
	return t.combat_box.find_children("*", "Button", true, false).filter(func(b): return str((b as Button).text).begins_with(prefix) and not (b as Button).is_queued_for_deletion())


func _run() -> void:
	var t: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(3)
	var s: TableState = t.state
	var caller: Dictionary = t.add_character_file(ProjectSettings.globalize_path("res://tests/edge_cases/caller.json"))
	caller.cell = [4, 4]
	var shade: Dictionary = t.add_character_file(ProjectSettings.globalize_path("res://tests/edge_cases/shade.json"))
	shade.cell = [3, 6]
	var foe: Dictionary = t.add_monster("acolyte")
	foe.cell = [9, 4]
	for i in 2:
		var w: Dictionary = t.add_monster("wolf", "party")
		w.cell = [5 + i, 5]
		w.summoned_by = int(caller.id)
		w.summon_kw = true
	# Caller's wall (ability terrain) and fog zone
	for y in range(2, 7):
		s.map.set_terrain(Vector2i(7, y), BattleMap.T.WALL)
	s.placed.append({"name": "Earth Wall", "owner": int(caller.id), "cells": [[7, 2, 0], [7, 3, 0], [7, 4, 0], [7, 5, 0], [7, 6, 0]]})
	s.zones.append({"id": 1, "name": "Caller's Fog", "owner": int(caller.id), "cells": [[2, 2], [3, 2], [2, 3], [3, 3]], "kw": ["Spell"], "radius": 5})
	t._rebuild_map()
	t._rebuild_tokens()
	await frames(3)
	# ruling 63 on the table: Briar's Scarecrow's Gaze ("every enemy within range") catches a hidden
	# lurker; the GM's log names it, the players' copy says "someone unseen"
	var briar: Dictionary = t.add_character_file(ProjectSettings.globalize_path("res://tests/edge_cases/briar.json"))
	briar.cell = [12, 8]
	var lurker: Dictionary = t.add_monster("acolyte")
	lurker.cell = [14, 8]
	lurker.name = "Lurker"
	t.cmb().add_condition(lurker, "hiding")
	t._rebuild_tokens()
	await frames(2)
	var gaze: Dictionary = t.abl().card(t.rd.find("abilities", "trueAbilityId", "scarecrow-s-gaze"))
	var tg: Array = t.abl().area_targets(briar, gaze, {})
	ok(tg.has(lurker), "Scarecrow's Gaze reaches the hidden lurker")
	t.auto_party = true
	t.auto_enemies = true
	var n0 := s.roll_log.size()
	await t._execute_ability(briar, gaze, tg, 0)
	await frames(3)
	var gm_txt := ""
	var pl_txt := ""
	for i in range(n0, s.roll_log.size()):
		gm_txt += str(s.roll_log[i].text) + "
"
		pl_txt += str(TableState.player_line(s.roll_log[i]).text) + "
"
	ok(gm_txt.contains("Lurker"), "the GM's log names the lurker")
	ok(not pl_txt.contains("Lurker") and pl_txt.contains("someone unseen"), "the players read 'someone unseen' (%s)" % pl_txt.strip_edges().replace("
", " | "))
	s.remove_token(int(briar.id))
	s.remove_token(int(lurker.id))
	t._rebuild_tokens()
	await frames(2)
	t.start_combat([], int(caller.id))
	await frames(3)
	t.begin_round()
	await frames(3)
	var c: Combat = t.cmb()
	var call: Dictionary = t.abl().card(t.rd.find("abilities", "trueAbilityId", "summon-lesser-eidolon"))
	var ck: Dictionary = t.abl().check(caller, call)
	ok(not ck.ok and str(ck.why).contains("2 summons"), "Caller at the limit: a third summon is refused (%s)" % ck.why)
	t._select(int(caller.id))
	await shot("1_two_summons")
	# mortally wounded: at the start of their next turn the wall and the fog vanish
	for l in c.apply_damage(caller, 999):
		t._log(l)
	t._after_combat_change()
	ok(bool(caller.get("mortal", false)), "Caller is mortally wounded")
	t._end_turn()
	await frames(2)
	var guard := 0
	while c.current_id() != int(caller.id) and guard < 12:
		t._end_turn()
		await frames(2)
		guard += 1
	ok(s.placed.is_empty() and s.map.terrain(Vector2i(7, 4)) == BattleMap.T.FLOOR, "the Earth Wall vanished from the map")
	ok(s.zones.is_empty(), "the fog vanished")
	ok(s.tokens.filter(func(o): return int(o.get("summoned_by", -1)) == int(caller.id) and c.alive(o)).size() == 2, "the summons stay")
	t._select(int(caller.id))
	await shot("2_mortal_effects_gone")
	# Encounter Conclusion: Shade was downed twice; Light's Care gave First Aid
	shade.downed_count = 2
	c.add_condition(shade, "first_aid", 0, {}, int(shade.id))
	for l in c.begin_conclusion():
		t._log(l)
	t._after_combat_change()
	await frames(3)
	var fa := buttons_with(t, "First Aid")
	ok(fa.size() >= 1, "the First Aid button is in the conclusion panel")
	await shot("3_first_aid_button")
	if fa.size() >= 1:
		(fa[0] as Button).pressed.emit()
		await frames(3)
	ok(c.downed_injuries(shade) == 1, "First Aid prevented one of Shade's two injuries")
	print("round5 capture: %d failed" % fails)
	quit()
