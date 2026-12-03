extends SceneTree
## GM tools on the real table: encounter builder, make an enemy, events + a skill encounter,
## group check, awards (to a temporary copy of the sample character), fog and player view.
## Run on the hidden desktop:
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_gm.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_gm"
var fails := 0


func ok(cond: bool, label: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + label)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame


func shot(name: String) -> void:
	await frames(4)
	root.get_texture().get_image().save_png("%s/%s.png" % [out_dir, name])


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	_run.call_deferred()


func _run() -> void:
	var t: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(3)
	# a throwaway copy of the sample character, so awards don't touch real saves
	var src := ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json")
	var tmp := ProjectSettings.globalize_path("res://saves/gm-test-character.json")
	DirAccess.copy_absolute(src, tmp)
	var pc: Dictionary = t.add_character_file(tmp)
	var gm: GmTools = t.gm
	gm.toggle()
	await frames(3)
	ok(gm.is_open(), "GM tools open")
	# encounter builder
	gm.f_danger = "F"
	gm.q = "acolyte"
	gm.refresh()
	gm._plan_add("acolyte", 1)
	gm._plan_add("acolyte", 1)
	await frames(3)
	await shot("1_encounter_builder")
	gm._place_plan()
	var n: int = t.state.tokens.filter(func(x): return x.get("monster", "") == "acolyte").size()
	ok(n == 2, "planned encounter placed (2 acolytes)")
	# make an enemy
	gm.tab = "Make enemy"
	gm.me.name = "Bandit Captain"
	gm.me.rank = "heroic"
	gm.refresh()
	await shot("2_make_enemy")
	var m := Encounter.make_enemy("Bandit Captain", "heroic", 2, 800)
	var e: Dictionary = t.add_custom_enemy(m)
	ok(t.cmb().profile(e).rank == "heroic", "custom heroic enemy on the map")
	# events
	gm.tab = "Events"
	gm.refresh()
	var ev: Dictionary = t.cmb().add_event({"name": "Collapsing Bridge", "hp": 3, "hazard": 3, "dc": 12, "initiative": 2,
		"on_turn": "Planks fall: everyone on the bridge makes an Athletics check.", "fail": "The bridge falls; everyone takes 2d6.",
		"crit_fail": "Reduce the Hazard Counter by 1."})
	gm.refresh()
	await shot("3_events")
	t.start_combat([], int(pc.id), "skill")
	t.begin_round()
	await frames(3)
	var c: Combat = t.cmb()
	ok(c.mode() == "skill" and c.current_id() == int(pc.id), "skill encounter, the character first")
	await shot("4_skill_turn")
	var r := c.skill_check_event(pc, ev, "Athletics")
	for l in r.lines:
		t._log(l)
	ok(r.ok, "skill check against the bridge")
	while c.current_event().is_empty():
		t._end_turn()
	await frames(3)
	ok(not c.current_event().is_empty(), "the event gets a turn")
	await shot("5_event_turn")
	var hz := int(ev.hazard)
	t._end_turn()
	ok(int(ev.hazard) == hz - 1 or ev.failed, "hazard drops at the end of the event's turn")
	for l in c.begin_conclusion():
		t._log(l)
	for l in c.finish_conclusion():
		t._log(l)
	# group check
	gm.tab = "Checks"
	gm.refresh()
	var log_n: int = t.state.roll_log.size()
	gm._group_check()
	ok(t.state.roll_log.size() > log_n + 1, "group check rolled")
	await shot("6_checks")
	# awards
	gm.tab = "Awards"
	gm.aw.exp = 250
	gm.aw.clim = 1000
	gm.refresh()
	var before: int = t.characters[int(pc.id)].exp_unspent
	gm._give()
	ok(t.characters[int(pc.id)].exp_unspent == before + 250, "awarded 250 EXP into the sheet")
	await shot("7_awards")
	# fog
	gm.tab = "Map"
	gm.refresh()
	for y in range(0, t.state.map.height):
		for x in range(12, t.state.map.width):
			t.state.set_fog(Vector2i(x, y), true)
	t._rebuild_fog()
	await shot("8_fog_gm_view")
	t.player_view = true
	t._rebuild_fog()
	t._rebuild_tokens()
	await frames(3)
	var hidden: int = t.state.tokens.filter(func(x): return t.state.hidden_from_players(x)).size()
	ok(hidden >= 2, "tokens under fog hidden from players (%d)" % hidden)
	await shot("9_fog_player_view")
	var saved: String = t.save_table(ProjectSettings.globalize_path("res://saves/tables/gm-test.json"))
	var back := TableState.from_dict(JSON.parse_string(FileAccess.get_file_as_string(saved)))
	ok(back.fog.size() == t.state.fog.size() and back.events.size() == 1, "fog and events saved")
	DirAccess.remove_absolute(saved)
	DirAccess.remove_absolute(tmp)
	print("gm capture: %d failed" % fails)
	quit(1 if fails else 0)
