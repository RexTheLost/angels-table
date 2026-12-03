extends SceneTree
## The real built-in model download (about 1.1 GB, so NOT in the normal capture run): the
## llama.cpp engine from GitHub + Qwen3 1.7B from Hugging Face, checked, unzipped, started, asked.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/real_builtin_download.gd
## (GQUIET_TIMEOUT=3600). User arg: model=qwen3-1.7b|qwen3-4b

var fails := 0


func ok(cond: bool, label: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + label)
	if not cond:
		fails += 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var id := "qwen3-1.7b"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("model="):
			id = a.trim_prefix("model=")
	print("folder: ", ProjectSettings.globalize_path(BuiltinModel.DIR))
	print("to download: ", BuiltinModel.gb(BuiltinModel.download_size(id)))
	var bm := BuiltinModel.inst()
	var t0 := Time.get_ticks_msec()
	var last := [0]
	var why: String = await bm.download(id, func(done, total, what):
		if Time.get_ticks_msec() - last[0] > 15000:
			last[0] = Time.get_ticks_msec()
			print("PROGRESS %s: %s / %s" % [what, BuiltinModel.gb(done), BuiltinModel.gb(total)]))
	ok(why == "", "download + checks (%s) in %.1f min" % [why if why != "" else "ok", (Time.get_ticks_msec() - t0) / 60000.0])
	ok(BuiltinModel.ready_to_run(id), "engine + model on disk")
	if why == "":
		var llm := LlmClient.new()
		root.add_child(llm)
		llm.configure({"provider": "builtin", "model": id})
		t0 = Time.get_ticks_msec()
		var pieces := [0]
		var r: Dictionary = await llm.chat([{"role": "system", "content": AiGm.narrator_prompt("heroic")},
			{"role": "user", "content": "Scene: a rainy crossroads inn. Party: Ana, Bram. The game's draft: An old man waves them over to his table. Write the narration now."}],
			false, 200, func(_t): pieces[0] += 1)
		ok(r.ok, "the built-in model answers (%.1f s incl. start, %d streamed updates)" % [(Time.get_ticks_msec() - t0) / 1000.0, pieces[0]])
		print("ANSWER: ", str(r.text).left(600), str(r.error))
		t0 = Time.get_ticks_msec()
		var r2: Dictionary = await llm.chat([{"role": "user", "content": 'Reply with the JSON {"ok": true}'}], true, 30)
		ok(r2.ok, "warm JSON answer in %.1f s: %s" % [(Time.get_ticks_msec() - t0) / 1000.0, str(r2.text).left(80)])
		var log := FileAccess.get_file_as_string(BuiltinModel.DIR + "/server.log")
		for l in log.split("\n"):
			if "Vulkan" in l or "offloaded" in l or "using device" in l:
				print("SERVER: ", l.left(160))
	bm.stop()
	print("builtin download capture: %d failed" % fails)
	quit()
