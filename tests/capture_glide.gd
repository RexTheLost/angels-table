extends SceneTree
## Glide as written (2026-12-03) on the real table, in a fight: a glider pushed off a 30 ft ledge
## floats there, moves sideways with a normal move, and sinks 15 ft at the end of its turn.
## Run on the hidden desktop:
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_glide.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_glide"
var fails := 0


func ok(cond: bool, label: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + label)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame


func shot(name: String) -> void:
	await frames(6)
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
	var s: TableState = t.state
	for x in range(2, 6):
		for y in range(1, 7):
			s.heights["%d,%d" % [x, y]] = 30
	t._rebuild_map()
	var g: Dictionary = t.add_character_file(ProjectSettings.globalize_path("res://tests/edge_cases/zephyr.json"))
	g.cell = [5, 3]
	var foe: Dictionary = t.add_monster("acolyte")
	foe.cell = [4, 3]
	t._rebuild_tokens()
	await frames(3)
	t.start_combat([], int(g.id))
	await frames(3)
	t.begin_round()
	await frames(3)
	var c: Combat = t.cmb()
	# make it the glider's turn
	var guard := 0
	while c.current_id() != int(g.id) and guard < 10:
		for l in c.end_turn():
			t._log(l)
		guard += 1
	g.ap = 4
	c.add_condition(g, "glide", 0)
	for l in t.abl()._knockback(foe, g, 5):
		t._log(l)
	t._rebuild_tokens()
	ok(int(g.get("elev", 0)) == 30 and bool(g.get("gliding", false)), "pushed off the 30 ft ledge: gliding at 30 ft")
	t._select(int(g.id))
	await frames(3)
	var dest := Vector2i(8, 3)
	ok(t.reach.has(dest), "a normal move reaches 10 ft sideways while gliding")
	var path: Array[Vector2i] = [Vector2i(6, 3), Vector2i(7, 3), dest]
	await t._move_selected(path)
	await frames(3)
	ok(TableState.cell_of(g) == dest and int(g.get("elev", 0)) == 30, "moved sideways, still 30 ft up")
	ok(int(g.hp) == int(g.get("max_hp", g.hp)), "no fall damage so far")
	await shot("1_gliding")
	t._end_turn()
	await frames(6)
	ok(int(g.get("elev", 0)) == 15, "end of its turn: 15 ft lower (got %d)" % int(g.get("elev", 0)))
	await shot("2_lower")
	print("glide capture: %d failed" % fails)
	quit()
