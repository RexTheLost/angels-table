extends SceneTree
## The AI GM model picker (ui/model_setup.gd) on the Quick Play setup screen: each preset's
## rows and how-to, the built-in model's download row, Hybrid / enemy-turn choices.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_model_setup.gd

var out_dir := "D:/AI/scratch/tmp/at_model_setup"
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


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	for f in DirAccess.get_files_at(out_dir):
		DirAccess.remove_absolute(out_dir.path_join(f))
	root.size = Vector2i(1600, 900)
	_run.call_deferred()


func _run() -> void:
	var session: Node = root.get_node("Session")
	var keep_ai = session.settings.get("quick_ai")
	var keep_keys = session.settings.get("ai_keys")
	session.settings.quick_ai = {"provider": "ollama", "url": LlmClient.default_url("ollama"), "model": ""}
	var qp: Control = load("res://ui/quick/quick_play.tscn").instantiate()
	root.add_child(qp)
	await frames(4)
	var cf: Dictionary = qp.ai_cfg()
	ok(str(cf.get("split", "")) == "hybrid" and str(cf.get("enemy_ai", "")) == "game", "an older setting gets the new defaults (Hybrid, game plays enemies)")
	var sc: ScrollContainer = qp.find_children("*", "ScrollContainer", true, false)[0] if not qp.find_children("*", "ScrollContainer", true, false).is_empty() else null
	for p in ["builtin", "ollama", "fast", "best", "custom", "scripted"]:
		ModelSetup.apply_preset(cf, p)
		qp._fill_ai()
		await frames(3)
		if sc:
			sc.scroll_vertical = 100000
		var po: OptionButton = qp.find_child("Preset", true, false)
		ok(po != null and po.selected == ModelSetup.PRESETS.find(p), "%s: the picker shows it" % p)
		match p:
			"builtin":
				ok(qp.find_child("BuiltinSize", true, false) != null and qp.find_child("BuiltinState", true, false) != null, "built-in: size choice + download state")
				var st: Label = qp.find_child("BuiltinState", true, false)
				print("   built-in state: ", st.text if st else "-")
			"fast", "best":
				ok(qp.find_child("ApiKey", true, false) != null and qp.find_child("Address", true, false) == null, "%s: a key, no address to type" % p)
			"ollama", "custom":
				ok(qp.find_child("Address", true, false) != null, "%s: the address can be changed" % p)
			"scripted":
				ok(qp.find_child("ScriptedNote", true, false) != null and qp.find_child("Split", true, false) == null, "scripted: explained, no model rows")
		if p != "scripted":
			ok(qp.find_child("Split", true, false) != null and qp.find_child("EnemyAi", true, false) != null, "%s: Hybrid and enemy-turn choices" % p)
		await shot("preset_" + p)
	# OpenRouter instead of Groq
	ModelSetup.apply_preset(cf, "fast", "openrouter")
	qp._fill_ai()
	await frames(3)
	ok(str(cf.url).contains("openrouter.ai") and str(cf.key_name) == "openrouter", "OpenRouter picked")
	session.settings.quick_ai = keep_ai if keep_ai != null else {}
	if keep_keys != null:
		session.settings.ai_keys = keep_keys
	session.save_settings()
	print("model_setup capture: %d failed" % fails)
	quit()
