extends SceneTree
## Campaign layer (step 9 A/B): a campaign opens on the table, scenes switch and the party travels,
## the log / journal / quests / notes / sessions work, everything survives a reopen, and an online
## player gets the campaign view and writes in the journal.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/angels-table --script res://tests/capture_campaign.gd -- <out_dir> [relay]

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
	var pc_path := ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json")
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
	# end the session; reopen from disk
	c.end_session("The party found tracks at the ford.")
	t.camp_ui.save_now()
	var o := Campaign.open(c.dir)
	ok(o != null and o.session == 1 and str(o.sessions[0].summary).begins_with("The party found"), "session + summary saved")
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
	DirAccess.copy_absolute(pc_path, player_file)
	session.sheet_path = player_file
	var saved_campaign = session.campaign
	session.campaign = null      # the player's device has no campaign of its own
	var cl: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(cl)
	session.campaign = saved_campaign
	ok(await until(func(): return not cl.campaign_view.is_empty(), 20.0), "the player gets the campaign view")
	ok((cl.ui.get_child(0).find_child("CampaignButton", true, false) as Control).visible, "the player's Campaign button shows")
	ok(cl.campaign_view.get("quests", []).size() == 2 and not cl.campaign_view.has("notes"), "player sees quests, not GM notes")
	cl.camp_ui.journal_add("Rhea: the wolves were following us.")
	ok(await until(func(): return session.campaign.journal.size() == 2, 10.0), "the player's journal entry reaches the GM")
	ok(await until(func(): return cl.campaign_view.get("journal", []).size() == 2, 10.0), "and comes back to the player")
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
	session.campaign = null
	await frames(3)
	rm_dir(test_root)
	print("campaign capture: %d failed" % fails)
	quit(1 if fails else 0)
