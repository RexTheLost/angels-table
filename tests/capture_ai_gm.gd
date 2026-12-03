extends SceneTree
## AI GM (step 11): a round of declarations, a check the AI asks for, monsters + a fight it starts,
## an enemy turn it picks, a bad answer it is asked to fix, co-GM proposals - with a scripted model
## so every step is exact - then one real round against the local Ollama (skipped if not running).
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_ai_gm.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_ai_gm"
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
	var args: Array = Array(OS.get_cmdline_user_args())
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	_run.call_deferred()


func _run() -> void:
	var session: Node = root.get_node("Session")
	var test_root := ProjectSettings.globalize_path("res://saves/test-campaigns-ai")
	rm_dir(test_root)
	var c := Campaign.create("AI Test", test_root)
	c.start_session()
	session.campaign = c
	session.mode = ""
	var t: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(4)
	t.auto_party = true
	t.auto_enemies = true
	var src := ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json")
	var pc_path := ProjectSettings.globalize_path("res://saves/test-ai-rhea.json")
	DirAccess.copy_absolute(src, pc_path)
	var pc: Dictionary = t.add_character_file(pc_path)
	var ai: AiDirector = t.ai_gm
	var cf: Dictionary = ai.cfg()
	cf.enabled = true
	cf.mode = "full"
	cf.provider = "script"
	cf.split = "model"
	cf.enemy_ai = "model"     # this test checks the model picking enemy moves
	ai.llm.scripted = [
		'{"narration": "Fog rolls over the ford. Something splashes in the reeds.", "actions": [{"type": "check", "who": "Rhea", "skill": "Perception", "dc": 15}]}',
		'{"narration": "Two robed figures rise from the water!", "actions": [{"type": "spawn", "monster": "acolyte", "count": 2}, {"type": "combat", "start": true}, {"type": "quest", "title": "Find out who sent the acolytes"}]}',
	]
	# a round: Rhea declares; everyone has, so the AI answers
	t.camp_ui.declare(int(pc.id), "I wade across the ford, watching the reeds.")
	ok(await until(func(): return ai.llm.calls.size() >= 1 and not ai.thinking, 10.0), "everyone declared: the AI GM answers the round")
	ok("Fog rolls over the ford" in t.log_label.get_parsed_text(), "its narration is in the log")
	var first: Array = ai.llm.calls[0]
	ok("Perception" in str(first[0].content) and "Rhea" in str(first[-1].content) and "I wade across" in str(first[-1].content), "the prompt has the rules, the party and the declaration")
	ok(ai.ai().pending.size() == 1 and str(ai.ai().pending[0].skill) == "Perception", "it asked Rhea for a Perception check (waiting to be rolled)")
	t._open_campaign_panel()
	t.camp_ui.tab = "Story"
	t.camp_ui.refresh()
	await frames(3)
	await shot("1_story_check")
	# rolling the check sends the result back; the AI spawns enemies and starts the fight
	t.camp_ui.roll_check(str(ai.ai().pending[0].id))
	ok(await until(func(): return ai.llm.calls.size() >= 2 and not ai.thinking, 10.0), "the check result goes back to the AI")
	ok("Check results" in str(ai.llm.calls[1][-1].content), "with the roll in the prompt")
	ok(t.state.tokens.filter(func(x): return str(x.get("side", "")) == "enemy").size() == 2, "it spawned two acolytes")
	ok(t.in_combat(), "and started the fight")
	ok(c.quests.any(func(q): return "acolytes" in str(q.title)), "and added a quest")
	await shot("2_fight_started")
	# enemy turns: the AI picks from the options the rules allow
	var enemy_turns := 0
	for i in 30:
		if not t.in_combat():
			break
		var cur: Dictionary = t.state.token(int(t.cmb().current_id()))
		if cur.is_empty():
			await frames(5)
			continue
		if str(cur.side) == "party":
			t._end_turn()
			await frames(3)
		else:
			if enemy_turns == 0:
				cur.hp = int(cur.max_hp) - 12     # hurt: its Cure Touch becomes an option
				cur.ap = 2
				var eo: Array = ai.enemy_options(cur)
				print("   enemy options: ", eo.map(func(o): return str(o.label)))
				ok(eo.any(func(o): return o.has("ability")), "the enemy's options include its own abilities (Cure Touch when hurt)")
			ai.llm.scripted.append('{"option": 1, "narration": "The acolyte chants and strikes."}')
			var r0 := int(t.state.combat.get("round", 0))
			var id0 := int(cur.id)
			ok(await until(func(): return int(t.cmb().current_id()) != id0 or int(t.state.combat.get("round", 0)) != r0 or not t.in_combat(), 20.0), "enemy %s took its turn (picked by the AI)" % cur.name)
			enemy_turns += 1
			if enemy_turns >= 2:
				break
	ok(enemy_turns >= 2, "the AI played the enemies' turns")
	ok("The acolyte chants" in t.log_label.get_parsed_text(), "with its one-line narration")
	await shot("3_enemy_turns")
	# end the fight by hand for the rest of the test (after any enemy turn being decided)
	cf.enemies = false
	await until(func(): return not ai.thinking and not t.busy and not t.moving, 20.0)
	t.state.combat = {}
	t._after_combat_change()
	await frames(5)
	ai.llm.scripted.clear()
	# a bad answer gets one retry with the problems listed
	var n0: int = ai.llm.calls.size()
	ai.llm.scripted.append('{"narration": "A merchant waves.", "actions": [{"type": "check", "who": "Rhea", "skill": "Haggling", "dc": 15}]}')
	ai.llm.scripted.append('{"narration": "A merchant waves you over.", "actions": [{"type": "check", "who": "Rhea", "skill": "Negotiation", "dc": 15}]}')
	ai.run_round("The party reaches the market.")
	ok(await until(func(): return ai.llm.calls.size() >= n0 + 2 and not ai.thinking, 10.0), "an answer with a made-up skill is sent back once")
	ok("Haggling isn't a skill" in str(ai.llm.calls[n0 + 1][-1].content), "telling it what was wrong")
	ok(ai.ai().pending.any(func(p): return str(p.skill) == "Negotiation"), "and the fixed answer is used")
	ai.ai().pending = []
	# co-GM: rules effects become proposals the GM confirms
	cf.mode = "co"
	var exp0 := int(t.sheet_of(pc).get("exp_unspent", 0))
	ai.llm.scripted.append('{"narration": "You did well.", "actions": [{"type": "award", "exp": 100}, {"type": "note", "text": "The merchant owes Rhea a favour."}]}')
	ai.run_round("Give an award.")
	ok(await until(func(): return not ai.thinking and ai.ai().proposals.size() == 1, 10.0), "co-GM: the award waits for the GM")
	ok(c.notes.any(func(n): return "owes Rhea a favour" in str(n.text)), "notes don't wait")
	ok(int(t.sheet_of(pc).get("exp_unspent", 0)) == exp0, "nothing awarded yet")
	t.camp_ui.tab = "Story"
	t.camp_ui.refresh()
	await frames(3)
	await shot("4_co_gm_proposal")
	ai.decide(str(ai.ai().proposals[0].id), true)
	ok(int(t.sheet_of(pc).get("exp_unspent", 0)) == exp0 + 100, "Do it: the award is given")
	t.camp_ui.tab = "AI GM"
	t.camp_ui.refresh()
	await frames(3)
	await shot("5_ai_settings")
	ok(not JSON.stringify(c.public_view()).contains("script"), "players never see the AI settings")

	# one real round against the local Ollama, if it's running
	var probe := LlmClient.new()
	t.add_child(probe)
	probe.configure({"provider": "ollama", "url": "http://127.0.0.1:11434"})
	var models: Array = await probe.list_models() if not OS.get_cmdline_user_args().has("--no-real") else []
	if models.is_empty():
		print("SKIP  no local Ollama running")
	else:
		cf.provider = "ollama"
		cf.url = "http://127.0.0.1:11434"
		cf.model = "gemma4:e2b" if models.has("gemma4:e2b") else str(models[0])
		cf.mode = "full"
		var n1: int = t.log_label.get_parsed_text().length()
		var t0 := Time.get_ticks_msec()
		ai.ai().declared = {}
		t.camp_ui.declare(int(pc.id), "I ask the merchant where the acolytes came from.")
		ok(await until(func(): return not ai.thinking and ai.ai().declared.is_empty(), 240.0), "real model (%s) answers a round in %.0f s" % [cf.model, (Time.get_ticks_msec() - t0) / 1000.0])
		var tail: String = t.log_label.get_parsed_text().substr(n1)
		print("   real answer: ", tail.replace("\n", " | ").left(500))
		ok("GM:" in tail and ai.status == "", "its narration reached the log (no error)")
		await shot("6_real_model")
	t.queue_free()
	await frames(3)
	session.campaign = null
	DirAccess.remove_absolute(pc_path)
	rm_dir(test_root)
	print("ai gm capture: %d failed" % fails)
	quit(1 if fails else 0)
