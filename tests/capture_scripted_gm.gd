extends SceneTree
## Scripted GM (no model): a whole Quick Play one-shot played through - the hook and its check,
## the obstacle checks, each planned fight (resolved here by dropping the enemies), the aftermath
## awards, and the run-complete box. Also the setup screen's "No model set up" dialog.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_scripted_gm.gd

var out_dir := "D:/AI/scratch/tmp/at_scripted_gm"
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
	var test_root := ProjectSettings.globalize_path("res://saves/test-campaigns-scripted")
	rm_dir(test_root)
	var keep_ai = session.settings.get("quick_ai")
	var keep_q = session.settings.get("quick")
	session.settings.quick_ai = {"provider": "ollama", "url": LlmClient.default_url("ollama"), "model": ""}

	# ---- setup: no model -> the dialog offers the scripted GM
	var qp: Control = load("res://ui/quick/quick_play.tscn").instantiate()
	root.add_child(qp)
	await frames(4)
	qp.opts.focus = "mix"
	qp.opts.length = "oneshot"
	qp.opts.difficulty = "easy"
	qp.add_pregen(0)
	qp.add_pregen(11)
	var none = qp.start(false, test_root)
	await frames(3)
	ok(none == null, "no model: the run doesn't start yet")
	var dlg: Node = qp.find_child("NoModel", true, false)
	ok(dlg != null, "no model: \"No model set up\" asks what to do")
	await shot("no_model")
	if dlg:
		dlg.queue_free()
	qp.use_scripted()
	await frames(2)
	ok(str(qp.ai_cfg().provider) == "scripted", "Play with the scripted GM picks it")
	ok(qp.find_child("ScriptedNote", true, false) != null, "the scripted GM is explained, no model rows")
	await shot("setup_scripted")
	var c: Campaign = qp.start(false, test_root)
	ok(c != null, "the run starts with the scripted GM")
	qp.queue_free()
	var find_table := func() -> Node3D:
		for n in root.get_children():
			if n is Node3D and n.has_method("quick_done"):
				return n
		return null
	await until(func(): return find_table.call() != null)
	var t: Node3D = find_table.call()
	ok(t != null, "the table opens")
	if t == null:
		quit()
		return
	var ai: AiDirector = t.ai_gm
	ok(ai.scripted() and ai.enabled(), "the run's GM is the scripted one")
	var q: Dictionary = c.settings.quick
	await until(func(): return not (ai.ai().pending as Array).is_empty(), 10)
	ok(not (ai.ai().pending as Array).is_empty(), "the hook asks the party for a check")
	await shot("hook")
	# play the run: roll every check, end every fight, until the run is done
	var guard := 0
	var fights_seen := 0
	var scenes_seen := {}
	while not bool(q.get("done", false)) and guard < 40:
		guard += 1
		scenes_seen[str(c.current_scene)] = true
		if t.modal != null and t.modal.find_child("QuickDone", true, false) == null:
			t._close_modal()
		var pend: Array = (ai.ai().pending as Array).duplicate()
		if not pend.is_empty():
			for p in pend:
				await ai.roll_pending(str(p.id))
				await frames(2)
			await until(func(): return not ai.thinking, 10)
			continue
		if t.in_combat():
			fights_seen += 1
			if fights_seen == 1:
				await shot("fight")
				var foe: Dictionary = {}
				for x in t.state.tokens:
					if str(x.get("side", "")) == "enemy":
						foe = x
				var opts: Array = ai.enemy_options(foe)
				var pick: Dictionary = opts[ScriptedGm.enemy_pick(opts, t, foe)]
				ok(str(pick.get("kind", "")) != "" or pick.has("ability"), "an enemy without a model attacks or closes in (%s)" % str(pick.label))
			for x in t.state.tokens:
				if str(x.get("side", "")) == "enemy":
					x.hp = 0
			t._after_combat_change()
			await frames(3)
			# full GM wraps up the conclusion after 30 s; do it now
			if t.in_combat():
				t.finish_encounter()
				ai._conclusion_at = 0
				ai.run_round("The fight is over. Describe the aftermath.")
			await until(func(): return not ai.thinking and not t.in_combat(), 15)
			continue
		await frames(10)
		if not ai.thinking and (ai.ai().pending as Array).is_empty() and not t.in_combat() and not bool(q.get("done", false)):
			ai.run_round()        # nothing pending (e.g. after a wipe): ask for the next beat
			await until(func(): return not ai.thinking, 10)
	ok(bool(q.get("done", false)), "the whole run plays through (%d steps)" % guard)
	ok(scenes_seen.size() == q.scenes.size(), "every scene was visited (%d of %d)" % [scenes_seen.size(), q.scenes.size()])
	var planned: int = q.scenes.filter(func(s): return not (s.enemies as Array).is_empty()).size()
	ok(fights_seen >= planned, "every planned fight happened (%d of %d)" % [fights_seen, planned])
	ok(c.log.filter(func(l): return str(l.kind) == "award").size() >= planned, "awards after the fights and the ending")
	await frames(4)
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
	print("scripted_gm capture: %d failed" % fails)
	quit()
