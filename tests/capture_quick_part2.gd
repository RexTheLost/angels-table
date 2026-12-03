extends SceneTree
## Quick Play part 2 at the table: an endless run's downtime box (Quick / Full interlude), the
## top bar's "Continue the adventure" into the next adventure, and a friend who drops in during
## a fight waiting until it ends. Scripted GM, no model.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_quick_part2.gd

var out_dir := "D:/AI/scratch/tmp/at_quick_part2"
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


func _run() -> void:
	var session: Node = root.get_node("Session")
	var test_root := ProjectSettings.globalize_path("res://saves/test-campaigns-part2")
	rm_dir(test_root)
	var keep_ai = session.settings.get("quick_ai")
	var keep_q = session.settings.get("quick")
	session.settings.quick_ai = {"provider": "scripted", "url": "", "model": "", "preset": "scripted"}
	var qp: Control = load("res://ui/quick/quick_play.tscn").instantiate()
	root.add_child(qp)
	await frames(4)
	var lo: OptionButton = qp.find_child("Opt_length", true, false)
	var dopt: OptionButton = qp.find_child("Opt_difficulty", true, false)
	ok(lo != null and range(lo.item_count).any(func(i): return str(lo.get_item_metadata(i)) == "endless" and not lo.is_item_disabled(i)), "setup: Endless campaign can be picked")
	ok(dopt != null and range(dopt.item_count).any(func(i): return str(dopt.get_item_metadata(i)) == "adaptive" and not dopt.is_item_disabled(i)), "setup: Adaptive difficulty can be picked")
	qp.opts.length = "endless"
	qp.opts.difficulty = "adaptive"
	qp.opts.focus = "mix"
	qp.add_pregen(0)
	qp.add_pregen(11)
	await shot("setup")
	var c: Campaign = qp.start(false, test_root)
	ok(c != null, "the endless run is built")
	qp.queue_free()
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
	await until(func(): return t.state.tokens.filter(func(x): return str(x.get("kind", "")) == "pc").size() == 2 and not t.ai_gm.thinking, 10.0)
	await frames(30)
	# ---- a friend drops in during a fight: they wait, then join when it's over
	t.ai_gm.quick_fight()
	await until(func(): return t.in_combat(), 5.0)
	ok(t.in_combat(), "a fight is on")
	var friend := AutoBuilder.sheet(Pregens.make(t.rd, 5))
	t.ai_gm.quick_wait(friend, "friend-key", "Sam")
	var pcs := func(): return t.state.tokens.filter(func(x): return str(x.get("kind", "")) == "pc").size()
	ok(pcs.call() == 2, "during the fight the friend waits (still 2 heroes)")
	for x in t.state.tokens.duplicate():
		if str(x.get("side", "")) == "enemy":
			t.state.remove_token(int(x.id))
	t.finish_encounter()
	t.ai_gm.quick_admit()
	await frames(5)
	ok(pcs.call() == 3, "after the fight the friend is in the party")
	ok((t.state.seats.get("friend-key", {}).get("tokens", []) as Array).size() == 1, "their seat has their hero (they control it)")
	# ---- downtime between adventures
	t.ai_gm.start_downtime()
	await frames(5)
	ok(t.modal != null and t.modal.find_child("QuickDowntime", true, false) != null, "adventure done: the downtime box asks Quick or Full")
	await shot("downtime_box")
	(t.modal.find_child("DowntimeQuick", true, false) as Button).pressed.emit()
	await frames(5)
	ok(bool(c.interlude.get("active", false)) and int(c.interlude.get("ip", 0)) == 1, "quick downtime: a 1-IP interlude")
	ok(t.quick_bar != null and t.camp_ui.tab == "Spend" and t.camp_ui.is_open(), "the Spend tab opens and the top bar offers Continue")
	await shot("downtime_quick")
	var arc0 := int(q.arc)
	(t.quick_bar.find_child("QuickBarButton", true, false) as Button).pressed.emit()
	await until(func(): return not t.ai_gm.thinking and int(q.arc) > arc0, 10.0)
	await frames(10)
	ok(int(q.arc) == arc0 + 1 and not bool(c.interlude.get("active", false)), "Continue: the next adventure, interlude closed")
	ok(QuickRun.arc_scenes(q).any(func(s): return str(s.name) == str(c.scene(c.current_scene).get("name", ""))), "the table moved to the new adventure: %s" % c.scene(c.current_scene).get("name", ""))
	ok(c.quests.any(func(x): return str(x.title) == str(q.title)), "its quest is added")
	ok(pcs.call() == 3, "the whole party travelled along")
	ok(t.quick_bar == null, "the top bar is gone")
	await shot("next_adventure")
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
	print("quick part2 capture: %d failed" % fails)
	quit()
