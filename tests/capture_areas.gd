extends SceneTree
## Area templates on the real table: Fireball's 15x15 square and Crowd Control's cone follow the
## cursor; a click picks everyone inside; Confirm resolves it. Run on the hidden desktop:
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_areas.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_areas"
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


func idx(rd: RulesData, true_id: String) -> String:
	return str(rd.find("abilities", "trueAbilityId", true_id).indexId)


func card(t: Node, tok: Dictionary, id: String) -> Dictionary:
	for cd in t.abl().list_for(tok):
		if cd.id == id:
			return cd
	return {}


func _run() -> void:
	var t: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(3)
	var pc: Dictionary = t.add_character_file(ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json"))
	var ch: Character = t.characters[int(pc.id)]
	for a in ["fireball", "crowd-control", "mud-wall", "secret-art--skeletal-champion", "flame-wall"]:
		ch.abilities.append(idx(t.rd, a))
	var a1: Dictionary = t.add_monster("acolyte")
	var a2: Dictionary = t.add_monster("acolyte")
	var a3: Dictionary = t.add_monster("acolyte")
	pc.cell = [6, 7]
	a1.cell = [12, 6]
	a2.cell = [13, 7]
	a3.cell = [12, 11]
	t._rebuild_tokens()
	t.start_combat([], int(pc.id))
	t.begin_round()
	t.auto_party = true
	t.auto_enemies = true
	pc.mana = 12
	await frames(2)
	t._use_ability(int(pc.id), card(t, pc, "fireball"))
	await frames(2)
	ok(t.target_mode == "ab_multi" and not t.pending_area.is_empty(), "Fireball shows an area template")
	t.hover_cell = Vector2i(12, 7)
	t._show_hover()
	await shot("1_fireball_template")
	await t._target_click(Vector2i(12, 7))
	ok(t.multi_targets.size() == 2 and not t.multi_targets.has(int(a3.id)), "the 15x15 area picks the two acolytes inside it (%d)" % t.multi_targets.size())
	await shot("2_fireball_placed")
	var log0: int = t.state.roll_log.size()
	await t._confirm_multi()
	await frames(4)
	ok(t.state.roll_log.size() > log0, "Fireball resolves on the picked targets")
	await shot("3_fireball_done")
	# a wall: 4 squares clicked on the map, cleared later
	pc.ap = 4
	t._use_ability(int(pc.id), card(t, pc, "mud-wall"))
	await frames(3)
	ok(t.target_mode == "terrain", "Mud Wall asks for squares")
	for x in [8, 9, 10, 11]:
		t._target_click(Vector2i(x, 5))
		await frames(1)
	ok(t.state.placed.size() == 1 and t.state.map.terrain(Vector2i(9, 5)) == BattleMap.T.LOW_COVER and t.target_mode == "", "4 squares of low cover placed and listed")
	await shot("4_mud_wall")
	t.clear_placed(0)
	ok(t.state.placed.is_empty() and t.state.map.terrain(Vector2i(9, 5)) != BattleMap.T.LOW_COVER, "the GM clears it")
	# a summon: a Skeletal Champion token on the caster's side, joining at initiative 0
	pc.ap = 4
	pc.mana = 12
	var n0: int = t.state.tokens.size()
	t._use_ability(int(pc.id), card(t, pc, "secret-art--skeletal-champion"))
	await frames(4)
	var champ: Dictionary = t.state.tokens.back() if t.state.tokens.size() > n0 else {}
	ok(not champ.is_empty() and str(champ.get("monster", "")) == "skeletal-champion" and str(champ.side) == "party" and (t.state.combat.order as Array).has(int(champ.id)), "Skeletal Champion summoned on the party's side, in the turn order")
	await shot("5_summon")
	# a map image under the grid (a generated test picture)
	var img := Image.create(400, 300, false, Image.FORMAT_RGB8)
	for y in 300:
		for x in 400:
			img.set_pixel(x, y, Color(0.25 + 0.5 * x / 400.0, 0.45, 0.25 + 0.5 * y / 300.0))
	var ip := "D:/AI/scratch/tmp/test_map_image.png"
	img.save_png(ip)
	ok(t.set_map_image(ip) and t.state.bg != "" and t._map_bg_texture() != null, "a map image goes under the grid")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(t.state.to_dict()))
	ok(TableState.from_dict(saved).bg == t.state.bg, "it's kept in the table save")
	await shot("6_map_image")
	# a lasting zone: Flame Wall, 6 squares in a line
	t.state.bg = ""
	t._rebuild_map()
	pc.ap = 4
	pc.mana = 12
	t._use_ability(int(pc.id), card(t, pc, "flame-wall"))
	await frames(3)
	ok(t.target_mode == "terrain" and t.pending_terrain.has("zone"), "Flame Wall asks for its squares")
	for x in [8, 9, 10, 11, 12, 13]:
		t._target_click(Vector2i(x, 9))
		await frames(1)
	ok(t.state.zones.size() == 1 and (t.state.zones[0].cells as Array).size() == 6, "a 6-square fire zone on the map")
	t._select(-1)
	await shot("7_flame_wall")
	if fails == 0:
		print("areas capture: 0 failed")
	else:
		print("areas capture: %d failed" % fails)
	quit()
