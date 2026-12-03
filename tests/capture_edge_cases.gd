extends SceneTree
## The edge-case characters (28; run with only=<id> for one - all 28 take longer than gquiet allows) (tests/edge_cases/*.json, made by make_edge_cases.gd) on the real
## table: derived numbers, movement, every owned ability the app resolves (with the reason when it
## refuses one), then a few AI-played rounds. Script errors show with the character's id.
##   godot --headless --path . --script res://tests/capture_edge_cases.gd

var t: Node3D


func frames(n: int) -> void:
	for i in n:
		await process_frame


func _initialize() -> void:
	root.size = Vector2i(1280, 720)
	_run.call_deferred()


func _run() -> void:
	var dir := "res://tests/edge_cases/"
	var files := Array(DirAccess.get_files_at(dir)).filter(func(f): return f.ends_with(".json"))
	files.sort()
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			only = a.trim_prefix("only=")
	for f in files:
		if only != "" and f.get_basename() != only:
			continue
		await _one(ProjectSettings.globalize_path(dir + f), f.get_basename())
	print("edge cases done")
	quit()


func _reset(toks: Array, pc: Dictionary) -> void:
	for tok in toks:
		tok.hp = int(tok.max_hp)
		for k in ["dead", "downed", "prone", "acting_out", "free_move", "flying", "grappled_by", "grappling"]:
			tok.erase(k)
		tok.conditions = {}
		tok.effects = []
	t.state.combat.erase("interrupt")
	t.state.combat.erase("act_queue")
	pc.ap = 12
	pc.rp = 6
	pc.mana = 40
	t.state.combat.turn = (t.state.combat.order as Array).find(int(pc.id))


func _one(path: String, id: String) -> void:
	t = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(3)
	var pc: Dictionary = t.add_character_file(path)
	var ally: Dictionary = t.add_monster("acolyte", "party")
	var foe: Dictionary = t.add_monster("acolyte")
	var foe2: Dictionary = t.add_monster("acolyte")
	var toks := [pc, ally, foe, foe2]
	var cells := [[8, 7], [7, 9], [11, 7], [13, 8]]
	for i in 4:
		toks[i].cell = cells[i]
	t._rebuild_tokens()
	t.auto_party = true
	t.auto_enemies = true
	t.start_combat([], int(pc.id))
	t.begin_round()
	await frames(2)
	var c: Combat = t.cmb()
	var ch: Character = t.characters.get(int(pc.id))
	var p := c.profile(pc)
	print("EDGE %s | size %s | speed %d | hp %d | ap %d rp %d | mana %d | burden %d | mounted %s | flags %s" % [id, ch.size,
		c.speed_of(pc), int(pc.max_hp), int(p.max_ap), int(p.max_rp), int(p.max_mana), ch.burden_limit, c.counts_mounted(pc), p.flags])
	print("  weapons %s | masteries %s | steps %s" % [(p.weapons as Array).map(func(w): return w.name), c.masteries(pc), ch.class_steps])
	var rb: Dictionary = t.reach_budget(pc, "move")
	var rch: Dictionary = t.state.reach_for(pc, int(rb.budget))
	print("  move: budget %d ft (%s), %d cells reachable" % [int(rb.budget), str(rb.mode), rch.size()])
	var table := Abilities.effects_table()
	var used := 0
	var refused := []
	for cd in t.abl().list_for(pc):
		var sp = table.get(str(cd.id), {})
		if not (sp is Dictionary) or sp.has("reaction") or sp.has("trick") or not t.abl().automated(cd):
			continue
		_reset(toks, pc)
		for i in 4:
			toks[i].cell = cells[i]
		var chk: Dictionary = t.abl().check(pc, cd, {})
		if not bool(chk.get("ok", false)):
			refused.append("%s (%s)" % [cd.get("name", cd.id), chk.get("why", "")])
			continue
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
		print("  ABILITY %s %s" % [id, cd.id])
		await t._execute_ability(pc, cd, targets, 1)
		await frames(1)
		if t.target_mode != "":
			t._cancel_target()
		t.busy = false
		t._close_modal()
		used += 1
	print("  abilities used %d; refused: %s" % [used, refused])
	# a short AI fight: everyone acts for up to 3 rounds
	_reset(toks, pc)
	for i in 4:
		toks[i].cell = cells[i]
	t.state.zones.clear()
	t.state.combat.turn = 0
	var turns := 0
	while turns < 12 and t.in_combat():
		var cur: Dictionary = t.state.token(int(c.current_id()))
		if cur.is_empty():
			break
		var opts: Array = t.ai_gm.enemy_options(cur)
		var pi := ScriptedGm.enemy_pick(opts, t, cur)
		if str(cur.id) == str(pc.id):
			print("  AI %s turn: %s" % [id, opts[pi].label])
		await t.ai_gm.do_enemy(cur, opts[pi])
		await frames(1)
		if t.target_mode != "":
			t._cancel_target()
		t.busy = false
		t._close_modal()
		turns += 1
	print("  fight: %d turns, %s hp %d/%d" % [turns, pc.name, int(pc.hp), int(pc.max_hp)])
	t.queue_free()
	await frames(2)
