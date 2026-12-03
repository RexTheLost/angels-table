extends SceneTree
## Quick Play: the setup screen (party of a pregen + a random hero), the run it builds (scenes,
## maps, start squares, planned fights), the table opening with the party and the AI GM's intro,
## its "fight" (planned enemies appear and combat starts), the move to the next scene and
## "finish" (the run-complete box) - with a scripted model so every step is exact.
## Also: a wipe with GM's mercy keeps the run going.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_quickplay.gd

var out_dir := "D:/AI/scratch/tmp/at_quickplay"
var fails := 0


func ok(cond: bool, label: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + label)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame


func until(cond: Callable, secs := 10.0) -> bool:
	var t0 := Time.get_ticks_msec()
	while not cond.call():
		if Time.get_ticks_msec() - t0 > secs * 1000:
			return false
		await process_frame
	return true


func shot(name: String) -> void:
	await frames(5)
	root.get_texture().get_image().save_png("%s/%s.png" % [out_dir, name])


func rm_dir(d: String) -> void:
	if not DirAccess.dir_exists_absolute(d):
		return
	for sub in DirAccess.get_directories_at(d):
		rm_dir(d.path_join(sub))
	for f in DirAccess.get_files_at(d):
		DirAccess.remove_absolute(d.path_join(f))
	DirAccess.remove_absolute(d)


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	_run.call_deferred()


func _run() -> void:
	var session: Node = root.get_node("Session")
	var test_root := ProjectSettings.globalize_path("res://saves/test-campaigns-quick")
	rm_dir(test_root)
	var keep_ai = session.settings.get("quick_ai")
	var keep_q = session.settings.get("quick")
	session.settings.quick_ai = {"provider": "script", "url": "", "model": "script", "split": "model", "enemy_ai": "model"}

	# ---- the run plan on its own
	var rd := RulesData.open()
	var pc := AutoBuilder.sheet(Pregens.make(rd, 0))
	var plan := QuickRun.plan(rd, [pc, pc, pc], {"difficulty": "normal", "focus": "mix", "wipe": "mercy", "tone": "heroic"}, 5)
	ok(plan.scenes.size() >= 3, "a run has %d scenes" % plan.scenes.size())
	var fights: Array = plan.scenes.filter(func(s): return not (s.enemies as Array).is_empty())
	ok(fights.size() >= 2, "mix: %d scenes with a planned fight" % fights.size())
	ok(str(plan.scenes[-1].purpose) == "boss", "the last scene is the final fight")
	var foes := []
	for e in plan.scenes[-1].enemies:
		foes.append({"rank": e.rank, "count": e.count})
	var rate := Encounter.rate([{"sc": 1100}, {"sc": 1100}, {"sc": 1100}], foes)
	ok(rate.ratio >= 0.9 and rate.ratio <= 2.0, "the final fight weighs %.2f x the party (%s)" % [rate.ratio, rate.label])
	var fplan := QuickRun.plan(rd, [pc], {"focus": "fights", "difficulty": "easy"}, 5)
	ok(fplan.scenes.filter(func(s): return str(s.purpose) in ["fight", "boss"]).size() >= fplan.scenes.size() - 1, "mostly fights: every scene but the first has a fight")
	var heavy := QuickRun.plan(rd, [pc, pc], {"difficulty": "deadly"}, 9)
	var easy := QuickRun.plan(rd, [pc, pc], {"difficulty": "easy"}, 9)
	var wsum := func(p: Dictionary) -> float:
		var w := 0.0
		for s in p.scenes:
			for e in s.enemies:
				w += float(Encounter.WEIGHT[e.rank]) * int(e.count)
		return w
	ok(wsum.call(heavy) > wsum.call(easy) * 1.8, "deadly runs field more enemies than easy (%.1f vs %.1f)" % [wsum.call(heavy), wsum.call(easy)])

	# ---- the setup screen
	var qp: Control = load("res://ui/quick/quick_play.tscn").instantiate()
	root.add_child(qp)
	await frames(4)
	qp.add_pregen(0)
	qp.add_random("mage", "fae", 77)
	await frames(2)
	ok(qp.party.size() == 2, "party of two at the setup screen")
	ok(qp.party.all(func(p): return bool(p.sheet.get("complete", false))), "both heroes are complete characters")
	var sc_new := int(qp.party[0].sheet.spirit_core)
	qp.opts.level = "veteran"
	qp._rebuild_party()
	ok(int(qp.party[0].sheet.spirit_core) > sc_new, "Veteran power level rebuilds the pregen stronger (SC %d -> %d)" % [sc_new, int(qp.party[0].sheet.spirit_core)])
	qp.opts.level = "new"
	qp._rebuild_party()
	await shot("setup")
	qp._pregen_picker()
	await shot("pregens")

	# ---- start: the AI GM's answers, in order
	LlmClient.queued = [
		'{"narration": "Rain drums on the roofs of the village. An old woman grabs your sleeve: her grandson was taken in the night.", "actions": [{"type": "note", "text": "Grandson Tam was taken"}]}',
		'{"narration": "You follow the tracks into the woods. Shapes move between the trees!", "actions": [{"type": "fight"}]}',
		'{"narration": "The last foe falls. The trail goes on.", "actions": []}',
		'{"narration": "Tam is safe. The village cheers.", "actions": [{"type": "award", "exp": 200}, {"type": "finish"}]}',
	]
	qp.opts.length = "oneshot"
	var c: Campaign = qp.start(false, test_root)
	ok(c != null, "Play here builds the run")
	qp.queue_free()                  # (added by hand here, so the scene change doesn't free it)
	await frames(6)
	var find_table := func() -> Node3D:
		for n in root.get_children():
			if n is Node3D and n.has_method("quick_done"):
				return n
		return null
	await until(func(): return find_table.call() != null)
	var t: Node3D = find_table.call()
	ok(t != null, "the table opens")
	if t == null:
		print(root.get_children().map(func(n): return "%s %s" % [n.name, n.get_class()]))
	if t == null:
		quit()
		return
	await until(func(): return not t.ai_gm.thinking and t.state.tokens.size() >= 2, 10)
	await frames(10)
	var pcs: Array = t.state.tokens.filter(func(x): return str(x.get("kind", "")) == "pc")
	ok(pcs.size() == 2, "the party is on the table (%d)" % pcs.size())
	var starts: Array = t.state.map.starts.party
	ok(pcs.all(func(x): return starts.has([int(x.cell[0]), int(x.cell[1])])), "the party stands on the start squares")
	ok(c.scenes.size() == c.settings.quick.scenes.size(), "one campaign scene per planned scene")
	ok(t.ai_gm.enabled() and str(t.ai_gm.cfg().mode) == "full", "the AI GM runs it in Full GM mode")
	ok(c.notes.size() >= 1, "the AI's intro round ran (its note was kept)")
	await shot("table_intro")
	t.ai_gm.cfg().enemies = false      # enemy turns would ask the scripted model too
	# move to the first fight scene and let the AI start it
	var q: Dictionary = c.settings.quick
	var fs: Dictionary = {}
	for s in q.scenes:
		if not (s.enemies as Array).is_empty():
			fs = s
			break
	t.camp_ui.switch_scene(str(fs.id))
	await frames(4)
	ok(str(c.scene(c.current_scene).name) == str(fs.name), "moved to the fight scene %s" % fs.name)
	t.ai_gm.run_round()
	await until(func(): return t.in_combat(), 10)
	var want := 0
	for e in fs.enemies:
		want += int(e.count)
	var foes_here: Array = t.state.tokens.filter(func(x): return str(x.get("side", "")) == "enemy")
	ok(t.in_combat(), "\"fight\" starts the fight")
	ok(foes_here.size() == want, "the planned enemies are placed (%d of %d)" % [foes_here.size(), want])
	var estarts: Array = t.state.map.starts.enemy
	ok(foes_here.filter(func(x): return estarts.has([int(x.cell[0]), int(x.cell[1])])).size() >= mini(want, estarts.size()), "enemies stand on the enemy start squares")
	ok(bool(fs.fought), "the scene's fight is marked done")
	ok(AiGm.check_action({"type": "fight"}, t, c) != "", "a second fight in the same scene is refused")
	await shot("fight")
	# the whole party falls: GM's mercy
	for x in t.state.tokens:
		if str(x.get("kind", "")) == "pc":
			x.hp = 0
	await until(func(): return not t.in_combat(), 10)
	ok(not t.in_combat(), "a wipe ends the fight")
	var alive: Array = t.state.tokens.filter(func(x): return str(x.get("kind", "")) == "pc" and int(x.hp) >= 1)
	ok(alive.size() == 2, "GM's mercy: the party is back on its feet")
	ok(not bool(q.get("done", false)), "mercy: the run goes on")
	await until(func(): return not t.ai_gm.thinking, 10)
	# the ending
	t.ai_gm.run_round()
	await until(func(): return bool(q.get("done", false)), 10)
	await frames(4)
	ok(bool(q.get("done", false)), "\"finish\" ends the run")
	ok(t.modal != null and t.modal.find_child("QuickDone", true, false) != null, "the run-complete box shows")
	await shot("done")
	session.settings.quick_ai = keep_ai if keep_ai != null else {}
	if keep_q != null:
		session.settings.quick = keep_q
	else:
		session.settings.erase("quick")
	session.save_settings()
	t.queue_free()
	session.campaign = null
	await frames(2)
	rm_dir(test_root)
	print("quickplay capture: %d failed" % fails)
	quit()
