extends SceneTree
## Campaign layer (step 9 A/B): a campaign opens on the table, scenes switch and the party travels,
## the log / journal / quests / notes / sessions work, everything survives a reopen, and an online
## player gets the campaign view and writes in the journal.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_campaign.gd -- <out_dir> [relay]

var out_dir := "D:/AI/scratch/tmp/at_campaign"
var relay := "https://angels-table-relay.pinball-leaderboard.workers.dev"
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


func _initialize() -> void:
	var args: Array = Array(OS.get_cmdline_user_args())
	if args.size() > 0:
		out_dir = args[0]
	if args.size() > 1:
		relay = args[1]
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	_run.call_deferred()


func rm_dir(d: String) -> void:
	if not DirAccess.dir_exists_absolute(d):
		return
	for sub in DirAccess.get_directories_at(d):
		rm_dir(d.path_join(sub))
	for f in DirAccess.get_files_at(d):
		DirAccess.remove_absolute(d.path_join(f))
	DirAccess.remove_absolute(d)


func _run() -> void:
	var session: Node = root.get_node("Session")
	var test_root := ProjectSettings.globalize_path("res://saves/test-campaigns")
	rm_dir(test_root)
	var c := Campaign.create("Test Campaign", test_root)
	session.campaign = c
	session.mode = ""
	var t: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(4)
	ok(t.camp_ui.active(), "the table knows it's a campaign")
	var cb: Control = t.ui.get_child(0).find_child("CampaignButton", true, false)
	ok(cb != null and cb.visible, "Campaign button in the top bar")
	var src_pc := ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json")
	var pc_path := ProjectSettings.globalize_path("res://saves/test-campaign-rhea.json")
	DirAccess.copy_absolute(src_pc, pc_path)      # awards write into the file: never the real one
	var pc: Dictionary = t.add_character_file(pc_path)
	var mon: Dictionary = t.add_monster("acolyte")
	await frames(2)
	# panel: session, quests, journal, notes
	t._open_campaign_panel()
	await frames(2)
	t.camp_ui.tab = "Session"
	t.camp_ui.refresh()
	await frames(2)
	await shot("1_session_tab")
	c.start_session()
	c.add_quest("Find the missing caravan", "Last seen at the ford")
	c.add_quest("Pay the smith")
	c.set_quest_done(str(c.quests[1].id), true)
	t.camp_ui.journal_add("We camped by the river and heard wolves.")
	c.add_note("The caravan master hired the bandits himself.")
	for tb_name in ["Quests", "Journal", "Notes", "Log"]:
		t.camp_ui.tab = tb_name
		t.camp_ui.refresh()
		await frames(3)
		await shot("2_%s" % tb_name.to_lower())
	ok(c.journal.size() == 1 and c.journal[0].author == "GM", "GM journal entry")
	# scenes: new scene, switch, the party travels, the monster stays
	t.camp_ui._new_scene_name = "Road ambush"
	t.camp_ui._add_scene(false)
	ok(c.scenes.size() == 2, "a second scene")
	var first_scene := c.current_scene
	var second := str(c.scenes[1].id)
	t.camp_ui.switch_scene(second)
	await frames(3)
	var pcs: Array = t.state.tokens.filter(func(x): return x.get("kind", "") == "pc")
	ok(c.current_scene == second and pcs.size() == (1 if not pc.is_empty() else 0), "switched scene; the party came along")
	ok(t.state.tokens.filter(func(x): return x.get("kind", "") != "pc").is_empty(), "the first scene's monster stayed behind")
	t.camp_ui.tab = "Scenes"
	t.camp_ui.refresh()
	await shot("3_scenes")
	t.camp_ui.switch_scene(first_scene)
	await frames(3)
	ok(t.state.tokens.any(func(x): return x.get("name", "") == mon.get("name", "#")), "back in the first scene the monster is there")
	ok(t.state.tokens.filter(func(x): return x.get("kind", "") == "pc").size() == (1 if not pc.is_empty() else 0), "and the party is not doubled")
	# a fight's injury goes onto the sheet
	var pct: Dictionary = t.state.tokens.filter(func(x): return x.get("kind", "") == "pc")[0]
	pct.injuries = ["Leg Injury"]
	t.injuries_to_sheets()
	ok(t.sheet_of(pct).get("injuries", []) == ["Leg Injury"], "a fight's injury is written onto the sheet")
	# end-session wizard: awards + a 2 IP interlude
	var exp0 := int(t.sheet_of(pct).get("exp_unspent", 0))
	var clim0 := int(t.sheet_of(pct).get("clim", 0))
	t.camp_ui.end_session_wizard()
	await frames(3)
	await shot("5_end_session_wizard")
	t._close_modal()
	t.camp_ui.finish_session("The party found tracks at the ford.", 150, 0, 2, [int(pct.id)])
	ok(int(t.sheet_of(pct).get("exp_unspent", 0)) - exp0 == 150, "the wizard's EXP award reaches the sheet")
	ok(bool(c.interlude.get("active", false)) and c.interlude.chars.size() == 1, "an interlude starts with the party")
	var key: String = t.camp_ui.key_of_token(pct)
	c.settings.interlude_mode = "approve"
	t.camp_ui.do_action(key, "job", {})
	ok(int(t.sheet_of(pct).get("clim", 0)) - clim0 == 300, "Job: +300 Clim on the sheet")
	t.camp_ui.do_action(key, "recover", {"injury": "Leg Injury"})
	ok((t.sheet_of(pct).get("injuries", []) as Array).is_empty() and (pct.get("injuries", []) as Array).is_empty(), "Recover heals the injury (sheet and token)")
	t.camp_ui.tab = "Interlude"
	t.camp_ui.refresh()
	await frames(3)
	await shot("6_interlude")
	t.camp_ui.action_dialog(key)
	await frames(3)
	await shot("7_action_picker")
	t._close_modal()
	ok(int(c.interlude.chars[key].ip) == 0, "two actions used both IP")
	# a new interlude: Research goes to the GM, the GM answers
	Interlude.start(c, 2, [{"key": key, "name": str(pct.name)}])
	t.camp_ui.do_action(key, "research", {"topic": "Red Halo", "skill": "History"})
	ok(c.interlude.requests.size() == 1, "approve mode: Research waits for the GM")
	t.camp_ui.refresh()
	await frames(3)
	await shot("8_request")
	Interlude.answer(c, str(c.interlude.requests[0].id), "Red Halo meets under the old bridge.")
	t.camp_ui.do_action(key, "rest", {})
	Interlude.finish(c)
	# Mentor with a Dojo: a second hero learns, spending an errand point for the IP that unlocks the class
	var pc2_path := ProjectSettings.globalize_path("res://saves/test-campaign-ana.json")
	var pj: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(src_pc))
	pj.name = "Ana Student"
	var pf := FileAccess.open(pc2_path, FileAccess.WRITE)
	pf.store_string(JSON.stringify(pj))
	pf.close()
	var pc2: Dictionary = t.add_character_file(pc2_path)
	var key2: String = t.camp_ui.key_of_token(pc2)
	var ms: Dictionary = t.sheet_of(pct)
	var mstep0: Variant = ms.get("class_steps", {})
	ms.class_steps = {"fighter": 8}
	t.store_sheet(pct, ms)
	c.settings.interlude_mode = "auto"
	Interlude.start(c, 1, [{"key": key, "name": str(pct.name)}, {"key": key2, "name": str(pc2.name)}])
	var ip2 := int(t.sheet_of(pc2).get("ip", 0))
	t.camp_ui._action_details(key, "mentor")
	await frames(3)
	await shot("8b_mentor_students")
	t._close_modal()
	t.camp_ui.do_action(key, "mentor", {"student": str(pc2.name)})
	ok(int(c.interlude.chars[key2].ep) == 0, "the student spent their errand point")
	ok(int(t.sheet_of(pc2).get("ip", 0)) - ip2 == 1, "the student gained the IP that unlocks the class")
	Interlude.finish(c)
	ms = t.sheet_of(pct)
	ms.class_steps = mstep0
	t.store_sheet(pct, ms)
	t.state.remove_token(int(pc2.id))
	c.settings.interlude_mode = "approve"
	c.start_session()
	t.camp_ui._apply_rest()
	ok(int(pct.get("rest_temp_hp", 0)) > 0 and int(t.sheet_of(pct).get("temp_hp", 0)) == 0, "Rest: temporary HP waits on the token for the first fight")
	# spending: the next step of a class from the Spend tab, then the level-up screen
	var sb := CharacterBuilder.from_dict(t.sheet_of(pct).creation, t.rd)
	var buy := ""
	for cc in sb.classes:
		if int(cc.steps) < 8 and int(cc.steps) != 2 and int(cc.steps) != 4 and int(cc.steps) != 6:
			buy = str(cc.id)      # (steps 3 / 5 / 7 need choices: those go to Level up)
			break
	t.adjust_character(pct, 400, 0, 0, {})
	var steps0 := int(sb.class_entry(buy).steps) if buy != "" else 0
	t.camp_ui.tab = "Spend"
	t.camp_ui.refresh()
	await frames(3)
	await shot("10_spend")
	if buy != "":
		t.camp_ui.quick_buy(int(pct.id), buy)
		var after := CharacterBuilder.from_dict(t.sheet_of(pct).creation, t.rd)
		ok(int(after.class_entry(buy).steps) == steps0 + 1, "Spend buys the next class step (%s %d -> %d)" % [buy, steps0, int(after.class_entry(buy).steps)])
		ok(c.log.any(func(l): return str(l.kind) == "spend"), "the purchase is in the campaign log")
	else:
		ok(false, "Rhea has a class step to buy")
	t.camp_ui.open_levelup(int(pct.id))
	await frames(6)
	await shot("11_levelup")
	var lv: Control = t.ui.get_child(0).get_children().filter(func(n): return n.has_meta("vr_screen")).back()
	ok(lv != null and lv.levelup and not lv.step_buttons[0].visible, "the level-up screen shows only the spending steps")
	lv.levelup_done.call({})
	await frames(3)
	ok(t.ui.get_child(0).get_children().filter(func(n): return n.has_meta("vr_screen") and not n.is_queued_for_deletion()).is_empty(), "Cancel closes it")
	# gathering: the GM places an outcrop, Rhea works it until her strike dice run out
	var oc: Dictionary = t.camp_ui.place_outcrop("Iron outcrop", 1, "Safe", "Mining", "Iron", "Dark Iron")
	oc.variation = "Normal"
	oc.np = 5
	oc.yield = 250
	t.camp_ui.craft_op(key, "gather_start", {"outcrop": str(oc.id)})
	ok(not (c.gathers.get(key, {}) as Dictionary).is_empty(), "gathering starts at the outcrop")
	for i in 6:
		t.camp_ui.craft_op(key, "gather", {"action": "basic"})
	ok(bool(c.gathers[key].ended), "the session ends when the strike dice run out")
	ok(int(t.sheet_of(pct).get("materials", {}).get("Iron", 0)) >= 250, "NP cleared: 250 Iron on the sheet")
	t.camp_ui.craft_op(key, "gather_clear", {})
	t.camp_ui.craft_op(key, "gather_start", {"outcrop": str(oc.id)})
	ok((c.gathers.get(key, {}) as Dictionary).is_empty(), "once per outcrop per session")
	# crafting: the interlude's Crafting action, then a bow paid with 100 Iron
	Interlude.start(c, 1, [{"key": key, "name": str(pct.name)}])
	t.camp_ui.do_action(key, "craft", {})
	ok(bool(c.crafts.get(key, {}).get("pending", false)), "the Crafting action lets her pick what to craft")
	var iron0 := int(t.sheet_of(pct).materials.Iron)
	var bow_id := ""
	for it in Crafting.craftable(t.rd):
		if it.name == "Bow (Two-Handed)":
			bow_id = str(it.itemId)
	t.camp_ui.craft_op(key, "craft_start", {"item": bow_id, "material": "Iron", "units": 100, "bonus": 20})
	ok(str(c.crafts[key].get("item", "")) == bow_id and int(t.sheet_of(pct).materials.Iron) == iron0 - 100, "crafting starts; 100 Iron paid")
	t.camp_ui.tab = "Craft"
	t.camp_ui.refresh()
	await frames(3)
	await shot("12_crafting")
	t.camp_ui.craft_op(key, "craft", {"action": "steady"})
	t.camp_ui.craft_op(key, "craft", {"action": "basic"})
	t.camp_ui.craft_op(key, "craft_end", {})
	var cs: Dictionary = c.crafts[key]
	ok(bool(cs.ended) and int(cs.points) >= 30 and bool(cs.success), "Steady + Basic with +20: %d / 30, crafted" % int(cs.points))
	ok(int(t.sheet_of(pct).get("items", {}).get(bow_id, 0)) >= 1, "the bow is in her inventory")
	ok(c.log.any(func(l): return str(l.kind) == "craft"), "the craft is in the campaign log")
	t.camp_ui.refresh()
	await frames(3)
	await shot("13_crafted")
	t.camp_ui.craft_op(key, "craft_clear", {})
	c.end_session("")
	t.camp_ui.save_now()
	var o := Campaign.open(c.dir)
	ok(o != null and o.session == 2 and str(o.sessions[0].summary).begins_with("The party found"), "sessions + summary saved")
	ok(o.log.any(func(l): return "Red Halo meets" in str(l.text)), "the GM's answer is in the campaign log")
	ok(o.quests.size() == 2 and o.notes.size() == 1 and o.journal.size() == 1, "quests, notes and journal saved")
	var sd := o.load_scene(o.current_scene)
	ok((sd.get("tokens", []) as Array).size() >= 1, "the current scene's tokens saved")
	t.queue_free()
	await frames(3)

	# online: host the campaign, a player joins, sees it and writes in the journal
	session.relay_override = relay
	session.campaign = Campaign.open(c.dir)
	session.mode = "host"
	session.code = ""
	var host: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(host)
	ok(await until(func(): return host.net.link.open, 20.0), "GM hosts the campaign (%s)" % host.net.link.code)
	ok(str(session.campaign.settings.get("room", {}).get("code", "")) == host.net.link.code, "the campaign remembers its room code")
	session.mode = "join"
	session.code = host.net.link.code
	var player_file := ProjectSettings.globalize_path("res://saves/net-test-player.json")
	DirAccess.copy_absolute(src_pc, player_file)
	session.sheet_path = player_file
	# the campaign keeps a newer copy of this character (more EXP): the GM will be asked
	var brought = JSON.parse_string(FileAccess.get_file_as_string(player_file))
	var kept: Dictionary = brought.duplicate(true)
	kept.exp_unspent = int(kept.get("exp_unspent", 0)) + 500
	var pkey := str(session.settings.player_key)
	session.campaign.keep_sheet(Campaign.char_key(kept, pkey), kept, pkey)
	var saved_campaign = session.campaign
	session.campaign = null      # the player's device has no campaign of its own
	var cl: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(cl)
	session.campaign = saved_campaign
	ok(await until(func(): return host.modal != null, 20.0), "the GM is asked which sheet to use")
	host.visible = true
	host.ui.visible = true
	cl.visible = false
	cl.ui.visible = false
	await shot("9_sheet_clash")
	host.choice_made.emit("campaign")
	host.visible = false
	host.ui.visible = false
	cl.visible = true
	cl.ui.visible = true
	ok(await until(func(): return host.state.tokens.any(func(x): return x.get("kind", "") == "pc" and str(x.get("owner", "")) == pkey and int(x.sheet.get("exp_unspent", 0)) == int(kept.exp_unspent)), 10.0), "the campaign's copy is used at the table")
	ok(await until(func(): return int(JSON.parse_string(FileAccess.get_file_as_string(player_file)).get("exp_unspent", 0)) == int(kept.exp_unspent), 10.0), "and the player's own file is updated to match")
	ok(await until(func(): return not cl.campaign_view.is_empty(), 20.0), "the player gets the campaign view")
	ok((cl.ui.get_child(0).find_child("CampaignButton", true, false) as Control).visible, "the player's Campaign button shows")
	ok(cl.campaign_view.get("quests", []).size() == 2 and not cl.campaign_view.has("notes"), "player sees quests, not GM notes")
	cl.camp_ui.journal_add("Rhea: the wolves were following us.")
	ok(await until(func(): return session.campaign.journal.size() == 2, 10.0), "the player's journal entry reaches the GM")
	ok(await until(func(): return cl.campaign_view.get("journal", []).size() == 2, 10.0), "and comes back to the player")
	# the player takes an interlude action from their own game
	var hkey := ""
	for x in host.state.tokens:
		if x.get("kind", "") == "pc" and str(x.get("owner", "")) != "":
			hkey = host.camp_ui.key_of_token(x)
	Interlude.start(session.campaign, 1, [{"key": hkey, "name": "Rhea"}])
	ok(await until(func(): return bool(cl.campaign_view.get("interlude", {}).get("active", false)), 10.0), "the player sees the interlude")
	cl.camp_ui.do_action(hkey, "train", {})
	ok(await until(func(): return int(session.campaign.interlude.chars.get(hkey, {}).get("ip", 1)) == 0, 10.0), "the player's Train reaches the GM's game")
	# the player buys a class step from their own game; the GM's game checks it
	var htok: Dictionary = {}
	for x in host.state.tokens:
		if x.get("kind", "") == "pc" and str(x.get("owner", "")) == pkey:
			htok = x
	host.adjust_character(htok, 200, 0, 0, {})
	await frames(10)
	var cb2 := CharacterBuilder.from_dict(host.sheet_of(htok).creation, host.rd)
	var buy2 := ""
	for cc in cb2.classes:
		if int(cc.steps) < 8 and not [2, 4, 6].has(int(cc.steps)):
			buy2 = str(cc.id)
			break
	var s20 := int(cb2.class_entry(buy2).steps)
	ok(await until(func(): return cl.my_tokens.size() > 0 and cl.characters.has(int(cl.my_tokens[0])), 10.0), "the player has their character")
	cl.camp_ui.quick_buy(int(cl.my_tokens[0]), buy2)
	ok(await until(func(): return int(CharacterBuilder.from_dict(host.sheet_of(htok).creation, host.rd).class_entry(buy2).steps) == s20 + 1, 10.0), "the player's purchase is checked and applied by the GM's game")
	# the player gathers from their own game (the GM's game runs the session)
	host.camp_ui.place_outcrop("Herb patch", 1, "Easy", "Foraging", "Alchemy units", "Rare herb")
	var oc2: Dictionary = session.campaign.outcrops.back()
	ok(await until(func(): return (cl.campaign_view.get("outcrops", []) as Array).any(func(x): return str(x.id) == str(oc2.id)), 10.0), "the player sees the GM's outcrop")
	cl.camp_ui.craft_op(hkey, "gather_start", {"outcrop": str(oc2.id)})
	ok(await until(func(): return not (session.campaign.gathers.get(hkey, {}) as Dictionary).is_empty(), 10.0), "the player's gathering starts in the GM's game")
	cl._open_campaign_panel()
	cl.camp_ui.tab = "Journal"
	cl.camp_ui.refresh()
	host.visible = false
	host.ui.visible = false
	await shot("4_player_journal")
	for x in [host, cl]:
		if x.net:
			x.net.link.close()
	DirAccess.remove_absolute(player_file)
	DirAccess.remove_absolute(pc_path)
	session.campaign = null
	await frames(3)
	rm_dir(test_root)
	print("campaign capture: %d failed" % fails)
	quit(1 if fails else 0)
