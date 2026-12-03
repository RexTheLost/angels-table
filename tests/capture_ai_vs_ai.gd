extends SceneTree
## Watch mode: a whole Quick Play run with the AI on both sides (heroes and enemies), nobody
## touching anything. Saves the game log (game_log.txt) and screenshots along the way.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_ai_vs_ai.gd
## User args (after --): provider=scripted|ollama|builtin|script  model=<name>  mins=<time limit>  seed=<n>
##   split=hybrid|model  enemy_ai=game|model  exe=<llama-server.exe> gguf=<model file> (builtin
##   with local files)  until_scene=<n> (stop once the n-th scene starts; 0 = play to the end)
##   provider=script: canned narration lines stand in for a model (tests Hybrid + streaming)
##   length=oneshot|endless  difficulty=normal|adaptive|...  until_arc=<n> (endless: stop once
##   adventure n has begun, e.g. 2 = after the first downtime)

var out_dir := "D:/AI/scratch/tmp/at_aivsai"
var fails := 0


func ok(cond: bool, label: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + label)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame


func shot(name: String) -> void:
	await frames(3)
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
	rm_dir(out_dir)
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	_run.call_deferred()


func arg(k: String, def: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(k + "="):
			return a.trim_prefix(k + "=")
	return def


func _run() -> void:
	var session: Node = root.get_node("Session")
	var test_root := ProjectSettings.globalize_path("res://saves/test-campaigns-aivsai")
	rm_dir(test_root)
	var keep_ai = session.settings.get("quick_ai")
	var keep_q = session.settings.get("quick")
	var provider := arg("provider", "scripted")
	var cf := {"provider": provider, "url": LlmClient.default_url(provider) if provider not in ["scripted", "script"] else "",
		"model": arg("model", "qwen3-1.7b" if provider == "builtin" else ("script" if provider == "script" else "")), "heroes": true,
		"split": arg("split", "hybrid"), "enemy_ai": arg("enemy_ai", "game")}
	if arg("exe", "") != "":
		BuiltinModel.test_exe = arg("exe", "")
		BuiltinModel.test_model = arg("gguf", "")
	if provider == "script":
		LlmClient.queued.clear()
		for i in 400:
			LlmClient.queued.append("Model line %d: the wind turns cold as the party presses on, and every shadow seems to watch them." % i)
	var until_scene := int(arg("until_scene", "0"))
	var until_arc := int(arg("until_arc", "0"))
	var saw_downtime := false
	var live_seen := 0
	var live_shot := false
	session.settings.quick_ai = cf
	var mins := float(arg("mins", "20"))

	var qp: Control = load("res://ui/quick/quick_play.tscn").instantiate()
	root.add_child(qp)
	await frames(4)
	var seed := int(arg("seed", "4"))
	qp.add_pregen(seed % 24)
	qp.add_pregen((seed + 7) % 24)
	qp.add_random("healer", "", 100 + seed)
	qp.add_random("mage", "", 200 + seed)
	qp.opts.difficulty = arg("difficulty", "normal")
	qp.opts.length = arg("length", "oneshot")
	qp.opts.focus = "mix"
	qp.opts.wipe = "mercy"
	await frames(2)
	var c: Campaign = qp.start(false, test_root)
	ok(c != null, "the run is built")
	qp.queue_free()
	await frames(6)
	var t: Node3D = null
	var t0 := Time.get_ticks_msec()
	while t == null and Time.get_ticks_msec() - t0 < 15000:
		for n in root.get_children():
			if n is Node3D and n.has_method("quick_done"):
				t = n
		await process_frame
	ok(t != null, "the table opens")
	if t == null:
		quit()
		return
	var q: Dictionary = c.settings.quick
	print("RUN: %s (%s), %d scenes, provider %s" % [q.title, q.premise, q.scenes.size(), provider])
	var party: Array = []
	await frames(30)
	for x in t.state.tokens:
		if str(x.get("kind", "")) == "pc":
			party.append("%s (%s)" % [x.name, x.get("max_hp", "?")])
	print("PARTY: " + ", ".join(party))
	await shot("01_start")
	# play until the run ends (or the time limit): nobody presses anything
	var shots := 1
	var last_scene := ""
	var was_combat := false
	var last_round := -1
	var last_status := 0
	var last_note := ""
	var deadline := Time.get_ticks_msec() + int(mins * 60000)
	var scenes_seen: Array = []
	while not bool(q.get("done", false)) and Time.get_ticks_msec() < deadline:
		await frames(10)
		if t.live_label.visible:
			live_seen += 1
			if not live_shot and t.live_label.text.length() > 60:
				live_shot = true
				await shot("live_streaming")
		if bool(q.get("downtime", {}).get("active", false)) and not saw_downtime:
			saw_downtime = true
			print("DOWNTIME: adventure %d done, interlude %s" % [int(q.get("arc", 0)) + 1, c.interlude.get("active", false)])
			await shot("downtime")
		if until_arc > 0 and int(q.get("arc", 0)) + 1 >= until_arc and not bool(q.get("downtime", {}).get("active", false)):
			await frames(120)
			break
		var sn := str(c.scene(c.current_scene).get("name", ""))
		if not sn in scenes_seen:
			scenes_seen.append(sn)
		if until_scene > 0 and scenes_seen.size() >= until_scene:
			await frames(60)
			break
		if Time.get_ticks_msec() - last_status > 15000:
			last_status = Time.get_ticks_msec()
			var a: Dictionary = t.ai_gm.ai()
			print("STATUS scene=%s combat=%s phase=%s cur=%s thinking=%s busy=%s moving=%s modal=%s pending=%d declared=%d rolling=%s en=%s heroes=%s" % [str(c.scene(c.current_scene).get("name", "")), t.in_combat(),
				t.cmb().phase() if t.in_combat() else "-", str(t.state.token(int(t.cmb().current_id())).get("name", "")) if t.in_combat() else "-",
				t.ai_gm.thinking, t.busy, t.moving, str(t.modal.name) if t.modal else "-", (a.pending as Array).size(), (a.declared as Dictionary).size(), t.ai_gm._hero_rolling, t.ai_gm.enabled(), t.ai_gm.cfg().get("heroes")])
		var sname := str(c.scene(c.current_scene).get("name", ""))
		var rnd := int(t.state.combat.get("round", 0)) if t.in_combat() else -1
		if sname != last_scene or t.in_combat() != was_combat or (rnd != last_round and rnd % 3 == 1):
			last_scene = sname
			was_combat = t.in_combat()
			last_round = rnd
			shots += 1
			await shot("%02d_%s%s" % [shots, sname.to_snake_case().left(20), ("_fight_r%d" % rnd) if rnd >= 0 else ""])
		if t.modal != null and t.modal.find_child("QuickDone", true, false) == null and not t.ai_gm.thinking:
			# a box the rules opened for a player choice (e.g. a reaction): take the default
			var txt := ""
			for l in t.modal.find_children("*", "RichTextLabel", true, false) + t.modal.find_children("*", "Label", true, false):
				txt += l.text.left(120) + " | "
			if txt != last_note:
				last_note = txt
				print("NOTE: a box is open: %s" % txt)
	await frames(10)
	shots += 1
	await shot("%02d_end" % shots)
	var done := bool(q.get("done", false))
	if until_arc > 0:
		ok(int(q.get("arc", 0)) + 1 >= until_arc, "endless: adventure %d began after downtime (%.1f min): %s" % [until_arc, (Time.get_ticks_msec() - t0) / 60000.0, q.title])
		ok(saw_downtime and not bool(c.interlude.get("active", false)), "downtime ran and its interlude closed")
		ok(QuickRun.arc_scenes(q).any(func(x): return str(x.name) == str(c.scene(c.current_scene).get("name", ""))), "the party is in the new adventure's scenes")
		print("ADAPT: %.2f" % QuickRun.ratio(q))
	elif until_scene > 0:
		ok(scenes_seen.size() >= until_scene, "the run reached scene %d on its own (%.1f min)" % [until_scene, (Time.get_ticks_msec() - t0) / 60000.0])
	else:
		ok(done, "the run finished on its own (%.1f min)" % ((Time.get_ticks_msec() - t0) / 60000.0))
	var model_lines := 0
	var fallbacks := 0
	for e in t.state.roll_log:
		var tx := str(e.get("text", e)) if typeof(e) == TYPE_DICTIONARY else str(e)
		if "GM:" in tx and ("Model line" in tx or provider != "script"):
			model_lines += 1
		if "the game's own text is used" in tx:
			fallbacks += 1
	print("MODEL: %d GM lines, %d fallbacks to the script, live line seen %d frames" % [model_lines, fallbacks, live_seen])
	if provider == "script" and str(cf.split) == "hybrid":
		ok(t.state.roll_log.any(func(e): return "Model line" in (str(e.get("text", "")) if typeof(e) == TYPE_DICTIONARY else str(e))), "Hybrid: the model's narration is in the log")
		ok(live_seen > 0, "the narration streamed in (live line shown)")
	var lines: Array = []
	lines.append("AI vs AI Quick Play run: %s" % q.title)
	lines.append("Provider: %s %s" % [provider, cf.model])
	lines.append("Party: " + ", ".join(party))
	lines.append("")
	for e in t.state.roll_log:
		var txt := str(e.get("text", e)) if typeof(e) == TYPE_DICTIONARY else str(e)
		var rx := RegEx.create_from_string("\\[[^\\]]*\\]")
		lines.append(rx.sub(txt, "", true))
	lines.append("")
	lines.append("Result: %s" % ("finished" if done else "timed out"))
	for x in t.state.tokens:
		if str(x.get("kind", "")) == "pc":
			lines.append("  %s HP %d/%d" % [x.name, int(x.hp), int(x.max_hp)])
	var f := FileAccess.open(out_dir + "/game_log.txt", FileAccess.WRITE)
	f.store_string("\n".join(lines))
	f.close()
	print("LOG lines: %d" % lines.size())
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
	BuiltinModel.inst().stop()
	print("ai_vs_ai capture: %d failed" % fails)
	quit()
