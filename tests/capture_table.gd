extends SceneTree
## Screenshots the table from three angles with tokens, a selected token's movement range,
## a path preview and some rolls; checks save -> load of the table.
## Run on the hidden desktop:  python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_table.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_table"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	var scene: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(scene)
	_run.call_deferred(scene)


func _shot(name: String) -> void:
	for f in 8:
		await process_frame
	root.get_texture().get_image().save_png("%s/%s.png" % [out_dir, name])
	print("shot ", name)


func _run(t) -> void:
	await process_frame
	var pc_path := ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json")
	var pc: Dictionary = t.add_character_file(pc_path) if FileAccess.file_exists(pc_path) else {}
	print("pc token: ", pc.get("name", "none"))
	t.add_monster("acolyte")
	t.add_monster("acolyte")
	var drake: Dictionary = t.add_monster("drake")
	print("drake made Large: ", t.state.set_size(drake, "Large"))
	var overlap := false
	for a in t.state.tokens:
		for b in t.state.tokens:
			if int(a.id) < int(b.id):
				for c in t.state.cells_of(a):
					if t.state.cells_of(b).has(c):
						overlap = true
	print("tokens overlap: ", overlap)
	t._rebuild_tokens()
	if not pc.is_empty():
		t._select(int(pc.id))
		t._roll_expr("2d4+5")
		var ch: Character = t.characters[int(pc.id)]
		var r := Checks.skill_check(t.dice, ch, "Perception", 15)
		t._log("[b]%s[/b] Perception check (DC 15): d20 [%d] %+d = [b]%d[/b] %s" % [pc.name, r.d20, r.bonus, r.total, t._mark(r.success)])
		# preview a path to a square 3 to the right
		var target := TableState.cell_of(pc) + Vector2i(5, 2)
		t.state.token(2).hp = 12
		t.hover_cell = target
		t._show_hover()
	t.pitch = 0.95
	t.yaw = -0.5
	t.dist = 24.0
	t._update_camera()
	await _shot("table_angled")
	t.pitch = 1.55
	t.yaw = 0.0
	t.dist = 26.0
	t._update_camera()
	await _shot("table_top")
	t.pitch = 0.42
	t.yaw = -1.1
	t.dist = 11.0
	t.cam_pivot.position = Vector3(6, 0, 8)
	t._update_camera()
	await _shot("table_low")
	# click-to-move: select the PC, click a square 3 right / 1 down, wait for the walk
	if not pc.is_empty():
		var start := TableState.cell_of(pc)
		t._left_click(start)
		var goal := start + Vector2i(3, 1)
		t._left_click(goal)
		for f in 90:
			await process_frame
		print("click-move: ", start, " -> ", TableState.cell_of(t.state.token(int(pc.id))), " (wanted ", goal, ")  last log: ", t.state.roll_log[-1].text)
		# clicking an enemy's square must not move onto it
		var orc_cell := TableState.cell_of(t.state.token(2))
		t._left_click(TableState.cell_of(t.state.token(int(pc.id))))
		t._left_click(orc_cell)
		print("clicking an enemy selects it: ", t.selected == 2)
	# save -> load round trip
	var path: String = t.save_table(ProjectSettings.globalize_path("res://saves/tables/capture-test.json"))
	var before := JSON.stringify(t.state.to_dict())
	t.load_table(path)
	var after := JSON.stringify(t.state.to_dict())
	# loading appends one "Loaded" log line; compare without the log
	var a: Dictionary = JSON.parse_string(before)
	var b: Dictionary = JSON.parse_string(after)
	a.erase("log")
	b.erase("log")
	print("table reload same: ", JSON.stringify(a) == JSON.stringify(b), "  tokens: ", t.state.tokens.size())
	DirAccess.remove_absolute(path)
	quit(0)
